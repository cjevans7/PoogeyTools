-- PoogeyTools: Cross-account sync
-- WoW saves addon data per account, so two accounts can't see each other's
-- characters on their own. When both are online (same realm and faction),
-- this sends character data between them with hidden addon whispers.
--
-- Setup, once:  /poogey link <character on your other account>
-- After that, the accounts find each other automatically whenever both
-- are logged in, exchange anything new, and keep each other updated live.

local _, ns = ...

local PREFIX = "PoogeyTools"
local CHUNK = 230             -- payload bytes per message (limit is 255)
local SEND_INTERVAL = 0.35    -- seconds between messages, to stay under throttles
local LIVE_INTERVAL = 10      -- seconds between live-update checks

-- Reputation bar ranges per standing (1 = Hated ... 8 = Exalted). Only the
-- standing and value go over the wire; the range is rebuilt from these.
local REP_MIN = { -42000, -6000, -3000, 0, 3000, 9000, 21000, 42000 }
local REP_MAX = { -6000, -3000, 0, 3000, 9000, 21000, 42000, 42999 }

local SendAddon = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
local RegisterPrefix = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
RegisterPrefix(PREFIX)

local online = {}       -- character name -> account ID, for linked characters online now
local pinged = {}       -- character name -> time() of our last whisper to it
local pendingLink = {}  -- lowercased name -> true while a link request is out
local demandPeers = {}  -- character name -> true if its install shares demand (sent dHave)
local salesPeers = {}   -- character name -> true if its install shares the Sales log (sent sHave)
local invPeers = {}     -- character name -> true if its install shares bank and bags (sent iHave)
ns.SyncOnline = online

local function Links()
    ns.db.links = ns.db.links or {}
    return ns.db.links
end

local function IsLinked(account)
    return type(account) == "string" and Links()[account] ~= nil
end

-- "Name-Realm" -> "Name". Character names can't contain "-".
local function ShortName(name)
    return name and name:match("^[^%-]+") or name
end

---------------------------------------------------------------------------
-- Serializer: strings are length-prefixed, so no escaping is needed.
--   s<len>:<bytes>   n<number>;   T / F   { key value key value ... }
---------------------------------------------------------------------------
local function Serialize(v, out)
    local t = type(v)
    if t == "string" then
        out[#out + 1] = "s" .. #v .. ":" .. v
    elseif t == "number" then
        out[#out + 1] = "n" .. tostring(v) .. ";"
    elseif t == "boolean" then
        out[#out + 1] = v and "T" or "F"
    elseif t == "table" then
        out[#out + 1] = "{"
        for k, val in pairs(v) do
            local kt, vt = type(k), type(val)
            if (kt == "string" or kt == "number")
                and (vt == "string" or vt == "number" or vt == "boolean" or vt == "table") then
                Serialize(k, out)
                Serialize(val, out)
            end
        end
        out[#out + 1] = "}"
    end
end

local function Deserialize(s, pos, depth)
    depth = depth or 0
    if depth > 20 then error("too deep") end
    local c = s:sub(pos, pos)
    if c == "s" then
        local colon = s:find(":", pos, true)
        local len = colon and tonumber(s:sub(pos + 1, colon - 1))
        if not len or colon + len > #s then error("bad string") end
        return s:sub(colon + 1, colon + len), colon + len + 1
    elseif c == "n" then
        local semi = s:find(";", pos, true)
        local n = semi and tonumber(s:sub(pos + 1, semi - 1))
        if not n then error("bad number") end
        return n, semi + 1
    elseif c == "T" then
        return true, pos + 1
    elseif c == "F" then
        return false, pos + 1
    elseif c == "{" then
        local t = {}
        pos = pos + 1
        while s:sub(pos, pos) ~= "}" do
            if pos > #s then error("unterminated table") end
            local k, v
            k, pos = Deserialize(s, pos, depth + 1)
            v, pos = Deserialize(s, pos, depth + 1)
            t[k] = v
        end
        return t, pos + 1
    end
    error("bad value")
end

---------------------------------------------------------------------------
-- Transport: payloads are serialized, split into chunks, and sent one
-- message at a time from a queue.
--   message = "<seq>\t<part>\t<total>\t<chunk>"
---------------------------------------------------------------------------
local queue, sending, seq = {}, false, 0

-- Result codes that mean "try again shortly" (newer clients return an enum;
-- older ones return false on any failure).
local RETRY = { [3] = true, [8] = true }   -- AddonMessageThrottle, ChannelThrottle

local function Pump()
    local item = queue[1]
    if not item then
        sending = false
        return
    end
    local result = SendAddon(PREFIX, item.text, "WHISPER", item.target)
    if result == nil or result == true or result == 0 then
        table.remove(queue, 1)
        C_Timer.After(SEND_INTERVAL, Pump)
    else
        item.tries = (item.tries or 0) + 1
        if item.tries >= 5 or (type(result) == "number" and not RETRY[result]) then
            table.remove(queue, 1)
        end
        C_Timer.After(1.5, Pump)
    end
end

local function Send(target, payload)
    local out = {}
    Serialize(payload, out)
    local data = table.concat(out)
    seq = (seq % 9999) + 1
    local total = math.max(1, math.ceil(#data / CHUNK))
    for i = 1, total do
        queue[#queue + 1] = {
            target = target,
            text = seq .. "\t" .. i .. "\t" .. total .. "\t" .. data:sub((i - 1) * CHUNK + 1, i * CHUNK),
        }
    end
    pinged[target] = time()
    if not sending then
        sending = true
        Pump()
    end
end

local buffers = {}   -- "<sender>:<seq>" -> partially received payload
local handlers = {}

ns.On("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
    local IsSecret = ns.API.IsSecret
    if IsSecret(prefix) or IsSecret(text) or IsSecret(channel) or IsSecret(sender) then return end
    if prefix ~= PREFIX or channel ~= "WHISPER" then return end
    local from = ShortName(sender)
    if not from or from == UnitName("player") then return end

    local id, part, total, chunk = text:match("^(%d+)\t(%d+)\t(%d+)\t(.*)$")
    part, total = tonumber(part), tonumber(total)
    if not id or not part or not total or total > 1000 or part < 1 or part > total then return end

    local bkey = from .. ":" .. id
    local buf = buffers[bkey]
    if not buf then
        buf = { total = total, got = 0, parts = {}, started = GetTime() }
        buffers[bkey] = buf
    end
    if not buf.parts[part] then
        buf.parts[part] = chunk
        buf.got = buf.got + 1
    end
    if buf.got < buf.total then return end
    buffers[bkey] = nil

    local ok, payload = pcall(Deserialize, table.concat(buf.parts), 1)
    if ok and type(payload) == "table" and type(payload.type) == "string" and handlers[payload.type] then
        handlers[payload.type](from, payload)
    end
end)

---------------------------------------------------------------------------
-- Character records on the wire (compact, positional)
---------------------------------------------------------------------------
local function Pack(c)
    local reps = {}
    -- "standing:value:order:section" (order/section may be empty)
    for name, r in pairs(c.reps or {}) do
        if type(r) == "table" and r.standing and r.value then
            reps[name] = r.standing .. ":" .. r.value .. ":" .. (r.order or "") .. ":" .. (r.group or "")
        end
    end
    local cds = {}
    for k, cd in pairs(c.cooldowns or {}) do
        if type(cd) == "table" then cds[k] = { cd.name, cd.readyAt } end
    end
    -- [12] is the install the character belongs to, so a record passed on
    -- to a third install keeps its owner (older versions ignore it).
    return { c.name, c.realm, c.class, c.level, c.faction, c.lastSeen, c.gold, c.guid, c.repsScanned, reps, cds,
        c.account }
end

local function Unpack(p, account)
    if type(p) ~= "table" or type(p[1]) ~= "string" or type(p[2]) ~= "string" then return end
    -- The owning install, when the sender passes on a character it learned
    -- from another install. Older versions don't send it: then it's the sender's.
    local origin = p[12]
    if type(origin) == "string" and #origin <= 32 and origin:match("^%x+$") then
        account = origin
    end
    local c = {
        name = p[1], realm = p[2],
        class = type(p[3]) == "string" and p[3] or nil,
        level = type(p[4]) == "number" and p[4] or nil,
        faction = type(p[5]) == "string" and p[5] or nil,
        lastSeen = type(p[6]) == "number" and p[6] or 0,
        gold = type(p[7]) == "number" and p[7] or 0,
        guid = type(p[8]) == "string" and p[8] or nil,
        repsScanned = type(p[9]) == "number" and p[9] or nil,
        account = account,
        reps = {},
        cooldowns = {},
    }
    if type(p[10]) == "table" then
        for name, packed in pairs(p[10]) do
            -- Older versions sent only "standing:value"; the rest is optional.
            local s, v, rest = tostring(packed):match("^(%d+):(%-?%d+):?(.*)$")
            local order, group = (rest or ""):match("^(%d*):?(.*)$")
            s, v = tonumber(s), tonumber(v)
            if type(name) == "string" and s and v and REP_MIN[s] then
                c.reps[name] = {
                    standing = s, value = v, min = REP_MIN[s], max = REP_MAX[s],
                    order = tonumber(order),
                    group = (group and group ~= "") and group or nil,
                }
            end
        end
    end
    if type(p[11]) == "table" then
        for k, cd in pairs(p[11]) do
            if type(cd) == "table" and type(cd[1]) == "string" and type(cd[2]) == "number" then
                local readyAt = cd[2]
                -- An older build may send a cooldown ~50 days too long.
                if ns.FixCooldownReadyAt then readyAt = ns.FixCooldownReadyAt(readyAt) end
                c.cooldowns[k] = { name = cd[1], readyAt = readyAt }
            end
        end
    end
    return c
end

-- Synced fields copied onto a character this install has also played.
local SYNCED = { "class", "level", "faction", "lastSeen", "gold", "guid", "repsScanned" }

-- Stores a record received from a linked install, if it's newer than ours.
-- The character you're logged into is never touched. A character this
-- install has also played keeps its own record (gold history, GPH session,
-- recipes...) and only takes the synced stats, when they're newer (it was
-- played more recently on another PC).
local function Accept(key, c)
    local db = ns.db
    if key == ns.CharKey() or key ~= c.realm .. "-" .. c.name then return false end
    -- One of our own characters passed back to us: we already have the real one.
    if c.account == db.accountId then return false end
    local existing = db.chars[key]
    if type(existing) ~= "table" then existing = nil end
    local deletedAt = db.deleted[key]
    if deletedAt and c.lastSeen <= deletedAt then return false end
    if existing and existing.account == db.accountId then
        if c.lastSeen <= (tonumber(existing.lastSeen) or 0) then return false end
        if existing.guid and c.guid and existing.guid ~= c.guid then return false end
        for _, f in ipairs(SYNCED) do
            if c[f] ~= nil then existing[f] = c[f] end
        end
        -- Keep our reputations if the other PC hasn't scanned any.
        if next(c.reps) then existing.reps = c.reps end
        -- Cooldowns merge per recipe: the other PC may not track them all.
        if type(existing.cooldowns) ~= "table" then existing.cooldowns = {} end
        for k, cd in pairs(c.cooldowns) do existing.cooldowns[k] = cd end
        if ns.RecordGold then ns.RecordGold(existing, c.gold, c.lastSeen) end
        return true
    end
    if existing and (tonumber(existing.lastSeen) or 0) > c.lastSeen then return false end
    -- Same character under another key (renamed, or saved before the realm
    -- name was known): keep whichever copy is newer.
    if c.guid then
        for otherKey, other in pairs(db.chars) do
            if otherKey ~= key and type(other) == "table" and other.guid == c.guid
                and other.account ~= db.accountId and (tonumber(other.lastSeen) or 0) > c.lastSeen then
                return false
            end
        end
    end
    -- Gold history isn't sent; keep ours and add this snapshot to it.
    c.goldHistory = existing and existing.goldHistory
    if ns.RecordGold then ns.RecordGold(c, c.gold, c.lastSeen) end
    db.chars[key] = c
    db.deleted[key] = nil
    if c.guid then
        for otherKey, other in pairs(db.chars) do
            if otherKey ~= key and type(other) == "table" and other.guid == c.guid
                and other.account ~= db.accountId then
                db.chars[otherKey] = nil
            end
        end
    end
    return true
end

-- A character record read from another PC's saved data (PCSync.lua), taken
-- through the same rules as one that came over the in-game sync: it is
-- packed and unpacked like a DATA message, so only the synced fields come
-- across. account = that PC's install ID. noOrigin: a backup of this very
-- install (PC sync rescue), so the owner it names is ignored. Returns true
-- if anything changed.
function ns.SyncImportChar(key, raw, account, noOrigin)
    if type(key) ~= "string" or #key > 80 or type(raw) ~= "table" or type(account) ~= "string" then return false end
    if type(ns.db.chars) ~= "table" or type(ns.db.deleted) ~= "table" then return false end
    local clean = {}
    for k, v in pairs(raw) do clean[k] = v end
    if type(clean.reps) ~= "table" then clean.reps = nil end
    if type(clean.cooldowns) ~= "table" then clean.cooldowns = nil end
    if noOrigin then clean.account = nil end
    local c = Unpack(Pack(clean), account)
    if not c then return false end
    -- Nothing newer than what we hold: not an update (Accept would still
    -- store an equal copy of another install's character).
    local held = ns.db.chars[key]
    if type(held) == "table" and (tonumber(held.lastSeen) or 0) >= c.lastSeen then return false end
    return Accept(key, c) and true or false
end

---------------------------------------------------------------------------
-- Protocol
--   PING      "are you there?"  -> reply HELLO
--   HELLO     lists what we already have -> reply with newer DATA (+ HELLO back)
--   DATA      one character record
--   LINKREQ / LINKOK   one-time pairing of two accounts
--   BYE       logging out
--   DEMAND    one page of a week of the history of what people asked for (TradeDemand.lua).
--             HELLO's dHave lists the weeks we already hold; versions
--             without it get no DEMAND messages (and would ignore them).
--   SALES     one day page of the Sales tab's log (Sales.lua). HELLO's sHave
--             lists the days we already hold, same as dHave.
--   INV       one character's bank and bags (Bank.lua). HELLO's iHave lists
--             the snapshots we hold ({ [key] = rev }); newer ones come back.
--             Versions without it get no INV messages.
--   AHOFFER / AHGET / AHPAGE   an Auctionator scan, asked for page by page (AHShare.lua)
--   REGS      repeat customers (Regulars.lua): r = { [name] = "v:g:f:l" },
--             plus optional p = { [name] = no-tips } (older versions ignore it).
--             HELLO's rHave is the newest "last seen" we hold from that
--             account; it answers with newer records only. Also sent live
--             after a counted trade. Versions without it ignore both.
---------------------------------------------------------------------------
local function MarkOnline(name, account)
    if not online[name] then
        ns.Print("syncing with " .. name .. " (your linked account).")
    end
    online[name] = account
    Links()[account].name = name
end

local function SendHello(target, isReply, account)
    -- Every character we hold, our own too: the other side then sends only
    -- what's newer (including characters we've played that it saw later).
    local have = {}
    for key, c in pairs(ns.db.chars) do
        if type(c) == "table" then have[key] = tonumber(c.lastSeen) or 0 end
    end
    local dHave = ns.DemandHave and ns.DemandHave(online[target] or account) or nil
    local sHave = ns.SalesHave and ns.SalesHave(online[target] or account) or nil
    local rHave = ns.RegularsHave and ns.RegularsHave(online[target] or account) or nil
    local iHave = ns.InvHave and ns.InvHave() or nil
    Send(target, { type = "HELLO", account = ns.db.accountId, reply = isReply or nil, have = have, dHave = dHave,
        sHave = sHave, rHave = rHave, iHave = iHave, build = ns.BUILD, ver = ns.AddonVersion and ns.AddonVersion() or nil })
end

local lastLive   -- serialized current character as last sent live

handlers.PING = function(from, p)
    if not IsLinked(p.account) then return end
    MarkOnline(from, p.account)
    SendHello(from)
end

handlers.HELLO = function(from, p)
    if not IsLinked(p.account) then return end
    MarkOnline(from, p.account)
    -- Its build stamp (newer installs only): tells us if an update is out.
    if ns.NoteVersion then ns.NoteVersion(from, p.build, p.ver, true) end
    local have = type(p.have) == "table" and p.have or {}
    local currentKey = ns.CharKey()
    -- Our own characters first, then the ones we hold from other installs
    -- (so a new PC gets alts it has never logged in to). Never send a
    -- character back to the install it belongs to.
    local relay, count = {}, 0
    for key, c in pairs(ns.db.chars) do
        local theirs = tonumber(have[key]) or -1
        if type(c) == "table" and type(c.name) == "string" and type(c.realm) == "string"
            and c.account ~= p.account and (tonumber(c.lastSeen) or 0) > theirs then
            if c.account == ns.db.accountId then
                local rec = Pack(c)
                Send(from, { type = "DATA", account = ns.db.accountId, key = key, rec = rec })
                count = count + 1
                if key == currentKey then
                    local out = {}
                    Serialize(rec, out)
                    lastLive = table.concat(out)
                end
            else
                relay[#relay + 1] = key
            end
        end
    end
    for _, key in ipairs(relay) do
        Send(from, { type = "DATA", account = ns.db.accountId, key = key, rec = Pack(ns.db.chars[key]) })
    end
    count = count + #relay
    if count >= 5 then
        ns.Print("sending " .. count .. " characters to " .. from .. " (can take a minute).")
    end
    if not p.reply then SendHello(from, true) end
    -- Demand history last: the first exchange can be long, and character
    -- data shouldn't wait behind it.
    if type(p.dHave) == "table" and ns.DemandFull then
        demandPeers[from] = true
        for _, page in ipairs(ns.DemandFull(p.dHave)) do
            page.type, page.account = "DEMAND", ns.db.accountId
            Send(from, page)
        end
    end
    if type(p.sHave) == "table" and ns.SalesFull then
        salesPeers[from] = true
        for _, page in ipairs(ns.SalesFull(p.sHave)) do
            page.type, page.account = "SALES", ns.db.accountId
            Send(from, page)
        end
    end
    -- Repeat customers newer than what they hold (Regulars.lua).
    if type(p.rHave) == "number" and ns.RegularsFull then
        for _, page in ipairs(ns.RegularsFull(p.rHave)) do
            page.type, page.account = "REGS", ns.db.accountId
            Send(from, page)
        end
    end
    -- Bank and bags newer than what they hold (Bank.lua).
    if type(p.iHave) == "table" and ns.InvFull then
        invPeers[from] = true
        for _, page in ipairs(ns.InvFull(p.iHave, p.account)) do
            page.type, page.account = "INV", ns.db.accountId
            Send(from, page)
        end
    end
    -- Last: the auction house scan we have (AHShare.lua). They ask for it if it's newer.
    if ns.AHShareOffer then ns.AHShareOffer(from) end
end

handlers.SALES = function(from, p)
    if not IsLinked(p.account) then return end
    MarkOnline(from, p.account)
    if ns.SalesMerge then ns.SalesMerge(p.account, p) end
    if ns.RefreshUI then ns.RefreshUI() end
end

handlers.DEMAND = function(from, p)
    if not IsLinked(p.account) then return end
    MarkOnline(from, p.account)
    if ns.DemandMerge then ns.DemandMerge(p.account, p) end
end

handlers.DATA = function(from, p)
    if not IsLinked(p.account) or type(p.key) ~= "string" then return end
    MarkOnline(from, p.account)
    local c = Unpack(p.rec, p.account)
    if c and Accept(p.key, c) then
        if ns.RefreshUI then ns.RefreshUI() end
    end
end

handlers.BYE = function(from, p)
    if IsLinked(p.account) then online[from], demandPeers[from], salesPeers[from], invPeers[from] = nil, nil, nil, nil end
end

-- For other modules (Keybinds.lua) to add their own message types. The link
-- check and MarkOnline run here, so a module can't forget them: fn only
-- ever sees messages from a linked account. Old versions ignore types they
-- don't know, so new types don't break them.
function ns.SyncRegister(msgType, fn)
    handlers[msgType] = function(from, p)
        if not IsLinked(p.account) then return end
        MarkOnline(from, p.account)
        fn(from, p)
    end
end

-- Sends payload (a table with a type) to one linked character, or to every
-- linked character online now. Returns how many it was sent to.
function ns.SyncSend(payload, target)
    payload.account = ns.db.accountId
    if target then
        if not online[target] then return 0 end
        Send(target, payload)
        return 1
    end
    local n = 0
    for name in pairs(online) do
        Send(name, payload)
        n = n + 1
    end
    return n
end

local function GoneOffline(name)
    online[name] = nil
    demandPeers[name] = nil
    salesPeers[name] = nil
    invPeers[name] = nil
    for i = #queue, 2, -1 do
        if queue[i].target == name then table.remove(queue, i) end
    end
end

StaticPopupDialogs["POOGEYTOOLS_LINK"] = {
    text = "%s wants to link Poogey Tools with this account.\n\n"
        .. "Only accept if that's your own other account: both accounts will "
        .. "share every character's gold, reputation, cooldowns, bank and bags, the Demand and Sales history, auction house scans, and your regular customers.",
    button1 = ACCEPT or "Accept",
    button2 = DECLINE or "Decline",
    OnAccept = function(_, data)
        Links()[data.account] = { name = data.from, at = time() }
        Send(data.from, { type = "LINKOK", account = ns.db.accountId })
        ns.Print("linked with " .. data.from .. "'s account. Syncing now.")
        -- The requesting side waits for this HELLO, so only one full exchange runs.
        SendHello(data.from, nil, data.account)
    end,
    timeout = 60,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

handlers.LINKREQ = function(from, p)
    if type(p.account) ~= "string" or p.account == ns.db.accountId then return end
    if IsLinked(p.account) then
        -- Already linked (e.g. the other side reinstalled): confirm and sync.
        Send(from, { type = "LINKOK", account = ns.db.accountId })
        SendHello(from, nil, p.account)
        return
    end
    StaticPopup_Show("POOGEYTOOLS_LINK", from, nil, { from = from, account = p.account })
end

handlers.LINKOK = function(from, p)
    if not pendingLink[from:lower()] or type(p.account) ~= "string" then return end
    pendingLink[from:lower()] = nil
    Links()[p.account] = { name = from, at = time() }
    ns.Print("linked with " .. from .. "'s account. Syncing now.")
end

---------------------------------------------------------------------------
-- Finding the other account: whisper a PING to its known characters on
-- this realm and faction. Offline ones produce "No player named ..."
-- system messages, which are hidden below.
---------------------------------------------------------------------------
local function PingPartners()
    local links = Links()
    if not next(links) then return 0 end
    local realm, faction = ns.RealmName(), UnitFactionGroup("player")
    local targets = {}
    for _, c in pairs(ns.db.chars) do
        if c.account and links[c.account] and c.name and c.realm == realm
            and (not c.faction or c.faction == faction) then
            targets[c.name] = true
        end
    end
    for _, link in pairs(links) do
        if link.name then targets[link.name] = true end
    end
    local count = 0
    for name in pairs(targets) do
        if not online[name] then
            Send(name, { type = "PING", account = ns.db.accountId })
            count = count + 1
        end
    end
    return count
end

local notFoundPattern
if ERR_CHAT_PLAYER_NOT_FOUND_S then
    local escaped = ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    notFoundPattern = "^" .. escaped:gsub("%%%%s", "(.+)") .. "$"
end

local AddFilter = ChatFrame_AddMessageEventFilter or function() end
AddFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
    -- Secret (hidden) messages can't be pattern-matched; leave them alone.
    if not notFoundPattern or type(msg) ~= "string" or ns.API.IsSecret(msg) then return false end
    local name = msg:match(notFoundPattern)
    if not name then return false end
    name = ShortName(name)
    if pendingLink[name:lower()] then
        pendingLink[name:lower()] = nil
        ns.Print(name .. " isn't online, so the link request wasn't delivered.")
        GoneOffline(name)
        return true
    end
    local t = pinged[name]
    if online[name] or (t and time() - t < 60) then
        GoneOffline(name)
        return true
    end
    return false
end)

---------------------------------------------------------------------------
-- Live updates and lifecycle
---------------------------------------------------------------------------
local function LiveUpdate()
    -- Drop half-received payloads that will never finish.
    local now = GetTime()
    for k, buf in pairs(buffers) do
        if now - buf.started > 120 then buffers[k] = nil end
    end

    if not next(online) then
        if ns.DemandClearLive then ns.DemandClearLive() end
        return
    end
    -- New demand this week (only to installs that share it).
    local pages = ns.DemandLive and ns.DemandLive()
    if pages then
        for name in pairs(online) do
            if demandPeers[name] then
                for _, page in ipairs(pages) do
                    page.type, page.account = "DEMAND", ns.db.accountId
                    Send(name, page)
                end
            end
        end
    end
    -- Sales days that changed (every few minutes; only to installs that share them).
    local sPages = ns.SalesLive and ns.SalesLive()
    if sPages then
        for name in pairs(online) do
            if salesPeers[name] then
                for _, page in ipairs(sPages) do
                    page.type, page.account = "SALES", ns.db.accountId
                    Send(name, page)
                end
            end
        end
    end
    -- This character's bank or bags changed (Bank.lua decides how often).
    local inv = ns.InvLive and ns.InvLive()
    if inv then
        inv.account = ns.db.accountId
        for name in pairs(online) do
            if invPeers[name] then Send(name, inv) end
        end
    end
    local c, key = ns.CurrentChar()
    local rec = Pack(c)
    local out = {}
    Serialize(rec, out)
    local text = table.concat(out)
    if text == lastLive then return end
    lastLive = text
    for name in pairs(online) do
        Send(name, { type = "DATA", account = ns.db.accountId, key = key, rec = rec })
    end
end

ns.On("PLAYER_LOGIN", function()
    -- Give the other modules a moment to record gold, reps and cooldowns.
    C_Timer.After(10, PingPartners)
    C_Timer.NewTicker(LIVE_INTERVAL, ns.Safe(LiveUpdate))
end)

ns.On("PLAYER_LOGOUT", function()
    -- Sent directly rather than queued: the client is closing.
    local out = {}
    Serialize({ type = "BYE", account = ns.db.accountId }, out)
    local text = "1\t1\t1\t" .. table.concat(out)
    for name in pairs(online) do
        SendAddon(PREFIX, text, "WHISPER", name)
    end
end)

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
ns.AddCommand("link", "<character> link with your other account (or show links)", function(arg)
    arg = ShortName(strtrim(arg or ""))
    if not arg or arg == "" then
        local any = false
        for _, link in pairs(Links()) do
            any = true
            local status = (link.name and online[link.name]) and "|cff00ff00online|r" or "offline"
            ns.Print("linked account, last seen as " .. (link.name or "?") .. ": " .. status)
        end
        if not any then
            ns.Print("no linked accounts. Log in on both accounts, then type /poogey link <name of the other character>.")
        end
        return
    end
    if arg:lower() == UnitName("player"):lower() then
        ns.Print("that's this character. Use the name of a character on your other account.")
        return
    end
    pendingLink[arg:lower()] = true
    Send(arg, { type = "LINKREQ", account = ns.db.accountId })
    ns.Print("link request sent to " .. arg .. ". Accept the popup on your other account.")
end)

ns.AddCommand("unlink", "stop syncing with all linked accounts (keeps saved data)", function()
    ns.db.links = {}
    wipe(online)
    wipe(demandPeers)
    wipe(salesPeers)
    wipe(invPeers)
    ns.Print("unlinked. Characters already synced stay listed; delete them in Settings > Characters if you like.")
end)

ns.AddCommand("sync", "look for your linked account now", function()
    local n = PingPartners()
    if n == 0 and not next(online) then
        ns.Print("no linked accounts to look for. Use /poogey link <name> first.")
    elseif n == 0 then
        ns.Print("already syncing.")
    else
        ns.Print("looking for your other account...")
    end
end)
