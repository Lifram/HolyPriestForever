-- Main roads, traced from the zone maps, and the way along them.
local _, ns = ...

-- Per zone map. roads: map positions in percent, x1, y1, x2, y2, ... Roads join where
-- they share exactly the same point. camps: { x, y, yards }, Horde places to keep clear of.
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
            { 62.7,62.2, 64.2,57.5, 65.2,53.0, 67.5,49.0, 73.5,45.0, 77.8,42.0 },
            { 39.6,16.0, 39.3,17.4, 37.3,18.1, 35.4,18.6, 33.4,17.7, 32.4,16.1, 31.5,14.6, 30.4,14.5 },
            { 50.0,46.3, 50.2,43.7 },
            { 69.8,87.4, 72.2,86.4 },
            -- The Charred Vale, across its open floor, and on to Desolace
            { 45.5,41.7, 44.9,41.7, 40.1,41.9, 38.4,42.9, 36.9,45.2, 36.7,47.9, 36.5,50.3, 36.2,52.4, 35.5,54.8,
              35.1,56.7, 34.9,59.4, 31.5,72.6, 30.5,76.2, 29.2,81.1 },
        },
        camps = {
            { 47.0, 61.0, 150 },  -- Sun Rock Retreat
            { 72.5, 95.2, 120 },  -- Malaka'jin
        },
    },
}

-- A yard off the road counts as this many on it; a yard through a camp as many more.
-- Lower the first and ways cut over ridges at bends; raise the second and they leave the
-- road through cliffs and lakes to avoid a camp.
local offRoad, throughCamp = 2.3, 1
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

local function offCost(graph, ax, ay, bx, by)
    local size = length(ax, ay, bx, by)
    return size * offRoad + campCost(graph, ax, ay, bx, by, size)
end

-- The nearest point of a road segment, and how far along it that is (0 to 1).
local function onSegment(segment, x, y)
    local a, b = segment.a, segment.b
    local dx, dy = b.x - a.x, b.y - a.y
    local t = max(0, min(1, ((x - a.x) * dx + (y - a.y) * dy) / (dx * dx + dy * dy)))
    return a.x + dx * t, a.y + dy * t, t
end

-- Roads as a graph in world yards, built on first use.
local graphs = {}
local function roadGraph(mapID)
    if graphs[mapID] then return graphs[mapID] end
    local zone = ns.Roads[mapID]
    if not zone then return end
    local graph = { nodes = {}, segments = {}, camps = {} }
    for _, camp in ipairs(zone.camps or {}) do
        local world = ns.WorldPosition(mapID, camp[1] / 100, camp[2] / 100)
        if not world then return end
        graph.camps[#graph.camps + 1] = { x = world.x, y = world.y, r = camp[3] }
    end
    local byPoint = {}
    for _, road in ipairs(zone.roads) do
        local previous
        for index = 1, #road, 2 do
            local key = road[index] .. ":" .. road[index + 1]
            local node = byPoint[key]
            if not node then
                local world = ns.WorldPosition(mapID, road[index] / 100, road[index + 1] / 100)
                if not world then return end
                node = { x = world.x, y = world.y, links = {} }
                byPoint[key], graph.nodes[#graph.nodes + 1] = node, node
                graph.continent = world.continent
            end
            if previous then
                local size = length(previous.x, previous.y, node.x, node.y)
                local cost = size + campCost(graph, previous.x, previous.y, node.x, node.y, size)
                graph.segments[#graph.segments + 1] = { a = previous, b = node, cost = cost }
                previous.links[#previous.links + 1] = { node = node, cost = cost }
                node.links[#node.links + 1] = { node = previous, cost = cost }
            end
            previous = node
        end
    end
    graphs[mapID] = graph
    return graph
end

-- For one destination: the cheapest way there from every road point. Your own position
-- only has to be joined to it, so walking costs next to nothing.
local function waysTo(graph, x, y)
    local ways = { x = x, y = y, graph = graph, cost = {}, following = {}, leave = {}, joint = {} }
    for _, segment in ipairs(graph.segments) do
        local px, py, t = onSegment(segment, x, y)
        local joint = { x = px, y = py, t = t, cost = offCost(graph, px, py, x, y) }
        ways.joint[segment] = joint
        for node, share in pairs({ [segment.a] = t, [segment.b] = 1 - t }) do
            local cost = joint.cost + share * segment.cost
            if cost < (ways.cost[node] or math.huge) then ways.cost[node], ways.leave[node] = cost, joint end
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
    if not place or place.mapID ~= mapID or not ns.Roads[mapID] then return end
    if UnitOnTaxi and UnitOnTaxi("player") then return end
    local here, there = ns.WorldPosition(mapID, x, y), ns.WorldPosition(mapID, place.x, place.y)
    local graph = here and there and roadGraph(mapID)
    if not graph then return end
    if not ways or ways.graph ~= graph or ways.x ~= there.x or ways.y ~= there.y then
        ways, pathX, onRoads = waysTo(graph, there.x, there.y), nil, false
    end
    -- Standing still, or a step further: the way has not changed.
    if pathX and length(pathX, pathY, here.x, here.y) < 2 then return path, path and path.length end
    pathX, pathY, path = here.x, here.y, nil
    local bestCost, startX, startY, first, joint = offCost(graph, here.x, here.y, there.x, there.y)
    -- The roads have to be clearly better to be taken up, so near ties never flicker.
    if not onRoads then bestCost = bestCost * .92 end
    for _, segment in ipairs(graph.segments) do
        local px, py, t = onSegment(segment, here.x, here.y)
        local join = length(here.x, here.y, px, py) * offRoad
        if join < bestCost then
            join = offCost(graph, here.x, here.y, px, py)
            local target = ways.joint[segment]
            local cost = join + math.abs(target.t - t) * segment.cost + target.cost
            if cost < bestCost then bestCost, startX, startY, first, joint = cost, px, py, nil, target end
            for node, share in pairs({ [segment.a] = t, [segment.b] = 1 - t }) do
                cost = join + share * segment.cost + ways.cost[node]
                if cost < bestCost then bestCost, startX, startY, first, joint = cost, px, py, node, nil end
            end
        end
    end
    onRoads = startX ~= nil
    if not startX then return end
    path = { { x = here.x, y = here.y }, { x = startX, y = startY } }
    while first do
        path[#path + 1] = { x = first.x, y = first.y }
        joint, first = ways.leave[first], ways.following[first]
    end
    if joint then path[#path + 1] = { x = joint.x, y = joint.y } end
    path[#path + 1] = { x = there.x, y = there.y }
    path.continent, path.length = graph.continent, 0
    for index = 2, #path do
        path.length = path.length + length(path[index - 1].x, path[index - 1].y, path[index].x, path[index].y)
    end
    return path, path.length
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
