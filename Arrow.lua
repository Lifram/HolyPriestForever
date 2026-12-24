-- The travel arrow.
local _, ns = ...
local util = ns.util
local public, validPosition, colors, playerMap = util.public, util.validPosition, util.colors, util.playerMap

-- A glanceable travel arrow in the style of TomTom's "Crazy Taxi" arrow. It only
-- appears after Navigate, lets clicks pass through to the world, and is moved by
-- holding Shift while dragging. Quest detail stays in the journal.
local arrowFrame = CreateFrame("Frame", "HolyPriestForeverTravelArrow", UIParent)
arrowFrame:SetSize(170, 140)
-- Below the band where WoW shows zone names and error messages.
arrowFrame:SetPoint("TOP", UIParent, "TOP", 0, -250)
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
        GameTooltip:AddLine(quest and quest.body and "The way back to where you died." or ns.TripIsAuto() and "Following your route." or HolyPriestForeverAutoTrack and "You picked this stop, so the guide is paused here." or "Your chosen destination.", .8, .8, .8)
    end
    local instead = quest and quest.location and quest.location.instead
    if instead then
        GameTooltip:AddLine(("WoW marks a harder place (level %s). The enemies here suit you better."):format(
            ns.Enemies.Text(instead[1], instead[2])), .8, .8, .8, true)
    end
    GameTooltip:AddLine("Shift-drag to move · Shift-right-click to "
        .. (quest and quest.body and "hide the arrow." or ns.TripIsAuto() and "skip this stop." or HolyPriestForeverAutoTrack and "return to the guided route." or "stop."), 1, 1, 1, true)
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
-- Lowered to leave a gap under the label above it; the label itself stays put, clear of
-- WoW's zone names.
arrowHolder:SetPoint("TOP", 0, -8)
local arrowArt = arrowHolder:CreateTexture(nil, "ARTWORK")
arrowArt:SetAllPoints()
arrowArt:SetTexture(arrowSheet)
local arrowRim = arrowHolder:CreateTexture(nil, "OVERLAY")
arrowRim:SetAllPoints()
arrowRim:SetTexture(arrowSheet)
-- The arrow leads; the text sits under it, with the same gap as the label above, and
-- never spreads wider than that label: enough for a full name.
local arrowDistance = arrowFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
arrowDistance:SetPoint("TOP", arrowHolder, "BOTTOM", 0, -5)
arrowDistance:SetShadowOffset(1, -1)
local arrowState = arrowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
arrowState:SetPoint("TOP", arrowDistance, "BOTTOM", 0, -1)
arrowState:SetWidth(150)
arrowState:SetWordWrap(false)
arrowState:SetShadowOffset(1, -1)
arrowState:SetTextColor(colors.muted[1], colors.muted[2], colors.muted[3], .8)
-- Says why the arrow points where it does: a trip you chose, not the route.
local arrowTag = arrowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
arrowTag:SetPoint("BOTTOM", arrowHolder, "TOP", 0, -2)
arrowTag:SetShadowOffset(1, -1)
arrowTag:SetWidth(150)
arrowTag:SetWordWrap(false)
arrowTag:SetText("Your pick")
arrowTag:Hide()

local arrivalYards, arrivedAt = 8, nil
local areaYards, areaExitYards, areaAt = 60, 90, nil
local bodyYards, bodyExitYards = 30, 40  -- WoW lets a ghost come back within about 39 yards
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
-- While you are dead the world is grey, and so is the arrow: bright ahead, dark behind.
local function headingColor(offset, dead)
    local miss = math.abs(offset) / math.pi
    if dead then
        local shade = .95 - .5 * miss
        return shade, shade, shade
    end
    local from, to, t = {.62, 1, .34}, {1, .78, .3}, miss * 2
    if miss >= .5 then from, to, t = to, {1, .32, .22}, miss * 2 - 1 end
    return from[1] + (to[1] - from[1]) * t, from[2] + (to[2] - from[2]) * t, from[3] + (to[3] - from[3]) * t
end

-- Show the rendered frame nearest to the heading. Frame i is turned 360*i/32 degrees
-- counter-clockwise. The arrow, rim and shadow stay within this band of each frame
-- at every heading; cropping tighter cuts off tips and shadow.
local worldPosition = util.worldPosition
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

-- Who to talk to for this stop, or nil when it is not known for sure: givers often stand side
-- by side. Kept until the stop changes, as the arrow asks many times a second.
local personQuest, personSpot, person
local function personAt(quest, place)
    if quest == personQuest and place.x == personSpot then return person end
    personQuest, personSpot, person = quest, place.x, nil
    if quest.zoneStop then
        person = quest.title
    elseif quest.ready then
        local row = ns.QuestTurnIns and ns.QuestTurnIns[quest.id]
        if row and row[2] == place.mapID and validPosition(place.x, place.y)
            and math.abs(row[3] - place.x) <= .02 and math.abs(row[4] - place.y) <= .02 then person = row[1] end
    elseif quest.pickup then
        person = quest.starter
        local nearest
        for _, row in ipairs(not person and validPosition(place.x, place.y) and ns.QuestPickups
            and ns.QuestPickups[place.mapID] or {}) do
            if row[1] == quest.id then
                local away = (row[7] - place.x) ^ 2 + (row[8] - place.y) ^ 2
                if away <= .02 ^ 2 and (not nearest or away < nearest) then nearest, person = away, row[5] end
            end
        end
    end
    if person == "" then person = nil end
    return person
end

local grey = { .78, .78, .78 }
local wasDead
-- The parts that are gold in life. Set only when that changes.
local function setMourning(dead)
    if dead == wasDead then return end
    wasDead = dead
    arrowRim:SetDesaturated(dead)
    arrowArt:SetDesaturated(dead)  -- its own shading is a little warm
    local rim = dead and .7 or 1
    arrowRim:SetVertexColor(rim, rim, rim)
    if dead then arrowDistance:SetTextColor(grey[1], grey[2], grey[3]) else arrowDistance:SetTextColor(1, .82, 0) end
end

function ns.UpdateTravelArrow()
    local quest = ns.trip and ns.trip.quest
    local place = quest and quest.location
    if not quest or not place or not arrowFrame:IsShown() then return end
    local dead = ns.IsDead()
    setMourning(dead)
    -- Above the arrow: why the guide chose this stop, or that you chose it yourself.
    local pick = ns.TripIsAuto() and ns.brainPick
    local why = pick and pick.quest and pick.quest.id == quest.id and pick.short
    local manual = HolyPriestForeverAutoTrack == true and not ns.TripIsAuto()
    local tone = dead and grey or why and (pick.urgent and colors.copper or colors.muted) or colors.amber
    arrowTag:SetText(why or "Your pick")
    arrowTag:SetTextColor(tone[1], tone[2], tone[3], .9)
    arrowTag:SetShown(why and true or manual)
    local state = quest.body and "Your body" or personAt(quest, place) or quest.ready and "Hand in" or quest.pickup and "Pick up" or "Objective"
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
    -- For an objective, the levels of its enemies say more than the word: in copper when they
    -- are too much for you.
    local levels = state == "Objective" and not otherZone and place.enemies
    local label = levels and "Level " .. ns.Enemies.Text(levels[1], levels[2])
    local hard = levels and ns.Enemies.IsHard(levels[1], levels[2], public(UnitLevel("player")))
    tone = not dead and hard and colors.copper or colors.muted
    arrowState:SetTextColor(tone[1], tone[2], tone[3], .8)
    local distance = math.sqrt(north * north + west * west)
    -- One short word under the number: the zone when it is elsewhere, else the step.
    if otherZone and place.name ~= "" then state = place.name end
    if quest.body then
        if distance <= (areaAt and bodyExitYards or bodyYards) then
            areaAt = areaAt or GetTime()
            arrowHolder:Hide()
            arrowDistance:SetText("Close enough")
            arrowState:SetText(state)
            return
        end
    elseif distance <= arrivalYards then
        if ns.TripIsAuto() and not ns.trip.approached then
            -- The guide picked a stop you already stand at (the same NPC's next quest):
            -- no second "You have arrived". Counts as reached, so it ends on the next frame.
            arrivedAt = GetTime() - 60
            arrowHolder:Hide()
            arrowTag:Hide()
            arrowDistance:SetText("")
            arrowState:SetText("")
            return
        end
        arrivedAt = arrivedAt or GetTime()
        arrowHolder:Hide()
        arrowDistance:SetText("You have arrived")
        arrowState:SetText(state)
        return
    end
    arrivedAt = nil
    ns.trip.approached = true
    -- An objective is an area, not a point: inside it, stop pointing at its centre.
    -- The arrow comes back if you leave (wider exit radius so it never flickers).
    if state == "Objective" and not otherZone and not dungeon then
        if distance <= (areaAt and areaExitYards or areaYards) then
            areaAt = areaAt or GetTime()
            arrowHolder:Hide()
            arrowDistance:SetText("In the area")
            arrowState:SetText(label or state)
            return
        end
    end
    areaAt = nil
    arrowHolder:Show()
    -- Where the main roads are known, point along them and count the yards that way.
    -- Arriving is still judged by the place itself, above.
    local way, yards = ns.RoadPath(mapID, x, y, place)
    if way then
        local aimX, aimY = ns.PointAlong(way, 55)
        north, west, distance = aimX - here.x, aimY - here.y, yards
        -- A tunnel looks like a way over the mountains: say so in time to look for its mouth.
        local tunnel = ns.TunnelAhead(way, 200)
        if tunnel then
            arrowTag:SetText("Tunnel: " .. tunnel)
            tone = dead and grey or colors.amber
            arrowTag:SetTextColor(tone[1], tone[2], tone[3], .9)
            arrowTag:Show()
        end
    end
    local facing = GetPlayerFacing and public(GetPlayerFacing())
    if type(facing) == "number" then
        local offset = (math.atan2(west, north) - facing) % (2 * math.pi)
        if offset > math.pi then offset = offset - 2 * math.pi end
        groundRotation(offset)
        arrowArt:SetVertexColor(headingColor(offset, dead))
    end
    -- Round long distances so the number stays short and steady while you travel.
    local step = distance >= 1000 and 100 or distance >= 100 and 10 or 1
    arrowDistance:SetText(("%d yd"):format(math.floor(distance / step + .5) * step))
    arrowState:SetText(label or state)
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
