"""Regenerate QuestPickupData.lua, DungeonQuestData.lua and QuestEnemyData.lua from a QuestieDB Forever release.

Usage:  python -I export_quest_data.py <path to QuestieDB folder> [output folder]
The output folder defaults to the add-on folder (the parent of this Tools folder).

Rules, chosen for a Priest and for what the add-on can check in game (QuestDiscovery.lua):
  * Quests for other classes are left out; classless and Priest quests are kept.
  * Quests the Questie add-on hides on Forever are left out (Tools/questie_blacklist.py).
  * Only quests started by an NPC with a known spawn point are listed as pickups.
  * Requirements the add-on checks live are written to the row's "extra" table:
      x exclusiveTo, b breadcrumbForQuestId, p parentQuest, u availableUntilCompleted,
      w availableStartingWith, d disabledByQuest, s requiredSkill, rn/rx min/max reputation,
      sp requiredSpell (nsp when the spell must not be known yet).
  * Quests needing things the add-on cannot check (profession specialisations or
    ranks) are left out, as are repeatable quests.
    (requiredSourceItems are items gathered during the quest, not a start requirement.)
"""
from datetime import date
from pathlib import Path
import re
import sys

sys.path.insert(0, str(Path(__file__).parent))
from questiedb import QuestieDB, element  # noqa: E402
from enemy_areas import quest_enemies  # noqa: E402
from quest_items import quest_items  # noqa: E402
from questie_blacklist import forever_hidden  # noqa: E402

PRIEST = 16  # class bitmask bit for Priest
REPEATABLE = 1  # specialFlags bit
# Race bitmasks QuestieDB uses for "all Alliance" and "all Horde", including Forever's own races.
ALLIANCE_RACES, HORDE_RACES = 4294967373, 8589934770
# Five-player dungeons by QuestieDB quest area (zoneOrSort), with the aliases QuestieDB uses.
# Raids are left out: the checklist is for levelling. Forever's own dungeons were matched by
# their quests' levels and givers (QuestieDB 1.1.13); the add-on shows WoW's own area name in game.
DUNGEON_AREAS = {
    1581: "The Deadmines", 10029: "The Deadmines", 717: "The Stockade",
    718: "Wailing Caverns", 209: "Shadowfang Keep", 719: "Blackfathom Deeps",
    2437: "Ragefire Chasm", 721: "Gnomeregan", 133: "Gnomeregan",
    1717: "Razorfen Kraul", 796: "Scarlet Monastery", 722: "Razorfen Downs", 1517: "Uldaman",
    1176: "Zul'Farrak", 978: "Zul'Farrak", 2100: "Maraudon", 1417: "Sunken Temple", 1477: "Sunken Temple",
    1584: "Blackrock Depths", 1583: "Blackrock Spire", 2557: "Dire Maul", 2057: "Scholomance",
    2017: "Stratholme",
    16919: "Hall of Thanes", 16611: "Ruins of Lordaeron", 16732: "Excavation Site: Wetlands",
    16544: "City of Dalaran", 16550: "The Drowned City", 16842: "Krol'dok Stronghold",
    16620: "Alcaz Prison", 16554: "Blackmaw Hold", 16667: "The Shaper's Terrace",
}


def lua_string(value):
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "") + '"'


def ids(value):
    return [v for v in value if isinstance(v, int) and v > 0] if isinstance(value, list) else []


def lua_list(values):
    return "{" + ",".join(map(str, values)) + "}"


def for_priest(quest):
    classes = quest["requiredClasses"]
    return not classes or classes & PRIEST


def extra_table(quest):
    """The add-on's extra requirements, or None when the quest needs something it cannot check."""
    if quest["requiredSpecialization"] or quest["requiredRanks"] or (quest["specialFlags"] or 0) & REPEATABLE:
        return None
    spell = quest["requiredSpell"]
    parts = []
    exclusive = ids(quest["exclusiveTo"])
    if exclusive: parts.append("x=" + lua_list(exclusive))
    for key, name in (("b", "breadcrumbForQuestId"), ("p", "parentQuest"), ("u", "availableUntilCompleted"),
                      ("w", "availableStartingWith"), ("d", "disabledByQuest")):
        value = quest[name]
        if isinstance(value, int) and value > 0: parts.append(f"{key}={value}")
    for key, name in (("s", "requiredSkill"), ("rn", "requiredMinRep"), ("rx", "requiredMaxRep")):
        pair = quest[name]
        if isinstance(pair, list) and len(pair) == 2 and all(isinstance(v, int) for v in pair):
            parts.append(f"{key}={lua_list(pair)}")
    if isinstance(spell, int) and spell > 0: parts.append(f"sp={spell}")
    if isinstance(spell, int) and spell < 0: parts.append(f"nsp={-spell}")  # must not know it yet
    return "{" + ",".join(parts) + "}" if parts else ""


def main(source, out_dir, hidden=None):
    db = QuestieDB(source)
    if hidden is None:
        hidden, where = forever_hidden()
        print(f"Questie hides {len(hidden)} quests on Forever (from {where})")
    pickups, turn_ins, dungeons, start_items, enemies = {}, {}, {}, {}, {}
    indoors = {db.map_ids[area] for area in DUNGEON_AREAS if area in db.map_ids}
    counts = dict(quests=0, other_class=0, unverifiable=0, hidden=0)
    for quest_id in db.quest_ids():
        quest = db.quest(quest_id)
        title, level, minimum = quest["name"], quest["questLevel"], quest["requiredLevel"]
        if not isinstance(title, str) or not title:
            continue
        level = level if isinstance(level, int) else 0
        counts["quests"] += 1
        if not for_priest(quest):
            counts["other_class"] += 1
            continue
        # Questie's own Forever blacklist: quests Forever does not offer are left out,
        # and quests it keeps off the map (library books and the like) are no pickups.
        shown = hidden.get(quest_id)
        if shown is True:
            counts["hidden"] += 1
            continue

        dungeon = DUNGEON_AREAS.get(quest["zoneOrSort"])
        if dungeon and level > 0:
            plain = not any(quest[k] for k in ("requiredSourceItems", "availableStartingWith",
                                                 "requiredRanks", "disabledByQuest"))
            dungeons.setdefault(dungeon, []).append((quest_id, title, plain))

        # Who the enemies are friendly to matters only for the side that can take the quest.
        races = quest["requiredRaces"] or 0
        sides = [side for side, bits in (("A", ALLIANCE_RACES), ("H", HORDE_RACES)) if not races or races & bits]
        if not dungeon:
            found = quest_enemies(db, quest_id, sides or ["A", "H"], indoors)
            if found: enemies[quest_id] = found

        # Items in the bags that begin this quest ("This Item Begins a Quest"), for the bag check.
        for item_id in ids(element(quest["startedBy"], 3)):
            start_items.setdefault(item_id, (quest_id, minimum if isinstance(minimum, int) else 0))

        finishers = ids(element(quest["finishedBy"], 1))
        if len(finishers) == 1:
            name, _, points = db.npc(finishers[0])
            if isinstance(name, str) and len(points) == 1:
                (map_id, (x, y)), = points.items()
                turn_ins[quest_id] = (name, map_id, x, y)

        if shown == "map":
            continue
        extra = extra_table(quest)
        if extra is None:
            counts["unverifiable"] += 1
            continue
        group, single = quest["preQuestGroup"] or [], quest["preQuestSingle"] or []
        if any(not isinstance(v, int) or v <= 0 for v in [*group, *single]):
            continue
        starters = ids(element(quest["startedBy"], 1))
        for npc_id in starters:
            name, faction, points = db.npc(npc_id)
            if not isinstance(name, str):
                continue
            if faction is None:
                # Newer releases omit the NPC's friendly side for many NPCs; fall back to the quest's races.
                alliance, horde = races & ALLIANCE_RACES, races & HORDE_RACES
                faction = "A" if alliance and not horde else "H" if horde and not alliance else "AH"
            if faction not in ("A", "H", "AH"):
                continue
            for map_id, (x, y) in points.items():
                fields = [quest_id, lua_string(title), level, minimum or 0, lua_string(name), lua_string(faction),
                          x, y, races, lua_list(group), lua_list(single),
                          quest["nextQuestInChain"] or 0, quest["requiredMaxLevel"] or 0]
                row = "{" + ",".join(map(str, fields)) + ("," + extra if extra else "") + "}"
                pickups.setdefault(map_id, {})[(quest_id, name, x, y)] = row

    offered = {quest_id for rows_on_map in pickups.values() for quest_id, *_ in rows_on_map}
    items = {quest_id: wanted for quest_id in offered if (wanted := quest_items(db, quest_id))}

    header = f"-- Generated from QuestieDB {db.version} Forever by Tools/export_quest_data.py. See QuestieDB-LICENSE.txt.\n"
    out = Path(out_dir)
    previous_version, previous_quests = installed_data(out)
    with (out / "QuestPickupData.lua").open("w", encoding="utf-8", newline="\n") as f:
        f.write(header + "local _, ns = ...\nns.QuestPickups = {\n")
        for map_id in sorted(pickups):
            f.write(f"    [{map_id}] = {{\n")
            for key in sorted(pickups[map_id]):
                f.write(f"        {pickups[map_id][key]},\n")
            f.write("    },\n")
        f.write("}\nns.QuestTurnIns = {\n")
        for quest_id, (name, map_id, x, y) in sorted(turn_ins.items()):
            f.write(f"    [{quest_id}] = {{{lua_string(name)},{map_id},{x},{y}}},\n")
        f.write("}\n-- Item ID = {quest it begins, required level}.\nns.QuestStartItems = {\n")
        for item_id, (quest_id, minimum) in sorted(start_items.items()):
            f.write(f"    [{item_id}] = {{{quest_id},{minimum}}},\n")
        f.write("}\n-- Quest = {item to bring, how many (0: not known), whether it is only good for quests}, ...\n"
                "ns.QuestItems = {\n")
        for quest_id, wanted in sorted(items.items()):
            rows = ",".join(f"{{{item},{number},{str(collectable).lower()}}}" for item, number, collectable in wanted)
            f.write(f"    [{quest_id}] = {{{rows}}},\n")
        f.write("}\n")
    with (out / "DungeonQuestData.lua").open("w", encoding="utf-8", newline="\n") as f:
        f.write(header + "local _, ns = ...\nns.DungeonQuests = {\n")
        for dungeon in sorted(dungeons):
            f.write(f"    [{lua_string(dungeon)}] = {{\n")
            for quest_id, title, plain in sorted(dungeons[dungeon]):
                f.write(f"        {{{quest_id}, {lua_string(title)}, {str(plain).lower()}}},\n")
            f.write("    },\n")
        f.write("}\n")
        # The main quest area of each dungeon (its first listed ID), for WoW's own name in game.
        areas = {}
        for area, name in DUNGEON_AREAS.items():
            areas.setdefault(name, area)
        f.write("ns.DungeonAreas = {\n")
        for dungeon in sorted(dungeons):
            f.write(f"    [{lua_string(dungeon)}] = {areas[dungeon]},\n")
        f.write("}\n")
    with (out / "QuestEnemyData.lua").open("w", encoding="utf-8", newline="\n") as f:
        f.write(header + "local _, ns = ...\n-- Quest = {objective, {map, x, y, usual levels from, to}, ...}, ...\nns.QuestEnemies = {\n")
        for quest_id, found in sorted(enemies.items()):
            parts = ["{" + ",".join([lua_string(name), *("{" + ",".join(map(str, place)) + "}" for place in places)]) + "}"
                     for name, places in found]
            f.write(f"    [{quest_id}] = {{{','.join(parts)}}},\n")
        f.write("}\n")
    rows = sum(len(v) for v in pickups.values())
    added = len(offered - previous_quests) if previous_quests else 0
    removed = len(previous_quests - offered) if previous_quests else 0
    # Read by the add-on to announce a data update once in chat.
    with (out / "QuestPickupData.lua").open("a", encoding="utf-8", newline="\n") as f:
        today = lua_string(date.today().isoformat())
        f.write(f'ns.QuestDataInfo = {{ version = {lua_string(db.version)}, updated = {today}, '
                f'checked = {today}, added = {added}, removed = {removed} }}\n')
    print(f"QuestieDB {db.version}: {counts['quests']} quests, {counts['other_class']} for other classes, "
          f"{counts['unverifiable']} with unverifiable requirements, {counts['hidden']} not offered on Forever")
    print(f"Wrote {rows} pickup rows on {len(pickups)} maps, {len(turn_ins)} turn-ins, "
          f"{sum(len(v) for v in dungeons.values())} dungeon quests, {len(start_items)} quest-starting items, "
          f"{len(items)} quests that want items, "
          f"{len(enemies)} quests with enemies to {out}")
    if previous_quests:
        print(f"Compared with the previous data (QuestieDB {previous_version}): {added} new quests, {removed} removed")
    return dict(version=db.version, previous=previous_version, added=added, removed=removed)


def mark_checked(folder):
    """Record today as the last update check in the installed data, without rebuilding it."""
    path = Path(folder) / "QuestPickupData.lua"
    text = path.read_text(encoding="utf-8")
    today = f'"{date.today().isoformat()}"'
    if "checked = " in text:
        text = re.sub(r'checked = "[^"]*"', f"checked = {today}", text)
    else:
        text = re.sub(r"(ns\.QuestDataInfo = \{.*?updated = \"[^\"]*\",)", rf"\1 checked = {today},", text)
    path.write_text(text, encoding="utf-8", newline="\n")


def installed_data(folder):
    """(QuestieDB version, set of quest IDs offered) of the data already in `folder`, if any."""
    path = Path(folder) / "QuestPickupData.lua"
    if not path.exists():
        return None, set()
    text = path.read_text(encoding="utf-8")
    version = re.search(r"QuestieDB (\S+) Forever", text.split("\n", 1)[0])
    pickups = text.partition("ns.QuestTurnIns")[0]
    return (version[1] if version else None), {int(m) for m in re.findall(r"^\s+\{(\d+),", pickups, re.M)}


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else Path(__file__).resolve().parent.parent)
