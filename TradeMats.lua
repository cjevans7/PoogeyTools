-- PoogeyTools: Trade mats
-- Knows what each enchant costs and what you're carrying:
--   * Reagents are learned from the Enchanting window (account-wide, saved
--     as db.enchantMats = { [recipe name] = { {id, name, count}, ... } }).
--   * ns.EnchantMatsStatus tells Trade.lua's rows whether you can do an
--     enchant from your bags right now (green tags).
--   * A small panel under the trade window, while you're working, lists
--     what the customer asked for against your bags plus the mats they've
--     put in the trade, and what their mats could make.
--   * A popup under the trade window (any trade, working or not) lists
--     your enchants for the item in their "Will not be traded" slot. Each
--     row is a secure macro button: only your own click casts. Addon code
--     itself never casts, trades or sends anything.

local _, ns = ...
local api = ns.API

local MAX_SUGGEST = 5
local TRADE_SLOTS = 6               -- slots that change hands
local ENCHANT_SLOT = 7              -- "Will not be traded": the item to enchant

---------------------------------------------------------------------------
-- Saved reagents
---------------------------------------------------------------------------
local function Mats()
    if type(ns.db.enchantMats) ~= "table" then ns.db.enchantMats = {} end
    return ns.db.enchantMats
end

local function MatsFor(name)
    local list = type(name) == "string" and Mats()[name]
    if type(list) ~= "table" or #list == 0 then return nil end
    return list
end

---------------------------------------------------------------------------
-- Refreshing: bag and trade events come in bursts, so they're coalesced
-- into one refresh half a second later.
---------------------------------------------------------------------------
local UpdatePanel                   -- defined with the panel below
local UpdatePopup                   -- defined with the enchant popup below
local PlacePanel                    -- defined with the enchant popup below
-- What went on their item in this trade (see "Enchant given" below).
-- Reset when a trade opens, not when it closes: the "trade complete"
-- message can come after the window has closed.
local given = {}                    -- { text, itemID, cast, items, money, closing }
local pending
local function Refresh()
    if pending or not ns.db then return end
    pending = true
    C_Timer.After(0.5, ns.Safe(function()
        pending = false
        if not ns.db then return end
        if ns.RefreshTradePanel then ns.RefreshTradePanel() end   -- no-op when hidden
        UpdatePanel()
        UpdatePopup()
        if ns.RecipeSenderRefresh then ns.RecipeSenderRefresh() end   -- mats costs
    end))
end

-- A full scan replaces a recipe's entry; an item id the new scan couldn't
-- read (item not cached yet) is kept from the old entry.
local function SaveReagents(scanned)
    if type(scanned) ~= "table" then return end
    local mats, changed = Mats(), false
    for name, list in pairs(scanned) do
        -- Only Enchanting: Beast Training and other professions share these windows.
        if type(name) == "string" and name:find("^Enchant ") then
            local old = type(mats[name]) == "table" and mats[name] or nil
            if old then
                for _, r in ipairs(list) do
                    if not r.id then
                        for _, o in ipairs(old) do
                            if type(o) == "table" and o.name == r.name and tonumber(o.id) then
                                r.id = tonumber(o.id)
                            end
                        end
                    end
                end
            end
            local same = old and #old == #list
            if same then
                for i, r in ipairs(list) do
                    local o = old[i]
                    if type(o) ~= "table" or o.name ~= r.name or o.count ~= r.count or o.id ~= r.id then
                        same = false; break
                    end
                end
            end
            if not same then
                mats[name] = list
                changed = true
            end
        end
    end
    if changed then Refresh() end
end

---------------------------------------------------------------------------
-- Saved recipe links (account-wide, db.enchantLinks = { [recipe] = link }):
-- learned from the Enchanting window like the mats, so a row's Send recipes
-- can whisper the recipes a buyer asked for with the window closed. A
-- link is only ever replaced by a newer good one, never cleared.
---------------------------------------------------------------------------
local function Links()
    if type(ns.db.enchantLinks) ~= "table" then ns.db.enchantLinks = {} end
    return ns.db.enchantLinks
end

-- Effect text fit to save: colour and link codes out, spaces squeezed,
-- at most 150 characters. nil when empty, or when it has unfilled "$s1"
-- numbers (useless for number search).
local function CleanEffect(text)
    if type(text) ~= "string" or api.IsSecret(text) then return nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|[hr]", "")
    text = strtrim((text:gsub("%s+", " ")))
    if text == "" or text:find("$", 1, true) then return nil end
    return text:sub(1, 150)
end

local function SaveLinks()
    if not api.EnchantRecipeLinks then return end
    local ok, scanned = pcall(api.EnchantRecipeLinks)
    if not ok or type(scanned) ~= "table" then return end
    local links = Links()
    for name, link in pairs(scanned) do
        if type(name) == "string" and type(link) == "string" then links[name] = link end
    end
    -- Effect text too (db.enchantEffects = { [recipe] = text }), so the
    -- recipe search finds "+9 bracer". Like links: only replaced by a
    -- newer good one, never cleared. Capped in length.
    if not api.EnchantRecipeEffects then return end
    local okE, effects = pcall(api.EnchantRecipeEffects)
    if not okE or type(effects) ~= "table" then return end
    if type(ns.db.enchantEffects) ~= "table" then ns.db.enchantEffects = {} end
    for name, text in pairs(effects) do
        -- Colour and link codes out; text with unfilled "$s1" numbers is
        -- useless for number search, so it's skipped.
        if type(name) == "string" and name:find("^Enchant ") and type(text) == "string" then
            text = CleanEffect(text)
            if text then ns.db.enchantEffects[name] = text end
        end
    end
end

local function LinkFor(name)
    local link = type(name) == "string" and ns.db and type(ns.db.enchantLinks) == "table"
        and ns.db.enchantLinks[name]
    if type(link) == "string" and not api.IsSecret(link) and link:find("|H", 1, true) then return link end
end

-- "Crusader: 4 Large Brilliant Shard, 2 Righteous Orb" from saved mats,
-- for a recipe with no saved link. nil when its mats aren't known either.
local function MatsLine(name)
    local list = MatsFor(name)
    if not list then return nil end
    local parts = {}
    for _, r in ipairs(list) do
        if type(r) == "table" and type(r.name) == "string" then
            parts[#parts + 1] = (tonumber(r.count) or 1) .. " " .. r.name
        end
    end
    if #parts == 0 then return nil end
    local label = ns.EnchantLabel and ns.EnchantLabel(name) or name
    return label .. ": " .. table.concat(parts, ", ")
end

-- One whisper (at most 255 bytes) for the given recipe names: each one's
-- saved link, or its mats as text when there's no link. Returns
--   msg      the text to send, or nil when nothing could be put in it
--   sent     recipe names that went in
--   left     recipe names that didn't fit, or have neither link nor mats
--   noPrice  why a price didn't go in, for you to read (nil: they all did,
--            or prices are switched off in Settings)
-- What each one's mats cost at the auction house goes behind it when
-- there's room ("[link] (mats ~34g on AH)"), else one price for all of
-- them. A link is never left out to make room for a price.
local MAX_MSG = 255

-- Prices go in messages unless switched off (Settings > Your messages).
local function SayCosts()
    local s = ns.TradeSettings and ns.TradeSettings()
    return type(s) ~= "table" or s.sendCost ~= false
end

local function SlotOf(name) return name:match("^Enchant (.-) %- ") or name end

-- What goes behind a recipe for its mats' cost, fullest wording first (always
-- three), or nil and why there's no price:
--   " (mats ~34g on AH)"
--   " (mats ~34g on AH, plus 10g for my Skin of Shadow, for a total of ~44g)"
-- `all`: "both" or "all 3" when it's one price for several recipes.
local function CostForms(names, all)
    local costs, why = ns.EnchantCostSay(names, all)
    if not costs then return nil, why end
    local out = {}
    for i, text in ipairs(costs) do out[i] = " (mats " .. text .. ")" end
    return out
end

-- The recipes' texts (`pieces`, for the recipe names `sent`) as one
-- message with prices, in the fullest wording that fits, and why any price
-- is missing.
local function WithCosts(pieces, sent)
    local bare = table.concat(pieces, " / ")
    if not SayCosts() then return bare end
    local costs, why, all = {}, nil, true
    for i, name in ipairs(sent) do
        local forms, reason = CostForms({ name })
        if forms then
            costs[i] = forms
        else
            all = false
            why = why or reason
        end
    end
    for form = 1, 3 do
        local out = {}
        for i, piece in ipairs(pieces) do out[i] = piece .. (costs[i] and costs[i][form] or "") end
        local msg = table.concat(out, " / ")
        if #msg <= MAX_MSG then return msg, why end
    end
    -- One price for all of them, shared mats bought together. Not when two
    -- are for the same slot: they'll want one or the other, not both.
    if all and #sent > 1 then
        local slots, clash = {}, false
        for _, name in ipairs(sent) do
            if slots[SlotOf(name)] then clash = true end
            slots[SlotOf(name)] = true
        end
        local forms = not clash and CostForms(sent, #sent == 2 and "both" or ("all " .. #sent))
        for _, form in ipairs(forms or {}) do
            if #bare + #form <= MAX_MSG then return bare .. form end
        end
    end
    -- As many of the prices as fit, each behind its own recipe.
    local out, len = {}, #bare
    for i, piece in ipairs(pieces) do
        local add = costs[i] and costs[i][3] or ""
        if len + #add > MAX_MSG then add = "" end
        len = len + #add
        out[i] = piece .. add
    end
    return table.concat(out, " / "), why or "no room left in the message"
end

function ns.EnchantRecipeMessage(names)
    local pieces, sent, left = {}, {}, {}
    local len = 0
    for _, name in ipairs(type(names) == "table" and names or {}) do
        local piece = LinkFor(name) or MatsLine(name)
        if type(name) == "string" then
            local add = piece and (#pieces > 0 and #piece + 3 or #piece)
            if piece and len + add <= MAX_MSG then
                pieces[#pieces + 1] = piece
                sent[#sent + 1] = name
                len = len + add
            else
                left[#left + 1] = name
            end
        end
    end
    if #pieces == 0 then return nil, sent, left end
    local msg, noPrice = WithCosts(pieces, sent)
    return msg, sent, left, noPrice
end

-- Puts a link you Shift-clicked into one of the addon's own reply boxes. A
-- recipe brings its mats cost, which you can still change before you send.
-- Anything else (items, a "Formula: ..." scroll, a recipe without a price)
-- goes in as it is. When a link no longer fits, the prices in the box make
-- room for it.
local function LinkCost(text, room)
    if not SayCosts() or not text:find("|H", 1, true) or text:find("|Hitem:", 1, true) then return "" end
    local name = text:match("%[(.-)%]")
    name = name and name:gsub("^Enchanting: ", "")
    if not MatsFor(name) then return "" end
    for _, form in ipairs(CostForms({ name }) or {}) do
        if #form <= room then return form end
    end
    return ""
end
function ns.InsertChatLink(edit, text)
    local now = edit:GetText() or ""
    local add = ns.db and LinkCost(text, MAX_MSG - #now - #text) or ""
    if #now + #text > MAX_MSG then
        local bare = now:gsub(" %(mats ~[^%)]*%)", "")
        if bare ~= now and #bare + #text <= MAX_MSG then edit:SetText(bare) end
    end
    edit:Insert(text .. add)
end

-- " Mats cost: Crusader ~34g, Agility ~3g 40s" for behind your Enchanting
-- link: the recipes in `names` that have a price, as many as fit in `room`
-- bytes. "" when none do.
function ns.EnchantCostList(names, room)
    local out = ""
    if not SayCosts() then return out end
    for _, name in ipairs(names) do
        local costs, _, bop = ns.EnchantCostSay({ name })
        if costs then
            local head = (out == "" and " Mats cost: " or ", ") .. (ns.EnchantLabel and ns.EnchantLabel(name) or name) .. " "
            -- With your own mats in it, the fullest wording that fits.
            for _, text in ipairs(bop and { "(" .. costs[1] .. ")", "(" .. costs[2] .. ")", costs[3] } or { costs[3] }) do
                if #out + #head + #text <= room then
                    out = out .. head .. text
                    break
                end
            end
        end
    end
    return out
end

-- Recipes with a saved link but no effect text (this client's window gave
-- none): read it from the link's tooltip, once per recipe per session.
local effectTried = {}
local function FillEffects()
    if not api.LinkEffectText or not ns.db then return end
    if type(ns.db.enchantEffects) ~= "table" then ns.db.enchantEffects = {} end
    local eff = ns.db.enchantEffects
    for name in pairs(type(ns.db.enchantLinks) == "table" and ns.db.enchantLinks or {}) do
        -- Up to 3 tries a session (spell data can load a moment later).
        local tries = effectTried[name] or 0
        if type(name) == "string" and name:find("^Enchant ") and not eff[name] and tries < 3 then
            effectTried[name] = tries + 1
            local link = LinkFor(name)
            local text = link and CleanEffect(api.LinkEffectText(link))
            if text then eff[name] = text end
        end
    end
end

-- Recipes for the search box (the recipe basket): every enchant with a
-- saved link or saved mats whose text holds all the typed words (any
-- order, any case). Its text is the name, short label, the words buyers
-- use for it (TradeAds catalogue keys and learned names) and its effect
-- ("...increase Strength by 9."). A number ("+9", "9", "9%") must match a
-- whole number there, so "+9 bracer" finds the +9 bracer enchants and
-- "+10" doesn't find "+100". A word ending in "s" also matches without it
-- ("bracers"). Short labels starting with the first word come first, then
-- A-Z by label. At most `max`.
function ns.EnchantRecipeSearch(query, max)
    FillEffects()
    local words, numbers = {}, {}
    -- Little words people type ("+10 to bracers") are skipped.
    local filler = { to = true, ["for"] = true, on = true, the = true, a = true, an = true, of = true, ["in"] = true }
    -- Slot names are interchangeable ("wrist" finds bracers, "hands" gloves,
    -- "back" cloaks, "neck" necklaces): TradeAds.lua rewrites them.
    local q = tostring(query or ""):lower()
    if ns.EnchantSlotWords then q = ns.EnchantSlotWords(q) end
    for w in q:gmatch("%S+") do
        local n = w:match("^%+?(%d+)%%?$")
        if n then numbers[#numbers + 1] = tostring(tonumber(n))
        elseif not filler[w] then words[#words + 1] = w end
    end
    local effects = ns.db and type(ns.db.enchantEffects) == "table" and ns.db.enchantEffects or {}
    local seen, found = {}, {}
    local function Consider(name)
        if type(name) ~= "string" or seen[name] or not name:find("^Enchant ") then return end
        seen[name] = true
        local label = ns.EnchantLabel and ns.EnchantLabel(name) or name
        local extra = ns.EnchantSearchWords and ns.EnchantSearchWords(name) or ""
        local effect = type(effects[name]) == "string" and effects[name] or ""
        local hay = (name .. " " .. label .. " " .. extra .. " " .. effect):lower()
        for _, w in ipairs(words) do
            if not hay:find(w, 1, true) and not (#w > 3 and w:sub(-1) == "s" and hay:find(w:sub(1, -2), 1, true)) then
                return
            end
        end
        if #numbers > 0 then
            local have = {}
            for d in hay:gmatch("%d+") do have[tostring(tonumber(d))] = true end
            for _, n in ipairs(numbers) do
                if not have[n] then return end
            end
        end
        local starts = words[1] and label:lower():sub(1, #words[1]) == words[1]
        found[#found + 1] = { name = name, label = label:lower(), starts = starts and 0 or 1 }
    end
    if ns.db then
        for name in pairs(type(ns.db.enchantLinks) == "table" and ns.db.enchantLinks or {}) do Consider(name) end
        for name in pairs(Mats()) do Consider(name) end
    end
    table.sort(found, function(a, b)
        if a.starts ~= b.starts then return a.starts < b.starts end
        if a.label ~= b.label then return a.label < b.label end
        return a.name < b.name
    end)
    local out = {}
    for i = 1, math.min(#found, max or 8) do out[i] = found[i].name end
    return out
end

-- True when a recipe's link is saved (the search box marks the others
-- "mats as text").
function ns.EnchantHasLink(name) return LinkFor(name) ~= nil end

-- How many recipe links are saved (for /poogey debug).
function ns.EnchantLinkCount()
    local n = 0
    for _ in pairs(ns.db and type(ns.db.enchantLinks) == "table" and ns.db.enchantLinks or {}) do n = n + 1 end
    return n
end

local function ScanCraft()
    SaveReagents(api.CraftReagents())
    SaveLinks()
end
local function ScanTradeSkill()
    local linked = (C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillLinked) or IsTradeSkillLinked
    if linked and linked() then return end
    SaveReagents(api.TradeSkillReagents())
    SaveLinks()
end
-- Reagent info can arrive a moment after the window opens.
ns.On("CRAFT_SHOW", function()
    ScanCraft()
    C_Timer.After(1, ns.Safe(ScanCraft))
end)
ns.On("CRAFT_UPDATE", ScanCraft)
ns.On("TRADE_SKILL_SHOW", function()
    ScanTradeSkill()
    C_Timer.After(1, ns.Safe(ScanTradeSkill))
end)
ns.On("TRADE_SKILL_UPDATE", ScanTradeSkill)
-- Some clients fill the recipe list with this event instead (Cooldowns.lua
-- and TradeAds.lua listen for it too).
ns.On("TRADE_SKILL_LIST_UPDATE", ScanTradeSkill)

---------------------------------------------------------------------------
-- Counting: bag counts are cached for the current frame only, so one
-- refresh asks the game once per item however many rows need it.
---------------------------------------------------------------------------
local cache, cacheTime = {}, nil
local function Have(r)
    local now = GetTime()
    if now ~= cacheTime then wipe(cache); cacheTime = now end
    local key = tonumber(r.id) or r.name
    local n = cache[key]
    if n == nil then
        n = 0
        if api.ItemCount then
            local ok, c = pcall(api.ItemCount, key)
            if ok and not api.IsSecret(c) then n = tonumber(c) or 0 end
        end
        cache[key] = n
    end
    return n
end

-- `offered` (optional): { ids = {[id] = qty}, names = {[name] = qty} } for
-- what the customer has put in the trade.
-- Returns status, parts:
--   "ready"   your bags cover it and this character knows the recipe
--   "after"   only with their offered mats (usable once the trade is done)
--   "short"   not enough even so (or recipe not known/scanned)
--   "unknown" mats not learned yet (open Enchanting once)
-- parts: { {name, have, theirs, need, byName}, ... }
function ns.EnchantMatsStatus(name, offered)
    local list = MatsFor(name)
    if not list then return "unknown", nil end
    local bagsOk, allOk, parts = true, true, {}
    for _, r in ipairs(list) do
        if type(r) == "table" and type(r.name) == "string" then
            local need = tonumber(r.count) or 1
            local have = Have(r)
            local theirs = 0
            if offered then
                theirs = (tonumber(r.id) and offered.ids[tonumber(r.id)]) or offered.names[r.name] or 0
            end
            if have < need then bagsOk = false end
            if have + theirs < need then allOk = false end
            parts[#parts + 1] = { name = r.name, have = have, theirs = theirs, need = need, byName = not tonumber(r.id) }
        end
    end
    if #parts == 0 then return "unknown", nil end
    local known = ns.EnchantKnown and ns.EnchantKnown(name)
    if bagsOk and known == true then return "ready", parts end
    if allOk and offered and known == true then return "after", parts end
    return "short", parts
end

-- "Large Brilliant Shard 3/4, Righteous Orb 2/2" (green when covered).
function ns.EnchantMatsText(parts, withTheirs)
    if not parts then return nil end
    local out = {}
    for _, p in ipairs(parts) do
        local got = p.have + (withTheirs and p.theirs or 0)
        local col = got >= p.need and "|cff40ff40" or "|cffff7070"
        local s = p.name .. " " .. col .. got .. "/" .. p.need .. "|r"
        if withTheirs and p.theirs > 0 then s = s .. " |cff999999(" .. p.theirs .. " theirs)|r" end
        if p.byName then s = s .. "|cff999999*|r" end
        out[#out + 1] = s
    end
    return table.concat(out, ", ")
end

---------------------------------------------------------------------------
-- Trade window panel
---------------------------------------------------------------------------
local EQUIP_SLOT = {
    INVTYPE_FEET = { Boots = true }, INVTYPE_WRIST = { Bracer = true },
    INVTYPE_HAND = { Gloves = true }, INVTYPE_CHEST = { Chest = true },
    INVTYPE_ROBE = { Chest = true }, INVTYPE_CLOAK = { Cloak = true },
    INVTYPE_SHIELD = { Shield = true },
    INVTYPE_2HWEAPON = { ["2H Weapon"] = true, Weapon = true },
    INVTYPE_WEAPON = { Weapon = true }, INVTYPE_WEAPONMAINHAND = { Weapon = true },
    INVTYPE_WEAPONOFFHAND = { Weapon = true },
    -- This client's extra enchants: "Enchant Necklace - ..." and
    -- "Enchant Off-Hand - ..." (held-in-off-hand items).
    INVTYPE_NECK = { Necklace = true }, INVTYPE_HOLDABLE = { ["Off-Hand"] = true },
}

local panel
local function CreatePanel()
    if not TradeFrame then return nil end   -- a replacement trade UI: skip
    -- Parented to the trade window, so it hides with it whatever happens.
    local f = CreateFrame("Frame", "PoogeyToolsMatsPanel", TradeFrame,
        BackdropTemplateMixin and "BackdropTemplate" or nil)
    -- Placed under the trade window by PlacePanel (not beside it, where
    -- the Enchanting window opens).
    f:SetWidth(250)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(ns.Skin.Color("window"))
    end
    f.title = f:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    f.title:SetPoint("TOPLEFT", 10, -10)
    f.title:SetPoint("TOPRIGHT", -10, -10)
    f.title:SetJustifyH("LEFT")
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6)
    f.text:SetPoint("TOPRIGHT", f.title, "BOTTOMRIGHT", 0, -6)
    f.text:SetJustifyH("LEFT")
    f.text:SetJustifyV("TOP")
    -- Change: they want another enchant now, or it was read wrong.
    f.title:SetPoint("TOPRIGHT", -74, -10)
    if f.title.SetWordWrap then f.title:SetWordWrap(false) end
    f.text:SetPoint("TOPRIGHT", f.title, "BOTTOMRIGHT", 64, -6)
    local change = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    change:SetSize(60, 20)
    change:SetPoint("TOPRIGHT", -8, -6)
    change:SetText("Change")
    change:SetScript("OnClick", ns.Safe(function()
        if f.target and ns.EnchantFixOpen then ns.EnchantFixOpen(f.target, { trading = true }) end
    end))
    change:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Change what they asked for, when they want another enchant after all (or it was read wrong). "
            .. "Pick the new one in the list that opens. Nothing is sent to them, and it doesn't put an enchant on their item.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    change:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Button(change)
    f:Hide()
    ns.Skin.Panel(f)
    ns.Skin.Fonts(f, 0)
    return f
end

local function Enabled()
    return ns.db and ns.TradeWorking and ns.TradeWorking()
        and ns.TradeSettings and ns.TradeSettings().matsPanel ~= false
end

-- What the customer has put in the trade, and the item to enchant.
local function Offered()
    local offered, loading = { ids = {}, names = {} }, false
    for slot = 1, TRADE_SLOTS do
        local id, name, qty = api.TradeTargetItem(slot)
        if id == "loading" then
            loading = true
        elseif name then
            if id then offered.ids[id] = (offered.ids[id] or 0) + qty end
            offered.names[name] = (offered.names[name] or 0) + qty
        end
    end
    local slot7 = (type(TRADE_ENCHANT_SLOT) == "number" and TRADE_ENCHANT_SLOT) or ENCHANT_SLOT
    local id, _, _, link = api.TradeTargetItem(slot7)
    return offered, loading, id ~= "loading" and link or nil
end

local function AnyOffered(offered)
    return next(offered.names) ~= nil
end

local function StatusLine(name, offered)
    local label = ns.EnchantLabel and ns.EnchantLabel(name) or name
    local known = ns.EnchantKnown and ns.EnchantKnown(name)
    if known == false then
        return "|cffff5050" .. label .. "|r: not in your enchant list"
    end
    local status, parts = ns.EnchantMatsStatus(name, offered)
    if status == "unknown" then
        return "|cffffd100" .. label .. "|r: mats unknown (open Enchanting once)"
    elseif status == "ready" then
        return "|cff40ff40" .. label .. " - ready|r"
    elseif known == nil then
        -- Mats may be fine, but this character's recipes were never read.
        return "|cffffd100" .. label .. "|r: " .. ns.EnchantMatsText(parts, true)
            .. " |cff999999(open Enchanting on this character)|r"
    elseif status == "after" then
        return "|cff66bbff" .. label .. " - ready after this trade|r\n   "
            .. ns.EnchantMatsText(parts, true)
    end
    return "|cffffd100" .. label .. "|r: " .. ns.EnchantMatsText(parts, true)
end

UpdatePanel = function()
    if not panel or not panel:IsShown() and not panel.wanted then return end
    local target = panel.target
    if not Enabled() or not target or not (TradeFrame and TradeFrame:IsShown()) then
        panel:Hide()
        return
    end
    local offered, loading, itemLink = Offered()
    local wants = ns.TradeWantsFor and ns.TradeWantsFor(target) or {}
    local lines, anyAfter = {}, false

    if itemLink then lines[#lines + 1] = "Their item: " .. itemLink end
    if #wants > 0 then
        lines[#lines + 1] = "|cffffffffAsked for:|r"
        local got = ns.TradeGotten and ns.TradeGotten(target) or nil
        for _, name in ipairs(wants) do
            local line = (got and got[name])
                and ("|cff888888" .. (ns.EnchantLabel and ns.EnchantLabel(name) or name) .. " - done already|r")
                or StatusLine(name, offered)
            if line:find("ready after this trade", 1, true) then anyAfter = true end
            lines[#lines + 1] = line
        end
    end
    -- Always there with a buyer, so Change is too.
    local buyer = not (ns.TradeIsOwnChar and (ns.TradeIsOwnChar(target) or ns.TradeIsOwnChar((target:gsub("%-.*$", "")))))
    if #wants == 0 and buyer then
        lines[#lines + 1] = "|cffffffffAsked for:|r |cff999999no enchant named yet|r"
    end
    -- What this trade will be saved as (Trades, Sales): the enchant that's
    -- really on their item, whatever they asked for.
    local slot7 = (type(TRADE_ENCHANT_SLOT) == "number" and TRADE_ENCHANT_SLOT) or ENCHANT_SLOT
    local _, giving = ns.TradeGivenEnchant()
    if giving and api.TradeTargetEnchant(slot7) then
        lines[#lines + 1] = "|cffffffffYou're giving:|r |cff40ff40" .. giving .. "|r"
    end

    -- Known enchants their mats could make (at least one reagent theirs).
    if AnyOffered(offered) then
        -- Limit to their item's slot. Unfiltered only when we can't tell
        -- (no item, or not loaded yet); a slot with no enchants here (a
        -- helmet, say) gets no suggestions.
        local slots
        local equipLoc = itemLink and api.ItemEquipLoc(itemLink)
        if equipLoc then slots = EQUIP_SLOT[equipLoc] or {} end
        local asked = {}
        for _, n in ipairs(wants) do asked[n] = true end
        local known = ns.CurrentChar().enchants
        local found = {}
        if type(known) == "table" then
            for name in pairs(known) do
                local slot = type(name) == "string" and name:match("^Enchant (.-) %- ")
                if not asked[name] and slot and (not slots or slots[slot]) then
                    local status, parts = ns.EnchantMatsStatus(name, offered)
                    if (status == "ready" or status == "after") and parts then
                        local theirs = 0
                        for _, p in ipairs(parts) do theirs = theirs + math.min(p.theirs, p.need) end
                        if theirs > 0 then
                            found[#found + 1] = { name = name, theirs = theirs, after = status == "after" }
                        end
                    end
                end
            end
        end
        table.sort(found, function(a, b)
            if a.theirs ~= b.theirs then return a.theirs > b.theirs end
            return a.name < b.name
        end)
        if #found > 0 then
            lines[#lines + 1] = "|cffffffffTheir mats could make:|r"
            for i = 1, math.min(#found, MAX_SUGGEST) do
                local e = found[i]
                lines[#lines + 1] = "  " .. (ns.EnchantLabel and ns.EnchantLabel(e.name) or e.name)
                    .. (e.after and " |cff66bbff(after this trade)|r" or "")
                if e.after then anyAfter = true end
            end
        end
    end
    if loading then lines[#lines + 1] = "|cff999999(loading items...)|r" end
    if anyAfter then
        lines[#lines + 1] = "|cff999999Mats in the trade window can't be used until it's done: "
            .. "accept, then trade again to enchant.|r"
    end

    -- Nothing useful to say (no tags, and nothing their items could make).
    local useful = #wants > 0 or buyer
    for _, l in ipairs(lines) do
        if l:find("Their mats could make", 1, true) then useful = true end
    end
    if not useful then
        panel:Hide()
        return
    end
    PlacePanel()                        -- sets the width the text wraps to
    panel.title:SetText("Mats - " .. target)
    panel.text:SetText(table.concat(lines, "\n"))
    panel:SetHeight(panel.text:GetStringHeight() + panel.title:GetStringHeight() + 28)
    panel:Show()
end

-- What they want was changed (EnchantFix.lua): show it straight away.
function ns.TradeMatsRedraw()
    UpdatePanel()
    UpdatePopup()
end

-- Always noted, so switching working (or the Setup box) on mid-trade
-- shows the panel at the next refresh; UpdatePanel decides.
ns.On("TRADE_SHOW", function()
    panel = panel or CreatePanel()
    if not panel then return end
    local who = UnitName("NPC")
    if api.IsSecret(who) then return end
    -- Named like Requests name them ("Name-Realm" for another realm).
    panel.target = (ns.TradePartnerName and ns.TradePartnerName())
        or (type(who) == "string" and (Ambiguate and Ambiguate(who, "none") or who:gsub("%-.*$", "")) or nil)
    panel.wanted = true
    UpdatePanel()
end)
ns.On("TRADE_CLOSED", function()
    if panel then
        panel.wanted, panel.target = nil, nil
        panel:Hide()
    end
end)
for _, ev in ipairs({ "TRADE_TARGET_ITEM_CHANGED", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_UPDATE", "BAG_UPDATE",
        "TRADE_ACCEPT_UPDATE", "TRADE_MONEY_CHANGED" }) do   -- money: the Tip? button
    ns.On(ev, Refresh)
end

---------------------------------------------------------------------------
-- Enchant popup: when the other player puts an item in "Will not be
-- traded", list your enchants for that slot with their mats status.
-- Clicking a row casts the recipe through your open Enchanting window
-- (/cast can't reach profession recipes on this client) and aims it at
-- their item, so a cast only ever comes from your own click.
-- It's parented to UIParent, placed by numbers, and only shown, moved or
-- hidden out of combat.
---------------------------------------------------------------------------
local POPUP_ROWS = 8
local ROW_H = 18
local ROWS_TOP = 30                 -- first row's distance from the popup's top
local popup, popupTried, popupDirty

local function InCombat()
    return InCombatLockdown and InCombatLockdown() and true or false
end

local function PopupEnabled()
    return ns.db and type(ns.db.settings) == "table" and ns.db.settings.enchantPopup ~= false
end

-- Ready first, then mats unknown, then "after this trade", then short.
local RANK = { ready = 1, unknown = 2, after = 3, short = 4 }
local ARMED = { ready = true, unknown = true }


-- Known enchants for the item's slot, asked-for ones first. nil when the
-- slot can't be told or has no enchants.
-- `got` (optional): { [recipe] = true } given to them already in this job:
-- those lose the asked star and say "(done)".
local function SlotEnchants(itemLink, offered, wants, got)
    local slots = EQUIP_SLOT[api.ItemEquipLoc(itemLink) or ""]
    local known = ns.CurrentChar().enchants
    if not slots or type(known) ~= "table" then return nil end
    local asked = {}
    for _, n in ipairs(wants) do
        if not (got and got[n]) then asked[n] = true end
    end
    local list = {}
    for name in pairs(known) do
        local slot = type(name) == "string" and name:match("^Enchant (.-) %- ")
        if slot and slots[slot] then
            local status, parts = ns.EnchantMatsStatus(name, offered)
            list[#list + 1] = {
                name = name, status = status, parts = parts, asked = asked[name] or false,
                given = (got and got[name]) and true or nil,
                label = ns.EnchantLabel and ns.EnchantLabel(name) or name,
                skill = ns.EnchantSkillNeeded and ns.EnchantSkillNeeded(name) or 0,
            }
        end
    end
    -- Asked for, then ones there are mats for, best recipes first: only
    -- POPUP_ROWS fit, and bracers alone have some 30 recipes.
    table.sort(list, function(a, b)
        if a.asked ~= b.asked then return a.asked end
        if (a.status == "short") ~= (b.status == "short") then return b.status == "short" end
        if a.skill ~= b.skill then return a.skill > b.skill end
        local ra, rb = RANK[a.status] or 9, RANK[b.status] or 9
        if ra ~= rb then return ra < rb end
        return a.label < b.label
    end)
    return list
end

local function RowText(e)
    local star = e.asked and "|cffffd100*|r " or ""
    if e.given then star = star .. "|cff888888(done)|r " end
    if e.status == "ready" then
        return star .. "|cff40ff40" .. e.label .. "|r"
    elseif e.status == "after" then
        return star .. "|cff66bbff" .. e.label .. "|r |cff999999(after this trade)|r"
    elseif e.status == "unknown" then
        return star .. "|cffffd100" .. e.label .. "|r |cff999999(mats unknown)|r"
    end
    return star .. "|cffff7070" .. e.label .. "|r |cff999999(missing mats)|r"
end

local function RowTooltip(row)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(e.label)
    local item = (popup and popup.itemLink) or "their item"
    if e.status == "ready" or e.status == "unknown" then
        GameTooltip:AddLine("Click to enchant their item (" .. item .. ") with " .. e.name
            .. ". If it already has an enchant, click again to replace it. Click again once it's on "
            .. "their item to accept the trade. Uses mats from your bags.",
            1, 1, 1, true)
        GameTooltip:AddLine("Your Enchanting window must be open.", 1, 0.82, 0, true)
        GameTooltip:AddLine("If the glowing hand stays on your cursor, click their item in the "
            .. "\"Will not be traded\" slot. The enchant goes on when you both click Trade.", 0.7, 0.7, 0.7, true)
    elseif e.status == "after" then
        GameTooltip:AddLine("Needs the mats they've put in the trade. Accept this trade, "
            .. "then trade again to enchant. Clicking does nothing.", 0.4, 0.73, 1, true)
    else
        GameTooltip:AddLine("You're missing mats for this one. Clicking does nothing.", 1, 0.44, 0.44, true)
    end
    if e.asked then GameTooltip:AddLine("* They asked for this one.", 1, 0.82, 0, true) end
    if e.given then GameTooltip:AddLine("Done already: you gave them this, or another enchant they asked for on this kind of item, in an earlier trade.", 0.6, 0.6, 0.6, true) end
    if e.status == "unknown" then
        GameTooltip:AddLine("Open your Enchanting window once so the mats can be checked.", 0.7, 0.7, 0.7, true)
    elseif e.parts then
        GameTooltip:AddLine(ns.EnchantMatsText(e.parts, true), 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
end

-- Chat from the popup stays quiet: only when something needs you or went
-- wrong, and never the same line twice within 5 seconds.
local said = {}
local function Say(text)
    local now = GetTime()
    if said[text] and now - said[text] < 5 then return end
    said[text] = now
    ns.Print(text)
end

-- Aiming a just-started cast at their item. Armed only by a row click, one
-- attempt per click, checked every 0.05s for up to AIM_WAIT seconds:
--   * it's done (quietly) when the enchant shows on their item, when the
--     game asks whether to replace their current enchant (its own Yes/No
--     popup: never answered here), or when the cast is under way;
--   * it aims once as soon as the glowing hand shows, or after AIM_FORCE
--     seconds anyway (SpellIsTargeting may not report the hand here);
--   * if none of that happens, one line says what to do.
-- While it's armed, more row clicks don't re-cast.
local AIM_WAIT, AIM_FORCE = 2, 0.3
local aim                  -- { slot, name, label, startT, before, aimed, confirm } while armed
local aimErrorShown
local confirmFor           -- { name, untilT }: the enchant the replace question is about
local replaceSeen          -- { which, untilT }: the game's replace question event was seen
local lastCast             -- name of the enchant the popup last cast in this trade
local popupFound           -- the replace popup has been found by name on this client
local function ReportAimError(ok, err)
    if ok then return end
    if not aimErrorShown then
        aimErrorShown = true
        Say("couldn't aim the enchant at their item (" .. tostring(err) .. ").")
    end
    Say("click their item in \"Will not be traded\" to put the enchant on.")
end

local function Casting()
    if not UnitCastingInfo then return false end
    local ok, name = pcall(UnitCastingInfo, "player")
    return ok and name ~= nil and true or false
end

-- Returns true when the attempt is over.
local function TryAim()
    if not aim then return true end
    if not (TradeFrame and TradeFrame:IsShown()) then
        aim = nil
        return true
    end
    local now = GetTime()
    local enchant = api.TradeTargetEnchant(aim.slot)
    local seen = api.ReplaceEnchantAsked()
    if seen then popupFound = true end
    if aim.confirm or seen then
        confirmFor = { name = aim.name, untilT = now + 30 }   -- a second click on that row answers Yes
        aim = nil
        return true
    end
    if (enchant and enchant ~= aim.before) or Casting() then
        aim = nil
        return true
    end
    if not aim.aimed and (api.SpellTargeting() or now - aim.startT >= AIM_FORCE) then
        aim.aimed = true
        local ok, err = api.TargetTradeItem(aim.slot, true)
        if not ok then
            aim = nil
            ReportAimError(ok, err)
            return true
        end
    end
    if now - aim.startT > AIM_WAIT then
        local label = aim.label
        aim = nil
        if api.SpellTargeting() then
            Say("click their item in \"Will not be traded\" to put the enchant on.")
        else
            Say(label .. " didn't go on. If the glowing hand is on your cursor, click their item in "
                .. "\"Will not be traded\"; if not, check it's in your open Enchanting window.")
        end
        return true
    end
    return false
end

local AimLoop
AimLoop = ns.Safe(function()
    if not TryAim() then C_Timer.After(0.05, AimLoop) end
end)

-- The game's "replace the current enchant?" question: the attempt worked
-- and now waits for your Yes, so nothing more is said.
-- The event is remembered too (10s), in case the popup itself can't be
-- found by name on this client.
local function ReplaceAsked(event)
    replaceSeen = { which = event, untilT = GetTime() + 10 }
    if aim then aim.confirm = true end
end
for _, ev in ipairs(api.REPLACE_POPUPS) do ns.On(ev, ReplaceAsked) end
-- Their item changed (the enchant went on, or a new item): the question is over.
ns.On("TRADE_TARGET_ITEM_CHANGED", function() replaceSeen = nil end)
ns.On("CURRENT_SPELL_CAST_CHANGED", function() if aim then TryAim() end end)
ns.On("TRADE_CLOSED", function() aim, confirmFor, lastCast, replaceSeen = nil, nil, nil, nil end)

-- A row click: casts the enchant through the open Enchanting window, then
-- aims it at their item.
local function CastRow(row)
    local e = row.entry
    if not e then return end
    -- Second click on the same row while the game asks "replace the current
    -- enchant?": that's your Yes. Only ever from this click.
    local asked, which = api.ReplaceEnchantAsked()
    if asked then popupFound = true end
    -- The popup has been found by name before and isn't up now: the
    -- question was answered (Yes or No), so the remembered event is stale.
    if not asked and popupFound then replaceSeen = nil end
    if not asked and replaceSeen and GetTime() < replaceSeen.untilT then
        asked, which = true, replaceSeen.which    -- only the event was seen
    end
    if asked then
        local pendingName = (aim and aim.name) or (confirmFor and GetTime() < confirmFor.untilT
            and confirmFor.name) or lastCast
        if pendingName == e.name then
            aim, confirmFor, replaceSeen = nil, nil, nil
            if not api.ConfirmReplaceEnchant(which) then
                Say("click Yes on the game's question to replace their enchant.")
            end
            return
        end
        -- Another row: the question is still open.
        Say("the game is asking whether to replace their enchant: answer it first.")
        return
    end
    local slot = (type(TRADE_ENCHANT_SLOT) == "number" and TRADE_ENCHANT_SLOT) or ENCHANT_SLOT
    -- Clicking the enchant you just cast again, once it shows on their
    -- item, accepts the trade on your side (like the Accept trade button).
    -- Only from this click, only for that row, never the click that cast,
    -- and never while a replace question is open (handled above).
    if lastCast == e.name and not (aim and aim.confirm) and api.TradeTargetEnchant(slot) then
        aim = nil
        api.AcceptTrade()
        return
    end
    if aim then return end              -- a cast from the last click is still on its way
    if e.status == "after" then
        Say(e.label .. " needs the mats they put in: accept, then trade again.")
        return
    elseif not ARMED[e.status] then
        Say("you're missing mats for " .. e.label .. ".")
        return
    end
    if InCombat() then
        Say("can't enchant in combat.")
        return
    end
    -- The glowing hand is already waiting (a cast started earlier): this
    -- click aims it at their item.
    if api.SpellTargeting() then
        ReportAimError(api.TargetTradeItem(slot))
        return
    end
    local before = api.TradeTargetEnchant(slot)
    if not api.CastEnchant(e.name) then
        Say("open your Enchanting window, then click " .. e.label .. " again.")
        return
    end
    confirmFor = nil
    lastCast = e.name
    given.cast = e.name
    aim = { slot = slot, name = e.name, label = e.label, startT = GetTime(), before = before }
    if api.SpellTargeting() then
        -- The hand is already there: aim it during this click.
        aim.aimed = true
        local ok, err = api.TargetTradeItem(slot)
        if not ok then
            aim = nil
            ReportAimError(ok, err)
            return
        end
    end
    -- Usually the hand appears a moment after the cast starts; the loop
    -- aims it then, and stays quiet once the enchant (or the game's
    -- replace question) shows up.
    C_Timer.After(0.05, AimLoop)
end

-- Only called out of combat.
local function CreatePopup()
    if not (TradeFrame and InCombatLockdown) or InCombat() then return nil end
    local f = CreateFrame("Frame", "PoogeyToolsEnchantPopup", UIParent,
        BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetWidth(250)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(ns.Skin.Color("window"))
    end
    f.title = f:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    f.title:SetPoint("TOPLEFT", 10, -10)
    f.title:SetPoint("TOPRIGHT", -26, -10)
    f.title:SetJustifyH("LEFT")
    if f.title.SetWordWrap then f.title:SetWordWrap(false) end   -- one line: rows sit below it

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function()
        if InCombat() then return end
        f.closed = true
        f:Hide()
    end)
    close:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Hide this popup until the next trade.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    close:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Close(close)

    f.rows = {}
    for i = 1, POPUP_ROWS do
        local b = CreateFrame("Button", nil, f)
        b:SetHeight(ROW_H)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -ROWS_TOP - (i - 1) * ROW_H)
        b:SetPoint("RIGHT", f, "RIGHT", -10, 0)
        b:RegisterForClicks("AnyUp")
        b:SetScript("OnClick", ns.Safe(CastRow))
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", 2, 0)
        b.text:SetPoint("RIGHT", -2, 0)
        b.text:SetJustifyH("LEFT")
        if b.text.SetWordWrap then b.text:SetWordWrap(false) end
        b:SetScript("OnEnter", RowTooltip)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        b:Hide()
        f.rows[i] = b
    end
    f.more = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.more:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -ROWS_TOP - POPUP_ROWS * ROW_H)
    f.more:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    f.more:SetJustifyH("LEFT")
    -- The short form's one line (no item to enchant, or none you know).
    f.note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.note:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -ROWS_TOP)
    f.note:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    f.note:SetJustifyH("LEFT")
    f.note:Hide()

    -- Accept trade: only from your click, never from an event or a row.
    local accept = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    accept:SetHeight(22)
    accept:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 8)
    accept:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 8)
    accept:SetScript("OnClick", ns.Safe(function() api.AcceptTrade() end))
    accept:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Accepts the trade on your side (same as the Trade button). "
            .. "They still have to accept on theirs.", 1, 1, 1, true)
        if not self:IsEnabled() then
            GameTooltip:AddLine("Put an enchant on their item first.", 1, 0.82, 0, true)
        elseif f.short then
            GameTooltip:AddLine("Check what they put in first: this accepts the trade as it is.",
                1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end)
    accept:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Button(accept)
    f.accept = accept

    -- Tip?: whispers your tip nudge (Settings) to who you're trading.
    -- Only from your click, once per person per 10 min; a blank message hides it.
    local TIP_W = 62
    local function TipMsg()
        local s = ns.TradeSettings and ns.TradeSettings()
        local m = s and type(s.tipAsk) == "string" and strtrim(s.tipAsk) or ""
        return m ~= "" and m or nil
    end
    local function TheirGold()
        local m = api.TradeMoney and api.TradeMoney()
        return (type(m) == "number" and not api.IsSecret(m)) and m or 0
    end
    local tip = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    tip:SetSize(TIP_W, 22)
    tip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 8)
    -- Once per person per 10 minutes, even across trades (no repeat nudges).
    local ASK_AGAIN = 600
    local askedAt = {}
    local function Asked(who)
        return who and askedAt[who] and GetTime() - askedAt[who] < ASK_AGAIN or false
    end
    -- Live once the enchant is on their item and they've put in no gold.
    local function EnchantOn()
        local slot = (type(TRADE_ENCHANT_SLOT) == "number" and TRADE_ENCHANT_SLOT) or ENCHANT_SLOT
        return api.TradeTargetEnchant(slot) and true or false
    end
    tip:SetScript("OnClick", ns.Safe(function()
        local who, msg = panel and panel.target, TipMsg()
        if not who or not msg or Asked(who) or not ns.TradeWhisper then return end
        if not EnchantOn() or TheirGold() > 0 then return end
        askedAt[who] = GetTime()    -- set first: a double-click sends nothing more
        if not ns.TradeWhisper(msg, who) then askedAt[who] = nil end
        f.UpdateTip()
    end))
    tip:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local who, msg = panel and panel.target, TipMsg()
        GameTooltip:AddLine("Whispers " .. (who or "them") .. ": \"" .. (msg or "") .. "\"", 1, 1, 1, true)
        GameTooltip:AddLine("Once per person (again after 10 minutes), only from your click.", 0.6, 0.6, 0.6, true)
        local gold = TheirGold()
        if Asked(who) then
            GameTooltip:AddLine("You've already asked " .. (who or "them") .. ".", 1, 0.82, 0, true)
        elseif gold > 0 then
            GameTooltip:AddLine("They've put in " .. (ns.FormatMoney and ns.FormatMoney(gold) or (gold .. "c"))
                .. " already.", 1, 0.82, 0, true)
        elseif not EnchantOn() then
            GameTooltip:AddLine("Works once the enchant is on their item.", 1, 0.82, 0, true)
        end
        GameTooltip:AddLine("Change it, or blank it to hide this button, under Settings.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    tip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Button(tip)
    f.tip = tip
    -- Shows Tip? only with a message and someone to send it to; Accept
    -- takes the whole row otherwise.
    function f.UpdateTip()
        local show = not f.short and TipMsg() and panel and panel.target and true or false
        accept:ClearAllPoints()
        accept:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 8)
        accept:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", show and -(14 + TIP_W) or -10, 8)
        if not show then tip:Hide(); return end
        local asked = Asked(panel.target)
        tip:SetText(asked and "Asked" or "Tip?")
        if asked or not EnchantOn() or TheirGold() > 0 then tip:Disable() else tip:Enable() end
        tip:Show()
    end
    f:Hide()
    -- The mats panel moves under the popup while it's up, back up after.
    f:SetScript("OnShow", ns.Safe(function() PlacePanel() end))
    f:SetScript("OnHide", ns.Safe(function() PlacePanel() end))
    -- Only the popup and its fonts are skinned: rows keep their own scripts.
    ns.Skin.Panel(f)
    ns.Skin.Fonts(f, 1)
    return f
end

local function DisarmAll()
    if not popup then return end
    for _, row in ipairs(popup.rows) do
        row.entry = nil
    end
end

local function HidePopup()
    if not popup or InCombat() then return end
    DisarmAll()
    popup:Hide()
end

local POPUP_W = 250
local BESIDE_W = 320                -- beside Conversations: room for long names
local GAP = 4
local SHORT_H = ROWS_TOP + 16 + 10 + 28     -- title, one line, Accept
local ENCHANT_FRAMES = { "ProfessionsFrame", "TradeSkillFrame", "CraftFrame", "TradeFrame" }
local winHooked

local function BesideEnabled()
    -- Off by default (nil = off): the popup hangs under the trade window,
    -- which you can now drag anywhere (MoveFrames.lua).
    return ns.db and type(ns.db.settings) == "table" and ns.db.settings.enchantPopupBeside == true
end

-- A frame's rectangle in UIParent's units: left, bottom, right, top.
local function Rect(fr)
    local l, b, w, h = fr:GetRect()
    if not (l and b and w and h) then return nil end
    local s = fr:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return l * s, b * s, (l + w) * s, (b + h) * s
end

-- True when the box would cover your open Enchanting window, or the
-- game's trade window (you check their slots there).
local function CoversEnchanting(l, b, r, t)
    for _, name in ipairs(ENCHANT_FRAMES) do
        local fr = _G[name]
        if type(fr) == "table" and fr.IsVisible and fr:IsVisible() then
            local l2, b2, r2, t2 = Rect(fr)
            if l2 and l < r2 and r > l2 and b < t2 and t > b2 then return true end
        end
    end
    return false
end

-- Which side of the Working window a popup `h` tall fits on (on screen,
-- off the Enchanting window): "right", "left", or nil for neither.
local function BesideSide(win, h)
    local l, _, r, t = Rect(win)
    if not l then return nil end
    local sw = UIParent:GetWidth()
    local b = t - h
    -- Running off the bottom would get it pushed up, maybe onto a window.
    if b < 0 then return nil end
    if r + GAP + BESIDE_W <= sw and not CoversEnchanting(r + GAP, b, r + GAP + BESIDE_W, t) then
        return "right"
    end
    if l - GAP - BESIDE_W >= 0 and not CoversEnchanting(l - GAP - BESIDE_W, b, l - GAP, t) then
        return "left"
    end
    return nil
end

-- The Working window while the popup may sit beside it, else nil. Moving,
-- resizing, hiding or showing it places the popup again.
local function WorkWindow()
    local win = BesideEnabled() and ns.TradeWorkWindow and ns.TradeWorkWindow()
    if not win then return nil end
    if not winHooked and win.HookScript then
        winHooked = true
        local function Again()
            if popup and TradeFrame and TradeFrame:IsShown() then UpdatePopup() end
        end
        for _, s in ipairs({ "OnDragStop", "OnSizeChanged", "OnHide", "OnShow" }) do
            win:HookScript(s, ns.Safe(Again))
        end
    end
    return win
end

-- The mats panel goes under the trade window, as wide as it, or under the
-- enchant popup when that's showing. Not clamped: if a tall stack runs off
-- the bottom of the screen, being pushed up would hide it behind the popup.
PlacePanel = function()
    if not panel or not TradeFrame then return end
    local anchor = (popup and popup:IsShown()) and popup or TradeFrame
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -4)
    panel:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -4)
end

-- Beside the Working window (`side` from BesideSide), else under the trade
-- window, as wide as it (the Enchanting window opens to the side). Always
-- placed by numbers on UIParent, never anchored to another frame: the mats
-- panel (part of the game's trade window) hangs from the popup, and the
-- game refuses to anchor the popup to anything else then, so it never
-- showed. Beside the Working window it's placed again when you let go of
-- that window after a drag or resize.
local function PlacePopup(win, side)
    if win and side then
        local l, _, r, t = Rect(win)
        if l then
            local x = (side == "right") and (r + GAP) or (l - GAP - BESIDE_W)
            local ok = pcall(function()
                popup:SetWidth(BESIDE_W)
                popup:ClearAllPoints()
                popup:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, t)
            end)
            if ok then return true end
        end
    end
    local x, y = TradeFrame:GetLeft(), TradeFrame:GetBottom()
    if not x or not y then return false end
    local s = TradeFrame:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local w = TradeFrame:GetWidth()
    popup:SetWidth((w and w > 0) and w * s or POPUP_W)
    popup:ClearAllPoints()
    popup:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x * s, (y - 4) * s)
    return true
end

UpdatePopup = function()
    if not popup then return end
    if InCombat() then popupDirty = true; return end
    popupDirty = false
    if not PopupEnabled() or popup.closed or not (TradeFrame and TradeFrame:IsShown()) then
        HidePopup()
        return
    end
    local offered, _, itemLink = Offered()
    local wants = (panel and panel.target and ns.TradeWantsFor and ns.TradeWantsFor(panel.target)) or {}
    local got = panel and panel.target and ns.TradeGotten and ns.TradeGotten(panel.target) or nil
    local list = itemLink and SlotEnchants(itemLink, offered, wants, got)
    local full = list and #list > 0
    local shown = full and math.min(#list, POPUP_ROWS) or 0
    local extra = full and (#list - shown) or 0
    local h = full and (ROWS_TOP + shown * ROW_H + (extra > 0 and 14 or 0) + 10 + 28) or SHORT_H
    -- Beside the Working window when it's up and a side is free.
    local win = WorkWindow()
    local side = win and BesideSide(win, h)
    -- Nothing to enchant: the short form (just Accept) shows only beside
    -- the Working window, where the game's own Trade button is far away.
    if not full and not side then
        HidePopup()
        return
    end
    popup.itemLink = itemLink
    popup.short = not full
    if full then
        popup.title:SetText("Enchant " .. itemLink)
        popup.note:Hide()
    else
        local who = panel and panel.target
        popup.title:SetText(who and ("Trade with " .. who) or "Trade")
        popup.note:SetText(itemLink and "No enchants you know for their item."
            or "No item to enchant (mats or gold only).")
        popup.note:Show()
    end
    for i, row in ipairs(popup.rows) do
        local e = full and list[i] or nil
        row.entry = e
        if e then
            row.text:SetText(RowText(e))
            row:Show()
        else
            row:Hide()
        end
    end
    popup.more:SetText(extra > 0 and ("+" .. extra .. " more in your Enchanting window") or "")
    if not PlacePopup(win, side) then
        HidePopup()
        return
    end
    -- With an item, Accept is live once an enchant is waiting on it. With
    -- nothing to enchant, it's live straight away (still only your click).
    popup.UpdateTip()   -- first: Accept's text depends on whether Tip? shows
    local slot = (type(TRADE_ENCHANT_SLOT) == "number" and TRADE_ENCHANT_SLOT) or ENCHANT_SLOT
    if not full or api.TradeTargetEnchant(slot) then
        popup.accept:SetText("Accept trade")
        popup.accept:Enable()
    else
        popup.accept:SetText(popup.tip and popup.tip:IsShown() and "Enchant first" or "Accept trade (enchant first)")
        popup.accept:Disable()
    end
    popup:SetHeight(h)
    popup:Show()
    -- A tooltip open on a row that just changed shows the new enchant.
    local owner = GameTooltip:IsShown() and GameTooltip:GetOwner()
    if owner and owner.entry and owner:GetParent() == popup then RowTooltip(owner) end
end

-- The Options checkbox: show or hide it straight away.
function ns.RefreshEnchantPopup()
    if popup then UpdatePopup() end
end

ns.On("TRADE_SHOW", function()
    if not popupTried and not InCombat() then
        popupTried = true
        popup = CreatePopup()
    end
    if popup then popup.closed = nil end
    UpdatePopup()
end)
ns.On("TRADE_CLOSED", function()
    if not popup then return end
    popup.closed = nil
    if InCombat() then popupDirty = true else HidePopup() end
end)
-- The last moment the popup may be hidden before combat locks it: hide it
-- and disarm the rows. It comes back when combat ends if the trade's open.
ns.On("PLAYER_REGEN_DISABLED", function()
    if not popup then return end
    DisarmAll()
    popup:Hide()
end)
ns.On("PLAYER_REGEN_ENABLED", function()
    if popup and (popupDirty or (TradeFrame and TradeFrame:IsShown())) then UpdatePopup() end
end)

---------------------------------------------------------------------------
-- Enchant given: which enchant actually went on their item in a trade.
-- The enchant waiting in "Will not be traded" is read at every trade
-- update; the last one seen is kept until a new trade opens or they swap
-- in a different item (the slots empty out as the trade completes, so an
-- empty read is never trusted). Enchants you cast during the trade (from
-- the popup or your Enchanting window) help name it. Trade.lua and
-- TradeDemand.lua ask ns.TradeGivenEnchant() when a trade completes.
---------------------------------------------------------------------------
local function EnchantSlot()
    return (type(TRADE_ENCHANT_SLOT) == "number" and TRADE_ENCHANT_SLOT) or ENCHANT_SLOT
end

local function Snapshot(event, a1, a2)
    if not (TradeFrame and TradeFrame:IsShown()) then return end
    if event == "TRADE_ACCEPT_UPDATE" then
        -- Someone accepted: the contents are final (any change resets the
        -- accepts), and the slots may empty as it goes through.
        given.closing = (a1 == 1 or a1 == true) or (a2 == 1 or a2 == true)
    end
    -- What they're handing over (slots 1-6 and gold), frozen once both
    -- have accepted: the slots empty out as the trade goes through.
    if not given.closing then
        local items = 0
        for i = 1, TRADE_SLOTS do
            local id, name = api.TradeTargetItem(i)
            if name or id == "loading" then items = items + 1 end
        end
        given.items = items
        local money = api.TradeMoney and api.TradeMoney()
        if money then given.money = money end
    end
    local slot = EnchantSlot()
    local id = api.TradeTargetItem(slot)
    -- They took their item out (before anyone accepted): nothing was given.
    if event == "TRADE_TARGET_ITEM_CHANGED" and a1 == slot and id == nil and not given.closing then
        given.text, given.cast, given.itemID = nil, nil, nil
        return
    end
    if type(id) == "number" and given.itemID and id ~= given.itemID then
        given.text, given.cast = nil, nil       -- a different item: start over
    end
    if type(id) == "number" then given.itemID = id end
    local text = api.TradeTargetEnchant(slot)
    if text then given.text = text end
end

ns.On("TRADE_SHOW", function() given = {} end)
for _, ev in ipairs({ "TRADE_TARGET_ITEM_CHANGED", "TRADE_UPDATE", "TRADE_ACCEPT_UPDATE",
        "TRADE_MONEY_CHANGED" }) do
    ns.On(ev, Snapshot)
end
-- Enchants cast by hand from your Enchanting window while trading.
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
    if unit ~= "player" or not (TradeFrame and TradeFrame:IsShown()) then return end
    if not spellID or api.IsSecret(spellID) then return end
    local name = api.SpellName(spellID)
    if type(name) == "string" and not api.IsSecret(name) and name:find("^Enchant ") then
        given.cast = name
    end
end)

-- A recipe name you know (or have mats for) that matches `text`, which
-- may be the recipe name itself or just its effect ("Crusader"). A bare
-- effect only counts for the kind of item enchanted (given.itemID): "Spell
-- Power" on a necklace isn't the weapon one.
local function KnownRecipe(text)
    if type(text) ~= "string" or text == "" then return nil end
    local known = ns.CurrentChar().enchants
    known = type(known) == "table" and known or {}
    local mats = Mats()
    if known[text] or mats[text] then return text end
    local suffix = " - " .. text
    local slots = given.itemID and EQUIP_SLOT[api.ItemEquipLoc(given.itemID) or ""]
    for _, src in ipairs({ known, mats }) do
        for name in pairs(src) do
            local slot = type(name) == "string" and name:match("^Enchant (.-) %- ")
            if type(name) == "string" and (not slots or not slot or slots[slot]) then
                if name:sub(-#suffix) == suffix then return name end
                if ns.EnchantLabel and ns.EnchantLabel(name) == text then return name end
            end
        end
    end
    return nil
end

-- For the trade that just completed: recipe, shown text. recipe is a
-- known recipe name, or nil when the enchant couldn't be matched to one
-- (then only the text is shown on Requests, never counted on Demand).
-- Both nil when no enchant was seen on their item.
-- For the trade that just completed: how many item stacks they put in
-- (slots that change hands) and their gold in copper (nil if unknown).
function ns.TradeLastOffer()
    return given.items or 0, given.money
end

-- A third value is true when the recipe is the one you actually cast this
-- trade (not guessed from the effect text): Ledger.lua only counts the mats
-- used then.
function ns.TradeGivenEnchant()
    local text = given.text
    if not text then return nil, nil, false end
    -- The enchant you cast this trade, when it fits what the window shows
    -- (a bare effect like "Agility" could be boots or gloves).
    local cast, recipe = given.cast, nil
    if type(cast) == "string" and (cast == text or cast:sub(-#(" - " .. text)) == " - " .. text
            or (ns.EnchantLabel and ns.EnchantLabel(cast) == text)) then
        recipe = cast
    end
    local matched = recipe ~= nil   -- what you cast is what's on their item
    recipe = recipe or KnownRecipe(text)
    if not recipe and type(given.cast) == "string" and given.cast:find("^Enchant ") then
        recipe = given.cast
    end
    if not recipe and text:find("^Enchant ") then recipe = text end
    return recipe, recipe and (ns.EnchantLabel and ns.EnchantLabel(recipe) or recipe) or text,
        matched
end

-- One cast's reagents for a recipe, as new "4x [Illusion Dust]" strings
-- (the item's link when the game has it, else its name), or nil when the
-- recipe or its mats aren't known (learned from your Enchanting window).
function ns.EnchantReagents(recipe)
    local list = MatsFor(recipe)
    if not list then return nil end
    local out = {}
    for _, r in ipairs(list) do
        if type(r) == "table" and type(r.name) == "string" and r.name ~= "" then
            local n = tonumber(r.count) or 1
            local link
            if tonumber(r.id) and GetItemInfo then
                local ok, _, l = pcall(GetItemInfo, tonumber(r.id))
                if ok and type(l) == "string" and not api.IsSecret(l) then link = l end
            end
            out[#out + 1] = (n > 1 and (n .. "x ") or "") .. (link or r.name)
        end
    end
    return #out > 0 and out or nil
end

---------------------------------------------------------------------------
-- What an enchant's mats cost to buy: the Recipe sender shows it, and it
-- goes along when you send someone a recipe. Prices are Auctionator's, from
-- your last auction house scan (ns.AHPrice, ns.AHHistory in Disenchant.lua),
-- or a vendor's for the few mats one sells for less. Mats that bind when
-- picked up can't be bought: you set one price per enchant for those
-- (My BoP prices, BopPrices.lua).
---------------------------------------------------------------------------
do
    -- What a vendor asks for one, in copper, on this client.
    local VENDOR = {
        [10938] = 800,      -- Lesser Magic Essence
        [10940] = 800,      -- Strange Dust
        [247786] = 10,      -- Mote of Magic
        -- The rest is for the Leveling view (Leveling.lua). Seen at vendors in
        -- game, at the full price (some vendors give a discount).
        [159] = 5, [1179] = 25, [1205] = 100, [1645] = 400, [1708] = 200, [2320] = 10, [2321] = 100, [2324] = 25,
        [2325] = 1000, [2594] = 1500, [2596] = 120, [2604] = 50, [2605] = 100, [2678] = 2, [2692] = 40, [2723] = 50,
        [2880] = 100, [3371] = 4, [3372] = 40, [3466] = 2000, [3713] = 160, [3857] = 500, [4289] = 50, [4291] = 500,
        [4340] = 350, [4341] = 500, [4342] = 2500, [4399] = 200, [4400] = 2000, [4470] = 38, [4536] = 5, [4605] = 25,
        [6217] = 124, [6260] = 50, [6261] = 1000, [6530] = 100, [8343] = 2000, [8766] = 800, [8925] = 500, [10284] = 200,
        [10290] = 2500, [10647] = 2000, [10648] = 500, [11291] = 4500, [14341] = 5000, [17034] = 200, [17035] = 400,
        [18256] = 6000, [18567] = 150000,
    }
    -- Below this share of its usual price on earlier days, today's cheapest
    -- one is likely a lone bargain: the rest will cost more.
    local BARGAIN = 0.7
    local MAX_DAYS = 3      -- an auction price older than this isn't told to anyone
    ns.COST_MAX_DAYS = MAX_DAYS

    local function Price(v)
        v = not api.IsSecret(v) and tonumber(v) or nil
        if v and v > 0 and v < math.huge then return v end
        return nil
    end

    -- An item at the auction house: { each, days = how many days old the
    -- price is or nil, listed = how many were for sale or nil, bargain }, or
    -- false. Kept for the current frame: a redraw asks for the same mats
    -- many times.
    local seen, seenAt = {}, nil
    local function Auction(id)
        if seenAt ~= GetTime() then wipe(seen); seenAt = GetTime() end
        if seen[id] ~= nil then return seen[id] end
        local each = ns.AHPrice and Price(ns.AHPrice(nil, id))
        seen[id] = false
        if not each then return false end
        local a = { each = each }
        local rows, days
        if ns.AHHistory then rows, days = ns.AHHistory(id) end
        a.days = days
        local v1 = type(_G["Auctionator"]) == "table" and type(_G["Auctionator"].API) == "table" and _G["Auctionator"].API.v1
        if type(v1) == "table" and type(v1.GetAuctionAgeByItemID) == "function" then
            local ok, d = pcall(v1.GetAuctionAgeByItemID, "PoogeyTools", id)
            if ok and tonumber(d) then a.days = tonumber(d) end
        end
        if rows then
            a.listed = rows[1].n
            local before = {}
            for i = 2, #rows do before[#before + 1] = rows[i].low end
            table.sort(before)
            local usual = before[math.floor(#before / 2) + 1]
            a.bargain = usual ~= nil and each < usual * BARGAIN
            a.usual = usual
        end
        seen[id] = a
        return a
    end

    -- Copper for n of an item, where from ("vendor" or "auc"), how many are
    -- for sale when that's fewer than n, the price's age in days, and true
    -- when buying n will likely cost more.
    local function BuyCost(id, n)
        local a, vendor = Auction(id), VENDOR[id]
        -- The vendor also when the auction price is shaky: that one always holds.
        if vendor and (not a or vendor <= a.each or not a.days or a.days > MAX_DAYS
                or (a.listed and a.listed < n) or (n > 1 and a.bargain)) then
            return vendor * n, "vendor"
        end
        if not a then return nil end
        return a.each * n, "auc", a.listed and a.listed < n and a.listed or nil, a.days, n > 1 and a.bargain or nil
    end

    -- For the Leveling view, which buys many: copper for one of an item (the
    -- usual price when today's cheapest is a lone bargain), "vendor" or
    -- "auc", and the auction price's age in days. nil = no price.
    function ns.MatEach(id)
        local a, vendor = Auction(id), VENDOR[id]
        local each = a and (a.bargain and a.usual or a.each)
        if vendor and (not each or vendor <= each or not a.days or a.days > MAX_DAYS) then return vendor, "vendor" end
        if each then return each, "auc", a.days end
        return nil
    end

    -- A mat saved without its item id: the same mat in another recipe has it.
    local function IdFor(name)
        for _, list in pairs(Mats()) do
            if type(list) == "table" then
                for _, r in ipairs(list) do
                    if type(r) == "table" and r.name == name and tonumber(r.id) then return tonumber(r.id) end
                end
            end
        end
        return nil
    end

    -- The mats that bind to you, counted at the top of Conversations too.
    -- Known here so they're listed before the game has loaded them; any other
    -- one is found by asking the game about the mats of your saved recipes.
    ns.BOP_MATS = {
        { 12735, "Frayed Abomination Stitching" },
        { 13180, "Stratholme Holy Water" },
        { 12938, "Blood of Heroes" },
        { 12753, "Skin of Shadow" },
    }
    local MAX_BOP = 10000 * 10000    -- 10000g: more is a typing mistake

    -- What you ask for all the mats in an enchant that bind to you, in copper
    -- (0 = free), or nil. Saved in the Trade settings as
    -- bopPrice = { [recipe name] = copper }.
    local function BopPrice(recipe)
        local s = ns.TradeSettings and ns.TradeSettings()
        local t = type(s) == "table" and type(s.bopPrice) == "table" and s.bopPrice or nil
        local v = t and tonumber(t[recipe])
        if v and v >= 0 and v <= MAX_BOP then return v end
        return nil
    end

    -- Does this mat of `recipe` bind when picked up (or is it a quest item)?
    -- The game's answer once it has loaded the item. Until then: one of the
    -- four above, or one nobody sells in a recipe you've set a price for.
    local binds = {}
    local function IsBop(id, recipe)
        if binds[id] == nil then binds[id] = api.ItemBind(id) end
        if binds[id] then return binds[id] == 1 or binds[id] == 4 end
        for _, d in ipairs(ns.BOP_MATS) do if d[1] == id then return true end end
        return BopPrice(recipe) ~= nil and not Auction(id) and not VENDOR[id]
    end

    -- For My BoP prices: every saved recipe with mats that bind to you, by name:
    -- { recipe, name = "Gloves - Arcane Power", id = the first such mat's,
    -- mats = "1 Skin of Shadow, 2 Blood of Heroes" }.
    function ns.BopEnchants()
        local out, ids = {}, {}
        for recipe, list in pairs(Mats()) do
            local e
            for _, r in ipairs(type(recipe) == "string" and type(list) == "table" and list or {}) do
                if type(r) == "table" and type(r.name) == "string" and r.name ~= "" then
                    local id = tonumber(r.id) or ids[r.name]
                    if id == nil then id = IdFor(r.name) or false; ids[r.name] = id end
                    if id and IsBop(id, recipe) then
                        local text = (tonumber(r.count) or 1) .. " " .. r.name
                        if e then
                            e.mats = e.mats .. ", " .. text
                        else
                            e = { recipe = recipe, name = recipe:gsub("^Enchant ", ""), id = id, mats = text }
                            out[#out + 1] = e
                        end
                    end
                end
            end
        end
        table.sort(out, function(a, b) return a.name < b.name end)
        return out
    end

    -- Copper to the last coin, in plain text: "12g 50s".
    local function Exact(c)
        local parts = {}
        for _, p in ipairs({ { math.floor(c / 10000), "g" }, { math.floor(c % 10000 / 100), "s" }, { c % 100, "c" } }) do
            if p[1] > 0 then parts[#parts + 1] = p[1] .. p[2] end
        end
        return table.concat(parts, " ")
    end

    -- Your price for one enchant's as text you can type back in: "12g 50s",
    -- "free", "" when not set.
    function ns.BopPriceText(recipe)
        local c = BopPrice(recipe)
        if not c then return "" end
        return c == 0 and "free" or Exact(c)
    end

    -- Saves it from typed text: "10" (gold), "2.5", "2g 50s", "80s", "free"
    -- or 0, blank = not set. False when it can't be read (nothing changes).
    function ns.SetBopPrice(recipe, text)
        text = strtrim(text or ""):lower()
        local c
        if text == "free" then
            c = 0
        elseif text:find("^%d*%.?%d+$") then
            c = tonumber(text) * 10000
        elseif text ~= "" then
            local left = text
            c = 0
            for _, u in ipairs({ { "g", 10000 }, { "s", 100 }, { "c", 1 } }) do
                local n, rest = left:match("^(%d*%.?%d+)%s*" .. u[1] .. "%s*(.*)$")
                if n then c, left = c + tonumber(n) * u[2], rest end
            end
            if left ~= "" then return false end
        end
        c = c and math.floor(c + 0.5)
        if c and c > MAX_BOP then return false end
        local s = ns.TradeSettings()
        if type(s.bopPrice) ~= "table" then s.bopPrice = {} end
        s.bopPrice[recipe] = c
        if ns.RecipeSenderRefresh then ns.RecipeSenderRefresh() end
        return true
    end

    -- For a list of recipes, one cast each, with shared mats bought
    -- together: { total = copper (0 when nothing has a price), missing =
    -- mats without a price, unknown = recipes whose mats aren't saved,
    -- lines = { { name, n, cost, from, listed, days, atLeast, bop } } (bop: it
    -- binds to you, so it has no cost of its own), own = what you ask for
    -- those (nil: none in it), unset = recipes you haven't set that for
    -- (each counts as a missing mat too), auc = true when an
    -- auction price is in it, days = age of the oldest one (nil: unknown),
    -- atLeast = true when it will likely cost more }.
    function ns.EnchantCost(recipes)
        local out = { total = 0, missing = 0, unknown = 0, lines = {}, unset = {} }
        if not ns.db then return out end
        local byMat = {}
        for _, recipe in ipairs(recipes) do
            local list = MatsFor(recipe)
            if not list then out.unknown = out.unknown + 1 end
            local bop = false
            for _, r in ipairs(list or {}) do
                if type(r) == "table" and type(r.name) == "string" and r.name ~= "" then
                    local id = tonumber(r.id) or IdFor(r.name)
                    local key = id or r.name
                    local line = byMat[key]
                    if not line then
                        line = { name = r.name, id = id, n = 0 }
                        line.bop = id and IsBop(id, recipe) or false
                        byMat[key] = line
                        out.lines[#out.lines + 1] = line
                    end
                    line.n = line.n + (tonumber(r.count) or 1)
                    bop = bop or line.bop
                end
            end
            if bop then
                local ask = BopPrice(recipe)
                out.own = (out.own or 0) + (ask or 0)
                if not ask then out.unset[#out.unset + 1] = recipe end
            end
        end
        for _, line in ipairs(out.lines) do
            if line.id and not line.bop then
                line.cost, line.from, line.listed, line.days, line.atLeast = BuyCost(line.id, line.n)
            end
            if line.cost then
                out.total = out.total + line.cost
                if line.from == "auc" then
                    out.auc = true
                    if line.days and line.days > (out.days or -1) then out.days = line.days end
                end
                out.atLeast = out.atLeast or line.atLeast
            elseif not line.bop then
                out.missing = out.missing + 1
            end
        end
        out.total = out.total + (out.own or 0)
        out.missing = out.missing + #out.unset
        return out
    end

    -- The Missing button (Trade.lua): the mats `name` still owes you for the
    -- enchants they asked for, as { { name, n }, ... } and those enchants'
    -- labels; or nil and why not. Counts what's in the open trade and what
    -- they handed over in the last 3 hours, not your own bags. Mats that
    -- bind to you are left out: only you can bring those.
    local HANDED_BACK = 3 * 3600
    local function Missing(name)
        local got = ns.TradeGotten and ns.TradeGotten(name) or {}
        local wants, slots, asked, unknown = {}, {}, 0, nil
        for _, recipe in ipairs(ns.TradeWantsFor and ns.TradeWantsFor(name) or {}) do
            asked = asked + 1
            if not got[recipe] then
                local label = ns.EnchantLabel and ns.EnchantLabel(recipe) or recipe
                if ns.EnchantKnown and ns.EnchantKnown(recipe) == false then
                    unknown = label
                else
                    local slot = SlotOf(recipe)
                    if slots[slot] then   -- "crusader or fiery": one job, not two
                        return nil, "They named two enchants for the same slot (" .. slots[slot] .. " and " .. label
                            .. "), so it can't tell which mats they need."
                    end
                    slots[slot] = label
                    wants[#wants + 1] = { recipe = recipe, label = label }
                end
            end
        end
        if #wants == 0 then
            if unknown then return nil, unknown .. " isn't in your enchant list." end
            return nil, asked > 0 and "They have every enchant they asked for." or "They haven't named an enchant yet."
        end

        local lines, byMat = {}, {}
        for _, w in ipairs(wants) do
            local list = MatsFor(w.recipe)
            if not list then return nil, "The mats for " .. w.label .. " aren't known yet: open Enchanting once." end
            for _, r in ipairs(list) do
                if type(r) == "table" and type(r.name) == "string" and r.name ~= "" then
                    local id = tonumber(r.id) or IdFor(r.name)
                    local bop = id and IsBop(id, w.recipe) or false
                    for _, d in ipairs(ns.BOP_MATS) do bop = bop or d[2] == r.name end
                    if not bop then
                        local line = byMat[r.name]
                        if not line then
                            line = { name = r.name, id = id, n = 0, by = {} }
                            byMat[r.name] = line
                            lines[#lines + 1] = line
                        end
                        line.n = line.n + (tonumber(r.count) or 1)
                        line.by[w.label] = true
                    end
                end
            end
        end

        local partner = TradeFrame and TradeFrame:IsShown() and ns.TradePartnerName and ns.TradePartnerName()
        local trading = partner and ns.SamePerson and ns.SamePerson(partner, name) or false
        local offered
        if trading then
            local loading
            offered, loading = Offered()
            if loading then return nil, "The game is still loading what they put in. Try again in a second." end
        end
        local handed, sure = {}, true
        if ns.LedgerHanded then handed, sure = ns.LedgerHanded(name, time() - HANDED_BACK) end
        if not sure then
            return nil, "It can't tell how much is left of the mats they gave you earlier. See Trades for what they handed over."
        end
        local out, short, any = {}, {}, trading
        for _, line in ipairs(lines) do
            local had = handed[line.name] or 0
            if had > 0 then any = true end
            if offered then had = had + ((line.id and offered.ids[line.id]) or offered.names[line.name] or 0) end
            if had < line.n then
                out[#out + 1] = { name = line.name, n = line.n - had }
                for label in pairs(line.by) do short[label] = true end
            end
        end
        if not any then return nil, "Open a trade with them first: it counts what they put in." end
        if #out == 0 then return nil, "They're not missing anything." end
        local labels = {}
        for _, w in ipairs(wants) do if short[w.label] then labels[#labels + 1] = w.label end end
        return out, labels
    end
    -- Kept for the current frame: one redraw asks more than once.
    local missSeen, missAt = {}, nil
    function ns.BuyerMissing(name)
        if type(name) ~= "string" or not ns.db then return nil, "Pick someone first." end
        if missAt ~= GetTime() then wipe(missSeen); missAt = GetTime() end
        local m = missSeen[name]
        if not m then
            m = { Missing(name) }
            missSeen[name] = m
        end
        return m[1], m[2]
    end

    -- A cost in plain text, short: "34g", "3g 40s", "40s", "35c".
    function ns.ShortMoney(c)
        if c < 100 then return math.max(1, math.floor(c + 0.5)) .. "c" end
        if c >= 100000 then return math.floor(c / 10000 + 0.5) .. "g" end
        local s = math.floor(c / 100 + 0.5)
        local g = math.floor(s / 100)
        s = s % 100
        if g == 0 then return s .. "s" end
        return g .. "g" .. (s > 0 and (" " .. s .. "s") or "")
    end

    -- What these recipes' mats cost as told to someone else: three wordings,
    -- fullest first, and true as the third value when mats that bind to you
    -- are in it. What's bought and what you ask for yours are always told
    -- apart, then the total of the two as shown. Only a price that holds up:
    -- nil and why when a mat has none, too few are for sale (it would come
    -- out too low), or the scan is old. "34g+" when it could cost more
    -- (today's cheapest one is far below its usual price).
    -- `all`: "both" or "all 3", said with the price of several recipes.
    function ns.EnchantCostSay(recipes, all)
        local cost = ns.EnchantCost(recipes)
        if cost.unknown > 0 or #cost.lines == 0 then
            return nil, "mats not known yet, open your Enchanting window once"
        end
        if #cost.unset > 0 then
            return nil, "you haven't set your BoP price for " .. (ns.EnchantLabel and ns.EnchantLabel(cost.unset[1]) or cost.unset[1])
                .. " (click the mat counts at the top of Conversations)"
        end
        local mine = {}
        for _, l in ipairs(cost.lines) do
            if l.bop then mine[#mine + 1] = (l.n > 1 and (l.n .. " ") or "") .. l.name end
            if not l.cost and not l.bop then return nil, "no auction price for " .. l.name end
            if l.listed then return nil, "only " .. l.listed .. " " .. l.name .. " for sale in your last scan" end
            if l.from == "auc" then
                if not l.days then return nil, "can't tell how old the price of " .. l.name .. " is" end
                if l.days > MAX_DAYS then
                    return nil, "the price of " .. l.name .. " is " .. math.floor(l.days) .. " days old, scan the auction house"
                end
            end
        end
        if cost.total <= 0 then return nil, "its mats cost nothing" end
        all = all and (" for " .. all) or ""
        local own, more = cost.own or 0, cost.atLeast and "+" or ""
        local buy = cost.total - own
        local text = "~" .. (buy > 0 and ns.ShortMoney(buy) or "") .. more .. all
        local where = cost.auc and all == "" and " on AH" or ""
        if #mine == 0 then return { text .. where, text, text }, nil, false end
        mine = table.concat(mine, " + ")
        if own == 0 then
            return { text .. where .. ", my " .. mine .. " free", text .. ", my BoP mats free", text }, nil, true
        end
        local ask = Exact(own)
        if buy <= 0 then
            text = "~" .. ask .. all .. (all ~= "" and "," or "")
            return { text .. " for my " .. mine, text .. " for my BoP mats", text .. " for my BoP mats" }, nil, true
        end
        -- The total of the two as they read (ShortMoney rounds).
        local unit = buy >= 100000 and 10000 or buy >= 100 and 100 or 1
        local total = "~" .. Exact(math.max(1, math.floor(buy / unit + 0.5)) * unit + own) .. more
        return {
            text .. where .. ", plus " .. ask .. " for my " .. mine .. ", for a total of " .. total,
            text .. ", plus " .. ask .. " for my BoP mats, total " .. total,
            text .. " plus " .. ask .. " BoP = " .. total,
        }, nil, true
    end

    local matDays, matKnown, matAt   -- see FreshestMat
    ns.On("PLAYER_LOGIN", function()
        if ns.OnAHPrices then ns.OnAHPrices(function() matAt = nil end) end   -- new prices: look again
    end)

    -- When Auctionator last started a full scan (it keeps the time for every
    -- way it scans, for the whole account), or nil.
    local function ScanTime()
        local a = _G["Auctionator"]
        local st = type(a) == "table" and type(a.SavedState) == "table" and a.SavedState or nil
        local last
        for _, k in ipairs({ "TimeOfLastReplicateScan", "TimeOfLastBrowseScan", "TimeOfLastGetAllScan" }) do
            local t = st and Price(st[k])
            if t and t <= time() + 60 and (not last or t > last) then last = t end
        end
        return last
    end

    -- Days since any of your enchants' mats got a price here, and whether
    -- any mats are known at all. Read again every 10 seconds.
    local function FreshestMat()
        if matAt and GetTime() - matAt < 10 then return matDays, matKnown end
        matDays, matKnown, matAt = nil, false, GetTime()
        for _, list in pairs(Mats()) do
            for _, r in ipairs(type(list) == "table" and list or {}) do
                local id = type(r) == "table" and tonumber(r.id)
                if id then
                    matKnown = true
                    local a = Auction(id)
                    if a and a.days and (not matDays or a.days < matDays) then matDays = a.days end
                end
            end
        end
        return matDays, matKnown
    end

    -- How old your auction prices are, for Conversations: { text = "3h old",
    -- old = true when it's time to scan again (buyers aren't told prices
    -- this old), at = when the scan was or nil, by = who did it, when that's
    -- known (a linked account's scan too, AHShare.lua), none = no prices here,
    -- off = no Auctionator }.
    -- The scan time counts for every character, the prices only for this
    -- auction house: when those are clearly older (the last scan was
    -- somewhere else, or failed), their day counts instead.
    function ns.AHPricesAge()
        if not (ns.HasAHPrices and ns.HasAHPrices()) then return { text = "Auctionator is off", off = true } end
        local at, by = ScanTime(), nil
        if ns.AHShareInfo then
            local t, who = ns.AHShareInfo()
            if t and t <= time() + 600 and t > (at or 0) then at, by = t, who end
        end
        local days, known = FreshestMat()
        if not days and (known or not at) then
            return { text = at and "none here" or "no scan yet", old = true, none = true }
        end
        local scanDays = at and math.floor(time() / 86400) - math.floor(at / 86400)
        -- One day of slack: Auctionator works out its day at login.
        if not at or (days and days > scanDays + 1) then
            return { text = days == 0 and "from today" or days == 1 and "1 day old" or days .. " days old", old = days > MAX_DAYS }
        end
        local s = math.max(0, time() - at)
        local text = s < 60 and "just scanned" or s < 3600 and math.floor(s / 60) .. "m old"
            or s < 86400 and math.floor(s / 3600) .. "h old" or math.floor(s / 86400) .. "d old"
        return { text = text, old = math.max(scanDays, days or 0) > MAX_DAYS, at = at, by = by }
    end

    -- For /poogey debug.
    function ns.EnchantCostDebug()
        return "mats prices: " .. (ns.HasAHPrices and ns.HasAHPrices() and "Auctionator found" or "Auctionator not loaded")
    end
end

-- /poogey debug line.
function ns.MatsDebugInfo()
    local n = 0
    for _ in pairs(Mats()) do n = n + 1 end
    -- What a reagent scan of the profession window open right now finds,
    -- and which newer reagent calls this client has (for diagnosing).
    local function Scan(fn)
        local ok, t = pcall(fn)
        if not ok then return "error" end
        if type(t) ~= "table" then return "no API" end
        local all, enchants = 0, 0
        for name in pairs(t) do
            all = all + 1
            if type(name) == "string" and name:find("^Enchant ") then enchants = enchants + 1 end
        end
        return all .. " recipes (" .. enchants .. " enchants)"
    end
    local T = C_TradeSkillUI
    local function Has(k) return (T and T[k]) and "yes" or "no" end
    return n .. " enchants with known mats, " .. ns.EnchantLinkCount() .. " recipe links saved ("
        .. (api.RecipeLinkCalls and api.RecipeLinkCalls() or "?") .. ")"
        .. "; open window now: craft " .. Scan(api.CraftReagents)
        .. ", tradeskill " .. Scan(api.TradeSkillReagents)
        .. "; C_TradeSkillUI GetRecipeSchematic=" .. Has("GetRecipeSchematic")
        .. " GetRecipeNumReagents=" .. Has("GetRecipeNumReagents")
        .. "; " .. ns.EnchantCostDebug()
end
