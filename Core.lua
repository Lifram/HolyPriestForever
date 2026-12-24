-- Shared helpers for every file of the add-on (loaded first).
local _, ns = ...
local util = {}
ns.util = util

local function public(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

local function plain(value)
    return type(value) == "string" and value:gsub("[\r\n\t]", " ") or ""
end

local function mapName(id)
    local info = id and C_Map and C_Map.GetMapInfo and public(C_Map.GetMapInfo(id))
    return info and plain(public(info.name)) or ""
end

local function validPosition(x, y)
    return type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1
end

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

local function questFeedback(message)
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("Holy Priest: " .. message) end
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

local function setQuestArtwork(icon, quest)
    icon:SetShown(not not quest)
    if quest then
        local name = quest.pickup and "AvailableQuestIcon" or quest.ready and "ActiveQuestIcon" or "IncompleteQuestIcon"
        icon:SetTexture("Interface\\GossipFrame\\" .. name)
    end
end
util.setQuestArtwork = setQuestArtwork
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
util.playerMap = playerMap

-- WoW treats whatever add-on code opens as touched by the add-on, and refuses part of that
-- window's code in combat. Opening the talents that way broke the action bars and party frames.
-- So never open the game's windows from here. A button made from this template (idle in combat)
-- presses the game's own button instead; the map has C_Map.OpenWorldMap. Give such a button its
-- own click with HookScript: SetScript would remove the template's.
ns.pressTemplate = "InsecureActionButtonTemplate"
function ns.PressOnClick(control, prefix, target)
    control:SetAttribute("useOnKeyDown", false)
    control:SetAttribute(prefix .. "type1", target and "click" or nil)
    control:SetAttribute(prefix .. "clickbutton1", target or nil)
end
util.public, util.plain, util.mapName, util.validPosition = public, plain, mapName, validPosition
ns.WorldPosition = worldPosition
util.colors, util.tint, util.questFeedback, util.worldPosition = colors, tint, questFeedback, worldPosition
