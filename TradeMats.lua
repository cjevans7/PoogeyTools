-- PoogeyTools: Trade mats
-- Knows what each enchant costs and what you're carrying:
--   * Reagents are learned from the Enchanting window (account-wide, saved
--     as db.enchantMats = { [recipe name] = { {id, name, count}, ... } }).
--   * ns.EnchantMatsStatus tells Trade.lua's rows whether you can do an
--     enchant from your bags right now (green tags).
--   * A small panel next to the trade window, while you're working, lists
--     what the customer asked for against your bags plus the mats they've
--     put in the trade, and what their mats could make.
-- Read-only: it never casts, trades or sends anything.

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
local pending
local function Refresh()
    if pending or not ns.db then return end
    pending = true
    C_Timer.After(0.5, ns.Safe(function()
        pending = false
        if not ns.db then return end
        if ns.RefreshTradePanel then ns.RefreshTradePanel() end   -- no-op when hidden
        UpdatePanel()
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

local function ScanCraft() SaveReagents(api.CraftReagents()) end
local function ScanTradeSkill()
    local linked = (C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillLinked) or IsTradeSkillLinked
    if linked and linked() then return end
    SaveReagents(api.TradeSkillReagents())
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
}

local panel
local function CreatePanel()
    if not TradeFrame then return nil end   -- a replacement trade UI: skip
    -- Parented to the trade window, so it hides with it whatever happens.
    local f = CreateFrame("Frame", "PoogeyToolsMatsPanel", TradeFrame,
        BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetWidth(250)
    f:SetPoint("TOPLEFT", TradeFrame, "TOPRIGHT", 0, -14)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0, 0, 0, 0.85)
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 10, -10)
    f.title:SetPoint("TOPRIGHT", -10, -10)
    f.title:SetJustifyH("LEFT")
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -6)
    f.text:SetPoint("TOPRIGHT", f.title, "BOTTOMRIGHT", 0, -6)
    f.text:SetJustifyH("LEFT")
    f.text:SetJustifyV("TOP")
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
        for _, name in ipairs(wants) do
            local line = StatusLine(name, offered)
            if line:find("ready after this trade", 1, true) then anyAfter = true end
            lines[#lines + 1] = line
        end
    end

    -- Known enchants their mats could make (at least one reagent theirs).
    if AnyOffered(offered) then
        -- Limit to their item's slot. Unfiltered only when we can't tell
        -- (no item, or not loaded yet); a slot with no enchants here (a
        -- helmet, say) gets no suggestions.
        local slots
        if itemLink and GetItemInfo then
            local ok, _, _, _, _, _, _, _, _, equipLoc = pcall(GetItemInfo, itemLink)
            if ok and type(equipLoc) == "string" then slots = EQUIP_SLOT[equipLoc] or {} end
        end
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
    local useful = #wants > 0
    for _, l in ipairs(lines) do
        if l:find("Their mats could make", 1, true) then useful = true end
    end
    if not useful then
        panel:Hide()
        return
    end
    panel.title:SetText("Mats - " .. target)
    panel.text:SetText(table.concat(lines, "\n"))
    panel:SetHeight(panel.text:GetStringHeight() + panel.title:GetStringHeight() + 28)
    panel:Show()
end

-- Always noted, so switching working (or the Setup box) on mid-trade
-- shows the panel at the next refresh; UpdatePanel decides.
ns.On("TRADE_SHOW", function()
    panel = panel or CreatePanel()
    if not panel then return end
    local who = UnitName("NPC")
    if api.IsSecret(who) then return end
    panel.target = type(who) == "string" and (Ambiguate and Ambiguate(who, "none") or who:gsub("%-.*$", "")) or nil
    panel.wanted = true
    UpdatePanel()
end)
ns.On("TRADE_CLOSED", function()
    if panel then
        panel.wanted, panel.target = nil, nil
        panel:Hide()
    end
end)
for _, ev in ipairs({ "TRADE_TARGET_ITEM_CHANGED", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_UPDATE", "BAG_UPDATE" }) do
    ns.On(ev, Refresh)
end

-- /poogey debug line.
function ns.MatsDebugInfo()
    local n = 0
    for _ in pairs(Mats()) do n = n + 1 end
    return n .. " enchants with known mats"
end
