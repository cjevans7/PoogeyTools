-- PoogeyTools: Core
-- Event dispatch, saved-variable setup, character records and slash commands.

local ADDON_NAME, ns = ...

ns.DB_VERSION = 3
ns.TITLE = "Poogey Tools"
ns.PREFIX = "|cff33ff99" .. ns.TITLE .. "|r: "

function ns.Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage(ns.PREFIX .. tostring(msg))
end

-- WoW hides Lua errors unless "Display Lua Errors" is on, so PoogeyTools also
-- prints each distinct error to chat (once per session) and keeps the last
-- few for /poogey debug. Errors still reach BugSack / the default handler.
ns.errors = {}
local seenErrors = {}
function ns.ReportError(err)
    err = tostring(err)
    if not seenErrors[err] then
        seenErrors[err] = true
        table.insert(ns.errors, err)
        if #ns.errors > 5 then table.remove(ns.errors, 1) end
        ns.Print("|cffff4040error:|r " .. err)
    end
    geterrorhandler()(err)
end

-- Wraps a function (e.g. a C_Timer callback) so its errors are reported too.
function ns.Safe(fn)
    return function(...)
        local ok, err = pcall(fn, ...)
        if not ok then ns.ReportError(err) end
    end
end

-- GetRealmName() can come back empty on some clients; try the alternatives.
function ns.RealmName()
    local r = GetRealmName and GetRealmName()
    if r and r ~= "" then return r end
    r = GetNormalizedRealmName and GetNormalizedRealmName()
    if r and r ~= "" then return r end
    if UnitFullName then
        local _, realm = UnitFullName("player")
        if realm and realm ~= "" then return realm end
    end
    return ""
end

---------------------------------------------------------------------------
-- Event dispatch: modules call ns.On("EVENT", fn) to subscribe.
---------------------------------------------------------------------------
local frame = CreateFrame("Frame")
local handlers = {}

ns.unknownEvents = {}   -- events this client doesn't have (shown by /poogey debug)

function ns.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        -- Newer clients raise an error for event names they don't know;
        -- skip those instead of letting one stop the whole file loading.
        if not pcall(frame.RegisterEvent, frame, event) then
            table.insert(ns.unknownEvents, event)
        end
    end
    table.insert(handlers[event], fn)
end

frame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    -- One module's error shouldn't stop the others.
    for i = 1, #list do
        local ok, err = pcall(list[i], event, ...)
        if not ok then ns.ReportError(err) end
    end
end)

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------
-- Each migration upgrades saved data from version (n - 1) to version n.
-- To change the data layout: bump ns.DB_VERSION and add migrations[new].
local migrations = {}

-- v2: repair records written by early builds: fill in name/realm from the
-- key, make sure the sub-tables exist, and drop malformed cooldown entries.
migrations[2] = function(db)
    for key, c in pairs(db.chars) do
        if type(c) ~= "table" then
            db.chars[key] = nil
        else
            if not c.realm or not c.name then
                -- Realm names can contain "-", so split on the last one.
                local realm, name = key:match("^(.*)%-([^%-]+)$")
                c.realm = c.realm or realm
                c.name = c.name or name
            end
            c.reps = type(c.reps) == "table" and c.reps or {}
            c.cooldowns = type(c.cooldowns) == "table" and c.cooldowns or {}
            for cdKey, cd in pairs(c.cooldowns) do
                if type(cd) ~= "table" or type(cd.readyAt) ~= "number" or not cd.name then
                    c.cooldowns[cdKey] = nil
                end
            end
        end
    end
end

-- A random ID for this WoW account's copy of PoogeyTools, used by Sync.lua to
-- tell which account each character belongs to.
local function NewAccountId()
    local parts = { string.format("%08x", time()) }
    for i = 2, 4 do parts[i] = string.format("%04x", math.random(0, 0xffff)) end
    return table.concat(parts)
end

-- v3: account IDs for cross-account sync. Every character saved before sync
-- existed was played on this account, so tag them all as ours.
migrations[3] = function(db)
    db.accountId = db.accountId or NewAccountId()
    for _, c in pairs(db.chars) do
        c.account = c.account or db.accountId
    end
end

local function InitDB()
    if type(PoogeyToolsDB) ~= "table" then
        PoogeyToolsDB = { version = ns.DB_VERSION }
    end
    local db = PoogeyToolsDB
    db.chars = db.chars or {}
    db.settings = db.settings or {}
    db.version = db.version or 1
    -- Characters deleted by the user: key -> time(). Stops sync re-adding them.
    db.deleted = db.deleted or {}

    if db.version > ns.DB_VERSION then
        -- Saved by a newer PoogeyTools; leave it alone rather than mangle it.
        ns.Print("|cffff4040your saved data is from a newer Poogey Tools version. Please update the addon.|r")
    else
        for v = db.version + 1, ns.DB_VERSION do
            if migrations[v] then migrations[v](db) end
            db.version = v
        end
    end
    db.accountId = db.accountId or NewAccountId()
    ns.db = db
end

-- Key format: "Realm-Name". Realm and name are also stored separately,
-- so nothing ever needs to split the key.
function ns.CharKey()
    return ns.RealmName() .. "-" .. UnitName("player")
end

function ns.CurrentChar()
    local key = ns.CharKey()
    local c = ns.db.chars[key]
    if not c then
        c = { reps = {}, cooldowns = {} }
        ns.db.chars[key] = c
    end
    -- The logged-in character always belongs to this account (this also
    -- covers a character transferred here from another account).
    c.account = ns.db.accountId
    ns.db.deleted[key] = nil
    return c, key
end

-- Removes a character and remembers the deletion, so a linked account
-- can't sync it back unless that character is played again.
function ns.DeleteChar(key)
    ns.db.chars[key] = nil
    ns.db.deleted[key] = time()
    if ns.db.settings.hiddenChars then ns.db.settings.hiddenChars[key] = nil end
end

-- Whether a character should appear in reports, the window and alerts.
-- Characters can be hidden individually, or limited to the current realm.
function ns.IsVisible(key, c)
    local s = ns.db.settings
    if s.hiddenChars and s.hiddenChars[key] then return false end
    if s.currentRealmOnly and c.realm and c.realm ~= ns.RealmName() then return false end
    return true
end

-- A renamed character keeps its GUID, so if another saved record has this
-- character's GUID under a different key, move that data to the new name.
local function AdoptRenamedRecord()
    local guid = UnitGUID("player")
    if not guid then return end
    local currentKey = ns.CharKey()
    for key, c in pairs(ns.db.chars) do
        if key ~= currentKey and c.guid == guid then
            if not ns.db.chars[currentKey] then
                ns.db.chars[currentKey] = c
                ns.Print("moved saved data from " .. key .. " to " .. currentKey .. " (rename detected).")
            end
            ns.db.chars[key] = nil
            local hidden = ns.db.settings.hiddenChars
            if hidden and hidden[key] then
                hidden[key] = nil
                hidden[currentKey] = true
            end
        end
    end
end

local function UpdateIdentity()
    AdoptRenamedRecord()
    local c = ns.CurrentChar()
    c.guid = UnitGUID("player")
    local _, classFile = UnitClass("player")
    c.name = UnitName("player")
    c.realm = ns.RealmName()
    c.class = classFile
    c.level = UnitLevel("player")
    c.faction = UnitFactionGroup("player")
    c.lastSeen = time()
end

ns.On("ADDON_LOADED", function(_, name)
    if name == ADDON_NAME then
        InitDB()
    end
end)

ns.On("PLAYER_LOGIN", function()
    UpdateIdentity()
end)

ns.On("PLAYER_LEVEL_UP", function(_, newLevel)
    ns.CurrentChar().level = newLevel
end)

ns.On("PLAYER_LOGOUT", function()
    ns.CurrentChar().lastSeen = time()
end)

---------------------------------------------------------------------------
-- Shared formatting helpers
---------------------------------------------------------------------------
function ns.ClassColored(text, classFile)
    local color = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if color then
        return string.format("|cff%02x%02x%02x%s|r",
            color.r * 255, color.g * 255, color.b * 255, text)
    end
    return text
end

function ns.TimeAgo(t)
    if not t then return "never" end
    local d = time() - t
    if d < 60 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. "m ago" end
    if d < 86400 then return math.floor(d / 3600) .. "h ago" end
    return math.floor(d / 86400) .. "d ago"
end

---------------------------------------------------------------------------
-- Slash commands: modules register subcommands with ns.AddCommand.
---------------------------------------------------------------------------
local commands = {}
local defaultCommand

function ns.AddCommand(name, help, fn, isDefault)
    commands[name] = { help = help, fn = fn }
    if isDefault then defaultCommand = name end
end

ns.AddCommand("help", "show this list", function()
    ns.Print("commands:")
    local names = {}
    for n in pairs(commands) do table.insert(names, n) end
    table.sort(names)
    for _, n in ipairs(names) do
        DEFAULT_CHAT_FRAME:AddMessage("  /poogey " .. n .. " - " .. commands[n].help)
    end
end)

ns.AddCommand("delete", "<Realm-Name> remove a character's saved data", function(arg)
    if arg == "" then
        ns.Print("usage: /poogey delete Realm-Name")
        return
    end
    for key in pairs(ns.db.chars) do
        if key:lower() == arg:lower() then
            if key == ns.CharKey() then
                ns.Print("can't delete the character you're logged in on.")
                return
            end
            ns.DeleteChar(key)
            ns.Print("deleted " .. key .. ".")
            return
        end
    end
    ns.Print("no saved character named '" .. arg .. "'. Use /poogey to see the keys.")
end)

ns.AddCommand("version", "show the addon version", function()
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local v = getMeta and getMeta(ADDON_NAME, "Version") or "?"
    ns.Print("version " .. v .. " (data format " .. ns.db.version .. ")")
end)

SLASH_POOGEYTOOLS1 = "/poogey"
SLASH_POOGEYTOOLS2 = "/pt"
SLASH_POOGEYTOOLS3 = "/alts"   -- old AltLedger command, kept as a shortcut
SlashCmdList["POOGEYTOOLS"] = function(msg)
    msg = strtrim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    if cmd == "" then cmd = defaultCommand or "help" end
    local entry = commands[cmd]
    if entry then
        local ok, err = pcall(entry.fn, rest or "")
        if not ok then ns.ReportError(err) end
    else
        ns.Print("unknown command '" .. cmd .. "'. Try /poogey help.")
    end
end
