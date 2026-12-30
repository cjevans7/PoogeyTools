-- PoogeyTools: Recipe sender
-- Gathers every recipe a buyer asked for, then whispers their links.
--   * Opens from a Board/Requests row or party member (the
--     Recipe icon's right-click, the row menu's "Pick recipes to send...")
--     and /poogey recipe. It sits under the window you opened it from (above
--     it only when there's no room), never beside it, so it doesn't cover
--     your Enchanting book.
--   * Shows what they wrote, and starts filled with the enchants the addon
--     spotted in it. Click a recipe to take it out; search (names or
--     numbers, "+9 bracer") or Shift-click a recipe in your Enchanting book
--     to add one.
--   * Ctrl-click a recipe (a match or one in the basket) sends just that one
--     right away. Mats + tip whispers your price line. Neither changes who
--     it's for, your search or the basket.
--   * Send whispers ONE message per click, packed with as many links as fit
--     (255 characters); the button then says how many are left.
--   * When you added a recipe by searching for words the buyer used ("+10
--     bracers"), Send remembers those words for that recipe, so next time
--     it's spotted by itself (TradeAds.lua, /poogey aliases).
--   * It's also the Recipe sender (the Recipes button on the Trade
--     toolbar): stack recipes first, then pick who gets them in "To:" (from
--     Requests, the Board and your party, or any typed name), or right-click
--     someone's row. Changing who it's for keeps the recipes you added by
--     hand, swaps the last person's guesses for the new person's, and
--     clears the "sent" marks, so a half-sent stack can go to the next
--     buyer (a fully sent basket has already emptied itself).
--   * Shows what each recipe's mats cost to buy, and the whole basket's
--     (ns.EnchantCost, TradeMats.lua). The price goes in the message too,
--     unless that's switched off in Settings > Your messages.
--   * Right-click a recipe with mats that bind to you to change your price
--     for them (My BoP prices, BopPrices.lua).
-- Nothing is sent except from your click or Enter.

local _, ns = ...

local W = 300                    -- wide; the height follows what it shows (Layout)
local PAD = 8
local MAX_ITEMS = 10            -- recipes in the basket (2 columns x 5)
local RESULT_ROWS, ROW_H = 6, 18
local CLEAR_W, PRICE_W = 48, 78  -- the buttons beside the basket's header
local SEND_GUARD = 1.5          -- seconds between two sends (double-click)

local f                         -- the window, made on first use
local Place                     -- where it sits (defined below Build)
local host                      -- set while it sits inside the Conversations window (Chats.lua)
local Layout                    -- stacks the parts and sizes the window (in Build)
local items = {}                -- { r = recipe, guess = true|nil, query = "..."|nil, sent = true|nil }
local target, plain = nil, ""   -- who it's for; their words, lowercased
local PARTY_T = "\001party"         -- target: your party (or raid) chat, not a whisper
local saidLines = {}
local missingAsks = {}     -- { name, source }: what they ask for that this character doesn't have
local toldMissing = {}     -- "person|recipe" -> true: said in chat once this session
local armed = false             -- Enter on an empty box may send (you changed the basket)
local lastSend = 0
local picking = false           -- the result rows list people (the "To:" box is in use)
local lastTo, lastSent = nil, {}  -- who the last full send went to, and what (not re-guessed)

local function Label(r) return ns.EnchantLabel and ns.EnchantLabel(r) or r end
local function Short(name)
    if name == PARTY_T then return "your party" end
    return name:match("^[^%-]+") or name
end
-- What To: shows for the current target.
local function ToText() return target == PARTY_T and "Party" or target or "" end

-- Message text as it reads in chat: colour and link codes out.
local function Visible(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|[hr]", ""))
end

local function Has(r)
    for _, it in ipairs(items) do if it.r == r then return it end end
end

-- Mats prices, short to fit a basket row, with coloured coins.
local COIN = { g = "|cffffd700g|r", s = "|cffc7c7cfs|r", c = "|cffeda55fc|r" }
local function Coins(c)
    return (ns.ShortMoney(c):gsub("[gsc]", COIN))
end

-- A cost as shown: "+" when it could be more (a mat has no price, or is
-- far cheaper than usual right now); nil when none has.
local function CostText(cost)
    if not cost then return nil end
    if cost.total <= 0 then   -- all of it your own mats, given away
        return #cost.lines > 0 and cost.missing == 0 and cost.unknown == 0 and "free" or nil
    end
    return Coins(cost.total) .. ((cost.missing > 0 or cost.unknown > 0 or cost.atLeast) and "+" or "")
end

local function CostOf(recipes)
    return ns.EnchantCost and #recipes > 0 and ns.EnchantCost(recipes) or nil
end

-- Right-click on a recipe: your price for its mats that bind to you, if it
-- has any. True when the click was a right-click, whatever it did.
local function BopClick(button, r, from)
    if button ~= "RightButton" then return false end
    local cost = r and CostOf({ r })
    if cost and cost.own and ns.ToggleBopPrices then ns.ToggleBopPrices(from, r) end
    return true
end
local function BopTip(r)
    local cost = CostOf({ r })
    return cost and cost.own and "\nRight-click to change your BoP price for it." or ""
end

local function AllRecipes()
    local out = {}
    for i, it in ipairs(items) do out[i] = it.r end
    return out
end

-- The tooltip's lines for a cost: every mat, then where the prices are from.
local function CostLines(cost)
    if not cost then return "" end
    if #cost.lines == 0 then
        return "\n|cff999999Mats not known yet: open your Enchanting window once.|r"
    end
    local t = "\n\n|cffffd100Mats:|r " .. (CostText(cost) or "|cff999999no price|r")
    local noScan = false   -- a mat you'd buy has no price
    for _, l in ipairs(cost.lines) do
        if not l.cost and not l.bop then noScan = true end
        t = t .. "\n  " .. l.n .. "x " .. l.name .. "  "
            .. (l.cost and Coins(l.cost) or l.bop and "|cff999999yours, binds to you|r" or "|cffff9933no price|r")
            .. (l.from == "vendor" and " |cff999999(vendor)|r" or "")
            .. (l.listed and (" |cffff9933(only " .. l.listed .. " for sale)|r") or "")
    end
    if cost.own and (cost.own > 0 or #cost.unset == 0) then
        t = t .. "\n  What you ask for yours  " .. (cost.own > 0 and Coins(cost.own) or "free")
    end
    for _, r in ipairs(cost.unset) do
        t = t .. "\n|cffff9933No BoP price set for " .. Label(r) .. ".|r"
    end
    if cost.unknown > 0 then
        t = t .. "\n|cffff9933" .. cost.unknown .. " more with mats not known yet: open your Enchanting window once.|r"
    end
    if cost.auc then
        local old = cost.days and cost.days > ns.COST_MAX_DAYS
        t = t .. "\n" .. (old and "|cffff9933" or "|cff999999") .. "Prices: Auctionator, "
            .. (not cost.days and "your last scan" or cost.days < 1 and "scanned today"
                or ("scanned " .. math.floor(cost.days) .. (cost.days < 2 and " day ago" or " days ago")))
            .. (old and " (old: scan again)" or "") .. "|r"
    end
    if cost.atLeast then
        t = t .. "\n|cffff9933One of these is far cheaper than usual right now: more than one will likely cost more.|r"
    end
    if cost.total <= 0 and noScan then
        t = t .. "\n|cff999999Prices need the Auctionator addon and an auction house scan.|r"
    end
    return t .. "\n|cff999999Doesn't count mats in your bags or theirs.|r"
end

local function Unsent()
    local out = {}
    for _, it in ipairs(items) do if not it.sent then out[#out + 1] = it.r end end
    return out
end

local function SetStatus(text, r, g, b)
    f.status:SetText(text or "")
    f.status:SetTextColor(r or 1, g or 1, b or 1)
    if Layout then Layout() end
end

local Draw   -- below

-- Remembered between sessions, in the Trade settings:
--   senderPos   = { x, y } where you dragged it (its top-left corner from
--                 the bottom-left of the screen); nil = under the window
--   senderDock  = { frame, x, y } docked to that profession window (moves
--                 with it while it's open; see DockTarget)
--   senderStack = { recipe, ... } the recipes you added yourself (never
--                 the guesses, never who it's for)
local function Settings()
    return ns.TradeSettings and ns.db and ns.TradeSettings() or nil
end

local stackLoaded = false
local function LoadStack()
    if stackLoaded then return end
    local s = Settings()
    if not s then return end
    stackLoaded = true
    if type(s.senderStack) ~= "table" then return end
    for _, r in ipairs(s.senderStack) do
        if type(r) == "string" and r:find("^Enchant ") and not Has(r) and #items < MAX_ITEMS then
            items[#items + 1] = { r = r }
        end
    end
end

local function SaveStack()
    local s = Settings()
    if not stackLoaded or not s then return end
    local list = {}
    for _, it in ipairs(items) do
        if not it.guess then list[#list + 1] = it.r end
    end
    s.senderStack = list
end

---------------------------------------------------------------------------
-- Basket contents
---------------------------------------------------------------------------
local function Add(r, query)
    if type(r) ~= "string" then return end
    local it = Has(r)
    if it then
        -- Added by hand now: it stays when the recipient changes.
        it.guess = nil
        if query and query ~= "" then it.query = query end
        if it.sent then it.sent = nil; armed = true end
        Draw()
        SetStatus(Label(r) .. " is already in the basket.", 0.8, 0.8, 0.8)
        return
    end
    if #items >= MAX_ITEMS then
        SetStatus("The basket is full (" .. MAX_ITEMS .. "): send these first, or take one out.", 1, 0.44, 0.44)
        return
    end
    items[#items + 1] = { r = r, query = query }
    armed = true
    SetStatus("Added " .. Label(r) .. ".", 0.25, 1, 0.25)
    Draw()
end

local function Remove(i)
    local it = items[i]
    if not it then return end
    table.remove(items, i)
    armed = true
    local msg = "Took out " .. Label(it.r) .. "."
    -- A wrong guess: forget any learned name that caused it.
    if it.guess and ns.RecipeAliasForget then
        local n = ns.RecipeAliasForget(it.r, plain)
        if n > 0 then msg = msg .. " Forgot " .. n .. " learned name" .. (n > 1 and "s" or "") .. " for it." end
    end
    SetStatus(msg, 0.8, 0.8, 0.8)
    Draw()
end

-- Words from your search that the buyer also used, saved as a name for
-- that recipe ("+10 bracers"). Returns the saved name, or nil.
local FILLER = { to = true, ["for"] = true, on = true, the = true, a = true, an = true, of = true, ["in"] = true }
local function Learn(it)
    if it.guess or type(it.query) ~= "string" or not ns.RecipeAliasAdd or plain == "" then return nil end
    local words = {}
    for w in it.query:lower():gmatch("%S+") do
        if not FILLER[w] then
            if not plain:find(ns.TradeWordPattern(w)) then return nil end
            words[#words + 1] = w
        end
    end
    -- Already spotted from their words: nothing to learn.
    if ns.EnchantsIn then
        for _, r in ipairs(ns.EnchantsIn(plain)) do if r == it.r then return nil end end
    end
    local key = table.concat(words, " ")
    if ns.RecipeAliasAdd(key, it.r) then return key end
end

-- Sends `msg` to who it's for: a whisper, or your group's chat (raid chat
-- in a raid). True if it went out, else it says why on the status line.
-- Only ever called from a click or Enter.
local function Deliver(msg)
    if target == PARTY_T then
        if not ns.API.InGroup() then
            SetStatus("You're not in a group: pick someone to whisper in To:.", 1, 0.44, 0.44)
            return false
        end
        if not pcall(ns.API.SendChat, msg, ns.API.InRaid() and "RAID" or "PARTY") then
            SetStatus("Couldn't send that to your party.", 1, 0.44, 0.44)
            return false
        end
        return true
    end
    if ns.TradeWhisper and ns.TradeWhisper(msg, target) then return true end
    SetStatus("Couldn't send that whisper (see chat).", 1, 0.44, 0.44)
    return false
end

-- Is it clear who it's for? Not while To: holds a name you haven't picked
-- yet: that would go to the person before.
local function HasTarget()
    if picking and strtrim(f.to:GetText() or "") ~= ToText() then
        SetStatus("Pick who it's for first: Enter in To: takes the top name.", 1, 0.44, 0.44)
        return false
    end
    if target then return true end
    SetStatus("Nothing sent: pick who it's for in To: first."
        .. (lastTo and " (Send empties To: once everything went out.)" or ""), 1, 0.44, 0.44)
    return false
end

local SendOne, SendPrice
do
local AGAIN = 3        -- seconds before the same thing goes to the same person again
local ANY = 0.5        -- and between any two (a double-click that lands on another row)
local sentAt, lastAny = {}, 0

-- A double-click? Quiet when `what` itself just went to who it's for;
-- otherwise the status line says it didn't go out.
local function TooSoon(what, label)
    local now, at = GetTime(), sentAt[target .. "|" .. what]
    if at and now - at < AGAIN then return true end
    if now - lastAny >= ANY then return false end
    SetStatus("Too quick: " .. label .. " wasn't sent. Click it again.", 1, 0.6, 0.2)
    return true
end
local function Mark(what)
    lastAny = GetTime()
    sentAt[target .. "|" .. what] = lastAny
end

-- Ctrl-click on a recipe: sends just that one now. Who it's for, the search,
-- the list and the basket all stay as they are, for the next one.
-- `query`: your search, when this was its only match (see Learn).
function SendOne(r, query)
    if not HasTarget() then return end
    if TooSoon(r, Label(r)) then return end
    local msg, noPrice, _
    if ns.EnchantRecipeMessage then msg, _, _, noPrice = ns.EnchantRecipeMessage({ r }) end
    if not msg then
        SetStatus("Nothing saved for " .. Label(r) .. ": open your Enchanting window once.", 1, 0.44, 0.44)
        return
    end
    if not Deliver(msg) then return end
    Mark(r)
    if target ~= PARTY_T and ns.LedgerRecipes then ns.LedgerRecipes(target, { Label(r) }) end
    local text = "Sent " .. Label(r) .. " to " .. Short(target) .. "."
    local it = Has(r)
    if it and not it.sent then text = text .. " It's still in the basket." end
    if noPrice then text = text .. " No mats price went along: " .. noPrice .. "." end
    local key = query and Learn({ r = r, query = query })
    if key then text = text .. "\nLearned \"" .. key .. "\" = " .. Label(r) .. "." end
    SetStatus(text, 0.25, 1, 0.25)
end

-- The Mats + tip button: your price line, to who it's for. Changes nothing else.
function SendPrice()
    if not HasTarget() then return end
    local msg = ns.TradePriceText and ns.TradePriceText() or ""
    if msg == "" then
        SetStatus("Your Mats + tip line is empty: write one in Settings > Your messages.", 1, 0.44, 0.44)
        return
    end
    -- The same line may just have gone out from the button over the reply box.
    if target ~= PARTY_T and ns.TradePriceSoon and ns.TradePriceSoon(target) then return end
    if TooSoon("price", "your Mats + tip line") then return end
    if not Deliver(msg) then return end
    Mark("price")
    if target ~= PARTY_T and ns.TradePriceSoon then ns.TradePriceSoon(target, true) end
    SetStatus("Sent your Mats + tip line to " .. Short(target) .. ".", 0.25, 1, 0.25)
end
end -- do (Ctrl-click and Mats + tip)

local function Send()
    if not target then
        SetStatus("Pick who gets them first: type a name in To:, or right-click their row > Pick recipes to send...", 1, 0.44, 0.44)
        return
    end
    local now = GetTime()
    if now - lastSend < SEND_GUARD then return end
    local names = Unsent()
    if #names == 0 then
        SetStatus("Nothing left to send.", 0.8, 0.8, 0.8)
        return
    end
    local msg, sent, noPrice, _
    if ns.EnchantRecipeMessage then msg, sent, _, noPrice = ns.EnchantRecipeMessage(names) end
    if not msg then
        local labels = {}
        for _, r in ipairs(names) do labels[#labels + 1] = Label(r) end
        SetStatus("Nothing saved for " .. table.concat(labels, ", ") .. ": open your Enchanting window once.",
            1, 0.44, 0.44)
        return
    end
    lastSend = now
    if not Deliver(msg) then return end
    local labels, learned = {}, {}
    for _, r in ipairs(sent or {}) do
        local it = Has(r)
        if it then
            it.sent = true
            local key = Learn(it)
            if key then learned[#learned + 1] = "\"" .. key .. "\" = " .. Label(r) end
        end
        labels[#labels + 1] = Label(r)
    end
    -- After a send, Enter on an empty box does nothing until you change
    -- the basket again (a stray Enter mustn't send the rest).
    armed = false
    if target ~= PARTY_T and ns.LedgerRecipes then ns.LedgerRecipes(target, labels) end
    local text = "Sent " .. table.concat(labels, ", ") .. " to " .. Short(target) .. "."
    local rest = Unsent()
    if #rest > 0 then
        local canMore = ns.EnchantRecipeMessage and ns.EnchantRecipeMessage(rest)
        text = text .. (canMore and (" " .. #rest .. " left: click Send next.")
            or (" " .. #rest .. " not saved (open Enchanting once)."))
    end
    -- All of it went out: the basket empties itself, ready for the next
    -- buyer (it stays while some are left to send).
    if #rest == 0 then
        -- Picking them again won't put back what they just got.
        lastTo, lastSent = target, {}
        local cost = CostText(CostOf(AllRecipes()))
        if cost then text = text .. " Mats" .. (#items > 1 and (" for all " .. #items) or "") .. ": " .. cost .. "." end
        for _, it in ipairs(items) do lastSent[it.r] = true end
        items = {}
        -- ...and forgets who it was for: To: is empty for the next one.
        target, plain, saidLines, missingAsks = nil, "", {}, {}
        text = text .. " Basket and To: cleared."
    end
    if noPrice then text = text .. " Not every price went along: " .. noPrice .. "." end
    if #learned > 0 then text = text .. "\nLearned " .. table.concat(learned, ", ") .. "." end
    SetStatus(text, 0.25, 1, 0.25)
    Draw()
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
-- How many matches it lists. Inside Conversations it stays put and hangs
-- below the window while a list is open, so low on the screen it's fewer.
local function MaxRows()
    local top = host and f:GetTop()
    if not top then return RESULT_ROWS end
    return math.max(2, math.min(RESULT_ROWS, math.floor((top - 190 - math.ceil(#items / 2) * 20) / ROW_H)))
end

-- People for the "To:" list matching what's typed (any part of the name,
-- any case), exact matches first; the last row is always the typed name
-- as-is, for someone who isn't on your lists.
local function People(typed)
    local list = ns.TradePeople and ns.TradePeople() or {}
    local low, maxRows = typed:lower(), MaxRows()
    local exact, rest = {}, {}
    for _, p in ipairs(list) do
        local n = p.name:lower()
        if low == "" or n:find(low, 1, true) then
            if n == low or Short(p.name):lower() == low then exact[#exact + 1] = p else rest[#rest + 1] = p end
        end
    end
    for _, p in ipairs(rest) do exact[#exact + 1] = p end
    -- Your party's chat: last while nothing is typed, first once you type
    -- "part", "party" or "raid" (so a few letters of a name like Ragnar
    -- never picks it).
    if ns.API.InGroup() then
        local row = { name = PARTY_T, party = true }
        if (#low >= 4 and ("party"):sub(1, #low) == low) or low == "raid" then
            table.insert(exact, 1, row)
            low = PARTY_T   -- no "as typed" row for it
        elseif low == "" then
            table.insert(exact, math.min(#exact + 1, maxRows), row)
        end
    end
    local out = {}
    for i = 1, math.min(#exact, maxRows) do out[i] = exact[i] end
    if typed ~= "" and not (exact[1] and (exact[1].name:lower() == low or Short(exact[1].name):lower() == low)) then
        out[math.min(#out + 1, maxRows)] = { name = typed, typed = true }
    end
    return out
end

local function FillPeople()
    local typed = strtrim(f.to:GetText() or "")
    local list = People(typed)
    f.hint:SetText(#list > 0 and "" or "Nobody on your lists: type their name.")
    f.results = list
    for i, b in ipairs(f.rows) do
        local p = list[i]
        b.recipe, b.person = nil, p
        b.cost:SetText("")
        if p then
            local text
            if p.party then
                text = "|cffaaaaffYour party|r  |cff999999(party chat; raid chat in a raid)|r"
            elseif p.typed then
                text = "|cffffd100" .. p.name .. "|r  |cff999999(as typed: not on your lists)|r"
            else
                local tags = {}
                for _, r in ipairs(p.wants or {}) do tags[#tags + 1] = Label(r) end
                text = (i == 1 and "|cffffd100" or "|cffffffff") .. p.name .. "|r  |cff999999" .. p.where
                    .. (#tags > 0 and (": " .. table.concat(tags, ", ")) or "") .. "|r"
            end
            b.text:SetText(text)
            b:Show()
        else
            b:Hide()
        end
    end
end

local function FillResults()
    if picking then FillPeople(); if Layout then Layout() end; return end
    local query = strtrim(f.edit:GetText() or "")
    local names = {}
    if query ~= "" and ns.EnchantRecipeSearch then names = ns.EnchantRecipeSearch(query, RESULT_ROWS) end
    f.hint:SetText((query ~= "" and #names == 0) and "No saved recipe matches that." or "")
    f.results = names
    for i, b in ipairs(f.rows) do
        local r = names[i]
        b.recipe, b.person = r, nil
        b.cost:SetText(r and CostText(CostOf({ r })) or "")
        if r then
            local mark = Has(r) and "  |cff40ff40(in basket)|r" or ""
            b.text:SetText((i == 1 and "|cffffd100" or "|cffffffff") .. Label(r) .. "|r  |cff999999"
                .. r:gsub("^Enchant ", "") .. "|r" .. mark)
            b:Show()
        else
            b:Hide()
        end
    end
    if Layout then Layout() end
end

function Draw()
    if not f then return end
    SaveStack()
    for i, c in ipairs(f.chips) do
        local it = items[i]
        c.index = i
        if it then
            local r, g, b = 1, 1, 1
            if it.sent then
                r, g, b = 0.5, 0.5, 0.5
            elseif ns.EnchantHasLink and not ns.EnchantHasLink(it.r) then
                r, g, b = 1, 0.6, 0.2    -- goes as mats text
            end
            c.text:SetText(Label(it.r))
            c.text:SetTextColor(r, g, b)
            local cost = not it.sent and CostText(CostOf({ it.r }))
            c.mark:SetText(it.sent and "|cff40ff40sent|r" or ((cost and (cost .. "  ") or "") .. "|cffff5050x|r"))
            c:Show()
        else
            c:Hide()
        end
    end
    local rest = #Unsent()
    local anySent = false
    for _, it in ipairs(items) do if it.sent then anySent = true end end
    if rest == 0 then
        f.send:SetText(anySent and "All sent" or "Send")
        f.send:Disable()
    else
        f.send:SetText(anySent and ("Send next (" .. rest .. " left)") or ("Send " .. rest .. " recipe" .. (rest > 1 and "s" or "") .. (target and (" to " .. Short(target)) or "")))
        f.send:Enable()
    end
    -- What they wrote: the newest line (all of it in the tooltip).
    local last = saidLines[#saidLines]
    f.said:SetText(last and ("|cff999999Said:|r " .. Visible(last)) or "|cff999999Said: nothing saved|r")
    if not picking and not f.to:HasFocus() then f.to:SetText(ToText()) end
    FillResults()
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
-- Who it's for. Keeps the recipes you added by hand (their "sent" marks
-- cleared, so they can go again), swaps the last person's guesses for this
-- one's. A recipient change never arms Enter: the first send to someone
-- new is always a Send click (or a change you make). Returns how many of
-- their guesses didn't fit.
local function SetTarget(name)
    target, armed, lastSend = name, false, 0
    local wants, lines = {}, {}
    if ns.TradeBuyer and name ~= PARTY_T then wants, lines = ns.TradeBuyer(name) end
    saidLines = lines or {}
    local words = {}
    for _, line in ipairs(saidLines) do
        words[#words + 1] = ns.TradePlain and ns.TradePlain(line) or line:lower()
    end
    plain = table.concat(words, " \n ")
    local keep = {}
    for _, it in ipairs(items) do
        if not it.guess then it.sent = nil; keep[#keep + 1] = it end
    end
    items = keep
    -- Their tags, then anything spotted again in what they wrote (with
    -- names learned since).
    local dropped, tried = 0, {}
    local function Guess(r)
        if type(r) ~= "string" or Has(r) or tried[r] or (name == lastTo and lastSent[r]) then return end
        tried[r] = true
        if #items < MAX_ITEMS then items[#items + 1] = { r = r, guess = true } else dropped = dropped + 1 end
    end
    for _, r in ipairs(wants or {}) do Guess(r) end
    missingAsks = {}
    local function Slot(r) return (r:match("^Enchant (.-) %- ") or ""):lower() end
    for _, w in ipairs(words) do
        local found, slots, gone = {}, {}, {}
        if ns.EnchantsIn then found, gone = ns.EnchantsIn(w) end
        -- Not what you corrected for them (EnchantFix.lua).
        local function Kept(list) return ns.TradeKeepAsked and ns.TradeKeepAsked(name, list, w) or list end
        local function TakenOff(r)
            for _, k in ipairs(Kept({ r })) do if k == r then return false end end
            return true
        end
        found = Kept(found)
        for _, r in ipairs(found) do
            Guess(r)
            if not ns.EnchantKnown or ns.EnchantKnown(r) ~= false then slots[Slot(r)] = true end
        end
        -- A looser look over every recipe in the Book (typos, split words,
        -- recipes outside the popular list). One you have is only added when
        -- the tags above found nothing in that line; one you don't have is
        -- noted, unless the tags picked one you have for that slot.
        for _, a in ipairs(ns.RecipesAskedFor and ns.RecipesAskedFor(w) or {}) do
            if gone[a.name] or TakenOff(a.name) then
                a.have = nil   -- you said it isn't this one
            elseif a.have == true then
                if #found == 0 then Guess(a.name) end
            elseif a.have == false and not slots[a.slot] then
                local seen = false
                for _, m in ipairs(missingAsks) do if m.name == a.name then seen = true end end
                if not seen then missingAsks[#missingAsks + 1] = a end
            end
        end
    end
    return dropped
end

-- After a new person is picked: if they ask for something this character
-- doesn't have, say so on the status line (and once in chat, where it
-- stays), with where the recipe comes from. Returns true if it did.
local function NoteMissing()
    if #missingAsks == 0 or not target then return false end
    local m = missingAsks[1]
    local more = #missingAsks > 1 and (" (+" .. (#missingAsks - 1) .. " more: hover Said)") or ""
    SetStatus("Asks for " .. Label(m.name) .. ": you don't have it" .. more .. ". " .. m.source .. ".", 1, 0.6, 0.2)
    for _, a in ipairs(missingAsks) do
        local key = target .. "|" .. a.name
        if not toldMissing[key] then
            toldMissing[key] = true
            ns.Print(Short(target) .. " asks for " .. a.name .. ", which this character doesn't have. " .. a.source
                .. ". (/poogey book " .. Label(a.name):lower() .. ")")
        end
    end
    return true
end

-- A typed name fit to whisper: someone on your lists (any case) by their
-- listed name, else as typed with a capital first letter. nil if it can't
-- be a character name (empty, spaces).
local function TypedName(typed)
    typed = strtrim(typed or "")
    if typed == "" or typed:find("%s") or ns.API.IsSecret(typed) then return nil end
    local low = typed:lower()
    for _, p in ipairs(ns.TradePeople and ns.TradePeople() or {}) do
        if p.name:lower() == low or Short(p.name):lower() == low then return p.name end
    end
    return typed:sub(1, 1):upper() .. typed:sub(2)
end

local function PickPerson(p)
    if type(p) ~= "table" or type(p.name) ~= "string" then return end
    local name = p.typed and TypedName(p.name) or p.name
    if not name then
        SetStatus("That can't be a character name (no spaces).", 1, 0.44, 0.44)
        return
    end
    local dropped = SetTarget(name)
    picking = false
    f.to:SetText(ToText())
    f.edit:SetFocus()
    local msg = "Sending to " .. Short(name) .. (p.typed and " (if they're online)" or "") .. ". Check the list, then Send."
    if dropped > 0 then msg = msg .. " " .. dropped .. " of their guesses didn't fit." end
    if not NoteMissing() then SetStatus(msg, 0.8, 0.8, 0.8) end
    Draw()
end

local function Tip(frame, text)
    frame:SetScript("OnEnter", function(self)
        local t = type(text) == "function" and text(self) or text
        if not t then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(t, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- The Ctrl-click line in a recipe's tooltip.
local function OneTip()
    if not target then return "Ctrl-click sends just this one right away: pick who gets it in To: first." end
    return (target == PARTY_T and "Ctrl-click to say just this one in party chat (raid chat in a raid) right now."
        or ("Ctrl-click to whisper just this one to " .. Short(target) .. " right now."))
        .. " The search and basket stay as they are."
end

-- A one-line small font string; Layout places it.
local function Small(text, grey)
    local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if grey then fs:SetTextColor(0.6, 0.6, 0.6) end
    fs:SetText(text or "")
    ns.Skin.Font(fs)
    return fs
end

-- A button like the Trade board's (white text, grey when it can't be used).
local function Btn(text, width, onClick)
    local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    if b.SetNormalFontObject then
        b:SetNormalFontObject("GameFontHighlight")
        if b.SetHighlightFontObject then b:SetHighlightFontObject("GameFontHighlight") end
        if b.SetDisabledFontObject then b:SetDisabledFontObject("GameFontDisable") end
    end
    b:SetText(text)
    b:SetScript("OnClick", ns.Safe(onClick))
    ns.Skin.Button(b)
    return b
end

-- Grey hint text inside an empty box (gone while you type in it).
local function Placeholder(box, text)
    local fs = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    fs:SetPoint("LEFT", 1, 0)
    fs:SetPoint("RIGHT", -2, 0)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    fs:SetText(text)
    ns.Skin.Font(fs)
    local function Update()
        if (box:GetText() or "") == "" and not box:HasFocus() then fs:Show() else fs:Hide() end
    end
    box:HookScript("OnTextChanged", Update)
    box:HookScript("OnEditFocusGained", Update)
    box:HookScript("OnEditFocusLost", Update)
    Update()
end

local function Build()
    f = CreateFrame("Frame", "PoogeyToolsRecipeBasket", UIParent)
    f:SetSize(W, 200)               -- the height is set by Layout
    -- Above the main window (DIALOG) so it never opens hidden behind it;
    -- the row menu sits one strata higher still.
    f:SetFrameStrata("FULLSCREEN")
    if f.SetToplevel then f:SetToplevel(true) end
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    -- Drag it anywhere by its background; it remembers the spot (also
    -- after /reload). Right-clicking the background puts it back under
    -- the window.
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if not host then self:StartMoving() end end)
    f:SetScript("OnDragStop", ns.Safe(function(self)
        if host then return end   -- in Conversations it never moved
        self:StopMovingOrSizing()
        if self.SetUserPlaced then self:SetUserPlaced(false) end
        local s, x, y = Settings(), self:GetLeft(), self:GetTop()
        -- Dropped on the Enchanting window: docks to it (moves with it).
        local dock = ns.RecipeSenderDockAt and ns.RecipeSenderDockAt(self)
        local wasDocked = s and s.senderDock ~= nil
        if s then s.senderDock = dock end
        if dock and s then
            SetStatus("Docked to the Enchanting window: it moves with it. Drag it off to undock.", 0.25, 1, 0.25)
            Place(self.anchor, self.from)
            return
        end
        if s and x and y then s.senderPos = { x = x, y = y } end
        if wasDocked then SetStatus("Undocked: it stays where you put it.", 0.8, 0.8, 0.8) end
        -- Keep the top-left corner fixed, so it grows downward.
        if x and y then
            self:ClearAllPoints()
            self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
        end
    end))
    f:SetScript("OnMouseUp", ns.Safe(function(self, button)
        if button ~= "RightButton" or host then return end
        local s = Settings()
        if s then s.senderPos, s.senderDock = nil, nil end
        Place(self.anchor, self.from)
    end))
    -- Solid (not see-through), with a thin edge, so it reads cleanly on
    -- top of the Enchanting book or anything else you drag it over.
    local winBg = ns.Skin.DarkBg(f)
    winBg:SetVertexColor(ns.Skin.Color("window"))
    -- Docked in Conversations it blends into the tab panel (dark, its thin
    -- line, no bottom line); on its own it stands out over other windows.
    local edges = ns.Skin.Edge(f, "popEdge")
    f.Docked = function(docked)
        winBg:SetVertexColor(ns.Skin.Color(docked and "panel" or "window"))
        for _, t in ipairs(edges) do t:SetVertexColor(ns.Skin.Color(docked and "edge" or "popEdge")) end
        edges[2]:SetShown(not docked)
    end
    f:Hide()
    -- Not closed by Escape: it stays until you close it (X or Recipes).
    -- Escape in its boxes just lets go of the keyboard.

    f.title = f:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    f.title:SetPoint("TOPLEFT", PAD, -8)
    f.title:SetPoint("TOPRIGHT", -26, -8)
    f.title:SetJustifyH("LEFT")
    ns.Skin.Font(f.title)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -3, -3)
    f.close = close
    close:SetScript("OnClick", function() f:Hide() end)
    Tip(close, "Close the Recipe sender (it stays closed until you press Recipes again). Nothing is sent; your stacked recipes are kept.")
    ns.Skin.Close(close)

    -- To: who gets them. While it has the cursor, the list under it shows
    -- people instead of recipes.
    f.toLabel = Small("To:")
    local to = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.to = to
    to:SetAutoFocus(false)
    to:SetHeight(20)
    to:SetScript("OnEditFocusGained", ns.Safe(function(self)
        picking = true
        self:HighlightText()
        FillResults()
    end))
    to:SetScript("OnTextChanged", ns.Safe(function() if picking then FillResults() end end))
    to:SetScript("OnEnterPressed", ns.Safe(function(self)
        local first = picking and f.results and f.results[1]
        if type(first) == "table" then
            PickPerson(first)
        elseif strtrim(self:GetText() or "") == "" then
            f.edit:SetFocus()
        end
    end))
    to:SetScript("OnTabPressed", function() f.edit:SetFocus() end)
    to:SetScript("OnEscapePressed", ns.Safe(function(self)
        picking = false
        self:SetText(ToText())
        self:ClearFocus()
        FillResults()
    end))
    Tip(to, "Who gets the recipes. Type part of a name: the list under it shows people on Requests, "
        .. "the Board and in your party; click one or press Enter for the top one. The last row sends to "
        .. "the name exactly as you typed it, for anyone not on your lists. Right-click > Pick recipes to send... on someone's row "
        .. "picks them too. Changing who it's for keeps the recipes you added yourself.")
    ns.Skin.Edit(to)
    Placeholder(to, "Type a name, or click here to pick one")

    -- What they wrote: the newest line; hover for all of it.
    f.said = Small("")
    local saidHit = CreateFrame("Frame", nil, f)
    f.saidHit = saidHit
    saidHit:SetAllPoints(f.said)
    saidHit:EnableMouse(true)
    saidHit:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(target and ("What " .. Short(target) .. " wrote") or "Nobody picked yet", 1, 0.82, 0)
        if #saidLines == 0 then GameTooltip:AddLine("Nothing saved.", 0.8, 0.8, 0.8) end
        for _, line in ipairs(saidLines) do GameTooltip:AddLine(Visible(line), 1, 1, 1, true) end
        for _, m in ipairs(missingAsks) do
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Asks for " .. m.name .. ": you don't have it.", 1, 0.6, 0.2, true)
            GameTooltip:AddLine(m.source .. ".", 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end)
    saidHit:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- The basket: a header with Mats + tip and Clear on its right,
    -- then the recipes in two columns.
    f.basketHead = f:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    f.basketHead:SetJustifyH("LEFT")
    if f.basketHead.SetWordWrap then f.basketHead:SetWordWrap(false) end
    ns.Skin.Font(f.basketHead)
    local clear = Btn("Clear", CLEAR_W, function()
        items, armed = {}, false
        SetStatus("Basket emptied.", 0.8, 0.8, 0.8)
        Draw()
    end)
    f.clear = clear
    Tip(clear, "Take every recipe out of the basket (sends nothing). Otherwise the recipes you added are kept until they're all sent, even after /reload.")
    -- Stays clickable with nobody picked: the click says what's missing.
    f.price = Btn("Mats + tip", PRICE_W, function() SendPrice() end)
    f.price:SetPoint("RIGHT", clear, "LEFT", -4, 0)
    Tip(f.price, function()
        local msg = ns.TradePriceText and ns.TradePriceText() or ""
        if msg == "" then return "Your Mats + tip line is empty: write one in Settings > Your messages." end
        if not target then return "Sends your Mats + tip line. Pick who gets it in To: first." end
        return (target == PARTY_T and "Say your price line in party chat (raid chat in a raid) right now:"
            or ("Whisper " .. target .. " your price line right now:"))
            .. "\n\"" .. msg .. "\"\nThe basket stays as it is. (Change the line in Settings.)"
    end)
    -- The header shows the whole basket's mats cost; hover it for the list.
    local headHit = CreateFrame("Frame", nil, f)
    f.headHit = headHit
    headHit:SetPoint("TOPLEFT", f.basketHead, "TOPLEFT")
    headHit:SetPoint("BOTTOMLEFT", f.basketHead, "BOTTOMLEFT")
    headHit:EnableMouse(true)
    Tip(headHit, function()
        if #items == 0 then return nil end
        return "What the mats for the whole basket cost, with your price for the ones that bind to you. Only you see this. Bought together, the cheapest ones "
            .. "run out sooner, so it can be more than the recipes added up." .. CostLines(CostOf(AllRecipes()))
    end)
    f.empty = Small("Empty: search below, or Shift-click a recipe.", true)
    f.chips = {}
    for i = 1, MAX_ITEMS do
        local c = CreateFrame("Button", nil, f)
        c:SetHeight(18)
        local bg = c:CreateTexture(nil, "BACKGROUND")
        bg:SetTexture("Interface\\Buttons\\WHITE8x8")
        bg:SetVertexColor(1, 1, 1, 0.06)
        bg:SetAllPoints()
        c:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        c.mark = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        c.mark:SetPoint("RIGHT", -4, 0)
        c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        c.text:SetPoint("LEFT", 4, 0)
        c.text:SetPoint("RIGHT", c.mark, "LEFT", -2, 0)
        c.text:SetJustifyH("LEFT")
        if c.text.SetWordWrap then c.text:SetWordWrap(false) end
        ns.Skin.Font(c.text)
        ns.Skin.Font(c.mark)
        c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        c:SetScript("OnClick", ns.Safe(function(self, button)
            if BopClick(button, items[self.index] and items[self.index].r, self) then return end
            if IsControlKeyDown() then
                if items[self.index] then SendOne(items[self.index].r) end
                return
            end
            Remove(self.index)
        end))
        Tip(c, function(self)
            local it = items[self.index]
            if not it then return nil end
            local t = it.r
            if it.sent then t = t .. "\n|cff40ff40Already sent.|r" end
            if ns.EnchantHasLink and not ns.EnchantHasLink(it.r) then
                t = t .. "\n|cffff9933No link saved: goes as its mats in plain text.|r"
            end
            if it.guess then t = t .. "\n|cff999999Spotted in what they wrote.|r" end
            return t .. "\nClick to take it out of the basket (sends nothing).\n" .. OneTip() .. BopTip(it.r) .. CostLines(CostOf({ it.r }))
        end)
        c:Hide()
        f.chips[i] = c
    end

    -- Search
    local e = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.edit = e
    e:SetAutoFocus(false)
    e:SetHeight(20)
    e:SetScript("OnTextChanged", ns.Safe(function() FillResults() end))
    e:SetScript("OnEnterPressed", ns.Safe(function()
        local query = strtrim(e:GetText() or "")
        if query ~= "" then
            if f.results and f.results[1] then
                Add(f.results[1], query)
                e:SetText("")
            end
            return
        end
        -- Empty box: sends, but only once you've changed the basket since
        -- it opened or since the last send (a stray Enter sends nothing).
        if armed then Send() else SetStatus("Click Send to whisper them (Enter sends once you've added or taken one out).", 0.8, 0.8, 0.8) end
    end))
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnTabPressed", function() f.to:SetFocus() end)
    -- The rows go back to recipes only here (never when To loses the
    -- cursor: that could swap the rows under a click).
    e:SetScript("OnEditFocusGained", ns.Safe(function()
        if picking then
            picking = false
            f.to:SetText(ToText())
            FillResults()
        end
    end))
    Tip(e,"Search your saved recipes by name or number (\"crus\", \"boots agi\", \"+9 bracer\"). "
        .. "Click a match, or Enter adds the top one; Ctrl-click a match sends just that one right away. Enter again on an empty box sends. "
        .. "While this box has the cursor, Shift-clicking a recipe in your Enchanting book adds it too.")
    ns.Skin.Edit(e)
    Placeholder(e, "Add a recipe: crus, boots agi, +9 bracer")

    -- The list: recipes matching the search, or people while To: has the
    -- cursor (then it sits right under To:).
    f.hint = Small("", true)
    f.rows = {}
    for i = 1, RESULT_ROWS do
        local b = CreateFrame("Button", nil, f)
        b:SetHeight(ROW_H)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", 6, 0)
        b.cost = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.cost:SetPoint("RIGHT", -6, 0)
        ns.Skin.Font(b.cost)
        b.text:SetPoint("RIGHT", b.cost, "LEFT", -4, 0)
        b.text:SetJustifyH("LEFT")
        if b.text.SetWordWrap then b.text:SetWordWrap(false) end
        ns.Skin.Font(b.text)
        -- A row is a person or a recipe, as it was drawn.
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", ns.Safe(function(self, button)
            if BopClick(button, self.recipe, self) then return end
            if self.person then
                PickPerson(self.person)
            elseif self.recipe and IsControlKeyDown() then
                -- Its name is only learned when the search meant this one alone.
                SendOne(self.recipe, #f.results == 1 and strtrim(e:GetText() or "") or nil)
            elseif self.recipe then
                Add(self.recipe, strtrim(e:GetText() or ""))
                e:SetText("")
                e:SetFocus()
            end
        end))
        Tip(b, function(self)
            if self.person then
                return "Send the basket to " .. Short(self.person.name) .. (self.person.typed and " (as typed)" or "")
                    .. ". Picks them; nothing is sent until you press Send."
            end
            if not self.recipe then return nil end
            return self.recipe .. "\nClick to add it to the basket (sends nothing yet).\n" .. OneTip() .. BopTip(self.recipe) .. CostLines(CostOf({ self.recipe }))
        end)
        b:Hide()
        f.rows[i] = b
    end

    -- Send: the whole width, at the bottom.
    local send = Btn("Send", W - 2 * PAD, function() Send() end)
    Tip(send, function()
        if not target then return "Pick who gets them first (To:), then this whispers them the recipes in the basket." end
        local how = target == PARTY_T and "Say the recipes in the basket in party chat (raid chat in a raid) right now: one line per click, "
            or ("Whisper " .. target .. " the recipes in the basket right now: one whisper per click, ")
        local t = how
            .. "with as many links as fit (clicking a link shows its mats). Grey ones are already sent."
        local msg, _, _, noPrice = ns.EnchantRecipeMessage(Unsent())
        if msg then t = t .. "\n\n|cffffd100They'll read:|r " .. Visible(msg) end
        if msg and noPrice then t = t .. "\n|cffff9933Not every price goes along: " .. noPrice .. ".|r" end
        return t
    end)
    f.send = send

    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.status:SetJustifyH("LEFT")
    f.status:SetJustifyV("TOP")
    f.status:SetWidth(W - 2 * PAD)
    ns.Skin.Font(f.status)

    -- Stacks what's in use from the top, with no gaps for what isn't, and
    -- makes the window just tall enough.
    Layout = function()
        -- Inside Conversations the Recipes tab already names it.
        local y = host and -8 or -30
        f.title:SetShown(not host)
        local maxRows = MaxRows()
        local function At(obj, x, h, right)
            obj:ClearAllPoints()
            obj:SetPoint("TOPLEFT", f, "TOPLEFT", x, y)
            if right then obj:SetPoint("TOPRIGHT", f, "TOPRIGHT", right, y) end
            obj:Show()
            y = y - h
        end
        local function List()
            local shown = 0
            for i, b in ipairs(f.rows) do
                if i > maxRows then b:Hide() end
                if b:IsShown() then
                    At(b, 4, ROW_H, -4)
                    shown = shown + 1
                end
            end
            if (f.hint:GetText() or "") ~= "" then
                At(f.hint, PAD + 4, 16, -PAD)
            else
                f.hint:Hide()
            end
            if shown > 0 then y = y - 2 end
            -- People: always room for a full list, so the window doesn't
            -- jump on every key you type in To:.
            if picking then y = y - (maxRows - shown) * ROW_H end
        end

        -- To:
        f.toLabel:ClearAllPoints()
        f.toLabel:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y - 4)
        At(f.to, PAD + 32, 24, -PAD)
        if picking then List() end
        if target and not picking and #saidLines > 0 then
            At(f.said, PAD + 2, 16, -PAD)
        else
            f.said:Hide()
        end
        if f.said:IsShown() then f.saidHit:Show() else f.saidHit:Hide() end

        -- Basket
        y = y - 4
        local cost = CostText(CostOf(AllRecipes()))
        f.basketHead:SetText((#items > 0 and ("Basket (" .. #items .. ")") or "Basket")
            .. (cost and ("   |cffffffff" .. cost .. "|r") or ""))
        -- Only as wide as its text: the rest stays background you can drag.
        -- Never over the buttons.
        f.headHit:SetWidth(math.min(math.max(f.basketHead:GetStringWidth() or 0, 1), W - 2 * PAD - CLEAR_W - PRICE_W - 12))
        f.headHit:SetShown(#items > 0)
        f.clear:ClearAllPoints()
        f.clear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, y + 1)
        if #items > 0 then f.clear:Enable() else f.clear:Disable() end
        At(f.basketHead, PAD, 24)
        f.basketHead:SetPoint("BOTTOMRIGHT", f.price, "BOTTOMLEFT", -8, 0)
        if #items == 0 then
            At(f.empty, PAD + 2, 18, -PAD)
        else
            f.empty:Hide()
            local colW = (W - 2 * PAD) / 2
            for i, c in ipairs(f.chips) do
                if items[i] then
                    local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
                    c:ClearAllPoints()
                    c:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + col * colW, y - row * 20)
                    c:SetWidth(colW - 4)
                end
            end
            y = y - math.ceil(#items / 2) * 20
        end

        -- Search and its matches
        y = y - 6
        At(e, PAD + 6, 24, -PAD)
        if not picking then List() end

        -- Send, then what just happened (only when there's something)
        y = y - 2
        At(send, PAD, 26)
        if (f.status:GetText() or "") ~= "" then
            At(f.status, PAD, 0)
            y = y - math.max(f.status:GetStringHeight() or 0, 12) - 2
        else
            f.status:Hide()
        end
        f:SetHeight(-y + 6)
    end

    f:SetScript("OnHide", function()
        f:StopMovingOrSizing()
        e:ClearFocus()
        to:ClearFocus()
        picking = false
    end)
    f:SetScript("OnMouseDown", function(_, button) if button == "LeftButton" then e:SetFocus() end end)
end

-- You corrected what someone asked for: `wrong` goes, `right` comes (either
-- can be nil). What you sent, took out or added yourself stays as it is.
function ns.RecipeSenderReread(name, wrong, right)
    if not f or not target or target == PARTY_T or not ns.SamePerson(target, name) then return end
    local was, sent, guardAt = {}, {}, lastSend
    for _, it in ipairs(items) do
        if it.r ~= wrong or not it.guess then was[#was + 1] = it; sent[it] = it.sent end
    end
    SetTarget(target)
    lastSend = guardAt
    local new
    for _, it in ipairs(items) do if it.r == right then new = it end end
    for _, it in ipairs(was) do
        it.sent = sent[it]
        if it.r == right then new = nil end
    end
    if new and #was < MAX_ITEMS then was[#was + 1] = new end
    items = was
    Draw()
end

-- New mats or prices: redraws it if it's on screen (not while you're
-- picking a person, so the list can't change under a click).
function ns.RecipeSenderRefresh()
    if f and f:IsShown() and not picking then Draw() end
end
-- After a scan: Auctionator says so, or else once you leave the auction house.
ns.On("PLAYER_LOGIN", function() if ns.OnAHPrices then ns.OnAHPrices(ns.Safe(ns.RecipeSenderRefresh)) end end)
ns.On("AUCTION_HOUSE_CLOSED", ns.RecipeSenderRefresh)

-- Shift-clicking a recipe in your Enchanting book while the search box has
-- the cursor adds it (QuickChat.lua tells us about the click).
local function OnLink(text)
    if not f or not f:IsShown() or not f.edit:HasFocus() then return end
    local inner = text:match("%[(.-)%]")
    if not inner then return end
    local want = inner:gsub("^[%a ]+:%s*", ""):lower()
    local found
    local function Look(tbl)
        if found or type(tbl) ~= "table" then return end
        for name in pairs(tbl) do
            if type(name) == "string" and name:lower() == want and name:find("^Enchant ") then found = name; return end
        end
    end
    Look(ns.db and ns.db.enchantLinks)
    Look(ns.db and ns.db.enchantMats)
    Look(ns.CurrentChar and ns.CurrentChar().enchants)
    if found then
        Add(found)
    else
        SetStatus("That isn't one of your saved enchants.", 1, 0.44, 0.44)
    end
end
if ns.OnInsertLink then ns.OnInsertLink(OnLink) end

-- Opens the basket for `name` under `top` (the window it was opened from).
-- The window a frame belongs to (the main window or the popped-out Trade).
local function TopWindow(frame)
    local w = frame
    while w and w.GetParent and w:GetParent() and w:GetParent() ~= UIParent do w = w:GetParent() end
    return w
end

-- Closes with the window it sits under (it would float on its own).
local hooked = {}
-- `from` is the part it was opened from (the Trade panel): it also hides
-- when that does (another tab of the main window).
-- Docking: drop it on the Enchanting window and it sticks to it (moves
-- with it) whenever that window is open. Saved as senderDock =
-- { frame = "<window's name>", x, y } (its top-left corner from the
-- window's top-left). The profession window differs between clients.
local DOCK_FRAMES = { "ProfessionsFrame", "TradeSkillFrame", "CraftFrame" }
local dockHooked = {}
local DOCK_REACH = 60           -- a drop this close to its edge still docks (screen pixels)

-- The saved dock window, if it's open: frame, x, y.
local function DockTarget()
    local s = Settings()
    local d = s and type(s.senderDock) == "table" and s.senderDock or nil
    if not d or type(d.frame) ~= "string" then return nil end
    local known = false
    for _, n in ipairs(DOCK_FRAMES) do if n == d.frame then known = true end end
    if not known then return nil end
    local fr = _G[d.frame]
    local x, y = tonumber(d.x), tonumber(d.y)
    if type(fr) ~= "table" or not fr.IsShown or not fr:IsShown() or not x or not y then return nil end
    return fr, x, y
end

-- Follows the dock window opening and closing (it only exists once you've
-- opened a profession, so this runs again from the events below).
local function HookDocks()
    for _, name in ipairs(DOCK_FRAMES) do
        local fr = _G[name]
        if type(fr) == "table" and fr.HookScript and not dockHooked[fr] then
            dockHooked[fr] = true
            local function Again()
                if f and f:IsShown() then Place(f.anchor, f.from) end
            end
            fr:HookScript("OnShow", ns.Safe(Again))
            fr:HookScript("OnHide", ns.Safe(Again))
        end
    end
end

-- On drop: the dock spot if the sender's middle is over an open
-- profession window or just beside it (DOCK_REACH), else nil (not docked).
function ns.RecipeSenderDockAt(frame)
    HookDocks()
    local cx, cy = frame:GetCenter()
    local fs = frame:GetEffectiveScale() or 1
    if not cx then return nil end
    cx, cy = cx * fs, cy * fs
    for _, name in ipairs(DOCK_FRAMES) do
        local fr = _G[name]
        if type(fr) == "table" and fr.IsShown and fr:IsShown() and fr.GetLeft then
            local rs = fr:GetEffectiveScale() or 1
            local l, r, b, t = fr:GetLeft(), fr:GetRight(), fr:GetBottom(), fr:GetTop()
            if l and r and b and t and cx >= l * rs - DOCK_REACH - (frame:GetWidth() or 0) * fs / 2
                and cx <= r * rs + DOCK_REACH + (frame:GetWidth() or 0) * fs / 2
                and cy >= b * rs - DOCK_REACH and cy <= t * rs + DOCK_REACH then
                local x = (frame:GetLeft() * fs - l * rs) / fs
                local y = (frame:GetTop() * fs - t * rs) / fs
                return { frame = name, x = x, y = y }
            end
        end
    end
    return nil
end

local function OnProfession()
    HookDocks()
    if f and f:IsShown() then Place(f.anchor, f.from) end
    -- The window may load and open just after the event.
    if C_Timer and C_Timer.After then
        C_Timer.After(0, ns.Safe(function()
            HookDocks()
            if f and f:IsShown() then Place(f.anchor, f.from) end
        end))
    end
end
ns.On("TRADE_SKILL_SHOW", OnProfession)
ns.On("CRAFT_SHOW", OnProfession)

-- If you dragged it somewhere, it goes back there instead.
Place = function(top, from)
    f:ClearAllPoints()
    if host then                -- inside Conversations: its top-right corner
        f:SetPoint("TOPRIGHT", host, "TOPRIGHT", 0, 0)
        return
    end
    f.anchor, f.from = top, from
    if from and from ~= top and from.HookScript and not hooked[from] then
        hooked[from] = true
        from:HookScript("OnHide", function(self) if f and not host and f.from == self then f:Hide() end end)
    end
    if top and top.IsShown and top:IsShown() and top.HookScript and not hooked[top] then
        hooked[top] = true
        top:HookScript("OnHide", function(self) if f and not host and f.anchor == self then f:Hide() end end)
    end
    HookDocks()
    local dock, dx, dy = DockTarget()
    if dock then
        f:SetPoint("TOPLEFT", dock, "TOPLEFT", dx, dy)
        return
    end
    local s = Settings()
    local pos = s and type(s.senderPos) == "table" and s.senderPos or nil
    local px, py = pos and tonumber(pos.x), pos and tonumber(pos.y)
    if top and top.IsShown and top:IsShown() then
        if px and py then
            f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", px, py)
            return
        end
        -- Under the window; above it when there's no room underneath.
        local need = (math.max(f:GetHeight() or 0, 330) + 8) * (f:GetEffectiveScale() or 1)
        local bottom = top:GetBottom()
        if bottom and bottom * (top:GetEffectiveScale() or 1) < need then
            f:SetPoint("BOTTOMLEFT", top, "TOPLEFT", 0, 4)
        else
            f:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -4)
        end
    elseif px and py then
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", px, py)
    else
        f:SetPoint("TOP", UIParent, "CENTER", 0, 150)
    end
end

-- Opens it for `name` (nil: the Recipe sender as you left it) under the
-- window `from` belongs to. `name` becomes the recipient, keeping the
-- recipes you added yourself. `quiet`: no
-- keyboard grab, no status change.
function ns.OpenRecipeBasket(name, from, quiet)
    if name ~= nil and (type(name) ~= "string" or name == "" or ns.API.IsSecret(name)) then return end
    if not f then Build() end
    LoadStack()
    if name then
        if name ~= target then
            local dropped = SetTarget(name)
            local own = 0
            for _, it in ipairs(items) do if not it.guess then own = own + 1 end end
            if not NoteMissing() then
                SetStatus("Sending to " .. Short(name) .. (own > 0 and "; your own picks stayed." or ".")
                    .. (dropped > 0 and (" " .. dropped .. " of their guesses didn't fit.") or "")
                    .. " Check the list, then Send.", 0.8, 0.8, 0.8)
            end
        end
        picking = false
        f.to:SetText(ToText())
    elseif not f:IsShown() and not quiet then
        SetStatus(target and "" or "Search and stack recipes, then pick who gets them in To:.", 0.8, 0.8, 0.8)
    end
    f.title:SetText("Recipe sender")
    if not quiet then f.edit:SetText("") end
    Draw()
    Place(TopWindow(from), from)
    f:Show()
    if quiet then return end
    if target then f.edit:SetFocus() else f.to:SetFocus() end
end

-- Chats.lua: the Recipe sender lives inside the Conversations window while
-- that's open, in the frame `area` (its Recipes tab), for whoever is
-- picked there. It can't be dragged or closed there; Release puts it back
-- to normal when Conversations closes. `name` (optional) becomes who it's for.
function ns.RecipeSenderEmbed(area, name)
    if type(area) ~= "table" or not area.GetFrameLevel then return end
    if not f then Build() end
    host = area
    f.anchor, f.from = nil, nil   -- the Trade window's OnHide hooks must not hide it here
    f:StopMovingOrSizing()
    f:SetParent(area)
    f:SetFrameStrata(area:GetFrameStrata())
    f:SetFrameLevel(area:GetFrameLevel() + 5)
    f:SetClampedToScreen(false)   -- or it would slide up over the tabs while a list is open
    if f.close then f.close:Hide() end
    f.Docked(true)
    ns.OpenRecipeBasket(name, area, true)
end

function ns.RecipeSenderRelease()
    if not host then return end
    host = nil
    if not f then return end
    f:Hide()
    f:SetParent(UIParent)
    f:SetFrameStrata("FULLSCREEN")
    f:SetClampedToScreen(true)
    if f.close then f.close:Show() end
    f.Docked(false)
    f.anchor, f.from = nil, nil
    if ns.RefreshTradePanel then ns.RefreshTradePanel() end   -- back on the Trade board, if you had it open
end

-- Chats.lua: is the sender sitting with window `top`?
function ns.RecipeSenderWith(top)
    return f ~= nil and f:IsShown() and top ~= nil and (f.anchor == top or host == top)
end

ns.AddCommand("aliases", "list the names the Recipe sender learned; 'clear' forgets all, 'clear <name>' one", function(arg)
    arg = strtrim(arg or "")
    if not ns.RecipeAliasList then return end
    if arg:lower() == "clear" then
        ns.RecipeAliasList(true)
        ns.Print("forgot every learned recipe name.")
        return
    end
    local one = arg:match("^[Cc][Ll][Ee][Aa][Rr]%s+(.+)$")
    if one then
        if ns.RecipeAliasDrop(one) then ns.Print("forgot \"" .. one:lower() .. "\".")
        else ns.Print("no learned name \"" .. one .. "\" (type /poogey aliases to list them).") end
        return
    end
    local list = ns.RecipeAliasList()
    if #list == 0 then
        ns.Print("no learned recipe names yet. The Recipe sender learns them when you search a buyer's own words and send.")
        return
    end
    ns.Print(#list .. " learned recipe name" .. (#list > 1 and "s" or "") .. ":")
    for _, a in ipairs(list) do ns.Print("  \"" .. a[1] .. "\" = " .. Label(a[2])) end
end)

