-- PoogeyTools: Trade
-- The "I'm working trade" tab, for selling enchants (or any service).
-- Press Start working and, until you stop:
--   * gold per hour runs (GoldPerHour.lua does the counting)
-- The Board view shows two lists, one above the other:
--   * Requests (top): everyone who whispers you, and everyone you whisper
--     from the board, with the conversation, until you mark them done
--   * Board (below): posts in any chat channel you're in, /say or /yell
--     that contain one of your watch words, newest first, one per player
-- Clicking a row opens a blank whisper; you press Enter yourself. Got you
-- (quick reply), Ask, Done's thank-you and Post ad (TradeAds.lua) send
-- straight from a click.

local _, ns = ...

local ROW_H = 20
local MAX_BOARD = 60
local MAX_REQUESTS = 60
local MAX_MSGS = 12          -- conversation lines kept per request
local SOUND_GAP = 4          -- seconds between alert sounds

local DEFAULT_WORDS = "enchant, ench, enchanter, crusader, fiery, lifesteal, icy chill, unholy, "
    .. "spell power, healing power, all stats, stats to chest, agility, mighty int, "
    .. "greater stam, superior stam, run speed, minor speed, +100 health"
local OLD_DEFAULT_IGNORE = "wts, lfw, selling, lfm, lf1m, lf2m, lf3m, lf4m, recruit"
local DEFAULT_IGNORE = "wts, lfw, selling, lfm, lf1m, lf2m, lf3m, lf4m, recruit, recruiting, "
    .. "your mats, ur mats, tips, guild"
-- Words buyers use and advertisers almost never do. Phrases containing an
-- ignore word ("anyone selling") override that ignore word.
local OLD_DEFAULT_BUYERS = "lf, lfe, wtb, need, needs, needing, looking for, anyone, any enchanter, "
    .. "who can, can someone, can anyone, someone, pls, plz, please"
local DEFAULT_BUYERS = OLD_DEFAULT_BUYERS .. ", anyone selling, anybody selling, someone selling, "
    .. "any1 selling, who is selling, who's selling, whos selling"
-- Trade ad (TradeAds.lua). {loc} and {enchants} are filled in when posting.
local DEFAULT_AD = "LFW Enchanter at {loc}: {enchants} & more! Your mats + tip, /w me"
local DEFAULT_PLACES = "Orgrimmar = Org AH, Undercity = UC AH, Thunder Bluff = TB AH"
local REPEAT_WINDOW = 15 * 60  -- the repeat-poster filter looks at this many seconds
local REPEAT_GAP = 20          -- posts closer together than this count once (multi-channel)

local board = {}             -- name -> post; not saved (old posts are stale anyway)
local boardSeen = {}         -- name -> true once shown on the Board view
local postLog = {}           -- name -> { times of their matching posts }
local autoHidden = {}        -- name -> true: hidden by the repeat filter this session
local tradeTarget            -- who the open trade window is with
local lastSound = 0
local view = "board"         -- board (Requests + Board) | ad | setup
local panel

---------------------------------------------------------------------------
-- Settings and saved requests
---------------------------------------------------------------------------
local function S()
    local s = ns.db.settings
    s.trade = s.trade or {}
    local t = s.trade
    if t.words == nil then t.words = DEFAULT_WORDS end
    if t.ignore == nil or t.ignore == OLD_DEFAULT_IGNORE then t.ignore = DEFAULT_IGNORE end
    -- Upgrade the untouched old default; a list you edited is left alone.
    if t.buyers == nil or t.buyers == OLD_DEFAULT_BUYERS then t.buyers = DEFAULT_BUYERS end
    if t.requireBuyer == nil then t.requireBuyer = true end
    if t.repeatFilter == nil then t.repeatFilter = true end
    if t.repeatMax == nil then t.repeatMax = 4 end
    if type(t.blocked) ~= "table" then t.blocked = {} end
    if t.reply == nil then t.reply = "" end
    if t.thanks == nil then t.thanks = "Thanks king and GL!" end
    if t.ask == nil then t.ask = "Hey! What enchant are you looking for?" end
    if t.sound == nil then t.sound = true end
    if t.expire == nil then t.expire = 15 end
    if t.ad == nil then t.ad = DEFAULT_AD end
    if t.places == nil then t.places = DEFAULT_PLACES end
    if t.adInterval == nil then t.adInterval = 3 end
    if t.adMax == nil then t.adMax = 8 end
    if t.adSound == nil then t.adSound = true end
    return t
end
ns.TradeSettings = S
ns.TradeDefaultAd = DEFAULT_AD

-- Requests are per character and saved, so a /reload mid-session keeps them.
-- c.trade also holds lastAd (TradeAds.lua), so create each part on its own.
local function Requests()
    local c = ns.CurrentChar()
    c.trade = c.trade or {}
    c.trade.requests = c.trade.requests or {}
    return c.trade.requests
end

local function Working()
    return ns.GphActive and ns.GphActive()
end
ns.TradeWorking = Working

local function Split(str)
    local list = {}
    for part in (str or ""):gmatch("[^,]+") do
        part = strtrim(part):lower()
        if part ~= "" then table.insert(list, part) end
    end
    return list
end

-- Whole-word pattern: "lf" matches "LF enchanter" but not "LFW". Edges that
-- aren't letters/digits (like "/w me" or "+100") match as written.
local function WordPattern(phrase)
    local escaped = phrase:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    local pre = phrase:match("^%w") and "%f[%w]" or ""
    local post = phrase:match("%w$") and "%f[%W]" or ""
    return pre .. escaped .. post
end
ns.TradeWordPattern = WordPattern

-- Parsed word lists, rebuilt only when the setting text changes.
local lists = {}
local function List(key, whole)
    local src = S()[key]
    local l = lists[key]
    if not l or l.src ~= src then
        l = { src = src }
        for _, w in ipairs(Split(src)) do
            table.insert(l, whole and { w, WordPattern(w) } or { w })
        end
        lists[key] = l
    end
    return l
end

local function FindIn(text, list)
    for _, e in ipairs(list) do
        if e[2] then
            if text:find(e[2]) then return e[1] end
        elseif text:find(e[1], 1, true) then
            return e[1]
        end
    end
end

-- True if the post has an ignore word, unless a buyer phrase that contains
-- that word also matches: "anyone selling fiery?" is a buyer even though
-- "selling" is ignored (it hides "selling enchants, your mats" adverts).
local function Ignored(plain, buyers)
    for _, e in ipairs(List("ignore", true)) do
        if plain:find(e[2]) then
            local excused = false
            for _, b in ipairs(buyers) do
                if b[1]:find(e[2]) and plain:find(b[2]) then
                    excused = true
                    break
                end
            end
            if not excused then return true end
        end
    end
    return false
end

-- Lowercase text with links and colours reduced to their visible words.
local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|[hr]", ""):lower())
end

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function ShortName(name)
    if not name or name == "" then return nil end
    if Ambiguate then return Ambiguate(name, "none") end
    return (name:gsub("%-.*$", ""))
end

local function ClassFromGUID(guid)
    if not guid or guid == "" or not GetPlayerInfoByGUID then return nil end
    local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
    return ok and class or nil
end

local function Age(t)
    local d = time() - t
    if d < 60 then return "now" end
    if d < 3600 then return math.floor(d / 60) .. "m" end
    return math.floor(d / 3600) .. "h"
end

local function Alert()
    if not S().sound or GetTime() - lastSound < SOUND_GAP then return end
    lastSound = GetTime()
    pcall(PlaySound, SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081)
end

local function Changed()
    if ns.RefreshUI then ns.RefreshUI() end
    if ns.RefreshTradePanel then ns.RefreshTradePanel() end   -- the pop-out, if open
end

-- "Got you": sends your quick reply straight away. A second click on the
-- same person within a few seconds (a double-click) sends nothing more.
-- With no quick reply set it just opens a blank whisper.
local lastGotYou = {}
local function GotYou(name)
    local reply = strtrim(S().reply or "")
    if reply == "" then
        if ChatFrame_SendTell then ChatFrame_SendTell(name) end
        return
    end
    local now = GetTime()
    if lastGotYou[name] and now - lastGotYou[name] < 3 then return end
    lastGotYou[name] = now
    SendChatMessage(reply, "WHISPER", nil, name)
end

local function Invite(name)
    local fn = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if fn then fn(name) end
end

local function Expire()
    local cutoff = time() - (tonumber(S().expire) or 15) * 60
    for name, p in pairs(board) do
        if p.time < cutoff then board[name] = nil; boardSeen[name] = nil end
    end
    local logCutoff = time() - REPEAT_WINDOW
    for name, log in pairs(postLog) do
        if not log[#log] or log[#log] < logCutoff then postLog[name] = nil end
    end
end

-- Blocked players never show on the Board (whispers from them still do).
local function Block(name)
    S().blocked[name] = true
    board[name], boardSeen[name] = nil, nil
    ns.Print("blocked " .. name .. " from the Board. Undo with /poogey unblock " .. name .. " or under Setup.")
    Changed()
end

local function Unblock(name)
    local blocked = S().blocked
    for n in pairs(blocked) do
        if n:lower() == name:lower() then
            blocked[n] = nil
            ns.Print("unblocked " .. n .. ".")
            Changed()
            return true
        end
    end
    ns.Print(name .. " isn't blocked.")
end

local function SortedKeys(tbl)
    local list = {}
    for k in pairs(tbl) do table.insert(list, k) end
    table.sort(list)
    return list
end

-- Keep at most `max` entries, dropping the oldest (done requests first).
local function Trim(tbl, max, isDone)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    while n > max do
        local oldest, oldestKey
        for k, v in pairs(tbl) do
            local score = v.time - ((isDone and isDone(v)) and 1e9 or 0)
            if not oldest or score < oldest then oldest, oldestKey = score, k end
        end
        tbl[oldestKey] = nil
        n = n - 1
    end
end

-- Enchant tags (TradeAds.lua ns.EnchantsIn): recipe names, saved on the
-- request as req.wants. Old saves have none; anything odd is ignored.
local function Wants(t)
    return type(t) == "table" and type(t.wants) == "table" and t.wants or nil
end

local function MergeWants(req, names)
    if type(names) ~= "table" or #names == 0 then return end
    local wants = Wants(req) or {}
    req.wants = wants
    local max = ns.TradeMaxWants or 6
    for _, n in ipairs(names) do
        local have = false
        for _, w in ipairs(wants) do if w == n then have = true; break end end
        if not have and type(n) == "string" and #wants < max then wants[#wants + 1] = n end
    end
end

-- Everything this player has asked for: their request's tags, then their
-- Board post's (used by the trade-window mats panel, TradeMats.lua).
function ns.TradeWantsFor(name)
    local out, seen = {}, {}
    if type(name) ~= "string" or not ns.db then return out end
    local function AddAll(src)
        if not src then return end
        for _, n in ipairs(src) do
            if type(n) == "string" and not seen[n] then seen[n] = true; out[#out + 1] = n end
        end
    end
    AddAll(Wants(Requests()[name]))
    AddAll(Wants(board[name]))
    return out
end

local function TagsIn(text)
    if not ns.EnchantsIn or type(text) ~= "string" then return nil end
    return ns.EnchantsIn(Plain(text))
end

local function AddLine(req, text, outgoing)
    table.insert(req.msgs, { time(), text, outgoing or nil })
    while #req.msgs > MAX_MSGS do table.remove(req.msgs, 1) end
    req.time = time()
end

---------------------------------------------------------------------------
-- Chat watching
---------------------------------------------------------------------------
-- Repeat-poster filter: count this player's matching posts (posts within
-- REPEAT_GAP seconds of each other, e.g. the same ad in three channels,
-- count once). True once they're over the limit.
local function OverRepeatLimit(name)
    local now = time()
    local log = postLog[name] or {}
    postLog[name] = log
    while log[1] and log[1] < now - REPEAT_WINDOW do table.remove(log, 1) end
    if not log[#log] or now - log[#log] >= REPEAT_GAP then table.insert(log, now) end
    local s = S()
    return s.repeatFilter and #log > (tonumber(s.repeatMax) or 4)
end

-- Newer engines can hide chat text and senders as "secret" values in
-- restricted content (instances). Those can't be compared or used as table
-- keys, so such messages are skipped. True if any argument is secret.
local IsSecret = ns.API.IsSecret
local function AnySecret(...)
    for i = 1, select("#", ...) do
        if IsSecret((select(i, ...))) then return true end
    end
    return false
end

local function OnPublic(label, text, sender, guid)
    if not Working() or type(text) ~= "string" then return end
    if AnySecret(text, sender, guid) then return end
    local name = ShortName(sender)
    if not name or name == UnitName("player") then return end
    local s = S()
    if s.blocked[name] or autoHidden[name] then return end

    local plain = Plain(text)
    local word = FindIn(plain, List("words"))
    if not word then return end

    if OverRepeatLimit(name) then
        autoHidden[name] = true
        board[name], boardSeen[name] = nil, nil
        Changed()
        return
    end
    local buyers = List("buyers", true)
    if Ignored(plain, buyers) then return end
    if s.requireBuyer and #buyers > 0 and not FindIn(plain, buyers) then return end

    local isNew = board[name] == nil
    board[name] = {
        name = name, text = text, channel = label, time = time(), word = word,
        class = ClassFromGUID(guid) or (board[name] and board[name].class),
        wants = ns.EnchantsIn and ns.EnchantsIn(plain) or nil,
    }
    -- Already talking to them: their new post's enchants go on the request.
    -- (A finished request's old tags start over first, as with whispers.)
    local req = Requests()[name]
    if req then
        if req.status == "done" and not req.tagsRestarted then
            req.wants, req.tagsRestarted = nil, true
        end
        MergeWants(req, board[name].wants)
    end
    if isNew then
        boardSeen[name] = nil
        Trim(board, MAX_BOARD)
        Alert()
        -- Learn which enchants buyers ask for (orders the ad's {enchants}).
        if ns.AdNoteDemand then ns.AdNoteDemand(plain) end
    end
    Changed()
end

ns.On("CHAT_MSG_CHANNEL", function(_, text, sender, _, channelName, _, _, _, _, baseName, _, _, guid)
    if not Working() or AnySecret(text, sender, channelName, baseName, guid) then return end
    local ch = (baseName and baseName ~= "") and baseName or channelName or "?"
    ch = ch:gsub("^%d+%.%s*", ""):match("^[^%s%-]+") or ch
    if ch == "LookingForGroup" then ch = "LFG" end
    OnPublic(ch, text, sender, guid)
end)
ns.On("CHAT_MSG_SAY", function(_, text, sender, ...)
    OnPublic("Say", text, sender, select(10, ...))
end)
ns.On("CHAT_MSG_YELL", function(_, text, sender, ...)
    OnPublic("Yell", text, sender, select(10, ...))
end)

ns.On("CHAT_MSG_WHISPER", function(_, text, sender, ...)
    if not Working() or AnySecret(text, sender, (select(10, ...))) then return end
    local name = ShortName(sender)
    if not name then return end
    local reqs = Requests()
    local req = reqs[name]
    if not req then
        req = { name = name, msgs = {}, status = "new", time = time() }
        reqs[name] = req
        Trim(reqs, MAX_REQUESTS, function(r) return r.status == "done" end)
    end
    req.class = ClassFromGUID(select(10, ...)) or req.class or (board[name] and board[name].class)
    -- Done stays done: the message is added to the conversation (hover to
    -- read it) but the request isn't reopened. Its old enchant tags were
    -- for the finished job, so the first whisper after Done starts them over.
    if req.status ~= "done" then
        req.status = "new"
    elseif not req.tagsRestarted then
        req.wants, req.tagsRestarted = nil, true
    end
    -- Enchant tags: from their Board post, and from what they whisper you
    -- (never from your own whispers: your ad would tag everything).
    if board[name] then MergeWants(req, board[name].wants) end
    MergeWants(req, TagsIn(text))
    AddLine(req, text, false)
    Alert()
    Changed()
end)

-- Your own whispers: a reply moves a request on; whispering someone from
-- the board starts tracking them.
ns.On("CHAT_MSG_WHISPER_INFORM", function(_, text, target)
    if not Working() or AnySecret(text, target) then return end
    local name = ShortName(target)
    if not name then return end
    local reqs = Requests()
    local req = reqs[name]
    if not req then
        if not board[name] then return end
        req = { name = name, msgs = {}, class = board[name].class, time = time() }
        AddLine(req, board[name].text, false)
        reqs[name] = req
        Trim(reqs, MAX_REQUESTS, function(r) return r.status == "done" end)
    end
    if req.status ~= "done" then req.status = "replied" end
    if board[name] then
        board[name].contacted = true
        MergeWants(req, board[name].wants)
    end
    AddLine(req, text, true)
    Changed()
end)

-- A completed trade with someone on the list marks them done.
ns.On("TRADE_SHOW", function()
    tradeTarget = ShortName(UnitName("NPC"))
end)
ns.On("UI_INFO_MESSAGE", function(_, a, b)
    if AnySecret(a, b) then return end
    local msg = type(b) == "string" and b or a
    if msg ~= ERR_TRADE_COMPLETE or not tradeTarget then return end
    local req = Requests()[tradeTarget]
    if req and req.status ~= "done" then
        req.status, req.tagsRestarted = "done", nil
        AddLine(req, "|cff00ff00(trade completed)|r", false)
        Changed()
    end
    tradeTarget = nil
end)

-- Star yourself when a group forms while you're working (Setup switch,
-- on by default), so customers can find you at the AH. Only on the
-- change from solo to grouped, once per group; never a loop.
local wasInGroup
local settling       -- just logged in: group info may still be arriving
local function CheckGroup()
    local inGroup = ns.API.InGroup()
    local formed = inGroup and wasInGroup == false and not settling
    wasInGroup = inGroup
    if not formed or not Working() or S().starSelf == false then return end
    -- A moment's wait: the marker can't be set until the group exists fully.
    C_Timer.After(1, ns.Safe(function()
        if ns.API.InGroup() then ns.API.StarSelf() end
    end))
end
-- After logging in, the group can show up a few seconds late; that's not a
-- new group, so roster changes are only recorded until things settle.
ns.On("PLAYER_ENTERING_WORLD", function()
    settling = true
    wasInGroup = ns.API.InGroup()
    C_Timer.After(5, ns.Safe(function()
        settling = false
        wasInGroup = ns.API.InGroup()
    end))
end)
ns.On("GROUP_ROSTER_UPDATE", CheckGroup)
ns.On("PARTY_MEMBERS_CHANGED", CheckGroup)   -- older clients
ns.On("RAID_ROSTER_UPDATE", CheckGroup)

---------------------------------------------------------------------------
-- Summary bits used by the tab button and the floating window
---------------------------------------------------------------------------
function ns.TradeBadge()
    if not ns.db then return 0 end
    local n = 0
    for _, r in pairs(Requests()) do
        if r.status == "new" then n = n + 1 end
    end
    for name in pairs(board) do
        if not boardSeen[name] then n = n + 1 end
    end
    return n
end

function ns.TradeSummary()
    Expire()
    local posts, unseen, newReq = 0, 0, 0
    for name in pairs(board) do
        posts = posts + 1
        if not boardSeen[name] then unseen = unseen + 1 end
    end
    for _, r in pairs(Requests()) do
        if r.status == "new" then newReq = newReq + 1 end
    end
    local function part(label, total, fresh)
        if fresh > 0 then return string.format("|cff00ff00%s %d (%d new)|r", label, total, fresh) end
        return string.format("%s %d", label, total)
    end
    local reqTotal = 0
    for _ in pairs(Requests()) do reqTotal = reqTotal + 1 end
    return part("Board", posts, unseen) .. "  " .. part("Whispers", reqTotal, newReq)
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local STATUS_TEXT = {
    new = "|cff00ff00new|r",
    replied = "|cffffffffreplied|r",
    done = "|cff888888done|r",
}
local STATUS_ORDER = { new = 1, replied = 2, done = 3 }

-- A labelled row button with its own tooltip. `tip` is a string, or a
-- function(button) returning one (for labels that depend on the row).
local function SmallButton(parent, text, width, onClick, tip)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 18)
    b:SetText(text)
    if b.GetFontString and b:GetFontString() then
        b:GetFontString():SetFontObject("GameFontHighlightSmall")
    end
    b:SetScript("OnClick", onClick)
    if tip then
        b:SetScript("OnEnter", function(self)
            local tipText = type(tip) == "function" and tip(self) or tip
            if not tipText then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(tipText, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    ns.Skin.Button(b)
    return b
end

-- Enchant tags as coloured text: green when you can do it from your bags
-- right now, red when the recipe hasn't been seen in this character's
-- Enchanting window, gold otherwise. `max` limits how many are spelled out
-- (the rest become "+N").
local function TagColour(name)
    local known = ns.EnchantKnown and ns.EnchantKnown(name)
    if known == false then return "|cffff5050" end
    if ns.EnchantMatsStatus and ns.EnchantMatsStatus(name) == "ready" then return "|cff40ff40" end
    return "|cffffd100"
end

local function TagText(wants, max)
    if not wants or not ns.EnchantLabel then return nil end
    local parts, n = {}, 0
    for _, name in ipairs(wants) do
        if type(name) == "string" then
            n = n + 1
            if not max or n <= max then
                parts[#parts + 1] = TagColour(name) .. ns.EnchantLabel(name) .. "|r"
            end
        end
    end
    if n == 0 then return nil end
    local s = table.concat(parts, ", ")
    if max and n > max then s = s .. " |cffffd100+" .. (n - max) .. "|r" end
    return s
end

-- Tooltip lines for the tags: all of them, and which ones you may lack.
local function TagTooltip(wants)
    local s = TagText(wants)
    if not s then return end
    GameTooltip:AddLine("Wants: " .. s, 1, 1, 1, true)
    -- Mats per enchant against your bags (TradeMats.lua).
    if ns.EnchantMatsStatus then
        for _, name in ipairs(wants) do
            if type(name) == "string" then
                local status, parts = ns.EnchantMatsStatus(name)
                local mats = status == "unknown" and "|cff999999mats unknown (open Enchanting once)|r"
                    or ns.EnchantMatsText(parts)
                if mats then
                    GameTooltip:AddLine("  " .. ns.EnchantLabel(name) .. ": " .. mats, 0.8, 0.8, 0.8, true)
                end
            end
        end
    end
    local missing = {}
    for _, name in ipairs(wants) do
        if type(name) == "string" and ns.EnchantKnown and ns.EnchantKnown(name) == false then
            missing[#missing + 1] = ns.EnchantLabel(name)
        end
    end
    if #missing > 0 then
        GameTooltip:AddLine(table.concat(missing, ", ") .. ": not in this character's enchant list "
            .. "(open Enchanting with all headers expanded to update it).", 1, 0.4, 0.4, true)
    end
end

-- Hovering a row shows the whole post or the conversation.
local function RowTooltip(row)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
    GameTooltip:AddLine(ns.ClassColored(e.name, e.class))
    TagTooltip(Wants(e))
    if row.kind == "board" then
        GameTooltip:AddLine(e.channel .. ", " .. Age(e.time) .. " ago  (matched \"" .. e.word .. "\")", 0.7, 0.7, 0.7)
        GameTooltip:AddLine(e.text, 1, 1, 1, true)
    else
        for _, m in ipairs(e.msgs) do
            if m[3] then
                GameTooltip:AddLine("you: " .. m[2], 0.6, 0.8, 1, true)
            else
                GameTooltip:AddLine(m[2], 1, 1, 1, true)
            end
        end
    end
    GameTooltip:AddLine("Click to whisper " .. e.name .. ", Ctrl-click to invite.", 0.5, 0.8, 1)
    GameTooltip:Show()
end

local ROW_W = 586

local function CreateRow(parent, i)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -(i - 1) * ROW_H)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    local function FS(x, w, justify)
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", x, 0)
        if w then fs:SetWidth(w) end
        fs:SetJustifyH(justify or "LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        return fs
    end
    row.age = FS(2, 30)
    row.name = FS(34, 84)
    row.info = FS(120, 48)

    -- Buttons, right to left: Remove, Done/Block, Invite, Got you.
    row.x = SmallButton(row, "Remove", 56, function()
        local e = row.entry
        if row.kind == "board" then board[e.name] = nil else Requests()[e.name] = nil end
        GameTooltip:Hide()
        Changed()
    end, function()
        return row.kind == "board" and "Take this post off the Board (they come back if they post again)."
            or "Take this person off the Requests list."
    end)
    row.x:SetPoint("RIGHT", row, "RIGHT", -2, 0)

    -- Requests: Done marks it finished and sends your thank-you whisper
    -- (Setup; blank sends nothing); Reopen undoes that silently.
    -- Board: the same slot is Block.
    row.done = SmallButton(row, "Done", 52, function()
        local e = row.entry
        if row.kind == "board" then
            GameTooltip:Hide()
            Block(e.name)
            return
        end
        if e.status == "done" then
            e.status = "replied"
        else
            e.status, e.tagsRestarted = "done", nil
            -- The thank-you goes out once per person, however often they're
            -- reopened and finished again.
            local thanks = strtrim(S().thanks or "")
            if thanks ~= "" and not e.thanked then
                SendChatMessage(thanks, "WHISPER", nil, e.name)
                e.thanked = true
            end
        end
        Changed()
    end, function()
        local e = row.entry
        if row.kind == "board" then
            return "Block " .. e.name .. ": never show their posts on the Board again. Undo under Setup."
        elseif e.status == "done" then
            return "Move back to the open list (sends nothing)."
        end
        local thanks = strtrim(S().thanks or "")
        if thanks == "" then return "Mark as done." end
        if e.thanked then return "Mark as done (already thanked, so nothing is sent)." end
        return "Mark as done and whisper " .. e.name .. ":\n\"" .. thanks .. "\""
    end)
    row.done:SetPoint("RIGHT", row.x, "LEFT", -3, 0)

    row.inv = SmallButton(row, "Invite", 48, function() Invite(row.entry.name) end,
        function() return "Invite " .. row.entry.name .. " to your group." end)
    row.inv:SetPoint("RIGHT", row.done, "LEFT", -3, 0)

    row.w = SmallButton(row, "Got you", 58, function() GotYou(row.entry.name) end, function()
        local reply = strtrim(S().reply or "")
        if reply == "" then
            return "No quick reply set (Setup), so this just opens a whisper to "
                .. row.entry.name .. "."
        end
        return "Whisper " .. row.entry.name .. " right now:\n\"" .. reply .. "\""
    end)
    row.w:SetPoint("RIGHT", row.inv, "LEFT", -3, 0)

    -- Board only: Ask sends your ask message straight away, for vague posts
    -- like "LF enchanter". Sending it moves them onto Requests.
    row.ask = SmallButton(row, "Ask", 40, function()
        local ask = strtrim(S().ask or "")
        if ask ~= "" then SendChatMessage(ask, "WHISPER", nil, row.entry.name) end
    end, function()
        local ask = strtrim(S().ask or "")
        if ask == "" then return "Set an ask message under Setup first." end
        return "Whisper " .. row.entry.name .. " right now:\n\"" .. ask .. "\""
    end)
    row.ask:SetPoint("RIGHT", row.w, "LEFT", -3, 0)

    -- Message text fills whatever room the buttons leave.
    row.text = FS(170)
    row.text:SetPoint("RIGHT", row.w, "LEFT", -6, 0)

    -- Clicking the row (not its buttons) opens a blank whisper to them;
    -- nothing is sent until you type and press Enter. Ctrl-click invites.
    row:SetScript("OnClick", ns.Safe(function()
        local e = row.entry
        if not e then return end
        if IsControlKeyDown and IsControlKeyDown() then
            Invite(e.name)
        elseif ChatFrame_SendTell then
            ChatFrame_SendTell(e.name)
        elseif ChatFrame_OpenChat then
            ChatFrame_OpenChat("/w " .. e.name .. " ")
        end
    end))
    row:SetScript("OnEnter", RowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Row(row)
    ns.Skin.Fonts(row, 0)
    return row
end

-- Fills one section's rows (reusing its row pool) from a sorted list.
local function DrawRows(sec, list, kind)
    local rows = sec.rows
    for i, e in ipairs(list) do
        local row = rows[i] or CreateRow(sec.child, i)
        rows[i] = row
        row.entry, row.kind = e, kind
        local dim = kind == "requests" and e.status == "done"
        -- Anything under a minute old shows its age in green.
        local age = Age(e.time)
        row.age:SetText((not dim and time() - e.time < 60) and ("|cff00ff00" .. age .. "|r") or age)
        row.name:SetText(dim and ("|cff888888" .. e.name .. "|r") or ns.ClassColored(e.name, e.class))
        if kind == "board" then
            row.info:SetText(e.contacted and "|cff66bbffreplied|r" or ("|cffaaaaaa" .. e.channel .. "|r"))
            local tags = TagText(Wants(e), 2)
            row.text:SetText(tags and (tags .. "  " .. e.text) or e.text)
            row.done:SetText("Block")
            row.ask:Show()
            row.text:SetPoint("RIGHT", row.ask, "LEFT", -6, 0)
            row.done:Show()
        else
            row.info:SetText(STATUS_TEXT[e.status] or e.status)
            local last = e.msgs[#e.msgs]
            local text = last and ((last[3] and "|cff99ccffyou:|r " or "") .. last[2]) or ""
            local tags = TagText(Wants(e), 2)
            if tags then text = tags .. "  |cff888888-|r " .. text end
            row.text:SetText(dim and ("|cff888888" .. text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r") or text)
            row.done:SetText(e.status == "done" and "Reopen" or "Done")
            row.ask:Hide()
            row.text:SetPoint("RIGHT", row.w, "LEFT", -6, 0)
            row.done:Show()
        end
        row:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    sec.child:SetHeight(math.max(#list * ROW_H, 1))
end

local function SortedRequests()
    local list = {}
    for _, r in pairs(Requests()) do table.insert(list, r) end
    table.sort(list, function(a, b)
        local sa, sb = STATUS_ORDER[a.status] or 9, STATUS_ORDER[b.status] or 9
        if sa ~= sb then return sa < sb end
        return a.time > b.time
    end)
    return list
end

local HEAD_H = 20      -- a section's header line (title + Clear)
local SECTION_GAP = 6

-- Places the two sections: Requests on top, sized to its rows (at most
-- half the space) or one header line when empty;
-- Board gets the rest. Only re-anchors when something changed.
local function LayoutLists(nReq)
    if not panel or not panel.req then return end
    local h = panel:GetHeight() or 0
    local avail = h - 54 - 4 - HEAD_H * 2 - SECTION_GAP
    local cap = 3
    if avail > 0 then cap = math.max(1, math.floor(avail * 0.5 / ROW_H)) end
    local shown = math.min(nReq, cap)
    local key = shown .. ":" .. math.floor(h)
    if panel.layoutKey == key then return end
    panel.layoutKey = key

    local req, bd = panel.req, panel.board
    local top = -54
    req.scroll:ClearAllPoints()
    if shown > 0 then
        req.scroll:SetPoint("TOPLEFT", 4, top - HEAD_H)
        req.scroll:SetPoint("TOPRIGHT", -24, top - HEAD_H)
        req.scroll:SetHeight(shown * ROW_H)
        req.scroll:Show()
    else
        req.scroll:Hide()
    end
    local bTop = top - HEAD_H - shown * ROW_H - SECTION_GAP
    bd.clear:ClearAllPoints()
    bd.clear:SetPoint("TOPRIGHT", -4, bTop)
    bd.head:ClearAllPoints()
    bd.head:SetPoint("TOPLEFT", 8, bTop)
    bd.head:SetPoint("BOTTOMRIGHT", bd.clear, "BOTTOMLEFT", -8, 0)
    bd.scroll:ClearAllPoints()
    bd.scroll:SetPoint("TOPLEFT", 4, bTop - HEAD_H)
    bd.scroll:SetPoint("BOTTOMRIGHT", -24, 4)
    bd.empty:ClearAllPoints()
    bd.empty:SetPoint("TOPLEFT", 10, bTop - HEAD_H - 14)
    bd.empty:SetPoint("TOPRIGHT", -10, bTop - HEAD_H - 14)
    -- Rows stretch to their list's width (the scroll frame may have been
    -- hidden when it last changed size).
    for _, sec in ipairs({ req, bd }) do
        local w = sec.scroll:GetWidth()
        if w and w > 0 then sec.child:SetWidth(w) end
    end
end

-- The Board view: Requests (whispers) on top, chat posts below.
local function DrawLists()
    Expire()
    local req, bd = panel.req, panel.board

    -- Requests
    local reqs = SortedRequests()
    local newReq, anyDone = 0, false
    for _, r in ipairs(reqs) do
        if r.status == "new" then newReq = newReq + 1 end
        if r.status == "done" then anyDone = true end
    end
    LayoutLists(#reqs)
    DrawRows(req, reqs, "requests")
    if #reqs == 0 then
        req.head:SetText("Requests  |cff888888- no whispers yet. Anyone who whispers you while you work shows here.|r")
        req.clear:Hide()
    else
        req.head:SetText("Requests (" .. #reqs .. (newReq > 0 and (", |cff00ff00" .. newReq .. " new|r") or "") .. ")")
        req.clear:Show()
        -- "Clear done" while any are finished; otherwise "Clear all",
        -- which needs a second click within a few seconds.
        if anyDone then
            req.clear.armed = nil
            req.clear:SetText("Clear done")
        elseif req.clear.armed and GetTime() - req.clear.armed < 4 then
            req.clear:SetText("|cffff6060Click again|r")
        else
            req.clear.armed = nil
            req.clear:SetText("Clear all")
        end
    end

    -- Board
    local posts = {}
    for name, p in pairs(board) do
        table.insert(posts, p)
        boardSeen[name] = true
    end
    table.sort(posts, function(a, b) return a.time > b.time end)
    DrawRows(bd, posts, "board")
    bd.head:SetText(#posts > 0 and ("Board (" .. #posts .. ")") or "Board")
    bd.clear:SetShown(#posts > 0)
    if #posts > 0 then
        bd.empty:Hide()
    else
        if not Working() and #reqs == 0 then
            bd.empty:SetText("Press |cffffd100Start working|r to watch trade chat and track whispers.\n\n"
                .. "While you work, gold per hour runs and posts mentioning your\n"
                .. "watch words show here. Change the words under Setup.")
        elseif not Working() then
            bd.empty:SetText("Not watching chat. Press |cffffd100Start working|r to watch it.")
        else
            bd.empty:SetText("Watching chat... nothing matching your watch words yet.")
        end
        bd.empty:Show()
    end
end

-- Setup's word-list Reset buttons ask first. data = the setting key.
local WORD_DEFAULTS = { words = DEFAULT_WORDS, buyers = DEFAULT_BUYERS, ignore = DEFAULT_IGNORE }
StaticPopupDialogs["POOGEYTOOLS_RESET_WORDS"] = {
    text = "Put the %s back to the default words?\nWords you added to it are lost.",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, key)
        if not WORD_DEFAULTS[key] then return end
        S()[key] = WORD_DEFAULTS[key]
        if panel and panel.setup then panel.setup.Load() end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Setup view: a scrolling page in four sections of edit boxes (saved when
-- you press Enter or click away; "Saved" flashes when the value changed)
-- and switches. Returns the scroll frame and its content.
local function CreateSetup(parent)
    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsSetupScroll", parent, "UIPanelScrollFrameTemplate")
    local f = CreateFrame("Frame", nil, scroll)
    f:SetSize(570, 500)
    scroll:SetScrollChild(f)
    f.boxes, f.checks = {}, {}
    local y = -4
    local BOX_W = 550
    local SAVE_TIP = "\n\nPress Enter or click elsewhere to save. Esc undoes typing that isn't saved yet."

    local function Tip(frame, text)
        frame:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(text, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    -- A line of text across the page; `right` keeps room at the right end.
    local function Text(text, font, right)
        local fs = f:CreateFontString(nil, "OVERLAY", font)
        fs:SetPoint("TOPLEFT", 4, y)
        fs:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12 - (right or 0), y)
        fs:SetJustifyH("LEFT")
        fs:SetText(text)
        return fs
    end
    local function Heading(text)
        local fs = Text(text, "GameFontNormal")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        y = y - 20
    end
    -- Green "Saved" for a second or two. The counter stops an older
    -- timer from hiding a newer flash early.
    local function Flash(fs)
        fs.n = (fs.n or 0) + 1
        local n = fs.n
        fs:Show()
        C_Timer.After(2, ns.Safe(function() if fs.n == n then fs:Hide() end end))
    end
    -- An edit box, not yet placed; its "Saved" text is placed by the caller.
    -- get/set default to S()[key].
    local function MakeBox(key, width, numeric, tip, get, set)
        local eb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        eb:SetSize(width, 20)
        eb:SetAutoFocus(false)
        if numeric then eb:SetNumeric(true) end
        eb:SetMaxLetters(numeric and 3 or 1000)
        eb.Get = get or function() return tostring(S()[key] or "") end
        eb.Set = set or function(v) S()[key] = v end
        eb.saved = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        eb.saved:SetText("|cff00ff00Saved|r")
        eb.saved:Hide()
        local function Save(self)
            local before = self.Get()
            local v = self:GetText()
            if numeric then v = math.max(1, tonumber(v) or 1) end
            self.Set(v)
            local after = self.Get()
            -- Show what was stored (a 0 becomes 1, names get capitalised).
            if self:GetText() ~= after then self:SetText(after) end
            if after ~= before then Flash(self.saved) end
        end
        eb:SetScript("OnEnterPressed", function(self) Save(self); self:ClearFocus() end)
        eb:SetScript("OnEditFocusLost", Save)
        eb:SetScript("OnEscapePressed", function(self) self:SetText(self.Get()); self:ClearFocus() end)
        Tip(eb, tip .. SAVE_TIP)
        table.insert(f.boxes, eb)
        ns.Skin.Edit(eb)
        return eb
    end
    -- A labelled full-width box. With resetKey/resetName the label row also
    -- gets a Reset button for that word list.
    local function Field(label, key, tip, resetKey, resetName, get, set)
        local right = resetKey and 100 or 44
        local fs = Text(label, "GameFontNormalSmall", right)
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        local eb = MakeBox(key, BOX_W, false, tip, get, set)
        local reset
        if resetKey then
            reset = SmallButton(f, "Reset", 56, function()
                StaticPopup_Show("POOGEYTOOLS_RESET_WORDS", resetName, nil, resetKey)
            end, "Put the " .. resetName .. " back to the default words. Asks first.")
            reset:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y + 2)
            eb.saved:SetPoint("RIGHT", reset, "LEFT", -6, 0)
            y = y - 20
        else
            eb.saved:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y)
            y = y - 14
        end
        eb:SetPoint("TOPLEFT", 10, y)
        eb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y)
        y = y - 26
        return eb
    end
    local function Check(label, tip, get, set)
        local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        cb:SetPoint("TOPLEFT", 2, y + 2)
        cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        cb.label:SetText(label)
        -- The label is part of the button: hovering or clicking it works too.
        cb:SetHitRectInsets(0, -(cb.label:GetStringWidth() + 4), 0, 0)
        cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
        Tip(cb, tip)
        cb.get = get
        table.insert(f.checks, cb)
        ns.Skin.Check(cb)
        y = y - 22
        return cb
    end
    local function Gap(n) y = y - (n or 10) end

    -- Intro: what gets watched and how saving works. Room for 5 lines.
    Text("Watches every chat channel you've joined (Trade, LFG, World...) plus /say and "
        .. "/yell, only while you're working. Whispers always reach Requests, even from "
        .. "blocked players. Typed changes save when you press Enter or click elsewhere; "
        .. "Esc undoes typing that isn't saved yet. Post ad sends one message per click: "
        .. "posting the same ad too often can still get you reported for spam.",
        "GameFontDisableSmall")
    y = y - 70

    Heading("What to watch for")
    Field("Watch words (comma separated; part of a word is enough)", "words",
        "A chat post shows on the Board only if it contains one of these. "
        .. "\"ench\" also matches \"enchanter\".", "words", "watch word list")
    Field("Buyer words (whole words): words buyers use and sellers don't", "buyers",
        "Used by the switch below. A buyer phrase that includes an ignore word, like "
        .. "\"anyone selling\", still counts as a buyer, so that post isn't ignored.",
        "buyers", "buyer word list")
    Check("Only show posts that also have one of the buyer words",
        "On: a post needs a watch word and a buyer word to show. Keeps most sellers' "
        .. "adverts off the Board. Off: any post with a watch word shows.",
        function() return S().requireBuyer end, function(v) S().requireBuyer = v end)
    Gap(4)
    Field("Ignore posts containing (whole words)", "ignore",
        "A post with any of these never shows, unless a buyer phrase that includes "
        .. "the word matches (\"anyone selling\" beats \"selling\").", "ignore", "ignore word list")

    Gap()
    Heading("Filtering out noise")
    local rep = Check("Hide players who post more than",
        "On: anyone posting matching posts more often than this in 15 minutes is "
        .. "hidden from the Board for this session (usually adverts). The same post "
        .. "in several channels at once counts once.",
        function() return S().repeatFilter end, function(v) S().repeatFilter = v end)
    local repBox = MakeBox("repeatMax", 30, true,
        "How many posts in 15 minutes are allowed before a player is hidden.")
    repBox:SetPoint("LEFT", rep.label, "RIGHT", 8, 0)
    local repText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    repText:SetPoint("LEFT", repBox, "RIGHT", 4, 0)
    repText:SetText("times in 15 minutes (adverts)")
    repBox.saved:SetPoint("LEFT", repText, "RIGHT", 8, 0)

    f.hiddenText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hiddenText:SetPoint("TOPLEFT", 28, y)
    f.hiddenText:SetPoint("TOPRIGHT", f, "TOPRIGHT", -96, y)
    f.hiddenText:SetJustifyH("LEFT")
    local unhide = SmallButton(f, "Unhide", 76, function()
        wipe(autoHidden); wipe(postLog)
        f.Refresh()
    end, "Show everyone hidden as a repeat poster again and restart their post counts.")
    unhide:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y + 2)
    y = y - 30

    Field("Blocked players (comma separated; Block on a Board post adds one)", "blocked",
        "Their posts never show on the Board. Their whispers still reach Requests. "
        .. "Delete a name here (or /poogey unblock Name) to unblock.", nil, nil,
        function() return table.concat(SortedKeys(S().blocked), ", ") end,
        function(v)
            local blocked = {}
            for part in v:gmatch("[^,]+") do
                part = strtrim(part)
                if part ~= "" then
                    blocked[part:sub(1, 1):upper() .. part:sub(2):lower()] = true
                end
            end
            S().blocked = blocked
        end)

    Gap()
    Heading("Messages you send")
    Field("Quick reply, sent straight away when you click Got you", "reply",
        "Whispered to the player when you click Got you on a request. "
        .. "Blank: Got you just opens a whisper for you to type.")
    Field("Thank-you whisper sent when you click Done on a request (blank = none)", "thanks",
        "Whispered once per person when you click Done on a request. Blank sends nothing.")
    Field("Ask message, sent straight away when you click Ask on a Board post", "ask",
        "Whispered to the poster when you click Ask on a Board post.")

    Gap()
    Heading("While working")
    Text("Forget board posts after this many minutes", "GameFontNormalSmall")
    y = y - 14
    local expireBox = MakeBox("expire", 40, true,
        "Board posts older than this many minutes are removed.")
    expireBox:SetPoint("TOPLEFT", 10, y)
    expireBox.saved:SetPoint("LEFT", expireBox, "RIGHT", 8, 0)
    y = y - 26
    Check("Sound for new board posts and whispers",
        "Plays a sound when a new post reaches the Board or someone whispers you.",
        function() return S().sound end, function(v) S().sound = v end)
    Check("Put a star marker on yourself when a group forms while working",
        "When you go from solo to grouped while working, you get the star raid marker "
        .. "so customers can spot you (in a raid this needs leader or assist).",
        function() return S().starSelf ~= false end, function(v) S().starSelf = v end)
    Check("Show the mats helper next to the trade window while working",
        "A panel beside the trade window says whether the customer's mats are enough. "
        .. "It only reads; it never casts or trades.",
        function() return S().matsPanel ~= false end, function(v) S().matsPanel = v end)
    Check("Show the gold-per-hour floating window while working",
        "The small movable window with your gold per hour, new-post count and Post ad.",
        function() return ns.db.settings.gphShowWindow ~= false end,
        function(v) ns.GphSetWindowShown(v) end)
    f:SetHeight(-y + 10)

    -- Live bits (checkboxes, auto-hidden list); safe to call every second.
    function f.Refresh()
        for _, cb in ipairs(f.checks) do cb:SetChecked(cb.get() and true or false) end
        local names = SortedKeys(autoHidden)
        if #names == 0 then
            f.hiddenText:SetText("Nobody hidden as a repeat poster this session.")
        else
            f.hiddenText:SetText("Hidden this session: " .. table.concat(names, ", "))
        end
    end
    -- Everything, including edit boxes you aren't typing in.
    function f.Load()
        for _, eb in ipairs(f.boxes) do
            if not eb:HasFocus() then eb:SetText(eb.Get()) end
        end
        f.Refresh()
    end
    f:SetScript("OnShow", f.Load)
    ns.Skin.Fonts(f, 0)
    return scroll, f
end

local dock, tradeWin                 -- the main window's Trade tab, and the pop-out
local PopOut, Dock, ToggleWork       -- defined after the panel is built

local function Popped() return ns.db.settings.tradePopped == true end

-- The panel is built once and moved between the dock and the pop-out.
local function BuildPanel()
    panel = CreateFrame("Frame", nil, UIParent)
    panel:Hide()

    -- Top bar: work toggle, pause, gold per hour, pop out / dock.
    panel.work = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.work:SetSize(116, 22)
    panel.work:SetPoint("TOPLEFT", 4, 0)
    panel.work:SetScript("OnClick", function() ToggleWork() end)

    panel.pause = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.pause:SetSize(64, 22)
    panel.pause:SetPoint("LEFT", panel.work, "RIGHT", 4, 0)
    panel.pause:SetScript("OnClick", function() ns.GphPause() end)

    panel.pop = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.pop:SetSize(80, 22)
    panel.pop:SetPoint("TOPRIGHT", -4, 0)
    panel.pop:SetScript("OnClick", function() if Popped() then Dock() else PopOut() end end)
    panel.pop:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(Popped() and "Put Trade back in the main window."
            or "Move Trade into its own window, without the Gold / Reputation / Cooldowns tabs. "
            .. "Press Dock or close it to put it back.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    panel.pop:SetScript("OnLeave", function() GameTooltip:Hide() end)
    panel.gph1 = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.gph1:SetPoint("TOPLEFT", 196, -1)
    panel.gph1:SetPoint("TOPRIGHT", -90, -1)
    panel.gph1:SetJustifyH("LEFT")
    panel.gph2 = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    panel.gph2:SetPoint("TOPLEFT", 196, -13)
    panel.gph2:SetPoint("TOPRIGHT", -90, -13)
    panel.gph2:SetJustifyH("LEFT")

    -- View switcher.
    panel.views = {}
    local names = { { "board", "Board" }, { "ad", "Ad" }, { "setup", "Setup" } }
    local viewTips = {
        board = "Whispers (Requests) on top, matching chat posts (Board) below.",
        ad = "Edit your trade ad and pick which enchants it lists.",
        setup = "Watch words, filters, replies and other Trade settings.",
    }
    for i, v in ipairs(names) do
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetSize(96, 20)
        b:SetPoint("TOPLEFT", 4 + (i - 1) * 99, -28)
        b.label = v[2]
        b:SetScript("OnClick", function() view = v[1]; ns.RefreshTradePanel() end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(viewTips[v[1]], 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        panel.views[v[1]] = b
    end

    -- Post ad (TradeAds.lua), at the right end of the view row.
    if ns.CreateAdButton then
        panel.ad = ns.CreateAdButton(panel, 96, 20)
        panel.ad:SetPoint("TOPRIGHT", -4, -28)
    end

    -- Board view: two sections, each a header line with a Clear button and
    -- a named scroll list (named so the skin can find its scroll bar).
    local function Section(scrollName, clearText, clearTip, onClear)
        local sec = { rows = {} }
        sec.head = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        sec.head:SetJustifyH("LEFT")
        if sec.head.SetWordWrap then sec.head:SetWordWrap(false) end
        sec.clear = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        sec.clear:SetSize(90, 18)
        sec.clear:SetText(clearText)
        sec.clear:SetScript("OnClick", function(self) onClear(self); Changed() end)
        sec.clear:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(type(clearTip) == "function" and clearTip(self) or clearTip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        sec.clear:SetScript("OnLeave", function() GameTooltip:Hide() end)
        sec.scroll = CreateFrame("ScrollFrame", scrollName, panel, "UIPanelScrollFrameTemplate")
        sec.child = CreateFrame("Frame", nil, sec.scroll)
        sec.child:SetSize(ROW_W, 1)
        sec.scroll:SetScrollChild(sec.child)
        sec.scroll:SetScript("OnSizeChanged", function(_, w) sec.child:SetWidth(w) end)
        ns.Skin.Button(sec.clear)
        ns.Skin.Scroll(sec.scroll)
        return sec
    end

    panel.req = Section("PoogeyToolsTradeReqScroll", "Clear done", function()
        local any = false
        for _, r in pairs(Requests()) do if r.status == "done" then any = true end end
        if any then return "Remove the requests you've marked done." end
        return "Remove every request from the list. Click twice to confirm (sends nothing)."
    end, function(self)
        local reqs, any = Requests(), false
        for name, r in pairs(reqs) do
            if r.status == "done" then reqs[name] = nil; any = true end
        end
        if any then return end
        -- Nothing finished: clearing everything needs a second click.
        if self.armed and GetTime() - self.armed < 4 then
            wipe(reqs)
            self.armed = nil
        else
            self.armed = GetTime()
            -- Put the label back once the few seconds are up.
            C_Timer.After(4.1, ns.Safe(function() ns.RefreshTradePanel() end))
        end
    end)
    panel.req.clear:SetPoint("TOPRIGHT", -4, -54)
    panel.req.head:SetPoint("TOPLEFT", 8, -54)
    panel.req.head:SetPoint("BOTTOMRIGHT", panel.req.clear, "BOTTOMLEFT", -8, 0)

    panel.board = Section("PoogeyToolsTradeScroll", "Clear",
        "Remove every post from the Board (players come back if they post again).",
        function() wipe(board); wipe(boardSeen) end)
    panel.board.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")

    -- Re-place the sections whenever the window is resized.
    panel:SetScript("OnSizeChanged", ns.Safe(function()
        panel.layoutKey = nil
        if ns.db and view == "board" then
            local n = 0
            for _ in pairs(Requests()) do n = n + 1 end
            LayoutLists(n)
        end
    end))

    panel.setupScroll, panel.setup = CreateSetup(panel)
    panel.setupScroll:SetPoint("TOPLEFT", 4, -54)
    panel.setupScroll:SetPoint("BOTTOMRIGHT", -24, 4)
    panel.setupScroll:SetScript("OnSizeChanged", function(_, w) panel.setup:SetWidth(w) end)

    -- Ad view: the ad editor and enchant picker (TradeAds.lua).
    if ns.CreateAdEditor then
        panel.adScroll, panel.adEdit = ns.CreateAdEditor(panel)
        panel.adScroll:SetPoint("TOPLEFT", 4, -54)
        panel.adScroll:SetPoint("BOTTOMRIGHT", -24, 4)
        panel.adScroll:Hide()
        ns.Skin.Scroll(panel.adScroll)
    end

    -- atrocityEssentials look, when it's installed (see Skin.lua).
    for _, b in ipairs({ panel.work, panel.pause, panel.pop }) do ns.Skin.Button(b) end
    for _, b in pairs(panel.views) do ns.Skin.Button(b) end
    ns.Skin.Scroll(panel.setupScroll)
    ns.Skin.Fonts(panel, 0)
    return panel
end

local function Place(host, l, t, r, b)
    panel:SetParent(host)
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", host, "TOPLEFT", l, t)
    panel:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", r, b)
    panel:Show()
end

-- The pop-out: just the Trade panel in its own movable, resizable window.
-- Closing it (X) docks Trade back into the main window, same as Dock.
local function CreateTradeWindow()
    tradeWin = CreateFrame("Frame", "PoogeyToolsTradeFrame", UIParent, "BasicFrameTemplateWithInset")
    tradeWin:SetSize(600, 380)
    tradeWin:SetFrameStrata("HIGH")
    tradeWin:SetClampedToScreen(true)
    tradeWin:SetMovable(true)
    tradeWin:EnableMouse(true)
    tradeWin:RegisterForDrag("LeftButton")
    local function SavePos(self)
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.settings.tradeWindow = { point, relPoint, x, y }
    end
    tradeWin:SetScript("OnDragStart", tradeWin.StartMoving)
    tradeWin:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); SavePos(self) end)

    local pos = ns.db.settings.tradeWindow
    if pos then
        tradeWin:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        tradeWin:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
    end
    if tradeWin.TitleText then tradeWin.TitleText:SetText("Working trade") end

    -- Tall enough for both Board view sections.
    ns.Skin.MakeResizable(tradeWin, 560, 300, "tradeWindowSize", SavePos)

    local elapsed = 0
    tradeWin:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then
            elapsed = 0
            ns.RefreshTradePanel()
        end
    end)
    tradeWin:SetScript("OnShow", function() ns.RefreshTradePanel() end)
    -- Hiding the pop-out leaves the main window's tab showing "Open trade window".
    tradeWin:SetScript("OnHide", function() if ns.RefreshUI then ns.RefreshUI() end end)

    -- Hooked on the X itself rather than OnHide, which also fires when the
    -- whole UI is hidden (Alt+Z) and would dock by accident.
    local close = tradeWin.CloseButton or _G["PoogeyToolsTradeFrameCloseButton"]
    if close then close:SetScript("OnClick", function() Dock(false) end) end

    ns.Skin.Frame(tradeWin)
    ns.Skin.Fonts(tradeWin, 0)
end

PopOut = function()
    ns.db.settings.tradePopped = true
    if not panel then BuildPanel() end
    if not tradeWin then CreateTradeWindow() end
    -- Bottom inset leaves room for the resize grip under the scroll bar.
    Place(tradeWin, 10, -28, -8, 18)
    tradeWin:Show()
    Changed()
end

-- Back into the main window's Trade tab. The Dock button also opens the main
-- window there; the pop-out's X (openMain = false) just docks quietly.
Dock = function(openMain)
    ns.db.settings.tradePopped = false
    if tradeWin then tradeWin:Hide() end
    if openMain ~= false then
        ns.ShowTab("trade")   -- RefreshTradePanel moves the panel into the tab
    elseif ns.RefreshUI then
        ns.RefreshUI()
    end
end

ToggleWork = function()
    ns.GphToggle()
    if Working() and Popped() then PopOut() end
end

-- Open Trade wherever it lives (used by /poogey trade and the floating window).
function ns.ShowTrade()
    view = "board"
    if Popped() then PopOut() else ns.ShowTab("trade") end
end

-- The main window's Trade tab. Holds the panel, or a note when it's popped out.
function ns.CreateTradePanel(parent)
    -- While popped out this tab just says so, with two buttons.
    dock = CreateFrame("Frame", nil, parent)
    dock.back = CreateFrame("Button", nil, dock, "UIPanelButtonTemplate")
    dock.back:SetSize(130, 22)
    dock.back:SetPoint("TOPRIGHT", -4, 0)
    dock.open = CreateFrame("Button", nil, dock, "UIPanelButtonTemplate")
    dock.open:SetSize(140, 22)
    dock.open:SetPoint("RIGHT", dock.back, "LEFT", -4, 0)
    dock.open:SetText("Open trade window")
    dock.open:SetScript("OnClick", function() PopOut() end)
    dock.note = dock:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    dock.note:SetPoint("TOPLEFT", 4, -4)
    dock.note:SetPoint("RIGHT", dock.open, "LEFT", -8, 0)
    dock.note:SetJustifyH("LEFT")
    dock.note:SetText("Trade is popped out into its own window.")
    dock.back:SetText("Put it back here")
    dock.back:SetScript("OnClick", function() Dock() end)
    ns.Skin.Button(dock.open)
    ns.Skin.Button(dock.back)
    ns.Skin.Font(dock.note)
    if not panel then BuildPanel() end
    return dock
end

-- Logging in mid-session with Trade popped out: bring the window back.
ns.On("PLAYER_LOGIN", function()
    C_Timer.After(2, function()
        local ok, err = pcall(function()
            if Working() and Popped() then PopOut() end
        end)
        if not ok then ns.ReportError(err) end
    end)
end)

function ns.RefreshTradePanel()
    -- Main window's Trade tab: holds the panel unless it's popped out.
    if dock then
        local popped = Popped()
        dock.note:SetShown(popped)
        dock.open:SetShown(popped)
        dock.back:SetShown(popped)
        if not popped and panel and panel:GetParent() ~= dock then
            panel:SetParent(dock)
            panel:ClearAllPoints()
            panel:SetAllPoints(dock)
            panel:Show()
        end
    end
    if not panel or not panel:IsVisible() then return end
    local st = ns.GphState()
    local popped = Popped()
    panel.pop:SetText(popped and "Dock" or "Pop out")

    panel.work:SetText(st and "Stop working" or "Start working")
    if panel.ad and ns.RefreshAdButton then ns.RefreshAdButton(panel.ad) end
    if st then
        panel.pause:Enable()
        panel.pause:SetText(st.running and "Pause" or "Resume")
        panel.gph1:SetText((st.running and "|cff00ff00working|r " or "|cffffd100paused|r ")
            .. st.elapsed .. "   net " .. st.net)
        panel.gph2:SetText("|cffffd100" .. (st.perHour and (st.perHour .. " / hour") or "rate after 1 minute") .. "|r")
    else
        panel.pause:Disable()
        panel.pause:SetText("Pause")
        panel.gph1:SetText("|cff888888not working|r")
        panel.gph2:SetText("")
    end

    -- View buttons; Board shows what's new there while you're elsewhere.
    Expire()
    if view == "ad" and not panel.adScroll then view = "board" end
    for key, b in pairs(panel.views) do
        local n = (key == "board" and view ~= "board") and ns.TradeBadge() or 0
        b:SetText(b.label .. (n > 0 and (" |cff00ff00(" .. n .. ")|r") or ""))
        ns.Skin.SetSelected(b, key == view)
    end

    local onBoard = view == "board"
    for _, sec in ipairs({ panel.req, panel.board }) do
        sec.head:SetShown(onBoard)
        if not onBoard then
            sec.clear:Hide()
            sec.scroll:Hide()
        end
    end
    if not onBoard then
        panel.board.empty:Hide()
        panel.layoutKey = nil       -- re-place (and re-show) the sections on return
    else
        panel.board.scroll:Show()   -- Requests' scroll is shown by LayoutLists
    end
    if panel.adScroll then panel.adScroll:SetShown(view == "ad") end
    if view == "ad" then
        panel.setupScroll:Hide()
        panel.adEdit.Refresh()
    elseif view == "setup" then
        panel.setupScroll:Show()
        panel.setup.Refresh()
    else
        panel.setupScroll:Hide()
        DrawLists()
    end
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
ns.AddCommand("work", "start or stop working trade (gold per hour + chat watching)", function()
    ToggleWork()
end)
ns.AddCommand("trade", "open Trade (its own window if popped out)", function()
    ns.ShowTrade()
end)
ns.AddCommand("block", "<name> hide a player from the Trade board (no name: list)", function(arg)
    arg = strtrim(arg or "")
    if arg == "" then
        local list = SortedKeys(S().blocked)
        ns.Print(#list == 0 and "nobody is blocked." or ("blocked: " .. table.concat(list, ", ")))
        return
    end
    Block(arg:sub(1, 1):upper() .. arg:sub(2):lower())
end)
ns.AddCommand("unblock", "<name> show a blocked player on the Trade board again", function(arg)
    arg = strtrim(arg or "")
    if arg == "" then ns.Print("usage: /poogey unblock Name") return end
    Unblock(arg)
end)
