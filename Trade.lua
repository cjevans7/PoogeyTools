-- PoogeyTools: Trade
-- The selling-enchants work mode behind Conversations (Chats.lua), which is
-- the trade window. This file has no window of its own any more: it keeps
-- the data and the actions. While you're clocked in (GoldPerHour.lua does
-- the counting):
--   * Requests: everyone who whispers you, and everyone you whisper from
--     the Board, with the conversation, until you finish them (Thanks)
--   * Board: posts in any chat channel you're in, /say or /yell that
--     contain one of your watch words, newest first, one per player
-- Also here: the canned whispers (Got you, Ask, Cru, Thanks...), the
-- right-click menu, auto-invite and auto-decline, the star marker and the
-- party chat copy. Everything that sends a message does so straight from a
-- click. The settings are edited on the Settings tab (Settings.lua).

local addonName, ns = ...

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
    -- TradeMats.lua: the Tip? button on the enchant popup (blank = no button).
    if t.tipAsk == nil then t.tipAsk = "No pressure, but tips are appreciated if you can spare a little :)" end
    if t.ask == nil then t.ask = "Hey! What enchant are you looking for?" end
    if t.price == nil then t.price = "Just your mats + a tip!" end
    if t.whereMsg == nil then
        t.whereMsg = "I'm on the rock across the street from the auction house, near the Warsong emissaries :)"
    end
    if t.missMsg == nil then t.missMsg = "For {enchant} you're still missing: {mats}" end
    -- Minimum tip: one line for Crusader and +4 stats. Once: the older Crusader
    -- wordings become it, unless you wrote your own.
    local minTip = "For Crusader and +4 stats it's your mats + a 3g minimum tip, thanks! :)"
    if t.crusader == nil then t.crusader = minTip end
    if not t.minTipWords then
        t.minTipWords = true
        if t.crusader == "Crusader is just your mats + a tip! Customary is 3-5g, but I'll happily take whatever you feel like :)"
            or t.crusader == "Crusader is just your mats + a tip! Usual is 4-6g, but I'll happily take whatever you feel like :)" then
            t.crusader = minTip
        end
    end
    -- The party shout-out after an enchant (blank = off). The older joke lines
    -- (partyShout, partyShout2-5) are left in saved data; they're only read
    -- here, so someone who had blanked them all keeps it off.
    if t.shoutLine == nil then
        local off = t.partyShout == ""
        for i = 2, 5 do off = off and (t["partyShout" .. i] or "") == "" end
        t.shoutLine = off and "" or "{me} enchanted {name}'s {item} with {enchant}!"
        t.shoutWords = true
    end
    -- Once: either earlier wording becomes this one, unless you changed it.
    if not t.shoutWords then
        t.shoutWords = true
        if (t.shoutLine == "{me} gave {enchant} to {name}!" and not t.shoutItem) or t.shoutLine == "{me} gave {enchant} to {name}! {item}" then
            t.shoutLine = "{me} enchanted {name}'s {item} with {enchant}!"
        end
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
    if t.whisperSound == nil then t.whisperSound = t.sound end   -- one switch until Dec 2026 (Notify.lua plays it)
    if t.expire == nil then t.expire = 15 end
    return t
end
ns.TradeSettings = S

-- Requests are per character and saved, so a /reload mid-session keeps them.
-- c.trade can hold more than requests, so create each part on its own.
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

-- On a Break, or switched off with the Auto button in Conversations:
-- auto-decline and auto-invite stand down; everything else keeps going.
local function Paused()
    return (ns.GphPaused and ns.GphPaused()) or (ns.GphAutoOff and ns.GphAutoOff()) or false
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
    if Ambiguate then
        local ok, n = pcall(Ambiguate, name, "none")
        if ok and type(n) == "string" and n ~= "" then return n end
    end
    return (name:gsub("%-.*$", ""))
end

local function ClassFromGUID(guid)
    if not guid or guid == "" or not GetPlayerInfoByGUID then return nil end
    local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
    return ok and class or nil
end

local function Alert()
    if not S().sound or GetTime() - lastSound < SOUND_GAP then return end
    lastSound = GetTime()
    ns.PlaySound(SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081)
end

local function Changed()
    if ns.RefreshUI then ns.RefreshUI() end
    if ns.RefreshTradePanel then ns.RefreshTradePanel() end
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
            ns.Print("no quick reply set (Settings), so Got you only opens a whisper.")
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
-- Your Mats + tip line, "" when blank (Mats + tip here and in the Recipe sender).
function ns.TradePriceText() return ns.db and strtrim(S().price or "") or "" end
-- Did it go to them in the last 3 seconds (a double-click)? `sent`: it just did.
function ns.TradePriceSoon(name, sent)
    local now, key = GetTime(), "price:" .. name
    if sent then lastAsk[key] = now end
    return lastAsk[key] ~= nil and now - lastAsk[key] < 3
end
local function Ask(name)
    local ask = strtrim(S().ask or "")
    if ask == "" then return end
    local now = GetTime()
    if lastAsk[name] and now - lastAsk[name] < 3 then return end
    lastAsk[name] = now
    Whisper(ask, name)
end

-- "Cru": whispers your Minimum tip line (Settings; Crusader, +4 stats), with the same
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
-- The link is saved when you open your own Enchanting window. What the mats
-- cost for the enchants they asked for goes behind it, when there's a price.
local function AskedCosts(name, room)
    local wants, done = {}, ns.TradeGotten(name) or {}
    for _, r in ipairs(ns.TradeWantsFor(name)) do
        if not done[r] and not (ns.EnchantKnown and ns.EnchantKnown(r) == false) then wants[#wants + 1] = r end
    end
    return ns.EnchantCostList and ns.EnchantCostList(wants, room) or ""
end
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
    Whisper(link .. AskedCosts(name, 255 - #link), name)
end

-- Only ever called from a button or row click. Never stars you in the
-- same click: the invite uses up the click, so the game refuses a marker
-- straight after it. The invite hook below marks the star as wanted and
-- it goes on at your next click in the world.
local function Invite(name)
    ns.API.Invite(name)   -- adds their last name when it's known
end

-- Opens a trade with a buyer. Only ever called from a row or button click.
-- The game needs a unit, so they must be your target or in your group.
-- unit: given when the caller already knows it (TradeClick.lua).
local function TradeWith(name, unit)
    if TradeFrame and TradeFrame:IsShown() then
        ns.Print("you're already in a trade: finish or cancel it first.")
        return
    end
    if ns.API.InCombat() then
        ns.Print("you can't open a trade in combat.")
        return
    end
    unit = unit or ns.API.UnitForName(name)
    if not unit then
        ns.Print("to trade with " .. name .. ", stand next to them, target them, then click Trade.")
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
    if ns.AutoInviteSkip then ns.AutoInviteSkip(name) end
    ns.Print("blocked " .. name .. " from the Board. Undo with /poogey unblock " .. name .. " or in Settings.")
    Changed()
end

local function Unblock(name)
    local blocked = S().blocked
    for n in pairs(blocked) do
        if n:lower() == name:lower() then
            blocked[n] = nil
            if ns.AutoInviteUnskip then ns.AutoInviteUnskip(n) end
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
    local w = type(t) == "table" and type(t.wants) == "table" and t.wants or nil
    if w and ns.EnchantNameNow then
        for i, n in ipairs(w) do w[i] = ns.EnchantNameNow(n) end
    end
    return w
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
-- is spelled ("Zyn Shore" / "ZynShore"). This server also gives other-realm
-- players as just "Name" in places (invites, group events): that matches a
-- "Name Realm" row too when there's exactly one, and the row keeps the
-- fuller name. Returns the request and the key it's under.
local function FindRequest(name, class)
    local reqs = Requests()
    if reqs[name] then return reqs[name], name end
    local want = Squash(name)
    local base = (name:match("^[^%s%-]+") or name):lower()
    local realm = name:find("[%s%-]") ~= nil
    local loose, looseKey, n = nil, nil, 0
    for k, r in pairs(reqs) do
        if type(k) == "string" and type(r) == "table" then
            if Squash(k) == want then return r, k end
            if (k:match("^[^%s%-]+") or k):lower() == base and (not realm or not k:find("[%s%-]"))
                    and not (type(class) == "string" and type(r.class) == "string" and class ~= r.class) then
                loose, looseKey, n = r, k, n + 1
            end
        end
    end
    if n ~= 1 then return nil end   -- two realms, same name: not a match
    if realm then   -- the fuller name wins
        reqs[name], reqs[looseKey] = loose, nil
        loose.name = name
        return loose, name
    end
    return loose, looseKey
end

-- Their Board post (never a "joined your group" row) and its key, however
-- the name is spelled: chat says "Zyn Shore", invites and the group "Zyn-Shore"
-- or just "Zyn" (then only when a single post fits, and not another class).
local function FindPost(name, class)
    if type(name) ~= "string" then return nil end
    if board[name] and not board[name].party then return board[name], name end
    local want, base = Squash(name), (name:match("^[^%s%-]+") or name):lower()
    local realm = name:find("[%s%-]") ~= nil
    local loose, looseKey, n = nil, nil, 0
    for k, p in pairs(board) do
        if not p.party then
            if Squash(k) == want then return p, k end
            if (k:match("^[^%s%-]+") or k):lower() == base and (not realm or not k:find("[%s%-]"))
                    and not (type(class) == "string" and type(p.class) == "string" and class ~= p.class) then
                loose, looseKey, n = p, k, n + 1
            end
        end
    end
    if n == 1 then return loose, looseKey end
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
-- mats) and what the mats cost, saved when you open your Enchanting
-- window. A recipe with no saved link goes as its mats in plain text. With no enchant asked for,
-- or nothing saved yet, it sends your Enchanting link instead. Same
-- double-click guard as the others. Only ever called from a click.
local lastRecipes = {}
local toldNoPrice = {}   -- reasons for a missing price already said this session
local function SendRecipes(name, e, kind)
    if type(name) ~= "string" or name == "" then return end
    local wants = RecipeWants(name, e, kind)
    if #wants == 0 then SendBook(name) return end
    local msg, _, left, noPrice
    if ns.EnchantRecipeMessage then msg, _, left, noPrice = ns.EnchantRecipeMessage(wants) end
    if not msg then
        ns.Print("no recipe links saved yet for " .. RecipeLabels(wants)
            .. ": open your Enchanting window once. Sending your Enchanting link instead.")
        SendBook(name)
        return
    end
    local now = GetTime()
    if lastRecipes[name] and now - lastRecipes[name] < 3 then return end
    lastRecipes[name] = now
    if not Whisper(msg, name) then return end
    if noPrice and not toldNoPrice[noPrice] then
        toldNoPrice[noPrice] = true
        ns.Print("sent " .. name .. " the recipes, but not every mats price: " .. noPrice .. ".")
    end
    if type(left) == "table" and #left > 0 then
        ns.Print("didn't send " .. RecipeLabels(left) .. " to " .. name
            .. " (too long for one whisper, or not saved yet): use Send recipes again, or link it by hand.")
    end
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
    AddAll(Wants((FindPost(name))))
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
-- ever blocks it (Ctrl-click still invites then).
local AUTO_GAP = 60
local INVITE_LINE = "|cffffff00(invited you to a group: declined)|r"
local autoInvitedAt = {}     -- name -> GetTime() of the last auto-invite try
local declinedAt = {}        -- name -> GetTime() of the last decline chat line
local joinAt = {}            -- name -> GetTime() a join request was last noted
local inviteBlocked          -- the game refused an auto-invite this session

-- The Settings switches, including a client block for this session (not
-- whether a Break or the Auto button has them off right now): any
-- auto-invite, auto-decline, blocked, then auto-invite for "inv" whispers
-- and for chat posts (AutoInvite.lua) apart.
function ns.TradeAutoState()
    local s = S()
    local inv = s.autoInvite ~= false and not inviteBlocked
    local posts = s.autoInvitePosts == true and not inviteBlocked
    return inv or posts, s.autoDecline ~= false, inviteBlocked, inv, posts
end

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

ns.TradeIsOwnChar = IsOwnChar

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
            .. "Ctrl-click a name to invite them instead.")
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
    -- Auto-invite is on: a clear buyer counts without a watch word ("LF 15 agi gloves").
    local function Sure() return ns.AutoInvitePostsOn and ns.AutoInvitePostsOn() and ns.BuyerAsk(text) end
    if not word and not Sure() then return end

    if OverRepeatLimit(name) then
        autoHidden[name] = true
        board[name], boardSeen[name] = nil, nil
        Changed()
        return
    end
    local buyers = List("buyers", true)
    if Ignored(plain, buyers) then return end
    if s.requireBuyer and #buyers > 0 and not FindIn(plain, buyers) and not Sure() then return end

    -- You're talking to them (request open, and you whispered them within the
    -- Board's expiry time): their reposts stay on Requests, not the Board.
    -- Counted from your last whisper, so their own reposts can't extend it.
    local open = Requests()[name]
    local said = open and open.status ~= "done" and LastSaid(open)
    if said and time() - said < (tonumber(s.expire) or 15) * 60 then
        local wants = ns.EnchantsIn and ns.EnchantsIn(plain) or nil
        if ns.DemandNote then ns.DemandNote(name, "b", wants) end
        MergeWants(open, ns.TradeKeepAsked(name, wants, plain))
        AddPostLine(open, text)
        board[name], boardSeen[name] = nil, nil
        Changed()
        return
    end

    local isNew = board[name] == nil
    board[name] = {
        name = name, text = text, channel = label, time = time(), word = word or "auto",
        class = ClassFromGUID(guid) or (board[name] and board[name].class),
        wants = ns.TradeKeepAsked(name, (TagsIn(text)), plain),
    }
    -- First, for speed: the invite, if they clearly want an enchant.
    if ns.AutoInvitePost then ns.Safe(ns.AutoInvitePost)(board[name], sender) end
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

-- Taking someone off Requests (Thanks, Remove, Clear done) is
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
            if ns.TradeSkipsClear then ns.TradeSkipsClear(name) end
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

-- Finished with, or taken off Requests, in the last 15 minutes: an old post
-- repeating isn't a new customer (AutoInvite.lua).
function ns.TradeJustDone(name)
    local at = Closed.at[name]
    if at and GetTime() - at < Closed.GAP then return true end
    local req = FindRequest(name)
    return req ~= nil and req.status == "done" and time() - (tonumber(req.doneAt) or 0) < Closed.GAP
end

ns.On("CHAT_MSG_WHISPER", function(_, text, sender, ...)
    if AnySecret(text, sender, (select(10, ...))) then return end
    local name = ShortName(sender)
    if not name then return end
    if not Working() then
        -- Off the clock nothing is added, but an open request you had
        -- answered is waiting on you again.
        local open = FindRequest(name, ClassFromGUID((select(10, ...))))
        if open and open.status == "replied" and not (ns.GroupContact and ns.GroupContact(sender)) then
            open.status = "new"
            Changed()
        end
        return
    end
    -- Someone you whispered from the Group tab: their reply is about the
    -- group, not an enchant (Group.lua handles it, invite included).
    if ns.GroupContact and ns.GroupContact(sender) then return end
    local reqs = Requests()
    local req, key = FindRequest(name, ClassFromGUID((select(10, ...))))   -- "Name" or "Name Realm": the same row
    if req and key then name = key end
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
    MergeWants(req, ns.TradeKeepAsked(name, (TagsIn(text)), text))
    AddLine(req, text, false)
    if AsksInvite(text) then AutoInvite(name, sender, req) end
    Changed()
end)

-- The game can give just the first name; the character's ID gives the full
-- one ("Name-Realm", realm without spaces, as whispers have it) and the
-- class, so they land on the same row as their whispers. `who` back
-- unchanged when the ID can't be read (someone the client hasn't seen yet).
local function FullNameFromGUID(who, guid)
    if type(guid) ~= "string" or guid == "" or not GetPlayerInfoByGUID then return who end
    local ok, _, _, _, _, _, n, realm = pcall(GetPlayerInfoByGUID, guid)
    if ok and type(n) == "string" and n ~= "" and not ns.API.IsSecret(n) and not ns.API.IsSecret(realm) then
        return (type(realm) == "string" and realm ~= "") and (n .. "-" .. realm:gsub("[%s%-]", "")) or n
    end
    return who
end

-- Someone invites you while you're clocked in: they always go on Requests
-- and to the top of Conversations, so you can whisper or invite them
-- yourself. Off a Break and with the switch on, the invite is also turned
-- down for you. On a Break (or switched off) you get the game's normal popup,
-- and a finished customer isn't reopened as a new job (you may be off doing
-- a dungeon). Your own characters (either account) and groups you asked to
-- join from the Group tab are let through untouched. Off the clock, nothing.
local inviteNotedAt = {}   -- name -> GetTime() an invite was last noted
ns.On("PARTY_INVITE_REQUEST", function(_, inviter, ...)
    if not Working() then return end
    if type(inviter) ~= "string" or AnySecret(inviter) then return end
    local short = ShortName(inviter)
    if not short or IsOwnChar(short) or IsOwnChar((short:match("^[^%s%-]+"))) then return end
    -- A group you asked to join from the Group tab: let the invite through.
    if ns.GroupContact and ns.GroupContact(inviter) then return end
    local guid = select(6, ...)   -- inviterGUID (7th argument) where the client gives it
    local class = ClassFromGUID(type(guid) == "string" and guid or nil)
    local name = ShortName(FullNameFromGUID(inviter, guid)) or short
    local decline = not Paused() and S().autoDecline ~= false
    if decline then ns.API.DeclineInvite() end
    local now = GetTime()
    local key = name
    local reqs = Requests()
    local req, found = FindRequest(name, class)   -- "Name" or "Name Realm": the same row
    if req and found then key = found end
    -- Re-invites within a minute: declined again, but noted once.
    if inviteNotedAt[key] and now - inviteNotedAt[key] < AUTO_GAP then return end
    inviteNotedAt[key] = now
    if not req then
        req = { name = key, msgs = {}, status = "new", time = time() }
        reqs[key] = req
        Trim(reqs, MAX_REQUESTS, function(r) return r.status == "done" end)
    end
    req.class = class or req.class or (board[key] and board[key].class)
    if decline then
        ReopenForInvite(req)
        req.invited = time()   -- they reached out: the row offers Ask (AskAfterInvite)
        AddLine(req, INVITE_LINE, false)
    else
        AddLine(req, "|cffffff00(invited you to a group)|r", false)
    end
    if ns.ChatsPing then ns.ChatsPing(key, req.class) end   -- top of Conversations, marked new
    if decline and (not declinedAt[key] or now - declinedAt[key] >= AUTO_GAP) then
        declinedAt[key] = now
        ns.Print("declined a group invite from " .. key .. " (you're working; they're in Conversations).")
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
    -- The game can give just the first name here (see FullNameFromGUID).
    who = FullNameFromGUID(who, guid)
    local name = ShortName(who)
    if not name or name == UnitName("player") or IsOwnChar(name) then return end
    local now = GetTime()
    if joinAt[name] and now - joinAt[name] < AUTO_GAP then return end
    joinAt[name] = now
    local reqs = Requests()
    local req, key = FindRequest(name, ClassFromGUID(guid))   -- "Name" or "Name Realm": the same row
    if req and key then name = key end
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
    -- You whispered them again after taking them off (not the Thanks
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
        local open = FindRequest(name)   -- answered off the clock: not waiting any more
        local answered = open and open.status == "new"
        if answered then open.status = "replied" end
        if post or answered then Changed() end
        return
    end
    local reqs = Requests()
    local req, key = FindRequest(name)   -- "Name" or "Name Realm": the same row
    if req and key then name = key end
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
    ns.API.NoteName(n)   -- the last name, in case the next line drops it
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
    -- The same player as "Name" and "Name Realm" (this server writes both):
    -- the bare row folds into the one with the realm when there's exactly
    -- one. Lines in time order; the newer row's status and tags win.
    for k, r in pairs(reqs) do
        if type(k) == "string" and type(r) == "table" and not k:find("[%s%-]") then
            local into, intoKey, n = nil, nil, 0
            for k2, r2 in pairs(reqs) do
                if k2 ~= k and type(k2) == "string" and type(r2) == "table" and k2:find("[%s%-]")
                        and (k2:match("^[^%s%-]+") or k2):lower() == k:lower()
                        and not (type(r.class) == "string" and type(r2.class) == "string" and r.class ~= r2.class) then
                    into, intoKey, n = r2, k2, n + 1
                end
            end
            if n == 1 then
                local msgs = {}
                for _, src in ipairs({ into.msgs, r.msgs }) do
                    for _, m in ipairs(type(src) == "table" and src or {}) do
                        if type(m) == "table" then msgs[#msgs + 1] = m end
                    end
                end
                table.sort(msgs, function(a, b) return (tonumber(a[1]) or 0) < (tonumber(b[1]) or 0) end)
                while #msgs > MAX_MSGS do table.remove(msgs, 1) end
                into.msgs = msgs
                if (tonumber(r.time) or 0) > (tonumber(into.time) or 0) then
                    into.status, into.time, into.thanked = r.status, r.time, r.thanked
                end
                MergeWants(into, r.wants)
                for _, f in ipairs({ "tradedAt", "enchantedAt", "doneAt", "invited" }) do
                    local a, b = tonumber(into[f]), tonumber(r[f])
                    if b and (not a or b > a) then into[f] = r[f] end
                end
                local trades = (tonumber(into.trades) or 0) + (tonumber(r.trades) or 0)
                if trades > 0 then into.trades = trades end
                for _, f in ipairs({ "given" }) do
                    if type(r[f]) == "table" then
                        into[f] = type(into[f]) == "table" and into[f] or {}
                        for _, g in ipairs(r[f]) do into[f][#into[f] + 1] = g end
                        while #into[f] > MAX_GIVEN do table.remove(into[f], 1) end
                    end
                end
                if type(r.gotten) == "table" then
                    into.gotten = type(into.gotten) == "table" and into.gotten or {}
                    for k3, v3 in pairs(r.gotten) do into.gotten[k3] = v3 end
                end
                into.class = into.class or r.class
                into.name = intoKey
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
            asked = asked or ns.TradeSwapGiven(req, recipe)   -- they changed their mind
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
    if req.status == "done" then ns.TradeSkipsClear(req.name or name) end
    AddLine(req, "|cff00ff00(trade completed" .. note .. ")|r", false)
    Changed()
end)

-- The star raid marker, so customers can find you at the AH.
-- The game doesn't let addon code set markers at all (not even from a
-- click), so the star is set by a hidden secure button that only the
-- game runs: press the key binding, or a macro with
-- /click PoogeyToolsStarButton. When a group forms while you're working,
-- or after you invite someone (Ctrl-click, /invite, right-click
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


-- Party joiners on the Board: while you're clocked in, whoever joins your
-- group goes on Requests with the post they were invited for, or else gets
-- a Board row ("joined your group"), unless they're already on Requests, blocked, or one of your own characters. The row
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
-- Someone who posted what they want and then joined (the Inviter, or your
-- own invite): they go on Requests with that post and its enchants, so
-- their conversation, the group box and the mats helper all know it.
-- A finished customer who posted again since starts over the same way; an open
-- request is left alone. False when they're new and no post of theirs is known.
local function JoinedFromPost(name, class)
    local req = FindRequest(name, class)
    if req and req.status ~= "done" then return true end
    local post, key = FindPost(name, class)
    local text, at = post and post.text, post and post.time
    if not text and ns.ChatsAsk then text, at = ns.ChatsAsk(name, class) end   -- gone from the Board since
    if type(text) ~= "string" then return req ~= nil end
    at = tonumber(at) or time()
    local closed = Closed.at[name]   -- finished with them since that post
    if not req and closed and at <= time() - (GetTime() - closed) then return false end
    if req then
        if at <= (tonumber(req.doneAt) or 0) then return true end   -- the job you already did
        ReopenForInvite(req)
        if type(req.msgs) ~= "table" then req.msgs = {} end
        AddPostLine(req, text)
    else
        local reqs = Requests()
        Trim(reqs, MAX_REQUESTS - 1, function(r) return r.status == "done" end)
        if key and key:find("[%s%-]") and not name:find("[%s%-]") then name = key end   -- the fuller name
        req = { name = name, msgs = { { at, text } }, status = "new", time = time(),
            class = class or (post and post.class) or nil }
        reqs[name] = req
    end
    if ns.ChatsAskUsed then ns.ChatsAskUsed(name, at, text, post and post.channel) end
    MergeWants(req, post and post.wants or ns.TradeKeepAsked(name, (TagsIn(text)), text))
    if key then board[key], boardSeen[key] = nil, nil; boardShiftAt = GetTime() end
    return true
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
            if not known[name] and hosting and not joinSettling and Working() and not (board[name] and board[name].party)
                and not (ns.GroupContact and ns.GroupContact(m.name))
                and not S().blocked[name] and not IsOwnChar(name) then
                if not JoinedFromPost(name, m.class) then
                    board[name] = { name = name, text = "joined your group", channel = "Party",
                        time = time(), word = "joined", class = m.class, party = true }
                    boardSeen[name] = nil
                end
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
        ns.Print("no party heads-up set: add one under Settings.")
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
    local inRaid = ns.API.InRaid()
    local ok, err = pcall(ns.API.SendChat, msg, inRaid and "RAID" or "PARTY")
    if not ok then
        ns.ReportError("party heads-up: " .. tostring(err))
        return false
    end
    readyAt = GetTime()
    return true
end

-- For Conversations' group box (Chats.lua): the heads-up button.
-- ns.TradeReady() -> shown, tooltip; ns.TradeSendReady() posts it (a click).
function ns.TradeReady()
    local last = ""
    if readyAt > 0 then
        local s = math.floor(GetTime() - readyAt)
        last = s < 60 and "\nSent just now." or ("\nLast sent " .. math.floor(s / 60) .. " min ago.")
    end
    return ReadyOffered(), "Post to " .. (ns.API.InRaid() and "raid" or "party") .. " chat right now:\n\""
        .. ReadyMessage() .. "\"" .. last .. "\n(Change it in Settings.)"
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
    ns.Print("your group has " .. n .. " now: press |cff40ff40Heads-up|r in Conversations (Full view) "
        .. "or type /poogey ready to tell them to get their mats ready.")
end
ns.On("GROUP_ROSTER_UPDATE", ReadyRoster)
ns.On("PARTY_MEMBERS_CHANGED", ReadyRoster)
ns.On("RAID_ROSTER_UPDATE", ReadyRoster)

---------------------------------------------------------------------------
-- Summary bits used by the tab button and the floating window
---------------------------------------------------------------------------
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
    new = { "Waiting", 0.25, 1, 0.25, 2, "They're waiting for your answer." },   -- the red "N NEW" is unread lines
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

---------------------------------------------------------------------------
-- Party chat: a copy of your party (and raid) chat for Conversations'
-- Party view, so it isn't lost in the main chat window while you're busy.
-- Memory only: the last 50 lines, emptied by Clear or a /reload. Recorded whether
-- you're working or not. Nothing here ever sends a message by itself.
---------------------------------------------------------------------------
local PARTY_MAX = 50
local partyLog = {}          -- { time, name, class, text, raid, own, tag }
local lastPartySound = 0

-- Party members as the Party panel last drew them: name -> { name, class,
-- level, online }. Right-click menu lookups use it (see Lookup).
local partyByName = {}

local function Hex(r, g, b)
    return string.format("%02x%02x%02x", math.floor(r * 255), math.floor(g * 255), math.floor(b * 255))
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

    if not own then
        local s = S()
        if Working() and s.partySound ~= false and GetTime() - lastPartySound >= SOUND_GAP then
            lastPartySound = GetTime()
            ns.PlaySound(SOUNDKIT and SOUNDKIT.MAP_PING or 3175)
        end
    end
end
for _, ev in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
    "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING" }) do
    ns.On(ev, OnPartyChat)
end

-- The thank-you Thanks sends. Blank means "send nothing".
local function Thanks() return strtrim(S().thanks or "") end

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
    if kind == "board" then
        board[e.name] = nil
        if ns.AutoInviteSkip then ns.AutoInviteSkip(e.name) end
    else
        Requests()[e.name] = nil
        Closed.Note(e.name)
    end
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
    local post = FindPost(name)
    if post and type(post.text) == "string" then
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
    for _, w in ipairs(Wants(post) or {}) do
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
    if ns.ChatsSetCompact and ns.ChatsShown and ns.ChatsShown() then
        ns.ChatsSetCompact(false)
        if ns.ChatsShowTab then ns.ChatsShowTab("recipes") end
    end
    if ns.OpenRecipeBasket then
        GameTooltip:Hide()
        ns.OpenRecipeBasket(name, from and TopWindow(from))
    end
end
end -- do (Recipe sender hooks)

-- `text` (the message buttons): what a click sends, for editing first.
local ACTIONS = {
    -- Trade, in your group or not. (The key is from when this button was
    -- Invite for people outside the group.)
    inv = {
        label = function() return "|cff4dccffTrade|r" end,
        ok = function(e, kind) return kind ~= "party" or e.online end,
        run = function(e) TradeWith(e.name) end,
        tip = function(e)
            if ns.API.InGroupWith(e.name) then
                return "Open a trade with " .. e.name .. " (they must be close by)."
            end
            return "Open a trade with " .. e.name .. ". Stand next to them and target them first."
        end,
    },
    -- Right-click menu only: Ctrl-click a name does the same.
    invite = {
        label = function() return "Invite" end,
        ok = function(e, kind) return kind ~= "party" and not ns.API.InGroupWith(e.name) end,
        run = function(e) Invite(e.name) end,
        tip = function(e) return "Invite " .. e.name .. " to your group. (Ctrl-click their name does the same.)" end,
    },
    -- Ask: your ask message, for vague posts like "LF enchanter" (sending
    -- it moves a Board post onto Requests) and open requests.
    ask = {
        label = function() return "Ask" end,
        ok = function(e, kind)
            return kind ~= "party" and strtrim(S().ask or "") ~= "" and (kind == "board" or e.status ~= "done")
        end,
        run = function(e) Ask(e.name) end,
        text = function() return S().ask end,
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
            local msg = ns.TradePriceText()
            if msg == "" or ns.TradePriceSoon(e.name) then return end
            ns.TradePriceSoon(e.name, true)
            Whisper(msg, e.name)
        end,
        text = function() return S().price end,
        tip = function(e)
            return "Whisper " .. e.name .. " your price right now:\n\"" .. strtrim(S().price or "") .. "\"\n(Change it in Settings.)"
        end,
    },
    -- Cru: your Minimum tip line, for people asking for Crusader.
    cru = {
        label = function() return "|cffffd100Minimum tip|r" end,   -- gold
        ok = function(e, kind)
            return (kind == "board" or (kind == "requests" and e.status ~= "done")) and WantsCrusader(e)
        end,
        run = function(e) SendCrusader(e.name) end,
        text = function() return S().crusader end,
        tip = function(e)
            return "Whisper " .. e.name .. " your minimum tip line (Crusader, +4 stats) right now:\n\""
                .. strtrim(S().crusader or "") .. "\"\n(Change it in Settings.)"
        end,
    },
    gotyou = {
        label = function() return "Got you" end,
        ok = function(e, kind)
            if kind == "party" then return e.online end
            return kind == "board" or e.status ~= "done"
        end,
        run = function(e) GotYou(e.name) end,
        text = function() return S().reply end,
        tip = function(e)
            local reply = strtrim(S().reply or "")
            if reply == "" then
                return "No quick reply set (Settings), so this just starts a whisper to " .. e.name .. " (their name shows in chat to click)."
            end
            return "Whisper " .. e.name .. " right now:\n\"" .. reply .. "\""
        end,
    },
    link = {
        label = function() return "Enchanting link" end,
        ok = function(e, kind) return kind ~= "party" or e.online end,
        run = function(e) SendBook(e.name) end,
        tip = function(e)
            return "Whisper " .. e.name .. " your Enchanting link right now (lets them browse all your recipes)"
                .. (S().sendCost ~= false and ", and what the mats cost for the enchants they asked for (when there's a price)." or ".")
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
            local msg, _, left, noPrice
            if ns.EnchantRecipeMessage then msg, _, left, noPrice = ns.EnchantRecipeMessage(wants) end
            if not msg then
                return "No recipe links saved yet for " .. RecipeLabels(wants)
                    .. ": open your Enchanting window once. Until then this whispers your Enchanting link."
            end
            local tip = "Whisper " .. e.name .. " the recipe links for what they asked for, right now. "
                .. "Clicking a link shows its mats.\nThey'll read: "
                .. msg:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|[hr]", "")
            if noPrice then tip = tip .. "\nNot every price goes along: " .. noPrice .. "." end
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
    -- Reopen: a finished request back onto the open list (sends nothing).
    -- Finishing someone is the Thanks action.
    done = {
        label = function() return "Reopen" end,
        ok = function(e, kind) return kind == "requests" and e.status == "done" end,
        run = function(e) e.status = "replied" end,
        tip = function() return "Move back to the open list (sends nothing)." end,
    },
    block = {
        label = function() return "Block" end,
        ok = function(_, kind) return kind == "board" end,
        run = function(e) Block(e.name) end,
        tip = function(e)
            return "Never show " .. e.name .. "'s posts on the Board again. Undo in Settings."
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
    ok = function(e)
        return ns.API.InGroupWith(e.name) and StaticPopup_Show ~= nil and ns.API.IsGroupLeader() and not ns.API.InCombat()
    end,
    run = function(e) StaticPopup_Show("POOGEYTOOLS_KICK", e.name, nil, e.name) end,
    tip = function(e) return "Kick " .. e.name .. " out of your group (asks you to confirm first)." end,
}

-- The same whisper for anyone, whenever `cru` doesn't apply (their post
-- didn't name Crusader, they already had it, a finished request, a party
-- member). The Minimum tip button in Conversations falls back to this.
ACTIONS.cruAny = {
    label = function() return "|cffffd100Minimum tip|r" end,   -- gold, like cru
    ok = function(e, kind)
        if strtrim(S().crusader or "") == "" then return false end
        if kind == "party" and not e.online then return false end
        return not ACTIONS.cru.ok(e, kind)
    end,
    run = function(e) SendCrusader(e.name) end,
    text = ACTIONS.cru.text,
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
    text = function() return S().tipAsk end,
    tip = function(e)
        return "Whisper " .. e.name .. " a tip reminder right now:\n\"" .. strtrim(S().tipAsk or "") .. "\"\n(Change it in Settings.)"
    end,
}
-- "Location": where to find you, for anyone, any time.
ACTIONS.where = {
    label = function() return "Location" end,
    ok = function(e, kind)
        if strtrim(S().whereMsg or "") == "" then return false end
        return kind ~= "party" or e.online
    end,
    run = function(e)
        local msg = strtrim(S().whereMsg or "")
        local now, key = GetTime(), "where:" .. e.name
        if msg == "" or (lastAsk[key] and now - lastAsk[key] < 3) then return end
        lastAsk[key] = now
        Whisper(msg, e.name)
    end,
    text = function() return S().whereMsg end,
    tip = function(e)
        return "Whisper " .. e.name .. " where to find you right now:\n\"" .. strtrim(S().whereMsg or "") .. "\"\n(Change it in Settings.)"
    end,
}
-- "Missing": which mats they still owe you and how many, for the enchants
-- they asked for (the count is ns.BuyerMissing in TradeMats.lua).
do
    -- The whisper for `name`, or nil and why there's none. Too many mats for
    -- one whisper: the last ones become "and 2 more".
    local function Line(name)
        local tpl = strtrim((tostring(S().missMsg or ""):gsub("|", "")))
        if tpl == "" then return nil, "No Missing message set (Settings > Your messages)." end
        if not ns.BuyerMissing then return nil end
        local list, info = ns.BuyerMissing(name)
        if not list then return nil, info end
        for keep = #list, 1, -1 do
            local parts = {}
            for i = 1, keep do parts[i] = list[i].n .. "x " .. list[i].name end
            local subs = { enchant = table.concat(info, " + "),
                mats = table.concat(parts, ", ") .. (keep < #list and (" and " .. (#list - keep) .. " more") or "") }
            local msg = strtrim((tpl:gsub("{(%a+)}", function(k) return subs[k:lower()] end)))
            if #msg <= 255 then return msg end
        end
        return nil, "Your Missing message is too long (Settings > Your messages)."
    end
    ACTIONS.missing = {
        label = function() return "Missing" end,
        ok = function(e, kind)
            return kind ~= "party" and (kind == "board" or e.status ~= "done") and Line(e.name) ~= nil
        end,
        run = function(e)
            local msg = Line(e.name)
            local now, key = GetTime(), "missing:" .. e.name
            if not msg or (lastAsk[key] and now - lastAsk[key] < 3) then return end
            lastAsk[key] = now
            Whisper(msg, e.name)
        end,
        text = function(e) return (Line(e.name)) end,
        tip = function(e)
            return "Whisper " .. e.name .. " which mats they still owe you, right now:\n\"" .. (Line(e.name) or "")
                .. "\"\nCounts what's in the open trade and what they gave you in the last 3 hours, not your own bags. "
                .. "Mats only you can supply are left out.\n(Change it in Settings.)"
        end,
    }
    -- Why the button is grey.
    function ns.TradeMissingWhy(name)
        local _, why = Line(name)
        return why or "Their request is done."
    end
end
-- The party shout-out for someone you enchanted, with first and last names
-- and the item linked: "Poogey Tools enchanted Bob Smith's [Mallet] with
-- Crusader!".
-- One line in Settings ({me}, {enchant}, {name}, {item}).
-- When: once right after each trade in which you put an enchant on anyone,
-- in your group or not (that trade's enchant; Ledger.lua calls ns.TradeShoutTrade
-- when the trade you accepted goes through; switch in Settings), and from
-- the Shout button (the enchants of the last 3 hours). Party or raid chat
-- only, so nothing goes out while you're not in a group yourself.
do
    local SHOUT_BACK = 3 * 3600
    local shoutAt = {}   -- name -> GetTime() of the last shout-out

    -- Chat can't carry colour codes or a stray "|" (the send fails).
    local function ChatPlain(s)
        return (tostring(s):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", ""))
    end

    local function Enchants(name)
        if not ns.LedgerEnchantsSince then return {}, {} end
        return ns.LedgerEnchantsSince(name, time() - SHOUT_BACK)
    end

    local function Short(n) return (tostring(n):match("^[^%-%s]+")) or tostring(n) end

    -- "First Last" for both. The last name is where other clients have a
    -- realm (ns.RealmIsSurname); there it's just the name.
    local function MyName()
        return ns.CharFullName(ns.CurrentChar()) or "I"
    end
    local function TheirName(name)
        return ns.PlayerFullName(name, Short(name))
    end

    -- An item as chat takes it: its link untouched, or its plain name.
    local function ItemText(item)
        if item:find("^|c.-|Hitem:.-|h%[.+%]|h|r$") then return item end
        if item:find("|H", 1, true) then return ChatPlain(item:match("|h%[(.+)%]|h") or "") end
        return ChatPlain(item)
    end

    -- The line for `name`, the enchant labels in `list` and the `items` they
    -- went on, or nil (blank line, no enchants). Too long for chat: the
    -- items go first ("Bob's items"), then enchants ("+ 2 more"). A link is never cut.
    local function Message(name, list, items)
        if type(name) ~= "string" or type(list) ~= "table" or #list == 0 then return nil end
        local tpl = ChatPlain(strtrim(S().shoutLine or ""))
        if tpl == "" then return nil end
        items = type(items) == "table" and items or {}
        local me, them = ChatPlain(MyName()), ChatPlain(TheirName(name))
        local function Fill(keep, keepItems)
            local parts, links = {}, {}
            for i = 1, keep do parts[i] = ChatPlain(list[i]) end
            for i = 1, keepItems do links[i] = ItemText(items[i]) end
            local what = table.concat(parts, " + ") .. (keep < #list and (" + " .. (#list - keep) .. " more") or "")
            local subs = { me = me, name = them, enchant = what, item = table.concat(links, " + ") }
            local line = tpl
            if subs.item == "" then   -- not known, or no room: "Bob's item"
                line = line:gsub("'s {[iI][tT][eE][mM]}", #list > 1 and "'s items" or "'s item")
            end
            local msg = strtrim((line:gsub("{(%a+)}", function(k) return subs[k:lower()] end)))
            return #msg <= 255 and msg or nil
        end
        -- All the items or none: some of them would read as if every
        -- enchant went on those.
        local whole = Fill(#list, #items) or Fill(#list, 0)
        if whole then return whole end
        for keep = #list - 1, 1, -1 do
            local msg = Fill(keep, 0)
            if msg then return msg end
        end
        return nil   -- the line alone is too long for chat
    end

    local told = false   -- the first shout-out each session says where it's set
    -- The game shows your own line back to you. When it doesn't, it was
    -- blocked without an error: say so, once per session. (Any party or raid
    -- line of yours within 5 seconds counts; it's only a check.)
    local waiting, warned = nil, false
    local function Echo(_, _, sender)
        if not waiting then return end
        if ns.API.IsSecret(sender) or Short(sender) == Short(UnitName("player") or "") then
            waiting.result = "posted"
            waiting = nil
            if not told then
                told = true
                ns.Print("posted your shout-out to " .. (ns.API.InRaid() and "raid" or "party")
                    .. " chat. Change it or switch it off under Settings > Your messages.")
            end
        end
    end
    for _, ev in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER" }) do
        ns.On(ev, Echo)
    end
    local function Watch(log)
        waiting = log
        C_Timer.After(5, ns.Safe(function()
            if waiting ~= log then return end
            waiting = nil
            log.result = "sent, but the game never showed it"
            if warned then return end
            warned = true
            ns.Print("your shout-out didn't show up in chat: the game seems to have blocked it."
                .. (log.auto and " The Shout button in Conversations posts it from a click." or ""))
        end))
    end

    -- Posts it. `log` (optional): its `result` says what happened, for
    -- /poogey tradelog.
    local function Post(name, list, items, log)
        log = log or {}
        if not ns.API.InGroup() then log.result = "not posted: you're not in a party or raid" return false end
        local msg = Message(name, list, items)
        if not msg then log.result = "not posted: the line is blank or too long" return false end
        Watch(log)   -- before sending: the line can come straight back
        local ok, err = pcall(ns.API.SendChat, msg, ns.API.InRaid() and "RAID" or "PARTY")
        if not ok then
            waiting = nil
            log.result = "not posted: " .. tostring(err)
            ns.ReportError("party shout-out: " .. tostring(err))
            return false
        end
        shoutAt[name] = GetTime()
        return true
    end

    local function Preview(name) return Message(name, Enchants(name)) end

    ACTIONS.shout = {
        label = function() return "Party shout-out" end,
        ok = function(e) return ns.API.InGroup() and Preview(e.name) ~= nil end,
        run = function(e)
            local last = shoutAt[e.name]
            if last and GetTime() - last < 3 then return end   -- double-click
            local list, items = Enchants(e.name)
            Post(e.name, list, items)
        end,
        -- It goes to your group, not to them: a /command for the reply box.
        text = function(e)
            local msg = Preview(e.name)
            return msg and ((ns.API.InRaid() and "/ra " or "/p ") .. msg)
        end,
        tip = function(e)
            local msg = Preview(e.name)
            local last = shoutAt[e.name]
            local when = last and ("\nLast posted " .. math.floor((GetTime() - last) / 60) .. " min ago.") or ""
            return "Post to " .. (ns.API.InRaid() and "raid" or "party") .. " chat right now:\n\"" .. (msg or "")
                .. "\"" .. when .. "\n(Change it in Settings.)"
        end,
    }

    -- Ledger.lua: a trade you accepted just went through and you put
    -- `enchant` on `name`'s `item` (its link). One post per trade (a repeat within 3s is
    -- the same trade), only while you're in a group. Never errors.
    -- Returns a table whose `result` says what happened (it can change for a
    -- few seconds, until the line shows up in chat).
    function ns.TradeShoutTrade(name, enchant, item)
        local log = { auto = true }
        local ok, err = pcall(function()
            if S().shoutAuto == false then log.result = "switched off in Settings" return end
            local last = shoutAt[name]
            if last and GetTime() - last < 3 then log.result = "not posted: just posted for them" return end
            log.result = "sent"
            Post(name, { enchant }, { item }, log)
        end)
        if not ok then log.result = "error: " .. tostring(err) end
        return log
    end
end

-- Thanks: the whole finish in one click (or the Thanks key): your
-- thank-you (once per person), marked done, off Requests and into the
-- Archive in Conversations.
ACTIONS.thanks = {
    label = function() return "|cff40ff40Thanks|r" end,   -- green
    ok = function(_, kind) return kind == "requests" end,
    run = function(e)
        local thanks = Thanks()
        if thanks ~= "" and not e.thanked then
            if not Whisper(thanks, e.name) then return end
            e.thanked = true
        end
        MarkDone(e)
        Requests()[e.name] = nil
        Closed.Note(e.name)
    end,
    text = Thanks,
    tip = function(e)
        local thanks = Thanks()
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
-- The buttons above the chat cover the canned whispers (Ask, Got you, Cru,
-- Mats + tip, Tip reminder, Location, Missing), so the menu only lists the rest.
local MENU_ORDER = { "inv", "invite", "recipes", "findRecipe", "link", "thanks", "shout", "done", "block", "remove", "kick" }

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

-- For the Conversations window (Chats.lua). Only ns.* functions here and
-- locals inside the do block: Trade.lua is close to Lua's 200 top-level
-- locals. Chats keeps its own longer log; req.msgs (12 lines) stays the
-- source for the row tooltips and the Recipe sender, untouched by Chats.
do
    -- Actions that need nothing but a name (for someone on neither list).
    local LOOSE = { inv = true, gotyou = true, ask = true, price = true, tip = true, cru = true, cruAny = true, link = true,
        shout = true, where = true, missing = true }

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

    -- The message a click on it would send, to edit first; nil if it has none.
    function ns.TradeActionText(key, name)
        if not ns.TradeAction(key, name) or not ACTIONS[key].text then return nil end
        local text = ACTIONS[key].text((Target(name)))
        text = type(text) == "string" and strtrim(text) or ""
        return text ~= "" and text or nil
    end
    -- You sent them your (edited) thank-you by hand: Thanks won't send another.
    function ns.TradeThanked(name)
        local req = FindRequest(name)
        if req then req.thanked = true end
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

    -- Corrections (EnchantFix.lua, and Change under the trade window).
    -- skips: squashed name -> { no = { [recipe] = true }, yes = the same, old =
    -- { [text] = true } }: what you took off them and what you put on, and
    -- what they had written by then. The same words posted again don't undo
    -- it; new words do. Kept until they're finished, or a /reload.
    local skips = {}
    function ns.TradeKeepAsked(name, names, text)
        local s = type(name) == "string" and skips[Squash(name)]
        if not s or type(text) ~= "string" or not s.old[Plain(text)] then return names end
        local out, have = {}, {}
        for _, n in ipairs(type(names) == "table" and names or {}) do
            if not s.no[n] then out[#out + 1] = n; have[n] = true end
        end
        for n in pairs(s.yes) do if not have[n] then out[#out + 1] = n end end
        return out
    end
    function ns.TradeSkipsClear(name)
        if type(name) == "string" then skips[Squash(name)] = nil end
    end
    local function Skip(names, wrong, right, req, post)
        for _, name in pairs(names) do
            local key = Squash(name)
            local s = skips[key] or { no = {}, yes = {}, old = {} }
            skips[key] = s
            if wrong then s.no[wrong], s.yes[wrong] = true, nil end
            if right then s.no[right], s.yes[right] = nil, true end
            for _, m in ipairs(req and type(req.msgs) == "table" and req.msgs or {}) do
                if type(m) == "table" and not m[3] and type(m[2]) == "string" then s.old[Plain(m[2])] = true end
            end
            if post and type(post.text) == "string" then s.old[Plain(post.text)] = true end
        end
    end

    -- They want `right`, not `wrong` (either can be nil: something missed, or
    -- something they never asked for). trading: you're trading with them now,
    -- so it's what they want next, whoever they are: someone on neither list
    -- goes on Requests. Sends nothing, invites no one. True if it changed
    -- something, else false and why (nil: nothing to change).
    function ns.TradeFixWant(name, wrong, right, trading)
        if type(name) ~= "string" or name == "" or not ns.db or wrong == right then return false end
        local req, reqKey = FindRequest(name)
        local post, postKey = FindPost(name)
        if not req and not post then
            if not trading or not right or IsOwnChar(name) then return false end
            local reqs = Requests()
            Trim(reqs, MAX_REQUESTS - 1, function(r) return r.status == "done" end)
            req = { name = name, msgs = {}, status = "replied", time = time() }
            reqs[name], reqKey = req, name
        end
        local changed, full = false, false
        local function Fix(src, add)
            local wants, had, have = Wants(src) or {}, false, false
            for i = #wants, 1, -1 do
                if wants[i] == wrong then
                    had = true
                    if right then wants[i] = right else table.remove(wants, i) end
                    changed = true
                end
            end
            for i = #wants, 1, -1 do   -- never the same one twice
                if wants[i] == right then
                    if have then table.remove(wants, i) end
                    have = true
                end
            end
            if right and not have and (add or had) then
                if #wants < (ns.TradeMaxWants or 6) then wants[#wants + 1] = right; changed = true else full = true end
            end
            src.wants = wants
        end
        -- Something new to add: on their request, else on their post. One
        -- that stood in for a tag they no longer have isn't added.
        local add = wrong == nil or trading
        if req then Fix(req, add) end
        if post then Fix(post, add and not req) end
        if req and trading and right then
            -- What they want now isn't done already, whatever they had before.
            for r in pairs(Gotten(req) or {}) do
                if r == wrong or SlotOfRecipe(r) == SlotOfRecipe(right) then req.gotten[r] = nil end
            end
            if req.status == "done" then req.status, req.doneAt = "replied", nil end
        end
        Skip({ name, reqKey, postKey }, wrong, right, req, post)
        if post and ns.BuyerAsk then post.ask, post.askWhy = ns.BuyerAsk(post.text) end   -- the row's tooltip only
        Changed()
        return changed, full and "they already have the most enchants a request can hold: take one off first" or nil
    end

    -- You cast `recipe` on their item, and they hadn't asked for it: it takes
    -- the place of what they still wanted on that kind of item. False if
    -- there was nothing like that.
    function ns.TradeSwapGiven(req, recipe)
        if not (ns.TradeGivenEnchant and select(3, ns.TradeGivenEnchant())) then return false end   -- only a guess
        local slot, pick = SlotOfRecipe(recipe), nil
        for _, w in ipairs((StillWanted(req))) do
            local s = SlotOfRecipe(w)
            if s == slot then pick = w; break end
            if not pick and s:find("Weapon", 1, true) and slot:find("Weapon", 1, true) then pick = w end
        end
        if not pick or type(req.name) ~= "string" then return false end
        return ns.TradeFixWant(req.name, pick, recipe)
    end

    -- Their Board post: text, channel, time (nil if none).
    function ns.TradeBoardPost(name)
        local p = FindPost(name)
        if not p or type(p.text) ~= "string" then return nil end
        return p.text, p.channel, p.time
    end

    -- Open requests: { name, time, class }.
    function ns.TradeOpenRequests()
        local out = {}
        if not ns.db then return out end
        MergeTradeDupes()   -- one row per player, however the name came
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
    -- Conversations' Clear button. Emptied in place: the recorder shares it.
    function ns.TradePartyClear() wipe(partyLog) end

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
                    class = p.class, party = p.party, unseen = not boardSeen[name],
                    ask = p.ask, askWhy = p.askWhy, invited = ns.AutoInvitedAt and ns.AutoInvitedAt(name) and true or nil }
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
            if ns.AutoInviteSkip then ns.AutoInviteSkip(name) end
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

-- The right-click menu: built once, filled per click with the actions that
-- apply. Closes on a pick, a click anywhere else, Escape, or when the
-- Trade panel hides. Not a Blizzard dropdown (those differ between
-- clients and can taint).
local MENU_W, MENU_ITEM_H = 170, 20
local function HideMenu() if menu then menu:Hide() end end
ns.TradeMenuHide = HideMenu   -- Conversations closing (Chats.lua)

local function BuildMenu()
    menu = CreateFrame("Frame", nil, UIParent)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:SetFrameLevel(20)
    menu:SetClampedToScreen(true)
    menu:EnableMouse(true)
    menu:Hide()
    local edge = menu:CreateTexture(nil, "BACKGROUND", nil, -1)
    edge:SetTexture("Interface\\Buttons\\WHITE8x8")
    edge:SetVertexColor(ns.Skin.Color("popEdge"))
    edge:SetAllPoints()
    local bg = menu:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    bg:SetVertexColor(ns.Skin.Color("control"))
    bg:SetPoint("TOPLEFT", 1, -1)
    bg:SetPoint("BOTTOMRIGHT", -1, 1)

    menu.title = menu:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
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
    return false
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
function ns.TradeWithPlayer(name, unit)
    if type(name) == "string" and name ~= "" then TradeWith(name, unit) end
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

-- Bits of the Settings page (Settings.lua) that need this file's locals.
function ns.TradeDefaultWords()
    local s = S()
    s.words, s.buyers, s.ignore = DEFAULT_WORDS, DEFAULT_BUYERS, DEFAULT_IGNORE
end
-- Players hidden by the repeat-poster filter this session, sorted.
function ns.TradeHiddenPosters() return SortedKeys(autoHidden) end
function ns.TradeUnhidePosters()
    wipe(autoHidden); wipe(postLog)
    Changed()
end
function ns.TradeBlockedText() return table.concat(SortedKeys(S().blocked), ", ") end
function ns.TradeSetBlockedText(v)
    -- A name already on the list keeps its exact spelling ("Bob-Shore");
    -- a new one only gets its first letter capitalised.
    local old, blocked = {}, {}
    for name in pairs(type(S().blocked) == "table" and S().blocked or {}) do
        if type(name) == "string" then old[name:lower()] = name end
    end
    for part in tostring(v or ""):gmatch("[^,]+") do
        part = strtrim(part)
        if part ~= "" then
            blocked[old[part:lower()] or (part:sub(1, 1):upper() .. part:sub(2))] = true
        end
    end
    S().blocked = blocked
end

-- Conversations (Chats.lua) is the trade window: the enchant popup
-- (TradeMats.lua) sits beside it.
function ns.TradeWorkWindow()
    return ns.ChatsFrame and ns.ChatsFrame() or nil
end

local function ToggleWork()
    ns.GphToggle()
    if Working() and ns.ShowChats then ns.ShowChats() end
end

-- Opens Conversations (used by /poogey trade and the floating window).
function ns.ShowTrade()
    if ns.ShowChats then ns.ShowChats() end
end

-- Clocking out (any way: button, /poogey out, work, gph, the floating
-- window's X) closes Conversations.
function ns.TradeClockedOut()
    if ns.HideChats then ns.HideChats() end
end

-- Opens the Settings page in the main window, in front of Conversations.
-- `page` (optional): the section to show, like "messages".
function ns.ShowTradeSettings(page)
    if page and ns.ShowSettingsPage then ns.ShowSettingsPage(page) end
    if ns.ShowTab then ns.ShowTab("settings") end
    local main = _G.PoogeyToolsFrame
    if main and main.Raise and main:IsShown() then main:Raise() end
end

-- Logging in mid-session: bring the trade window back.
ns.On("PLAYER_LOGIN", function()
    C_Timer.After(2, ns.Safe(function()
        if Working() and ns.ShowChats then ns.ShowChats() end
    end))
end)

-- For the chat line when you take a break or come back (GoldPerHour.lua):
-- what else that switches, counting only the auto switches that are on.
-- nil if none.
function ns.TradePauseNote(paused)
    if not ns.db then return nil end
    local invite, decline = ns.TradeAutoState()
    if not decline and not invite then return nil end
    if ns.GphAutoOff and ns.GphAutoOff() then
        return "auto-invite and auto-decline stay off until you click Auto off in Conversations"
    end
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
    return (st.running and "|cff00ff00working|r " or "|cffffd100on break|r ")
        .. (ns.GphAutoOff and ns.GphAutoOff() and "|cffff9955auto off|r " or "") .. st.elapsed
        .. "  |cff888888-|r  net " .. st.net .. "  |cff888888-|r  "
        .. (st.perHour and (st.perHour .. " / hour") or "|cffaaaaaarate after 1 minute|r")
end

-- Still called all over when trade data changes. The panel it redrew is
-- gone; Conversations redraws itself (Chats.lua), so this does nothing.
function ns.RefreshTradePanel() end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
ns.AddCommand("work", "clock in or out (same as the Clock in button)", function()
    ToggleWork()
end)
-- Conversations (Chats.lua) is the work window now: /poogey in opens it.
ns.AddCommand("in", "clock in and open Conversations, your trade window", function()
    if ns.GphActive() then
        if ns.GphPaused() then ns.GphPause() else ns.Print("already clocked in.") end   -- on break: back to work
    else
        ns.GphStart()
    end
    if ns.ShowChats then ns.ShowChats() else ns.ShowTrade() end
end)
ns.AddCommand("out", "clock out and close Conversations", function()
    if ns.GphActive() then
        ns.GphStop()   -- closes Conversations too (ns.TradeClockedOut)
    else
        ns.Print("not clocked in.")
        ns.TradeClockedOut()
    end
    if ns.HideChats then ns.HideChats() end
end)
-- Always brings it up (never closes it): from the bar, or from behind
-- another window. /ptrade does the same without a subcommand.
local function TradeCommand(arg)
    arg = strtrim(arg or "")
    ns.ShowTrade()
    if arg ~= "" and ns.OpenConversationTyped then ns.OpenConversationTyped(arg) end
end
ns.AddCommand("trade", "[name] bring up Conversations, your trade window (on a player, if you name one); /ptrade does the same", TradeCommand)
SLASH_POOGEYTOOLSTRADE1 = "/ptrade"
SlashCmdList["POOGEYTOOLSTRADE"] = function(msg)
    local ok, err, stack = ns.Call(TradeCommand, msg)
    if not ok then ns.ReportError(err, stack) end
end
ns.AddCommand("ready", "post your party heads-up (get your mats ready) to party chat", function()
    if SendReady() then ns.Print("heads-up sent to your group.") end
end)
ns.AddCommand("cru", "[name] whisper your minimum tip line for Crusader and +4 stats (no name: your target)", function(arg)
    local msg = strtrim(S().crusader or "")
    if msg == "" then
        ns.Print("no Minimum tip message set: add one under Settings.")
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
    if SendCrusader(name) then ns.Print("sent your minimum tip line to " .. name .. ".") end
end)
ns.AddCommand("recipe", "[name] open Conversations on a player (or your target), with the Recipe sender", function(arg)
    if ns.ChatsSetCompact then ns.ChatsSetCompact(false) end
    if ns.ChatsShowTab then ns.ChatsShowTab("recipes") end
    local name = strtrim(arg or "")
    if name == "" and UnitExists and UnitExists("target") and UnitIsPlayer("target")
        and not UnitIsUnit("target", "player") then
        local n, realm = UnitName("target")
        if n then name = (realm and realm ~= "") and (n .. "-" .. realm) or n end
    end
    if name == "" then
        -- No name and no player targeted: just open it as you left it.
        ns.ShowTrade()   -- the Recipe sender is built into Conversations
        return
    end
    -- Conversations on them, with the Recipe sender built in.
    if ns.OpenConversation and ns.OpenConversation(name) then return end
    OpenRecipePicker(name)
end)
ns.AddCommand("block", "<name> hide a player from the Board (no name: list)", function(arg)
    arg = strtrim(arg or "")
    if arg == "" then
        local list = SortedKeys(S().blocked)
        ns.Print(#list == 0 and "nobody is blocked." or ("blocked: " .. table.concat(list, ", ")))
        return
    end
    Block(arg:sub(1, 1):upper() .. arg:sub(2):lower())
end)
ns.AddCommand("unblock", "<name> show a blocked player on the Board again", function(arg)
    arg = strtrim(arg or "")
    if arg == "" then ns.Print("usage: /poogey unblock Name") return end
    Unblock(arg)
end)
