-- PoogeyTools: Key binding sync
-- Keeps the Key Bindings screen the same on both linked accounts. Off until
-- the player turns it on (on both accounts). Two-way: the most recent change
-- wins for the whole set.
--
-- Nothing is stamped as a "change" at login or while sync is off, so turning
-- it on never overwrites anything by itself. The first copy happens when the
-- player types /poogey keys push on the account whose bindings they want to
-- keep. After that, a change made on either account is sent to the other.
--
-- Only the account-wide set is synced; characters using "Character Specific
-- Key Bindings" are left alone. Nothing is changed in combat or while the
-- Key Bindings screen is open; an incoming set waits until both are over.
--
-- Saved data (all optional, nil by default):
--   db.settings.syncKeybinds  true = on
--   db.keybinds = {
--     at      = time of the newest change (0 = none yet),
--     binds   = { [key] = command } as last read from the client,
--     foreign = { [key] = command } from the other account whose command
--               doesn't exist here (an addon only installed there). Kept and
--               sent back, so a round trip doesn't lose them.
--     seen    = { [command] = true } commands ever received from the other
--               account. A local key is only unbound for a command the other
--               account knows about, so addon-only bindings here survive.
--     from, got = who sent the last set we applied, and when.
--     dirty   = true if keys were changed while sync was off (after the
--               first sync); turning sync back on counts that as newest.
--   }
--   db.keybindsBackup = { saved = time(), binds = {...} } the set from before
--               the last automatic update, for /poogey keys undo.

local _, ns = ...
local api = ns.API

local CHECK_DELAY = 3     -- seconds to wait after a change before reading it
local LOGIN_GRACE = 15    -- seconds after login in which changes aren't stamped
local MAX_ENTRIES = 1000
local MAX_SEEN = 2000
local MAX_FUTURE = 86400  -- ignore sets stamped more than a day ahead

local ready = false       -- bindings are loaded this session
local readyAt = 0
local pending             -- incoming set waiting for combat / the screen
local polling = false
local partnerAt = {}      -- partner name -> its keysAt from HELLO (sync on there)
local lastSent = {}       -- partner name -> { at, GetTime() } of our last send
local checkGen = 0
local checkPending = false
local lastResult          -- text about the last apply, for /poogey keys

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function Enabled()
    return ns.db and ns.db.settings.syncKeybinds == true
end

local function State()
    local k = ns.db.keybinds
    if type(k) ~= "table" then
        k = {}
        ns.db.keybinds = k
    end
    if type(k.at) ~= "number" then k.at = 0 end
    if type(k.binds) ~= "table" then k.binds = {} end
    if type(k.foreign) ~= "table" then k.foreign = {} end
    if type(k.seen) ~= "table" then k.seen = {} end
    return k
end

-- Ready to read and change this character's (account-wide) bindings.
local function Usable()
    return ready and api.CanBind() and not api.UsesCharacterBindings()
end

local function Active()
    return Enabled() and Usable()
end

local function SameSet(a, b)
    for key, cmd in pairs(a) do
        if b[key] ~= cmd then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

local function Count(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

local function ValidText(s, maxLen)
    return type(s) == "string" and s ~= "" and #s <= maxLen and not s:find("[%c|]")
end

-- Reads the client's bindings into saved data. Returns true if they differ
-- from what was saved. With stamp, a difference counts as a new change.
local function Capture(stamp)
    local k = State()
    local binds, commands = api.ReadBindings()
    -- A key bound here now, or a command that exists here now, wins over
    -- an entry kept from the other account.
    for key, cmd in pairs(k.foreign) do
        if binds[key] or commands[cmd] then k.foreign[key] = nil end
    end
    local changed = not SameSet(binds, k.binds)
    k.binds = binds
    if changed and stamp then
        -- Always move forward, even if this PC's clock is behind the other's.
        k.at = math.max(time(), k.at + 1)
    end
    return changed
end

-- What we send: our bindings plus the kept entries from the other account.
local function Outgoing(k)
    local out = {}
    for key, cmd in pairs(k.foreign) do out[key] = cmd end
    for key, cmd in pairs(k.binds) do out[key] = cmd end
    return out
end

---------------------------------------------------------------------------
-- Sending
---------------------------------------------------------------------------
local function SendKeys(name)
    if not ns.SyncSend then return end
    local k = State()
    ns.SyncSend(name, { type = "KEYS", account = ns.db.accountId, at = k.at, binds = Outgoing(k) })
    lastSent[name] = { k.at, GetTime() }
    partnerAt[name] = k.at
end

-- Whether a partner reporting theirAt should get our set. The same set
-- isn't sent twice within a minute (several HELLOs can arrive together);
-- after that it's sent again, in case the first one got lost.
local function ShouldSend(name, theirAt)
    local k = State()
    if not theirAt or theirAt >= k.at then return false end
    local last = lastSent[name]
    return not (last and last[1] == k.at and GetTime() - last[2] < 60)
end

-- Sends our set to every online partner that has sync on and an older set.
-- Returns how many it was sent to.
local function SendToPartners()
    local n = 0
    for name in pairs(ns.SyncOnline or {}) do
        if ShouldSend(name, partnerAt[name]) then
            SendKeys(name)
            n = n + 1
        end
    end
    return n
end

-- Asks online partners for their state (their HELLO reply carries keysAt).
local function HelloPartners()
    if not ns.SyncHello then return end
    for name in pairs(ns.SyncOnline or {}) do ns.SyncHello(name) end
end

-- Called by Sync.lua when building a HELLO: our keysAt, or nil when sync
-- is off here (the other side then never sends us its bindings).
function ns.KeybindsHelloAt()
    if not Active() then return nil end
    return State().at
end

-- Called by Sync.lua for every HELLO from a linked account.
function ns.KeybindsOnHello(from, keysAt)
    if type(keysAt) ~= "number" then
        partnerAt[from] = nil   -- old version, or sync off there
        return
    end
    partnerAt[from] = keysAt
    if Active() and ShouldSend(from, keysAt) then
        SendKeys(from)
    end
end

---------------------------------------------------------------------------
-- Applying a set from the other account
---------------------------------------------------------------------------
local function TrySetBinding(key, cmd)
    local ok, res
    if cmd then
        ok, res = pcall(SetBinding, key, cmd)
    else
        ok, res = pcall(SetBinding, key)
    end
    return ok and res ~= false
end

local function SaveCurrentSet()
    local set = (GetCurrentBindingSet and GetCurrentBindingSet()) or ACCOUNT_BINDINGS or 1
    pcall(SaveBindings, set)
end

-- Makes the client's bindings match target ({ [key] = command }). keep(key,
-- cmd) decides whether a local binding missing from target survives.
-- Returns changes, failures.
local function MakeBindings(target, keep)
    local current, commands = api.ReadBindings()
    local changes, fails = 0, 0
    -- Unbind first, then bind.
    for key, cmd in pairs(current) do
        local want = target[key]
        -- Keys getting a command that exists here are rebound below. Others
        -- (unbound there, or for a command missing here) are freed unless
        -- keep() says the local binding should stay.
        if want ~= cmd and not (want and commands[want]) and not keep(key, cmd) then
            if TrySetBinding(key) then changes = changes + 1 else fails = fails + 1 end
        end
    end
    for key, cmd in pairs(target) do
        if commands[cmd] and current[key] ~= cmd then
            if TrySetBinding(key, cmd) then changes = changes + 1 else fails = fails + 1 end
        end
    end
    if changes > 0 then SaveCurrentSet() end
    return changes, fails, current
end

local function Apply(inc)
    local k = State()
    local incCmds = {}
    for _, cmd in pairs(inc.binds) do incCmds[cmd] = true end

    -- A local key is unbound only for a command the other account knows
    -- (it's in this set, or came in an earlier one). Otherwise it's
    -- probably an addon the other account doesn't have: keep it.
    local changes, fails, before = MakeBindings(inc.binds, function(_, cmd)
        return not incCmds[cmd] and not k.seen[cmd]
    end)

    local nSeen = Count(k.seen)
    for cmd in pairs(incCmds) do
        if not k.seen[cmd] and nSeen < MAX_SEEN then
            k.seen[cmd] = true
            nSeen = nSeen + 1
        end
    end
    local _, commands = api.ReadBindings()
    k.foreign = {}
    for key, cmd in pairs(inc.binds) do
        if not commands[cmd] then k.foreign[key] = cmd end
    end
    -- Read back what the client now has; this is what stops the change
    -- from being sent straight back as a "new" local change.
    Capture(false)
    k.at = math.max(k.at, inc.at)
    k.from, k.got = inc.from, time()
    k.dirty = nil

    if changes > 0 then
        ns.db.keybindsBackup = { saved = time(), binds = before }
        ns.Print("key bindings updated from " .. inc.from .. " (" .. changes .. " changed). "
            .. "|cffffd100/poogey keys undo|r puts your old ones back.")
    end
    lastResult = date("%H:%M", time()) .. ": " .. changes .. " changed"
        .. (fails > 0 and (", " .. fails .. " couldn't be set") or "")
        .. " (from " .. inc.from .. ")"
end

local TryApply

local function Poll()
    polling = false
    TryApply()
end

TryApply = function()
    if not pending then return end
    if not Enabled() then
        pending = nil
        return
    end
    if not ready then return end   -- tried again once bindings load
    if not Usable() then
        -- Character-specific bindings here: leave them alone. The other
        -- account sends again next time both log in on account bindings.
        pending = nil
        return
    end
    if pending.at <= State().at then
        pending = nil
        return
    end
    -- Also wait while a local change is still being read, so it isn't
    -- overwritten before it gets its timestamp.
    if api.InCombat() or api.KeyBindingScreenOpen() or checkPending then
        if not polling then
            polling = true
            C_Timer.After(2, ns.Safe(Poll))
        end
        return
    end
    local inc = pending
    pending = nil
    Apply(inc)
end

local function ReadIncoming(p)
    local at = tonumber(p.at)
    if not at or at <= 0 or at > time() + MAX_FUTURE then return end
    if type(p.binds) ~= "table" then return end
    local binds, n = {}, 0
    for key, cmd in pairs(p.binds) do
        if ValidText(key, 64) and ValidText(cmd, 128) then
            n = n + 1
            if n > MAX_ENTRIES then return end
            binds[key] = cmd
        end
    end
    return at, binds
end

local function OnKeys(from, p)
    if not Enabled() or not ns.SyncIsLinked or not ns.SyncIsLinked(p.account) then return end
    local at, binds = ReadIncoming(p)
    if not at then return end
    partnerAt[from] = math.max(partnerAt[from] or 0, at)
    if pending and pending.at >= at then return end
    pending = { from = from, at = at, binds = binds }
    TryApply()
end

if ns.SyncHandlers then
    ns.SyncHandlers.KEYS = function(from, p)
        local ok, err = pcall(OnKeys, from, p)
        if not ok then ns.ReportError(err) end
    end
end

---------------------------------------------------------------------------
-- Watching for local changes
---------------------------------------------------------------------------
local ScheduleCheck

local function Check()
    checkPending = false
    if not Usable() then return end
    -- The screen may still be cancelled; read the result once it's closed.
    if api.KeyBindingScreenOpen() then
        ScheduleCheck()
        return
    end
    -- Before the first push nothing is stamped, so turning sync on never
    -- takes the other account's bindings until the player chooses with push.
    local k = State()
    local userChange = (GetTime() - readyAt > LOGIN_GRACE) and k.at > 0
    local stamp = userChange and Enabled()
    if Capture(stamp) then
        if stamp then
            k.dirty = nil
            SendToPartners()
        elseif userChange then
            k.dirty = true
        end
    end
end

ScheduleCheck = function()
    checkGen = checkGen + 1
    checkPending = true
    local gen = checkGen
    C_Timer.After(CHECK_DELAY, ns.Safe(function()
        if gen == checkGen then Check() end
    end))
end

local function MarkReady()
    if ready or not ns.db then return end
    ready = true
    readyAt = GetTime()
    -- Whatever is loaded at login is the baseline, never a "change".
    if Usable() then Capture(false) end
    TryApply()
    if Active() and next(ns.SyncOnline or {}) then HelloPartners() end
end

ns.On("UPDATE_BINDINGS", function()
    if not ns.db then return end
    if not ready then
        MarkReady()
    else
        ScheduleCheck()
    end
end)

ns.On("PLAYER_LOGIN", function()
    -- In case this client never sends UPDATE_BINDINGS at login.
    C_Timer.After(5, ns.Safe(MarkReady))
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    TryApply()
end)

ns.On("PLAYER_LOGOUT", function()
    -- A change made just before logging out still gets its timestamp, so
    -- it's sent next time both accounts are online.
    if checkPending then Check() end
end)

---------------------------------------------------------------------------
-- Turning it on and off, commands
---------------------------------------------------------------------------
function ns.SetKeybindSync(on)
    ns.db.settings.syncKeybinds = on and true or nil
    if on then
        -- Turning it on is not a change by itself, unless keys were changed
        -- while it was off: then those are the newest.
        if Usable() then
            local k = State()
            local changed = Capture(false)
            if k.at > 0 and (changed or k.dirty) then
                k.at = math.max(time(), k.at + 1)
                k.dirty = nil
            end
        end
    else
        pending = nil
    end
    -- Tell the other account (our HELLO carries keysAt only while on).
    HelloPartners()
    if ns.RefreshOptions then ns.RefreshOptions() end
end

local function WhyNot()
    if not api.CanBind() then return "this game client doesn't let addons change key bindings." end
    if api.UsesCharacterBindings() then
        return "this character uses Character Specific Key Bindings, so it isn't synced. Log in on a character using the normal bindings."
    end
    if not ready then return "key bindings haven't loaded yet. Try again in a few seconds." end
end

local function Status()
    local k = State()
    ns.Print("key binding sync is " .. (Enabled() and "|cff00ff00on|r" or "off")
        .. (Enabled() and "" or " (turn on with /poogey keys on, on both accounts)") .. ".")
    local why = WhyNot()
    if why then DEFAULT_CHAT_FRAME:AddMessage("  " .. why) end
    if k.at == 0 then
        DEFAULT_CHAT_FRAME:AddMessage("  No bindings synced yet. On the account whose bindings you want to keep, type /poogey keys push.")
    else
        local fromText = (type(k.from) == "string" and type(k.got) == "number" and k.got >= k.at)
            and (", from " .. k.from) or ""
        DEFAULT_CHAT_FRAME:AddMessage("  Newest change: " .. ns.TimeAgo(k.at) .. fromText)
    end
    local any = false
    for name in pairs(ns.SyncOnline or {}) do
        any = true
        DEFAULT_CHAT_FRAME:AddMessage("  " .. name .. " is online, key sync "
            .. (partnerAt[name] and "on" or "off (or an older Poogey Tools)") .. ".")
    end
    if not any then DEFAULT_CHAT_FRAME:AddMessage("  Your other account isn't online right now.") end
    if pending then DEFAULT_CHAT_FRAME:AddMessage("  Bindings from " .. pending.from .. " are waiting until combat ends or the Key Bindings screen closes.") end
    if lastResult then DEFAULT_CHAT_FRAME:AddMessage("  Last update: " .. lastResult) end
    local foreign = Count(k.foreign)
    if foreign > 0 then
        DEFAULT_CHAT_FRAME:AddMessage("  " .. foreign .. " binding(s) from the other account are for addons not installed here (kept for it).")
    end
    local b = ns.db.keybindsBackup
    if type(b) == "table" and type(b.binds) == "table" then
        DEFAULT_CHAT_FRAME:AddMessage("  /poogey keys undo puts back your bindings from before the update "
            .. (type(b.saved) == "number" and ns.TimeAgo(b.saved) or "") .. ".")
    end
end

local function Push()
    if not Enabled() then
        ns.Print("key binding sync is off. Turn it on first: /poogey keys on (on both accounts).")
        return
    end
    local why = WhyNot()
    if why then
        ns.Print(why)
        return
    end
    local k = State()
    Capture(false)
    local newest = k.at
    for name in pairs(ns.SyncOnline or {}) do
        if partnerAt[name] then newest = math.max(newest, partnerAt[name]) end
    end
    k.at = math.max(time(), newest + 1)
    k.dirty = nil
    local n = SendToPartners()
    if n > 0 then
        ns.Print("sending this account's key bindings to your other account. It copies them in a few seconds.")
    elseif next(ns.SyncOnline or {}) then
        ns.Print("your other account is online but has key binding sync off. Type /poogey keys on there; it then copies these.")
    else
        ns.Print("these bindings are marked as the newest. Your other account copies them next time both are online with key sync on.")
    end
end

local function Undo()
    local b = ns.db.keybindsBackup
    if type(b) ~= "table" or type(b.binds) ~= "table" then
        ns.Print("nothing to undo: no key bindings have been changed by sync.")
        return
    end
    local why = WhyNot()
    if why then
        ns.Print(why)
        return
    end
    if api.InCombat() or api.KeyBindingScreenOpen() then
        ns.Print("can't change key bindings in combat or while the Key Bindings screen is open. Try again after.")
        return
    end
    pending = nil
    local target = {}
    for key, cmd in pairs(b.binds) do
        if ValidText(key, 64) and ValidText(cmd, 128) then target[key] = cmd end
    end
    -- An exact restore: anything not in the backup is unbound.
    local changes, fails, before = MakeBindings(target, function() return false end)
    -- Swap, so a second undo goes back again.
    ns.db.keybindsBackup = { saved = time(), binds = before }
    Capture(false)
    if Enabled() then
        local k = State()
        k.at = math.max(time(), k.at + 1)
        k.dirty = nil
        SendToPartners()
    elseif State().at > 0 and changes > 0 then
        State().dirty = true   -- counts as newest when sync is turned back on
    end
    ns.Print("key bindings put back (" .. changes .. " changed"
        .. (fails > 0 and (", " .. fails .. " couldn't be set") or "") .. ")"
        .. (Enabled() and "; your other account gets them too." or "."))
end

ns.AddCommand("keys", "[on|off|push|undo] sync key bindings with your other account (no word: status)", function(arg)
    arg = strtrim(arg or ""):lower()
    if arg == "on" then
        ns.SetKeybindSync(true)
        ns.Print("key binding sync is on. If this is the first time, type /poogey keys push on the account whose bindings you want to keep.")
    elseif arg == "off" then
        ns.SetKeybindSync(false)
        ns.Print("key binding sync is off. Your bindings stay as they are.")
    elseif arg == "push" then
        Push()
    elseif arg == "undo" then
        Undo()
    else
        Status()
    end
end)
