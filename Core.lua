-- PoogeyTools: Core
-- Event dispatch, saved-variable setup, character records and slash commands.

local ADDON_NAME, ns = ...

ns.DB_VERSION = 4
-- Build stamp: UTC time (YYYYMMDDHHMM) of the newest code change. Bump it in
-- every commit pushed to `live` that changes a .lua/.toc file: installs
-- compare it with your linked account's to tell you an update is waiting
-- (Update.lua). Keep it a plain number, not a string. Kept here, not in the
-- .toc, because the game only re-reads the .toc on a full restart, not on
-- /reload.
ns.BUILD = 202612300700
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
-- stack (optional): where the error happened, from ns.Call below.
function ns.ReportError(err, stack)
    -- Newer clients can hand back "secret" values that error when used.
    if ns.API and ns.API.IsSecret and ns.API.IsSecret(err) then err = "(error text hidden by the game)" end
    err = tostring(err)
    if ns.RecordError then pcall(ns.RecordError, err, stack) end   -- for /poogey errors (Errors.lua)
    if not seenErrors[err] then
        seenErrors[err] = true
        table.insert(ns.errors, err)
        if #ns.errors > 5 then table.remove(ns.errors, 1) end
        ns.Print("|cffff4040error:|r " .. err .. "  |cff999999(/poogey errors to copy it)|r")
    end
    -- Errors.lua skips its own chat hint and capture for errors passed on here.
    ns.inReportError = true
    pcall(geterrorhandler(), err)
    ns.inReportError = false
end

-- ns.Call(fn, ...) is pcall that also returns the stack where the error
-- happened (for /poogey errors). It uses xpcall when this client's xpcall
-- passes arguments on; otherwise it's a plain pcall with no stack.
local lastStack
local function CatchStack(err)
    lastStack = nil
    if type(debugstack) == "function" then
        -- Called directly (a builtin; it doesn't error): 1 is this function, 2 where it errored.
        local s = debugstack(2)
        if type(s) == "string" and not (issecretvalue and issecretvalue(s)) then lastStack = s end
    end
    return err
end
local xpcallArgs
do
    local ok, _, sameArg = pcall(xpcall, function(a) return a == 1 end, CatchStack, 1)
    xpcallArgs = ok and sameArg == true
end
function ns.Call(fn, ...)
    if xpcallArgs then
        lastStack = nil
        local ok, err = xpcall(fn, CatchStack, ...)
        if ok then return true end
        return false, err, lastStack
    end
    local ok, err = pcall(fn, ...)
    if ok then return true end
    return false, err
end

-- Wraps a function (e.g. a C_Timer callback) so its errors are reported too.
function ns.Safe(fn)
    return function(...)
        local ok, err, stack = ns.Call(fn, ...)
        if not ok then ns.ReportError(err, stack) end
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

-- WoW Forever characters have a first and last name, and the client hands
-- back the last name where other clients give the realm. So the "realm" we
-- save (c.realm, and the "Realm-Name" key) is really the surname there.
-- Keys and saved fields stay as they are; only what we show changes.
-- Surname mode: the realm APIs give nothing, or saved characters have two or
-- more different "realms" (this client has one realm). Only a yes is
-- remembered: a no can turn into a yes when a new alt is saved.
local realmIsSurname = false
function ns.RealmIsSurname()
    if realmIsSurname then return true end
    local r = GetRealmName and GetRealmName()
    local nr = GetNormalizedRealmName and GetNormalizedRealmName()
    if (not r or r == "") and (not nr or nr == "") then
        realmIsSurname = true
        return true
    end
    if ns.db and type(ns.db.chars) == "table" then
        local first
        for _, c in pairs(ns.db.chars) do
            if type(c) == "table" and type(c.realm) == "string" and c.realm ~= "" then
                if first and c.realm ~= first then
                    realmIsSurname = true
                    return true
                end
                first = first or c.realm
            end
        end
    end
    return false
end

-- A character's name as the player knows it: "The Poogster" in surname mode,
-- just the name elsewhere. Falls back to the key when the name is missing.
function ns.CharFullName(c, key)
    local name = type(c) == "table" and type(c.name) == "string" and c.name or key or "?"
    if type(c) == "table" and type(c.realm) == "string" and c.realm ~= "" and ns.RealmIsSurname() then
        return name .. " " .. c.realm
    end
    return name
end

-- Another player's name for show: "Bob Stone" when the last name is known,
-- else what we have. Where the second part is a real realm: `plain`, or the
-- name as it is. Never a key: whispers, links and saved data keep theirs.
function ns.PlayerFullName(name, plain)
    if type(name) ~= "string" or ns.API.IsSecret(name) then return name end
    if not ns.RealmIsSurname() then return plain or name end
    return (ns.API.WhisperName(name):gsub("%-", " ", 1))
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
        local ok, err, stack = ns.Call(list[i], event, ...)
        if not ok then ns.ReportError(err, stack) end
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

-- v4: the Sales tab's first log (db.workLog: hour cells without a character
-- or service, plus a session list) moves to db.salesLog, where every day is
-- one page: c[charKey][hour] = { secs, enchGold, enchTrades, portalGold,
-- portalTrades, otherGold, otherTrades } and x[sessionId] = session.
-- Time and gold go to the session's character when a day had only one,
-- otherwise to "?". Trade gold so far had no service: it becomes "other".
-- (Field names below are the ones Sales.lua v1 saved: sessions {id, char,
-- start, secs, tips, trades, earned, spent, open}, days[day][hour] {s, g, t}.)
migrations[4] = function(db)
    local old = db.workLog
    if type(old) ~= "table" then return end
    if type(db.salesLog) == "table" then return end
    local own = {}
    local function Page(day)
        local p = own[day]
        if not p then
            p = { rev = time(), c = {}, x = {} }
            own[day] = p
        end
        return p
    end
    local dayChar = {}   -- day -> charKey when one character, false when several
    if type(old.sessions) == "table" then
        for _, s in pairs(old.sessions) do
            local start = type(s) == "table" and tonumber(s.start)
            if start and type(s.id) == "string" and type(s.char) == "string" then
                local day = date("%Y-%m-%d", start)
                local p = Page(day)
                p.x[s.id] = { c = s.char, st = start, sc = tonumber(s.secs) or 0, g = tonumber(s.tips) or 0,
                    t = tonumber(s.trades) or 0, n = (tonumber(s.earned) or 0) - (tonumber(s.spent) or 0),
                    o = s.open and true or nil }
                if dayChar[day] == nil then dayChar[day] = s.char
                elseif dayChar[day] ~= s.char then dayChar[day] = false end
            end
        end
    end
    if type(old.days) == "table" then
        for day, hours in pairs(old.days) do
            if type(day) == "string" and day:match("^%d+%-%d+%-%d+$") and type(hours) == "table" then
                local key = dayChar[day] or "?"
                local p = Page(day)
                local cells = p.c[key] or {}
                p.c[key] = cells
                for h, cell in pairs(hours) do
                    h = tonumber(h)
                    if h and h >= 0 and h <= 23 and type(cell) == "table" then
                        cells[h] = { tonumber(cell.s) or 0, 0, 0, 0, 0, tonumber(cell.g) or 0, tonumber(cell.t) or 0 }
                    end
                end
            end
        end
    end
    db.salesLog = { own = own, remote = {} }
    -- db.workLog is left as it was (nothing reads it any more), so nothing is lost.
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

-- True if `id` is an account whose shared Demand and Sales copies count:
-- linked in game (Sync.lua, db.links) or met through PC sync (PCSync.lua,
-- db.pcLinks). An old copy from an unlinked account isn't shown.
function ns.IsLinkedAccount(id)
    local db = ns.db
    if not db or type(id) ~= "string" then return false end
    return (type(db.links) == "table" and db.links[id] ~= nil)
        or (type(db.pcLinks) == "table" and db.pcLinks[id] ~= nil)
end

-- Removes a character and remembers the deletion, so a linked account
-- can't sync it back unless that character is played again.
function ns.DeleteChar(key)
    ns.db.chars[key] = nil
    ns.db.deleted[key] = time()
    if ns.db.settings.hiddenChars then ns.db.settings.hiddenChars[key] = nil end
    if ns.InvForget then ns.InvForget(key) end   -- its bank and bags (Bank.lua)
end

-- Whether a character should appear in reports, the window and alerts.
-- Characters can be hidden individually, or limited to the current realm.
function ns.IsVisible(key, c)
    local s = ns.db.settings
    if s.hiddenChars and s.hiddenChars[key] then return false end
    -- (Ignored where the "realm" is a surname: it would hide every other character.)
    if s.currentRealmOnly and c.realm and c.realm ~= ns.RealmName() and not ns.RealmIsSurname() then
        return false
    end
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
            -- Its saved bank and bags (Bank.lua) move too.
            local inv = ns.db.inv
            if type(inv) == "table" and inv[key] ~= nil then
                if inv[currentKey] == nil then inv[currentKey] = inv[key] end
                inv[key] = nil
            end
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

-- The everyday commands, in the order /poogey help and the Guide show
-- them. Every other command still works when typed; most also have a button
-- (Settings > Accounts & tools, or their own tab), and /poogey help all
-- lists them. Keep this list short: a new command stays out of it unless
-- it's one a player types most days.
local EVERYDAY = {}
for i, name in ipairs({ "show", "in", "out", "trade", "de", "raid", "raidmode", "settings", "help" }) do
    EVERYDAY[name] = i
end
-- Second names for a command. They work when typed and are never listed.
local ALIASES = {
    config = "settings", options = "settings",
    ty = "thanks", brb = "break", kb = "keybinds", disenchant = "de",
}

function ns.AddCommand(name, help, fn, isDefault)
    commands[name] = { help = help, fn = fn }
    if isDefault then defaultCommand = name end
end

-- Every registered command: { { name =, help =, typed = "/poogey de",
-- hidden = }, ... }, the everyday ones first, the rest (hidden) A to Z
-- (read-only copy, for the Guide tab's command list).
function ns.CommandList()
    local list = {}
    for n, c in pairs(commands) do
        if not ALIASES[n] then
            list[#list + 1] = { name = n, help = c.help, hidden = not EVERYDAY[n],
                typed = n == defaultCommand and "/poogey" or ("/poogey " .. n) }
        end
    end
    table.sort(list, function(a, b)
        local ea, eb = EVERYDAY[a.name] or 99, EVERYDAY[b.name] or 99
        if ea ~= eb then return ea < eb end
        return a.name < b.name
    end)
    return list
end

ns.AddCommand("help", "[all] the everyday commands (all: every command)", function(arg)
    local all = strtrim((arg or ""):lower()) == "all"
    ns.Print(all and "every command:" or "everyday commands:")
    for _, c in ipairs(ns.CommandList()) do
        if all or not c.hidden then
            DEFAULT_CHAT_FRAME:AddMessage("  " .. c.typed .. " - " .. c.help)
        end
    end
    if not all then
        DEFAULT_CHAT_FRAME:AddMessage("  Nearly everything else has a button: see the Guide and Settings tabs. /poogey help all lists every command.")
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

-- The .toc's "## Version:" as the game loaded it (only re-read on a full
-- client restart).
function ns.AddonVersion()
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    if not getMeta then return "?" end
    local ok, v = pcall(getMeta, ADDON_NAME, "Version")
    return ok and type(v) == "string" and v or "?"
end

ns.AddCommand("version", "show the addon version", function()
    ns.Print("version " .. ns.AddonVersion() .. ", build " .. ns.BUILD .. " (data format " .. ns.db.version .. ")")
end)

SLASH_POOGEYTOOLS1 = "/poogey"
SLASH_POOGEYTOOLS2 = "/pt"
SLASH_POOGEYTOOLS3 = "/alts"   -- old AltLedger command, kept as a shortcut
SlashCmdList["POOGEYTOOLS"] = function(msg)
    msg = strtrim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower():gsub("^/+", "")   -- "/pt /trade" works like "/pt trade"
    if cmd == "" then cmd = defaultCommand or "help" end
    local entry = commands[ALIASES[cmd] or cmd]
    if entry then
        local ok, err, stack = ns.Call(entry.fn, rest or "")
        if not ok then ns.ReportError(err, stack) end
    else
        ns.Print("unknown command '" .. cmd .. "'. Try /poogey help.")
    end
end
