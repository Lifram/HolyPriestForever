-- Where a quest's enemies live and how strong they are (QuestEnemyData.lua).
-- One quest can count enemies in several places many levels apart, and WoW marks one of them
-- without saying so. Here the arrow gets the levels, and a better place when WoW's is too hard.
local _, ns = ...
local util = ns.util
local public, mapName, validPosition, playerMap, colors = util.public, util.mapName, util.validPosition, util.playerMap, util.colors
local Enemies = {}
ns.Enemies = Enemies

local tooHard = 3        -- levels above you from which a place is worth avoiding
-- What a level above yours is worth in yards of walking, times itself: one level is hardly
-- noticed, four are a fight you may lose, seven are hopeless alone.
local yardsPerLevel = 150
local sameSpot = 450     -- WoW's spot belongs to an area with its middle within this many yards

-- The usual level of an area ({ mapID, x, y, from, to }).
local function usual(area) return (area[4] + area[5]) / 2 end
function Enemies.IsHard(from, to, level) return type(level) == "number" and (from + to) / 2 - level >= tooHard end
function Enemies.Text(from, to) return from == to and tostring(from) or from .. "–" .. to end

local spots = {}
local function spotOf(area)
    if not spots[area] then spots[area] = ns.WorldPosition(area[1], area[2], area[3]) end
    return spots[area]
end

-- The objectives still to do that ask for enemies we know, as rows of QuestEnemyData, and
-- whether one of them is all that is left (only then is it certain where to go).
function Enemies.Pending(id, objectives)
    local rows = id and ns.QuestEnemies and ns.QuestEnemies[id]
    if not rows or ns.DungeonOf(id) then return {}, false end
    objectives = objectives or {}
    local left, found = {}, {}
    for _, objective in ipairs(objectives) do
        if not objective.done then left[#left + 1] = objective.text:lower() end
    end
    if #rows == 1 and #objectives == 1 and #left == 1 then return { rows[1] }, true end  -- in any language
    for _, row in ipairs(rows) do
        for _, text in ipairs(left) do
            if text:find(row[1]:lower(), 1, true) then found[#found + 1] = row; break end
        end
    end
    return found, #found == 1 and #left == 1
end

-- The area WoW's spot lies in, or nil.
local function areaAt(rows, location)
    local spot = ns.WorldPosition(location.mapID, location.x, location.y)
    if not spot then return end
    local nearest, best = nil, sameSpot
    for _, row in ipairs(rows) do
        for index = 2, #row do
            local middle = spotOf(row[index])
            if middle and middle.continent == spot.continent then
                local away = math.sqrt((middle.x - spot.x) ^ 2 + (middle.y - spot.y) ^ 2)
                if away <= best then nearest, best = row[index], away end
            end
        end
    end
    return nearest
end

local chosen = {}  -- quest ID = the area the arrow was given, kept so it does not change its mind
-- WoW's place for an objective, with the levels there; or an easier area, when WoW's is too
-- hard for you and the easier one is worth the walk.
function Enemies.Place(id, objectives, location, level)
    if not (location and validPosition(location.x, location.y)) then return location end
    local rows, certain = Enemies.Pending(id, objectives)
    local marked = #rows > 0 and areaAt(rows, location)
    if not marked then chosen[id] = nil; return location end
    location.enemies = { marked[4], marked[5] }
    if not certain or not (chosen[id] or Enemies.IsHard(marked[4], marked[5], level)) then return location end
    local ok, mapID, x, y = pcall(playerMap)
    if not (ok and validPosition(x, y)) then return location end
    local here = { mapID = mapID, x = x, y = y }
    local function effort(area)
        local yards = ns.WayYards(here, { mapID = area[1], x = area[2], y = area[3] }, 150)
        return yards and yards + yardsPerLevel * math.max(0, usual(area) - level) ^ 2 or math.huge
    end
    local best, least = marked, effort(marked)
    for index = 2, #rows[1] do
        local area = rows[1][index]
        if area ~= marked and usual(area) <= usual(marked) - 2 or area == chosen[id] then
            local cost = effort(area)
            if area == chosen[id] then cost = cost * .75 end
            if cost < least then best, least = area, cost end
        end
    end
    if best == marked and chosen[id] ~= marked then chosen[id] = nil; return location end
    chosen[id] = best
    return { mapID = best[1], name = mapName(best[1]), x = best[2], y = best[3], enemies = { best[4], best[5] },
        instead = best ~= marked and { marked[4], marked[5] } or nil }
end

-- The levels on the world map, one label for each area of the quest the line leads to.
function Enemies.DrawLevels(quest, mapID, canvas, layer)
    local shown = 0
    local width, height = canvas:GetSize()
    if quest and quest.id and not quest.ready and not quest.pickup and type(width) == "number" and type(height) == "number" then
        local level = public(UnitLevel("player"))
        local unit = 1 / math.max(.1, canvas:GetScale())  -- the same size at any zoom
        local font = GameFontNormal:GetFont()
        for _, row in ipairs((Enemies.Pending(quest.id, quest.objectives))) do
            for index = 2, #row do
                local area = row[index]
                if area[1] == mapID then
                    shown = shown + 1
                    local label = layer.labels[shown]
                    if not label then label = layer:CreateFontString(nil, "OVERLAY"); layer.labels[shown] = label end
                    local tone = Enemies.IsHard(area[4], area[5], level) and colors.copper or { 1, 1, 1 }
                    label:SetFont(font, 13 * unit, "OUTLINE")
                    label:SetText(Enemies.Text(area[4], area[5]))
                    label:SetTextColor(tone[1], tone[2], tone[3], 1)
                    label:ClearAllPoints()
                    -- Under the middle, where WoW puts its own quest mark.
                    label:SetPoint("TOP", layer, "TOPLEFT", area[2] * width, -area[3] * height - 14 * unit)
                    label:Show()
                end
            end
        end
    end
    for index = shown + 1, #layer.labels do layer.labels[index]:Hide() end
    layer:SetShown(shown > 0)
end
