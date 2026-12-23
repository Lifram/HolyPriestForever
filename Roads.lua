-- Main roads, traced from the zone maps, and the way along them.
local _, ns = ...

-- Per zone map. roads: map positions in percent, x1, y1, x2, y2, ... Roads join where
-- they share exactly the same point. camps: { x, y, yards }, Horde places to keep clear of.
-- walls: { x1, y1, x2, y2, ... }, cliffs that no way off the road may cross.
ns.Roads = {
    [1440] = {  -- Ashenvale
        roads = {
            -- Darkshore, past Maestra's Post, to Astranaar
            { 29.1,13.4, 29.5,16.4, 29.3,18.1, 28.5,20.2, 27.1,22.4, 26.1,24.7, 25.6,27.1, 25.5,30.1, 25.45,31.7,
              25.4,36.5, 25.4,39.7, 25.9,41.6, 26.8,43.1, 26.1,45.5, 26.1,46.9, 26.8,48.0, 28.2,48.4, 30.0,47.4,
              31.4,46.8, 32.5,46.9, 33.6,47.7, 35.1,49.1, 36.3,50.8 },
            -- Astranaar to the Raynewood fork
            { 36.3,50.8, 37.8,53.4, 37.8,55.9, 38.3,57.4, 39.6,57.9, 41.3,57.4, 43.3,56.6, 45.3,55.9, 47.0,55.9,
              48.7,56.8, 50.1,57.7, 52.7,58.1, 54.8,59.5, 57.7,60.5, 59.1,61.6, 59.8,62.9 },
            -- Raynewood fork north to Felwood
            { 59.8,62.9, 60.4,60.5, 61.4,57.1, 62.1,55.2, 63.4,53.6, 63.9,52.0, 63.9,49.5, 63.1,47.2, 61.6,44.6,
              60.5,42.1, 59.8,39.7, 58.6,37.8, 56.9,36.5, 55.9,35.0, 55.7,32.7, 55.7,30.1, 55.6,28.0 },
            -- Raynewood fork to the southern crossroads
            { 59.8,62.9, 60.5,65.2, 61.7,67.6, 62.5,69.3, 63.6,69.9, 65.4,70.8, 67.1,71.1 },
            -- South to the Barrens, and the spur to Fallen Sky Lake
            { 67.1,71.1, 67.3,74.6, 67.6,78.5, 68.2,81.9, 68.8,84.2, 68.7,87.2 },
            { 68.8,84.2, 69.9,83.4, 71.6,81.2 },
            -- East past Splintertree Post
            { 67.1,71.1, 68.8,70.8, 70.8,69.7, 72.7,68.0, 74.5,66.3, 75.2,65.6 },
            -- Northern way east, past Satyrnaar, to Azshara
            { 75.2,65.6, 75.9,63.1, 76.0,60.5, 76.7,58.0, 78.4,55.6, 80.1,55.2, 81.5,54.1, 83.2,51.7, 84.9,50.6,
              87.2,50.2, 89.3,48.75, 90.3,47.0, 91.7,46.0, 93.4,46.4, 94.7,47.5 },
            -- Southern way east, by the Warsong Lumber Camp
            { 75.2,65.6, 76.9,67.1, 79.2,68.2, 82.3,68.5, 83.8,67.1, 84.9,65.2, 86.0,62.2, 86.2,59.6, 87.7,57.3,
              88.1,55.2, 89.2,54.3, 89.4,51.5, 89.3,48.75 },
            -- No road is drawn here: the ways down to the Talondeep Path, the tunnel to
            -- Stonetalon, from the west and from the east, between the ridges
            { 43.3,56.6, 43.1,60.0, 43.2,65.0, 42.8,69.8, 42.3,71.2 },
            { 47.0,55.9, 47.3,60.0, 45.5,65.5, 42.8,69.8 },
            -- The trail to the Zoram Strand
            { 25.45,31.7, 23.8,31.4, 22.1,32.0, 20.0,29.8, 17.8,25.4, 17.8,19.6, 17.1,19.3 },
            -- The trail to Thistlefur Village
            { 31.4,46.8, 31.1,45.7, 31.2,44.4, 32.8,41.2, 33.6,37.7, 34.2,35.2, 35.6,32.9, 36.7,33.5, 37.0,35.0 },
        },
        camps = {
            { 73.2, 61.2, 150 },  -- Splintertree Post
            { 71.2, 67.9, 70 },   -- its people by the road
            { 11.8, 34.6, 120 },  -- Zoram'gar Outpost
            { 89.5, 58.5, 120 },  -- Warsong Lumber Camp
        },
    },
    [1442] = {  -- Stonetalon Mountains
        roads = {
            -- Stonetalon Peak down to the Charred Vale turning
            { 37.3,13.7, 38.5,14.5, 39.6,16.0, 41.0,15.5, 42.2,16.0, 43.6,16.4, 44.3,17.5, 44.5,19.2, 45.0,20.9,
              45.0,24.0, 46.1,26.9, 46.5,29.4, 46.6,31.6, 46.9,34.1, 46.5,36.4, 45.6,39.6, 45.5,41.7 },
            -- Past Mirkfallon Lake and Sun Rock Retreat to the Windshear turning
            { 45.5,41.7, 46.3,43.7, 47.7,45.3, 50.0,46.3, 51.2,47.5, 51.6,49.6, 51.7,51.8, 52.8,53.7, 52.5,55.8,
              53.1,58.0, 53.1,60.9, 53.9,62.8, 56.5,64.3, 58.0,66.6, 59.0,69.4, 59.8,71.1 },
            -- South and east to the Barrens
            { 59.8,71.1, 59.8,73.1, 59.4,75.2, 59.9,77.7, 59.9,80.5, 60.8,82.1, 62.3,83.5, 64.2,84.8, 66.0,85.1,
              67.9,86.5, 69.8,87.4, 70.2,89.1, 71.6,89.9, 73.6,90.5, 75.6,91.4, 77.5,90.7, 79.5,89.8, 80.1,91.6,
              80.6,94.4, 81.5,96.2, 82.9,96.8 },
            -- Trails: Windshear Crag, the Talon Den, Mirkfallon Lake, and east of the fork
            { 59.8,71.1, 60.6,70.3, 61.4,68.0, 61.3,66.6, 61.9,63.9, 62.7,62.2 },
            -- No road is drawn here: over the open ground of Windshear Crag, across the stream
            -- where it is narrowest, to the Talondeep Path (the tunnel from Ashenvale)
            { 62.7,62.2, 64.2,57.5, 65.0,53.0, 65.3,50.0, 67.5,48.4, 73.5,45.0, 77.8,42.0 },
            { 39.6,16.0, 39.3,17.4, 37.3,18.1, 35.4,18.6, 33.4,17.7, 32.4,16.1, 31.5,14.6, 30.4,14.5 },
            { 50.0,46.3, 50.2,43.7 },
            { 69.8,87.4, 72.2,86.4 },
            -- The Charred Vale, across its open floor, and on to Desolace
            { 45.5,41.7, 44.9,41.7, 40.1,41.9, 38.4,42.9, 36.9,45.2, 36.9,47.9, 36.9,50.3, 36.9,52.5, 35.5,54.8,
              35.0,56.7, 34.9,59.4, 34.4,63.0, 33.8,66.0, 32.0,70.0, 30.3,74.5, 30.2,76.6, 29.6,78.6, 29.2,81.1 },
            -- The trail from the main road to the Charred Vale (the zone map does not draw it)
            { 51.7,51.8, 50.9,52.5, 50.2,53.8, 49.2,54.2, 48.0,54.1, 47.0,53.7, 45.5,53.4, 44.4,53.9, 43.0,54.1,
              41.7,53.7, 41.5,54.8, 40.2,54.8, 39.0,54.5, 38.2,53.6, 37.6,52.8, 36.9,52.5 },
        },
        camps = {
            { 47.0, 61.0, 150 },  -- Sun Rock Retreat
            { 72.5, 95.2, 120 },  -- Malaka'jin
        },
        walls = {
            -- The ridge between Windshear Crag and the main road
            { 58.0,34.0, 57.5,42.0, 56.5,46.0, 55.5,50.0, 56.5,54.0, 56.5,58.0, 56.3,62.8 },
            { 57.5,55.5, 59.9,56.0, 60.4,58.5, 58.7,59.8 },
            { 56.5,58.0, 58.7,59.8, 58.2,62.5, 59.7,65.0, 60.4,67.5, 59.7,69.0 },
        },
    },
    [1443] = {  -- Desolace
        roads = {
            -- From Stonetalon to the northern crossroads
            { 53.4,6.8, 53.8,9.0, 54.8,11.2, 56.4,13.3, 57.7,13.8, 59.8,15.4, 61.3,17.8, 62.4,19.8,
              62.9,22.9, 63.1,23.9, 63.5,26.1, 62.9,29.3, 62.5,32.2 },
            -- Up to Nijel's Point, through its southern gate (the zone map does not draw it)
            { 63.1,23.9, 63.8,23.0, 64.2,22.0, 64.2,20.7, 65.2,19.7, 66.2,18.9, 66.5,17.9, 67.0,17.4, 67.8,17.2,
              67.6,16.0, 67.2,15.0, 67.1,13.3, 67.1,11.6, 66.3,10.7, 65.3,10.3 },
            -- East to Sargeron, and down the east side
            { 62.5,32.2, 64.2,32.6, 65.6,33.3, 67.1,32.0, 68.3,29.3, 68.7,25.4, 70.4,22.7 },
            { 65.6,33.3, 65.7,35.4, 67.0,38.5, 68.1,41.2, 67.7,45.1, 67.8,49.5, 67.6,52.9, 66.7,57.3, 66.7,60.2,
              67.5,63.2, 67.7,64.4, 66.5,65.9, 64.8,65.1, 62.8,64.4, 60.8,64.1, 59.2,63.0 },
            -- West past Thunder Axe Fortress, and south to the Kodo Graveyard
            { 62.5,32.2, 61.2,33.9, 60.4,36.6, 58.2,37.7, 56.0,37.1, 53.2,36.9, 50.4,36.4, 48.6,37.1, 46.8,37.7,
              45.5,36.6, 44.6,34.9, 42.6,34.3, 41.5,33.2 },
            { 53.2,36.9, 51.6,40.0, 50.1,43.7, 49.4,48.5, 49.1,51.5, 49.0,54.6 },
            { 59.2,63.0, 59.1,61.2, 59.4,58.8, 58.7,57.1, 57.6,56.3 },
            -- South-west past Mannoroc Coven, to the coast and to Feralas
            { 59.2,63.0, 57.6,63.9, 56.3,66.6, 54.7,69.0, 52.1,71.5, 49.0,75.2, 47.2,75.1, 45.6,76.1, 43.3,77.6,
              41.4,78.4, 40.4,78.4, 37.8,77.6, 36.0,76.3, 33.4,77.2, 30.9,75.4 },
            { 40.4,78.4, 39.7,80.0, 40.1,82.2, 41.2,84.1, 41.2,86.6, 40.4,88.8, 41.2,91.7, 41.8,95.6, 43.3,97.8 },
        },
        camps = {
            { 23.7, 71.5, 180 },  -- Shadowprey Village
            { 55.8, 58.5, 110 },  -- Ghost Walker Post
        },
        walls = {
            -- The hills around Nijel's Point, west and east of its gate
            { 55.8,0, 56.5,6.0, 58.0,11.0, 61.5,12.3, 63.5,14.5, 64.2,16.2, 66.8,15.9, 66.85,13.5, 66.4,12.3, 65.6,10.9 },
            { 67.6,12.5, 67.7,14.0, 68.3,16.3, 70.5,14.4, 72.5,13.0 },
        },
    },
}

-- Where roads go on into the next zone: map, x, y on one side, and on the other.
-- tunnel: its name, when the way runs under the mountains.
ns.RoadLinks = {
    { 1440, 42.3,71.2, 1442, 77.8,42.0, tunnel = "Talondeep Path" },
    { 1442, 29.2,81.1, 1443, 53.4,6.8 },   -- the Charred Vale to Desolace
}

-- A yard off the road counts as this many on it; a yard through a camp as many more.
-- Lower the first and ways cut over ridges at bends; raise the second and they leave the
-- road through cliffs and lakes to avoid a camp.
-- A wall crossed costs so much that any road round it is better.
local offRoad, throughCamp, overWall = 2.3, 1, 5000
local sqrt, max, min = math.sqrt, math.max, math.min

local function length(ax, ay, bx, by) return sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) end

-- Extra cost of the part of a leg that runs through camps.
local function campCost(graph, ax, ay, bx, by, size)
    if size < .01 then return 0 end
    local extra, ux, uy = 0, (bx - ax) / size, (by - ay) / size
    for _, camp in ipairs(graph.camps) do
        local cx, cy = camp.x - ax, camp.y - ay
        local along, aside = cx * ux + cy * uy, cx * uy - cy * ux
        if math.abs(aside) < camp.r then
            local half = sqrt(camp.r ^ 2 - aside ^ 2)
            extra = extra + max(0, min(size, along + half) - max(0, along - half))
        end
    end
    return extra * throughCamp
end

-- Which side of the line a-b the point lies on.
local function side(ax, ay, bx, by, x, y) return (bx - ax) * (y - ay) - (by - ay) * (x - ax) > 0 end

-- Extra cost when a leg off the road runs over a cliff.
local function wallCost(graph, ax, ay, bx, by)
    for _, wall in ipairs(graph.walls) do
        local c, d = wall.a, wall.b
        if side(ax, ay, bx, by, c.x, c.y) ~= side(ax, ay, bx, by, d.x, d.y)
            and side(c.x, c.y, d.x, d.y, ax, ay) ~= side(c.x, c.y, d.x, d.y, bx, by) then return overWall end
    end
    return 0
end

local function offCost(graph, ax, ay, bx, by)
    local size = length(ax, ay, bx, by)
    return size * offRoad + campCost(graph, ax, ay, bx, by, size) + wallCost(graph, ax, ay, bx, by)
end

-- Whether a road can be reached from a spot this far off it, on this map.
local function reachable(segment, mapID, yards)
    return segment[mapID] == true or segment[mapID] == "near" and yards < 100
end

-- The nearest point of a road segment, and how far along it that is (0 to 1).
local function onSegment(segment, x, y)
    local a, b = segment.a, segment.b
    local dx, dy = b.x - a.x, b.y - a.y
    local t = max(0, min(1, ((x - a.x) * dx + (y - a.y) * dy) / (dx * dx + dy * dy)))
    return a.x + dx * t, a.y + dy * t, t
end

-- The roads of one continent as a graph in world yards, built on first use.
local graphs = {}
local function roadGraph(continent)
    if graphs[continent] then return graphs[continent] end
    local graph = { nodes = {}, segments = {}, camps = {}, walls = {}, continent = continent }
    local byPoint = {}
    local function nodeAt(mapID, x, y)
        local key = mapID .. ":" .. x .. ":" .. y
        if not byPoint[key] then
            local world = ns.WorldPosition(mapID, x / 100, y / 100)
            if not world or world.continent ~= continent then return end
            local node = { x = world.x, y = world.y, links = {}, tunnels = {} }
            byPoint[key], graph.nodes[#graph.nodes + 1] = node, node
        end
        return byPoint[key]
    end
    local function join(a, b, first, second, tunnel)
        if not (a and b) then return end
        local size = length(a.x, a.y, b.x, b.y)
        local cost = size + campCost(graph, a.x, a.y, b.x, b.y, size)
        graph.segments[#graph.segments + 1] = { a = a, b = b, cost = cost, tunnel = tunnel, [first] = true, [second] = true }
        a.tunnels[b], b.tunnels[a] = tunnel, tunnel
        a.links[#a.links + 1] = { node = b, cost = cost }
        b.links[#b.links + 1] = { node = a, cost = cost }
    end
    for mapID, zone in pairs(ns.Roads) do
        for _, camp in ipairs(zone.camps) do
            local world = ns.WorldPosition(mapID, camp[1] / 100, camp[2] / 100)
            if world and world.continent == continent then
                graph.camps[#graph.camps + 1] = { x = world.x, y = world.y, r = camp[3] }
            end
        end
        for _, wall in ipairs(zone.walls or {}) do
            local previous
            for index = 1, #wall, 2 do
                local world = ns.WorldPosition(mapID, wall[index] / 100, wall[index + 1] / 100)
                if not world or world.continent ~= continent then break end
                if previous then graph.walls[#graph.walls + 1] = { a = previous, b = world } end
                previous = world
            end
        end
    end
    for mapID, zone in pairs(ns.Roads) do
        for _, road in ipairs(zone.roads) do
            local previous
            for index = 1, #road, 2 do
                local node = nodeAt(mapID, road[index], road[index + 1])
                join(previous, node, mapID, mapID)
                previous = node
            end
        end
    end
    for _, link in ipairs(ns.RoadLinks) do
        local a, b = nodeAt(link[1], link[2], link[3]), nodeAt(link[4], link[5], link[6])
        join(a, b, link[1], link[4], link.tunnel)
        -- WoW's border need not lie exactly at the crossing: near it, the roads of both
        -- zones count in either, so the arrow never sends you back to the crossing. Only
        -- from close by, though: from further off that would lead over the mountains.
        for _, segment in ipairs(a and b and graph.segments or {}) do
            local from = segment.a
            if min(length(from.x, from.y, a.x, a.y), length(from.x, from.y, b.x, b.y)) < 400 then
                segment[link[1]] = segment[link[1]] or "near"
                segment[link[4]] = segment[link[4]] or "near"
            end
        end
    end
    graphs[continent] = graph
    return graph
end

-- For one destination: the cheapest way there from every road point. Your own position
-- only has to be joined to it, so walking costs next to nothing. The road is only left
-- inside the destination's own zone: between zones there are mountains.
local function waysTo(graph, mapID, x, y)
    local ways = { mapID = mapID, x = x, y = y, graph = graph, cost = {}, following = {}, leave = {}, joint = {} }
    for _, segment in ipairs(graph.segments) do
        local px, py, t = onSegment(segment, x, y)
        if reachable(segment, mapID, length(px, py, x, y)) then
            local joint = { x = px, y = py, t = t, cost = offCost(graph, px, py, x, y) }
            ways.joint[segment] = joint
            for node, share in pairs({ [segment.a] = t, [segment.b] = 1 - t }) do
                local cost = joint.cost + share * segment.cost
                if cost < (ways.cost[node] or math.huge) then ways.cost[node], ways.leave[node] = cost, joint end
            end
        end
    end
    local done = {}
    for _ = 1, #graph.nodes do
        local best
        for _, node in ipairs(graph.nodes) do
            if not done[node] and ways.cost[node] and (not best or ways.cost[node] < ways.cost[best]) then best = node end
        end
        if not best then break end
        done[best] = true
        for _, link in ipairs(best.links) do
            local cost = ways.cost[best] + link.cost
            if cost < (ways.cost[link.node] or math.huge) then
                ways.cost[link.node], ways.following[link.node], ways.leave[link.node] = cost, best, nil
            end
        end
    end
    return ways
end

-- The way from (x, y) on a map to a place: world points from you to the place, and its
-- length in yards. Nothing when a straight line is as good, or the roads are not known.
local ways, path, pathX, pathY, onRoads
function ns.RoadPath(mapID, x, y, place)
    if not (place and ns.Roads[mapID] and ns.Roads[place.mapID]) then return end
    if UnitOnTaxi and UnitOnTaxi("player") then return end
    local here, there = ns.WorldPosition(mapID, x, y), ns.WorldPosition(place.mapID, place.x, place.y)
    if not (here and there and here.continent == there.continent) then return end
    local graph = roadGraph(here.continent)
    if not ways or ways.graph ~= graph or ways.mapID ~= place.mapID or ways.x ~= there.x or ways.y ~= there.y then
        ways, pathX, onRoads = waysTo(graph, place.mapID, there.x, there.y), nil, false
    end
    -- Standing still, or a step further: the way has not changed.
    if pathX and length(pathX, pathY, here.x, here.y) < 2 then return path, path and path.length end
    pathX, pathY, path = here.x, here.y, nil
    local bestCost, startX, startY, first, joint, tunnel = math.huge
    if mapID == place.mapID then bestCost = offCost(graph, here.x, here.y, there.x, there.y) end
    -- The roads have to be clearly better to be taken up, so near ties never flicker.
    if not onRoads then bestCost = bestCost * .92 end
    for _, segment in ipairs(graph.segments) do
        local px, py, t = onSegment(segment, here.x, here.y)
        local join = length(here.x, here.y, px, py)
        if join * offRoad < bestCost and reachable(segment, mapID, join) then
            join = offCost(graph, here.x, here.y, px, py)
            local target = ways.joint[segment]
            local cost = target and join + math.abs(target.t - t) * segment.cost + target.cost
            if cost and cost < bestCost then bestCost, startX, startY, first, joint, tunnel = cost, px, py, nil, target, nil end
            for node, share in pairs({ [segment.a] = t, [segment.b] = 1 - t }) do
                cost = join + share * segment.cost + (ways.cost[node] or math.huge)
                if cost < bestCost then bestCost, startX, startY, first, joint, tunnel = cost, px, py, node, nil, segment.tunnel end
            end
        end
    end
    onRoads = startX ~= nil
    if not startX then return end
    path = { { x = here.x, y = here.y }, { x = startX, y = startY } }
    while first do
        path[#path + 1] = { x = first.x, y = first.y, tunnel = tunnel }  -- tunnel: the leg up to here
        local following = ways.following[first]
        tunnel = following and first.tunnels[following]
        joint, first = ways.leave[first], following
    end
    if joint then path[#path + 1] = { x = joint.x, y = joint.y } end
    path[#path + 1] = { x = there.x, y = there.y }
    path.continent, path.length = graph.continent, 0
    for index = 2, #path do
        path.length = path.length + length(path[index - 1].x, path[index - 1].y, path[index].x, path[index].y)
    end
    return path, path.length
end

-- The tunnel this way enters within so many yards, or that you are in.
function ns.TunnelAhead(way, yards)
    for index = 2, #way do
        if way[index].tunnel then return way[index].tunnel end
        local a, b = way[index - 1], way[index]
        yards = yards - length(a.x, a.y, b.x, b.y)
        if yards < 0 then return end
    end
end

-- The point this many yards along a way: what the arrow points at, so it turns
-- smoothly into a bend instead of swinging round at every corner.
function ns.PointAlong(way, yards)
    for index = 2, #way do
        local a, b = way[index - 1], way[index]
        local size = length(a.x, a.y, b.x, b.y)
        if size >= yards and size > 0 then
            return a.x + (b.x - a.x) * yards / size, a.y + (b.y - a.y) * yards / size
        end
        yards = yards - size
    end
    return way[#way].x, way[#way].y
end
