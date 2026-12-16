-- PoogeyTools: Trade
-- The "I'm working trade" tab, for selling enchants (or any service).
-- Press Clock in and, until you clock out:
--   * gold per hour runs (GoldPerHour.lua does the counting)
-- The Board view shows two lists, one above the other:
--   * Requests (top): everyone who whispers you, and everyone you whisper
--     from the board, with the conversation, until you mark them done
--   * Board (below): posts in any chat channel you're in, /say or /yell
--     that contain one of your watch words, newest first, one per player
-- Clicking a row opens a blank whisper (on this client the addon's own
-- quick chat box, QuickChat.lua); you press Enter yourself. Got you
-- (quick reply), Ask, Done's thank-you and Post ad (TradeAds.lua) send
-- straight from a click.

local addonName, ns = ...

local ROW_H = 26
local MAX_BOARD = 60
local MAX_REQUESTS = 60
local MAX_MSGS = 12          -- conversation lines kept per request
local MAX_GIVEN = 6          -- enchants remembered per request (req.given)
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
local boardShiftAt = 0       -- GetTime() when a whisper last took a post off the Board

-- Taking a post off the Board moves the rows under your mouse, so for half a
-- second after that, row clicks are ignored: the second click of a
-- double-click can't land on a different player's button.
local function Settled() return GetTime() - boardShiftAt > 0.5 end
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
    -- Got you used to start blank, so it only opened a whisper. Fill the
    -- untouched blank once; a reply you clear yourself after that stays blank.
    if t.reply == nil or (t.reply == "" and not t.replyFilled) then
        t.reply = "Got you! I'll be with you in just a moment :)"
    end
    t.replyFilled = true
    if t.thanks == nil then t.thanks = "Thanks king and GL!" end
    -- Regulars.lua: the thank-you for returning customers (blank = normal one).
    if t.regThanks == nil and ns.RegularsDefaultThanks then t.regThanks = ns.RegularsDefaultThanks end
    if t.noTip == nil then t.noTip = "All good, broke days happen to the best of us. GL!" end
    -- TradeMats.lua: the Tip? button on the enchant popup (blank = no button).
    if t.tipAsk == nil then t.tipAsk = "No pressure, but tips are appreciated if you can spare a little :)" end
    if t.ask == nil then t.ask = "Hey! What enchant are you looking for?" end
    if t.price == nil then t.price = "Just your mats + a tip!" end
    if t.crusader == nil then
        t.crusader = "Crusader is just your mats + a tip! Customary is 3-5g, but I'll happily take whatever you feel like :)"
    end
    if t.partyReady == nil then
        t.partyReady = "Thanks for your patience, everyone! Get your mats out and be ready to trade, "
            .. "the enchant train is leaving the station :)"
    end
    -- Brb.lua: the BRB / Back messages (blank = don't post).
    if t.brbMsg == nil then t.brbMsg = "Quick bio break / snack run, back in a few minutes! Nobody touch my mats ;)" end
    if t.backMsg == nil then t.backMsg = "Back! Snack acquired, who's next? :)" end
    -- Whisper auto-replies ({time} = when you're back, server clock).
    if t.brbReply == nil then
        t.brbReply = "Quick bio break / snack run, back around {time} server time. Whisper away, I'll see it!"
    end
    if t.brbMinutes == nil then t.brbMinutes = 5 end
    if t.lunchReply == nil then
        t.lunchReply = "On lunch break from enchanting, back around {time} server time. Whisper anyway, I'll get to you!"
    end
    if t.lunchMinutes == nil then t.lunchMinutes = 30 end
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

-- Working but paused (the Lunch break button): auto-decline and auto-invite
-- stand down; everything else keeps going.
local function Paused()
    return ns.GphPaused and ns.GphPaused() or false
end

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

-- Whispers go through the Compat wrapper (newer engines moved the call into
-- C_ChatInfo). Returns true if it was sent, so callers only record a send
-- that actually happened.
local function Whisper(msg, name)
    local ok, err = pcall(ns.API.SendChat, msg, "WHISPER", nil, name)
    if not ok then ns.ReportError("whispering " .. tostring(name) .. ": " .. tostring(err)) end
    return ok
end

-- "Got you": sends your quick reply straight away. A second click on the
-- same person within a few seconds (a double-click) sends nothing more.
-- With no quick reply set it just opens a blank whisper.
local lastGotYou = {}
local function GotYou(name)
    local reply = strtrim(S().reply or "")
    if reply == "" then
        if not lastGotYou[0] then   -- once a session (names are strings, never 0)
            lastGotYou[0] = true
            ns.Print("no quick reply set (Trade > Setup), so Got you only opens a whisper.")
        end
        ns.API.OpenWhisper(name)
        return
    end
    local now = GetTime()
    if lastGotYou[name] and now - lastGotYou[name] < 3 then return end
    lastGotYou[name] = now
    Whisper(reply, name)
end

-- "Ask": sends your ask message straight away, with the same double-click
-- guard as Got you. With no ask message set it does nothing.
local lastAsk = {}
local function Ask(name)
    local ask = strtrim(S().ask or "")
    if ask == "" then return end
    local now = GetTime()
    if lastAsk[name] and now - lastAsk[name] < 3 then return end
    lastAsk[name] = now
    Whisper(ask, name)
end

-- "Cru": whispers your Crusader price message (Setup), with the same
-- double-click guard. Only ever called from a click or /poogey cru.
local lastCru = {}
local cruSent = {}   -- who has had it this session (hides their Cru)
local function SendCrusader(name)
    local msg = strtrim(S().crusader or "")
    if msg == "" or not name or name == "" then return false end
    local now = GetTime()
    if lastCru[name] and now - lastCru[name] < 3 then return false end
    lastCru[name] = now
    if not Whisper(msg, name) then return false end
    cruSent[name] = true
    return true
end

-- Shift-click on a row: whispers your saved Enchanting link (the one
-- people click to browse your recipes), with the same double-click guard.
-- The link is saved when you open your own Enchanting window.
local lastBook = {}
local function SendBook(name)
    local link = ns.EnchantLink and ns.EnchantLink()
    if not link then
        if not ns.API.CanLinkTradeSkill() or (ns.EnchantLinkMissing and ns.EnchantLinkMissing()) then
            ns.Print("this game client can't make profession links, so there's no Enchanting link to send.")
        else
            ns.Print("no Enchanting link saved yet: open your Enchanting window once on this character, "
                .. "then try again.")
        end
        return
    end
    local now = GetTime()
    if lastBook[name] and now - lastBook[name] < 3 then return end
    lastBook[name] = now
    Whisper(link, name)
end

-- Only ever called from a button or row click. Never stars you in the
-- same click: the invite uses up the click, so the game refuses a marker
-- straight after it. The invite hook below marks the star as wanted and
-- it goes on at your next click in the world.
local function Invite(name)
    local fn = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if fn then fn(name) end
end

-- Opens a trade with a buyer. Only ever called from a row or button click.
-- The game needs a unit, so they must be your target or in your group.
local function TradeWith(name)
    if TradeFrame and TradeFrame:IsShown() then
        ns.Print("you're already in a trade: finish or cancel it first.")
        return
    end
    local unit = ns.API.UnitForName(name)
    if not unit then
        ns.Print(name .. " isn't in your group or targeted: invite them (Ctrl-click the row) "
            .. "or target them, then try again.")
        return
    end
    if ns.API.InTradeRange(unit) == false then
        ns.Print(name .. " is too far away to trade: get closer, then try again.")
        return
    end
    if not ns.API.InitiateTrade(unit) then
        ns.Print("couldn't open a trade with " .. name .. " (right-click their portrait and pick Trade instead).")
    end
end

local function Expire()
    local cutoff = time() - (tonumber(S().expire) or 15) * 60
    for name, p in pairs(board) do
        -- Someone who joined your group stays while they're still in it.
        local staying = p.party and ns.API.InGroupWith(name)
        if p.time < cutoff and not staying then board[name] = nil; boardSeen[name] = nil end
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

-- "namerealm": letter case, spaces and hyphens don't matter.
local function Squash(name)
    return (name:gsub("[%s%-]", ""):lower())
end

-- Their request: the same name, ignoring letter case and how the realm
-- is spelled ("Zyn Shore" / "ZynShore").
local function FindRequest(name)
    local reqs = Requests()
    if reqs[name] then return reqs[name] end
    local want = Squash(name)
    for k, r in pairs(reqs) do
        if type(k) == "string" and type(r) == "table" and Squash(k) == want then return r end
    end
end

-- Asked-for enchants a request has already been given in this job
-- (req.gotten: { [recipe] = true }; reset when their tags start over).
local function Gotten(req)
    return type(req) == "table" and type(req.gotten) == "table" and req.gotten or nil
end

-- Their wants still to do: not given yet, and not for a slot that already
-- got one ("crusader or fiery" is one job, not two).
local function SlotOfRecipe(r)
    return type(r) == "string" and r:match("^Enchant (.-) %- ") or r
end
local function StillWanted(req)
    local wants, got = Wants(req), Gotten(req)
    if not wants then return {}, 0 end
    local doneSlots = {}
    for r in pairs(got or {}) do doneSlots[SlotOfRecipe(r)] = true end
    local left = {}
    for _, w in ipairs(wants) do
        if type(w) == "string" and not (got and got[w]) and not doneSlots[SlotOfRecipe(w)] then
            left[#left + 1] = w
        end
    end
    return left, #wants
end

-- The recipes a buyer asked for (their enchant tags): the ones still to do,
-- or all of them when none are left (a finished request). Party members
-- and names clicked in party chat use their request, if they have one.
local function RecipeWants(name, e, kind)
    local src = e
    if kind == "party" or type(src) ~= "table" then src = FindRequest(name) end
    if type(src) ~= "table" then return {} end
    local left = StillWanted(src)
    if #left == 0 then
        left = {}
        for _, w in ipairs(Wants(src) or {}) do
            if type(w) == "string" then left[#left + 1] = w end
        end
    end
    return left
end

local function RecipeLabels(names)
    local out = {}
    for _, r in ipairs(names) do out[#out + 1] = ns.EnchantLabel and ns.EnchantLabel(r) or r end
    return table.concat(out, ", ")
end

-- "Send recipes" in a row's menu (and the Recipe icon): ONE whisper with
-- the links of the recipes they asked for (clicking a link shows its
-- mats), saved when you open your Enchanting window. A recipe with no
-- saved link goes as its mats in plain text. With no enchant asked for,
-- or nothing saved yet, it sends your Enchanting link instead. Same
-- double-click guard as the others. Only ever called from a click.
local lastRecipes = {}
local function SendRecipes(name, e, kind)
    if type(name) ~= "string" or name == "" then return end
    local wants = RecipeWants(name, e, kind)
    if #wants == 0 then SendBook(name) return end
    local msg, _, left
    if ns.EnchantRecipeMessage then msg, _, left = ns.EnchantRecipeMessage(wants) end
    if not msg then
        ns.Print("no recipe links saved yet for " .. RecipeLabels(wants)
            .. ": open your Enchanting window once. Sending your Enchanting link instead.")
        SendBook(name)
        return
    end
    local now = GetTime()
    if lastRecipes[name] and now - lastRecipes[name] < 3 then return end
    lastRecipes[name] = now
    if Whisper(msg, name) and type(left) == "table" and #left > 0 then
        ns.Print("didn't send " .. RecipeLabels(left) .. " to " .. name
            .. " (too long for one whisper, or not saved yet): use Send recipes again, or link it by hand.")
    end
end

-- The Shift-click line for a row's tooltip: it whispers your Enchanting
-- link (SendBook), whatever they asked for.
local function ShiftClickLine()
    return "Shift-click to whisper them your Enchanting link right now (lets them browse all your recipes)."
end

-- { [recipe] = true } for every want that's done: given, or another
-- choice for a slot that already got one. nil when nothing given yet.
local function DoneWants(req)
    local got = Gotten(req)
    if not got then return nil end
    local doneSlots, out = {}, {}
    for r in pairs(got) do doneSlots[SlotOfRecipe(r)] = true; out[r] = true end
    for _, w in ipairs(Wants(req) or {}) do
        if type(w) == "string" and doneSlots[SlotOfRecipe(w)] then out[w] = true end
    end
    return out
end

-- For TradeMats.lua: { [recipe] = true } of what this player needs no more
-- in the current job (given, or another choice for that slot); nil if none.
function ns.TradeGotten(name)
    if type(name) ~= "string" or not ns.db then return nil end
    return DoneWants(FindRequest(name))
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
    AddAll(Wants(FindRequest(name)))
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

-- When you last whispered them (nil if never, or old data).
local function LastSaid(req)
    if type(req.msgs) ~= "table" then return nil end
    for i = #req.msgs, 1, -1 do
        local m = req.msgs[i]
        if type(m) == "table" and m[3] and type(m[1]) == "number" then return m[1] end
    end
end

-- Adds their Board post to the conversation, unless it's the same text as
-- the last thing they said (buyers repost the same line every minute).
local function AddPostLine(req, text)
    if type(text) ~= "string" or type(req.msgs) ~= "table" then return end
    for i = #req.msgs, 1, -1 do
        local m = req.msgs[i]
        if type(m) == "table" and not m[3] then
            if m[2] == text then return end
            break
        end
    end
    AddLine(req, text, false)
end

---------------------------------------------------------------------------
-- Auto-invite and auto-decline (while working and not paused; each has a
-- Setup switch)
---------------------------------------------------------------------------
-- You asked for these to happen without a click. Each is limited to once
-- per player per minute, and auto-invite stops for the session if the game
-- ever blocks it (the Invite button still works then).
local AUTO_GAP = 60
local INVITE_LINE = "|cffffff00(invited you to a group: declined)|r"
local autoInvitedAt = {}     -- name -> GetTime() of the last auto-invite try
local declinedAt = {}        -- name -> GetTime() of the last decline chat line
local joinAt = {}            -- name -> GetTime() a join request was last noted
local inviteBlocked          -- the game refused an auto-invite this session

-- A short whisper that asks for an invite: "inv", "inv pls", "invite me?".
local function AsksInvite(text)
    if type(text) ~= "string" then return false end
    local plain = strtrim(Plain(text))
    if plain == "" or #plain > 30 then return false end
    -- "no inv", "dont invite me" are not asks.
    if plain:find("%f[%w]no%f[%W]") or plain:find("%f[%w]don'?t%f[%W]") then return false end
    return plain:find("%f[%w]inv%f[%W]") or plain:find("%f[%w]invite%f[%W]")
        or plain:find("%f[%w]invy%f[%W]") or false
end

-- One of your own characters (this account or the linked one).
local function IsOwnChar(name)
    if type(ns.db.chars) ~= "table" then return false end
    for _, c in pairs(ns.db.chars) do
        if type(c) == "table" and c.name == name then return true end
    end
    return false
end

-- Someone reaching out with a group invite or a join request is a new
-- job, even if their last one was finished: reopen it as New so it's back
-- at the top of Requests (where you can invite them), with fresh enchant
-- tags. A past customer gets "Back!" on their row (Regulars.lua). The
-- one-thank-you-per-person guard (thanked) is kept.
local function ReopenForInvite(req)
    if req.status == "done" then
        if ns.RegularWelcome then ns.RegularWelcome(req.name) end
        req.wants, req.tagsRestarted, req.gotten, req.doneAt = nil, true, nil, nil
    end
    req.status = "new"
    req.fromTrade = nil   -- they're reaching out now (as a whisper does)
end

-- Called from the whisper event, never in a loop. `sender` is the full
-- name from the event (it can carry a realm); `name` is the request key.
local function AutoInvite(name, sender, req)
    if S().autoInvite == false or inviteBlocked or Paused() then return end
    if name == UnitName("player") or ns.API.InGroupWith(name)
        or ns.API.InGroupWith(sender) then return end
    local now = GetTime()
    if autoInvitedAt[name] and now - autoInvitedAt[name] < AUTO_GAP then return end
    autoInvitedAt[name] = now
    if not ns.API.CanInvite() then
        AddLine(req, "|cffffff00(asked for an invite: your group is full or you're not the leader)|r", false)
        return
    end
    if ns.API.Invite(sender) then
        AddLine(req, "|cff00ff00(auto-invited)|r", false)
    end
end

-- The game says it blocked one of our calls: if it was the invite, stop
-- auto-inviting for this session and say so once.
local function OnBlocked(_, addon, func)
    if addon ~= addonName or type(func) ~= "string" then return end
    if func:find("InviteUnit", 1, true) and not inviteBlocked then
        inviteBlocked = true
        ns.Print("the game blocked an automatic invite, so auto-invite is off until you /reload. "
            .. "Use the Invite buttons instead.")
    end
end
ns.On("ADDON_ACTION_FORBIDDEN", OnBlocked)
ns.On("ADDON_ACTION_BLOCKED", OnBlocked)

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

    -- You're talking to them (request open, and you whispered them within the
    -- Board's expiry time): their reposts stay on Requests, not the Board.
    -- Counted from your last whisper, so their own reposts can't extend it.
    local open = Requests()[name]
    local said = open and open.status ~= "done" and LastSaid(open)
    if said and time() - said < (tonumber(s.expire) or 15) * 60 then
        local wants = ns.EnchantsIn and ns.EnchantsIn(plain) or nil
        if ns.DemandNote then ns.DemandNote(name, "b", wants) end
        MergeWants(open, wants)
        AddPostLine(open, text)
        board[name], boardSeen[name] = nil, nil
        Changed()
        return
    end

    local isNew = board[name] == nil
    board[name] = {
        name = name, text = text, channel = label, time = time(), word = word,
        class = ClassFromGUID(guid) or (board[name] and board[name].class),
        wants = ns.EnchantsIn and ns.EnchantsIn(plain) or nil,
    }
    -- Weekly demand log (TradeDemand.lua): each buyer counts once per week.
    if ns.DemandNote then ns.DemandNote(name, "b", board[name].wants) end
    -- Already talking to them: their new post's enchants go on the request.
    -- (A finished request's old tags start over first, as with whispers.)
    local req = Requests()[name]
    if req then
        if req.status == "done" and not req.tagsRestarted then
            req.wants, req.tagsRestarted, req.gotten = nil, true, nil
        end
        MergeWants(req, board[name].wants)
    end
    if isNew then
        boardSeen[name] = nil
        Trim(board, MAX_BOARD)
        Alert()
        if ns.RegularWelcome then ns.RegularWelcome(name) end   -- a past customer: "Back!" on their row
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

-- Taking someone off Requests (Ty, Poor, Remove, Clear done) is
-- remembered for this session only (never saved): if they whisper back
-- just "ty"/"thanks"/"<3" within Closed.GAP seconds, they aren't put back
-- on. Anything else (a question, an enchant, an item link) still is.
-- One table, so Trade.lua's top-level local count barely moves.
local Closed = { GAP = 15 * 60, at = {} }
do
    -- Every word of the whisper must be one of these...
    local SOFT = {}
    for w in ([[ty tyvm tyty tysm thx thnx thnks thanks thank thanx tks tx
        cheers np yw appreciate appreciated appreciates gl glhf bye cya later
        laters o7 welcome you u ya yah ye so soo much very again it that this
        for the and a too also all lot lots man bro dude mate sir buddy fam
        friend homie love xd xo have fun good great nice awesome perfect
        sweet amazing lovely cool day night luck see enjoy wow lol haha
        enchant enchants ench chant chants help work job service tip m8
        ty4 danke merci gracias obrigado re d p]]):gmatch("%a+%d*") do
        SOFT[w] = true
    end
    -- ...and at least one of these (so "enchant?" alone still counts).
    local CORE = {}
    for w in ([[ty tyvm tyty tysm thx thnx thnks thanks thank thanx tks tx
        cheers np yw appreciate appreciated appreciates gl glhf bye cya later
        laters o7 welcome ty4 danke merci gracias obrigado]]):gmatch("%a+%d*") do
        CORE[w] = true
    end

    function Closed.Note(name)
        if type(name) == "string" then
            Closed.at[name] = GetTime()
            if ns.ChatsArchive then ns.ChatsArchive(name) end   -- kept under Conversations' Archive
        end
    end

    -- True if `text` from `name` is only a thank-you/goodbye and they were
    -- taken off Requests within GAP. Hearts and smileys alone count too.
    function Closed.JustThanks(name, text)
        local at = Closed.at[name]
        if not at or GetTime() - at > Closed.GAP or type(text) ~= "string" then return false end
        local plain = Plain(text)
        local heart = plain:find("<3", 1, true)
        plain = plain:gsub("<3+", " ")
        -- An item link, or letters outside a-z (another language): a real ask.
        if plain:find("[%[%]\128-\255]") then return false end
        local words, core, smiley = 0, false, plain:find("[%(%)]")
        for w in plain:gsub("[^%w]+", " "):gmatch("%S+") do
            -- "tyyy", "thanksss": drop a repeated last letter until it's known.
            while not SOFT[w] do
                local s = w:gsub("(%a)%1$", "%1")
                if s == w then break end
                w = s
            end
            if not SOFT[w] then return false end
            if w == "d" or w == "p" or w == "xd" then
                smiley = true   -- ":D", ":P", "xD"
            else
                words = words + 1
                if words > 12 then return false end
                if CORE[w] then core = true end
            end
        end
        -- "ty, u good?" is a question, not a thank-you.
        if words > 0 and plain:find("?", 1, true) then return false end
        -- No words at all: only a heart or a smiley counts ("?" doesn't).
        return core or (words == 0 and (heart or smiley) and true) or false
    end
end

ns.On("CHAT_MSG_WHISPER", function(_, text, sender, ...)
    if not Working() or AnySecret(text, sender, (select(10, ...))) then return end
    local name = ShortName(sender)
    if not name then return end
    -- Someone you whispered from the Group tab: their reply is about the
    -- group, not an enchant (Group.lua handles it, invite included).
    if ns.GroupContact and ns.GroupContact(sender) then return end
    local reqs = Requests()
    local req = reqs[name]
    -- You just took them off Requests and they only said thanks back.
    if not req and Closed.JustThanks(name, text) then return end
    -- A new conversation (no request, or the last one was finished): a past
    -- customer gets "Back!" on their row (Regulars.lua).
    if (not req or req.status == "done") and ns.RegularWelcome then ns.RegularWelcome(name) end
    if not req then
        req = { name = name, msgs = {}, status = "new", time = time() }
        reqs[name] = req
        Trim(reqs, MAX_REQUESTS, function(r) return r.status == "done" end)
    end
    req.class = ClassFromGUID(select(10, ...)) or req.class or (board[name] and board[name].class)
    req.fromTrade = nil   -- they're talking to you now
    -- Done stays done: the message is added to the conversation (hover to
    -- read it) but the request isn't reopened. Its old enchant tags were
    -- for the finished job, so the first whisper after Done starts them over.
    if req.status ~= "done" then
        req.status = "new"
    elseif not req.tagsRestarted then
        req.wants, req.tagsRestarted, req.gotten = nil, true, nil
    end
    -- Enchant tags: from their Board post, and from what they whisper you
    -- (never from your own whispers: your ad would tag everything).
    if board[name] then MergeWants(req, board[name].wants) end
    MergeWants(req, TagsIn(text))
    AddLine(req, text, false)
    if AsksInvite(text) then AutoInvite(name, sender, req) end
    Alert()
    Changed()
end)

-- Someone invites you while you're working: turn it down and put them on
-- Requests, so you can whisper or invite them yourself. Your own
-- characters (either account) are let through. While paused, invites get
-- the game's normal popup and aren't added to Requests.
ns.On("PARTY_INVITE_REQUEST", function(_, inviter)
    if not Working() or Paused() or S().autoDecline == false then return end
    if type(inviter) ~= "string" or AnySecret(inviter) then return end
    local name = ShortName(inviter)
    if not name or IsOwnChar(name) then return end
    -- A group you asked to join from the Group tab: let the invite through.
    if ns.GroupContact and ns.GroupContact(inviter) then return end
    ns.API.DeclineInvite()
    local reqs = Requests()
    local req = reqs[name]
    if not req then
        req = { name = name, msgs = {}, status = "new", time = time() }
        reqs[name] = req
        Trim(reqs, MAX_REQUESTS, function(r) return r.status == "done" end)
    end
    req.class = req.class or (board[name] and board[name].class)
    ReopenForInvite(req)
    req.invited = time()
    AddLine(req, INVITE_LINE, false)
    local now = GetTime()
    if not declinedAt[name] or now - declinedAt[name] >= AUTO_GAP then
        declinedAt[name] = now
        if ns.ChatsPing then ns.ChatsPing(name, req.class) end   -- top of Conversations, marked new (once a while)
        ns.Print("declined a group invite from " .. name .. " (you're working; they're on Requests).")
    end
    Alert()
    Changed()
end)

-- Someone asks to join your group (or a party member suggests them) while
-- you're working: put them on Requests. You still accept or decline in
-- the game's own popup. The event repeats as the list changes and only
-- the next pending one can be read, so each player is noted once a minute.
local JOIN_LINES = {
    [1] = "|cffffff00(asked to join your group)|r",
    [2] = "|cffffff00(a party member suggested them for your group)|r",
}
ns.On("GROUP_INVITE_CONFIRMATION", function()
    if not Working() then return end
    local kind, who, guid = ns.API.PendingJoinRequest()
    local line = kind and JOIN_LINES[kind]
    if not line then return end
    local name = ShortName(who)
    if not name or name == UnitName("player") or IsOwnChar(name) then return end
    local now = GetTime()
    if joinAt[name] and now - joinAt[name] < AUTO_GAP then return end
    joinAt[name] = now
    local reqs = Requests()
    local req = reqs[name]
    if not req then
        req = { name = name, msgs = {}, status = "new", time = time() }
        reqs[name] = req
        Trim(reqs, MAX_REQUESTS, function(r) return r.status == "done" end)
    end
    req.class = ClassFromGUID(guid) or req.class or (board[name] and board[name].class)
    ReopenForInvite(req)
    req.invited = time()   -- they reached out: the row offers Ask (AskAfterInvite)
    AddLine(req, line, false)
    if ns.ChatsPing then ns.ChatsPing(name, req.class) end
    Alert()
    Changed()
end)

-- Your own whispers: a reply moves a request on. Whispering someone who's
-- on the Board (any way: Ask, Got you, or a typed /w) takes their post off
-- the Board and moves them onto Requests, with their post as the first line.
-- (The server doesn't send this event when the player is offline, so a
-- failed whisper leaves the post alone.)
ns.On("CHAT_MSG_WHISPER_INFORM", function(_, text, target)
    if AnySecret(text, target) then return end
    local name = ShortName(target)
    if not name then return end
    -- You whispered them again after taking them off (not the Ty/Poor
    -- whisper itself, which arrives a moment after): their reply counts.
    local closedAt = Closed.at[name]
    if closedAt and GetTime() - closedAt > 10 then Closed.at[name] = nil end
    -- Your whisper from the Group tab isn't about enchanting.
    if ns.GroupContact and ns.GroupContact(target) then return end
    local post = board[name]
    if post then
        board[name], boardSeen[name] = nil, nil
        boardShiftAt = GetTime()
    end
    if not Working() then
        if post then Changed() end
        return
    end
    local reqs = Requests()
    local req = reqs[name]
    if not req then
        if not post then return end
        req = { name = name, msgs = {}, class = post.class, time = time() }
        reqs[name] = req
        Trim(reqs, MAX_REQUESTS, function(r) return r.status == "done" end)
    end
    if post then
        if not post.party then AddPostLine(req, post.text) end
        MergeWants(req, post.wants)
        -- A post made after you marked them done is a new job: reopen it.
        -- (An older post doesn't, so your Done thank-you can't undo Done.)
        if req.status ~= "done" or post.time > (tonumber(req.doneAt) or 0) then
            req.status = "replied"
        end
    elseif req.status ~= "done" then
        req.status = "replied"
    end
    AddLine(req, text, true)
    Changed()
end)

-- A completed trade marks them done and traded. Someone who isn't on
-- Requests yet (they traded you without whispering, or you weren't
-- working when they did) is added, so everyone you trade shows as traded.
-- Their name the way whispers name them: a player from another realm is
-- "Name-Realm" (UnitName gives the realm separately).
local function TradeName()
    if not UnitName then return nil end
    local n, realm = UnitName("NPC")
    if type(n) ~= "string" or n == "" or AnySecret(n, realm) then return nil end
    if type(realm) == "string" and realm ~= "" and not n:find("-", 1, true) then
        n = n .. "-" .. realm:gsub("[%s%-]", "")   -- chat drops spaces from realm names
    end
    return ShortName(n)
end
ns.TradePartnerName = TradeName
local tradeOpenWith          -- who the trade window is open with right now (In trade)
ns.On("TRADE_SHOW", function()
    tradeTarget = TradeName()
    tradeOpenWith = tradeTarget
    Changed()
end)
ns.On("TRADE_CLOSED", function()
    -- tradeTarget stays: "trade complete" can arrive after the close.
    if tradeOpenWith then
        tradeOpenWith = nil
        Changed()
    end
end)
-- The name isn't always known the moment the window opens.
for _, ev in ipairs({ "TRADE_UPDATE", "TRADE_ACCEPT_UPDATE", "TRADE_TARGET_ITEM_CHANGED" }) do
    ns.On(ev, function()
        tradeTarget = TradeName() or tradeTarget
        if TradeFrame and TradeFrame:IsShown() and tradeOpenWith ~= tradeTarget then
            tradeOpenWith = tradeTarget
            Changed()
        end
    end)
end
function ns.TradeOpenWith() return tradeOpenWith end

-- "Name" from "Name-Realm", lowercased.
local function BaseName(name)
    return (name:gsub("%-.*$", ""):lower())
end

-- Earlier builds added a second row ("Name", traded) for a player from
-- another realm already on Requests as "Name-Realm". Fold it into that row.
local function MergeTradeDupes()
    local reqs = Requests()
    for k, r in pairs(reqs) do
        -- Rows made by this build (realmChecked) are never folded.
        if type(k) == "string" and type(r) == "table" and r.fromTrade and not r.realmChecked
                and not k:find("-", 1, true) then
            local into, n = nil, 0
            for k2, r2 in pairs(reqs) do
                if k2 ~= k and type(k2) == "string" and type(r2) == "table" and BaseName(k2) == k:lower() then
                    into, n = r2, n + 1
                end
            end
            if n == 1 then
                into.tradedAt = math.max(tonumber(into.tradedAt) or 0, tonumber(r.tradedAt) or 0)
                if into.tradedAt == 0 then into.tradedAt = nil end
                into.trades = (tonumber(into.trades) or 0) + (tonumber(r.trades) or 0)
                if type(r.given) == "table" then
                    local list = type(into.given) == "table" and into.given or {}
                    into.given = list
                    for _, g in ipairs(r.given) do
                        if type(g) == "string" then list[#list + 1] = g end
                    end
                    while #list > MAX_GIVEN do table.remove(list, 1) end
                end
                local openSince = tonumber(into.time) or 0
                if type(r.msgs) == "table" and type(into.msgs) == "table" then
                    for _, m in ipairs(r.msgs) do
                        if type(m) == "table" and type(m[1]) == "number" and type(m[2]) == "string"
                                and m[2]:find("trade completed", 1, true) then
                            -- In time order, with its own time.
                            local at = #into.msgs + 1
                            for i, x in ipairs(into.msgs) do
                                if type(x) == "table" and type(x[1]) == "number" and x[1] > m[1] then at = i; break end
                            end
                            table.insert(into.msgs, at, { m[1], m[2] })
                        end
                    end
                    while #into.msgs > MAX_MSGS do table.remove(into.msgs, 1) end
                end
                -- Done only if that trade came after their latest message.
                if (tonumber(r.tradedAt) or 0) >= openSince and into.status ~= "done" then
                    into.status, into.tagsRestarted, into.doneAt = "done", nil, time()
                end
                reqs[k] = nil
                return MergeTradeDupes()   -- the table changed: start over
            end
        end
    end
end

ns.On("UI_INFO_MESSAGE", function(_, a, b)
    if AnySecret(a, b) then return end
    local msg = type(b) == "string" and b or a
    if msg ~= ERR_TRADE_COMPLETE then return end
    local name = tradeTarget or TradeName()
    tradeTarget = nil
    if not name or IsOwnChar(name) or IsOwnChar((name:gsub("%-.*$", ""))) then return end
    MergeTradeDupes()
    local req = FindRequest(name)
    local isNew = not req
    if not req then
        local reqs = Requests()
        local post = board[name]
        -- fromTrade: added by the trade, not by talking (TradeDemand.lua
        -- doesn't count them as a customer just for that).
        req = { name = name, msgs = {}, status = "done", time = time(), doneAt = time(),
            class = post and post.class or nil, fromTrade = true, realmChecked = true }
        -- Thanked (Thanks key mid-trade) just before it went through: no second thank-you.
        if Closed.at[name] and GetTime() - Closed.at[name] < Closed.GAP then req.thanked = true end
        if post then
            if not post.party then AddPostLine(req, post.text) end
            MergeWants(req, post.wants)
            board[name], boardSeen[name] = nil, nil
            boardShiftAt = GetTime()
        end
        -- Trimmed first, so the new row can't be the one dropped.
        Trim(reqs, MAX_REQUESTS - 1, function(r) return r.status == "done" end)
        reqs[name] = req
    end
    if type(req.msgs) ~= "table" then req.msgs = {} end
    -- Every completed trade counts, even with someone already done.
    local recipe, shown
    if ns.TradeGivenEnchant then recipe, shown = ns.TradeGivenEnchant() end
    local items, money = 0, nil
    if ns.TradeLastOffer then items, money = ns.TradeLastOffer() end
    items, money = tonumber(items) or 0, tonumber(money)
    req.tradedAt = time()
    req.trades = (tonumber(req.trades) or 0) + 1
    req.lastItems, req.lastMoney = items, money
    local partly = false
    if shown then
        -- An enchant went on their item.
        req.enchantedAt = time()
        local list = type(req.given) == "table" and req.given or {}
        req.given = list
        list[#list + 1] = recipe or shown
        while #list > MAX_GIVEN do table.remove(list, 1) end
        local wants = Wants(req)
        if recipe and wants then
            local asked = false
            for _, w in ipairs(wants) do if w == recipe then asked = true; break end end
            if asked then
                local got = Gotten(req) or {}
                local again = got[recipe]       -- a re-do: doesn't reopen a closed row
                req.gotten = got
                got[recipe] = true
                partly = #StillWanted(req) > 0 and not (again and req.status == "done")
            end
        end
        if partly then
            req.status = "replied"
        elseif req.status ~= "done" then
            req.status, req.tagsRestarted, req.doneAt = "done", nil, time()
        end
    elseif items > 0 then
        -- Mats in, no enchant yet: a job to do, so it's open ("Mats in"),
        -- even after an earlier one was finished (tips come as gold).
        if req.status == "done" then req.tagsRestarted = nil end
        req.status, req.matsAt = "replied", time()
    elseif not isNew and req.status ~= "done" and (money or 0) > 0 then
        req.status, req.goldAt = "replied", time()   -- paid before the enchant: still open
    elseif req.status ~= "done" then
        req.status, req.tagsRestarted, req.doneAt = "done", nil, time()
    end
    local bits = {}
    if shown then bits[#bits + 1] = "gave " .. shown end
    if items > 0 then bits[#bits + 1] = "got " .. items .. (items > 1 and " stacks" or " stack") end
    if (money or 0) > 0 and ns.FormatMoney then bits[#bits + 1] = "got " .. ns.FormatMoney(money) end
    if partly then bits[#bits + 1] = #StillWanted(req) .. " more to do" end
    local note = #bits > 0 and (": " .. table.concat(bits, ", ")) or ""
    AddLine(req, "|cff00ff00(trade completed" .. note .. ")|r", false)
    Changed()
end)

-- The star raid marker, so customers can find you at the AH.
-- The game doesn't let addon code set markers at all (not even from a
-- click), so the star is set by a hidden secure button that only the
-- game runs: press the key binding, or a macro with
-- /click PoogeyToolsStarButton. When a group forms while you're working,
-- or after you invite someone (button, Ctrl-click, /invite, right-click
-- menu), one chat line reminds you to press it (Setup switch, on by
-- default). Never a loop: once per group.
-- do ... end: keeps these out of the file's top level (Lua 5.1's 200-locals
-- limit, see the recipe picker below).
do
local STAR_BUTTON = "PoogeyToolsStarButton"
local wasInGroup
local settling       -- just logged in: group info may still be arriving
local invitedAt      -- GetTime() of your last invite
local INVITE_WAIT = 120   -- seconds an unanswered invite still counts
local starReminded   -- the reminder was shown for this group

-- Newer clients run buttons on key down when this setting is on
-- (ActionButtonUseKeyDown); the button listens for one or the other, never
-- both, or one key press would set the star twice (older clients toggle it).
local function KeyDown()
    if not GetCVarBool then return false end
    local ok, v = pcall(GetCVarBool, "ActionButtonUseKeyDown")
    return ok and v and true or false
end
-- The macro line that clicks the star button: /click sends a key-up
-- unless told otherwise.
local function StarMacro()
    return "/click " .. STAR_BUTTON .. (KeyDown() and " LeftButton 1" or "")
end
-- How to press the star button, for chat lines.
local function StarHow()
    local key = GetBindingKey and GetBindingKey("CLICK " .. STAR_BUTTON .. ":LeftButton")
    if key then
        return "press " .. (GetBindingText and GetBindingText(key) or key)
    end
    return "use a macro with " .. StarMacro()
        .. " (or set a key: Key Bindings > AddOns > Poogey Tools)"
end
local function RemindStar()
    if starReminded then return end
    starReminded = true
    ns.Print("group formed: " .. StarHow() .. " to put the star marker on yourself.")
end
local function CheckGroup()
    local inGroup = ns.API.InGroup()
    local formed = inGroup and wasInGroup == false and not settling
    wasInGroup = inGroup
    if not inGroup then starReminded = nil end
    if not formed or S().starSelf == false then return end
    local invited = invitedAt and GetTime() - invitedAt < INVITE_WAIT
    if not invited and not Working() then return end
    invitedAt = nil
    RemindStar()
end
local function OnInvite()
    if not ns.db or S().starSelf == false then return end
    if ns.API.InGroup() then RemindStar() else invitedAt = GetTime() end
end
-- Post-hooks: they run after the game's own invite and change nothing about it.
if hooksecurefunc then
    if InviteUnit then pcall(hooksecurefunc, "InviteUnit", ns.Safe(OnInvite)) end
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        pcall(hooksecurefunc, C_PartyInfo, "InviteUnit", ns.Safe(OnInvite))
    end
end

-- The hidden secure button. Parented to UIParent and never anchored to our
-- windows, so they don't become protected in combat. Attributes can't be
-- set in combat, so after a /reload mid-fight it's made when combat ends.
local function CreateStarButton()
    if _G[STAR_BUTTON] or ns.API.InCombat() then return end
    local b = CreateFrame("Button", STAR_BUTTON, UIParent, "SecureActionButtonTemplate")
    b:SetAttribute("type", "raidtarget")
    b:SetAttribute("unit", "player")
    b:SetAttribute("action", "set")      -- newer clients
    b:SetAttribute("marker", 1)
    b:SetAttribute("raidtarget", 1)      -- older clients
    b:RegisterForClicks(KeyDown() and "AnyDown" or "AnyUp")
    b:SetSize(1, 1)
    b:Hide()
end
CreateStarButton()
ns.On("PLAYER_REGEN_ENABLED", CreateStarButton)
_G["BINDING_NAME_CLICK " .. STAR_BUTTON .. ":LeftButton"] = "Put the star marker on yourself"

ns.AddCommand("star", "how to put the star raid marker on yourself", function()
    ns.Print("addons can't set markers themselves: " .. StarHow()
        .. ". You need to be in a group for it to work.")
end)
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
end -- do (star marker)

-- Rows say Trade instead of Invite for buyers in your group: redraw when
-- the group changes, at most once a second and only while it's on screen.
local rosterRedraw
local function RosterChanged()
    if rosterRedraw or not panel or not panel:IsVisible() then return end
    rosterRedraw = true
    C_Timer.After(1, ns.Safe(function()
        rosterRedraw = nil
        if panel and panel:IsVisible() and ns.RefreshTradePanel then ns.RefreshTradePanel() end
    end))
end
ns.On("GROUP_ROSTER_UPDATE", RosterChanged)
ns.On("PARTY_MEMBERS_CHANGED", RosterChanged)
ns.On("RAID_ROSTER_UPDATE", RosterChanged)
ns.On("UNIT_CONNECTION", RosterChanged)   -- Party panel: offline / back online

-- Party joiners on the Board: while you're clocked in, whoever joins your
-- group gets a Board row ("joined your group"), unless they're already on
-- the Board or Requests, blocked, or one of your own characters. The row
-- stays while they're in the group and goes when they leave (unless they
-- posted in chat meanwhile, which makes it a normal post). Never sends
-- anything. do ... end: keeps these off the file's top level.
do
local known = {}       -- ShortName -> true: who was in the group last time
local joinSettling     -- just logged in: the roster may still be arriving
local entered          -- the first loading screen (login or /reload) is past
local recheck          -- a second look is pending for a party that just formed
local PartyJoined
local function Seed()
    wipe(known)
    for _, m in ipairs(ns.API.GroupMembers()) do
        local n = ShortName(m.name)
        if n then known[n] = true end
    end
end
PartyJoined = function()
    if not ns.db then return end
    -- Only people joining a party you lead: joining someone else's group
    -- (or a raid) would otherwise list everyone already in it.
    local inRaid = IsInRaid and IsInRaid()
    local hosting = ns.API.IsGroupLeader() and not inRaid
    -- A party that just formed: the leader flag can arrive a moment after
    -- the first member, so look once more before counting them as seen.
    if not hosting and not inRaid and not next(known) and not recheck then
        recheck = true
        C_Timer.After(1, ns.Safe(PartyJoined))
        return
    end
    recheck = nil
    local here, added = {}, false
    for _, m in ipairs(ns.API.GroupMembers()) do
        local name = ShortName(m.name)
        if name then
            here[name] = true
            if not known[name] and hosting and not joinSettling and Working() and not board[name]
                and not (ns.GroupContact and ns.GroupContact(m.name))
                and not S().blocked[name] and not IsOwnChar(name) and not FindRequest(name) then
                board[name] = { name = name, text = "joined your group", channel = "Party",
                    time = time(), word = "joined", class = m.class, party = true }
                boardSeen[name] = nil
                added = true
            end
        end
    end
    -- Gone from the group: their join row goes too.
    for name in pairs(known) do
        if not here[name] and board[name] and board[name].party then
            board[name], boardSeen[name] = nil, nil
            added = true
        end
    end
    known = here
    if added then Changed() end
end
-- Only after login or /reload: later loading screens (instances, boats)
-- don't change who's in the group.
ns.On("PLAYER_ENTERING_WORLD", function()
    if entered then return end
    entered = true
    joinSettling = true
    Seed()
    C_Timer.After(5, ns.Safe(function()
        joinSettling = false
        Seed()
    end))
end)
ns.On("GROUP_ROSTER_UPDATE", PartyJoined)
ns.On("PARTY_MEMBERS_CHANGED", PartyJoined)
ns.On("RAID_ROSTER_UPDATE", PartyJoined)
end -- do (party joiners)

-- Party heads-up: once your group reaches READY_AT (you included), the
-- Party panel offers a Heads-up button that posts your message (Setup) to
-- party chat: thanks for waiting, get your mats ready. Only ever sent from
-- that click or /poogey ready. The button stays while the group is that
-- big, so you can send it again when it's busy; clicks within READY_GAP
-- seconds of the last send are ignored (no double posts). While working, a
-- chat line (only you see it) points it out once per fill-up.
local READY_AT = 4
local READY_GAP = 15
local readyAt = 0            -- GetTime() of the last send
local readyNudged = false

local function GroupSize()
    if not ns.API.InGroup() then return 1 end
    return #ns.API.GroupMembers() + 1
end

local function ReadyMessage() return strtrim(S().partyReady or "") end

local function ReadyOffered()
    return ReadyMessage() ~= "" and GroupSize() >= READY_AT
end

local function SendReady()
    local msg = ReadyMessage()
    if msg == "" then
        ns.Print("no party heads-up set: add one under Trade > Setup.")
        return false
    end
    if not ns.API.InGroup() then
        ns.Print("you're not in a group.")
        return false
    end
    if readyAt > 0 and GetTime() - readyAt < READY_GAP then   -- double-click
        ns.Print("heads-up already sent " .. math.floor(GetTime() - readyAt) .. "s ago.")
        return false
    end
    local inRaid = IsInRaid and IsInRaid()
    local ok, err = pcall(ns.API.SendChat, msg, inRaid and "RAID" or "PARTY")
    if not ok then
        ns.ReportError("party heads-up: " .. tostring(err))
        return false
    end
    readyAt = GetTime()
    return true
end

-- For Conversations' "Your group" box (Chats.lua): the heads-up button.
-- ns.TradeReady() -> shown, tooltip; ns.TradeSendReady() posts it (a click).
function ns.TradeReady()
    local last = ""
    if readyAt > 0 then
        local s = math.floor(GetTime() - readyAt)
        last = s < 60 and "\nSent just now." or ("\nLast sent " .. math.floor(s / 60) .. " min ago.")
    end
    return ReadyOffered(), "Post to party chat right now:\n\"" .. ReadyMessage() .. "\"" .. last .. "\n(Change it under Setup.)"
end
function ns.TradeSendReady()
    if SendReady() then Changed() end
end

local function ReadyRoster()
    if not ns.db then return end
    local n = GroupSize()
    if n < READY_AT then
        readyNudged = false
        return
    end
    if readyNudged or not Working() or ReadyMessage() == "" then return end
    readyNudged = true
    ns.Print("your group has " .. n .. " now: press |cff40ff40Heads-up|r in the Trade tab's Party panel "
        .. "(or /poogey ready) to tell them to get their mats ready.")
end
ns.On("GROUP_ROSTER_UPDATE", ReadyRoster)
ns.On("PARTY_MEMBERS_CHANGED", ReadyRoster)
ns.On("RAID_ROSTER_UPDATE", ReadyRoster)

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

-- Traded: a trade with them completed (req.tradedAt, saved). Done without
-- a trade (the Done or Poor button) stays a grey "done".
local TRADED_ICON = "|TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t"
-- Enchanted: an enchant went on their item in a completed trade. Saved
-- before enchantedAt existed: traded, with something in "Gave".
local function Traded(e)
    if type(e.enchantedAt) == "number" then return true end
    return type(e.tradedAt) == "number" and type(e.given) == "table" and #e.given > 0
end

-- Where each buyer is, worked out from what's saved (never saved itself).
-- Sorted by rank: what needs you first.
local STAGES = {
    intrade = { "In trade", 0.3, 0.8, 1, 1, "The trade window is open with them right now." },
    new = { "New", 0.25, 1, 0.25, 2, "They whispered and you haven't answered yet." },
    mats = { "Mats in", 1, 0.55, 0.1, 3, "They traded you mats, but their enchant isn't on yet. "
        .. "Trade again and put it on." },
    gold = { "Paid", 1, 0.82, 0, 4, "They sent gold, but no enchant has gone on yet." },
    partial = { "left", 1, 0.82, 0, 5, "You've done some of what they asked for. Trade again for the rest." },
    talking = { "Replied", 0.8, 0.8, 0.8, 6, "You've answered them; no trade yet." },
    done = { "Done", 0.5, 0.5, 0.5, 7, "Finished without an enchant (marked Done, or a trade with no enchant)." },
    enchanted = { "Enchanted", 0.25, 1, 0.25, 8, "Their enchant is done." },
}

local function Stage(e)
    local open = ns.TradeOpenWith and ns.TradeOpenWith()
    if open and type(e.name) == "string" and Squash(open) == Squash(e.name) then return "intrade" end
    local ench = Traded(e)
    if e.status == "done" then return ench and "enchanted" or "done" end
    if e.status == "new" then return "new" end
    local en, m, g = tonumber(e.enchantedAt) or 0, tonumber(e.matsAt) or 0, tonumber(e.goldAt) or 0
    if m > en then return "mats" end
    local toDo = StillWanted(e)
    if ench and Gotten(e) and #toDo > 0 then return "partial", #toDo end
    if g > en then return "gold" end
    return "talking"
end

local function StageLabel(key, n)
    local st = STAGES[key]
    if key == "partial" then return (n or 1) .. " left" end
    return st and st[1] or key
end

-- "Crusader, Boots Stam": what you gave them, newest last (req.given).
local function GivenText(e, max)
    if type(e.given) ~= "table" then return nil end
    local out, n = {}, #e.given
    for i = math.max(1, n - (max or n) + 1), n do
        local g = e.given[i]
        if type(g) == "string" then
            out[#out + 1] = g:find("^Enchant ") and ns.EnchantLabel and ns.EnchantLabel(g) or g
        end
    end
    if #out == 0 then return nil end
    local more = max and n > max and (" +" .. (n - max)) or ""
    return table.concat(out, ", ") .. more
end

---------------------------------------------------------------------------
-- Party chat: a copy of your party (and raid) chat in a strip under the
-- Board, so it isn't lost in the main chat window while you're busy.
-- Memory only: the last 50 lines, cleared by a /reload. Recorded whether
-- you're working or not. Nothing here ever sends a message by itself.
---------------------------------------------------------------------------
local PARTY_MAX = 50
local PARTY_LINE_H = 15    -- ChatFontNormal is about 14 px tall
local partyLog = {}          -- { time, name, class, text, raid, own, tag }
local partyNew = 0           -- lines from others not yet seen on the Board view
local lastPartySound = 0

local function PartyOn() return S().partyChat ~= false end

-- Party members as the Party panel last drew them: name -> { name, class,
-- level, online }. Right-click menu lookups use it (see Lookup).
local partyByName = {}

local function Hex(r, g, b)
    return string.format("%02x%02x%02x", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
end

-- "12:04 [R] [Name] (Mats in): text". The name is a player link (click to
-- whisper); your own lines say "You" and have no link.
local function PartyText(e)
    local who
    if e.own then
        who = "|cff888888You|r"
    else
        who = "|Hplayer:" .. e.name .. "|h[" .. ns.ClassColored(e.name, e.class) .. "]|h"
    end
    return "|cff888888" .. date("%H:%M", e.time) .. "|r "
        .. (e.raid and "|cffff7f00[R]|r " or "")
        .. who .. (e.tag or "") .. ": " .. e.text
end

local function PartyColour(e)
    local info = ChatTypeInfo and ChatTypeInfo[e.raid and "RAID" or "PARTY"]
    if type(info) == "table" and info.r then return info.r, info.g, info.b end
    if e.raid then return 1, 0.5, 0 end
    return 0.67, 0.67, 1
end

-- One panel refresh (header text, Board button count) for a burst of lines.
local partyRefreshPending = false
local function PartyRefreshSoon()
    if partyRefreshPending then return end
    partyRefreshPending = true
    C_Timer.After(0.3, ns.Safe(function()
        partyRefreshPending = false
        if ns.RefreshTradePanel then ns.RefreshTradePanel() end
    end))
end

local function PartyAdd(smf, e)
    smf:AddMessage(PartyText(e), PartyColour(e))
end

-- Is the strip on screen right now (so new lines count as seen)?
local function PartySeen()
    return panel and panel:IsVisible() and view == "board" and PartyOn()
end

local function OnPartyChat(event, text, sender, ...)
    local guid = select(10, ...)
    if AnySecret(text, sender, guid) then return end
    if type(text) ~= "string" or type(sender) ~= "string" or sender == "" or not ns.db then return end
    local name = ShortName(sender) or sender
    local me = UnitName and UnitName("player")
    local own = (type(guid) == "string" and UnitGUID and guid == UnitGUID("player"))
        or (me ~= nil and name == me)
    local e = {
        time = time(), name = name, text = text, own = own and true or nil,
        raid = (event == "CHAT_MSG_RAID" or event == "CHAT_MSG_RAID_LEADER"
            or event == "CHAT_MSG_RAID_WARNING") or nil,
        class = ClassFromGUID(guid),
    }
    -- Someone on Requests: their status as it is right now, in its colour.
    if not own then
        local req = FindRequest(name)
        if req then
            local key, n = Stage(req)
            local st = STAGES[key]
            if st then
                e.tag = " |cff" .. Hex(st[2], st[3], st[4]) .. "(" .. StageLabel(key, n) .. ")|r"
            end
        end
    end
    table.insert(partyLog, e)
    while #partyLog > PARTY_MAX do table.remove(partyLog, 1) end

    if panel and panel.party then PartyAdd(panel.party.smf, e) end
    if not PartyOn() then return end
    if not own then
        if not PartySeen() then partyNew = partyNew + 1 end
        local s = S()
        if Working() and s.partySound ~= false and GetTime() - lastPartySound >= SOUND_GAP then
            lastPartySound = GetTime()
            pcall(PlaySound, SOUNDKIT and SOUNDKIT.MAP_PING or 3175)
        end
    end
    PartyRefreshSoon()
end
for _, ev in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING" }) do
    ns.On(ev, OnPartyChat)
end

-- The strip itself: a header line and a scrolling chat box on a dark
-- backdrop. Built once with the panel; LayoutLists places it.
local function CreatePartyStrip(parent)
    local pc = {}
    pc.head = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pc.head:SetJustifyH("LEFT")
    if pc.head.SetWordWrap then pc.head:SetWordWrap(false) end
    -- An invisible frame over the header, for its tooltip.
    pc.headHit = CreateFrame("Frame", nil, parent)
    pc.headHit:SetAllPoints(pc.head)
    pc.headHit:EnableMouse(true)
    pc.headHit:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Party", 1, 0.82, 0)
        GameTooltip:AddLine("Who's in your group, with their class, and a Trade button each. "
            .. "Tinted by their Requests status. Everyone keeps their spot in the order they joined, "
            .. "so nobody moves when a trade ends. Right-click someone for more.", 1, 1, 1, true)
        GameTooltip:AddLine("Your party and raid chat is in the box at the bottom, newest last. Mouse wheel scrolls back. "
            .. "Click a name to open your conversation with them (Conversations window); Shift-click a name to whisper them your Enchanting link. "
            .. "Click this header or empty space in the chat box to type in /p. "
            .. "Not saved: a /reload clears it. Turn the chat box off under Setup.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    pc.headHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Clicking the Party header also opens /p (when you're in a group).
    pc.headHit:SetScript("OnMouseUp", ns.Safe(function(_, button)
        if button ~= "LeftButton" or not ns.API.InGroup() then return end
        ns.API.OpenChat((IsInRaid and IsInRaid()) and "/ra " or "/p ")
    end))

    -- Where the member chips go (placed by LayoutLists, filled by DrawParty).
    pc.area = CreateFrame("Frame", nil, parent)
    pc.area:SetHeight(1)
    pc.more = pc.area:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pc.moreHit = CreateFrame("Frame", nil, pc.area)
    pc.moreHit:SetAllPoints(pc.more)
    pc.moreHit:EnableMouse(true)
    pc.moreHit:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Also in your group", 1, 0.82, 0)
        GameTooltip:AddLine(pc.moreList or "", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    pc.moreHit:SetScript("OnLeave", function()
        GameTooltip:Hide()
        PartyRefreshSoon()   -- close any member gap held open while you aimed
    end)
    ns.Skin.Font(pc.more)

    pc.bg = parent:CreateTexture(nil, "BACKGROUND")
    pc.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    pc.bg:SetVertexColor(0.11, 0.11, 0.14, 0.95)   -- a shade lighter than the panel

    local smf = CreateFrame("ScrollingMessageFrame", nil, parent)
    pc.smf = smf
    smf:SetFontObject(ChatFontNormal)
    smf:SetJustifyH("LEFT")
    smf:SetFading(false)
    smf:SetMaxLines(PARTY_MAX)
    if smf.SetHyperlinksEnabled then smf:SetHyperlinksEnabled(true) end
    smf:EnableMouse(true)
    smf:EnableMouseWheel(true)
    smf:SetScript("OnMouseWheel", ns.Safe(function(self, delta)
        if delta > 0 then self:ScrollUp() else self:ScrollDown() end
        PartyRefreshSoon()   -- the header says when you're scrolled back
    end))
    -- A click on empty space in the chat box opens your chat box on /p
    -- (/ra in a raid), ready to type. A click on a name or link does what
    -- that link does instead (OnHyperlinkClick notes it, so this skips it).
    -- (Works whether the link click comes on the press or the release.)
    smf:SetScript("OnMouseDown", function(self) self.downAt = GetTime() end)
    smf:SetScript("OnMouseUp", ns.Safe(function(self, button)
        if button ~= "LeftButton" then return end
        local downAt = self.downAt or GetTime()
        C_Timer.After(0, ns.Safe(function()
            if self.linkClickAt and self.linkClickAt >= downAt - 0.05 then return end
            if not ns.API.InGroup() then return end
            ns.API.OpenChat((IsInRaid and IsInRaid()) and "/ra " or "/p ")
        end))
    end))
    smf:SetScript("OnHyperlinkClick", ns.Safe(function(self, link, text, button)
        self.linkClickAt = GetTime()
        local who = type(link) == "string" and link:match("^player:([^:]+)")
        if who then
            if IsShiftKeyDown and IsShiftKeyDown() then
                SendBook(who)
            else
                ns.TradeTalk(who)
            end
        elseif SetItemRef and (ns.API.ChatBoxSafe() or not (IsShiftKeyDown and IsShiftKeyDown())) then
            -- (Shift-click would paste the link into the chat box, which
            -- taints it on clients with secret values: see api.OpenWhisper.)
            -- Item, spell and other links: what the chat window does.
            pcall(SetItemRef, link, text, button, self)
        end
    end))
    smf:SetScript("OnHyperlinkEnter", ns.Safe(function(self, link)
        if type(link) ~= "string" then return end
        GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
        local who = link:match("^player:([^:]+)")
        if who then
            GameTooltip:AddLine(who, 1, 1, 1)
            local req = FindRequest(who)
            if req then
                local key, n = Stage(req)
                local st = STAGES[key]
                if st then GameTooltip:AddLine("On Requests: " .. StageLabel(key, n), st[2], st[3], st[4]) end
            end
            GameTooltip:AddLine("Click: open your conversation with " .. who .. " (type your reply at its bottom).", 0.8, 0.8, 0.8, true)
            GameTooltip:AddLine(ShiftClickLine(who, nil, "party"), 0.8, 0.8, 0.8, true)
        elseif not pcall(GameTooltip.SetHyperlink, GameTooltip, link) then
            GameTooltip:Hide()
            return
        end
        GameTooltip:Show()
    end))
    smf:SetScript("OnHyperlinkLeave", function() GameTooltip:Hide() end)
    ns.Skin.Font(pc.head)

    -- Lines that came in before the panel was built.
    for _, e in ipairs(partyLog) do PartyAdd(smf, e) end
    return pc
end

local function HidePartyStrip(pc)
    if not pc then return end
    pc.head:Hide(); pc.headHit:Hide(); pc.bg:Hide(); pc.smf:Hide(); pc.area:Hide()
    if pc.leave then pc.leave:Hide() end
    if pc.ready then pc.ready:Hide() end
    if pc.book then pc.book:Hide() end
end

-- A labelled row button with its own tooltip. `tip` is a string, or a
-- function(button) returning one (for labels that depend on the row).
local function SmallButton(parent, text, width, onClick, tip)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    -- White, normal-size text. Set on the button (not its font string), so
    -- the template can't switch it back on hover or press.
    if b.SetNormalFontObject then
        b:SetNormalFontObject("GameFontHighlight")
        if b.SetHighlightFontObject then b:SetHighlightFontObject("GameFontHighlight") end
    end
    b:SetText(text)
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

-- `got` (optional): { [recipe] = true } already given; shown ticked, grey.
local function TagText(wants, max, got)
    if not wants or not ns.EnchantLabel then return nil end
    local parts, n = {}, 0
    for _, name in ipairs(wants) do
        if type(name) == "string" then
            n = n + 1
            if not max or n <= max then
                if got and got[name] then
                    parts[#parts + 1] = TRADED_ICON .. "|cff888888" .. ns.EnchantLabel(name) .. "|r"
                else
                    parts[#parts + 1] = TagColour(name) .. ns.EnchantLabel(name) .. "|r"
                end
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
    local regular = ns.RegularLine and ns.RegularLine(e.name)
    if regular then GameTooltip:AddLine(regular, 1, 0.82, 0, true) end
    if row.kind == "requests" then
        local stage, n = Stage(e)
        local st = STAGES[stage]
        if st then
            GameTooltip:AddLine(StageLabel(stage, n) .. ": " .. st[6], st[2], st[3], st[4], true)
        end
        if type(e.tradedAt) == "number" then
            local bits = {}
            local items, money = tonumber(e.lastItems) or 0, tonumber(e.lastMoney) or 0
            if items > 0 then bits[#bits + 1] = items .. (items > 1 and " stacks of items" or " stack of items") end
            if money > 0 and ns.FormatMoney then bits[#bits + 1] = ns.FormatMoney(money) end
            GameTooltip:AddLine("Last trade " .. Age(e.tradedAt) .. " ago"
                .. (#bits > 0 and (": they gave " .. table.concat(bits, ", ")) or "") .. ".", 0.8, 0.8, 0.8, true)
        end
        if type(e.tradedAt) == "number" then
            local times = tonumber(e.trades) or 1
            if times > 1 then GameTooltip:AddLine(times .. " trades with you in all.", 0.8, 0.8, 0.8) end
            local gave = GivenText(e)
            if gave then GameTooltip:AddLine("Gave: " .. gave, 0.25, 1, 0.25, true) end
            local toDo = StillWanted(e)
            if Gotten(e) and #toDo > 0 and e.status ~= "done" then
                local names = {}
                for _, r in ipairs(toDo) do names[#names + 1] = ns.EnchantLabel and ns.EnchantLabel(r) or r end
                GameTooltip:AddLine("Still to do: " .. table.concat(names, ", ")
                    .. " (one enchant per trade, so trade them again).", 1, 0.82, 0, true)
            end
        else
            GameTooltip:AddLine("No trade with them yet.", 1, 0.82, 0)
        end
    end
    TagTooltip(Wants(e))
    if row.kind == "board" and e.party then
        GameTooltip:AddLine("Joined your group " .. Age(e.time) .. (Age(e.time) == "now" and "" or " ago")
            .. " (not from chat).", 0.7, 0.7, 0.7, true)
    elseif row.kind == "board" then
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
    GameTooltip:AddLine("Click to open your conversation with " .. e.name .. ", Ctrl-click to invite.", 0.5, 0.8, 1)
    GameTooltip:AddLine(ShiftClickLine(e.name, e, row.kind), 0.5, 0.8, 1, true)
    GameTooltip:AddLine("Alt-click to remove them from the list (same as the X).", 0.5, 0.8, 1)
    GameTooltip:AddLine("Right-click for everything else: Trade, Got you, Done, Poor, Block...",
        0.5, 0.8, 1, true)
    GameTooltip:Show()
end

-- The thank-you Done and Ty send to `name`: your regular thank-you on a
-- returning customer's 2nd visit or later (Regulars.lua), else the normal one.
local function Thanks(name)
    local thanks = strtrim(S().thanks or "")
    -- A blank thank-you means "send nothing", for regulars too.
    if thanks ~= "" and ns.RegularThanks then thanks = strtrim(ns.RegularThanks(name, thanks) or "") end
    return thanks
end

local ROW_W = 586

-- An open request offers Ask until you whisper them, and again after
-- they reach out (invite you, or ask to join your group) if you haven't
-- whispered them since. req.invited holds when they last reached out.
-- Requests declined before the invited time was saved are found by
-- their "(invited you...)" line instead.
local function InvitedAt(e)
    local at = tonumber(e.invited)
    if at or type(e.msgs) ~= "table" then return at end
    for i = #e.msgs, 1, -1 do
        local m = e.msgs[i]
        if type(m) == "table" and m[2] == INVITE_LINE and type(m[1]) == "number" then return m[1] end
    end
end

local function AskAfterInvite(e)
    -- Not working: your whispers aren't recorded, so Ask couldn't hide.
    if e.status == "done" or not Working() then return false end
    local said = LastSaid(e)
    if not said then return true end
    local at = InvitedAt(e)
    return at ~= nil and at > said
end

-- Cru shows on rows asking for Crusader (an enchant tag from their post or
-- whispers), until you've sent them your Crusader message.
local function WantsCrusader(e)
    local found = false
    for _, w in ipairs(Wants(e) or {}) do
        if type(w) == "string" and w:find("Crusader", 1, true) then found = true; break end
    end
    if not found then return false end
    local msg = strtrim(S().crusader or "")
    if msg == "" or cruSent[e.name] then return false end
    if type(e.msgs) == "table" then
        for _, m in ipairs(e.msgs) do
            if type(m) == "table" and m[3] and m[2] == msg then return false end
        end
    end
    return true
end

-- Row actions. Each one works on a request or Board post (not a row,
-- since rows are reused and re-sorted every second): `ok` says whether it
-- applies right now, `run` does it, `tip` says exactly what it does. The
-- main button, the right-click menu and the Alt-click shortcut all go
-- through these, so they behave the same everywhere.
local function RemoveEntry(e, kind)
    if kind == "board" then board[e.name] = nil else Requests()[e.name] = nil; Closed.Note(e.name) end
end

local function MarkDone(e)
    e.status, e.tagsRestarted, e.doneAt = "done", nil, time()
end

-- The Recipe sender (RecipeBasket.lua): pick every recipe a buyer asked
-- for, then send them all with one click. Opened from the Recipes toolbar button,
-- its right-click menu ("Pick recipes to send..."), the Recipe icon's
-- right-click and /poogey recipe. It sits under the window you opened it
-- from, so it never covers your Enchanting book.
local menu     -- the row right-click menu (built further down)
local OpenRecipePicker
do
local function TopWindow(frame)
    local f = frame
    while f and f.GetParent and f:GetParent() and f:GetParent() ~= UIParent do f = f:GetParent() end
    return f
end

-- What the basket needs about a buyer: the recipes already tagged (still
-- to do first) and what they wrote, oldest first: their Board post and the
-- whispers on their request (yours left out), at most 6.
function ns.TradeBuyer(name)
    if type(name) ~= "string" or not ns.db then return {}, {} end
    local said = {}
    local post = board[name]
    if type(post) == "table" and type(post.text) == "string" and not post.party then
        said[#said + 1] = { t = tonumber(post.time) or 0, text = post.text }
    end
    local req = FindRequest(name)
    if type(req) == "table" and type(req.msgs) == "table" then
        for _, m in ipairs(req.msgs) do
            -- Not the addon's own notes ("(trade completed: ...)", "(auto-invited)").
            if type(m) == "table" and not m[3] and type(m[2]) == "string" and not m[2]:find("^|cff%x%x%x%x%x%x%(") then
                local dup = false
                for _, s in ipairs(said) do if s.text == m[2] then dup = true; break end end
                if not dup then said[#said + 1] = { t = tonumber(m[1]) or 0, text = m[2] } end
            end
        end
    end
    table.sort(said, function(a, b) return a.t < b.t end)
    local lines = {}
    for i = math.max(1, #said - 5), #said do lines[#lines + 1] = said[i].text end
    local wants = RecipeWants(name, nil, "party")
    for _, w in ipairs(Wants(board[name]) or {}) do
        local have = false
        for _, x in ipairs(wants) do if x == w then have = true; break end end
        if not have and type(w) == "string" then wants[#wants + 1] = w end
    end
    return wants, lines
end

-- For the recipe sender's "To:" list: everyone on your lists, as
-- { name =, where = "Requests"|"Board"|"Party", wants = {recipes} }:
-- open requests, then Board posts, newest first, then party members not
-- already listed.
function ns.TradePeople()
    local out, seen = {}, {}
    if not ns.db then return out end
    local function Take(list, where)
        table.sort(list, function(a, b) return (tonumber(a.time) or 0) > (tonumber(b.time) or 0) end)
        for _, e in ipairs(list) do
            if not seen[e.name] then
                seen[e.name] = true
                out[#out + 1] = { name = e.name, where = where, wants = (ns.TradeBuyer(e.name)) }
            end
        end
    end
    local reqs, posts, members = {}, {}, {}
    for k, r in pairs(Requests()) do
        if type(k) == "string" and type(r) == "table" and r.status ~= "done" then
            reqs[#reqs + 1] = { name = k, time = r.time }
        end
    end
    for k, p in pairs(board) do
        if type(k) == "string" and type(p) == "table" then posts[#posts + 1] = { name = k, time = p.time } end
    end
    for k in pairs(partyByName) do
        if type(k) == "string" then members[#members + 1] = { name = k, time = 0 } end
    end
    Take(reqs, "Requests")
    Take(posts, "Board")
    Take(members, "Party")
    return out
end

-- For the basket: send one whisper (true if sent) and refresh the lists.
function ns.TradeWhisper(msg, name)
    local ok = Whisper(msg, name)
    if ok then Changed() end
    return ok
end
ns.TradePlain = Plain

-- Opens the basket for `name`, under the window `from` belongs to.
function OpenRecipePicker(name, from)
    if type(name) ~= "string" or name == "" or ns.API.IsSecret(name) then return end
    if ns.OpenRecipeBasket then
        GameTooltip:Hide()
        ns.OpenRecipeBasket(name, panel or (from and TopWindow(from)))
    end
end
end -- do (Recipe sender hooks)

local ACTIONS = {
    -- Invite, or Trade once they're in your group. Decided again at click
    -- time, so a label that hasn't caught up can't do the wrong thing.
    inv = {
        label = function(e) return ns.API.InGroupWith(e.name) and "|cff4dccffTrade|r" or "Invite" end,
        ok = function(e, kind) return kind ~= "party" or e.online end,
        run = function(e)
            if ns.API.InGroupWith(e.name) then TradeWith(e.name) else Invite(e.name) end
        end,
        tip = function(e)
            if ns.API.InGroupWith(e.name) then
                return "Open a trade with " .. e.name .. " (they must be close by)."
            end
            return "Invite " .. e.name .. " to your group. (Ctrl-click the row does the same.)"
        end,
    },
    -- Ask: your ask message, for vague posts like "LF enchanter" (sending
    -- it moves a Board post onto Requests) and open requests.
    ask = {
        label = function() return "Ask" end,
        ok = function(e, kind)
            return kind ~= "party" and strtrim(S().ask or "") ~= "" and (kind == "board" or e.status ~= "done")
        end,
        run = function(e) Ask(e.name) end,
        tip = function(e) return "Whisper " .. e.name .. " right now:\n\"" .. strtrim(S().ask or "") .. "\"" end,
    },
    -- Mats + tip: your price message (Setup), for anyone asking what an enchant costs.
    price = {
        label = function() return "|cffffd100Mats + tip|r" end,
        ok = function(e, kind)
            if strtrim(S().price or "") == "" then return false end
            if kind == "party" then return e.online end
            return kind == "board" or e.status ~= "done"
        end,
        run = function(e)
            local msg = strtrim(S().price or "")
            local now = GetTime()
            if msg == "" or (lastAsk["price:" .. e.name] and now - lastAsk["price:" .. e.name] < 3) then return end
            lastAsk["price:" .. e.name] = now
            Whisper(msg, e.name)
        end,
        tip = function(e)
            return "Whisper " .. e.name .. " your price right now:\n\"" .. strtrim(S().price or "") .. "\"\n(Change it under Setup.)"
        end,
    },
    -- Cru: your Crusader price message, for people asking for Crusader.
    cru = {
        label = function() return "|cffffd100Cru|r" end,   -- gold
        ok = function(e, kind)
            return (kind == "board" or (kind == "requests" and e.status ~= "done")) and WantsCrusader(e)
        end,
        run = function(e) SendCrusader(e.name) end,
        tip = function(e)
            return "Whisper " .. e.name .. " your Crusader price right now:\n\""
                .. strtrim(S().crusader or "") .. "\"\n(Change it under Setup.)"
        end,
    },
    gotyou = {
        label = function() return "Got you" end,
        ok = function(e, kind)
            if kind == "party" then return e.online end
            return kind == "board" or e.status ~= "done"
        end,
        run = function(e) GotYou(e.name) end,
        tip = function(e)
            local reply = strtrim(S().reply or "")
            if reply == "" then
                return "No quick reply set (Setup), so this just starts a whisper to " .. e.name .. " (their name shows in chat to click)."
            end
            return "Whisper " .. e.name .. " right now:\n\"" .. reply .. "\""
        end,
    },
    link = {
        label = function() return "Enchanting link" end,
        ok = function(e, kind) return kind ~= "party" or e.online end,
        run = function(e) SendBook(e.name) end,
        tip = function(e)
            return "Whisper " .. e.name .. " your Enchanting link right now (lets them browse all your recipes)."
        end,
    },
    -- Send recipes: one whisper with the recipe links for what they asked
    -- for (see SendRecipes). The Recipe icon click does the same.
    recipes = {
        label = function(e, kind)
            local wants = RecipeWants(e.name, e, kind)
            if #wants == 1 then return "Recipe: " .. RecipeLabels(wants) end
            return "Send recipes (" .. #wants .. ")"
        end,
        ok = function(e, kind)
            if kind == "party" and not e.online then return false end
            return #RecipeWants(e.name, e, kind) > 0
        end,
        run = function(e, kind) SendRecipes(e.name, e, kind) end,
        tip = function(e, kind, noShiftHint)
            local wants = RecipeWants(e.name, e, kind)
            local msg, _, left
            if ns.EnchantRecipeMessage then msg, _, left = ns.EnchantRecipeMessage(wants) end
            if not msg then
                return "No recipe links saved yet for " .. RecipeLabels(wants)
                    .. ": open your Enchanting window once. Until then this whispers your Enchanting link."
            end
            local tip = "Whisper " .. e.name .. " the recipe links for what they asked for, right now: "
                .. RecipeLabels(wants) .. ". Clicking a link shows its mats."
            if type(left) == "table" and #left > 0 then
                tip = tip .. "\nWon't fit or not saved: " .. RecipeLabels(left) .. "."
            end
            if noShiftHint then return tip end
            return tip .. "\n(To check them or add more first: Pick recipes to send...)"
        end,
    },
    -- The Recipe sender (RecipeBasket.lua) for this player.
    findRecipe = {
        label = function() return "Pick recipes to send..." end,
        ok = function(e, kind) return kind ~= "party" or e.online end,
        run = function(e) OpenRecipePicker(e.name, menu and menu.row) end,
        tip = function(e)
            return "Open the Recipe sender for " .. e.name .. ": what they wrote, the recipes spotted in it, and a "
                .. "search (names or numbers) to add more. Sends nothing until you press Send there."
        end,
    },
    -- Done marks a request finished and sends your thank-you (Setup; blank
    -- sends nothing), once per person however often it's reopened.
    -- Reopen undoes it silently.
    done = {
        label = function(e) return e.status == "done" and "Reopen" or "|cff40ff40Done|r" end,
        ok = function(_, kind) return kind == "requests" end,
        run = function(e)
            if e.status == "done" then
                e.status = "replied"
                return
            end
            MarkDone(e)
            local thanks = Thanks(e.name)
            if thanks ~= "" and not e.thanked then
                if Whisper(thanks, e.name) then e.thanked = true end
            end
        end,
        tip = function(e)
            if e.status == "done" then return "Move back to the open list (sends nothing)." end
            local thanks = Thanks(e.name)
            if thanks == "" then return "Mark as done." end
            if e.thanked then return "Mark as done (already messaged, so nothing is sent)." end
            return "Mark as done and whisper " .. e.name .. ":\n\"" .. thanks .. "\""
        end,
    },
    -- Ty: the thank-you on a finished row (a finished trade marks them done
    -- on its own), then off Requests. One closing whisper per person.
    ty = {
        label = function() return "|cff40ff40Ty|r" end,   -- green
        ok = function(e, kind)
            return kind == "requests" and e.status == "done" and not e.thanked and Thanks(e.name) ~= ""
        end,
        run = function(e)
            if Whisper(Thanks(e.name), e.name) then
                e.thanked = true
                Requests()[e.name] = nil
                Closed.Note(e.name)
            end
        end,
        tip = function(e)
            return "Whisper " .. e.name .. " your thank-you right now, then take them off Requests:\n\""
                .. Thanks(e.name) .. "\""
        end,
    },
    -- Poor: your no-tip message instead of the thank-you, then off
    -- Requests. Same one-closing-whisper rule.
    poor = {
        label = function() return "|cffff5050Poor|r" end,   -- red
        ok = function(e, kind)
            return kind == "requests" and e.status ~= "new" and not e.thanked
                and strtrim(S().noTip or "") ~= ""
        end,
        run = function(e)
            if e.status ~= "done" then MarkDone(e) end
            if Whisper(strtrim(S().noTip or ""), e.name) then
                e.thanked = true
                Requests()[e.name] = nil
                Closed.Note(e.name)
                if ns.SalesNotePoor then ns.SalesNotePoor(e.name) end   -- counted on the Sales tab
                if ns.RegularsNotePoor then ns.RegularsNotePoor(e.name) end   -- "no tip" on their row
            end
        end,
        tip = function(e)
            local done = e.status == "done" and "" or " and mark as done"
            return "Whisper " .. e.name .. " right now" .. done
                .. ", then take them off Requests (instead of the thank-you):\n\""
                .. strtrim(S().noTip or "") .. "\"\n(Counted as a Poor on the Sales tab.)"
        end,
    },
    block = {
        label = function() return "Block" end,
        ok = function(_, kind) return kind == "board" end,
        run = function(e) Block(e.name) end,
        tip = function(e)
            return "Never show " .. e.name .. "'s posts on the Board again. Undo under Setup."
        end,
    },
    remove = {
        label = function() return "Remove" end,
        ok = function(_, kind) return kind == "board" or kind == "requests" end,
        run = RemoveEntry,
        tip = function(e, kind)
            if kind == "board" then
                return "Take this post off the Board (they come back if they post again). Alt-click the row does the same."
            end
            return "Take " .. e.name .. " off the Requests list. (Alt-clicking the row does the same.)"
        end,
    },
}
-- Party panel: remove someone from your group (you lead it). Asks first,
-- in the game's own Yes/No box; the kick happens on your Yes click.
if StaticPopupDialogs then
    StaticPopupDialogs.POOGEYTOOLS_KICK = {
        text = "Remove %s from your group?",
        button1 = "Remove", button2 = "Cancel",
        OnAccept = function(_, data)
            if type(data) ~= "string" then return end
            if ns.API.InCombat() then ns.Print("can't remove anyone from the group in combat.") return end
            ns.API.Uninvite(data)
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopupDialogs.POOGEYTOOLS_LEAVE = {
        text = "Leave your group?",
        button1 = "Leave", button2 = "Cancel",
        OnAccept = function()
            if ns.API.InCombat() then ns.Print("can't leave the group in combat.") return end
            ns.API.LeaveGroup()
        end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
end
ACTIONS.kick = {
    label = function() return "|cffff5050Remove from group|r" end,
    ok = function(_, kind)
        return kind == "party" and StaticPopup_Show ~= nil and ns.API.IsGroupLeader() and not ns.API.InCombat()
    end,
    run = function(e) StaticPopup_Show("POOGEYTOOLS_KICK", e.name, nil, e.name) end,
    tip = function(e) return "Kick " .. e.name .. " out of your group (asks you to confirm first)." end,
}

-- "Crusader price" in the right-click menu: the Cru whisper for anyone,
-- whenever the gold Cru button isn't showing (their post didn't name
-- Crusader, they already had it, a finished request, a party member).
ACTIONS.cruAny = {
    label = function() return "|cffffd100Crusader price|r" end,   -- gold, like Cru
    ok = function(e, kind)
        if strtrim(S().crusader or "") == "" then return false end
        if kind == "party" and not e.online then return false end
        return not ACTIONS.cru.ok(e, kind)
    end,
    run = function(e) SendCrusader(e.name) end,
    tip = ACTIONS.cru.tip,
}

-- "Tip": a friendly tip reminder (the enchant popup's Tip? message), for
-- mid-trade. Any time, with a short double-click guard.
ACTIONS.tip = {
    label = function() return "|cff40c0ffTip|r" end,
    ok = function(e, kind)
        if strtrim(S().tipAsk or "") == "" then return false end
        if kind == "party" then return e.online end
        return kind ~= "board"   -- not to strangers who only posted in chat
    end,
    run = function(e)
        local msg = strtrim(S().tipAsk or "")
        local now = GetTime()
        if msg == "" or (lastAsk["tip:" .. e.name] and now - lastAsk["tip:" .. e.name] < 3) then return end
        lastAsk["tip:" .. e.name] = now
        Whisper(msg, e.name)
    end,
    tip = function(e)
        return "Whisper " .. e.name .. " a tip reminder right now:\n\"" .. strtrim(S().tipAsk or "") .. "\"\n(Change it under Setup.)"
    end,
}
-- Thanks: the whole finish in one click (or the Thanks key): your
-- thank-you (once per person), marked done, off Requests and into the
-- Archive in Conversations. Poor does the same with your no-tip message.
ACTIONS.thanks = {
    label = function() return "|cff40ff40Thanks|r" end,   -- green
    ok = function(_, kind) return kind == "requests" end,
    run = function(e)
        local thanks = Thanks(e.name)
        if thanks ~= "" and not e.thanked then
            if not Whisper(thanks, e.name) then return end
            e.thanked = true
        end
        MarkDone(e)
        Requests()[e.name] = nil
        Closed.Note(e.name)
    end,
    tip = function(e)
        local thanks = Thanks(e.name)
        local what = (thanks ~= "" and not e.thanked) and ("Whisper " .. e.name .. " your thank-you right now:\n\""
            .. thanks .. "\"\nthen mark") or "Mark"
        return what .. " them done and move them to the Archive in Conversations (chat and trades kept). "
            .. "Your Thanks key binding does the same for whoever is picked."
    end,
}
-- Thank-you lines the Archive shouldn't wake up for (Chats.lua).
function ns.TradeJustThanks(name, text) return Closed.JustThanks(name, text) end
-- Taken off Requests in the last 15 minutes (Ledger.lua: a trade that lands
-- right after Thanks keeps them in the Archive).
function ns.TradeClosedRecently(name)
    local at = type(name) == "string" and Closed.at[name]
    return at and GetTime() - at < Closed.GAP or false
end
-- Tidy up: someone who's done and already thanked (Done's whisper, a
-- thank-you you typed) and quiet for 10 minutes goes to the Archive by
-- itself. Sends nothing. A new whisper from them brings them back.
do
    local QUIET = 10 * 60
    local function Tidy()
        if not ns.db then return end
        local reqs, now, any = Requests(), time(), false
        for name, e in pairs(reqs) do
            if type(e) == "table" and e.status == "done" and e.thanked then
                local last = type(e.msgs) == "table" and e.msgs[#e.msgs]
                local t = math.max(tonumber(e.doneAt) or 0, type(last) == "table" and tonumber(last[1]) or 0)
                if not tonumber(e.doneAt) then e.doneAt = now; t = now end   -- older rows: start their quiet clock now
                if now - t > QUIET then
                    reqs[name] = nil
                    Closed.Note(name)
                    any = true
                end
            end
        end
        if any then Changed() end
    end
    C_Timer.NewTicker(60, ns.Safe(Tidy))
end

-- Right-click menu order.
local MENU_ORDER = { "inv", "ask", "price", "cru", "cruAny", "gotyou", "recipes", "findRecipe", "link", "thanks", "done", "ty", "poor", "tip", "block", "remove", "kick" }

-- Finds the entry again by name: by the time a click lands, the row may
-- show someone else, or they may be gone.
local function Lookup(name, kind)
    if type(name) ~= "string" then return nil end
    if kind == "loose" then return { name = name } end   -- someone on neither list (Chats.lua)
    if kind == "board" then return board[name] end
    if kind == "party" then return ns.API.InGroupWith(name) and partyByName[name] or nil end
    return Requests()[name] or FindRequest(name)
end

-- Runs one action on `name`, if it still applies. Every action ends the
-- same way: rows re-sort or relabel under the mouse, so a double-click's
-- second click is ignored (Settled) and can't fire a different whisper.
local function RunAction(key, name, kind)
    local a = ACTIONS[key]
    if not a or not Settled() then return end
    local e = Lookup(name, kind)
    if not e or not a.ok(e, kind) then return end
    a.run(e, kind)
    boardShiftAt = GetTime()
    GameTooltip:Hide()
    Changed()
end

-- The one main button a row shows: what fits the moment. Board: Cru, Ask,
-- else Invite. Open requests: Cru, Ask (until you've whispered them, or
-- again after they reached out), Done once they're enchanted, else Invite
-- / Trade. Finished requests: Ty until they've been thanked, else none.
local function PrimaryFor(e, kind)
    local function Can(key) return ACTIONS[key].ok(e, kind) end
    if kind == "board" then
        if Can("cru") then return "cru" end
        if Can("ask") then return "ask" end
        return "inv"
    end
    if e.status == "done" then return Can("ty") and "ty" or nil end
    if Can("cru") then return "cru" end
    if AskAfterInvite(e) and Can("ask") then return "ask" end
    if Traded(e) and Stage(e) ~= "partial" then return "done" end
    return "inv"
end

-- For the Conversations window (Chats.lua). Only ns.* functions here and
-- locals inside the do block: Trade.lua is close to Lua's 200 top-level
-- locals. Chats keeps its own longer log; req.msgs (12 lines) stays the
-- source for the row tooltips and the Recipe sender, untouched by Chats.
do
    -- Actions that need nothing but a name (for someone on neither list).
    local LOOSE = { inv = true, gotyou = true, ask = true, price = true, tip = true, cru = true, cruAny = true, link = true }

    -- What an action works on for `name`: their request, else their Board
    -- post, else a stand-in that only the LOOSE actions accept.
    local function Target(name)
        local req = FindRequest(name)
        if req then return req, "requests" end
        if type(board[name]) == "table" then return board[name], "board" end
        return { name = name }, "loose"
    end

    -- ok, label, tip for action `key` on `name` right now.
    function ns.TradeAction(key, name)
        local a = ACTIONS[key]
        if not a or type(name) ~= "string" or name == "" or not ns.db then return false end
        local e, kind = Target(name)
        if kind == "loose" and not LOOSE[key] then return false end
        local k = kind == "loose" and "board" or kind
        if not a.ok(e, k) then return false end
        return true, a.label(e, k), a.tip(e, k, true)
    end

    -- Runs it (from a click in Chats only). Chats has its own double-click
    -- guard, so the Board's re-sort pause (Settled) doesn't eat its clicks.
    function ns.TradeRun(key, name)
        if not ns.TradeAction(key, name) then return false end
        local e, kind = Target(name)
        ACTIONS[key].run(e, kind == "loose" and "board" or kind)
        GameTooltip:Hide()
        Changed()
        return true
    end

    -- Their status: key, label, r, g, b, tip; nil if on neither list.
    function ns.TradeStageOf(name)
        if type(name) ~= "string" or not ns.db then return nil end
        local req = FindRequest(name)
        if req then
            local key, n = Stage(req)
            local st = STAGES[key]
            if st then return key, StageLabel(key, n), st[2], st[3], st[4], st[6] end
        end
        if type(board[name]) == "table" then
            return "board", "On Board", 0.8, 0.8, 0.8, "Their post is on the Board; you haven't whispered them yet."
        end
    end

    -- The request's own saved lines ({ time, text, outgoing }), or nil.
    function ns.TradeRequestLines(name)
        local req = type(name) == "string" and ns.db and FindRequest(name)
        return req and type(req.msgs) == "table" and req.msgs or nil
    end

    -- Their Board post: text, channel, time (nil if none).
    function ns.TradeBoardPost(name)
        local p = type(name) == "string" and board[name]
        if type(p) ~= "table" or p.party or type(p.text) ~= "string" then return nil end
        return p.text, p.channel, p.time
    end

    -- Open requests: { name, time, class }.
    function ns.TradeOpenRequests()
        local out = {}
        if not ns.db then return out end
        for k, r in pairs(Requests()) do
            if type(k) == "string" and type(r) == "table" and r.status ~= "done" then
                out[#out + 1] = { name = k, time = tonumber(r.time) or 0, class = r.class }
            end
        end
        return out
    end

    function ns.TradeIsDone(name)
        local req = type(name) == "string" and ns.db and FindRequest(name)
        return req and req.status == "done" or false
    end

    -- Party and raid chat lines (memory only, see the party chat strip).
    function ns.TradePartyLog() return partyLog end

    -- The Board's posts for Conversations' Board filter: { name, time,
    -- text, channel, class, party, unseen }, newest first. Old ones expire
    -- first, as on the Board view.
    function ns.TradeBoardList()
        local out = {}
        if not ns.db then return out end
        Expire()
        for name, p in pairs(board) do
            if type(name) == "string" and type(p) == "table" then
                out[#out + 1] = { name = name, time = tonumber(p.time) or 0, text = p.text, channel = p.channel,
                    class = p.class, party = p.party, unseen = not boardSeen[name] }
            end
        end
        table.sort(out, function(a, b)
            if a.time ~= b.time then return a.time > b.time end
            return a.name < b.name
        end)
        return out
    end

    -- Conversations' Board filter is on screen: every post counts as seen.
    function ns.TradeBoardMarkSeen(names)
        if type(names) == "table" then   -- just these (the ones on screen)
            for _, name in ipairs(names) do
                if type(name) == "string" and board[name] then boardSeen[name] = true end
            end
            return
        end
        for name in pairs(board) do boardSeen[name] = true end
    end

    -- Alt-click on a Board post in Conversations: the post only, never
    -- their request.
    function ns.TradeBoardRemove(name)
        if type(name) == "string" and board[name] then
            board[name], boardSeen[name] = nil, nil
            Changed()
        end
    end

    -- The Clock in / Clock out button (Conversations' toolbar). Unlike the
    -- Trade board's, it doesn't pop the Trade window out.
    function ns.TradeToggleWork()
        if ns.GphToggle then ns.GphToggle() end
        Changed()
    end
end

-- Board/Requests row and party clicks open Conversations on that person
-- (Chats.lua), or the quick chat bar when that's switched off there.
function ns.TradeTalk(name)
    if ns.OpenConversation and ns.OpenConversation(name, true, true) then return end
    ns.API.OpenWhisper(name)
end

-- The right-click menu: built once, filled per click with the actions that
-- apply. Closes on a pick, a click anywhere else, Escape, or when the
-- Trade panel hides. Not a Blizzard dropdown (those differ between
-- clients and can taint).
local MENU_W, MENU_ITEM_H = 170, 20
local function HideMenu() if menu then menu:Hide() end end

local function BuildMenu()
    menu = CreateFrame("Frame", nil, UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(20)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:Hide()
    local edge = menu:CreateTexture(nil, "BACKGROUND", nil, -1)
    edge:SetTexture("Interface\\Buttons\\WHITE8x8")
    edge:SetVertexColor(0.35, 0.35, 0.45, 1)
    edge:SetAllPoints()
    local bg = menu:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    bg:SetVertexColor(0.07, 0.07, 0.09, 0.98)
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)

    menu.title = menu:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    menu.title:SetPoint("TOPLEFT", 8, -6)
    menu.title:SetPoint("TOPRIGHT", -8, -6)
    menu.title:SetJustifyH("LEFT")
    if menu.title.SetWordWrap then menu.title:SetWordWrap(false) end

    -- A click anywhere outside the menu closes it.
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:SetFrameLevel(19)
    catcher:EnableMouse(true)
    if catcher.RegisterForClicks then catcher:RegisterForClicks("AnyUp") end
    catcher:SetScript("OnClick", HideMenu)
    catcher:Hide()
    menu.catcher = catcher

    menu.items = {}
    for i = 1, #MENU_ORDER do
        local b = CreateFrame("Button", nil, menu)
        b:SetHeight(MENU_ITEM_H)
        b:SetPoint("TOPLEFT", 4, -24 - (i - 1) * MENU_ITEM_H)
        b:SetPoint("TOPRIGHT", -4, -24 - (i - 1) * MENU_ITEM_H)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        b.text:SetPoint("LEFT", 6, 0)
        b.text:SetPoint("RIGHT", -6, 0)
        b.text:SetJustifyH("LEFT")
        b:SetScript("OnClick", ns.Safe(function(self)
            local key, name, kind = self.key, menu.name, menu.kind
            HideMenu()
            RunAction(key, name, kind)
        end))
        b:SetScript("OnEnter", function(self)
            local e = Lookup(menu.name, menu.kind)
            if not e then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(ACTIONS[self.key].tip(e, menu.kind), 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        ns.Skin.Font(b.text)
        menu.items[i] = b
    end
    ns.Skin.Font(menu.title)

    -- Escape closes it, and only it: other keys still reach the game. Only
    -- where the client lets a frame pass keys on, and never in combat.
    menu:SetScript("OnKeyDown", function(self, key)
        -- Combat started while it was open: close it rather than touch
        -- keyboard settings in combat.
        if InCombatLockdown and InCombatLockdown() then
            self:Hide()
            return
        end
        if key == "ESCAPE" then self:Hide() end
        pcall(self.SetPropagateKeyboardInput, self, key ~= "ESCAPE")
    end)
    menu:SetScript("OnHide", function(self)
        self.catcher:Hide()
        if self.kind == "party" then PartyRefreshSoon() end   -- close any member gap held open
        if self.EnableKeyboard then self:EnableKeyboard(false) end
    end)
end

local function OpenMenu(row)
    local e = row.entry
    if not e then return end
    if not menu then BuildMenu() end
    menu.name, menu.kind, menu.row = e.name, row.kind, row
    menu.title:SetText(ns.ClassColored(e.name, e.class))
    local n = 0
    for _, key in ipairs(MENU_ORDER) do
        if ACTIONS[key].ok(e, row.kind) then
            n = n + 1
            local b = menu.items[n]
            b.key = key
            b.text:SetText(ACTIONS[key].label(e, row.kind))
            b:Show()
        end
    end
    for i = n + 1, #menu.items do menu.items[i]:Hide() end
    menu:SetSize(MENU_W, 30 + n * MENU_ITEM_H)
    local scale = UIParent:GetEffectiveScale()
    local x, y = GetCursorPosition()
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale - 4, y / scale + 4)
    GameTooltip:Hide()
    menu.catcher:Show()
    menu:Show()
    local canKeys = menu.SetPropagateKeyboardInput and menu.EnableKeyboard
        and not (InCombatLockdown and InCombatLockdown())
    if canKeys and pcall(menu.SetPropagateKeyboardInput, menu, true) then
        menu:EnableKeyboard(true)
    end
end

-- The same right-click menu for a name anywhere else (Chats.lua): on their
-- request, else their Board post, else just the name (only the actions
-- that need nothing more are listed then).
function ns.TradeMenu(name)
    if type(name) ~= "string" or name == "" or ns.API.IsSecret(name) or not ns.db then return end
    local e, kind = FindRequest(name), "requests"
    if not e then e, kind = board[name], "board" end
    if type(e) ~= "table" then e, kind = { name = name }, "loose" end
    OpenMenu({ entry = e, kind = kind })
end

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
    row.name = FS(34, 110)
    -- The status pill (Requests) or channel (Board).
    row.pill = row:CreateTexture(nil, "ARTWORK")
    row.pill:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.pill:SetPoint("LEFT", 148, 0)
    row.pill:SetSize(92, ROW_H - 8)
    row.pill:Hide()
    row.info = FS(148, 92, "CENTER")

    -- Remove: a small red X at the right end. Its own click handler (the
    -- template's would hide the row itself).
    row.x = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    row.x:SetSize(24, 24)
    row.x:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.x:SetScript("OnClick", ns.Safe(function()
        if row.entry then RunAction("remove", row.entry.name, row.kind) end
    end))
    row.x:SetScript("OnEnter", function(self)
        if not row.entry then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(ACTIONS.remove.tip(row.entry, row.kind), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.x:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Close(row.x)

    -- Recipe: a small scroll icon in a fixed spot left of the X, on every
    -- row (so it never moves). Click whispers the recipes they asked for
    -- (instantly); with nothing specific asked for it opens the recipe
    -- basket instead. Right-click always opens the basket (RecipeBasket.lua).
    row.recipe = CreateFrame("Button", nil, row)
    row.recipe:SetSize(20, 20)
    -- Buttons sit in fixed slots on the left, right after the status pill
    -- (Got you, main, recipe), so the mouse barely moves from the names and
    -- a button never shifts. A hidden one just leaves its slot empty.
    row.recipe:SetPoint("LEFT", row, "LEFT", 382, 0)
    row.recipe:SetNormalTexture("Interface\\Icons\\INV_Scroll_03")
    row.recipe:SetPushedTexture("Interface\\Icons\\INV_Scroll_03")
    for _, t in ipairs({ row.recipe:GetNormalTexture(), row.recipe:GetPushedTexture() }) do
        t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    row.recipe:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    if row.recipe.RegisterForClicks then row.recipe:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    row.recipe:SetScript("OnClick", ns.Safe(function(_, button)
        local e = row.entry
        if not e or not Settled() then return end
        local wants = RecipeWants(e.name, e, row.kind)
        if button == "RightButton" or #wants == 0 then
            GameTooltip:Hide()
            OpenRecipePicker(e.name, row)
        else
            RunAction("recipes", e.name, row.kind)
        end
    end))
    row.recipe:SetScript("OnEnter", function(self)
        local e = row.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Recipe", 1, 0.82, 0)
        if #RecipeWants(e.name, e, row.kind) > 0 then
            GameTooltip:AddLine("Click: " .. ACTIONS.recipes.tip(e, row.kind, true), 1, 1, 1, true)
        else
            GameTooltip:AddLine("Click: open the Recipe sender to pick recipes for " .. e.name
                .. " (they didn't name an enchant).", 1, 1, 1, true)
        end
        GameTooltip:AddLine("Right-click: open the Recipe sender (check, add more, then Send).", 0.5, 0.8, 1, true)
        GameTooltip:Show()
    end)
    row.recipe:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- The main button: one action that fits the moment (PrimaryFor), chosen
    -- when the row is drawn. A click does exactly what the label says, and
    -- only if it still applies. The Recipe icon sits just right of it.
    row.main = SmallButton(row, "", 64, ns.Safe(function()
        if row.entry and row.primary then RunAction(row.primary, row.entry.name, row.kind) end
    end), function()
        local a = row.primary and ACTIONS[row.primary]
        if not a or not row.entry then return nil end
        return a.tip(row.entry, row.kind) .. "\n|cff80ccffRight-click the row for more.|r"
    end)
    row.main:SetPoint("LEFT", row, "LEFT", 315, 0)

    -- Got you stays a button of its own (used a lot): first slot, left of
    -- the main button, on Board rows and open requests.
    row.gotyou = SmallButton(row, "Got you", 66, ns.Safe(function()
        if row.entry then RunAction("gotyou", row.entry.name, row.kind) end
    end), function()
        if not row.entry then return nil end
        return ACTIONS.gotyou.tip(row.entry, row.kind)
    end)
    row.gotyou:SetPoint("LEFT", row, "LEFT", 246, 0)
    row.gotyou:Hide()

    -- Message text fills the room between the buttons and the X.
    row.text = FS(408)
    row.text:SetPoint("RIGHT", row.x, "LEFT", -6, 0)

    -- Clicking the row (not its buttons) opens a blank whisper to them;
    -- nothing is sent until you type and press Enter. Ctrl-click invites;
    -- Shift-click whispers your Enchanting link (SendBook). Alt-click
    -- removes
    -- them, like the X. Right-click opens the menu of everything else.
    -- (Middle click stays free.)
    if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    row:SetScript("OnClick", ns.Safe(function(_, button)
        local e = row.entry
        if not e then return end
        if button == "RightButton" then
            OpenMenu(row)
            return
        end
        if not Settled() then return end
        if IsAltKeyDown and IsAltKeyDown() then
            RunAction("remove", e.name, row.kind)
        elseif IsControlKeyDown and IsControlKeyDown() then
            Invite(e.name)
        elseif IsShiftKeyDown and IsShiftKeyDown() then
            SendBook(e.name)
        else
            ns.TradeTalk(e.name)
        end
    end))
    row:SetScript("OnEnter", RowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Row(row)
    ns.Skin.Fonts(row, 0)
    return row
end

-- Party panel members: one "chip" per player in your group, with their
-- class icon and colour, a tint for their Requests status, and a Trade
-- button. Built once into a pool and re-filled on each refresh.
-- CHIP_W is the narrowest a chip gets: DrawParty stretches the chips to
-- fill their row, so they're as big (and easy to click) as the room allows.
local CHIP_W, CHIP_H = 150, 30
local CHIP_MAX = 16          -- more than this (raids) shows as "+N more"
local CLASS_ICONS = "Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes"

local function ChipTooltip(chip)
    local m = chip.entry
    if not m then return end
    GameTooltip:SetOwner(chip, "ANCHOR_TOP")
    GameTooltip:AddLine(ns.ClassColored(m.name, m.class))
    local cls = m.class and ((LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[m.class]) or m.class)
    local bits = {}
    if m.level then bits[#bits + 1] = "Level " .. m.level end
    if cls then bits[#bits + 1] = cls:sub(1, 1) .. cls:sub(2):lower() end
    if #bits > 0 then GameTooltip:AddLine(table.concat(bits, " "), 0.8, 0.8, 0.8) end
    if not m.online then GameTooltip:AddLine("Offline", 0.6, 0.6, 0.6) end
    local req = FindRequest(m.name)
    if req then
        local key, n = Stage(req)
        local st = STAGES[key]
        if st then GameTooltip:AddLine("On Requests: " .. StageLabel(key, n), st[2], st[3], st[4]) end
    end
    local regular = ns.RegularLine and ns.RegularLine(m.name)
    if regular then GameTooltip:AddLine(regular, 1, 0.82, 0, true) end
    GameTooltip:AddLine("Click to open your conversation with them. " .. ShiftClickLine(m.name, m, "party"), 0.5, 0.8, 1, true)
    GameTooltip:AddLine("Right-click for more (Trade, Got you"
        .. (ns.API.IsGroupLeader() and ", Remove from group" or "") .. ").", 0.5, 0.8, 1, true)
    GameTooltip:Show()
end

local function CreateChip(parent)
    local chip = CreateFrame("Button", nil, parent)
    chip:SetSize(CHIP_W, CHIP_H)
    chip.kind = "party"
    chip.bg = chip:CreateTexture(nil, "BACKGROUND")
    chip.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    chip.bg:SetAllPoints()
    chip:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    chip.icon = chip:CreateTexture(nil, "ARTWORK")
    chip.icon:SetSize(22, 22)
    chip.icon:SetPoint("LEFT", 4, 0)
    chip.trade = SmallButton(chip, "|cff4dccffTrade|r", 52, ns.Safe(function()
        if chip.entry and Settled() then TradeWith(chip.entry.name) end
    end), function()
        if not chip.entry then return nil end
        return "Open a trade with " .. chip.entry.name .. " (they must be close by)."
    end)
    chip.trade:SetHeight(24)
    chip.trade:SetPoint("RIGHT", -3, 0)
    chip.name = chip:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    chip.name:SetPoint("LEFT", chip.icon, "RIGHT", 4, 0)
    chip.name:SetPoint("RIGHT", chip.trade, "LEFT", -4, 0)
    chip.name:SetJustifyH("LEFT")
    if chip.name.SetWordWrap then chip.name:SetWordWrap(false) end
    if chip.RegisterForClicks then chip:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    chip:SetScript("OnClick", ns.Safe(function(self, button)
        local m = self.entry
        if not m then return end
        if button == "RightButton" then
            OpenMenu(self)
        elseif IsShiftKeyDown and IsShiftKeyDown() then
            if Settled() and m.online then SendBook(m.name) end
        else
            ns.TradeTalk(m.name)
        end
    end))
    chip:SetScript("OnEnter", ChipTooltip)
    chip:SetScript("OnLeave", function()
        GameTooltip:Hide()
        PartyRefreshSoon()   -- close any gap once you're done aiming
    end)
    ns.Skin.Font(chip.name)
    return chip
end

-- Party members keep a fixed spot so they don't move under your mouse:
-- name -> chip position (1 = first), in the order they joined. A status
-- change (a trade, an enchant, going offline) only changes the chip's tint
-- and label, never its spot. Someone joining goes after everyone else.
-- Someone leaving leaves a gap, closed only when the mouse isn't over the
-- members (or their right-click menu), so nothing slides while you aim.
local partySlot = {}

-- True while the mouse is over the member chips or a member's menu is open.
local function PartyHeld()
    if ns.chatsGroupHeld then return true end   -- aiming at Conversations' group box
    if menu and menu:IsShown() and menu.kind == "party" then return true end
    local a = panel and panel.party and panel.party.area
    if not a or not a:IsVisible() or not a.IsMouseOver then return false end
    local ok, over = pcall(a.IsMouseOver, a)
    return ok and over and true or false
end

-- Who's in your group, in their fixed spots (each entry gets .slot).
local function SortedParty()
    local list = ns.API.GroupMembers()
    wipe(partyByName)
    local here = {}
    for _, m in ipairs(list) do
        partyByName[m.name] = m
        m.req = FindRequest(m.name)
        here[m.name] = true
    end
    -- Forget whoever left (everyone, once you're out of the group).
    for name in pairs(partySlot) do
        if not here[name] then partySlot[name] = nil end
    end
    -- Close the gaps they left, unless you're aiming at someone.
    if not PartyHeld() then
        local order = {}
        for name, s in pairs(partySlot) do order[#order + 1] = { name = name, slot = s } end
        table.sort(order, function(a, b) return a.slot < b.slot end)
        for i, o in ipairs(order) do partySlot[o.name] = i end
    end
    -- Newcomers go after everyone (alphabetical if several joined at once).
    local maxSlot = 0
    for _, s in pairs(partySlot) do if s > maxSlot then maxSlot = s end end
    local new = {}
    for _, m in ipairs(list) do
        if not partySlot[m.name] then new[#new + 1] = m.name end
    end
    table.sort(new)
    for _, name in ipairs(new) do
        maxSlot = maxSlot + 1
        partySlot[name] = maxSlot
    end
    for _, m in ipairs(list) do m.slot = partySlot[m.name] end
    table.sort(list, function(a, b) return a.slot < b.slot end)
    return list
end

-- Conversations' group box: the same members in the same fixed spots, and
-- its Trade button (a click only).
function ns.TradeGroupList() return SortedParty() end
function ns.TradeWithPlayer(name)
    if type(name) == "string" and name ~= "" then TradeWith(name) end
end

-- Conversations: the Board's Ctrl- and Shift-click shortcuts, for a click
-- on a name there (Alt-click is handled by Conversations itself). True if
-- a modifier was held and it did something.
function ns.TradeModClick(name)
    if type(name) ~= "string" or name == "" or ns.API.IsSecret(name) then return false end
    if IsControlKeyDown and IsControlKeyDown() then
        Invite(name)
        return true
    elseif IsShiftKeyDown and IsShiftKeyDown() then
        SendBook(name)
        return true
    end
    return false
end

local function ChipsPerRow(width)
    return math.max(1, math.floor(((width or 0) - 12) / (CHIP_W + 4)))
end

-- Fills the chips from `list` (SortedParty), each at its fixed spot, in
-- at most `rows` rows. The area frame is placed by LayoutLists. Chips are
-- pooled by spot; spots nobody holds (someone just left) stay empty.
local function DrawParty(pc, list, rows)
    pc.chips = pc.chips or {}
    local w = pc.area:GetWidth()
    if not w or w < 10 then w = (panel:GetWidth() or 0) - 16 end
    local perRow = ChipsPerRow(w)
    -- Stretch the chips across the row (no wider than 260 each).
    local chipW = math.min(260, math.max(CHIP_W, math.floor((w - 12) / perRow) - 4))
    local room = math.min(perRow * rows, CHIP_MAX)
    local last = 0
    for _, m in ipairs(list) do if m.slot > last then last = m.slot end end
    if last > room and room > 0 then room = room - 1 end   -- room for "+N more"
    local shown, names = {}, {}
    for _, m in ipairs(list) do
        local i = m.slot
        if i <= room then
            shown[i] = true
            local chip = pc.chips[i]
            if not chip then
                chip = CreateChip(pc.area)
                pc.chips[i] = chip
            end
            chip.entry = m
            local col, r = (i - 1) % perRow, math.floor((i - 1) / perRow)
            chip:ClearAllPoints()
            chip:SetWidth(chipW)
            chip:SetPoint("TOPLEFT", pc.area, "TOPLEFT", col * (chipW + 4), -r * (CHIP_H + 2))
            local coords = m.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[m.class]
            if coords then
                chip.icon:SetTexture(CLASS_ICONS)
                chip.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
                chip.icon:Show()
            else
                chip.icon:Hide()
            end
            local label = m.online and ns.ClassColored(m.name, m.class) or ("|cff777777" .. m.name .. "|r")
            if m.level then label = label .. " |cff888888" .. m.level .. "|r" end
            local badge = ns.RegularBadge and ns.RegularBadge(m.name)
            chip.name:SetText((badge or "") .. label)
            -- Tinted with their Requests status colour, else plain.
            local st = m.req and STAGES[(Stage(m.req))]
            if st then
                chip.bg:SetVertexColor(st[2], st[3], st[4], 0.22)
            else
                chip.bg:SetVertexColor(0.2, 0.2, 0.25, 0.5)
            end
            if m.online then chip.trade:Enable() else chip.trade:Disable() end
            chip:Show()
        else
            names[#names + 1] = ns.ClassColored(m.name, m.class)
        end
    end
    for i, chip in pairs(pc.chips) do
        if not shown[i] then
            chip.entry = nil
            chip:Hide()
        end
    end
    if #names > 0 then
        local col, r = room % perRow, math.floor(room / perRow)
        pc.more:ClearAllPoints()
        pc.more:SetPoint("TOPLEFT", pc.area, "TOPLEFT", col * (chipW + 4) + 6, -r * (CHIP_H + 2) - 9)
        pc.more:SetText("+" .. #names .. " more")
        pc.moreList = table.concat(names, ", ")
        pc.more:Show()
        pc.moreHit:Show()
    else
        pc.more:Hide()
        pc.moreHit:Hide()
    end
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
        -- Past customers (Regulars.lua): "Back!", a star and gold per visit,
        -- "no tip xN", at the start of the message text.
        local badge = ns.RegularTag and ns.RegularTag(e.name)
        badge = badge and (badge .. "  |cff888888-|r ") or ""
        if kind == "board" then
            row.pill:Hide()
            row.info:SetJustifyH("LEFT")
            row.info:SetText("|cffaaaaaa" .. e.channel .. "|r")
            local tags = TagText(Wants(e), 2)
            row.text:SetText(badge .. (tags and (tags .. "  " .. e.text) or e.text))
        else
            local traded = Traded(e)
            -- The status pill: a coloured label on a tinted background.
            local stage, n = Stage(e)
            local st = STAGES[stage]
            row.info:SetJustifyH("CENTER")
            if st then
                local hex = string.format("|cff%02x%02x%02x", st[2] * 255, st[3] * 255, st[4] * 255)
                row.info:SetText((stage == "enchanted" and TRADED_ICON or "") .. hex .. StageLabel(stage, n) .. "|r")
                row.pill:SetVertexColor(st[2], st[3], st[4], stage == "done" and 0.12 or 0.25)
                row.pill:Show()
            else
                row.info:SetText(STATUS_TEXT[e.status] or e.status)
                row.pill:Hide()
            end
            -- Traded rows keep the name in green with the tick, so they
            -- stand out from people you haven't traded yet.
            if traded then
                row.name:SetText(TRADED_ICON .. "|cff40ff40" .. e.name .. "|r")
            end
            local last = e.msgs[#e.msgs]
            local text = last and ((last[3] and "|cff99ccffyou:|r " or "") .. last[2]) or ""
            local tags = TagText(Wants(e), 2, DoneWants(e))
            if tags then text = tags .. "  |cff888888-|r " .. text end
            if dim then text = "|cff888888" .. text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r" end
            local gave = traded and GivenText(e, 2)
            if gave then text = "|cff40ff40Gave: " .. gave .. "|r  |cff888888-|r " .. text end
            row.text:SetText(badge .. text)
        end
        -- Buttons keep their fixed slots (set in CreateRow); only what
        -- applies is shown.
        row.primary = PrimaryFor(e, kind)
        if row.primary then
            row.main:SetText(ACTIONS[row.primary].label(e))
            row.main:Show()
        else
            row.main:Hide()
        end
        if ACTIONS.gotyou.ok(e, kind) then
            row.gotyou:Show()
        else
            row.gotyou:Hide()
        end
        row:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    sec.child:SetHeight(math.max(#list * ROW_H, 1))
end

local function SortedRequests()
    local list = {}
    for _, r in pairs(Requests()) do table.insert(list, r) end
    -- What needs you first: in trade, new, mats in ... enchanted last.
    local function Rank(r)
        local st = STAGES[(Stage(r))]
        return st and st[5] or 9
    end
    table.sort(list, function(a, b)
        local sa, sb = Rank(a), Rank(b)
        if sa ~= sb then return sa < sb end
        return a.time > b.time
    end)
    return list
end

local HEAD_H = 20      -- a section's header line (title + Clear)
local SECTION_GAP = 6
local CONTENT_TOP = -28   -- below the toolbar; every view starts here
local HINT_H = 60         -- the "Press Clock in" hint under an empty Board

-- Stacks the Board view top-down, each part only as tall as what's in it.
-- In a group the Party header and members come first, at the very top (up
-- to 2 rows of chips, 1 in a short window), so they never move; then
-- Requests (its rows, at most half the room), then Board (its posts, up to
-- what's left), and the party chat box (3 to 8 lines) at the bottom.
-- Solo, the Party header sits under the Board with nobody talking, or at
-- the bottom over the chat box once there's chat.
-- Leftover room stays blank on the dark backdrop. Only re-anchors when
-- something changed.
local MEMBER_ROWS = 2
local function LayoutLists(nReq, nBoard, hint, nParty)
    if not panel or not panel.req then return end
    nBoard, nParty = nBoard or 0, nParty or 0
    local h = panel:GetHeight() or 0
    local top = CONTENT_TOP
    local avail = h + top - 4 - HEAD_H * 2 - SECTION_GAP
    local pc = panel.party
    local chatOn = PartyOn()
    -- In a group the members sit at the top and the chat box (empty until
    -- someone talks) at the bottom, so neither moves as Requests and Board
    -- rows come and go.
    local quiet = #partyLog == 0 and nParty == 0
    local bottom = nParty > 0 or (chatOn and not quiet)
    local onTop = nParty > 0 and pc ~= nil   -- members at the top
    local perRow = ChipsPerRow((panel:GetWidth() or 0) - 16)
    -- Member rows are kept for a full party (4 others) or, in a raid, for
    -- MEMBER_ROWS rows, so the panel doesn't change height as people
    -- join, leave or finish trading.
    local memberRows = 0
    if nParty > 0 then
        local cap = nParty > 4 and CHIP_MAX or 4
        -- A short window keeps one row of members ("+N more" for the rest).
        local maxRows = h < 380 and 1 or MEMBER_ROWS
        memberRows = math.min(maxRows, math.ceil(cap / perRow))
    end
    if pc then pc.memberRows = memberRows end
    local chipsH = memberRows > 0 and (memberRows * (CHIP_H + 2) + 2) or 0
    local partyLines = 0
    local topH = onTop and (HEAD_H + chipsH + SECTION_GAP) or 0
    if pc then
        if chatOn and not quiet then
            partyLines = math.min(8, math.floor(math.max(avail - chipsH, 0) * 0.3 / PARTY_LINE_H))
            if partyLines < 3 then partyLines = 0 end
        end
        local chatH = partyLines > 0 and (partyLines * PARTY_LINE_H + 4) or 0
        local stripH = onTop and (topH + chatH) or (6 + HEAD_H + chipsH + chatH)
        avail = avail - stripH - SECTION_GAP
    end
    top = top - topH   -- Requests start under the members
    local cap = 3
    if avail > 0 then cap = math.max(1, math.floor(avail * 0.5 / ROW_H)) end
    local shown = math.min(nReq, cap)
    local boardRoom = math.max(avail - shown * ROW_H, ROW_H)
    local boardH = 0
    if nBoard > 0 then
        boardH = math.min(nBoard * ROW_H, math.max(ROW_H, math.floor(boardRoom / ROW_H) * ROW_H))
    elseif hint then
        boardH = math.min(HINT_H, boardRoom)
    end
    local key = table.concat({ shown, math.floor(h), boardH, nBoard > 0 and 1 or 0,
        chatOn and (quiet and "q" or partyLines) or "off", bottom and "b" or "t", perRow, memberRows, nParty > 0 and 1 or 0,
        panel.readyShown and 1 or 0, topH }, ":")
    if panel.layoutKey == key then return end
    panel.layoutKey = key

    local req, bd = panel.req, panel.board
    req.clear:ClearAllPoints()
    req.clear:SetPoint("TOPRIGHT", -4, top)
    req.head:ClearAllPoints()
    req.head:SetPoint("TOPLEFT", 8, top)
    req.head:SetPoint("BOTTOMRIGHT", req.chats or req.clear, "BOTTOMLEFT", -8, 0)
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
    if nBoard > 0 then
        bd.scroll:SetPoint("TOPLEFT", 4, bTop - HEAD_H)
        bd.scroll:SetPoint("TOPRIGHT", -24, bTop - HEAD_H)
        bd.scroll:SetHeight(boardH)
        bd.scroll:Show()
    else
        bd.scroll:Hide()
    end
    bd.empty:ClearAllPoints()
    bd.empty:SetPoint("TOPLEFT", 10, bTop - HEAD_H - 4)
    bd.empty:SetPoint("TOPRIGHT", -10, bTop - HEAD_H - 4)

    if pc then
        local smf, area = pc.smf, pc.area
        smf:ClearAllPoints()
        area:ClearAllPoints()
        pc.head:ClearAllPoints()
        local headRight = nParty > 0 and -126 or -8   -- room for Book and Leave
        local ready = nParty > 0 and panel.readyShown
        if ready then headRight = headRight - 84 end   -- and Heads-up
        if bottom then
            -- In a group or chat going: the chat box sits at the bottom; the
            -- members go on top in a group, else over the chat box.
            local y = 8
            if partyLines > 0 then
                smf:SetPoint("BOTTOMLEFT", 10, y)
                smf:SetPoint("BOTTOMRIGHT", -10, y)
                smf:SetHeight(partyLines * PARTY_LINE_H)
                pc.bg:ClearAllPoints()
                pc.bg:SetPoint("TOPLEFT", smf, "TOPLEFT", -6, 4)
                pc.bg:SetPoint("BOTTOMRIGHT", smf, "BOTTOMRIGHT", 6, -4)
                smf:Show()
                pc.bg:Show()
                y = y + partyLines * PARTY_LINE_H + 6
            else
                smf:Hide()
                pc.bg:Hide()
                y = 6
            end
            if onTop then
                -- In a group: header and members at the very top.
                pc.head:SetPoint("TOPLEFT", 8, CONTENT_TOP)
                pc.head:SetPoint("TOPRIGHT", headRight, CONTENT_TOP)
                area:SetPoint("TOPLEFT", 8, CONTENT_TOP - HEAD_H)
                area:SetPoint("TOPRIGHT", -8, CONTENT_TOP - HEAD_H)
                area:SetHeight(math.max(chipsH, 1))
            else
                area:SetPoint("BOTTOMLEFT", 8, y)
                area:SetPoint("BOTTOMRIGHT", -8, y)
                area:SetHeight(math.max(chipsH, 1))
                y = y + chipsH
                pc.head:SetPoint("BOTTOMLEFT", 8, y)
                pc.head:SetPoint("BOTTOMRIGHT", headRight, y)
            end
        else
            -- Nobody's talking: header and members right under the Board.
            local y = bTop - HEAD_H - boardH - SECTION_GAP
            pc.head:SetPoint("TOPLEFT", 8, y)
            pc.head:SetPoint("TOPRIGHT", headRight, y)
            area:SetPoint("TOPLEFT", 8, y - HEAD_H)
            area:SetPoint("TOPRIGHT", -8, y - HEAD_H)
            area:SetHeight(math.max(chipsH, 1))
            smf:Hide()
            pc.bg:Hide()
        end
        pc.head:Show()
        pc.headHit:Show()
        area:SetShown(memberRows > 0)
        -- Left to right: [Heads-up] Book Leave. Book and Leave keep their
        -- spots when Heads-up comes and goes (the header gives way).
        if pc.ready then
            pc.ready:ClearAllPoints()
            pc.ready:SetPoint("LEFT", pc.head, "RIGHT", 8, 0)
            pc.ready:SetShown(ready and true or false)
        end
        if pc.book then
            pc.book:ClearAllPoints()
            if ready and pc.ready then
                pc.book:SetPoint("LEFT", pc.ready, "RIGHT", 6, 0)
            else
                pc.book:SetPoint("LEFT", pc.head, "RIGHT", 8, 0)
            end
            pc.book:SetShown(nParty > 0)
        end
        if pc.leave then
            pc.leave:ClearAllPoints()
            if pc.book then
                pc.leave:SetPoint("LEFT", pc.book, "RIGHT", 6, 0)
            else
                pc.leave:SetPoint("LEFT", pc.head, "RIGHT", 8, 0)
            end
            pc.leave:SetShown(nParty > 0)
        end
    end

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
    MergeTradeDupes()
    local req, bd = panel.req, panel.board

    local reqs = SortedRequests()
    local posts = {}
    for name, p in pairs(board) do
        table.insert(posts, p)
        boardSeen[name] = true
    end
    table.sort(posts, function(a, b) return a.time > b.time end)
    -- The getting-started hint, only before you've started and while
    -- there's nothing else to show.
    local hint = #posts == 0 and #reqs == 0 and not Working()
    local party = SortedParty()
    local pc = panel.party
    if pc and not pc.leave then
        -- Leave the group, after the game's own Yes/No box.
        pc.leave = SmallButton(panel, "Leave", 58, ns.Safe(function()
            if not StaticPopup_Show then return end
            if ns.API.InCombat() then ns.Print("can't leave the group in combat.") return end
            StaticPopup_Show("POOGEYTOOLS_LEAVE")
        end), function()
            if ns.API.InCombat() then return "Leave group (not in combat)." end
            return "Leave group: asks you to confirm first."
        end)
        pc.leave:SetHeight(18)
        pc.leave:Hide()
        pc.ready = SmallButton(panel, "|cff40ff40Heads-up|r", 78, ns.Safe(function()
            if not Settled() or not ReadyOffered() then return end
            SendReady()
            boardShiftAt = GetTime()
            GameTooltip:Hide()
            Changed()
        end), function()
            local last = ""
            if readyAt > 0 then
                local ago = Age(time() - math.floor(GetTime() - readyAt))
                last = ago == "now" and "\nSent just now." or ("\nLast sent " .. ago .. " ago.")
            end
            return "Post to party chat right now:\n\"" .. ReadyMessage() .. "\"" .. last .. "\n(Change it under Setup.)"
        end)
        pc.ready:SetHeight(18)
        pc.ready:Hide()
        -- Posts your saved Enchanting link (your "book") to party chat, so
        -- the group can browse your recipes. Only from this click; a second
        -- click within 10 seconds is ignored (no double posts).
        pc.book = SmallButton(panel, "Book", 50, ns.Safe(function(self)
            if not Settled() or not ns.API.InGroup() then return end
            GameTooltip:Hide()
            local link = ns.EnchantLink and ns.EnchantLink()
            if not link then
                if not ns.API.CanLinkTradeSkill() or (ns.EnchantLinkMissing and ns.EnchantLinkMissing()) then
                    ns.Print("this game client can't make profession links, so there's no Enchanting link to send.")
                else
                    ns.Print("no Enchanting link saved yet: open your Enchanting window once on this character, "
                        .. "then press Book again.")
                end
                return
            end
            if self.sentAt and GetTime() - self.sentAt < 10 then return end
            local inRaid = IsInRaid and IsInRaid()
            local ok, err = pcall(ns.API.SendChat, link, inRaid and "RAID" or "PARTY")
            if not ok then
                ns.ReportError("send book: " .. tostring(err))
                return
            end
            self.sentAt = GetTime()
        end), function(self)
            if not (ns.EnchantLink and ns.EnchantLink()) then
                return "Post your Enchanting link (your book) to " .. ((IsInRaid and IsInRaid()) and "raid" or "party") .. " chat.\n"
                    .. "None saved yet: open your Enchanting window once on this character."
            end
            local last = ""
            if self.sentAt then
                local ago = Age(time() - math.floor(GetTime() - self.sentAt))
                last = ago == "now" and "\nSent just now." or ("\nLast sent " .. ago .. " ago.")
            end
            return "Post your Enchanting link (your book) to " .. ((IsInRaid and IsInRaid()) and "raid" or "party") .. " chat, so the group can "
                .. "click it and see every enchant you know." .. last
        end)
        pc.book:SetHeight(18)
        pc.book:Hide()
    end
    panel.readyShown = #party > 0 and ReadyOffered()
    LayoutLists(#reqs, #posts, hint, #party)

    -- Requests
    local newReq, anyDone, nTraded, nMats = 0, false, 0, 0
    for _, r in ipairs(reqs) do
        if r.status == "new" then newReq = newReq + 1 end
        if Traded(r) then nTraded = nTraded + 1 end
        if Stage(r) == "mats" then nMats = nMats + 1 end
        if r.status == "done" then anyDone = true end
    end
    DrawRows(req, reqs, "requests")
    if #reqs == 0 then
        req.head:SetText("Requests  |cff888888- none yet|r")
        req.clear:Hide()
    else
        req.head:SetText("Requests (" .. #reqs .. (newReq > 0 and (", |cff00ff00" .. newReq .. " new|r") or "")
            .. (nMats > 0 and (", |cffff8c1a" .. nMats .. " mats in|r") or "")
            .. (nTraded > 0 and (", |cff40ff40" .. nTraded .. " enchanted|r") or "") .. ")")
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
    DrawRows(bd, posts, "board")
    bd.clear:SetShown(#posts > 0)
    if #posts > 0 then
        bd.head:SetText("Board (" .. #posts .. ")")
    elseif Working() then
        bd.head:SetText("Board  |cff888888- watching chat|r")
    else
        bd.head:SetText("Board  |cff888888- not watching chat|r")
    end
    if hint then
        bd.empty:SetText("Press |cffffd100Clock in|r to watch trade chat and track whispers.\n\n"
            .. "While you work, gold per hour runs and posts mentioning your\n"
            .. "watch words show here. Change the words under Setup.")
        bd.empty:Show()
    else
        bd.empty:Hide()
    end

    -- Party panel: members, then the chat header (chat lines are added as
    -- they arrive).
    if pc then
        if #party > 0 then
            DrawParty(pc, party, pc.memberRows or MEMBER_ROWS)
            if pc.leave then
                if ns.API.InCombat() then pc.leave:Disable() else pc.leave:Enable() end
            end
        end
        local txt = #party > 0 and ("Party (" .. (#party + 1) .. ")") or "Party  |cff888888- not in a group|r"
        if not PartyOn() then
            pc.head:SetText(txt)
        end
    end
    if pc and PartyOn() then
        partyNew = 0   -- on screen now
        local txt = #party > 0 and ("Party (" .. (#party + 1) .. ")") or "Party"
        if #partyLog == 0 then
            txt = txt .. (#party > 0 and "  |cff888888- chat is quiet|r" or "  |cff888888- not in a group, chat is quiet|r")
        elseif pc.smf:IsShown() and pc.smf.GetScrollOffset and pc.smf:GetScrollOffset() > 0 then
            txt = txt .. "  |cffffd100(scrolled back: mouse wheel down for the newest)|r"
        elseif not pc.smf:IsShown() then
            local last = partyLog[#partyLog]
            txt = txt .. "  |cff888888(make the window taller to read it)|r  "
                .. (last.own and "You" or last.name) .. ": " .. last.text
        end
        pc.head:SetText(txt)
    end
end

-- Setup view: a scrolling page of edit boxes (saved when you press Enter or
-- click away) and switches. Returns the scroll frame and its content.
local function CreateSetup(parent)
    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsSetupScroll", parent, "UIPanelScrollFrameTemplate")
    local f = CreateFrame("Frame", nil, scroll)
    f:SetSize(570, 500)
    scroll:SetScrollChild(f)
    f.boxes, f.checks = {}, {}
    local y = -4
    local BOX_W = 550

    local function Label(text)
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("TOPLEFT", 4, y)
        fs:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y)
        fs:SetJustifyH("LEFT")
        fs:SetText(text)
        y = y - 14
        return fs
    end
    -- An edit box, not yet placed. get/set default to S()[key].
    local function MakeBox(key, width, numeric, get, set)
        local eb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        eb:SetSize(width, 20)
        eb:SetAutoFocus(false)
        if numeric then eb:SetNumeric(true) end
        eb:SetMaxLetters(numeric and 3 or 1000)
        eb.Get = get or function() return tostring(S()[key] or "") end
        eb.Set = set or function(v) S()[key] = v end
        local function Save(self)
            local v = self:GetText()
            if numeric then v = math.max(1, tonumber(v) or 1) end
            self.Set(v)
        end
        eb:SetScript("OnEnterPressed", function(self) Save(self); self:ClearFocus() end)
        eb:SetScript("OnEditFocusLost", Save)
        eb:SetScript("OnEscapePressed", function(self) self:SetText(self.Get()); self:ClearFocus() end)
        table.insert(f.boxes, eb)
        ns.Skin.Edit(eb)
        return eb
    end
    local function Box(key, width, numeric, get, set)
        local eb = MakeBox(key, width, numeric, get, set)
        eb:SetPoint("TOPLEFT", 10, y)
        -- Full-width boxes stretch with the window.
        if width == BOX_W then eb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y) end
        y = y - 26
        return eb
    end
    local function Check(label, get, set)
        local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        cb:SetPoint("TOPLEFT", 2, y + 2)
        cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        cb.label:SetText(label)
        cb:SetScript("OnClick", function(self) set(self:GetChecked() and true or false) end)
        cb.get = get
        table.insert(f.checks, cb)
        ns.Skin.Check(cb)
        y = y - 22
        return cb
    end
    local function Gap(n) y = y - (n or 6) end

    -- What to look for
    Label("Watch words (comma separated; part of a word is enough)")
    Box("words", BOX_W)
    Check("Only show posts that also have one of these buyer words (whole words):",
        function() return S().requireBuyer end, function(v) S().requireBuyer = v end)
    Box("buyers", BOX_W)
    Label("Ignore posts containing (whole words)")
    Box("ignore", BOX_W)

    -- Advert filters
    Gap()
    local rep = Check("Hide players who post more than",
        function() return S().repeatFilter end, function(v) S().repeatFilter = v end)
    local repBox = MakeBox("repeatMax", 30, true)
    repBox:SetPoint("LEFT", rep.label, "RIGHT", 8, 0)
    local repText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    repText:SetPoint("LEFT", repBox, "RIGHT", 4, 0)
    repText:SetText("times in 15 minutes (adverts)")

    f.hiddenText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.hiddenText:SetPoint("TOPLEFT", 28, y)
    f.hiddenText:SetPoint("TOPRIGHT", f, "TOPRIGHT", -96, y)
    f.hiddenText:SetJustifyH("LEFT")
    local unhide = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    unhide:SetSize(76, 18)
    unhide:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y + 2)
    unhide:SetText("Unhide")
    unhide:SetScript("OnClick", function()
        wipe(autoHidden); wipe(postLog)
        f.Refresh()
    end)
    ns.Skin.Button(unhide)
    y = y - 30

    Label("Blocked players (comma separated; Block on a Board post adds one)")
    Box("blocked", BOX_W, false,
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

    -- Replies
    Gap()
    Label("Quick reply, sent straight away when you click Got you")
    Box("reply", BOX_W)
    Label("Thank-you whisper sent when you click Done or Ty on a request (blank = none)")
    Box("thanks", BOX_W)
    Label("Thank-you for regulars, sent instead from a customer's 2nd visit ({n} = visit number; blank = use the one above)")
    Box("regThanks", BOX_W)
    Label("No-tip whisper sent when you click Poor on a request (blank = none, and hides the button)")
    Box("noTip", BOX_W)
    Label("Ask message, sent straight away when you click Ask on a Board post or request")
    Box("ask", BOX_W)
    Label("Crusader price, sent by Cru, the right-click menu or /poogey cru (blank = none)")
    Box("crusader", BOX_W)
    Label("Party heads-up, sent to party chat by the Heads-up button once your group has 4+ (blank = none)")
    Box("partyReady", BOX_W)
    Label("BRB message, posted to party/raid by the BRB button (blank = none; {time} = when you're back)")
    Box("brbMsg", BOX_W)
    Label("Back message, posted to party/raid when you press Back (blank = none)")
    Box("backMsg", BOX_W)
    Label("Price message, sent by the Mats + tip button in Conversations when they ask what it costs (blank = none)")
    Box("price", BOX_W)
    Check("BRB also sets /afk, so the game answers anyone who whispers you with the BRB auto-reply below",
        function() return S().brbAfk ~= false end, function(v) S().brbAfk = v end)
    Label("Tip nudge, sent by the Tip? button on the enchant popup during a trade (blank = none, and hides the button)")
    Box("tipAsk", BOX_W)
    Label("BRB auto-reply to whispers (blank = the BRB message; {time} = server time you're back)")
    Box("brbReply", BOX_W)
    Label("BRB: minutes until you're back (for {time})")
    Box("brbMinutes", 40, true)
    Label("Lunch break auto-reply: Lunch break sets /dnd with this so the game answers whispers (blank = none)")
    Box("lunchReply", BOX_W)
    Label("Lunch break: minutes until you're back (for {time})")
    Box("lunchMinutes", 40, true)

    -- Misc
    Gap()
    Label("Forget board posts after this many minutes")
    local expireBox = Box("expire", 40, true)
    local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    reset:SetSize(170, 20)
    reset:SetPoint("LEFT", expireBox, "RIGHT", 16, 0)
    reset:SetText("Default word lists")
    reset:SetScript("OnClick", function()
        local s = S()
        s.words, s.buyers, s.ignore = DEFAULT_WORDS, DEFAULT_BUYERS, DEFAULT_IGNORE
        f.Load()
    end)
    ns.Skin.Button(reset)
    Check("Sound for new board posts and whispers",
        function() return S().sound end, function(v) S().sound = v end)
    Check("Remind me to put on the star marker when I invite someone, or a group forms while working",
        function() return S().starSelf ~= false end, function(v) S().starSelf = v end)
    Check("While working (not paused), auto-invite players who whisper just \"inv\" or \"invite\"",
        function() return S().autoInvite ~= false end, function(v) S().autoInvite = v end)
    Check("While working (not paused), decline group invites and add the inviter to Requests",
        function() return S().autoDecline ~= false end, function(v) S().autoDecline = v end)
    Check("Show the party chat box in the Party panel (party and raid lines, not saved)",
        function() return S().partyChat ~= false end, function(v)
            S().partyChat = v
            partyNew = 0
            if panel then panel.layoutKey = nil end
            Changed()
        end)
    Check("Celebrate regulars: \"Back!\" on a past customer's row when they show up, and chat cheers at visit 3, 5, 10...",
        function() return S().regAlert ~= false end, function(v) S().regAlert = v end)
    Check("Sound for party chat from others while working",
        function() return S().partySound ~= false end, function(v) S().partySound = v end)
    Check("Show the mats helper under the trade window while working",
        function() return S().matsPanel ~= false end, function(v) S().matsPanel = v end)
    Check("Show the floating window while working (hidden while Trade is open)",
        function() return ns.db.settings.gphShowWindow ~= false end,
        function(v) ns.GphSetWindowShown(v) end)

    Gap()
    local note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("TOPLEFT", 4, y)
    note:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y)
    note:SetJustifyH("LEFT")
    note:SetText("Watches every chat channel you've joined (Trade, LFG, World...) plus /say "
        .. "and /yell, only while you're working. Whispers always reach Requests, even "
        .. "from blocked players. A finished trade marks that request done. "
        .. "Auto-invite and auto-decline only act while you're working and not paused. "
        .. "Your trade ad is edited in the Ad view. "
        .. "Post ad sends one message per click; the timer only stops double posts, and "
        .. "posting the same ad too often can still get you reported for spam.")
    y = y - 78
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

-- Conversations is the trade window now: the old pop-out only comes back
-- with /poogey oldboard (ns.tradeOldBoard, this session only).
local function Popped() return ns.tradeOldBoard == true and ns.db.settings.tradePopped == true end

-- The panel is built once and moved between the dock and the pop-out.
local function BuildPanel()
    panel = CreateFrame("Frame", nil, UIParent)
    panel:Hide()

    -- Solid dark background, so the game world doesn't show through.
    panel.bg = panel:CreateTexture(nil, "BACKGROUND")
    panel.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    panel.bg:SetVertexColor(0.05, 0.05, 0.07, 0.92)
    panel.bg:SetAllPoints()

    -- One toolbar: the views on the left; work, pause, Post ad and pop out
    -- on the right. The working timer is in the window's title (see
    -- ns.TradeTitle).
    local function TipOn(b, tip)
        b:SetScript("OnEnter", function(self)
            local text = type(tip) == "function" and tip() or tip
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(text, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    panel.pop = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.pop:SetSize(64, 22)
    panel.pop:SetPoint("TOPRIGHT", -4, 0)
    panel.pop:SetScript("OnClick", function() if Popped() then Dock() else PopOut() end end)
    TipOn(panel.pop, function()
        return Popped() and "Put Trade back in the main window."
            or "Move Trade into its own window, without the other tabs. Press Dock or close it to put it back."
    end)

    -- Post ad (TradeAds.lua).
    local rightOf = panel.pop
    if ns.CreateAdButton then
        panel.ad = ns.CreateAdButton(panel, 76, 22)
        panel.ad:SetPoint("RIGHT", panel.pop, "LEFT", -4, 0)
        rightOf = panel.ad
    end

    panel.pause = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.pause:SetSize(92, 22)
    panel.pause:SetPoint("RIGHT", rightOf, "LEFT", -4, 0)
    panel.pause:SetScript("OnClick", function() ns.GphPause() end)
    TipOn(panel.pause, function()
        local st = ns.GphState()
        if not st then return "Lunch break: pauses the gold-per-hour clock (clock in first)." end
        return st.running and ("Lunch break: pauses the gold count, auto-decline of group invites and auto-invite on \"inv\". Board and Requests keep filling."
                .. (strtrim(S().lunchReply or "") ~= "" and " Also sets /dnd with your lunch auto-reply (Setup), so the game answers whispers." or ""))
            or "Back to work: the gold count, auto-decline and auto-invite start again."
    end)

    panel.work = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.work:SetSize(72, 22)
    panel.work:SetPoint("RIGHT", panel.pause, "LEFT", -4, 0)
    panel.work:SetScript("OnClick", function() ToggleWork() end)
    TipOn(panel.work, function()
        return ns.GphState() and "Clock out: ends the gold-per-hour session and stops watching chat."
            or "Clock in: runs gold per hour, watches trade chat and tracks whispers."
    end)

    -- BRB / Back (Brb.lua): a quick break that tells people.
    if ns.CreateBrbButton then
        panel.brb = ns.CreateBrbButton(panel, 52, 22)
        panel.brb:SetPoint("RIGHT", panel.work, "LEFT", -4, 0)
    end

    -- View switcher. Buttons are chained, so one that grows for its count
    -- (Board) pushes the others along.
    panel.views = {}
    local names = { { "board", "Board", 64 }, { "ad", "Ad", 44 }, { "setup", "Setup", 54 } }
    local viewTips = {
        board = "Open Conversations: your trade window, with every whisper, the Board and your group.",
        ad = "Edit your trade ad and pick which enchants it lists.",
        setup = "Watch words, filters, replies and other Trade settings.",
    }
    local prev
    for _, v in ipairs(names) do
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetSize(v[3], 22)
        b.baseW = v[3]
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 3, 0) else b:SetPoint("TOPLEFT", 4, 0) end
        prev = b
        b.label = v[2]
        b:SetScript("OnClick", function()
            if v[1] == "board" and not ns.tradeOldBoard and ns.ShowChats then ns.ShowChats() return end   -- the board is Conversations now
            view = v[1]
            ns.RefreshTradePanel()
        end)
        TipOn(b, viewTips[v[1]])
        panel.views[v[1]] = b
    end

    -- Recipe sender (RecipeBasket.lua): opens or closes it under the window.
    panel.recipes = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    panel.recipes:SetSize(62, 22)
    panel.recipes:SetPoint("LEFT", prev, "RIGHT", 3, 0)
    panel.recipes:SetText("Recipes")
    panel.recipes:SetScript("OnClick", ns.Safe(function()
        if ns.ToggleRecipeSender then ns.ToggleRecipeSender(panel) end
    end))
    TipOn(panel.recipes, "Recipe sender: opens under this window (or where you dragged it). Search and stack recipes, "
        .. "pick who gets them (from Requests, the Board and your party, or type any name), then Send. "
        .. "It stays open with the Board (also after /reload) until you click this again or its X. "
        .. "Drag it by its background to move it; drop it on or next to your Enchanting window to dock it there; right-click its background to put it back under this window.")
    ns.Skin.Button(panel.recipes)
    ns.TradeRecipesButton = panel.recipes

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
            if r.status == "done" then reqs[name] = nil; Closed.Note(name); any = true end
        end
        if any then return end
        -- Nothing finished: clearing everything needs a second click.
        if self.armed and GetTime() - self.armed < 4 then
            for name in pairs(reqs) do Closed.Note(name) end
            wipe(reqs)
            self.armed = nil
        else
            self.armed = GetTime()
            -- Put the label back once the few seconds are up.
            C_Timer.After(4.1, ns.Safe(function() ns.RefreshTradePanel() end))
        end
    end)
    panel.req.clear:SetPoint("TOPRIGHT", -4, CONTENT_TOP)
    -- Conversations (Chats.lua): left of Clear, with how many have unread lines.
    local chats = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    chats:SetSize(96, 18)
    chats:SetPoint("RIGHT", panel.req.clear, "LEFT", -4, 0)
    chats:SetText("Conversations")
    chats:SetScript("OnClick", ns.Safe(function()
        if ns.ToggleChats then ns.ToggleChats(panel) end
    end))
    TipOn(chats, "Conversations: everyone you're whispering with in one window, with the whole chat, "
        .. "your party chat, a reply box, and buttons for Invite, Got you, Cru, Recipes, Done and No tip. "
        .. "Clicking a row on this Board opens it on that person.")
    ns.Skin.Button(chats)
    panel.req.chats = chats
    panel.req.head:SetPoint("TOPLEFT", 8, CONTENT_TOP)
    panel.req.head:SetPoint("BOTTOMRIGHT", chats, "BOTTOMLEFT", -8, 0)

    panel.board = Section("PoogeyToolsTradeScroll", "Clear",
        "Remove every post from the Board (players come back if they post again).",
        function() wipe(board); wipe(boardSeen) end)
    panel.board.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    panel.party = CreatePartyStrip(panel)
    HidePartyStrip(panel.party)   -- LayoutLists shows it in the Board view

    -- Re-place the sections whenever the window is resized.
    panel:SetScript("OnSizeChanged", ns.Safe(function()
        panel.layoutKey = nil
        if ns.db and view == "board" then ns.RefreshTradePanel() end
    end))
    -- The small floating "Working trade" window steps aside while this
    -- panel is on screen (GoldPerHour.lua), and the row menu closes.
    panel:SetScript("OnShow", ns.Safe(function()
        if ns.GphRefreshWindow then ns.GphRefreshWindow() end
    end))
    panel:SetScript("OnHide", ns.Safe(function()
        HideMenu()
        if ns.GphRefreshWindow then ns.GphRefreshWindow() end
    end))

    panel.setupScroll, panel.setup = CreateSetup(panel)
    panel.setupScroll:SetPoint("TOPLEFT", 4, CONTENT_TOP)
    panel.setupScroll:SetPoint("BOTTOMRIGHT", -24, 4)
    panel.setupScroll:SetScript("OnSizeChanged", function(_, w) panel.setup:SetWidth(w) end)

    -- Ad view: the ad editor and enchant picker (TradeAds.lua).
    if ns.CreateAdEditor then
        panel.adScroll, panel.adEdit = ns.CreateAdEditor(panel)
        panel.adScroll:SetPoint("TOPLEFT", 4, CONTENT_TOP)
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
    tradeWin:SetSize(660, 380)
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
    ns.Skin.MakeResizable(tradeWin, 650, 300, "tradeWindowSize", SavePos)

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

-- The Working trade pop-out while it's on screen, else nil. The enchant
-- popup (TradeMats.lua) sits beside it.
function ns.TradeWorkWindow()
    if not ns.tradeOldBoard then return ns.ChatsFrame and ns.ChatsFrame() or nil end   -- Conversations
    if tradeWin and tradeWin:IsVisible() then return tradeWin end
    return nil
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
    if Working() then if ns.ShowChats then ns.ShowChats() elseif Popped() then PopOut() end end   -- the work window
end

-- Open Trade wherever it lives (used by /poogey trade and the floating window).
function ns.ShowTrade()
    if not ns.tradeOldBoard and ns.ShowChats then ns.ShowChats() return end   -- Conversations is the trade board
    view = "board"
    if Popped() then PopOut() else ns.ShowTab("trade") end
end

-- Clocking out (any way: button, /poogey out, work, gph, the floating
-- window's X) closes the popped-out Trade window. It stays "popped", so
-- /poogey in or /poogey trade brings it back in its own window.
function ns.TradeClockedOut()
    if Popped() and tradeWin then tradeWin:Hide() end
    if ns.HideChats then ns.HideChats() end   -- the Conversations work window too
end

-- Opens Trade on one view ("board", "ad" or "setup").
function ns.ShowTradeView(v)
    if v == "board" or (v ~= "ad" and v ~= "setup") then ns.ShowTrade() return end
    view = v
    if Popped() then PopOut() else ns.ShowTab("trade") end
    ns.RefreshTradePanel()
    local main = _G.PoogeyToolsFrame   -- in front of Conversations
    if main and main.Raise and main:IsShown() then main:Raise() end
end

-- The main window's Trade tab. Holds the panel, or a note when it's popped out.
function ns.CreateTradePanel(parent)
    -- While popped out this tab shows two buttons and, below them, Setup
    -- (the pop-out itself only has the Board and Ad views).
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
    dock.note:SetText("Trade is popped out. Setup:")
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
            if Working() then if ns.ShowChats then ns.ShowChats() elseif Popped() then PopOut() end end
        end)
        if not ok then ns.ReportError(err) end
    end)
end)

-- For the chat line when you pause or resume (GoldPerHour.lua): what else
-- that switches, counting only the auto switches that are on. nil if none.
function ns.TradePauseNote(paused)
    if not ns.db then return nil end
    local s = S()
    local decline, invite = s.autoDecline ~= false, s.autoInvite ~= false
    if not decline and not invite then return nil end
    local what = (decline and invite) and "auto-decline and auto-invite"
        or (decline and "auto-decline") or "auto-invite"
    local verb = (decline and invite) and " are" or " is"
    if paused then
        return what .. verb .. " off until you're back to work"
            .. (decline and " (group invites get the normal popup)" or "")
    end
    return what .. verb .. " back on"
end

-- The working timer for a window title: "working 8:38 - net 1g - 3g / hour"
-- (or "on break ..."). nil when you're not working.
function ns.TradeTitle()
    local st = ns.GphState and ns.GphState()
    if not st then return nil end
    return (st.running and "|cff00ff00working|r " or "|cffffd100on break|r ") .. st.elapsed
        .. "  |cff888888-|r  net " .. st.net .. "  |cff888888-|r  "
        .. (st.perHour and (st.perHour .. " / hour") or "|cffaaaaaarate after 1 minute|r")
end

-- True while the Trade panel is on screen (docked or popped out).
function ns.TradeShown()
    return panel ~= nil and panel:IsVisible() and true or false
end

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
        -- Setup lives in this tab while popped out, in the panel otherwise.
        if panel then
            local s = panel.setupScroll
            local host = popped and dock or panel
            if s:GetParent() ~= host then
                s:SetParent(host)
                s:ClearAllPoints()
                s:SetPoint("TOPLEFT", 4, popped and -30 or CONTENT_TOP)
                s:SetPoint("BOTTOMRIGHT", -24, 4)
            end
            if popped then
                s:Show()
                if dock:IsVisible() then panel.setup.Refresh() end
            end
        end
    end
    if not panel or not panel:IsVisible() then return end
    local st = ns.GphState()
    local popped = Popped()
    panel.pop:SetText(popped and "Dock" or "Pop out")
    panel.pop:SetShown(ns.tradeOldBoard == true)   -- the old pop-out: /poogey oldboard only
    panel.views.setup:SetShown(not popped)
    if popped and view == "setup" then view = "board" end

    panel.work:SetText(st and "Clock out" or "Clock in")
    if panel.ad and ns.RefreshAdButton then ns.RefreshAdButton(panel.ad) end
    if panel.brb and ns.RefreshBrbButton then ns.RefreshBrbButton(panel.brb) end
    if st then
        panel.pause:Enable()
        panel.pause:SetText(st.running and "Lunch break" or "Back to work")
    else
        panel.pause:Disable()
        panel.pause:SetText("Lunch break")
    end
    -- The pop-out's title carries the working timer (docked, UI.lua puts
    -- it in the main window's title).
    if popped and tradeWin and tradeWin.TitleText then
        local t = ns.TradeTitle()
        tradeWin.TitleText:SetText(t and ("Working trade  " .. t) or "Working trade")
    end

    -- View buttons; Board shows what's new there while you're elsewhere.
    Expire()
    if view == "ad" and not panel.adScroll then view = "board" end
    if view ~= "ad" and view ~= "setup" then view = "board" end
    if not ns.tradeOldBoard and view == "board" then view = "setup" end   -- the board is Conversations now
    for key, b in pairs(panel.views) do
        local n = (key == "board" and view ~= "board") and ns.TradeBadge() or 0
        local p = (key == "board" and view ~= "board" and PartyOn()) and partyNew or 0
        b:SetText(((key == "board" and not ns.tradeOldBoard) and "Conversations" or b.label) .. (n > 0 and (" |cff00ff00(" .. n .. ")|r") or "")
            .. (p > 0 and (" |cffaaaaff+" .. p .. "|r") or ""))
        -- Grow to fit a count like "Board (12) +3"; back to size after.
        local tw = b.GetTextWidth and b:GetTextWidth()
        b:SetWidth(math.max(b.baseW or 60, (tw or 0) + 18))
        ns.Skin.SetSelected(b, key == view)
    end

    local onBoard = view == "board"
    -- Recipes only on the Board view (the Board button grows on the others).
    if panel.recipes then panel.recipes:SetShown(onBoard) end
    -- The Recipe sender comes back with the Board if you left it open.
    if onBoard and ns.RecipeSenderSync and panel:IsVisible() then ns.RecipeSenderSync(panel) end
    if not onBoard and ns.RecipeSenderAway then ns.RecipeSenderAway() end
    if panel.req.chats then
        local unread = ns.ChatsUnread and ns.ChatsUnread() or 0
        panel.req.chats:SetText(unread > 0 and ("|cff00ff00Conversations (" .. unread .. ")|r") or "Conversations")
        local tw = panel.req.chats.GetTextWidth and panel.req.chats:GetTextWidth()
        panel.req.chats:SetWidth(math.max(96, (tw or 0) + 16))
        panel.req.chats:SetShown(onBoard)
    end
    for _, sec in ipairs({ panel.req, panel.board }) do
        sec.head:SetShown(onBoard)
        if not onBoard then
            sec.clear:Hide()
            sec.scroll:Hide()
        end
    end
    if not onBoard then
        panel.board.empty:Hide()
        HidePartyStrip(panel.party)
        panel.layoutKey = nil       -- re-place (and re-show) the sections on return
    end
    if panel.adScroll then panel.adScroll:SetShown(view == "ad") end
    if view == "ad" then
        -- Setup sits in the main window's tab while popped out; if that tab was
        -- never built (/poogey in), it's still in the panel and must hide.
        if panel.setupScroll:GetParent() == panel then panel.setupScroll:Hide() end
        panel.adEdit.Refresh()
    elseif view == "setup" then
        panel.setupScroll:Show()
        panel.setup.Refresh()
    else
        if panel.setupScroll:GetParent() == panel then panel.setupScroll:Hide() end
        DrawLists()
    end
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
ns.AddCommand("work", "clock in or out of working trade (gold per hour + chat watching)", function()
    ToggleWork()
end)
-- Conversations (Chats.lua) is the work window now: /poogey in opens it.
ns.AddCommand("in", "clock in and open the Conversations window (your work window)", function()
    if ns.GphActive() then
        if ns.GphPaused() then ns.GphPause() else ns.Print("already clocked in.") end   -- on break: back to work
    else
        ns.GphStart()
    end
    if ns.ShowChats then ns.ShowChats() else ns.ShowTrade() end
end)
ns.AddCommand("out", "clock out and close the Conversations and Trade windows", function()
    if ns.GphActive() then
        ns.GphStop()   -- closes the pop-out too (ns.TradeClockedOut)
    else
        ns.Print("not clocked in.")
        ns.TradeClockedOut()
    end
    if ns.HideChats then ns.HideChats() end
end)
ns.AddCommand("trade", "open Conversations, your trade window (same as /poogey chats)", function()
    ns.ShowTrade()
end)
-- The old Trade board (Requests and Board lists, party strip, pop-out),
-- for this session only, while Conversations takes over. Temporary.
ns.AddCommand("oldboard", "open the old Trade board for this session (temporary; Conversations replaces it)", function()
    ns.tradeOldBoard = true
    view = "board"
    if Popped() then PopOut() else ns.ShowTab("trade") end
    ns.RefreshTradePanel()
    ns.Print("old Trade board on until you /reload. Conversations is the trade window now.")
end)
ns.AddCommand("ready", "post your party heads-up (get your mats ready) to party chat", function()
    if SendReady() then ns.Print("heads-up sent to your group.") end
end)
ns.AddCommand("cru", "[name] whisper your Crusader price message (no name: your target)", function(arg)
    local msg = strtrim(S().crusader or "")
    if msg == "" then
        ns.Print("no Crusader message set: add one under Trade > Setup.")
        return
    end
    local name = strtrim(arg or "")
    if name == "" and UnitExists and UnitExists("target") then
        local mine = UnitFactionGroup and UnitFactionGroup("player")
        local theirs = UnitFactionGroup and UnitFactionGroup("target")
        if UnitIsPlayer("target") and not UnitIsUnit("target", "player")
            and (not mine or mine == theirs) then
            local n, realm = UnitName("target")
            if n then name = (realm and realm ~= "") and (n .. "-" .. realm) or n end
        end
    end
    if name == "" then
        ns.Print("usage: /poogey cru Name, or target a player on your side and type /poogey cru")
        return
    end
    if SendCrusader(name) then ns.Print("sent your Crusader price to " .. name .. ".") end
end)
ns.AddCommand("recipe", "[name] open Conversations on a player (or your target), with the Recipe sender", function(arg)
    local name = strtrim(arg or "")
    if name == "" and UnitExists and UnitExists("target") and UnitIsPlayer("target")
        and not UnitIsUnit("target", "player") then
        local n, realm = UnitName("target")
        if n then name = (realm and realm ~= "") and (n .. "-" .. realm) or n end
    end
    if name == "" then
        -- No name and no player targeted: just open it as you left it.
        if ns.OpenRecipeBasket then ns.OpenRecipeBasket(nil, panel) end
        return
    end
    -- Conversations on them, with the Recipe sender built in.
    if not ns.tradeOldBoard and ns.OpenConversation and ns.OpenConversation(name) then return end
    OpenRecipePicker(name, panel)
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
