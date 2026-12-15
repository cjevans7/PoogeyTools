-- PoogeyTools: BRB (quick break)
-- The BRB button on the Trade toolbar, /poogey brb and its key binding.
--   * BRB: posts your BRB message to party (or raid) chat if you're in a
--     group, goes /afk with your BRB auto-reply (the game itself then
--     answers anyone who whispers you), and takes a lunch break if you're
--     working.
--   * Back: clears /afk, posts your back message and goes back to work if
--     BRB was what paused it.
--   * Lunch break (GoldPerHour.lua) sets /dnd with your lunch auto-reply
--     through ns.LunchReplyOn/Off below.
-- Everything happens only from a click, the command or the key press;
-- nothing is ever sent from an event. Settings live in the Trade settings
-- (Trade.lua S(): brbMsg, backMsg, brbAfk, brbReply, brbMinutes, lunchReply,
-- lunchMinutes) and are edited in Trade > Setup.
-- Whether you pressed BRB isn't saved; the button also says Back while
-- you're /afk, which covers a /reload mid-break.

local _, ns = ...
local api = ns.API

local away             -- time() you pressed BRB, nil when you're here
local pausedWork       -- BRB started the lunch break, so Back ends it
local lastClick = 0    -- GetTime(): no double posts from a double click
local replyGen = 0     -- bumped by each lunch /dnd, so an old "off" re-check skips it

local function Settings()
    return ns.TradeSettings and ns.TradeSettings() or {}
end

local function IsAfk()
    if not UnitIsAFK then return false end
    local ok, v = pcall(UnitIsAFK, "player")
    return ok and v and true or false
end

-- Party or raid chat; returns true if it went out. A blank message or
-- being solo sends nothing.
local function ToGroup(msg)
    if msg == "" or not api.InGroup() then return false end
    local ok, err = pcall(api.SendChat, msg, (IsInRaid and IsInRaid()) and "RAID" or "PARTY")
    if not ok then ns.ReportError("BRB message: " .. tostring(err)) end
    return ok
end

local function Ago(sec)
    sec = math.max(0, sec or 0)
    if sec < 60 then return sec .. " sec" end
    return math.floor(sec / 60) .. " min"
end

local function IsDnd()
    if not UnitIsDND then return false end
    local ok, v = pcall(UnitIsDND, "player")
    return ok and v and true or false
end

-- {time} = when you'll be back, on the server clock (the same for everyone
-- on the realm), e.g. "3:45". Messages are capped at one chat line.
local function Fill(msg, minutes, fallback)
    msg = strtrim(msg or "")
    if msg:find("{time}", 1, true) then
        local h, m = 0, 0
        if GetGameTime then
            local ok, gh, gm = pcall(GetGameTime)
            if ok then h, m = tonumber(gh) or 0, tonumber(gm) or 0 end
        end
        minutes = math.min(240, math.max(1, math.floor(tonumber(minutes) or fallback or 5)))
        local total = (h * 60 + m + minutes) % (24 * 60)
        local hh = math.floor(total / 60) % 12
        if hh == 0 then hh = 12 end
        msg = msg:gsub("{time}", string.format("%d:%02d", hh, total % 60))
    end
    return msg:sub(1, 255)
end

-- Lunch break's whisper auto-reply (GoldPerHour.lua, from the Lunch break
-- click or command only): the game's own /dnd, which, unlike /afk, stays on
-- when you move or chat. Returns the text it set (saved on the session, so
-- Back can put the same one back), or nil.
function ns.LunchReplyOn()
    if not ns.db then return nil end
    local s = Settings()
    local msg = Fill(s.lunchReply, s.lunchMinutes, 30)
    if msg == "" or IsAfk() or IsDnd() then return nil end
    replyGen = replyGen + 1
    return pcall(api.SendChat, msg, "DND") and msg or nil
end

-- The DND flag shows up a moment after the server sets it, so a quick
-- Lunch break then Back to work could see "not DND" yet: look once more,
-- 1.5 seconds after this click, and only ever send the "off".
function ns.LunchReplyOff()
    if IsDnd() then
        pcall(api.SendChat, "", "DND")   -- toggles /dnd off
    elseif C_Timer then
        local gen = replyGen
        C_Timer.After(1.5, ns.Safe(function()
            if gen == replyGen and IsDnd() then pcall(api.SendChat, "", "DND") end
        end))
    end
end

local function Working()
    return ns.GphActive and ns.GphActive() and ns.GphPaused and true or false
end

-- Away: you pressed BRB, or you're still /afk.
function ns.BrbAway()
    return away ~= nil or IsAfk()
end

function ns.BrbToggle()
    if not ns.db then return end
    if GetTime() - lastClick < 3 then
        ns.Print("BRB: just pressed, give it a couple of seconds.")
        return
    end
    lastClick = GetTime()
    local s = Settings()
    local did = {}
    if not ns.BrbAway() then
        local mins = s.brbMinutes
        local msg = Fill(s.brbMsg, mins, 5)
        -- Party first, then /afk: chatting can clear /afk again.
        if ToGroup(msg) then table.insert(did, "told your group") end
        local afk = s.brbAfk ~= false
        if afk then
            -- The game's own /afk: it auto-replies to whispers with this text
            -- (blank reply = the BRB message; both blank = the game's plain
            -- AFK reply). /dnd (a lunch break's reply) has to go first, or
            -- /afk would be sent on top of it.
            if IsDnd() then pcall(api.SendChat, "", "DND") end
            local reply = Fill(s.brbReply, mins, 5)
            local ok = pcall(api.SendChat, reply ~= "" and reply or msg, "AFK")
            if ok then table.insert(did, "went /afk (whispers get your BRB reply)") end
        end
        pausedWork = false
        if Working() and not ns.GphPaused() then
            ns.GphPause(true)   -- prints its own "on lunch break" line; BRB has its own reply
            pausedWork = true
        end
        away = time()
        ns.Print("BRB: " .. (#did > 0 and table.concat(did, ", ") or "marked as away")
            .. ". Press Back (or /poogey brb) when you return.")
    else
        local gone = away and (time() - away)
        away = nil
        -- /afk off first: the back message could clear it already, and the
        -- flag updates a moment late, so toggling after it could turn it on.
        -- Still on a lunch break you took yourself (BRB didn't start it):
        -- its /dnd reply goes back on instead, which also ends /afk.
        local lunch = not pausedWork and Working() and ns.GphPaused()
            and ns.GphLunchReplied and ns.GphLunchReplied()
        if lunch and not IsDnd() then
            -- /dnd replaces /afk; same text (and back-by time) as before.
            if pcall(api.SendChat, lunch, "DND") then
                table.insert(did, "lunch auto-reply back on")
            else
                lunch = false
            end
        end
        if not lunch and IsAfk() then
            pcall(api.SendChat, "", "AFK")   -- toggles /afk off
            table.insert(did, "cleared /afk")
        end
        -- Only after a BRB: a plain /afk (or the idle one) gets no "Back!".
        if gone and ToGroup(strtrim(s.backMsg or ""):sub(1, 255)) then table.insert(did, "told your group") end
        -- Only end a lunch break BRB started, and only if it's still on:
        -- GphPause toggles, so pressing it on a running session would pause.
        if pausedWork and Working() and ns.GphPaused() then
            ns.GphPause()
        end
        pausedWork = nil
        ns.Print("welcome back" .. (gone and (" after " .. Ago(gone)) or "")
            .. (#did > 0 and (": " .. table.concat(did, ", ")) or "") .. ".")
    end
    if ns.RefreshTradePanel then ns.RefreshTradePanel() end
end

local function Tip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    local s = Settings()
    local grey = 0.8
    if ns.BrbAway() then
        GameTooltip:AddLine(away and ("Back: you've been away " .. Ago(time() - away) .. ".")
            or "Back: you're still /afk.", 1, 1, 1, true)
        local msg = strtrim(s.backMsg or "")
        GameTooltip:AddLine(msg ~= "" and ("Posts to your party or raid: \"" .. msg .. "\"")
            or "No back message set (Trade > Setup), so the group isn't told.", grey, grey, grey, true)
        GameTooltip:AddLine("Also clears /afk and ends the lunch break if BRB started it. If you were already on a Lunch break, you stay on it and its auto-reply comes back.", grey, grey, grey, true)
    else
        GameTooltip:AddLine("BRB: tells people you'll be right back. (Lunch break only pauses the gold count; this one talks to people.)", 1, 1, 1, true)
        local msg = Fill(s.brbMsg, s.brbMinutes, 5)
        GameTooltip:AddLine(msg ~= "" and ("Posts to your party or raid: \"" .. msg .. "\" (nothing is posted when you're solo).")
            or "No BRB message set (Trade > Setup), so the group isn't told.", grey, grey, grey, true)
        if s.brbAfk ~= false then
            local reply = Fill(s.brbReply, s.brbMinutes, 5)
            GameTooltip:AddLine("Goes /afk, so the game answers anyone who whispers you: \"" .. (reply ~= "" and reply or msg) .. "\"", grey, grey, grey, true)
        end
        GameTooltip:AddLine("If you're clocked in, takes a lunch break too. Press Back when you return.", grey, grey, grey, true)
    end
    GameTooltip:Show()
end

function ns.CreateBrbButton(parent, width, height)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, height)
    -- ns.Safe is a plain pcall, so the chat line still goes out inside the click.
    b:SetScript("OnClick", ns.Safe(function() ns.BrbToggle() end))
    b:SetScript("OnEnter", ns.Safe(Tip))
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Button(b)
    ns.RefreshBrbButton(b)
    return b
end

function ns.RefreshBrbButton(b)
    if not b then return end
    b:SetText(ns.BrbAway() and "|cffffd100Back|r" or "BRB")
end

-- /afk goes on and off by itself (moving, a /reload): only the button
-- follows it; nothing is sent from here.
ns.On("PLAYER_FLAGS_CHANGED", function(_, unit)
    if unit == "player" and ns.RefreshTradePanel then ns.RefreshTradePanel() end
end)

ns.AddCommand("brb", "quick break: tell your group, go /afk and pause work; again when you're back", function()
    ns.BrbToggle()
end)

-- Key Bindings > AddOns > Poogey Tools (Bindings.xml).
BINDING_NAME_POOGEYTOOLS_BRB = "BRB / back (quick break)"
