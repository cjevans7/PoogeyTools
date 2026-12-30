-- PoogeyTools: planned raid groups (also ships in Poogey Raid)
-- The plan's groups 1-8 live in RaidPlan.lua (ns.RaidSetSub, ns.RaidSetSubs,
-- e.sub on ns.RaidRoster() entries). This file adds what sits on top:
--   ns.RaidSubLayout()      the planned groups as lists, for the screens
--   ns.RaidSubTags(list)    "Windfury", "no Shadow Priest"... for one group
--   ns.RaidSuggestSubs(all) fill the groups by role and class
--   ns.RaidArrange()        move the real raid into the planned groups
--   ns.RaidSubsCommand      /poogey raid groups ...
-- Uses only ns exports (loaded after RaidPlan.lua). No frames here.
--
-- ns.RaidArrange moves people with SetRaidSubgroup / SwapRaidSubgroup. It
-- runs ONLY from a click or a typed command, never from an event or a
-- timer: one pass per click. The user asked for the one-click move of many
-- raid members (Dec 2026; see CLAUDE.md).

local addonName, ns = ...

local MELEE = { WARRIOR = true, ROGUE = true, PALADIN = true }

local function Key(name)
    if type(name) ~= "string" then return nil end
    local s = strtrim(name:match("^[^%-%s]+") or name)
    if s == "" then return nil end
    return s:lower()
end

-- What a player is for group building, from their role and class.
-- A Priest counts as a Shadow Priest only once their role is DPS; a role
-- that was only guessed from the class still counts.
local function Kind(e)
    local class = e.class
    if e.role == "tank" then return "tank" end
    if e.role == "heal" then return class == "SHAMAN" and "healsham" or "heal" end
    if class == "SHAMAN" then return "sham" end
    if class == "PRIEST" then return "shadow" end
    if class == "HUNTER" then return "hunter" end
    if MELEE[class or ""] then return "melee" end
    return "caster"
end

local function Counts(list)
    local c = { tank = 0, heal = 0, healsham = 0, sham = 0, shadow = 0, hunter = 0, melee = 0, caster = 0 }
    for _, e in ipairs(list) do
        local k = Kind(e)
        c[k] = c[k] + 1
    end
    c.front = c.tank + c.melee             -- who wants Windfury
    c.healers = c.heal + c.healsham
    c.totems = c.sham + c.healsham
    return c
end

-- Tags for one planned group (a list of roster entries): what the class
-- buffs in it do for it, and what it's missing.
function ns.RaidSubTags(list)
    local c = Counts(list)
    local tags = {}
    if c.front > 0 and c.totems > 0 then
        tags[#tags + 1] = "|cff40ff40Windfury|r"
    elseif c.front >= 2 then
        tags[#tags + 1] = "|cffffa000no Shaman|r"
    end
    if c.healers > 0 and c.shadow > 0 then
        tags[#tags + 1] = "|cff40ff40Shadow Priest|r"
    elseif c.healers >= 2 then
        tags[#tags + 1] = "|cffffa000no Shadow Priest|r"
    end
    return table.concat(tags, ", ")
end

-- Buffs that only reach the caster's own group on WoW Forever (most of
-- the old party buffs reach the whole raid here): for one planned group,
-- each one with whether someone in the group brings it and who.
--   { { name =, icon =, buffs =, on = true/false, who = { names } }, ... }
-- A Priest counts as Shadow once their role is DPS, a Shaman as Resto once
-- their role is healer: the addon can't see anyone's spec.
local SUB_BUFFS = {
    { name = "Shadow Priest", icon = "Spell_Shadow_UnsummonBuilding", buffs = "Vampiric Embrace and the Shadow Priest's Spirit buff",
        has = function(e) return e.class == "PRIEST" and e.role == "dps" end },
    { name = "Paladin", icon = "Spell_Holy_DevotionAura", buffs = "Devotion, Retribution or Concentration Aura",
        has = function(e) return e.class == "PALADIN" end },
    { name = "Resto Shaman", icon = "Spell_Frost_SummonWaterElemental", buffs = "Mana Tide Totem",
        has = function(e) return e.class == "SHAMAN" and e.role == "heal" end },
}
function ns.RaidSubBuffs(list)
    local out = {}
    for i, b in ipairs(SUB_BUFFS) do
        local who = {}
        for _, e in ipairs(type(list) == "table" and list or {}) do
            if type(e) == "table" and b.has(e) then who[#who + 1] = e.full or e.name end
        end
        out[i] = { name = b.name, icon = b.icon, buffs = b.buffs, on = #who > 0, who = who }
    end
    return out
end

-- { subs = { [1] = { entries }, ... up to the raid's group count },
--   none = { entries in the raid, coming or maybe with no group }, count }
function ns.RaidSubLayout()
    local out = { subs = {}, none = {}, count = ns.RaidSubCount and ns.RaidSubCount() or 0 }
    for i = 1, out.count do out.subs[i] = {} end
    if not ns.RaidRoster then return out end
    for _, e in ipairs(ns.RaidRoster()) do
        if e.sub and out.subs[e.sub] then
            table.insert(out.subs[e.sub], e)
        elseif e.status == "ingroup" or ((e.status == "coming" or e.status == "maybe") and not e.archived) then
            out.none[#out.none + 1] = e
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Suggest: fill the groups by role and class
---------------------------------------------------------------------------
-- all = true starts over; otherwise only people with no group are placed
-- and the groups already set stay as they are. Places everyone in the raid
-- or marked Coming. Returns how many were placed, or nil and why.
--
-- The idea (classic raid habits): tanks and melee sit together, four to a
-- group with a Shaman for Windfury; healers sit together, four to a group
-- with a Shadow Priest; Hunters fill the melee groups' gaps; casters and
-- whoever is left take the rest.
function ns.RaidSuggestSubs(all)
    local ok, why = ns.RaidCanSetSubs()
    if not ok then return nil, why end
    local nSubs = ns.RaidSubCount()
    local subs = {}
    for i = 1, nSubs do subs[i] = {} end
    local todo = {}
    for _, e in ipairs(ns.RaidRoster()) do
        local mine = e.status == "ingroup" or (e.status == "coming" and not e.archived)
        if e.planSub and subs[e.planSub] and not (all and mine) then
            table.insert(subs[e.planSub], e)   -- keeps their place (a Maybe with a group does too)
        elseif mine then
            todo[#todo + 1] = e
        end
    end
    if #todo == 0 then return 0, 0 end
    table.sort(todo, function(a, b) return a.name < b.name end)
    local byKind = {}
    for _, e in ipairs(todo) do
        local k = Kind(e)
        byKind[k] = byKind[k] or {}
        table.insert(byKind[k], e)
    end
    local placed = {}
    -- Put e in the group with room that scores best (ties: the lowest
    -- number). score(counts, size, group) returns a number, or nil for
    -- "not here". Returns the group, or nil when every group is full.
    local unplaced = 0
    local function Place(e, score)
        local best, bestScore
        for i = 1, nSubs do
            if #subs[i] < 5 then
                local s = score(Counts(subs[i]), #subs[i], i)
                if s and (not bestScore or s > bestScore) then best, bestScore = i, s end
            end
        end
        if not best then
            for i = 1, nSubs do   -- nowhere it likes: anywhere with room
                if #subs[i] < 5 then best = i break end
            end
        end
        if not best then
            unplaced = unplaced + 1
            return nil
        end
        table.insert(subs[best], e)
        placed[e.name] = best
        return best
    end
    local function Take(kind) return byKind[kind] and table.remove(byKind[kind], 1) or nil end
    local function Left(kind) return byKind[kind] and #byKind[kind] or 0 end

    -- 1. One Shaman for each melee group there will be (DPS Shamans first).
    local front = Left("tank") + Left("melee")
    for i = 1, nSubs do   -- melee groups already set that have no Shaman count too
        local c = Counts(subs[i])
        if c.front > 0 and c.totems == 0 then front = front + 4 end
    end
    local wf = {}   -- groups a Shaman was put in for the melee (a healing one too)
    for _ = 1, math.ceil(front / 4) do
        local e = Take("sham") or Take("healsham")
        if not e then break end
        local g = Place(e, function(c, n)
            if c.totems > 0 then return nil end
            if c.front > 0 and c.front < 5 then return 100 + c.front end   -- a melee group that lacks one
            if c.healers > 0 or c.shadow > 0 then return nil end
            return 10 - n                                                  -- else the emptiest group
        end)
        if g then wf[g] = true end
    end
    -- 2. One Shadow Priest for each healer group there will be.
    local healers = Left("heal") + Left("healsham")
    for _ = 1, math.ceil(healers / 4) do
        local e = Take("shadow")
        if not e then break end
        Place(e, function(c, n, g)
            if wf[g] or c.shadow > 0 then return nil end
            if c.healers > 0 then return 100 + c.healers end
            if c.front > 0 or c.totems > 0 then return nil end
            return 10 - n
        end)
    end
    -- 3. Tanks and melee: with a Shaman first, then with each other.
    for _, kind in ipairs({ "tank", "melee" }) do
        local e = Take(kind)
        while e do
            Place(e, function(c, n, g)
                if wf[g] then return 200 + c.front end
                if c.healers > 0 or c.shadow > 0 then return nil end
                if c.totems > 0 then return 200 + c.front end
                if c.front > 0 then return 100 + c.front end
                return 10 - n
            end)
            e = Take(kind)
        end
    end
    -- 4. Healers: with a Shadow Priest first, then with each other.
    for _, kind in ipairs({ "heal", "healsham" }) do
        local e = Take(kind)
        while e do
            Place(e, function(c, n, g)
                if wf[g] or c.front > 0 then return nil end
                if c.shadow > 0 and c.healers < 4 then return 200 + c.healers end
                if c.healers > 0 then return 100 + c.healers end
                if c.totems > 0 then return nil end
                return 10 - n
            end)
            e = Take(kind)
        end
    end
    -- 5. Hunters into the melee groups' gaps, then everyone else together.
    local e = Take("hunter")
    while e do
        Place(e, function(c, n)
            if c.front > 0 then return 100 + c.front end
            if c.healers > 0 then return nil end
            return 10 - n + c.hunter
        end)
        e = Take("hunter")
    end
    for _, kind in ipairs({ "caster", "sham", "shadow" }) do
        e = Take(kind)
        while e do
            Place(e, function(c, n)
                if c.caster > 0 then return 100 + c.caster end
                if c.front > 0 or c.healers > 0 then return 1 end
                return 10 - n
            end)
            e = Take(kind)
        end
    end
    local map, count = {}, 0
    for name, sub in pairs(placed) do
        map[name] = sub
        count = count + 1
    end
    -- Starting over: anyone who no longer fits (more people than places).
    if all then
        for _, t in ipairs(todo) do
            if not map[t.name] and t.planSub then map[t.name] = 0 end
        end
    end
    local set, err = ns.RaidSetSubs(map)
    if not set then return nil, err end
    return count, unplaced
end

-- The chat line for a Fill groups result.
function ns.RaidSuggestText(n, unplaced, again)
    local full = (unplaced or 0) > 0 and (" No room left for " .. unplaced .. ".") or ""
    if n == 0 then
        return unplaced and unplaced > 0 and ("the groups are full." .. full)
            or ("everyone already has a group. " .. again .. " starts over.")
    end
    return "put " .. n .. " player" .. (n == 1 and "" or "s") .. " into groups." .. full
end

---------------------------------------------------------------------------
-- Move the real raid into the planned groups (from a click only)
---------------------------------------------------------------------------
local blocked = false     -- the game refused a move: don't try again this session
local busyUntil = 0       -- GetTime() until which the raid is still catching up
local BLOCKED_WHY = "This client doesn't let addons move raid members. Drag them in the raid window to match the plan."

local function OnBlocked(_, addon, func)
    if addon ~= addonName or type(func) ~= "string" then return end
    if func:find("RaidSubgroup", 1, true) and not blocked then
        blocked = true
        ns.Print(BLOCKED_WHY)
        if ns.RaidPlanChanged then pcall(ns.RaidPlanChanged) end
    end
end
ns.On("ADDON_ACTION_FORBIDDEN", OnBlocked)
ns.On("ADDON_ACTION_BLOCKED", OnBlocked)

-- How things stand: { can = true/false, why = text when it can't,
-- wrong = people in the raid who aren't in their planned group }.
function ns.RaidArrangeInfo()
    local info = { can = false, wrong = 0 }
    if ns.RaidRoster then
        for _, e in ipairs(ns.RaidRoster()) do
            if e.planSub and e.realSub and e.planSub ~= e.realSub then info.wrong = info.wrong + 1 end
        end
    end
    local api = ns.API
    if blocked then
        info.why = BLOCKED_WHY
    elseif not (ns.RaidPlan and ns.RaidPlan()) then
        info.why = "no raid plan yet."
    elseif not (api.InRaid and api.InRaid()) then
        info.why = "You're not in a raid yet. Make the group a raid first."
    elseif not (api.CanArrangeRaid and api.CanArrangeRaid()) then
        info.why = "Only the raid leader or an assistant can move people."
    elseif api.InCombat and api.InCombat() then
        info.why = "Not while you're in combat."
    elseif GetTime() < busyUntil then
        info.why = "The raid is still catching up with the last move. Try again in a moment."
    else
        info.can = true
    end
    return info
end

-- One pass: everyone in the raid with a planned group goes there, into a
-- free place or by swapping with someone who doesn't belong in that group.
-- Returns moved, left (still out of place), or nil and why.
function ns.RaidArrange()
    local info = ns.RaidArrangeInfo()
    if not info.can then return nil, info.why end
    local api = ns.API
    local want = {}
    for _, e in ipairs(ns.RaidRoster()) do
        local k = Key(e.name)
        if k and e.planSub then want[k] = e.planSub end
    end
    local units = api.RaidUnits()
    local count = {}
    for i = 1, 8 do count[i] = 0 end
    for _, u in ipairs(units) do
        u.want = want[Key(u.name) or ""]
        if count[u.sub] then count[u.sub] = count[u.sub] + 1 end
    end
    local moved, progress = 0, true
    while progress and moved < 80 do
        progress = false
        for _, u in ipairs(units) do
            if u.want and u.want ~= u.sub and count[u.want] then
                if count[u.want] < 5 then
                    if not api.MoveRaidMember(u.index, u.want) then
                        return nil, "the game wouldn't move " .. u.name .. "."
                    end
                    if blocked then return nil, BLOCKED_WHY end
                    if count[u.sub] then count[u.sub] = count[u.sub] - 1 end
                    count[u.want] = count[u.want] + 1
                    u.sub = u.want
                    moved, progress = moved + 1, true
                else
                    -- Full: swap with someone there who should be elsewhere,
                    -- best of all someone who wants this player's group.
                    local other
                    for _, v in ipairs(units) do
                        if v ~= u and v.sub == u.want and v.want ~= v.sub then
                            if not other or (v.want == u.sub and other.want ~= u.sub) then other = v end
                        end
                    end
                    if other then
                        if not api.SwapRaidMembers(u.index, other.index) then
                            return nil, "the game wouldn't swap " .. u.name .. " and " .. other.name .. "."
                        end
                        if blocked then return nil, BLOCKED_WHY end
                        other.sub, u.sub = u.sub, u.want
                        moved, progress = moved + 1, true
                    end
                end
            end
        end
    end
    local left = 0
    for _, u in ipairs(units) do
        if u.want and u.want ~= u.sub then left = left + 1 end
    end
    if moved > 0 then busyUntil = GetTime() + 2 end
    return moved, left
end

-- One player, right after you dragged them to a planned group on Raid groups:
-- if they're in the raid and you may move people, their real group
-- follows (a free place, the player they were dropped on, or someone in
-- that group who is planned elsewhere). Only from that drag, one move per
-- drag. Quietly does nothing when you can't move people (not in a raid,
-- not leader or assistant, in combat): the plan still changed, and Move
-- raid sorts the rest. Returns true when a move went out.
function ns.RaidMoveNow(name, to, other)
    to = tonumber(to)
    local api = ns.API
    if blocked or not to or to < 1 or to > 8 or not (ns.RaidPlan and ns.RaidPlan()) then return false end
    if not (api.InRaid and api.InRaid() and api.CanArrangeRaid and api.CanArrangeRaid()) then return false end
    if api.InCombat and api.InCombat() then return false end
    local units = api.RaidUnits()
    local u, v, inTo = nil, nil, 0
    local k, ok2 = Key(name), other and Key(other) or nil
    for _, x in ipairs(units) do
        local xk = Key(x.name)
        if xk and xk == k then u = x elseif xk and xk == ok2 then v = x end
        if x.sub == to then inTo = inTo + 1 end
    end
    if not u or u.sub == to then return false end
    if GetTime() < busyUntil then
        ns.Print("the raid is still catching up with the last move: the plan changed, Move raid does the rest.")
        return false
    end
    if not (v and v.sub == to) then
        v = nil
        if inTo >= 5 then
            -- Full in the real raid: swap with someone there who is planned elsewhere.
            local want = {}
            for _, e in ipairs(ns.RaidRoster()) do
                local ek = Key(e.name)
                if ek then want[ek] = e.planSub or 0 end
            end
            for _, x in ipairs(units) do
                if x ~= u and x.sub == to and want[Key(x.name) or ""] ~= to then
                    if not v or want[Key(x.name) or ""] == u.sub then v = x end
                end
            end
            if not v then
                ns.Print("group " .. to .. " is full in the raid right now: the plan changed, " .. u.name .. " stays put until there's room.")
                return false
            end
        end
    end
    local sent
    if v then sent = api.SwapRaidMembers(u.index, v.index) else sent = api.MoveRaidMember(u.index, to) end
    if blocked then return false end
    if not sent then
        ns.Print("the game wouldn't move " .. u.name .. ".")
        return false
    end
    busyUntil = GetTime() + 2
    if v then ns.Print("moved " .. u.name .. " to group " .. to .. ", swapped with " .. v.name .. ".") end
    return true
end

-- The chat line for a Move raid result.
function ns.RaidArrangeText(moved, left, again)
    if moved == 0 and left == 0 then return "the raid already matches the planned groups." end
    if left > 0 then return "moved " .. moved .. ", " .. left .. " still out of place: " .. again .. " again in a moment." end
    return "moved " .. moved .. ". Check Raid groups in a moment: everyone in the raid should have a green dot."
end

---------------------------------------------------------------------------
-- /poogey raid groups ...
---------------------------------------------------------------------------
function ns.RaidSubsCommand(rest, cmd)
    cmd = cmd or ns.RAID_CMD or "/poogey raid"
    if not (ns.RaidPlan and ns.RaidPlan()) then
        ns.Print("no raid plan yet. Start one: " .. cmd .. " bd|hyjal|ony")
        return
    end
    local verb, arg = strtrim(rest or ""):match("^(%S*)%s*(.-)$")
    verb = (verb or ""):lower()
    if verb == "suggest" or verb == "fill" then
        local n, why = ns.RaidSuggestSubs(arg:lower() == "all")
        if not n then ns.Print(why) return end
        ns.Print(ns.RaidSuggestText(n, why, cmd .. " groups suggest all"))
    elseif verb == "move" or verb == "sort" then
        local moved, left = ns.RaidArrange()
        if not moved then ns.Print(left) return end
        ns.Print(ns.RaidArrangeText(moved, left, "type it"))
    elseif verb ~= "" then
        -- groups <name> <number>: put one player in a group (0 = none).
        local sub = tonumber(arg)
        if not sub then
            ns.Print(cmd .. " groups (lists them), groups suggest [all], groups move, groups <name> <1-" .. ns.RaidSubCount() .. "|0>")
            return
        end
        local name
        for _, e in ipairs(ns.RaidRoster()) do
            if Key(e.name) == Key(verb) then name = e.name break end
        end
        if not name then ns.Print(verb .. " isn't on the plan.") return end
        local ok, why = ns.RaidSetSub(name, sub)
        if not ok then ns.Print(why) return end
        ns.Print(sub == 0 and (name .. " has no planned group now.") or (name .. " is planned for group " .. sub .. "."))
    else
        local lay = ns.RaidSubLayout()
        local any = false
        for i, list in ipairs(lay.subs) do
            if #list > 0 then
                any = true
                local names = {}
                for _, e in ipairs(list) do names[#names + 1] = e.name end
                local tags = ns.RaidSubTags(list)
                ns.Print("  group " .. i .. ": " .. table.concat(names, ", ") .. (tags ~= "" and (" (" .. tags .. ")") or ""))
            end
        end
        if not any then ns.Print("no groups planned yet. " .. cmd .. " groups suggest fills them by role and class.") end
        if #lay.none > 0 then ns.Print("  no group: " .. #lay.none .. " player" .. (#lay.none == 1 and "" or "s") .. ".") end
    end
end
