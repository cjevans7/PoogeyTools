-- PoogeyTools: Cooldowns
-- Tracks craft cooldowns (Mooncloth, transmutes, Salt Shaker, and any other
-- recipe the game reports a cooldown for) and stores them as absolute
-- real-world times, so they stay correct across characters and relogs.
--
-- Cooldown lengths are never hardcoded: they're read from the game.

local _, ns = ...

-- Recipes to track even while they're ready (so they show "Ready" instead of
-- not appearing at all). Any recipe that is on cooldown is tracked anyway.
local ALWAYS_TRACK = {
    "^Mooncloth$",
    "^Transmute",
}

-- Items with a use cooldown. Verify IDs on Wowhead if your server differs.
local TRACKED_ITEMS = {
    { id = 15846, label = "Salt Shaker" },
}

-- Craft spells checked directly at login and after any cooldown change, so a
-- cooldown is caught even if the profession window was never opened.
-- Only recorded while actually on cooldown (an unknown spell reads as 0).
local TRACKED_SPELLS = {
    18560,  -- Mooncloth
    17187,  -- Transmute: Arcanite
}

local api = ns.API
local GetItemCD = api.ItemCooldown
local GetCount = api.ItemCount
ns.cdScanInfo = { result = "profession window not opened yet" }   -- for /poogey debug

local function IsAlwaysTracked(name)
    for _, pattern in ipairs(ALWAYS_TRACK) do
        if name:find(pattern) then return true end
    end
    return false
end

-- Some classic clients report a cooldown that began before this game
-- session with its start time wrapped around 2^32 milliseconds, which reads
-- as about 49.7 days too far in the future. No craft cooldown is anywhere
-- near this long (Mooncloth, the longest, is 4 days).
local WRAP = 4294967.296          -- 2^32 ms, in seconds
local MAX_CD = 7 * 86400          -- anything longer is a bad reading

-- Converts a cooldown that the game reports in GetTime() terms (seconds
-- since the client started) into an absolute time() value.
-- Returns nil for a reading that can't be right, so the caller keeps the
-- last good value instead of storing garbage.
local function ReadyAtFromStart(start, duration)
    local now = GetTime()
    if start > now + 60 then start = start - WRAP end
    local remaining = (start + duration) - now
    if remaining <= 0 then return nil end      -- just ended: nothing to store
    if remaining > MAX_CD then
        ns.cdBadReads = (ns.cdBadReads or 0) + 1
        return nil
    end
    return time() + remaining
end

-- Seconds left as the profession window reports them, corrected for the
-- same wrap. nil means the reading is unusable.
local function SaneRemaining(remaining)
    if remaining > MAX_CD then remaining = remaining - WRAP end
    if remaining < 0 or remaining > MAX_CD then
        ns.cdBadReads = (ns.cdBadReads or 0) + 1
        return nil
    end
    return remaining
end

-- Repairs a saved readyAt that was stored with the wrap error (by an older
-- build, or by the other PC). Returns the value unchanged if it looks fine
-- or isn't clearly a wrap error.
function ns.FixCooldownReadyAt(readyAt)
    if type(readyAt) ~= "number" then return readyAt end
    local ahead = readyAt - time()
    -- A wrapped value is the real time plus ~49.7 days. Once corrected it
    -- may lie far in the past (an alt not played for weeks): that's Ready.
    -- Kept above 0, since 0 means "first seen already ready".
    if ahead > MAX_CD and ahead < WRAP + MAX_CD then
        return math.max(math.floor(readyAt - WRAP), 1)
    end
    return readyAt
end

-- spellID (optional): the recipe, so the ready box can craft it
-- (CooldownCraft.lua). Not synced; a known one is kept when none is given.
local function Store(key, label, readyAt, spellID)
    local c = ns.CurrentChar()
    c.cooldowns = c.cooldowns or {}
    local old = c.cooldowns[key]
    c.cooldowns[key] = { name = label, readyAt = math.floor(readyAt),
        spellID = spellID or (type(old) == "table" and old.spellID) or nil }
end

-- Seconds until a craft is ready when the game says it's still on cooldown
-- (saved then too), or nil when it's ready or the game won't say.
function ns.CraftCooldownLeft(name, spellID)
    local start, duration = api.SpellCooldown(spellID)
    if not (start and duration and duration > 2 and start > 0) then return nil end
    local readyAt = ReadyAtFromStart(start, duration)
    if not readyAt then return nil end
    Store(name, name, readyAt, spellID)
    return readyAt - time()
end

---------------------------------------------------------------------------
-- 1. Tradeskill window: the most reliable source. Reads every visible
--    recipe's remaining cooldown when you open a profession.
---------------------------------------------------------------------------
-- True when the open profession window isn't this character's own: someone
-- else's profession opened from a link, a guild member's, or an NPC's.
-- Its recipes and cooldowns belong to them, not to the logged-in character.
local function OthersTradeSkill()
    local T = C_TradeSkillUI
    local checks = {
        (T and T.IsTradeSkillLinked) or IsTradeSkillLinked or false,
        T and T.IsTradeSkillGuild or false,
        T and T.IsNPCCrafting or false,
    }
    for _, fn in ipairs(checks) do
        if fn then
            local ok, yes = pcall(function() return fn() and true or false end)
            if ok and yes then return true end
        end
    end
    return false
end
ns.OthersTradeSkill = OthersTradeSkill   -- also used by Leveling.lua

-- Whether this character knows Alchemy (any rank), checked by spell so it
-- works in every client language. True when the game can't tell, so a real
-- alchemist never loses tracking.
local ALCHEMY_RANKS = { 2259, 3101, 3464, 11611 }
local function KnowsAlchemy()
    for _, id in ipairs(ALCHEMY_RANKS) do
        if api.KnowsSpell(id) then return true end
    end
    -- Safety net: the skill list (any language) shows Alchemy.
    local name = api.SpellName and api.SpellName(2259)
    if name and api.ProfessionRank and api.ProfessionRank(name) then return true end
    return false
end

local function ScanTradeSkill()
    if OthersTradeSkill() then
        ns.cdScanInfo = { result = "someone else's profession window: not read", at = time() }
        return
    end
    local recipes, source = api.TradeSkillRecipes()
    if not recipes then
        ns.cdScanInfo = { result = "no profession API found on this client", at = time() }
        return
    end
    local now, stored = time(), 0
    local c = ns.CurrentChar()
    for _, r in ipairs(recipes) do
        local name, remaining = r.name, SaneRemaining(r.remaining or 0)
        -- remaining is nil for an unusable reading: keep what we had.
        if remaining and remaining > 0 then
            Store(name, name, now + remaining, r.spellID)
            stored = stored + 1
        elseif remaining and (IsAlwaysTracked(name) or (c.cooldowns and c.cooldowns[name]))
            and not (name:find("^Transmute") and not KnowsAlchemy()) then
            -- Ready (or a recipe we tracked earlier that's now off cooldown).
            Store(name, name, 0, r.spellID)
            stored = stored + 1
        end
    end
    ns.cdScanInfo = {
        result = string.format("%d recipes read via %s, %d tracked", #recipes, source, stored),
        at = now,
    }
end

-- The recipe list can arrive a moment after the window opens, so scan on
-- every update event and once more shortly after opening.
ns.On("TRADE_SKILL_SHOW", function()
    ScanTradeSkill()
    C_Timer.After(1, ns.Safe(ScanTradeSkill))
end)
ns.On("TRADE_SKILL_UPDATE", ScanTradeSkill)
ns.On("TRADE_SKILL_LIST_UPDATE", ScanTradeSkill)

---------------------------------------------------------------------------
-- 2. Casting a tracked craft: update immediately, without needing the
--    tradeskill window to be reopened.
---------------------------------------------------------------------------
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
    if unit ~= "player" or not spellID or api.IsSecret(spellID) then return end
    local name = api.SpellName(spellID)
    if not name then return end
    local c = ns.CurrentChar()
    local known = c.cooldowns and c.cooldowns[name]
    if not known and not IsAlwaysTracked(name) then return end

    -- The cooldown is applied a moment after the cast completes.
    C_Timer.After(0.5, ns.Safe(function()
        local start, duration = api.SpellCooldown(spellID)
        -- Ignore the 1.5s global cooldown; only real craft cooldowns count.
        if start and duration and duration > 2 then
            local readyAt = ReadyAtFromStart(start, duration)
            if readyAt then Store(name, name, readyAt, spellID) end
            if name:find("^Transmute") then
                -- What the ready box's Transmute line makes next time.
                local me = ns.CurrentChar()
                me.lastTransmute = name
                -- Transmutes that share this cooldown aren't ready now either.
                local others = {}
                for _, cd in pairs(me.cooldowns) do
                    if cd.name ~= name and cd.name:find("^Transmute") and cd.spellID then others[cd.name] = cd.spellID end
                end
                for other, id in pairs(others) do ns.CraftCooldownLeft(other, id) end
            end
        end
    end))
end)

-- Direct check of the known craft spells (see TRACKED_SPELLS).
local function ScanSpells()
    for _, spellID in ipairs(TRACKED_SPELLS) do
        local start, duration = api.SpellCooldown(spellID)
        if start and duration and duration > 2 and start > 0 then
            local readyAt = ReadyAtFromStart(start, duration)
            if readyAt then
                local name = api.SpellName(spellID) or ("Spell " .. spellID)
                Store(name, name, readyAt, spellID)
            end
        end
    end
end

ns.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(3, ns.Safe(ScanSpells)) end)
ns.On("SPELL_UPDATE_COOLDOWN", ScanSpells)

---------------------------------------------------------------------------
-- 3. Items with a use cooldown (Salt Shaker).
---------------------------------------------------------------------------
local function ScanItems()
    if not GetItemCD or not GetCount then return end
    for _, item in ipairs(TRACKED_ITEMS) do
        local okCount, count = pcall(GetCount, item.id)
        if okCount and type(count) == "number" and not api.IsSecret(count)
            and pcall(function() return count > 0 end) and count > 0 then
            local start, duration = GetItemCD(item.id)
            -- nil means the game won't say right now (e.g. in combat):
            -- keep what we already have rather than marking it ready.
            if start and duration then
                if duration > 2 then
                    -- A bad reading (nil) keeps the last good value.
                    local readyAt = ReadyAtFromStart(start, duration)
                    if readyAt then Store("item:" .. item.id, item.label, readyAt) end
                else
                    Store("item:" .. item.id, item.label, 0)
                end
            end
        end
    end
end

ns.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(2, ns.Safe(ScanItems)) end)

-- Ready transmutes saved on a character without Alchemy came from someone
-- else's profession window (before that was skipped). Drop them, once per
-- login, from the logged-in character only. A running timer is never
-- removed; at worst a Ready line comes back when Alchemy is opened.
local function DropStrayTransmutes()
    if KnowsAlchemy() then return end
    local c = ns.CurrentChar()
    if type(c.cooldowns) ~= "table" then return end
    local now, dropped = time(), 0
    for k, cd in pairs(c.cooldowns) do
        if type(cd) == "table" and type(cd.name) == "string" and cd.name:find("^Transmute")
            and type(cd.readyAt) == "number" and cd.readyAt <= now then
            c.cooldowns[k] = nil
            dropped = dropped + 1
        end
    end
    if dropped > 0 and ns.RefreshReadyBox then ns.RefreshReadyBox() end
end

local strayChecked = false
ns.On("PLAYER_ENTERING_WORLD", function()
    if strayChecked then return end
    strayChecked = true
    C_Timer.After(5, ns.Safe(DropStrayTransmutes))
end)
ns.On("BAG_UPDATE_COOLDOWN", ScanItems)

---------------------------------------------------------------------------
-- 4. Once per login: repair cooldowns saved with the wrap error (about 50
--    days too long) on every character, before the login summary reads them.
---------------------------------------------------------------------------
ns.On("PLAYER_LOGIN", function()
    if not (ns.db and type(ns.db.chars) == "table") then return end
    local fixed = 0
    for _, c in pairs(ns.db.chars) do
        if type(c) == "table" and type(c.cooldowns) == "table" then
            for _, cd in pairs(c.cooldowns) do
                if type(cd) == "table" and type(cd.readyAt) == "number" then
                    local v = ns.FixCooldownReadyAt(cd.readyAt)
                    if v ~= cd.readyAt then
                        cd.readyAt = v
                        fixed = fixed + 1
                    end
                end
            end
        end
    end
    ns.cdRepaired = fixed
end)

---------------------------------------------------------------------------
-- 5. Raid lockouts: what this character is saved to, kept per character as
--      chars[key].lockouts = { [instance .. ":" .. difficulty] = {
--        name, size (players), done, total (bosses), reset (time()), id } }
--    The game's list can be empty before the server has answered, so it only
--    ever adds or updates; one goes away when its reset time has passed.
--    Shown on Characters > Cooldowns and by raid mode. Not synced.
---------------------------------------------------------------------------
do
    local function Plain(v, kind) return not api.IsSecret(v) and type(v) == kind and v or nil end

    ns.On("UPDATE_INSTANCE_INFO", function()
        if not (ns.db and GetNumSavedInstances and GetSavedInstanceInfo) then return end
        local c, now, changed = ns.CurrentChar(), time(), false
        if type(c.lockouts) ~= "table" then c.lockouts = {} end
        for k, l in pairs(c.lockouts) do
            if type(l) ~= "table" or type(l.reset) ~= "number" or l.reset <= now then
                c.lockouts[k] = nil
                changed = true
            end
        end
        local okN, n = pcall(GetNumSavedInstances)
        for i = 1, okN and Plain(n, "number") or 0 do
            local ok, name, _, reset, diff, locked, _, _, isRaid, size, _, total, done, _, id = pcall(GetSavedInstanceInfo, i)
            name, reset = Plain(name, "string"), Plain(reset, "number")
            if ok and name and reset and reset > 0 and Plain(locked, "boolean")
                and (api.IsSecret(isRaid) or isRaid ~= false) then
                id = Plain(id, "number")
                local key = (id or name) .. ":" .. (Plain(diff, "number") or 0)
                local l = c.lockouts[key] or {}
                size, total, done = Plain(size, "number"), Plain(total, "number"), Plain(done, "number")
                -- The seconds left are rounded: a small shift is the same reset.
                if l.done ~= done or l.total ~= total or not l.reset or math.abs(l.reset - (now + reset)) > 120 then
                    changed = true
                    l.reset = now + reset
                end
                l.name, l.size, l.total, l.done, l.id = name, size, total, done, id
                c.lockouts[key] = l
            end
        end
        if changed and ns.RefreshUI then ns.RefreshUI() end
    end)

    local function Ask()
        if RequestRaidInfo then pcall(RequestRaidInfo) end
    end
    ns.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(4, Ask) end)
    ns.On("ENCOUNTER_END", function(_, _, _, _, _, success)
        if api.IsSecret(success) or success ~= 1 then return end
        C_Timer.After(2, Ask)
        C_Timer.After(10, Ask)
    end)

    -- A character's lockouts that still count, the soonest reset first:
    -- { { title = "Hyjal (20)", bosses = "4/13" or nil, left = seconds, id = }, ... }
    function ns.Lockouts(c)
        local out, now = {}, time()
        for _, l in pairs(type(c.lockouts) == "table" and c.lockouts or {}) do
            if type(l) == "table" and type(l.name) == "string" and type(l.reset) == "number" and l.reset > now then
                local total, done = tonumber(l.total) or 0, tonumber(l.done) or 0
                out[#out + 1] = { left = l.reset - now, id = l.id,
                    title = l.name .. (type(l.size) == "number" and l.size > 0 and (" (" .. l.size .. ")") or ""),
                    bosses = total > 0 and (done .. "/" .. total) or nil }
            end
        end
        table.sort(out, function(a, b)
            if a.left ~= b.left then return a.left < b.left end
            return a.title < b.title
        end)
        return out
    end

    -- The lockout of the instance you're in, or nil.
    function ns.CurrentLockout()
        if not GetInstanceInfo then return nil end
        local ok, _, _, _, _, _, _, _, here = pcall(GetInstanceInfo)
        if not ok or not Plain(here, "number") then return nil end
        for _, l in ipairs(ns.Lockouts(ns.CurrentChar())) do
            if l.id == here then return l end
        end
        return nil
    end
end

---------------------------------------------------------------------------
-- Report
---------------------------------------------------------------------------
function ns.FormatRemaining(seconds)
    if seconds <= 0 then return "|cff00ff00Ready|r" end
    local d = math.floor(seconds / 86400)
    local h = math.floor((seconds % 86400) / 3600)
    local m = math.floor((seconds % 3600) / 60)
    if d > 0 then return string.format("%dd %dh", d, h) end
    if h > 0 then return string.format("%dh %dm", h, m) end
    return string.format("%dm", math.max(m, 1))
end

local function CooldownReport()
    local chars = {}
    for key, c in pairs(ns.db.chars) do
        if c.cooldowns and next(c.cooldowns) and ns.IsVisible(key, c) then
            table.insert(chars, { key = key, c = c })
        end
    end
    if #chars == 0 then
        ns.Print("no cooldowns tracked yet. Open a profession window on each crafter once.")
        return
    end
    table.sort(chars, function(a, b) return a.key < b.key end)

    local now = time()
    for _, e in ipairs(chars) do
        local list = {}
        for _, cd in pairs(e.c.cooldowns) do table.insert(list, cd) end
        table.sort(list, function(a, b)
            if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
            return a.name < b.name
        end)

        -- Classic transmutes may share one cooldown; collapse transmutes
        -- that are ready at the same moment into a single line.
        local lines, seenTransmute = {}, {}
        for _, cd in ipairs(list) do
            local remaining = cd.readyAt - now
            if cd.name:find("^Transmute") then
                local bucket = remaining > 0 and math.floor(cd.readyAt / 60) or "ready"
                if not seenTransmute[bucket] then
                    seenTransmute[bucket] = true
                    table.insert(lines, "Transmute " .. ns.FormatRemaining(remaining))
                end
            else
                table.insert(lines, cd.name .. " " .. ns.FormatRemaining(remaining))
            end
        end

        DEFAULT_CHAT_FRAME:AddMessage(string.format("%s: %s",
            ns.ClassColored(e.c.name or e.key, e.c.class),
            table.concat(lines, ", ")))
    end
end

ns.AddCommand("cd", "craft cooldowns on every character", CooldownReport)

ns.AddCommand("cdclear", "<recipe> stop tracking a cooldown on this character", function(arg)
    local c = ns.CurrentChar()
    for key, cd in pairs(c.cooldowns or {}) do
        if cd.name:lower() == arg:lower() then
            c.cooldowns[key] = nil
            ns.Print("stopped tracking " .. cd.name .. " on this character.")
            return
        end
    end
    ns.Print("no tracked cooldown named '" .. arg .. "' on this character.")
end)
