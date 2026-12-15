local _, ns = ...
local companion = {}
ns.PriestCompanion = companion

-- Vendor and conjured drinks whose mana-restoring use and required levels are
-- verified in the Forever item pages. Other drinks may exist.
local DRINK_LEVELS = {
    [159] = 1, [1179] = 5, [1205] = 15, [1708] = 25, [1645] = 35, [8766] = 45,
    [5350] = 1, [2288] = 5, [2136] = 15, [3772] = 25, [8077] = 35, [8078] = 45, [8079] = 55,
}
local LOW_DURABILITY = 25
local MIN_RATE_SECONDS = 120
local DUPLICATE_QUEST_SECONDS = 2

local function isSecret(value)
    return issecretvalue and issecretvalue(value)
end

local function finiteNumber(value)
    if isSecret(value) or type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
        return nil
    end
    return value
end

local function durationClock()
    local clock = GetTimePreciseSec or GetTime
    return clock and finiteNumber(clock()) or 0
end

local function readDurability()
    if not GetInventoryItemDurability then return nil, nil end
    local firstSlot, lastSlot = INVSLOT_FIRST_EQUIPPED or 1, INVSLOT_LAST_EQUIPPED or 19
    local lowest, worn = nil, 0
    for slot = firstSlot, lastSlot do
        local current, maximum = GetInventoryItemDurability(slot)
        if isSecret(current) or isSecret(maximum) then return nil, nil end
        current, maximum = finiteNumber(current), finiteNumber(maximum)
        if current and maximum and maximum > 0 then
            local percent = math.floor(math.min(1, math.max(0, current / maximum)) * 100)
            lowest = not lowest and percent or math.min(lowest, percent)
            if percent <= LOW_DURABILITY then worn = worn + 1 end
        end
    end
    return lowest, lowest and worn or nil
end

local function couldBeDrink(itemID)
    if not (C_Item and C_Item.GetItemInfoInstant) then return true end
    local _, _, _, _, _, classID = C_Item.GetItemInfoInstant(itemID)
    classID = finiteNumber(classID)
    return classID == nil or classID == 0
end

-- Any item whose use is the "Drink" spell, named by the client so it is localized.
-- Spell 430 is the drink effect of Refreshing Spring Water.
local function drinkSpellName()
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(430)
        or GetSpellInfo and GetSpellInfo(430)
    return not isSecret(name) and name or nil
end

-- Returns the level a drink needs, false for a known non-drink, nil when unknown yet.
local function drinkMinimum(itemID)
    if DRINK_LEVELS[itemID] then return DRINK_LEVELS[itemID] end
    if not C_Item then return nil end
    if not couldBeDrink(itemID) then return false end
    if C_Item.IsItemDataCachedByID and not C_Item.IsItemDataCachedByID(itemID) then
        if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
        return nil
    end
    local getSpell = C_Item.GetItemSpell or GetItemSpell
    local drink = drinkSpellName()
    if not (getSpell and drink) then return nil end
    local spell = getSpell(itemID)
    if isSecret(spell) or spell ~= drink then return false end
    local _, _, _, _, minimum = C_Item.GetItemInfo(itemID)
    return math.max(1, finiteNumber(minimum) or 1)
end

local function knownDrinkUsable(itemID, minimum, level)
    if C_Item and C_Item.GetItemInfo then
        local _, _, _, _, liveMinimum = C_Item.GetItemInfo(itemID)
        local requirement = finiteNumber(liveMinimum)
        minimum = requirement and math.max(1, requirement) or minimum
    end
    if level < minimum then return false end
    if not (C_Item and C_Item.IsUsableItem) then return true end
    local usable = C_Item.IsUsableItem(itemID)
    -- A temporary restriction may make a qualifying drink unusable now.
    -- Do not announce that this player has no drink on that basis.
    if isSecret(usable) or usable ~= true then return nil end
    return true
end

local function readDrinks()
    if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo and UnitLevel) then
        return nil, "Bag data unavailable"
    end
    local level = finiteNumber(UnitLevel("player"))
    if not level or level < 1 then return nil, "Character level unavailable" end
    local found, partial = 0, false
    local lastBag = finiteNumber(NUM_BAG_SLOTS) or 4
    for bag = 0, lastBag do
        local slots = finiteNumber(C_Container.GetContainerNumSlots(bag))
        if not slots or slots < 0 or bag == 0 and slots == 0 then
            partial = true
        else
            for slot = 1, slots do
                local entry = C_Container.GetContainerItemInfo(bag, slot)
                if isSecret(entry) then
                    partial = true
                elseif entry ~= nil then
                    local itemID, count = finiteNumber(entry.itemID), finiteNumber(entry.stackCount)
                    local minimum
                    if itemID then minimum = drinkMinimum(itemID) end
                    if minimum then
                        local usable = knownDrinkUsable(itemID, minimum, level)
                        if usable and count and count >= 1 then
                            found = found + count
                        elseif usable == nil or usable and not count then
                            partial = true
                        end
                    elseif minimum == nil then
                        partial = true
                    end
                end
            end
        end
    end
    if found == 0 and partial then return nil, "No recognized drink counted; some bag items could not be classified" end
    return found, partial and "Recognized usable drinks (minimum count)" or "Recognized usable drinks"
end

local prepCache
local PREP_EVENTS = {
    PLAYER_ENTERING_WORLD = true, PLAYER_LEVEL_UP = true, PLAYER_EQUIPMENT_CHANGED = true,
    BAG_UPDATE_DELAYED = true, UPDATE_INVENTORY_DURABILITY = true, GET_ITEM_INFO_RECEIVED = true,
    PLAYER_REGEN_DISABLED = true, PLAYER_REGEN_ENABLED = true,
}

function companion.ReadPrep()
    local now = durationClock()
    if prepCache and now - prepCache.at < 2 then return prepCache.value end
    local durabilityOK, durability, worn = pcall(readDurability)
    local waterOK, water, waterKind = pcall(readDrinks)
    local value = {
        durability = durabilityOK and durability or nil,
        worn = durabilityOK and worn or nil,
        water = waterOK and water or nil,
        waterKind = waterOK and waterKind or "Bag data unavailable",
    }
    prepCache = { at = now, value = value }
    return value
end

local session = { started = nil, xp = 0, quests = 0, levels = 0, recentQuests = {} }
local XP_EVENTS = {
    PLAYER_ENTERING_WORLD = true, PLAYER_XP_UPDATE = true, PLAYER_LEVEL_UP = true, QUEST_TURNED_IN = true,
}

local function snapshot(level, currentXP, nextXP)
    level, currentXP, nextXP = finiteNumber(level), finiteNumber(currentXP), finiteNumber(nextXP)
    if level and level >= 1 and currentXP and currentXP >= 0 and nextXP and nextXP >= 0
        and (nextXP == 0 or currentXP <= nextXP) then
        return { level = level, current = currentXP, maximum = nextXP }
    end
end

function companion.ResetSession(level, currentXP, nextXP)
    session = {
        started = durationClock(), xp = 0, quests = 0, levels = 0, recentQuests = {},
        sample = snapshot(level, currentXP, nextXP),
    }
end

local function observeXP(event, level, currentXP, nextXP, eventArg)
    local sample = snapshot(level, currentXP, nextXP)
    if not sample then return end
    local before = session.sample
    if not before then
        session.sample = sample
        return
    end
    if event == "PLAYER_LEVEL_UP" then
        local announcedLevel = finiteNumber(eventArg)
        if announcedLevel and announcedLevel > before.level then
            session.pendingLevel = announcedLevel
        end
    end
    if session.pendingLevel and sample.level < session.pendingLevel then return end

    if sample.level == before.level then
        -- A zero cap during startup can precede the first populated XP bar.
        if before.maximum == 0 and sample.maximum > 0 then
            session.sample = sample
            return
        end
        if before.maximum > 0 and sample.maximum == 0 then return end
        -- Ignore a rolled-over XP bar until the unit's level update is visible.
        if sample.current < before.current then return end
        session.xp = session.xp + sample.current - before.current
    elseif sample.level > before.level then
        if event == "PLAYER_LEVEL_UP" and sample.current == before.current and sample.maximum == before.maximum then
            return
        end
        local crossed = sample.level - before.level
        session.xp = session.xp + math.max(0, before.maximum - before.current) + sample.current
        session.levels = session.levels + crossed
        -- XP spent in any unobserved middle levels is not recoverable.
        if crossed > 1 then session.xpIncomplete = true end
        session.pendingLevel = nil
    else
        return
    end
    session.sample = sample
end

function companion.Observe(event, level, currentXP, nextXP, ...)
    if PREP_EVENTS[event] then prepCache = nil end
    if not XP_EVENTS[event] then return end
    local eventArg = ...
    if event == "PLAYER_XP_UPDATE" then
        if isSecret(eventArg) or eventArg ~= nil and eventArg ~= "player" then return end
    end
    if not session.started then
        companion.ResetSession(level, currentXP, nextXP)
    end
    if event == "QUEST_TURNED_IN" then
        local questID = finiteNumber(eventArg)
        if questID and questID > 0 then
            local now = durationClock()
            local previous = session.recentQuests[questID]
            if not previous or now - previous >= DUPLICATE_QUEST_SECONDS then
                session.recentQuests[questID] = now
                session.quests = session.quests + 1
            end
        end
    end
    observeXP(event, level, currentXP, nextXP, eventArg)
end

function companion.ReadSession()
    local seconds = session.started and math.max(0, durationClock() - session.started) or 0
    local rate = seconds >= MIN_RATE_SECONDS and session.xp > 0 and session.xp * 3600 / seconds or nil
    local sample = session.sample
    local remaining = sample and (sample.maximum - sample.current) or 0
    -- A useful ETA needs a valid level sample and enough observations for a rate.
    local eta = rate and remaining > 0 and not session.pendingLevel and not session.xpIncomplete and remaining * 3600 / rate or nil
    return {
        seconds = seconds, xp = session.xp, quests = session.quests, levels = session.levels,
        xpPerHour = rate, etaSeconds = eta, xpIncomplete = session.xpIncomplete,
    }
end
