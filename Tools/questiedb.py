"""Read a packed QuestieDB (Forever) release: its metadata lives in the .toc as base64 CBOR."""
from pathlib import Path
import base64
import io
import re
import struct

# QuestieDB quest field indexes (Types/Quest.t.lua).
Q = dict(name=1, startedBy=2, finishedBy=3, requiredLevel=4, questLevel=5, requiredRaces=6,
         requiredClasses=7, preQuestGroup=12, preQuestSingle=13, exclusiveTo=16, zoneOrSort=17,
         requiredSkill=18, requiredMinRep=19, requiredMaxRep=20, requiredSourceItems=21,
         nextQuestInChain=22, questFlags=23, specialFlags=24, parentQuest=25, breadcrumbForQuestId=27,
         breadcrumbs=28, requiredSpell=30, requiredSpecialization=31, requiredMaxLevel=32,
         availableUntilCompleted=33, availableStartingWith=34, requiredRanks=35, disabledByQuest=36)


def _cbor(stream):
    tag = stream.read(1)[0]
    if tag in (249, 250, 251):
        fmt = {249: ">e", 250: ">f", 251: ">d"}[tag]
        return struct.unpack(fmt, stream.read(struct.calcsize(fmt)))[0]
    group, length = divmod(tag, 32)
    if 24 <= length <= 27:
        length = int.from_bytes(stream.read(1 << (length - 24)), "big")
    if group == 0: return length
    if group == 1: return -1 - length
    if group in (2, 3): return stream.read(length).decode("utf-8", errors="replace")
    if group == 4: return [_cbor(stream) for _ in range(length)]
    if group == 5: return {_cbor(stream): _cbor(stream) for _ in range(length)}
    if tag == 244: return False
    if tag == 245: return True
    if tag == 246: return None
    raise ValueError(f"unsupported CBOR tag {tag}")


def element(value, index):
    if isinstance(value, dict): return value.get(index)
    if isinstance(value, list) and 1 <= index <= len(value): return value[index - 1]


class QuestieDB:
    def __init__(self, root):
        self.root = Path(root)
        toc = (self.root / "QuestieDB_Forever.toc").read_text(encoding="utf-8-sig").splitlines()
        self.meta = {}
        for line in toc:
            if line.startswith("## "):
                key, _, value = line[3:].partition(": ")
                self.meta[key] = value
        self.version = self.meta.get("Version", "unknown")
        zones = (self.root / "support/Forever/Zones/areaIdToUiMapId.lua").read_text(encoding="utf-8")
        self.map_ids = {}
        for area, map_id in re.findall(r"\[(\d+)\]\s*=\s*(\d+)", zones):
            self.map_ids.setdefault(int(area), int(map_id))
        self._fields, self._npcs = {}, {}

    def field(self, key):
        if key not in self._fields:
            value = self.meta.get(key)
            if not value:
                self._fields[key] = None
            else:
                if value.startswith("~"):
                    value = "".join(self.meta[f"{key}-{i}"] for i in range(1, int(value.strip("~")) + 1))
                self._fields[key] = _cbor(io.BytesIO(base64.b64decode(value)))
        return self._fields[key]

    def quest_ids(self):
        return sorted(int(m[1]) for key in self.meta if (m := re.fullmatch(r"X-Quest-(\d+)-S", key)))

    def quest(self, quest_id):
        """The quest row with the separately stored starter, finisher and prerequisite fields merged in."""
        row = self.field(f"X-Quest-{quest_id}-S")
        get = lambda i: element(row, i)
        values = {name: get(i) for name, i in Q.items()}
        # Larger fields are stored under their own key instead of in the row.
        for name, index in Q.items():
            stored = self.field(f"X-Quest-{quest_id}-{index}")
            if stored is not None:
                values[name] = stored
        return values

    def value(self, kind, entry_id, index):
        """One field of a Quest, Npc or Item, wherever it is stored."""
        stored = self.field(f"X-{kind}-{entry_id}-{index}")
        return stored if stored is not None else element(self.field(f"X-{kind}-{entry_id}-S"), index)

    def spawns(self, npc_id):
        """{uiMapID: [(x, y), ...]} in percent of the map."""
        spawns = self.field(f"X-Npc-{npc_id}-7")
        # CBOR encodes a map whose keys run 1..n (e.g. only area 1, Dun Morogh) as a list.
        if isinstance(spawns, list):
            spawns = {i + 1: coords for i, coords in enumerate(spawns) if coords}
        points = {}
        for area, coords in (spawns.items() if isinstance(spawns, dict) else ()):
            map_id = self.map_ids.get(area)
            for coord in coords if map_id else ():
                x, y = coord[:2]
                if 0 < x <= 100 and 0 < y <= 100: points.setdefault(map_id, []).append((x, y))
        return points

    def npc(self, npc_id):
        """(name, faction 'A'/'H'/'AH'/..., {uiMapID: (x, y)}) with the NPC's first spawn on each map."""
        if npc_id not in self._npcs:
            row = self.field(f"X-Npc-{npc_id}-S")
            points = {map_id: (round(coords[0][0] / 100, 4), round(coords[0][1] / 100, 4))
                      for map_id, coords in self.spawns(npc_id).items()}
            self._npcs[npc_id] = element(row, 1), element(row, 13), points
        return self._npcs[npc_id]
