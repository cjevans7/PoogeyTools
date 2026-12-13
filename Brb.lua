-- PoogeyTools: BRB (quick break)
-- The BRB button on the Trade toolbar, /poogey brb and its key binding.
--   * BRB: posts your BRB message to party (or raid) chat if you're in a
--     group, goes /afk with the same message (the game itself then answers
--     anyone who whispers you), and takes a lunch break if you're working.
--   * Back: clears /afk, posts your back message and goes back to work if
--     BRB was what paused it.
-- Everything happens only from a click, the command or the key press;
-- nothing is ever sent from an event. Settings live in the Trade settings
-- (Trade.lua S(): brbMsg, backMsg, brbAfk) and are edited in Trade > Setup.
-- Whether you pressed BRB isn't saved; the button also says Back while
-- you're /afk, which covers a /reload mid-break.

local _, ns = ...
local api = ns.API

local away             -- time() you pressed BRB, nil when you're here
local pausedWork       -- BRB started the lunch break, so Back ends it
local lastClick = 0    -- GetTime(): no double posts from a double click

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
        local msg = strtrim(s.brbMsg or ""):sub(1, 255)
        -- Party first, then /afk: chatting can clear /afk again.
        if ToGroup(msg) then table.insert(did, "told your group") end
        if s.brbAfk ~= false then
            -- The game's own /afk: it auto-replies to whispers with this text
            -- (blank = the game's plain AFK reply).
            local ok = pcall(api.SendChat, msg, "AFK")
            if ok then table.insert(did, "went /afk") end
        end
        pausedWork = false
        if Working() and not ns.GphPaused() then
            ns.GphPause()   -- prints its own "on lunch break" line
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
        if IsAfk() then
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
        GameTooltip:AddLine("Also clears /afk and ends the lunch break if BRB started it.", grey, grey, grey, true)
    else
        GameTooltip:AddLine("BRB: tells people you'll be right back. (Lunch break only pauses the gold count; this one talks to people.)", 1, 1, 1, true)
        local msg = strtrim(s.brbMsg or "")
        GameTooltip:AddLine(msg ~= "" and ("Posts to your party or raid: \"" .. msg .. "\" (nothing is posted when you're solo).")
            or "No BRB message set (Trade > Setup), so the group isn't told.", grey, grey, grey, true)
        if s.brbAfk ~= false then
            GameTooltip:AddLine("Goes /afk with that message, so the game answers anyone who whispers you.", grey, grey, grey, true)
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
