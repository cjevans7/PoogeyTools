-- PoogeyTools: Errors
-- "/poogey errors": a window listing recent Poogey Tools Lua errors as text
-- you can copy and paste into a bug report. It reads !BugGrabber (BugSack's
-- error catcher) when that's installed, which also keeps errors from before
-- a /reload; otherwise it catches them itself (in memory, until /reload).
-- Read-only: it never changes BugGrabber's list or the game's settings.

local _, ns = ...

local MAX_OWN = 30          -- distinct errors kept by our own catcher
local MAX_SHOWN = 25        -- entries in the window
local MAX_LOCALS = 1500     -- letters of "Locals" per entry
local MAX_TEXT = 60000      -- whole report

local function IsSecret(v)
    return ns.API and ns.API.IsSecret and ns.API.IsSecret(v)
end

-- A plain, non-empty string, or nil (secret values and other types out).
local function Plain(v)
    if v == nil or IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

-- Ours when the message, or one of the top few lines of the stack, is in a
-- Poogey Tools file (deeper down could be another addon's hook we called).
local function OurError(msg, stack)
    if msg and msg:find("PoogeyTools", 1, true) then return true end
    if stack then
        local n = 0
        for line in stack:gmatch("[^\n]+") do
            n = n + 1
            if n > 4 then break end
            if line:find("PoogeyTools", 1, true) then return true end
        end
    end
    return false
end

---------------------------------------------------------------------------
-- Our own capture: errors ns.ReportError caught, plus (without BugGrabber)
-- errors from the game's error handler that mention Poogey Tools.
---------------------------------------------------------------------------
local own = {}          -- { msg =, stack =, count =, first =, last = }, oldest first
local cleared = {}      -- msg -> count when "Clear" was pressed (until /reload)
local nudged = {}       -- msg -> true once the chat hint was printed

local function FindOwn(msg)
    for i = #own, 1, -1 do
        if own[i].msg == msg then return own[i], i end
    end
end

function ns.RecordError(msg, stack)
    msg, stack = Plain(msg), Plain(stack)
    if not msg then return end
    local e, i = FindOwn(msg)
    if e then
        e.count = e.count + 1
        e.last = time()
        if stack and not e.stack then e.stack = stack end
        table.remove(own, i)
        own[#own + 1] = e
    else
        own[#own + 1] = { msg = msg, stack = stack, count = 1, first = time(), last = time() }
        if #own > MAX_OWN then table.remove(own, 1) end
    end
end

local function BugGrabberOn()
    return type(BugGrabber) == "table" and type(BugGrabber.GetDB) == "function"
end

local nudges = 0
local function Nudge(msg)
    if nudged[msg] or nudges > 5 then return end
    nudged[msg] = true
    nudges = nudges + 1
    if nudges > 5 then
        ns.Print("more Lua errors from Poogey Tools: see /poogey errors.")
        return
    end
    ns.Print("|cffff4040a Lua error came from Poogey Tools.|r Type /poogey errors to see it and copy it for a bug report.")
end

-- Without BugGrabber: wrap the game's error handler so errors that never
-- went through ns.ReportError (a click handler, say) are caught too. The
-- old handler still runs, so the game's own error frame works as before.
if not BugGrabberOn() and type(geterrorhandler) == "function" and type(seterrorhandler) == "function" then
    local okOld, old = pcall(geterrorhandler)
    if okOld and type(old) == "function" then
        pcall(seterrorhandler, function(msg, ...)
            if not ns.inReportError then
                -- Stack read here, directly (a builtin; it doesn't error):
                -- level 1 is this handler, 2 the code that errored.
                local okS, st = false, nil
                if type(debugstack) == "function" then okS, st = true, debugstack(2) end
                pcall(function()
                    local m = Plain(type(msg) == "string" and msg or nil)
                    if not m then return end
                    local stack = okS and Plain(st) or nil
                    -- Never count our own handler as the source.
                    if stack then
                        stack = stack:gsub("[^\n]*PoogeyTools[/\\]Errors%.lua[^\n]*\n?", "")
                        if stack == "" then stack = nil end
                    end
                    if OurError(m, stack) then
                        ns.RecordError(m, stack)
                        Nudge(m)
                    end
                end)
            end
            return old(msg, ...)
        end)
    end
end

-- With BugGrabber: a hint in chat when it catches one of ours. ReportError
-- prints its own line, so errors it passes on are skipped here.
if BugGrabberOn() and type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function" then
    pcall(EventRegistry.RegisterCallback, EventRegistry, "BugGrabber.BugGrabbed", function(_, id)
        if ns.inReportError then return end
        pcall(function()
            if type(BugGrabber.GetErrorByID) ~= "function" then return end
            local e = BugGrabber:GetErrorByID(id)
            if type(e) ~= "table" then return end
            local m = Plain(e.message)
            -- Already reported by ReportError (BugGrabber can get it late,
            -- after the flag is cleared): it printed its own line.
            if m and not FindOwn(m) and OurError(m, Plain(e.stack)) then Nudge(m) end
        end)
    end, {})
end

---------------------------------------------------------------------------
-- The report
---------------------------------------------------------------------------
-- Every Poogey Tools error we know of, newest first:
-- { msg, stack, locals, count, time, thisSession }.
local function Collect(earlier)
    local list, seen = {}, {}
    if BugGrabberOn() then
        local okDB, db = pcall(BugGrabber.GetDB, BugGrabber)
        local okS, session = pcall(BugGrabber.GetSessionId, BugGrabber)
        if not okS or IsSecret(session) then session = nil end
        if okDB and type(db) == "table" then
            for i = #db, 1, -1 do
                local e = db[i]
                if type(e) == "table" then
                    local m, st = Plain(e.message), Plain(e.stack)
                    local s = not IsSecret(e.session) and e.session or nil
                    local now = session ~= nil and s == session
                    local mine = m and FindOwn(m)
                    if m and not seen[m] and (now or earlier) and (mine or OurError(m, st)) then
                        seen[m] = true
                        local count = not IsSecret(e.counter) and tonumber(e.counter) or 1
                        local t = not IsSecret(e.time) and tonumber(e.time) or nil
                        -- Our stack is from where it happened; BugGrabber's,
                        -- for errors we caught, only shows ReportError.
                        -- Its counter adds up every session, ours only this one.
                        list[#list + 1] = { msg = m, stack = (mine and mine.stack) or st, locals = Plain(e.locals),
                            count = mine and mine.count or count, total = not mine and count or nil,
                            time = t, thisSession = now }
                    end
                end
            end
        end
    end
    -- Ours fill in what BugGrabber didn't catch (or everything without it).
    for i = #own, 1, -1 do
        local e = own[i]
        if not seen[e.msg] then
            seen[e.msg] = true
            list[#list + 1] = { msg = e.msg, stack = e.stack, count = e.count, time = e.last, thisSession = true }
        end
    end
    table.sort(list, function(a, b) return (a.time or 0) > (b.time or 0) end)
    -- "Clear" hides what was there when pressed, unless it has happened again.
    local out = {}
    for _, e in ipairs(list) do
        local c = cleared[e.msg]
        if not c or (e.thisSession and e.count > c) then out[#out + 1] = e end
    end
    return out
end

-- Edit boxes treat "|" as the start of a colour code: double it so the text
-- shows and copies as it is.
local function Escape(s)
    return (tostring(s):gsub("|", "||"))
end

local function Header()
    local client = "?"
    local ok, version, build = pcall(GetBuildInfo)
    if ok then client = tostring(version) .. " (" .. tostring(build) .. ")" end
    return {
        "Poogey Tools " .. ns.AddonVersion() .. ", build " .. tostring(ns.BUILD),
        "Client " .. client .. ", " .. date("%Y-%m-%d %H:%M"),
        "Errors from: " .. (BugGrabberOn() and "BugGrabber (BugSack)" or "Poogey Tools' own catcher (since the last /reload)"),
    }
end

local function ReportText(earlier, withLocals)
    local errs = Collect(earlier)
    local lines = Header()
    lines[#lines + 1] = ""
    if #errs == 0 then
        lines[#lines + 1] = earlier and "No Poogey Tools errors found."
            or "No Poogey Tools errors since you logged in or reloaded."
        return table.concat(lines, "\n"), 0
    end
    for i, e in ipairs(errs) do
        if i > MAX_SHOWN then
            lines[#lines + 1] = "(" .. (#errs - MAX_SHOWN) .. " older errors not shown)"
            break
        end
        lines[#lines + 1] = string.format("---- #%d  %s  %s%s", i,
            e.total and ("x" .. e.total .. " in total") or ("x" .. (e.count or 1)),
            e.time and date("%Y-%m-%d %H:%M:%S", e.time) or "?",
            e.thisSession and "  (this session)" or "  (before a reload, may be fixed already)")
        lines[#lines + 1] = e.msg
        if e.stack then lines[#lines + 1] = "Stack:\n" .. e.stack end
        if e.locals and withLocals then
            local l = e.locals
            if #l > MAX_LOCALS then l = l:sub(1, MAX_LOCALS) .. "\n(locals cut short)" end
            lines[#lines + 1] = "Locals:\n" .. l
        end
        lines[#lines + 1] = ""
    end
    local text = table.concat(lines, "\n")
    if #text > MAX_TEXT then text = text:sub(1, MAX_TEXT) .. "\n(report cut short)" end
    return text, #errs
end

-- How many Poogey Tools errors this session (for /poogey debug).
function ns.ErrorCount()
    local ok, errs = pcall(Collect, false)
    return ok and #errs or 0
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local win

local function Tip(widget, title, text)
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(title)
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Refresh()
    if not win or not win:IsShown() then return end
    local text, n = ReportText(win.earlier:GetChecked() and true or false, win.locals:GetChecked() and true or false)
    win.text = Escape(text)
    win.box:SetText(win.text)
    win.box:SetCursorPosition(0)
    win.status:SetText(n == 1 and "1 error" or (n .. " errors"))
end

local function SavePos(f)
    local point, _, relPoint, x, y = f:GetPoint()
    ns.db.settings.errorsWindow = { point, relPoint, x, y }
end

local function Button(label, w, tipTitle, tipText, fn)
    local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(label)
    b:SetScript("OnClick", ns.Safe(fn))
    Tip(b, tipTitle, tipText)
    ns.Skin.Button(b)
    return b
end

local function CreateWindow()
    win = CreateFrame("Frame", "PoogeyToolsErrorsFrame", UIParent,
        BackdropTemplateMixin and "BackdropTemplate" or nil)
    win:SetSize(620, 420)
    win:SetFrameStrata("DIALOG")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePos(self)
    end)
    if win.SetBackdrop then
        win:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        win:SetBackdropColor(0.05, 0.05, 0.07, 0.95)
    end
    ns.Skin.Panel(win)
    local pos = ns.db.settings.errorsWindow
    if type(pos) == "table" and type(pos[1]) == "string" then
        win:SetPoint(pos[1], UIParent, type(pos[2]) == "string" and pos[2] or pos[1],
            tonumber(pos[3]) or 0, tonumber(pos[4]) or 0)
    else
        win:SetPoint("CENTER")
    end
    ns.Skin.MakeResizable(win, 540, 240, "errorsSize", SavePos)
    win:Hide()
    table.insert(UISpecialFrames, "PoogeyToolsErrorsFrame")

    local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Poogey Tools Lua errors")
    win.status = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    win.status:SetPoint("LEFT", title, "RIGHT", 8, 0)

    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() win:Hide() end)
    ns.Skin.Close(close)

    local hint = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOPLEFT", 12, -30)
    hint:SetPoint("RIGHT", win, "RIGHT", -12, 0)
    hint:SetJustifyH("LEFT")
    hint:SetText("Click *Select all*, press Ctrl+C, then paste it (Ctrl+V) into your bug report.")
    hint:SetText((hint:GetText():gsub("%*([^%*]+)%*", "|cffffd100%1|r")))

    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsErrorsScroll", win, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -48)
    scroll:SetPoint("BOTTOMRIGHT", -32, 42)
    ns.Skin.Scroll(scroll)

    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal or "GameFontHighlightSmall")
    box:SetMaxLetters(0)
    box:SetWidth(500)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    -- Read-only: anything typed is put back the way it was.
    box:SetScript("OnTextChanged", function(self, userInput)
        if userInput and win.text and self:GetText() ~= win.text then
            self:SetText(win.text)
            self:SetCursorPosition(0)
        end
    end)
    -- Keep the cursor in view while selecting with the keyboard.
    box:SetScript("OnCursorChanged", function(_, _, y, _, h)
        local top = scroll:GetVerticalScroll()
        local bottom = top + scroll:GetHeight()
        y = -y
        if y < top then scroll:SetVerticalScroll(y)
        elseif y + h > bottom then scroll:SetVerticalScroll(math.max(0, y + h - scroll:GetHeight())) end
    end)
    scroll:SetScrollChild(box)
    scroll:HookScript("OnSizeChanged", function(_, w) if w and w > 20 then box:SetWidth(w) end end)
    -- Clicking the empty space below the text still focuses it.
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
    win.box = box

    local selectAll = Button("Select all", 90, "Select all",
        "Selects the whole report so Ctrl+C copies it. Then paste it with Ctrl+V into Discord, a message or a text file.",
        function()
            box:SetFocus()
            box:HighlightText()
        end)
    selectAll:SetPoint("BOTTOMLEFT", 10, 10)

    local refresh = Button("Refresh", 80, "Refresh", "Reads the error list again (new errors since you opened this window).",
        Refresh)
    refresh:SetPoint("LEFT", selectAll, "RIGHT", 6, 0)

    local clear = Button("Clear", 70, "Clear",
        "Hides the errors listed now, so the next report only has new ones (one that happens again comes back). It never deletes anything from BugSack.",
        function()
            for _, e in ipairs(Collect(true)) do cleared[e.msg] = e.count or 1 end
            Refresh()
        end)
    clear:SetPoint("LEFT", refresh, "RIGHT", 6, 0)

    local earlier = CreateFrame("CheckButton", nil, win, "UICheckButtonTemplate")
    earlier:SetSize(22, 22)
    earlier:SetPoint("LEFT", clear, "RIGHT", 10, 0)
    earlier.label = earlier:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    earlier.label:SetPoint("LEFT", earlier, "RIGHT", 2, 0)
    earlier.label:SetText("Earlier sessions")
    earlier:SetScript("OnClick", ns.Safe(Refresh))
    Tip(earlier, "Earlier sessions",
        "Also list Poogey Tools errors from before your last /reload or login. Only works with BugSack installed: it keeps errors across reloads, Poogey Tools doesn't.")
    ns.Skin.Check(earlier)
    if not BugGrabberOn() then
        earlier:Disable()
        earlier.label:SetTextColor(0.5, 0.5, 0.5)
    end
    win.earlier = earlier

    local withLocals = CreateFrame("CheckButton", nil, win, "UICheckButtonTemplate")
    withLocals:SetSize(22, 22)
    withLocals:SetPoint("LEFT", earlier.label, "RIGHT", 10, 0)
    withLocals.label = withLocals:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    withLocals.label:SetPoint("LEFT", withLocals, "RIGHT", 2, 0)
    withLocals.label:SetText("Locals")
    withLocals:SetScript("OnClick", ns.Safe(Refresh))
    Tip(withLocals, "Include locals",
        "Adds BugSack's \"Locals\" (the values the code was working with) to each error. Helps find the bug, but can contain player names and whisper text, so check before you paste it somewhere public.")
    ns.Skin.Check(withLocals)
    if not BugGrabberOn() then
        withLocals:Disable()
        withLocals.label:SetTextColor(0.5, 0.5, 0.5)
    end
    win.locals = withLocals

    win:SetScript("OnShow", ns.Safe(Refresh))
    ns.Skin.Fonts(win, 3)
end

function ns.ShowErrors()
    if not win then CreateWindow() end
    if win:IsShown() then Refresh() else win:Show() end
end

ns.AddCommand("errors", "show Poogey Tools Lua errors as text you can copy into a bug report", function()
    ns.ShowErrors()
end)
