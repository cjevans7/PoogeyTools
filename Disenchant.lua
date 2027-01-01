-- PoogeyTools: Disenchant
-- A mass-disenchant helper: a window that lists every green and blue armor
-- or weapon in your bags, what they're worth, and a big "Disenchant next"
-- button. Each click (or key press) disenchants ONE item: the game allows
-- one cast per hardware click from a secure button, never a loop. While you
-- go, it adds up what the items were worth and what the mats you got are
-- worth, so you see the profit or loss of the run.
--
--   /poogey de          open / close the window (also /poogey disenchant)
--
-- Prices: Auctionator's last scan when it's loaded (its public API), else
-- the vendor price. Items in an equipment set (the game's own, ItemRack or
-- Outfitter) are left out automatically. Epics, enchanted gear, blue gear this
-- character has worn (chars[key].deWorn, not synced) and items worth more than
-- their mats need Shift + a mouse click. Left-click a row to skip it for now;
-- Shift + left-click to do it next; right-click to never disenchant that item
-- (saved in ns.db.deIgnore, account-wide, not synced).
-- The run itself lives in memory only: /reload starts a new one.

local _, ns = ...
local api = ns.API

local DE_SPELL = 13262
local BUTTON_NAME = "PoogeyToolsDisenchantButton"
local CALLER = "PoogeyTools"            -- Auctionator API caller id
local NUM_ROWS = 10
local ROW_H = ns.Skin.ROW_H
local WIN_W, WIN_H = 432, 486
local STALL = 2                         -- seconds a click has to start its cast (or show the game's refusal)
local ANSWER = 0.5                      -- seconds a click waits for the game's answer before another one counts
local GONE = 1.5                        -- seconds a finished item may still show in the bag
local SELL_FLOOR = 10000                -- 1g: worth protecting when its mats have no AH price
local LOOT_WINDOW = 4                   -- seconds after a disenchant in which loot counts as its mats

local win, button
local queue, leftOut = {}, {}           -- last scan of the bags
local pending                           -- the item the last click aimed at
local lastDE = 0                        -- GetTime() of the last finished disenchant
local lootAt = 0                        -- GetTime() a loot window was last counted
local picked                            -- key of the row you asked to do next (this session)
local finished = {}                     -- key -> GetTime() its disenchant finished
-- Keys are the item's own GUID, so they survive a bag sort ("bag:slot:link"
-- when the client can't say).
local skipped = {}                      -- key -> reason (this session)
local run = { items = {}, mats = {}, matOrder = {} }
local hinted = {}                       -- chat hints shown once per session
local misses = {}                       -- key -> { msg, n }: clicks the game refused (this session)
local mouseDownAt = 0                   -- GetTime() the mouse last pressed the button (never a key press)

local EPIC = 4
local GOLD, GREY, GREEN, RED, BLUE = "|cffffd100", "|cff999999", "|cff40ff40", "|cffff4040", "|cff66bbff"

---------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------
local function Hint(key, msg)
    if hinted[key] then return end
    hinted[key] = true
    ns.Print(msg)
end

-- Short money text for tiles and rows: "12g 34s", "56s 7c", "-".
local function Money(c)
    if not c then return GREY .. "-|r" end
    c = math.floor(c + 0.5)
    local neg = c < 0
    if neg then c = -c end
    local g, s, cc = math.floor(c / 10000), math.floor((c % 10000) / 100), c % 100
    local text
    if g >= 100 then
        text = g .. GOLD .. "g|r"
    elseif g > 0 then
        text = g .. GOLD .. "g|r " .. s .. "|cffc0c0c0s|r"
    elseif s > 0 then
        text = s .. "|cffc0c0c0s|r " .. cc .. "|cffb87333c|r"
    else
        text = cc .. "|cffb87333c|r"
    end
    return neg and (RED .. "-|r" .. text) or text
end

local function SignedMoney(c)
    if not c then return GREY .. "-|r" end
    if c > 0 then return GREEN .. "+|r" .. Money(c) end
    return Money(c)
end

local function DEName()
    return api.SpellName(DE_SPELL) or "Disenchant"
end

-- Does a spellcast event's argument list name Disenchant? (Old clients pass
-- the spell name, newer ones the spell id.)
local function IsDE(...)
    local name = DEName()
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if v == DE_SPELL or (type(v) == "string" and v == name) then return true end
    end
    return false
end

local function Ignored()
    if type(ns.db.deIgnore) ~= "table" then ns.db.deIgnore = {} end
    return ns.db.deIgnore
end

---------------------------------------------------------------------------
-- Prices: Auctionator (its public API, then the old global), else vendor.
---------------------------------------------------------------------------
local function AuctionatorAPI()
    local a = _G["Auctionator"]
    return type(a) == "table" and type(a.API) == "table" and type(a.API.v1) == "table" and a.API.v1 or nil
end

local function HasAuctionator()
    return AuctionatorAPI() ~= nil or type(_G["Atr_GetAuctionBuyout"]) == "function"
end

local function Num(ok, v)
    v = ok and tonumber(v)
    if v and v > 0 then return v end
    return nil
end

local function AHPrice(link, id)
    local a = AuctionatorAPI()
    if a then
        local p
        if link and type(a.GetAuctionPriceByItemLink) == "function" then
            p = Num(pcall(a.GetAuctionPriceByItemLink, CALLER, link))
        end
        if not p and id and type(a.GetAuctionPriceByItemID) == "function" then
            p = Num(pcall(a.GetAuctionPriceByItemID, CALLER, id))
        end
        if p then return p end
    end
    local old = _G["Atr_GetAuctionBuyout"]
    if type(old) == "function" and link then return Num(pcall(old, link)) end
    return nil
end

ns.AHPrice = AHPrice   -- also used by the Bank tab (Bank.lua)
ns.HasAHPrices = HasAuctionator

-- An item's lowest price on each day Auctionator saw it (it keeps 21 days),
-- newest first: { { low = copper, n = how many were for sale or nil }, ... },
-- and how many days ago the newest was. nil when it can't say. Not part of
-- Auctionator's public API, so every step is checked. Used by Consumables.lua.
function ns.AHHistory(id)
    local a = _G["Auctionator"]
    local db = type(a) == "table" and a.Database
    if type(db) ~= "table" or type(db.GetPriceHistory) ~= "function" or not id then return nil end
    local ok, rows = pcall(db.GetPriceHistory, db, tostring(id))
    if not ok or type(rows) ~= "table" then return nil end
    local out = {}
    for _, r in ipairs(rows) do
        if type(r) == "table" then
            local day, low = tonumber(r.rawDay), tonumber(r.minSeen) or tonumber(r.maxSeen)
            if day and low and low > 0 then out[#out + 1] = { day = day, low = low, n = tonumber(r.available) } end
        end
    end
    if #out == 0 then return nil end
    table.sort(out, function(x, y) return x.day > y.day end)
    local c = type(a.Constants) == "table" and tonumber(a.Constants.SCAN_DAY_0) or 1577836800
    return out, math.max(0, math.floor((time() - c) / 86400) - out[1].day)
end

-- Runs fn whenever Auctionator has saved new prices (a scan or a search), or
-- a linked account's scan was put into it (AHShare.lua). fn(true) = only the
-- prices from before, put back at login: nothing new to announce.
local priceFns = {}
function ns.AHPricesChanged(again)
    for _, fn in ipairs(priceFns) do ns.Safe(fn)(again) end
end

function ns.OnAHPrices(fn)
    priceFns[#priceFns + 1] = fn
    local a = AuctionatorAPI()
    if a and type(a.RegisterForDBUpdate) == "function" then pcall(a.RegisterForDBUpdate, CALLER, fn) end
end

-- Auctionator's guess at what an item's mats sell for (newer versions only).
local function DEPrice(link)
    local a = AuctionatorAPI()
    if a and link and type(a.GetDisenchantPriceByItemLink) == "function" then
        return Num(pcall(a.GetDisenchantPriceByItemLink, CALLER, link))
    end
    return nil
end

-- What a mat is worth: its AH price, else what a vendor pays.
local function MatPrice(link, id)
    local ah = AHPrice(link, id)
    if ah then return ah, "ah" end
    local d = api.ItemDetails(link or id)
    if d.sellPrice and d.sellPrice > 0 then return d.sellPrice, "vendor" end
    return nil
end

---------------------------------------------------------------------------
-- What an item disenchants into: every possible result with its chance and
-- quantity, each priced, plus the expected value. Classic-era tables by item
-- level (warcraft.wiki.gg "Disenchanting tables"). Shown in the window and on
-- the normal item tooltips (bags, links), which the deTooltip setting turns off.
---------------------------------------------------------------------------
local DEOutcomes, AddDELines     -- set in the block below

do
    -- Mats (item id = fallback name, used until the game has the item cached).
    local MAT_NAMES = {
        [10940] = "Strange Dust", [11083] = "Soul Dust", [11137] = "Vision Dust",
        [11176] = "Dream Dust", [16204] = "Illusion Dust",
        [10938] = "Lesser Magic Essence", [10939] = "Greater Magic Essence",
        [10998] = "Lesser Astral Essence", [11082] = "Greater Astral Essence",
        [11134] = "Lesser Mystic Essence", [11135] = "Greater Mystic Essence",
        [11174] = "Lesser Nether Essence", [11175] = "Greater Nether Essence",
        [16202] = "Lesser Eternal Essence", [16203] = "Greater Eternal Essence",
        [10978] = "Small Glimmering Shard", [11084] = "Large Glimmering Shard",
        [11138] = "Small Glowing Shard", [11139] = "Large Glowing Shard",
        [11177] = "Small Radiant Shard", [11178] = "Large Radiant Shard",
        [14343] = "Small Brilliant Shard", [14344] = "Large Brilliant Shard",
        [20725] = "Nexus Crystal",
    }
    -- Each bracket: { highest item level, { mat id, min, max, chance % }, ... }.
    -- Brackets run from the previous one's top + 1; an item level above the
    -- last bracket uses the last one (this realm has no later mats).
    local GREEN_ARMOR = {
        { 15, { 10940, 1, 2, 80 }, { 10938, 1, 2, 20 } },
        { 20, { 10940, 2, 3, 75 }, { 10939, 1, 2, 20 }, { 10978, 1, 1, 5 } },
        { 25, { 10940, 4, 6, 75 }, { 10998, 1, 2, 15 }, { 10978, 1, 1, 10 } },
        { 30, { 11083, 1, 2, 75 }, { 11082, 1, 2, 20 }, { 11084, 1, 1, 5 } },
        { 35, { 11083, 2, 5, 75 }, { 11134, 1, 2, 20 }, { 11138, 1, 1, 5 } },
        { 40, { 11137, 1, 2, 75 }, { 11135, 1, 2, 20 }, { 11139, 1, 1, 5 } },
        { 45, { 11137, 2, 5, 75 }, { 11174, 1, 2, 20 }, { 11177, 1, 1, 5 } },
        { 50, { 11176, 1, 2, 75 }, { 11175, 1, 2, 20 }, { 11178, 1, 1, 5 } },
        { 55, { 11176, 2, 5, 75 }, { 16202, 1, 2, 20 }, { 14343, 1, 1, 5 } },
        { 60, { 16204, 1, 2, 75 }, { 16203, 1, 2, 20 }, { 14344, 1, 1, 5 } },
        { 65, { 16204, 2, 5, 75 }, { 16203, 2, 3, 20 }, { 14344, 1, 1, 5 } },
    }
    local GREEN_WEAPON = {
        { 15, { 10938, 1, 2, 80 }, { 10940, 1, 2, 20 } },
        { 20, { 10939, 1, 2, 75 }, { 10940, 2, 3, 20 }, { 10978, 1, 1, 5 } },
        { 25, { 10998, 1, 2, 75 }, { 10940, 4, 6, 15 }, { 10978, 1, 1, 10 } },
        { 30, { 11082, 1, 2, 75 }, { 11083, 1, 2, 20 }, { 11084, 1, 1, 5 } },
        { 35, { 11134, 1, 2, 75 }, { 11083, 2, 5, 20 }, { 11138, 1, 1, 5 } },
        { 40, { 11135, 1, 2, 75 }, { 11137, 1, 2, 20 }, { 11139, 1, 1, 5 } },
        { 45, { 11174, 1, 2, 75 }, { 11137, 2, 5, 20 }, { 11177, 1, 1, 5 } },
        { 50, { 11175, 1, 2, 75 }, { 11176, 1, 2, 20 }, { 11178, 1, 1, 5 } },
        { 55, { 16202, 1, 2, 75 }, { 11176, 2, 5, 22 }, { 14343, 1, 1, 3 } },
        { 60, { 16203, 1, 2, 75 }, { 16204, 1, 2, 22 }, { 14344, 1, 1, 3 } },
        { 65, { 16203, 2, 3, 75 }, { 16204, 2, 5, 22 }, { 14344, 1, 1, 3 } },
    }
    local RARE = {
        { 25, { 10978, 1, 1, 100 } },
        { 30, { 11084, 1, 1, 100 } },
        { 35, { 11138, 1, 1, 100 } },
        { 40, { 11139, 1, 1, 100 } },
        { 45, { 11177, 1, 1, 100 } },
        { 50, { 11178, 1, 1, 100 } },
        { 55, { 14343, 1, 1, 100 } },
        { 65, { 14344, 1, 1, 99.5 }, { 20725, 1, 1, 0.5 } },
    }
    local EPICS = {             -- epics start at item level 40
        { 45, { 11177, 2, 4, 100 } },
        { 50, { 11178, 2, 4, 100 } },
        { 55, { 14343, 2, 4, 100 } },
        { 60, { 20725, 1, 1, 100 } },
        { 95, { 20725, 1, 2, 100 } },   -- wiki: 61-88; Naxxramas epics reach 92
    }
    local NOT_GEAR_DE = { [""] = true, INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_BAG = true,
        INVTYPE_QUIVER = true, INVTYPE_AMMO = true, INVTYPE_NON_EQUIP = true, INVTYPE_NON_EQUIP_IGNORE = true }

    local function Bracket(list, ilvl)
        for _, b in ipairs(list) do
            if ilvl <= b[1] then return b end
        end
        return list[#list]
    end

    -- { rows = { { id, name, min, max, chance, price, priceFrom }... }, ev }
    -- for an item link, or nil when it can't be disenchanted / isn't known.
    DEOutcomes = function(link, d, quality)
        if type(link) ~= "string" or api.IsSecret(link) then return nil end
        d = d or api.ItemDetails(link)
        quality = quality or d.quality
        local ilvl = d.ilvl
        if not quality or not ilvl or quality < 2 or quality > EPIC then return nil end
        if d.classID ~= 2 and d.classID ~= 4 then return nil end
        if not d.equipLoc or NOT_GEAR_DE[d.equipLoc] then return nil end
        local list
        if quality == 2 then list = (d.classID == 2) and GREEN_WEAPON or GREEN_ARMOR
        elseif quality == 3 then list = RARE
        else
            if ilvl < 40 then return nil end
            list = EPICS
        end
        -- A little past the top row is fine (same mats); much higher means
        -- gear this table doesn't know, so show nothing rather than guess.
        if ilvl > list[#list][1] + 5 then return nil end
        local b = Bracket(list, ilvl)
        local out = { rows = {}, ev = 0 }
        for i = 2, #b do
            local id, mn, mx, chance = b[i][1], b[i][2], b[i][3], b[i][4]
            local price, from = MatPrice(nil, id)
            local md = api.ItemDetails(id)
            local name = md.name or MAT_NAMES[id] or ("item " .. id)
            out.rows[#out.rows + 1] = { id = id, name = name, icon = md.icon, min = mn, max = mx, chance = chance,
                price = price, priceFrom = from }
            if price then out.ev = out.ev + chance / 100 * (mn + mx) / 2 * price end
            -- A main mat (dust/essence) without an AH price makes the total a
            -- low guess. A rare shard missing one barely moves it.
            if from ~= "ah" and chance >= 15 then out.partial = true end
        end
        if out.ev <= 0 then out.ev = nil end
        return out
    end

    -- The tooltip lines: "Disenchant  ~1g 20s", then one line per result.
    AddDELines = function(tip, out)
        local ev = GREY .. "no prices|r"
        if out.ev then
            ev = out.partial and (GREY .. "~" .. Money(out.ev) .. " (low guess)|r") or ("~" .. Money(out.ev))
        end
        tip:AddDoubleLine("Disenchant value", ev, 1, 0.82, 0, 1, 1, 1)
        for _, r in ipairs(out.rows) do
            local qty = (r.min == r.max) and (r.min .. "x") or (r.min .. "-" .. r.max .. "x")
            local price = r.price and (Money(r.price) .. " ea") or " "
            if r.priceFrom == "vendor" then price = GREY .. "vendor|r " .. price end
            -- A small mat icon in front (|T...|t), when the game knows it.
            local icon = (type(r.icon) == "number" or type(r.icon) == "string")
                and ("|T" .. r.icon .. ":14:14:0:0|t ") or ""
            tip:AddDoubleLine(string.format("  %s%s %s  %s%g%%|r", icon, r.name, qty, GREY, r.chance),
                price, 0.85, 0.85, 0.85, 1, 1, 1)
        end
    end
    ns.DEOutcomes = DEOutcomes

    -- Normal item tooltips (bags, links). Only GameTooltip and ItemRefTooltip:
    -- comparison tooltips would just repeat it. The Disenchant window's rows
    -- draw these lines themselves (their owner is marked poogeyDERow).
    local RefTip, Enums = _G["ItemRefTooltip"], _G["Enum"]
    local function OnItem(tip)
        if tip ~= GameTooltip and tip ~= RefTip then return end
        if not ns.db or not ns.db.settings or ns.db.settings.deTooltip == false then return end
        if tip.poogeyDEDone then return end
        local owner = tip.GetOwner and tip:GetOwner()
        if owner and owner.poogeyDERow then return end
        local ok, _, link = pcall(tip.GetItem, tip)
        if not ok or type(link) ~= "string" or api.IsSecret(link) then return end
        local out = DEOutcomes(link)
        if not out then return end
        if tip.poogeyDEClears then tip.poogeyDEDone = true end
        AddDELines(tip, out)
        tip:Show()   -- resize to fit the new lines
    end
    local function Safe(tip)
        local ok, err = pcall(OnItem, tip)
        if not ok then ns.ReportError("disenchant tooltip: " .. tostring(err)) end
    end
    local function Cleared(tip) tip.poogeyDEDone = nil end

    -- Hook a script only where the tooltip has it (pcall: never stop the file loading).
    local function Hook(tip, script, fn)
        if not (tip and tip.HookScript and tip.HasScript) then return end
        local okHas, has = pcall(tip.HasScript, tip, script)
        return okHas and has and pcall(tip.HookScript, tip, script, fn) or false
    end
    -- The "already added" mark is only safe where clearing the tooltip resets it.
    for _, tip in ipairs({ GameTooltip, RefTip }) do
        if Hook(tip, "OnTooltipCleared", Cleared) then tip.poogeyDEClears = true end
    end
    local tdp = _G["TooltipDataProcessor"]
    if type(tdp) == "table" and type(tdp.AddTooltipPostCall) == "function"
        and type(Enums) == "table" and type(Enums.TooltipDataType) == "table" and Enums.TooltipDataType.Item then
        pcall(tdp.AddTooltipPostCall, Enums.TooltipDataType.Item, Safe)
    else
        for _, tip in ipairs({ GameTooltip, RefTip }) do Hook(tip, "OnTooltipSetItem", Safe) end
    end
end

---------------------------------------------------------------------------
-- Equipment sets: the game's own, ItemRack and Outfitter (by item id).
---------------------------------------------------------------------------
local function ItemRackSets(ids)
    local user = _G["ItemRackUser"]
    if type(user) ~= "table" or type(user.Sets) ~= "table" then return end
    for setName, set in pairs(user.Sets) do
        -- "~" sets (~Unequip, ~CombatQueue) are ItemRack's own bookkeeping.
        local real = not (type(setName) == "string" and setName:sub(1, 1) == "~")
        if real and type(set) == "table" and type(set.equip) == "table" then
            for _, itemString in pairs(set.equip) do
                local id = type(itemString) == "string" and tonumber(itemString:match("^(%d+)"))
                    or tonumber(itemString)
                if id and id > 0 then ids[id] = ids[id] or ("ItemRack: " .. tostring(setName)) end
            end
        end
    end
end

local function OutfitterSets(ids)
    local settings = _G["gOutfitter_Settings"]
    if type(settings) ~= "table" or type(settings.Outfits) ~= "table" then return end
    for _, list in pairs(settings.Outfits) do
        if type(list) == "table" then
            for _, outfit in pairs(list) do
                if type(outfit) == "table" and type(outfit.Items) == "table" then
                    for _, item in pairs(outfit.Items) do
                        local id = type(item) == "table" and tonumber(item.Code)
                        if id and id > 0 then
                            ids[id] = ids[id] or ("Outfitter: " .. tostring(outfit.Name or "outfit"))
                        end
                    end
                end
            end
        end
    end
end

local function SetItemIDs()
    local ids = api.EquipmentSetItemIDs()
    local ok, err = pcall(ItemRackSets, ids)
    if not ok then ns.ReportError("ItemRack sets: " .. tostring(err)) end
    ok, err = pcall(OutfitterSets, ids)
    if not ok then ns.ReportError("Outfitter sets: " .. tostring(err)) end
    return ids
end

---------------------------------------------------------------------------
-- The queue: every eligible item in bags 0-4.
---------------------------------------------------------------------------
local NOT_GEAR = { [""] = true, INVTYPE_BODY = true, INVTYPE_TABARD = true, INVTYPE_BAG = true,
    INVTYPE_QUIVER = true, INVTYPE_AMMO = true, INVTYPE_NON_EQUIP = true, INVTYPE_NON_EQUIP_IGNORE = true }

local function Disenchantable(d, quality)
    if not quality or quality < 2 then return false end
    if quality > EPIC then return false end
    if quality == EPIC and not ns.db.settings.deEpics then return false end
    if d.classID and d.classID ~= 2 and d.classID ~= 4 then return false end
    if not d.equipLoc or NOT_GEAR[d.equipLoc] then return false end
    return true
end

local function SkipKey(bag, slot, link)
    return api.BagItemGUID(bag, slot) or (bag .. ":" .. slot .. ":" .. tostring(link))
end

-- Blue or better gear this character has had on: { [item id] = true }.
local function WornIDs()
    local c = ns.CurrentChar()
    if type(c.deWorn) ~= "table" then c.deWorn = {} end
    return c.deWorn
end

local loggedIn                          -- the character record may not exist before login
local function RecordWorn()
    if not loggedIn then return end
    local worn = WornIDs()
    for slot = 1, 18 do
        local id = slot ~= 4 and api.WornItemID(slot)   -- 4 is the shirt
        if id and not worn[id] then
            -- Not loaded yet: note it anyway (Scan only guards blue and better).
            local q = api.ItemDetails(id).quality
            if not q or q >= 3 then worn[id] = true end
        end
    end
end

-- Does the item carry an enchant? (The second number of its link.)
local function Enchanted(link)
    if type(link) ~= "string" or api.IsSecret(link) then return false end
    local ench = tonumber(link:match("item:%d+:(%d+)"))
    return ench ~= nil and ench > 0
end

-- Why an item needs Shift + a mouse click (nil: a plain click or key takes it).
-- Worth more than its mats only counts when both numbers can be trusted: real
-- AH prices for the mats, and an AH worth only on an item known to be unbound.
-- When the mats have no AH price to compare with, 1g or more on the AH counts.
local function GuardReason(e)
    if e.quality == EPIC then return "epic" end
    if Enchanted(e.link) then return "enchanted" end
    if e.worn then return "you've worn it" end
    if ns.db.settings.deGuardValue ~= false and e.worthFrom == "AH" and e.bound == false
            and (e.worth or 0) >= SELL_FLOOR and (not e.est or (e.estPartial and e.est < e.worth)) then
        return "worth selling, its mats have no AH price"
    end
    if ns.db.settings.deGuardValue ~= false and e.est and e.worth and not e.estPartial
            and e.worth > e.est and (e.worthFrom == "vendor" or e.bound == false) then
        return "worth more than its mats"
    end
    return nil
end

local function Scan()
    queue, leftOut = {}, {}
    local sets = SetItemIDs()
    local ignore, worn = Ignored(), WornIDs()
    local now, pickedHere = GetTime(), false
    for bag = 0, 4 do
        for slot = 1, api.BagSlots(bag) do
            local it = api.BagItem(bag, slot)
            if it and it.id then
                local d = api.ItemDetails(it.link)
                local quality = it.quality or d.quality
                if Disenchantable(d, quality) then
                    if sets[it.id] or api.BagSlotInEquipmentSet(bag, slot) then
                        leftOut[#leftOut + 1] = { link = it.link, why = sets[it.id] or "equipment set" }
                    elseif ns.CarrotKeeps and ns.CarrotKeeps(it.id) then
                        leftOut[#leftOut + 1] = { link = it.link, why = "riding trinket swap" }
                    else
                        local e = { bag = bag, slot = slot, link = it.link, id = it.id, name = d.name or it.link,
                            quality = quality, icon = d.icon, bound = it.bound, locked = it.locked,
                            vendor = d.sellPrice, ah = AHPrice(it.link, it.id),
                            loading = d.name == nil, worn = worn[it.id] and quality >= 3 }
                        -- Expected mats value: our outcome table, else Auctionator's guess.
                        e.outcomes = DEOutcomes(it.link, d, quality)
                        e.est = (e.outcomes and e.outcomes.ev) or DEPrice(it.link)
                        e.estPartial = e.outcomes and e.outcomes.partial
                        -- What you'd get without disenchanting: the AH price if
                        -- it can be sold there, else what a vendor pays.
                        if e.ah and e.bound ~= true then e.worth, e.worthFrom = e.ah, "AH" else
                            e.worth, e.worthFrom = e.vendor, "vendor" end
                        e.guard = GuardReason(e)
                        local key = SkipKey(bag, slot, it.link)
                        if ignore[it.id] then
                            e.state = "ignored"
                        elseif skipped[key] then
                            e.state, e.reason = "skipped", skipped[key]
                        elseif key == picked then
                            pickedHere = true
                        end
                        -- Just disenchanted, but the bag hasn't caught up yet.
                        if finished[key] and now - finished[key] < GONE then e.locked = true end
                        e.key = key
                        queue[#queue + 1] = e
                    end
                end
            end
        end
    end
    if not pickedHere then picked = nil end   -- done, gone, skipped or ignored
end

-- Can't be taken yet: busy, or the game hasn't loaded its details (so we
-- can't tell whether it should be protected).
local function Waiting(e)
    return e.locked or e.loading
end

local function AnyWaiting()
    for _, e in ipairs(queue) do
        if not e.state and Waiting(e) then return true end
    end
    return false
end

-- The item the button will disenchant: not ignored, skipped or busy.
-- A plain click or key takes the first unguarded one. Shift + a mouse click
-- takes the first guarded one (epic, enchanted, worth more than its mats),
-- so those never go by accident and never block the items behind them.
-- A row you picked goes before all others; if it's protected, a plain click
-- does nothing rather than take some other item.
local function Head(shift)
    if picked then
        for _, e in ipairs(queue) do
            if e.key == picked and not e.state then
                if Waiting(e) or (e.guard and not shift) then return nil end
                return e
            end
        end
    end
    for _, e in ipairs(queue) do
        if not e.state and not Waiting(e) and ((shift and e.guard) or (not shift and not e.guard)) then return e end
    end
end

-- Shift only counts on a real mouse click on the button. The key binding
-- "clicks" the button too, so a binding that includes Shift must not pass.
local function ShiftClick(self)
    if not IsShiftKeyDown() then return false end
    if GetTime() - mouseDownAt < 3 then return true end
    local down = IsMouseButtonDown and IsMouseButtonDown("LeftButton")
    return down and self.IsMouseOver and self:IsMouseOver() and true or false
end

---------------------------------------------------------------------------
-- The secure button. One click = one disenchant (the game's own rule).
-- PreClick (out of combat only) aims it at the next item; when there's
-- nothing safe to do it clears "type" so the click does nothing.
---------------------------------------------------------------------------
local function Disarm()
    if button and not api.InCombat() then button:SetAttribute("type", nil) end
end

local Refresh, RefreshSoon       -- defined below the window code

local function PreClick(self)
    if api.InCombat() then return end   -- attributes are locked in combat
    -- A click that never started a cast (moving, mounted...): forget it.
    -- Items the game refuses are skipped by the UI_ERROR_MESSAGE handler.
    if pending and not pending.started and GetTime() - pending.at > STALL then
        pending = nil
    end
    self:SetAttribute("type", nil)
    -- One click at a time: until the game has answered the last one, tapping
    -- fast must not swap the item its answer belongs to.
    if pending and not pending.started and not pending.answered and GetTime() - pending.at < ANSWER then return end
    -- Only with the list on screen: a stray key press must never destroy gear.
    if not win or not win:IsShown() then
        Hint("closed", "open the disenchant window first (/poogey de): the key only works while the list is showing.")
        return
    end
    if not api.KnowsSpell(DE_SPELL) then
        Hint("noSpell", "this character can't disenchant (no Enchanting).")
        return
    end
    if api.IsCasting() then return end   -- still disenchanting the last one
    if api.SpellTargeting() then
        Hint("targeting", "the glowing hand is waiting: click the item in your bags (or right-click to cancel).")
        return
    end
    if GetNumLootItems and (tonumber(GetNumLootItems()) or 0) > 0 then
        Hint("loot", "loot the mats first (turn on Auto Loot to skip this step).")
        return
    end
    Scan()
    local shift = ShiftClick(self)
    local e = Head(shift)
    if not e then
        local guarded = Head(true)
        if not shift and guarded and guarded.key == picked then
            Hint("picked:" .. guarded.key, "the item you picked is protected (" .. guarded.guard .. "): hold Shift and click the button "
                .. "with the mouse, or Shift + left-click its row to unpick it.")
        elseif not shift and guarded then
            Hint("guard:" .. guarded.key, "only protected items left: hold Shift and click the button with the mouse to disenchant "
                .. guarded.link .. " (" .. guarded.guard .. ").")
        elseif not shift and not AnyWaiting() then
            Hint("empty", "nothing left to disenchant.")
        end
        RefreshSoon()
        return
    end
    self:SetAttribute("spell", DEName())
    self:SetAttribute("target-bag", e.bag)
    self:SetAttribute("target-slot", e.slot)
    self:SetAttribute("type", "spell")
    pending = { key = e.key, link = e.link, id = e.id, name = e.name, worth = e.worth, worthFrom = e.worthFrom,
        vendor = e.vendor, ah = e.ah, at = GetTime() }
end

-- The key bound to the button, as the game writes it, or nil.
local function BoundKey()
    local key = api.BindingKeys("CLICK " .. BUTTON_NAME .. ":LeftButton")[1]
    return key and (GetBindingText and GetBindingText(key) or key)
end

local function ButtonTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Disenchant next", 1, 0.82, 0)
    local e, g = Head(false), Head(true)
    if g and not g.guard then g = nil end   -- a picked row that needs no Shift
    if e then
        GameTooltip:AddLine("Click or key: disenchants " .. e.link .. " (the top of the list). One item per click.", 1, 1, 1, true)
    elseif not g then
        GameTooltip:AddLine("Nothing to disenchant right now.", 1, 1, 1, true)
    end
    if g then
        GameTooltip:AddLine("Shift + mouse click: disenchants " .. g.link .. " (" .. g.guard
            .. "). Protected items never go on a plain click or a key press.", 1, 0.5, 1, true)
    end
    local key = BoundKey()
    GameTooltip:AddLine("The game allows one disenchant per click or key press, so click again for the next one. "
        .. (key and ("Your key: " .. key .. ".") or "Bind a key: Key Bindings > AddOns > Poogey Tools."), 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
end

local function KeyDown()
    if not GetCVarBool then return false end
    local ok, v = pcall(GetCVarBool, "ActionButtonUseKeyDown")
    return ok and v and true or false
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function Tip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 0.82, 0)
        local t = type(text) == "function" and text() or text
        if type(t) == "table" then
            for _, l in ipairs(t) do GameTooltip:AddLine(l, 1, 1, 1, true) end
        else
            GameTooltip:AddLine(t, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- What plain clicks would take. Protected items are only counted.
local function Totals()
    local t = { n = 0, worth = 0, vendor = 0, ah = 0, ahN = 0, est = 0, estN = 0, guarded = 0 }
    for _, e in ipairs(queue) do
        if not e.state and e.guard then
            t.guarded = t.guarded + 1
        elseif not e.state then
            t.n = t.n + 1
            t.worth = t.worth + (e.worth or 0)
            t.vendor = t.vendor + (e.vendor or 0)
            if e.ah then t.ah, t.ahN = t.ah + e.ah, t.ahN + 1 end
            if e.est then t.est, t.estN = t.est + e.est, t.estN + 1 end
        end
    end
    return t
end

local function RunTotals()
    local r = { items = #run.items, worth = 0, vendor = 0, mats = 0, matsN = 0 }
    for _, it in ipairs(run.items) do
        r.worth = r.worth + (it.worth or 0)
        r.vendor = r.vendor + (it.vendor or 0)
    end
    for _, id in ipairs(run.matOrder) do
        local m = run.mats[id]
        local p = MatPrice(m.link, id)
        m.price = p
        r.mats = r.mats + (p or 0) * m.count
        r.matsN = r.matsN + m.count
    end
    return r
end

local function RowTooltip(self)
    local e = self.entry
    if not e then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetHyperlink, GameTooltip, e.link) then GameTooltip:AddLine(e.link) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Vendor: " .. Money(e.vendor) .. "   AH: " .. Money(e.ah)
        .. (e.bound and "  (soulbound)" or ""), 1, 1, 1, true)
    if e.outcomes then
        AddDELines(GameTooltip, e.outcomes)
    else
        GameTooltip:AddLine("Mats estimate: " .. Money(e.est)
            .. (e.est and "" or (HasAuctionator() and "  (needs a newer Auctionator)" or "  (needs Auctionator)")), 1, 1, 1, true)
    end
    if e.state == "skipped" then
        GameTooltip:AddLine("Skipped: " .. tostring(e.reason) .. ". Left-click to put it back on the list.", 1, 0.5, 0.5, true)
        GameTooltip:AddLine("Right-click: never disenchant this item (any copy, on all your characters).", 0.7, 0.7, 0.7, true)
    elseif e.state == "ignored" then
        GameTooltip:AddLine("Ignored. Right-click to allow disenchanting it again.", 1, 0.5, 0.5, true)
    else
        if e.guard then
            GameTooltip:AddLine("Protected (" .. e.guard .. "): hold Shift and click the big button with the mouse.", 1, 0.5, 1, true)
        end
        GameTooltip:AddLine(e.key == picked and "You picked this one: it goes next. Shift + left-click to undo."
            or "Shift + left-click: do this one next.", 0.7, 0.7, 0.7, true)
        GameTooltip:AddLine("Left-click: skip it for now (until New run or /reload).", 0.7, 0.7, 0.7, true)
        GameTooltip:AddLine("Right-click: never disenchant this item (any copy, on all your characters).", 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

local function RowClick(self, mouse)
    local e = self.entry
    if not e then return end
    if mouse == "RightButton" then
        if Ignored()[e.id] then
            Ignored()[e.id] = nil
            ns.Print("will disenchant " .. e.link .. " again.")
        else
            Ignored()[e.id] = true
            skipped[e.key] = nil
            ns.Print("won't disenchant " .. e.link .. " (right-click it again with Show ignored on to undo).")
        end
    elseif IsShiftKeyDown() then
        if e.state == "ignored" then return end
        skipped[e.key], misses[e.key] = nil, nil
        picked = picked ~= e.key and e.key or nil
    elseif e.state == "skipped" then
        skipped[e.key], misses[e.key] = nil, nil
    elseif not e.state then
        skipped[e.key] = "you skipped it for now"
    end
    Refresh()
end

local function CreateRow(parent, i)
    local r = CreateFrame("Button", nil, parent)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.poogeyDERow = true   -- the item tooltip hook leaves these rows to RowTooltip
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(ROW_H - 4, ROW_H - 4)
    r.icon:SetPoint("LEFT", 2, 0)
    local function Cell(w, justify)
        local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH(justify or "LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        if w then fs:SetWidth(w) end
        ns.Skin.Font(fs)
        return fs
    end
    r.name = Cell(nil)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 4, 0)
    r.est = Cell(76, "RIGHT")
    r.est:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.worth = Cell(76, "RIGHT")
    r.worth:SetPoint("RIGHT", r.est, "LEFT", -4, 0)
    r.name:SetPoint("RIGHT", r.worth, "LEFT", -4, 0)
    r:SetScript("OnEnter", RowTooltip)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", ns.Safe(RowClick))
    return r
end

local function Check(parent, label, tip, onClick)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb.text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cb.text:SetPoint("LEFT", cb, "RIGHT", 1, 0)
    cb.text:SetText(label)
    cb:SetScript("OnClick", ns.Safe(onClick))
    Tip(cb, label, tip)
    ns.Skin.Check(cb)
    return cb
end

local function MakeButton()
    if button or api.InCombat() or not win then return end
    local b = CreateFrame("Button", BUTTON_NAME, win, "SecureActionButtonTemplate,UIPanelButtonTemplate")
    b:SetHeight(34)
    b:SetPoint("TOPLEFT", win, "TOPLEFT", 10, -100)
    b:SetPoint("TOPRIGHT", win, "TOPRIGHT", -10, -100)
    b:RegisterForClicks(KeyDown() and "AnyDown" or "AnyUp")
    b:SetText("Disenchant next")
    local fs = b.GetFontString and b:GetFontString()
    if fs then pcall(fs.SetFontObject, fs, ns.Skin.HEAD_LARGE) end
    b:SetScript("PreClick", ns.Safe(PreClick))
    b:SetScript("PostClick", ns.Safe(function()
        mouseDownAt = 0
        RefreshSoon()
    end))
    b:HookScript("OnMouseDown", function() mouseDownAt = GetTime() end)
    -- Pressed on the button but let go somewhere else: no click, so no Shift pass.
    b:HookScript("OnMouseUp", function(self)
        if not (self.IsMouseOver and self:IsMouseOver()) then mouseDownAt = 0 end
    end)
    b:SetScript("OnEnter", ButtonTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Button(b)
    button = b
end

local function CreateWindow()
    if win or api.InCombat() then return end
    win = CreateFrame("Frame", "PoogeyToolsDisenchantFrame", UIParent,
        BackdropTemplateMixin and "BackdropTemplate" or nil)
    win:SetSize(WIN_W, WIN_H)
    win:SetFrameStrata("MEDIUM")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.settings.deWindow = { point, relPoint, x, y }
    end)
    if win.SetBackdrop then
        win:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        win:SetBackdropColor(ns.Skin.Color("window"))
    end
    local pos = ns.db.settings.deWindow
    if type(pos) == "table" and pos[1] then
        win:SetPoint(pos[1], UIParent, pos[2] or pos[1], tonumber(pos[3]) or 0, tonumber(pos[4]) or 0)
    else
        win:SetPoint("CENTER", UIParent, "CENTER", -250, 0)
    end
    win:Hide()
    table.insert(UISpecialFrames, "PoogeyToolsDisenchantFrame")

    local title = win:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Disenchant")
    win.status = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    win.status:SetPoint("LEFT", title, "RIGHT", 8, 0)
    win.status:SetPoint("RIGHT", win, "RIGHT", -30, 0)
    win.status:SetJustifyH("LEFT")

    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() if not api.InCombat() then win:Hide() end end)
    Tip(close, "Close", "Closes the disenchant window. The Disenchant key does nothing while it's closed.")
    ns.Skin.Close(close)

    -- Stat tiles: the bag queue on top, this run below.
    local TW, TG = ns.Skin.TILE_W, ns.Skin.TILE_GAP
    local function TileAt(col, row, label, accent)
        local t = ns.Skin.Tile(win, label, accent)
        t:SetPoint("TOPLEFT", win, "TOPLEFT", 12 + (col - 1) * (TW + TG), -30 - (row - 1) * (ns.Skin.TILE_H + 4))
        return t
    end
    win.tQueue = TileAt(1, 1, "to disenchant", { 0.4, 0.73, 1 })
    win.tWorth = TileAt(2, 1, "items worth", { 0.9, 0.75, 0.3 })
    win.tEst = TileAt(3, 1, "est. mats", { 0.64, 0.21, 0.93 })
    win.tDone = TileAt(1, 2, "done", { 0.4, 0.73, 1 })
    win.tMats = TileAt(2, 2, "mats worth", { 0.64, 0.21, 0.93 })
    win.tProfit = TileAt(3, 2, "profit", { 0.25, 1, 0.25 })
    Tip(win.tQueue, "To disenchant", function()
        local t = Totals()
        return { t.n .. " green" .. (ns.db.settings.deEpics and ", blue or purple" or " or blue")
            .. " armor and weapons in your bags that a plain click takes (not ignored, not left out).",
            t.guarded > 0 and ("+" .. t.guarded .. " protected (epic, enchanted, worn by you or worth more than the mats): "
                .. "Shift + mouse click for those. They aren't in the totals.") or nil }
    end)
    Tip(win.tWorth, "What these items are worth", function()
        local t = Totals()
        return { "If you didn't disenchant them: " .. Money(t.worth)
            .. ". That's the AH price for items you could sell there, else the vendor price.",
            "Vendor total: " .. Money(t.vendor) .. ".",
            HasAuctionator() and ("AH prices found for " .. t.ahN .. " of " .. t.n .. " items (Auctionator, your last scan).")
                or "Auctionator isn't loaded: vendor prices only." }
    end)
    Tip(win.tEst, "Expected mats", function()
        local t = Totals()
        if t.estN == 0 then
            return HasAuctionator() and "No prices for these mats yet. Do a full scan at the AH."
                or "Needs mat prices: install Auctionator and do a scan (vendor prices are used meanwhile)."
        end
        return { "What the mats should sell for on average: " .. Money(t.est) .. " (" .. t.estN .. " of " .. t.n .. " items).",
            "Each item's possible results and their chances times your Auctionator prices. Hover a row to see them.",
            "Compare with Items worth: if the mats are worth less, sell the items instead." }
    end)
    Tip(win.tDone, "Disenchanted this run", function()
        local r = RunTotals()
        return { r.items .. " item(s) disenchanted with the button since you opened this run.",
            "They were worth " .. Money(r.worth) .. " (vendor " .. Money(r.vendor) .. ").",
            "New run (bottom) starts the count again; so does /reload." }
    end)
    Tip(win.tMats, "Mats you received", function()
        local r = RunTotals()
        local lines = { r.matsN .. " mats, worth " .. Money(r.mats) .. " at AH prices (vendor price when the AH has none)." }
        for _, id in ipairs(run.matOrder) do
            local m = run.mats[id]
            lines[#lines + 1] = m.count .. "x " .. m.link .. "  " .. Money(m.price and m.price * m.count)
        end
        return lines
    end)
    Tip(win.tProfit, "Profit or loss", function()
        local r = RunTotals()
        return { "Mats worth " .. Money(r.mats) .. " minus what the items were worth " .. Money(r.worth) .. ".",
            "Green: disenchanting paid off. Red: selling the items would have made more." }
    end)

    MakeButton()

    win.epics = Check(win, "Include epics", "Also list purple armor and weapons. To disenchant one you hold Shift and click the button with the mouse, so it can't happen by accident (a key press never takes one).",
        function(self)
            ns.db.settings.deEpics = self:GetChecked() and true or nil
            Refresh()
        end)
    win.epics:SetPoint("TOPLEFT", win, "TOPLEFT", 10, -138)
    win.showIgnored = Check(win, "Show ignored", "Show the items you right-clicked to never disenchant (greyed out). Right-click one again to allow it.",
        function(self)
            ns.db.settings.deShowIgnored = self:GetChecked() and true or nil
            Refresh()
        end)
    win.showIgnored:SetPoint("LEFT", win.epics.text, "RIGHT", 12, 0)
    win.guard = Check(win, "Protect value", "On: an item worth more than the mats it should give (a red star) needs Shift + a mouse click, like an epic. "
        .. "So does one that sells for 1g or more when its mats have no auction price to compare. "
        .. "Epics, enchanted items and blue gear you've worn always need it.",
        function(self)
            if self:GetChecked() then ns.db.settings.deGuardValue = nil else ns.db.settings.deGuardValue = false end
            Refresh()
        end)
    win.guard:SetPoint("LEFT", win.showIgnored.text, "RIGHT", 12, 0)

    win.leftOut = CreateFrame("Frame", nil, win)
    win.leftOut:SetSize(70, 20)
    win.leftOut:SetPoint("TOPRIGHT", win, "TOPRIGHT", -12, -139)
    win.leftOut:EnableMouse(true)
    win.leftOut.text = win.leftOut:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    win.leftOut.text:SetPoint("RIGHT")
    win.leftOut.text:SetJustifyH("RIGHT")
    Tip(win.leftOut, "Left out: equipment sets and riding trinkets", function()
        if #leftOut == 0 then return "Nothing in your bags is in an equipment set or part of the Carrot on a Stick swap." end
        local lines = {}
        for _, l in ipairs(leftOut) do lines[#lines + 1] = l.link .. "  " .. GREY .. l.why .. "|r" end
        return lines
    end)

    -- Column heads and the list.
    local function ColHead(text, x, w, justify)
        local fs = win:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD_SMALL)
        fs:SetPoint("TOPRIGHT", win, "TOPRIGHT", x, -164)
        fs:SetWidth(w)
        fs:SetJustifyH(justify)
        fs:SetText(text)
        return fs
    end
    local nameHead = win:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD_SMALL)
    nameHead:SetPoint("TOPLEFT", win, "TOPLEFT", 14, -164)
    nameHead:SetText("Item (click: skip, Shift-click: do next)")
    ColHead("Mats est.", -36, 76, "RIGHT")
    ColHead("Worth", -116, 76, "RIGHT")

    win.scroll = CreateFrame("ScrollFrame", "PoogeyToolsDisenchantScroll", win, "UIPanelScrollFrameTemplate")
    win.scroll:SetPoint("TOPLEFT", win, "TOPLEFT", 10, -178)
    win.scroll:SetPoint("TOPRIGHT", win, "TOPRIGHT", -32, -178)
    win.scroll:SetHeight(NUM_ROWS * ROW_H)
    win.content = CreateFrame("Frame", nil, win.scroll)
    win.content:SetSize(WIN_W - 42, 1)
    win.scroll:SetScrollChild(win.content)
    ns.Skin.Scroll(win.scroll)
    win.rows = {}
    win.empty = win.content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    win.empty:SetPoint("TOPLEFT", 4, -4)
    win.empty:SetPoint("RIGHT", win.content, "RIGHT", -4, 0)
    win.empty:SetJustifyH("LEFT")

    -- Mats received this run.
    local matsHead = win:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD_SMALL)
    matsHead:SetPoint("TOPLEFT", win, "TOPLEFT", 14, -186 - NUM_ROWS * ROW_H)
    matsHead:SetText("Mats received this run")
    win.mats = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    win.mats:SetPoint("TOPLEFT", matsHead, "BOTTOMLEFT", 0, -4)
    win.mats:SetPoint("RIGHT", win, "RIGHT", -14, 0)
    win.mats:SetJustifyH("LEFT")
    win.mats:SetJustifyV("TOP")
    win.mats:SetHeight(44)
    ns.Skin.Font(win.mats)

    local newRun = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    newRun:SetSize(100, 22)
    newRun:SetPoint("BOTTOMLEFT", 10, 10)
    newRun:SetText("New run")
    newRun:SetScript("OnClick", ns.Safe(function()
        local r = RunTotals()
        if r.items > 0 or r.matsN > 0 then
            ns.Print(string.format("disenchant run: %d items (worth %s) -> mats worth %s, profit %s.",
                r.items, Money(r.worth), Money(r.mats), SignedMoney(r.mats - r.worth)))
        end
        run = { items = {}, mats = {}, matOrder = {} }
        wipe(skipped)
        wipe(misses)
        picked = nil
        Refresh()
    end))
    Tip(newRun, "New run", "Prints this run's totals in chat, then starts counting from zero. Also puts back items you skipped or the game refused.")
    ns.Skin.Button(newRun)

    win.foot = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    win.foot:SetPoint("LEFT", newRun, "RIGHT", 10, 0)
    win.foot:SetPoint("RIGHT", win, "RIGHT", -12, 0)
    win.foot:SetJustifyH("LEFT")
    if win.foot.SetWordWrap then win.foot:SetWordWrap(false) end

    win:SetScript("OnShow", ns.Safe(function()
        RecordWorn()
        Refresh()
    end))

    ns.Skin.Panel(win)
    ns.Skin.Fonts(win, 0)
end

-- The big button's label, from the last scan: what's happening now, else what
-- a click would take. With Shift held it names the protected item a Shift +
-- mouse click would take.
local function UpdateButton(known)
    if not button or api.InCombat() then return end
    if known == nil then known = api.KnowsSpell(DE_SPELL) end
    local shift = IsShiftKeyDown() and true or false
    local head, guarded = Head(shift), Head(true)
    if not known then
        button:SetText("Can't disenchant on this character")
    elseif pending and pending.started and api.IsCasting() then
        button:SetText("Disenchanting " .. (pending.name or "") .. "...")
    elseif GetNumLootItems and (tonumber(GetNumLootItems()) or 0) > 0 then
        button:SetText("Loot the mats first")
    elseif head then
        button:SetText((shift and head.guard and "Shift-click: " or "Disenchant next: ") .. (head.name or "?"))
    elseif AnyWaiting() then
        button:SetText("Waiting for the game...")
    elseif shift then
        button:SetText("Nothing protected to disenchant")
    elseif guarded then
        button:SetText("Hold Shift and click: " .. (guarded.name or "?"))
    else
        button:SetText("Nothing to disenchant")
    end
end

-- No free slot in the backpack or a normal bag (false when the game can't say).
local function BagsFull()
    local free = 0
    for bag = 0, 4 do
        if api.BagSlots(bag) > 0 then
            local n, family = api.BagFreeSlots(bag)
            if not n then return false end
            if (family or 0) == 0 then free = free + n end
        end
    end
    return free == 0
end

Refresh = function()
    if not win or not win:IsShown() then return end
    Scan()
    local t = Totals()
    local r = RunTotals()
    local auc = HasAuctionator()

    win.tQueue.num:SetText(t.n .. (t.guarded > 0 and (GREY .. " +" .. t.guarded .. "|r") or ""))
    win.tWorth.num:SetText(Money(t.worth))
    win.tEst.num:SetText(t.estN > 0 and Money(t.est) or (GREY .. "-|r"))
    win.tDone.num:SetText(r.items)
    win.tMats.num:SetText(Money(r.mats))
    local profit = r.mats - r.worth
    win.tProfit.num:SetText((r.items > 0 or r.matsN > 0) and SignedMoney(profit) or (GREY .. "-|r"))
    win.tProfit.label:SetText((r.items > 0 and profit < 0) and "loss" or "profit")

    local known = api.KnowsSpell(DE_SPELL)
    if not known then
        win.status:SetText(RED .. "this character can't disenchant|r")
    elseif BagsFull() then
        win.status:SetText(RED .. "your bags are full: new mats may not fit|r")
    elseif not auc then
        win.status:SetText("vendor prices (Auctionator not loaded)")
    else
        win.status:SetText("prices from your last Auctionator scan")
    end

    UpdateButton(known)

    win.epics:SetChecked(ns.db.settings.deEpics and true or false)
    win.showIgnored:SetChecked(ns.db.settings.deShowIgnored and true or false)
    win.guard:SetChecked(ns.db.settings.deGuardValue ~= false)
    win.leftOut.text:SetText(#leftOut > 0 and (#leftOut .. " left out") or "")

    -- Rows: the one you picked, then active ones (in bag order, top = next),
    -- protected ones (Shift) under those, then skipped, then ignored.
    local list = {}
    for _, e in ipairs(queue) do if not e.state and e.key == picked then list[#list + 1] = e end end
    for _, e in ipairs(queue) do if not e.state and not e.guard and e.key ~= picked then list[#list + 1] = e end end
    for _, e in ipairs(queue) do if not e.state and e.guard and e.key ~= picked then list[#list + 1] = e end end
    for _, e in ipairs(queue) do if e.state == "skipped" then list[#list + 1] = e end end
    if ns.db.settings.deShowIgnored then
        for _, e in ipairs(queue) do if e.state == "ignored" then list[#list + 1] = e end end
    end
    for i, e in ipairs(list) do
        local row = win.rows[i]
        if not row then
            row = CreateRow(win.content, i)
            win.rows[i] = row
        end
        row.entry = e
        row.icon:SetTexture(e.icon)
        local dim = e.state ~= nil
        row.icon:SetDesaturated(dim)
        local name = e.link
        if e.state == "ignored" then name = GREY .. (e.name or "?") .. " (ignored)|r"
        elseif e.state == "skipped" then name = GREY .. (e.name or "?") .. "|r " .. RED .. "(skipped)|r"
        elseif e.loading then name = name .. GREY .. " (loading)|r"
        elseif e.locked then name = name .. GREY .. " (busy)|r" end
        if e.key == picked and not e.state then name = GOLD .. "Next:|r " .. name end
        if e.bound == false and e.ah then name = name .. BLUE .. " BoE|r" end
        if not e.state and e.guard then name = name .. "|cffff80ff (Shift)|r" end
        row.name:SetText(name)
        row.worth:SetText(Money(e.worth))
        -- Green when the mats are worth more than the item, red when less.
        local est = Money(e.est)
        -- Not when some mats only had vendor prices: that total is a low guess.
        if e.estPartial then est = GREY .. "?|r " .. est
        elseif e.est and e.worth then est = (e.est >= e.worth and GREEN or RED) .. "*|r " .. est end
        row.est:SetText(est)
        row:SetAlpha(dim and 0.6 or 1)
        row:Show()
    end
    for i = #list + 1, #win.rows do
        win.rows[i].entry = nil
        win.rows[i]:Hide()
    end
    win.content:SetHeight(math.max(#list * ROW_H, 1))
    if #list == 0 then
        win.empty:SetText("No green or blue armor or weapons in your bags. Loot some, then come back!")
        win.empty:Show()
    else
        win.empty:Hide()
    end

    if #run.matOrder == 0 then
        win.mats:SetText(GREY .. "Nothing yet. Click Disenchant next and the mats show here with their value.|r")
    else
        local parts = {}
        for _, id in ipairs(run.matOrder) do
            local m = run.mats[id]
            parts[#parts + 1] = m.count .. "x " .. m.link .. " " .. Money(m.price and m.price * m.count)
        end
        win.mats:SetText(table.concat(parts, ",  "))
    end
    local key = BoundKey()
    win.foot:SetText(r.items > 0 and string.format("%d disenchanted: %s in items -> %s in mats",
        r.items, Money(r.worth), Money(r.mats)) or (key and ("Your key: " .. key .. ". One item per press.") or "Tip: bind a key to Disenchant next and just tap it."))
end

local refreshQueued
RefreshSoon = function()
    if refreshQueued or not win or not win:IsShown() then return end
    refreshQueued = true
    C_Timer.After(0.2, ns.Safe(function()
        refreshQueued = nil
        Refresh()
    end))
end

---------------------------------------------------------------------------
-- Following the casts and the loot
---------------------------------------------------------------------------
-- The id of one cast attempt from a spellcast event, or nil if it has none.
local function CastGUID(guid)
    if type(guid) ~= "string" or api.IsSecret(guid) or not guid:find("^Cast%-") then return nil end
    return guid
end

-- False only when the event surely belongs to another attempt than pending's.
local function OurCast(guid)
    guid = CastGUID(guid)
    return not (guid and pending.guid and guid ~= pending.guid)
end

ns.On("UNIT_SPELLCAST_START", function(_, unit, ...)
    if unit ~= "player" or not pending or not IsDE(...) then return end
    -- A click from a while ago that never cast: this disenchant isn't its item.
    if GetTime() - pending.at > STALL then
        pending = nil
        return
    end
    pending.started, pending.guid = true, CastGUID((...))
    UpdateButton()
end)

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, ...)
    if unit ~= "player" or not IsDE(...) then return end
    -- If this cast's loot was already counted, don't open the loot window
    -- check again (mob loot right after could be taken for mats).
    lastDE = (pending and pending.looted) and 0 or GetTime()
    if pending and OurCast((...)) then
        misses[pending.key] = nil
        if picked == pending.key then picked = nil end
        finished[pending.key] = GetTime()
        C_Timer.After(GONE + 0.1, ns.Safe(function() RefreshSoon() end))
        run.items[#run.items + 1] = { link = pending.link, worth = pending.worth, vendor = pending.vendor, ah = pending.ah }
        pending = nil
    end
    RefreshSoon()
end)

local function CastStopped(_, unit, ...)
    if unit ~= "player" or not pending or not IsDE(...) then return end
    -- A cast the game refused before it started is left to the red-error
    -- check below (which skips the item) or to PreClick's STALL timeout.
    if not pending.started then
        pending.answered = true   -- so the next click counts at once
        return
    end
    -- Tapping during a cast fails that extra try, not the cast itself.
    if not OurCast((...)) then return end
    pending = nil
    RefreshSoon()
end
ns.On("UNIT_SPELLCAST_FAILED", CastStopped)
ns.On("UNIT_SPELLCAST_INTERRUPTED", CastStopped)

-- Red errors that say "not right now" rather than "not this item".
local TRANSIENT = { "SPELL_FAILED_MOVING", "SPELL_FAILED_NOT_MOUNTED", "SPELL_FAILED_NOT_STANDING",
    "SPELL_FAILED_SPELL_IN_PROGRESS", "SPELL_FAILED_NOT_ON_TAXI", "SPELL_FAILED_NOT_SHAPESHIFT",
    "SPELL_FAILED_STUNNED", "SPELL_FAILED_SILENCED", "SPELL_FAILED_INTERRUPTED", "SPELL_FAILED_ITEM_NOT_READY",
    "SPELL_FAILED_NOT_READY", "ERR_CLIENT_LOCKED_OUT",
    "ERR_SPELL_COOLDOWN", "ERR_NOT_WHILE_MOVING", "ERR_ABILITY_COOLDOWN", "ERR_GENERIC_NO_TARGET",
    "ERR_INV_FULL", "ERR_ITEM_LOCKED", "ERR_OBJECT_IS_BUSY", "ERR_ATTACK_MOUNTED", "ERR_NOT_WHILE_SHAPESHIFTED",
    "ERR_PLAYER_DEAD", "ERR_USE_LOCKED", "ERR_LOOT_LOCKED" }
local function Transient(msg)
    for _, g in ipairs(TRANSIENT) do
        if _G[g] == msg then return true end
    end
    return false
end

-- The game's red error text right after a click: if it says the item can't
-- be disenchanted or the skill is too low, skip that item so the queue moves
-- on. Other errors (moving, mounted, busy) just let you click again.
ns.On("UI_ERROR_MESSAGE", function(_, ...)
    if not pending or pending.started or pending.missed or GetTime() - pending.at > STALL then return end
    pending.answered = true
    local never = _G["SPELL_FAILED_CANT_BE_DISENCHANTED"]
    for i = 1, select("#", ...) do
        local msg = select(i, ...)
        if type(msg) == "string" and not api.IsSecret(msg) then
            -- This item can never be disenchanted: put it on the "never" list,
            -- so it doesn't come back every session.
            if type(never) == "string" and msg == never then
                Ignored()[pending.id] = true
                ns.Print(pending.link .. " can't be disenchanted, so it's on your \"never\" list now "
                    .. "(to undo: tick Show ignored and right-click it).")
                pending = nil
                RefreshSoon()
                return
            end
            local low = msg:lower()
            if low:find("disenchant", 1, true) or low:find("skill", 1, true) then
                skipped[pending.key] = msg
                pending = nil
                RefreshSoon()
                return
            end
            -- Any other refusal (other wording, another language): the same
            -- message twice running on the same item skips it too, so the
            -- queue can't jam. Moving, mounted and the like never count.
            if not Transient(msg) then
                local m = misses[pending.key]
                if m and m.msg == msg then m.n = m.n + 1 else m = { msg = msg, n = 1 } end
                misses[pending.key] = m
                if m.n >= 2 then
                    skipped[pending.key] = msg
                    misses[pending.key] = nil
                    pending = nil
                    RefreshSoon()
                else
                    pending.missed = true   -- this click is answered; the next one counts afresh
                end
                return
            end
        end
    end
end)

-- Loot right after a disenchant is its mats. Where the game says where the
-- loot came from, loot from a mob or chest never counts.
-- LOOT_READY comes first: fast-loot addons empty the window before LOOT_OPENED.
local function CountMats(event)
    if GetTime() - lootAt < 1 then return end       -- LOOT_OPENED after LOOT_READY: already counted
    local recent = GetTime() - lastDE < LOOT_WINDOW
    if not recent and not (pending and pending.started and not pending.looted) then return end
    local slots, n = api.LootSlots()
    if #slots == 0 or (event == "LOOT_READY" and #slots < n) then return end
    for _, s in ipairs(slots) do
        if s.fromItem == false then return end
    end
    -- One loot window per disenchant. The one that just finished comes first:
    -- the next cast may have started before its loot arrived.
    lootAt = GetTime()
    if recent then lastDE = 0 else pending.looted = true end
    for _, s in ipairs(slots) do
        if s.id then
            local m = run.mats[s.id]
            if not m then
                m = { link = s.link, count = 0 }
                run.mats[s.id] = m
                run.matOrder[#run.matOrder + 1] = s.id
            end
            m.count = m.count + s.count
        end
    end
    RefreshSoon()
end
ns.On("LOOT_READY", CountMats)
ns.On("LOOT_OPENED", function(event)
    CountMats(event)
    RefreshSoon()
end)
ns.On("LOOT_CLOSED", function() RefreshSoon() end)

ns.On("PLAYER_EQUIPMENT_CHANGED", RecordWorn)
ns.On("PLAYER_ENTERING_WORLD", RecordWorn)

ns.On("BAG_UPDATE", function() RefreshSoon() end)
ns.On("BAG_UPDATE_DELAYED", function() RefreshSoon() end)
ns.On("GET_ITEM_INFO_RECEIVED", function() RefreshSoon() end)

-- Combat: the window holds a secure button, so it can't be hidden or changed
-- once combat starts. Close it (and disarm the button) just before.
local reopen
ns.On("PLAYER_REGEN_DISABLED", function()
    Disarm()
    pending = nil
    if win and win:IsShown() then
        reopen = true
        win:Hide()
    end
end)

ns.On("PLAYER_REGEN_ENABLED", function()
    if not win then CreateWindow() end
    MakeButton()
    if reopen and win then
        reopen = nil
        win:Show()
    end
end)

-- "Cast on key down" changed: listen for the matching half of the click.
-- Shift pressed or let go: the button names what a click would take now.
ns.On("MODIFIER_STATE_CHANGED", function()
    if win and win:IsShown() then UpdateButton() end
end)

ns.On("CVAR_UPDATE", function()
    if button and not api.InCombat() then button:RegisterForClicks(KeyDown() and "AnyDown" or "AnyUp") end
end)

-- Made at login (hidden) so the key binding has its button; the key itself
-- only disenchants while the window is open (see PreClick).
ns.On("PLAYER_LOGIN", function()
    CreateWindow()
    loggedIn = true
    RecordWorn()
end)

_G["BINDING_NAME_CLICK " .. BUTTON_NAME .. ":LeftButton"] = "Disenchant next item"

function ns.ToggleDisenchant()
    if api.InCombat() then
        ns.Print("can't open the disenchant window in combat.")
        return
    end
    if not win then CreateWindow() end
    if not win then return end
    win:SetShown(not win:IsShown())
end

local function Command()
    ns.ToggleDisenchant()
end
ns.AddCommand("de", "open the mass disenchant window (value of items and mats)", Command)
ns.AddCommand("disenchant", "same as /poogey de", Command)
