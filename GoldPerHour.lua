-- PoogeyTools: Gold per hour
-- A session tracker for the character you're playing. Turn it on, farm, and
-- a small window shows time, gold earned/spent and net gold per hour.
-- Survives /reload and relogging (offline time isn't counted).
--
--   /poogey gph          turn on / off
--   /poogey gph pause    pause or resume (resume: only resumes)
--   /poogey gph reset    start the count again
-- This is the "working" session behind the Trade tab (Trade.lua): Start
-- working there starts it, and chat watching runs only while it's on.

local _, ns = ...

local win

-- Session state lives on the character record (never synced):
--   { accum = seconds banked, segStart = time() or nil when paused,
--     earned, spent, lastMoney, resume = true if it was running at logout }
local function Session()
    return ns.CurrentChar().gph
end

local function Elapsed(s)
    return s.accum + (s.segStart and (time() - s.segStart) or 0)
end

local function SignedMoney(copper)
    if copper < 0 then return "|cffff6060-|r" .. ns.FormatMoney(-copper) end
    return ns.FormatMoney(copper)
end

local function FormatDuration(sec)
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%d:%02d", m, s)
end

-- Net gold per hour, or nil for the first minute (too noisy to be useful).
local function PerHour(s)
    local elapsed = Elapsed(s)
    if elapsed < 60 then return nil end
    return math.floor((s.earned - s.spent) / elapsed * 3600)
end
ns.GphPerHour = function()
    local s = Session()
    return s and PerHour(s), s and (s.segStart ~= nil)
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function Refresh()
    local s = Session()
    if not win or not s then return end
    local perHour = PerHour(s)
    win.time:SetText((s.segStart and "" or "|cffffd100on break|r  ") .. FormatDuration(Elapsed(s))
        .. (s.autoOff and "  |cffff9955auto off|r" or ""))
    win.earned:SetText("Earned: " .. ns.FormatMoney(s.earned))
    win.spent:SetText("Spent: " .. ns.FormatMoney(s.spent))
    win.net:SetText("Net: " .. SignedMoney(s.earned - s.spent))
    win.rate:SetText(perHour and (SignedMoney(perHour) .. " |cffaaaaaa/ hour|r")
        or "|cffaaaaaarate after 1 minute|r")
    if ns.RefreshBreakButton then ns.RefreshBreakButton(win.pause) end
    if ns.TradeSummary then win.trade.text:SetText(ns.TradeSummary()) end
end

local function CreateWindow()
    win = CreateFrame("Frame", "PoogeyToolsGphFrame", UIParent,
        BackdropTemplateMixin and "BackdropTemplate" or nil)
    win:SetSize(200, 152)
    win:SetFrameStrata("MEDIUM")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.settings.gphWindow = { point, relPoint, x, y }
    end)
    if win.SetBackdrop then
        win:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        win:SetBackdropColor(ns.Skin.Color("window"))   -- solid, like every tab
    end

    local pos = ns.db.settings.gphWindow
    if pos then
        win:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        win:SetPoint("CENTER", UIParent, "CENTER", 300, 0)
    end

    local title = win:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    title:SetPoint("TOPLEFT", 10, -9)
    title:SetText("Working trade")

    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() ns.GphStop() end)

    local function Line(y, font)
        local fs = win:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", 10, y)
        fs:SetJustifyH("LEFT")
        return fs
    end
    win.time = Line(-26)
    win.earned = Line(-40)
    win.spent = Line(-54)
    win.net = Line(-68)
    win.rate = Line(-84, "GameFontHighlight")

    -- Board / whisper counts from Trade.lua; click to open the Trade tab.
    win.trade = CreateFrame("Button", nil, win)
    win.trade:SetSize(184, 16)
    win.trade:SetPoint("TOPLEFT", 8, -102)
    win.trade.text = win.trade:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    win.trade.text:SetPoint("LEFT", 2, 0)
    win.trade:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    win.trade:SetScript("OnClick", function() if ns.ShowTrade then ns.ShowTrade() end end)

    -- Break / Back (Brb.lua): the same button as in Conversations.
    win.pause = ns.CreateBreakButton(win, 92, 20)
    win.pause:SetPoint("BOTTOMLEFT", 8, 7)

    local reset = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    reset:SetSize(80, 20)
    reset:SetPoint("BOTTOMRIGHT", -8, 7)
    reset:SetText("Reset")
    reset:SetScript("OnClick", function() ns.GphReset() end)
    reset:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Reset: start the gold count over from zero (stays on break if you were on one).",
            1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    reset:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- atrocityEssentials look, when it's installed (see Skin.lua).
    ns.Skin.Panel(win)
    ns.Skin.Close(close)
    ns.Skin.Button(reset)
    ns.Skin.Fonts(win, 0)

    local elapsed = 0
    win:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then
            elapsed = 0
            Refresh()
        end
    end)
end

-- The floating window can be turned off (Settings > Automatic);
-- tracking keeps running either way.
local function WindowWanted()
    return ns.db.settings.gphShowWindow ~= false
end

-- It also steps aside while Conversations is on screen, which shows the
-- same things (it calls ns.GphRefreshWindow as it shows and hides).
local function ShowWindow()
    if not WindowWanted() or (ns.ChatsShown and ns.ChatsShown()) then
        if win then win:Hide() end
        return
    end
    if not win then CreateWindow() end
    win:Show()
    Refresh()
end

local function Changed()
    Refresh()
    if ns.RefreshUI then ns.RefreshUI() end
end

function ns.GphRefreshWindow()
    if not ns.db then return end
    if Session() then ShowWindow() elseif win then win:Hide() end
end

function ns.GphSetWindowShown(show)
    ns.db.settings.gphShowWindow = show and true or false
    if Session() then ShowWindow() elseif win then win:Hide() end
end

-- Cheap check for Trade.lua, which asks on every chat message.
function ns.GphActive()
    return Session() ~= nil
end

-- Snapshot for the main window's Trade tab. nil when tracking is off.
function ns.GphState()
    local s = Session()
    if not s then return nil end
    return {
        running = s.segStart ~= nil,
        elapsed = FormatDuration(Elapsed(s)),
        earned = ns.FormatMoney(s.earned),
        spent = ns.FormatMoney(s.spent),
        net = SignedMoney(s.earned - s.spent),
        perHour = PerHour(s) and SignedMoney(PerHour(s)) or nil,
    }
end

---------------------------------------------------------------------------
-- Session control
---------------------------------------------------------------------------
local function NewSession()
    return { accum = 0, segStart = time(), earned = 0, spent = 0, lastMoney = GetMoney() }
end

function ns.GphStart()
    ns.CurrentChar().gph = NewSession()
    ShowWindow()
    ns.Print("clocked in: counting gold per hour and watching chat. /poogey out to clock out.")
    Changed()
end

-- The lunch break's whisper auto-reply (Brb.lua): /dnd goes on with the
-- pause and off with the resume or clock-out; s.dnd holds its text while
-- it's ours.
local function ReplyOff(s)
    if s.dnd and ns.LunchReplyOff then ns.LunchReplyOff() end
    s.dnd = nil
end

function ns.GphStop()
    local s = Session()
    if not s then return end
    local perHour = PerHour(s)
    ns.Print(string.format("clocked out after %s: net %s%s",
        FormatDuration(Elapsed(s)), SignedMoney(s.earned - s.spent),
        perHour and (" (" .. SignedMoney(perHour) .. " / hour)") or ""))
    if ns.SalesSessionEnd then ns.SalesSessionEnd(s) end   -- Sales.lua work log
    ReplyOff(s)
    ns.CurrentChar().gph = nil
    if win then win:Hide() end
    Changed()
    -- Every way of clocking out also closes Conversations.
    if ns.TradeClockedOut then ns.TradeClockedOut() end
end

-- Pause also pauses Trade's auto-decline and auto-invite (Trade.lua asks
-- ns.GphPaused), so the chat line says which of those are on.
local function SayPaused(paused, replied)
    local extra = ns.TradePauseNote and ns.TradePauseNote(paused)
    ns.Print((paused and "on a break: the gold count is paused" or "back to work: the gold count is running again")
        .. (extra and ("; " .. extra) or "")
        .. (replied and "; whispers get your long-break auto-reply (/dnd; change or blank it in Settings > Your messages)" or "") .. ".")
end

-- noReply: BRB pausing under its own /afk reply.
function ns.GphPause(noReply)
    local s = Session()
    if not s then return end
    if s.segStart then
        s.accum = s.accum + (time() - s.segStart)
        s.segStart = nil
        if not noReply and ns.LunchReplyOn then s.dnd = ns.LunchReplyOn() end
    else
        s.segStart = time()
        s.lastMoney = GetMoney()   -- money moved while paused doesn't count
        ReplyOff(s)
    end
    SayPaused(s.segStart == nil, s.segStart == nil and s.dnd)
    Changed()
end

-- The lunch break's /dnd text while it's ours, else nil (Brb.lua's Back
-- puts it back on after a BRB taken during the lunch break).
function ns.GphLunchReplied()
    local s = Session()
    return s ~= nil and type(s.dnd) == "string" and s.dnd ~= "" and s.dnd or nil
end

-- True while working but paused. A running session is briefly segStart-less
-- across a /reload (PLAYER_LOGOUT to PLAYER_LOGIN, flagged by resume); that
-- doesn't count as paused.
function ns.GphPaused()
    local s = Session()
    return s ~= nil and s.segStart == nil and not s.resume
end

-- The Auto button in Conversations: auto-invite and auto-decline off for
-- now (to change layers, say) while you stay clocked in. Kept with the
-- session: a /reload keeps it, the next clock-in starts with them on.
function ns.GphAutoOff()
    local s = Session()
    return s ~= nil and s.autoOff == true
end

function ns.GphSetAutoOff(off)
    local s = Session()
    if not s then return end
    s.autoOff = off and true or nil
    if off then
        ns.Print("auto-invite and auto-decline are off: group invites get the normal popup. You're still clocked in. Click Auto off to turn them back on.")
    else
        ns.Print("auto-invite and auto-decline are back to your Settings"
            .. (s.segStart and "." or " once your break ends."))
    end
    Changed()
    if ns.ChatsRefresh then ns.ChatsRefresh() end
end

-- Starting the count over keeps a paused session paused.
function ns.GphReset()
    local s = Session()
    if not s then return end
    local paused = s.segStart == nil and not s.resume
    if ns.SalesSessionEnd then ns.SalesSessionEnd(s) end   -- Sales.lua work log
    local new = NewSession()
    if paused then new.segStart = nil; new.dnd = s.dnd end
    new.autoOff = s.autoOff
    ns.CurrentChar().gph = new
    Changed()
end

function ns.GphToggle()
    if Session() then ns.GphStop() else ns.GphStart() end
end

---------------------------------------------------------------------------
-- Money and lifecycle
---------------------------------------------------------------------------
ns.On("PLAYER_MONEY", function()
    local s = Session()
    if not s then return end
    local money = GetMoney()
    local delta = money - (s.lastMoney or money)
    s.lastMoney = money
    if not s.segStart then return end   -- paused
    if delta > 0 then
        s.earned = s.earned + delta
    elseif delta < 0 then
        s.spent = s.spent - delta
    end
    Refresh()
end)

-- Bank the running time at logout (and /reload) so offline time is skipped.
ns.On("PLAYER_LOGOUT", function()
    local s = Session()
    if s and s.segStart then
        s.accum = s.accum + (time() - s.segStart)
        s.segStart = nil
        s.resume = true
    end
end)

ns.On("PLAYER_LOGIN", function()
    local s = Session()
    if not s then return end
    if s.resume then
        s.segStart = time()
        s.resume = nil
    end
    s.lastMoney = GetMoney()   -- mail etc. received while offline doesn't count
    ShowWindow()
end)

ns.AddCommand("gph", "[pause|resume|reset] gold per hour tracker: turn on/off, pause, reset", function(arg)
    arg = (arg or ""):lower()
    if arg == "pause" or arg == "resume" then
        -- "pause" toggles (key bindings and old habits use it); "resume"
        -- only resumes.
        if not Session() then
            ns.Print("tracker is off. Type /poogey gph to start.")
        elseif arg == "resume" and not ns.GphPaused() then
            ns.Print("the gold count is already running.")
        else
            ns.GphPause()
        end
    elseif arg == "reset" then
        if Session() then ns.GphReset() else ns.Print("tracker is off. Type /poogey gph to start.") end
    else
        ns.GphToggle()
    end
end)
