-- PoogeyTools: Conversations
-- A chat-client style window: everyone you're whispering with on the left
-- (tinted by their Trade status), the whole conversation on the right, a
-- reply box, and the Trade buttons (Trade, Got you, Ask; Cru,
-- Mats+tip, Tip, Thanks). Your party chat is its own entry at the top.
--   * Opens when you clock in (/poogey in), from a click on a name (on
--     that person), or /poogey chats [name].
--   * Records every whisper in and out on this character (working or not),
--     saved per character as chars[key].chats = { [name] = { t = last time,
--     n = unread count, class, msgs = { { time, text, outgoing } } } },
--     at most MAX_PEOPLE active people x MAX_LINES lines; people quiet for
--     KEEP_DAYS move to the Archive (c.arch), kept for good (Prune). The "Keep history" box turns saving off (and
--     forgets it). Not synced (Sync.lua only sends named fields).
--   * Trade.lua's own 12 lines per request (req.msgs) are left alone; they
--     still feed the row tooltips. They're shown here for anyone recorded
--     before this window existed. Party lines are Trade.lua's memory-only
--     log (Clear or a /reload empties it).
-- Nothing is ever sent except from your Enter or a button click. It never
-- opens the game's chat box (that taints it on this client).

local _, ns = ...

local MAX_PEOPLE = 30
local MAX_LINES = 50
local KEEP_DAYS = 7
local LIST_W = 268
local ROW_H = 34
local PARTY = "\001party"      -- the Party entry's key (never a player name)
local CLICK_GAP = 1.5          -- seconds: a double-click sends once
-- The Board, always on: at the top right (Full; tall rows with the whole post
-- when two of them fit, else slim ones), two slim rows under the people list (Compact).
local BOARD_ROWS, BOARD_ROW_H, BOARD_SLIM_H = 12, 58, 36
local PANEL_H, TAB_H = 250, 22 -- Recipes / Trades, under the Board and the group (Full)

local win                      -- the window, made on first use
local mini                     -- the minimized bar (ns.MinimizeChats), made on first use
local hideMeantAt = 0          -- GetTime() of the last hide done on purpose (X, the button, clocking out)
local ShowMiniBar              -- below: shows the bar (Escape while clocked in)
local escHinted                -- the "Escape minimizes" line was printed this session
local selected                 -- a player name, PARTY, or nil
local partyUnread = 0
local lastParty                -- the newest party line already counted
local shownSig                 -- what the message pane holds (see DrawMessages)
local listOffset = 0           -- rows scrolled past in the people list
local archiveQuery = ""        -- the Archive search box (lowercased)
local searchCache = {}         -- the last ledger search: q, n (trades then), hits
local orderSig, reorderAt = "", 0
local lastClick = {}           -- action key .. name -> GetTime()

local function Settings() return ns.db.settings end
local function Keeping() return Settings().chatsLog ~= false end

local function Secret(...)
    for i = 1, select("#", ...) do
        if ns.API.IsSecret((select(i, ...))) then return true end
    end
    return false
end

-- The same keys Trade.lua uses for requests.
local function ShortName(name)
    if type(name) ~= "string" or name == "" then return nil end
    if Ambiguate then
        local ok, n = pcall(Ambiguate, name, "none")
        if ok and type(n) == "string" and n ~= "" then return n end
    end
    return (name:gsub("%-.*$", ""))
end
local function Short(name) return name:match("^[^%-]+") or name end
-- First and last name for show, cut at the edge where it doesn't fit.
local function FullName(name) return ns.PlayerFullName(name, Short(name)) end

local function ClassOf(guid)
    if type(guid) ~= "string" or guid == "" or not GetPlayerInfoByGUID then return nil end
    local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
    return ok and type(class) == "string" and class or nil
end

local function Age(t)
    local d = time() - (tonumber(t) or 0)
    if d < 60 then return "now" end
    if d < 3600 then return math.floor(d / 60) .. "m" end
    if d < 86400 then return math.floor(d / 3600) .. "h" end
    return math.floor(d / 86400) .. "d"
end

---------------------------------------------------------------------------
-- Saved log
---------------------------------------------------------------------------
local function Log()
    if not ns.db then return nil end
    local c = ns.CurrentChar()
    if type(c.chats) ~= "table" then c.chats = {} end
    return c.chats
end

-- One player, several spellings: this server writes other-realm names as
-- "Name Realm" in some places and just "Name" in others (invites, group
-- events). Both are the same chat. base -> keys, rebuilt at most once a
-- second (and right away when a chat is made), so lookups stay cheap.
local function BaseOf(n) return (n:match("^[^%s%-]+") or n):lower() end
local function HasRealm(n) return n:find("[%s%-]") ~= nil end
local function Squashed(n) return (n:gsub("[%s%-]", ""):lower()) end
local baseIndex, baseIndexAt, baseIndexLog
local function BuildIndex(log)
    if not baseIndex or baseIndexLog ~= log or GetTime() - (baseIndexAt or 0) > 1 then
        baseIndex, baseIndexAt, baseIndexLog = {}, GetTime(), log
        for k, c in pairs(log) do
            if type(k) == "string" and type(c) == "table" then
                local b = BaseOf(k)
                baseIndex[b] = baseIndex[b] or {}
                table.insert(baseIndex[b], k)
            end
        end
    end
    return baseIndex
end
-- Two different classes are two different players, whatever the names say.
local function ClassClash(a, b)
    return type(a) == "table" and type(b) == "table" and type(a.class) == "string"
        and type(b.class) == "string" and a.class ~= b.class
end
-- The other key `name` is saved under: "Name-Realm" = "Name Realm" always;
-- bare "Name" = "Name Realm" only when there's exactly one such key.
local function SameKey(log, name, class)
    local want, bare = Squashed(name), not HasRealm(name)
    local found, n = nil, 0
    for _, k in ipairs(BuildIndex(log)[BaseOf(name)] or {}) do
        local c = log[k]
        if k ~= name and type(c) == "table" and not ClassClash(c, { class = class }) then
            if Squashed(k) == want then return k end
            if bare or not HasRealm(k) then found, n = k, n + 1 end
        end
    end
    return n == 1 and found or nil   -- two realms, same name: not a match
end

local function Convo(name, create, class)
    local log = Log()
    if not log or type(name) ~= "string" then return nil end
    local c = log[name]
    if type(c) ~= "table" then
        local key = SameKey(log, name, class)
        if key then
            c = log[key]
            if HasRealm(name) and not HasRealm(key) then   -- keep the fuller name
                log[name], log[key] = c, nil
                baseIndex = nil
                if selected == key then selected = name end
            end
        elseif not create then
            return nil
        else
            c = { msgs = {} }
            log[name] = c
            baseIndex = nil
        end
    end
    if type(c.msgs) ~= "table" then c.msgs = {} end
    return c
end
-- The key a player's chat is saved under, however their name came.
local function ChatKey(name)
    local log = Log()
    if not log or type(name) ~= "string" or type(log[name]) == "table" then return name end
    return SameKey(log, name) or name
end

-- Earlier builds could save one player more than once ("Name", "Name Realm",
-- "Name-Realm"): fold each spare into the matching key (the one with the
-- realm), lines in time order. Only names that share a first part are
-- looked at, and the index is only rebuilt after a merge.
local function MergeDupes(log)
    local index = BuildIndex(log)
    local spares = {}
    for _, keys in pairs(index) do
        if #keys > 1 then
            for _, k in ipairs(keys) do
                -- A bare name, or the hyphen spelling when a spaced one exists.
                if type(log[k]) == "table" and (not HasRealm(k) or k:find("-", 1, true)) then spares[#spares + 1] = k end
            end
        end
    end
    local merged = false
    for _, k in ipairs(spares) do
        local from = log[k]
        local into = type(from) == "table" and SameKey(log, k, from.class)
        local to = into and log[into]
        if type(to) == "table" and (HasRealm(into) and (not HasRealm(k) or into:find(" ", 1, true))) then
            local msgs = {}
            for _, src in ipairs({ to.msgs, from.msgs }) do
                for _, m in ipairs(type(src) == "table" and src or {}) do
                    if type(m) == "table" then msgs[#msgs + 1] = m end
                end
            end
            table.sort(msgs, function(a, b) return (tonumber(a[1]) or 0) < (tonumber(b[1]) or 0) end)
            while #msgs > MAX_LINES do table.remove(msgs, 1) end
            to.msgs = msgs
            to.t = math.max(tonumber(to.t) or 0, tonumber(from.t) or 0)
            local unread = (tonumber(to.n) or 0) + (tonumber(from.n) or 0)
            to.n = unread > 0 and unread or nil
            to.class = to.class or from.class
            local inv = math.max(tonumber(to.inv) or 0, tonumber(from.inv) or 0)
            to.inv = inv > 0 and inv or nil
            if type(from.ask) == "table" and (type(to.ask) ~= "table" or (tonumber(from.ask[1]) or 0) > (tonumber(to.ask[1]) or 0)) then to.ask = from.ask end
            if not (tonumber(to.arch) and tonumber(from.arch)) then to.arch = nil end   -- active if either was
            log[k] = nil
            if selected == k then selected = into end
            merged = true
        end
    end
    if merged then baseIndex = nil end
end

-- People quiet for KEEP_DAYS, or the oldest over MAX_PEOPLE, move to the
-- Archive (never the one on screen). The Archive keeps everyone: after
-- ARCHIVE_TRIM_DAYS their chat is cut to the last ARCHIVE_LINES lines
-- (their trades stay whole in the ledger), and only past ARCHIVE_MAX people
-- does the longest-archived one go, so the saved file stays small.
local ARCHIVE_TRIM_DAYS, ARCHIVE_LINES, ARCHIVE_MAX = 30, 5, 2000
local function Prune()
    local log = Log()
    if not log then return end
    MergeDupes(log)
    local now = time()
    local cutoff, trimAt, n, na = now - KEEP_DAYS * 86400, now - ARCHIVE_TRIM_DAYS * 86400, 0, 0
    -- Someone still waiting on Requests is never archived or dropped here.
    local waiting = {}
    for _, r in ipairs(ns.TradeOpenRequests and ns.TradeOpenRequests() or {}) do
        if type(r) == "table" and type(r.name) == "string" then waiting[ChatKey(r.name)] = true end
    end
    for k, c in pairs(log) do
        if type(c) ~= "table" or type(k) ~= "string" then
            log[k] = nil
        else
            local arch = tonumber(c.arch)
            local quiet = not arch and (tonumber(c.t) or 0) < cutoff and k ~= selected and not waiting[k]
            if quiet and c.inv and (type(c.msgs) ~= "table" or #c.msgs == 0)
                    and ns.LedgerFor and #(ns.LedgerFor(k) or {}) == 0 then
                log[k] = nil   -- invited, never a word or a trade: nothing to keep
            elseif quiet then
                arch = tonumber(c.t) or now   -- quiet for a week: into the Archive
                c.arch, c.n = arch, nil
            end
            if arch then
                na = na + 1
                if arch < trimAt and type(c.msgs) == "table" then
                    while #c.msgs > ARCHIVE_LINES do table.remove(c.msgs, 1) end
                end
            elseif log[k] then   -- not just dropped
                n = n + 1
            end
        end
    end
    -- Too many active: the quietest move to the Archive.
    while n > MAX_PEOPLE do
        local oldK, oldT
        for k, c in pairs(log) do
            if not tonumber(c.arch) and k ~= selected and not waiting[k] then
                local t = tonumber(c.t) or 0
                if not oldT or t < oldT then oldK, oldT = k, t end
            end
        end
        if not oldK then break end
        log[oldK].arch, log[oldK].n = now, nil
        n, na = n - 1, na + 1
    end
    -- A very full Archive: the longest-archived go (one sort, not a scan each).
    if na > ARCHIVE_MAX then
        local keys = {}
        for k, c in pairs(log) do
            if tonumber(c.arch) and k ~= selected and not waiting[k] then keys[#keys + 1] = k end
        end
        table.sort(keys, function(a, b) return (tonumber(log[a].arch) or 0) < (tonumber(log[b].arch) or 0) end)
        for i = 1, math.min(#keys, na - ARCHIVE_MAX) do log[keys[i]] = nil end
    end
end

local Refresh   -- below

local function Record(name, text, outgoing, class)
    if not Keeping() then return end
    local c = Convo(name, true, class)
    if not c then return end
    local now = time()
    c.msgs[#c.msgs + 1] = { now, text, outgoing and true or nil }
    -- Talking again brings them back from the Archive, but not the Thanks
    -- whisper itself (its echo arrives a moment after) or their "ty" back.
    local arch = tonumber(c.arch)
    if arch and (outgoing and now - arch > 10
        or not outgoing and not (ns.TradeJustThanks and ns.TradeJustThanks(name, text))) then
        c.arch = nil
    end
    while #c.msgs > MAX_LINES do table.remove(c.msgs, 1) end
    c.t = now
    if class then c.class = class end
    if outgoing then
        c.n = nil      -- you answered: you've seen it
    elseif not (win and win:IsShown() and (selected == name or selected == ChatKey(name))) then
        c.n = (tonumber(c.n) or 0) + 1
    end
    if c.arch then c.n = nil end   -- still archived (a "ty" back): nothing to read
    Prune()
end

-- People with lines you haven't looked at (the party counts as one).
function ns.ChatsUnread()
    local n = 0
    for _, c in pairs(Log() or {}) do
        if type(c) == "table" and (tonumber(c.n) or 0) > 0 then n = n + 1 end
    end
    if partyUnread > 0 then n = n + 1 end   -- party chat counts as one
    return n
end

local refreshPending = false
local function RefreshSoon()
    if refreshPending then return end
    refreshPending = true
    C_Timer.After(0.1, ns.Safe(function()
        refreshPending = false
        if win and win:IsShown() then Refresh() end
        if ns.RefreshTradePanel then ns.RefreshTradePanel() end   -- the unread count
    end))
end

-- Ledger.lua: a trade finished or recipes went out.
function ns.ChatsRefresh() RefreshSoon() end

-- Trade.lua: someone invited you or asked to join while you work. They go
-- to the top of the list, marked new, even without a whisper (the note
-- itself comes from their request).
function ns.ChatsPing(name, class)
    if type(name) ~= "string" or name == "" or not Keeping() then return end
    local c = Convo(name, true, class)
    if not c then return end
    c.t, c.arch = time(), nil   -- reaching out again: back from the Archive
    if class then c.class = class end
    if not (win and win:IsShown() and selected == name) then c.n = (tonumber(c.n) or 0) + 1 end
    Prune()
    RefreshSoon()
end

-- Trade.lua: the post you invited them for in the last hour: text, time.
-- Not once you've started on it (or finished with them): that job is taken.
function ns.ChatsAsk(name, class)
    local c = Convo(name, false, class)
    if c and type(class) == "string" and type(c.class) == "string" and c.class ~= class then return nil end
    local ask = c and type(c.ask) == "table" and c.ask
    if not ask or ask[4] or type(ask[2]) ~= "string" or time() - (tonumber(ask[1]) or 0) > 3600 then return nil end
    return ask[2], tonumber(ask[1])
end
-- That post is a request now. Kept here too, as the Board lets go of it.
function ns.ChatsAskUsed(name, at, text, channel)
    local c = Convo(name)
    if not c then return end
    local old = type(c.ask) == "table" and c.ask[2] == text and c.ask[3]
    c.ask = { at, text, channel or old or "Board", true }
end

-- Archive: someone you're finished with (Thanks, Alt-click, taken off
-- Requests) leaves the main list but keeps their whole chat and trades,
-- under the Archive filter. A new whisper from them brings them back.
function ns.ChatsArchive(name)
    if type(name) ~= "string" or name == "" or name == PARTY or not Keeping() then return end
    local c = Convo(ShortName(name) or name)   -- only someone you actually talked with
    if not c then return end
    c.arch, c.n = time(), nil
    c.t = c.t or time()
    if type(c.ask) == "table" then c.ask[4] = true end
    RefreshSoon()
end
function ns.ChatsUnarchive(name)
    local c = type(name) == "string" and Convo(ShortName(name) or name)
    if c and c.arch then c.arch, c.t = nil, time(); RefreshSoon() end   -- fresh, so Prune keeps them
end

ns.On("CHAT_MSG_WHISPER", function(_, text, sender, ...)
    local guid = select(10, ...)
    if not ns.db or Secret(text, sender, guid) or type(text) ~= "string" then return end
    local name = ShortName(sender)
    if not name then return end
    Record(name, text, false, ClassOf(guid))
    RefreshSoon()
end)

ns.On("CHAT_MSG_WHISPER_INFORM", function(_, text, target)
    if not ns.db or Secret(text, target) or type(text) ~= "string" then return end
    local name = ShortName(target)
    if not name then return end
    Record(name, text, true)
    RefreshSoon()
end)

-- Trade.lua records party lines first (it loads earlier); this only
-- counts them and redraws.
local function OnParty()
    local log = ns.TradePartyLog and ns.TradePartyLog()
    local e = type(log) == "table" and log[#log] or nil
    if type(e) ~= "table" or e == lastParty then return end
    lastParty = e
    if not e.own and not (win and win:IsShown() and selected == PARTY) then
        partyUnread = partyUnread + 1
    end
    RefreshSoon()
end
for _, ev in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING" }) do
    ns.On(ev, OnParty)
end

---------------------------------------------------------------------------
-- Who's listed
---------------------------------------------------------------------------
local function GroupNames()
    local out = {}
    if not (ns.API.InGroup and ns.API.InGroup()) or not UnitName then return out end
    local raid = ns.API.InRaid()
    local prefix, max = raid and "raid" or "party", raid and 40 or 4
    for i = 1, max do
        local n, realm = UnitName(prefix .. i)
        if type(n) == "string" and n ~= "" and not Secret(n, realm) and n ~= UnitName("player") then
            if type(realm) == "string" and realm ~= "" then n = n .. "-" .. realm:gsub("[%s%-]", "") end
            out[#out + 1] = ShortName(n)
        end
    end
    return out
end

-- The lines shown for `name`: what Chats recorded, plus the request's own
-- lines and their Board post where Chats has no copy (recorded before this
-- window existed, or the post that started it). { t, text, outgoing }.
local function Lines(name)
    local out = {}
    local c = Convo(name)
    if c then
        for _, m in ipairs(c.msgs) do
            if type(m) == "table" and type(m[2]) == "string" then
                out[#out + 1] = { t = tonumber(m[1]) or 0, text = m[2], out = m[3] and true or nil, i = #out }
            end
        end
    end
    local function Has(text, out_, t)
        for _, l in ipairs(out) do
            if l.text == text and (l.out or false) == (out_ or false) and math.abs(l.t - t) <= 5 then return true end
        end
        return false
    end
    local first = out[1] and out[1].t or math.huge
    -- The chat post you (or the Inviter) invited them for.
    local ask = c and type(c.ask) == "table" and type(c.ask[2]) == "string" and c.ask or nil
    if ask then
        out[#out + 1] = { t = tonumber(ask[1]) or 0, text = ask[2], board = type(ask[3]) == "string" and ask[3] or "Board", i = #out }
    end
    for _, m in ipairs(ns.TradeRequestLines and ns.TradeRequestLines(name) or {}) do
        if type(m) == "table" and type(m[2]) == "string" then
            local t = tonumber(m[1]) or 0
            -- Older than Chats' copy goes back that far, or a note ("(auto-invited)").
            local note = not m[3] and m[2]:find("^|cff%x%x%x%x%x%x%(")
            -- Trades go in the Trades box on the right, not here.
            local trade = note and m[2]:find("trade completed", 1, true)
            local same = ask and not m[3] and m[2] == ask[2]   -- the request's copy of that post
            if not trade and not same and (t < first or note) and not Has(m[2], m[3], t) then
                out[#out + 1] = { t = t, text = m[2], out = m[3] and true or nil, note = note and true or nil, i = #out }
            end
        end
    end
    local post, channel, pt = nil, nil, nil
    if ns.TradeBoardPost then post, channel, pt = ns.TradeBoardPost(name) end
    local posted = false   -- Trade also copies the post into the request, at another time
    for _, l in ipairs(out) do if not l.out and l.text == post and (not l.board or math.abs(l.t - (tonumber(pt) or 0)) < 1800) then posted = true; break end end
    if post and not posted then
        out[#out + 1] = { t = tonumber(pt) or 0, text = post, board = channel or "Board", i = #out }
    end
    table.sort(out, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.i < b.i
    end)
    return out
end

local function Unanswered(name)
    local c = Convo(name)
    local last = c and c.msgs[#c.msgs]
    if ns.TradeIsDone and ns.TradeIsDone(name) then return false end
    -- Everyone labelled Waiting, also when they invited you after your last line.
    if ns.TradeStageOf and ns.TradeStageOf(name) == "new" then return true end
    return type(last) == "table" and not last[3]
end

-- { key, name, t, unread } for the list, newest first; the Party entry on top.
local function People()
    local q = Settings().chatsFilter == "archive" and archiveQuery or ""
    -- The ledger search, once per query (redone when the query or a trade changes).
    if q ~= searchCache.q or (ns.LedgerCount and ns.LedgerCount() ~= searchCache.n) then
        searchCache.q, searchCache.n = q, ns.LedgerCount and ns.LedgerCount()
        searchCache.hits = q ~= "" and ns.LedgerSearch and ns.LedgerSearch(q) or {}
    end
    local ledHits = searchCache.hits
    local function Found(name, c)   -- the search: name, any chat line, any trade or recipe
        if q == "" then return true end
        local low = name:lower()
        local whole, first = (low:gsub("[%s%-]", "")), (low:match("^[^%s%-]+") or low)
        if low:find(q, 1, true) or ledHits[whole] or ledHits["first:" .. first]
            or (whole == first and ledHits["only:" .. first]) then return true end
        for _, m in ipairs(c and type(c.msgs) == "table" and c.msgs or {}) do
            if type(m) == "table" and type(m[2]) == "string"
                and (m[2]:gsub("|H.-|h(.-)|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")):lower():find(q, 1, true) then
                return true
            end
        end
        return false
    end
    local list, seen = {}, {}
    local filter = Settings().chatsFilter or "all"
    -- Board: the posts from chat, newest first (the Board view's list).
    if filter == "board" then
        for _, p in ipairs(ns.TradeBoardList and ns.TradeBoardList() or {}) do
            local c = Convo(p.name)
            list[#list + 1] = { key = p.name, name = p.name, t = p.time, unread = c and tonumber(c.n) or 0,
                class = p.class or (c and c.class), post = p }
            seen[p.name] = true
        end
        if selected and selected ~= PARTY and not seen[selected] then
            local c = Convo(selected)
            list[#list + 1] = { key = selected, name = selected, t = c and tonumber(c.t) or 0,
                unread = 0, class = c and c.class }
        end
        return list
    end
    local inGroup = ns.API.InGroup and ns.API.InGroup()
    local party = {}
    for _, n in ipairs(GroupNames()) do party[n] = true end
    local function Add(name, t)
        if type(name) == "string" then name = ChatKey(name) end   -- "Name" and "Name Realm": one row
        if type(name) ~= "string" or seen[name] then return end
        seen[name] = true
        local c = Convo(name)
        local ok = true
        local arch = c and tonumber(c.arch)
        if filter == "archive" then ok = arch and Found(name, c) or false
        elseif arch then ok = false
        elseif filter == "party" then ok = party[name] or false
        elseif filter == "unanswered" then ok = Unanswered(name) end
        if ok or name == selected then
            list[#list + 1] = { key = name, name = name, t = math.max(tonumber(t) or 0, c and tonumber(c.t) or 0),
                unread = c and tonumber(c.n) or 0, class = c and c.class }
        end
    end
    for name, c in pairs(Log() or {}) do
        if type(c) == "table" then Add(name, c.t) end
    end
    if filter ~= "archive" then
        for _, r in ipairs(ns.TradeOpenRequests and ns.TradeOpenRequests() or {}) do
            local c = Convo(r.name)
            if c and c.arch then c.arch = nil end   -- on Requests again: never hidden (its time stays)
            Add(r.name, r.time)
        end
    end
    if filter == "party" then
        for n in pairs(party) do Add(n, 0) end
    end
    if selected and selected ~= PARTY then Add(selected, 0) end
    table.sort(list, function(a, b)
        if a.t ~= b.t then return a.t > b.t end
        return a.name < b.name
    end)
    local plog = ns.TradePartyLog and ns.TradePartyLog()
    if (inGroup or (type(plog) == "table" and #plog > 0) or selected == PARTY)
        and filter ~= "archive" and (filter ~= "unanswered" or partyUnread > 0 or selected == PARTY) then
        local last = type(plog) == "table" and plog[#plog]
        table.insert(list, 1, { key = PARTY, party = true, t = type(last) == "table" and last.time or 0,
            unread = partyUnread })
    end
    return list
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function Colour(kind)
    local info = ChatTypeInfo and ChatTypeInfo[kind]
    if type(info) == "table" and info.r then return info.r, info.g, info.b end
    if kind == "WHISPER_INFORM" then return 1, 0.5, 1 end
    return 1, 0.5, 1
end

local function PartyLine(e)
    local who = e.own and "|cff888888You|r"
        or ("|Hplayer:" .. e.name .. "|h[" .. ns.ClassColored(Short(e.name), e.class) .. "]|h")
    return "|cff888888" .. date("%H:%M", e.time) .. "|r " .. (e.raid and "|cffff7f00[R]|r " or "")
        .. who .. (e.tag or "") .. ": " .. e.text
end

-- Fills the message pane, only when what it should hold changed (keeps
-- your place if you scrolled back).
local function DrawMessages(force)
    local smf = win.smf
    local sig, lines
    if selected == PARTY then
        local plog = ns.TradePartyLog and ns.TradePartyLog() or {}
        local last = plog[#plog]
        sig = "party:" .. #plog .. ":" .. tostring(last and last.time) .. ":" .. tostring(last and last.text)
    elseif selected then
        lines = Lines(selected)
        local last = lines[#lines]
        sig = selected .. ":" .. #lines .. ":" .. tostring(last and last.t) .. ":" .. tostring(last and last.text)
            .. ":" .. tostring(ns.enchantReadRev)   -- a correction: the tags behind their lines change
    else
        sig = "none"
    end
    if sig == shownSig and not force then return end
    local sameConvo = shownSig and selected and shownSig:sub(1, #selected + 1) == selected .. ":"
    local offset = sameConvo and smf.GetScrollOffset and smf:GetScrollOffset() or 0
    shownSig = sig
    win.fixLines = {}   -- number in a tag's link -> the line it's behind
    smf:Clear()
    if selected == PARTY then
        local plog = ns.TradePartyLog and ns.TradePartyLog() or {}
        if #plog == 0 then smf:AddMessage("|cff888888No party chat to show. New lines appear here.|r") end
        for _, e in ipairs(plog) do
            if type(e) == "table" and type(e.text) == "string" then
                local info = ChatTypeInfo and ChatTypeInfo[e.raid and "RAID" or "PARTY"]
                if type(info) == "table" and info.r then
                    smf:AddMessage(PartyLine(e), info.r, info.g, info.b)
                else
                    smf:AddMessage(PartyLine(e), 0.67, 0.67, 1)
                end
            end
        end
    elseif selected then
        if #lines == 0 then
            smf:AddMessage("|cff888888Nothing said yet. Type below and press Enter to whisper "
                .. Short(selected) .. ".|r")
        end
        -- Their name is a link: click it for nothing new, right-click for the menu.
        local theirs = "|Hplayer:" .. selected .. "|h" .. ns.ClassColored(Short(selected), (Convo(selected) or {}).class) .. "|h"
        -- Theirs: their name and pink whisper text. Yours: a blue "You"
        -- and pale blue text. A blank line whenever the
        -- speaker changes, so each turn reads as a block.
        local lastDay, lastOut
        -- Behind each of their lines: the enchants read in it, in grey, or
        -- "+" when none was. A click corrects it (EnchantFix.lua).
        local function Tag(l)
            local names = ns.EnchantsRead and ns.EnchantsRead(l.text)
            if not names or (#names == 0 and not ns.EnchantFixCanAdd(l.text)) then return l.text end
            local labels = {}
            for i, n in ipairs(names) do labels[i] = ns.EnchantLabel and ns.EnchantLabel(n) or n end
            win.fixLines[#win.fixLines + 1] = l
            return l.text .. "  |cff" .. (#names > 0 and "999999" or "666666") .. "|Haddon:PoogeyTools:fix:" .. #win.fixLines .. "|h["
                .. (#names > 0 and table.concat(labels, ", ") or "+") .. "]|h|r"
        end
        for _, l in ipairs(lines) do
            local day = l.t > 0 and date("%a %d %b", l.t) or nil
            if day and day ~= lastDay and lastDay then
                smf:AddMessage("|cff666666-- " .. day .. " --|r")
            end
            lastDay = day or lastDay
            local out = l.out and true or false
            if lastOut ~= nil and out ~= lastOut then smf:AddMessage(" ") end
            lastOut = out
            local stamp = "|cff777777" .. (l.t > 0 and date("%H:%M", l.t) or "--:--") .. "|r "
            if l.note then
                smf:AddMessage(stamp .. l.text, 0.6, 0.6, 0.6)   -- the addon's own note, not something they said
            elseif l.trade then
                smf:AddMessage(stamp .. "|cffffd100" .. l.text .. "|r", 1, 0.82, 0)
            elseif l.board then
                smf:AddMessage(stamp .. "|cff999999[" .. l.board .. "]|r " .. theirs .. ": " .. Tag(l), 0.85, 0.85, 0.85)
            elseif out then
                smf:AddMessage(stamp .. "|cff4da6ffYou:|r " .. l.text, 0.62, 0.80, 1)
            else
                local r, g, b = Colour("WHISPER")
                smf:AddMessage(stamp .. theirs .. ": " .. Tag(l), r, g, b)
            end
        end
    else
        smf:AddMessage("|cff888888Pick someone on the left. Click a post on the Board to talk to them.|r")
    end
    if offset > 0 and smf.SetScrollOffset then pcall(smf.SetScrollOffset, smf, offset) end
end

-- The action buttons: Trade.lua decides what applies and what it sends
-- (ns.TradeAction), so the tooltips always match.
-- Fixed slots that never move: four big steps over the chat, and the canned
-- whispers over the reply box.
local BUTTONS = {
    { key = "gotyou", text = "Got you", step = true },
    { key = "inv", text = "Trade", step = true, color = "4dccff" },
    { key = "shout", text = "Shout", step = true, color = "ffbd59" },   -- party chat, not a whisper
    { key = "thanks", text = "Thanks", step = true, color = "70ef94" },
    { key = "ask", w = 38, text = "Ask" },
    { key = "cru", w = 98, text = "Minimum tip", alt = "cruAny" },
    { key = "price", w = 74, text = "Mats + tip" },
    { key = "tip", w = 88, text = "Tip reminder" },
    { key = "where", w = 66, text = "Location" },
    { key = "missing", w = 62, text = "Missing", color = "ffbd59" },   -- last: hidden with Party picked
}
local STEP_GAP = 4

-- With Party picked, the canned whispers go to party chat instead (raid
-- chat in a raid): which of your messages (Settings) each one posts. Nil for
-- the steps, or when that message is blank.
local PARTY_SAYS = { ask = "ask", cru = "crusader", price = "price", tip = "tipAsk", where = "whereMsg" }
local function PartyText(key)
    local field = PARTY_SAYS[key]
    local text = field and ns.db and ns.TradeSettings and ns.TradeSettings()[field]
    text = type(text) == "string" and strtrim(text) or ""
    return text ~= "" and text or nil
end

-- Which action a button runs right now (Minimum tip: cru or cruAny;
-- the rest: their own action).
local function ButtonAction(b)
    if b.def.alt and not ns.TradeAction(b.def.key, selected) then return b.def.alt end
    return b.def.key
end

-- The step that usually comes next with them (only lit up, never moved).
local function NextStep(name)
    local key = ns.TradeStageOf and ns.TradeStageOf(name)
    if key == "board" then return ns.API.InGroupWith(name) and "inv" or "gotyou" end
    if key == "new" then return "gotyou" end
    if key == "done" or key == "enchanted" then return "thanks" end
    return key and "inv" or nil
end

local function DrawButtons()
    local person = selected and selected ~= PARTY and ns.TradeAction
    local nextKey = person and NextStep(selected)
    local toParty = selected == PARTY
    for _, b in ipairs(win.buttons) do
        b:SetShown((person or (toParty and PARTY_SAYS[b.def.key])) and true or false)
        if toParty then
            b:SetText(b.def.text)
            if ns.API.InGroup() and PartyText(b.def.key) then b:Enable() else b:Disable() end
        elseif person then
            local def = b.def
            local ok = ns.TradeAction(ButtonAction(b), selected)
            local label = def.text
            if def.key == "shout" and ns.API.InGroup() then   -- where it goes
                label = label .. (ns.API.InRaid() and ": raid" or ": party")
            end
            b:SetText(ok and def.color and ("|cff" .. def.color .. label .. "|r") or label)
            if ok then b:Enable() else b:Disable() end
            if b.lit then
                local on = ok and nextKey == def.key or false
                b.lit:SetShown(on)
                b.litEdge:SetShown(on)
            end
        end
    end
end

-- The four steps share the width of the chat.
local function SizeSteps()
    local w = win.right:GetWidth() or 0
    if w < 100 then return end
    for _, b in ipairs(win.buttons) do
        if b.def.step then b:SetWidth(math.floor((w - 3 * STEP_GAP) / 4)) end
    end
end

local function DrawHeader()
    local cs = selected and selected ~= PARTY and Convo(selected)
    local archived = cs and tonumber(cs.arch)
    if win.restore then
        win.restore:SetShown(archived and true or false)
    end
    if win.clearParty then
        local plog = ns.TradePartyLog and ns.TradePartyLog()
        win.clearParty:SetShown(selected == PARTY)
        if type(plog) == "table" and #plog > 0 then win.clearParty:Enable() else win.clearParty:Disable() end
    end
    win.title:SetPoint("TOPRIGHT", (archived or selected == PARTY) and -76 or -2, 0)   -- room for Restore or Clear
    win.fixHit:SetShown(selected ~= nil and selected ~= PARTY)
    if selected == PARTY then
        local n = #GroupNames()
        win.title:SetText("|cffaaaaffParty chat|r" .. (n > 0 and ("  |cff888888" .. (n + 1) .. " in your group|r") or ""))
        win.sub:SetText(ns.API.InGroup() and "Enter sends to your party (raid when you're in one)."
            or "|cff888888You're not in a group.|r")
        win.to:SetText(ns.API.InRaid() and "Raid:" or "Party:")
        return
    end
    if not selected then
        win.title:SetText("Conversations")
        win.sub:SetText("Pick a name. Ctrl-click to invite or right-click for more.")
        win.to:SetText("")
        return
    end
    local c = Convo(selected)
    local key, label, r, g, b = nil, nil, 1, 1, 1
    if ns.TradeStageOf then key, label, r, g, b = ns.TradeStageOf(selected) end
    local stage = key and string.format("  |cff%02x%02x%02x%s|r", math.floor(r * 255), math.floor(g * 255),
        math.floor(b * 255), label) or ""
    if not key and Unanswered(selected) then stage = "  |cff40ff40Waiting|r" end
    if archived then stage = "  |cff888888archived " .. date("%d %b", archived) .. "|r" end
    win.title:SetText(ns.ClassColored(ns.PlayerFullName(selected), c and c.class) .. stage)
    local wants = ns.TradeBuyer and (ns.TradeBuyer(selected)) or {}
    local names = {}
    for _, w in ipairs(wants) do names[#names + 1] = ns.EnchantLabel and ns.EnchantLabel(w) or w end
    -- A single request has room for a plain-language bag check.
    if #wants == 1 and not archived and key ~= "done" and key ~= "enchanted"
            and ns.EnchantMatsStatus and ns.EnchantKnown and ns.EnchantKnown(wants[1]) then
        local mats = ns.EnchantMatsStatus(wants[1])
        if mats == "ready" then names[1] = names[1] .. "  |cff70ef94Ready|r"
        elseif mats == "short" then names[1] = names[1] .. "  |cffffbd59Missing mats|r" end
    end
    local regular = ns.RegularLine and ns.RegularLine(selected)
    win.sub:SetText((#names > 0 and ("Asked for: |cffffd100" .. table.concat(names, ", ") .. "|r")
        or "|cff888888No enchant named yet.|r") .. (regular and ("   |cff888888" .. regular .. "|r") or ""))
    win.to:SetText("To " .. Short(selected) .. ":")
end

-- "2 NEW" in bright red beside a name, or nothing.
local function NewTag(n)
    n = tonumber(n) or 0
    return n > 0 and ("|cffff3b30" .. n .. " NEW|r") or ""
end

local function DrawList()
    -- The Archive has a search box over the list; the list starts under it.
    local arch = (Settings().chatsFilter or "all") == "archive"
    if win.search then
        win.search:SetShown(arch)
        win.listArea:SetPoint("TOPLEFT", 8, arch and -104 or -78)
    end
    local list = People()
    local sig = {}
    for _, p in ipairs(list) do sig[#sig + 1] = p.key end
    sig = table.concat(sig, ",")
    if sig ~= orderSig then orderSig, reorderAt = sig, GetTime() end
    local visible = math.max(1, math.floor((win.listArea:GetHeight() or 0) / ROW_H))
    listOffset = math.max(0, math.min(listOffset, #list - visible))
    for i = 1, visible do
        local row = win.rows[i]
        if not row then
            row = win.MakeRow(i)
            win.rows[i] = row
        end
        local p = list[i + listOffset]
        row.person = p
        if not p then
            row:Hide()
        else
            row.tag:SetText(NewTag(p.unread))
            local r, g, b, label = 0.6, 0.6, 0.6, nil
            local preview
            if p.party then
                r, g, b = 0.67, 0.67, 1
                row.name:SetText("|cffaaaaffParty|r")
                local plog = ns.TradePartyLog and ns.TradePartyLog() or {}
                local e = plog[#plog]
                preview = type(e) == "table" and ((e.own and "You" or Short(e.name)) .. ": " .. tostring(e.text)) or "Party and raid chat"
            else
                local key
                if ns.TradeStageOf then key, label, r, g, b = ns.TradeStageOf(p.name) end
                if not key then
                    r, g, b = 0.6, 0.6, 0.6
                    local c = Convo(p.name)
                    if c and time() - (tonumber(c.inv) or 0) < 900 then   -- you invited them lately
                        label, r, g, b = "Invited", 0.4, 0.75, 1
                    end
                end
                row.name:SetText(ns.ClassColored(FullName(p.name), p.class))
                local ca = Convo(p.name)
                if ca and tonumber(ca.arch) then   -- in the Archive: when it was put there
                    label, r, g, b = "archived " .. date("%d %b", tonumber(ca.arch)), 0.55, 0.55, 0.55
                end
                if p.post then
                    -- A Board post: where it was posted (green while it's new).
                    label = (p.post.unseen and "|cff40ff40" or "|cffaaaaaa")
                        .. tostring(p.post.party and "joined group" or (p.post.channel or "Board")) .. "|r"
                    preview = p.post.party and "|cff888888joined your group|r" or tostring(p.post.text or "")
                else
                    local lines = Lines(p.name)
                    local l = lines[#lines]
                    preview = l and ((l.out and "You: " or "") .. l.text) or "|cff888888no messages yet|r"
                end
            end
            row.age:SetText((label and string.format("|cff%02x%02x%02x%s|r  ", math.floor(r * 255),
                math.floor(g * 255), math.floor(b * 255), label) or "") .. (p.t > 0 and Age(p.t) or ""))
            row.preview:SetText(preview)
            local new = (p.unread or 0) > 0
            row.preview:SetTextColor(new and 1 or 0.75, new and 1 or 0.75, new and 1 or 0.75)
            row.glow:SetShown(new)
            row.newEdge:SetShown(new)
            if row.pulse then
                if new and not row.pulse:IsPlaying() then row.pulse:Play()
                elseif not new and row.pulse:IsPlaying() then row.pulse:Stop() end
            end
            row.bar:SetVertexColor(r, g, b, 1)
            local sel = p.key == selected
            row.bg:SetVertexColor(r, g, b, sel and 0.32 or 0.14)
            row.edge:SetShown(sel)
            row:Show()
        end
    end
    for i = visible + 1, #win.rows do win.rows[i]:Hide(); win.rows[i].person = nil end
    local below = #list - visible - listOffset
    local hidden = 0   -- new messages from people scrolled out of view
    for i, p in ipairs(list) do
        if (i <= listOffset or i > listOffset + visible) and (p.unread or 0) > 0 then hidden = hidden + 1 end
    end
    win.more:SetText((below > 0 and ("|cff888888" .. below .. " more (scroll)|r") or "")
        .. (hidden > 0 and ("  |cffff3b30" .. hidden .. " new out of view|r") or ""))
    -- Filter buttons.
    local f = Settings().chatsFilter or "all"
    for key, b in pairs(win.filters) do ns.Skin.SetSelected(b, key == f) end
    -- Unread counts on the tabs, in red, so you see new messages from any view.
    do
        local all, waiting, grp = partyUnread, 0, partyUnread
        local party = {}
        for _, n in ipairs(GroupNames()) do party[n] = true end
        for name, c in pairs(Log() or {}) do
            local n = type(c) == "table" and tonumber(c.n) or 0
            if n > 0 then
                all = all + n
                if Unanswered(name) then waiting = waiting + n end
                if party[name] then grp = grp + n end
            end
        end
        local function Label(b, text, n)
            b:SetText(n > 0 and (text .. " |cffff3b30" .. n .. "|r") or text)
        end
        Label(win.filters.all, "All", all)
        Label(win.filters.unanswered, "Waiting", waiting)
        Label(win.filters.party, "Party", grp)
    end
    -- Board: how many posts, green with the new ones while you look elsewhere.
    local posts = ns.TradeBoardList and ns.TradeBoardList() or {}
    if f == "board" then
        if ns.TradeBoardMarkSeen then ns.TradeBoardMarkSeen() end
        win.filters.board:SetText("Board " .. #posts)
    else
        local new = 0
        for _, p in ipairs(posts) do if p.unseen then new = new + 1 end end
        win.filters.board:SetText(new > 0 and ("|cff40ff40Board " .. #posts .. "|r") or ("Board " .. #posts))
    end
end

-- How many Board rows there's room for.
local function BoardFit()
    if win.compact then return 2 end
    return win.board.fit or 1   -- LayoutRight works it out
end

-- The Board, always on screen: the newest posts. It doesn't redraw while the mouse is over it, so a new post
-- can't slide a row out from under your click.
local function DrawBoard()
    local box = win.board
    if not box then return end
    local okM, over = pcall(box.IsMouseOver, box)
    if okM and over and box.drawn then
        -- Rows stay put; only the highlight follows who you picked, and the
        -- posts you can see count as seen (not ones that came in since).
        local shown = {}
        for i, row in ipairs(box.rows) do
            local p = row.post
            if p and row:IsShown() then
                shown[#shown + 1] = p.name
                row.bg:SetVertexColor(1, 1, 1, p.name == selected and 0.18 or (i % 2 == 0 and 0.06 or 0))
            end
        end
        if ns.TradeBoardMarkSeen then ns.TradeBoardMarkSeen(shown) end
        return
    end
    box.drawn = true
    local posts = ns.TradeBoardList and ns.TradeBoardList() or {}
    local new = 0
    for _, p in ipairs(posts) do if p.unseen then new = new + 1 end end
    box.head:SetText("Board" .. (#posts > 0 and (" (" .. #posts .. ")") or "")
        .. (new > 0 and ("  |cff40ff40" .. new .. " new|r") or ""))
    local working = ns.GphState and ns.GphState()
    box.empty:SetText(#posts > 0 and "" or (working and "No posts yet: buyers in trade chat show up here."
        or "Clock in to watch trade chat."))
    local fit = BoardFit()
    for i, row in ipairs(box.rows) do
        local p = i <= fit and posts[i] or nil
        row.post = p
        if p then
            local text = p.party and "|cff888888joined your group|r" or tostring(p.text or "")
            if p.invited and not p.party then text = "|cff40ff40invited|r " .. text end
            row.name:SetText(ns.ClassColored(FullName(p.name), p.class))
            row.text:SetText("|cffcccccc" .. text .. "|r")
            row.age:SetText((p.unseen and "|cff40ff40" or "|cff888888") .. (p.time > 0 and Age(p.time) or "") .. "|r")
            for _, b in ipairs(row.acts) do
                -- Someone who joined your group gets Trade where Ask would be.
                local k = (b.key == "ask" and p.party) and "inv" or b.key
                local ok, label = false, nil
                if ns.TradeAction then ok, label = ns.TradeAction(k, p.name) end
                b:SetText(label or (k == "ask" and "Ask" or k == "inv" and "Trade" or "Got you"))
                if ok then b:Enable() else b:Disable() end
            end
            row.bg:SetVertexColor(1, 1, 1, p.name == selected and 0.18 or (i % 2 == 0 and 0.06 or 0))
            row:Show()
        else
            row:Hide()
        end
    end
end

-- The group box, always on in Full: who's in your group, in the same fixed
-- spots (so nobody moves under your mouse), with a Trade button each. Its rows
-- are made in BuildGroup; LayoutRight says how many show (box.fit), and the
-- mouse wheel scrolls to the rest of a raid (box.offset).
local GROUP_ROWS, GROUP_STEP = 7, 27
local CLASS_ICONS = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"
local function DrawGroup()
    local box = win.group
    if not box then return end
    -- While you aim at it, nobody who left closes up the gap under your mouse.
    local okM, over = pcall(box.IsMouseOver, box)
    ns.chatsGroupHeld = box:IsVisible() and okM and over or nil
    local okL, list = pcall(function() return ns.TradeGroupList and ns.TradeGroupList() or {} end)
    if not okL or type(list) ~= "table" then list = {} end
    ns.chatsGroupHeld = nil
    local grouped = #list > 0
    -- By slot, not by place in the list: someone who left stays an empty spot
    -- while you aim, so the next one down can't slide under your click.
    local bySlot, last = {}, 0
    for i, m in ipairs(list) do
        local slot = tonumber(m.slot) or i
        bySlot[slot] = m
        if slot > last then last = slot end
    end
    local fit = box.fit or 4
    box.far = math.max(0, last - fit)
    if okM and over then box.far = math.max(box.far, box.offset or 0) end   -- no jump up while you aim, either
    box.offset = math.max(0, math.min(box.far, box.offset or 0))
    box.head:SetText((grouped and ("Group (" .. (#list + 1) .. ")") or "Your group")
        .. (box.far > 0 and ("  |cff888888" .. (box.offset + 1) .. "-" .. math.max(box.offset + 1, math.min(last, box.offset + fit)) .. "|r") or ""))
    box.empty:SetShown(not grouped)
    box.leave:SetShown(grouped)
    box.book:SetShown(grouped)
    box.ready:SetShown(grouped and ns.TradeReady and (ns.TradeReady()) and true or false)   -- 4+ in the group, a message set
    for i, row in ipairs(box.rows) do
        local m = i <= fit and bySlot[box.offset + i] or nil
        row.entry = m
        if m then
            local coords = m.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[m.class]
            if coords then
                row.icon:SetTexture(CLASS_ICONS)
                row.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
                row.icon:Show()
            else
                row.icon:Hide()
            end
            local label = m.online and ns.ClassColored(FullName(m.name), m.class) or ("|cff777777" .. FullName(m.name) .. "|r")
            if m.level then label = label .. " |cff888888" .. m.level .. "|r" end
            row.name:SetText(label)
            local key, stage, r, g, b
            if ns.TradeStageOf then key, stage, r, g, b = ns.TradeStageOf(m.name) end
            if key and key ~= "board" then
                row.stage:SetText(stage or "")
                row.stage:SetTextColor(r or 1, g or 1, b or 1)
                row.bg:SetVertexColor(r or 1, g or 1, b or 1, 0.22)
            else
                row.stage:SetText(m.online and "" or "Offline")
                row.stage:SetTextColor(0.6, 0.6, 0.6)
                row.bg:SetVertexColor(1, 1, 1, 0.06)
            end
            if m.name == selected then row.bg:SetVertexColor(1, 1, 1, 0.18) end
            if m.online then row.trade:Enable() else row.trade:Disable() end
            row:Show()
        else
            row:Hide()
        end
    end
end

-- The Trades tab, for whoever is picked: one card per job, newest first,
-- from Ledger.lua (plus, from before it, the Requests' "trade completed"
-- notes). Trades less than JOB_GAP apart are one job (mats, the enchant, the
-- tip). A card has its time and gold on top, each enchant with the item it
-- went on, then every mat once, with a word on the right only when it matters
-- (left over, yours, given back). Hover a row for the numbers behind it.
local DrawHistory, BuildHistory
do
local JOB_GAP = 10 * 60
local WHITE = "Interface\\Buttons\\WHITE8X8"
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local GREEN, GOLD, RED, GREY = "|cff40ff40", "|cffffd100", "|cffff7070", "|cff999999"
local HEIGHTS = { head = 20, enchant = 32, label = 17, item = 19, gap = 7 }   -- "note" is measured
local NOTE_LINES = 3
local waiting, asked = {}, {}   -- item ids the game is still loading; each is waited for once

local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- "4x [link]" or "4x Name" -> { n, id, link (what a tooltip takes), name }.
local function ParseItem(s)
    local n, rest = s:match("^(%d+)x (.+)$")
    rest = rest or s
    local link = rest:match("|H(item:[^|]+)|h")
    local name
    if link then name = rest:match("|h%[(.-)%]|h") else name = Plain(rest) end
    if name == "" then name = nil end   -- saved while the game was still loading it
    return { n = tonumber(n) or 1, link = link, id = link and tonumber(link:match("^item:(%d+)")), name = name }
end

-- Icon, name and quality colour; asks again when the game has loaded it.
local function Look(it)
    local d = ns.API.ItemDetails(it.link or it.name)
    if it.id and not d.quality and not asked[it.id] then asked[it.id], waiting[it.id] = true, true end
    local c = d.quality and type(ITEM_QUALITY_COLORS) == "table" and ITEM_QUALITY_COLORS[d.quality]
    return d.icon or UNKNOWN_ICON, it.name or d.name or "an item", c and c.r or 1, c and c.g or 1, c and c.b or 1
end

local function ShowTip(self)
    local r = self.row
    if not r or not (r.it or r.tip) then
        if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
        return
    end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if r.it and not (r.it.link and pcall(GameTooltip.SetHyperlink, GameTooltip, r.it.link)) then
        GameTooltip:AddLine(r.it.name or "an item", 1, 1, 1, true)
    end
    for _, line in ipairs(r.tip or {}) do GameTooltip:AddLine(line, 0.5, 0.8, 1, true) end
    GameTooltip:Show()
end

local function MakeRow(list)
    local f = CreateFrame("Frame", nil, list)
    f:EnableMouse(true)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.right = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.right:SetPoint("RIGHT", -7, 0)
    f.right:SetJustifyH("RIGHT")
    for _, fs in ipairs({ f.text, f.sub, f.right }) do
        ns.Skin.Font(fs)
        if fs ~= f.right then fs:SetJustifyH("LEFT") end
        fs.font = { fs:GetFont() }
    end
    if f.sub.SetWordWrap then f.sub:SetWordWrap(false) end
    f:SetScript("OnEnter", ns.Safe(ShowTip))
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return f
end

local function Size(fs, add)
    local file, size, flags = fs.font[1], tonumber(fs.font[2]) or 12, fs.font[3]
    if file then fs:SetFont(file, size + add, flags) end
end

-- Puts one row's data (see DrawHistory) in a pooled frame.
local function FillRow(f, r)
    local head, enchant, note = r.kind == "head", r.kind == "enchant", r.kind == "note"
    f.row = r
    Size(f.text, enchant and 1 or 0)
    Size(f.right, head and 2 or 0)
    f.right:SetText(r.right or "")
    f.icon:Hide()
    f.sub:Hide()
    f.text:ClearAllPoints()
    f.text:SetTextColor(1, 1, 1)
    if f.text.SetWordWrap then f.text:SetWordWrap(note) end
    if f.text.SetMaxLines then f.text:SetMaxLines(note and NOTE_LINES or 1) end
    if note then
        f.text:SetPoint("TOPLEFT", 8, -2)
        f.text:SetPoint("BOTTOMRIGHT", -7, 1)
        f.text:SetText(r.text)
        return
    end
    local x = 8
    if enchant or r.kind == "item" then
        local icon, name, cr, cg, cb
        if r.it then icon, name, cr, cg, cb = Look(r.it) end
        local size = enchant and 26 or 16
        f.icon:ClearAllPoints()
        f.icon:SetPoint("LEFT", 8, 0)
        f.icon:SetSize(size, size)
        f.icon:SetTexture(icon or "Interface\\Icons\\Trade_Engraving")
        f.icon:Show()
        x = 8 + size + 6
        if enchant then
            f.text:SetText(r.text)
            if r.it then
                f.sub:ClearAllPoints()
                f.sub:SetPoint("BOTTOMLEFT", x, 3)
                f.sub:SetPoint("BOTTOMRIGHT", -7, 3)
                f.sub:SetText(name)
                f.sub:SetTextColor(cr, cg, cb)
                f.sub:Show()
            end
        else
            f.text:SetText("|cffffffff" .. r.n .. "|r  " .. name)
            f.text:SetTextColor(cr, cg, cb)
        end
    else
        f.text:SetText(r.text)
    end
    if enchant and r.it then   -- two lines: the item's name is under it
        f.text:SetPoint("TOPLEFT", x, -3)
        f.text:SetPoint("TOPRIGHT", -7, -3)
    else
        f.text:SetPoint("LEFT", x, 0)
        f.text:SetPoint("RIGHT", f.right, "LEFT", -6, 0)
    end
end

-- Lays the rows out from h.offset, top down, and stops at the bottom of the
-- box. Frames are pooled: made only when more are needed, never per refresh.
local function LayoutHistory()
    local h = win and win.hist
    if not h then return end
    local rows, list = h.rows or {}, h.list
    local width, maxH = list:GetWidth() or 0, list:GetHeight() or 0
    local function Height(r)
        if HEIGHTS[r.kind] then return HEIGHTS[r.kind] end
        h.measure:SetWidth(math.max(20, width - 15))
        h.measure:SetText(r.text)
        local line = (tonumber(h.measure.font[2]) or 12) + 2
        return math.min(h.measure:GetStringHeight() or line, NOTE_LINES * line) + 5
    end
    -- The furthest it scrolls: the last row sits at the bottom.
    local far, room = #rows, maxH
    while far > 0 do
        room = room - Height(rows[far])
        if room < 0 then break end
        far = far - 1
    end
    h.far = math.min(far, math.max(0, #rows - 1))
    h.offset = math.max(0, math.min(h.offset or 0, h.far))
    local used, cards, y, i, card = 0, 0, 0, h.offset + 1, nil
    while rows[i] do
        local r = rows[i]
        local hgt = Height(r)
        if r.kind == "gap" then
            card = nil
            if y > 0 then y = y + hgt end
        else
            if y > 0 and y + hgt > maxH then break end   -- doesn't fit: the wheel brings it up
            if not card then   -- a faint panel behind this job's rows
                cards = cards + 1
                card = h.cards[cards]
                if not card then
                    card = list:CreateTexture(nil, "BACKGROUND")
                    card:SetTexture(WHITE)
                    card:SetVertexColor(1, 1, 1, 0.06)
                    h.cards[cards] = card
                end
                card:ClearAllPoints()
                card:SetPoint("TOPLEFT", 0, -y)
                card:SetPoint("TOPRIGHT", 0, -y)
                card.top = y
                card:Show()
            end
            used = used + 1
            local f = h.pool[used]
            if not f then
                f = MakeRow(list)
                h.pool[used] = f
            end
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", 0, -y)
            f:SetPoint("TOPRIGHT", 0, -y)
            f:SetHeight(hgt)
            FillRow(f, r)
            f:Show()
            y = y + hgt
            card:SetHeight(y - card.top)
            if GameTooltip:IsShown() and GameTooltip:IsOwned(f) then ShowTip(f) end   -- it changed under your mouse
        end
        i = i + 1
    end
    for n = used + 1, #h.pool do h.pool[n]:Hide() end
    for n = cards + 1, #h.cards do h.cards[n]:Hide() end
    h.more:SetShown(rows[i] ~= nil)
end

-- Icons, names and colours the game was still loading: drawn once they're in.
local soon = false
ns.On("GET_ITEM_INFO_RECEIVED", function(_, id, ok)
    if ns.API.IsSecret(id) or not id or not waiting[id] then return end
    waiting[id] = nil
    if ok == false or soon then return end
    soon = true
    C_Timer.After(0.2, ns.Safe(function()
        soon = false
        if not (win and win.hist) then return end
        if win.hist:IsVisible() then LayoutHistory() else win.hist.sig = nil end   -- hidden: drawn afresh when it's back
    end))
end)

-- One finished job as rows: adds them with Row{}.
local function JobRows(job, Row, When, Money)
    local got, gave, enchants, handed, notes, recipes = 0, 0, {}, {}, {}, {}
    local mats, order, byId = {}, {}, {}
    local trades, withSpent, unknown = 0, 0, false
    -- One entry per item, whether it was saved as a link or a plain name.
    local function Mat(s)
        local it = ParseItem(s)
        if not it.name and it.link then it.name = ns.API.ItemDetails(it.link).name end
        if not it.name then unknown = true end   -- it may be one of the plain names too
        local key = it.id and byId[it.id] or it.name or ("id:" .. (it.id or 0))
        if it.id then byId[it.id] = key end
        local m = mats[key]
        if not m then
            m = { it = it, got = 0, used = 0, back = 0 }
            mats[key] = m
            order[#order + 1] = m
        elseif it.link and not (m.it.link and m.it.name) then
            m.it = it   -- the link has the icon and tooltip
        end
        return m, it.n
    end
    local function Each(list, fn)
        for _, s in ipairs(type(list) == "table" and list or {}) do
            if type(s) == "string" then fn(s) end
        end
    end
    for _, ev in ipairs(job.evs) do
        local e = ev.e
        if ev.old then
            trades = trades + 1
            got, gave = got + ev.got, gave + ev.gave
            notes[#notes + 1] = ev.old
            unknown = true   -- what changed hands in it isn't known
        elseif e.recipes then
            recipes[#recipes + 1] = Plain(e.recipes)
        else
            trades = trades + 1
            local g = type(e.raw.got) == "table" and e.raw.got or {}
            local v = type(e.raw.gave) == "table" and e.raw.gave or {}
            got, gave = got + (tonumber(g.gold) or 0), gave + (tonumber(v.gold) or 0)
            Each(g.items, function(s)
                if s == "an item" then unknown = true end   -- Ledger.lua: it hadn't loaded
                local m, n = Mat(s)
                m.got = m.got + n
            end)
            if type(v.enchant) == "string" then
                enchants[#enchants + 1] = { v.enchant, type(v.on) == "string" and ParseItem(v.on) or nil }
                if type(v.spent) == "table" then withSpent = withSpent + 1 end
            end
            Each(v.spent, function(s)
                local m, n = Mat(s)
                m.used = m.used + n
            end)
            Each(v.items, function(s) handed[#handed + 1] = s end)
        end
    end
    -- What you handed over: some of theirs back, or your own.
    local yours = {}
    for _, s in ipairs(handed) do
        local it = ParseItem(s)
        local m = it.name and mats[it.name]
        if m and m.got > 0 then
            local back = math.min(it.n, m.got - m.back)
            m.back, it.n = m.back + back, it.n - back
        end
        if it.n > 0 then yours[#yours + 1] = it end
    end
    -- What's left over is only claimed when every enchant recorded its mats
    -- and every item they gave is known: a guess would overstate it.
    local complete = #enchants > 0 and withSpent >= #enchants
    local sure = complete and not unknown

    local when = When(job.first)
    local right
    if got > 0 or gave > 0 then
        right = Money(got, gave)
    elseif #enchants > 0 and #notes == 0 and time() - job.last > JOB_GAP then
        right = GREY .. "no gold|r"
    end
    Row({ kind = "head", text = GREY .. when .. "|r", right = right, tip = trades > 1
        and { trades .. " trades, the last at " .. date("%H:%M", job.last) .. ". Trades less than 10 minutes apart are one job." } or nil })
    for _, en in ipairs(enchants) do
        Row({ kind = "enchant", text = Plain(en[1]), it = en[2], tip = { "You put " .. Plain(en[1]) .. " on it." } })
    end

    local theirs, extra, spare, spares, back, usedAny = {}, {}, 0, 0, 0, false
    for _, m in ipairs(order) do
        if m.used > 0 then usedAny = true end
        if m.got > 0 then theirs[#theirs + 1] = m else extra[#extra + 1] = m end
    end
    for _, m in ipairs(theirs) do
        m.left = math.max(0, m.got - m.used - m.back)
        if m.left > 0 then spare, spares = spare + m.left, spares + 1 end
        back = back + m.back
    end
    if #theirs > 0 then
        local verdict, tip
        if sure and spare > 0 then
            verdict = GOLD .. spare .. " left over|r"
            tip = "Theirs: your enchants didn't use " .. (spares > 1 and "them" or "it") .. " and you didn't hand " .. (spares > 1 and "them" or "it") .. " back."
        elseif sure then
            verdict = GREEN .. (back > 0 and "nothing left over" or "all used") .. "|r"
            tip = back > 0 and "Used on your enchants or handed back." or "Your enchants used everything they gave."
        elseif usedAny then
            verdict = GREY .. "can't tell what's left|r"
            tip = unknown and "One of the items here wasn't recorded by name."
                or "Not every enchant here recorded the mats it used."
        end
        Row({ kind = "label", text = GREY .. "They gave|r", right = verdict, tip = tip and { tip } or nil })
    end
    for _, m in ipairs(theirs) do
        local tip = { "They gave " .. m.got .. "." }
        if m.used > 0 or complete then
            tip[#tip + 1] = "Your enchants used " .. (complete and "" or "at least ") .. m.used .. "."
        end
        if m.back > 0 then tip[#tip + 1] = "You gave back " .. m.back .. "." end
        local word
        if sure and m.left > 0 then
            word = GOLD .. m.left .. " left over|r"
        elseif sure and m.used > m.got then
            word = RED .. (m.used - m.got) .. " of yours|r"
            tip[#tip + 1] = "The other " .. (m.used - m.got) .. " weren't in this job's trades, so likely yours."
        elseif m.back > 0 then
            word = GREY .. m.back .. " given back|r"
        end
        Row({ kind = "item", it = m.it, n = m.got, right = word, tip = tip })
    end
    if #extra > 0 then
        Row({ kind = "label", text = GREY .. (sure and "Your mats" or "Also used") .. "|r",
            tip = { sure and "Your enchants used these and they weren't in this job's trades, so likely yours."
                or "Your enchants used these; whose they were isn't certain." } })
        for _, m in ipairs(extra) do
            Row({ kind = "item", it = m.it, n = m.used, tip = { "Your enchants used " .. (complete and "" or "at least ") .. m.used .. "." } })
        end
    end
    if #yours > 0 then
        Row({ kind = "label", text = GREY .. "You gave|r" })
        for _, it in ipairs(yours) do
            Row({ kind = "item", it = it, n = it.n, tip = { "You gave them " .. it.n .. "." } })
        end
    end
    for _, o in ipairs(notes) do
        Row({ kind = "note", text = GREY .. o .. "|r", tip = { o, "From before trades were listed here: item names weren't kept." } })
    end
    if #recipes > 0 then
        local text = "Recipes sent: " .. table.concat(recipes, ", ")
        Row({ kind = "note", text = GREY .. text .. "|r", tip = { text } })
    end
end

-- A trade from before the ledger, from its Requests note: the text ("got 5g,
-- 2 items", not "5g 0s 0c") and the gold each way.
local function OldTrade(note, Gold)
    local got, gave = 0, 0
    local function Coins(word, copper)
        if word == "got" then got = got + copper elseif word == "gave" then gave = gave + copper end
        return (word ~= "" and (word .. " ") or "") .. Plain(Gold(copper))
    end
    local function N(v) return tonumber((tostring(v):gsub(",", ""))) or 0 end
    local what = Plain(note):gsub("^%(trade completed:?%s*", ""):gsub("%)$", "")
    what = what:gsub("(%a*)%s*([%d,]+)g (%d+)s (%d+)c", function(word, g, s, c)
        return Coins(word, N(g) * 10000 + N(s) * 100 + N(c))
    end)
    what = what:gsub("(%a*)%s*(%d+)s (%d+)c", function(word, s, c) return Coins(word, N(s) * 100 + N(c)) end)
    what = what:gsub("(%a*)%s+(%d+)c%f[%A]", function(word, c) return Coins(word, N(c)) end)
    return what ~= "" and what or "traded", got, gave
end

DrawHistory = function()
    local h = win.hist
    if not h then return end
    if not selected or selected == PARTY then
        h.head:SetText("Trades")
        h.gold:SetText("")
        h.total:SetText("|cff888888Pick someone to see your trades with them.|r")
        h.who, h.sig, h.rows, h.offset = nil, nil, {}, 0
        LayoutHistory()
        return
    end
    local Gold = ns.LedgerGold or function(c) return tostring(c) .. "c" end
    -- "+5g" in green, "-1g" in red, or both.
    local function Money(got, gave)
        local bits = {}
        if got > 0 then bits[#bits + 1] = GREEN .. "+" .. Plain(Gold(got)) .. "|r" end
        if gave > 0 then bits[#bits + 1] = RED .. "-" .. Plain(Gold(gave)) .. "|r" end
        return table.concat(bits, "  ")
    end
    local today, yesterday = date("%Y%m%d"), date("%Y%m%d", time() - 86400)
    local function When(t)
        if t <= 0 then return "Earlier" end
        local day = date("%Y%m%d", t)
        return (day == today and "Today" or day == yesterday and "Yesterday" or date("%d %b", t)) .. date(" %H:%M", t)
    end
    local evs, tradeTimes = {}, {}
    local trades, enchants, recipes = 0, 0, 0
    for _, e in ipairs(ns.LedgerFor and ns.LedgerFor(selected) or {}) do
        evs[#evs + 1] = { t = e.t, e = e }
        if e.recipes then
            recipes = recipes + 1 + select(2, e.recipes:gsub(", ", ""))
        else
            trades = trades + 1
            tradeTimes[#tradeTimes + 1] = e.t
            if type(e.raw.gave) == "table" and type(e.raw.gave.enchant) == "string" then enchants = enchants + 1 end
        end
    end
    for _, m in ipairs(ns.TradeRequestLines and ns.TradeRequestLines(selected) or {}) do
        if type(m) == "table" and type(m[2]) == "string" and m[2]:find("trade completed", 1, true) then
            local t = tonumber(m[1]) or 0
            local logged = false   -- the trade list has this one (same moment)
            for _, tt in ipairs(tradeTimes) do if math.abs(tt - t) <= 10 then logged = true; break end end
            if not logged then
                local what, got, gave = OldTrade(m[2], Gold)
                evs[#evs + 1] = { t = t, old = what, got = got, gave = gave }
                trades = trades + 1
            end
        end
    end
    -- Into jobs: oldest first, a new job after a gap of JOB_GAP.
    table.sort(evs, function(a, b) return a.t < b.t end)
    local jobs, cur = {}, nil
    local got, gave, paid = 0, 0, 0   -- paid: jobs with gold in them
    for _, ev in ipairs(evs) do
        if not cur or ev.t - cur.last > JOB_GAP then
            cur = { first = ev.t, last = ev.t, evs = {} }
            jobs[#jobs + 1] = cur
        end
        cur.last = ev.t
        cur.evs[#cur.evs + 1] = ev
        local raw = ev.e and ev.e.raw
        local g = ev.got or (raw and type(raw.got) == "table" and tonumber(raw.got.gold)) or 0
        local v = ev.gave or (raw and type(raw.gave) == "table" and tonumber(raw.gave.gold)) or 0
        got, gave = got + g, gave + v
        if g + v > 0 and not cur.paid then cur.paid, paid = true, paid + 1 end
    end
    local rows, parts = {}, { selected }
    local function Row(r)
        rows[#rows + 1] = r
        parts[#parts + 1] = table.concat({ r.kind, r.text or "", r.right or "", r.n or "",
            r.it and (r.it.link or r.it.name) or "", table.concat(r.tip or {}, "\002") }, "\003")
    end
    for j = #jobs, 1, -1 do   -- newest job first
        if j < #jobs then Row({ kind = "gap" }) end
        JobRows(jobs[j], Row, When, Money)
    end
    local function Count(n, word) return n .. " " .. word .. (n > 1 and "s" or "") end
    local bits = {}
    if trades > 0 then bits[#bits + 1] = Count(trades, "trade") end
    if enchants > 0 then bits[#bits + 1] = Count(enchants, "enchant") end
    if recipes > 0 then bits[#bits + 1] = Count(recipes, "recipe") .. " sent" end
    h.head:SetText(FullName(selected))
    h.gold:SetText(paid > 1 and (GREY .. "in all|r  " .. Money(got, gave)) or "")   -- with one, its card says it
    h.total:SetText("|cff888888" .. (#bits > 0 and table.concat(bits, " · ") or "No trades yet.") .. "|r")
    local sig = table.concat(parts, "\001") .. "\001" .. math.floor(h.list:GetHeight() or 0) .. "x" .. math.floor(h.list:GetWidth() or 0)
    if sig == h.sig then return end
    if h.who ~= selected then h.offset = 0 end   -- someone else: back to the top
    h.who, h.sig, h.rows = selected, sig, rows
    LayoutHistory()
end

-- The tab's frame, made once in Build.
BuildHistory = function(parent)
    local hist = CreateFrame("Frame", nil, parent)
    hist:SetAllPoints(parent)
    hist.gold = hist:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    hist.gold:SetPoint("TOPRIGHT", -8, -6)
    hist.head = hist:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    hist.head:SetPoint("TOPLEFT", 8, -6)
    hist.head:SetPoint("TOPRIGHT", hist.gold, "TOPLEFT", -6, 0)
    hist.head:SetJustifyH("LEFT")
    if hist.head.SetWordWrap then hist.head:SetWordWrap(false) end
    hist.total = hist:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hist.total:SetPoint("TOPLEFT", hist.head, "BOTTOMLEFT", 0, -3)
    hist.total:SetJustifyH("LEFT")
    hist.more = hist:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hist.more:SetPoint("BOTTOM", 0, 3)
    hist.more:SetText("|cff888888Scroll for more|r")
    hist.measure = hist:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")   -- never shown: a note's height
    hist.measure:Hide()
    for _, fs in ipairs({ hist.gold, hist.head, hist.total, hist.more, hist.measure }) do ns.Skin.Font(fs) end
    hist.measure.font = { hist.measure:GetFont() }
    hist.list = CreateFrame("Frame", nil, hist)
    hist.list:SetPoint("TOPLEFT", 6, -40)
    hist.list:SetPoint("BOTTOMRIGHT", -6, 17)
    hist.pool, hist.cards, hist.rows = {}, {}, {}
    hist.offset = 0
    -- The mouse wheel scrolls it a row at a time.
    hist:EnableMouseWheel(true)
    hist:SetScript("OnMouseWheel", ns.Safe(function(self, delta)
        local step = delta > 0 and -1 or 1
        local o = (self.offset or 0) + step
        local top = self.rows[o + 1]
        if top and top.kind == "gap" then o = o + step end   -- nothing to see on top: one more
        self.offset = math.max(0, math.min(self.far or 0, o))
        LayoutHistory()
    end))
    hist:Hide()
    return hist
end
end -- do (Trades tab)

-- The tabs at the bottom right: one of them shows, the other is hidden.
-- (An older version could save "group" here; that reads as Recipes.)
local TABS = { "recipes", "trades" }
local function CurrentTab()
    return Settings().chatsTab == "trades" and "trades" or "recipes"
end

local function DrawTabs()
    local tab = CurrentTab()
    for _, key in ipairs(TABS) do
        ns.Skin.SetSelected(win.tabs[key], key == tab)
        win.tabFrames[key]:SetShown(key == tab)
    end
    if tab == "trades" then DrawHistory() end
end

-- Puts the Recipe sender in its tab, for whoever is picked. While another
-- tab shows it's only hidden with its parent, so it still follows who you pick.
local function EmbedSender()
    if win:IsShown() and not win.compact and ns.RecipeSenderEmbed then
        ns.RecipeSenderEmbed(win.senderHost, selected)
    end
end

-- Shows one of the tabs (a tab click, or Trade.lua before it opens the
-- Recipe sender on someone).
function ns.ChatsShowTab(key)
    if not ns.db then return end
    Settings().chatsTab = key ~= "recipes" and key or nil
    if not win or not win:IsShown() or win.compact then return end
    DrawTabs()
    if CurrentTab() ~= "recipes" then return end
    if ns.RecipeSenderWith and ns.RecipeSenderWith(win.senderHost) then
        ns.OpenRecipeBasket(nil, win.senderHost, true)   -- drawn afresh, still for whoever To: says
    else
        EmbedSender()
    end
end

Refresh = function()
    if not win or not win:IsShown() or not ns.db then return end
    if selected and selected ~= PARTY then
        local c = Convo(selected)
        if c then c.n = nil end
    elseif selected == PARTY then
        partyUnread = 0
    end
    DrawList()
    DrawHeader()
    DrawButtons()
    DrawMessages()
    if not win.compact then
        DrawGroup()   -- also keeps Trade.lua's list of who's in your group fresh (To:, the right-click menu)
        DrawTabs()
    end
    DrawBoard()
    -- Toolbar and the working timer in the title.
    local st = ns.GphState and ns.GphState()
    win.work:SetText(st and "Clock out" or "Clock in")
    local invite, decline, blocked
    if ns.TradeAutoState then invite, decline, blocked = ns.TradeAutoState() end
    -- One short line; its tooltip has all of it.
    local auto
    if not st then auto = "|cff888888Off the clock|r"
    elseif not st.running then auto = "|cffffd100On break|r"
    elseif blocked then auto = "|cffff9955Auto-invite blocked|r"
    elseif ns.GphAutoOff and ns.GphAutoOff() then auto = "|cff888888Working|r"   -- the Auto button says it
    elseif invite and not decline then auto = "|cff888888Invite only|r"
    elseif decline and not invite then auto = "|cff888888Decline only|r"
    else auto = "|cff888888Working|r" end
    if not st and ns.CrewTalkSharing and ns.CrewTalkSharing() then
        -- Compact has no room for both; the Clock in button says the other half.
        auto = (win.compact and "" or auto .. "   ") .. "|cffffbd59Crew text on|r"
    end
    win.auto:SetText(auto)
    local age = ns.AHPricesAge and ns.AHPricesAge()
    win.ahAge:SetText(age and ((age.old and "|cffff9955" or "|cff888888")
        .. (win.compact and "AH: " or "AH prices: ") .. (win.compact and age.off and "off" or age.text) .. "|r") or "")
    if win.DrawParts then win.DrawParts() end
    if win.enchBtn then win.enchBtn.Draw(true) end
    if win.autoBtn then win.autoBtn.Draw() end
    if win.inviter then win.inviter.Draw() end
    if win.pause and ns.RefreshBreakButton then ns.RefreshBreakButton(win.pause) end
    if win.TitleText then
        local t = ns.TradeTitle and ns.TradeTitle()
        win.TitleText:SetText(t and ("Conversations  " .. t) or "Conversations")
    end
end

-- Shows `key` (a name or PARTY). The Recipe sender, when it's open with
-- this window, follows (it says who it's sending to).
local function Select(key, focus)
    if key ~= selected then shownSig = nil end
    selected = key
    if key and ns.RecipeSenderWith and ns.RecipeSenderWith(win.senderHost) and ns.OpenRecipeBasket then   -- Party: sends to party chat
        ns.OpenRecipeBasket(key, win.senderHost, true)
    end
    Refresh()
    if ns.RefreshTradePanel then ns.RefreshTradePanel() end
    if focus and key then win.edit:SetFocus() end
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
-- A message button clicked to edit (Shift: its message goes in the reply
-- box, nothing is sent) or to reword (right: Settings). True when the click
-- was one of those, so the caller sends nothing. Trade has no message.
local function EditClick(key, name, button)
    if key == "inv" then return button == "RightButton" end
    if button == "RightButton" then
        GameTooltip:Hide()
        if ns.ShowTradeSettings then ns.ShowTradeSettings("messages") end
        return true
    end
    if not (IsShiftKeyDown and IsShiftKeyDown()) then return false end
    local text
    if name == PARTY then text = PartyText(key)
    else text = ns.TradeActionText and ns.TradeActionText(key, name) end
    if not text then
        ns.Print("that button has no message to edit yet. Right-click it to write one.")
    elseif #text > 255 then
        ns.Print("that message is too long for the reply box. Right-click the button to shorten it.")
    else
        if name ~= selected then Select(name) end
        win.edit:SetText(text)
        win.edit:SetFocus()
        win.thanksFor = key == "thanks" and name or nil   -- Send: that was their thank-you
    end
    return true
end
-- The tooltip for one: what it sends, then those two clicks.
local function MessageTip(key, tip)
    if key == "inv" or type(tip) ~= "string" then return tip end
    return (tip:gsub("\n%(Change it in Settings%.%)$", "")) .. "\n\nShift-click: put the message in the reply box to edit first, replacing what's there"
        .. (key == "thanks" and " (sending it counts as their thank-you, but doesn't finish them)" or "") .. ". Right-click: change the wording for good."
end

local function Tip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        local t = type(text) == "function" and text(self) or text
        if not t then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if title then GameTooltip:AddLine(title, 1, 0.82, 0) end
        GameTooltip:AddLine(t, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Btn(parent, text, w, h, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, h or 22)
    if b.SetNormalFontObject then
        b:SetNormalFontObject("GameFontHighlight")
        if b.SetHighlightFontObject then b:SetHighlightFontObject("GameFontHighlight") end
        if b.SetDisabledFontObject then b:SetDisabledFontObject("GameFontDisable") end
    end
    b:SetText(text)
    b:SetScript("OnClick", ns.Safe(onClick))
    ns.Skin.Button(b)
    return b
end

-- Alt-click on a name anywhere in Conversations (except a Board post,
-- which only loses the post): forget the conversation and take them off
-- Requests and the Board too, or they'd just come back.
local pendingForget, pendingForgetAt
local function RemovePerson(name)
    if type(name) ~= "string" or name == "" or name == PARTY then return end
    local log = Log()
    -- Someone already in the Archive is forgotten for good; anyone else
    -- (whatever list you're looking at) moves to the Archive first.
    local archived = log and type(log[name]) == "table" and log[name].arch ~= nil
    if archived then
        -- Forgetting is for good: a second Alt-click within 3 seconds.
        if pendingForget ~= name or GetTime() - (pendingForgetAt or 0) > 3 then
            pendingForget, pendingForgetAt = name, GetTime()
            ns.Print("Alt-click " .. Short(name) .. " again to forget them for good: their chat and their trades list.")
            return
        end
        pendingForget = nil
        log[name] = nil   -- already archived: Alt-click forgets them for good
        if ns.LedgerForget then ns.LedgerForget(name) end
    elseif log and not Keeping() then
        log[name] = nil   -- not keeping chats: nothing to archive
    elseif ns.ChatsArchive then
        ns.ChatsArchive(name)   -- kept, with the whole chat, under Archive
    end
    if ns.TradeAction and ns.TradeAction("remove", name) then ns.TradeRun("remove", name) end
    if ns.TradeBoardRemove then ns.TradeBoardRemove(name) end
    if selected == name then selected = nil; shownSig = nil end
    Refresh()
end

-- /commands typed in the reply box: chat ones (/s, /p, /ra, /g, /w Name
-- ...), any game or addon slash command (/pt ty, /reload, /invite, /who...)
-- and emotes (/dance). Casting, targeting and using items (/cast, /target,
-- /use) are blocked for addons by the game: those need the game's chat box.
local CHAT_TYPES = { s = "SAY", say = "SAY", y = "YELL", yell = "YELL", p = "PARTY", party = "PARTY",
    e = "EMOTE", em = "EMOTE", me = "EMOTE", emote = "EMOTE", o = "OFFICER", officer = "OFFICER", rw = "RAID_WARNING",
    ra = "RAID", raid = "RAID", g = "GUILD", guild = "GUILD" }
local TELL = { w = true, whisper = true, t = true, tell = true }
local function RunSlash(text)
    local cmd, rest = text:match("^/(%S+)%s*(.-)%s*$")
    if not cmd then
        ns.Print("that isn't a command: type it right after the / (like /p hello), or leave the / off to whisper.")
        return false
    end
    local want = "/" .. cmd:lower()
    local chatType = CHAT_TYPES[cmd:lower()]
    if chatType then
        if rest == "" then ns.Print("type " .. want .. " and then your message.") return false end
        local ok, err = pcall(ns.API.SendChat, rest, chatType)
        if not ok then ns.Print("couldn't send that: " .. tostring(err)) end
        return ok
    end
    if TELL[cmd:lower()] then
        local who, msg = rest:match("^(%S+)%s+(.+)$")
        if not who then ns.Print("type " .. want .. " Name message.") return false end
        local ok, err = pcall(ns.API.SendChat, msg, "WHISPER", nil, who)
        if not ok then ns.Print("couldn't send that: " .. tostring(err)) end
        return ok
    end
    -- Secure commands (cast, target, use items...) are the game's alone: calling
    -- them from an addon gets it blocked, so never even try.
    local secure = _G.SecureCmdList
    local okSec, isSecure = pcall(_G.IsSecureCmd or function() return false end, want)
    if okSec and isSecure then
        ns.Print(want .. " only works from the game's own chat box (casting, targeting and using items are blocked for addons).")
        return false
    end
    -- Any registered slash command: the game's own and every addon's.
    for key, fn in pairs(SlashCmdList or {}) do
        if type(key) == "string" and type(fn) == "function" and not (type(secure) == "table" and secure[key]) then
            for i = 1, 20 do
                local s = _G["SLASH_" .. key .. i]
                if type(s) ~= "string" then break end
                if s:lower() == want then
                    local ok, err = pcall(fn, rest, win.edit)
                    if not ok then ns.Print(want .. " didn't work from here: " .. tostring(err)) end
                    return true
                end
            end
        end
    end
    -- Emotes.
    local DoEmote = _G.DoEmote
    if DoEmote then
        for i = 1, 800 do
            local token = _G["EMOTE" .. i .. "_TOKEN"]
            if type(token) == "string" then
                for j = 1, 10 do
                    local c = _G["EMOTE" .. i .. "_CMD" .. j]
                    if type(c) ~= "string" then break end
                    if c:lower() == want then
                        pcall(DoEmote, token, rest ~= "" and rest or nil)
                        return true
                    end
                end
            end
        end
    end
    ns.Print("this box doesn't know " .. want .. ": try the game's own chat box.")
    return false
end

local function Send()
    local text = strtrim(win.edit:GetText() or "")
    if text == "" then
        win.edit:ClearFocus()
        return
    end
    if text:sub(1, 1) == "/" then
        if RunSlash(text) then
            win.edit:SetText("")
            win.edit:ClearFocus()
        end
        return
    end
    local ok, err
    if selected == PARTY then
        if not ns.API.InGroup() then
            ns.Print("you're not in a group, so there's no party to talk to.")
            return
        end
        ok, err = pcall(ns.API.SendChat, text, ns.API.InRaid() and "RAID" or "PARTY")
    elseif selected then
        ok, err = pcall(ns.API.SendChat, text, "WHISPER", nil, selected)
    else
        ns.Print("pick someone on the left first.")
        return
    end
    if not ok then
        ns.Print("couldn't send that: " .. tostring(err))
        return
    end
    if win.thanksFor and win.thanksFor == selected and ns.TradeThanked then ns.TradeThanked(selected) end
    win.edit:SetText("")
    win.edit:ClearFocus()   -- your keys go back to the game
end

-- A canned message posted to party or raid chat, from a click with Party
-- picked. The whole group reads it, so a second click within 10 seconds
-- is ignored.
local PARTY_GAP = 10
local function RunPartyButton(b, button)
    local key = b.def.key
    if not PARTY_SAYS[key] or EditClick(key, PARTY, button) then return end
    local text = PartyText(key)
    if not text or not ns.API.InGroup() then return end
    local guard, now = "party:" .. key, GetTime()
    if lastClick[guard] and now - lastClick[guard] < PARTY_GAP then return end
    GameTooltip:Hide()
    local ok, err = pcall(ns.API.SendChat, text, ns.API.InRaid() and "RAID" or "PARTY")
    if not ok then
        ns.Print("couldn't send that: " .. tostring(err))
        return
    end
    lastClick[guard] = now
    RefreshSoon()
end

local function RunButton(b, button)
    if not selected then return end
    if selected == PARTY then RunPartyButton(b, button) return end
    local key = ButtonAction(b)
    if EditClick(key, selected, button) then return end
    local guard = key .. ":" .. selected
    local now = GetTime()
    if lastClick[guard] and now - lastClick[guard] < CLICK_GAP then return end
    lastClick[guard] = now
    -- No quick reply set: Got you would open a whisper box; this window
    -- has its own, so it just gets your keys.
    if key == "gotyou" and ns.TradeSettings and strtrim(ns.TradeSettings().reply or "") == "" then
        win.edit:SetFocus()
        return
    end
    ns.TradeRun(key, selected)
    RefreshSoon()
end

local function SavePos(self)
    local point, _, relPoint, x, y = self:GetPoint()
    Settings().chatsWindow = { point, relPoint, x, y }
end

-- How the Board's rows look: the whole post on tall rows, or slim ones.
local function StyleBoard(slim)
    local board = win.board
    if board.slim == slim then return end
    board.slim = slim
    local h = slim and BOARD_SLIM_H or BOARD_ROW_H
    for i, row in ipairs(board.rows) do
        row:ClearAllPoints()
        row:SetHeight(h)
        row:SetPoint("TOPLEFT", 0, -20 - (i - 1) * h)
        row:SetPoint("TOPRIGHT", 0, -20 - (i - 1) * h)
        local prev
        for _, b in ipairs(row.acts) do
            b:ClearAllPoints()
            if prev then b:SetPoint("RIGHT", prev, "LEFT", -3, 0)
            elseif slim then b:SetPoint("RIGHT", -3, 0)
            else b:SetPoint("TOPRIGHT", -3, -4) end
            prev = b
        end
        for _, fs in ipairs({ row.name, row.age, row.text }) do fs:ClearAllPoints() end
        row.age:SetPoint("TOPRIGHT", prev, "TOPLEFT", -4, slim and 6 or -5)
        row.name:SetPoint("TOPLEFT", 6, slim and -3 or -8)
        row.name:SetPoint("RIGHT", row.age, "LEFT", -4, 0)
        if slim then
            row.text:SetPoint("BOTTOMLEFT", 6, 3)
            row.text:SetPoint("RIGHT", prev, "LEFT", -4, 0)
            row.text:SetHeight(14)
        else
            row.text:SetPoint("TOPLEFT", 6, -29)
            row.text:SetPoint("TOPRIGHT", -6, -29)
            row.text:SetHeight(26)   -- two lines; the tooltip has a longer post
        end
        if row.text.SetWordWrap then row.text:SetWordWrap(not slim) end
        if row.text.SetMaxLines then row.text:SetMaxLines(slim and 1 or 2) end
    end
    board.drawn = nil
end

-- The right column (Full): the Board and the group share what's above the
-- tabs, half each. It goes by the window's height only, never by who's in your
-- group, so nothing moves while you work. The group always has room for a full
-- party; Board posts turn slim when two tall ones don't fit.
local function LayoutRight()
    if win.compact ~= false then return end
    local above = win:GetHeight() - 62 - (PANEL_H + TAB_H + 10)   -- 62: the toolbar and the bottom edge (basketArea)
    local least, most = 24 + 4 * GROUP_STEP, 24 + GROUP_ROWS * GROUP_STEP
    local h = math.max(least, math.min(most, math.floor((above - 6) / 2)))
    win.group:SetHeight(h)
    win.group.fit = math.floor((h - 24) / GROUP_STEP)
    local space = above - 6 - h - 22 + 0.5   -- the Board's rows; the half pixel covers rounding
    local slim = space < 2 * BOARD_ROW_H
    StyleBoard(slim)
    win.board.fit = math.max(1, math.min(BOARD_ROWS, math.floor(space / (slim and BOARD_SLIM_H or BOARD_ROW_H))))
    win.board.drawn = nil
end

-- Where the Board sits: on top of the group in the right column (Full), or
-- under the people list (Compact).
local function LayoutBoard(compact)
    local board = win.board
    board:ClearAllPoints()
    if compact then
        board:SetPoint("TOPLEFT", win.listArea, "BOTTOMLEFT", 0, -16)
        board:SetSize(LIST_W, 20 + 2 * BOARD_SLIM_H)
        StyleBoard(true)
    else
        board:SetPoint("TOPLEFT", win.basketArea, "TOPLEFT", 0, 0)
        board:SetPoint("BOTTOMRIGHT", win.group, "TOPRIGHT", 0, 6)
    end
    board.drawn = nil
end

-- Full and compact share one window and selection, with separate saved sizes.
function ns.ChatsSetCompact(compact)
    if not ns.db then return end
    Settings().chatsCompact = compact or nil
    if not win or win.compact == compact then return end
    win.compact = compact
    win.mode:SetText(compact and "Full" or "Compact")
    if compact and ns.RecipeSenderRelease then ns.RecipeSenderRelease() end
    win.basketArea:SetShown(not compact)
    win.panel:SetShown(not compact)
    win.group:SetShown(not compact)
    -- Held by the window, not the list (that shifts for the Archive's search box).
    win.right:ClearAllPoints()
    win.right:SetPoint("TOPLEFT", win, "TOPLEFT", 16 + LIST_W, -54)
    win.right:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", compact and -16 or -320, 8)
    win.listArea:SetPoint("BOTTOMLEFT", 8, compact and (44 + 2 * BOARD_SLIM_H) or 24)   -- room for "N more" under it
    LayoutBoard(compact)
    if compact then
        ns.Skin.ResizeMode(win, 932, 420, "chatsCompactSize", 932, 480)   -- 932: the toolbar has to fit
    else
        ns.Skin.ResizeMode(win, 1060, 576, "chatsSize", 1060, 600)
        LayoutRight()   -- after the size is set
        EmbedSender()
    end
    SizeSteps()
    Refresh()
end

-- The toolbar's Enchanting button: says whether your Enchanting window is
-- open, and opens it when it isn't (only from your click). Closed is solid
-- red, and pulses for a few seconds when it closes on the clock. It keeps
-- its place and size in every state. On ns, so Build gets no extra upvalues.
function ns.CreateEnchantingButton(parent, width, height)
    local b, known, drawn, wash, edges, pulse
    local waited, pulseLeft = 0, 0
    local PULSE_FOR = 5   -- seconds, then it stays solid

    -- "open", "none" (this character has no Enchanting) or "closed"; and the
    -- open window. The skill list is only read again when `check` is set.
    local function State(check)
        local open, frame = ns.API.EnchantingOpen()
        if open then known = true; return "open", frame end
        if check and known ~= true then
            local skills = ns.API.ProfessionSkills()
            known = skills and skills[333] ~= nil   -- nil: not loaded yet, so can't tell
        end
        return known == false and "none" or "closed"
    end
    -- Is that window (partly) under this one?
    local function Covered(frame)
        local function Rect(fr)
            local l, bot, w, h = fr:GetRect()
            if not (l and bot and w and h) then return nil end
            local s = fr:GetEffectiveScale()
            return l * s, bot * s, (l + w) * s, (bot + h) * s
        end
        local l, bot, r, t = Rect(parent)
        local l2, bot2, r2, t2 = Rect(frame)
        return l and l2 and l < r2 and r > l2 and bot < t2 and t > bot2
    end
    local function Draw(check)
        local state, frame = State(check)
        -- The game window can still move just after it opens (MoveFrames.lua).
        local red = state == "closed" and known == true   -- not before the skills have loaded
        local st = red and ns.GphState and ns.GphState()
        local working = st and st.running
        local now = state .. (state == "open" and Covered(frame) and "+" or "") .. (red and "!" or "") .. (working and "*" or "")
        if now == drawn then return end
        drawn = now
        wash:SetShown(red)
        for _, side in ipairs(edges) do side:SetShown(red) end
        pulseLeft = working and PULSE_FOR or 0
        if pulse then
            if working then pulse:Play() else pulse:Stop() end
        end
        b:SetText(state == "open" and "|cff40ff40Enchanting open|r"
            or state == "none" and "|cff888888No Enchanting|r" or "Enchanting closed")
        if GameTooltip:GetOwner() == b and GameTooltip:IsShown() then b:GetScript("OnEnter")(b) end
    end

    b = Btn(parent, "Enchanting closed", width, height, function()
        local state, frame = State(true)
        if state == "open" then
            if Covered(frame) then
                ns.Print("your Enchanting window is open, behind Conversations: drag one of them aside.")
            end
        elseif state == "none" then
            ns.Print("this character doesn't have Enchanting.")
        elseif ns.API.InCombat() then
            ns.Print("the Enchanting window can't be opened from here in combat. Click again after the fight.")
        elseif not ns.API.OpenEnchanting() then
            ns.Print("the game didn't open Enchanting. Open it from your spellbook or professions window.")
        end
        Draw()
    end)
    -- Under the label, over the button's own look.
    wash = b:CreateTexture(nil, "BORDER", nil, -1)
    wash:SetTexture("Interface\\Buttons\\WHITE8x8")
    wash:SetVertexColor(0.85, 0.08, 0.05, 0.85)
    wash:SetPoint("TOPLEFT", 1, -1)
    wash:SetPoint("BOTTOMRIGHT", -1, 1)
    wash:Hide()
    edges = ns.Skin.Edge(b)
    for i, side in ipairs(edges) do
        side:SetVertexColor(1, 0.35, 0.3, 1)
        if i <= 2 then side:SetHeight(2) else side:SetWidth(2) end
        side:Hide()
    end
    if wash.CreateAnimationGroup then
        pulse = wash:CreateAnimationGroup()
        local a = pulse:CreateAnimation("Alpha")
        if a.SetFromAlpha then a:SetFromAlpha(1); a:SetToAlpha(0.35) elseif a.SetChange then a:SetChange(-0.65) end
        a:SetDuration(0.5)
        if pulse.SetLooping then pulse:SetLooping("BOUNCE") end
    end
    Tip(b, "Enchanting window", function()
        local state, frame = State()
        if state == "open" then
            return "It's open: you can put enchants on." .. (Covered(frame)
                and "\n\n|cffff9955Part of it is behind Conversations: drag one of them aside.|r" or "")
        elseif state == "none" then
            return "This character doesn't have Enchanting."
        end
        return "It's closed. Click to open it, so you can put enchants on. Doesn't work in combat."
    end)
    -- Runs only while Conversations is on screen. There's no event for every
    -- way the window can change (another profession, its overview page).
    b:SetScript("OnUpdate", ns.Safe(function(_, elapsed)
        if pulseLeft > 0 then
            pulseLeft = pulseLeft - elapsed
            if pulseLeft <= 0 and pulse then pulse:Stop() end
        end
        waited = waited + elapsed
        if waited < 0.3 then return end
        waited = 0
        Draw(known == nil)
    end))
    b.Draw = Draw
    return b
end

-- The toolbar's Auto button: switches auto-invite and auto-decline off for
-- now, without a Break (to change layers, say), and back on. Solid amber
-- while they're off; same place and size in every state.
function ns.CreateAutoButton(parent, width, height)
    local b, wash
    local function Off() return ns.GphAutoOff and ns.GphAutoOff() or false end
    -- Anything switched on in Settings? The raid offer's auto-invite has its own switch.
    local function AnyOn()
        local invite, decline = false, false
        if ns.TradeAutoState then invite, decline = ns.TradeAutoState() end
        return invite or decline or (ns.GroupAutoInvite and ns.GroupAutoInvite()) or false
    end
    -- Why there's nothing to switch off right now, or nil.
    local function Idle()
        local st = ns.GphState and ns.GphState()
        local offers = ns.GroupAutoInvite and ns.GroupAutoInvite()
            and " A yes to your raid offer still gets an invite (Settings > Raid crew)." or ""
        if not st then return "You're off the clock, so \"inv\" whispers, buyers' posts and group invites are already left alone." .. offers end
        if Off() then return nil end
        if not st.running then return "Your Break already has auto-invite and auto-decline off. They come back when you press Back." .. offers end
        if not AnyOn() then return "Auto-invite and auto-decline are switched off in Settings > Automatic and Raid crew." end
        return nil
    end
    local function Draw()
        local off = Off()
        wash:SetShown(off)
        b:SetText(off and "Auto off" or Idle() and "|cff888888Auto|r" or "|cff40ff40Auto on|r")
        if GameTooltip:GetOwner() == b and GameTooltip:IsShown() then b:GetScript("OnEnter")(b) end
    end
    b = Btn(parent, "Auto", width, height, function()
        local idle = Idle()
        if idle then
            ns.Print(idle)
        elseif ns.GphSetAutoOff then
            ns.GphSetAutoOff(not Off())
        end
        Draw()
    end)
    wash = b:CreateTexture(nil, "BORDER", nil, -1)
    wash:SetTexture("Interface\\Buttons\\WHITE8x8")
    wash:SetVertexColor(0.8, 0.42, 0, 0.9)
    wash:SetPoint("TOPLEFT", 1, -1)
    wash:SetPoint("BOTTOMRIGHT", -1, 1)
    wash:Hide()
    Tip(b, "Auto-invite and auto-decline", function()
        local idle = Idle()
        if idle then return idle end
        if Off() then
            return "Switched off: group invites get the game's normal popup, and nobody is invited for you. "
                .. "You're still clocked in.\n\nClick to turn them back on. Clocking out does that too."
        end
        return "Click to switch them off for now, to change layers for example. Do it before you ask for an invite. "
            .. "You stay clocked in, and switching sends nothing to anyone.\n\n"
            .. "Also covers the invite for a yes to your raid offer. Which ones run is in Settings > Automatic and Raid crew."
    end)
    b.Draw = Draw
    return b
end

-- The toolbar's Inviter button, beside Auto: switches inviting buyers from
-- their chat posts (AutoInvite.lua) on and off. The same setting as the
-- tick in Settings > Automatic, so it stays as you leave it.
function ns.CreateInviterButton(parent, width, height)
    local b
    local function On() return ns.AutoInvitePostsOn and ns.AutoInvitePostsOn() or false end
    -- Switched on, but not inviting right now: why. Or nil.
    local function Held()
        local st = ns.GphState and ns.GphState()
        if not st then return "It starts when you clock in." end
        if ns.GphAutoOff and ns.GphAutoOff() then return "Held by Auto off: click that button to let it run." end
        if not st.running then return "Held while you're on a Break." end
        if ns.TradeAutoState and select(3, ns.TradeAutoState()) then return "The game blocked an automatic invite, so it's stopped until you /reload." end
        if ns.API.InRaid() or ns.API.InInstance() then return "It doesn't invite while you're in a raid or a dungeon." end
        if not ns.API.CanInvite() then return "Your group is full, or you're not its leader." end
        return nil
    end
    local function Draw()
        b:SetText(not On() and "|cff888888Inviter off|r" or Held() and "|cffffd100Inviter on|r" or "|cff40ff40Inviter on|r")
        if GameTooltip:GetOwner() == b and GameTooltip:IsShown() then b:GetScript("OnEnter")(b) end
    end
    b = Btn(parent, "Inviter", width, height, function()
        ns.TradeSettings().autoInvitePosts = not On() or nil
        local held = On() and Held()
        ns.Print(On() and ("inviter on: clear enchant buyers get an invite the moment they post." .. (held and (" " .. held) or ""))
            or "inviter off: buyers' posts only go on the Board.")
        Draw()
        if ns.RefreshUI then ns.RefreshUI() end   -- the tick in Settings
    end)
    Tip(b, "Inviter", function()
        local what = "Invites people the moment they post that they want an enchant you know, or an enchanter. "
            .. "Adverts, group posts and anything unclear are left on the Board: hover a post there to see what it would do."
        if not On() then return "Switched off.\n\nClick to switch it on. " .. what end
        local held = Held()
        return (held and ("|cffffd100Switched on. " .. held .. "|r") or "Switched on.") .. "\n\n" .. what .. "\n\nClick to switch it off."
    end)
    b.Draw = Draw
    return b
end

-- The group box between the Board and the tabs, made once in Build on its
-- background `box` (filled by DrawGroup, sized by LayoutRight).
local function BuildGroup(box)
    box:EnableMouse(true)
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", ns.Safe(function(self, delta)
        local o = math.max(0, math.min(self.far or 0, (self.offset or 0) + (delta > 0 and -1 or 1)))
        if o == self.offset then return end
        self.offset = o
        GameTooltip:Hide()   -- someone else is under the mouse now
        DrawGroup()
    end))
    box:SetScript("OnLeave", ns.Safe(function() DrawGroup() end))   -- close gaps once you're done aiming
    box.head = box:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    box.head:SetPoint("TOPLEFT", 6, -5)
    ns.Skin.Font(box.head)
    -- Group buttons in the header: Leave, Book (your Enchanting link to
    -- party chat), Heads-up (once you're 4+). All only from a click.
    box.leave = Btn(box, "Leave", 46, 18, function()
        if not StaticPopup_Show then return end
        if ns.API.InCombat() then ns.Print("can't leave the group in combat.") return end
        StaticPopup_Show("POOGEYTOOLS_LEAVE")
    end)
    box.leave:SetPoint("TOPRIGHT", -4, -2)
    Tip(box.leave, "Leave group", "Leave your group: the game asks you to confirm first. Not in combat.")
    box.book = Btn(box, "Book", 42, 18, function(self)
        if not ns.API.InGroup() then return end
        GameTooltip:Hide()
        local link = ns.EnchantLink and ns.EnchantLink()
        if not link then
            ns.Print("no Enchanting link saved yet: open your Enchanting window once on this character, then press Book again.")
            return
        end
        if self.sentAt and GetTime() - self.sentAt < 10 then return end   -- no double posts
        local ok, err = pcall(ns.API.SendChat, link, ns.API.InRaid() and "RAID" or "PARTY")
        if not ok then ns.ReportError("send book: " .. tostring(err)) return end
        self.sentAt = GetTime()
    end)
    box.book:SetPoint("RIGHT", box.leave, "LEFT", -3, 0)
    Tip(box.book, "Book", "Post your Enchanting link (your book) to party chat (raid chat in a raid), so the group can browse "
        .. "your recipes. A second click within 10 seconds is ignored.")
    box.ready = Btn(box, "|cff40ff40Heads-up|r", 66, 18, function()
        GameTooltip:Hide()
        if ns.TradeSendReady then ns.TradeSendReady() end
    end)
    box.ready:SetPoint("RIGHT", box.book, "LEFT", -3, 0)
    Tip(box.ready, "Heads-up", function()
        if not ns.TradeReady then return nil end
        local _, tip = ns.TradeReady()
        return tip
    end)
    box.head:SetWidth(126)   -- up to Heads-up
    box.head:SetJustifyH("LEFT")
    if box.head.SetWordWrap then box.head:SetWordWrap(false) end
    box.empty = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    box.empty:SetPoint("TOPLEFT", 6, -26)
    box.empty:SetText("You're not in a group.")
    ns.Skin.Font(box.empty)
    box.rows = {}
    for i = 1, GROUP_ROWS do
        local row = CreateFrame("Button", nil, box)
        row:SetHeight(GROUP_STEP - 1)
        row:SetPoint("TOPLEFT", 4, -22 - (i - 1) * GROUP_STEP)
        row:SetPoint("TOPRIGHT", -4, -22 - (i - 1) * GROUP_STEP)
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
        row.bg:SetAllPoints()
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(20, 20)
        row.icon:SetPoint("LEFT", 3, 0)
        row.trade = Btn(row, "|cff4dccffTrade|r", 52, 20, function()
            if row.entry and ns.TradeWithPlayer then ns.TradeWithPlayer(row.entry.name) end
        end)
        row.trade:SetPoint("RIGHT", -3, 0)
        if row.trade.SetMotionScriptsWhileDisabled then row.trade:SetMotionScriptsWhileDisabled(true) end
        Tip(row.trade, nil, function()
            local m = row.entry
            if not m then return nil end
            if not m.online then return m.name .. " is offline." end
            return "Open a trade with " .. m.name .. " (they must be close by)."
        end)
        row.stage = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.stage:SetPoint("RIGHT", row.trade, "LEFT", -6, 0)
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
        row.name:SetPoint("RIGHT", row.stage, "LEFT", -4, 0)
        row.name:SetJustifyH("LEFT")
        if row.name.SetWordWrap then row.name:SetWordWrap(false) end
        for _, fs in ipairs({ row.name, row.stage }) do ns.Skin.Font(fs) end
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        row:SetScript("OnClick", ns.Safe(function(self, button)
            local m = self.entry
            if not m then return end
            if button == "RightButton" then
                if ns.TradeMenu then ns.TradeMenu(m.name) end
            else
                if IsAltKeyDown and IsAltKeyDown() then RemovePerson(m.name) return end
                if ns.TradeModClick and ns.TradeModClick(m.name) then return end   -- Ctrl: invite, Shift: Enchanting link
                Select(m.name, true)
            end
        end))
        row:SetScript("OnEnter", function(self)
            local m = self.entry
            if not m then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine(ns.ClassColored(ns.PlayerFullName(m.name), m.class))
            if m.level then GameTooltip:AddLine("Level " .. m.level, 0.7, 0.7, 0.7) end
            if not m.online then GameTooltip:AddLine("Offline", 0.6, 0.6, 0.6) end
            GameTooltip:AddLine("Click: open your conversation with them.", 0.5, 0.8, 1, true)
            GameTooltip:AddLine("Right-click: the menu (Trade, Send recipes, Thanks...).", 0.5, 0.8, 1, true)
            GameTooltip:AddLine("Ctrl-click: invite. Shift-click: whisper your Enchanting link. Alt-click: remove them (conversation, Requests, Board).", 0.5, 0.8, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        box.rows[i] = row
    end
end

local function Build()
    win = CreateFrame("Frame", "PoogeyToolsChatsFrame", UIParent, "BasicFrameTemplateWithInset")
    win:SetSize(1060, 600)
    win:SetFrameStrata("DIALOG")
    if win.SetToplevel then win:SetToplevel(true) end
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); SavePos(self) end)
    win:Hide()
    if win.TitleText then win.TitleText:SetText("Conversations") end
    -- Solid, so the game world never shows through (top of the background layer,
    -- inside the frame edge and title bar).
    local solid = win:CreateTexture(nil, "BACKGROUND", nil, 7)
    solid:SetTexture("Interface\\Buttons\\WHITE8x8")
    solid:SetVertexColor(ns.Skin.Color("window"))
    solid:SetPoint("TOPLEFT", 3, -22)
    solid:SetPoint("BOTTOMRIGHT", -3, 3)
    table.insert(UISpecialFrames, "PoogeyToolsChatsFrame")
    -- The X really closes (Escape only minimizes while you're clocked in).
    if win.CloseButton and win.CloseButton.HookScript then
        win.CloseButton:HookScript("PreClick", function() hideMeantAt = GetTime() end)
    end
    -- Wide enough for the list, the chat and the Recipe sender column; tall
    -- enough for two Board posts above a full party.
    ns.Skin.MakeResizable(win, 1060, 576, "chatsSize", SavePos)

    -- Minimize, next to the close X: a small bar instead (ns.MinimizeChats).
    win.minBtn = Btn(win, "_", 22, 18, function() if ns.MinimizeChats then ns.MinimizeChats() end end)
    win.minBtn:SetPoint("TOPRIGHT", -32, -2)
    Tip(win.minBtn, "Minimize", "Shrinks Conversations to a small, faint bar so you can play. You stay clocked in "
        .. "and whispers keep coming in; the bar shows unread and new Board posts. Click the bar to bring it back.")

    -- The right column: the Board, your group, then the tabs (win.panel, below).
    win.basketArea = CreateFrame("Frame", nil, win)
    win.basketArea:SetPoint("TOPRIGHT", -10, -54)
    win.basketArea:SetPoint("BOTTOMRIGHT", -10, 8)
    win.basketArea:SetWidth(300)
    win.basketArea:SetScript("OnSizeChanged", ns.Safe(function()
        if win.compact ~= false then return end   -- Compact, or still being made
        LayoutRight()
        if win:IsShown() then DrawGroup(); DrawBoard() end
    end))

    -- Toolbar across the top: the work buttons (as on the Trade board), and
    -- on the right the Trade settings this window doesn't have.
    local function TopBtn(text, w, onClick, tip)
        local b = Btn(win, text, w, 22, onClick)
        Tip(b, nil, tip)
        return b
    end
    win.work = TopBtn("Clock in", 76, function() if ns.TradeToggleWork then ns.TradeToggleWork() end end,
        function()
            return (ns.GphState and ns.GphState()) and "Clock out: ends the gold-per-hour session, stops watching chat "
                .. "and closes this window." or "Clock in: runs gold per hour, watches trade chat (the Board filter) and tracks whispers."
        end)
    win.work:SetPoint("TOPLEFT", 10, -27)
    -- Break / Back (Brb.lua): click = short break, Shift-click = long.
    if ns.CreateBreakButton then
        win.pause = ns.CreateBreakButton(win, 64, 22)
        win.pause:SetPoint("LEFT", win.work, "RIGHT", 4, 0)
    end
    win.setupBtn = TopBtn("Settings", 68, function()
        if ns.ShowTradeSettings then ns.ShowTradeSettings() end   -- the main window's Settings tab
    end, "Open Settings: your messages, breaks, Board words, automatic invites, sounds and windows.")
    win.setupBtn:SetPoint("TOPRIGHT", -34, -27)

    win.mode = TopBtn("Compact", 76, function() ns.ChatsSetCompact(not win.compact) end, function()
        return win.compact and "Full view brings back the right column: the Board, your group, Recipes and Trades."
            or "Compact view hides the right column and keeps two Board posts under the list. Your chat and work stay open."
    end)
    win.mode:SetPoint("RIGHT", win.setupBtn, "LEFT", -4, 0)

    -- How many of the crafting materials that bind to you are left in your
    -- bags (nobody can trade you more). The bank is only in the tooltip: you
    -- can't craft from it. win.DrawParts runs with every Refresh. Clicking
    -- one opens My BoP prices (BopPrices.lua) under them.
    ns.bopCounts = CreateFrame("Frame", nil, win)
    ns.bopCounts:SetPoint("TOPLEFT", 160, -27)
    ns.bopCounts:SetSize(170, 22)
    ns.Skin.Edge(ns.bopCounts, "popEdge")
    local parts = {}
    for i, d in ipairs(ns.BOP_MATS or {}) do   -- TradeMats.lua
        local f = CreateFrame("Button", nil, win)
        f.id, f.item = d[1], d[2]
        f:SetSize(40, 22)
        f:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        f:SetScript("OnClick", ns.Safe(function(self) if ns.ToggleBopPrices then ns.ToggleBopPrices(self) end end))
        f:SetPoint("TOPLEFT", 164 + (i - 1) * 42, -27)   -- just right of Break
        f:EnableMouse(true)
        f.icon = f:CreateTexture(nil, "ARTWORK")
        f.icon:SetSize(16, 16)
        f.icon:SetPoint("LEFT")
        f.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        f.num = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.num:SetPoint("LEFT", f.icon, "RIGHT", 3, 0)
        f.num:SetJustifyH("LEFT")
        if f.num.SetWordWrap then f.num:SetWordWrap(false) end
        ns.Skin.Font(f.num)
        parts[i] = f
    end
    -- In your bags right now, or as last saved; nil when neither can be read.
    local function InBags(id)
        if ns.API.ItemCount then
            local ok, n = pcall(ns.API.ItemCount, id)
            if ok and not ns.API.IsSecret(n) and type(n) == "number" then return n end
        end
        local e = ns.InvOf and ns.InvOf(ns.CharKey())
        if e and type(e.bags) == "table" then return tonumber(e.bags[id]) or 0 end
        return nil
    end
    function win.DrawParts()
        for _, f in ipairs(parts) do
            if not f.hasIcon and ns.BankItemInfo then
                local icon = ns.BankItemInfo(f.id).icon
                if icon then
                    f.icon:SetTexture(icon)
                    f.hasIcon = true
                end
            end
            local n = InBags(f.id)
            f.num:SetText(not n and "|cff888888?|r" or n == 0 and "|cffff3b300|r" or n > 99 and "99+" or tostring(n))
        end
    end
    for _, f in ipairs(parts) do
        Tip(f, nil, function(self)
            local n = InBags(self.id)
            local e = ns.InvOf and ns.InvOf(ns.CharKey())
            local bank
            if e and type(e.bank) == "table" then
                bank = "In your bank: " .. (tonumber(e.bank[self.id]) or 0)
                    .. " (seen " .. ns.TimeAgo(tonumber(e.bankAt)) .. ")"
            else
                bank = "In your bank: open your bank once to count it"
            end
            return "|cffffd100" .. (ns.BankItemInfo and ns.BankItemInfo(self.id).name or self.item) .. "|r"
                .. "\nIn your bags: " .. (n or "can't be read right now") .. "\n" .. bank
                .. "\n\nBinds when picked up, so only what this character carries can be used."
                .. "\nClick to set what you ask for yours, per enchant."
        end)
    end

    win.enchBtn = ns.CreateEnchantingButton(win, 124, 22)
    win.enchBtn:SetPoint("TOPLEFT", 334, -27)   -- just right of the mats

    win.autoBtn = ns.CreateAutoButton(win, 80, 22)
    win.autoBtn:SetPoint("TOPLEFT", 462, -27)   -- just right of Enchanting

    win.inviter = ns.CreateInviterButton(win, 84, 22)
    win.inviter:SetPoint("TOPLEFT", 546, -27)   -- just right of Auto

    local status = CreateFrame("Frame", nil, win)
    status:SetPoint("TOPLEFT", 634, -24)
    status:SetPoint("TOPRIGHT", win.mode, "TOPLEFT", -4, 3)
    status:SetHeight(14)
    status:EnableMouse(true)
    win.auto = status:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    win.auto:SetPoint("LEFT")
    win.auto:SetPoint("RIGHT", -8, 0)
    win.auto:SetJustifyH("RIGHT")
    if win.auto.SetWordWrap then win.auto:SetWordWrap(false) end
    ns.Skin.Font(win.auto)
    Tip(status, "Trade and privacy", function()
        local function OnOff(v) return v and "|cff40ff40on|r" or "|cffaaaaaaoff|r" end
        local st = ns.GphState and ns.GphState()
        local decline, blocked, inv, posts, _
        if ns.TradeAutoState then _, decline, blocked, inv, posts = ns.TradeAutoState() end
        return (blocked and "Auto-invite: |cffff9955blocked by the game|r"
                or ("Auto-invite, \"inv\" whispers: " .. OnOff(inv) .. "\nInviter (buyers' posts): " .. OnOff(posts)))
            .. "\nAuto-decline: " .. OnOff(decline)
            .. (ns.GphAutoOff and ns.GphAutoOff() and "\n|cffff9955All off for now: click Auto off to turn them back on.|r" or "")
            .. "\nThey run only while you're clocked in; a Break or the Auto button pauses them. Change them in Settings > Automatic.\n\n"
            .. "History: " .. OnOff(Keeping()) .. ". Saves Conversations per character. Trade requests are separate.\n"
            .. "Crew text: " .. (ns.CrewTalkSharing and ns.CrewTalkSharing() and (st and "paused while you're clocked in" or OnOff(true)) or OnOff(false))
            .. ". Shares recruiting whispers with saved crew outside work. Review Settings > Raid crew.\n"
            .. "Shout-out to your party or raid after an enchant: " .. OnOff(ns.TradeSettings().shoutAuto ~= false
                and strtrim(ns.TradeSettings().shoutLine or "") ~= "")
            .. ". Change it in Settings > Your messages."
    end)

    -- Under it: how old the auction prices are (ns.AHPricesAge, TradeMats.lua).
    local ahLine = CreateFrame("Frame", nil, win)
    ahLine:SetPoint("TOPLEFT", status, "BOTTOMLEFT")
    ahLine:SetPoint("TOPRIGHT", status, "BOTTOMRIGHT")
    ahLine:SetHeight(14)
    ahLine:EnableMouse(true)
    win.ahAge = ahLine:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    win.ahAge:SetPoint("LEFT")
    win.ahAge:SetPoint("RIGHT", -8, 0)
    win.ahAge:SetJustifyH("RIGHT")
    if win.ahAge.SetWordWrap then win.ahAge:SetWordWrap(false) end
    ns.Skin.Font(win.ahAge)
    Tip(ahLine, "Auction house prices", function()
        local age = ns.AHPricesAge and ns.AHPricesAge()
        if not age then return nil end
        if age.off then return "The mats costs need the Auctionator addon and a scan at the auction house." end
        local t = age.at and ("The last full Auctionator scan " .. (age.by and "was " or "started ") .. date("%a %d %b, %H:%M", age.at) .. (age.by and ", by " .. age.by or "") .. ".")
            or age.none and "No auction prices for your mats at this auction house yet."
            or "The newest price of your mats at this auction house is " .. age.text .. "."
        if age.old then t = t .. " |cffff9955Scan again at the auction house.|r" end
        return t .. "\n\nThe mats costs in Recipes and in what you send come from it. Prices more than "
            .. ns.COST_MAX_DAYS .. " days old aren't sent to buyers. "
            .. "Each mat has its own age: one you searched for since may be newer."
    end)

    -- Left: filters, then the people.
    win.filters = {}
    local defs = {
        { "all", "All", 40, "Everyone you've whispered with lately, plus open Requests. After " .. KEEP_DAYS .. " quiet days they move to the Archive." },
        { "unanswered", "Waiting", 60, "Everyone waiting for your answer: the last line is theirs, or they invited you or asked to join." },
        { "board", "Board", 52, "Buyers posting in chat (trade, say, yell) with your watch words, newest first, while "
            .. "you're clocked in. Green means new posts. Click one to see the post and talk to them." },
        { "party", "Party", 48, "Your party chat and the people in your group." },
        { "archive", "Archive", 56, "Everyone you finished with (Thanks, Alt-click, taken off Requests, or a week quiet), kept for good with their trades. Search it with the box on top. "
            .. "Pick one and press Restore to bring them back; Alt-click twice here forgets them for good." },
    }
    local prev
    for _, d in ipairs(defs) do
        local b = Btn(win, d[2], d[3], 20, function()
            Settings().chatsFilter = d[1]
            listOffset = 0
            Refresh()
        end)
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 3, 0) else b:SetPoint("TOPLEFT", 10, -54) end
        prev = b
        Tip(b, d[2], d[4])
        win.filters[d[1]] = b
    end

    -- Archive search: names, chat lines, items and enchants traded, recipes.
    local sb = CreateFrame("EditBox", nil, win, "InputBoxTemplate")
    win.search = sb
    sb:SetAutoFocus(false)
    sb:SetFontObject(ChatFontNormal)
    sb:SetMaxLetters(40)
    sb:SetHeight(20)
    sb:SetPoint("TOPLEFT", 16, -79)
    sb:SetWidth(LIST_W - 12)
    sb.hint = sb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sb.hint:SetPoint("LEFT", 2, 0)
    sb.hint:SetText("Search the Archive...")
    sb:SetScript("OnTextChanged", ns.Safe(function(self)
        local text = strtrim(self:GetText() or "")
        self.hint:SetShown(text == "" and not self:HasFocus())
        if text:lower() ~= archiveQuery then
            archiveQuery = text:lower()
            listOffset = 0
            Refresh()
        end
    end))
    sb:SetScript("OnEditFocusGained", function(self) self.hint:Hide() end)
    sb:SetScript("OnEditFocusLost", function(self) self.hint:SetShown(strtrim(self:GetText() or "") == "") end)
    sb:SetScript("OnEscapePressed", function(self)
        if strtrim(self:GetText() or "") ~= "" then self:SetText("") else self:ClearFocus() end
    end)
    sb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    Tip(sb, "Search the Archive", "Type part of a name, something they said, an item or enchant you traded, "
        .. "or a recipe you sent. Escape clears it.")
    ns.Skin.Edit(sb)
    sb:Hide()

    win.listArea = CreateFrame("Frame", nil, win)
    win.listArea:SetPoint("TOPLEFT", 8, -78)
    win.listArea:SetPoint("BOTTOMLEFT", 8, 24)
    win.listArea:SetWidth(LIST_W)
    win.listArea:EnableMouseWheel(true)
    win.listArea:SetScript("OnMouseWheel", ns.Safe(function(_, delta)
        listOffset = math.max(0, listOffset - delta)
        DrawList()
    end))
    win.listArea:SetScript("OnSizeChanged", ns.Safe(function() if win:IsShown() then DrawList() end end))
    local listBg = ns.Skin.DarkBg(win.listArea)
    listBg:SetVertexColor(ns.Skin.Color("panel"))
    ns.Skin.Edge(win.listArea)
    win.more = win.listArea:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD_SMALL)   -- above the solid background
    win.more:SetPoint("TOP", win.listArea, "BOTTOM", 0, -2)

    -- The Board (LayoutBoard places it, DrawBoard fills it).
    local board = CreateFrame("Frame", nil, win)
    win.board = board
    board:SetScript("OnSizeChanged", ns.Safe(function()
        board.drawn = nil
        if win:IsShown() then DrawBoard() end
    end))
    board:EnableMouse(true)
    local boardBg = ns.Skin.DarkBg(board)
    boardBg:SetVertexColor(ns.Skin.Color("panel"))
    ns.Skin.Edge(board)
    board:SetScript("OnLeave", ns.Safe(function() DrawBoard() end))   -- catch up once you're done aiming
    board.head = board:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    board.head:SetPoint("TOPLEFT", 4, -3)
    ns.Skin.Font(board.head)
    board.all = Btn(board, "See all", 56, 16, function()
        Settings().chatsFilter = "board"
        listOffset = 0
        Refresh()
    end)
    board.all:SetPoint("TOPRIGHT", -2, -2)
    Tip(board.all, nil, "Show every Board post in the list above (the Board filter), with the full text.")
    board.empty = board:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    board.empty:SetPoint("TOPLEFT", 4, -24)
    board.empty:SetPoint("RIGHT", -4, 0)
    board.empty:SetJustifyH("LEFT")
    board.rows = {}
    for i = 1, BOARD_ROWS do
        local row = CreateFrame("Button", nil, board)
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
        row.bg:SetAllPoints()
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        -- Got you and Ask on every post, in the same spot on each row
        -- (Ctrl-click or right-click the row to invite; a plain click opens
        -- them with every button). Someone who joined your group gets
        -- Trade where Ask would be.
        row.acts = {}
        for _, a in ipairs({ { "ask", "Ask", 50 }, { "gotyou", "Got you", 56 } }) do
            local key0 = a[1]
            local b = Btn(row, a[2], a[3], 22, function(_, button)
                local p = row.post
                if not p then return end
                local key = (key0 == "ask" and p.party) and "inv" or key0
                if EditClick(key, p.name, button) then return end
                local now = GetTime()
                if now - (lastClick[key .. p.name] or 0) < CLICK_GAP then return end   -- a double-click sends once
                lastClick[key .. p.name] = now
                -- No quick reply set: Got you opens their chat with the reply box ready, as above.
                if key == "gotyou" and ns.TradeSettings and strtrim(ns.TradeSettings().reply or "") == "" then
                    Select(p.name, true)
                    return
                end
                if ns.TradeRun then ns.TradeRun(key, p.name) end
                -- Only this row's buttons update: the rows hold still under your mouse.
                for _, ab in ipairs(row.acts) do
                    local k = (ab.key == "ask" and p.party) and "inv" or ab.key
                    local ok, label = false, nil
                    if ns.TradeAction then ok, label = ns.TradeAction(k, p.name) end
                    ab:SetText(label or (k == "ask" and "Ask" or k == "inv" and "Trade" or "Got you"))
                    if ok then ab:Enable() else ab:Disable() end
                end
            end)
            b.key = key0
            if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
            if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
            Tip(b, nil, function()
                local p = row.post
                if not p or not ns.TradeAction then return nil end
                local key = (key0 == "ask" and p.party) and "inv" or key0
                local ok, _, tip = ns.TradeAction(key, p.name)
                if ok then return MessageTip(key, tip) end
                if key == "ask" then return "No Ask message set. Write one on the Settings tab to use this." end
                return "Not right now (their request may be done, or no message is set in Settings)."
            end)
            row.acts[#row.acts + 1] = b
        end
        row.name = row:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
        row.age = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        for _, fs in ipairs({ row.name, row.text, row.age }) do
            fs:SetJustifyH("LEFT")
            if fs.SetWordWrap then fs:SetWordWrap(false) end
            ns.Skin.Font(fs)
        end
        if row.text.SetJustifyV then row.text:SetJustifyV("TOP") end
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        row:SetScript("OnClick", ns.Safe(function(self, button)
            local p = self.post
            if not p then return end
            if button == "RightButton" then
                if ns.TradeMenu then ns.TradeMenu(p.name) end
            elseif IsAltKeyDown and IsAltKeyDown() then
                if ns.TradeBoardRemove then ns.TradeBoardRemove(p.name) end   -- the post only
                board.drawn = nil
                Refresh()
            else
                if ns.TradeModClick and ns.TradeModClick(p.name) then return end   -- Ctrl: invite, Shift: Enchanting link
                Select(p.name, true)
            end
        end))
        row:SetScript("OnEnter", function(self)
            local p = self.post
            if not p then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(ns.ClassColored(ns.PlayerFullName(p.name), p.class))
            GameTooltip:AddLine(tostring(p.party and "Joined your group" or (p.channel or "Board"))
                .. (p.time > 0 and (", " .. Age(p.time) .. " ago") or ""), 0.7, 0.7, 0.7)
            if not p.party and p.text then GameTooltip:AddLine(p.text, 1, 1, 1, true) end
            if not p.party and p.ask ~= nil then
                GameTooltip:AddLine(p.ask and "Auto-invite: a clear enchant buyer." .. (p.invited and " Invited." or "")
                    or ("Auto-invite: no, " .. (p.askWhy or "unclear") .. "."), p.ask and 0.25 or 1, p.ask and 1 or 0.6, p.ask and 0.25 or 0.33, true)
            end
            GameTooltip:AddLine("Click: talk to them here. Right-click: the menu. Alt-click: take the post off the Board. "
                .. "Ctrl-click: invite. Shift-click: whisper your Enchanting link.",
                0.5, 0.8, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        board.rows[i] = row
    end

    win.rows = {}
    function win.MakeRow(i)
        local row = CreateFrame("Button", nil, win.listArea)
        row:SetHeight(ROW_H - 2)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
        row.bg:SetAllPoints()
        row.bar = row:CreateTexture(nil, "ARTWORK")
        row.bar:SetTexture("Interface\\Buttons\\WHITE8x8")
        row.bar:SetWidth(3)
        row.bar:SetPoint("TOPLEFT")
        row.bar:SetPoint("BOTTOMLEFT")
        -- New messages: a bright red wash that pulses, a thick red edge and
        -- a "N NEW" tag, so an unread row can't be missed.
        row.glow = row:CreateTexture(nil, "BORDER")
        row.glow:SetTexture("Interface\\Buttons\\WHITE8x8")
        row.glow:SetAllPoints()
        row.glow:SetVertexColor(1, 0.15, 0.1, 0.30)
        row.glow:Hide()
        row.newEdge = row:CreateTexture(nil, "OVERLAY")
        row.newEdge:SetTexture("Interface\\Buttons\\WHITE8x8")
        row.newEdge:SetVertexColor(1, 0.2, 0.15, 1)
        row.newEdge:SetWidth(6)
        row.newEdge:SetPoint("TOPLEFT")
        row.newEdge:SetPoint("BOTTOMLEFT")
        row.newEdge:Hide()
        if row.glow.CreateAnimationGroup then
            local ag = row.glow:CreateAnimationGroup()
            local a = ag:CreateAnimation("Alpha")
            if a.SetFromAlpha then a:SetFromAlpha(1); a:SetToAlpha(0.35) elseif a.SetChange then a:SetChange(-0.65) end
            a:SetDuration(0.8)
            if ag.SetLooping then ag:SetLooping("BOUNCE") end
            row.pulse = ag
        end
        row.edge = row:CreateTexture(nil, "ARTWORK")
        row.edge:SetTexture("Interface\\Buttons\\WHITE8x8")
        row.edge:SetVertexColor(1, 0.82, 0, 0.9)
        row.edge:SetHeight(1)
        row.edge:SetPoint("BOTTOMLEFT")
        row.edge:SetPoint("BOTTOMRIGHT")
        row.name = row:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
        row.name:SetPoint("TOPLEFT", 8, -3)
        row.name:SetJustifyH("LEFT")
        row.age = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.age:SetPoint("TOPRIGHT", -4, -4)
        row.age:SetJustifyH("RIGHT")
        row.tag = row:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)   -- "2 NEW": never cut by a long name
        row.tag:SetPoint("RIGHT", row.age, "LEFT", -4, 0)
        row.name:SetPoint("RIGHT", row.tag, "LEFT", -4, 0)
        row.preview = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.preview:SetPoint("BOTTOMLEFT", 8, 3)
        row.preview:SetPoint("BOTTOMRIGHT", -4, 3)
        row.preview:SetJustifyH("LEFT")
        row.preview:SetTextColor(0.75, 0.75, 0.75)
        for _, fs in ipairs({ row.name, row.tag, row.age, row.preview }) do
            if fs.SetWordWrap then fs:SetWordWrap(false) end
            ns.Skin.Font(fs)
        end
        if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        row:SetScript("OnClick", ns.Safe(function(self, button)
            local p = self.person
            local alt = IsAltKeyDown and IsAltKeyDown()
            if not p or (GetTime() - reorderAt < 0.4 and not alt) then return end   -- the list just moved
            if button == "RightButton" then
                if not p.party and ns.TradeMenu then ns.TradeMenu(p.name) end
                return
            end
            if IsAltKeyDown and IsAltKeyDown() and p.post then
                if ns.TradeBoardRemove then ns.TradeBoardRemove(p.name) end   -- the post only
                Refresh()
                return
            end
            if p.party then Select(p.key, true) return end
            if IsAltKeyDown and IsAltKeyDown() then RemovePerson(p.name) return end
            if ns.TradeModClick and ns.TradeModClick(p.name) then return end   -- Ctrl: invite, Shift: Enchanting link
            Select(p.key, true)
        end))
        row:SetScript("OnEnter", function(self)
            local p = self.person
            if not p then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if p.party then
                GameTooltip:AddLine("Party", 0.67, 0.67, 1)
                GameTooltip:AddLine("Your party and raid chat (since your last /reload or Clear). Click to read it and "
                    .. "type to your party.", 1, 1, 1, true)
            else
                GameTooltip:AddLine(ns.ClassColored(ns.PlayerFullName(p.name), p.class))
                local key, label, r, g, b, tip
                if ns.TradeStageOf then key, label, r, g, b, tip = ns.TradeStageOf(p.name) end
                if key then GameTooltip:AddLine(label .. ": " .. (tip or ""), r, g, b, true) end
                if p.post and not p.post.party then
                    GameTooltip:AddLine(tostring(p.post.channel or "Board") .. ", " .. Age(p.post.time) .. " ago", 0.7, 0.7, 0.7)
                    GameTooltip:AddLine(tostring(p.post.text or ""), 1, 1, 1, true)
                end
                GameTooltip:AddLine("Click to open the conversation (the reply box gets your keys; Escape gives them back).",
                    0.5, 0.8, 1, true)
                GameTooltip:AddLine("Right-click for everything else: Trade, Invite, Enchanting link, "
                    .. "Pick recipes to send..., Thanks, Remove...", 0.5, 0.8, 1, true)
                GameTooltip:AddLine("Ctrl-click: invite. Shift-click: whisper your Enchanting link.", 0.5, 0.8, 1, true)
                GameTooltip:AddLine(p.post and "Alt-click to take this post off the Board."
                    or "Alt-click to remove them: takes them off Requests and the Board and moves the conversation to the Archive (with Keep history off it's forgotten).",
                    0.5, 0.8, 1, true)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return row
    end

    -- Right: header, buttons, the chat, the reply box.
    local right = CreateFrame("Frame", nil, win)
    win.right = right   -- ChatsSetCompact places it
    right:SetScript("OnSizeChanged", ns.Safe(function() if win.buttons then SizeSteps() end end))
    win.title = right:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD_LARGE)
    win.title:SetPoint("TOPLEFT", 2, 0)
    win.title:SetPoint("TOPRIGHT", -2, 0)
    win.title:SetJustifyH("LEFT")
    win.sub = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    win.sub:SetPoint("TOPLEFT", win.title, "BOTTOMLEFT", 0, -3)
    win.sub:SetPoint("TOPRIGHT", win.title, "BOTTOMRIGHT", 0, -3)
    win.sub:SetJustifyH("LEFT")
    win.sub:SetHeight(14)    -- the buttons below keep their spot when it's empty
    for _, fs in ipairs({ win.title, win.sub }) do
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        ns.Skin.Font(fs)
    end
    -- "Asked for: ..." is a button: correct it (EnchantFix.lua).
    win.fixHit = CreateFrame("Button", nil, right)
    win.fixHit:SetAllPoints(win.sub)
    win.fixHit:SetScript("OnClick", ns.Safe(function()
        if selected and selected ~= PARTY and ns.EnchantFixOpen then ns.EnchantFixOpen(selected, { lines = Lines(selected) }) end
    end))
    Tip(win.fixHit, "What they asked for", "Wrong, or something missing? Click to correct it. Clicking the grey enchant behind one of "
        .. "their messages does the same for that message.")
    -- Restore: an archived person back in the main list (DrawHeader shows it).
    win.restore = Btn(right, "Restore", 70, 20, function()
        if ns.ChatsUnarchive and selected then ns.ChatsUnarchive(selected) end
        Refresh()
    end)
    win.restore:SetPoint("TOPRIGHT", 0, 2)
    win.restore:Hide()
    Tip(win.restore, "Restore", "Bring them back from the Archive into your main list.")
    -- Clear: same spot, only on the Party entry (DrawHeader shows it).
    win.clearParty = Btn(right, "Clear", 70, 20, function()
        if ns.TradePartyClear then ns.TradePartyClear() end
        Refresh()
    end)
    win.clearParty:SetPoint("TOPRIGHT", 0, 2)
    win.clearParty:Hide()
    if win.clearParty.SetMotionScriptsWhileDisabled then win.clearParty:SetMotionScriptsWhileDisabled(true) end
    Tip(win.clearParty, "Clear", "Empties the party and raid chat shown here, your current group's lines too. "
        .. "It can't be undone. Whispers, trades and the game's own chat window are not touched.")

    -- The steps over the chat, the canned whispers over the reply box, all
    -- in fixed slots (they never move).
    win.buttons = {}
    local prevStep, prevSay
    for _, def in ipairs(BUTTONS) do
        local b = Btn(right, def.text, def.w or 110, def.step and 32 or 24, function(self, button) RunButton(self, button) end)
        b.def = def
        if def.key ~= "inv" and b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        if def.step then
            if prevStep then b:SetPoint("LEFT", prevStep, "RIGHT", STEP_GAP, 0)
            else b:SetPoint("TOPLEFT", win.sub, "BOTTOMLEFT", 0, -6) end
            prevStep = b
            -- The usual next step gets a gold wash and edge (DrawButtons).
            b.lit = b:CreateTexture(nil, "ARTWORK", nil, 7)
            b.lit:SetTexture("Interface\\Buttons\\WHITE8x8")
            b.lit:SetVertexColor(1, 0.78, 0.2, 0.28)
            b.lit:SetPoint("TOPLEFT", 1, -1)
            b.lit:SetPoint("BOTTOMRIGHT", -1, 1)
            b.lit:Hide()
            b.litEdge = b:CreateTexture(nil, "OVERLAY")
            b.litEdge:SetTexture("Interface\\Buttons\\WHITE8x8")
            b.litEdge:SetVertexColor(1, 0.82, 0, 1)
            b.litEdge:SetHeight(2)
            b.litEdge:SetPoint("BOTTOMLEFT", 1, 1)
            b.litEdge:SetPoint("BOTTOMRIGHT", -1, 1)
            b.litEdge:Hide()
        else
            if prevSay then b:SetPoint("LEFT", prevSay, "RIGHT", 4, 0) else b:SetPoint("BOTTOMLEFT", 0, 31) end
            prevSay = b
        end
        if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
        Tip(b, nil, function(self)
            if not selected then return nil end
            if selected == PARTY then
                local text = PartyText(def.key)
                if not text then return "Not right now. No message set for it (Settings > Your messages)." end
                if not ns.API.InGroup() then return "Not right now. You're not in a group." end
                return MessageTip(def.key, "Post to " .. (ns.API.InRaid() and "raid" or "party") .. " chat right now:\n\"" .. text
                    .. "\"\nA second click within 10 seconds is ignored.")
            end
            local key = ButtonAction(self)
            local ok, _, tip = ns.TradeAction(key, selected)
            if ok and key == "inv" and not ns.API.InGroupWith(selected) and not ns.API.InCombat() then
                return "Open a trade with " .. selected .. ". Stand near them: your click targets them first. "
                    .. "(If only their first name is known, target them yourself.) Ctrl-click their name to invite."
            end
            if ok then return MessageTip(key, tip) end
            local why = {
                inv = "They're offline.",
                gotyou = "Their request is done.",
                ask = "Their request is done, or no Ask message is set (Settings).",
                cru = "No Minimum tip message set (Settings > Your messages).",
                thanks = "Only for people on Requests.",
                price = "No price message set (Settings), or their request is done.",
                tip = "No tip reminder set (Settings > Your messages).",
                where = "No location message set (Settings > Your messages).",
                shout = "Needs you in a party or raid, an enchant you gave them in a trade in the last 3 hours, "
                    .. "and a shout-out line under Settings > Your messages.",
            }
            if def.key == "missing" and ns.TradeMissingWhy then why.missing = ns.TradeMissingWhy(selected) end
            return "Not right now. " .. (why[def.key] or "")
        end)
        -- Trade with someone outside your group: the click targets them too.
        if def.key == "inv" and ns.TradeClickAttach then
            ns.TradeClickAttach(b, function() return selected ~= PARTY and selected or nil end)
        end
        win.buttons[#win.buttons + 1] = b
    end

    -- Reply box at the bottom.
    win.to = right:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    win.to:SetPoint("BOTTOMLEFT", 2, 7)
    ns.Skin.Font(win.to)
    win.sendBtn = Btn(right, "Send", 54, 22, Send)
    win.sendBtn:SetPoint("BOTTOMRIGHT", 0, 2)
    Tip(win.sendBtn, "Send", "Sends what's in the box (same as Enter).")
    local e = CreateFrame("EditBox", nil, right, "InputBoxTemplate")
    win.edit = e
    e:SetAutoFocus(false)
    e:SetFontObject(ChatFontNormal)
    e:SetMaxLetters(255)
    if e.SetMaxBytes then e:SetMaxBytes(256) end   -- accented letters take two bytes; the game's limit is in bytes
    e:SetHeight(22)
    e:SetPoint("BOTTOMLEFT", win.to, "BOTTOMRIGHT", 8, -5)
    e:SetPoint("RIGHT", win.sendBtn, "LEFT", -6, 0)
    if e.SetAltArrowKeyMode then e:SetAltArrowKeyMode(false) end
    e:SetScript("OnEnterPressed", ns.Safe(Send))
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    Tip(e, "Reply", "Type and press Enter to send it to who's selected. Shift-click an item or recipe to link it. "
        .. "Escape gives your keys back to the game; Escape again closes the window. /commands work too (/pt ty, /p hi, /w Name hi, /invite, /dance...), except casting, targeting and using items.")
    ns.Skin.Edit(e)
    e:HookScript("OnTextChanged", function(self) if self:GetText() == "" then win.thanksFor = nil end end)

    -- The conversation.
    local bg = right:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    bg:SetVertexColor(ns.Skin.Color("panel"))
    bg:SetPoint("TOPLEFT", win.buttons[1], "BOTTOMLEFT", 0, -6)
    bg:SetPoint("BOTTOMRIGHT", 0, 60)
    local smf = CreateFrame("ScrollingMessageFrame", nil, right)
    win.smf = smf
    smf:SetPoint("TOPLEFT", bg, "TOPLEFT", 6, -4)
    smf:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", -6, 4)
    smf:SetFontObject(ChatFontNormal)
    smf:SetJustifyH("LEFT")
    smf:SetFading(false)
    smf:EnableMouse(true)    -- for link clicks and hovers
    smf:SetMaxLines(200)
    if smf.SetHyperlinksEnabled then smf:SetHyperlinksEnabled(true) end
    if smf.SetIndentedWordWrap then smf:SetIndentedWordWrap(true) end   -- wrapped lines indent evenly
    smf:EnableMouseWheel(true)
    smf:SetScript("OnMouseWheel", function(self, delta)
        if delta > 0 then self:ScrollUp() else self:ScrollDown() end
    end)
    smf:SetScript("OnHyperlinkClick", ns.Safe(function(self, link, text, button)
        local who = type(link) == "string" and link:match("^player:([^:]+)")
        local fix = type(link) == "string" and link:match("^addon:PoogeyTools:fix:(%d+)")
        if fix then
            local l = win.fixLines and win.fixLines[tonumber(fix)]
            if l and selected and selected ~= PARTY and ns.EnchantFixOpen then
                ns.EnchantFixOpen(selected, { line = l, lines = Lines(selected) })
            end
        elseif who then
            local name = ShortName(who) or who
            if button == "RightButton" then
                if ns.TradeMenu then ns.TradeMenu(name) end
            elseif IsAltKeyDown and IsAltKeyDown() then
                RemovePerson(name)
            elseif ns.TradeModClick and ns.TradeModClick(name) then
                return   -- Ctrl: invite, Shift: Enchanting link
            elseif ShortName(who) ~= selected then
                Select(ShortName(who), true)
            end
        elseif IsShiftKeyDown and IsShiftKeyDown() and win.edit:HasFocus() and type(text) == "string" then
            local fixed = type(_G.GetFixedLink) == "function" and select(2, pcall(_G.GetFixedLink, text)) or nil
            win.edit:Insert(type(fixed) == "string" and fixed or text)   -- Shift-click a link in the chat: into your reply
        elseif SetItemRef and (ns.API.ChatBoxSafe() or not (IsShiftKeyDown and IsShiftKeyDown())) then
            pcall(SetItemRef, link, text, button, self)
        end
    end))
    smf:SetScript("OnHyperlinkEnter", ns.Safe(function(self, link)
        if type(link) ~= "string" then return end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        local who = link:match("^player:([^:]+)")
        local fix = link:match("^addon:PoogeyTools:fix:(%d+)")
        if fix then
            local l = win.fixLines and win.fixLines[tonumber(fix)]
            local names = l and ns.EnchantsRead and ns.EnchantsRead(l.text) or {}
            for _, n in ipairs(names) do GameTooltip:AddLine("Read as " .. n, 1, 0.82, 0, true) end
            GameTooltip:AddLine(#names > 0 and "Wrong? Click to pick the right one."
                or "No enchant read here. Click if they did ask for one.", 1, 1, 1, true)
        elseif who then
            GameTooltip:AddLine("Click to open your conversation with " .. Short(who) .. ".", 1, 1, 1, true)
        elseif not pcall(GameTooltip.SetHyperlink, GameTooltip, link) then
            GameTooltip:Hide()
            return
        end
        GameTooltip:Show()
    end))
    smf:SetScript("OnHyperlinkLeave", function() GameTooltip:Hide() end)

    -- Ages and status tints stay current while it's open.
    local elapsed = 0
    win:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then
            elapsed = 0
            local ok, err, stack = ns.Call(Refresh)
            if not ok and not win.reported then
                win.reported = true    -- once a session, not every second
                ns.ReportError("Conversations: " .. tostring(err), stack)
            end
        end
    end)
    win:SetScript("OnShow", ns.Safe(function()
        if mini then mini:Hide() end   -- back from minimized, however it came back
        shownSig = nil
        Prune()
        -- The Recipe sender moves in, for whoever is picked here.
        EmbedSender()
        Refresh()
        if ns.GphRefreshWindow then ns.GphRefreshWindow() end   -- the floating timer steps aside
    end))
    win:SetScript("OnHide", ns.Safe(function()
        if win.edit then win.edit:ClearFocus() end
        if ns.TradeMenuHide then ns.TradeMenuHide() end   -- the right-click menu
        if ns.RecipeSenderRelease then ns.RecipeSenderRelease() end
        -- Escape (or anything else that wasn't you closing it) while clocked
        -- in: shrink to the bar, so new whispers still show.
        -- (Not when the whole interface is hidden: the window is still "shown" then.)
        if not win:IsShown() and GetTime() - hideMeantAt > 0.5 and ns.TradeWorking and ns.TradeWorking() and ShowMiniBar then
            ShowMiniBar()
            if not escHinted then
                escHinted = true
                ns.Print("Conversations is minimized while you're clocked in (click the bar to bring it back). Its X closes it.")
            end
        end
        if ns.GphRefreshWindow then ns.GphRefreshWindow() end
    end))

    ns.Skin.Frame(win)
    ns.Skin.Fonts(win, 0)

    -- Solid backgrounds, made after skinning (the skin strips the window's
    -- own textures) and on frames of their own, under everything else, so
    -- the game world never shows through.
    local function Solid(kind, place)
        local fr = CreateFrame("Frame", nil, win)
        fr:SetFrameLevel(win:GetFrameLevel())
        place(fr)
        local t = fr:CreateTexture(nil, "BACKGROUND")
        t:SetTexture("Interface\\Buttons\\WHITE8x8")
        t:SetVertexColor(ns.Skin.Color(kind))
        t:SetAllPoints()
        if kind == "panel" then ns.Skin.Edge(fr) end
        return fr
    end
    Solid("window", function(fr)
        fr:SetPoint("TOPLEFT", 3, -22)
        fr:SetPoint("BOTTOMRIGHT", -3, 3)
    end)
    win.chatBg = Solid("panel", function(fr)
        fr:SetFrameLevel(win:GetFrameLevel() + 1)
        fr:SetPoint("TOPLEFT", win.smf, "TOPLEFT", -6, 4)
        fr:SetPoint("BOTTOMRIGHT", win.smf, "BOTTOMRIGHT", 6, -4)
    end)
    win.smf:SetFrameLevel(win.chatBg:GetFrameLevel() + 1)

    -- Under the group: the tabs and what they show. The Recipe sender sits
    -- in win.senderHost (RecipeBasket.lua, ns.RecipeSenderEmbed).
    win.panel = Solid("panel", function(fr)
        fr:SetFrameLevel(win:GetFrameLevel() + 2)
        fr:SetPoint("BOTTOMLEFT", win.basketArea, "BOTTOMLEFT", 0, 0)
        fr:SetPoint("BOTTOMRIGHT", win.basketArea, "BOTTOMRIGHT", 0, 0)
        fr:SetHeight(PANEL_H)
    end)
    win.tabs = {}
    local prevTab
    for _, d in ipairs({
        { "recipes", "Recipes", 78, "The Recipe sender: search part of a name, then Send whispers the links to whoever is picked." },
        { "trades", "Trades", 72, "Every trade with whoever is picked: what you got, what you gave, and the recipes you sent." },
    }) do
        local b = Btn(win.panel, d[2], d[3], TAB_H, function() ns.ChatsShowTab(d[1]) end)
        if prevTab then b:SetPoint("LEFT", prevTab, "RIGHT", 3, 0) else b:SetPoint("BOTTOMLEFT", win.panel, "TOPLEFT", 0, 3) end
        prevTab = b
        Tip(b, d[2], d[4])
        win.tabs[d[1]] = b
    end
    win.senderHost = CreateFrame("Frame", nil, win.panel)
    win.senderHost:SetAllPoints(win.panel)

    win.group = Solid("panel", function(fr)
        fr:SetFrameLevel(win:GetFrameLevel() + 2)
        fr:SetPoint("BOTTOMLEFT", win.basketArea, "BOTTOMLEFT", 0, PANEL_H + TAB_H + 10)
        fr:SetPoint("BOTTOMRIGHT", win.basketArea, "BOTTOMRIGHT", 0, PANEL_H + TAB_H + 10)
        fr:SetHeight(24 + 4 * GROUP_STEP)
    end)
    BuildGroup(win.group)

    win.hist = BuildHistory(win.panel)   -- the Trades tab (filled by DrawHistory)
    win.tabFrames = { recipes = win.senderHost, trades = win.hist }
    ns.ChatsSetCompact(Settings().chatsCompact == true)
end

-- First time: beside the window it was opened from; after that, where you
-- dragged it.
local function Place(from)
    win:ClearAllPoints()
    local pos = Settings().chatsWindow
    if type(pos) == "table" and pos[1] then
        win:SetPoint(pos[1], UIParent, pos[2], tonumber(pos[3]) or 0, tonumber(pos[4]) or 0)
        return
    end
    local top = from
    while top and top.GetParent and top:GetParent() and top:GetParent() ~= UIParent do top = top:GetParent() end
    if top and top.IsShown and top:IsShown() and top.GetRight then
        win:SetPoint("TOPLEFT", top, "TOPRIGHT", 4, 0)
    else
        win:SetPoint("CENTER", UIParent, "CENTER", 200, 0)
    end
end

-- Shift-clicked links go in the reply box while it has your keys.
if ns.OnInsertLink then
    ns.OnInsertLink(function(text)
        if win and win:IsShown() and win.edit:HasFocus() then
            ns.InsertChatLink(win.edit, text)   -- a recipe brings its mats cost
        end
    end)
end

-- Opens the window on `name`. Returns false when it can't, so the caller opens
-- the quick chat bar instead. `focus`: the reply box gets your keys.
function ns.OpenConversation(name, focus)
    if not ns.db or type(name) ~= "string" or name == "" or Secret(name) then return false end
    local first = not win
    if first then Build() end
    if not win:IsShown() then
        Place(ns.TradeWorkWindow and ns.TradeWorkWindow() or _G.PoogeyToolsFrame)
        win:Show()
    end
    if first then shownSig = nil end
    Select(ShortName(name) or name, focus)
    return true
end

-- Minimized: a small, faint bar instead of the window, so you can play
-- without closing it. It still shows the working timer, unread whispers
-- and new Board posts; click it to bring the window back. Nothing stops:
-- you stay clocked in and whispers keep being recorded.

local function MiniText()
    if not mini then return end
    local bits = { "Conversations" }
    local t = ns.TradeTitle and ns.TradeTitle()
    if t then bits[#bits + 1] = t end
    local n = ns.ChatsUnread and ns.ChatsUnread() or 0
    if n > 0 then bits[#bits + 1] = "|cff00ff00" .. n .. " unread|r" end
    local new = 0
    for _, p in ipairs(ns.TradeBoardList and ns.TradeBoardList() or {}) do if p.unseen then new = new + 1 end end
    if new > 0 then bits[#bits + 1] = "|cff40ff40" .. new .. " new on Board|r" end
    mini.text:SetText(table.concat(bits, "  "))
    mini:SetWidth(math.max(160, (mini.text:GetStringWidth() or 0) + 20))
    local autoOff = ns.GphAutoOff and ns.GphAutoOff()   -- a reminder: not faint
    mini:SetAlpha((n > 0 or new > 0 or autoOff or mini:IsMouseOver()) and 1 or 0.55)
end

local function Restore()
    if mini then mini:Hide() end
    if win and not win:IsShown() then win:Show() end
end

local function BuildMini()
    mini = CreateFrame("Button", "PoogeyToolsChatsMini", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    mini:SetSize(200, 24)
    mini:SetFrameStrata("MEDIUM")
    mini:SetClampedToScreen(true)
    mini:SetMovable(true)
    mini:RegisterForDrag("LeftButton")
    if mini.SetBackdrop then
        mini:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            edgeSize = 10, insets = { left = 2, right = 2, top = 2, bottom = 2 } })
        mini:SetBackdropColor(ns.Skin.Color("window"))
    end
    mini.text = mini:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mini.text:SetPoint("CENTER")
    ns.Skin.Font(mini.text)
    mini:SetScript("OnDragStart", mini.StartMoving)
    mini:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        Settings().chatsMiniPos = { point, relPoint, x, y }
    end)
    mini:SetScript("OnClick", ns.Safe(Restore))
    mini:SetScript("OnEnter", function(self)
        self:SetAlpha(1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Conversations (minimized)", 1, 0.82, 0)
        GameTooltip:AddLine("Click to bring the window back. Drag to move this bar. "
            .. "You're still clocked in and whispers are still recorded.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    mini:SetScript("OnLeave", function() GameTooltip:Hide(); ns.Call(MiniText) end)
    local elapsed = 0
    mini:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 1 then return end
        elapsed = 0
        ns.Call(MiniText)
    end)
    local pos = Settings().chatsMiniPos
    if type(pos) == "table" and pos[1] then
        mini:SetPoint(pos[1], UIParent, pos[2] or pos[1], tonumber(pos[3]) or 0, tonumber(pos[4]) or 0)
    else
        mini:SetPoint("TOP", UIParent, "TOP", 0, -120)
    end
end

-- Shrinks Conversations to the bar (or brings it back).
function ns.MinimizeChats()
    if not ns.db then return end
    if mini and mini:IsShown() then Restore() return end
    if not (win and win:IsShown()) then return end
    if not mini then BuildMini() end
    hideMeantAt = GetTime()
    win:Hide()
    mini:Show()
    MiniText()
    if ns.GphRefreshWindow then ns.GphRefreshWindow() end   -- the bar shows the timer
end

ShowMiniBar = function()
    if not ns.db then return end
    if not mini then BuildMini() end
    mini:Show()
    MiniText()
end

-- Your work window (/poogey in, clocking in, a /reload while working):
-- opens it, on the Board filter the first time.
-- Settings.lua's "Keep history" box. Turning it off stops saving and
-- forgets what's saved on THIS character, the whole Archive included (the
-- Settings page asks first).
function ns.ChatsKeeping() return ns.db ~= nil and Keeping() end
function ns.ChatsSetKeep(on)
    if not ns.db then return end
    if on then
        Settings().chatsLog = nil
    else
        Settings().chatsLog = false
        ns.CurrentChar().chats = nil
        selected = (selected == PARTY) and PARTY or nil
        shownSig = nil
    end
    RefreshSoon()
end

function ns.ShowChats()
    if not ns.db then return end
    if not win then Build() end
    Prune()   -- tidy first: one row per player
    if Settings().chatsFilter == nil then Settings().chatsFilter = "all" end
    if mini then mini:Hide() end
    if not win:IsShown() then
        Place(_G.PoogeyToolsFrame)
        win:Show()
    end
    if win.Raise then win:Raise() end   -- never left behind another window
end

function ns.HideChats()
    if mini then mini:Hide() end
    hideMeantAt = GetTime()
    if win and win:IsShown() then win:Hide() end
    if ns.GphRefreshWindow then ns.GphRefreshWindow() end
end

function ns.ChatsShown()
    return (win ~= nil and win:IsShown()) or (mini ~= nil and mini:IsShown()) or false
end

-- The Conversations button: opens (on whoever was last picked) or closes.
function ns.ToggleChats(from)
    if not ns.db then return end
    if not win then Build() end
    if mini and mini:IsShown() then Restore() return end
    if win:IsShown() then
        hideMeantAt = GetTime()
        win:Hide()
        return
    end
    Place(from)
    win:Show()
end

-- A typed name as the conversation you already have with them: the same
-- name in any case, or the one person with that first name. Else the name
-- as typed, with a capital.
local function FindPerson(typed)
    local exact, same, n = nil, nil, 0
    local low = typed:lower()
    for k in pairs(Log() or {}) do
        if type(k) == "string" and k ~= PARTY then
            if k:lower() == low then exact = k end
            if ns.SamePerson and ns.SamePerson(k, typed) then same, n = k, n + 1 end
        end
    end
    if exact then return exact end
    if n == 1 then return same end
    return typed:sub(1, 1):upper() .. typed:sub(2)
end

-- /poogey trade Name, /ptrade Name (Trade.lua).
function ns.OpenConversationTyped(typed) ns.OpenConversation(FindPerson(typed), false) end

ns.AddCommand("chats", "[name|min] open the Conversations window (on a player, if you name one); min shrinks it to a small bar or brings it back", function(arg)
    arg = strtrim(arg or "")
    if arg:lower() == "min" then
        if ns.MinimizeChats then ns.MinimizeChats() end
    elseif arg ~= "" then
        ns.OpenConversation(FindPerson(arg), false)
    else
        ns.ToggleChats()
    end
end)
BINDING_NAME_POOGEYTOOLS_CHATSMIN = "Minimize / restore Conversations"

-- Thanks (key binding or /poogey thanks): the Thanks button for whoever
-- is picked in Conversations (or the name given). From your key press only.
local function ThanksCommand(arg)
    arg = strtrim(arg or "")
    local open = (win and win:IsShown()) or (mini and mini:IsShown())   -- not a stale pick from a closed window
    local name = arg ~= "" and FindPerson(arg) or (open and selected ~= PARTY and selected) or nil
    if not name then ns.Print("open Conversations and pick someone first.") return end
    if ns.TradeRun and ns.TradeRun("thanks", name) then
        if Refresh and win and win:IsShown() then Refresh() end
    else
        ns.Print(Short(name) .. " isn't on Requests, so there's no one to thank and archive.")
        return
    end
    if ns.TradeAction and ns.TradeAction("thanks", name) then
        ns.Print("couldn't whisper " .. Short(name) .. ", so nothing changed.")
    else
        -- Into the Archive also when you never whispered them before (the
        -- thank-you's echo, a moment later, doesn't bring them back).
        if Keeping() then
            local c = Convo(ShortName(name) or name, true)
            if c and not c.arch then
                c.arch, c.n = time(), nil
                c.t = c.t or time()
            end
        end
        ns.Print("done with " .. Short(name) .. (Keeping() and " (now in the Archive)." or "."))
    end
end
ns.AddCommand("thanks", "[name] thank the person picked in Conversations (or named): thank-you whisper, done, into the Archive", ThanksCommand)
BINDING_NAME_POOGEYTOOLS_THANKS = "Thanks (the person picked in Conversations)"

-- You invited someone (any button, the Board, /invite, the game's menus):
-- they move to the top of Conversations with "Invited" (not marked new:
-- you know already). A post-hook, so the game's own invite is untouched.
local function OnOutInvite(who)
    if not ns.db or type(who) ~= "string" or Secret(who) or not Keeping() then return end
    if UnitExists and UnitName and UnitExists(who) then   -- a unit token like "target"
        local n, realm = UnitName(who)
        if type(n) ~= "string" or Secret(n, realm) then return end
        who = (type(realm) == "string" and realm ~= "") and (n .. "-" .. realm:gsub("[%s%-]", "")) or n
    end
    local name = ShortName(who)
    if not name or name == "" then return end
    -- /invite bob: reuse the row you already have for Bob, else "Bob".
    local lower = name:lower()
    for k in pairs(Log() or {}) do
        if type(k) == "string" and k:lower() == lower then name = k; break end
    end
    if name == lower then name = name:sub(1, 1):upper() .. name:sub(2) end
    if not name or name == "" then return end
    -- Someone you already have a conversation with, or anyone while you're
    -- clocked in. A dungeon invite on your day off doesn't add a person.
    local c = Convo(name)
    if not c and ns.TradeWorking and ns.TradeWorking() then c = Convo(name, true) end
    if not c then return end
    c.t, c.inv, c.arch = time(), time(), nil
    -- What they posted, kept here: the Board drops it after a while.
    if ns.TradeBoardPost then
        local text, channel, at = ns.TradeBoardPost(name)
        if text then c.ask = { at or time(), text, channel } end
    end
    Prune()
    RefreshSoon()
end
if hooksecurefunc then
    if InviteUnit then pcall(hooksecurefunc, "InviteUnit", ns.Safe(OnOutInvite)) end
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        pcall(hooksecurefunc, C_PartyInfo, "InviteUnit", ns.Safe(OnOutInvite))
    end
end

-- Trade.lua: the trade window for the enchant popup and others to sit
-- beside (nil while it's closed or minimized).
function ns.ChatsFrame()
    if win and win:IsShown() then return win end
    return nil
end
