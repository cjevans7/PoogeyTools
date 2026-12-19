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

local function Note(dir, name, text)
    if type(text) ~= "string" or type(name) ~= "string" or IsSecret(text) or IsSecret(name) then return end
    if not ValidName(Short(name)) then return end
    local k = Key(name)
    if not k or k == Key(UnitName("player")) then return end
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
        box[k] = row
    end
    row.lines[#row.lines + 1] = { d = dir, t = t, at = time() }
    if dir == "i" then row.new = (tonumber(row.new) or 0) + 1 end
    Prune(box)
    Changed()
end

ns.On("CHAT_MSG_WHISPER", function(_, text, sender) Note("i", sender, text) end)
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
            if type(last) == "table" and type(last.at) == "number" and last.at >= cutoff then n = n + 1 end
        end
    end
    return n
end

-- Old whispers don't stay in the saved file when nobody opens the view.
ns.On("PLAYER_LOGIN", function()
    local box = Store()
    if box then Prune(box) end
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
