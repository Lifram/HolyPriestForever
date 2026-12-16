-- Items in your bags that begin a quest ("This Item Begins a Quest").
-- Finds them, says whether you can start them yet and who takes them,
-- adds that to the item's tooltip and warns when you are about to delete one.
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

local cache
-- The main file calls this for its events, before it refreshes the launcher.
local CHANGES = {
    BAG_UPDATE_DELAYED = true, QUEST_ACCEPTED = true, QUEST_TURNED_IN = true, QUEST_REMOVED = true,
    PLAYER_LEVEL_UP = true, PLAYER_ENTERING_WORLD = true, GET_ITEM_INFO_RECEIVED = true,
}
function bagQuests.Changed(event)
    if CHANGES[event] then cache = nil end
end

local function scan()
    local container = C_Container
    if not (container and container.GetContainerNumSlots and container.GetContainerItemInfo) then return {} end
    local found, seen = {}, {}
    local lastBag = public(NUM_TOTAL_EQUIPPED_BAG_SLOTS) or public(NUM_BAG_SLOTS) or 4
    if type(lastBag) ~= "number" then lastBag = 4 end
    for bag = 0, lastBag do
        local ok, slots = pcall(container.GetContainerNumSlots, bag)
        slots = ok and public(slots)
        for slot = 1, type(slots) == "number" and slots or 0 do
            local okInfo, info = pcall(container.GetContainerItemInfo, bag, slot)
            info = okInfo and public(info)
            local itemID = type(info) == "table" and public(info.itemID)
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

local function where(turnIn)
    if not turnIn then return "" end
    return turnIn.name .. (turnIn.zone ~= "" and (", " .. turnIn.zone) or "")
end

local function state(entry) return entry.ready and "ready" or "wait" end

-- The launcher hint: the first item you have not read about yet, or nil.
-- One you put aside for later comes back once you reach its level.
function bagQuests.Cue()
    local items = bagQuests.Scan()
    local read = HolyPriestForeverBagSeen or {}
    local entry
    for _, item in ipairs(items) do
        if read[item.itemID] ~= state(item) then entry = item; break end
    end
    if not entry then return end
    local more = #items - 1
    local detail
    if entry.ready then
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
        HolyPriestForeverBagSeen[entry.itemID] = state(entry)
        if entry.ready and type(OpenAllBags) == "function" then pcall(OpenAllBags) end
    end
    return {
        title = entry.ready and "Quest item in your bags" or "Keep this quest item",
        detail = detail,
        hint = entry.ready and "Shift-left-click to open your bags." or "Shift-left-click to dismiss.",
        action = acknowledge,
    }
end

-- One line in the item's tooltip.
local function tooltipLine(tooltip, itemID)
    local entry = bagQuests.Describe(itemID)
    if not (entry and tooltip and tooltip.AddLine) then return end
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
        local entry = bagQuests.Describe(itemID)
        if not entry then return end
        local message = ("Careful: %s begins a quest%s. Cancel to keep it."):format(entry.name,
            entry.ready and "" or (" at level " .. entry.need))
        questFeedback(tint(colors.copper, message))
        if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(message, 1, .45, .2) end
    end)
end
