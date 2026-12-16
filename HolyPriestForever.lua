local _, ns = ...
local companion = ns.PriestCompanion
local styles = { "Mixed", "Mostly solo", "Mostly dungeons" }
local waterTarget, repairTarget = 10, 30
local skippedStops = {}
local lastSkipped
-- Elite, raid, dungeon, heroic, 10-player raid, 25-player raid.
local groupTags = { [1] = true, [62] = true, [81] = true, [85] = true, [88] = true, [89] = true }
local wands = {
    { level = 1, id = 247789, name = "Novice's Practice Wand" },
    { level = 5, id = 11287, name = "Lesser Magic Wand" },
    { level = 13, id = 11288, name = "Greater Magic Wand" },
}

local function public(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

local function plain(value)
    return type(value) == "string" and value:gsub("[\r\n\t]", " ") or ""
end

local function styleIndex()
    return type(HolyPriestForeverStyle) == "number" and styles[HolyPriestForeverStyle] and HolyPriestForeverStyle or 1
end

local function equippedWand()
    if not GetInventoryItemID then return "Unknown" end
    for _, slot in ipairs({ 18, 16 }) do
        local raw = GetInventoryItemID("player", slot)
        if issecretvalue and issecretvalue(raw) then return "Unknown" end
        if raw then
            for _, wand in ipairs(wands) do
                if raw == wand.id then return wand.name end
            end
            if C_Item and C_Item.GetItemInfoInstant then
                local _, _, _, _, _, classID, subclassID = C_Item.GetItemInfoInstant(raw)
                if public(classID) == 2 and public(subclassID) == 19 then return "Other wand" end
            end
            if slot == 18 then return "Unknown" end
        end
    end
    return "None"
end

local function profession(id)
    local lookup = C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID
    local info = lookup and public(lookup(id))
    local rank = info and public(info.rank)
    if type(rank) == "number" and rank > 0 then return "Learned", rank, public(info.maxRank) end
    -- A missing skill line can mean it is currently unavailable to the addon.
    return "Unknown"
end

local function readObjectives(id)
    local values = id and C_QuestLog.GetQuestObjectives and public(C_QuestLog.GetQuestObjectives(id))
    local objectives = {}
    for _, raw in ipairs(values or {}) do
        local objective = public(raw)
        local text = objective and plain(public(objective.text))
        if text and text ~= "" then
            local required, fulfilled = public(objective.numRequired), public(objective.numFulfilled)
            local left = type(required) == "number" and type(fulfilled) == "number"
                and fulfilled > 0 and required > fulfilled and required - fulfilled or nil
            objectives[#objectives + 1] = { text = text, done = public(objective.finished) == true, left = left }
        end
    end
    return objectives
end

local function mapName(id)
    local info = id and C_Map and C_Map.GetMapInfo and public(C_Map.GetMapInfo(id))
    return info and plain(public(info.name)) or ""
end

local function validPosition(x, y)
    return type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1
end

local function playerMap()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local mapID = public(C_Map.GetBestMapForUnit("player"))
    if type(mapID) ~= "number" or mapID <= 0 then return nil end
    local width, height
    if C_Map.GetMapWorldSize then
        local ok, mapWidth, mapHeight = pcall(C_Map.GetMapWorldSize, mapID)
        if ok then width, height = public(mapWidth), public(mapHeight) end
    end
    local position = C_Map.GetPlayerMapPosition and public(C_Map.GetPlayerMapPosition(mapID, "player"))
    if position then
        local x, y = position:GetXY()
        x, y = public(x), public(y)
        if validPosition(x, y) then return mapID, x, y, width, height end
    end
    return mapID, nil, nil, width, height
end

local function pinsOnMap(mapID, pinsByMap)
    if pinsByMap[mapID] then return pinsByMap[mapID] end
    local pins = {}
    if C_QuestLog.GetQuestsOnMap then
        for _, raw in ipairs(public(C_QuestLog.GetQuestsOnMap(mapID)) or {}) do
            local pin = public(raw)
            if pin then
                local questID, pinX, pinY = public(pin.questID), public(pin.x), public(pin.y)
                if type(questID) == "number" and validPosition(pinX, pinY) then pins[questID] = { pinX, pinY } end
            end
        end
    end
    pinsByMap[mapID] = pins
    return pins
end

local function questLocation(id, pinsByMap, currentMapID, ready)
    if type(id) ~= "number" or id <= 0 then return nil end
    local handIn = ready and ns.QuestTurnIns[id]
    if handIn then
        local npc, mapID, x, y = unpack(handIn)
        return { mapID = mapID, name = mapName(mapID), x = x, y = y, handIn = npc }
    end
    local mapID, x, y
    if C_QuestLog.GetNextWaypoint then
        mapID, x, y = C_QuestLog.GetNextWaypoint(id)
        mapID, x, y = public(mapID), public(x), public(y)
    end
    if type(mapID) ~= "number" or mapID <= 0 then
        mapID = GetQuestUiMapID and public(GetQuestUiMapID(id))
        x, y = nil, nil
    end
    if type(mapID) ~= "number" or mapID <= 0 then
        local pin = currentMapID and pinsOnMap(currentMapID, pinsByMap)[id]
        if not pin then return nil end
        mapID, x, y = currentMapID, pin[1], pin[2]
    elseif not validPosition(x, y) then
        local pin = pinsOnMap(mapID, pinsByMap)[id]
        if pin then x, y = pin[1], pin[2] end
    end
    return { mapID = mapID, name = mapName(mapID), x = validPosition(x, y) and x or nil,
        y = validPosition(x, y) and y or nil }
end

local function readQuests(zone, currentMapID, playerLevel)
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return nil end
    local shown, total = C_QuestLog.GetNumQuestLogEntries()
    shown = public(shown)
    if type(shown) ~= "number" then return nil end
    local ready, active, header, pinsByMap = {}, {}, "", {}
    for index = 1, shown do
        local info = public(C_QuestLog.GetInfo(index))
        local title = info and plain(public(info.title))
        if title and public(info.isHeader) then
            header = title
        elseif title and title ~= "" and not public(info.isHidden) then
            local id = public(info.questID)
            local complete = id and C_QuestLog.IsComplete and public(C_QuestLog.IsComplete(id))
            local entries = complete and ready or active
            local ok, objectives = pcall(readObjectives, id)
            local found, location = pcall(questLocation, id, pinsByMap, currentMapID, complete == true)
            local questLevel = public(info.level)
            local groupSize = public(info.suggestedGroup)
            local tag
            if id and C_QuestLog.GetQuestTagInfo then
                local tagOK, value = pcall(C_QuestLog.GetQuestTagInfo, id)
                tag = tagOK and public(value)
            end
            local pending = 0
            for _, objective in ipairs(ok and objectives or {}) do
                if not objective.done then pending = pending + 1 end
            end
            local okTrivial, isTrivial = false, nil
            if id and C_QuestLog.IsQuestTrivial then okTrivial, isTrivial = pcall(C_QuestLog.IsQuestTrivial, id) end
            local trivial = okTrivial and public(isTrivial) == true
                or type(questLevel) == "number" and questLevel > 0 and playerLevel - questLevel >= 10
            entries[#entries + 1] = { id = id, location = found and location or nil, title = title, zone = header,
                ready = complete == true, trivial = trivial, currentZone = zone ~= "" and zone == header,
                level = questLevel, groupQuest = type(groupSize) == "number" and groupSize > 1
                    or tag and (groupTags[public(tag.tagID)] or public(tag.isElite) == true),
                finalObjective = ok and #objectives > 1 and pending == 1,
                objectives = ok and objectives or {} }
        end
    end
    local function localFirst(entries)
        local ordered = {}
        for _, entry in ipairs(entries) do
            if entry.currentZone then ordered[#ordered + 1] = entry end
        end
        for _, entry in ipairs(entries) do
            if not entry.currentZone then ordered[#ordered + 1] = entry end
        end
        return ordered
    end
    return { ready = localFirst(ready), active = localFirst(active), total = public(total) }
end

local questCache
local function questSnapshot(zone, mapID, level)
    if questCache and questCache.zone == zone and questCache.mapID == mapID and questCache.level == level then
        return questCache.quests
    end
    local ok, quests = pcall(readQuests, zone, mapID, level)
    if ok and quests then
        questCache = { zone = zone, mapID = mapID, level = level, quests = quests }
        return quests
    end
end

local function snapshot(includeQuests, includePrep)
    local level = public(UnitLevel("player"))
    local _, class = UnitClass("player")
    if type(level) ~= "number" or level < 1 or public(class) ~= "PRIEST" then return nil end
    local tailoring, tailoringRank, enchanting, enchantingRank, wand
    if includePrep then
        tailoring, tailoringRank = profession(197)
        enchanting, enchantingRank = profession(333)
        wand = equippedWand()
    end
    local place = plain(public(GetZoneText()))
    local hasMap, mapID, x, y, width, height = pcall(playerMap)
    -- Forever's GetZoneText names the building or area you stand in ("Lakeshire Inn"),
    -- while quest log headers use the zone ("Redridge Mountains"). Match on the map name.
    local zone = hasMap and mapID and mapName(mapID) or ""
    if zone == "" then zone = place end
    local xp = UnitXP and public(UnitXP("player"))
    local xpMax = UnitXPMax and public(UnitXPMax("player"))
    return {
        level = level, style = styles[styleIndex()], zone = zone, place = place,
        grouped = IsInGroup and public(IsInGroup()) == true, skipped = skippedStops,
        mapID = hasMap and mapID or nil, x = hasMap and x or nil, y = hasMap and y or nil,
        mapWidth = hasMap and width or nil, mapHeight = hasMap and height or nil,
        xp = type(xp) == "number" and type(xpMax) == "number" and xpMax > 0 and math.min(1, math.max(0, xp / xpMax)) or nil,
        faction = plain(public(UnitFactionGroup("player"))), wand = wand,
        tailoring = tailoring, tailoringRank = tailoringRank,
        enchanting = enchanting, enchantingRank = enchantingRank,
        quests = includeQuests and questSnapshot(zone, hasMap and mapID or nil, level) or nil,
    }
end

local function wandTip(data)
    local target = wands[1]
    for _, wand in ipairs(wands) do
        if data.level >= wand.level then target = wand end
    end
    if data.wand == target.name then
        return target.name .. " meets the guide's early benchmark. Compare later wands by DPS."
    end
    if data.wand == "Other wand" or data.wand == "Unknown" then
        return "Check your equipped wand's DPS against " .. target.name .. "."
    end
    return "Aim for " .. target.name .. ". Compare the finished price with the cost of crafting it."
end

-- Dungeon and training advice follows the Wowhead Holy Priest leveling guide (see AGENTS.md).
local function knowsSpellName(name)
    local find = C_SpellBook and C_SpellBook.FindSpellBookSlotForSpell
    if not find then return false end
    local ok, slot = pcall(find, name, false, true, false, false)
    slot = ok and public(slot)
    return type(slot) == "number" and slot > 0
end
ns.KnowsSpell = knowsSpellName

local function healingTip(data)
    local heal = data.level < 16 and "Lesser Heal" or "Heal"
    local tip = "Buy more water than you think you need; you will drink between pulls."
    if data.level >= 6 then tip = tip .. " Shield the tank before the pull." end
    if data.level >= 8 then tip = tip .. " Keep Renew on the tank." end
    tip = tip .. " Use " .. heal .. " as your efficient heal."
    if data.level >= 20 then tip = tip .. " Use Flash Heal when someone drops." end
    return tip
end

local function tankHealingNotes(level)
    local rows = {}
    -- Each row shows the spell's own icon from the game, so no icon is chosen here.
    local function row(spell, text)
        local icon
        if C_Spell and C_Spell.GetSpellTexture then
            local ok, texture = pcall(C_Spell.GetSpellTexture, spell)
            icon = ok and public(texture) or nil
        end
        local prefix = type(icon) == "number" and ("|T%d:16:16|t  "):format(icon) or ""
        rows[#rows + 1] = prefix .. spell .. " · " .. text
    end
    if level >= 6 then row("Power Word: Shield", "Precast on the tank; rage still builds.") end
    if level >= 8 then row("Renew", "Keep it on the tank.") end
    row(level < 16 and "Lesser Heal" or "Heal", "Your efficient heal.")
    if level >= 20 then row("Flash Heal", "When someone drops.") end
    if knowsSpellName("Binding Heal") then row("Binding Heal", "Heals you and the tank on the same cast.") end
    if level >= 40 then row("Greater Heal", "A large heal when you have time to cast.") end
    if level >= 18 then row("Dispel Magic", "Magic debuffs will not fall off on their own.") end
    if level >= 14 then row(level >= 32 and "Abolish Disease" or "Cure Disease", "Clears diseases.") end
    return table.concat(rows, "\n")
end

local function talentTip(data)
    if data.level >= 60 then
        return "Respec into the Wowhead Dungeon build: Inner Focus, Penance and Wand Specialization in Discipline, the rest in Holy."
    end
    local start = data.style == "Mostly dungeons" and "Skip Wand Specialization and put every point into Holy"
        or "Take Wand Specialization first while you quest alone, then go into Holy"
    return start .. " up to Prayer of Mending. After that, Inner Focus and Meditation in Discipline."
end

local function card(label, title, detail, accent, quest)
    if quest and quest.location then
        local place = quest.location
        local area = place.name or ""
        local destination = area ~= "" and (quest.ready and "Turn in at " .. area or area)
        if place.x then
            detail = detail .. "\n" .. (destination or "Map coordinates") .. " · " .. ("%.1f, %.1f"):format(place.x * 100, place.y * 100)
        elseif destination then
            detail = detail .. "\n" .. (quest.ready and destination or "Map area: " .. destination)
        end
    elseif quest then
        detail = detail .. "\nWoW has not provided a map location."
    end
    return { label = label, title = title, detail = detail, accent = accent, quest = quest }
end

local function trainingMilestone(level)
    -- The guide's mandatory training table.
    local milestones = {
        {4, "Shadow Word: Pain", "Part of your solo opener."},
        {6, "Power Word: Shield", "Cast before a pull. It stops melee pushback so your opener finishes."},
        {8, "Renew and Fade", "Renew is a heal over time for the tank. Fade drops threat for a short time."},
        {10, "Mind Blast", "Your solo opener."},
        {12, "Inner Fire", "Keep it up, like Power Word: Fortitude."},
        {14, "Cure Disease", "Clears diseases until Abolish Disease at 32."},
        {16, "Heal", "Your efficient heal for dungeons."},
        {18, "Dispel Magic", "Magic debuffs will not fall off on their own."},
        {20, "Flash Heal, Holy Fire and Fear Ward", "Flash Heal for when someone drops. Holy Fire can open a solo pull."},
        {30, "Prayer of Healing and Divine Spirit", "Prayer of Healing for the pull where the whole group is low. Divine Spirit is now trained by every Priest."},
        {32, "Abolish Disease", "Replaces Cure Disease."},
        {40, "Greater Heal", "A large heal for when you have time to cast."},
    }
    for _, milestone in ipairs(milestones) do
        if level < milestone[1] then
            return card("Next trainer milestone", "Level " .. milestone[1] .. " · " .. milestone[2], milestone[3], "copper")
        end
    end
    return card("Trainer", "Keep your core spells current",
        "Train new ranks of Heal, Flash Heal, Renew and Power Word: Shield. While questing, keep Shadow Word: Pain and Mind Blast current too.", "copper")
end

local function prepSnapshot()
    local ok, prep = pcall(companion.ReadPrep)
    return ok and prep or {}
end

local function prepErrands(prep)
    local errands = {}
    if prep.durability and prep.durability <= repairTarget then errands[#errands + 1] = "Repair your gear" end
    if prep.water and prep.water < waterTarget then errands[#errands + 1] = "Check your drinking water stock" end
    return errands
end

local function pickupCard(quest)
    if quest.pickups then
        local titles = {}
        for _, pickup in ipairs(quest.pickups) do titles[#titles + 1] = pickup.title end
        local preview = table.concat(titles, "\n", 1, math.min(3, #titles))
        local entry = card(("%d quests available"):format(#titles), quest.starter, preview, "mint", quest)
        if #titles > 3 then
            entry.pickupCount = #titles
            entry.expandedDetail = table.concat(titles, "\n") .. entry.detail:sub(#preview + 1)
        end
        return entry
    end
    local detail = quest.level and ("Level %d. Pick up this quest nearby."):format(quest.level)
        or "Pick up this quest nearby."
    if quest.starter then detail = detail .. "\nQuest giver: " .. quest.starter end
    return card("Pick up nearby", quest.title, detail, "mint", quest)
end

local talentRecommendation, talentDirty = nil, true
local refreshAmbient, refreshTravelCue

local function currentTalent()
    if talentDirty and not (InCombatLockdown and InCombatLockdown()) then
        talentRecommendation = ns.GetTalentRecommendation(public(UnitLevel("player")), styles[styleIndex()])
        talentDirty = false
    end
    return talentRecommendation
end

-- Opens the talent panel. Never through RunBinding: WoW blocks it for add-ons.
-- Modern clients open the talents tab of the spells panel (PlayerSpellsUtil);
-- older ones have ToggleTalentFrame. If neither works, name the key to press.
local function openTalents()
    if InCombatLockdown and InCombatLockdown() then return end
    if PlayerSpellsFrame and PlayerSpellsFrame:IsShown() then return true end
    local util = PlayerSpellsUtil
    if util and util.OpenToClassTalentsTab then
        pcall(util.OpenToClassTalentsTab)
        if PlayerSpellsFrame and PlayerSpellsFrame:IsShown() then return true end
    end
    if ToggleTalentFrame and pcall(ToggleTalentFrame) then return true end
    local key = GetBindingKey and public(GetBindingKey("TOGGLETALENTS"))
    if DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("Holy Priest: " .. (type(key) == "string"
            and ("Press %s to open your talents."):format(GetBindingText and GetBindingText(key) or key)
            or "Open your talents from the menu bar."))
    end
    return false
end

local function talentCard(data)
    local talent = data.talent
    local progress = talent and ("%s: %d/%d ranks matched."):format(talent.buildName, talent.matched, talent.target)
    if talent and talent.outside > 0 then
        progress = progress .. (" %d outside the build."):format(talent.outside)
    end
    if talent and talent.name then
        local rank = talent.maxRanks and ("%d/%d"):format(talent.rank, talent.maxRanks) or tostring(talent.rank)
        local points = ("%d unspent talent %s"):format(talent.points, talent.points == 1 and "point" or "points")
        local icon = talent.icon or "Interface\\AddOns\\HolyPriestForever\\PriestIcon"
        local entry = card("Training / " .. points, ("|T%s:22:22|t  %s / %s %s"):format(icon, talent.tree, talent.name, rank),
            talent.reason .. "\n" .. progress, "copper")
        entry.action, entry.actionLabel = openTalents, "Open talents"
        return entry
    end
    if talent and talent.points > 0 then
        return card("Talents", "No matching rank currently available", progress, "copper")
    end
    if talent then
        -- The title already names the build; the detail only gives the count.
        return card("Talents", talent.buildName, (progress:gsub("^[^:]+: ", ""):gsub("^%l", string.upper)), "amber")
    end
    return card("Talents", "Holy leveling build", talentTip(data), "amber")
end

local function overview(data, route)
    local function firstRecommended(list)
        for _, quest in ipairs(list) do if ns.QuestFitsRoute(data, quest, quest.ready) then return quest end end
    end
    local ready = data.quests and firstRecommended(data.quests.ready)
    local active = data.quests and firstRecommended(data.quests.active)
    local errands = prepErrands(data.prep)
    local localStop = route.mode ~= "log" and route.stops[1]
    local nextMove
    if localStop and data.style ~= "Mostly dungeons" then
        local quest = localStop.quest
        local detail = localStop.ready and "Hand in this quest for its reward." or "Check your remaining objectives."
        if not localStop.ready then
            for _, objective in ipairs(quest.objectives) do
                if not objective.done then detail = objective.text; break end
            end
        end
        nextMove = card(localStop.ready and "Next move / Turn-in ready" or "Next move / Nearby objective",
            quest.title, detail, "mint", quest)
    elseif ready and ready.currentZone then
        nextMove = card("Next move / Turn-in ready", ready.title, "This quest is ready to hand in.", "mint", ready)
    elseif data.style == "Mostly dungeons" then
        nextMove = card("Next move / Dungeon prep", errands[1] or "Check your dungeon kit", healingTip(data), "copper")
    elseif data.wand == "None" or data.wand == wands[1].name and data.level >= 5 or data.wand == wands[2].name and data.level >= 13 then
        nextMove = card("Next move / Gear", "Check your wand upgrade", wandTip(data), "copper")
    elseif active and active.currentZone then
        local objective
        for _, item in ipairs(active.objectives) do
            if not item.done then objective = item.text; break end
        end
        nextMove = card("Next move / Current-zone quest", active.title, objective or "Open your quest log for the remaining objectives.", "mint", active)
    elseif data.pickup then
        nextMove = pickupCard(data.pickup)
    elseif ready then
        nextMove = card("Next move / Turn-in ready", ready.title, "This quest is ready to hand in.", "mint", ready)
    else
        nextMove = card("Next move / Gear", "Check your wand", wandTip(data), "copper")
    end
    local cards = { nextMove }
    if data.talent and data.talent.points > 0 then table.insert(cards, 1, talentCard(data)) end
    local origin = nextMove.quest and nextMove.quest.location
    if origin and origin.x and data.quests then
        local nearest, best = nil, math.huge
        local scaled = data.mapWidth and data.mapWidth > 0 and data.mapHeight and data.mapHeight > 0
            and data.mapID == origin.mapID
        for _, quest in ipairs(data.quests.active) do
            local place = quest.location
            if quest ~= nextMove.quest and ns.QuestFitsRoute(data, quest, false)
                and place and place.mapID == origin.mapID and place.x then
                local dx = (place.x - origin.x) * (scaled and data.mapWidth or 1)
                local dy = (place.y - origin.y) * (scaled and data.mapHeight or 1)
                local distance = dx * dx + dy * dy
                if distance < best and distance <= (scaled and 200 or .045) ^ 2 then
                    nearest, best = quest, distance
                end
            end
        end
        if nearest then
            local detail = "This objective is near your suggested stop on the map."
            for _, objective in ipairs(nearest.objectives) do
                if not objective.done then detail = objective.text; break end
            end
            cards[#cards + 1] = card("Before leaving the zone / Nearby objective", nearest.title, detail, "amber", nearest)
        end
    end
    if #errands > 0 and nextMove.quest then
        cards[#cards + 1] = card("Next town visit", "Combine these errands", table.concat(errands, ". ") .. ".", "copper")
    end
    cards[#cards + 1] = trainingMilestone(data.level)
    return cards
end

local function questCards(quests)
    if not quests then
        return { card("Quest log", "Quest data unavailable", "Open the in-game quest log to check progress.", "amber") }
    end
    local cards = {}
    for _, info in ipairs({ { title = "Ready to turn in", accent = "mint", items = quests.ready },
        { title = "In progress", accent = "amber", items = quests.active } }) do
        for _, quest in ipairs(info.items) do
            local details = {}
            for _, objective in ipairs(quest.objectives) do
                details[#details + 1] = (objective.done and "Done  " or "To do  ") .. objective.text
            end
            if #details == 0 then
                details[1] = quest.ready and "Ready to hand in." or "Open the quest log for details."
            end
            local label = info.title .. (not quest.ready and quest.zone ~= "" and (" / " .. quest.zone) or "")
            if quest.trivial then label = label .. " / Low level" end
            cards[#cards + 1] = card(label, quest.title, table.concat(details, "\n"), info.accent, quest)
        end
    end
    if #cards == 0 or quests.total and quests.total > #cards then
        cards[#cards + 1] = card("Quest log", #cards == 0 and "No readable quests" or "More quests in your log", "Expand collapsed categories in the game quest log to see more here.", "amber")
    end
    return cards
end

local function stopDetail(stop, showRemaining)
    if stop.quest.pickup then
        return stop.quest.starter and ("Speak to " .. stop.quest.starter .. ".") or "Visit the quest giver at the map marker."
    end
    if stop.ready then return "Hand in this quest for its reward." end
    for _, objective in ipairs(stop.quest.objectives) do
        if not objective.done then
            if showRemaining and objective.left then
                -- Keep the game's localized action when replacing its quantity counter.
                local action = objective.text:gsub("^%d+%s*/%s*%d+%s+", ""):gsub("[:%s]+%d+%s*/%s*%d+$", "")
                return ("%s · %d left"):format(action, objective.left)
            end
            return objective.text
        end
    end
    return "Check the quest log for the remaining objectives."
end

local function pickupIsCloser(data, stop)
    local pickup = data.pickup
    local location = pickup and pickup.location
    local distance = stop and stop.distance
    if not (pickup and pickup.level and location and type(distance) == "number" and not stop.ready
        and validPosition(data.x, data.y)) then return false end
    local x = (location.x - data.x) * data.mapWidth
    local y = (location.y - data.y) * data.mapHeight
    return x * x + y * y < math.min(200, distance * .5) ^ 2
end

local routeUI = {}
-- The next stop in another zone, hand-ins first.
function ns.ElsewhereStop(data)
    for _, list in ipairs({ data.quests.ready, data.quests.active }) do
        for _, quest in ipairs(list) do
            if not quest.currentZone and quest.location and not skippedStops[quest.id]
                and ns.QuestFitsRoute(data, quest, quest.ready) then
                return quest
            end
        end
    end
end

local function routeCards(data, route)
    if not data.quests then
        return { card("Quest route", "Quest data unavailable", "Open the game quest log to check your progress.", "amber") }
    end
    if #route.stops == 0 and not data.pickup then
        local quest = ns.ElsewhereStop(data)
        if quest then
            return {
                card("Quest route", "No stops in this zone", "Your next stop is in another zone.", "amber"),
                card(quest.ready and "Next stop / Turn in" or "Next stop / Work on objective",
                    quest.title, stopDetail({ quest = quest, ready = quest.ready }, true), "mint", quest),
            }
        end
        -- Say why nothing is suggested: the route only uses quests in your level
        -- range, solo-friendly, with a known location.
        -- Count what the log holds instead, so the card says what to do next.
        local dungeon, high, low, noSpot = 0, 0, 0, 0
        for _, quest in ipairs(data.quests.active or {}) do
            local gap = type(quest.level) == "number" and type(data.level) == "number" and quest.level - data.level or 0
            if (ns.DungeonOf and ns.DungeonOf(quest.id)) or quest.groupQuest then dungeon = dungeon + 1
            elseif gap > 2 then high = high + 1
            elseif quest.trivial or gap < -5 then low = low + 1
            elseif not quest.location then noSpot = noSpot + 1 end
        end
        local parts = {}
        local function count(n, one, many) if n > 0 then parts[#parts + 1] = n .. " " .. (n == 1 and one or many) end end
        count(dungeon, "dungeon or group quest", "dungeon or group quests")
        count(high, "too high for now", "too high for now")
        count(low, "below your level", "below your level")
        count(noSpot, "without a map spot", "without a map spot")
        local why = #parts > 0 and ("Nothing to solo right now. In your log: " .. table.concat(parts, ", ") .. ".")
            or "Your log has no quest to work on."
        local zones = {
            Alliance = { {10, "Westfall, Loch Modan or Darkshore"}, {18, "Redridge Mountains or Darkshore"},
                {22, "Duskwood, Wetlands or Ashenvale"}, {30, "Stranglethorn Vale, Arathi Highlands or Desolace"},
                {40, "Tanaris, Feralas or The Hinterlands"}, {50, "Un'Goro Crater, Felwood or Western Plaguelands"} },
            Horde = { {10, "The Barrens or Silverpine Forest"}, {18, "Stonetalon Mountains or Hillsbrad Foothills"},
                {22, "Ashenvale, Hillsbrad Foothills or Thousand Needles"}, {30, "Stranglethorn Vale, Arathi Highlands or Desolace"},
                {40, "Tanaris, Feralas or The Hinterlands"}, {50, "Un'Goro Crater, Felwood or Western Plaguelands"} },
        }
        local where
        for _, row in ipairs(zones[data.faction] or {}) do
            if type(data.level) == "number" and data.level >= row[1] then where = row[2] end
        end
        if where then why = why .. "\nPick up new quests in " .. where .. "." end
        if dungeon > 0 then why = why .. "\nOr run a dungeon: " .. dungeon .. (dungeon == 1 and " quest waits" or " quests wait") .. " there." end
        if next(skippedStops) then
            local empty = card("Quest route", "No suggested stop", why .. "\nRestore skipped stops to consider them again.", "amber")
            empty.routeEmpty = true
            return {empty}
        end
        local empty = card("Quest route", "No suggested stop", why, "amber")
        if dungeon > 0 or where then
            empty.actionLabel = "Dungeon quests"
            empty.action = function() if ns.OpenDungeonChecklist then ns.OpenDungeonChecklist() end end
        end
        return { empty }
    end

    local cards = {}
    for index, stop in ipairs(route.stops) do
        local place = stop.quest.location
        local detail = stop.ready and place and place.handIn and ("Speak to " .. place.handIn .. ".") or stopDetail(stop)
        if stop.distance then
            detail = detail .. ("\nAbout %d yd straight-line %s."):format(math.floor(stop.distance + .5), index == 1 and "from you" or "from the previous stop")
        end
        local entry = card(nil, stop.quest.title, detail, "amber", stop.quest)
        local reason = stop.reason
        if not reason then
            if route.total == 1 and not data.pickup then
                reason = "Only matching stop in your quest log for this zone."
            elseif route.mode == "log" then
                reason = "Following the order in your quest log."
            elseif stop.ready then
                reason = "Ready to hand in here."
            elseif stop.quest.finalObjective then
                reason = "Only one objective left."
            end
        end
        if reason then entry.detail = entry.detail .. "\nWhy: " .. reason end
        cards[#cards + 1] = entry
    end
    if data.pickup then
        local entry = pickupCard(data.pickup)
        local first = pickupIsCloser(data, route.stops[1]) or #cards == 0
        local reason = first and #cards > 0 and "This quest giver is much closer than the next objective."
            or "A nearby quest giver has an available quest."
        entry.detail = entry.detail .. "\nWhy: " .. reason
        if entry.expandedDetail then entry.expandedDetail = entry.expandedDetail .. "\nWhy: " .. reason end
        table.insert(cards, first and 1 or #cards + 1, entry)
    end
    -- The guide's pick leads the list, with the guide's own reason, so the journal
    -- and the arrow always agree on the next stop.
    local pick = HolyPriestForeverAutoTrack and ns.TripIsAuto() and ns.brainPick
    local chosen = pick and pick.quest
    if chosen then
        for i, entry in ipairs(cards) do
            local quest = entry.quest
            if quest.id == chosen.id and (quest.pickup and true or false) == (chosen.pickup and true or false) then
                local function why(text)
                    if not text then return nil end
                    local out, found = text:gsub("\nWhy: [^\n]*$", function() return "\nWhy: " .. pick.sentence end)
                    return found > 0 and out or out .. "\nWhy: " .. pick.sentence
                end
                entry.detail, entry.expandedDetail = why(entry.detail), why(entry.expandedDetail)
                table.insert(cards, 1, table.remove(cards, i))
                break
            end
        end
    end
    for i, entry in ipairs(cards) do
        local quest = entry.quest
        entry.routeStop = true
        entry.label = (i == 1 and "Next stop" or "Stop " .. i) .. " / " ..
            (quest.pickup and "Pick up" or quest.ready and "Turn in" or "Work on objective")
        if type(quest.level) == "number" and quest.level > 0 then
            entry.label = entry.label .. ("  ·  Level %d"):format(quest.level)
        end
        entry.accent = i == 1 and "mint" or "amber"
    end
    -- With the guide on, errands it noticed (repair, bags, trainer) close the first card.
    local pick = HolyPriestForeverAutoTrack and ns.TripIsAuto() and ns.brainPick
    if pick and cards[1] and pick.notes and #pick.notes > 0 then
        local extra = "\n" .. table.concat(pick.notes, "\n")
        cards[1].detail = cards[1].detail .. extra
        if cards[1].expandedDetail then cards[1].expandedDetail = cards[1].expandedDetail .. extra end
    end
    return cards
end

local function prepCards(data)
    local prep = data.prep
    local waterTitle, waterNote, waterAccent = "Check your water", "The add-on could not confirm your usable drinks. Check your bags before heading in.", "amber"
    if prep.water then
        waterTitle = ("%d usable %s detected"):format(prep.water, prep.water == 1 and "drink" or "drinks")
        waterNote = prep.water < waterTarget and ("Check your bags and aim for at least %d drinks for a dungeon."):format(waterTarget) or "You have a starter stack. Bring extra for long runs."
        waterAccent = prep.water < waterTarget and "copper" or "mint"
    end
    -- Only explain the count when it is incomplete or missing; a full count speaks for itself.
    if prep.waterKind and prep.waterKind ~= "Recognized usable drinks" then
        waterNote = waterNote .. "\n" .. prep.waterKind
    end
    local gearTitle, gearNote, gearAccent = "Check gear durability", "WoW did not provide a durability reading.", "amber"
    if prep.durability then
        gearTitle = ("Weakest equipped item: %d%%"):format(prep.durability)
        gearNote = prep.durability <= repairTarget and "Repair before the next dungeon." or "Your equipped gear is above the repair reminder threshold."
        gearAccent = prep.durability <= repairTarget and "copper" or "mint"
    end
    local trades = "Tailoring for cloth upgrades. Enchanting for wand crafts."
    if data.tailoringRank then trades = trades .. "\nTailoring: " .. data.tailoringRank end
    if data.enchantingRank then trades = trades .. "\nEnchanting: " .. data.enchantingRank end
    return {
        card("Drinks", waterTitle, waterNote, waterAccent),
        card("Durability", gearTitle, gearNote, gearAccent),
        card("Dungeon prep", "Tank healing", tankHealingNotes(data.level), "amber"),
        trainingMilestone(data.level),
        card("Wand", data.wand == "Unknown" and "Check your equipped wand" or data.wand == "None" and "No wand equipped" or data.wand, wandTip(data), "copper"),
        talentCard(data),
        card("Professions", "Tailoring and Enchanting", trades, "mint"),
        (function()
            local title, detail = ns.QuestDataStatus()
            return card("Quest data", title, detail, "mint")
        end)(),
    }
end

local function duration(seconds)
    local minutes = math.max(0, math.floor(seconds / 60))
    if minutes < 1 then return "Less than a minute" end
    if minutes < 60 then return minutes .. " min" end
    return ("%d hr %d min"):format(math.floor(minutes / 60), minutes % 60)
end

local resetSession
local function sessionCards()
    local session = companion.ReadSession()
    local pace = session.xpPerHour and ("%d XP per hour"):format(math.floor(session.xpPerHour + .5)) or "Collecting XP data"
    local eta = session.etaSeconds and ("About %s to the next level at this pace."):format(duration(session.etaSeconds):lower()) or "The estimate appears after enough time and XP gain."
    if session.xpIncomplete then eta = "Part of this session’s XP was unavailable. Use /holy reset to start a fresh estimate." end
    local summary = ("%d %s turned in · %d %s gained · %s tracked"):format(session.quests,
        session.quests == 1 and "quest" or "quests", session.levels, session.levels == 1 and "level" or "levels", duration(session.seconds):lower())
    if session.xpPerHour then summary = summary .. "\n" .. pace end
    if session.etaSeconds or session.xpIncomplete then summary = summary .. "\n" .. eta end
    local reviewTitle, reviewDetail, hasHistory = ns.ReadRotationReview()
    if not hasHistory then summary = summary .. "\n" .. reviewTitle end
    local stats = card("This session", ("%d XP recorded"):format(session.xp), summary, "mint")
    stats.action, stats.actionLabel = resetSession, "Reset session"
    if hasHistory then return {card("Combat review", reviewTitle, reviewDetail, "copper"), stats} end
    return {stats}
end

local function exportText(data)
    local lines = {
        "WOWFOREVER_PROFILE v1", "Level: " .. data.level, "Playstyle: " .. data.style,
        "Zone: " .. data.zone, "Faction: " .. data.faction, "Equipped wand: " .. data.wand,
        "Tailoring: " .. data.tailoring, "Enchanting: " .. data.enchanting,
    }
    local nextStop = ns.BuildSmartRoute(data, 1).stops[1]
    if nextStop then lines[#lines + 1] = "Next stop: " .. nextStop.quest.title end
    if data.prep.water then lines[#lines + 1] = "Drinks detected: " .. data.prep.water end
    if data.prep.durability then lines[#lines + 1] = "Lowest durability: " .. data.prep.durability end
    if data.quests then
        for i = 1, math.min(5, #data.quests.ready) do
            lines[#lines + 1] = "Ready: " .. data.quests.ready[i].title
        end
        for i = 1, math.min(5, #data.quests.active) do
            local quest = data.quests.active[i]
            lines[#lines + 1] = "Active: " .. quest.title
            for _, objective in ipairs(quest.objectives) do
                if not objective.done then lines[#lines + 1] = "Objective: " .. objective.text; break end
            end
        end
    end
    return table.concat(lines, "\n")
end

-- One palette for every surface. Accent names say what the colour means:
-- mint marks quests you can act on now, amber is neutral guidance, copper is
-- preparation and training advice. Panel borders share one colour.
local colors = {
    white = {0.99, 0.94, 0.82, 1}, muted = {0.81, 0.75, 0.64, 1},
    mint = {0.63, 0.84, 0.42, 1}, amber = {0.94, 0.77, 0.40, 1},
    copper = {0.97, 0.66, 0.36, 1}, border = {0.88, 0.65, 0.34, 1},
}

-- Inline colour code for a palette entry, so text tints cannot drift from it.
local function tint(color, value)
    local function channel(fraction) return math.floor(fraction * 255 + .5) end
    return ("|cff%02x%02x%02x%s|r"):format(channel(color[1]), channel(color[2]), channel(color[3]), value)
end

local frame = CreateFrame("Frame", "HolyPriestForeverPanel", UIParent, "BackdropTemplate")
frame:SetSize(492, 510)
frame:SetPoint("TOP", UIParent, "CENTER", 0, 255)
frame:SetClampRectInsets(0, 45, 0, 0)
frame:SetFrameStrata("DIALOG")
frame:SetClampedToScreen(true)
frame:SetMovable(true)
frame:EnableMouse(true)
frame:RegisterForDrag("LeftButton")
frame:SetScript("OnDragStart", frame.StartMoving)
frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local left, top = self:GetLeft(), self:GetTop()
    if left and top then
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    end
end)
local dialogBackdrop = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 12,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
}
frame:SetBackdrop({
    bgFile = dialogBackdrop.bgFile, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 16, insets = dialogBackdrop.insets,
})
frame:SetBackdropColor(0.72, 0.74, 0.77, 1)
frame:SetBackdropBorderColor(unpack(colors.border))
frame:Hide()
table.insert(UISpecialFrames, frame:GetName())

local function text(parent, template, width)
    local label = parent:CreateFontString(nil, "ARTWORK", template)
    label:SetJustifyH("LEFT")
    if width then label:SetWidth(width) end
    label:SetTextColor(unpack(colors.white))
    return label
end

local function paint(parent, layer, color)
    local texture = parent:CreateTexture(nil, layer)
    texture:SetColorTexture(unpack(color))
    return texture
end

local function journalInterior(parent)
    local shadow = paint(parent, "BACKGROUND", {0.018, 0.012, 0.008, 1})
    shadow:SetPoint("TOPLEFT", 4, -4)
    shadow:SetPoint("BOTTOMRIGHT", -4, 4)
    local fill = paint(parent, "BORDER", {0.055, 0.058, 0.065, 0.96})
    fill:SetPoint("TOPLEFT", 6, -6)
    fill:SetPoint("BOTTOMRIGHT", -6, 6)
end

local parchment = "Interface\\AchievementFrame\\UI-Achievement-Parchment-Horizontal"

local function insetArtwork(parent, file, left, top, right, bottom)
    local art = parent:CreateTexture(nil, "BORDER", nil, 1)
    art:SetTexture(file)
    art:SetPoint("TOPLEFT", left, top)
    art:SetPoint("BOTTOMRIGHT", right, bottom)
    return art
end

local function giltIcon(parent, texture, size)
    local icon = parent:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(texture)
    icon:SetSize(size, size)
    icon:SetTexCoord(.07, .93, .07, .93)
    local rim = parent:CreateTexture(nil, "OVERLAY", nil, 2)
    rim:SetTexture("Interface\\Buttons\\UI-Quickslot2")
    rim:SetPoint("CENTER", icon, "CENTER")
    rim:SetSize(size * 1.62, size * 1.62)
    return icon, rim
end

local function setQuestArtwork(icon, quest)
    icon:SetShown(not not quest)
    if quest then
        local name = quest.pickup and "AvailableQuestIcon" or quest.ready and "ActiveQuestIcon" or "IncompleteQuestIcon"
        icon:SetTexture("Interface\\GossipFrame\\" .. name)
    end
end

journalInterior(frame)
do
    local grain = insetArtwork(frame, parchment, 7, -7, -7, 7)
    grain:SetVertexColor(0.32, 0.24, 0.17, 0.38)
end

-- Every button is a leather button. Pass "primary" for the one main action on a
-- surface; it gets the brighter fill and top edge instead of Blizzard's red button.
local function button(label, width, height, anchor, x, y, parent, style)
    parent = parent or frame
    local control = CreateFrame("Button", nil, parent)
    control:SetSize(width, height)
    control:SetPoint(anchor, parent, anchor, x, y)
    control.fill = paint(control, "BACKGROUND", style == "primary" and {0.37, 0.27, 0.13, 1} or {0.18, 0.145, 0.105, 1})
    control.fill:SetAllPoints()
    local leather = insetArtwork(control, parchment, 1, -1, -1, 1)
    leather:SetTexCoord(0.15, 0.85, 0.30, 0.65)
    leather:SetVertexColor(.36, .29, .21, .67)
    local bevel = paint(control, "BORDER", style == "primary" and {0.82, 0.62, 0.30, 0.8} or {0.72, 0.52, 0.28, 0.29})
    bevel:SetPoint("TOPLEFT", 1, -1)
    bevel:SetPoint("TOPRIGHT", -1, -1)
    bevel:SetHeight(1)
    local shadow = paint(control, "BORDER", {0.03, 0.02, 0.01, 0.85})
    shadow:SetPoint("BOTTOMLEFT", 1, 0)
    shadow:SetPoint("BOTTOMRIGHT", -1, 0)
    shadow:SetHeight(2)
    paint(control, "HIGHLIGHT", {0.94, 0.77, 0.40, 0.13}):SetAllPoints()
    local pressed = control:CreateTexture(nil, "ARTWORK")
    pressed:SetAllPoints()
    pressed:SetColorTexture(0, 0, 0, 0.20)
    control:SetPushedTexture(pressed)
    local name = text(control, "GameFontHighlight")
    name:SetPoint("CENTER")
    control:SetFontString(name)
    control:SetText(label)
    -- A disabled button dims instead of looking clickable.
    control:SetScript("OnDisable", function(self) self:SetAlpha(0.5) end)
    control:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    return control
end

local title = text(frame, "GameFontNormalLarge")
local subtitle = text(frame, "GameFontHighlight", 434)
do
    local strip = frame:CreateTexture(nil, "ARTWORK")
    strip:SetTexture(parchment)
    strip:SetTexCoord(0, 1, 0.25, 0.65)
    strip:SetVertexColor(0.28, 0.18, 0.10)
    strip:SetPoint("TOPLEFT", 7, -7)
    strip:SetPoint("TOPRIGHT", -7, -7)
    strip:SetHeight(40)
    local face = frame:CreateTexture(nil, "OVERLAY", nil, 1)
    face:SetSize(40, 40)
    face:SetPoint("TOPLEFT", 14, -10)
    face:SetTexture("Interface\\AddOns\\HolyPriestForever\\PriestIcon")
    local mask = frame:CreateMaskTexture()
    mask:SetAllPoints(face)
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    face:AddMaskTexture(mask)
    frame.playerPortrait = face
    local rim = frame:CreateTexture(nil, "OVERLAY", nil, 2)
    rim:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    rim:SetSize(86, 86)
    rim:SetPoint("TOPLEFT", face, "TOPLEFT", -5, 5)
    title:SetPoint("CENTER", strip, "CENTER")
    subtitle:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", 13, -13)
    local edge = paint(frame, "ARTWORK", {0.40, 0.29, 0.16, 1})
    edge:SetPoint("TOPLEFT", strip, "BOTTOMLEFT")
    edge:SetPoint("TOPRIGHT", strip, "BOTTOMRIGHT")
    edge:SetHeight(1)
end
title:SetText("Holy Priest")
title:SetTextColor(unpack(colors.amber))
title:SetDrawLayer("OVERLAY")
do
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetSize(32, 32)
    close:SetPoint("TOPRIGHT", -7, -9)
    close:SetScript("OnClick", function() frame:Hide() end)
end

subtitle:SetTextColor(unpack(colors.muted))
local xpTrack = paint(frame, "ARTWORK", {0.16, 0.16, 0.17, 1})
xpTrack:SetSize(452, 4)
xpTrack:SetPoint("TOPLEFT", subtitle, "BOTTOMLEFT", 0, -7)
local xpFill = frame:CreateTexture(nil, "OVERLAY")
xpFill:SetTexture("Interface\\TargetingFrame\\UI-StatusBar")
xpFill:SetVertexColor(unpack(colors.amber))
xpFill:SetPoint("TOPLEFT", xpTrack, "TOPLEFT")
xpFill:SetHeight(4)

local selected = "Overview"
local sessionVisible = false
local tabNames = { "Overview", "Route", "Quests", "Prep", "Rumors", "Session" }
local tabs = {}
local pageEmblems = {
    Overview = "Spell_Holy_Renew", Quests = "INV_Letter_15", Route = "INV_Misc_Map_01",
    Rumors = "INV_Scroll_03", Session = "INV_Misc_PocketWatch_01", Prep = "INV_Misc_Book_09",
}
frame.sectionTitle = text(frame, "GameFontNormalLarge")
frame.sectionTitle:SetPoint("TOPLEFT", 20, -88)
frame.sectionTitle:SetTextColor(unpack(colors.amber))
do
    local line = paint(frame, "ARTWORK", {0.48, 0.35, 0.19, 0.7})
    line:SetPoint("TOPLEFT", 20, -110)
    line:SetPoint("TOPRIGHT", -21, -110)
    line:SetHeight(1)
end
for index, name in ipairs(tabNames) do
    local tab = CreateFrame("Button", "HolyPriestForeverTab" .. name, frame)
    tab.pageName = name
    tab:SetSize(32, 32)
    tab:SetPoint("TOPLEFT", frame, "TOPRIGHT", 2, -32 - 43 * (index - 1))
    local mount = tab:CreateTexture(nil, "BACKGROUND")
    mount:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
    -- The painted socket is offset within the stock 64-pixel spellbook texture.
    mount:SetSize(64, 64)
    mount:SetPoint("TOPLEFT", tab, "TOPLEFT", -3, 11)
    local icon = tab:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints(tab)
    icon:SetTexture("Interface\\Icons\\" .. pageEmblems[name])
    tab.icon = icon
    tab.indicator = tab:CreateTexture(nil, "OVERLAY")
    tab.indicator:SetTexture("Interface\\Buttons\\CheckButtonHilight")
    tab.indicator:SetBlendMode("ADD")
    tab.indicator:SetAllPoints(tab)
    tab.indicator:SetVertexColor(1, 0.74, 0.28, 0.8)
    tab.indicator:Hide()
    tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    tab:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.pageName)
        GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    tabs[name] = tab
end

local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 20, -116)
scroll:SetPoint("BOTTOMRIGHT", -28, 59)
local page = CreateFrame("Frame", nil, scroll)
page:SetSize(442, 1)
scroll:SetScrollChild(page)
local function updateJournalScrollbar(self, _, verticalRange)
    local bar = self.ScrollBar
    if bar then bar:SetShown(verticalRange > 1) end
end
scroll:HookScript("OnScrollRangeChanged", updateJournalScrollbar)
-- Wide enough for the longest style name, "Playstyle: Mostly dungeons".
local mode = button("Playstyle: Mixed", 196, 30, "BOTTOMLEFT", 20, 15)
local markersToggle = button("World markers", 148, 30, "BOTTOMLEFT", 156, 15)
local autoToggle = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
autoToggle:SetSize(25, 25)
autoToggle:SetPoint("BOTTOMLEFT", 20, 17)
autoToggle:SetHitRectInsets(0, -100, 0, 0)
local autoLabel = text(autoToggle, "GameFontHighlight")
autoLabel:SetPoint("LEFT", autoToggle, "RIGHT", 2, 0)
autoLabel:SetText("Guide")
local copy = button("Copy snapshot", 146, 30, "BOTTOMLEFT", 20, 15)
local footerShown, refresh

local prompt = CreateFrame("Frame", nil, frame, "BackdropTemplate")
prompt:SetAllPoints(scroll)
prompt:SetFrameLevel(scroll:GetFrameLevel() + 12)
prompt:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" })
prompt:SetBackdropColor(0.12, 0.09, 0.06, 1)
prompt:EnableMouse(true)
prompt:Hide()
local hint = text(prompt, "GameFontHighlight", 410)
hint:SetPoint("TOPLEFT", 12, -12)
hint:SetText("Press Ctrl+C, then select Import from WoW in the desktop planner.")
local exportScroll = CreateFrame("ScrollFrame", nil, prompt, "UIPanelScrollFrameTemplate")
exportScroll:SetPoint("TOPLEFT", 8, -34)
exportScroll:SetPoint("BOTTOMRIGHT", -24, 8)
local box = CreateFrame("EditBox", nil, exportScroll)
box:SetMultiLine(true)
box:SetFontObject("ChatFontNormal")
box:SetAutoFocus(false)
box:SetWidth(390)
exportScroll:SetScrollChild(box)
box:SetScript("OnEscapePressed", function() prompt:Hide(); refresh() end)

local cardViews = {}

local function questFeedback(message)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("Holy Priest: " .. message) end
end

local worldMarkerCVar = "showInGameNavigation"
local function worldMarkersEnabled()
    local getter = (C_CVar and C_CVar.GetCVar) or GetCVar
    if not getter then return nil end
    local ok, value = pcall(getter, worldMarkerCVar)
    value = ok and public(value)
    if value == "1" then return true end
    if value == "0" then return false end
end

-- A lightweight map overlay for the selected route leg, drawn on the World Map
-- canvas so it follows Blizzard's pan and zoom.
function ns.ClearMapRoute()
    if HolyPriestForeverMapRouteFrame then HolyPriestForeverMapRouteFrame:Hide() end
end

function ns.RouteDisplayMap(quest)
    local place = quest and quest.location
    if not place or not (C_Map and C_Map.GetMapInfo) then return place and place.mapID end
    local function parents(mapID)
        local result = {}
        for _ = 1, 8 do
            result[mapID] = true
            local info = C_Map.GetMapInfo(mapID)
            local parent = info and info.parentMapID
            if type(parent) ~= "number" or parent <= 0 or parent == mapID then break end
            mapID = parent
        end
        return result
    end
    local playerMap = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local playerParents = playerMap and parents(playerMap)
    local current = place.mapID
    if playerParents then
        for _ = 1, 8 do
            if playerParents[current] then return current end
            local info = C_Map.GetMapInfo(current)
            local parent = info and info.parentMapID
            if type(parent) ~= "number" or parent <= 0 or parent == current then break end
            current = parent
        end
    end
    return place.mapID
end

function ns.DrawMapRoute(quest)
    ns.ClearMapRoute()
    -- At the destination ("In the area", "You have arrived", inside the dungeon) there is nothing left to draw.
    if quest and ns.trip and ns.trip.reached and quest == ns.trip.quest then return end
    local place = quest and quest.location
    local map = WorldMapFrame
    local canvas = map and map.GetCanvas and map:GetCanvas()
    local mapID = map and map.GetMapID and map:GetMapID()
    if not place or not canvas or type(mapID) ~= "number" or not (C_Map and C_Map.GetPlayerMapPosition) then return end
    -- One model for every map: the leg runs in world yards from you to the destination,
    -- is placed on the shown map through the map's world corners (WoW maps are linear in
    -- world space), and is clipped to the map's edges. A zone, a city, its continent or a
    -- zone you are not in all use the same path, so the line cannot drift or vanish
    -- between zoom levels. Nothing is drawn only when the leg does not cross the shown map.
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
    if info and type(info.mapType) == "number" and info.mapType <= 1 then return end  -- whole-world maps
    local topLeft, bottomRight = ns.WorldPosition(mapID, 0, 0), ns.WorldPosition(mapID, 1, 1)
    local playerMap = public(C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player"))
    local function playerWorld()
        -- Walk up from your map: some city districts have no world mapping of their own.
        local id = playerMap
        for _ = 1, 5 do
            if type(id) ~= "number" or id <= 0 then return end
            local point = public(C_Map.GetPlayerMapPosition(id, "player"))
            local x, y = point and public(point.x), point and public(point.y)
            local world = validPosition(x, y) and ns.WorldPosition(id, x, y)
            if world then return world end
            local parent = C_Map.GetMapInfo and C_Map.GetMapInfo(id)
            id = parent and parent.parentMapID
        end
    end
    local function onShownMap(world)
        if not (world and topLeft and bottomRight and world.continent == topLeft.continent) then return end
        local spanX, spanY = bottomRight.y - topLeft.y, bottomRight.x - topLeft.x
        if math.abs(spanX) < .01 or math.abs(spanY) < .01 then return end
        -- World X runs north and world Y runs west; map X runs east and map Y south.
        return (world.y - topLeft.y) / spanX, (world.x - topLeft.x) / spanY
    end
    -- Your own spot on the shown map, when WoW gives it, matches the player arrow exactly.
    local startX, startY
    local shown = public(C_Map.GetPlayerMapPosition(mapID, "player"))
    if shown and validPosition(public(shown.x), public(shown.y)) then
        startX, startY = public(shown.x), public(shown.y)
    else
        startX, startY = onShownMap(playerWorld())
    end
    local destinationX, destinationY
    if place.mapID == mapID and validPosition(place.x, place.y) then
        destinationX, destinationY = place.x, place.y
    else
        destinationX, destinationY = onShownMap(ns.WorldPosition(place.mapID, place.x, place.y))
    end
    if type(startX) ~= "number" or type(destinationX) ~= "number" then return end
    -- Clip the leg to the map (Liang-Barsky). A clipped end runs to the map's edge.
    local dx0, dy0 = destinationX - startX, destinationY - startY
    local first, last = 0, 1
    for _, edge in ipairs({ { -dx0, startX }, { dx0, 1 - startX }, { -dy0, startY }, { dy0, 1 - startY } }) do
        local p, q = edge[1], edge[2]
        if p == 0 then
            if q < 0 then return end
        else
            local r = q / p
            if p < 0 then
                if r > last then return end
                if r > first then first = r end
            elseif r < first then
                return
            elseif r < last then
                last = r
            end
        end
    end
    local startClipped, offMap = first > 0, last < 1
    startX, startY, destinationX, destinationY =
        startX + dx0 * first, startY + dy0 * first, startX + dx0 * last, startY + dy0 * last
    local width, height = canvas:GetSize()
    if type(width) ~= "number" or type(height) ~= "number" or width <= 0 or height <= 0 then return end
    local routeFrame = HolyPriestForeverMapRouteFrame
    if not routeFrame or routeFrame.canvas ~= canvas then
        -- Drawn inside a clipping frame over the map's visible area, so dots never spill
        -- onto the quest list or past the map border when the map is zoomed in.
        local container = map.ScrollContainer
        local clip
        if container and container.SetClipsChildren then
            clip = CreateFrame("Frame", nil, container)
            clip:SetAllPoints(container)
            clip:SetClipsChildren(true)
        end
        routeFrame = CreateFrame("Frame", nil, clip or canvas)
        routeFrame:SetAllPoints(canvas)
        routeFrame.canvas, routeFrame.clip = canvas, clip
        -- The route is a dotted trail of small gold dots with a dark edge.
        -- Plain axis-aligned textures always render on this client's map canvas;
        -- line regions and rotated stretched textures did not.
        routeFrame.segments = {}
        routeFrame.pin = routeFrame:CreateTexture(nil, "OVERLAY", nil, 7)
        HolyPriestForeverMapRouteFrame = routeFrame
    end
    -- Where the line ends: WoW's map pin for a quest not yet picked up; a quest
    -- already in the log keeps its quest icon (grey "?" in progress, yellow "?"
    -- ready to hand in). Sized for any map zoom.
    local pin = routeFrame.pin
    -- Quests already in the log have their own icon on the map: the pin is only for offers.
    local showPin = not offMap and quest.pickup == true
    pin:SetShown(showPin)
    if showPin then
        local atlas
        if quest.pickup and C_Texture and C_Texture.GetAtlasInfo then
            for _, name in ipairs({ "Waypoint-MapPin-Tracked", "waypoint-mappin-minimap-tracked" }) do
                if C_Texture.GetAtlasInfo(name) then atlas = name; break end
            end
        end
        if atlas then pin:SetAtlas(atlas) else setQuestArtwork(pin, quest) end
        local pinSize = 22 / math.max(.1, canvas:GetScale())
        pin:SetSize(pinSize, pinSize)
        pin:ClearAllPoints()
        pin:SetPoint("CENTER", routeFrame, "TOPLEFT", destinationX * width, -destinationY * height)
    end
    -- Zone maps draw their terrain on raised levels, so the route sits high to stay
    -- visible; it stops short of the player arrow and the end pin instead of covering them.
    for _, layer in ipairs({ routeFrame, routeFrame.clip }) do
        layer:SetFrameStrata(canvas:GetFrameStrata())
        layer:SetFrameLevel(math.min(9000, canvas:GetFrameLevel() + 3000))
    end
    -- Dot positions are in canvas units: give the layer the canvas's zoom, which it does
    -- not inherit from the clipping frame.
    if routeFrame.clip then
        local clipScale = routeFrame.clip:GetEffectiveScale()
        if clipScale and clipScale > 0 then routeFrame:SetScale(canvas:GetEffectiveScale() / clipScale) end
    end
    -- Lift the player arrow (and party dots) above the dotted trail so the trail runs under it.
    if WorldMapFrame and WorldMapFrame.EnumeratePinsByTemplate then
        for _, template in ipairs({ "GroupMembersPinTemplate", "WorldMap_GroupMembersPinTemplate" }) do
            local ok, iterator, state, key = pcall(WorldMapFrame.EnumeratePinsByTemplate, WorldMapFrame, template)
            if ok and iterator then
                -- The active-pin iterator yields the pin as its first value (the second is just true).
                for first, second in iterator, state, key do
                    local pin = type(first) == "table" and first or second
                    if type(pin) == "table" and pin.SetFrameLevel then
                        pcall(pin.SetFrameLevel, pin, math.min(9999, routeFrame:GetFrameLevel() + 2))
                    end
                end
            end
        end
    end
    -- Canvas coordinates: X right, Y up (negative from TOPLEFT).
    local sourceX, sourceY = startX * width, -startY * height
    local dx, dy = destinationX * width - sourceX, -destinationY * height - sourceY
    local length = math.sqrt(dx * dx + dy * dy)
    -- Leave the player arrow and the end pin uncovered.
    local unit = 1 / math.max(.1, canvas:GetScale())
    local skipStart, skipEnd = startClipped and 0 or 10 * unit, offMap and 0 or 11 * unit
    if length <= skipStart + skipEnd + 4 * unit then return end
    local trim = skipStart / length
    sourceX, sourceY = sourceX + dx * trim, sourceY + dy * trim
    dx, dy = dx * (1 - (skipStart + skipEnd) / length), dy * (1 - (skipStart + skipEnd) / length)
    length = length - skipStart - skipEnd
    -- Sizes in canvas units (see unit above), so the line looks the same at any map zoom.
    local spacing = math.max(9 * unit, length / 150)  -- clear gaps: reads as a dotted route
    local count = math.floor(length / spacing) + 1
    local segments = routeFrame.segments
    for index = 1, math.max(count, #segments) do
        local segment = segments[index]
        if index <= count then
            if not segment then
                segment = { edge = routeFrame:CreateTexture(nil, "OVERLAY", nil, 4),
                    fill = routeFrame:CreateTexture(nil, "OVERLAY", nil, 5) }
                -- A white disc tinted per layer gives round dots.
                for _, texture in ipairs({ segment.edge, segment.fill }) do
                    texture:SetTexture("Interface\\AddOns\\HolyPriestForever\\RouteDot")
                end
                segment.edge:SetVertexColor(.12, .06, .01, .85)
                segment.fill:SetVertexColor(1, .72, .12, 1)
                segments[index] = segment
            end
            local t = count > 1 and (index - 1) / (count - 1) or 0
            local x, y = sourceX + dx * t, sourceY + dy * t
            segment.edge:SetSize(6 * unit, 6 * unit)
            segment.fill:SetSize(4 * unit, 4 * unit)
            for _, texture in ipairs({ segment.edge, segment.fill }) do
                texture:ClearAllPoints()
                texture:SetPoint("CENTER", routeFrame, "TOPLEFT", x, y)
                texture:Show()
            end
        elseif segment then
            segment.edge:Hide()
            segment.fill:Hide()
        end
    end
    routeFrame:Show()
end

function ns.DrawMapRouteSoon()
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function() ns.DrawMapRoute(ns.RouteLineQuest()) end)
    else
        ns.DrawMapRoute(ns.RouteLineQuest())
    end
end

local function openQuest(quest)
    -- "Show on map" previews this quest's line without changing the trip.
    ns.mapPreview = quest
    ns.DrawMapRoute(quest)
    local displayMap = ns.RouteDisplayMap(quest)
    if InCombatLockdown and InCombatLockdown() then
        questFeedback("Open the quest map after combat.")
        return
    end
    -- Blizzard's quest-details action selects the quest's map and pings its native marker.
    if quest.location and not quest.pickup and type(quest.id) == "number" and QuestMapFrame_OpenToQuestDetails
        and displayMap == quest.location.mapID then
        local ok = pcall(QuestMapFrame_OpenToQuestDetails, quest.id)
        if ok and (not WorldMapFrame or WorldMapFrame:IsShown()) then
            ns.DrawMapRouteSoon()
            frame:Hide()
            return
        end
    end
    if quest.location and displayMap and OpenWorldMap then
        local ok = pcall(OpenWorldMap, displayMap)
        if ok and (not WorldMapFrame or WorldMapFrame:IsShown()) then
            ns.DrawMapRouteSoon()
            frame:Hide()
            return
        end
    end
    questFeedback("Couldn't open this quest. Open the world map or quest log to check it.")
end

local function canOpen(quest)
    return quest and type(quest.id) == "number"
end

local function canTrack(quest)
    return canOpen(quest) and not quest.pickup and C_SuperTrack
        and C_SuperTrack.SetSuperTrackedQuestID and C_SuperTrack.GetSuperTrackedQuestID
end

local function trackedQuestID()
    if C_SuperTrack.IsSuperTrackingQuest and public(C_SuperTrack.IsSuperTrackingQuest()) ~= true then return end
    return public(C_SuperTrack.GetSuperTrackedQuestID())
end

local function trackQuest(quest, quiet)
    if not canTrack(quest) then return false end
    if InCombatLockdown and InCombatLockdown() then
        if not quiet then questFeedback("Track the quest after combat.") end
        return false
    end
    local ok, applied, changed = pcall(function()
        local alreadyTracked = trackedQuestID() == quest.id
        if alreadyTracked then return true, false end
        C_SuperTrack.SetSuperTrackedQuestID(quest.id)
        return trackedQuestID() == quest.id, true
    end)
    local tracked = ok and applied == true
    if not quiet then
        questFeedback(tracked and ("Tracking " .. quest.title .. ".") or "WoW couldn't track this quest here.")
    end
    return tracked, changed
end

-- A glanceable travel arrow in the style of TomTom's "Crazy Taxi" arrow. It only
-- appears after Navigate, lets clicks pass through to the world, and is moved by
-- holding Shift while dragging. Quest detail stays in the journal.
-- Scoped in its own block: the main chunk is at Lua's 200-local limit.
do
local arrowFrame = CreateFrame("Frame", "HolyPriestForeverTravelArrow", UIParent)
arrowFrame:SetSize(170, 140)
-- Below the band where WoW shows zone names and error messages.
arrowFrame:SetPoint("TOP", UIParent, "TOP", 0, -235)
arrowFrame:SetFrameStrata("MEDIUM")
arrowFrame:SetClampedToScreen(true)
arrowFrame:SetMovable(true)
arrowFrame:EnableMouse(false)
arrowFrame:RegisterForDrag("LeftButton")
arrowFrame:SetScript("OnDragStart", arrowFrame.StartMoving)
arrowFrame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); self:SetUserPlaced(true) end)
arrowFrame:SetScript("OnMouseUp", function(self, mouse)
    if mouse == "RightButton" then
        if ns.SkipCurrent then ns.SkipCurrent() else ns.HideTravelArrow() end
    end
end)
arrowFrame:SetScript("OnEnter", function(self)
    local quest = ns.trip and ns.trip.quest
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(quest and quest.title or "Holy Priest navigation")
    local pick = ns.TripIsAuto() and ns.brainPick
    if pick and quest and pick.quest and pick.quest.id == quest.id then
        GameTooltip:AddLine(pick.sentence, .8, .8, .8, true)
        for _, note in ipairs(pick.notes or {}) do GameTooltip:AddLine(note, colors.copper[1], colors.copper[2], colors.copper[3], true) end
    else
        GameTooltip:AddLine(ns.TripIsAuto() and "Following your route." or HolyPriestForeverAutoTrack and "You picked this stop, so the guide is paused here." or "Your chosen destination.", .8, .8, .8)
    end
    GameTooltip:AddLine("Shift-drag to move · Shift-right-click to "
        .. (ns.TripIsAuto() and "skip this stop." or HolyPriestForeverAutoTrack and "return to the guided route." or "stop."), 1, 1, 1, true)
    GameTooltip:Show()
end)
arrowFrame:SetScript("OnLeave", function(self)
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end)
arrowFrame:Hide()

-- A pre-rendered 3D arrow lying on the ground, 32 headings in one sheet: the
-- top four rows are the body (tinted by heading), the bottom four the gold rim.
local arrowSheet = "Interface\\AddOns\\HolyPriestForever\\TravelArrowSheet"
local arrowFrames, arrowColumns = 32, 8
local arrowHolder = CreateFrame("Frame", nil, arrowFrame)
arrowHolder:SetSize(112, 72)  -- compact HUD cue; the text below stays narrower than the arrow
arrowHolder:SetPoint("TOP")
local arrowArt = arrowHolder:CreateTexture(nil, "ARTWORK")
arrowArt:SetAllPoints()
arrowArt:SetTexture(arrowSheet)
local arrowRim = arrowHolder:CreateTexture(nil, "OVERLAY")
arrowRim:SetAllPoints()
arrowRim:SetTexture(arrowSheet)
-- The arrow leads; the text sits close under it and never spreads wider than it.
local arrowDistance = arrowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
arrowDistance:SetPoint("TOP", arrowHolder, "BOTTOM", 0, 3)
arrowDistance:SetShadowOffset(1, -1)
local arrowState = arrowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
arrowState:SetPoint("TOP", arrowDistance, "BOTTOM", 0, -1)
arrowState:SetWidth(84)
arrowState:SetWordWrap(false)
arrowState:SetShadowOffset(1, -1)
arrowState:SetTextColor(colors.muted[1], colors.muted[2], colors.muted[3], .8)
-- Says why the arrow points where it does: a trip you chose, not the route.
local arrowTag = arrowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
arrowTag:SetPoint("BOTTOM", arrowHolder, "TOP", 0, -10)
arrowTag:SetShadowOffset(1, -1)
arrowTag:SetWidth(150)
arrowTag:SetWordWrap(false)
arrowTag:SetText("Your pick")
arrowTag:Hide()

local arrivalYards, arrivedAt = 8, nil
local areaYards, areaExitYards, areaAt = 60, 90, nil
-- Which dungeon a quest belongs to, from the generated dungeon quest list.
function ns.DungeonOf(id)
    if not ns.dungeonByQuest then
        ns.dungeonByQuest = {}
        for name, list in pairs(ns.DungeonQuests or {}) do
            for _, row in ipairs(list) do ns.dungeonByQuest[row[1]] = name end
        end
    end
    return ns.dungeonByQuest[id]
end

-- Dungeon doors measured in game (meeting-stone positions), from the Lodestar add-on
-- (MIT, (c) 2026 Ludovico Cellentani). Approximate entrances are left out on purpose:
-- a wrong arrow is worse than WoW's own pin. { mapID, x, y }
ns.DungeonEntrances = {
    ["The Deadmines"] = {1436, .416, .723},
    ["The Stockade"] = {1453, .534, .709},
    ["Ragefire Chasm"] = {1454, .512, .490},
}

-- Ends the trip (all of it: see ns.EndTrip) when it is for this quest, or any trip.
function ns.HideTravelArrow(questID)
    local trip = ns.trip
    if trip and (not questID or trip.quest.id == questID) then ns.EndTrip() end
end

-- The arrow frame only. The trip itself is ns.trip.
function ns.HideArrowFrame()
    arrivedAt, areaAt = nil, nil
    arrowFrame:Hide()
end

-- Quest green while facing the target, through gold amber, to ember red when it is behind you.
local function headingColor(offset)
    local miss = math.abs(offset) / math.pi
    local from, to, t = {.62, 1, .34}, {1, .78, .3}, miss * 2
    if miss >= .5 then from, to, t = to, {1, .32, .22}, miss * 2 - 1 end
    return from[1] + (to[1] - from[1]) * t, from[2] + (to[2] - from[2]) * t, from[3] + (to[3] - from[3]) * t
end

-- Show the rendered frame nearest to the heading. Frame i is turned 360*i/32 degrees
-- counter-clockwise. The arrow, rim and shadow stay within this band of each frame
-- at every heading; cropping tighter cuts off tips and shadow.
local cropTop, cropBottom = .22, .86
local function groundRotation(angle)
    local index = math.floor(angle / (2 * math.pi) * arrowFrames + .5) % arrowFrames
    local left = (index % arrowColumns) / arrowColumns
    local right = left + 1 / arrowColumns
    local row = math.floor(index / arrowColumns)
    local rows = 2 * arrowFrames / arrowColumns
    arrowArt:SetTexCoord(left, right, (row + cropTop) / rows, (row + cropBottom) / rows)
    arrowRim:SetTexCoord(left, right, (row + rows / 2 + cropTop) / rows, (row + rows / 2 + cropBottom) / rows)
end

local function worldPosition(mapID, x, y)
    if not (mapID and validPosition(x, y) and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return end
    local ok, continent, position = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    -- Some city districts have no world mapping of their own: retry on the parent map.
    for _ = 1, 4 do
        if ok and continent and position then break end
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
        local parent = info and info.parentMapID
        if not (parent and parent > 0 and C_Map.GetMapRectOnMap) then return end
        local minX, maxX, minY, maxY = C_Map.GetMapRectOnMap(mapID, parent)
        if not (minX and maxX > minX and maxY > minY) then return end
        mapID, x, y = parent, minX + (maxX - minX) * x, minY + (maxY - minY) * y
        ok, continent, position = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    end
    if not ok or not continent or not position then return end
    local worldX, worldY = position:GetXY()
    worldX, worldY = public(worldX), public(worldY)
    if type(worldX) ~= "number" or type(worldY) ~= "number" then return end
    return { continent = public(continent), x = worldX, y = worldY }
end
ns.WorldPosition = worldPosition

function ns.UpdateTravelArrow()
    local quest = ns.trip and ns.trip.quest
    local place = quest and quest.location
    if not quest or not place or not arrowFrame:IsShown() then return end
    -- Above the arrow: why the guide chose this stop, or that you chose it yourself.
    local pick = ns.TripIsAuto() and ns.brainPick
    local why = pick and pick.quest and pick.quest.id == quest.id and pick.short
    local manual = HolyPriestForeverAutoTrack == true and not ns.TripIsAuto()
    local tone = why and (pick.urgent and colors.copper or colors.muted) or colors.amber
    arrowTag:SetText(why or "Your pick")
    arrowTag:SetTextColor(tone[1], tone[2], tone[3], .9)
    arrowTag:SetShown(why and true or manual)
    local state = quest.ready and "Hand in" or quest.pickup and "Pick up" or "Objective"
    -- A dungeon quest: WoW places it at the dungeon's door. Say so, and once you are
    -- inside there is no outdoor map to point on, so stay quiet instead of nagging.
    local dungeon = quest.id and not quest.pickup and not quest.ready and ns.DungeonOf(quest.id)
    if dungeon then
        local _, instanceType = IsInInstance()
        if instanceType == "party" or instanceType == "raid" then
            arrivedAt, areaAt = nil, areaAt or GetTime()
            arrowHolder:Hide()
            arrowDistance:SetText("In the dungeon")
            arrowState:SetText(dungeon)
            return
        end
        state = "Entrance"
        local door = ns.DungeonEntrances[dungeon]
        if door then place = {name = dungeon, mapID = door[1], x = door[2], y = door[3]} end
    end
    local ok, mapID, x, y, width, height = pcall(playerMap)
    if not ok or not validPosition(x, y) then return end
    local otherZone = mapID ~= place.mapID
    -- north/west offsets in yards; world positions also work across zones on one continent.
    local north, west
    local here, there = worldPosition(mapID, x, y), worldPosition(place.mapID, place.x, place.y)
    -- City districts can lack a world mapping: ask the player's position on a parent map.
    local ancestor = mapID
    for _ = 1, 4 do
        if here then break end
        local info = C_Map.GetMapInfo and C_Map.GetMapInfo(ancestor)
        ancestor = info and info.parentMapID
        if type(ancestor) ~= "number" or ancestor <= 0 then break end
        local point = C_Map.GetPlayerMapPosition and public(C_Map.GetPlayerMapPosition(ancestor, "player"))
        if point then
            local px, py = point:GetXY()
            here = worldPosition(ancestor, public(px), public(py))
        end
    end
    if here and there and here.continent == there.continent then
        north, west = there.x - here.x, there.y - here.y
    elseif not otherZone and validPosition(place.x, place.y) and width and height then
        north, west = (y - place.y) * height, (x - place.x) * width
    end
    if not north then
        arrowHolder:Hide()
        arrowDistance:SetText(place.name ~= "" and place.name or "Another zone")
        -- WoW sometimes knows only the area of an objective, not a spot to walk to.
        arrowState:SetText(validPosition(place.x, place.y) and "Open the map" or "No exact spot")
        return
    end
    local distance = math.sqrt(north * north + west * west)
    -- One short word under the number: the zone when it is elsewhere, else the step.
    if otherZone and place.name ~= "" then state = place.name end
    if distance <= arrivalYards then
        arrivedAt = arrivedAt or GetTime()
        arrowHolder:Hide()
        arrowDistance:SetText("You have arrived")
        arrowState:SetText(state)
        return
    end
    arrivedAt = nil
    -- An objective is an area, not a point: inside it, stop pointing at its centre.
    -- The arrow comes back if you leave (wider exit radius so it never flickers).
    if state == "Objective" and not otherZone and not dungeon then
        if distance <= (areaAt and areaExitYards or areaYards) then
            areaAt = areaAt or GetTime()
            arrowHolder:Hide()
            arrowDistance:SetText("In the area")
            arrowState:SetText(state)
            return
        end
    end
    areaAt = nil
    arrowHolder:Show()
    local facing = GetPlayerFacing and public(GetPlayerFacing())
    if type(facing) == "number" then
        local offset = (math.atan2(west, north) - facing) % (2 * math.pi)
        if offset > math.pi then offset = offset - 2 * math.pi end
        groundRotation(offset)
        arrowArt:SetVertexColor(headingColor(offset))
    end
    -- Round long distances so the number stays short and steady while you travel.
    local step = distance >= 1000 and 100 or distance >= 100 and 10 or 1
    arrowDistance:SetText(("%d yd"):format(math.floor(distance / step + .5) * step))
    arrowState:SetText(state)
end

-- Show (or restart) the arrow for the current trip.
function ns.ShowTravelArrow()
    local trip = ns.trip
    if not (trip and trip.quest.location) then ns.HideArrowFrame(); return end
    arrivedAt, areaAt, trip.reached = nil, nil, nil
    arrowFrame:SetAlpha(1)
    arrowFrame:Show()
    ns.UpdateTravelArrow()
end

local arrowElapsed = 0
arrowFrame:SetScript("OnUpdate", function(self, elapsed)
    local shift = IsShiftKeyDown()
    if self:IsMouseEnabled() ~= shift then self:EnableMouse(shift) end
    local target = arrivedAt and math.max(0, 1 - (GetTime() - arrivedAt) / 3)
        or areaAt and (GetTime() - areaAt > 4 and 0 or .6)
        or InCombatLockdown() and .25 or 1
    local alpha = self:GetAlpha()
    self:SetAlpha(alpha + (target - alpha) * math.min(1, elapsed * 6))
    local trip = ns.trip
    local atGoal = (arrivedAt or areaAt) ~= nil
    if trip and atGoal ~= (trip.reached == true) then
        trip.reached = atGoal
        ns.RedrawMapLine()
    end
    if arrivedAt and GetTime() - arrivedAt > 3 then
        -- You are there: the trip ends (arrow, line, its pin), and the guide does not
        -- point straight back at the spot, whether it or you chose the stop.
        -- WoW's own quest tracking stays: it still marks the objectives around you.
        ns.EndTrip({ dismiss = true, keepTracking = true })
        return
    end
    arrowElapsed = arrowElapsed + elapsed
    if arrowElapsed < .05 then return end
    arrowElapsed = 0
    ns.UpdateTravelArrow()
end)
end
local function canPin(quest)
    local place = quest and quest.location
    return place and type(place.mapID) == "number" and place.mapID > 0 and validPosition(place.x, place.y)
        and C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates
        and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint
        and (not C_Map.CanSetUserWaypointOnMap or C_Map.CanSetUserWaypointOnMap(place.mapID))
end

local function canNavigate(quest)
    -- An accepted quest uses WoW's own super-tracking. An offer cannot be
    -- quest-tracked yet, so it deliberately falls back to a user waypoint.
    return canTrack(quest) or canPin(quest)
end

-- Start a trip you chose (Navigate). See ns.StartTrip.
local function navigate(quest, forceMapPin)
    return ns.StartTrip(quest, { forceMapPin = forceMapPin })
end

local function waypointMatches(place)
    if not (C_Map and C_Map.GetUserWaypoint) then return false end
    local ok, matches = pcall(function()
        local current = public(C_Map.GetUserWaypoint())
        if not current then return false end
        local position = public(current.position)
        if not position then return false end
        -- Read the fields: the position is not always a vector with GetXY on this client.
        local x, y = public(position.x), public(position.y)
        if not validPosition(x, y) and position.GetXY then
            x, y = position:GetXY()
            x, y = public(x), public(y)
        end
        if not validPosition(x, y) then return false end
        -- WoW can hand the pin back rounded, or on another map after a reload:
        -- compare loosely, and in world yards when the maps differ.
        local mapID = public(current.uiMapID)
        if mapID == place.mapID then return math.abs(x - place.x) < .001 and math.abs(y - place.y) < .001 end
        local here, there = ns.WorldPosition(mapID, x, y), ns.WorldPosition(place.mapID, place.x, place.y)
        return here and there and here.continent == there.continent
            and math.abs(here.x - there.x) < 3 and math.abs(here.y - there.y) < 3 or false
    end)
    if ok and matches then return true end
    -- The record is dropped whenever anything else sets or clears the pin (hooks below),
    -- so while it stands, the pin on the map is still the add-on's.
    return place == HolyPriestForeverWaypoint and C_Map and C_Map.GetUserWaypoint
        and public(C_Map.GetUserWaypoint()) ~= nil or false
end
if hooksecurefunc and C_Map and C_Map.SetUserWaypoint and C_Map.ClearUserWaypoint then
    -- Navigate writes its record right after setting the pin, so these only drop it
    -- when the player (or another add-on) places or removes a pin.
    hooksecurefunc(C_Map, "SetUserWaypoint", function() HolyPriestForeverWaypoint = nil end)
    hooksecurefunc(C_Map, "ClearUserWaypoint", function() HolyPriestForeverWaypoint = nil end)
end

-- The trip: one record for where the add-on is guiding you. The arrow, the map line,
-- the add-on's map pin and the WoW quest tracking it set all follow ns.trip, and only
-- ns.StartTrip and ns.EndTrip change it, so they cannot drift apart.
--   ns.trip = { quest, key, auto (the guide chose it), queue (dungeon pickups),
--               tracked (the add-on set WoW's quest tracking), reached }
-- HolyPriestForeverWaypoint is the saved record of the add-on's pin: it outlives a
-- reload, so a pin left from an earlier session can still be removed.
function ns.TripKey(quest)
    if quest.id ~= nil then return quest.id .. (quest.pickup and ":pickup" or "") end
    local place = quest.location or {}
    return ("%s:%.4f:%.4f"):format(tostring(place.mapID), place.x or 0, place.y or 0)
end
function ns.TripIsAuto() return ns.trip ~= nil and ns.trip.auto == true end
-- The quest the map line shows: a "Show on map" preview, else the trip.
function ns.RouteLineQuest() return ns.mapPreview or (ns.trip and ns.trip.quest) end
function ns.RedrawMapLine()
    if WorldMapFrame and WorldMapFrame:IsShown() then ns.DrawMapRoute(ns.RouteLineQuest()) else ns.ClearMapRoute() end
end

-- Hand back WoW's quest tracking the add-on set (after combat when needed).
function ns.Untrack(questID)
    if questID == nil or not (C_SuperTrack and C_SuperTrack.ClearAllSuperTracked) then return end
    if InCombatLockdown and InCombatLockdown() then ns.pendingUntrack = questID; return end
    if ns.pendingUntrack == questID then ns.pendingUntrack = nil end
    pcall(function()
        if trackedQuestID() == questID then C_SuperTrack.ClearAllSuperTracked() end
    end)
end

function ns.SavedPinKey()
    local pin = HolyPriestForeverWaypoint
    if type(pin) ~= "table" then return nil end
    return pin.key or (pin.questID ~= nil and (pin.questID .. (pin.pickup and ":pickup" or ""))) or "unknown"
end
-- Remove the add-on's map pin (only the one for `key` when given); never a pin the
-- player set or moved.
function ns.ClearSavedPin(key)
    local pin = HolyPriestForeverWaypoint
    if type(pin) ~= "table" or (key and ns.SavedPinKey() ~= key) then return end
    if InCombatLockdown and InCombatLockdown() then return end
    -- Right after login WoW has not restored the pin yet: keep the record and try again later.
    local current = C_Map and C_Map.GetUserWaypoint and public(C_Map.GetUserWaypoint())
    if not current then return end
    if waypointMatches(pin) then C_Map.ClearUserWaypoint() end
    HolyPriestForeverWaypoint = nil
end

-- End the trip: the arrow, the map line, its pin and the tracking the add-on set.
-- options: dismiss (the guide will not offer this stop again), keepTracking (the
-- player picked another quest in WoW: leave WoW's tracking alone).
function ns.EndTrip(options)
    local trip = ns.trip
    if not trip then return end
    options = options or {}
    ns.trip, ns.mapPreview = nil, nil
    ns.HideArrowFrame()
    if options.dismiss and trip.quest.id ~= nil then ns.autoDismissed[ns.AutoKey(trip.quest)] = true end
    if trip.tracked and not options.keepTracking then ns.Untrack(trip.quest.id) end
    ns.ClearSavedPin(trip.key)
    ns.RedrawMapLine()
    if ns.OnNavigationChanged then ns.OnNavigationChanged() end
end

-- Start a trip, replacing any other. options: auto (the guide's stop: quiet, no map
-- pin), forceMapPin (a pin even for a quest WoW could track).
function ns.StartTrip(quest, options)
    options = options or {}
    if InCombatLockdown and InCombatLockdown() then
        if not options.auto then questFeedback("Navigate after combat.") end
        return
    end
    local key = ns.TripKey(quest)
    ns.EndTrip()
    -- A pin left from before a reload, or from a trip that is not this one.
    if ns.SavedPinKey() and ns.SavedPinKey() ~= key then ns.ClearSavedPin() end
    -- The trip is set before WoW's tracking changes, so the tracking event it causes
    -- reads as this trip and not as the player picking another quest.
    local trip = { quest = quest, key = key, auto = options.auto == true, queue = quest.queue }
    ns.trip = trip
    ns.ShowTravelArrow()
    local resumes = not options.auto and HolyPriestForeverAutoTrack and " Your route resumes when you get there." or ""
    if not options.forceMapPin and canTrack(quest) then
        local tracked, changed = trackQuest(quest, true)
        if tracked then
            trip.tracked = changed == true
            if ns.pendingUntrack == quest.id then ns.pendingUntrack = nil end
            ns.RedrawMapLine()
            if not options.auto then
                questFeedback("Guiding you to " .. quest.title .. (quest.title:find("[%.!?]$") and "" or ".") .. resumes)
            end
            return true
        end
    end
    ns.RedrawMapLine()
    -- The guide's stops get the arrow and the map line; pins are for trips you choose.
    if options.auto then return true end
    if not canPin(quest) then
        if canOpen(quest) then openQuest(quest) end
        return
    end
    local place = quest.location
    local ok = pcall(function()
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(place.mapID, place.x, place.y))
        -- Written after the pin: the hooks above drop the record whenever a pin changes.
        HolyPriestForeverWaypoint = {
            key = key, questID = quest.id, mapID = place.mapID, x = place.x, y = place.y,
            ready = quest.ready == true, pickup = quest.pickup == true,
        }
        C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    end)
    questFeedback(ok and ("Guiding you to " .. quest.title .. " (map pin)." .. resumes)
        or "WoW couldn't set this waypoint.")
    return ok
end

-- Stop the trip to this quest (Stop, Back to route).
function ns.StopNavigation(quest)
    local trip = ns.trip
    if trip and (trip.quest == quest or quest.id ~= nil and trip.quest.id == quest.id) then
        ns.EndTrip({ dismiss = trip.auto })
    end
    questFeedback(HolyPriestForeverAutoTrack and "Back to your route." or ("Stopped navigating to " .. quest.title .. "."))
end

function ns.IsNavigating(quest)
    return quest and quest.id ~= nil and ns.trip ~= nil and ns.trip.quest.id == quest.id
end

-- The one action a quest card offers for guidance.
function ns.TripAction(quest)
    if not ns.IsNavigating(quest) then return "Navigate" end
    if ns.TripIsAuto() then return "Skip" end
    return HolyPriestForeverAutoTrack and "Back to route" or "Stop"
end

-- With Auto-track on, the arrow follows the route's next stop (in this zone, else
-- the next one elsewhere) and moves on as quests are completed. A trip the player
-- starts with Navigate wins until it ends; a stop they dismiss is not re-offered.
ns.autoDismissed = {}
function ns.AutoKey(quest)
    return quest.id .. (quest.pickup and ":pickup" or quest.ready and ":hand-in" or ":objective")
end
function ns.AutoNavigate(data, route)
    if not (data and data.quests) or (InCombatLockdown and InCombatLockdown()) then return end
    local trip = ns.trip
    if trip and not trip.auto then return end
    local current = trip and trip.quest
    -- The brain weighs the route's next stop against a giver nearby, a stop in another
    -- zone and a dungeon's givers, and keeps the current stop unless one is clearly better.
    local pick = ns.Brain.Decide(data, route, ns.Brain.Context(data, {
        elsewhere = ns.ElsewhereStop(data),
        current = current,
        dismissed = function(quest) return ns.autoDismissed[ns.AutoKey(quest)] end,
    }))
    ns.brainPick = pick
    local stop = pick and pick.quest
    if stop and (not stop.location or ns.autoDismissed[ns.AutoKey(stop)]) then stop = nil end
    if not stop then
        if trip then ns.EndTrip() end
        return
    end
    if current and current.id == stop.id and current.ready == stop.ready then
        -- Same stop: keep the arrow's target fresh. WoW can give only an area while you
        -- travel (a flight, a boat) and the exact spot a moment later.
        if stop.location then current.location = stop.location end
        return
    end
    ns.StartTrip(stop, { auto = true })
end

-- The player picked another quest in WoW's objective tracker: the arrow and the map route
-- follow it as a trip of their own, instead of pointing at the old stop. The add-on's own
-- tracking sets the arrow first, so it never lands here as a change.
function routeUI.followTracker()
    if InCombatLockdown and InCombatLockdown() then return end
    local ok, id = pcall(trackedQuestID)
    local current = ns.trip and ns.trip.quest
    if not ok or type(id) ~= "number" or (current and current.id == id) then return end
    local data = snapshot(true, false)
    local quests = data and data.quests
    local chosen
    for _, list in ipairs(quests and { quests.ready, quests.active } or {}) do
        for _, quest in ipairs(list) do
            if quest.id == id then chosen = quest; break end
        end
        if chosen then break end
    end
    if chosen and chosen.location then
        navigate(chosen)
    elseif current then
        -- No spot to point at: leave the guidance to WoW rather than show the old stop.
        ns.EndTrip({ keepTracking = true })
    end
end

local function updateQuestWaypoint(turnedInID)
    -- The saved pin belongs to no trip (left from before a reload, say): remove it.
    if ns.trip and ns.SavedPinKey() and ns.SavedPinKey() ~= ns.trip.key then ns.ClearSavedPin() end
    local waypoint = HolyPriestForeverWaypoint
    if type(waypoint) ~= "table" or type(waypoint.questID) ~= "number"
        or not validPosition(waypoint.x, waypoint.y)
        or not (C_Map and C_Map.GetUserWaypoint and C_Map.ClearUserWaypoint and C_QuestLog) then return end
    local id = waypoint.questID
    if turnedInID == id then waypoint.turnedIn = true end
    if InCombatLockdown and InCombatLockdown() then return end
    local onQuest = C_QuestLog.IsOnQuest and public(C_QuestLog.IsOnQuest(id)) == true
    -- An objective pin is done once the log says the quest is complete; a hand-in
    -- pin stays until the quest is turned in (the map opening refreshes the log).
    local obsolete = waypoint.turnedIn or waypoint.skipped
        or (not onQuest and C_QuestLog.IsQuestFlaggedCompleted and public(C_QuestLog.IsQuestFlaggedCompleted(id)) == true)
        or (not waypoint.ready and C_QuestLog.IsComplete and public(C_QuestLog.IsComplete(id)) == true)
        or (waypoint.pickup and onQuest)
    if not obsolete then return end
    local key = ns.SavedPinKey()
    ns.ClearSavedPin()
    if ns.trip and ns.trip.key == key then ns.EndTrip() end
end

local fishingInstructions = "Learn Fishing and equip a fishing pole. Open Professions and drag Fishing onto your action bar. Face the water and cast, then right-click the bobber when it splashes."

-- Trainer spawns from QuestieDB 1.1.6. The card shows the one nearest to you.
local secondaryProfessions = {
    { name = "Fishing", skill = 356, icon = "Trade_Fishing",
        Alliance = { { "Grimnur Stonebrand", "Ironforge", 1455, .4807, .0691 },
            { "Arnold Leland", "Stormwind", 1453, .5499, .6965 },
            { "Matthew Hooper", "Lakeshire docks", 1433, .219, .511 } },
        Horde = { { "Lumak", "Orgrimmar", 1454, .698, .292 } } },
    { name = "Cooking", skill = 185, icon = "INV_Misc_Food_15",
        Alliance = { { "Daryl Riknussun", "Ironforge", 1455, .6008, .3643 },
            { "Stephen Ryback", "Stormwind", 1453, .7817, .531 },
            { "Crystal Boughman", "Lakeshire", 1433, .177, .436 } },
        Horde = { { "Zamja", "Orgrimmar", 1454, .574, .540 } } },
    { name = "First Aid", skill = 129, icon = "Spell_Holy_SealOfSacrifice",
        Alliance = { { "Nissa Firestone", "Ironforge", 1455, .5509, .5826 },
            { "Shaina Fuller", "Stormwind", 1453, .53, .4468 },
            { "Michelle Belle", "Goldshire, Elwynn Forest", 1429, .434, .657 } },
        Horde = { { "Arnok", "Orgrimmar", 1454, .342, .846 } } },
}

-- The trainer on your current map, else the nearest on your continent, else the first listed.
local function nearestTrainer(trainers, data)
    if not trainers then return nil end
    local here = data.mapID and ns.WorldPosition(data.mapID, data.x, data.y)
    local best, bestDistance
    for _, trainer in ipairs(trainers) do
        local mapID, x, y = trainer[3], trainer[4], trainer[5]
        if mapID == data.mapID then return trainer end
        local there = here and ns.WorldPosition(mapID, x, y)
        if there and there.continent == here.continent then
            local distance = (there.x - here.x) ^ 2 + (there.y - here.y) ^ 2
            if not bestDistance or distance < bestDistance then best, bestDistance = trainer, distance end
        end
    end
    return best or trainers[1]
end

local startTrainerJourney
local function addSecondaryProfessions(cards, data)
    for _, skill in ipairs(secondaryProfessions) do
        local _, rank, maximum = profession(skill.skill)
        local label = "Skill not detected"
        if rank then
            label = type(maximum) == "number" and maximum >= rank
                and ("Skill %d / %d"):format(rank, maximum) or ("Skill %d"):format(rank)
        end
        -- Trainers teach the next rank once you are within 25 points of the cap.
        local learned = type(rank) == "number" and rank > 0
        local nextRank = learned and type(maximum) == "number" and maximum - 25
        local needsTrainer = not learned or (nextRank and rank >= nextRank)
        local trainer = needsTrainer and nearestTrainer(skill[data.faction], data)
        local detail, destination
        if not needsTrainer then
            detail = skill.skill == 356 and "Cast Fishing near water and right-click the bobber when it splashes."
                or "Keep practising to raise your skill."
            if nextRank then detail = detail .. ("\nTrain the next rank at skill %d."):format(nextRank) end
        elseif trainer then
            local name, area, mapID, x, y = unpack(trainer)
            detail = (learned and "Ready to train the next rank.\n" or "")
                .. ("Trainer · %s\n%s · %.1f, %.1f"):format(name, area, x * 100, y * 100)
            destination = { title = name, icon = skill.icon, location = { mapID = mapID, x = x, y = y } }
        else
            detail = "Ask a guard in your capital city for directions to a trainer."
        end
        if skill.skill == 356 and not learned then detail = detail .. "\n\n" .. fishingInstructions end
        local title = ("|TInterface\\Icons\\%s:19:19|t  %s"):format(skill.icon, skill.name)
        local entry = card(label, title, detail, "amber")
        if destination and canPin(destination) then
            entry.actionLabel = "Find trainer"
            entry.action = function() startTrainerJourney(destination) end
        end
        cards[#cards + 1] = entry
    end
end

local autoOrigin

-- Auto-track deliberately runs from an invisible utility frame.  Background recommendations
-- must keep responding while the player moves without adding HUD clutter.
HolyPriestForeverAutoTracker = CreateFrame("Frame", nil, UIParent)
HolyPriestForeverAutoTrackElapsed = 0
HolyPriestForeverAutoTracker:Hide()
HolyPriestForeverAutoTracker:SetScript("OnUpdate", function(_, elapsed)
    if not HolyPriestForeverAutoTrack or (InCombatLockdown and InCombatLockdown()) then return end
    HolyPriestForeverAutoTrackElapsed = HolyPriestForeverAutoTrackElapsed + elapsed
    if HolyPriestForeverAutoTrackElapsed < 1 then return end
    HolyPriestForeverAutoTrackElapsed = 0
    local ok, mapID, x, y = pcall(playerMap)
    if not ok or not validPosition(x, y) then return end
    local changedMap = not autoOrigin or autoOrigin.mapID ~= mapID
    if changedMap or not validPosition(autoOrigin.x, autoOrigin.y)
        or math.abs(x - autoOrigin.x) >= .02 or math.abs(y - autoOrigin.y) >= .02 then
        refresh()
    end
end)

local function updateQuestButtons()
    if not frame:IsShown() then return end
    local tracked
    if C_SuperTrack and C_SuperTrack.GetSuperTrackedQuestID then
        local ok, id = pcall(trackedQuestID)
        if ok then tracked = id end
    end
    local pin = HolyPriestForeverWaypoint
    local pinID
    if type(pin) == "table" and validPosition(pin.x, pin.y) and waypointMatches(pin) then
        pinID = pin.questID
    end
    for _, view in ipairs(cardViews) do
        local quest = view.quest
        if view:IsShown() and quest and quest.id then
            local trackedHere = quest.id == tracked
            local place = quest.location
            local pinnedHere = quest.id == pinID and place and place.mapID == pin.mapID
                and place.x == pin.x and place.y == pin.y
            view.trackButton:SetText(view.mapPin and (pinnedHere and "Pinned" or "Map pin")
                or (trackedHere and "Tracking" or "Track quest"))
            view.navigateButton:SetText(ns.TripAction(quest))
            if view.routePrimary and view.routePrimary:IsShown() and view.routeNavigable then
                local action = ns.TripAction(quest)
                view.routePrimary:SetText(action)
                -- The primary button already skips this stop; avoid a second Skip beside it.
                if action == "Skip" then view.routeSkip:Hide() end
            end
        end
    end
end
ns.OnNavigationChanged = updateQuestButtons

local expandedPickupID
function routeUI.makeControls(view)
    view.routePrimary = button("Navigate", 110, 26, "BOTTOMLEFT", 26, 9, view, "primary")
    view.routePrimary:SetScript("OnClick", function()
        if not view.routeNavigable then
            openQuest(view.quest)
        elseif ns.IsNavigating(view.quest) then
            ns.SkipCurrent()
        else
            navigate(view.quest)
        end
        updateQuestButtons()
    end)
    view.routeSkip = button("Skip", 94, 24, "BOTTOMLEFT", 144, 10, view)
    view.routeSkip:SetScript("OnClick", function() routeUI.skip(view.quest) end)
    view.routeUndo = button("Undo", 58, 24, "BOTTOMLEFT", 244, 10, view)
    view.routeUndo:SetScript("OnClick", routeUI.undo)
    view.routeMore = button("More actions", 100, 24, "BOTTOMRIGHT", -12, 10, view)
    view.routeMore:SetScript("OnClick", function()
        routeUI.moreID = routeUI.moreID ~= view.quest.id and view.quest.id or nil
        refresh()
    end)
    view.routeHeader = CreateFrame("Button", nil, view)
    view.routeHeader:SetPoint("TOPLEFT")
    view.routeHeader:SetPoint("TOPRIGHT")
    view.routeHeader:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    view.routeHeader:SetScript("OnClick", function()
        routeUI.moreID = nil
        routeUI.inspected = routeUI.inspected ~= view.quest.id and view.quest.id or nil
        refresh()
    end)
    view.routeHighlight = view:CreateTexture(nil, "BORDER", nil, 2)
    view.routeHighlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    view.routeHighlight:SetVertexColor(.76, .59, .33, .38)
    view.routeHighlight:SetPoint("TOPLEFT", 2, -1)
    view.routeHighlight:SetPoint("TOPRIGHT", -2, -1)
    view.routeChevron = view.routeHeader:CreateTexture(nil, "ARTWORK")
    view.routeChevron:SetPoint("RIGHT", -8, 0)
    view.routeChevron:SetSize(14, 14)
end

function routeUI.layout(view, entry, active, height, worldMarkers)
    -- These views are pooled across tabs. Restore shared anchors and visibility on every reuse.
    view.label:SetShown(true)
    view.detail:SetShown(true)
    view.title:ClearAllPoints()
    view.title:SetPoint("TOPLEFT", view.label, "BOTTOMLEFT", 0, -4)
    view.title:SetWidth(394)
    view.marker:ClearAllPoints()
    view.marker:SetPoint("TOPLEFT", 8, -9)
    view.mapButton:SetWidth(122)
    view.trackButton:SetWidth(110)
    view.moreButton:SetWidth(110)
    view.moreButton:ClearAllPoints()
    view.moreButton:SetPoint("BOTTOMLEFT", 271, 11)
    if not (entry.routeStop or entry.routeEmpty or view.routePrimary) then return height end
    if not view.routePrimary then routeUI.makeControls(view) end
    view.routeMore:Hide()
    view.routeHighlight:SetShown(active == true)
    view.routeHeader:SetShown(entry.routeStop == true)
    view.routePrimary:SetShown(active == true)
    view.routeSkip:SetShown(active == true or entry.routeEmpty == true)
    view.routeUndo:SetShown((active or entry.routeEmpty) and lastSkipped ~= nil or false)
    if entry.routeEmpty then
        view.routeSkip:SetText("Restore")
        return height + 38
    end
    if not entry.routeStop then return height end
    view.routeSkip:SetText("Skip")
    view.navigateButton:Hide()
    view.routeNavigable = not not canNavigate(view.quest)
    local showMap = active and view.routeNavigable and canOpen(view.quest)
    local showTrack = active and view.trackButton:IsShown()
    local hasOptions = showMap or showTrack
    local optionsOpen = hasOptions and routeUI.moreID == view.quest.id
    view.routeMore:SetShown(hasOptions and not entry.pickupCount)
    view.routeMore:SetText(optionsOpen and "Fewer actions" or "More actions")
    view.trackButton:SetShown(optionsOpen and showTrack)
    view.mapButton:ClearAllPoints()
    view.mapButton:SetPoint("BOTTOMLEFT", 26, 40)
    view.trackButton:ClearAllPoints()
    view.trackButton:SetPoint("BOTTOMLEFT", showMap and 155 or 26, 40)
    view.moreButton:SetShown(active and entry.pickupCount ~= nil)
    if entry.pickupCount then
        view.moreButton:ClearAllPoints()
        view.moreButton:SetPoint("BOTTOMLEFT", 305, 8)
        -- Grouped offers use the same disclosure for quest titles and map actions.
        optionsOpen = active and expandedPickupID == view.quest.id and showMap
    end
    view.mapButton:SetShown(optionsOpen and showMap)
    if not view.routeNavigable then
        view.routePrimary:SetText(view.quest.location and "Show on map" or "Open quest log")
    end
    view.routeChevron:SetTexture(active and "Interface\\Buttons\\UI-MinusButton-UP" or "Interface\\Buttons\\UI-PlusButton-UP")
    view.title:SetWidth(371)
    if active then
        view.routeChevron:SetShown(entry.quest.id ~= routeUI.first)
        view.routeHeader:EnableMouse(entry.quest.id ~= routeUI.first)
        local headerHeight = 16 + view.title:GetStringHeight() + view.label:GetStringHeight()
        view.routeHeader:SetHeight(headerHeight)
        view.routeHighlight:SetHeight(headerHeight)
        return (optionsOpen and 98 or 67) + view.title:GetStringHeight() + view.label:GetStringHeight() + view.detail:GetStringHeight()
    end
    view.routeChevron:Show()
    view.routeHeader:EnableMouse(true)
    view.label:Hide()
    view.detail:Hide()
    view.title:ClearAllPoints()
    view.title:SetPoint("TOPLEFT", 38, -7)
    view.marker:ClearAllPoints()
    view.marker:SetPoint("TOPLEFT", 8, -9)
    local rowHeight = math.max(29, 14 + view.title:GetStringHeight())
    view.routeHeader:SetHeight(rowHeight)
    return rowHeight
end

local prepEmblems = {
    Drinks = "INV_Drink_10", Durability = "Trade_BlackSmithing", Professions = "Trade_Tailoring",
    ["Next trainer milestone"] = "Spell_Holy_PrayerOfHealing", ["Dungeon prep"] = "INV_Misc_Book_09",
}

local questSelection = {}
local function renderCards(entries, worldMarkers)
    local selectablePage = selected == "Quests" or selected == "Overview"
    if selectablePage then
        local firstID, found
        for _, entry in ipairs(entries) do
            if canOpen(entry.quest) then
                firstID = firstID or entry.quest.id
                if entry.quest.id == questSelection[selected] then found = true end
            end
        end
        if not found or (selected == "Overview" and firstID ~= questSelection.recommended) then
            questSelection[selected] = firstID
        end
        if selected == "Overview" then questSelection.recommended = firstID end
    end
    local first = entries[1]
    local firstID = first and first.routeStop and first.quest.id
    if routeUI.first ~= firstID then routeUI.inspected, routeUI.moreID = nil, nil end
    routeUI.first = firstID
    local inspectedExists = false
    for _, entry in ipairs(entries) do
        if entry.routeStop and entry.quest.id == routeUI.inspected then inspectedExists = true; break end
    end
    if not inspectedExists then routeUI.inspected = nil end
    local y = 0
    for index, entry in ipairs(entries) do
        local view = cardViews[index]
        if not view then
            view = CreateFrame("Button", nil, page)
            view.selection = view:CreateTexture(nil, "BORDER", nil, 2)
            view.selection:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
            view.selection:SetVertexColor(.76, .59, .33, .38)
            view.selection:SetPoint("TOPLEFT", 2, -1)
            view.selection:SetPoint("TOPRIGHT", -2, -1)
            view.questHover = view:CreateTexture(nil, "HIGHLIGHT")
            view.questHover:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
            view.questHover:SetVertexColor(.72, .56, .33, .18)
            view.questHover:SetAllPoints(view.selection)
            view:SetScript("OnClick", function()
                if (selected == "Quests" or selected == "Overview") and canOpen(view.quest) and questSelection[selected] ~= view.quest.id then
                    questSelection[selected] = view.quest.id
                    refresh()
                end
            end)
            view.routePrimary = false
            view:SetWidth(438)
            paint(view, "BACKGROUND", {.085, .066, .05, 1}):SetAllPoints()
            local leather = insetArtwork(view, parchment, 0, 0, 0, 0)
            leather:SetVertexColor(.27, .22, .17, .28)
            local rule = paint(view, "BORDER", {.43, .32, .19, .60})
            rule:SetPoint("BOTTOMLEFT", 8, 0)
            rule:SetPoint("BOTTOMRIGHT", -8, 0)
            rule:SetHeight(1)
            view.emblem, view.emblemRim = giltIcon(view, nil, 20)
            view.emblem:SetPoint("TOPLEFT", 7, -9)
            view.label = text(view, "GameFontHighlightSmall", 394)
            view.label:SetPoint("TOPLEFT", 38, -10)
            view.marker = view:CreateTexture(nil, "ARTWORK")
            view.marker:SetSize(18, 18)
            view.marker:SetPoint("TOPLEFT", 8, -9)
            view.title = text(view, "GameFontNormalLarge", 394)
            view.title:SetPoint("TOPLEFT", view.label, "BOTTOMLEFT", 0, -4)
            view.detail = text(view, "GameFontHighlight", 394)
            view.detail:SetPoint("TOPLEFT", view.title, "BOTTOMLEFT", 0, -4)
            view.detail:SetTextColor(unpack(colors.muted))
            view.detail:SetSpacing(3)
            for _, line in ipairs({view.label, view.title, view.detail}) do line:SetShadowOffset(0, 0) end
            view.mapButton = button("Show on map", 122, 26, "BOTTOMLEFT", 29, 11, view)
            view.trackButton = button("Track quest", 110, 26, "BOTTOMLEFT", 159, 11, view)
            view.navigateButton = button("Navigate", 104, 26, "BOTTOMLEFT", 277, 11, view, "primary")
            view.resetButton = button("Reset session", 122, 26, "BOTTOMLEFT", 29, 11, view)
            view.moreButton = button("", 110, 26, "BOTTOMLEFT", 271, 11, view)
            view.moreButton:SetScript("OnClick", function()
                expandedPickupID = expandedPickupID ~= view.quest.id and view.quest.id or nil
                renderCards(view.entries, view.worldMarkers)
            end)
            view.mapButton:SetScript("OnClick", function() if view.quest then openQuest(view.quest) end end)
            view.trackButton:SetScript("OnClick", function()
                if view.mapPin then navigate(view.quest, true)
                elseif view.quest then trackQuest(view.quest) end
                updateQuestButtons()
            end)
            view.navigateButton:SetScript("OnClick", function()
                if ns.IsNavigating(view.quest) then ns.SkipCurrent() else navigate(view.quest) end
                updateQuestButtons()
            end)
            view.resetButton:SetScript("OnClick", function() if view.action then view.action() end end)
            cardViews[index] = view
        end
        view:ClearAllPoints()
        view:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -y)
        view:Show()
        view.label:SetTextColor(unpack(colors[entry.accent]))
        view.title:SetTextColor(unpack(colors.white))
        view.detail:SetTextColor(unpack(colors.muted))
        local quest = entry.quest
        local questMarker = quest and (quest.pickup or quest.ready)
        view.emblem:SetShown(not questMarker)
        view.emblemRim:SetShown(not questMarker)
        if questMarker then
            setQuestArtwork(view.marker, quest)
        else
            view.marker:Hide()
            local emblem = quest and "INV_Misc_Map_01" or prepEmblems[entry.label] or pageEmblems[selected]
            view.emblem:SetTexture("Interface\\Icons\\" .. emblem)
        end
        view.label:SetText(entry.label)
        view.title:SetText(entry.title)
        local selectable = selectablePage and canOpen(quest)
        local chosen = selectable and quest.id == questSelection[selected]
        local showActions = not selectable or chosen
        local expanded = showActions and entry.pickupCount and expandedPickupID == quest.id
        view.detail:SetText(expanded and entry.expandedDetail or entry.detail)
        view.moreButton:SetShown(showActions and entry.pickupCount ~= nil)
        if entry.pickupCount then
            view.moreButton:SetText(expanded and "Show fewer" or entry.moreLabel or ("Show all %d"):format(entry.pickupCount))
            view.entries, view.worldMarkers = entries, worldMarkers
        else
            view.entries = nil
        end
        view.quest = entry.quest or false
        view.action = entry.action or false
        view.resetButton:SetText(entry.actionLabel or "Reset session")
        -- Grow for longer labels ("Mark nearest spot") instead of clipping them.
        view.resetButton:SetWidth(math.max(122, view.resetButton:GetFontString():GetStringWidth() + 28))
        view:EnableMouse(not not selectable)
        view.selection:SetShown(not not chosen)
        view.questHover:SetShown(selectable and not chosen or false)
        if selectable then view.selection:SetHeight(16 + view.label:GetStringHeight() + view.title:GetStringHeight()) end
        local showMap = showActions and canOpen(view.quest)
        view.mapButton:SetShown(not not showMap)
        local nativeTracking = worldMarkers and canTrack(view.quest)
        local showNavigate = showActions and canNavigate(view.quest)
        view.mapPin = not not (nativeTracking and canPin(view.quest))
        -- Navigate already tracks the quest, so a plain Track button would only duplicate it.
        -- Navigate covers tracking and pins, so cards offer no separate Track or Pin button.
        local secondAction = false
        view.nativeTracking = nativeTracking
        view.trackButton:SetShown(not not (showActions and secondAction))
        view.navigateButton:ClearAllPoints()
        view.mapButton:ClearAllPoints()
        view.trackButton:ClearAllPoints()
        view.navigateButton:SetPoint("BOTTOMLEFT", 29, 11)
        view.mapButton:SetPoint("BOTTOMLEFT", showNavigate and 141 or 29, 11)
        view.trackButton:SetPoint("BOTTOMLEFT", showNavigate and 271 or 159, 11)
        view.navigateButton:SetShown(not not showNavigate)
        view.resetButton:SetShown(not not view.action)
        if showMap then view.mapButton:SetText(view.quest.location and "Show on map" or "Open quest log") end
        local height = math.max(62, 29 + view.label:GetStringHeight() + view.title:GetStringHeight() + view.detail:GetStringHeight())
        if showMap or view.action then height = height + 38 end
        local active = entry.routeStop and entry.quest.id == (routeUI.inspected or firstID)
        height = routeUI.layout(view, entry, active, height, worldMarkers)
        view:SetHeight(height)
        y = y + height + 6
    end
    for index = #entries + 1, #cardViews do cardViews[index]:Hide() end
    local contentHeight = math.max(y - 6, 1)
    page:SetHeight(contentHeight)
    frame:SetHeight(math.max(294, math.min(510, 116 + contentHeight + (footerShown and 59 or 18))))
    updateQuestButtons()
end

-- Source: wowhandbook.com/news/night-watchmans-torch-duskwood/ (Sep 30, 2026)
-- and wowhandbook.com/news/savory-whimsyfin-delight-recipe/ (Nov 2, 2026), both for Forever.
-- The clue is all you see until you ask for a hint; the rest is the hint.
local rumors = {
    { title = "A light in the mist", clue = "A fallen watchman left a light in the mist.",
        prize = "Night Watchman's Torch",
        effect = "A torch you light from your bags. Burns 5 minutes and goes out in combat. Soulbound.",
        needs = "Nothing. No level, quest, profession or fight.",
        hint = "A fallen Night Watch guard lies somewhere in Duskwood, at one of nine spots, at any time of day. Click him to take his torch. Riding a loop with /target Night Watch Guard finds him fastest.",
        done = { 98372, 99267 },
        location = { mapID = 1431, name = "Duskwood", x = .236, y = .334 },
        spots = {
            { .170, .549, "Raven Hill, behind the houses" }, { .236, .334, "North of Raven Hill" },
            { .287, .333, "Raven Hill Cemetery" }, { .220, .730, "Addle's Stead, barn door" },
            { .301, .673, "East of Addle's Stead" }, { .476, .594, "Road south of the Twilight Grove" },
            { .455, .792, "Road south to Stranglethorn" }, { .661, .340, "Brightwood Grove" },
            { .688, .694, "South-west of Darkshire" },
        } },
    { title = "Strange fish in Redridge", clue = "They say the fish east of Everstill have a strange effect.",
        prize = "Savory Whimsyfin Delight",
        effect = "Turns you into an Orc Ninja or Orc Pirate for up to an hour. Raw Whimsyfin does something silly.",
        needs = "Fishing, Cooking 85, and Mild Spices from a cooking vendor.",
        hint = "Fish for Whimsyfin east of Lake Everstill. The recipe is a rare drop from Redridge creatures such as Great Goretusks, Redridge Thrashers and Blackrock Grunts; check the Auction House first, it can be traded.",
        location = { mapID = 1433, name = "Redridge Mountains", x = .608, y = .699 },
        spots = {
            { .608, .699, "River south of Stonewatch Keep" }, { .619, .706, "River south of Stonewatch Keep" },
            { .744, .624, "Water by the Tower of Ilgalar" }, { .272, .668, "Great Goretusks, for the recipe" },
        } },
}
-- True once you have done the secret (when the game can tell).
function rumors.found(rumor)
    if not (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) then return false end
    for _, id in ipairs(rumor.done or {}) do
        local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
        if ok and public(done) == true then return true end
    end
    return false
end
-- The spot closest to you (on the rumor's map), as a place Navigate can use.
function rumors.nearest(rumor)
    local best, bestDistance = rumor.spots and rumor.spots[1]
    local ok, mapID, x, y = pcall(playerMap)
    if ok and mapID == rumor.location.mapID and validPosition(x, y) then
        for _, spot in ipairs(rumor.spots or {}) do
            local distance = (spot[1] - x) ^ 2 + (spot[2] - y) ^ 2
            if not bestDistance or distance < bestDistance then best, bestDistance = spot, distance end
        end
    end
    if not best then return rumor.location end
    return { mapID = rumor.location.mapID, name = rumor.location.name, x = best[1], y = best[2], label = best[3],
        near = bestDistance ~= nil }
end
function rumors.details(rumor, full)
    local lines = { rumor.effect, "Needs: " .. rumor.needs }
    if full and rumor.spots then
        lines[#lines + 1] = "\nWhere to look"
        for _, spot in ipairs(rumor.spots) do
            lines[#lines + 1] = ("%s · %.1f, %.1f"):format(spot[3], spot[1] * 100, spot[2] * 100)
        end
    end
    return table.concat(lines, "\n")
end
local openRumor

local function rumorCards(mapID)
    local cards = {}
    local read = HolyPriestForeverRumors or {}
    for _, rumor in ipairs(rumors) do
        local localRumor = rumor.location.mapID == mapID
        if localRumor or read[rumor.location.mapID] then
            -- Glanceable: the clue and the prize. The full how-to appears once you asked for
            -- the hint; a secret you already have collapses to one line.
            local found = rumors.found(rumor)
            local hinted = read[rumor.location.mapID] == "hint"
            local detail
            if found then
                detail = "You have the " .. rumor.prize .. "."
            elseif hinted then
                detail = "Reward: " .. rumor.prize .. "\n" .. rumors.details(rumor, true)
            else
                detail = rumor.clue .. "\nReward: " .. rumor.prize
            end
            local entry = card((localRumor and "Nearby rumor" or rumor.location.name) .. (found and "  ·  Found" or ""),
                rumor.title, detail, found and "mint" or "copper")
            if hinted and not found and rumor.spots then
                entry.actionLabel = #rumor.spots > 1 and "Mark nearest spot" or "Mark on map"
                entry.action = function() navigate({ title = rumor.title, location = rumors.nearest(rumor) }) end
            else
                entry.actionLabel = "Read rumor"
                entry.action = function() openRumor(rumor) end
            end
            cards[#cards + 1] = entry
        end
    end
    if #cards == 0 then
        cards[1] = card("Rumors", "No clues noted yet", "Nearby rumors appear beside the Priest icon as you travel.", "amber")
    end
    return cards
end

local dungeonChecklistOpen = false
local function dungeonChecklistCards(data)
    local cards = {}
    local dungeons = ns.ReadDungeonChecklist(data)
    if not dungeons then
        return {card("Dungeon quests", "Checklist unavailable", "Check again out of combat.", "copper")}
    end
    for _, dungeon in ipairs(dungeons) do
        local label = "Dungeon"
        if dungeon.min then
            label = label .. " · Level " .. (dungeon.min == dungeon.max and dungeon.min or dungeon.min .. "–" .. dungeon.max)
        end
        if dungeon.zone then label = label .. " · " .. dungeon.zone end
        -- One glanceable line first; the full list sits behind "Full list".
        local counts = {}
        local function count(n, text) if n > 0 then counts[#counts + 1] = n .. " " .. text end end
        count(#dungeon.pickups, "to pick up")
        count(#dungeon.active, "in your log")
        count(#dungeon.ready, "ready to hand in")
        count(#dungeon.locked, "locked")
        local summary = #counts > 0 and table.concat(counts, " · ") or "Nothing to pick up yet."
        if #dungeon.pickups == 0 and dungeon.inLog > 0 then summary = summary .. "\nYou're set: take it on the run." end
        local sections = {}
        local function addSection(heading, lines)
            if #lines > 0 then sections[#sections + 1] = heading .. "\n" .. table.concat(lines, "\n") end
        end
        local pickups = {}
        for _, offer in ipairs(dungeon.pickups) do
            local place = offer.zone and (" · %s %.1f, %.1f"):format(offer.zone, offer.x * 100, offer.y * 100) or ""
            pickups[#pickups + 1] = ("%s\n  %s%s"):format(offer.title, offer.giver, place)
        end
        addSection("Pick up before the run", pickups)
        addSection("In your quest log", dungeon.active)
        addSection("Ready to turn in", dungeon.ready)
        addSection("Not yet available", dungeon.locked)
        addSection("Already done", dungeon.completed)
        local full = table.concat(sections, "\n\n")
        local first = dungeon.pickups[1]
        local entry
        if first then
            -- Navigate and Show on map take you to the first giver; the rest are in the list.
            -- Navigate walks you to every giver in turn: each quest you accept moves the arrow on.
            local queue = { name = dungeon.name }
            for _, offer in ipairs(dungeon.pickups) do
                offer.quest.queue, offer.quest.dungeon = queue, dungeon.name
                queue[#queue + 1] = offer.quest
            end
            local walk = #queue > 1 and ("\nNavigate walks you to all %d givers, starting with %s."):format(#queue, first.giver)
                or "\nNavigate takes you to " .. first.giver .. "."
            entry = card(label, dungeon.name, summary .. walk,
                dungeon.fits and "mint" or "amber", first.quest)
            entry.pickupCount = #dungeon.pickups
            entry.moreLabel = "Full list"
            entry.expandedDetail = summary .. "\n\n" .. full .. walk
        else
            entry = card(label, dungeon.name, summary .. (full ~= "" and "\n\n" .. full or ""), dungeon.fits and "mint" or "amber")
        end
        cards[#cards + 1] = entry
    end
    if #cards == 0 then
        cards[1] = card("Dungeon quests", "Nothing near your level", "No dungeon quests to pick up or hand in for your level right now.", "copper")
    end
    return cards
end

-- Open the journal straight on the dungeon quest list (slash command and Route card).
function ns.OpenDungeonChecklist()
    dungeonChecklistOpen = true
    selected = "Prep"
    prompt:Hide()
    if frame:IsShown() then scroll:SetVerticalScroll(0); refresh() else frame:Show() end
end

-- Quest search (Quests tab box and /holy find): where each matching quest is given out.
-- Kept in functions on routeUI: the main chunk has no room for more locals.
function routeUI.searchQuery()
    local box = frame.search
    local query = box and box:GetText() or ""
    query = query:match("^%s*(.-)%s*$")
    if tonumber(query) or #query >= 3 then return query end
end

function routeUI.searchCards(data)
    local query = routeUI.searchQuery()
    if not query then return nil end
    local results, total, otherFaction = ns.SearchQuests(query, data, 8)
    if not results then return nil end
    local cards = {}
    for _, result in ipairs(results) do
        local where = (result.zone ~= "" and result.zone .. " · " or "") .. ("%.1f, %.1f"):format(result.x * 100, result.y * 100)
        local detail = "Given by " .. result.giver .. "."
        if result.note then detail = detail .. "\n" .. result.note end
        local label, accent, quest
        local levels = "  ·  Level " .. result.level .. (result.min < result.level - 5 and (" (from " .. result.min .. ")") or "")
        if result.status == "open" or result.status == "locked" then
            label = (result.status == "open" and "Pick up" or "Not yet available") .. levels
            accent = result.status == "open" and "mint" or "amber"
            quest = { id = result.id, title = result.title, level = result.level, pickup = true,
                location = { mapID = result.mapID, name = result.zone, x = result.x, y = result.y } }
        else
            label = (result.status == "log" and "In your quest log" or "Done") .. levels
            accent = "copper"
            detail = detail .. "\n" .. where
        end
        cards[#cards + 1] = card(label, result.title, detail, accent, quest)
    end
    if total == 0 then
        local why = ("No quest in the add-on's quest data matches \"%s\" for your character."):format(query)
        if otherFaction > 0 then
            why = why .. ("\n%d %s only for the other faction."):format(otherFaction, otherFaction == 1 and "matches" or "match")
        end
        cards[1] = card("Quest search", "No quest found", why .. "\nQuests that exist only on Forever may be missing.", "amber")
    elseif total > #results then
        cards[#cards + 1] = card("Quest search", ("Showing %d of %d"):format(#results, total),
            "Type more of the name to narrow the list.", "amber")
    end
    return cards
end

-- Open the Quests tab on a search. One quest you can pick up now: start guiding to it too.
function ns.OpenQuestSearch(query)
    selected = "Quests"
    dungeonChecklistOpen = false
    prompt:Hide()
    if frame.search then frame.search:SetText(query or "") end
    if frame:IsShown() then scroll:SetVerticalScroll(0); refresh() else frame:Show() end
    if not query or query == "" then
        if frame.search then frame.search:SetFocus() end
        return
    end
    local data = snapshot(false, false)
    local results, total = data and ns.SearchQuests(query, data, 2)
    local only = results and total == 1 and results[1]
    if only and only.status == "open" then
        navigate({ id = only.id, title = only.title, level = only.level, pickup = true,
            location = { mapID = only.mapID, name = only.zone, x = only.x, y = only.y } })
        updateQuestButtons()
    end
end

function routeUI.makeSearch()
    local ok, box = pcall(CreateFrame, "EditBox", "HolyPriestForeverQuestSearch", frame, "SearchBoxTemplate")
    if not ok then box = CreateFrame("EditBox", "HolyPriestForeverQuestSearch", frame, "InputBoxTemplate") end
    box:SetSize(190, 20)
    box:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -24, -86)
    box:SetAutoFocus(false)
    box:SetMaxLetters(60)
    if box.Instructions then box.Instructions:SetText("Search all quests") end
    box:HookScript("OnTextChanged", function(self, userInput)
        -- Typing, the clear button and /holy find all land here.
        if self:IsShown() then scroll:SetVerticalScroll(0); refresh() end
    end)
    box:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:HookScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:HookScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Quest search")
        GameTooltip:AddLine("Type part of a quest name (or its ID) to see who gives it and where. Also /" .. ns.SlashName .. " find <name>.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    box:HookScript("OnLeave", function(self)
        if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    end)
    box:Hide()
    frame.search = box
end
routeUI.makeSearch()

refresh = function(turnedInID)
    local journalVisible = frame:IsShown() and not prompt:IsShown()
    local autoActive = HolyPriestForeverAutoTrack == true
    if not journalVisible and not autoActive then return end
    local showsRoute = journalVisible and selected == "Route"
    local showsOverview = journalVisible and selected == "Overview"
    local showsPrep = journalVisible and selected == "Prep"
    local data = snapshot(autoActive or showsRoute or showsOverview or (journalVisible and selected == "Quests"),
        showsOverview or showsPrep)
    -- All visible journal pages share the same live quest snapshot. Keep a
    -- route available for each one so changing tabs cannot leave a partial UI.
    local route = data and ns.BuildSmartRoute(data, showsRoute and 3 or 1)
    local auto = autoActive
    if data and (showsOverview or showsRoute or (autoActive and (auto or #route.stops == 0))) then
        data.pickup = (ns.FindNearbyPickup(data))
    end
    autoOrigin = auto and data or nil
    local worldMarkers = worldMarkersEnabled()
    if autoActive then ns.AutoNavigate(data, route) end
    if not journalVisible then return end
    sessionVisible = data ~= nil and selected == "Session"
    mode:SetShown(selected == "Prep" and data ~= nil)
    -- The Route tab has one control, the Guide switch. World markers is a display
    -- setting, so it sits with Playstyle in the Prep tab's footer.
    autoToggle:SetShown(showsRoute and data ~= nil)
    autoToggle:SetChecked(HolyPriestForeverAutoTrack == true)
    autoToggle:ClearAllPoints()
    autoToggle:SetPoint("BOTTOMLEFT", 20, 17)
    markersToggle:SetShown(selected == "Prep" and data ~= nil and worldMarkers ~= nil)
    markersToggle:ClearAllPoints()
    markersToggle:SetPoint("LEFT", mode, "RIGHT", 8, 0)
    markersToggle:SetText(worldMarkers and "World markers: On" or "World markers: Off")
    if (C_CVar and C_CVar.SetCVar) or SetCVar then markersToggle:Enable() else markersToggle:Disable() end
    copy:SetShown(sessionVisible)
    local showFooter = data ~= nil and (selected == "Prep" or selected == "Route" or selected == "Session")
    if footerShown ~= showFooter then
        footerShown = showFooter
        scroll:ClearAllPoints()
        scroll:SetPoint("TOPLEFT", 20, -116)
        scroll:SetPoint("BOTTOMRIGHT", -28, showFooter and 59 or 18)
    end
    mode:SetText("Playstyle: " .. styles[styleIndex()])
    frame.sectionTitle:SetText(selected)
    frame.search:SetShown(selected == "Quests" and data ~= nil)
    for _, name in ipairs(tabNames) do
        local active = name == selected
        local shade = active and 1 or 0.76
        tabs[name].icon:SetVertexColor(shade, shade, shade)
        tabs[name].indicator:SetShown(active)
    end
    if not data then
        subtitle:SetText("WoW: Forever")
        xpFill:Hide()
        renderCards({ card("Holy Priest", "Open this on your Priest", "The planner uses your Priest's current level and quest log.", "amber") })
        copy:Disable()
        return
    end
    local progress = data.xp and ("  ·  " .. math.floor(data.xp * 100) .. "% XP earned this level") or ""
    local where = data.place ~= "" and data.place or data.zone
    subtitle:SetText("Level " .. data.level .. (where ~= "" and ("  ·  " .. where) or "") .. progress)
    xpFill:SetWidth(math.max(1, 452 * (data.xp or 0)))
    xpFill:SetShown(data.xp ~= nil and data.xp > 0)
    if selected == "Quests" then
        renderCards(routeUI.searchCards(data) or questCards(data.quests), worldMarkers)
    elseif selected == "Route" then
        renderCards(routeCards(data, route), worldMarkers)
    elseif selected == "Rumors" then
        renderCards(rumorCards(data.mapID))
    elseif selected == "Session" then
        renderCards(sessionCards())
    else
        data.prep = prepSnapshot()
        data.talent = currentTalent()
        if selected == "Prep" then
            local cards = prepCards(data)
            if dungeonChecklistOpen then
                cards = dungeonChecklistCards(data)
            else
                addSecondaryProfessions(cards, data)
            end
            local entry = card("Dungeon prep", "Dungeon quests",
                dungeonChecklistOpen and "Dungeons near your level, with what to pick up before you go. Also /" .. ns.SlashName .. " dungeons."
                or "What to pick up before each dungeon near your level, and where.", "amber")
            entry.actionLabel = dungeonChecklistOpen and "Back to Prep" or "Show dungeons"
            entry.action = function()
                dungeonChecklistOpen = not dungeonChecklistOpen
                scroll:SetVerticalScroll(0)
                refresh()
            end
            table.insert(cards, 1, entry)
            renderCards(cards)
        else
            renderCards(overview(data, route), worldMarkers)
        end
    end
    copy:Enable()
end

function routeUI.skip(quest)
    if quest and quest.id then
        local id = quest.id
        lastSkipped = quest
        skippedStops[id] = quest.pickup and "pickup" or quest.ready and "turn-in" or "objective"
        local skipped = { [id] = true }
        for _, pickup in ipairs(quest.pickups or {}) do
            skippedStops[pickup.id] = "pickup"
            skipped[pickup.id] = true
        end
        if skippedStops[HolyPriestForeverPinnedQuestID] then HolyPriestForeverPinnedQuestID = nil end
        local pin = HolyPriestForeverWaypoint
        if type(pin) == "table" and pin.questID ~= nil and skipped[pin.questID] then ns.ClearSavedPin() end
        if ns.trip and ns.trip.quest.id ~= nil and skipped[ns.trip.quest.id] then ns.EndTrip() end
    else
        skippedStops = {}
        lastSkipped = nil
    end
    refresh()
end
function routeUI.undo()
    if not lastSkipped then return end
    skippedStops[lastSkipped.id] = nil
    for _, pickup in ipairs(lastSkipped.pickups or {}) do
        if skippedStops[pickup.id] == "pickup" then skippedStops[pickup.id] = nil end
    end
    HolyPriestForeverPinnedQuestID = lastSkipped.id
    lastSkipped = nil
    refresh()
end
-- The guide: the arrow, WoW's quest tracking and the map route all follow the
-- next route stop. Navigate on a card is a one-off manual trip on top of it.
function ns.SetGuide(enabled, announce)
    HolyPriestForeverAutoTrack = enabled
    HolyPriestForeverPinned = false
    if enabled then
        HolyPriestForeverAutoTracker:Show()
    else
        HolyPriestForeverAutoTracker:Hide()
        if ns.TripIsAuto() then ns.EndTrip() end
    end
    if announce then questFeedback(enabled and "Guide on: following your route." or "Guide off.") end
    refresh()
end

-- Skip the stop the arrow is on (route trip), or end a manual trip and return to the route.
function ns.SkipCurrent()
    local trip = ns.trip
    if not trip then return end
    local quest = trip.quest
    if trip.auto then
        routeUI.skip(quest)
    else
        ns.StopNavigation(quest)
        refresh()  -- with the guide on, this hands the arrow straight back to the route
    end
    updateQuestButtons()
end

autoToggle:SetScript("OnClick", function() ns.SetGuide(not HolyPriestForeverAutoTrack) end)
autoToggle:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Guide")
    GameTooltip:AddLine("The arrow, WoW's quest tracking and the map route follow your next stop and move on as you complete quests. Navigate on any quest guides you there instead until you arrive.", 1, 1, 1, true)
    GameTooltip:Show()
end)
autoToggle:SetScript("OnLeave", function(self)
    if GameTooltip and GameTooltip:IsOwned(self) then GameTooltip:Hide() end
end)
autoToggle:SetScript("OnHide", autoToggle:GetScript("OnLeave"))
markersToggle:SetScript("OnClick", function()
    if InCombatLockdown and InCombatLockdown() then
        questFeedback("Change world markers after combat.")
        return
    end
    local enabled = worldMarkersEnabled()
    local setter = (C_CVar and C_CVar.SetCVar) or SetCVar
    if enabled == nil or not setter then return end
    local ok = pcall(setter, worldMarkerCVar, enabled and "0" or "1")
    if not ok or worldMarkersEnabled() ~= (not enabled) then
        questFeedback("WoW couldn't change the world marker setting.")
    end
    refresh()
end)

for name, control in pairs(tabs) do
    local tab = name
    control:SetScript("OnClick", function()
        selected = tab
        scroll:SetVerticalScroll(0)
        prompt:Hide()
        refresh()
    end)
end

mode:SetScript("OnClick", function()
    HolyPriestForeverStyle = (styleIndex() % #styles) + 1
    talentDirty = true -- the leveling build skips Wand Specialization for "Mostly dungeons"
    prompt:Hide()
    refresh()
end)

copy:SetScript("OnClick", function()
    if prompt:IsShown() then
        prompt:Hide()
        refresh()
        return
    end
    local data = snapshot(true, true)
    if not data then return end
    data.prep = prepSnapshot()
    frame:SetHeight(510)
    prompt:Show()
    box:SetText(exportText(data))
    box:SetFocus()
    box:HighlightText()
end)

local function togglePanel()
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

do
    local advicePanel = CreateFrame("Frame", "HolyPriestForeverQuestOffer", UIParent, "BackdropTemplate")
    advicePanel:SetWidth(306)
    advicePanel:SetPoint("TOP", UIParent, "TOP", 0, -110)
    advicePanel:SetFrameStrata("DIALOG")
    advicePanel:SetClampedToScreen(true)
    advicePanel:SetBackdrop(dialogBackdrop)
    advicePanel:SetBackdropColor(0.075, 0.065, 0.050, 1)
    advicePanel:SetBackdropBorderColor(unpack(colors.border))
    journalInterior(advicePanel)
    insetArtwork(advicePanel, parchment, 7, -7, -7, 7):SetVertexColor(.32, .24, .17, .42)
    advicePanel:Hide()

    local heading = text(advicePanel, "GameFontNormal")
    heading:SetTextColor(unpack(colors.mint))
    heading:SetPoint("TOPLEFT", 15, -12)
    heading:SetText("|TInterface\\GossipFrame\\AvailableQuestIcon:14:14|t  Quest offer")
    local details = text(advicePanel, "GameFontHighlight", 276)
    details:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -6)
    details:SetSpacing(3)
    local source

    local function readOffer(api, ...)
        if not api then return nil end
        local ok, value = pcall(api, ...)
        if ok then return public(value) end
    end

    local function offerLine(offer, level)
        local title, id = public(offer.title), public(offer.questID)
        if type(title) ~= "string" or title == "" or type(id) ~= "number" or id <= 0 then return end
        local questLog = C_QuestLog or {}
        local questLevel = public(offer.questLevel)
        if type(questLevel) ~= "number" or questLevel <= 0 then
            questLevel = readOffer(questLog.GetQuestDifficultyLevel, id)
        end
        if type(questLevel) ~= "number" or questLevel <= 0 then
            local mapID = C_Map and readOffer(C_Map.GetBestMapForUnit, "player")
            for _, row in ipairs(ns.QuestPickups[mapID] or {}) do
                if row[1] == id then questLevel = row[3]; break end
            end
        end
        local tag = readOffer(questLog.GetQuestTagInfo, id)
        -- Same meaning as the journal: mint can be done now, amber should wait, muted is low value.
        local label, shade
        if public(offer.isTrivial) == true or readOffer(questLog.IsQuestTrivial, id) == true
            or type(questLevel) == "number" and questLevel > 0 and questLevel < level - 5 then
            label, shade = "Low priority for XP", colors.muted
        elseif tag and (groupTags[public(tag.tagID)] or public(tag.isElite) == true) then
            label, shade = "Save for a group", colors.amber
        elseif type(questLevel) ~= "number" or questLevel <= 0 then
            label, shade = "Level unconfirmed", colors.muted
        elseif questLevel > level + 2 then
            label, shade = "Save for later", colors.amber
        else
            label, shade = "Good level fit", colors.mint
        end
        local questRank = type(questLevel) == "number" and questLevel > 0 and (" · Level %d"):format(questLevel) or ""
        return ("%s\n%s"):format(title, tint(shade, label .. questRank))
    end

    for _, event in ipairs({"GOSSIP_SHOW", "GOSSIP_CLOSED", "QUEST_DETAIL", "QUEST_FINISHED",
        "QUEST_ACCEPTED", "PLAYER_REGEN_DISABLED", "PLAYER_ENTERING_WORLD"}) do
        pcall(advicePanel.RegisterEvent, advicePanel, event)
    end
    advicePanel:SetScript("OnEvent", function(_, event)
        if event == "GOSSIP_CLOSED" and source ~= "GOSSIP_SHOW" then return end
        if event == "QUEST_FINISHED" and source ~= "QUEST_DETAIL" then return end
        if event ~= "GOSSIP_SHOW" and event ~= "QUEST_DETAIL" then
            source = nil
            advicePanel:Hide()
            return
        end
        local _, class = UnitClass("player")
        local level = public(UnitLevel("player"))
        advicePanel:Hide()
        source = nil
        if public(class) ~= "PRIEST" or type(level) ~= "number"
            or (InCombatLockdown and InCombatLockdown()) then return end
        local offers
        if event == "GOSSIP_SHOW" then
            offers = C_GossipInfo and readOffer(C_GossipInfo.GetAvailableQuests)
        else
            offers = {{ title = readOffer(GetTitleText), questID = readOffer(GetQuestID) }}
        end
        if type(offers) ~= "table" then return end

        local lines, count = {}, 0
        for _, entry in ipairs(offers) do
            local offer = public(entry)
            local line = type(offer) == "table" and offerLine(offer, level)
            if line then
                count = count + 1
                if count <= 3 then lines[count] = line end
            end
        end
        if count == 0 then return end
        if count > #lines then lines[#lines + 1] = ("%d more · Select an offer to check it."):format(count - #lines) end
        heading:SetText(("|TInterface\\GossipFrame\\AvailableQuestIcon:14:14|t  %s"):format(count == 1 and "Quest offer" or "Quest offers"))
        details:SetText(table.concat(lines, "\n\n"))
        advicePanel:SetHeight(33 + heading:GetStringHeight() + details:GetStringHeight())
        source = event
        advicePanel:Show()
    end)
end

local launcher = CreateFrame("Button", "HolyPriestForeverLauncher", UIParent)
launcher:SetSize(32, 32)
launcher:SetFrameStrata("MEDIUM")
if Minimap then
    launcher:SetPoint("CENTER", Minimap, "LEFT", 1, -12)
else
    launcher:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -245, -171)
end
do
    local face = launcher:CreateTexture(nil, "ARTWORK")
    face:SetSize(24, 24)
    face:SetPoint("CENTER")
    face:SetTexture("Interface\\AddOns\\HolyPriestForever\\PriestIcon")
    face:SetTexCoord(0.12, 0.88, 0.12, 0.88)
    local mask = launcher:CreateMaskTexture()
    mask:SetAllPoints(face)
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    face:AddMaskTexture(mask)

    -- The stock tracking border has transparent padding on its right and bottom.
    local rim = launcher:CreateTexture(nil, "OVERLAY")
    rim:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    rim:SetSize(54, 54)
    rim:SetPoint("TOPLEFT")
    rim:SetVertexColor(1, 0.82, 0.55)
    launcher:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
end
-- One mouse target on the minimap. The notification only changes its artwork.
local cue = { kind = false }
do
    local mark = launcher:CreateTexture(nil, "OVERLAY", nil, 3)
    mark:SetPoint("BOTTOMRIGHT", launcher, "BOTTOMRIGHT", -1, 1)
    mark:SetSize(9, 9)
    mark:SetTexture("Interface\\AddOns\\HolyPriestForever\\AmberNotice")
    mark:Hide()
    cue.mark = mark
end

local function launcherTooltip(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(cue.title or "Holy Priest Journal")
    if cue.kind then
        GameTooltip:AddLine(cue.detail, 1, 1, 1, true)
        GameTooltip:AddLine(cue.hint, 1, .82, 0)
    end
    GameTooltip:AddLine("Click to open the journal.", 1, 1, 1)
    GameTooltip:AddLine("Right-click to turn the guide " .. (HolyPriestForeverAutoTrack and "off" or "on") .. ".", 1, 1, 1)
    GameTooltip:Show()
end

local function setLauncherCue(kind, title, detail, hint, action)
    if cue.kind == kind and cue.title == title and cue.detail == detail and cue.action == action then return end
    cue.kind, cue.title, cue.detail, cue.hint, cue.action = kind, title, detail, hint, action
    cue.mark:SetShown(kind ~= nil)
    if GameTooltip and GameTooltip:IsOwned(launcher) then launcherTooltip(launcher) end
end

launcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
launcher:SetScript("OnClick", function(self, mouseButton)
    if mouseButton == "RightButton" then
        ns.SetGuide(not HolyPriestForeverAutoTrack, true)
        launcherTooltip(self)
    elseif IsShiftKeyDown and IsShiftKeyDown() and cue.action then
        if not (InCombatLockdown and InCombatLockdown()) then cue.action() end
    else
        togglePanel()
    end
end)
launcher:SetScript("OnEnter", launcherTooltip)
launcher:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

do
    local talentNoticeKey
    local function readTalentNotice()
        local key = talentNoticeKey
        if openTalents() then
            HolyPriestForeverReadTalent = key
            refreshAmbient()
        end
    end
    refreshAmbient = function()
        local priest = public(select(2, UnitClass("player"))) == "PRIEST"
        local inCombat = InCombatLockdown and InCombatLockdown()
        local talent = priest and not inCombat and not frame:IsShown() and currentTalent()
        talentNoticeKey = talent and talent.name and talent.points > 0 and
            ("%s/%s/%d/%d"):format(talent.tree or "", talent.name, talent.rank, talent.points)
        if talentNoticeKey and talentNoticeKey ~= HolyPriestForeverReadTalent then
            refreshTravelCue(priest, true, true)
            setLauncherCue("talent",
                ("%s · Rank %d"):format(talent.name, talent.rank), talent.reason,
                "Shift-left-click to open Talents.", readTalentNotice)
        else
            refreshTravelCue(priest, inCombat)
        end
    end
end

do
    local nearby, currentMap, dismissedMap, reading, revealed
    local journey, arrival, elapsed
    local arrivalRadius, departureRadius = 40, 55
    local function stopJourney()
        journey, arrival = nil, nil
        launcher:SetScript("OnUpdate", nil)
    end

    startTrainerJourney = function(destination)
        if not navigate(destination, true) then return end
        stopJourney()
        if waypointMatches(destination.location) then
            journey, elapsed = { destination = destination }, 0
            launcher:SetScript("OnUpdate", function(_, delta)
                elapsed = elapsed + delta
                if elapsed < 1 then return end
                elapsed = 0
                refreshAmbient()
            end)
        end
        refreshAmbient()
    end

    local function trainerArrival(blocked)
        if not journey then return end
        local destination = journey.destination
        local place = destination.location
        if not waypointMatches(place) then stopJourney(); return end
        if blocked then return end
        local ok, mapID, x, y, width, height = pcall(playerMap)
        if not ok or not mapID then return end
        if mapID ~= place.mapID then
            if journey.announced then stopJourney() end
            return
        end
        if not validPosition(x, y) or type(width) ~= "number" or not (width > 0 and width < math.huge)
            or type(height) ~= "number" or not (height > 0 and height < math.huge) then return end
        local dx, dy = (place.x - x) * width, (place.y - y) * height
        local radius = journey.announced and departureRadius or arrivalRadius
        if dx * dx + dy * dy <= radius * radius then
            journey.announced = true
            return destination
        end
        if journey.announced then stopJourney() end
    end
    local note = CreateFrame("Frame", "HolyPriestForeverRumorNote", UIParent, "BackdropTemplate")
    note:SetWidth(326)
    note:SetPoint("TOPRIGHT", launcher, "BOTTOMLEFT", -7, -6)
    note:SetFrameStrata("DIALOG")
    note:SetClampedToScreen(true)
    note:SetBackdrop(dialogBackdrop)
    note:SetBackdropBorderColor(unpack(colors.amber))
    journalInterior(note)
    note:Hide()

    local seal = giltIcon(note, "Interface\\Icons\\INV_Scroll_03", 20)
    seal:SetPoint("TOPLEFT", 19, -14)
    local noteTitle = text(note, "GameFontNormalLarge", 258)
    noteTitle:SetPoint("TOPLEFT", 48, -16)
    noteTitle:SetShadowOffset(0, 0)
    noteTitle:SetTextColor(0.22, 0.10, 0.04)
    local noteText = text(note, "GameFontHighlight", 294)
    noteText:SetPoint("TOPLEFT", noteTitle, "BOTTOMLEFT", -29, -10)
    noteText:SetShadowOffset(0, 0)
    noteText:SetSpacing(3)
    noteText:SetTextColor(0.20, 0.12, 0.07)
    local paperBase = paint(note, "BORDER", {0.74, 0.59, 0.39, 1})
    paperBase:SetPoint("TOPLEFT", 10, -9)
    paperBase:SetPoint("BOTTOMRIGHT", -10, 47)
    local paper = insetArtwork(note, parchment, 10, -9, -10, 47)
    paper:SetVertexColor(1, .96, .87, .54)
    local hintButton = button("Ask for a hint", 137, 25, "BOTTOMLEFT", 16, 12, note)
    local laterButton = button("Leave it for later", 137, 25, "BOTTOMRIGHT", -16, 12, note)

    local function renderNote()
        local found = rumors.found(reading)
        local detail
        if found then
            -- Already yours: one line, nothing left to chase.
            detail = "You have the " .. reading.prize .. ".\n" .. reading.effect
        elseif revealed then
            local place = rumors.nearest(reading)
            local count = reading.spots and #reading.spots or 1
            detail = reading.hint .. "\n\nReward: " .. reading.prize .. "\n" .. rumors.details(reading)
                .. ("\n\n%s: %s · %.1f, %.1f"):format(count > 1 and (place.near and "Nearest" or "Start at") or place.name,
                    place.label or place.name, place.x * 100, place.y * 100)
                .. (count > 1 and ("\nAll %d spots are listed in Rumors."):format(count) or "")
        else
            detail = reading.clue .. "\n\nReward: " .. reading.prize
        end
        noteTitle:SetText(reading.title)
        noteText:SetText(detail)
        note:SetHeight(87 + noteTitle:GetStringHeight() + noteText:GetStringHeight())
        hintButton:SetText(revealed and (reading.spots and #reading.spots > 1 and "Mark nearest spot" or "Mark on map") or "Ask for a hint")
        hintButton:SetShown(not found and (not revealed
            or not not canNavigate({ title = reading.title, location = rumors.nearest(reading) })))
        laterButton:SetText((revealed or found) and "Close note" or "Leave it for later")
    end

    openRumor = function(rumor)
        reading, revealed = rumor, false
        HolyPriestForeverRumors = HolyPriestForeverRumors or {}
        HolyPriestForeverRumors[rumor.location.mapID] = HolyPriestForeverRumors[rumor.location.mapID] or true
        renderNote()
        -- Open beside the journal when read from it, clear of its tab column.
        note:ClearAllPoints()
        if frame:IsShown() then
            note:SetPoint("TOPLEFT", frame, "TOPRIGHT", 42, 0)
        else
            note:SetPoint("TOPRIGHT", launcher, "BOTTOMLEFT", -7, -6)
        end
        note:Show()
        refreshAmbient()
    end

    hintButton:SetScript("OnClick", function()
        if not revealed then
            revealed = true
            -- Remember the hint, so the journal card shows the full details from now on.
            HolyPriestForeverRumors[reading.location.mapID] = "hint"
            renderNote()
            if frame:IsShown() then refresh() end
        elseif navigate({ title = reading.title, location = rumors.nearest(reading) }) then
            if reading == nearby then dismissedMap = currentMap end
            note:Hide()
            refreshAmbient()
        end
    end)
    laterButton:SetScript("OnClick", function()
        if not revealed and reading == nearby then
            dismissedMap = currentMap
            refreshAmbient()
        end
        note:Hide()
    end)
    local function useTravelCue()
        if arrival then
            stopJourney()
            refreshAmbient()
        elseif note:IsShown() and reading == nearby then
            note:Hide()
        elseif nearby then
            openRumor(nearby)
        end
    end

    refreshTravelCue = function(priest, blocked, talentActive)
        if not priest and journey then stopJourney() end
        arrival = trainerArrival(blocked)
        local mapID = priest and C_Map and C_Map.GetBestMapForUnit
            and public(C_Map.GetBestMapForUnit("player")) or nil
        if mapID ~= currentMap then
            currentMap, nearby, dismissedMap = mapID, nil, nil
            note:Hide()
            for _, rumor in ipairs(rumors) do
                if rumor.location.mapID == mapID then nearby = rumor; break end
            end
        end
        if talentActive then return end
        if not blocked and arrival then
            setLauncherCue("trainer", "Trainer nearby",
                arrival.title, "Shift-left-click to dismiss.", useTravelCue)
        elseif not blocked and nearby and mapID ~= dismissedMap
            and not (HolyPriestForeverRumors and HolyPriestForeverRumors[mapID]) then
            setLauncherCue("rumor", "Nearby rumor",
                nearby.clue, "Shift-left-click to read the note.", useTravelCue)
        else
            setLauncherCue(nil)
        end
    end
end

frame:SetScript("OnShow", function()
    if SetPortraitTexture then SetPortraitTexture(frame.playerPortrait, "player") end
    if not talentRecommendation then talentDirty = true end
    refresh()
    refreshAmbient()
end)
frame:SetScript("OnHide", function()
    prompt:Hide()
    refreshAmbient()
end)
local sessionRefresh = 0
frame:SetScript("OnUpdate", function(_, elapsed)
    if not sessionVisible or prompt:IsShown() then return end
    sessionRefresh = sessionRefresh + elapsed
    if sessionRefresh >= 10 then
        sessionRefresh = 0
        renderCards(sessionCards())
    end
end)

local sessionEvents = { PLAYER_ENTERING_WORLD = true, PLAYER_XP_UPDATE = true, PLAYER_LEVEL_UP = true, QUEST_TURNED_IN = true }
local questEvents = {
    PLAYER_ENTERING_WORLD = true, PLAYER_LEVEL_UP = true, QUEST_LOG_UPDATE = true,
    QUEST_TURNED_IN = true, QUEST_ACCEPTED = true, QUEST_REMOVED = true,
    ZONE_CHANGED_NEW_AREA = true, PLAYER_REGEN_DISABLED = true, PLAYER_REGEN_ENABLED = true,
}
local function xpState()
    return public(UnitLevel("player")), UnitXP and public(UnitXP("player")), UnitXPMax and public(UnitXPMax("player"))
end

resetSession = function()
    companion.ResetSession(xpState())
    questFeedback("Session reset.")
    refresh()
end

for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE", "QUEST_LOG_UPDATE",
    "QUEST_TURNED_IN", "QUEST_ACCEPTED", "QUEST_REMOVED", "GROUP_ROSTER_UPDATE", "PLAYER_EQUIPMENT_CHANGED", "SKILL_LINES_CHANGED", "ZONE_CHANGED_NEW_AREA",
    "BAG_UPDATE_DELAYED", "UPDATE_INVENTORY_DURABILITY", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
    "GET_ITEM_INFO_RECEIVED", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
    frame:RegisterEvent(event)
end
local talentEvents = {
    PLAYER_LOGIN = true, PLAYER_ENTERING_WORLD = true, PLAYER_LEVEL_UP = true, PLAYER_REGEN_ENABLED = true,
    TRAIT_CONFIG_UPDATED = true, TRAIT_CONFIG_LIST_UPDATED = true, TRAIT_TREE_CURRENCY_INFO_UPDATED = true,
    CHARACTER_POINTS_CHANGED = true,
}
for event in pairs(talentEvents) do
    if not frame:IsEventRegistered(event) then pcall(frame.RegisterEvent, frame, event) end
end
frame:RegisterEvent("CVAR_UPDATE")
pcall(frame.RegisterEvent, frame, "USER_WAYPOINT_UPDATED")
pcall(frame.RegisterEvent, frame, "SUPER_TRACKING_CHANGED")
pcall(frame.RegisterEvent, frame, "ADDON_ACTION_BLOCKED")
pcall(frame.RegisterEvent, frame, "ADDON_ACTION_FORBIDDEN")
frame:SetScript("OnEvent", function(self, event, ...)
    if event == "QUEST_ACCEPTED" or event == "QUEST_TURNED_IN" or event == "QUEST_REMOVED" or event == "PLAYER_LEVEL_UP" then
        ns.Brain.ForgetDungeons()
    end
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        local addon, action = ...
        if public(addon) == "HolyPriestForever" and type(public(action)) == "string" then
            HolyPriestForeverLastBlockedAction = action
        end
        return
    end
    if event == "USER_WAYPOINT_UPDATED" or event == "SUPER_TRACKING_CHANGED" then
        if event == "USER_WAYPOINT_UPDATED" then refreshAmbient() else routeUI.followTracker() end
        updateQuestButtons()
        return
    end
    if event == "CVAR_UPDATE" then
        local name = public(...)
        if type(name) == "string" and name:lower() == worldMarkerCVar:lower() then refresh() end
        return
    end
    if event and talentEvents[event] then talentDirty = true end
    if event and (talentEvents[event] or event == "PLAYER_REGEN_DISABLED" or event == "ZONE_CHANGED_NEW_AREA") then
        refreshAmbient()
    end
    local turnedInID = event == "QUEST_TURNED_IN" and public((...)) or nil
    if type(turnedInID) == "number" then
        skippedStops[turnedInID] = nil
        if lastSkipped and lastSkipped.id == turnedInID then lastSkipped = nil end
        ns.HideTravelArrow(turnedInID)
    end
    -- Finishing the objectives turns the trip into a hand-in instead of ending it.
    -- (Opening the map also fires QUEST_LOG_UPDATE, so a hand-in trip must not stop here.)
    local travel = ns.trip and ns.trip.quest
    if event == "QUEST_LOG_UPDATE" and travel and travel.id and not travel.ready and not travel.pickup
        and C_QuestLog and C_QuestLog.IsComplete and public(C_QuestLog.IsComplete(travel.id)) == true then
        local found, handIn = pcall(questLocation, travel.id, {}, nil, true)
        if found and handIn then
            travel.ready, travel.location = true, handIn
            ns.ShowTravelArrow()
            ns.RedrawMapLine()
            questFeedback("Objectives done: heading to the hand-in for " .. travel.title .. ".")
        else
            ns.EndTrip()
        end
    end
    if event == "PLAYER_REGEN_ENABLED" and ns.pendingUntrack then ns.Untrack(ns.pendingUntrack) end
    if event and questEvents[event] then questCache = nil end
    ns.ObserveRotation(event, ...)
    if event and event:sub(1, 15) == "UNIT_SPELLCAST_" then return end
    if event == "QUEST_TURNED_IN" or event == "QUEST_LOG_UPDATE" or event == "PLAYER_REGEN_ENABLED"
        or event == "PLAYER_ENTERING_WORLD" then
        updateQuestWaypoint(turnedInID)
    end
    if sessionEvents[event] then
        local level, xp, maxXP = xpState()
        companion.Observe(event, level, xp, maxXP, ...)
    elseif event then
        companion.Observe(event)
    end
    if event == "PLAYER_LOGIN" and AddonCompartmentFrame and AddonCompartmentFrame.RegisterAddon then
        AddonCompartmentFrame:RegisterAddon({
            text = "Holy Priest Planner", icon = "Interface\\Icons\\Spell_Holy_Renew",
            notCheckable = true, func = togglePanel,
        })
    end
    local dataInfo = ns.QuestDataInfo
    if event == "PLAYER_LOGIN" and dataInfo and HolyPriestForeverQuestDataSeen ~= dataInfo.version then
        HolyPriestForeverQuestDataSeen = dataInfo.version
        -- Chat added at PLAYER_LOGIN is wiped while the client rebuilds chat on /reload,
        -- so the notice waits until chat has settled.
        local notice = ("Quest data updated to QuestieDB %s: %d new quests, %d removed."):format(
            dataInfo.version, dataInfo.added or 0, dataInfo.removed or 0)
        if C_Timer and C_Timer.After then
            C_Timer.After(5, function() questFeedback(notice) end)
        else
            questFeedback(notice)
        end
    end
    if event == "PLAYER_LOGIN" then
        -- The guide is on unless the player turned it off; the old pinned panel is retired.
        if HolyPriestForeverAutoTrack == nil then HolyPriestForeverAutoTrack = true end
        HolyPriestForeverPinned = false
        if HolyPriestForeverAutoTrack then HolyPriestForeverAutoTracker:Show() end
    end
    if event == "PLAYER_LOGIN" and WorldMapFrame and WorldMapFrame.HookScript
        and not HolyPriestForeverMapRouteHooked then
        HolyPriestForeverMapRouteHooked = true
        WorldMapFrame:HookScript("OnShow", function()
            ns.DrawMapRouteSoon()
        end)
        -- A "Show on map" preview lasts while the map is open; then the trip's line returns.
        WorldMapFrame:HookScript("OnHide", function() ns.mapPreview = nil end)
        if C_Timer and C_Timer.NewTicker then
            C_Timer.NewTicker(.5, function()
                local queue = ns.trip and ns.trip.queue
                if queue and C_QuestLog and C_QuestLog.IsOnQuest and not (InCombatLockdown and InCombatLockdown()) then
                    local collected = 0
                    for index = #queue, 1, -1 do
                        local ok, onQuest = pcall(C_QuestLog.IsOnQuest, queue[index].id)
                        if ok and public(onQuest) == true then
                            table.remove(queue, index)
                            collected = collected + 1
                        end
                    end
                    -- Navigating anywhere else already ended the trip (navigate resets the queue).
                    if #queue == 0 then
                        local name = queue.name or "the dungeon"
                        ns.EndTrip()
                        questFeedback("All quests for " .. name .. " collected.")
                    elseif collected > 0 then
                        -- You took a quest: on to the next giver, one on this map first.
                        local here = C_Map and C_Map.GetBestMapForUnit and public(C_Map.GetBestMapForUnit("player"))
                        local nextQuest = queue[1]
                        for _, quest in ipairs(queue) do
                            if quest.location.mapID == here then nextQuest = quest; break end
                        end
                        navigate(nextQuest)
                    end
                end
                local quest = ns.RouteLineQuest()
                if not quest or (InCombatLockdown and InCombatLockdown()) then return end
                if type(quest.id) == "number" and C_QuestLog and C_QuestLog.IsOnQuest then
                    local ok, onQuest = pcall(C_QuestLog.IsOnQuest, quest.id)
                    onQuest = ok and public(onQuest)
                    -- An offer you accepted, or a log quest you handed in or dropped.
                    if type(onQuest) == "boolean" and onQuest == (quest.pickup == true) then
                        if quest == ns.mapPreview then
                            ns.mapPreview = nil
                            ns.RedrawMapLine()
                        else
                            ns.EndTrip()
                        end
                        return
                    end
                end
                -- The trail starts at you, so it follows you while the map is open.
                if WorldMapFrame:IsShown() then ns.DrawMapRoute(quest) end
            end)
        end
        WorldMapFrame:HookScript("OnSizeChanged", function()
            ns.DrawMapRouteSoon()
        end)
        if hooksecurefunc and WorldMapFrame.OnMapChanged then
            hooksecurefunc(WorldMapFrame, "OnMapChanged", function()
                ns.DrawMapRouteSoon()
            end)
        end
        -- The dots sit in a clipping frame outside the canvas: follow its zoom as it happens.
        if hooksecurefunc and WorldMapFrame.OnCanvasScaleChanged then
            hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function()
                local route = HolyPriestForeverMapRouteFrame
                local clipScale = route and route.clip and route.clip:GetEffectiveScale()
                if clipScale and clipScale > 0 then
                    route:SetScale(route.canvas:GetEffectiveScale() / clipScale)
                end
            end)
        end
    end
    if self:IsShown() or HolyPriestForeverAutoTrack then
        refresh(turnedInID)
    end
end)

SLASH_HOLYPRIESTFOREVER1 = "/holy"
ns.SlashName = "holy"
SLASH_HOLYPRIESTFOREVER2 = "/holypriest"
SlashCmdList.HOLYPRIESTFOREVER = function(arguments)
    local command = plain(arguments):match("^%s*(.-)%s*$"):lower()
    local search = command == "find" and "" or plain(arguments):match("^%s*[Ff][Ii][Nn][Dd]%s+(.-)%s*$")
    if search then
        ns.OpenQuestSearch(search)
    elseif command == "dungeons" or command == "dungeon" then
        ns.OpenDungeonChecklist()
    elseif command == "pin" or command == "guide" then
        ns.SetGuide(not HolyPriestForeverAutoTrack, true)
    elseif command == "reset" then
        resetSession()
    else
        togglePanel()
    end
end
