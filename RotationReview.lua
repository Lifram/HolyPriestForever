local _, ns = ...

local trackedSpells = {
    Renew = true, Heal = true, ["Lesser Heal"] = true, ["Greater Heal"] = true,
    ["Flash Heal"] = true, ["Binding Heal"] = true, ["Prayer of Healing"] = true,
    ["Prayer of Mending"] = true,
    Smite = true, ["Mind Blast"] = true, ["Shadow Word: Pain"] = true,
    ["Holy Fire"] = true, ["Shadow Word: Death"] = true,
}
local fight, lastRecordedFight
local latestFightHadCasts
local pendingCast
local sequenceLimit = 10

local function readable(value)
    return not (issecretvalue and issecretvalue(value))
end

function ns.ObserveRotation(event, unit, castGUID, spellID)
    if event == "PLAYER_REGEN_DISABLED" then
        fight = { count = 0, casts = {}, icons = {}, order = {}, sequence = {} }
    elseif event == "PLAYER_REGEN_ENABLED" then
        if fight then
            latestFightHadCasts = fight.count > 0
            if latestFightHadCasts then lastRecordedFight = fight end
        end
        fight, pendingCast = nil, nil
    elseif not readable(unit) or unit ~= "player" then
        return
    elseif event == "UNIT_SPELLCAST_START" then
        pendingCast = nil
        if readable(castGUID) and type(castGUID) == "string" and castGUID ~= "" and UnitCastingInfo then
            local ok, name, _, icon = pcall(UnitCastingInfo, "player")
            if ok and readable(name) and trackedSpells[name] then
                pendingCast = { guid = castGUID, name = name, icon = readable(icon) and icon or nil }
            end
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_FAILED"
        or event == "UNIT_SPELLCAST_INTERRUPTED" then
        local started
        if pendingCast and readable(castGUID) and castGUID == pendingCast.guid then
            started, pendingCast = pendingCast, nil
        end
        if event ~= "UNIT_SPELLCAST_SUCCEEDED" or not fight then return end

        local name, icon
        if readable(spellID) and type(spellID) == "number" and C_Spell and C_Spell.GetSpellName then
            name = C_Spell.GetSpellName(spellID)
        end
        if not readable(name) or type(name) ~= "string" or name == "" then
            if not started then return end
            name, icon = started.name, started.icon
        elseif trackedSpells[name] then
            icon = C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID)
            if not readable(icon) or icon == nil or icon == 0 then
                icon = started and started.name == name and started.icon or nil
            end
        end
        if not trackedSpells[name] then return end

        fight.count = fight.count + 1
        if not fight.casts[name] then fight.order[#fight.order + 1] = name end
        if type(icon) == "number" and icon > 0 then fight.icons[name] = icon end
        fight.casts[name] = (fight.casts[name] or 0) + 1
        local sequence = fight.sequence
        if #sequence == sequenceLimit then table.remove(sequence, 1) end
        sequence[#sequence + 1] = name
    end
end

function ns.ReadRotationReview()
    if not lastRecordedFight then
        if latestFightHadCasts == false then
            return "No casts recorded", "The last fight ended without any recorded Priest healing or damage casts."
        end
        return "Waiting for a fight", "Finish a fight to review your recorded Priest healing and damage casts."
    end

    local sequence = {}
    for _, name in ipairs(lastRecordedFight.sequence) do
        sequence[#sequence + 1] = ("|T%d:25:25|t"):format(lastRecordedFight.icons[name] or 134400)
    end
    local totals = {}
    for _, name in ipairs(lastRecordedFight.order) do
        totals[#totals + 1] = ("|T%d:15:15|t %s ×%d"):format(lastRecordedFight.icons[name] or 134400, name, lastRecordedFight.casts[name])
    end
    local count = lastRecordedFight.count
    local lines = {
        count > sequenceLimit and ("Last %d recorded casts · oldest to newest"):format(sequenceLimit) or "Cast order · oldest to newest",
        table.concat(sequence, "  "),
        table.concat(totals, "  "),
    }
    local heading = "Last fight"
    if not latestFightHadCasts then
        heading = "Earlier fight"
        table.insert(lines, 1, "No casts recorded in the latest fight.")
    end
    local title = ("%s · %d recorded %s"):format(heading, count, count == 1 and "cast" or "casts")
    return title, table.concat(lines, "\n"), true
end
