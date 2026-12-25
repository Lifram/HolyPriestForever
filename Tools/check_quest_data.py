"""Check the add-on before it is published: every file loads, and the quest data did not jump.

Usage:  python -I check_quest_data.py [--accept-changes] [--old <git revision>]
Compares the files in the add-on folder with the last committed ones (HEAD). Exit 1 when
something is wrong. --accept-changes lets a large but real change through; files that do not
load or have the wrong shape are always refused. Needs lupa (Lua 5.1, as in the game).
"""
from pathlib import Path
import argparse
import re
import subprocess
import sys

from lupa import lua51

ADDON = Path(__file__).resolve().parent.parent
DATA_FILES = ("QuestPickupData.lua", "DungeonQuestData.lua", "QuestEnemyData.lua")
# How much of the old data may go, or be new, in one update. Real QuestieDB updates moved less than
# 1% of the quests; Questie's list of hidden quests failing to apply would add about 10%.
# (share, and a number that is always fine, for the small tables)
LIMITS = {"quests to pick up": (.05, 20), "turn-ins": (.05, 20), "quest-starting items": (.10, 20),
          "dungeons": (.10, 2), "quests with enemies": (.05, 20), "quests that want items": (.05, 20),
          "dungeon quests": (.15, 20), "maps with quests": (.10, 2)}
MOVED_LIMIT = .05  # share of the quests whose giver now stands somewhere else


def compile_errors(folder):
    """One line per file of the .toc that is missing or not valid Lua 5.1."""
    compile_lua = lua51.LuaRuntime(encoding="utf-8").eval(
        "function(source, name) local _, problem = loadstring(source, name); return problem end")
    toc = next(Path(folder).glob("*.toc")).read_text(encoding="utf-8-sig")
    names = [line.strip() for line in toc.splitlines() if line.strip() and not line.startswith("#")]
    errors = [] if names else ["the .toc lists no files"]
    for name in names:
        path = Path(folder) / name
        if not path.exists():
            errors.append(f"{name} is in the .toc but missing")
        elif path.suffix == ".lua":
            problem = compile_lua(path.read_text(encoding="utf-8"), "@" + name)
            if problem: errors.append(problem)
    return errors


def number(value, low=None, high=None):
    return isinstance(value, (int, float)) and not isinstance(value, bool) \
        and (low is None or value >= low) and (high is None or value <= high)


def text(value):
    return isinstance(value, str) and value != ""


def spot(map_id, x, y):
    return number(map_id, 1) and number(x, 0, 1) and number(y, 0, 1)


class Data:
    """What the generated files hold, read by running them the way the game does."""
    def __init__(self, sources):
        # No game or system functions: the files only fill tables.
        lua = lua51.LuaRuntime(encoding="utf-8", register_eval=False, register_builtins=False)
        run = lua.eval("function(source, name, ns) local f = assert(loadstring(source, name)); "
                       "setfenv(f, {}); f('HolyPriestForever', ns) end")
        ns = lua.table()
        for name, source in sources.items():
            run(source, "@" + name, ns)
        self.wrong = []
        kind = lua51.lua_type

        def table(name):
            value = ns[name]
            if kind(value) != "table":
                self.wrong.append(f"ns.{name} is missing")
                return []
            entries = list(value.items())
            if not entries: self.wrong.append(f"ns.{name} is empty")
            return entries

        def rows(owner, entries, good):
            """The rows as lists of values, reporting the ones of the wrong shape."""
            for key, row in entries:
                values = [row[i] for i in range(1, 14)] if kind(row) == "table" else None
                try:
                    fine = values is not None and good(key, values)
                except TypeError:
                    fine = False
                if fine: yield key, values
                else: self.wrong.append(f"{owner}[{key}] has the wrong shape")

        self.givers = {}  # quest ID: every (map, giver, x, y) that offers it
        self.maps = set()
        for map_id, entries in table("QuestPickups"):
            if kind(entries) != "table":
                self.wrong.append(f"QuestPickups[{map_id}] is not a table")
                continue
            self.maps.add(map_id)
            for _, row in rows(f"QuestPickups[{map_id}]", entries.items(), lambda _, r: (
                    # Level -1: the quest scales with yours.
                    number(r[0], 1) and text(r[1]) and number(r[2], -1) and number(r[3], 0) and text(r[4])
                    and r[5] in ("A", "H", "AH") and spot(map_id, r[6], r[7]) and number(r[8], 0)
                    and kind(r[9]) == "table" and kind(r[10]) == "table" and number(r[11]) and number(r[12], 0))):
                self.givers.setdefault(row[0], set()).add((map_id, row[4], row[6], row[7]))
        turn_ins = {key for key, _ in rows("QuestTurnIns", table("QuestTurnIns"),
                                           lambda key, r: number(key, 1) and text(r[0]) and spot(r[1], r[2], r[3]))}
        items = {key for key, _ in rows("QuestStartItems", table("QuestStartItems"),
                                        lambda key, r: number(key, 1) and number(r[0], 1) and number(r[1], 0))}
        wanted = set()
        for quest, found in table("QuestItems"):
            fine = number(quest, 1) and kind(found) == "table" and len(found) > 0 and all(
                kind(item) == "table" and number(item[1], 1) and number(item[2], 0, 200) and isinstance(item[3], bool)
                for item in found.values())
            if fine: wanted.add(quest)
            else: self.wrong.append(f"QuestItems[{quest}] has the wrong shape")
        dungeons, dungeon_quests = set(), set()
        for name, entries in table("DungeonQuests"):
            dungeons.add(name)
            if kind(entries) != "table":
                self.wrong.append(f"DungeonQuests[{name}] is not a table")
                continue
            for _, row in rows(f"DungeonQuests[{name}]", entries.items(),
                               lambda _, r: number(r[0], 1) and text(r[1]) and isinstance(r[2], bool)):
                dungeon_quests.add(row[0])
        enemies = set()
        for quest, found in table("QuestEnemies"):
            fine = number(quest, 1) and kind(found) == "table" and len(found) > 0
            for _, objective in found.items() if fine else ():
                places = list(objective.values())[1:] if kind(objective) == "table" and text(objective[1]) else []
                fine = fine and len(places) > 0 and all(
                    kind(p) == "table" and spot(p[1], p[2], p[3]) and number(p[4], 1, 100) and number(p[5], p[4], 100)
                    for p in places)
            if fine: enemies.add(quest)
            else: self.wrong.append(f"QuestEnemies[{quest}] has the wrong shape")
        areas = dict(table("DungeonAreas"))
        for name in sorted(dungeons):
            if not number(areas.get(name), 1): self.wrong.append(f"DungeonAreas has no area for {name}")
        info = dict(table("QuestDataInfo"))
        self.version = info.get("version")
        if not (text(self.version) and re.fullmatch(r"\d+(\.\d+)+", self.version)):
            self.wrong.append(f"the QuestieDB version is {self.version!r}, not a number like 1.1.16")
            self.version = None
        self.counts = {"quests to pick up": set(self.givers), "turn-ins": turn_ins, "quest-starting items": items,
                       "quests with enemies": enemies, "quests that want items": wanted,
                       "dungeons": dungeons, "dungeon quests": dungeon_quests, "maps with quests": self.maps}


def jumps(old, new):
    """What changed more than a normal update does, comparing what is in the tables, not only their size."""
    problems = []
    for name, (share, always_fine) in LIMITS.items():
        before, after = old.counts[name], new.counts[name]
        if not before: continue  # a kind of data the old version did not have yet
        allowed = max(always_fine, share * len(before))
        for change, word in ((before - after, "gone"), (after - before, "new")):
            if len(change) > allowed:
                examples = ", ".join(map(str, sorted(change)[:5]))
                problems.append(f"{name}: {len(change)} {word} of {len(before)}, at most {allowed:.0f} is normal "
                                f"(such as {examples})")
    kept = old.givers.keys() & new.givers.keys()
    moved = [quest for quest in kept if old.givers[quest].isdisjoint(new.givers[quest])]
    if len(moved) > MOVED_LIMIT * len(kept):
        problems.append(f"the givers of {len(moved)} of {len(kept)} quests moved")
    if old.version and new.version:
        key = lambda version: tuple(map(int, version.split(".")))
        if key(new.version) < key(old.version):
            problems.append(f"QuestieDB went back from {old.version} to {new.version}")
    return problems


def committed(folder, revision):
    def show(name):
        return subprocess.run(["git", "show", f"{revision}:{name}"], cwd=folder, check=True,
                              capture_output=True).stdout.decode("utf-8")
    listed = subprocess.run(["git", "ls-tree", "--name-only", revision, *DATA_FILES], cwd=folder, check=True,
                            capture_output=True).stdout.decode("utf-8").split()
    return {name: show(name) for name in DATA_FILES if name in listed}


def check(folder, old_sources, accept_changes=False):
    """Print what was found; True when the add-on in `folder` can be published."""
    problems = compile_errors(folder)
    try:
        new = Data({name: (Path(folder) / name).read_text(encoding="utf-8") for name in DATA_FILES})
    except (lua51.LuaError, OSError) as error:
        problems.append(f"the quest data does not load: {error}")
    else:
        problems += new.wrong
        old = Data(old_sources)
        print(f"QuestieDB {old.version} -> {new.version}")
        for name, before in old.counts.items():
            after = new.counts[name]
            print(f"  {name}: {len(before)} -> {len(after)} (+{len(after - before)}, -{len(before - after)})")
        changes = jumps(old, new)
        if accept_changes and changes:
            print("Accepted by hand:", *changes, sep="\n  ")
        else:
            problems += changes
    if problems:
        print(f"NOT SAFE TO PUBLISH, {len(problems)} problem(s):", *problems[:20], sep="\n  ")
        return False
    print("Safe to publish.")
    return True


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--accept-changes", action="store_true")
    parser.add_argument("--old", default="HEAD")
    options = parser.parse_args()
    sys.exit(0 if check(ADDON, committed(ADDON, options.old), options.accept_changes) else 1)
