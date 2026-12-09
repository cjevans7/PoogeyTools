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

-- Craft window (classic Enchanting, and hunters' Beast Training).
-- Returns a list of recipe names, or nil if this client has no Craft API.
-- Recipes inside collapsed headers aren't visible, so the list may be partial.
function api.CraftRecipes()
    if not (GetNumCrafts and GetCraftInfo) then return nil end
    local list = {}
    for i = 1, GetNumCrafts() or 0 do
        local name, _, craftType = GetCraftInfo(i)
        if craftType ~= "header" and type(name) == "string" and not api.IsSecret(name) then
            list[#list + 1] = name
        end
    end
    return list
end

-- Item id from an item link, or nil.
local function LinkID(link)
    if type(link) ~= "string" or api.IsSecret(link) then return nil end
    return tonumber(link:match("item:(%d+)"))
end
api.LinkID = LinkID

-- One recipe's reagents as { {id, name, count}, ... }, or nil when the game
-- hasn't loaded them all yet (never a partial list).
local function Reagents(numFn, infoFn, linkFn, i)
    local n = numFn(i)
    if api.IsSecret(n) or type(n) ~= "number" or n < 1 then return nil end
    local list = {}
    for r = 1, n do
        local name, _, count = infoFn(i, r)
        if api.IsSecret(name) or api.IsSecret(count) then return nil end
        if type(name) ~= "string" or name == "" or type(count) ~= "number" then return nil end
        list[r] = { id = linkFn and LinkID(linkFn(i, r)) or nil, name = name, count = count }
    end
    return list
end

-- Reagents of every recipe visible in the open Craft window (classic
-- Enchanting) or TradeSkill window: { [recipe name] = reagents }, or nil if
-- this client has no such API. Recipes in collapsed headers are missing.
function api.CraftReagents()
    if not (GetNumCrafts and GetCraftInfo and GetCraftNumReagents and GetCraftReagentInfo) then return nil end
    local out = {}
    for i = 1, GetNumCrafts() or 0 do
        local name, _, craftType = GetCraftInfo(i)
        if craftType ~= "header" and type(name) == "string" and not api.IsSecret(name) then
            local ok, list = pcall(Reagents, GetCraftNumReagents, GetCraftReagentInfo, GetCraftReagentItemLink, i)
            if ok and list then out[name] = list end
        end
    end
    return out
end

function api.TradeSkillReagents()
    if not (GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillNumReagents
        and GetTradeSkillReagentInfo) then return nil end
    local out = {}
    for i = 1, GetNumTradeSkills() or 0 do
        local name, skillType = GetTradeSkillInfo(i)
        if skillType ~= "header" and skillType ~= "subheader" and type(name) == "string"
            and not api.IsSecret(name) then
            local ok, list = pcall(Reagents, GetTradeSkillNumReagents, GetTradeSkillReagentInfo,
                GetTradeSkillReagentItemLink, i)
            if ok and list then out[name] = list end
        end
    end
    return out
end

-- What the other player has put in a trade slot: id (may be nil), name,
-- quantity; or nil for an empty slot; "loading" while the item isn't known.
function api.TradeTargetItem(slot)
    if not GetTradeTargetItemInfo then return nil end
    local ok, name, _, qty = pcall(GetTradeTargetItemInfo, slot)
    if not ok or api.IsSecret(name) or api.IsSecret(qty) then return nil end
    local link = GetTradeTargetItemLink and select(2, pcall(GetTradeTargetItemLink, slot))
    if type(link) ~= "string" or api.IsSecret(link) or not link:find("|H") then link = nil end
    local id = LinkID(link)
    if type(name) ~= "string" or name == "" then
        return id and "loading" or nil
    end
    return id, name, tonumber(qty) or 1, link
end

---------------------------------------------------------------------------
-- Chat
---------------------------------------------------------------------------
-- Newer engines move SendChatMessage into C_ChatInfo. Public channels only
-- accept it during a click or key press, so call this straight from one.
function api.SendChat(msg, chatType, language, target)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    return send(msg, chatType, language, target)
end

---------------------------------------------------------------------------
-- Groups. IsInGroup is the modern call; older clients only count members.
function api.InGroup()
    if IsInGroup then
        local ok, v = pcall(IsInGroup)
        if ok and not api.IsSecret(v) then return v and true or false end
    end
    local function Count(fn)
        if not fn then return 0 end
        local ok, n = pcall(fn)
        if not ok or api.IsSecret(n) then return 0 end
        return tonumber(n) or 0
    end
    return Count(GetNumGroupMembers) > 0 or Count(GetNumPartyMembers) > 0
        or Count(GetNumRaidMembers) > 0
end

-- Puts the star raid marker (icon 1) on you, unless it's already there
-- (setting the same icon again would take it off). Not a protected call,
-- but in a raid it needs leader or assistant, so failures are ignored.
-- Returns true when it set the star.
function api.StarSelf()
    if not SetRaidTarget then return false end
    if GetRaidTargetIndex then
        local ok, idx = pcall(GetRaidTargetIndex, "player")
        if ok and not api.IsSecret(idx) and idx == 1 then return false end
    end
    local ok = pcall(SetRaidTarget, "player", 1)
    return ok
end

-- The Trade channel's number and name, and how it was found; nil if you
-- aren't in it (it only exists in cities). Prefers the game's own channel
-- type (Trade is zone channel 2 in every language) over the English name.
-- Clients differ in how they report channels, so three sources are tried:
--   1. the channel a Trade message last arrived on (CHAT_MSG_CHANNEL says
--      which channel number and type it came from)
--   2. GetChannelList()   3. GetChannelName(1..n)
local learned          -- { number, name } from incoming Trade messages
local TRADE_ZONE_CHANNEL = 2

local function Plain(v) return type(v) == "string" and not api.IsSecret(v) and v ~= "" end

-- Every joined, active channel: list of { number, name }.
function api.JoinedChannels()
    local list, seen = {}, {}
    local function add(num, name)
        if api.IsSecret(num) then return end
        num = tonumber(num)
        if num and num > 0 and Plain(name) and not seen[num] then
            seen[num] = true
            list[#list + 1] = { num, name }
        end
    end
    if GetChannelList then
        -- (number, name, disabled) triples on newer clients, pairs on old
        -- ones. Disabled = greyed out, e.g. Trade outside a city: skip it.
        local n = select("#", GetChannelList())
        local t = { GetChannelList() }
        local step = (n % 3 == 0 and type(t[2]) == "string" and type(t[3]) ~= "number") and 3 or 2
        for i = 1, n - 1, step do
            if step == 3 and t[i + 2] == true then
                -- Mark it seen so the GetChannelName loop can't re-add it.
                if not api.IsSecret(t[i]) and tonumber(t[i]) then seen[tonumber(t[i])] = true end
            else
                add(t[i], t[i + 1])
            end
        end
    end
    for i = 1, (MAX_WOW_CHAT_CHANNELS or 20) do
        local num, name = GetChannelName(i)
        add(num, name)
    end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    return list
end

local function IsTradeName(name)
    local n = name:lower()
    -- "Trade - City" / "Trade - Orgrimmar" / "Trade"; not "Trade (Services)".
    return n:find("^trade%s*%-") or n == "trade" or n:find("^trade%s*%(global")
end

function api.TradeChannel()
    local joined = api.JoinedChannels()
    -- 1. Learned from chat, if that number is still the same channel.
    if learned then
        for _, ch in ipairs(joined) do
            if ch[1] == learned[1] and (ch[2] == learned[2] or IsTradeName(ch[2])) then
                return ch[1], ch[2], "seen in chat"
            end
        end
    end
    -- 2. The game's channel type, then the English name.
    local info = C_ChatInfo and C_ChatInfo.GetChannelInfoFromIdentifier
    if info then
        for _, ch in ipairs(joined) do
            local ok, data = pcall(info, ch[2])
            if ok and type(data) == "table" and data.zoneChannelID == TRADE_ZONE_CHANNEL then
                return ch[1], ch[2], "channel type"
            end
        end
    end
    for _, ch in ipairs(joined) do
        if IsTradeName(ch[2]) then return ch[1], ch[2], "name" end
    end
    -- Channel list unreadable on this client: trust what chat told us
    -- (cleared when you leave the channel or change zone).
    if learned and #joined == 0 then return learned[1], learned[2], "seen in chat" end
    return nil
end

-- Both events carry (arg1, sender, lang, channelName, target, flags,
-- zoneChannelID, channelNumber, channelBaseName, ...). For the NOTICE event
-- arg1 is what happened: YOU_JOINED, YOU_CHANGED, YOU_LEFT, SUSPENDED...
local function IsTradeEvent(channelName, zoneID, baseName)
    return zoneID == TRADE_ZONE_CHANNEL
        or (Plain(baseName) and IsTradeName(baseName))
        or (Plain(channelName) and IsTradeName((channelName:gsub("^%d+%.%s*", ""))))
end

local function Learn(channelName, number)
    learned = { number, Plain(channelName) and (channelName:gsub("^%d+%.%s*", "")) or "Trade" }
end

local function ChannelArgs(zoneID, number)
    if api.IsSecret(zoneID) or api.IsSecret(number) then return nil end
    number = tonumber(number)
    if not number or number <= 0 then return nil end
    return number
end

ns.On("CHAT_MSG_CHANNEL", function(_, _, _, _, channelName, _, _, zoneID, number, baseName)
    number = ChannelArgs(zoneID, number)
    if number and IsTradeEvent(channelName, zoneID, baseName) then Learn(channelName, number) end
end)

ns.On("CHAT_MSG_CHANNEL_NOTICE", function(_, what, _, _, channelName, _, _, zoneID, number, baseName)
    number = ChannelArgs(zoneID, number)
    if not number or api.IsSecret(what) then return end
    if what == "YOU_JOINED" or what == "YOU_CHANGED" then
        if IsTradeEvent(channelName, zoneID, baseName) then Learn(channelName, number) end
    elseif (what == "YOU_LEFT" or what == "SUSPENDED") and learned and learned[1] == number then
        learned = nil   -- left it, or suspended (outside a city)
    end
end)

ns.On("ZONE_CHANGED_NEW_AREA", function() learned = nil end)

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
-- Key bindings (Keybinds.lua). Thin, existence-checked wrappers; none of
-- these have a C_ version on this client. Each returns safely if missing.
---------------------------------------------------------------------------
function api.HasBindings()
    return GetBindingAction and SetBinding and SaveBindings and true or false
end

-- What a key (e.g. "SHIFT-1") is bound to: "JUMP", "SPELL Fireball",
-- "MACRO name", "CLICK Button:LeftButton"... or nil when unbound.
function api.BindingAction(key)
    if not GetBindingAction then return nil end
    local ok, action = pcall(GetBindingAction, key)
    if ok and type(action) == "string" and action ~= "" then return action end
    return nil
end

-- Every key bound to a command, as a list.
function api.BindingKeys(command)
    if not GetBindingKey then return {} end
    local ok, a, b, c, d = pcall(GetBindingKey, command)
    if not ok then return {} end
    local keys = {}
    for _, k in ipairs({ a, b, c, d }) do
        if type(k) == "string" and k ~= "" then keys[#keys + 1] = k end
    end
    return keys
end

-- The names of all commands the Key Bindings screen lists (game + addons).
function api.BindingCommands()
    local list = {}
    if not (GetNumBindings and GetBinding) then return list end
    local okN, n = pcall(GetNumBindings)
    for i = 1, (okN and tonumber(n) or 0) do
        local ok, command = pcall(GetBinding, i)
        if ok and type(command) == "string" and command ~= "" and not command:find("^HEADER_") then
            list[#list + 1] = command
        end
    end
    return list
end

-- Binds key to action, or unbinds it when action is nil. Returns true if
-- the client accepted it.
function api.SetBinding(key, action)
    if not SetBinding then return false end
    local ok, result
    if action then
        ok, result = pcall(SetBinding, key, action)
    else
        ok, result = pcall(SetBinding, key)
    end
    return ok and result ~= false
end

-- 1 = account-wide set, 2 = this character's own set.
function api.BindingSet()
    local set = GetCurrentBindingSet and GetCurrentBindingSet()
    if set == 1 or set == 2 then return set end
    return 1
end

function api.SaveBindings(set)
    if SaveBindings then SaveBindings(set) end
end

-- Throws away unsaved binding changes by reloading the saved set.
function api.LoadBindings(set)
    if LoadBindings then pcall(LoadBindings, set) end
end

function api.InCombat()
    return InCombatLockdown and InCombatLockdown() and true or false
end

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
    local okC, chans = pcall(api.JoinedChannels)
    if okC then
        local parts = {}
        for _, ch in ipairs(chans) do parts[#parts + 1] = ch[1] .. ". " .. ch[2] end
        line("channels", (#parts > 0 and table.concat(parts, ", ") or "none found")
            .. "  (GetChannelList=" .. Has("GetChannelList") .. ")")
    else
        line("channels", "error: " .. tostring(chans))
    end
    if ns.AdDebugInfo then
        local okA, info = pcall(ns.AdDebugInfo)
        line("trade ad", okA and info or ("error: " .. tostring(info)))
    end
    if ns.MatsDebugInfo then
        local okM, info = pcall(ns.MatsDebugInfo)
        line("enchant mats", okM and info or ("error: " .. tostring(info)))
    end
    line("unknown events", #ns.unknownEvents > 0 and table.concat(ns.unknownEvents, ", ") or "none")
    if #ns.errors > 0 then
        for i, err in ipairs(ns.errors) do line("error " .. i, err) end
    else
        line("errors", "none this session")
    end
end)
