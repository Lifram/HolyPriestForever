-- Trips: where the add-on is guiding you, and WoW's tracking and map pins for it.
local _, ns = ...
local util = ns.util
local public, validPosition, questFeedback = util.public, util.validPosition, util.questFeedback

local function openQuest(quest)
    -- "Show on map" previews this quest's line without changing the trip.
    ns.mapPreview = quest
    ns.DrawMapRoute(quest)
    local displayMap = ns.RouteDisplayMap(quest)
    if InCombatLockdown and InCombatLockdown() then
        questFeedback("Open the quest map after combat.")
        return
    end
    -- The one way to open the map that leaves its markers working in combat (see ns.PressOnClick).
    if quest.location and displayMap and C_Map and C_Map.OpenWorldMap then
        local ok = pcall(C_Map.OpenWorldMap, displayMap)
        if ok and (not WorldMapFrame or WorldMapFrame:IsShown()) then
            ns.DrawMapRouteSoon()
            ns.journal.frame:Hide()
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
--               tracked (the add-on set WoW's quest tracking), followed (WoW has this quest
--               selected, whoever did it), reached }
-- HolyPriestForeverWaypoint is the saved record of the add-on's pin: it outlives a
-- reload, so a pin left from an earlier session can still be removed.
function ns.TripKey(quest)
    if quest.id ~= nil then return quest.id .. (quest.pickup and ":pickup" or "") end
    local place = quest.location or {}
    return ("%s:%.4f:%.4f"):format(tostring(place.mapID), place.x or 0, place.y or 0)
end
function ns.TripIsAuto() return ns.trip ~= nil and ns.trip.auto == true end
-- "on", "off", or "paused": on, but waiting while you follow a stop you picked.
function ns.GuideState()
    if not HolyPriestForeverAutoTrack then return "off" end
    return ns.trip and not ns.trip.auto and "paused" or "on"
end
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
    if ns.OnNavigationChanged then ns.OnNavigationChanged() end
    local resumes = not options.auto and HolyPriestForeverAutoTrack and " Your route resumes when you get there." or ""
    if not options.forceMapPin and canTrack(quest) then
        local tracked, changed = trackQuest(quest, true)
        if tracked then
            trip.tracked, trip.followed = changed == true, true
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
function ns.SetHandedIn(questID, done)
    if type(questID) ~= "number" then return end
    ns.autoDismissed[questID .. ":hand-in"], ns.autoDismissed[questID .. ":objective"] = done, done
end
function ns.AutoNavigate(data, route)
    if not (data and data.quests) or (InCombatLockdown and InCombatLockdown()) or ns.IsDead() then return end
    local trip = ns.trip
    if trip and not trip.auto then return end
    local current = trip and trip.quest
    -- The brain weighs the route's next stop against a giver nearby, a stop in another
    -- zone and a dungeon's givers, and keeps the current stop unless one is clearly better.
    local elsewhere, also = ns.ElsewhereStop(data)
    local pick = ns.Brain.Decide(data, route, ns.Brain.Context(data, {
        elsewhere = elsewhere, elsewhereAlso = also,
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
        current.objectives = stop.objectives
        return
    end
    ns.StartTrip(stop, { auto = true })
end

-- The player picked another quest in WoW's objective tracker: the arrow and the map route
-- follow it as a trip of their own, instead of pointing at the old stop. The add-on's own
-- tracking sets the arrow first, so it never lands here as a change.
-- WoW also moves its tracking by itself around a hand-in, a new quest or a login. That is
-- not your pick: keep the trip, and put the tracking back on it.
-- Deselecting the quest of a trip you picked ends that trip.
function ns.FollowTracker()
    local byWoW = ns.questChangedAt and GetTime() - ns.questChangedAt < 1
    if InCombatLockdown and InCombatLockdown() then
        ns.trackerWaits = not byWoW  -- looked at again after combat
        return
    end
    ns.trackerWaits = nil
    if ns.IsDead() then return end
    local ok, id = pcall(trackedQuestID)
    if not ok then return end
    if type(id) ~= "number" or id <= 0 then id = nil end
    local trip = ns.trip
    local current = trip and trip.quest
    if id and current and current.id == id then return end
    if not id then
        -- Nothing selected. Only a trip you picked that WoW was showing can be deselected; the
        -- guide's own stop stays, and so does a trip while you follow a map pin of your own.
        if not trip or trip.auto or not trip.followed then return end
        local other = C_SuperTrack.IsSuperTrackingAnything
        if other and public(other()) == true then return end
    end
    if byWoW then
        if current and canTrack(current) and C_QuestLog and C_QuestLog.IsOnQuest
            and public(C_QuestLog.IsOnQuest(current.id)) == true then
            local tracked, changed = trackQuest(current, true)
            if tracked and changed then trip.tracked = true end
        end
        return
    end
    if not id then ns.SkipCurrent(); return end  -- the same as "Back to route" or "Stop"
    local data = ns.journal.snapshot(true, false)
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

-- While you are dead no quest is any use: the trip steps aside, and once you are a ghost the
-- arrow leads to your body. Back alive, the trip you picked (or the guide) carries on.
function ns.IsDead() return UnitIsDeadOrGhost ~= nil and public(UnitIsDeadOrGhost("player")) == true end

local function bodyPlace()
    if not (C_DeathInfo and C_DeathInfo.GetCorpseMapPosition and C_Map and C_Map.GetBestMapForUnit) then return end
    -- The graveyard can be in the next zone: walk up to a map that shows the body.
    local mapID = public(C_Map.GetBestMapForUnit("player"))
    for _ = 1, 5 do
        local info = type(mapID) == "number" and mapID > 0 and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
        if not info or type(info.mapType) == "number" and info.mapType <= 1 then return end
        local ok, x, y = pcall(function()
            local point = public(C_DeathInfo.GetCorpseMapPosition(mapID))
            if point then return point:GetXY() end
        end)
        x, y = public(x), public(y)
        if ok and validPosition(x, y) and x + y > 0 then return { mapID = mapID, name = "", x = x, y = y } end
        mapID = info.parentMapID
    end
end

local watch = CreateFrame("Frame", "HolyPriestForeverBodyWatch")
watch:Hide()
local death  -- while dead: { guiding, resume (your own trip), pinned, led, hidden }
-- again: you turned the guide on, so show the way even if you hid it before.
function ns.FollowBody(again)
    local dead, trip = ns.IsDead(), ns.trip
    if not dead and not death then watch:Hide(); return end
    watch:Show()  -- looks again every second: the body's place can come late, combat can be on
    if InCombatLockdown and InCombatLockdown() then return end
    if not dead then
        local before = death
        death = nil
        watch:Hide()
        if trip and trip.quest.body then ns.EndTrip() end
        if before.resume and not (ns.trip and not ns.trip.auto) then
            ns.StartTrip(before.resume, { forceMapPin = before.pinned })
        end
        ns.RefreshGuide()
        return
    end
    if not death then
        death = { guiding = HolyPriestForeverAutoTrack == true or trip ~= nil }
        if trip then
            if not trip.auto then death.resume, death.pinned = trip.quest, ns.SavedPinKey() == trip.key end
            ns.EndTrip()
        end
        ns.brainPick = nil
    end
    if again then death.guiding, death.hidden = true, nil end
    trip = ns.trip
    local leading = trip and trip.quest.body
    if trip and not leading then death.resume = nil; return end  -- you picked something else since
    if death.led and not leading and not again then death.hidden = true end
    if not death.guiding or death.hidden or public(UnitIsGhost("player")) ~= true then return end
    local place = bodyPlace()
    if not place then return end
    if leading then
        -- Only a real change: a new place means a new road search.
        local old, new = trip.quest.location, place
        local from, to = ns.WorldPosition(old.mapID, old.x, old.y), ns.WorldPosition(new.mapID, new.x, new.y)
        if from and to and (from.continent ~= to.continent or math.abs(from.x - to.x) + math.abs(from.y - to.y) > 10) then
            trip.quest.location = place
        end
        return
    end
    death.led = true
    ns.StartTrip({ title = "Your body", body = true, location = place }, { auto = true })
end
for _, event in ipairs({ "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "PLAYER_ENTERING_WORLD" }) do
    watch:RegisterEvent(event)
end
watch:SetScript("OnEvent", function() ns.FollowBody() end)
local sinceLook = 0
watch:SetScript("OnUpdate", function(_, elapsed)
    sinceLook = sinceLook + elapsed
    if sinceLook < 1 then return end
    sinceLook = 0
    ns.FollowBody()
end)

ns.nav = {
    navigate = navigate, openQuest = openQuest, canOpen = canOpen, canTrack = canTrack,
    canPin = canPin, canNavigate = canNavigate, trackQuest = trackQuest, trackedQuestID = trackedQuestID,
    waypointMatches = waypointMatches, updateQuestWaypoint = updateQuestWaypoint,
}
