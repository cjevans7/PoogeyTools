-- PoogeyTools: Compatibility layer
-- WoW clients differ in which API they expose: older Classic clients use
-- global functions (GetFactionInfo, GetTradeSkillInfo, GetSpellInfo...),
-- newer ones moved them into namespaces (C_Reputation, C_TradeSkillUI,
-- C_Spell). Everything else in PoogeyTools goes through these wrappers, which
-- pick whichever version this client has.

local _, ns = ...
local api = {}
ns.API = api

---------------------------------------------------------------------------
-- Secret values
-- Newer engines hand addons "secret" numbers in restricted situations (e.g.
-- spell cooldowns in combat). Addon code may hold them but any comparison
-- throws an error. api.IsSecret(v) says whether v is one; the cooldown
-- wrappers below return nil instead of a secret, so callers never see one.
---------------------------------------------------------------------------
local issecret = _G.issecretvalue

local function ComparisonFails(v)
    return not pcall(function() return v < 0 end)
end

-- Must never compare v itself before knowing it's not secret (even v == nil
-- could error). issecretvalue and type() are both safe on any value.
function api.IsSecret(v)
    if issecret then return issecret(v) and true or false end
    -- Clients without issecretvalue: test whether comparing it errors.
    -- This only detects secret numbers; such clients aren't expected to
    -- have secret strings.
    if type(v) == "number" then return ComparisonFails(v) end
    return false
end

-- Returns start, duration only if both are plain numbers; otherwise nil.
local function Readable(start, duration)
    if type(start) ~= "number" or type(duration) ~= "number" then return nil end
    if api.IsSecret(start) or api.IsSecret(duration) then return nil end
    return start, duration
end

---------------------------------------------------------------------------
-- Reputation
-- api.FactionInfo(i) returns a table:
--   { name, standing, value, min, max, id, isHeader, isCollapsed, hasRep, isChild }
---------------------------------------------------------------------------
local R = C_Reputation
local newRep = R and R.GetNumFactions and R.GetFactionDataByIndex

function api.NumFactions()
    if newRep then return R.GetNumFactions() or 0 end
    return GetNumFactions and GetNumFactions() or 0
end

function api.FactionInfo(i)
    if newRep then
        local d = R.GetFactionDataByIndex(i)
        if not d then return nil end
        return {
            name = d.name,
            standing = d.reaction,
            value = d.currentStanding,
            min = d.currentReactionThreshold,
            max = d.nextReactionThreshold,
            id = d.factionID,
            isHeader = d.isHeader,
            isCollapsed = d.isCollapsed,
            hasRep = d.isHeaderWithRep,
            isChild = d.isChild,
        }
    end
    if not GetFactionInfo then return nil end
    local name, _, standing, barMin, barMax, value, _, _, isHeader, isCollapsed, hasRep, _, isChild, id =
        GetFactionInfo(i)
    if not name then return nil end
    return {
        name = name, standing = standing, value = value, min = barMin, max = barMax, id = id,
        isHeader = isHeader, isCollapsed = isCollapsed, hasRep = hasRep, isChild = isChild,
    }
end

function api.ExpandFaction(i)
    if R and R.ExpandFactionHeader then return R.ExpandFactionHeader(i) end
    if ExpandFactionHeader then return ExpandFactionHeader(i) end
end

function api.CollapseFaction(i)
    if R and R.CollapseFactionHeader then return R.CollapseFactionHeader(i) end
    if CollapseFactionHeader then return CollapseFactionHeader(i) end
end

---------------------------------------------------------------------------
-- Spells
---------------------------------------------------------------------------
function api.SpellName(spellID)
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(spellID)
        return info and info.name
    end
    if GetSpellInfo then return (GetSpellInfo(spellID)) end
end

-- Returns start, duration (GetTime() based), like the classic API.
-- Returns nil when the game won't tell us right now (secret values).
function api.SpellCooldown(spellID)
    if C_Spell and C_Spell.GetSpellCooldown then
        local cd = C_Spell.GetSpellCooldown(spellID)
        if cd then return Readable(cd.startTime, cd.duration) end
        return nil
    end
    if GetSpellCooldown then return Readable(GetSpellCooldown(spellID)) end
end

---------------------------------------------------------------------------
-- Profession window
-- api.TradeSkillRecipes() returns a list of { name, remaining } for the
-- open profession, where remaining is cooldown seconds left (0 if ready).
-- Returns nil if no profession API is available at all.
---------------------------------------------------------------------------
local T = C_TradeSkillUI

local function OldTradeSkillList()
    local list = {}
    for i = 1, GetNumTradeSkills() do
        local name, skillType = GetTradeSkillInfo(i)
        if name and skillType ~= "header" and skillType ~= "subheader" then
            local remaining = (GetTradeSkillCooldown(i)) or 0
            -- A secret cooldown is unknown: leave the recipe out of this scan.
            if not api.IsSecret(remaining) then
                list[#list + 1] = { name = name, remaining = remaining }
            end
        end
    end
    return list
end

local function NewTradeSkillList()
    local list = {}
    for _, recipeID in ipairs(T.GetAllRecipeIDs() or {}) do
        local info = T.GetRecipeInfo(recipeID)
        if info and info.name and info.learned ~= false then
            local remaining = 0
            if T.GetRecipeCooldown then
                remaining = (T.GetRecipeCooldown(recipeID)) or 0
            end
            if not api.IsSecret(remaining) then
                list[#list + 1] = { name = info.name, remaining = remaining, spellID = recipeID }
            end
        end
    end
    return list
end

function api.TradeSkillRecipes()
    -- Prefer the old API if it reports anything (Classic clients may have a
    -- partial C_TradeSkillUI that doesn't cover the classic window).
    if GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillCooldown and (GetNumTradeSkills() or 0) > 0 then
        return OldTradeSkillList(), "classic"
    end
    if T and T.GetAllRecipeIDs and T.GetRecipeInfo then
        return NewTradeSkillList(), "C_TradeSkillUI"
    end
    if GetNumTradeSkills then return {}, "classic" end
    return nil, "none"
end

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------
local getItemCD = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
if getItemCD then
    -- Same as SpellCooldown: start, duration, or nil if secret/unavailable.
    function api.ItemCooldown(itemID)
        local start, duration = getItemCD(itemID)
        return Readable(start, duration)
    end
end
api.ItemCount = GetItemCount or (C_Item and C_Item.GetItemCount)

---------------------------------------------------------------------------
-- /poogey debug: everything needed to diagnose tracking problems in one go.
---------------------------------------------------------------------------
local function Has(path)
    local v = _G
    for part in path:gmatch("[^%.]+") do
        if type(v) ~= "table" then return "no" end
        v = v[part]
    end
    return v ~= nil and "yes" or "no"
end

ns.AddCommand("debug", "print diagnostic info (send this when reporting a problem)", function()
    local function line(label, value)
        DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100" .. label .. ":|r " .. tostring(value))
    end
    local version, build, _, iface = GetBuildInfo()
    ns.Print("debug info")
    line("client", tostring(version) .. " build " .. tostring(build) .. " interface " .. tostring(iface))
    local name, realmFromName = UnitName("player")
    line("UnitName", tostring(name) .. " / " .. tostring(realmFromName))
    line("GetRealmName", "'" .. tostring(GetRealmName and GetRealmName()) .. "'")
    line("realm used", "'" .. ns.RealmName() .. "'  key: " .. ns.CharKey())

    line("rep API", "C_Reputation.GetFactionDataByIndex=" .. Has("C_Reputation.GetFactionDataByIndex")
        .. "  GetFactionInfo=" .. Has("GetFactionInfo"))
    local okN, n = pcall(api.NumFactions)
    line("faction rows", okN and n or ("error: " .. tostring(n)))
    line("last rep scan", ns.repScanInfo and ns.repScanInfo.result or "?")

    line("profession API", "GetTradeSkillInfo=" .. Has("GetTradeSkillInfo")
        .. "  C_TradeSkillUI.GetAllRecipeIDs=" .. Has("C_TradeSkillUI.GetAllRecipeIDs")
        .. "  C_TradeSkillUI.GetRecipeCooldown=" .. Has("C_TradeSkillUI.GetRecipeCooldown"))
    line("last profession scan", ns.cdScanInfo and ns.cdScanInfo.result or "?")
    line("spell API", "C_Spell.GetSpellCooldown=" .. Has("C_Spell.GetSpellCooldown")
        .. "  GetSpellCooldown=" .. Has("GetSpellCooldown"))
    local okS, start, duration = pcall(api.SpellCooldown, 18560)
    line("Mooncloth spell cooldown", okS and (tostring(start) .. " / " .. tostring(duration)) or ("error: " .. tostring(start)))

    local c = ns.CurrentChar()
    local nReps, nCds = 0, 0
    for _ in pairs(c.reps or {}) do nReps = nReps + 1 end
    for _ in pairs(c.cooldowns or {}) do nCds = nCds + 1 end
    line("this character", nReps .. " reps, " .. nCds .. " cooldowns saved")
    line("unknown events", #ns.unknownEvents > 0 and table.concat(ns.unknownEvents, ", ") or "none")
    if #ns.errors > 0 then
        for i, err in ipairs(ns.errors) do line("error " .. i, err) end
    else
        line("errors", "none this session")
    end
end)
