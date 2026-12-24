-- The way along the roads in RoadData.lua.
local _, ns = ...

-- A yard off the road counts as this many on it; a yard through a Horde camp as many more,
-- and a yard over ground too steep to walk as this many.
local offRoad, throughCamp, overSteep, campSize = 3, 1, 30, 100
local bucketSize = 200
local sqrt, max, min, floor, huge = math.sqrt, math.max, math.min, math.floor, math.huge

local function length(ax, ay, bx, by) return sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) end

-- Extra cost of the part of a leg that runs through camps.
local function campCost(graph, ax, ay, bx, by, size)
    if size < .01 then return 0 end
    local extra, ux, uy = 0, (bx - ax) / size, (by - ay) / size
    for _, camp in ipairs(graph.camps) do
        local cx, cy = camp[1] - ax, camp[2] - ay
        local along, aside = cx * ux + cy * uy, cx * uy - cy * ux
        if aside > -campSize and aside < campSize then
            local half = sqrt(campSize ^ 2 - aside ^ 2)
            extra = extra + max(0, min(size, along + half) - max(0, along - half))
        end
    end
    return extra * throughCamp
end

-- Whether the ground at a world spot is too steep to walk. Each row of the grid lists, as
-- run lengths, open and steep cells in turn; it is read the first time it is needed.
local function steep(graph, x, y)
    local row = floor((graph.top - x) / graph.cell)
    local edges = graph.rows[row]
    if edges == nil then
        local text = graph.steep[row + 1]
        if text then
            edges = {}
            local at = 0
            for run in text:gmatch("%d+") do at = at + run; edges[#edges + 1] = at end
        end
        edges = edges or false
        graph.rows[row] = edges
    end
    if not edges then return false end
    local column = floor((graph.left - y) / graph.cell)
    local low, high = 0, #edges
    while low < high do
        local middle = floor((low + high + 1) / 2)
        if edges[middle] <= column then low = middle else high = middle - 1 end
    end
    return low % 2 == 1
end

-- A leg off the road. The first and last steps are free of the cliff charge: you stand
-- where you stand, and the grid is coarse beside a slope.
local function offCost(graph, ax, ay, bx, by)
    local size = length(ax, ay, bx, by)
    local cost = size * offRoad + campCost(graph, ax, ay, bx, by, size)
    for at = 30, size - 30, 8 do
        if steep(graph, ax + (bx - ax) * at / size, ay + (by - ay) * at / size) then cost = cost + 8 * overSteep end
    end
    return cost
end

-- The nearest point of a road segment, and how far along it that is (0 to 1).
local function onSegment(segment, x, y)
    local a, b = segment.a, segment.b
    local dx, dy = b.x - a.x, b.y - a.y
    local size = dx * dx + dy * dy
    local t = size > 0 and max(0, min(1, ((x - a.x) * dx + (y - a.y) * dy) / size)) or 0
    return a.x + dx * t, a.y + dy * t, t
end

local function bucket(i, j) return i * 4096 + j end

-- The roads of one continent as a graph, built on first use.
local graphs = {}
local function roadGraph(continent)
    if graphs[continent] ~= nil then return graphs[continent] end
    local data = ns.RoadData and ns.RoadData[continent]
    if not data then graphs[continent] = false; return false end
    local graph = { nodes = {}, segments = {}, buckets = {}, camps = data.camps, continent = continent,
        top = data.top, left = data.left, cell = data.cell, rows = {}, steep = {} }
    for row in (data.steep .. "\n"):gmatch("([^\n]*)\n") do graph.steep[#graph.steep + 1] = row end
    local byPoint = {}
    local function nodeAt(x, y)
        local key = x .. " " .. y
        local node = byPoint[key]
        if not node then
            node = { x = x, y = y, links = {} }
            byPoint[key], graph.nodes[#graph.nodes + 1] = node, node
        end
        return node
    end
    for line in data.roads:gmatch("[^\n]+") do
        local tunnel, points = line:match("^=([^:]+):(.*)")
        local previous
        for x, y in (points or line):gmatch("(-?%d+) (-?%d+)") do
            local node = nodeAt(tonumber(x), tonumber(y))
            if previous and previous ~= node then
                local size = length(previous.x, previous.y, node.x, node.y)
                local cost = size + campCost(graph, previous.x, previous.y, node.x, node.y, size)
                local segment = { a = previous, b = node, cost = cost, tunnel = tunnel }
                graph.segments[#graph.segments + 1] = segment
                previous.links[#previous.links + 1] = { node = node, cost = cost, tunnel = tunnel }
                node.links[#node.links + 1] = { node = previous, cost = cost, tunnel = tunnel }
                for i = floor(min(previous.x, node.x) / bucketSize), floor(max(previous.x, node.x) / bucketSize) do
                    for j = floor(min(previous.y, node.y) / bucketSize), floor(max(previous.y, node.y) / bucketSize) do
                        local key = bucket(i, j)
                        graph.buckets[key] = graph.buckets[key] or {}
                        graph.buckets[key][#graph.buckets[key] + 1] = segment
                    end
                end
            end
            previous = node
        end
    end
    graphs[continent] = graph
    return graph
end

-- The segments in the square ring of buckets this many steps from a spot's own.
local function ring(graph, x, y, step, seen, visit)
    local ci, cj = floor(x / bucketSize), floor(y / bucketSize)
    for i = ci - step, ci + step do
        local edge = i == ci - step or i == ci + step
        for j = cj - step, cj + step, (edge or step == 0) and 1 or 2 * step do
            for _, segment in ipairs(graph.buckets[bucket(i, j)] or {}) do
                if not seen[segment] then seen[segment] = true; visit(segment) end
            end
        end
    end
end

-- Where a spot joins the roads around it: further out only if none are near.
local function jointsAt(graph, x, y)
    local seen, joints = {}, {}
    for step = 0, 12 do
        if joints[1] and step > 3 then break end
        ring(graph, x, y, step, seen, function(segment)
            local px, py, t = onSegment(segment, x, y)
            joints[#joints + 1] = { x = px, y = py, t = t, segment = segment, cost = offCost(graph, px, py, x, y) }
        end)
    end
    return joints
end

-- For one destination: the cheapest way there from every road point. Your own position
-- only has to be joined to it, so walking costs next to nothing.
-- pause: called now and then, to spread the search over several frames.
local function waysTo(graph, x, y, pause)
    local ways = { x = x, y = y, graph = graph, following = {}, via = {}, leave = {}, joint = {} }
    local cost, heapCost, heapNode, count = {}, {}, {}, 0
    ways.cost = cost
    local function push(value, node)
        count = count + 1
        local at = count
        while at > 1 do
            local up = floor(at / 2)
            if heapCost[up] <= value then break end
            heapCost[at], heapNode[at], at = heapCost[up], heapNode[up], up
        end
        heapCost[at], heapNode[at] = value, node
    end
    local function pop()
        local value, node = heapCost[1], heapNode[1]
        local last, lastNode = heapCost[count], heapNode[count]
        heapCost[count], heapNode[count], count = nil, nil, count - 1
        local at = 1
        while at * 2 <= count do
            local down = at * 2
            if down < count and heapCost[down + 1] < heapCost[down] then down = down + 1 end
            if heapCost[down] >= last then break end
            heapCost[at], heapNode[at], at = heapCost[down], heapNode[down], down
        end
        if count > 0 then heapCost[at], heapNode[at] = last, lastNode end
        return value, node
    end
    for _, joint in ipairs(jointsAt(graph, x, y)) do
        local segment = joint.segment
        ways.joint[segment] = joint
        for node, share in pairs({ [segment.a] = joint.t, [segment.b] = 1 - joint.t }) do
            local value = joint.cost + share * segment.cost
            if value < (cost[node] or huge) then cost[node], ways.leave[node] = value, joint; push(value, node) end
        end
    end
    local turns = 0
    while count > 0 do
        turns = turns + 1
        if pause and turns % 100 == 0 then pause() end
        local value, node = pop()
        if value <= cost[node] then
            for _, link in ipairs(node.links) do
                local further = value + link.cost
                if further < (cost[link.node] or huge) then
                    cost[link.node], ways.following[link.node], ways.via[link.node], ways.leave[link.node] =
                        further, node, link.tunnel, nil
                    push(further, link.node)
                end
            end
        end
    end
    return ways
end

-- The cheapest way from a world spot along `ways` to the place they lead to, as points.
-- Two points: straight there.
local function planWay(ways, here)
    local graph = ways.graph
    local bestCost, startX, startY, first, joint, tunnel = offCost(graph, here.x, here.y, ways.x, ways.y)
    bestCost = bestCost * .92  -- the roads have to be clearly better to be worth following
    local seen = {}
    local function try(segment)
        local px, py, t = onSegment(segment, here.x, here.y)
        local join = length(here.x, here.y, px, py)
        if join * offRoad >= bestCost then return end
        join = offCost(graph, here.x, here.y, px, py)
        local target = ways.joint[segment]
        local cost = target and join + math.abs(target.t - t) * segment.cost + target.cost
        if cost and cost < bestCost then bestCost, startX, startY, first, joint, tunnel = cost, px, py, nil, target, nil end
        for node, share in pairs({ [segment.a] = t, [segment.b] = 1 - t }) do
            cost = join + share * segment.cost + (ways.cost[node] or huge)
            if cost < bestCost then bestCost, startX, startY, first, joint, tunnel = cost, px, py, node, nil, segment.tunnel end
        end
    end
    for step = 0, 10 do
        if (step - 1) * bucketSize * offRoad >= bestCost then break end
        ring(graph, here.x, here.y, step, seen, try)
    end
    local start, goal = { x = here.x, y = here.y }, { x = ways.x, y = ways.y }
    if not startX then return { start, goal } end
    local path = { start, { x = startX, y = startY } }
    while first do
        path[#path + 1] = { x = first.x, y = first.y, tunnel = tunnel }  -- tunnel: the leg up to here
        local following = ways.following[first]
        tunnel = following and ways.via[first]
        joint, first = ways.leave[first], following
    end
    if joint then path[#path + 1] = { x = joint.x, y = joint.y } end
    path[#path + 1] = goal
    -- Where the way turns back on itself around a cliff (see ns.PointAlong). A corner can be two
    -- points almost in one spot, so look at the legs before and after it.
    for index = 2, #path - 1 do
        local a, b, after = path[index - 1], path[index], index + 1
        while path[after] and length(b.x, b.y, path[after].x, path[after].y) < 5 do after = after + 1 end
        local c, size = path[after], length(a.x, a.y, b.x, b.y)
        if c and size >= 5 then
            local turn = (b.x - a.x) * (c.x - b.x) + (b.y - a.y) * (c.y - b.y)
            local further = length(b.x, b.y, c.x, c.y)
            if turn < -.3 * size * further then
                -- Cutting the corner, from 40 yards before it to 40 yards after it.
                local before, past = min(1, 40 / size), min(1, 40 / further)
                local fromX, fromY = b.x + (a.x - b.x) * before, b.y + (a.y - b.y) * before
                local toX, toY = b.x + (c.x - b.x) * past, b.y + (c.y - b.y) * past
                for at = 0, 1, .1 do
                    if steep(graph, fromX + (toX - fromX) * at, fromY + (toY - fromY) * at) then b.turnsBack = true end
                end
            end
        end
    end
    return path
end

-- The way you are following: plan holds its points, leg the one you are walking from. It is
-- kept until you stray from it or a much shorter one opens up. Choosing again at every step
-- made the arrow swing round wherever two ways are nearly as good, such as beside a cliff.
local strayed, atCorner, lookAgain = 30, 12, 50
local plan, leg, chosenAt
-- The rest of a plan from here, with its length.
local function restOf(plan, leg, here)
    local rest = { { x = here.x, y = here.y }, length = 0 }
    for index = leg + 1, #plan do
        rest[#rest + 1] = plan[index]
        rest.length = rest.length + length(rest[#rest - 1].x, rest[#rest - 1].y, plan[index].x, plan[index].y)
    end
    return rest
end
-- Moves leg along with you. False once you have strayed.
local function stillOnPlan(here)
    local nearest, ahead = huge, 0
    for index = leg, #plan - 1 do
        local a, b = plan[index], plan[index + 1]
        local x, y = onSegment({ a = a, b = b }, here.x, here.y)
        local away = length(here.x, here.y, x, y)
        if away <= nearest then nearest, leg = away, index end  -- at a bend: the leg after it
        ahead = ahead + length(x, y, b.x, b.y)
        if ahead > 100 then break end
    end
    while leg < #plan - 1 and length(here.x, here.y, plan[leg + 1].x, plan[leg + 1].y) < atCorner do leg = leg + 1 end
    return nearest <= strayed
end

-- The way from (x, y) on a map to a place: world points from you to the place, and its
-- length in yards. Nothing when a straight line is as good, or the roads are not known.
local ways, path, pathX, pathY
function ns.RoadPath(mapID, x, y, place)
    if not place then return end
    if UnitOnTaxi and UnitOnTaxi("player") then return end
    local here, there = ns.WorldPosition(mapID, x, y), ns.WorldPosition(place.mapID, place.x, place.y)
    if not (here and there and here.continent == there.continent) then return end
    local graph = roadGraph(here.continent)
    if not graph then return end
    if not ways or ways.graph ~= graph or ways.x ~= there.x or ways.y ~= there.y then
        ways, pathX, plan = waysTo(graph, there.x, there.y), nil, nil
    end
    -- Standing still, or a step further: the way has not changed.
    if pathX and length(pathX, pathY, here.x, here.y) < 2 then return path, path and path.length end
    pathX, pathY, path = here.x, here.y, nil
    local onPlan = plan and stillOnPlan(here)
    if onPlan and #plan > 2 then path = restOf(plan, leg, here) end
    if not onPlan or path and length(here.x, here.y, chosenAt.x, chosenAt.y) > lookAgain then
        local other = planWay(ways, here)
        local rest = restOf(other, 1, here)
        chosenAt = here
        if not onPlan or rest.length < .7 * path.length then plan, leg, path = other, 1, rest end
    end
    if #plan == 2 then path = nil; return end  -- straight there
    path.continent = graph.continent
    return path, path.length
end

-- Walking distances, for choosing between stops. The roads are searched once from where you
-- are; each stop then only has to be joined to that, and how it joins the roads is kept.
local starts, stopJoints = {}, {}
local function yardsAlong(start, there, straight)
    local graph = start.graph
    local key = graph.continent .. " " .. there.x .. " " .. there.y
    local joints = stopJoints[key]
    if not joints then joints = jointsAt(graph, there.x, there.y); stopJoints[key] = joints end
    local best, yards = huge, straight
    local from, first
    for _, joint in ipairs(joints) do
        local segment, target = joint.segment, start.joint[joint.segment]
        local size = length(segment.a.x, segment.a.y, segment.b.x, segment.b.y)
        local own = length(joint.x, joint.y, there.x, there.y)
        if target then
            local share = math.abs(target.t - joint.t)
            local cost = joint.cost + share * segment.cost + target.cost
            if cost < best then
                best, first = cost, nil
                yards = own + share * size + length(target.x, target.y, start.x, start.y)
            end
        end
        for node, share in pairs({ [segment.a] = joint.t, [segment.b] = 1 - joint.t }) do
            local cost = joint.cost + share * segment.cost + (start.cost[node] or huge)
            if cost < best then best, first, from = cost, node, own + share * size end
        end
    end
    if straight * offRoad < best and offCost(graph, start.x, start.y, there.x, there.y) <= best then return straight end
    if not first then return yards end
    yards = from
    while start.following[first] do
        local following = start.following[first]
        yards, first = yards + length(first.x, first.y, following.x, following.y), following
    end
    local leave = start.leave[first]
    return yards + length(first.x, first.y, leave.x, leave.y) + length(leave.x, leave.y, start.x, start.y)
end

local function searchFrom(here, pause)
    local graph = roadGraph(here.continent)
    if not graph then return end
    if pause then pause() end
    local start = waysTo(graph, here.x, here.y, pause)
    table.insert(starts, 1, start)
    starts[5] = nil
    return start
end

-- Yards on foot between two places ({ mapID, x, y }): along the roads where they are the way
-- to go, else straight. math.huge across the sea, nil when the game cannot tell.
-- near: a search from this many yards away will do (you move, a stop does not).
function ns.WayYards(from, to, near)
    local here = from and ns.WorldPosition(from.mapID, from.x, from.y)
    local there = to and ns.WorldPosition(to.mapID, to.x, to.y)
    if not (here and there) then return nil end
    if here.continent ~= there.continent then return huge end
    local straight = length(here.x, here.y, there.x, there.y)
    local graph = roadGraph(here.continent)
    if not graph or straight < 60 then return straight end
    -- Close by over open ground: no need for a road.
    if straight < 200 and offCost(graph, here.x, here.y, there.x, there.y) < straight * offRoad + 2 * campSize then return straight end
    local start, best
    for _, known in ipairs(starts) do
        local away = known.graph == graph and length(known.x, known.y, here.x, here.y) or huge
        if away <= (near or 10) and (not best or away < best) then start, best = known, away end
    end
    start = start or searchFrom(here)
    return yardsAlong(start, there, straight)
end

-- Search the roads from a place a little per call, one call a frame. True when it is done.
local job, jobPlace
function ns.PrepareWays(place)
    if jobPlace ~= place then
        jobPlace = place
        job = coroutine.create(function()
            local here = ns.WorldPosition(place.mapID, place.x, place.y)
            if here then searchFrom(here, coroutine.yield) end
        end)
    end
    local ok = coroutine.resume(job)
    if ok and coroutine.status(job) ~= "dead" then return false end
    job, jobPlace = nil, nil
    return true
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
-- smoothly into a bend instead of swinging round at every corner. Where the way turns back
-- around a cliff it points at that corner until you are there: further along is behind you.
function ns.PointAlong(way, yards)
    for index = 2, #way do
        local a, b = way[index - 1], way[index]
        local size = length(a.x, a.y, b.x, b.y)
        if size >= yards and size > 0 then
            return a.x + (b.x - a.x) * yards / size, a.y + (b.y - a.y) * yards / size
        end
        yards = yards - size
        if b.turnsBack then return b.x, b.y end
    end
    return way[#way].x, way[#way].y
end
