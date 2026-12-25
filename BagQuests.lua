-- Items in your bags that matter for a quest you have not taken yet: the ones that begin a
-- quest ("This Item Begins a Quest") and the ones a quest will ask you for.
-- Says so on the launcher and once in chat, adds it to the item's tooltip and warns when you
-- are about to delete one. Quests in your log are left to WoW, which counts those itself.
local _, ns = ...
local util = ns.util
local public, mapName, questFeedback, tint, colors =
    util.public, util.mapName, util.questFeedback, util.tint, util.colors

local bagQuests = {}
ns.BagQuests = bagQuests

local function questFlag(check, questID)
    if not (C_QuestLog and type(C_QuestLog[check]) == "function") then return false end
    local ok, value = pcall(C_QuestLog[check], questID)
    return ok and public(value) == true
end

local function itemInfo(itemID)
    local get = C_Item and C_Item.GetItemInfo or GetItemInfo
    if type(get) ~= "function" then return end
    local ok, name, _, _, _, minLevel = pcall(get, itemID)
    if not ok then return end
    name, minLevel = public(name), public(minLevel)
    return type(name) == "string" and name or nil, type(minLevel) == "number" and minLevel or 0
end

-- What the add-on knows about an item that begins a quest, or nil when it does not begin
-- one you can still take (unknown item, quest already in your log or already done).
-- questID is WoW's own answer for a bag slot, used for items missing from the data.
function bagQuests.Describe(itemID, questID)
    itemID = public(itemID)
    if type(itemID) ~= "number" then return end
    local data = ns.QuestStartItems and ns.QuestStartItems[itemID]
    questID = data and data[1] or public(questID)
    if type(questID) ~= "number" or questID <= 0 then return end
    if questFlag("IsOnQuest", questID) or questFlag("IsQuestFlaggedCompleted", questID) then return end
    local name, itemLevel = itemInfo(itemID)
    local need = math.max(data and data[2] or 0, itemLevel or 0)
    local level = public(UnitLevel and UnitLevel("player"))
    local entry = {
        itemID = itemID, questID = questID, name = name or "A quest item", need = need,
        ready = type(level) ~= "number" or level >= need,
    }
    local turnIn = ns.QuestTurnIns and ns.QuestTurnIns[questID]
    if turnIn then
        entry.turnIn = { name = turnIn[1], mapID = turnIn[2], x = turnIn[3], y = turnIn[4], zone = mapName(turnIn[2]) }
    end
    return entry
end

local cache, wantedCache, counts
local noteNews
-- The main file calls this for its events, before it refreshes the launcher.
local CHANGES = {
    BAG_UPDATE_DELAYED = true, QUEST_ACCEPTED = true, QUEST_TURNED_IN = true, QUEST_REMOVED = true,
    PLAYER_LEVEL_UP = true, PLAYER_ENTERING_WORLD = true, GET_ITEM_INFO_RECEIVED = true,
}
function bagQuests.Changed(event)
    if not CHANGES[event] then return end
    cache, wantedCache = nil, nil
    if event == "BAG_UPDATE_DELAYED" or event == "PLAYER_ENTERING_WORLD" then
        noteNews(event == "BAG_UPDATE_DELAYED")
    end
end

local function scan()
    local container = C_Container
    if not (container and container.GetContainerNumSlots and container.GetContainerItemInfo) then return {} end
    local found, seen = {}, {}
    counts = {}
    local lastBag = public(NUM_TOTAL_EQUIPPED_BAG_SLOTS) or public(NUM_BAG_SLOTS) or 4
    if type(lastBag) ~= "number" then lastBag = 4 end
    for bag = 0, lastBag do
        local ok, slots = pcall(container.GetContainerNumSlots, bag)
        slots = ok and public(slots)
        for slot = 1, type(slots) == "number" and slots or 0 do
            local okInfo, info = pcall(container.GetContainerItemInfo, bag, slot)
            info = okInfo and public(info)
            local itemID = type(info) == "table" and public(info.itemID)
            if type(itemID) == "number" then
                local stack = public(info.stackCount)
                counts[itemID] = (counts[itemID] or 0) + (type(stack) == "number" and stack or 1)
            end
            if type(itemID) == "number" and not seen[itemID] then
                seen[itemID] = true
                local questID
                if container.GetContainerItemQuestInfo then
                    local okQuest, quest = pcall(container.GetContainerItemQuestInfo, bag, slot)
                    quest = okQuest and public(quest)
                    if type(quest) == "table" and public(quest.isActive) ~= true then questID = public(quest.questID) end
                end
                local entry = bagQuests.Describe(itemID, questID)
                if entry then found[#found + 1] = entry end
            end
        end
    end
    -- Ones you can start now first, then the nearest level.
    table.sort(found, function(a, b)
        if a.ready ~= b.ready then return a.ready end
        if a.need ~= b.need then return a.need < b.need end
        return a.itemID < b.itemID
    end)
    return found
end

function bagQuests.Scan()
    cache = cache or scan()
    return cache
end

-- Quests that want an item: { { mapID, row of QuestPickups }, ... } by item ID.
local askers
local function askersOf(itemID)
    if not askers then
        askers = {}
        for mapID, rows in pairs(ns.QuestPickups or {}) do
            for _, row in ipairs(rows) do
                for _, item in ipairs(ns.QuestItems and ns.QuestItems[row[1]] or {}) do
                    askers[item[1]] = askers[item[1]] or {}
                    table.insert(askers[item[1]], { mapID, row })
                end
            end
        end
    end
    return askers[itemID] or {}
end

-- A quest this far above you is still worth it: you only bring the items.
local maxAbove = 10

-- One entry per quest that wants the item and that you can take now, or later at a higher level.
-- state is "all" (you have every item), "some" or "wait" (your level is too low).
local function wantedFor(itemID, found)
    if not counts then bagQuests.Scan() end
    local level = public(UnitLevel and UnitLevel("player"))
    local faction = public(UnitFactionGroup and UnitFactionGroup("player"))
    if type(level) ~= "number" then return end
    local here = util.playerMap()
    for _, asker in ipairs(askersOf(itemID)) do
        local mapID, row = asker[1], asker[2]
        local known = found[row[1]]
        -- Several givers: the one on your map, otherwise always the same one.
        if not known or known.mapID ~= here and (mapID == here or mapID < known.mapID) then
            local takes, from
            if not ns.GiverIsEmpty(row[5]) then takes, from = ns.PickupState(row, level, faction, maxAbove) end
            if takes then
                local entry = { questID = row[1], title = row[2], need = from, mapID = mapID,
                    giver = { name = row[5], zone = mapName(mapID) }, items = {}, missing = 0 }
                -- The way to the giver, as the arrow and the journal take it.
                entry.quest = { id = row[1], title = row[2], level = row[3], pickup = true, starter = row[5],
                    location = { mapID = mapID, name = entry.giver.zone, x = row[7], y = row[8] } }
                local all = true
                for _, item in ipairs(ns.QuestItems[row[1]]) do
                    local have = counts and counts[item[1]] or 0
                    all = all and item[2] > 0 and have >= item[2]
                    if have > 0 then
                        entry.items[#entry.items + 1] = { itemID = item[1], name = itemInfo(item[1]) or "A quest item",
                            have = have, need = item[2] }
                        -- Cloth and meat are yours to use; the rest is of no use but for this.
                        entry.keep = entry.keep or item[3]
                    else
                        entry.missing = entry.missing + 1
                    end
                end
                entry.state = takes == "wait" and "wait" or all and "all" or "some"
                entry.notice = entry.state == "all" or entry.keep or false
                found[row[1]] = entry
            end
        end
    end
end

local order = { all = 1, some = 2, wait = 3 }
local function sorted(found)
    local list = {}
    for _, entry in pairs(found) do list[#list + 1] = entry end
    table.sort(list, function(a, b)
        if a.state ~= b.state then return order[a.state] < order[b.state] end
        if a.need ~= b.need then return a.need < b.need end
        return a.questID < b.questID
    end)
    return list
end

-- The quests that want something in your bags, the ones to hand in first.
function bagQuests.Wanted()
    if not wantedCache then
        bagQuests.Scan()
        local found = {}
        for itemID in pairs(counts or {}) do wantedFor(itemID, found) end
        wantedCache = sorted(found)
    end
    return wantedCache
end

local function where(turnIn)
    if not turnIn then return "" end
    return turnIn.name .. (turnIn.zone ~= "" and (", " .. turnIn.zone) or "")
end

local function state(entry) return entry.state or entry.ready and "ready" or "wait" end
-- Where HolyPriestForeverBagSeen remembers an entry: by item, or by quest for wanted items.
local function key(entry) return entry.itemID or "quest" .. entry.questID end

-- "Carved Centaur Totem: 1 of 5", or only the name when the amount is not known.
local function progress(item)
    if item.need == 0 then return item.name end
    return item.have >= item.need and ("%s: all %d"):format(item.name, item.need)
        or ("%s: %d of %d"):format(item.name, item.have, item.need)
end

-- Everything worth a notice, the most useful first.
local function notices()
    local list = {}
    local function add(entries, fits)
        for _, entry in ipairs(entries) do if fits(entry) then list[#list + 1] = entry end end
    end
    local starts, wanted = bagQuests.Scan(), bagQuests.Wanted()
    add(starts, function(entry) return entry.ready end)
    add(wanted, function(entry) return entry.notice and entry.state ~= "wait" end)
    add(starts, function(entry) return not entry.ready end)
    add(wanted, function(entry) return entry.notice and entry.state == "wait" end)
    return list
end

local function wantedDetail(entry)
    local lines = {}
    for index, item in ipairs(entry.items) do
        if index > 4 then lines[#lines + 1] = ("and %d more"):format(#entry.items - 4); break end
        lines[#lines + 1] = progress(item)
    end
    if entry.missing > 0 then
        lines[#lines + 1] = ("Not found yet: %d other item%s."):format(entry.missing, entry.missing == 1 and "" or "s")
    end
    lines[#lines + 1] = entry.state == "all"
        and ("You have the items for %s. Take them to %s."):format(entry.title, where(entry.giver))
        or ("Don't sell: %s wants this%s. You get the quest from %s."):format(entry.title,
            entry.state == "wait" and (" at level " .. entry.need) or "", where(entry.giver))
    return table.concat(lines, "\n")
end

-- For the journal: the quests you have every item for, whether or not you dismissed the notice.
function bagQuests.Ready()
    local ready = {}
    for _, entry in ipairs(bagQuests.Wanted()) do
        if entry.state == "all" then ready[#ready + 1] = { quest = entry.quest, detail = wantedDetail(entry) } end
    end
    return ready
end

-- Whether you already have every item a quest on offer asks for.
function bagQuests.Has(questID)
    for _, ready in ipairs(bagQuests.Ready()) do if ready.quest.id == questID then return true end end
    return false
end

-- One chat line when something you just got matters. What was already in your bags when you
-- logged in is left to the launcher.
local told
noteNews = function(announce)
    if public(select(2, UnitClass("player"))) ~= "PRIEST" then return end
    local list = notices()
    if not told then
        if not (counts and next(counts)) then return end  -- the bags are not there yet
        told, announce = {}, false
    end
    for _, entry in ipairs(list) do
        local id, now = key(entry), state(entry)
        local news = not told[id] or now == "all" and told[id] ~= "all"
        if news then told[id] = now end
        if news and announce and (HolyPriestForeverBagSeen or {})[id] ~= now then
            local message
            if entry.itemID then
                message = entry.ready and entry.name .. " begins a quest. Right-click it to start."
                    or ("Keep %s: it begins a quest at level %d."):format(entry.name, entry.need)
            elseif now == "all" then
                message = ("You have the items for %s. Take them to %s."):format(entry.title, where(entry.giver))
            else
                message = ("Keep %s for %s (%s%s)."):format(progress(entry.items[1]), entry.title, where(entry.giver),
                    now == "wait" and ", level " .. entry.need or "")
            end
            questFeedback(tint(now == "wait" and colors.amber or colors.mint, message))
        end
    end
end

-- The launcher hint: the first item you have not read about yet, or nil.
-- One you put aside for later comes back once you reach its level.
function bagQuests.Cue()
    local items = notices()
    local read = HolyPriestForeverBagSeen or {}
    local entry
    for _, item in ipairs(items) do
        if read[key(item)] ~= state(item) then entry = item; break end
    end
    if not entry then return end
    local more = #items - 1
    local detail
    if entry.items then
        detail = wantedDetail(entry)
    elseif entry.ready then
        detail = entry.name .. " begins a quest. Right-click it in your bags to start it."
            .. (entry.turnIn and ("\nTake it to " .. where(entry.turnIn) .. ".") or "")
    else
        detail = ("%s begins a quest at level %d. Don't sell or delete it: bank it until then."):format(entry.name, entry.need)
    end
    if more > 0 then
        detail = detail .. ("\n%d more quest item%s in your bags: see the tooltips."):format(more, more == 1 and "" or "s")
    end
    local function acknowledge()
        HolyPriestForeverBagSeen = HolyPriestForeverBagSeen or {}
        HolyPriestForeverBagSeen[key(entry)] = state(entry)
    end
    return {
        title = entry.state == "all" and "Ready for a quest" or entry.ready and "Quest item in your bags"
            or "Keep this quest item",
        detail = detail,
        hint = entry.ready and "Shift-left-click to open your bags."
            or entry.state == "all" and "Shift-left-click to be guided there." or "Shift-left-click to dismiss.",
        quest = entry.state == "all" and entry.quest or nil,
        action = acknowledge,
        opensBags = entry.ready,
    }
end

-- Up to two quests that want the item, for its tooltip.
local function tooltipWanted(tooltip, itemID)
    local found = {}
    wantedFor(itemID, found)
    for index, entry in ipairs(sorted(found)) do
        if index > 2 then break end
        local need, have = 0, counts and counts[itemID] or 0
        for _, item in ipairs(ns.QuestItems[entry.questID]) do if item[1] == itemID then need = item[2] end end
        tooltip:AddLine(tint(entry.state == "wait" and colors.amber or colors.mint, ("Holy Priest: %s%s wants %s%s"):format(
            entry.title, entry.state == "wait" and (" (level " .. entry.need .. ")") or "",
            need > 0 and ("%d, you have %d"):format(need, have) or "this", "\n" .. where(entry.giver))), 1, 1, 1, true)
    end
end

-- What the item's tooltip says about quests.
local function tooltipLine(tooltip, itemID)
    itemID = public(itemID)
    if not (tooltip and tooltip.AddLine and type(itemID) == "number") then return end
    local entry = bagQuests.Describe(itemID)
    if not entry then return tooltipWanted(tooltip, itemID) end
    if entry.ready then
        tooltip:AddLine(tint(colors.mint, "Holy Priest: " .. (entry.turnIn
            and ("take it to " .. where(entry.turnIn)) or "right-click to start the quest")), 1, 1, 1, true)
    else
        tooltip:AddLine(tint(colors.amber, ("Holy Priest: begins a quest at level %d. Keep it."):format(entry.need)), 1, 1, 1, true)
    end
end

if TooltipDataProcessor and type(TooltipDataProcessor.AddTooltipPostCall) == "function"
    and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item ~= nil then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if type(data) == "table" then pcall(tooltipLine, tooltip, data.id) end
    end)
elseif GameTooltip and type(GameTooltip.HookScript) == "function" then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tooltip)
        local ok, _, link = pcall(tooltip.GetItem, tooltip)
        local itemID = ok and type(public(link)) == "string" and tonumber(link:match("item:(%d+)"))
        if itemID then pcall(tooltipLine, tooltip, itemID) end
    end)
end

-- The "Delete this item?" box cannot be stopped by an add-on, but it can be loud about it.
if type(hooksecurefunc) == "function" and type(StaticPopup_Show) == "function" then
    hooksecurefunc("StaticPopup_Show", function(which)
        if type(which) ~= "string" or which:sub(1, 7) ~= "DELETE_" or type(GetCursorInfo) ~= "function" then return end
        local ok, kind, itemID = pcall(GetCursorInfo)
        if not ok or public(kind) ~= "item" then return end
        itemID = public(itemID)
        local entry, message = bagQuests.Describe(itemID), nil
        if entry then
            message = ("Careful: %s begins a quest%s. Cancel to keep it."):format(entry.name,
                entry.ready and "" or (" at level " .. entry.need))
        elseif type(itemID) == "number" then
            local found = {}
            wantedFor(itemID, found)
            for _, wanted in ipairs(sorted(found)) do
                if wanted.notice then
                    message = ("Careful: the quest %s wants this item. Cancel to keep it."):format(wanted.title)
                    break
                end
            end
        end
        if not message then return end
        questFeedback(tint(colors.copper, message))
        if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(message, 1, .45, .2) end
    end)
end
