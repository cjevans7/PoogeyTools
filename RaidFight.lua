-- PoogeyTools: Raid mode, boss fights
-- Part of raid mode (RaidMode.lua): a small panel that shows only while you
-- fight a boss, and how the pull went for a few minutes after it.
--   In the fight: clock, boss health, group DPS with a bar that's full when
--   the group keeps the pace of your best kill, your rank and the deaths.
--   After it: the numbers against your best kill, and what you're saved to.
--
-- The numbers come from the game's own damage meter (api.MeterSession). In
-- combat they are secret: they may be shown, never compared or calculated
-- with. So the bar gets the group's damage as its value and "best DPS x
-- seconds" as its end, and the comparisons wait until combat is over.
--
-- Raid mode draws and places it: ns.RaidFightRefresh on its half-second
-- tick, ns.RaidFightPanel for the anchor. Nothing is sent to anyone.
-- RaidReview.lua (the Group window) shows everyone; it asks this file what's
-- going on and gets each pull's numbers from Resolve.
--
-- Saved: chars[key].raidBests["encounter-difficulty"] = {
--   name, time (seconds), groupDps, at (epoch)   the best kill: highest group DPS
--   dps, hps                                     your own bests, from any kill }
-- A boss with nothing saved yet is compared with your combat logs instead.

local _, ns = ...
local api = ns.API

local WIDTH, ROW_H, BAR_H = 214, 20, 8
local KEEP = 300        -- seconds the result stays on screen
local METER_EVERY = 1   -- seconds between meter reads in a fight
local WARMUP = 3        -- the meter may still hold the last fight's numbers

local panel
local fight             -- the pull going on: { id, diff, name, start }
local pending           -- a finished pull whose numbers can't be read yet
local result            -- what the panel shows after a pull
local idleId            -- the meter's newest fight when you were last out of combat
local live = {}         -- the last meter read: secret values, only for display
local dpsTextOK         -- whether the client can write a total as DPS (tested once)

local function On() return ns.RaidModeOn ~= nil and ns.RaidModeOn() end
local function Num(v) return type(v) == "number" and v > 0 and v or nil end

-- Healers see their healing; everyone else their damage.
local function Healing()
    local _, class = UnitClass("player")
    local list = ns.ConsumableList and ns.ConsumableList(class)
    return list ~= nil and list[1] == "healing"
end
ns.RaidHealing = Healing

---------------------------------------------------------------------------
-- Saved bests
---------------------------------------------------------------------------
-- What to compare with: the meter's own bests, and only what those don't
-- have from your combat logs (RaidLogs.lua). The two may count a little
-- differently, so a log number never replaces a meter one, and a best
-- kill's time and group DPS always come from the same place.
local function BestOf(f)
    local all = ns.CurrentChar().raidBests
    local b = type(all) == "table" and all[f.id .. "-" .. f.diff]
    b = type(b) == "table" and b or {}
    local log = ns.RaidLogBoss and ns.RaidLogBoss(f.id, f.diff)
    if not log then return b end
    local kill = Num(b.groupDps) and b or Num(log.groupDps) and Num(log.time) and log or b
    return { time = kill.time, groupDps = kill.groupDps, dps = Num(b.dps) or log.dps, hps = Num(b.hps) or log.hps }
end

-- A kill's numbers, any of them nil. The best kill keeps its own time and
-- group DPS together; without a meter the fastest kill counts.
local function SaveBest(f, groupDps, dps, hps)
    local c = ns.CurrentChar()
    if type(c.raidBests) ~= "table" then c.raidBests = {} end
    local key = f.id .. "-" .. f.diff
    local b = type(c.raidBests[key]) == "table" and c.raidBests[key] or {}
    c.raidBests[key] = b
    b.name = f.name
    local bestGroup, bestTime = Num(b.groupDps), Num(b.time)
    local better
    if groupDps then
        better = not bestGroup or groupDps > bestGroup
    else
        better = not bestGroup and (not bestTime or f.took < bestTime)
    end
    if better then b.time, b.groupDps, b.at = f.took, groupDps, time() end
    if dps and dps > (Num(b.dps) or 0) then b.dps = dps end
    if hps and hps > (Num(b.hps) or 0) then b.hps = hps end
end

---------------------------------------------------------------------------
-- Reading the meter
---------------------------------------------------------------------------
-- Your place in a session's list and how many are in it, or nil. The list
-- is sorted by the game; which row is yours is never secret.
local function OwnRow(session)
    local place, count, own = nil, 0, nil
    for _, src in ipairs(session.combatSources) do
        local class = src.classFilename
        if api.IsSecret(class) or (class ~= nil and class ~= "") then
            count = count + 1
            local me = src.isLocalPlayer
            if not api.IsSecret(me) and me == true then place, own = count, src end
        end
    end
    return place, count, own
end

-- The meter can count a hunter's Feign Death as a death. So the moments a
-- hunter in the group starts to feign are noted, and a hunter's death that
-- shows up right then isn't one, unless it's known to be another hunter's
-- (the meter only says whose it is after combat).
local function WatchFeigns(f, elapsed)
    local raid = IsInRaid()
    for i = 1, GetNumGroupMembers() do
        local unit = raid and "raid" .. i or i == 1 and "player" or "party" .. i - 1
        local _, class = UnitClass(unit)
        if not api.IsSecret(class) and class == "HUNTER" then
            local now = api.IsFeigning(unit)
            if now and not f.feigning[unit] then f.feigns[#f.feigns + 1] = { at = elapsed, guid = api.PlainGUID(unit) } end
            f.feigning[unit] = now
        end
    end
end

-- Whether a row of the meter's death list is a real death in pull f.
local function IsDeath(src, f)
    local recap, class = src.deathRecapID, src.classFilename
    if api.IsSecret(recap) or type(recap) ~= "number" or recap <= 0 then return false end
    local at = f.stamps[recap]
    if at and not api.IsSecret(class) and class == "HUNTER" then
        local guid = src.sourceGUID
        if api.IsSecret(guid) or type(guid) ~= "string" then guid = nil end
        for _, t in ipairs(f.feigns) do
            if math.abs(at - t.at) <= 2.5 and (not guid or not t.guid or guid == t.guid) then return false end
        end
    end
    return true
end
ns.RaidIsDeath = IsDeath

local function Deaths(session, f)
    if not session then return nil end
    local n = 0
    for _, src in ipairs(session.combatSources) do
        if IsDeath(src, f) then n = n + 1 end
    end
    return n
end

-- False while the meter still has the fight before this one in it.
local function MeterFits(elapsed)
    if elapsed < WARMUP then return false end
    local length = api.MeterSeconds()
    return not (length and length > elapsed + WARMUP + 1)
end
ns.RaidMeterFits = MeterFits

local function ReadLive(f, elapsed)
    wipe(live)
    live.at = GetTime()
    if not MeterFits(elapsed) then return end
    local damage = api.MeterSession("DamageDone")
    if not damage then return end
    live.elapsed = elapsed
    live.total = damage.totalAmount
    live.hasTotal = type(live.total) == "number"   -- type() is safe on a secret
    live.healing = Healing()
    local mine = live.healing and api.MeterSession("HealingDone") or not live.healing and damage or nil
    if mine then live.place, live.count = OwnRow(mine) end
    local deaths = api.MeterSession("Deaths")
    -- When each death was first seen: the meter's own time is secret now.
    for _, src in ipairs(deaths and deaths.combatSources or {}) do
        local recap = src.deathRecapID
        if not api.IsSecret(recap) and type(recap) == "number" and not f.stamps[recap] then f.stamps[recap] = elapsed end
    end
    live.deaths = Deaths(deaths, f)
end

-- The newest fight the meter had at a moment: its id (0 = none) and length
-- (nil = hidden).
local function Newest()
    local id, seconds = 0, nil
    for _, s in ipairs(api.MeterSessions()) do
        if s.id > id then id, seconds = s.id, s.seconds end
    end
    return id, seconds
end

-- A finished pull's own session, by its length: the first one that came
-- after the pull began. Combat can start a moment before the game says the
-- boss fight did, so the newest one there was at the pull counts too, but
-- only if it grew by the whole pull, or its length was hidden and it wasn't
-- there yet when you were last out of combat. nil when there is none (yet).
local function FindSession(p)
    local best, same
    local slack = math.max(5, p.took * 0.1)
    for _, s in ipairs(api.MeterSessions()) do
        if s.seconds and math.abs(s.seconds - p.took) <= slack then
            if s.id > p.lastId then
                if not best or s.id < best then best = s.id end
            elseif s.id == p.lastId then
                if p.lastSeconds then
                    local grown = s.seconds - p.lastSeconds
                    if grown > 1 and grown >= p.took - slack then same = s.id end
                elseif p.idleId and s.id > p.idleId then
                    same = s.id
                end
            end
        end
    end
    return best or same
end

-- Every number of a session added up, or nil while any is secret.
local function Total(session)
    local sum = 0
    for _, src in ipairs(session.combatSources) do
        local v = src.totalAmount
        if api.IsSecret(v) then return nil end
        if type(v) == "number" then sum = sum + v end
    end
    return sum
end

-- Fills in a finished pull. True once it's done.
local function Resolve(p, last)
    local id = FindSession(p)
    local damage = id and api.MeterSession("DamageDone", id)
    local total = damage and Total(damage)
    if not total or total <= 0 then return false end
    local heals = api.MeterSession("HealingDone", id)
    if heals and not Total(heals) then return false end
    local place, count, own = OwnRow(damage)
    local ownHeals
    if heals then
        local hp, hc, ho = OwnRow(heals)
        ownHeals = ho
        if p.healing then place, count = hp, hc end
    end
    p.groupDps = total / p.took
    p.dps = own and Num(own.totalAmount) and own.totalAmount / p.took or nil
    p.hps = ownHeals and Num(ownHeals.totalAmount) and ownHeals.totalAmount / p.took or nil
    p.place, p.count = place, count
    p.deaths = Deaths(api.MeterSession("Deaths", id), p)
    -- Everyone's numbers, for the Group window. Its last try takes what there is.
    return not ns.RaidReviewPull or ns.RaidReviewPull(p, id, last)
end

local function Refresh() if ns.RaidModeRefresh then ns.RaidModeRefresh() end end

-- Saves a kill's numbers, or just its time when there are none.
local function Save(p)
    if not (p.kill and On()) then return end
    SaveBest(p, p.groupDps, p.dps, p.hps)
    p.saved = true
end

-- Something else starts before the numbers came: keep the kill's time.
local function DropPending()
    if pending then Save(pending) end
    pending = nil
end

local function Try(p, last)
    if pending ~= p then return end
    if On() and Resolve(p, last and not api.InCombat()) then
        pending = nil
        p.state = "done"
        Save(p)
        Refresh()
    elseif last and not api.InCombat() then
        pending = nil
        p.state = "none"
        Save(p)
        Refresh()
    end
end

local function TryLater(p, delays)
    -- Only the newest round of tries may give up.
    p.round = (p.round or 0) + 1
    local round = p.round
    for i, s in ipairs(delays) do
        C_Timer.After(s, ns.Safe(function() Try(p, i == #delays and p.round == round) end))
    end
end

---------------------------------------------------------------------------
-- The pull (followed even while raid mode is off, so the clock is right
-- when it's switched on in a fight; the numbers are only read while it's on)
---------------------------------------------------------------------------
local function Usable(v, kind) return not api.IsSecret(v) and type(v) == kind end

ns.On("ENCOUNTER_START", function(_, id, name, diff)
    DropPending()
    result, fight = nil, nil
    wipe(live)
    if not Usable(id, "number") then return end
    fight = { id = id, diff = Usable(diff, "number") and diff or 0,
        name = Usable(name, "string") and name or "Boss", start = GetTime(), idleId = idleId,
        stamps = {}, feigns = {}, feigning = {} }   -- deaths and Feign Deaths, by when they were seen
    fight.lastId, fight.lastSeconds = Newest()
    if ns.RaidReviewStart then ns.RaidReviewStart() end
    Refresh()
end)

ns.On("ENCOUNTER_END", function(_, id, _, _, _, success)
    local f = fight
    fight = nil
    wipe(live)
    if not f or not Usable(id, "number") or id ~= f.id then return Refresh() end
    f.took = GetTime() - f.start
    f.kill = Usable(success, "number") and success == 1
    f.healing = Healing()
    f.ended = GetTime()
    f.state = "wait"
    -- Compared with what was saved before this pull.
    local b = BestOf(f)
    f.best = { time = Num(b.time), groupDps = Num(b.groupDps), dps = Num(b.dps), hps = Num(b.hps) }
    if f.took >= WARMUP then
        result, pending = f, f
        TryLater(f, { 1, 3, 6 })
        if ns.RaidReviewEnd then ns.RaidReviewEnd() end
    end
    Refresh()
end)

local function NoteIdle()
    if not api.InCombat() then idleId = Newest() end
end

-- The numbers become readable a moment after combat ends.
ns.On("PLAYER_REGEN_ENABLED", function()
    C_Timer.After(1, ns.Safe(NoteIdle))
    if pending then TryLater(pending, { 0.5, 2, 5 }) end
end)

-- A loading screen ends whatever was going on.
ns.On("PLAYER_ENTERING_WORLD", function()
    DropPending()
    fight = nil
    if result and result.state == "wait" then result = nil end
    C_Timer.After(1, ns.Safe(NoteIdle))
    wipe(live)
    Refresh()
end)

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------
local function Clock(sec)
    sec = math.floor(sec + 0.5)
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

local function Amount(v)
    if v >= 10000 then return string.format("%.1fK", v / 1000) end
    return tostring(math.floor(v + 0.5))
end

-- A total written as "per second" by the game itself, so it also works on
-- a secret number: the divisors carry the seconds.
local function PerSecond(total, seconds)
    local rows = {
        { breakpoint = 10000 * seconds, abbreviation = "K", significandDivisor = 100 * seconds, fractionDivisor = 10, abbreviationIsGlobal = false },
        { breakpoint = 1, abbreviation = "", significandDivisor = seconds, fractionDivisor = 1, abbreviationIsGlobal = false },
    }
    return AbbreviateNumbers(total, { config = CreateAbbreviateConfig(rows) })
end

-- Tried once on numbers whose answer is known.
local function CanWriteDps()
    if dpsTextOK == nil then
        dpsTextOK = false
        if AbbreviateNumbers and CreateAbbreviateConfig then
            local ok, big, small = pcall(function() return PerSecond(750000, 60), PerSecond(54000, 60) end)
            dpsTextOK = ok and not api.IsSecret(big) and big == "12.5K" and small == "900"
        end
    end
    return dpsTextOK
end

-- A total as text for the Group window: per second when the client can. May
-- be secret, and may fail on a secret number: call it with pcall.
function ns.RaidPerSecond(total, seconds)
    if CanWriteDps() then return PerSecond(total, seconds) end
    return (AbbreviateNumbers or tostring)(total)
end

-- Against your best: green is better, red is worse.
local function Versus(now, best)
    if not best then return "" end
    local pct = math.floor((now / best - 1) * 100 + 0.5)
    if pct == 0 then return "  |cff888888=|r" end
    return pct > 0 and ("  |cff40ff40+" .. pct .. "%|r") or ("  |cffff5050" .. pct .. "%|r")
end

local function Place(place, count) return "#" .. place .. " of " .. count end

---------------------------------------------------------------------------
-- Panel: rows are handed out from the top on every draw.
---------------------------------------------------------------------------
local used, y

local function NextRow()
    used = used + 1
    local r = panel.rows[used]
    if not r then
        r = CreateFrame("Frame", nil, panel)
        r:SetSize(WIDTH - 12, ROW_H)
        r:EnableMouse(false)
        for _, side in ipairs({ "left", "right" }) do
            local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            ns.Skin.Font(fs)
            if fs.SetWordWrap then fs:SetWordWrap(false) end
            r[side] = fs
        end
        r.left:SetPoint("LEFT")
        r.left:SetJustifyH("LEFT")
        r.right:SetPoint("RIGHT")
        r.right:SetJustifyH("RIGHT")
        panel.rows[used] = r
    end
    if r.y ~= y then
        r.y = y
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 6, -y)
    end
    y = y + ROW_H
    r:Show()
    return r
end

-- Fixed widths: text that may be secret must not size anything.
local function Widths(r, right)
    if r.wide == right then return end
    r.wide = right
    r.right:SetWidth(right)
    r.left:SetWidth(WIDTH - 16 - right)
end

local function Set(fs, text)
    if fs.shown ~= text then
        fs.shown = text
        fs:SetText(text)
    end
end

local function Row(left, right, width)
    local r = NextRow()
    Widths(r, width or 90)
    Set(r.left, left)
    Set(r.right, right or "")
    return r
end

-- For text the game may keep secret: never remembered or compared.
local function SetSecret(fs, method, ...)
    fs.shown = nil
    if not pcall(fs[method], fs, ...) then Set(fs, "?") end
end

local function DrawBar(total, full)
    local b = panel.bar
    if not pcall(function()
        b:SetMinMaxValues(0, full)
        b:SetValue(total)
    end) then return b:Hide() end
    if b.y ~= y then
        b.y = y
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 6, -y)
    end
    b:Show()
    y = y + BAR_H + 2
    return true
end

local function DrawFight(f)
    local elapsed = GetTime() - f.start
    Row(f.name, Clock(elapsed), 44)

    local unit, more = api.BossUnit()
    if unit then
        local r = Row("Boss health", nil, 44)
        -- With several bosses, say whose health it is.
        if more then SetSecret(r.left, "SetText", UnitName(unit)) end
        if not api.SetHealthPercent(r.right, unit) then Set(r.right, "?") end
        r.right.shown = nil
    end

    WatchFeigns(f, elapsed)
    if not live.at or GetTime() - live.at >= METER_EVERY - 0.1 then ReadLive(f, elapsed) end
    local barShown
    if live.hasTotal then
        local dps = CanWriteDps()
        local r = Row(dps and "Group DPS" or "Group damage")
        if dps then
            local ok, text = pcall(PerSecond, live.total, math.max(1, math.floor(live.elapsed)))
            if ok then SetSecret(r.right, "SetText", text) else Set(r.right, "?") end
        else
            local ok, text = pcall(AbbreviateNumbers or tostring, live.total)
            if ok then SetSecret(r.right, "SetText", text) else Set(r.right, "?") end
        end
        local best = Num(BestOf(f).groupDps)
        if best then barShown = DrawBar(live.total, best * live.elapsed) end
    end
    if not barShown then panel.bar:Hide() end
    if live.place then
        Row(live.healing and "Your healing" or "Your damage", Place(live.place, live.count))
    end
    if live.deaths then
        Row("Deaths", live.deaths > 0 and ("|cffff5050" .. live.deaths .. "|r") or "0")
    end
end

local function DrawResult(p)
    panel.bar:Hide()
    Row(p.name, (p.kill and "|cff40ff40Kill " or "|cffff5050Wipe ") .. Clock(p.took) .. "|r", 66)
    local best = p.best
    if p.kill and best.time then
        local d = math.floor(p.took - best.time + 0.5)
        Row("Against your best kill", d == 0 and "same time"
            or d < 0 and ("|cff40ff40" .. -d .. "s faster|r") or ("|cffff5050" .. d .. "s slower|r"), 76)
    end
    if p.state == "wait" then
        Row("|cff888888Numbers come when combat ends|r", nil, 1)
    elseif p.state == "none" then
        Row("|cff888888No numbers for this pull|r", nil, 1)
    else
        Row("Group DPS", Amount(p.groupDps) .. Versus(p.groupDps, best.groupDps))
        local own, ownBest = p.dps, best.dps
        if p.healing then own, ownBest = p.hps, best.hps end
        if own then Row(p.healing and "Your HPS" or "Your DPS", Amount(own) .. Versus(own, ownBest)) end
        if p.place then Row(p.healing and "Your healing" or "Your damage", Place(p.place, p.count)) end
        if p.deaths then Row("Deaths", p.deaths > 0 and ("|cffff5050" .. p.deaths .. "|r") or "0") end
    end
    if p.kill then
        local log = ns.RaidLogBoss and ns.RaidLogBoss(p.id, p.diff)
        local pct = log and Num(p.healing and log.parseHps or not p.healing and log.parse or nil)
        if pct then Row("Best percentile so far", ns.ParseText(pct), 40) end
        if p.saved and not best.time then Row("|cff888888First kill: this is now your best|r", nil, 1) end
        local lock = ns.CurrentLockout and ns.CurrentLockout()
        if lock then
            Row("Saved" .. (lock.bosses and (": " .. lock.bosses) or ""), "resets " .. ns.FormatRemaining(lock.left), 110)
        end
    end
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)
    panel:SetSize(WIDTH, ROW_H)
    panel:EnableMouse(false)
    ns.Skin.DarkBg(panel)
    ns.Skin.Edge(panel)
    panel.rows = {}
    local b = CreateFrame("StatusBar", nil, panel)
    b:SetSize(WIDTH - 12, BAR_H)
    b:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    b:SetStatusBarColor(0.62, 0.62, 0.62)
    b:EnableMouse(false)
    ns.Skin.Edge(b)
    b:Hide()
    panel.bar = b
    panel:Hide()
end

-- The pull going on, the one that ended in the last minutes, and how long
-- the first has lasted. Any of them nil. Read only.
function ns.RaidFightNow()
    return fight, result, fight and GetTime() - fight.start
end

-- The panel while it's showing, for raid mode's placement (nil = nothing).
function ns.RaidFightPanel()
    return panel and panel:IsShown() and panel or nil
end

-- Draws it inside raid mode's window. True when it appeared, went away or
-- changed height, so what's around it has to be placed again.
function ns.RaidFightRefresh(parent)
    if result and GetTime() - result.ended > KEEP then result = nil end
    if not fight and not result then
        if not (panel and panel:IsShown()) then return false end
        panel:Hide()
        return true
    end
    if not panel then Build(parent) end
    used, y = 0, 3
    if fight then DrawFight(fight) else DrawResult(result) end
    for i = used + 1, #panel.rows do panel.rows[i]:Hide() end
    local changed = panel.height ~= y or not panel:IsShown()
    if changed then
        panel.height = y
        panel:SetHeight(y + 3)
        panel:Show()
    end
    return changed
end

-- For /poogey debug (through RaidMode.lua). Says only whether a number is
-- hidden, never the number.
function ns.RaidFightDebugInfo()
    local s = api.MeterSession("DamageDone")
    local bests, all = 0, ns.CurrentChar().raidBests
    for _ in pairs(type(all) == "table" and all or {}) do bests = bests + 1 end
    return "meter: " .. (s and "yes" or "no") .. ", " .. #api.MeterSessions() .. " fights"
        .. (s and (", total " .. type(s.totalAmount) .. (api.IsSecret(s.totalAmount) and " (hidden)" or "")) or "")
        .. ", length " .. tostring(api.MeterSeconds())
        .. ", DPS text " .. tostring(CanWriteDps())
        .. ", boss unit " .. tostring(api.BossUnit())
        .. ", bests " .. bests
        .. ", last pull " .. (result and (result.state .. " (" .. result.lastId .. ", " .. tostring(result.lastSeconds)
            .. ", " .. tostring(result.idleId) .. ")") or "none")
end
