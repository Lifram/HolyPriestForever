"""Which quests the Questie add-on hides on WoW: Forever, read from Questie's own source.

QuestieDB's Forever data still lists some quests that Forever does not offer (Season of
Discovery's Nightmare Incursion missions, holiday and removed quests, later content phases).
Questie hides them with its quest blacklist; this reads that blacklist for Forever, so the
add-on's data leaves out the same quests.

Only data is read: each entry's condition is checked by a tiny evaluator that accepts
nothing but the comparisons Questie uses (no Lua or Python code from the download runs).
When GitHub cannot be reached, the last list read (questie_forever_hidden.txt) is used.
"""
from pathlib import Path
import re
import urllib.request

SOURCE = "https://raw.githubusercontent.com/Questie/Questie/master/Database/Corrections/"
FILES = ("QuestieQuestBlacklist.lua", "ContentPhases/ContentPhases.lua", "ContentPhases/Forever.lua")
SNAPSHOT = Path(__file__).resolve().parent / "questie_forever_hidden.txt"

# How Questie sees Forever (Modules/Expansions.lua, ContentPhases.lua): Era content, no invasion.
EXPANSIONS = {"Era": 1, "Tbc": 2, "Wotlk": 3, "Cata": 4, "MoP": 5, "Current": 1}
FLAGS = {"IsForever": True}  # every other Questie.IsX flag is false on Forever
HIDE_ON_MAP = "HIDE_ON_MAP"


class _Expression:
    """Evaluates a blacklist condition: and/or/not, comparisons, parentheses and known names."""
    TOKEN = re.compile(r"\s*(>=|<=|==|~=|[<>()]|[A-Za-z_][A-Za-z_0-9.]*|\d+)")

    def __init__(self, text, phases):
        self.tokens, position = [], 0
        text = text.strip()
        while position < len(text):
            match = self.TOKEN.match(text, position)
            if not match:
                raise ValueError(f"unexpected text in blacklist condition: {text!r}")
            self.tokens.append(match[1])
            position = match.end()
        self.phases, self.index = phases, 0

    def value(self):
        result = self._or()
        if self.index != len(self.tokens):
            raise ValueError(f"unexpected {self.tokens[self.index]!r}")
        return result

    def _next(self):
        token = self.tokens[self.index]
        self.index += 1
        return token

    def _peek(self):
        return self.tokens[self.index] if self.index < len(self.tokens) else None

    def _or(self):
        left = self._and()
        while self._peek() == "or":
            self._next()
            right = self._and()
            left = left or right  # Lua: a or b gives a when a is truthy
        return left

    def _and(self):
        left = self._not()
        while self._peek() == "and":
            self._next()
            right = self._not()
            left = right if left else left
        return left

    def _not(self):
        if self._peek() == "not":
            self._next()
            return not self._not()
        return self._compare()

    def _compare(self):
        left = self._atom()
        if self._peek() in (">=", "<=", "==", "~=", "<", ">"):
            op, right = self._next(), self._atom()
            return {">=": left >= right, "<=": left <= right, "==": left == right,
                    "~=": left != right, "<": left < right, ">": left > right}[op]
        return left

    def _atom(self):
        token = self._next()
        if token == "(":
            value = self._or()
            if self._next() != ")":
                raise ValueError("missing )")
            return value
        if token.isdigit():
            return int(token)
        if token in ("true", "false"):
            return token == "true"
        if token == HIDE_ON_MAP:
            return HIDE_ON_MAP
        if token.startswith("Expansions.") and token[11:] in EXPANSIONS:
            return EXPANSIONS[token[11:]]
        if re.fullmatch(r"Questie\.Is\w+", token):
            return FLAGS.get(token[7:], False)
        if token.startswith("ContentPhases.activePhases."):
            return self.phases.get(token[27:], 0)
        raise ValueError(f"unknown name in blacklist condition: {token}")


def _table(text, start_pattern):
    """The body of the Lua table that starts at start_pattern (matching braces)."""
    match = re.search(start_pattern, text)
    if not match:
        raise ValueError(f"{start_pattern} not found")
    depth, position = 0, match.end() - 1
    for index in range(position, len(text)):
        depth += {"{": 1, "}": -1}.get(text[index], 0)
        if depth == 0:
            return text[position + 1:index]
    raise ValueError(f"{start_pattern} is not closed")


def _strip_comments(text):
    return re.sub(r"--[^\n]*", "", text)


def _entries(body):
    """[id] = condition pairs of a table body (comments removed)."""
    return re.findall(r"\[(\d+)\]\s*=\s*([^,\n]+)", _strip_comments(body))


def hidden_from_source(blacklist, phases_lua, forever_lua):
    """{quest ID: True (not offered) or "map" (offered, but not shown as a pickup)}."""
    phases = {name: int(n) for name, n in re.findall(r"(\w+)\s*=\s*(\d+)",
                                                     _table(phases_lua, r"activePhases\s*=\s*\{"))}
    invasion = re.search(r"IsInvasionActive\s*=\s*\{[^}]*?Forever\s*=\s*(true|false)", phases_lua)
    hidden = {}
    for quest_id, condition in _entries(_table(blacklist, r"local questsToBlacklist\s*=\s*\{")):
        value = _Expression(condition, phases).value()
        if value == HIDE_ON_MAP:
            hidden.setdefault(int(quest_id), "map")
        elif value:
            hidden[int(quest_id)] = True
    # Content phases Forever has not reached yet.
    by_phase = _table(forever_lua, r"local questsToBlacklistByPhase\s*=\s*\{")
    current = phases.get("Forever", 1)
    for phase, body in re.findall(r"\[(\d+)\]\s*=\s*\{([^{}]*)\}", _strip_comments(by_phase)):
        if int(phase) > current:
            for quest_id, _ in _entries(body):
                hidden[int(quest_id)] = True
    if not (invasion and invasion[1] == "true"):
        for name in ("InvasionQuests", "WotlkInvasionQuests"):
            for quest_id, _ in _entries(_table(blacklist, rf"QuestieQuestBlacklist\.{name}\s*=\s*\{{")):
                hidden[int(quest_id)] = True
    return hidden


def _fetch(name, timeout):
    request = urllib.request.Request(SOURCE + name, headers={"User-Agent": "quest-data-updater"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        return response.read().decode("utf-8")


def forever_hidden(timeout=60):
    """Questie's hidden quests for Forever, fresh from GitHub, else the last list read."""
    try:
        hidden = hidden_from_source(*(_fetch(name, timeout) for name in FILES))
        lines = [f"{quest_id} {'map' if value == 'map' else 'hide'}" for quest_id, value in sorted(hidden.items())]
        SNAPSHOT.write_text("# Quests Questie hides on Forever (Tools/questie_blacklist.py).\n"
                            + "\n".join(lines) + "\n", encoding="utf-8", newline="\n")
        return hidden, "Questie on GitHub"
    except Exception as error:  # offline or the file changed shape: fall back to the last good list
        if not SNAPSHOT.exists():
            raise RuntimeError(f"cannot read Questie's quest blacklist ({error}) and no saved copy") from error
        hidden = {}
        for line in SNAPSHOT.read_text(encoding="utf-8").splitlines():
            if line and not line.startswith("#"):
                quest_id, kind = line.split()
                hidden[int(quest_id)] = "map" if kind == "map" else True
        return hidden, f"the saved list ({error})"
