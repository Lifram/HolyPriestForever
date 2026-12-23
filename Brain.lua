local _, ns = ...

-- The guide's brain. It weighs every place worth going next (the route's next
-- stop, a quest giver nearby, a stop in another zone) and picks one, with a
-- short reason the HUD shows and a sentence for the tooltip and journal. Errands
-- with no map spot (repair, bags, trainer, dungeon prep) never become
-- destinations; they are notes on the pick.
--
-- Decide is pure: everything it needs comes in through data, route and ctx, so
-- it can be tested outside the game. Context reads the game state for it.
local Brain = {}
ns.Brain = Brain

-- A new pick must beat the current one by this factor, so the arrow does not
-- flip between two stops that score about the same while you walk.
Brain.KEEP = 1.25

local REPAIR_AT, REPAIR_URGENT = 30, 15
local WATER_TARGET = 10

-- Core spells the trainer teaches, by the level they become available.
local CORE_SPELLS = {
    {6, "Power Word: Shield"}, {8, "Renew"}, {10, "Mind Blast"}, {12, "Inner Fire"},
    {16, "Heal"}, {18, "Dispel Magic"}, {20, "Flash Heal"},
    {30, "Prayer of Healing"}, {40, "Greater Heal"},
}

local function number(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function plural(n, one, many)
    return n .. " " .. (n == 1 and one or many)
end

-- Yards from the player to a spot, or nil: on foot when the roads can tell (ctx.travel),
-- else straight across the player's map. math.huge is across the sea.
local function yardsTo(data, location, ctx)
    local walk = ctx and ctx.travel and ctx.travel(location)
    if walk then return walk end
    if not (location and location.mapID == data.mapID and number(location.x) and number(data.x)
        and number(data.mapWidth) and number(data.mapHeight)) then return nil end
    local dx, dy = (location.x - data.x) * data.mapWidth, (location.y - data.y) * data.mapHeight
    return math.sqrt(dx * dx + dy * dy)
end

-- Farther costs points: 10 at 400 yards, 20 at 1200, and ever more slowly after that (never
-- 40), so a far stop can still win on what it offers and the nearer of two far ones leads.
local function travelCost(yards)
    if yards == math.huge then return 40 end
    return yards and 40 * yards / (yards + 1200) or 8
end

-- A place the arrow can point at: WoW sometimes knows only the zone of an objective.
local function hasSpot(quest)
    local place = quest and quest.location
    return place and number(place.x) and number(place.y) and place.x >= 0 and place.x <= 1
        and place.y >= 0 and place.y <= 1 and not (place.x == 0 and place.y == 0)
end

local function sameStop(a, b)
    return a and b and a.id ~= nil and a.id == b.id
        and (a.ready and true or false) == (b.ready and true or false)
        and (a.pickup and true or false) == (b.pickup and true or false)
end

local function levelFit(data, level)
    if not (number(level) and number(data.level)) then return 0 end
    local gap = level - data.level
    if gap >= 0 and gap <= 1 then return 4 end
    if gap < -3 then return -6 end
    return 0
end

local function routeCandidate(data, route, ctx)
    -- The first stop the arrow can point at; one with no spot is left to the journal.
    local stop
    for _, candidate in ipairs(route and route.stops or {}) do
        if candidate.quest and hasSpot(candidate.quest) then stop = candidate; break end
    end
    if not stop then return nil end
    local quest = stop.quest
    local yards = stop.distance or yardsTo(data, quest.location, ctx)
    local score = 60 - travelCost(yards) + levelFit(data, quest.level)
    local short, sentence
    if stop.ready then
        score = score + 15
        short, sentence = "Ready to hand in", "It is ready to hand in."
    elseif quest.finalObjective then
        score = score + 10
        short, sentence = "Last objective", "Only one objective is left."
    end
    local nearby = stop.nearby or 0
    if nearby > 0 then
        score = score + math.min(nearby, 2) * 4
        if not short then
            short = plural(nearby, "stop", "stops") .. " nearby"
            sentence = ("%s more nearby, so the trip pays off."):format(plural(nearby, "stop is", "stops are"))
        end
    end
    if not short then
        if route.total == 1 then
            short, sentence = "Only stop here", "It is your only quest stop in this zone."
        elseif yards and yards < 150 then
            short, sentence = "Closest stop", "It is your closest quest stop."
        else
            short, sentence = "Best stop here", stop.reason or "It is the best stop in this zone."
        end
    end
    return { kind = "route", quest = quest, score = score, short = short, sentence = sentence }
end

local function pickupCandidate(data, ctx)
    local quest = data.pickup
    if not (quest and quest.location and quest.id) then return nil end
    local yards = yardsTo(data, quest.location, ctx)
    local count = quest.pickups and #quest.pickups or 1
    local score = 52 - travelCost(yards) + levelFit(data, quest.level) + math.min(count - 1, 2) * 4
    local short = count > 1 and (count .. " new quests") or "New quest nearby"
    local sentence = count > 1 and ("%s offers %d quests at your level."):format(quest.starter or "A quest giver", count)
        or ("%s is available at your level."):format(quest.title or "A quest")
    -- Close by (same town): collect it now, before heading out, so you do not
    -- come back for it later.
    if yards and yards < 150 then
        score = score + 15
        short = count > 1 and short or "Grab it while here"
        sentence = sentence .. " Collect it before you head out."
    end
    return { kind = "pickup", quest = quest, score = score, short = short, sentence = sentence }
end

-- A stop over the border is weighed like one here, a little lower: a hand-in just across it
-- beats a long walk in this zone. hasRoute: this zone still has a stop of its own.
local function elsewhereCandidate(data, ctx, hasRoute)
    local quest = ctx.elsewhere
    if not hasSpot(quest) then return nil end
    local zone = quest.location.name ~= "" and quest.location.name or "another zone"
    local yards = ctx.travel and ctx.travel(quest.location)
    -- Across the sea: only worth it when this continent has nothing for you.
    local far = yards == math.huge
    local also = math.min(ctx.elsewhereAlso or 0, 2)
    -- On this continent it always beats walking to a new zone for quests (zoneCandidate).
    local score = far and (quest.ready and 22 or 14)
        or math.max((quest.ready and 56 or 48) - travelCost(yards) + also * 4, 28)
    score = score + levelFit(data, quest.level)
    local title = quest.title or "Your next quest"
    return {
        kind = "elsewhere", quest = quest, score = score,
        short = "Next: " .. zone,
        sentence = (hasRoute and "Better than what is left here: " or "Nothing left here; ")
            .. (quest.ready and "hand in %s in %s." or "%s is in %s."):format(title, zone)
            .. (also > 0 and (" You have %s right there."):format(plural(ctx.elsewhereAlso, "more stop", "more stops")) or "")
            .. (far and " It is a long trip, across the sea." or ""),
    }
end

-- Nothing to do here: the busiest town of the zone with the most quests for your
-- level. Low score, so it only leads when nothing nearer is worth doing.
local function zoneCandidate(data, ctx)
    for _, zone in ipairs(ctx.nextZones or {}) do
        local name = ctx.zoneName and ctx.zoneName(zone.mapID) or ""
        local quest = ns.ZoneStop(zone, name)
        if not (ctx.dismissed and ctx.dismissed(quest)) and not (data.skipped and data.skipped[quest.id]) then
            local place = name ~= "" and name or "the next zone"
            return {
                kind = "zone", quest = quest, score = zone.far and 12 or 20,
                short = "Next: " .. place,
                sentence = ("Nothing left to solo here; %s has about %s for you. Start at %s."):format(
                    place, plural(zone.count, "quest", "quests"), quest.title),
            }
        end
    end
end

-- Last resort, so the guide never stands still: a solo quest in your log that is a
-- little off your level. Below your level beats above it; dungeon and group quests,
-- and anything far too high, are never picked.
local function offLevelCandidate(data)
    local best, bestScore
    for _, quest in ipairs(data.quests and data.quests.active or {}) do
        local gap = number(quest.level) and number(data.level) and quest.level - data.level
        local solo = not quest.groupQuest and not (ns.DungeonOf and ns.DungeonOf(quest.id))
        if gap and solo and hasSpot(quest) and gap <= 3 and gap >= -10
            and not (data.skipped and data.skipped[quest.id]) then
            local score = gap <= 0 and 10 + gap / 2 or 6 - gap
            if not bestScore or score > bestScore then best, bestScore = quest, score end
        end
    end
    if not best then return nil end
    local gap = best.level - data.level
    return {
        kind = "offlevel", quest = best, score = bestScore,
        short = gap > 0 and "A bit above you" or "Quick and easy",
        sentence = gap > 0 and ("Nothing at your level nearby; %s is %s above you, so take care."):format(
                best.title, plural(gap, "level", "levels"))
            or ("Nothing at your level nearby; %s is quick work for you."):format(best.title),
    }
end

-- A dungeon you can run whose givers you have not visited yet. The pickup list is a
-- reference catalogue, not proof that an NPC offers the quest to you now, so the
-- guide never walks you there by itself; it mentions it, and Navigate on the
-- dungeon card (/holy dungeons) collects them when you choose to.
local function dungeonNote(data, ctx)
    for _, dungeon in ipairs(ctx.dungeons or {}) do
        local open = 0
        for _, offer in ipairs(dungeon.pickups or {}) do
            if offer.quest and not (data.skipped and data.skipped[offer.quest.id]) then open = open + 1 end
        end
        if dungeon.fits and open > 0 then
            return ("%s: %s to pick up before the run (/holy dungeons)."):format(
                dungeon.name, plural(open, "quest", "quests"))
        end
    end
end

-- Things worth doing that have no map spot: shown with the pick, never as one.
local function errands(data, ctx)
    local notes, urgent = {}, nil
    local prep = ctx.prep or {}
    if number(prep.durability) and prep.durability <= REPAIR_AT then
        notes[#notes + 1] = ("Repair soon: your gear is at %d%%."):format(prep.durability)
        if prep.durability <= REPAIR_URGENT then urgent = "Repair soon" end
    end
    if number(ctx.freeSlots) and ctx.freeSlots <= 2 then
        notes[#notes + 1] = ctx.freeSlots == 0 and "Your bags are full: sell to a vendor before loot is lost."
            or ("Only %s left in your bags."):format(plural(ctx.freeSlots, "slot", "slots"))
        if ctx.freeSlots == 0 and not urgent then urgent = "Bags full" end
    end
    if number(prep.water) and prep.water < WATER_TARGET then
        notes[#notes + 1] = ("Low on drinks (%d): buy more at the next vendor."):format(prep.water)
    end
    if ctx.dungeonNote then notes[#notes + 1] = ctx.dungeonNote end
    -- A giver right here whose quest is too high: say so, so it is clear the guide saw it.
    local later = data.laterNearby
    if later and later.title and number(later.level) then
        notes[#notes + 1] = ("%s has %s (level %d) here: too high for now, come back later."):format(
            later.starter or "A quest giver", later.title, later.level)
    end
    if ctx.trainer then
        notes[#notes + 1] = ("New spells at your trainer: %s."):format(ctx.trainer)
    end
    return notes, urgent
end

-- Returns { quest, kind, short, sentence, notes, urgent } or nil when there is
-- nowhere worth going. ctx.current is the stop the guide already follows.
function Brain.Decide(data, route, ctx)
    ctx = ctx or {}
    if not data then return nil end
    local here = routeCandidate(data, route, ctx)
    local candidates = {
        here,
        pickupCandidate(data, ctx),
        elsewhereCandidate(data, ctx, here ~= nil),
        zoneCandidate(data, ctx),
    }
    local best
    for i = 1, 4 do
        local option = candidates[i]
        if option and not (ctx.dismissed and ctx.dismissed(option.quest)) then
            -- Keep going where you are going unless something is clearly better.
            if sameStop(option.quest, ctx.current) then option.score = option.score * Brain.KEEP end
            if not best or option.score > best.score then best = option end
        end
    end
    if not best then
        local option = offLevelCandidate(data)
        if option and not (ctx.dismissed and ctx.dismissed(option.quest)) then best = option end
    end
    -- Dungeon prep is worth a mention only when this zone has nothing left for you.
    if not best or best.kind ~= "route" and best.kind ~= "pickup" then ctx.dungeonNote = dungeonNote(data, ctx) end
    local notes, urgent = errands(data, ctx)
    if not best then
        if #notes == 0 then return nil end
        return { notes = notes, urgent = urgent, short = urgent, sentence = notes[1] }
    end
    best.notes, best.urgent = notes, urgent
    return best
end

-- The first core spell you are old enough for but do not know, or nil. Only
-- trusted when the spell book lookup works (it knows Smite, everyone's first spell).
function Brain.TrainerDue(level, knows)
    if not (number(level) and knows and knows("Smite")) then return nil end
    local due
    for _, spell in ipairs(CORE_SPELLS) do
        if level >= spell[1] and not knows(spell[2]) then due = spell[2] end
    end
    return due
end

local function freeBagSlots()
    local container = C_Container
    if not (container and container.GetContainerNumFreeSlots) then return nil end
    local free = 0
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local slots, family = container.GetContainerNumFreeSlots(bag)
        if issecretvalue and (issecretvalue(slots) or issecretvalue(family)) then return nil end
        -- Only general bags count: ammo pouches and soul bags hold one kind of item.
        if number(slots) and (family == 0 or family == nil) then free = free + slots end
    end
    return free
end

-- The dungeon list walks a few hundred quests, so read it at most every 15 s.
local dungeonCache
local function dungeonSummary(data)
    local now = GetTime and GetTime() or 0
    if dungeonCache and dungeonCache.level == data.level and dungeonCache.mapID == data.mapID
        and now - dungeonCache.at < 15 then return dungeonCache.list end
    local ok, list = pcall(ns.ReadDungeonChecklist, data)
    dungeonCache = { level = data.level, mapID = data.mapID, at = now, list = ok and list or nil }
    return dungeonCache.list
end
function Brain.ForgetDungeons()
    dungeonCache = nil
    if ns.ForgetZones then ns.ForgetZones() end
end

function Brain.Context(data, extra)
    local ctx = extra or {}
    local companion = ns.PriestCompanion
    local ok, prep = pcall(companion and companion.ReadPrep or function() return {} end)
    ctx.prep = ok and prep or {}
    local slotsOK, free = pcall(freeBagSlots)
    ctx.freeSlots = slotsOK and free or nil
    if ns.KnowsSpell then ctx.trainer = Brain.TrainerDue(data.level, ns.KnowsSpell) end
    if ns.ReadDungeonChecklist and ns.DungeonQuests then ctx.dungeons = dungeonSummary(data) end
    if ns.NextZones then
        local zonesOK, zones = pcall(ns.NextZones, data)
        ctx.nextZones = zonesOK and zones or nil
    end
    ctx.zoneName = ns.util and ns.util.mapName
    if ns.TravelYards then
        ctx.travel = function(location)
            local ok, yards = pcall(ns.TravelYards, data, location)
            return ok and yards or nil
        end
    end
    return ctx
end
