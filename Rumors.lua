-- Zone secrets: the rumors the journal and the launcher hint at.
local _, ns = ...
local util = ns.util
local public, validPosition, playerMap = util.public, util.validPosition, util.playerMap

local rumors = {
    { title = "A light in the mist", clue = "A fallen watchman left a light in the mist.",
        prize = "Night Watchman's Torch",
        effect = "A torch you light from your bags. Burns 5 minutes and goes out in combat. Soulbound.",
        needs = "Nothing. No level, quest, profession or fight.",
        hint = "A fallen Night Watch guard lies somewhere in Duskwood, at one of nine spots, at any time of day. Click him to take his torch. Riding a loop with /target Night Watch Guard finds him fastest.",
        done = { 98372, 99267 },
        location = { mapID = 1431, name = "Duskwood", x = .236, y = .334 },
        spots = {
            { .170, .549, "Raven Hill, behind the houses" }, { .236, .334, "North of Raven Hill" },
            { .287, .333, "Raven Hill Cemetery" }, { .220, .730, "Addle's Stead, barn door" },
            { .301, .673, "East of Addle's Stead" }, { .476, .594, "Road south of the Twilight Grove" },
            { .455, .792, "Road south to Stranglethorn" }, { .661, .340, "Brightwood Grove" },
            { .688, .694, "South-west of Darkshire" },
        } },
    { title = "Strange fish in Redridge", clue = "They say the fish east of Everstill have a strange effect.",
        prize = "Savory Whimsyfin Delight",
        effect = "Turns you into an Orc Ninja or Orc Pirate for up to an hour. Raw Whimsyfin does something silly.",
        needs = "Fishing, Cooking 85, and Mild Spices from a cooking vendor.",
        hint = "Fish for Whimsyfin east of Lake Everstill. The recipe is a rare drop from Redridge creatures such as Great Goretusks, Redridge Thrashers and Blackrock Grunts; check the Auction House first, it can be traded.",
        location = { mapID = 1433, name = "Redridge Mountains", x = .608, y = .699 },
        spots = {
            { .608, .699, "River south of Stonewatch Keep" }, { .619, .706, "River south of Stonewatch Keep" },
            { .744, .624, "Water by the Tower of Ilgalar" }, { .272, .668, "Great Goretusks, for the recipe" },
        } },
}
-- True once you have done the secret (when the game can tell).
function rumors.found(rumor)
    if not (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) then return false end
    for _, id in ipairs(rumor.done or {}) do
        local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
        if ok and public(done) == true then return true end
    end
    return false
end
-- The spot closest to you (on the rumor's map), as a place Navigate can use.
function rumors.nearest(rumor)
    local best, bestDistance = rumor.spots and rumor.spots[1]
    local ok, mapID, x, y = pcall(playerMap)
    if ok and mapID == rumor.location.mapID and validPosition(x, y) then
        for _, spot in ipairs(rumor.spots or {}) do
            local distance = (spot[1] - x) ^ 2 + (spot[2] - y) ^ 2
            if not bestDistance or distance < bestDistance then best, bestDistance = spot, distance end
        end
    end
    if not best then return rumor.location end
    return { mapID = rumor.location.mapID, name = rumor.location.name, x = best[1], y = best[2], label = best[3],
        near = bestDistance ~= nil }
end
function rumors.details(rumor, full)
    local lines = { rumor.effect, "Needs: " .. rumor.needs }
    if full and rumor.spots then
        lines[#lines + 1] = "\nWhere to look"
        for _, spot in ipairs(rumor.spots) do
            lines[#lines + 1] = ("%s · %.1f, %.1f"):format(spot[3], spot[1] * 100, spot[2] * 100)
        end
    end
    return table.concat(lines, "\n")
end
ns.rumors = rumors
