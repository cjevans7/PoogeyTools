-- PoogeyTools: Raid Builder's whisper inbox (also ships in Poogey Raid)
-- A PRIVATE record of the whispers you swap while building a raid, so the
-- Whispers view can show and answer them even with no saved crew. Nothing
-- here is ever sent to anyone: what the crew reads is CrewTalk.lua's job,
-- with its own rules. This file only listens and remembers.
--
-- Kept for a player's whispers when:
--   * they whisper you while a raid plan is on, or after you whispered them
--     from a Raid Builder button (Find people, Whispers, Roster),
--   * and every later line to or from someone already in the inbox.
-- Left out: your own characters, a Trade customer who asked for an
-- enchant, whispers that name one (ns.CrewSkip), saved crew mates, loot
-- reserve whispers and [TEST] players. Being clocked in doesn't hide a
-- whisper here: you can recruit and enchant at once.
--
-- Saved in the crew store (new optional field, no migration):
--   inbox = { [playerKey] = { n = "Name", c = your character's key (only
--     that character sees the row), new = unread count or nil,
--     lines = { { d = "i"/"o", t = text, at = time() } } } }
-- Lines are dropped after 2 hours; at most 40 per player and 40 players.

local _, ns = ...

local KEEP = 2 * 60 * 60
local PER_PLAYER = 40
local PLAYERS = 40
local TEXT_MAX = 255
local OPEN_TIME = 10 * 60       -- a conversation you opened counts this long

local opened = {}               -- player key -> time() you opened it from Raid Builder

local function IsSecret(v) return ns.API and ns.API.IsSecret and ns.API.IsSecret(v) or false end

local function Short(name)
    if type(name) ~= "string" then return nil end
    return name:match("^[^%-%s]+") or name
end
local function Key(name)
    local s = Short(name)
    s = s and strtrim(s)
    if not s or s == "" then return nil end
    return s:lower()
end
local function Pretty(name)
    local s = strtrim(Short(name) or "")
    return (s:sub(1, 1):upper() .. s:sub(2))
end
local function ValidName(name)
    return type(name) == "string" and name ~= "" and #name <= 24 and not name:find("[%s,;|\t]")
end

-- Links become plain "[Name]"; colour codes, pipes and line breaks go.
local function Plain(text)
    local s = tostring(text or "")
    s = s:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("[|\t\r\n]", "")
    return strtrim(s):sub(1, TEXT_MAX)
end

local function Store()
    local st = ns.CrewStore and ns.CrewStore()
    if type(st) ~= "table" then return nil end
    if type(st.inbox) ~= "table" then st.inbox = {} end
    return st.inbox
end

-- Rows belong to the character that had the conversation: a reply from
-- another of your characters would come from the wrong name.
local function MeKey() return Key(UnitName("player")) end

local function Row(box, k)
    local row = k and box[k]
    if type(row) ~= "table" or type(row.lines) ~= "table" or row.c ~= MeKey() then return nil end
    return row
end

-- Drop old and broken lines, empty players, and the oldest players over the cap.
local function Prune(box)
    local cutoff = time() - KEEP
    local rows = {}
    for k, row in pairs(box) do
        if type(k) ~= "string" or type(row) ~= "table" or type(row.lines) ~= "table" then
            box[k] = nil
        else
            local keep = {}
            for _, l in ipairs(row.lines) do
                if type(l) == "table" and type(l.at) == "number" and l.at >= cutoff and type(l.t) == "string"
                    and (l.d == "i" or l.d == "o") then
                    keep[#keep + 1] = l
                end
            end
            while #keep > PER_PLAYER do table.remove(keep, 1) end
            if #keep == 0 then
                box[k] = nil
            else
                row.lines = keep
                rows[#rows + 1] = { k = k, at = keep[#keep].at }
            end
        end
    end
    if #rows > PLAYERS then
        table.sort(rows, function(a, b) return a.at < b.at end)
        for i = 1, #rows - PLAYERS do box[rows[i].k] = nil end
    end
end

local function Changed()
    if ns.CrewChanged then pcall(ns.CrewChanged) end
end

local function PlanOn()
    return ns.RaidPlan ~= nil and ns.RaidPlan() ~= nil
end

-- Class and role of the people you talk to, for the Whispers view. The
-- class comes from the game when they whisper you (never a guess unless the
-- game doesn't say), the role from a word in their whisper, a class that
-- can only be DPS, or your own click. Kept on the inbox row (cl, r; rs =
-- you set the role yourself) and, for players with no row, this session.
-- Players with no whispers (someone you added by hand, maybe offline) keep
-- theirs in the crew store's `known` list, saved for two weeks and never
-- sent: player key -> { cl = "HUNTER", r = "dps", rs = true, at = time }.
local KNOWN_KEEP, KNOWN_MAX = 14 * 24 * 60 * 60, 300
local sessionKnown = {}
local function Known()
    local st = ns.CrewStore and ns.CrewStore()
    if type(st) ~= "table" then return sessionKnown end
    if type(st.known) ~= "table" then st.known = {} end
    return st.known
end
local function KnownOf(k)
    local info = k and Known()[k]
    return type(info) == "table" and info or nil
end
local function PruneKnown()
    local list, now, n = Known(), time(), 0
    for k, info in pairs(list) do
        if type(k) ~= "string" or type(info) ~= "table" or type(info.at) ~= "number" or now - info.at > KNOWN_KEEP then
            list[k] = nil
        else
            n = n + 1
        end
    end
    while n > KNOWN_MAX do
        local oldest
        for k, info in pairs(list) do
            if not oldest or info.at < list[oldest].at then oldest = k end
        end
        list[oldest] = nil
        n = n - 1
    end
end
local CLASS_WORDS = {
    { "hunter", "HUNTER" }, { "mage", "MAGE" }, { "rogue", "ROGUE" }, { "warlock", "WARLOCK" }, { "lock", "WARLOCK" },
    { "priest", "PRIEST" }, { "druid", "DRUID" }, { "shaman", "SHAMAN" }, { "shammy", "SHAMAN" },
    { "paladin", "PALADIN" }, { "pally", "PALADIN" }, { "warrior", "WARRIOR" },
}
local DPS_ONLY = { HUNTER = true, MAGE = true, ROGUE = true, WARLOCK = true }
local ROLE_WORDS = {
    { "tank", "tank" }, { "prot", "tank" }, { "heal", "heal" }, { "resto", "heal" }, { "holy", "heal" }, { "dps", "dps" },
}
local ROLE_OK = { tank = true, heal = true, dps = true }

local function ClassFromGuid(guid)
    if IsSecret(guid) or type(guid) ~= "string" or guid == "" or not GetPlayerInfoByGUID then return nil end
    local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
    return ok and type(class) == "string" and class ~= "" and not IsSecret(class) and class or nil
end

-- Fill in what an incoming whisper tells us; never over what's there.
local function Learn(info, text, guid)
    local low = text:lower()
    local class = ClassFromGuid(guid)
    if class then
        info.cl, info.cs = class, true   -- cs: you (or /who) set it, not a guess from a word
    elseif not info.cl then
        for _, w in ipairs(CLASS_WORDS) do
            if low:find("%f[%a]" .. w[1] .. "s?%f[%A]") then info.cl = w[2] break end
        end
    end
    local learned = false
    if not info.r then
        for _, w in ipairs(ROLE_WORDS) do
            if low:find("%f[%a]" .. w[1]) then info.r, info.rg, learned = w[2], true, true break end   -- rg: a guess from a word
        end
        if not info.r and DPS_ONLY[info.cl or ""] then info.r = "dps" end
    end
    -- A second role they name ("heal or dps") is their off-spec (o).
    -- Only from the whisper that gave the role, and never for a DPS-only class.
    if learned and info.o == nil and not DPS_ONLY[info.cl or ""] then
        for _, w in ipairs(ROLE_WORDS) do
            if w[2] ~= info.r and low:find("%f[%a]" .. w[1]) then info.o = w[2] break end
        end
    end
end

local function Note(dir, name, text, guid)
    if type(text) ~= "string" or type(name) ~= "string" or IsSecret(text) or IsSecret(name) then return end
    if not ValidName(Short(name)) then return end
    local k = Key(name)
    if not k or k == Key(UnitName("player")) then return end
    if ns.API.NoteName then ns.API.NoteName(name) end   -- whispers and invites need the last name too
    if ns.IsTestPlayer and ns.IsTestPlayer(name) then return end
    if ns.RaidLoot and ns.RaidLoot.IsReserveText and ns.RaidLoot.IsReserveText(text) then return end
    local box = Store()
    if not box then return end
    local row = Row(box, k)
    local open = opened[k] ~= nil and time() - opened[k] < OPEN_TIME
    if not row and not open then
        if ns.CrewIsSaved and ns.CrewIsSaved(name) then return end
        if ns.CrewSkip and ns.CrewSkip(name, text, true) then return end
        -- "manual" is any whisper you typed in normal chat: not Raid Builder's.
        local kind = ns.CrewMyKind and ns.CrewMyKind(name)
        local contacted = (ns.GroupContact and ns.GroupContact(name)) or (kind ~= nil and kind ~= "manual")
        if dir == "o" then
            if not contacted then return end
        elseif not (contacted or PlanOn()) then
            return
        end
    end
    local t = Plain(text)
    if t == "" then return end
    if not row then
        row = { n = Pretty(name), c = MeKey(), lines = {} }   -- replaces another character's old row
        local was = KnownOf(k)
        if was then row.cl, row.cs, row.r, row.rs, row.rg, row.o = was.cl, was.cs, was.r, was.rs, was.rg, was.o end
        box[k] = row
    end
    if dir == "i" then Learn(row, t, guid) end
    -- First and last name as the game gives them ("Kick Puncherr"), for show only.
    local last = name:match("^[^%-%s]+[%-%s]+([^%-%s|]+)")
    if last and #last <= 24 then row.f = Pretty(name) .. " " .. last:sub(1, 1):upper() .. last:sub(2) end
    row.lines[#row.lines + 1] = { d = dir, t = t, at = time() }
    if dir == "i" then row.new = (tonumber(row.new) or 0) + 1 end
    Prune(box)
    Changed()
end

ns.On("CHAT_MSG_WHISPER", function(_, text, sender, _, _, _, _, _, _, _, _, _, guid) Note("i", sender, text, guid) end)
ns.On("CHAT_MSG_WHISPER_INFORM", function(_, text, target) Note("o", target, text) end)

---------------------------------------------------------------------------
-- For the Whispers view
---------------------------------------------------------------------------
-- You opened (or whispered) this player from Raid Builder: keep what the
-- two of you say next, whatever else is going on.
function ns.RaidInboxOpen(name)
    local k = Key(name)
    if not k or (ns.IsTestPlayer and ns.IsTestPlayer(name)) then return end
    opened[k] = time()
end

-- What's known about this player: class token and role, or nil each.
-- The role's second value is false for a guess from a word in a whisper
-- (shown on screen, never counted as a filled raid slot).
local function Info(name)
    local k = Key(name)
    if not k then return nil end
    local box = Store()
    return (box and Row(box, k)) or KnownOf(k)
end
local CLASS_OK = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true, SHAMAN = true,
    MAGE = true, WARLOCK = true, DRUID = true, DEATHKNIGHT = true }
function ns.RaidInboxClass(name)
    local info = Info(name)
    if info and CLASS_OK[info.cl or ""] then return info.cl, info.cs == true end
end
function ns.RaidInboxRole(name)
    local info = Info(name)
    if info and ROLE_OK[info.r or ""] then return info.r, info.rs == true or not info.rg end
end
-- Your own pick, from a click in the Whispers view. class / role: nil
-- leaves that one as it is. Private: nothing is sent to anyone.
-- Their off-spec role, or nil. Only on your screen.
function ns.RaidInboxOff(name)
    local info = Info(name)
    local o = info and info.o
    if ROLE_OK[o or ""] and o ~= info.r then return o end
end
-- off: a role, or false for no off-spec.
function ns.RaidInboxSet(name, class, role, off)
    local k = Key(name)
    if not k or (ns.IsTestPlayer and ns.IsTestPlayer(name)) then return end
    local box = Store()
    local info = box and Row(box, k)
    if not info then
        info = KnownOf(k) or {}
        info.at = time()
        Known()[k] = info
    end
    if CLASS_OK[class or ""] then
        info.cl, info.cs = class, true   -- cs: you (or /who) set it, not a guess from a word
        if DPS_ONLY[class] and not info.rs then info.r = "dps" end
    end
    if ROLE_OK[role or ""] then info.r, info.rs, info.rg = role, true, nil end
    if off == false then info.o = false elseif ROLE_OK[off or ""] then info.o = off end   -- false: you said none, don't guess again
    -- A whisper row only lasts two hours: keep your picks in the known list too.
    if box and Row(box, k) == info then
        local keep = KnownOf(k) or {}
        keep.cl, keep.cs, keep.r, keep.rs, keep.rg, keep.o, keep.at = info.cl, info.cs, info.r, info.rs, info.rg, info.o, time()
        Known()[k] = keep
    end
    Changed()
end

-- "Kick Puncherr" for "Kick" when the last name is known, else nil. For show only:
-- whispers and everything else go by the first name. From a whisper (the
-- row's f) or from anywhere else a full name was seen (the known list's f).
local function GoodFull(f, name)
    return type(f) == "string" and #f <= 50 and not f:find("[|\t\r\n]") and Key(f) == Key(name) and f or nil
end
function ns.RaidInboxFull(name)
    local k = Key(name)
    if not k then return nil end
    local box = Store()
    local row = box and Row(box, k)
    local info = KnownOf(k)
    return GoodFull(row and row.f, name) or GoodFull(info and info.f, name)
end

-- Remember a full name seen anywhere ("Kick-Puncherr" or "Kick Puncherr"):
-- the raid, /who, a saved conversation, or typed by you. True when it's new.
-- typed: you typed it just now to whisper them, so it also replaces the
-- last name an older whisper gave (the name shown is who gets the whisper).
function ns.RaidNoteFull(name, typed)
    if type(name) ~= "string" or IsSecret(name) or #name > 60 or name:find("[|\t\r\n]") then return false end
    local k = Key(name)
    local last = name:match("^[^%-%s]+[%-%s]+([^%-%s]+)$")
    if not k or not last or #last > 24 or (ns.IsTestPlayer and ns.IsTestPlayer(name)) then return false end
    local f = Pretty(name) .. " " .. last:sub(1, 1):upper() .. last:sub(2)
    if typed then
        local box = Store()
        local row = box and Row(box, k)
        if row then row.f = f end
    end
    local info = KnownOf(k)
    if info and info.f == f then return false end
    info = info or {}
    info.f, info.at = f, time()
    Known()[k] = info
    return true
end

-- Your own note on a player (right-click menu of the raid screens): kept with the
-- known list for two weeks, on this PC only, never sent to anyone.
function ns.RaidPlayerNote(name)
    local info = KnownOf(Key(name))
    local n = info and info.note
    if type(n) == "string" and n ~= "" and #n <= 120 then return n end
end
function ns.RaidSetPlayerNote(name, text)
    local k = Key(name)
    if not k or (ns.IsTestPlayer and ns.IsTestPlayer(name)) then return false end
    text = strtrim(tostring(text or ""):gsub("[|\t\r\n]", " ")):sub(1, 120)
    local info = KnownOf(k) or {}
    info.note, info.at = (text ~= "") and text or nil, time()
    Known()[k] = info
    Changed()
    return true
end

-- Fill in full names from what this PC already has: everyone in your group
-- and every saved conversation of your characters. Returns how many were new.
function ns.RaidFillNames()
    local n = 0
    if ns.API and ns.API.GroupMembers then
        for _, m in ipairs(ns.API.GroupMembers()) do
            if ns.RaidNoteFull(m.name) then n = n + 1 end
        end
    end
    local chars = type(ns.db) == "table" and ns.db.chars
    if type(chars) == "table" then
        for _, c in pairs(chars) do
            if type(c) == "table" and type(c.chats) == "table" then
                for who in pairs(c.chats) do
                    if ns.RaidNoteFull(who) then n = n + 1 end
                end
            end
        end
    end
    if n > 0 then Changed() end
    return n
end

-- Players in the inbox, newest first: { name, at, new (unread whispers from them) }.
function ns.RaidInboxList()
    local out = {}
    local box = Store()
    if not box then return out end
    Prune(box)
    local me = MeKey()
    for k, row in pairs(box) do
        local last = row.lines[#row.lines]
        if row.c == me and last then
            out[#out + 1] = { name = type(row.n) == "string" and row.n or Pretty(k), at = last.at, new = tonumber(row.new) or 0 }
        end
    end
    table.sort(out, function(a, b) return a.at > b.at end)
    return out
end

-- Your own whispers with one player, oldest first, in ns.CrewTalk's shape:
-- { mine = true, by = "You", dir = "o"/"i", text, at }.
function ns.RaidInboxLines(name)
    local out = {}
    local box = Store()
    local row = box and Row(box, Key(name))
    if not row then return out end
    local cutoff = time() - KEEP
    for _, l in ipairs(row.lines) do
        if type(l) == "table" and type(l.at) == "number" and l.at >= cutoff and type(l.t) == "string" then
            out[#out + 1] = { mine = true, by = "You", dir = l.d == "o" and "o" or "i", text = l.t, at = l.at }
        end
    end
    return out   -- saved in the order they happened
end

-- How many players have whispers you haven't opened yet.
function ns.RaidInboxUnread()
    local box = Store()
    local n = 0
    if not box then return n end
    local me = MeKey()
    local cutoff = time() - KEEP
    for _, row in pairs(box) do
        if type(row) == "table" and row.c == me and (tonumber(row.new) or 0) > 0 and type(row.lines) == "table" then
            local last = row.lines[#row.lines]
            -- Archived conversations (Alt-click) are out of sight, so they don't count.
            -- A new whisper from them brings them back, and the count with them.
            if type(last) == "table" and type(last.at) == "number" and last.at >= cutoff
                and not (ns.RaidArchived and type(row.n) == "string" and ns.RaidArchived(row.n)) then
                n = n + 1
            end
        end
    end
    return n
end

-- Old whispers don't stay in the saved file when nobody opens the view.
ns.On("PLAYER_LOGIN", function()
    PruneKnown()
    pcall(ns.RaidFillNames)
    local box = Store()
    if not box then return end
    Prune(box)
    -- Whispers kept before class and role were read: read them now.
    for _, row in pairs(box) do
        if type(row) == "table" and type(row.lines) == "table" and not (row.cl and row.r) then
            for _, l in ipairs(row.lines) do
                if type(l) == "table" and l.d == "i" and type(l.t) == "string" then Learn(row, l.t) end
            end
        end
    end
end)

-- You're looking at this conversation now. Called while drawing, so it
-- doesn't ask for a redraw. Returns true when something was unread.
function ns.RaidInboxSeen(name)
    local box = Store()
    local row = box and Row(box, Key(name))
    if not row or not row.new then return false end
    row.new = nil
    return true
end

---------------------------------------------------------------------------
-- Class lookup: one /who for one player, to learn their class when they
-- are online. ONLY from a click or a typed command (the game refuses a
-- who search from anywhere else), one player at a time. Offline players
-- get theirs from your own pick (ns.RaidInboxSet).
---------------------------------------------------------------------------
local whoName, whoToken = nil, 0

local function WhoDone(found)
    local name = whoName
    if not name then return end
    whoName = nil
    if ns.API.WhoEnd then ns.API.WhoEnd() end
    if not found then
        ns.Print("/who found no " .. name .. ": they may be offline. Right-click them on Raid groups and pick Set class.")
    end
end

-- Returns true when the search went out, or false and why.
function ns.RaidLookupClass(name)
    local k = Key(name)
    if not k or (ns.IsTestPlayer and ns.IsTestPlayer(name)) then return false, "nobody to look up." end
    if not (ns.API.WhoAsk and ns.API.WhoResults) then return false, "this client has no /who for addons." end
    if whoName then return false, "still looking up " .. whoName .. "." end
    local ok, why = ns.API.WhoAsk(Pretty(name))
    if not ok then return false, why or "the game refused the /who search." end
    whoName, whoToken = Pretty(name), whoToken + 1
    local token = whoToken
    if C_Timer and C_Timer.After then
        C_Timer.After(8, ns.Safe(function()
            if whoName and whoToken == token then WhoDone(false) end
        end))
    end
    return true
end

ns.On("WHO_LIST_UPDATE", function()
    if not whoName then return end
    local want = Key(whoName)
    for _, r in ipairs(ns.API.WhoResults()) do
        if Key(r.name) == want and CLASS_OK[r.class or ""] then
            ns.RaidNoteFull(r.name)
            ns.RaidInboxSet(whoName, r.class)
            ns.Print(whoName .. " is a " .. (r.className or r.class) .. " (from /who).")
            WhoDone(true)
            return
        end
    end
    WhoDone(false)
end)
