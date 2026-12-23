local _, ns = ...

local NEARBY_YARDS = 200
local NEARBY_MAP_FRACTION = 0.045

local function positiveNumber(value)
    return type(value) == "number" and value > 0 and value < math.huge
end

local function hasPoint(value)
    return value and type(value.x) == "number" and type(value.y) == "number"
        and value.x >= 0 and value.x <= 1 and value.y >= 0 and value.y <= 1
end

function ns.QuestFitsRoute(data, quest, ready)
    if not positiveNumber(quest.id) or quest.trivial then return false end
    if data.skipped and data.skipped[quest.id] == (ready and "turn-in" or "objective") then return false end
    if ready then return true end
    if quest.groupQuest and not data.grouped then return false end
    if positiveNumber(quest.level) and positiveNumber(data.level) then
        local difference = quest.level - data.level
        if difference < -5 or (not data.grouped and difference > 2) then return false end
    end
    return true
end

local function distanceSquared(from, to, width, height)
    local dx = (to.x - from.x) * width
    local dy = (to.y - from.y) * height
    return dx * dx + dy * dy
end

local function collectStops(data)
    local stops, seen = {}, {}
    for index, quests in ipairs({ data.quests.ready or {}, data.quests.active or {} }) do
        for _, quest in ipairs(quests) do
            local key = quest.id
            local pinned = quest.location and quest.location.mapID
            local mapsKnown = positiveNumber(data.mapID) and positiveNumber(pinned)
            local sameMap = mapsKnown and data.mapID == pinned
            if ns.QuestFitsRoute(data, quest, index == 1) and not seen[key] and (sameMap or (not mapsKnown and quest.currentZone)) then
                seen[key] = true
                stops[#stops + 1] = {
                    quest = quest,
                    ready = index == 1,
                    point = sameMap and hasPoint(quest.location) and quest.location or nil,
                    nearby = 0,
                    levelMatch = positiveNumber(quest.level) and quest.level == data.level,
                }
            end
        end
    end
    return stops
end

local function countNearby(stops, width, height, radius)
    local radiusSquared = radius * radius
    for i, first in ipairs(stops) do
        if first.point then
            for j = i + 1, #stops do
                local second = stops[j]
                if second.point and distanceSquared(first.point, second.point, width, height) <= radiusSquared then
                    first.nearby = first.nearby + 1
                    second.nearby = second.nearby + 1
                end
            end
        end
    end
end

local function routeBonuses(stop, distance, radius)
    -- Cap each adjustment so it cannot promote a distant detour.
    local cluster = math.min(distance * 0.12, radius * 0.15) * math.min(stop.nearby, 2)
    local turnIn = stop.ready and math.min(distance * 0.06, radius * 0.06) or 0
    local objective = stop.quest.finalObjective and math.min(distance * .15, radius * .2) or 0
    local level = stop.levelMatch and math.min(distance * .08, radius * .1) or 0
    return cluster, turnIn, objective, level
end

local function rankingReason(stop, distance, alternate, alternateDistance, radius)
    if not alternate then return end
    -- Ignore rounding noise when two distance estimates are effectively tied.
    if distance + radius * 1e-9 < alternateDistance then return "Closest mapped stop." end

    local cluster, turnIn, objective, level = routeBonuses(stop, distance, radius)
    local otherCluster, otherTurnIn, otherObjective, otherLevel = routeBonuses(alternate, alternateDistance, radius)
    cluster, turnIn = cluster - otherCluster, turnIn - otherTurnIn
    objective, level = objective - otherObjective, level - otherLevel
    local advantage = math.max(cluster, turnIn, objective, level)
    if advantage <= radius * 1e-9 then return end
    if advantage == cluster then
        return ("%d other quest %s nearby."):format(stop.nearby, stop.nearby == 1 and "stop" or "stops")
    end
    if advantage == turnIn then return "Ready to hand in." end
    if advantage == objective then return "Only one objective left." end
    return "Matches your level."
end

local function chooseStop(stops, origin, width, height, radius, yardsBetween)
    local best, bestDistance, bestScore = 1, nil, math.huge
    local closest, closestDistance, second, secondDistance
    for i, stop in ipairs(stops) do
        if stop.point then
            local distance = yardsBetween and yardsBetween(origin, stop.point)
                or math.sqrt(distanceSquared(origin, stop.point, width, height))
            local cluster, turnIn, objective, level = routeBonuses(stop, distance, radius)
            local score = distance - cluster - turnIn - objective - level
            if score < bestScore then
                best, bestDistance, bestScore = i, distance, score
            end
            if not closest or distance < closestDistance then
                second, secondDistance = closest, closestDistance
                closest, closestDistance = i, distance
            elseif not second or distance < secondDistance then
                second, secondDistance = i, distance
            end
        end
    end
    local reason
    if bestDistance then
        local alternate, alternateDistance = closest, closestDistance
        if best == closest then alternate, alternateDistance = second, secondDistance end
        reason = rankingReason(stops[best], bestDistance, alternate and stops[alternate], alternateDistance, radius)
    end
    return best, bestDistance, reason
end

function ns.BuildSmartRoute(data, maxStops)
    local result = { stops = {}, mode = "log", total = 0 }
    if not data or not data.quests then return result end

    local pending = collectStops(data)
    result.total = #pending
    local withYards = positiveNumber(data.mapWidth) and positiveNumber(data.mapHeight)
    local width = withYards and data.mapWidth or 1
    local height = withYards and data.mapHeight or 1
    local radius = withYards and NEARBY_YARDS or NEARBY_MAP_FRACTION
    countNearby(pending, width, height, radius)
    -- On foot, along the roads: the closest stop on the map can be behind a mountain.
    local function yardsBetween(from, to)
        local ok, yards = pcall(ns.WayYards, { mapID = data.mapID, x = from.x, y = from.y },
            { mapID = data.mapID, x = to.x, y = to.y }, from == data and 150 or nil)
        return ok and yards ~= math.huge and yards or nil
    end

    local origin = hasPoint(data) and data or nil
    if origin then
        for _, stop in ipairs(pending) do
            if stop.point then result.mode = "map"; break end
        end
    end
    local limit = type(maxStops) == "number" and maxStops == maxStops and math.max(0, math.floor(maxStops)) or 3
    for i = 1, math.min(limit, #pending) do
        local index, distance, reason = 1, nil, nil
        if origin then index, distance, reason = chooseStop(pending, origin, width, height, radius, withYards and yardsBetween) end
        local chosen = table.remove(pending, index)
        result.stops[i] = { quest = chosen.quest, ready = chosen.ready, nearby = chosen.nearby,
            distance = withYards and distance or nil, reason = reason }
        origin = origin and chosen.point or nil
    end
    return result
end
