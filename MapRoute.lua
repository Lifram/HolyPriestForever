-- The route line on the world map.
local _, ns = ...
local util = ns.util
local public, validPosition, setQuestArtwork = util.public, util.validPosition, util.setQuestArtwork

-- A lightweight map overlay for the selected route leg, drawn on the World Map
-- canvas so it follows Blizzard's pan and zoom.
local layers = {}
function ns.ClearMapRoute()
    for _, layer in pairs(layers) do layer:Hide() end
end

-- A frame over the map canvas, drawn inside a clipping frame over the map's visible area, so
-- nothing spills onto the quest list or past the map border when the map is zoomed in.
local function mapLayer(name, map, canvas)
    if layers[name] and layers[name].canvas == canvas then return layers[name] end
    local container = map.ScrollContainer
    local clip
    if container and container.SetClipsChildren then
        clip = CreateFrame("Frame", nil, container)
        clip:SetAllPoints(container)
        clip:SetClipsChildren(true)
    end
    local layer = CreateFrame("Frame", nil, clip or canvas)
    layer:SetAllPoints(canvas)
    layer.canvas, layer.clip = canvas, clip
    layers[name] = layer
    return layer, true
end

-- Positions on a layer are in canvas units: give it the canvas's zoom, which it does not
-- inherit from the clipping frame.
function ns.FitMapLayers()
    for _, layer in pairs(layers) do
        local clipScale = layer.clip and layer.clip:GetEffectiveScale()
        if clipScale and clipScale > 0 then layer:SetScale(layer.canvas:GetEffectiveScale() / clipScale) end
    end
end

-- Zone maps draw their terrain on raised levels, so a layer sits high to stay visible.
local function raiseLayer(layer, canvas)
    for _, part in ipairs({ layer, layer.clip }) do
        part:SetFrameStrata(canvas:GetFrameStrata())
        part:SetFrameLevel(math.min(9000, canvas:GetFrameLevel() + 3000))
    end
    ns.FitMapLayers()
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

-- The levels of the quest's enemies on the map that is open.
function ns.DrawMapLevels(quest)
    local map = WorldMapFrame
    local canvas = map and map.GetCanvas and map:GetCanvas()
    local mapID = map and map.GetMapID and map:GetMapID()
    if not (quest and canvas and type(mapID) == "number") then return end
    local layer, new = mapLayer("levels", map, canvas)
    if new then layer.labels = {}; HolyPriestForeverMapLevels = layer end
    raiseLayer(layer, canvas)
    ns.Enemies.DrawLevels(quest, mapID, canvas, layer)
end

function ns.DrawMapRoute(quest)
    ns.ClearMapRoute()
    pcall(ns.DrawMapLevels, quest)  -- an extra: the line must not depend on it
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
    -- The points the line runs through: you, the bends of the road if one leads there, the place.
    local points = { { startX, startY } }
    local spot = playerMap and public(C_Map.GetPlayerMapPosition(playerMap, "player"))
    local spotX, spotY = spot and public(spot.x), spot and public(spot.y)
    local way = validPosition(spotX, spotY) and ns.RoadPath(playerMap, spotX, spotY, place)
    if way and topLeft and way.continent == topLeft.continent then
        for index = 2, #way - 1 do
            local x, y = onShownMap({ continent = way.continent, x = way[index].x, y = way[index].y })
            if x then points[#points + 1] = { x, y, tunnel = way[index].tunnel } end
        end
    end
    points[#points + 1] = { destinationX, destinationY }
    -- Clip each leg to the map (Liang-Barsky). A clipped end runs to the map's edge.
    local function clipped(x0, y0, x1, y1)
        local dx, dy, first, last = x1 - x0, y1 - y0, 0, 1
        for _, edge in ipairs({ { -dx, x0 }, { dx, 1 - x0 }, { -dy, y0 }, { dy, 1 - y0 } }) do
            local p, q = edge[1], edge[2]
            if p == 0 then
                if q < 0 then return end
            else
                local r = q / p
                if p < 0 then first = math.max(first, r) else last = math.min(last, r) end
                if first > last then return end
            end
        end
        return x0 + dx * first, y0 + dy * first, x0 + dx * last, y0 + dy * last
    end
    local function outside(x, y) return x < 0 or x > 1 or y < 0 or y > 1 end
    local startClipped, offMap = outside(startX, startY), outside(destinationX, destinationY)
    local legs = {}
    for index = 2, #points do
        local from, to = points[index - 1], points[index]
        local x0, y0, x1, y1 = clipped(from[1], from[2], to[1], to[2])
        if x0 then legs[#legs + 1] = { x0, y0, x1, y1, tunnel = to.tunnel } end
    end
    if #legs == 0 then return end
    local width, height = canvas:GetSize()
    if type(width) ~= "number" or type(height) ~= "number" or width <= 0 or height <= 0 then return end
    local routeFrame, new = mapLayer("route", map, canvas)
    if new then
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
    -- The route stops short of the player arrow and the end pin instead of covering them.
    raiseLayer(routeFrame, canvas)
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
    local length = 0
    for _, leg in ipairs(legs) do
        leg.x, leg.y = leg[1] * width, -leg[2] * height
        leg.dx, leg.dy = leg[3] * width - leg.x, -leg[4] * height - leg.y
        leg.from, leg.size = length, math.sqrt(leg.dx * leg.dx + leg.dy * leg.dy)
        length = length + leg.size
    end
    -- Leave the player arrow and the end pin uncovered.
    local unit = 1 / math.max(.1, canvas:GetScale())
    local skipStart, skipEnd = startClipped and 0 or 10 * unit, offMap and 0 or 11 * unit
    if length <= skipStart + skipEnd + 4 * unit then return end
    length = length - skipStart - skipEnd
    -- Sizes in canvas units (see unit above), so the line looks the same at any map zoom.
    -- Dots are laid from the destination back to you, at a spacing that only ever doubles:
    -- they stay where they are while you walk, and the ones you pass disappear.
    local spacing = 9 * unit
    while length / spacing > 150 do spacing = spacing * 2 end
    local count = math.floor(length / spacing) + 1
    local segments = routeFrame.segments
    local current = #legs  -- the leg the dots have reached
    -- Gold to a quest, the pale grey of the tombstone to your body.
    local red, green, blue = 1, .72, .12
    if quest.body then red, green, blue = .82, .78, .76 end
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
                segments[index] = segment
            end
            local along = skipStart + length - (index - 1) * spacing
            while current > 1 and along < legs[current].from do current = current - 1 end
            local leg = legs[current]
            local share = leg.size > 0 and math.max(0, math.min(1, (along - leg.from) / leg.size)) or 0
            local x, y = leg.x + leg.dx * share, leg.y + leg.dy * share
            segment.edge:SetSize(6 * unit, 6 * unit)
            segment.fill:SetSize(4 * unit, 4 * unit)
            segment.fill:SetVertexColor(red, green, blue)  -- each time: the dots are reused
            for _, texture in ipairs({ segment.edge, segment.fill }) do
                texture:ClearAllPoints()
                texture:SetPoint("CENTER", routeFrame, "TOPLEFT", x, y)
                texture:SetAlpha(leg.tunnel and .35 or 1)  -- faint where it runs underground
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
