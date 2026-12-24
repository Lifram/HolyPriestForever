"""Where the enemies a quest asks for live, and their levels, from QuestieDB.

A quest can count enemies in several places that are many levels apart. Every place becomes one
area: a map position (a real spawn near its middle) and the usual levels there. Left out: enemies in
dungeons, friendly ones, and rares, elites and bosses where ordinary enemies count as well.
"""
from questiedb import element

WIDE = 1.5       # zone maps are 3:2, so 1% across is 1.5 times 1% down
REACH = 11       # an area reaches this far from its middle, in % of the map's height
FEWEST = .15     # places with less than this share of the largest one on the map are stragglers
MOST_AREAS = 6   # on one map
MOST_KINDS = 80  # cloth and the like drop everywhere: no place to go to


def _ids(value):
    return [v for v in value if isinstance(v, int) and v > 0] if isinstance(value, list) else []


def _name(entry, index):
    text = element(entry, index)
    return text if isinstance(text, str) and text else None


def objectives(db, quest_id):
    """[(name, enemy IDs)] of what the quest has you kill or loot from enemies. The name is in the game's text."""
    found = []
    rows = db.value("Quest", quest_id, 10)
    for entry in element(rows, 1) or []:
        enemy = element(entry, 1)
        if isinstance(enemy, int): found.append((_name(entry, 2) or db.value("Npc", enemy, 1), [enemy]))
    for entry in element(rows, 3) or []:
        item = element(entry, 1)
        # Also lying around or in a chest: the enemies are not the only way.
        if isinstance(item, int) and not _ids(db.value("Item", item, 3)):
            found.append((db.value("Item", item, 1), _ids(db.value("Item", item, 2))))
    for entry in element(rows, 5) or []:
        enemies, base = _ids(element(entry, 1)), element(entry, 2)
        found.append((_name(entry, 3) or isinstance(base, int) and db.value("Npc", base, 1) or None, enemies))
    return [(name, enemies) for name, enemies in found if isinstance(name, str) and name and 0 < len(enemies) <= MOST_KINDS]


def spawns(db, enemy, indoors, sides):
    """[(map, x, y, lowest level, highest level)] and whether it is an ordinary enemy."""
    low, high = db.value("Npc", enemy, 4), db.value("Npc", enemy, 5)
    friendly = db.value("Npc", enemy, 13) or ""
    # 9999 stands for a level nobody knows.
    if not (isinstance(low, int) and isinstance(high, int) and 0 < low <= high <= 100) or all(side in friendly for side in sides):
        return [], False
    points = [(map_id, x, y, low, high) for map_id, coords in db.spawns(enemy).items() if map_id not in indoors
              for x, y in coords]
    return points, not db.value("Npc", enemy, 6)


def _apart(a, b):
    return (((a[1] - b[1]) * WIDE) ** 2 + (a[2] - b[2]) ** 2) ** .5


def areas(points):
    """[(map, x, y, low, high)] with x and y in 0..1, the largest area first."""
    left, found = sorted(points), []
    while left:
        # The spawn with the most others around it is the middle of the next area.
        near = [[other for other in left if other[0] == spot[0] and _apart(spot, other) <= REACH] for spot in left]
        group = max(near, key=len)
        middle = min(group, key=lambda spot: sum(_apart(spot, other) for other in group))
        found.append((middle, group))
        taken = set(group)
        left = [spot for spot in left if spot not in taken]
    result, on_map = [], {}
    for middle, group in found:
        sizes = on_map.setdefault(middle[0], [])
        if len(sizes) == MOST_AREAS or sizes and len(group) < FEWEST * sizes[0]: continue
        sizes.append(len(group))
        lows, highs = sorted(spot[3] for spot in group), sorted(spot[4] for spot in group)
        # The usual levels: without the lowest and highest tenth.
        low, high = lows[len(lows) // 10], highs[len(highs) - 1 - len(highs) // 10]
        result.append((middle[0], round(middle[1] / 100, 4), round(middle[2] / 100, 4), low, max(low, high)))
    return result


def quest_enemies(db, quest_id, races_sides, indoors):
    """[(objective name, areas)] for one quest."""
    result = []
    for name, enemies in objectives(db, quest_id):
        ordinary, special = [], []
        for enemy in enemies:
            points, plain = spawns(db, enemy, indoors, races_sides)
            (ordinary if plain else special).extend(points)
        places = areas(ordinary or special)
        if places: result.append((name, places))
    return result
