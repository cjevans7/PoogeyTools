-- Poogey Raid: core
-- The raid-only addon for friends who don't run Poogey Tools. It loads the
-- SAME files as Poogey Tools' raid module (Compat, Skin, QuickChat, Crew,
-- RaidPlan, CrewTalk, RaidLoot*, Group, GroupRaid, RaidTest; the release
-- copies them in) and gives them what Poogey Tools' Core.lua would:
-- events, chat output, commands, saved data (ns.db = PoogeyRaidDB).
-- If Poogey Tools is loaded too, Poogey Raid stays off completely (no
-- events, no window) and Poogey Tools does the crew work.

local ADDON_NAME, ns = ...

ns.TITLE = "Poogey Raid"
ns.POOGEY_RAID = true
ns.standDown = false
ns.RAID_CMD = "/praid raid"
ns.CREW_CMD = "/praid"
ns.LOOT_CMD = "/praid loot"
ns.CREW_SETTINGS_HINT = "Crew settings (the button in the Poogey Raid window)"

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
        if ns.standDown and event ~= "ADDON_LOADED" then return end
        local ok, err = pcall(list[i], event, ...)
        if not ok then ns.ReportError(err) end
    end
end)

-- Commands: /praid <verb> ... runs ns.AddCommand(verb) handlers (the
-- same files as Poogey Tools register "raid", "loot"...); anything else
-- goes to the crew command.
local commands = {}
function ns.AddCommand(name, help, fn)
    if type(name) == "string" and type(fn) == "function" then commands[name:lower()] = { help = help, fn = fn } end
end

function ns.ClassColored(text, classFile)
    local color = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if color then
        return string.format("|cff%02x%02x%02x%s|r", color.r * 255, color.g * 255, color.b * 255, text)
    end
    return text
end

---------------------------------------------------------------------------
-- Saved data and the host hooks Crew.lua looks for
---------------------------------------------------------------------------
local loaded = false
local function PoogeyToolsLoaded()
    local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    if not isLoaded then return false end
    local ok, v = pcall(isLoaded, "PoogeyTools")
    return ok and v and not (ns.API and ns.API.IsSecret and ns.API.IsSecret(v)) and true or false
end
local function StandDown()
    if ns.standDown then return end
    ns.standDown = true
    if ns.HideWindow then pcall(ns.HideWindow) end
end
ns.On("ADDON_LOADED", function(_, name)
    if name == "PoogeyTools" then StandDown() return end
    if name ~= ADDON_NAME then return end
    if type(PoogeyRaidDB) ~= "table" then PoogeyRaidDB = {} end
    if type(PoogeyRaidDB.crew) ~= "table" then PoogeyRaidDB.crew = {} end
    if type(PoogeyRaidDB.settings) ~= "table" then PoogeyRaidDB.settings = {} end
    ns.db = PoogeyRaidDB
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
function ns.AddonVersion() return version end

local toldNewer = false
function ns.CrewNewerSeen(ver, from)
    if toldNewer then return end
    toldNewer = true
    ns.Print(from .. " has a newer Poogey Raid (" .. tostring(ver) .. ", you have " .. version
        .. "). Get it from github.com/cjevans7/PoogeyTools/releases (the PoogeyRaid zip).")
end

ns.On("PLAYER_LOGIN", function()
    if ns.standDown or PoogeyToolsLoaded() then
        StandDown()
        ns.Print("Poogey Tools is installed too, so it runs your raid crew (/poogey crew). Poogey Raid stays off; you can disable it.")
        return
    end
    if not ns.CrewStart or not ns.CreateGroupPanel then
        -- Copied from a git checkout instead of the release zip.
        ns.Print("some files are missing from the PoogeyRaid folder: install it from the PoogeyRaid release zip.")
        if not ns.CrewStart then return end
    end
    -- Your own characters, so the crew never sees whispers between them.
    local me = UnitName("player")
    if type(me) == "string" and not (ns.API and ns.API.IsSecret(me)) then
        if type(PoogeyRaidDB.chars) ~= "table" then PoogeyRaidDB.chars = {} end
        local short = me:match("^[^%-%s]+") or me
        PoogeyRaidDB.chars[short:lower()] = { name = short }
        ns.db.chars = PoogeyRaidDB.chars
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
    if verb and verb:lower() == "raid" and ns.RaidCommand then
        -- Same as Poogey Tools: bare "raid" opens the window, "raid status" prints the plan.
        if (rest or "") == "" then
            if ns.ToggleWindow and ns.ShowTab then ns.ShowTab() end
        else
            ns.RaidCommand(rest)
        end
        return
    end
    local c = verb and commands[verb:lower()]
    if c then
        c.fn(rest or "")
        return
    end
    if verb and (verb:lower() == "raid" or verb:lower() == "loot") then
        ns.Print("a file is missing from the PoogeyRaid folder: install it from the PoogeyRaid release zip.")
        return
    end
    if ns.CrewCommand then ns.CrewCommand(msg, "/praid") end
end)
