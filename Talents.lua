local _, ns = ...

-- Wowhead PvE Dungeon Build: 21 Discipline / 30 Holy.
-- This priority is a leveling order toward the guide's final ranks.
local dungeonBuild = {
    { "Divine Fury", "Holy", 5, "Shortens Heal and Smite casts." },
    { "Holy Specialization", "Holy", 5, "Improves Holy spell critical chance." },
    { "Improved Renew", "Holy", 3, "Increases your Renew healing." },
    { "Holy Nova", "Holy", 1, "Adds a close-range group heal." },
    { "Improved Healing", "Holy", 3, "Reduces the mana cost of your main heals." },
    { "Inspiration", "Holy", 3, "Adds an armor bonus after a critical heal." },
    { "Penance", "Discipline", 1, "Adds a flexible heal or damage spell." },
    { "Soul Warding", "Discipline", 1, "Improves Power Word: Shield." },
    { "Inner Focus", "Discipline", 1, "Gives you a free cast with increased critical chance." },
    { "Meditation", "Discipline", 3, "Keeps some Spirit mana regeneration while casting." },
    { "Wand Specialization", "Discipline", 2, "Improves wand damage during healing downtime." },
    { "Twin Disciplines", "Discipline", 5, "Builds toward the deeper Discipline talents." },
    { "Mental Strength", "Discipline", 5, "Increases your mana pool." },
    { "Improved Power Word: Shield", "Discipline", 3, "Makes your shield absorb more damage." },
    { "Spiritual Healing", "Holy", 3, "Increases healing throughput." },
    { "Spiritual Guidance", "Holy", 5, "Turns Spirit into additional spell power." },
    { "Litany of Light", "Holy", 2, "Fills out the guide's Holy tree." },
}

-- Wowhead Holy Priest leveling guide: the talent order in its embedded calculator
-- (19 Discipline / 32 Holy, one point a level from 5 to 55), read 21 Nov 2026.
-- Wand Specialization comes first only for solo questing; the guide says to skip it
-- when you mostly heal dungeons.
local levelingBuild = {
    { "Wand Specialization", "Discipline", 2, "Your wand does most of your solo damage.", solo = true },
    { "Holy Specialization", "Holy", 5, "Improves Holy spell critical chance." },
    { "Divine Fury", "Holy", 5, "Shortens Heal and Smite casts." },
    { "Inspiration", "Holy", 3, "Adds an armor bonus after a critical heal." },
    { "Holy Nova", "Holy", 1, "Adds a close-range group heal." },
    { "Twilight Focus", "Holy", 1, "Damage is less likely to push back your casts." },
    { "Improved Healing", "Holy", 3, "Reduces the mana cost of your main heals." },
    { "Holy Reach", "Holy", 2, "Extends Smite, Holy Fire, Prayer of Healing and Holy Nova." },
    { "Spirit of Redemption", "Holy", 1, "Keeps you healing for 15 seconds after you die." },
    { "Spiritual Guidance", "Holy", 5, "Turns Spirit into additional spell power." },
    { "Spiritual Healing", "Holy", 3, "Increases healing throughput." },
    { "Litany of Light", "Holy", 2, "Refunds mana when you swap between heals." },
    { "Prayer of Mending", "Holy", 1, "The last Holy talent: a heal that jumps between party members." },
    { "Twin Disciplines", "Discipline", 3, "Builds toward Inner Focus and Meditation." },
    { "Mental Strength", "Discipline", 5, "Increases your mana pool." },
    { "Inner Focus", "Discipline", 1, "Gives you a free cast with increased critical chance." },
    { "Meditation", "Discipline", 3, "Keeps half your Spirit regeneration while casting." },
    { "Twin Disciplines", "Discipline", 5, "Completes Twin Disciplines." },
    { "Improved Power Word: Shield", "Discipline", 3, "Makes your shield absorb more damage." },
}

local function readRecommendation(build, skipSolo)
    local config = C_ClassTalents.GetActiveConfigID()
    local info = config and C_Traits.GetConfigInfo(config)
    local tree = info and info.treeIDs and info.treeIDs[1]
    if not tree then return nil end
    local unspent = 0
    for _, currency in ipairs(C_Traits.GetTreeCurrencyInfo(config, tree, false) or {}) do
        unspent = unspent + math.max(0, currency.quantity or 0)
    end

    local choices = {}
    for _, id in ipairs(C_Traits.GetTreeNodes(tree) or {}) do
        local node = C_Traits.GetNodeInfo(config, id)
        if node and node.entryIDs and #node.entryIDs == 1 then
            local entry = C_Traits.GetEntryInfo(config, node.entryIDs[1])
            local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
            local name = def and def.overrideName
            if def and (not name or name == "") and def.spellID then
                name = C_Spell.GetSpellName(def.spellID)
            end
            if name and name ~= "" then
                local icon = def.overrideIcon
                if (not icon or icon == 0) and def.spellID and C_Spell.GetSpellTexture then
                    icon = C_Spell.GetSpellTexture(def.spellID)
                end
                choices[name] = { rank = node.currentRank or 0, purchasable = node.isVisible and node.canPurchaseRank,
                    icon = icon }
            end
        end
    end
    local result = { points = unspent, matched = 0, target = 0, outside = 0 }
    -- A talent can appear twice in a leveling order (part now, the rest later);
    -- its final target is the highest rank listed.
    local targets = {}
    for _, talent in ipairs(build) do
        if not (skipSolo and talent.solo) then
            local name, _, targetRank = unpack(talent)
            targets[name] = math.max(targets[name] or 0, targetRank)
        end
    end
    for name, targetRank in pairs(targets) do
        result.target = result.target + targetRank
        local node = choices[name]
        if node then result.matched = result.matched + math.min(node.rank, targetRank) end
    end
    for _, talent in ipairs(build) do
        local name, treeName, targetRank, reason = unpack(talent)
        local node = choices[name]
        if node and not (skipSolo and talent.solo) and unspent > 0 and not result.name
            and node.purchasable and node.rank < targetRank then
            result.name, result.tree, result.reason = name, treeName, reason
            result.rank, result.maxRanks = node.rank + 1, targets[name]
            result.icon = node.icon
        end
    end
    local recognized = false
    for name, node in pairs(choices) do
        if targets[name] then recognized = true end
        result.outside = result.outside + math.max(0, node.rank - (targets[name] or 0))
    end
    return recognized and result or nil
end

-- Below 60 the guide's leveling order; at 60 the guide's dungeon build (it says to
-- respec from the leveling tree at 60). Pass the planner's playstyle name.
function ns.GetTalentRecommendation(level, style)
    if not (C_ClassTalents and C_Traits and C_Spell) then return nil end
    local leveling = type(level) == "number" and level < 60
    local build = leveling and levelingBuild or dungeonBuild
    local ok, recommendation = pcall(readRecommendation, build, leveling and style == "Mostly dungeons")
    if not (ok and recommendation) then return nil end
    recommendation.buildName = leveling and "Wowhead leveling build" or "Wowhead Dungeon build"
    return recommendation
end

-- Opening the talents window also changes the action buttons. When add-on code opens it, WoW
-- treats the bars as touched by the add-on and refuses part of their code in combat. So our
-- buttons (InsecureActionButtonTemplate, idle in combat) press the game's own Talents button
-- instead. Give them their own click with HookScript: SetScript would remove the template's.
ns.talentClickTemplate = "InsecureActionButtonTemplate"
function ns.ArmTalentClick(control, prefix, armed)
    local target = armed and TalentMicroButton or nil
    control:SetAttribute("useOnKeyDown", false)
    control:SetAttribute(prefix .. "type1", target and "click" or nil)
    control:SetAttribute(prefix .. "clickbutton1", target)
end
