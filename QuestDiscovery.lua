local _, ns = ...
local UNKNOWN_COMPLETION = {}

local function public(value)
    if not (issecretvalue and issecretvalue(value)) then return value end
end

local function read(api, ...)
    if not api then return nil end
    local ok, value = pcall(api, ...)
    if ok then return public(value) end
end

-- Profession rank, or nil when the game does not report it.
local function skillRank(skill)
    local info = C_SkillInfo and read(C_SkillInfo.GetSkillLineInfoByID, skill)
    local rank = type(info) == "table" and public(info.rank)
    if type(rank) == "number" then return rank end
end

-- Reputation in points from Neutral (QuestieDB's scale), or nil when unreadable.
local function reputation(faction)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local info = read(C_Reputation.GetFactionDataByID, faction)
        local value = type(info) == "table" and public(info.currentStanding)
        if type(value) == "number" then return value end
    end
    if GetFactionInfoByID then
        local ok, _, _, _, _, _, value = pcall(GetFactionInfoByID, faction)
        value = ok and public(value)
        if type(value) == "number" then return value end
    end
end

local function knowsSpell(spell)
    for _, api in ipairs({ IsPlayerSpell, IsSpellKnown }) do
        if read(api, spell) == true then return true end
    end
    return false
end

local function pickupRequirements(data, isComplete)
    local questLog = C_QuestLog
    local function active(id) return read(questLog.IsOnQuest, id) == true end
    local function prerequisites(group, alternatives)
        for _, id in ipairs(group) do if isComplete(id) ~= true then return false end end
        for _, id in ipairs(alternatives) do if isComplete(id) == true then return true end end
        return #alternatives == 0
    end
    -- Further QuestieDB requirements. Anything the game cannot confirm keeps the quest out.
    local function extraRequirements(extra)
        if not extra then return true end
        for _, id in ipairs(extra.x or {}) do
            if active(id) or isComplete(id) == true then return false end
        end
        if extra.b and (active(extra.b) or isComplete(extra.b) == true) then return false end
        if extra.p and extra.p ~= data.parent and not active(extra.p) then return false end
        if extra.u and isComplete(extra.u) == true then return false end
        if extra.w and not (active(extra.w) or isComplete(extra.w) == true) then return false end
        if extra.d and active(extra.d) then return false end
        if extra.s then
            local rank = skillRank(extra.s[1])
            if not rank or rank < extra.s[2] then return false end
        end
        if extra.rn then
            local value = reputation(extra.rn[1])
            if not value or value < extra.rn[2] then return false end
        end
        if extra.rx then
            local value = reputation(extra.rx[1])
            if not value or value > extra.rx[2] then return false end
        end
        if extra.sp and not knowsSpell(extra.sp) then return false end
        if extra.nsp and knowsSpell(extra.nsp) then return false end
        return true
    end
    local race = UnitRace and public(select(3, UnitRace("player")))
    -- Forever's own races sit above the classic IDs (bits 33 and 34 in QuestieDB's faction masks),
    -- so do not cap the race ID at the classic eleven.
    local raceBit = type(race) == "number" and race > 0 and race <= 53 and 2 ^ (race - 1)
    local faction = data.faction == "Alliance" and "A" or data.faction == "Horde" and "H"
    return function(row, maxQuestLevel)
        local _, _, level, min, _, side, _, _, races, group, single, nextQuest, max, extra = unpack(row)
        return level >= data.level - 5 and level <= data.level + maxQuestLevel
            and data.level >= min and (max == 0 or data.level <= max)
            and (side == "AH" or side == faction) and (races == 0 or raceBit and math.floor(races / raceBit) % 2 == 1)
            and prerequisites(group, single)
            and (nextQuest == 0 or nextQuest > 0 and read(questLog.IsOnQuest, nextQuest) == false
                and isComplete(nextQuest) == false)
            and extraRequirements(extra)
    end
end

local rowOf  -- one row of QuestPickups by quest ID
local function pickupRow(id)
    if not rowOf then
        rowOf = {}
        for _, rows in pairs(ns.QuestPickups or {}) do
            for _, row in ipairs(rows) do rowOf[row[1]] = row end
        end
    end
    return rowOf[id]
end

-- Whether you can take a quest (a row of QuestPickups): "ready", "wait" when only your level is
-- too low (and the level it takes), or nil. maxAbove is how many levels the quest may be above yours. A quest you only get
-- during another one (the chapters of The Green Hills of Stranglethorn) counts if you can take that.
function ns.PickupState(row, level, faction, maxAbove, nested)
    local id, min, parent = row[1], row[4], row[14] and row[14].p
    local function isComplete(quest) return read(C_QuestLog.IsQuestFlaggedCompleted, quest) end
    if isComplete(id) ~= false or read(C_QuestLog.IsOnQuest, id) ~= false then return end
    local from = math.max(level, min)
    if parent and read(C_QuestLog.IsOnQuest, parent) ~= true then
        local above = not nested and pickupRow(parent)
        if not (above and ns.PickupState(above, level, faction, maxAbove, true)) then return end
        from = math.max(from, above[4])
    end
    if not pickupRequirements({ level = from, faction = faction, parent = parent }, isComplete)(row, maxAbove) then return end
    return from == level and "ready" or "wait", from
end

local function findPickup(data)
    local best, bestScore
    local questLog = C_QuestLog
    local completion, namedOffers = {}, {}
    local function isComplete(id)
        local state = completion[id]
        if state == nil then
            state = read(questLog.IsQuestFlaggedCompleted, id)
            if type(state) ~= "boolean" then state = UNKNOWN_COMPLETION end
            completion[id] = state
        end
        return state
    end
    local function eligible(id)
        return not (data.skipped and data.skipped[id] == "pickup")
            and read(questLog.IsOnQuest, id) == false and isComplete(id) == false
            and read(questLog.IsQuestTrivial, id) ~= true
    end
    local function consider(id, title, level, x, y, starter)
        if level and (level < data.level - 5 or level > data.level + 2) then return end
        if starter and starter ~= "" then
            namedOffers[id] = { id = id, title = title, starter = starter, x = x, y = y }
        end
        local dx, dy = x - data.x, y - data.y
        local score = math.sqrt(dx * dx + dy * dy) + (level and math.abs(level - data.level) * .04 or 0)
        if not bestScore or score < bestScore or score == bestScore and id < best.id then
            bestScore = score
            best = { id = id, title = title, level = level, pickup = true, starter = starter,
                location = { mapID = data.mapID, name = data.zone, x = x, y = y } }
        end
    end
    local offers = C_QuestLine and C_QuestLine.GetAvailableQuestLines
        and read(C_QuestLine.GetAvailableQuestLines, data.mapID)
    for _, entry in ipairs(type(offers) == "table" and offers or {}) do
        local offer = public(entry)
        if offer and public(offer.isQuestStart) then
            local id, title = public(offer.questID), public(offer.questName)
            local x, y = public(offer.x), public(offer.y)
            if type(id) == "number" and type(title) == "string" and title ~= ""
                and type(x) == "number" and x >= 0 and x <= 1
                and type(y) == "number" and y >= 0 and y <= 1 and eligible(id) then
                local level = read(questLog.GetQuestDifficultyLevel, id)
                if type(level) ~= "number" or level <= 0 then level = nil end
                consider(id, title, level, x, y)
            end
        end
    end
    -- WoW only lists quest-line starts live, so givers of ordinary quests (Dun Modr's)
    -- never show up there. Fill in from the catalogue, but only for givers close by
    -- (within about 300 yards): cheap to check, and talking to one who has nothing for
    -- you rules them out (ns.GiverIsEmpty) until a hand-in or a new level.
    data.laterNearby = nil
    if type(data.mapWidth) == "number" and type(data.mapHeight) == "number" and type(data.level) == "number"
        and ns.QuestPickups then
        local fits = pickupRequirements(data, isComplete)
        local laterYards
        for _, row in ipairs(ns.QuestPickups[data.mapID] or {}) do
            local id, title, level, _, starter, _, x, y = unpack(row)
            local dx, dy = (x - data.x) * data.mapWidth, (y - data.y) * data.mapHeight
            local yards = math.sqrt(dx * dx + dy * dy)
            if yards <= 300 and not (ns.GiverIsEmpty and ns.GiverIsEmpty(starter)) and eligible(id) then
                if fits(row, 2) then
                    consider(id, title, level, x, y, starter)
                elseif level > data.level + 2 and fits(row, 6) and (not laterYards or yards < laterYards) then
                    -- Worth a mention, so you know the guide saw it: too high for now.
                    laterYards = yards
                    data.laterNearby = { title = title, level = level, starter = starter }
                end
            end
        end
    end
    local giver = best and namedOffers[best.id]
    if giver and math.abs(best.location.x - giver.x) <= .002 and math.abs(best.location.y - giver.y) <= .002 then
        best.starter = giver.starter
        local pickups = {}
        for _, offer in pairs(namedOffers) do
            if offer.starter == giver.starter and offer.x == giver.x and offer.y == giver.y then
                pickups[#pickups + 1] = offer
            end
        end
        if #pickups > 1 then
            table.sort(pickups, function(a, b) return a.id < b.id end)
            best.pickups = pickups
        end
    end
    return best, bestScore
end

-- Givers you talked to who offered nothing: skipped by the catalogue fill-in above
-- until a hand-in or a new level could unlock something. Keyed by NPC name.
local emptyGivers = {}
function ns.GiverIsEmpty(name) return name ~= nil and emptyGivers[name] == true end
do
    local watcher = CreateFrame("Frame")
    for _, event in ipairs({ "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_TURNED_IN", "PLAYER_LEVEL_UP" }) do
        pcall(watcher.RegisterEvent, watcher, event)
    end
    watcher:SetScript("OnEvent", function(_, event)
        if event == "QUEST_TURNED_IN" or event == "PLAYER_LEVEL_UP" then
            emptyGivers = {}
            return
        end
        local name = UnitName and public(UnitName("npc"))
        if type(name) ~= "string" or name == "" then return end
        local count
        if event == "QUEST_DETAIL" then
            count = 1
        elseif event == "QUEST_GREETING" then
            count = read(GetNumAvailableQuests)
        else
            local offers = C_GossipInfo and read(C_GossipInfo.GetAvailableQuests)
            count = type(offers) == "table" and #offers or nil
        end
        if type(count) == "number" then emptyGivers[name] = count == 0 or nil end
    end)
end

-- Returns the pickup and its score (map distance plus level difference; lower is better).
function ns.FindNearbyPickup(data)
    if not (data.mapID and data.x and data.y
        and C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsQuestFlaggedCompleted)
        or (InCombatLockdown and InCombatLockdown()) then return nil end
    local ok, pickup, score = pcall(findPickup, data)
    if ok and pickup then return pickup, score end
end

-- Yards on foot from you to a place, also in another zone (see ns.WayYards).
function ns.TravelYards(data, location) return ns.WayYards(data, location, 150) end

-- Where to go next when nothing nearby fits: for each zone, how many quests in the
-- catalogue this character could pick up there, and the giver who offers the most.
-- An estimate (the catalogue is not proof an NPC offers them live), so it only ranks zones.
function ns.RankQuestZones(data, mapIDs)
    if not (data.level and C_QuestLog and C_QuestLog.IsOnQuest and C_QuestLog.IsQuestFlaggedCompleted) then return {} end
    local questLog = C_QuestLog
    local function isComplete(id)
        local state = read(questLog.IsQuestFlaggedCompleted, id)
        if type(state) ~= "boolean" then return UNKNOWN_COMPLETION end
        return state
    end
    local fits = pickupRequirements(data, isComplete)
    local ranked = {}
    for _, mapID in ipairs(mapIDs) do
        local counted, givers, count = {}, {}, 0
        for _, row in ipairs(ns.QuestPickups and ns.QuestPickups[mapID] or {}) do
            local id = row[1]
            if not counted[id] and fits(row, 2) and read(questLog.IsOnQuest, id) == false
                and isComplete(id) == false and read(questLog.IsQuestTrivial, id) ~= true then
                counted[id] = true
                local key = row[5] .. "@" .. row[7] .. "," .. row[8]
                local giver = givers[key]
                if not giver then
                    giver = { name = row[5], x = row[7], y = row[8], count = 0 }
                    givers[key] = giver
                end
                -- At most three per giver: one NPC with a long list of event or mission
                -- quests (Duskwood's Field Captain) must not outweigh a real town.
                if giver.count < 3 then
                    giver.count = giver.count + 1
                    count = count + 1
                end
            end
        end
        if count > 0 then
            -- The busiest town: givers within about a town's width of each other count together.
            local best
            for _, giver in pairs(givers) do
                giver.nearby = 0
                for _, other in pairs(givers) do
                    local dx, dy = giver.x - other.x, giver.y - other.y
                    if dx * dx + dy * dy <= .05 * .05 then giver.nearby = giver.nearby + other.count end
                end
            end
            for _, giver in pairs(givers) do
                if not best or giver.nearby > best.nearby or giver.nearby == best.nearby
                    and (giver.count > best.count or giver.count == best.count and giver.name < best.name) then
                    best = giver
                end
            end
            local far = ns.TravelYards(data, { mapID = mapID, x = best.x, y = best.y }) == math.huge
            ranked[#ranked + 1] = { mapID = mapID, count = count, giver = best, far = far }
        end
    end
    -- Most quests first, but a zone across the sea needs clearly more to be worth the
    -- boat; on a tie, the zone you are in, then the listed order.
    for index, zone in ipairs(ranked) do zone.order, zone.worth = index, zone.count * (zone.far and .6 or 1) end
    table.sort(ranked, function(a, b)
        if a.worth ~= b.worth then return a.worth > b.worth end
        if (a.mapID == data.mapID) ~= (b.mapID == data.mapID) then return a.mapID == data.mapID end
        return a.order < b.order
    end)
    return ranked
end

-- Levelling zones by map ID, from the level you can start them.
local LEVEL_ZONES = {
    Alliance = { {10, 1436, 1432, 1439}, {18, 1433, 1439}, {22, 1431, 1437, 1440},
        {30, 1434, 1417, 1443}, {40, 1446, 1444, 1425}, {50, 1449, 1448, 1422} },
    Horde = { {10, 1413, 1421}, {18, 1442, 1424}, {22, 1440, 1424, 1441},
        {30, 1434, 1417, 1443}, {40, 1446, 1444, 1425}, {50, 1449, 1448, 1422} },
}

-- The zones for your level, then the bands either side, ranked by how many quests
-- you could pick up there (see RankQuestZones). Empty below level 10 or off the list.
local zoneCache
function ns.ForgetZones() zoneCache = nil end
function ns.NextZones(data)
    -- Reading a few hundred catalogue rows: at most every 10 s, or after a quest change.
    local now = GetTime and GetTime() or 0
    if zoneCache and zoneCache.level == data.level and zoneCache.faction == data.faction
        and zoneCache.mapID == data.mapID and now - zoneCache.at < 10 then return zoneCache.list end
    local list = ns.RankZonesForLevel(data)
    zoneCache = { level = data.level, faction = data.faction, mapID = data.mapID, at = now, list = list }
    return list
end
function ns.RankZonesForLevel(data)
    local bands = LEVEL_ZONES[data.faction]
    if not (bands and type(data.level) == "number") then return {} end
    local current
    for index, band in ipairs(bands) do
        if data.level >= band[1] then current = index end
    end
    if not current then return {} end
    local candidates, listed = {}, {}
    for _, index in ipairs({ current, current - 1, current + 1 }) do
        for i = 2, #(bands[index] or {}) do
            local mapID = bands[index][i]
            if not listed[mapID] then listed[mapID] = true; candidates[#candidates + 1] = mapID end
        end
    end
    return ns.RankQuestZones(data, candidates)
end

-- A guide stop for a ranked zone: its busiest town. The ID is not a quest ID, so the
-- trip uses a map pin and the arrow, and arriving there dismisses this zone.
function ns.ZoneStop(zone, zoneName)
    local giver = zone.giver
    return { id = "zone:" .. zone.mapID, title = giver.name, pickup = true, zoneStop = true,
        location = { mapID = zone.mapID, name = zoneName or "", x = giver.x, y = giver.y } }
end

local dungeonOffers
local function indexDungeonOffers()
    local offers = {}
    for _, quests in pairs(ns.DungeonQuests) do
        for _, quest in ipairs(quests) do offers[quest[1]] = {} end
    end
    for mapID, rows in pairs(ns.QuestPickups) do
        for _, row in ipairs(rows) do
            local questOffers = offers[row[1]]
            if questOffers then questOffers[#questOffers + 1] = { mapID = mapID, row = row } end
        end
    end
    return offers
end

-- Group-finder level ranges and the zone map of each entrance (from the Lodestar add-on,
-- MIT, (c) 2026 Ludovico Cellentani). { min, max, zone uiMapID }
ns.DungeonLevels = {
    ["Ragefire Chasm"] = {13, 18, 1454}, ["Hall of Thanes"] = {13, 20, 1455},
    ["Wailing Caverns"] = {15, 24, 1413}, ["Ruins of Lordaeron"] = {15, 22, 1458},
    ["The Deadmines"] = {17, 26, 1436}, ["Shadowfang Keep"] = {20, 30, 1421},
    ["Blackfathom Deeps"] = {24, 32, 1440}, ["The Stockade"] = {24, 32, 1453},
    ["Excavation Site: Wetlands"] = {26, 33, 1437}, ["City of Dalaran"] = {28, 35, 1416},
    ["Gnomeregan"] = {29, 38, 1426}, ["Razorfen Kraul"] = {29, 38, 1413},
    ["Scarlet Monastery"] = {30, 46, 1420}, ["The Drowned City"] = {35, 42, 1434},
    ["Razorfen Downs"] = {37, 46, 1413}, ["Krol'dok Stronghold"] = {40, 47, 2548},
    ["Uldaman"] = {41, 51, 1418}, ["Zul'Farrak"] = {44, 54, 1446},
    ["Maraudon"] = {46, 55, 1443}, ["Alcaz Prison"] = {48, 55, 1445},
    ["Sunken Temple"] = {50, 60, 1435}, ["Blackrock Depths"] = {52, 60, 1428},
    ["Dire Maul"] = {54, 60, 1444}, ["Blackrock Spire"] = {55, 60, 1428},
    ["Blackmaw Hold"] = {55, 60, 1447}, ["Scholomance"] = {58, 60, 1422},
    ["Stratholme"] = {58, 60, 1423}, ["The Shaper's Terrace"] = {58, 60, 1449},
}

local questTitles
local function questTitle(id)
    if not questTitles then
        questTitles = {}
        for _, rows in pairs(ns.QuestPickups) do
            for _, row in ipairs(rows) do questTitles[row[1]] = row[2] end
        end
        for _, quests in pairs(ns.DungeonQuests) do
            for _, quest in ipairs(quests) do questTitles[quest[1]] = questTitles[quest[1]] or quest[2] end
        end
    end
    local title = questTitles[id]
    if not title and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        title = read(C_QuestLog.GetTitleForQuestID, id)
    end
    return type(title) == "string" and title ~= "" and title or ("quest " .. id)
end

local function mapName(mapID)
    local info = mapID and C_Map and read(C_Map.GetMapInfo, mapID)
    local name = info and public(info.name)
    return type(name) == "string" and name ~= "" and name or nil
end

-- Per dungeon: quests ready to hand in, in the log, to pick up (navigable), locked behind
-- another quest or a level, and done. Sorted so the dungeons that matter now come first.
function ns.ReadDungeonChecklist(data)
    local log = C_QuestLog
    if not log or not log.IsOnQuest or (InCombatLockdown and InCombatLockdown()) then return nil end
    dungeonOffers = dungeonOffers or indexDungeonOffers()
    local cache = {}
    local function completed(id)
        if cache[id] == nil then cache[id] = read(log.IsQuestFlaggedCompleted, id) == true end
        return cache[id]
    end
    local meetsRequirements = pickupRequirements(data, completed)
    local race = UnitRace and public(select(3, UnitRace("player")))
    local raceBit = type(race) == "number" and race > 0 and race <= 53 and 2 ^ (race - 1)
    local faction = data.faction == "Alliance" and "A" or data.faction == "Horde" and "H"
    local function forMe(row)
        local side, races = row[6], row[9]
        return (side == "AH" or side == faction) and (races == 0 or raceBit and math.floor(races / raceBit) % 2 == 1)
    end
    local function missing(row)
        local need = {}
        for _, id in ipairs(row[10]) do if not completed(id) then need[#need + 1] = questTitle(id) end end
        local alternatives, anyDone = row[11], false
        for _, id in ipairs(alternatives) do if completed(id) then anyDone = true end end
        if #alternatives > 0 and not anyDone then need[#need + 1] = questTitle(alternatives[1]) end
        return need
    end
    local result = {}
    for name, quests in pairs(ns.DungeonQuests) do
        local levels = ns.DungeonLevels[name]
        local area = ns.DungeonAreas and ns.DungeonAreas[name]
        local areaName = area and C_Map and read(C_Map.GetAreaInfo, area)
        local dungeon = {
            key = name, name = type(areaName) == "string" and areaName ~= "" and areaName or name,
            min = levels and levels[1], max = levels and levels[2], zone = levels and mapName(levels[3]),
            ready = {}, active = {}, pickups = {}, locked = {}, completed = {},
        }
        for _, quest in ipairs(quests) do
            local id, title, supportsPickup = unpack(quest)
            local active = read(log.IsOnQuest, id)
            if active == true then
                local status = read(log.IsComplete, id) == true and dungeon.ready or dungeon.active
                status[#status + 1] = title
            elseif active == false and completed(id) then
                dungeon.completed[#dungeon.completed + 1] = title
            elseif active == false and supportsPickup and read(log.IsQuestTrivial, id) ~= true then
                local best, lockedBy
                for _, offer in ipairs(dungeonOffers[id] or {}) do
                    local row = offer.row
                    if forMe(row) then
                        if meetsRequirements(row, 60) then
                            if not best or offer.mapID == data.mapID and best.mapID ~= data.mapID
                                or best.mapID ~= data.mapID and offer.mapID < best.mapID then
                                best = offer
                            end
                        elseif not lockedBy then
                            local need = missing(row)
                            if #need > 0 then
                                lockedBy = "after " .. table.concat(need, ", ")
                            elseif data.level < row[4] then
                                lockedBy = "from level " .. row[4]
                            end
                        end
                    end
                end
                if best then
                    local row = best.row
                    local zone = mapName(best.mapID)
                    dungeon.pickups[#dungeon.pickups + 1] = {
                        title = title, giver = row[5], zone = zone, x = row[7], y = row[8],
                        quest = { id = id, title = title, level = row[3], pickup = true,
                            location = { mapID = best.mapID, name = zone or "", x = row[7], y = row[8] } },
                    }
                elseif lockedBy then
                    dungeon.locked[#dungeon.locked + 1] = title .. " (" .. lockedBy .. ")"
                end
            end
        end
        -- Givers in the zone you are in come first, so Navigate starts with the nearest one.
        table.sort(dungeon.pickups, function(a, b)
            local here, there = a.quest.location.mapID == data.mapID, b.quest.location.mapID == data.mapID
            if here ~= there then return here end
            return a.title < b.title
        end)
        dungeon.inLog = #dungeon.ready + #dungeon.active
        local open = dungeon.inLog + #dungeon.pickups + #dungeon.locked
        -- Keep dungeons near your level, plus any you already hold quests for.
        dungeon.fits = dungeon.min and data.level >= dungeon.min - 3 and data.level <= dungeon.max
        local soon = not dungeon.min or data.level >= dungeon.min - 8 and data.level <= dungeon.max + 2
        if dungeon.inLog > 0 or (soon and open > 0) then result[#result + 1] = dungeon end
    end
    table.sort(result, function(a, b)
        local function rank(d) return d.inLog > 0 and 0 or d.fits and 1 or 2 end
        if rank(a) ~= rank(b) then return rank(a) < rank(b) end
        if (a.min or 99) ~= (b.min or 99) then return (a.min or 99) < (b.min or 99) end
        return a.name < b.name
    end)
    return result
end

-- Quest search by name (or quest ID) over the pickup data, for your faction and race.
-- Returns up to `limit` results, the total number of matches, and how many match only
-- for the other faction; nil when the query is too short. Each result says where the
-- giver stands and whether you can take the quest now.
function ns.SearchQuests(query, data, limit)
    query = type(query) == "string" and query:lower():match("^%s*(.-)%s*$") or ""
    local wantedID = tonumber(query)
    if not wantedID and #query < 3 then return nil end
    local race = UnitRace and public(select(3, UnitRace("player")))
    local raceBit = type(race) == "number" and race > 0 and race <= 53 and 2 ^ (race - 1)
    local faction = data.faction == "Alliance" and "A" or data.faction == "Horde" and "H"
    local found, others = {}, {}
    for mapID, rows in pairs(ns.QuestPickups) do
        for _, row in ipairs(rows) do
            local id, title = row[1], row[2]
            if id == wantedID or not wantedID and title:lower():find(query, 1, true) then
                local side, races = row[6], row[9]
                if (side == "AH" or side == faction) and (races == 0 or raceBit and math.floor(races / raceBit) % 2 == 1) then
                    local best = found[id]
                    -- One giver per quest: the one in your zone when there are several.
                    if not best or mapID == data.mapID and best.mapID ~= data.mapID then
                        found[id] = { row = row, mapID = mapID }
                    end
                else
                    others[id] = true
                end
            end
        end
    end
    local log = C_QuestLog or {}
    local results, otherFaction = {}, 0
    for id in pairs(others) do if not found[id] then otherFaction = otherFaction + 1 end end
    for id, offer in pairs(found) do
        local row = offer.row
        local title, level, min, giver, x, y = row[2], row[3], row[4], row[5], row[7], row[8]
        local group, single, max, extra = row[10], row[11], row[13], row[14]
        local result = { id = id, title = title, level = level, min = min, giver = giver,
            mapID = offer.mapID, zone = mapName(offer.mapID) or "", x = x, y = y }
        if read(log.IsOnQuest, id) == true then
            result.status, result.note = "log", "Already in your quest log."
        elseif read(log.IsQuestFlaggedCompleted, id) == true then
            result.status, result.note = "done", "You have already done this quest."
        else
            local need = {}
            for _, other in ipairs(group) do
                if read(log.IsQuestFlaggedCompleted, other) ~= true then need[#need + 1] = questTitle(other) end
            end
            local anyDone = #single == 0
            for _, other in ipairs(single) do
                if read(log.IsQuestFlaggedCompleted, other) == true then anyDone = true end
            end
            if not anyDone then need[#need + 1] = questTitle(single[1]) end
            for _, other in ipairs(extra and extra.x or {}) do
                if read(log.IsOnQuest, other) == true or read(log.IsQuestFlaggedCompleted, other) == true then
                    result.status, result.note = "locked", "You took a quest that rules this one out."
                end
            end
            if result.status then
                -- set above: excluded by another quest
            elseif #need > 0 then
                result.status, result.note = "locked", "Do this first: " .. table.concat(need, ", ") .. "."
            elseif data.level < min then
                result.status, result.note = "locked", "Available from level " .. min .. "."
            elseif max and max > 0 and data.level > max then
                result.status, result.note = "locked", "Only offered up to level " .. max .. "."
            else
                result.status = "open"
            end
        end
        results[#results + 1] = result
    end
    local function match(result)
        local name = result.title:lower()
        return result.id == wantedID and 0 or name == query and 0 or name:sub(1, #query) == query and 1 or 2
    end
    local order = { open = 0, locked = 1, log = 2, done = 3 }
    table.sort(results, function(a, b)
        if match(a) ~= match(b) then return match(a) < match(b) end
        if order[a.status] ~= order[b.status] then return order[a.status] < order[b.status] end
        local da, db = math.abs(a.level - data.level), math.abs(b.level - data.level)
        if da ~= db then return da < db end
        if a.title ~= b.title then return a.title < b.title end
        return a.id < b.id
    end)
    local total = #results
    for index = total, (limit or total) + 1, -1 do results[index] = nil end
    return results, total, otherFaction
end

-- What the add-on knows about its quest data. The data ships inside the add-on, so
-- a newer QuestieDB reaches players as an ordinary add-on update. Returns title, detail.
function ns.QuestDataStatus()
    local info = ns.QuestDataInfo
    if not info then return "Version unknown", "Reinstall or update the add-on to restore its quest data." end
    local detail = "Included with this version of the add-on"
        .. (info.updated and (" (built " .. info.updated .. ")") or "") .. "."
        .. "\nNewer quest data arrives with add-on updates, through the app you installed it with."
    return "QuestieDB " .. info.version, detail
end
