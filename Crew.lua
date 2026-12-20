-- PoogeyTools: Raid crew (shared by Poogey Tools and the raid-only addon)
-- A crew is a short list of friends who also run Poogey Tools or Poogey
-- Raid. Their addons tell each other who each of them has whispered while
-- building a group, and how those players answered, so nobody spams the
-- same person twice.
--
-- THIS FILE SHIPS IN TWO ADDONS. Poogey Tools loads it from its .toc; the
-- raid-only addon (PoogeyRaid/ folder, built by the release) gets a copy
-- of this same file. So it may only use this small host interface:
--   ns.On, ns.Safe, ns.Print, ns.API.IsSecret, ns.API.InGroupWith,
--   ns.API.GuildOnlineNames (optional), and ns.CrewStore() (the saved table;
--   Poogey Tools' default is defined below).
-- Optional host hooks, all guarded:
--   ns.CrewSkip(name, text)  true: don't share this whisper (Trade customers...)
--   ns.CrewChanged()         crew data changed: redraw
--   ns.CrewHostVersion()     version string sent in hellos
--   ns.CrewNewerSeen(ver, from)  a crew mate runs a newer version
-- Nothing runs until the host calls ns.CrewStart() at login (the raid-only
-- addon doesn't when Poogey Tools is loaded too, so only one answers).
--
-- This file shares who / when / how they answered. CrewTalk.lua (also in
-- both addons) adds the text of recruiting conversations, through the
-- whisper and forget hooks below.
--
-- Wire format (hidden addon whispers, prefix "PoogeyCrew", one message
-- each, always under 255 bytes; every field untrusted and optional):
--   H1 <tab> proto <tab> version <tab> reply(0/1)   hello (also once to your
--     party/raid channel when you join a group or log in: anyone there
--     running the addon counts as crew while you're grouped)
--   C1 <tab> name,status,kind,ageSecs;name,...      MY contacts (sender's own)
--   X1                                              forget all my contacts
-- Ages, not timestamps, so the two PCs' clocks don't matter.
--
-- Saved (ns.CrewStore()): { members = { [key] = "Name" }, share = nil (on) / false,
--   autoGroup = nil (on) / false,
--   log = { [targetKey] = { [byKey] = { n = "Name", by = "Kel", at, s = status, k = kind } } } }
-- byKey "@me" = your own entries.

local _, ns = ...

local PREFIX = "PoogeyCrew"
local PROTO = 1
local KEEP = 2 * 60 * 60          -- seconds a contact is remembered
local RECENT = 15 * 60            -- "a crew mate just asked them" window
local HEARD = 10 * 60             -- a member we heard from this recently is online
local PING_EVERY = 5 * 60
local FLUSH_DELAY = 5
local SEND_INTERVAL = 0.35
local MAX_QUEUE = 60
local MAX_TOTAL = 300
local MAX_PER_SENDER = 60
local IN_PER_MIN = 100            -- entries accepted per sender per minute (a snapshot is up to 40)
local SNAPSHOT_MAX = 40
local MSG_MAX = 240
local ME = "@me"

local STATUS_RANK = { whispered = 1, replied = 2, no = 3, yes = 3, invited = 4, joined = 5 }
local KINDS = { offer = true, join = true, ask = true, manual = true }
local STATUS_TEXT = { whispered = "whispered", replied = "answered", yes = "said yes",
    no = "said no", invited = "invited", joined = "joined" }

local SendAddon = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
local RegisterPrefix = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
if RegisterPrefix then pcall(RegisterPrefix, PREFIX) end

local started = false
local heard = {}        -- member key -> { name = sender, at = time() }
local snapSent = {}     -- member key -> true once our snapshot went out this session
local lastReply = {}    -- member key -> time() we answered their hello
local strangers = {}    -- non-member key -> true once we told you about them
local pinged = {}       -- member key -> time() of our last whisper (for the offline filter)
local inbound = {}      -- member key -> { minute, count }
local extra = {}        -- 2-letter message kind -> handler (CrewRegister)
local peerHooks = {}    -- CrewOnPeer callbacks
local snapAt = {}       -- key -> time() the peer hooks last ran for them
local whisperHooks = {} -- CrewOnWhisper callbacks
local forgetHooks = {}  -- CrewOnForget callbacks
local inboundExtra = {} -- like inbound, for other modules' messages (own budget)
local justNoted = {}    -- target key -> GetTime() a Group button logged a whisper
local headsUp = {}      -- target key -> time() we last printed a heads-up
local pending = {}      -- target key -> true: my entries to send on the next flush
local flushing = false
local queue, pumping = {}, false

local function IsSecret(v) return ns.API and ns.API.IsSecret and ns.API.IsSecret(v) or false end

-- "Name-Surname", "Name Surname" or "Name-Realm" -> "Name". Never compares
-- the part after "-" or the space: on WoW Forever it's the surname, not a
-- realm, and the client hands names over in either form.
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

-- Test mode (RaidTest.lua): made-up players. Never whispered, invited or
-- sent to the crew. ns.testPlayers[lowercase name] = true.
ns.testPlayers = ns.testPlayers or {}
function ns.IsTestPlayer(name)
    local k = Key(name)
    return k ~= nil and ns.testPlayers[k] == true
end

if not ns.CrewStore then
    -- Poogey Tools: kept with the rest of its saved data.
    function ns.CrewStore()
        if not ns.db then return nil end
        if type(ns.db.crew) ~= "table" then ns.db.crew = {} end
        return ns.db.crew
    end
end

local function Store()
    local st = ns.CrewStore and ns.CrewStore()
    if type(st) ~= "table" then return nil end
    if type(st.members) ~= "table" then st.members = {} end
    if type(st.log) ~= "table" then st.log = {} end
    return st
end

local function Members()
    local st = Store()
    return st and st.members or {}
end

-- Players in your party or raid whose addon spoke to us (they count as
-- crew while you're grouped, when the group switch is on).
local groupPeers = {}   -- key -> name

-- Group members who run the addon count as crew (nil = on).
function ns.CrewAutoGroup()
    local st = Store()
    return not (st and st.autoGroup == false)
end

function ns.CrewSetAutoGroup(on)
    local st = Store()
    if not st then return end
    if on then st.autoGroup = nil else st.autoGroup = false end
    if not on then wipe(groupPeers) elseif ns.CrewGroupHello then ns.CrewGroupHello(true) end
end

-- Anyone to share with: a saved crew mate, or a group member running the addon.
local function HaveCrew()
    return next(Members()) ~= nil or (ns.CrewAutoGroup() and next(groupPeers) ~= nil)
end

-- Saved crew, or (switch on) anyone in your party or raid right now.
local function IsMember(name)
    local k = Key(name)
    if k == nil then return false end
    if Members()[k] ~= nil then return true end
    return ns.CrewAutoGroup() and ns.API.InGroupWith(Short(name))
end

function ns.CrewSharing()
    local st = Store()
    return not (st and st.share == false)
end

function ns.CrewSetSharing(on)
    local st = Store()
    if not st then return end
    if on then st.share = nil else st.share = false end
end

local function Changed()
    if ns.CrewChanged then pcall(ns.CrewChanged) end
end

---------------------------------------------------------------------------
-- The log
---------------------------------------------------------------------------
-- Drops what's older than KEEP, then trims each sender to MAX_PER_SENDER
-- and everything to MAX_TOTAL, oldest first.
local function Prune()
    local st = Store()
    if not st then return end
    local cutoff = time() - KEEP
    local all, bySender = {}, {}
    for tk, row in pairs(st.log) do
        if type(row) ~= "table" then
            st.log[tk] = nil
        else
            for bk, e in pairs(row) do
                if type(e) ~= "table" or type(e.at) ~= "number" or e.at < cutoff then
                    row[bk] = nil
                else
                    all[#all + 1] = { tk, bk, e.at }
                    bySender[bk] = (bySender[bk] or 0) + 1
                end
            end
            if next(row) == nil then st.log[tk] = nil end
        end
    end
    local over = #all > MAX_TOTAL
    for _, n in pairs(bySender) do if n > MAX_PER_SENDER then over = true end end
    if not over then return end
    table.sort(all, function(a, b) return a[3] > b[3] end)   -- newest first
    local kept, perSender = 0, {}
    for _, x in ipairs(all) do
        local tk, bk = x[1], x[2]
        perSender[bk] = (perSender[bk] or 0) + 1
        if kept >= MAX_TOTAL or perSender[bk] > MAX_PER_SENDER then
            local row = st.log[tk]
            if row then
                row[bk] = nil
                if next(row) == nil then st.log[tk] = nil end
            end
        else
            kept = kept + 1
        end
    end
end

local function Entry(targetKey, byKey)
    local st = Store()
    local row = st and st.log[targetKey]
    local e = row and row[byKey]
    if type(e) ~= "table" or type(e.at) ~= "number" or e.at < time() - KEEP then return nil end
    return e
end

local function Put(targetKey, byKey, e)
    local st = Store()
    if not st then return end
    local row = st.log[targetKey]
    if type(row) ~= "table" then
        row = {}
        st.log[targetKey] = row
    end
    row[byKey] = e
end

-- Your own contact with `name` changed. Never lowers the status
-- (a reply after an invite stays "invited"); yes and no replace each other.
local function NoteMine(name, kind, status)
    local tk = Key(name)
    if not tk or not STATUS_RANK[status] then return end
    local e = Entry(tk, ME)
    local now = time()
    if e then
        if (STATUS_RANK[status] or 0) >= (STATUS_RANK[e.s] or 0) then e.s = status end
        if kind ~= "manual" or not KINDS[e.k] then e.k = kind end
        if status == "whispered" or (status == "invited" and e.s == "invited") then e.at = now end
    else
        Put(tk, ME, { n = Pretty(name), by = "you", at = now, s = status, k = kind })
    end
    pending[tk] = true
    -- Raid Sync (WebSync.lua) keeps your own results longer than this log does.
    if ns.WebNoteContact then
        local mine = Entry(tk, ME)
        pcall(ns.WebNoteContact, name, mine and mine.s or status, mine and mine.k or kind)
    end
    Prune()
    Changed()
end

-- The newest entry for `name` by a crew mate (not you) within `window`
-- seconds (default KEEP), or nil.
local function MateEntry(name, window)
    local tk = Key(name)
    local st = Store()
    local row = tk and st and st.log[tk]
    if type(row) ~= "table" then return nil end
    local best
    local since = time() - (window or KEEP)
    for bk, e in pairs(row) do
        if bk ~= ME and type(e) == "table" and type(e.at) == "number" and e.at >= since
            and (not best or e.at > best.at) then
            best = e
        end
    end
    return best
end

local function Ago(t)
    local d = math.max(0, time() - (t or 0))
    if d < 60 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. "m ago" end
    return math.floor(d / 3600) .. "h ago"
end

local function Describe(e)
    return (e.by or "?") .. " whispered " .. (e.n or "them") .. " " .. Ago(e.at)
        .. ((e.s and e.s ~= "whispered") and (" (" .. (STATUS_TEXT[e.s] or e.s) .. ")") or "")
end

-- "Kel whispered Bob 4m ago (said no)" for a crew entry.
ns.CrewDescribe = Describe

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
-- Result codes that mean "try again shortly" (newer clients return an enum;
-- older ones return false on any failure). Same as Sync.lua.
local RETRY = { [3] = true, [8] = true }   -- AddonMessageThrottle, ChannelThrottle

-- The server only finds a player by "First-Last" (a first name alone gets
-- "No player named ..."), so every full name we see is kept: saved for crew
-- mates (st.full[key]), and for this session through ns.API.NoteName.
local function Dash(name)
    if type(name) ~= "string" or IsSecret(name) or #name > 60 then return nil end
    local full = strtrim(name):gsub("%s+", "-", 1)
    if full:match("^[^%-]+%-.") then return full end
    return nil
end

local function NoteFull(name)
    local full = Dash(name)
    if not full then return end
    if ns.API.NoteName then pcall(ns.API.NoteName, full) end
    local st = Store()
    local k = Key(full)
    if st and k and st.members[k] then
        if type(st.full) ~= "table" then st.full = {} end
        st.full[k] = full
    end
end

-- Party and raid members' full names ("realm" is the surname here).
local groupNotedAt = 0
local function NoteGroup()
    local now = GetTime and GetTime() or time()
    if now - groupNotedAt < 5 then return end
    groupNotedAt = now
    if not UnitName then return end
    local raid = ns.API.InRaid and ns.API.InRaid()
    for i = 1, raid and 40 or 4 do
        local ok, n, realm = pcall(UnitName, (raid and "raid" or "party") .. i)
        if ok and type(n) == "string" and type(realm) == "string" and realm ~= ""
            and not IsSecret(n) and not IsSecret(realm) then
            NoteFull(n .. "-" .. realm)
        end
    end
end

-- The name the server will find: saved full name, then this session's.
local function Target(to)
    local full = Dash(to)
    if full then return full end
    NoteGroup()
    if ns.API.WhisperName then
        local ok, w = pcall(ns.API.WhisperName, to)
        if ok and Dash(w) then return w end   -- seen this session (guild, group, chat)
    end
    local st = Store()
    local k = Key(to)
    local saved = st and k and type(st.full) == "table" and st.full[k]
    if type(saved) == "string" then return saved end
    return to
end

local function Pump()
    local item = queue[1]
    if not item then
        pumping = false
        return
    end
    local ok, result = true, nil
    if SendAddon then
        local okT, to = pcall(Target, item.to)
        if not okT or type(to) ~= "string" then to = item.to end
        ok, result = pcall(SendAddon, PREFIX, item.text, "WHISPER", to)
    end
    pinged[Key(item.to) or ""] = time()
    if not ok or result == nil or result == true or result == 0 then
        table.remove(queue, 1)   -- sent (or the call itself failed: don't retry that)
        C_Timer.After(SEND_INTERVAL, ns.Safe(Pump))
    else
        item.tries = (item.tries or 0) + 1
        if item.tries >= 5 or (type(result) == "number" and not RETRY[result]) then
            table.remove(queue, 1)
        end
        C_Timer.After(1.5, ns.Safe(Pump))
    end
end

local function Queue(to, text)
    if not started or type(to) ~= "string" or #queue >= MAX_QUEUE then return false end
    queue[#queue + 1] = { to = to, text = text }
    if not pumping then
        pumping = true
        Pump()
    end
    return true
end

-- Members who are online right now, as far as we can tell: in your group,
-- online in your guild, or heard from in the last few minutes.
-- Returns { [key] = name to whisper }.
local function OnlineMembers()
    local out = {}
    local guild = ns.API.GuildOnlineNames and ns.API.GuildOnlineNames() or nil
    local now = time()
    for k, display in pairs(Members()) do
        local h = heard[k]
        if h and now - h.at < HEARD then
            out[k] = h.name
        elseif ns.API.InGroupWith(display) then
            out[k] = display
        elseif type(guild) == "table" and guild[k] then
            out[k] = guild[k]
        end
    end
    if ns.CrewAutoGroup() then
        for k, name in pairs(groupPeers) do
            if not out[k] and ns.API.InGroupWith(Short(name)) then out[k] = name end
        end
    end
    return out, guild
end

local function Hello(to, reply)
    local ver = ns.CrewHostVersion and ns.CrewHostVersion() or "?"
    ver = tostring(ver):gsub("[\t;,]", ""):sub(1, 20)
    Queue(to, "H1\t" .. PROTO .. "\t" .. ver .. "\t" .. (reply and "1" or "0"))
end

local function Field(s) return (tostring(s or ""):gsub("[,;\t|]", "")) end

-- Packs my entries (target keys in `keys`) into as few messages as fit.
local function Pack(keys)
    local msgs, cur = {}, "C1\t"
    local now = time()
    for _, tk in ipairs(keys) do
        local e = Entry(tk, ME)
        if e then
            local item = Field(e.n) .. "," .. Field(e.s) .. "," .. Field(e.k) .. "," .. math.max(0, now - e.at)
            if #cur + #item + 1 > MSG_MAX and cur ~= "C1\t" then
                msgs[#msgs + 1] = cur
                cur = "C1\t"
            end
            cur = cur .. (cur == "C1\t" and "" or ";") .. item
        end
    end
    if cur ~= "C1\t" then msgs[#msgs + 1] = cur end
    return msgs
end

-- false if the queue was full and some didn't go.
local function SendTo(to, msgs)
    if #queue + #msgs > MAX_QUEUE then return false end
    for _, m in ipairs(msgs) do Queue(to, m) end
    return true
end

local function Snapshot(to)
    local st = Store()
    if not st then return end
    local mine = {}
    for tk, row in pairs(st.log) do
        local e = type(row) == "table" and row[ME]
        if type(e) == "table" and type(e.at) == "number" and e.at >= time() - KEEP then
            mine[#mine + 1] = { tk, e.at }
        end
    end
    table.sort(mine, function(a, b) return a[2] > b[2] end)
    local keys = {}
    for i = 1, math.min(#mine, SNAPSHOT_MAX) do keys[i] = mine[i][1] end
    return SendTo(to, Pack(keys))
end

local function Flush()
    flushing = false
    if not started then return end
    local keys = {}
    for tk in pairs(pending) do keys[#keys + 1] = tk end
    wipe(pending)
    if #keys == 0 then return end
    local msgs = Pack(keys)
    if #msgs == 0 then return end
    for _, to in pairs((OnlineMembers())) do SendTo(to, msgs) end
end

local function ScheduleFlush()
    if flushing or not started then return end
    flushing = true
    C_Timer.After(FLUSH_DELAY, ns.Safe(Flush))
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------
local function Allow(k, n, bucket)
    bucket = bucket or inbound
    local minute = math.floor(time() / 60)
    local b = bucket[k]
    if not b or b.minute ~= minute then
        b = { minute = minute, count = 0 }
        bucket[k] = b
    end
    if b.count + n > IN_PER_MIN then return false end
    b.count = b.count + n
    return true
end

local function OnContacts(fromKey, fromName, body)
    local now = time()
    local myKey = Key(UnitName("player"))
    local any = false
    for item in body:gmatch("[^;]+") do
        local name, status, kind, age = item:match("^([^,]+),([^,]*),([^,]*),(%d+)$")
        age = tonumber(age)
        if name and STATUS_RANK[status] and age and age <= KEEP and #name <= 24 and not name:find("[%s|]")
            and Allow(fromKey, 1) then
            local tk = Key(name)
            if tk and tk ~= myKey and tk ~= fromKey then
                Put(tk, fromKey, { n = Pretty(name), by = Pretty(fromName), at = now - age,
                    s = status, k = KINDS[kind] and kind or "manual" })
                any = true
            end
        end
    end
    if any then
        Prune()
        Changed()
    end
end

local function ForgetFrom(fromKey)
    local st = Store()
    if not st then return end
    for tk, row in pairs(st.log) do
        if type(row) == "table" then
            row[fromKey] = nil
            if next(row) == nil then st.log[tk] = nil end
        end
    end
    for _, fn in ipairs(forgetHooks) do pcall(fn, fromKey) end
    Changed()
end

-- Is version a newer than b? ("2.13.0" vs "2.12.1")
local function Newer(a, b)
    local pa, pb = {}, {}
    for n in tostring(a):gmatch("%d+") do pa[#pa + 1] = tonumber(n) end
    for n in tostring(b):gmatch("%d+") do pb[#pb + 1] = tonumber(n) end
    if #pa == 0 or #pb == 0 then return false end
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x > y end
    end
    return false
end

ns.On("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
    if not started then return end
    if IsSecret(prefix) or IsSecret(text) or IsSecret(channel) or IsSecret(sender) then return end
    if prefix ~= PREFIX or type(text) ~= "string" or type(sender) ~= "string" then return end
    local k = Key(sender)
    if not k or k == Key(UnitName("player")) then return end
    local kind = text:sub(1, 2)
    NoteFull(sender)
    -- Party/raid channel: only the group hello, from someone in your group.
    if channel ~= "WHISPER" then
        if (channel ~= "PARTY" and channel ~= "RAID") or kind ~= "H1" then return end
        if not ns.CrewAutoGroup() or not ns.API.InGroupWith(Short(sender)) then return end
    end
    if not Members()[k] and ns.CrewAutoGroup() and ns.API.InGroupWith(Short(sender)) then
        groupPeers[k] = sender
        NoteFull(sender)
    end
    if not IsMember(sender) then
        -- Someone added you: say so once, so you can add them back.
        if kind == "H1" and not strangers[k] then
            strangers[k] = true
            local n = Pretty(sender)
            local full = Dash(sender)
            local addAs = full and full:gsub("%-", " ", 1) or n
            ns.Print(n .. " added you to their raid crew. Type " .. (ns.CREW_CMD or "/poogey crew") .. " add " .. addAs
                .. " to share who you've both whispered.")
        end
        return
    end
    -- Pings come every PING_EVERY once HEARD has passed: only a longer
    -- silence means they went away and need our snapshot again.
    local wasOnline = heard[k] and time() - heard[k].at < HEARD + PING_EVERY + 60
    heard[k] = { name = sender, at = time() }
    if kind == "H1" then
        local _, ver, reply = text:match("^H1\t(%d+)\t([^\t]*)\t([01])")
        if ver and ns.CrewNewerSeen and Newer(ver, ns.CrewHostVersion and ns.CrewHostVersion() or "0") then
            pcall(ns.CrewNewerSeen, ver, Pretty(sender))
        end
        if reply ~= "1" and (not lastReply[k] or time() - lastReply[k] > 60) then
            lastReply[k] = time()
            Hello(sender, true)
        end
        -- A hello on the party/raid channel means they just joined or
        -- reloaded: they need everything again (at most once a minute).
        local again = channel ~= "WHISPER" and reply ~= "1" and (not snapAt[k] or time() - snapAt[k] > 60)
        if not snapSent[k] or not wasOnline or again then
            -- Only marked sent when it fit in the queue (a busy raid can
            -- fill it); otherwise their next hello tries again.
            local function Greet()
                snapSent[k] = Snapshot(sender) and true or nil
                if snapSent[k] then
                    snapAt[k] = time()
                    local saved = Members()[k] ~= nil
                    for _, fn in ipairs(peerHooks) do pcall(fn, sender, saved, not saved) end
                end
                return snapSent[k]
            end
            -- Group members don't hello again by themselves (saved crew
            -- ping every few minutes), so a full queue gets one retry.
            if not Greet() and not Members()[k] then
                C_Timer.After(20, ns.Safe(function()
                    if not snapSent[k] and IsMember(sender) then Greet() end
                end))
            end
        end
        Changed()
    elseif kind == "C1" then
        local body = text:match("^C1\t(.*)$")
        if body then OnContacts(k, sender, body) end
    elseif kind == "X1" then
        ForgetFrom(k)
    elseif extra[kind] and channel == "WHISPER" and Allow(k, 1, inboundExtra) then
        -- Another module's message (RaidPlan.lua). saved: on your saved
        -- crew list. peer: not saved, but in your group right now with
        -- the addon (and the group switch on), or they'd not be here.
        local saved = Members()[k] ~= nil
        extra[kind](k, sender, text, saved, not saved)
    end
end)

-- Whispering a crew mate who went offline makes the game say "No player
-- named X is currently playing": hide that for names we just pinged.
local notFound
if ERR_CHAT_PLAYER_NOT_FOUND_S then
    local escaped = ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    notFound = "^" .. escaped:gsub("%%%%s", "(.+)") .. "$"
end
if ChatFrame_AddMessageEventFilter then
    ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
        if not notFound or type(msg) ~= "string" or IsSecret(msg) then return false end
        local name = msg:match(notFound)
        local k = name and Key(name)
        local t = k and pinged[k]
        if t and time() - t < 60 and (Members()[k] or groupPeers[k]) then
            heard[k] = nil
            groupPeers[k] = nil   -- offline raid members still count as "in the raid"
            return true
        end
        return false
    end)
end

---------------------------------------------------------------------------
-- Your whispers and their answers
---------------------------------------------------------------------------
local NO_WORDS = { no = true, nope = true, nah = true, dont = true, ["don't"] = true, ["not"] = true,
    full = true, found = true, already = true, sorry = true, pass = true }
local YES_WORDS = { inv = true, invite = true, invy = true, yes = true, yep = true, yeah = true, yea = true,
    ya = true, y = true, sure = true, ok = true, okay = true, k = true, pls = true, plz = true, please = true,
    down = true, ["i'm"] = true, im = true }

local function Answer(text)
    local plain = text:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local yes = false
    for w in plain:gmatch("[%a']+") do
        if NO_WORDS[w] then return "no" end
        if YES_WORDS[w] then yes = true end
    end
    if yes and #strtrim(plain) <= 30 then return "yes" end
    return "replied"
end

local function HeadsUp(name)
    local k = Key(name)
    if not k then return end
    local e = MateEntry(name, RECENT)
    if not e then return end
    if headsUp[k] and time() - headsUp[k] < RECENT then return end
    headsUp[k] = time()
    ns.Print("|cffffd100heads up:|r " .. Describe(e) .. ".")
end

-- A Poogey Tools button (Group tab) just whispered or invited `name`.
-- kind: offer / join / ask; status: whispered / invited.
function ns.CrewNoteSent(name, kind, status)
    if not started or ns.IsTestPlayer(name) then return end
    local k = Key(name)
    if not k or IsMember(name) then return end
    justNoted[k] = GetTime()
    headsUp[k] = time()   -- the Whisper button already warned
    NoteMine(name, KINDS[kind] and kind or "manual", status or "whispered")
    ScheduleFlush()
end

ns.On("CHAT_MSG_WHISPER_INFORM", function(_, text, target)
    if not started or type(text) ~= "string" or type(target) ~= "string" or IsSecret(text) or IsSecret(target) then return end
    if ns.RaidLoot and ns.RaidLoot.IsReserveText(text) then return end
    local k = Key(target)
    if not k or IsMember(target) or k == Key(UnitName("player")) or ns.IsTestPlayer(target) then return end
    if not HaveCrew() then return end
    HeadsUp(target)
    for _, fn in ipairs(whisperHooks) do pcall(fn, "o", target, text) end
    if justNoted[k] and GetTime() - justNoted[k] < 5 then return end   -- the Group button logged it
    if not ns.CrewSharing() then return end
    if ns.API.InGroupWith(target) then return end   -- already in your group: not raid building
    if ns.CrewSkip and ns.CrewSkip(target, text) then return end
    NoteMine(target, "manual", "whispered")
    ScheduleFlush()
end)

ns.On("CHAT_MSG_WHISPER", function(_, text, sender)
    if not started or type(text) ~= "string" or type(sender) ~= "string" or IsSecret(text) or IsSecret(sender) then return end
    if ns.RaidLoot and ns.RaidLoot.IsReserveText(text) then return end
    local k = Key(sender)
    if not k or IsMember(sender) or ns.IsTestPlayer(sender) then return end
    if HaveCrew() then
        for _, fn in ipairs(whisperHooks) do pcall(fn, "i", sender, text) end
    end
    local e = Entry(k, ME)
    if e then
        local before = e.s
        NoteMine(sender, e.k or "manual", Answer(text))
        if e.s ~= before then ScheduleFlush() end
    elseif HaveCrew() then
        HeadsUp(sender)
    end
end)

-- Group hello: one hidden message to your party or raid so anyone running
-- the addon there answers and joins your crew while you're grouped.
local lastGroupHello = 0
local function GroupChannel()
    local function Num(fn)
        if not fn then return 0 end
        local ok, v = pcall(fn)
        if not ok or IsSecret(v) then return 0 end
        return tonumber(v) or 0
    end
    local raid = false
    if IsInRaid then
        local ok, v = pcall(IsInRaid)
        raid = ok and not IsSecret(v) and v and true or false
    end
    if raid or Num(GetNumRaidMembers) > 0 then return "RAID" end
    if Num(GetNumGroupMembers) > 0 or Num(GetNumPartyMembers) > 0 then return "PARTY" end
    return nil
end

local function GroupHello(force)
    if not started or not ns.CrewAutoGroup() or not SendAddon then return end
    local chan = GroupChannel()
    if not chan or (not force and time() - lastGroupHello < 20) then return end
    lastGroupHello = time()
    local ver = ns.CrewHostVersion and ns.CrewHostVersion() or "?"
    ver = tostring(ver):gsub("[\t;,]", ""):sub(1, 20)
    pcall(SendAddon, PREFIX, "H1\t" .. PROTO .. "\t" .. ver .. "\t0", chan)
end
ns.CrewGroupHello = GroupHello

local wasGrouped = false
local function RosterChanged()
    if not started then return end
    local st = Store()
    if not st then return end
    -- People who left your group stop counting as crew.
    for k, name in pairs(groupPeers) do
        if not ns.API.InGroupWith(Short(name)) then
            groupPeers[k], heard[k], snapSent[k] = nil, nil, nil
        end
    end
    -- You just joined a group: say hello to it once. Only the newcomer
    -- does, so a raid full of addon users doesn't all answer each other
    -- every time someone joins.
    local inGroup = GroupChannel() ~= nil
    if inGroup and not wasGrouped then C_Timer.After(3, ns.Safe(GroupHello)) end
    wasGrouped = inGroup
    local any = false
    for tk, row in pairs(st.log) do
        local e = type(row) == "table" and row[ME]
        -- "invited" stays: it's how Recruited knows who did the inviting.
        if type(e) == "table" and e.s ~= "joined" and e.s ~= "invited" and type(e.n) == "string" and e.at >= time() - KEEP
            and ns.API.InGroupWith(e.n) then
            e.s = "joined"
            pending[tk] = true
            any = true
        end
    end
    if any then
        Changed()
        ScheduleFlush()
    end
end
ns.On("GROUP_ROSTER_UPDATE", RosterChanged)
ns.On("PARTY_MEMBERS_CHANGED", RosterChanged)
ns.On("RAID_ROSTER_UPDATE", RosterChanged)

---------------------------------------------------------------------------
-- For other modules (RaidPlan.lua) that share the crew's connection
---------------------------------------------------------------------------
-- fn(fromKey, fromName, text, saved, peer) for crew messages starting with
-- `kind` (2 letters, not H1/C1/X1). Rate-limited like the rest.
function ns.CrewRegister(kind, fn)
    if type(kind) == "string" and #kind == 2 and type(fn) == "function" then extra[kind] = fn end
end

-- fn(name, saved, peer) when a crew mate's addon is heard for the first time
-- (or again after a silence): the moment to send them a snapshot.
function ns.CrewOnPeer(fn)
    if type(fn) == "function" then peerHooks[#peerHooks + 1] = fn end
end

-- Queue msgs to one crew mate; false if the queue had no room for all.
function ns.CrewSendTo(name, msgs)
    return SendTo(name, msgs)
end

-- Queue msgs to every online SAVED crew mate (not automatic group peers).
function ns.CrewBroadcastSaved(msgs)
    local online = OnlineMembers()
    local m = Members()
    local sent, missed = 0, 0
    for k, to in pairs(online) do
        if m[k] then
            if SendTo(to, msgs) then sent = sent + 1 else missed = missed + 1 end
        end
    end
    return sent, missed
end

-- Is this player in your party or raid right now?
function ns.CrewInGroup(name)
    return ns.API.InGroupWith(Short(name)) and true or false
end

-- Names of everyone who counts as crew and looks online: saved crew mates
-- plus group members running the addon. groupOnly: only those in your group.
function ns.CrewOnlineCrew(groupOnly)
    local out = {}
    for _, to in pairs((OnlineMembers())) do
        if not groupOnly or ns.API.InGroupWith(Short(to)) then out[#out + 1] = to end
    end
    return out
end

-- Queue msgs to all of them.
function ns.CrewBroadcastCrew(msgs, groupOnly)
    local sent, missed = 0, 0
    for _, to in ipairs(ns.CrewOnlineCrew(groupOnly)) do
        if SendTo(to, msgs) then sent = sent + 1 else missed = missed + 1 end
    end
    return sent, missed
end

-- Names of the saved crew mates who look online (not automatic group peers).
function ns.CrewOnlineSaved()
    local online = OnlineMembers()
    local m, out = Members(), {}
    for k, to in pairs(online) do
        if m[k] then out[#out + 1] = to end
    end
    return out
end

-- fn(dir "o"/"i", name, text) for every whisper to or from a player who
-- isn't crew (CrewTalk.lua decides what of it to share).
function ns.CrewOnWhisper(fn)
    if type(fn) == "function" then whisperHooks[#whisperHooks + 1] = fn end
end

-- fn(byKey) when everything from byKey is forgotten ("@me" = your own:
-- Forget mine), or they left the crew.
function ns.CrewOnForget(fn)
    if type(fn) == "function" then forgetHooks[#forgetHooks + 1] = fn end
end

-- How many more messages the send queue can take.
function ns.CrewQueueRoom()
    return MAX_QUEUE - #queue
end

-- How YOU first contacted this player in the last 2 hours: "offer",
-- "join", "ask" (a Group button) or "manual"; nil if you haven't.
-- Who of the crew (you included) invited this player: the earliest
-- "invited" contact. Returns a display name or nil.
function ns.CrewInviter(name)
    local st = Store()
    local tk = Key(name)
    local row = st and tk and st.log[tk]
    if type(row) ~= "table" then return nil end
    local who, at
    for bk in pairs(row) do
        local e = Entry(tk, bk)
        if e and e.s == "invited" and (not at or e.at < at) then
            who, at = (bk == ME) and Pretty(UnitName("player") or "you") or e.by, e.at
        end
    end
    return type(who) == "string" and who or nil
end

function ns.CrewMyKind(name)
    local k = Key(name)
    local e = k and Entry(k, ME)
    return e and e.k or nil
end

-- Test mode: a made-up crew mate's contact (shown, never sent: only your
-- own entries go out). clear = remove every entry by byName.
function ns.CrewTestPut(target, byName, status, kind, age)
    local tk, bk = Key(target), Key(byName)
    if not tk or not bk or not STATUS_RANK[status] then return end
    Put(tk, bk, { n = Pretty(target), by = Pretty(byName), at = time() - (age or 0), s = status, k = kind or "offer" })
    Changed()
end
function ns.CrewTestClear(byName)
    local bk = Key(byName)
    if bk then ForgetFrom(bk) end
end

-- Is this player on your saved crew list?
function ns.CrewIsSaved(name)
    local k = Key(name)
    return k ~= nil and Members()[k] ~= nil
end

---------------------------------------------------------------------------
-- What the windows show
---------------------------------------------------------------------------
-- Short tag for a Group row: "Kel 4m: no", or nil when no crew mate
-- contacted them in the last 2 hours. recent: within 15 minutes.
function ns.CrewTag(name)
    local e = MateEntry(name)
    if not e then return nil end
    local mins = math.floor(math.max(0, time() - e.at) / 60)
    local s = e.s == "whispered" and "" or (": " .. (e.s == "replied" and "answered" or e.s))
    return (e.by or "?") .. " " .. (mins < 1 and "now" or (mins .. "m")) .. s, time() - e.at < RECENT
end

-- Every crew contact with `name` (yours first), as tooltip lines.
function ns.CrewLines(name)
    local tk = Key(name)
    local st = Store()
    local row = tk and st and st.log[tk]
    local lines = {}
    if type(row) ~= "table" then return lines end
    local list = {}
    for bk, e in pairs(row) do
        if type(e) == "table" and type(e.at) == "number" and e.at >= time() - KEEP then
            list[#list + 1] = { bk == ME, e }
        end
    end
    table.sort(list, function(a, b)
        if a[1] ~= b[1] then return a[1] end
        return a[2].at > b[2].at
    end)
    for _, x in ipairs(list) do lines[#lines + 1] = Describe(x[2]) end
    return lines
end

-- A crew mate whispered `name` in the last 15 minutes: their entry.
function ns.CrewRecent(name)
    return MateEntry(name, RECENT)
end

-- Every remembered contact, newest first: { name, by, at, status, mine }.
function ns.CrewList()
    local st = Store()
    local out = {}
    if not st then return out end
    local cutoff = time() - KEEP
    for _, row in pairs(st.log) do
        if type(row) == "table" then
            for bk, e in pairs(row) do
                if type(e) == "table" and type(e.at) == "number" and e.at >= cutoff then
                    out[#out + 1] = { name = e.n or "?", by = e.by or "?", at = e.at,
                        status = STATUS_TEXT[e.s] or "?", mine = bk == ME }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.at > b.at end)
    return out
end

-- Members with whether we've heard from their addon lately, sorted.
function ns.CrewMembers()
    local out = {}
    local now = time()
    for k, display in pairs(Members()) do
        out[#out + 1] = { name = display, online = heard[k] ~= nil and now - heard[k].at < HEARD }
    end
    if ns.CrewAutoGroup() then
        for k, name in pairs(groupPeers) do
            if not Members()[k] and ns.API.InGroupWith(Short(name)) then
                out[#out + 1] = { name = Pretty(name), online = true, group = true }
            end
        end
    end
    table.sort(out, function(a, b) return a.name < b.name end)
    return out
end

function ns.CrewMembersText()
    local names = {}
    for _, m in ipairs(ns.CrewMembers()) do
        if not m.group then names[#names + 1] = m.name end
    end
    return table.concat(names, ", ")
end

---------------------------------------------------------------------------
-- Adding and removing crew
---------------------------------------------------------------------------
local function Add(name)
    local k = Key(name)
    if not k or #k < 2 or #k > 24 or k:find("[%s,;|]") then return false end
    if k == Key(UnitName("player")) then return false end
    local m = Members()
    if m[k] then
        NoteFull(name)   -- re-adding with the last name saves it
        return true
    end
    m[k] = Pretty(name)
    NoteFull(name)   -- "Mack Surname" / "Mack-Surname": whispers need it
    -- Say hello if they look online (group or guild), so they hear about it.
    local online = OnlineMembers()
    if online[k] then Hello(online[k], false) end
    return true
end

local function Remove(name)
    local k = Key(name)
    local m = Members()
    if not k or not m[k] then return false end
    m[k] = nil
    if type(Store().full) == "table" then Store().full[k] = nil end
    heard[k], snapSent[k] = nil, nil
    ForgetFrom(k)
    return true
end

-- The Settings page's crew box: "Kel, Dupp".
function ns.CrewSetMembersText(text)
    local want = {}
    -- Commas split names; "Mack Surname" stays one player (full name).
    for part in tostring(text or ""):gmatch("[^,]+") do
        part = strtrim(part)
        local k = Key(part)
        if k then want[k] = part end
    end
    for k, display in pairs(Members()) do
        if not want[k] then Remove(display) end
    end
    for _, part in pairs(want) do
        Add(part)   -- also saves a last name for someone already in
    end
    Changed()
end

-- Forget your own contacts here and on your crew mates' screens.
function ns.CrewClearMine()
    local st = Store()
    if not st then return end
    for tk, row in pairs(st.log) do
        if type(row) == "table" then
            row[ME] = nil
            if next(row) == nil then st.log[tk] = nil end
        end
    end
    wipe(pending)
    for _, fn in ipairs(forgetHooks) do pcall(fn, ME) end
    for _, to in pairs((OnlineMembers())) do Queue(to, "X1") end
    Changed()
end

-- "Poogey Smith": your name as a crew mate should type it.
local function MyFullName()
    local n = UnitName and UnitName("player") or "you"
    local realm = UnitFullName and select(2, UnitFullName("player"))
    if type(realm) == "string" and realm ~= "" and not IsSecret(realm) and not realm:find("%s")
        and ns.RealmIsSurname and ns.RealmIsSurname() then
        return Pretty(n) .. " " .. realm
    end
    return Pretty(n)
end

-- Slash command body, shared by /poogey crew and /praid. cmd = how to
-- type it ("/poogey crew" or "/praid") for the help lines.
function ns.CrewCommand(arg, cmd)
    local verb, rest = strtrim(arg or ""):match("^(%S*)%s*(.-)$")
    verb = (verb or ""):lower()
    if verb == "add" and rest ~= "" then
        if Add(rest) then
            ns.Print(Pretty(rest) .. " is in your raid crew. They need to add you too (" .. cmd .. " add "
                .. MyFullName() .. ") before anything is shared."
                .. (Dash(rest) and "" or " Tip: add them with their last name too (" .. cmd
                    .. " add First Last), or whispers to them can fail."))
        else
            ns.Print("can't add \"" .. rest .. "\": type their first and last name, like Mack Smith.")
        end
        Changed()
    elseif (verb == "remove" or verb == "del") and rest ~= "" then
        ns.Print(Remove(rest) and (Pretty(rest) .. " left your raid crew.") or (Pretty(rest) .. " isn't in your raid crew."))
        Changed()
    elseif verb == "share" then
        local on = rest:lower() ~= "off"
        ns.CrewSetSharing(on)
        ns.Print(on and "sharing who you whisper with your raid crew." or "not sharing your whispers any more (Find people buttons still are).")
        Changed()
    elseif verb == "msg" or verb == "msgs" then
        if not ns.CrewMsgShare then return end
        local name, text = rest:match("^(.-)%s*=%s*(.*)$")
        if not name or name == "" then
            local list = ns.CrewMsgs()
            if #list == 0 then ns.Print("no crew messages yet.") end
            for _, m in ipairs(list) do ns.Print("|cffffd100" .. m.name .. "|r (" .. m.by .. "): " .. m.text) end
            ns.Print("  " .. cmd .. " msg <name> = <text> shares one with your crew (nothing after = deletes it).")
            ns.CrewMsgsFetch()
            return
        end
        local ok, why = ns.CrewMsgShare(name, text)
        ns.Print(ok and (text == "" and ("deleted \"" .. name .. "\" for your crew.") or ("sent \"" .. name .. "\" to your crew."))
            or why)
    elseif verb == "name" then
        if not ns.CrewNameSet then return end
        if rest == "" then
            local n = ns.CrewName()
            ns.Print(n and ("your crew is \"" .. n .. "\". " .. cmd .. " name <name> renames it, " .. cmd .. " name none takes it off.")
                or ("your crew has no name. " .. cmd .. " name <name> names it for everyone."))
            return
        end
        if not ns.CrewNameSet(rest:lower() == "none" and "" or rest) then
            ns.Print("that name has nothing left once commas are taken out; try another.")
            return
        end
        local n = ns.CrewName()
        ns.Print(n and ("named your crew \"" .. n .. "\" for everyone.") or "took the crew's name off for everyone.")
        Changed()
    elseif verb == "text" then
        if not ns.CrewTalkSetSharing then return end
        local w = rest:lower()
        if w == "on" or w == "off" then ns.CrewTalkSetSharing(w == "on") end
        ns.Print(ns.CrewTalkSharing() and "your crew sees your whispers with players you're recruiting, and you see theirs."
            or "whisper text isn't shared (only who was asked and their answer).")
        Changed()
    elseif verb == "group" then
        local on = rest:lower() ~= "off"
        ns.CrewSetAutoGroup(on)
        ns.Print(on and "people in your group or raid who run the addon join your crew while you're grouped."
            or "only the crew you added yourself; group members no longer join by themselves.")
        Changed()
    elseif verb == "clear" then
        ns.CrewClearMine()
        ns.Print("forgot who you whispered, here and on your crew's screens.")
    else
        local list = ns.CrewMembers()
        if #list == 0 then
            ns.Print("your raid crew is empty. " .. cmd .. " add <name> adds a friend who also runs Poogey Tools or Poogey Raid"
                .. (ns.CrewAutoGroup() and "; people in your group who run it join by themselves." or "."))
            return
        end
        local parts = {}
        for _, m in ipairs(list) do
            parts[#parts + 1] = (m.online and ("|cff40ff40" .. m.name .. "|r") or ("|cff999999" .. m.name .. "|r"))
                .. (m.group and " (group)" or "")
        end
        ns.Print("raid crew: " .. table.concat(parts, ", ") .. " (green = connected). "
            .. #ns.CrewList() .. " contacts in the last 2 hours. Sharing your whispers: "
            .. (ns.CrewSharing() and "on" or "off") .. ".")
        ns.Print("  " .. cmd .. " add|remove <name>, " .. cmd .. " share on|off, " .. cmd .. " text on|off, " .. cmd .. " msg <name> = <text>, " .. cmd .. " name <name>, " .. cmd .. " group on|off, " .. cmd .. " clear (forget yours)")
    end
end

---------------------------------------------------------------------------
-- Start (called once by the host at login)
---------------------------------------------------------------------------
local function Ping()
    if not started then return end
    local online = OnlineMembers()
    local now = time()
    for k, display in pairs(Members()) do
        local h = heard[k]
        if not (h and now - h.at < HEARD) then
            -- Not seen in your group or guild: try anyway, once per ping
            -- (a friend in another guild; the "not online" message is hidden).
            Hello(online[k] or display, false)
        end
    end
end

function ns.CrewStart()
    if started then return end
    if not Store() then return end
    started = true
    Prune()
    C_Timer.After(10, ns.Safe(function()
        Ping()
        wasGrouped = GroupChannel() ~= nil
        GroupHello()   -- a /reload in a raid: say hello again
    end))
    if C_Timer.NewTicker then
        C_Timer.NewTicker(PING_EVERY, ns.Safe(Ping))
    else
        local function Again()
            Ping()
            C_Timer.After(PING_EVERY, ns.Safe(Again))
        end
        C_Timer.After(PING_EVERY, ns.Safe(Again))
    end
end

function ns.CrewStarted() return started end

-- Any invite you send while a raid plan is on (a Raid Builder button, the
-- game's menu or /invite) counts as "invited" for Recruited. A post-hook:
-- it only notes the name, never invites anyone.
do
    local function OnInvite(who)
        if not started or type(who) ~= "string" or IsSecret(who) then return end
        if not (ns.RaidPlan and ns.RaidPlan()) then return end
        if UnitExists and UnitName then
            local okU, isUnit = pcall(UnitExists, who)
            if okU and isUnit and not IsSecret(isUnit) then
                local okN, n = pcall(UnitName, who)
                if not okN or type(n) ~= "string" or IsSecret(n) then return end
                who = n
            end
        end
        -- Same privacy as whispers: sharing off, customers, guild etc. stay out.
        if not ns.CrewSharing() then return end
        if ns.CrewSkip and ns.CrewSkip(who) then return end
        ns.CrewNoteSent(who, "manual", "invited")
    end
    if hooksecurefunc then
        if InviteUnit then pcall(hooksecurefunc, "InviteUnit", ns.Safe(OnInvite)) end
        if C_PartyInfo and C_PartyInfo.InviteUnit then
            pcall(hooksecurefunc, C_PartyInfo, "InviteUnit", ns.Safe(OnInvite))
        end
    end
end
