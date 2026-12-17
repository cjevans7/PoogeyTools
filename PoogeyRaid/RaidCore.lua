-- Poogey Raid: core
-- The raid-only addon for friends who don't run Poogey Tools. It hosts the
-- same Crew.lua as Poogey Tools (copied in by the release) and gives it
-- the few helpers it needs: events, chat output, secret-value checks and
-- group/guild lookups. If Poogey Tools is loaded too, Poogey Raid stays
-- off and Poogey Tools does the crew work.

local ADDON_NAME, ns = ...

ns.TITLE = "Poogey Raid"

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99Poogey Raid|r: " .. tostring(msg))
end

local seenErrors = {}
function ns.ReportError(err)
    if ns.API and ns.API.IsSecret(err) then err = "(error text hidden by the game)" end
    err = tostring(err)
    if not seenErrors[err] then
        seenErrors[err] = true
        ns.Print("|cffff4040error:|r " .. err)
    end
end

function ns.Safe(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then ns.ReportError(err) end
    end
end

-- Events: ns.On("EVENT", fn). Unknown event names are skipped; one
-- handler's error doesn't stop the others.
local frame = CreateFrame("Frame")
local handlers = {}
function ns.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        pcall(frame.RegisterEvent, frame, event)
    end
    table.insert(handlers[event], fn)
end
frame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], event, ...)
        if not ok then ns.ReportError(err) end
    end
end)

---------------------------------------------------------------------------
-- The helpers Crew.lua uses. Copied word for word from Poogey Tools'
-- Compat.lua (IsSecret, InGroupWith, InGuild, GuildOnlineNames): keep the
-- two the same.
---------------------------------------------------------------------------
local api = {}
ns.API = api
local issecret = _G.issecretvalue

local function ComparisonFails(v)
    return not pcall(function() return v < 0 end)
end

function api.IsSecret(v)
    if issecret then return issecret(v) and true or false end
    if type(v) == "number" then return ComparisonFails(v) end
    return false
end

-- True if this player (name, or Name-Realm) is in your party or raid.
function api.InGroupWith(name)
    for _, fn in ipairs({ UnitInParty or false, UnitInRaid or false }) do
        if fn then
            local ok, v = pcall(fn, name)
            if ok and v and not api.IsSecret(v) then return true end
        end
    end
    return false
end

local function GroupCall(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or api.IsSecret(v) then return nil end
    return v
end

function api.InGuild()
    return GroupCall(IsInGuild) and true or false
end

local guildAsked, guildCache, guildCacheAt = 0, nil, 0
function api.GuildOnlineNames()
    if not api.InGuild() then return nil end
    local now = time()
    if now - guildAsked >= 60 then
        guildAsked = now
        local ask = (C_GuildInfo and C_GuildInfo.GuildRoster) or _G.GuildRoster
        if ask then pcall(ask) end
    end
    if guildCache and now - guildCacheAt < 5 then return guildCache end
    if not GetNumGuildMembers or not GetGuildRosterInfo then return nil end
    local ok, n = pcall(GetNumGuildMembers)
    if not ok or api.IsSecret(n) or type(n) ~= "number" or n < 1 then return nil end
    local out = {}
    for i = 1, math.min(n, 1000) do
        local ok2, name, _, _, _, _, _, _, _, online = pcall(GetGuildRosterInfo, i)
        if ok2 and type(name) == "string" and not api.IsSecret(name) and not api.IsSecret(online) and online then
            local short = name:match("^[^%-]+") or name
            out[short:lower()] = short
        end
    end
    guildCache, guildCacheAt = out, now
    return out
end

-- Chat sending and joined channels for RaidPlan.lua's ad, copied word for
-- word from Compat.lua.
function api.SendChat(msg, chatType, language, target)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    return send(msg, chatType, language, target)
end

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

---------------------------------------------------------------------------
-- Saved data and the host hooks Crew.lua looks for
---------------------------------------------------------------------------
local loaded = false
ns.On("ADDON_LOADED", function(_, name)
    if name ~= ADDON_NAME then return end
    if type(PoogeyRaidDB) ~= "table" then PoogeyRaidDB = {} end
    if type(PoogeyRaidDB.crew) ~= "table" then PoogeyRaidDB.crew = {} end
    loaded = true
end)

function ns.CrewStore()
    if not loaded then return nil end
    return PoogeyRaidDB.crew
end

function ns.DB()
    return loaded and PoogeyRaidDB or nil
end

local version = "?"
do
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if getMeta then
        local ok, v = pcall(getMeta, ADDON_NAME, "Version")
        if ok and type(v) == "string" then version = v end
    end
end
function ns.CrewHostVersion() return version end

local toldNewer = false
function ns.CrewNewerSeen(ver, from)
    if toldNewer then return end
    toldNewer = true
    ns.Print(from .. " has a newer Poogey Raid (" .. tostring(ver) .. ", you have " .. version
        .. "). Get it from github.com/cjevans7/PoogeyTools/releases (the PoogeyRaid zip).")
end

local function PoogeyToolsLoaded()
    local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if not isLoaded then return false end
    local ok, v = pcall(isLoaded, "PoogeyTools")
    return ok and v and not api.IsSecret(v) and true or false
end

ns.RAID_CMD = "/praid raid"
ns.CREW_CMD = "/praid"
ns.standDown = false
ns.On("PLAYER_LOGIN", function()
    if PoogeyToolsLoaded() then
        ns.standDown = true
        ns.Print("Poogey Tools is installed too, so it runs your raid crew (/poogey crew). Poogey Raid stays off; you can disable it.")
        return
    end
    if not ns.CrewStart then
        -- Copied from a git checkout instead of the release zip.
        ns.Print("Crew.lua is missing from the PoogeyRaid folder: install it from the PoogeyRaid release zip.")
        return
    end
    ns.CrewStart()
end)

SLASH_POOGEYRAID1 = "/praid"
SlashCmdList.POOGEYRAID = ns.Safe(function(msg)
    msg = strtrim(msg or "")
    if ns.standDown then
        ns.Print("Poogey Tools runs your raid crew on this account: use /poogey crew.")
        return
    end
    if msg == "" or msg:lower() == "show" then
        if ns.ToggleWindow then ns.ToggleWindow() end
        return
    end
    local verb, rest = msg:match("^(%S+)%s*(.-)$")
    if verb and verb:lower() == "raid" then
        if ns.RaidCommand then
            ns.RaidCommand(rest)
        else
            ns.Print("RaidPlan.lua is missing from the PoogeyRaid folder: install it from the PoogeyRaid release zip.")
        end
        return
    end
    if ns.CrewCommand then ns.CrewCommand(msg, "/praid") end
end)
