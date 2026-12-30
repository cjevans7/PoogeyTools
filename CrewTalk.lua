-- PoogeyTools: Raid crew conversations (shared by Poogey Tools and the raid-only addon)
-- Lets your SAVED crew read the whispers each of you swapped with players
-- you're recruiting, merged into one conversation per player. Only
-- recruiting conversations are shared, never other chats:
--   * players you whispered from a Group tab button (offer / join / ask),
--   * players on the raid plan's roster (coming / maybe / declined),
--   * players who whisper you within 30 minutes of the crew posting the
--     raid ad, while a plan is on (answers to the ad),
-- and once a conversation is shared, its next lines too. Each line is
-- also checked against the crew's skip list (ns.CrewSkip: your own
-- characters, Trade customers, enchanting, clocked in...) and guildmates
-- are never shared. Never sent to automatic group peers, only to saved crew.
--
-- THIS FILE SHIPS IN TWO ADDONS (like Crew.lua). Uses Crew.lua's exports,
-- ns.Print/Safe, ns.API.IsSecret / GuildOnlineNames (optional), and the
-- optional RaidPlan.lua exports.
--
-- Wire (crew whispers, prefix PoogeyCrew, under 255 bytes):
--   W1 target dir(o/i) age text   one line of MY conversation with target
--   W? target                     "send me your lines with target" (on opening it)
--   W0                            forget all my lines (sharing turned off / Forget mine)
--   N1 name age by text           a crew message (copy-paste); text "" = deleted
--   N?                            "send me the crew messages" (on opening the list)
--   K1 age by name                the crew's name ("the boys"); "" = no name. Newest wins.
-- Saved in the crew store: talk = { [targetKey] = { n = "Name",
--   lines = { { b = byKey, by = "Kel", d = "o"/"i", t = text, at } } } },
--   shareText = nil (on) / false, toldText = true once the news line was shown,
--   cmsgs = { [nameKey] = { name, text, by, at } } (crew messages; deleted ones
--   keep text "" for 30 days so a crew mate who missed it doesn't bring it back),
--   cname = { name, by, at } (the crew's name).

local _, ns = ...

local KEEP = 2 * 60 * 60        -- lines are kept this long (same as who-asked)
local PER_TARGET = 40
local TOTAL = 600
local TEXT_MAX = 190            -- bytes, so a W1 fits one addon message
local ANSWER_MAX = 20           -- lines sent back for one W? request
local AD_ANSWERS = 30 * 60      -- whispers this long after the ad count as answers
local FETCH_GAP = 30
local ROOM = 15                 -- leave this much of the send queue for everything else
local ME = "@me"

local fetched = {}              -- target key -> time() we last asked the crew for it
local answered = {}             -- "fromKey target" -> time() we last answered a W?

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

-- Item and spell links become plain "[Name]"; other codes and tabs go.
-- Cut to max bytes without breaking a multi-byte letter.
local function Plain(text, max)
    local s = tostring(text or "")
    s = s:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("[|\t\r\n]", "")
    s = strtrim(s)
    if #s > max then
        s = s:sub(1, max)
        -- Drop a lead byte whose continuation bytes were cut off.
        local i = #s
        while i > 0 and s:byte(i) >= 128 and s:byte(i) < 192 do i = i - 1 end
        if i > 0 and s:byte(i) >= 192 then
            local need = s:byte(i) >= 240 and 4 or (s:byte(i) >= 224 and 3 or 2)
            if #s - i + 1 < need then s = s:sub(1, i - 1) end
        end
        s = s .. "..."
    end
    return s
end

local function Store()
    local st = ns.CrewStore and ns.CrewStore()
    if type(st) ~= "table" then return nil end
    if type(st.talk) ~= "table" then st.talk = {} end
    return st
end

local function Changed()
    if ns.CrewChanged then pcall(ns.CrewChanged) end
end

-- nil = follow "Share everyone I whisper" (ns.CrewSharing), so someone
-- who turned that off doesn't start sharing words after an update.
function ns.CrewTalkSharing()
    local st = Store()
    if not st then return true end
    if st.shareText == false then return false end
    if st.shareText == true then return true end
    return st.share ~= false
end

-- Drop old lines; keep at most PER_TARGET per player and TOTAL overall.
local function Prune()
    local st = Store()
    if not st then return end
    local cutoff = time() - KEEP
    local all = {}
    for tk, row in pairs(st.talk) do
        if type(row) ~= "table" or type(row.lines) ~= "table" then
            st.talk[tk] = nil
        else
            local keep = {}
            for _, l in ipairs(row.lines) do
                if type(l) == "table" and type(l.at) == "number" and l.at >= cutoff and type(l.t) == "string" then
                    keep[#keep + 1] = l
                end
            end
            table.sort(keep, function(a, b) return a.at < b.at end)
            while #keep > PER_TARGET do table.remove(keep, 1) end
            if #keep == 0 then
                st.talk[tk] = nil
            else
                row.lines = keep
                for _, l in ipairs(keep) do all[#all + 1] = { row = row, l = l } end
            end
        end
    end
    if #all > TOTAL then
        table.sort(all, function(a, b) return a.l.at < b.l.at end)
        local drop = {}
        for i = 1, #all - TOTAL do drop[all[i].l] = true end
        for tk, row in pairs(st.talk) do
            local keep = {}
            for _, l in ipairs(row.lines) do if not drop[l] then keep[#keep + 1] = l end end
            if #keep == 0 then st.talk[tk] = nil else row.lines = keep end
        end
    end
end

-- Adds a line unless it's already there (the same line can come twice:
-- a reload, or a W? answer). Returns true when it was new.
local function Add(tk, name, byKey, byName, dir, text, at)
    local st = Store()
    if not st then return false end
    local row = st.talk[tk]
    if type(row) ~= "table" or type(row.lines) ~= "table" then
        row = { n = Pretty(name), lines = {} }
        st.talk[tk] = row
    end
    for _, l in ipairs(row.lines) do
        if l.b == byKey and l.d == dir and l.t == text and type(l.at) == "number" and math.abs(l.at - at) <= 30 then
            return false
        end
    end
    row.lines[#row.lines + 1] = { b = byKey, by = byName, d = dir, t = text, at = at }
    return true
end

-- Did I already share lines with this player? (A crew mate's lines don't
-- make my own chats with them shared.)
local function HasMine(tk)
    local st = Store()
    local row = st and st.talk[tk]
    if type(row) ~= "table" or type(row.lines) ~= "table" then return false end
    for _, l in ipairs(row.lines) do
        if l.b == ME then return true end
    end
    return false
end

local function Guildmate(k)
    if not ns.API or not ns.API.GuildOnlineNames then return false end
    local ok, names = pcall(ns.API.GuildOnlineNames)
    return ok and type(names) == "table" and names[k] ~= nil
end

-- Is this a recruiting conversation the crew may read?
local function Recruiting(dir, name, k)
    if ns.CrewMyKind then
        local kind = ns.CrewMyKind(name)
        if kind and kind ~= "manual" then return true end
        -- While a raid plan is on, any whisper the crew already sees as
        -- "talking to them" shares its words too (Chris, raid night).
        if kind and ns.RaidPlan and ns.RaidPlan() then return true end
    end
    if ns.RaidOnRoster and ns.RaidOnRoster(name) then return true end
    if HasMine(k) then return true end
    -- Answers to the ad YOU posted (it says "whisper me").
    if dir == "i" and ns.RaidMyPostAt then
        local at = ns.RaidMyPostAt()
        if type(at) == "number" and time() - at < AD_ANSWERS then return true end
    end
    return false
end

local function OnWhisper(dir, name, text)
    if not ns.CrewTalkSharing() or (ns.IsTestPlayer and ns.IsTestPlayer(name)) then return end
    if not ns.CrewMembersText or ns.CrewMembersText() == "" then return end   -- no saved crew to share with
    if IsSecret(text) or IsSecret(name) or not ValidName(Short(name)) then return end
    local k = Key(name)
    if not k or k == Key(UnitName("player")) then return end
    if ns.CrewSkip and ns.CrewSkip(name, text) then return end
    if Guildmate(k) then return end
    if not Recruiting(dir, name, k) then return end
    local t = Plain(text, TEXT_MAX)
    if t == "" then return end
    local now = time()
    if not Add(k, name, ME, Pretty(UnitName("player") or "?"), dir, t, now) then return end
    Prune()
    local st = Store()
    if st and not st.toldText then
        st.toldText = true
        ns.Print("your raid crew now sees your whispers with players you're recruiting (not other chats). "
            .. "To stop: untick it under " .. (ns.CREW_SETTINGS_HINT or "Raid crew in Settings") .. ", or " .. (ns.CREW_CMD or "/poogey crew") .. " text off.")
    end
    if ns.CrewBroadcastSaved and (not ns.CrewQueueRoom or ns.CrewQueueRoom() > ROOM) then
        ns.CrewBroadcastSaved({ "W1\t" .. Pretty(name) .. "\t" .. dir .. "\t0\t" .. t })
    end
    Changed()
end

---------------------------------------------------------------------------
-- Receiving (saved crew only)
---------------------------------------------------------------------------
local function OnLine(fromKey, fromName, text, saved)
    if not saved or not ns.CrewTalkSharing() then return end
    local target, dir, age, t = text:match("^W1\t([^\t]+)\t([oi])\t(%d+)\t(.*)$")
    age = tonumber(age)
    if not target or not age or age > KEEP or not ValidName(target) then return end
    local tk = Key(target)
    if not tk or tk == fromKey or tk == Key(UnitName("player")) then return end
    if ns.CrewIsSaved and ns.CrewIsSaved(target) then return end
    t = Plain(t, TEXT_MAX + 3)
    if t == "" then return end
    if Add(tk, target, fromKey, Pretty(Plain(fromName, 24)), dir, t, time() - age) then
        Prune()
        Changed()
    end
end

-- A crew mate opened a player: send them my lines with that player.
local function OnAsk(fromKey, fromName, text, saved)
    if not saved or not ns.CrewTalkSharing() then return end
    local target = text:match("^W%?\t([^\t]+)$")
    local tk = target and ValidName(target) and Key(target)
    local st = Store()
    local row = tk and st and st.talk[tk]
    if type(row) ~= "table" or type(row.lines) ~= "table" or not ns.CrewSendTo then return end
    local akey = fromKey .. " " .. tk
    if answered[akey] and time() - answered[akey] < FETCH_GAP then return end
    answered[akey] = time()
    local mine = {}
    for _, l in ipairs(row.lines) do
        if l.b == ME and type(l.at) == "number" and time() - l.at <= KEEP then mine[#mine + 1] = l end
    end
    local first = math.max(1, #mine - ANSWER_MAX + 1)
    local room = ns.CrewQueueRoom and (ns.CrewQueueRoom() - ROOM) or ANSWER_MAX
    if room <= 0 then return end
    local msgs = {}
    for i = first, #mine do
        if #msgs >= room then break end
        local l = mine[i]
        msgs[#msgs + 1] = "W1\t" .. (row.n or Pretty(target)) .. "\t" .. l.d .. "\t" .. math.max(0, time() - l.at) .. "\t" .. l.t
    end
    if #msgs > 0 then ns.CrewSendTo(fromName, msgs) end
end

local function Forget(byKey)
    local st = Store()
    if not st then return end
    for tk, row in pairs(st.talk) do
        if type(row) == "table" and type(row.lines) == "table" then
            local keep = {}
            for _, l in ipairs(row.lines) do if l.b ~= byKey then keep[#keep + 1] = l end end
            if #keep == 0 then st.talk[tk] = nil else row.lines = keep end
        end
    end
    Changed()
end

local function OnForget(fromKey, _, _, saved)
    if saved then Forget(fromKey) end
end

---------------------------------------------------------------------------
-- Crew messages: named copy-pastes anyone in the crew can add or change
-- ("Raid rules", "Where to meet"...). Sent to the crew only by a click or
-- command; never whispered to anyone by themselves.
---------------------------------------------------------------------------
local MSGS_MAX = 30
local MSG_TEXT = 150
local MSG_KEEP = 30 * 24 * 60 * 60
local msgAsked = 0

local function Msgs()
    local st = Store()
    if not st then return nil end
    if type(st.cmsgs) ~= "table" then st.cmsgs = {} end
    return st.cmsgs
end

local function MsgName(name)
    name = Plain(name, 24):gsub("[,;]", "")
    name = strtrim(name)
    return name ~= "" and name or nil
end

local function MsgLine(m)
    return "N1\t" .. m.name .. "\t" .. math.max(0, time() - m.at) .. "\t" .. Plain(m.by, 24) .. "\t" .. (m.text or "")
end

local function PruneMsgs(all)
    local n, oldest, oldKey = 0, nil, nil
    for k, m in pairs(all) do
        if type(m) ~= "table" or type(m.at) ~= "number" or type(m.name) ~= "string"
            or (m.text == "" and time() - m.at > MSG_KEEP) then
            all[k] = nil
        else
            n = n + 1
            if not oldest or m.at < oldest then oldest, oldKey = m.at, k end
        end
    end
    if n > MSGS_MAX and oldKey then all[oldKey] = nil end
end

-- Save a crew message and send it to every connected saved crew mate.
-- text "" deletes it for everyone. Returns true, or false and why.
function ns.CrewMsgShare(name, text)
    local all = Msgs()
    name = MsgName(name)
    if not all or not name then return false, "give it a name." end
    all[name:lower()] = { name = name, text = Plain(text, MSG_TEXT), by = Pretty(UnitName("player") or "?"), at = time() }
    PruneMsgs(all)
    local m = all[name:lower()]
    if m and ns.CrewBroadcastSaved then ns.CrewBroadcastSaved({ MsgLine(m) }) end
    Changed()
    return true
end

-- The crew messages, by name: { name, text, by, at }.
function ns.CrewMsgs()
    local all = Msgs()
    local out = {}
    if not all then return out end
    for _, m in pairs(all) do
        if type(m) == "table" and type(m.text) == "string" and m.text ~= "" then
            out[#out + 1] = { name = m.name, text = m.text, by = m.by or "?", at = m.at }
        end
    end
    table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
    return out
end

-- Ask connected crew for their messages (when the list opens), once a minute.
function ns.CrewMsgsFetch()
    if not ns.CrewBroadcastSaved or time() - msgAsked < 60 then return end
    if ns.CrewQueueRoom and ns.CrewQueueRoom() <= ROOM then return end
    msgAsked = time()
    ns.CrewBroadcastSaved({ "N?" })
end

local function OnMsg(_, fromName, text, saved)
    if not saved then return end
    local name, age, by, t = text:match("^N1\t([^\t]+)\t(%d+)\t([^\t]*)\t(.*)$")
    age = tonumber(age)
    local all = Msgs()
    name = name and MsgName(name)
    if not name or not age or age > MSG_KEEP or not all then return end
    local at = time() - age
    local cur = all[name:lower()]
    if type(cur) == "table" and type(cur.at) == "number" and cur.at >= at then return end
    by = Pretty(Plain(by ~= "" and by or fromName, 24))
    t = Plain(t, MSG_TEXT)
    all[name:lower()] = { name = name, text = t, by = by, at = at }
    PruneMsgs(all)
    if age < 120 then
        ns.Print(by .. (t == "" and (" deleted the crew message \"" .. name .. "\".")
            or (" shared the crew message \"" .. name .. "\": " .. t)))
    end
    Changed()
end

local function OnMsgAsk(_, fromName, _, saved)
    local all = Msgs()
    if not saved or not all or not ns.CrewSendTo then return end
    local room = ns.CrewQueueRoom and (ns.CrewQueueRoom() - ROOM) or MSGS_MAX
    local msgs = {}
    for _, m in pairs(all) do
        if #msgs >= room then break end
        if type(m) == "table" and type(m.at) == "number" and type(m.name) == "string" then msgs[#msgs + 1] = MsgLine(m) end
    end
    if #msgs > 0 then ns.CrewSendTo(fromName, msgs) end
end

---------------------------------------------------------------------------
-- The crew's name ("the boys"): shared with saved crew, newest wins.
---------------------------------------------------------------------------
local NAME_MAX = 24
local function NameLine(c)
    return "K1\t" .. math.max(0, time() - c.at) .. "\t" .. Plain(c.by, 24) .. "\t" .. (c.name or "")
end

-- The crew's name, or nil when it has none.
function ns.CrewName()
    local st = Store()
    local c = st and st.cname
    if type(c) == "table" and type(c.name) == "string" and c.name ~= "" then return c.name end
    return nil
end

-- Name the crew for everyone ("" removes the name).
function ns.CrewNameSet(text)
    local st = Store()
    if not st then return false end
    local name = Plain(text, NAME_MAX):gsub("[,;]", "")
    if strtrim(name) == "" and strtrim(tostring(text or "")) ~= "" then return false end
    st.cname = { name = strtrim(name), by = Pretty(UnitName("player") or "?"), at = time() }
    if ns.CrewBroadcastSaved then ns.CrewBroadcastSaved({ NameLine(st.cname) }) end
    Changed()
    return true
end

local function OnName(_, fromName, text, saved)
    if not saved then return end
    local age, by, name = text:match("^K1\t(%d+)\t([^\t]*)\t(.*)$")
    age = tonumber(age)
    local st = Store()
    if not age or not st then return end
    local at = time() - age
    local cur = st.cname
    if type(cur) == "table" and type(cur.at) == "number" and cur.at >= at then return end
    name = strtrim((Plain(name, NAME_MAX):gsub("[,;]", "")))
    if type(cur) == "table" and cur.name == name then return end   -- same name echoing back
    by = Pretty(Plain(by ~= "" and by or fromName, 24))
    st.cname = { name = name, by = by, at = at }
    if age < 120 then
        ns.Print(name == "" and (by .. " took the crew's name off.") or (by .. " named the crew \"" .. name .. "\"."))
    end
    Changed()
end

if ns.CrewRegister then
    ns.CrewRegister("K1", OnName)
    ns.CrewRegister("N1", OnMsg)
    ns.CrewRegister("N?", OnMsgAsk)
    ns.CrewRegister("W1", OnLine)
    ns.CrewRegister("W?", OnAsk)
    ns.CrewRegister("W0", OnForget)
end
if ns.CrewOnWhisper then ns.CrewOnWhisper(OnWhisper) end
-- Sharing is off: a crew mate coming back online forgets my lines too.
if ns.CrewOnPeer then
    ns.CrewOnPeer(function(name, saved)
        local st = Store()
        if saved and st and st.shareText == false and ns.CrewSendTo then ns.CrewSendTo(name, { "W0" }) end
        -- Our crew name, so the newest one wins on both sides.
        if saved and st and type(st.cname) == "table" and type(st.cname.at) == "number" and ns.CrewSendTo then
            ns.CrewSendTo(name, { NameLine(st.cname) })
        end
    end)
end
-- Forget mine / a crew mate left / their old addon's "forget mine".
if ns.CrewOnForget then ns.CrewOnForget(Forget) end

---------------------------------------------------------------------------
-- For the screens and commands
---------------------------------------------------------------------------
-- The merged conversation with one player, oldest first:
-- { by = "Kel", mine = true/false, dir = "o" (crew to them) / "i" (them to crew), text, at }.
function ns.CrewTalk(name)
    local st = Store()
    local tk = Key(name)
    local row = st and tk and st.talk[tk]
    local out = {}
    if type(row) ~= "table" or type(row.lines) ~= "table" then return out end
    local cutoff = time() - KEEP
    for _, l in ipairs(row.lines) do
        if type(l) == "table" and type(l.at) == "number" and l.at >= cutoff then
            out[#out + 1] = { by = l.by or "?", mine = l.b == ME, dir = l.d, text = l.t, at = l.at }
        end
    end
    table.sort(out, function(a, b) return a.at < b.at end)
    return out
end

-- Players with a shared conversation, newest first: { name, at, by (last speaker on the crew side), count }.
function ns.CrewTalkList()
    local st = Store()
    local out = {}
    if not st then return out end
    local cutoff = time() - KEEP
    for tk, row in pairs(st.talk) do
        if type(row) == "table" and type(row.lines) == "table" then
            local last, n, by
            for _, l in ipairs(row.lines) do
                if type(l) == "table" and type(l.at) == "number" and l.at >= cutoff then
                    n = (n or 0) + 1
                    if not last or l.at > last then last = l.at end
                    if l.d == "o" then by = l.by end
                end
            end
            if last then out[#out + 1] = { name = row.n or Pretty(tk), at = last, by = by, count = n } end
        end
    end
    table.sort(out, function(a, b) return a.at > b.at end)
    return out
end

-- Test mode: a made-up crew mate's line (never sent: W? answers only send yours).
function ns.CrewTalkTestAdd(target, byName, dir, text, age)
    local tk = Key(target)
    if not tk then return end
    Add(tk, target, Key(byName), Pretty(byName), dir, Plain(text, TEXT_MAX), time() - (age or 0))
    Changed()
end

-- Ask online saved crew for their lines with this player (when you open
-- it). At most once every 30 seconds per player.
function ns.CrewTalkFetch(name)
    local tk = ValidName(Short(name)) and Key(name)
    if not tk or not ns.CrewBroadcastSaved or not ns.CrewTalkSharing() then return end
    if ns.IsTestPlayer and ns.IsTestPlayer(name) then return end   -- test mode: never on the wire
    if fetched[tk] and time() - fetched[tk] < FETCH_GAP then return end
    if ns.CrewQueueRoom and ns.CrewQueueRoom() <= ROOM then return end
    fetched[tk] = time()
    ns.CrewBroadcastSaved({ "W?\t" .. Pretty(name) })
end

-- Turn sharing whisper text on or off. Off also takes your lines off the
-- crew's screens, and you stop seeing theirs.
function ns.CrewTalkSetSharing(on)
    local st = Store()
    if not st then return end
    if on then
        st.shareText = true
    else
        st.shareText = false
        st.talk = {}
        if ns.CrewBroadcastSaved then ns.CrewBroadcastSaved({ "W0" }) end
    end
    Changed()
end

ns.On("PLAYER_LOGIN", ns.Safe(function() Prune() end))
