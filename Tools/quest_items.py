"""Which items a quest asks you to bring, and how many of each, from QuestieDB.

QuestieDB lists the items but not the amounts. Those are read from the quest's own text
("Bring 5 Carved Centaur Totems to..."), and only used when the text is clear about it.
"""
import re

from questiedb import element

NUMBERS = dict(a=1, an=1, one=1, two=2, three=3, four=4, five=5, six=6, seven=7, eight=8, nine=9, ten=10,
               eleven=11, twelve=12, fifteen=15, twenty=20)
ONE_OF = {"the", "your", "his", "her", "its", "their", "my"}  # "Bring the Jade Idol to..."
COLLECTABLE = {12, 15}  # item classes quest and miscellaneous: of no use but for a quest
# Holidays, the war effort and invasions (zoneOrSort): the add-on cannot tell whether they are on.
EVENTS = {-22, -284, -364, -365, -366, -368, -369, -370, -374, -375, -376}


def _stem(word):
    if word.endswith("ies") and len(word) > 4: return word[:-3] + "y"
    if word.endswith("ves") and len(word) > 4: return word[:-3] + "f"
    if re.search(r"(ss|sh|ch|x)es$", word): return word[:-2]
    return word[:-1] if word.endswith("s") and not word.endswith("ss") and len(word) > 3 else word


def _words(text):
    return re.findall(r"[^\W_]+", text.lower().replace("'", "").replace("\u2019", ""))


def amount(text, name, collectable):
    """How many of the item called `name` the text asks for, or 0 when it does not clearly say."""
    words, plain = _words(text), _words(name)
    wanted, found = [_stem(word) for word in plain], set()
    for start in range(1, len(words) - len(wanted) + 1):
        here = words[start:start + len(wanted)]
        if [_stem(word) for word in here] != wanted: continue
        before = words[start - 1]
        # "6 bolts of Runecloth", "5 loads of Rethban Ore"
        if before == "of" and start >= 3: before = words[start - 3]
        if before.isdigit(): found.add(int(before))
        elif before in NUMBERS: found.add(NUMBERS[before])
        # "the Linen Cloth" can be any number, "the Jade Idol" is one.
        elif before in ONE_OF and collectable and here == plain: found.add(1)
    number = found.pop() if len(found) == 1 else 0
    return number if number <= 200 else 0


def quest_items(db, quest_id):
    """[(item ID, amount or 0, whether it is a collectable)], without what the giver hands you."""
    if db.value("Quest", quest_id, 17) in EVENTS: return []
    given, text = db.value("Quest", quest_id, 11), db.value("Quest", quest_id, 8)
    text = " ".join(line for line in text if isinstance(line, str)) if isinstance(text, list) else ""
    result = []
    for entry in element(db.value("Quest", quest_id, 10), 3) or []:
        item = element(entry, 1)
        name = db.value("Item", item, 1) if isinstance(item, int) and item > 0 and item != given else None
        if isinstance(name, str) and name:
            collectable = db.value("Item", item, 12) in COLLECTABLE
            result.append((item, amount(text, name, collectable), collectable))
    return result
