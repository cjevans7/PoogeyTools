-- PoogeyTools: Compatibility layer
-- WoW clients differ in which API they expose: older Classic clients use
-- global functions (GetFactionInfo, GetTradeSkillInfo, GetSpellInfo...),
-- newer ones moved them into namespaces (C_Reputation, C_TradeSkillUI,
-- C_Spell). Everything else in PoogeyTools goes through these wrappers, which
-- pick whichever version this client has.

local _, ns = ...
local api = {}
ns.API = api

---------------------------------------------------------------------------
-- Secret values
-- Newer engines hand addons "secret" numbers in restricted situations (e.g.
-- spell cooldowns in combat). Addon code may hold them but any comparison
-- throws an error. api.IsSecret(v) says whether v is one; the cooldown
-- wrappers below return nil instead of a secret, so callers never see one.
---------------------------------------------------------------------------
local issecret = _G.issecretvalue

local function ComparisonFails(v)
    return not pcall(function() return v < 0 end)
end

-- Must never compare v itself before knowing it's not secret (even v == nil
-- could error). issecretvalue and type() are both safe on any value.
function api.IsSecret(v)
    if issecret then return issecret(v) and true or false end
    -- Clients without issecretvalue: test whether comparing it errors.
    -- This only detects secret numbers; such clients aren't expected to
    -- have secret strings.
    if type(v) == "number" then return ComparisonFails(v) end
    return false
end

-- Returns start, duration only if both are plain numbers; otherwise nil.
local function Readable(start, duration)
    if type(start) ~= "number" or type(duration) ~= "number" then return nil end
    if api.IsSecret(start) or api.IsSecret(duration) then return nil end
    -- Belt and braces: a value issecretvalue() lets through can still
    -- refuse comparison (seen on this client), so test that directly.
    if ComparisonFails(start) or ComparisonFails(duration) then return nil end
    return start, duration
end

---------------------------------------------------------------------------
-- Reputation
-- api.FactionInfo(i) returns a table:
--   { name, standing, value, min, max, id, isHeader, isCollapsed, hasRep, isChild }
---------------------------------------------------------------------------
local R = C_Reputation
local newRep = R and R.GetNumFactions and R.GetFactionDataByIndex

function api.NumFactions()
    if newRep then return R.GetNumFactions() or 0 end
    return GetNumFactions and GetNumFactions() or 0
end

function api.FactionInfo(i)
    if newRep then
        local d = R.GetFactionDataByIndex(i)
        if not d then return nil end
        return {
            name = d.name,
            standing = d.reaction,
            value = d.currentStanding,
            min = d.currentReactionThreshold,
            max = d.nextReactionThreshold,
            id = d.factionID,
            isHeader = d.isHeader,
            isCollapsed = d.isCollapsed,
            hasRep = d.isHeaderWithRep,
            isChild = d.isChild,
        }
    end
    if not GetFactionInfo then return nil end
    local name, _, standing, barMin, barMax, value, _, _, isHeader, isCollapsed, hasRep, _, isChild, id =
        GetFactionInfo(i)
    if not name then return nil end
    return {
        name = name, standing = standing, value = value, min = barMin, max = barMax, id = id,
        isHeader = isHeader, isCollapsed = isCollapsed, hasRep = hasRep, isChild = isChild,
    }
end

function api.ExpandFaction(i)
    if R and R.ExpandFactionHeader then return R.ExpandFactionHeader(i) end
    if ExpandFactionHeader then return ExpandFactionHeader(i) end
end

function api.CollapseFaction(i)
    if R and R.CollapseFactionHeader then return R.CollapseFactionHeader(i) end
    if CollapseFactionHeader then return CollapseFactionHeader(i) end
end

---------------------------------------------------------------------------
-- Spells
---------------------------------------------------------------------------
function api.SpellName(spellID)
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(spellID)
        return info and info.name
    end
    if GetSpellInfo then return (GetSpellInfo(spellID)) end
end

-- The ability's icon, or nil.
function api.SpellIcon(spellID)
    if C_Spell and C_Spell.GetSpellTexture then return (C_Spell.GetSpellTexture(spellID)) end
    local old = _G["GetSpellTexture"]
    return old and (old(spellID)) or nil
end

-- Where you stand: yards north, yards west and the continent, or nil when the
-- game won't say (in a dungeon, or a secret value).
function api.PlayerSpot()
    if type(UnitPosition) ~= "function" then return nil end
    local ok, x, y, _, continent = pcall(UnitPosition, "player")
    if not ok or api.IsSecret(x) or api.IsSecret(y) or api.IsSecret(continent) then return nil end
    if type(x) ~= "number" or type(y) ~= "number" or type(continent) ~= "number" then return nil end
    return x, y, continent
end

-- Which way you face: 0 is north, growing to the left. nil when unknown.
function api.Facing()
    if type(GetPlayerFacing) ~= "function" then return nil end
    local ok, f = pcall(GetPlayerFacing)
    if not ok or api.IsSecret(f) or type(f) ~= "number" then return nil end
    return f
end

-- A map's name in the game's language, or nil.
function api.MapName(id)
    if not (C_Map and C_Map.GetMapInfo) then return nil end
    local ok, info = pcall(C_Map.GetMapInfo, id)
    return ok and type(info) == "table" and info.name or nil
end

-- Returns start, duration (GetTime() based), like the classic API.
-- Returns nil when the game won't tell us right now (secret values).
function api.SpellCooldown(spellID)
    if C_Spell and C_Spell.GetSpellCooldown then
        local cd = C_Spell.GetSpellCooldown(spellID)
        if cd then return Readable(cd.startTime, cd.duration) end
        return nil
    end
    if GetSpellCooldown then return Readable(GetSpellCooldown(spellID)) end
end

---------------------------------------------------------------------------
-- Profession window
-- api.TradeSkillRecipes() returns a list of { name, remaining } for the
-- open profession, where remaining is cooldown seconds left (0 if ready).
-- Returns nil if no profession API is available at all.
---------------------------------------------------------------------------
local T = C_TradeSkillUI

local function OldTradeSkillList()
    local list = {}
    for i = 1, GetNumTradeSkills() do
        local name, skillType = GetTradeSkillInfo(i)
        if name and skillType ~= "header" and skillType ~= "subheader" then
            local remaining = (GetTradeSkillCooldown(i)) or 0
            -- A secret cooldown is unknown: leave the recipe out of this scan.
            if not api.IsSecret(remaining) then
                list[#list + 1] = { name = name, remaining = remaining }
            end
        end
    end
    return list
end

local function NewTradeSkillList()
    local list = {}
    for _, recipeID in ipairs(T.GetAllRecipeIDs() or {}) do
        local info = T.GetRecipeInfo(recipeID)
        if info and info.name and info.learned ~= false then
            local remaining = 0
            if T.GetRecipeCooldown then
                remaining = (T.GetRecipeCooldown(recipeID)) or 0
            end
            if not api.IsSecret(remaining) then
                list[#list + 1] = { name = info.name, remaining = remaining, spellID = recipeID }
            end
        end
    end
    return list
end

function api.TradeSkillRecipes()
    -- Prefer the old API if it reports anything (Classic clients may have a
    -- partial C_TradeSkillUI that doesn't cover the classic window).
    if GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillCooldown and (GetNumTradeSkills() or 0) > 0 then
        return OldTradeSkillList(), "classic"
    end
    if T and T.GetAllRecipeIDs and T.GetRecipeInfo then
        return NewTradeSkillList(), "C_TradeSkillUI"
    end
    if GetNumTradeSkills then return {}, "classic" end
    return nil, "none"
end

-- The open profession's clickable recipe-list link (the "[Enchanting]"
-- link others click to browse your recipes), or nil if this client can't
-- make one. Most clients only answer while the window is open.
function api.CanLinkTradeSkill()
    return ((T and T.GetTradeSkillListLink) or GetTradeSkillListLink) and true or false
end

function api.TradeSkillListLink()
    local fns = {}
    if T and T.GetTradeSkillListLink then fns[#fns + 1] = T.GetTradeSkillListLink end
    if GetTradeSkillListLink then fns[#fns + 1] = GetTradeSkillListLink end
    for _, fn in ipairs(fns) do
        local ok, link = pcall(fn)
        if ok and type(link) == "string" and not api.IsSecret(link) and link:find("|H", 1, true) then
            return link
        end
    end
end

-- Craft window (classic Enchanting, and hunters' Beast Training).
-- Returns a list of recipe names, or nil if this client has no Craft API.
-- Recipes inside collapsed headers aren't visible, so the list may be partial.
function api.CraftRecipes()
    if not (GetNumCrafts and GetCraftInfo) then return nil end
    local list = {}
    for i = 1, GetNumCrafts() or 0 do
        local name, _, craftType = GetCraftInfo(i)
        if craftType ~= "header" and type(name) == "string" and not api.IsSecret(name) then
            list[#list + 1] = name
        end
    end
    return list
end

-- A profession's current skill (e.g. 225), by its localized name
-- ("Enchanting"), or nil when the game doesn't tell. The open profession
-- window is asked first (most reliable), then the character's skill list,
-- which skips lines under a collapsed header. Every call existence-checked.
function api.ProfessionRank(name)
    if type(name) ~= "string" or name == "" then return nil end
    local function Pick(ok, n, rank)
        if ok and n == name and type(rank) == "number" and not api.IsSecret(rank) and rank > 0 then return rank end
    end
    for _, fn in ipairs({ GetCraftDisplaySkillLine or false, GetTradeSkillLine or false,
        (T and T.GetTradeSkillLine) or false }) do
        if fn then
            local r = Pick(pcall(fn))
            if r then return r end
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        local okN, n = pcall(GetNumSkillLines)
        for i = 1, (okN and type(n) == "number") and n or 0 do
            local ok, lineName, isHeader, _, rank = pcall(GetSkillLineInfo, i)
            if ok and not isHeader then
                local r = Pick(true, lineName, rank)
                if r then return r end
            end
        end
    end
    return nil
end

-- True while your own Enchanting window is open and showing its recipes (not
-- another profession, someone's linked one, or the overview page).
local ENCHANTING_LINE, ENCHANTING_SPELL = 333, 7411
function api.EnchantingOpen()
    local shown
    for _, name in ipairs({ "ProfessionsFrame", "TradeSkillFrame", "CraftFrame" }) do
        local fr = _G[name]
        if type(fr) == "table" and fr.IsVisible and fr:IsVisible() then
            local book = fr.BookPage   -- this client's overview of all professions
            if not (type(book) == "table" and book.IsVisible and book:IsVisible()) then shown = fr end
        end
    end
    if not shown then return false end
    local function Yes(fn)
        if not fn then return false end
        local ok, v = pcall(fn)
        return ok and not api.IsSecret(v) and v and true or false
    end
    if Yes((T and T.IsTradeSkillLinked) or IsTradeSkillLinked) or Yes(T and T.IsTradeSkillGuild)
        or Yes(T and T.IsNPCCrafting) then return false end
    if T and T.GetBaseProfessionInfo then
        local ok, info = pcall(T.GetBaseProfessionInfo)
        local id = ok and type(info) == "table" and info.professionID
        if not api.IsSecret(id) and type(id) == "number" and id ~= 0 then return id == ENCHANTING_LINE, shown end
    end
    local want = api.SpellName(ENCHANTING_SPELL)
    for _, fn in ipairs({ GetCraftDisplaySkillLine or false, GetTradeSkillLine or false }) do
        if fn and want then
            local ok, name = pcall(fn)
            if ok and not api.IsSecret(name) and name == want then return true, shown end
        end
    end
    return false
end

-- Opens your Enchanting window. Call ONLY from a click, out of combat.
-- Returns false when the game has no way to, or said no.
function api.OpenEnchanting()
    if api.InCombat() or not (T and T.OpenTradeSkill) then return false end
    local ok, opened = pcall(T.OpenTradeSkill, ENCHANTING_LINE)
    if not ok then return false end
    return api.IsSecret(opened) or opened ~= false
end

-- Item id from an item link, or nil.
local function LinkID(link)
    if type(link) ~= "string" or api.IsSecret(link) then return nil end
    return tonumber(link:match("item:(%d+)"))
end
api.LinkID = LinkID

-- One recipe's reagents as { {id, name, count}, ... }, or nil when the game
-- hasn't loaded them all yet (never a partial list).
local function Reagents(numFn, infoFn, linkFn, i)
    local n = numFn(i)
    if api.IsSecret(n) or type(n) ~= "number" or n < 1 then return nil end
    local list = {}
    for r = 1, n do
        local name, _, count = infoFn(i, r)
        if api.IsSecret(name) or api.IsSecret(count) then return nil end
        if type(name) ~= "string" or name == "" or type(count) ~= "number" then return nil end
        list[r] = { id = linkFn and LinkID(linkFn(i, r)) or nil, name = name, count = count }
    end
    return list
end

-- Reagents of every recipe visible in the open Craft window (classic
-- Enchanting) or TradeSkill window: { [recipe name] = reagents }, or nil if
-- this client has no such API. Recipes in collapsed headers are missing.
function api.CraftReagents()
    if not (GetNumCrafts and GetCraftInfo and GetCraftNumReagents and GetCraftReagentInfo) then return nil end
    local out = {}
    for i = 1, GetNumCrafts() or 0 do
        local name, _, craftType = GetCraftInfo(i)
        if craftType ~= "header" and type(name) == "string" and not api.IsSecret(name) then
            local ok, list = pcall(Reagents, GetCraftNumReagents, GetCraftReagentInfo, GetCraftReagentItemLink, i)
            if ok and list then out[name] = list end
        end
    end
    return out
end

-- Newer clients keep the profession window in C_TradeSkillUI only (the old
-- GetNumTradeSkills reports 0), so reagents are read by recipe id there:
-- the per-reagent calls where they exist, else the recipe "schematic".
-- Like Reagents(), nil unless every reagent's name has loaded.
local function ItemName(id)
    local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)
    if not name and GetItemInfo then name = GetItemInfo(id) end
    if type(name) ~= "string" or api.IsSecret(name) or name == "" then
        -- Ask the game to load it, so the next scan (window reopened) has it.
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        return nil
    end
    return name
end

local function RecipeReagents(recipeID)
    if T.GetRecipeNumReagents and T.GetRecipeReagentInfo then
        return Reagents(T.GetRecipeNumReagents, T.GetRecipeReagentInfo,
            T.GetRecipeReagentItemLink, recipeID)
    end
    if not T.GetRecipeSchematic then return nil end
    local schematic = T.GetRecipeSchematic(recipeID, false)
    local slots = type(schematic) == "table" and schematic.reagentSlotSchematics
    if type(slots) ~= "table" or #slots == 0 then return nil end
    local list = {}
    for _, slot in ipairs(slots) do
        local reagent = type(slot) == "table" and type(slot.reagents) == "table" and slot.reagents[1]
        local id = type(reagent) == "table" and tonumber(reagent.itemID)
        local count = tonumber(slot.quantityRequired)
        -- Optional/finishing slots (newer clients) need no reagent.
        if id and count and count > 0 and slot.required ~= false then
            local name = ItemName(id)
            if not name then return nil end
            list[#list + 1] = { id = id, name = name, count = count }
        end
    end
    return #list > 0 and list or nil
end

-- One recipe's mats by its id, { {id, name, count}, ... }, also while the
-- profession window is closed. nil when the game hasn't loaded them (asking
-- loads them for next time).
function api.RecipeMats(recipeID)
    if not T then return nil end
    local ok, list = pcall(RecipeReagents, recipeID)
    return ok and list or nil
end

-- Opens the profession on this recipe and makes one of it. Call ONLY from a
-- click: this client refuses crafting from a timer. With the window closed
-- the same click still makes one (never more, so only ever ask for one).
-- False when this client can't; true only means the game was asked.
function api.CraftOne(recipeID)
    if api.InCombat() or not (T and T.CraftRecipe) then return false end
    if T.OpenRecipe then pcall(T.OpenRecipe, recipeID) end
    return (pcall(T.CraftRecipe, recipeID, 1))
end

local function NewTradeSkillReagents()
    local out = {}
    for _, recipeID in ipairs(T.GetAllRecipeIDs() or {}) do
        local okInfo, info = pcall(T.GetRecipeInfo, recipeID)
        if okInfo and type(info) == "table" and type(info.name) == "string" and not api.IsSecret(info.name)
            and info.learned ~= false then
            local ok, list = pcall(RecipeReagents, recipeID)
            if ok and list then out[info.name] = list end
        end
    end
    return out
end

function api.TradeSkillReagents()
    if GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillNumReagents
        and GetTradeSkillReagentInfo and (GetNumTradeSkills() or 0) > 0 then
        local out = {}
        for i = 1, GetNumTradeSkills() or 0 do
            local name, skillType = GetTradeSkillInfo(i)
            if skillType ~= "header" and skillType ~= "subheader" and type(name) == "string"
                and not api.IsSecret(name) then
                local ok, list = pcall(Reagents, GetTradeSkillNumReagents, GetTradeSkillReagentInfo,
                    GetTradeSkillReagentItemLink, i)
                if ok and list then out[name] = list end
            end
        end
        return out
    end
    if T and T.GetAllRecipeIDs and T.GetRecipeInfo then return NewTradeSkillReagents() end
    if GetNumTradeSkills then return {} end
    return nil
end

-- Clickable links of the "Enchant ..." recipes in the open profession
-- window: { [recipe name] = link } (clicking one shows the recipe and its
-- mats). Tries the Craft window (classic Enchanting), then the TradeSkill
-- window, then C_TradeSkillUI by recipe id. Every call is existence-checked
-- and pcall'd; a link that is secret or not a real "|H" link is skipped.
-- Empty table when nothing could be read; never errors.
local function GoodRecipeLink(link)
    return type(link) == "string" and not api.IsSecret(link) and link:find("|H", 1, true) ~= nil
end

local function FirstLink(fns, arg)
    for _, fn in ipairs(fns) do
        local ok, link = pcall(fn, arg)
        if ok and GoodRecipeLink(link) then return link end
    end
end

function api.EnchantRecipeLinks()
    local out = {}
    local function Want(name)
        return type(name) == "string" and not api.IsSecret(name) and name:find("^Enchant ") ~= nil
    end
    -- Classic Craft window.
    if GetNumCrafts and GetCraftInfo then
        local fns = {}
        if GetCraftRecipeLink then fns[#fns + 1] = GetCraftRecipeLink end
        if GetCraftItemLink then fns[#fns + 1] = GetCraftItemLink end
        local okN, n = pcall(GetNumCrafts)
        if #fns > 0 and okN and not api.IsSecret(n) then
            for i = 1, tonumber(n) or 0 do
                local okI, name, _, craftType = pcall(GetCraftInfo, i)
                if okI and craftType ~= "header" and Want(name) then
                    out[name] = out[name] or FirstLink(fns, i)
                end
            end
        end
    end
    -- Old TradeSkill window.
    if GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillRecipeLink then
        local okN, n = pcall(GetNumTradeSkills)
        if okN and not api.IsSecret(n) then
            for i = 1, tonumber(n) or 0 do
                local okI, name, skillType = pcall(GetTradeSkillInfo, i)
                if okI and skillType ~= "header" and skillType ~= "subheader" and Want(name) then
                    out[name] = out[name] or FirstLink({ GetTradeSkillRecipeLink }, i)
                end
            end
        end
    end
    -- Newer clients: by recipe id (the recipe id is the enchant's spell id).
    if T and T.GetAllRecipeIDs and T.GetRecipeInfo then
        local fns = {}
        if T.GetRecipeLink then fns[#fns + 1] = T.GetRecipeLink end
        if C_Spell and C_Spell.GetSpellLink then fns[#fns + 1] = C_Spell.GetSpellLink end
        if GetSpellLink then fns[#fns + 1] = GetSpellLink end
        local okIDs, ids = pcall(T.GetAllRecipeIDs)
        if #fns > 0 and okIDs and type(ids) == "table" then
            for _, recipeID in ipairs(ids) do
                local okI, info = pcall(T.GetRecipeInfo, recipeID)
                if okI and type(info) == "table" and Want(info.name) and info.learned ~= false then
                    out[info.name] = out[info.name] or FirstLink(fns, recipeID)
                end
            end
        end
    end
    return out
end

-- Effect text of the "Enchant ..." recipes in the open profession window
-- ("Permanently enchant bracers to increase Strength by 9."), for the
-- recipe search (numbers like "+9"): { [recipe name] = text }. Same window
-- order as api.EnchantRecipeLinks; every call existence-checked and
-- pcall'd. Text that's secret, empty or not loaded yet is skipped. Empty
-- table when nothing could be read; never errors.
function api.EnchantRecipeEffects()
    local out = {}
    local function Good(name, text)
        return type(name) == "string" and not api.IsSecret(name) and name:find("^Enchant ") ~= nil
            and type(text) == "string" and not api.IsSecret(text) and text ~= ""
    end
    if GetNumCrafts and GetCraftInfo and GetCraftDescription then
        local okN, n = pcall(GetNumCrafts)
        if okN and not api.IsSecret(n) then
            for i = 1, tonumber(n) or 0 do
                local okI, name, _, craftType = pcall(GetCraftInfo, i)
                if okI and craftType ~= "header" then
                    local okD, text = pcall(GetCraftDescription, i)
                    if okD and Good(name, text) then out[name] = out[name] or text end
                end
            end
        end
    end
    if GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillDescription then
        local okN, n = pcall(GetNumTradeSkills)
        if okN and not api.IsSecret(n) then
            for i = 1, tonumber(n) or 0 do
                local okI, name, skillType = pcall(GetTradeSkillInfo, i)
                if okI and skillType ~= "header" and skillType ~= "subheader" then
                    local okD, text = pcall(GetTradeSkillDescription, i)
                    if okD and Good(name, text) then out[name] = out[name] or text end
                end
            end
        end
    end
    if T and T.GetAllRecipeIDs and T.GetRecipeInfo and T.GetRecipeDescription then
        local okIDs, ids = pcall(T.GetAllRecipeIDs)
        for _, recipeID in ipairs(okIDs and type(ids) == "table" and ids or {}) do
            local okI, info = pcall(T.GetRecipeInfo, recipeID)
            if okI and type(info) == "table" and info.learned ~= false then
                local okD, text = pcall(T.GetRecipeDescription, recipeID)
                if okD and Good(info.name, text) then out[info.name] = out[info.name] or text end
            end
        end
    end
    return out
end


-- The effect line of a recipe/spell link's tooltip ("Permanently enchant
-- bracers to increase Strength by 9."), for clients whose profession
-- window gives no description. Reads C_TooltipInfo where it exists, else a
-- hidden tooltip of our own. The longest line that isn't the reagents or
-- a requirement. nil when nothing could be read; never errors.
local scanTip
local function TipLines(link)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetHyperlink then
        local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
        if ok and type(data) == "table" and type(data.lines) == "table" then
            for _, l in ipairs(data.lines) do
                local t = type(l) == "table" and l.leftText
                if type(t) == "string" and not api.IsSecret(t) then lines[#lines + 1] = t end
            end
        end
        if #lines > 0 then return lines end
    end
    if not scanTip then
        local ok, tip = pcall(CreateFrame, "GameTooltip", "PoogeyToolsScanTip", UIParent, "GameTooltipTemplate")
        if not ok or not tip then return lines end
        scanTip = tip
    end
    scanTip:SetOwner(UIParent, "ANCHOR_NONE")
    scanTip:ClearLines()
    if not pcall(scanTip.SetHyperlink, scanTip, link) then return lines end
    -- Line by line, in order (the template's own named lines).
    for i = 1, scanTip:NumLines() or 0 do
        local fs = _G["PoogeyToolsScanTipTextLeft" .. i]
        local t = fs and fs.GetText and fs:GetText()
        if type(t) == "string" and not api.IsSecret(t) and t ~= "" then lines[#lines + 1] = t end
    end
    scanTip:Hide()
    return lines
end

function api.LinkEffectText(link)
    if type(link) ~= "string" or api.IsSecret(link) or not link:find("|H", 1, true) then return nil end
    -- Enchant and spell links carry the spell id: its description, where
    -- the client can give it.
    local id = tonumber(link:match("|Henchant:(%d+)") or link:match("|Hspell:(%d+)"))
    if id and C_Spell and C_Spell.GetSpellDescription then
        local okD, text = pcall(C_Spell.GetSpellDescription, id)
        if okD and type(text) == "string" and not api.IsSecret(text) and text ~= "" and not text:find("$", 1, true) then
            return text
        end
    end
    local ok, lines = pcall(TipLines, link)
    if not ok or type(lines) ~= "table" then return nil end
    local best
    for i, t in ipairs(lines) do
        local low = t:lower()
        if (i > 1 or #lines == 1) and not low:find("^reagents") and not low:find("^requires") and not low:find("^tools")
            and not low:find("^%[") and (not best or #t > #best) then
            best = t
        end
    end
    return best
end

-- Which recipe-link calls this client has (for /poogey debug).
function api.RecipeLinkCalls()
    local function Has(v) return v and "yes" or "no" end
    return "GetCraftRecipeLink=" .. Has(GetCraftRecipeLink) .. " GetCraftItemLink=" .. Has(GetCraftItemLink)
        .. " GetTradeSkillRecipeLink=" .. Has(GetTradeSkillRecipeLink)
        .. " C_TradeSkillUI.GetRecipeLink=" .. Has(T and T.GetRecipeLink)
end

-- Starts casting an enchant recipe by name through the open profession
-- window (/cast can't reach profession recipes on this client). Call ONLY
-- from a click. Returns true when the cast was started; false when no open
-- window has that recipe (Enchanting isn't open).
function api.CastEnchant(name)
    if type(name) ~= "string" then return false end
    -- Newer clients: by recipe id.
    if T and T.CraftRecipe and T.GetAllRecipeIDs and T.GetRecipeInfo then
        local okIDs, ids = pcall(T.GetAllRecipeIDs)
        for _, recipeID in ipairs(okIDs and type(ids) == "table" and ids or {}) do
            local okI, info = pcall(T.GetRecipeInfo, recipeID)
            if okI and type(info) == "table" and info.name == name and info.learned ~= false then
                return (pcall(T.CraftRecipe, recipeID, 1))
            end
        end
    end
    -- Classic Craft window (Enchanting), then the TradeSkill window: by index.
    local function ByIndex(numFn, infoFn, doFn)
        if not (numFn and infoFn and doFn) then return nil end
        local okN, n = pcall(numFn)
        if not okN or api.IsSecret(n) then return nil end
        for i = 1, tonumber(n) or 0 do
            local okI, recipe = pcall(infoFn, i)
            if okI and recipe == name then return (pcall(doFn, i, 1)) end
        end
        return nil
    end
    local done = ByIndex(GetNumCrafts, GetCraftInfo, DoCraft)
    if done == nil then done = ByIndex(GetNumTradeSkills, GetTradeSkillInfo, DoTradeSkill) end
    return done == true
end

-- True while a spell waits for a target (the glowing hand is on the
-- cursor); false otherwise or when the client can't say.
function api.SpellTargeting()
    if not SpellIsTargeting then return false end
    local ok, targeting = pcall(SpellIsTargeting)
    return ok and not api.IsSecret(targeting) and targeting and true or false
end

-- While a cast waits for a target (the glowing hand), aims it at the
-- other player's item in a trade slot. Call ONLY from a click.
-- force: click it even when SpellIsTargeting says no hand is waiting (it
-- may not report it on every client; with no hand the click does nothing).
function api.TargetTradeItem(slot, force)
    if not ClickTargetTradeButton then return false end
    if SpellIsTargeting and not force then
        local okT, targeting = pcall(SpellIsTargeting)
        if okT and not api.IsSecret(targeting) and not targeting then return false end
    end
    local ok, err = pcall(ClickTargetTradeButton, slot)
    return ok, err
end

-- What the other player has put in a trade slot: id (may be nil), name,
-- quantity; or nil for an empty slot; "loading" while the item isn't known.
function api.TradeTargetItem(slot)
    if not GetTradeTargetItemInfo then return nil end
    local ok, name, _, qty = pcall(GetTradeTargetItemInfo, slot)
    if not ok or api.IsSecret(name) or api.IsSecret(qty) then return nil end
    local link = GetTradeTargetItemLink and select(2, pcall(GetTradeTargetItemLink, slot))
    if type(link) ~= "string" or api.IsSecret(link) or not link:find("|H") then link = nil end
    local id = LinkID(link)
    if type(name) ~= "string" or name == "" then
        return id and "loading" or nil, nil, nil, link   -- the link still works while the name loads
    end
    return id, name, tonumber(qty) or 1, link
end

-- What you've put in a trade slot: id (may be nil), name; nil when empty.
function api.TradePlayerItem(slot)
    if not GetTradePlayerItemInfo then return nil end
    local ok, name = pcall(GetTradePlayerItemInfo, slot)
    if not ok or api.IsSecret(name) then return nil end
    local link = GetTradePlayerItemLink and select(2, pcall(GetTradePlayerItemLink, slot))
    if type(link) ~= "string" or api.IsSecret(link) or not link:find("|H") then link = nil end
    if type(name) ~= "string" or name == "" then name = nil end
    local id = LinkID(link)
    if not id and not name then return nil end
    return id, name
end

-- The enchant waiting to go on the other player's item in a trade slot
-- (6th value of GetTradeTargetItemInfo, what the trade window shows under
-- "Will not be traded"), or nil when there's none or it can't be read.
function api.TradeTargetEnchant(slot)
    if not GetTradeTargetItemInfo then return nil end
    local ok, _, _, _, _, _, enchant = pcall(GetTradeTargetItemInfo, slot)
    if not ok or type(enchant) ~= "string" or api.IsSecret(enchant) or enchant == "" then return nil end
    return enchant
end

-- True while the game asks whether to replace the enchant already on the
-- item (its own Yes/No popup); the second value is that popup's name.
-- Newer engines ask through REPLACE_TRADESKILL_ENCHANT when the enchant is
-- cast from the profession window (C_TradeSkillUI.CraftRecipe), which is
-- how the enchant popup casts here.
local REPLACE_POPUPS = { "REPLACE_TRADESKILL_ENCHANT", "TRADE_REPLACE_ENCHANT", "REPLACE_ENCHANT" }
api.REPLACE_POPUPS = REPLACE_POPUPS
function api.ReplaceEnchantAsked()
    for _, which in ipairs(REPLACE_POPUPS) do
        local shown
        if StaticPopup_Visible then
            local ok, v = pcall(StaticPopup_Visible, which)
            shown = ok and v
        end
        if not shown and StaticPopup_FindVisible then
            local ok, v = pcall(StaticPopup_FindVisible, which)
            shown = ok and v
        end
        if shown then return true, which end
    end
    return false
end

-- Answers Yes to that question, as its Yes button does. Call ONLY from a
-- click of yours (the popup's second click), never from an event or timer.
-- which: the popup's name, or nil when only its event was seen (then the
-- answer matching how the popup casts is tried first).
-- This client (forever 1.60) has only the C_Item versions; the plain
-- globals are the older names, tried when C_Item lacks them.
local function ItemFn(name)
    local fn = C_Item and C_Item[name]
    if type(fn) == "function" then return fn end
    fn = _G[name]
    if type(fn) == "function" then return fn end
    return nil
end
local REPLACE_ANSWER = {
    REPLACE_TRADESKILL_ENCHANT = "ReplaceTradeskillEnchant",
    TRADE_REPLACE_ENCHANT = "ReplaceTradeEnchant",
    REPLACE_ENCHANT = "ReplaceEnchant",
}
-- The game's own Yes button on that popup, when it can be found.
local function ClickPopupYes(which)
    if not StaticPopup_FindVisible then return false end
    local ok, dialog = pcall(StaticPopup_FindVisible, which)
    local yes = ok and type(dialog) == "table" and (dialog.button1
        or (dialog.GetName and dialog:GetName() and _G[dialog:GetName() .. "Button1"]))
    if not (yes and yes.Click and yes.IsShown and yes:IsShown()) then return false end
    return (pcall(yes.Click, yes))
end
function api.ConfirmReplaceEnchant(which)
    local order = which and { which } or REPLACE_POPUPS
    -- The popup is up: press its own Yes, which runs the game's own answer
    -- and closes it. If that's blocked, the popup stays for a manual Yes.
    for _, name in ipairs(order) do
        if ClickPopupYes(name) then return true end
    end
    -- Only the question's event was seen (no popup found by name): answer
    -- it directly.
    for _, name in ipairs(order) do
        local fn = REPLACE_ANSWER[name] and ItemFn(REPLACE_ANSWER[name])
        if fn and pcall(fn) then
            if StaticPopup_Hide then pcall(StaticPopup_Hide, name) end
            return true
        end
    end
    return false
end

-- Accepts the trade on your side, like the Trade button. Call ONLY from a
-- click. Returns true if the call went through.
function api.AcceptTrade()
    if not AcceptTrade then return false end
    return (pcall(AcceptTrade))
end

-- Opens a trade with a unit ("target", "party2", "raid7"...), like the
-- Trade option on a player's menu. Call ONLY from a click. Returns true if
-- the call went through (the game still says if they're busy or too far).
function api.InitiateTrade(unit)
    if not InitiateTrade or type(unit) ~= "string" then return false end
    return (pcall(InitiateTrade, unit))
end

-- True if the unit is close enough to trade, false if not, nil if this
-- client can't say. (CheckInteractDistance's distance 2 is trade range.)
function api.InTradeRange(unit)
    -- Some engines block it in combat (and you can't trade in combat anyway).
    if not CheckInteractDistance or api.InCombat() then return nil end
    local ok, v = pcall(CheckInteractDistance, unit, 2)
    if not ok or api.IsSecret(v) then return nil end
    return v and true or false
end

-- A unit token for a player you can trade by name ("Name", or "Name-Realm"
-- for other realms, as the trade lists store them): your target, or
-- someone in your party or raid. Nil if they're neither. An exact match
-- wins; a match without the realm counts only if it's the only one.
function api.UnitForName(name)
    if type(name) ~= "string" or name == "" or not UnitName then return nil end
    -- "Name", "Name-Realm" or, on some servers, "Name Realm": all the same player.
    local function Norm(s) return (s:lower():gsub("[%s%-]", "")) end
    local want, whole = (name:match("^[^%-%s]+") or name):lower(), Norm(name)
    local units = { "target" }
    for i = 1, 40 do units[#units + 1] = "raid" .. i end
    for i = 1, 4 do units[#units + 1] = "party" .. i end
    local loose, looseCount = nil, 0
    for _, unit in ipairs(units) do
        local ok, n, realm = pcall(UnitName, unit)
        if ok and not api.IsSecret(n) and not api.IsSecret(realm) and type(n) == "string" and n ~= "" then
            local full = n
            if type(realm) == "string" and realm ~= "" and not n:find("-", 1, true) then
                full = n .. "-" .. realm:gsub("[%s%-]", "")   -- chat drops spaces from realm names
            end
            local player = true
            if unit == "target" and UnitIsPlayer then
                local okP, isP = pcall(UnitIsPlayer, "target")
                player = okP and not api.IsSecret(isP) and isP and true or false
            end
            if player and (full == name or Norm(full) == whole) then return unit end
            -- Without the realm only when one side has none (two realms, same name: not a match).
            if player and (want == whole or full == n) and (n:match("^[^%-%s]+") or n):lower() == want and loose ~= unit then
                -- The same player can show as both target and a raid unit.
                local same = false
                if loose and UnitGUID then
                    local okSame, v = pcall(function()
                        local g1, g2 = UnitGUID(unit), UnitGUID(loose)
                        return g1 ~= nil and g1 == g2
                    end)
                    same = okSame and v == true
                end
                if not same then
                    loose, looseCount = loose or unit, looseCount + 1
                end
            end
        end
    end
    if looseCount == 1 then return loose end
    return nil
end

-- Gold on the trade window, in copper: what they put in, what you put in.
-- Each is nil when it can't be read. Reads 0 once the window has closed.
-- (There's no C_ namespace version of these; looked up by name so a client
-- without them just returns nil.)
local function TradeMoneyOf(fnName)
    local fn = _G[fnName]
    if type(fn) ~= "function" then return nil end
    local ok, v = pcall(fn)
    if not ok or api.IsSecret(v) then return nil end
    return tonumber(v)
end
function api.TradeMoney()
    return TradeMoneyOf("GetTargetTradeMoney"), TradeMoneyOf("GetPlayerTradeMoney")
end

---------------------------------------------------------------------------
-- Chat
---------------------------------------------------------------------------
-- Newer engines move SendChatMessage into C_ChatInfo. Public channels only
-- accept it during a click or key press, so call this straight from one.
-- WoW Forever characters have a first and a last name, and the server only
-- finds a player by both: a whisper or invite to "Zimm" alone answers "No
-- player named 'Zimm'", and a space cuts the name short the same way. The
-- form that works is the one chat hands out, "First-Last". The addon keys
-- players by first name, so every full name it sees is remembered here
-- (this session) and put back when it whispers or invites.
local fullNames = {}
local function DashName(name)
    return (strtrim(name):gsub("%s+", "-", 1))
end
function api.NoteName(name)
    if type(name) ~= "string" or api.IsSecret(name) or #name > 60 then return end
    local full = DashName(name)
    local first = full:match("^([^%-]+)%-.")
    if first then fullNames[first:lower()] = full end
end
-- The name to whisper or invite: "First-Last" when the last name is known.
function api.WhisperName(name)
    if type(name) ~= "string" or api.IsSecret(name) then return name end
    local full = DashName(name)
    if full:find("-", 1, true) then return full end
    local known = fullNames[full:lower()]
    if not known and ns.RaidInboxFull then
        local ok, f = pcall(ns.RaidInboxFull, full)
        if ok and type(f) == "string" and f:find("[%-%s]") then known = DashName(f) end
    end
    return known or full
end

function api.SendChat(msg, chatType, language, target)
    if chatType == "WHISPER" then target = api.WhisperName(target) end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    return send(msg, chatType, language, target)
end

---------------------------------------------------------------------------
-- Where this character plays, for links to websites. WoW Forever has no
-- realms, only a region and a ruleset.
-- "us", "eu", "kr" or "tw"; nil when the client doesn't say.
function api.Region()
    local ok, id = pcall(function() return GetCurrentRegion and GetCurrentRegion() end)
    local region = ok and not api.IsSecret(id) and ({ "us", "kr", "eu", "tw" })[id or 0] or nil
    if region then return region end
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    local okP, portal = pcall(function() return get and get("portal") end)
    portal = okP and type(portal) == "string" and portal:lower() or ""
    return ({ us = "us", eu = "eu", kr = "kr", tw = "tw" })[portal]
end

-- A game setting (console variable) as text; nil when it can't be read.
function api.GetCVar(name)
    local get = (C_CVar and C_CVar.GetCVar) or GetCVar
    if not get then return nil end
    local ok, v = pcall(get, name)
    if not ok or api.IsSecret(v) or type(v) ~= "string" then return nil end
    return v
end

-- Sets one. True if the call went through.
function api.SetCVar(name, value)
    local set = (C_CVar and C_CVar.SetCVar) or SetCVar
    if not set then return false end
    return (pcall(set, name, value))
end

-- "normal", "pvp", "roleplay" or "roleplay-pvp" (Warcraft Logs' names for
-- them); nil when the game rules can't be read, or on any other ruleset.
function api.Ruleset()
    local rules = Enum and Enum.GameRule
    local active = C_GameRules and C_GameRules.IsGameRuleActive
    if type(rules) ~= "table" or type(active) ~= "function" then return nil end
    local function On(name)
        if rules[name] == nil then return nil end
        local ok, on = pcall(active, rules[name])
        if not ok or type(on) ~= "boolean" or api.IsSecret(on) then return nil end
        return on
    end
    local pvp, rp = On("PvPRuleset"), On("RPRuleset")
    if pvp == nil or rp == nil or On("HardcoreRuleset") then return nil end
    if rp then return pvp and "roleplay-pvp" or "roleplay" end
    return pvp and "pvp" or "normal"
end

---------------------------------------------------------------------------
-- Groups. IsInGroup is the modern call; older clients only count members.
-- (Raid markers: addon code can't set them here; see the star button in Trade.lua.)
function api.InGroup()
    if IsInGroup then
        local ok, v = pcall(IsInGroup)
        if ok and not api.IsSecret(v) then return v and true or false end
    end
    local function Count(fn)
        if not fn then return 0 end
        local ok, n = pcall(fn)
        if not ok or api.IsSecret(n) then return 0 end
        return tonumber(n) or 0
    end
    return Count(GetNumGroupMembers) > 0 or Count(GetNumPartyMembers) > 0
        or Count(GetNumRaidMembers) > 0
end

-- True if an invite from you can work now: solo, or the leader (or a raid
-- assistant) of a group with a free spot. Unknown (no API) counts as allowed.
function api.CanInvite()
    local function Call(fn, ...)
        if not fn then return nil end
        local ok, v = pcall(fn, ...)
        if not ok or api.IsSecret(v) then return nil end
        return v
    end
    if not api.InGroup() then return true end
    local inRaid = Call(IsInRaid)
    if inRaid == nil then inRaid = (tonumber(Call(GetNumRaidMembers)) or 0) > 0 end
    local members = tonumber(Call(GetNumGroupMembers))
    if inRaid then
        members = members or tonumber(Call(GetNumRaidMembers)) or 0
        if members >= 40 then return false end
    else
        -- GetNumPartyMembers doesn't count you; GetNumGroupMembers does.
        members = members or ((tonumber(Call(GetNumPartyMembers)) or 0) + 1)
        if members >= 5 then return false end
    end
    if Call(UnitIsGroupLeader, "player") or Call(IsPartyLeader) or Call(IsRaidLeader) then
        return true
    end
    if inRaid and (Call(UnitIsGroupAssistant, "player") or Call(IsRaidOfficer)) then
        return true
    end
    -- No way to ask this client: try anyway.
    return not (UnitIsGroupLeader or IsPartyLeader or IsRaidLeader)
end

-- True inside a dungeon, raid or battleground.
function api.InInstance()
    if not IsInInstance then return false end
    local ok, v = pcall(IsInInstance)
    return ok and not api.IsSecret(v) and v and true or false
end

-- True if this player is in your party or raid. On WoW Forever a full name
-- comes as "First-Last" (trades) or "First Last" (chat), and UnitInParty
-- takes the part after "-" for a realm, so it can say no to someone standing
-- in your party. A full name it doesn't know is looked up among the group's
-- own members, listed at most once per frame.
local groupNames, groupNamesAt = {}, nil
local function InRoster(name)
    if type(name) ~= "string" or api.IsSecret(name) or not UnitName then return false end
    name = strtrim(name)
    if not name:find("[%s%-]") or not api.InGroup() then return false end
    local function Norm(s) return (s:lower():gsub("[%s%-]", "")) end
    local now = GetTime()
    if groupNamesAt ~= now then
        groupNames, groupNamesAt = {}, now
        local kind = api.InRaid() and "raid" or "party"
        for i = 1, kind == "raid" and 40 or 4 do
            local ok, first, last = pcall(UnitName, kind .. i)
            if ok and not api.IsSecret(first) and not api.IsSecret(last) and type(first) == "string" then
                if type(last) == "string" and last ~= "" then first = first .. " " .. last end
                groupNames[Norm(first)] = true
                if not first:find("[%s%-]") then   -- shown without a last name
                    local k = "first:" .. first:lower()
                    groupNames[k] = (groupNames[k] or 0) + 1
                end
            end
        end
    end
    if groupNames[Norm(name)] then return true end
    -- A member the game shows by first name only: a match when it's the only one.
    return groupNames["first:" .. (name:lower():match("^[^%s%-]+") or "")] == 1
end
function api.InGroupWith(name)
    for _, fn in ipairs({ UnitInParty or false, UnitInRaid or false }) do
        if fn then
            local ok, v = pcall(fn, name)
            if ok and v and not api.IsSecret(v) then return true end
        end
    end
    return InRoster(name)
end

-- Safe single-value call: nil if the function is missing, errors, or
-- returns a secret value.
local function GroupCall(fn, ...)
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or api.IsSecret(v) then return nil end
    return v
end

-- True if you're in a guild (unknown counts as no).
function api.InGuild()
    return GroupCall(IsInGuild) and true or false
end

-- Guild members online now: { [lowercased first name] = name to whisper },
-- or nil when this client can't tell (no guild, or no roster API). Asks
-- the server for a fresh roster at most once a minute; the answer shows up
-- on a later call. (Copied word for word in PoogeyRaid/RaidCore.lua: keep
-- the two the same.)
local guildAsked, guildCache, guildCacheAt = 0, nil, 0
function api.GuildOnlineNames()
    if not api.InGuild() then return nil end
    local now = time()
    if now - guildAsked >= 60 then
        guildAsked = now
        local ask = (C_GuildInfo and C_GuildInfo.GuildRoster) or _G.GuildRoster
        if ask then pcall(ask) end
    end
    if guildCache and now - guildCacheAt < 5 then return guildCache end
    if not GetNumGuildMembers or not GetGuildRosterInfo then return nil end
    local ok, n = pcall(GetNumGuildMembers)
    if not ok or api.IsSecret(n) or type(n) ~= "number" or n < 1 then return nil end
    local out = {}
    for i = 1, math.min(n, 1000) do
        local ok2, name, _, _, _, _, _, _, _, online = pcall(GetGuildRosterInfo, i)
        if ok2 and type(name) == "string" and not api.IsSecret(name) and not api.IsSecret(online) and online then
            local short = name:match("^[^%-]+") or name
            out[short:lower()] = short
            api.NoteName(name)   -- "First-Last": whispers need it
        end
    end
    guildCache, guildCacheAt = out, now
    return out
end

-- /who for one player by name (RaidInbox.lua's class lookup). The game
-- only takes a who search from a click or a typed command, and at most
-- one every few seconds. The results go to WHO_LIST_UPDATE; the game's own
-- Who window is kept from opening for this one search. Returns true when
-- the search went out, or false and why.
local whoAt, whoMuted, whoUi = 0, nil, false
function api.WhoAsk(name)
    local f = C_FriendList
    local send = (type(f) == "table" and f.SendWho) or _G.SendWho
    if type(send) ~= "function" or type(name) ~= "string" or name == "" or name:find("[%s\"|]") then
        return false, "this client has no /who for addons."
    end
    if GetTime() - whoAt < 5 then return false, "the game allows one /who every few seconds. Try again in a moment." end
    whoAt = GetTime()
    local frame = _G.FriendsFrame
    if not whoMuted and type(frame) == "table" and frame.IsEventRegistered and frame.UnregisterEvent then
        local okR, reg = pcall(frame.IsEventRegistered, frame, "WHO_LIST_UPDATE")
        if okR and reg == true and pcall(frame.UnregisterEvent, frame, "WHO_LIST_UPDATE") then whoMuted = frame end
    end
    local toUi = (type(f) == "table" and f.SetWhoToUi) or _G.SetWhoToUI
    if type(toUi) == "function" then whoUi = pcall(toUi, true) end
    local ok = pcall(send, "n-\"" .. name .. "\"")
    if not ok then
        api.WhoEnd()
        return false, "the game refused the /who search."
    end
    return true
end

-- Put the game's Who window back the way it was (after the answer, or a timeout).
function api.WhoEnd()
    if whoMuted then
        pcall(whoMuted.RegisterEvent, whoMuted, "WHO_LIST_UPDATE")
        whoMuted = nil
    end
    if whoUi then
        local f = C_FriendList
        local toUi = (type(f) == "table" and f.SetWhoToUi) or _G.SetWhoToUI
        if type(toUi) == "function" then pcall(toUi, false) end
        whoUi = false
    end
end

-- The last who search's results: { { name =, class = "MAGE", className = "Mage" }, ... }.
function api.WhoResults()
    local out = {}
    local f = C_FriendList
    local count = (type(f) == "table" and f.GetNumWhoResults) or _G.GetNumWhoResults
    local info = (type(f) == "table" and f.GetWhoInfo) or _G.GetWhoInfo
    if type(count) ~= "function" or type(info) ~= "function" then return out end
    local ok, n = pcall(count)
    if not ok or api.IsSecret(n) or type(n) ~= "number" then return out end
    for i = 1, math.min(n, 50) do
        local ok2, a, _, _, _, className, _, classFile = pcall(info, i)
        if ok2 and type(a) == "table" then
            a, className, classFile = a.fullName, a.classStr, a.filename
        end
        if ok2 and type(a) == "string" and not api.IsSecret(a) and type(classFile) == "string" and not api.IsSecret(classFile) then
            out[#out + 1] = { name = a, class = classFile, className = type(className) == "string" and className or nil }
        end
    end
    return out
end

-- True if your group is a raid (unknown: guessed from the raid size).
function api.InRaid()
    local inRaid = GroupCall(IsInRaid)
    if inRaid == nil then inRaid = (tonumber(GroupCall(GetNumRaidMembers)) or 0) > 0 end
    return inRaid and true or false
end

-- How many people are in your party or raid, you included (0 when solo).
function api.GroupSize()
    if not api.InGroup() then return 0 end
    local n = tonumber(GroupCall(GetNumGroupMembers))
    if n then return n end
    if api.InRaid() then return tonumber(GroupCall(GetNumRaidMembers)) or 0 end
    return (tonumber(GroupCall(GetNumPartyMembers)) or 0) + 1
end

-- True if you lead your party or raid (unknown counts as no).
function api.IsGroupLeader()
    return (GroupCall(UnitIsGroupLeader, "player") or GroupCall(IsPartyLeader) or GroupCall(IsRaidLeader))
        and true or false
end

-- Everyone in your party or raid except you: a list of
-- { name, class, level, online, sub }. Names are "Name", or "Name-Realm"
-- for other realms, built the same way as UnitForName matches them.
-- Raid units in a raid, party units otherwise (never both: in a raid the
-- party units are your own subgroup again).
function api.GroupMembers()
    local list = {}
    if not UnitName or not api.InGroup() then return list end
    local inRaid = GroupCall(IsInRaid)
    if inRaid == nil then inRaid = (tonumber(GroupCall(GetNumRaidMembers)) or 0) > 0 end
    local mySub
    local units = {}
    if inRaid then
        for i = 1, 40 do units[#units + 1] = "raid" .. i end
    else
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    for i, unit in ipairs(units) do
        local ok, n, realm = pcall(UnitName, unit)
        local me
        if UnitIsUnit then
            me = GroupCall(UnitIsUnit, unit, "player")
        elseif ok and type(n) == "string" and not api.IsSecret(n) then
            local mine = GroupCall(UnitName, "player")
            me = type(mine) == "string" and not api.IsSecret(mine) and n == mine
        end
        if ok and type(n) == "string" and n ~= "" and not api.IsSecret(n) and not api.IsSecret(realm) then
            local sub = 1
            if inRaid and GetRaidRosterInfo then
                local okR, _, _, group = pcall(GetRaidRosterInfo, i)
                if okR and tonumber(group) then sub = tonumber(group) end
            end
            if me then
                mySub = sub
            elseif n ~= (UNKNOWNOBJECT or "Unknown") then
                local full = n
                if type(realm) == "string" and realm ~= "" and not n:find("-", 1, true) then
                    full = n .. "-" .. realm:gsub("[%s%-]", "")
                end
                local okC, _, classFile = pcall(UnitClass, unit)
                local online = GroupCall(UnitIsConnected, unit)
                list[#list + 1] = {
                    name = full,
                    class = (okC and type(classFile) == "string" and not api.IsSecret(classFile)) and classFile or nil,
                    level = tonumber(GroupCall(UnitLevel, unit)),
                    online = online ~= false and online ~= nil,
                    sub = sub,
                }
            end
        end
    end
    for _, m in ipairs(list) do m.mine = (m.sub == (mySub or 1)) end
    return list
end

-- Everyone in your raid, you included: a list of { index, name, sub, rank
-- (2 leader, 1 assistant, 0), class, me }. index is the raid index the
-- move calls below take. Empty outside a raid.
function api.RaidUnits()
    local list = {}
    if not GetRaidRosterInfo or not api.InRaid() then return list end
    local mine = GroupCall(UnitName, "player")
    if type(mine) ~= "string" then mine = nil end
    for i = 1, 40 do
        local ok, name, rank, sub, _, _, class = pcall(GetRaidRosterInfo, i)
        if ok and type(name) == "string" and not api.IsSecret(name) and name ~= "" and not api.IsSecret(sub)
            and tonumber(sub) then
            list[#list + 1] = {
                index = i, name = name, sub = tonumber(sub),
                rank = (not api.IsSecret(rank) and tonumber(rank)) or 0,
                class = (type(class) == "string" and not api.IsSecret(class)) and class or nil,
                me = mine ~= nil and (name:match("^[^%-]+") or name) == mine,
            }
        end
    end
    return list
end

-- True if you may move people between raid groups: in a raid, and its
-- leader or an assistant.
function api.CanArrangeRaid()
    if not api.InRaid() then return false end
    return (GroupCall(UnitIsGroupLeader, "player") or GroupCall(IsRaidLeader)
        or GroupCall(UnitIsGroupAssistant, "player") or GroupCall(IsRaidOfficer)) and true or false
end

-- Moves a raid member (by raid index) into a raid group with room, or
-- swaps two members' groups. Only ever called straight from a click.
-- Return true if the call went through. If the game blocks it, pcall
-- can't stop its "addon blocked" popup; RaidGroups.lua watches
-- ADDON_ACTION_FORBIDDEN and stops trying after the first one.
function api.MoveRaidMember(index, sub)
    if not SetRaidSubgroup then return false end
    return (pcall(SetRaidSubgroup, index, sub))
end
function api.SwapRaidMembers(index1, index2)
    if not SwapRaidSubgroup then return false end
    return (pcall(SwapRaidSubgroup, index1, index2))
end

-- Removes a player from your group (you must lead it). Only ever called
-- straight from a click. Returns true if the call went through.
function api.Uninvite(name)
    local fn = (C_PartyInfo and C_PartyInfo.UninviteUnit) or UninviteUnit
    if not fn or type(name) ~= "string" then return false end
    return (pcall(fn, name))
end

-- Leaves your party or raid. Only ever called straight from a click.
function api.LeaveGroup()
    local fn = (C_PartyInfo and C_PartyInfo.LeaveParty) or LeaveParty
    if not fn then return false end
    return (pcall(fn))
end

-- Invites a player. Returns true if the call went through. If the game
-- blocks it, pcall can't stop its "addon blocked" popup; Trade.lua watches
-- ADDON_ACTION_FORBIDDEN and stops auto-inviting after the first one.
function api.Invite(name)
    local fn = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
    if not fn then return false end
    return (pcall(fn, api.WhisperName(name)))
end

-- The next "X requests to join your group" (or a party member's
-- suggestion) the game is waiting on you for: kind (1 = they asked,
-- 2 = suggested by a party member, 3 = queue warning), name, guid.
-- Nil if there's none or this client has no such API.
function api.PendingJoinRequest()
    local nextFn = (C_PartyInfo and C_PartyInfo.GetNextPendingInviteConfirmation)
        or GetNextPendingInviteConfirmation
    local infoFn = (C_PartyInfo and C_PartyInfo.GetInviteConfirmationInfo) or GetInviteConfirmationInfo
    if not nextFn or not infoFn then return nil end
    local ok, guid = pcall(nextFn)
    if not ok or api.IsSecret(guid) or guid == nil then return nil end
    local ok2, kind, name, pguid = pcall(infoFn, guid)
    if not ok2 or api.IsSecret(kind) or api.IsSecret(name) or api.IsSecret(pguid) then return nil end
    if type(name) ~= "string" or name == "" then return nil end
    return tonumber(kind), name, type(pguid) == "string" and pguid or nil
end

-- The game's Group Finder (LFG tool) results, read-only. Newer classic
-- clients have it (C_LFGList); older ones don't, and then this returns an
-- empty list. Only reads whatever the last search in the game's own
-- window found: it never searches, signs up or touches that window.
-- Returns a list of { leader, numMembers, max, age, comment, activity,
-- class (the leader's), wants = { tank = true, ... } (what a player listed
-- alone picked), counts = { tank, heal, dps } (nil when unknown) }. Every field is checked: names or
-- text the client hides from addons (secret values) are left out.
local ROLE_FROM_LFG = { TANK = "tank", HEALER = "heal", DAMAGER = "dps" }
function api.HasGroupFinder()
    local L = _G.C_LFGList
    return type(L) == "table" and type(L.GetSearchResults) == "function"
        and type(L.GetSearchResultInfo) == "function"
end

-- On this client the Group Finder can hand addons "secret" values (seen:
-- isDelisted, 2026-12-11), which can't even be tested with `if`. Every
-- field goes through Clean() first, and each listing is read inside pcall,
-- so a listing we can't read is skipped instead of raising an error.
-- api.groupFinderHidden counts listings skipped that way (/poogey debug).
local function Clean(v)
    if api.IsSecret(v) then return nil end   -- before any compare (see IsSecret)
    return v
end

local function ReadListing(L, id)
    id = Clean(id)
    if id == nil then return nil end
    local info = Clean(L.GetSearchResultInfo(id))
    if type(info) ~= "table" then return nil end
    local function Str(v)
        v = Clean(v)
        return type(v) == "string" and v ~= "" and v or nil
    end
    local function Num(v)
        v = Clean(v)
        return type(v) == "number" and v or nil
    end
    local delisted = Clean(info.isDelisted)
    if delisted == true then return nil end
    local leader = Str(info.leaderName)
    if not leader then return nil end
    local r = { leader = leader, numMembers = Num(info.numMembers) or 1,
        age = Num(info.age) or 0, comment = Str(info.comment) }
    -- Activity name and size: one activity (activityID) or several
    -- (activityIDs: the first one's name, the biggest one's size).
    local acts = Clean(info.activityIDs)
    if type(acts) ~= "table" or #acts == 0 then acts = { info.activityID } end
    if type(L.GetActivityInfoTable) == "function" then
        for i = 1, math.min(#acts, 20) do
            local act = Num(acts[i])
            local okA, ai
            if act then okA, ai = pcall(L.GetActivityInfoTable, act) end
            ai = okA and Clean(ai)
            if type(ai) == "table" then
                r.activity = r.activity or Str(ai.fullName) or Str(ai.shortName)
                local max = Num(ai.maxNumPlayers)
                if max and max > (r.max or 0) then r.max = max end
            end
        end
    end
    -- Each part on its own: one the client won't let us read leaves the
    -- rest of the listing standing.
    pcall(function()
        -- How many of each role are in it. WoW Forever counts them for us.
        if type(L.GetSearchResultMemberCounts) == "function" then
            local okC, mc = pcall(L.GetSearchResultMemberCounts, id)
            mc = okC and Clean(mc)
            if type(mc) == "table" then
                local t, h, d = Num(mc.TANK), Num(mc.HEALER), Num(mc.DAMAGER)
                -- All zero for a real group: the roles aren't known.
                if t and h and d and t + h + d > 0 then r.counts = { tank = t, heal = h, dps = d } end
            end
        end
    end)
    pcall(function()
        -- The members one by one: for the leader's class, and to count roles
        -- when the client doesn't. WoW Forever has GetSearchResultPlayerInfo;
        -- older clients GetSearchResultMemberInfo.
        local memberFn = L.GetSearchResultPlayerInfo or L.GetSearchResultMemberInfo
        if type(memberFn) == "function" then
            local tally, known = { tank = 0, heal = 0, dps = 0 }, false
            for i = 1, math.min(r.numMembers, 40) do
                local okM, role, class = pcall(memberFn, id, i)
                role, class = okM and Clean(role) or nil, okM and Clean(class) or nil
                local lead, lfg = i == 1, nil
                if type(role) == "table" then   -- one table per member
                    local m = role
                    if Clean(m.isLeader) ~= nil then lead = Clean(m.isLeader) == true or r.numMembers == 1 end
                    lfg = Clean(m.lfgRoles)
                    role, class = Clean(m.assignedRole) or Clean(m.role), Clean(m.classFilename) or Clean(m.class)
                end
                role = ROLE_FROM_LFG[Str(role) or ""]
                if role then tally[role], known = tally[role] + 1, true end
                if lead then
                    r.class = Str(class)
                    if r.numMembers == 1 then
                        local w = {}
                        if type(lfg) == "table" then
                            w.tank = Clean(lfg.tank) == true or nil
                            w.heal = Clean(lfg.healer) == true or nil
                            w.dps = Clean(lfg.dps) == true or nil
                        end
                        -- Not assignedRole: that may be a default nobody picked.
                        r.wants = next(w) and w or nil
                    end
                    if r.counts then break end
                end
            end
            if not r.counts and known then r.counts = tally end
        end
    end)
    return r
end

api.groupFinderHidden = 0
function api.GroupFinderResults()
    local out = {}
    if not api.HasGroupFinder() then return out end
    local L = _G.C_LFGList
    local ok, ids = pcall(function()
        local a, b = L.GetSearchResults()
        a, b = Clean(a), Clean(b)
        return type(b) == "table" and b or (type(a) == "table" and a) or nil
    end)
    if not ok or not ids then return out end
    local hidden = 0
    for _, id in ipairs(ids) do
        local okR, r = pcall(ReadListing, L, id)
        if okR and r then
            out[#out + 1] = r
        elseif not okR then
            hidden = hidden + 1
        end
    end
    api.groupFinderHidden = hidden
    return out
end

-- Run the game's Group Finder search again, with whatever is picked in
-- the game's own Group Finder window (category and activities). Only from
-- a click, and at most once every 10 seconds: the game locks searching
-- out when it's asked too often. The results arrive by the usual event.
-- Returns true when the search went out, or false and why.
local finderSearchAt = 0
function api.GroupFinderSearch()
    local L = _G.C_LFGList
    if not api.HasGroupFinder() or type(L.Search) ~= "function" then
        return false, "this client has no Group Finder search for addons."
    end
    local wait = 10 - (GetTime() - finderSearchAt)
    if wait > 0 then return false, "the game allows a search every 10 seconds. Try again in " .. math.ceil(wait) .. "s." end
    -- The game's own Search Again button knows what is picked in its window.
    local open = "Open the game's Group Finder window once, then Refresh repeats its search."
    local rb, doSearch = _G.LFGBrowseFrameRefreshButton, _G.LFGBrowse_DoSearch
    local ok, err
    if type(rb) == "table" and type(rb.Click) == "function" then
        finderSearchAt = GetTime()
        ok, err = pcall(rb.Click, rb)
    elseif type(doSearch) == "function" then
        finderSearchAt = GetTime()
        ok, err = pcall(doSearch)
    else
        return false, open
    end
    if not ok then return false, "the game refused the search: " .. tostring(err) end
    return true
end

-- Opening the chat box from addon code. On clients with secret values
-- (issecretvalue exists, like this one) that taints the chat box: later,
-- when the game puts a hidden name or text into it (e.g. in a dungeon),
-- its own code fails every frame ("Secret values are only allowed during
-- untainted execution", seen 2026-12-12; ChatFrameEditBox OnUpdate reads
-- fields our code wrote). No secure path opens it either. So on those
-- clients the addon never touches the chat box: it opens its own small
-- box instead (QuickChat.lua). Elsewhere it opens the whisper as before.
-- Returns true if it did either.
function api.ChatBoxSafe()
    return issecret == nil
end

function api.OpenWhisper(name)
    if type(name) ~= "string" or api.IsSecret(name) or name == "" then return false end
    if not api.ChatBoxSafe() then
        if ns.QuickChat and ns.QuickChat("WHISPER", name) then return true end
        local short = name:match("^[^%-]+") or name
        ns.Print("click to whisper: |Hplayer:" .. name .. "|h|cffffd100[" .. short .. "]|r|h")
        return true
    end
    if ChatFrame_SendTell then
        ChatFrame_SendTell(name)
        return true
    elseif ChatFrame_OpenChat then
        ChatFrame_OpenChat("/w " .. name .. " ")
        return true
    end
    return false
end

-- Opens the chat box on "/p " etc. Where that would taint it (see above),
-- "/p " and "/ra " open the addon's own box instead; anything else does
-- nothing and returns false.
local QUICK_KIND = { ["/p "] = "PARTY", ["/ra "] = "RAID" }
local openChatNoted
function api.OpenChat(text)
    if not api.ChatBoxSafe() then
        local kind = QUICK_KIND[text]
        if kind and ns.QuickChat and ns.QuickChat(kind) then return true end
        if not openChatNoted then
            openChatNoted = true
            ns.Print("on this client addons can't open your chat box without breaking it. Press Enter and type "
                .. tostring(text) .. "yourself.")
        end
        return false
    end
    if not ChatFrame_OpenChat or type(text) ~= "string" then return false end
    ChatFrame_OpenChat(text)
    return true
end

-- Turns down a pending group invite and closes its popup. The popup can be
-- shown just after our event handler runs, so it's closed again a frame later.
function api.DeclineInvite()
    if DeclineGroup then pcall(DeclineGroup) end
    local function Hide()
        if not StaticPopup_Hide then return end
        pcall(StaticPopup_Hide, "PARTY_INVITE")
        pcall(StaticPopup_Hide, "PARTY_INVITE_XREALM")
    end
    Hide()
    if C_Timer and C_Timer.After then C_Timer.After(0, Hide) end
end


local function Plain(v) return type(v) == "string" and not api.IsSecret(v) and v ~= "" end

-- Every joined, active channel: list of { number, name }.
function api.JoinedChannels()
    local list, seen = {}, {}
    local function add(num, name)
        if api.IsSecret(num) then return end
        num = tonumber(num)
        if num and num > 0 and Plain(name) and not seen[num] then
            seen[num] = true
            list[#list + 1] = { num, name }
        end
    end
    if GetChannelList then
        -- (number, name, disabled) triples on newer clients, pairs on old
        -- ones. Disabled = greyed out, e.g. Trade outside a city: skip it.
        local n = select("#", GetChannelList())
        local t = { GetChannelList() }
        local step = (n % 3 == 0 and type(t[2]) == "string" and type(t[3]) ~= "number") and 3 or 2
        for i = 1, n - 1, step do
            if step == 3 and t[i + 2] == true then
                -- Mark it seen so the GetChannelName loop can't re-add it.
                if not api.IsSecret(t[i]) and tonumber(t[i]) then seen[tonumber(t[i])] = true end
            else
                add(t[i], t[i + 1])
            end
        end
    end
    for i = 1, (MAX_WOW_CHAT_CHANNELS or 20) do
        local num, name = GetChannelName(i)
        add(num, name)
    end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    return list
end

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------
local getItemCD = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
if getItemCD then
    -- Same as SpellCooldown: start, duration, or nil if secret/unavailable.
    -- Third: the game's "enable" flag, 0 while a cooldown waits for the end
    -- of the fight before it starts.
    function api.ItemCooldown(itemID)
        local start, duration, enable = getItemCD(itemID)
        start, duration = Readable(start, duration)
        if not start then return nil end
        if api.IsSecret(enable) then enable = nil end
        return start, duration, enable
    end
end
api.ItemCount = GetItemCount or (C_Item and C_Item.GetItemCount)

-- An item's equip location ("INVTYPE_FEET"...; "" for an item you can't
-- equip), or nil when it can't be told. Tries the "instant" lookups first:
-- they work for items the game hasn't loaded yet.
function api.ItemEquipLoc(item)
    if api.IsSecret(item) or item == nil then return nil end
    local function Try(fn, pos)
        if not fn then return nil end
        local res = { pcall(fn, item) }
        local v = res[1] and res[pos + 1]
        if type(v) == "string" and not api.IsSecret(v) then return v end
    end
    return Try(C_Item and C_Item.GetItemInfoInstant, 4) or Try(GetItemInfoInstant, 4)
        or Try(GetItemInfo, 9)
end

-- How an item binds, as the game numbers it: 0 it doesn't, 1 when picked
-- up, 2 when equipped, 3 when used, 4 quest item. nil when the item isn't
-- loaded yet (asking makes the game load it).
function api.ItemBind(id)
    local info = GetItemInfo or (C_Item and C_Item.GetItemInfo)
    if not info then return nil end
    local ok, bind = pcall(function() return (select(14, info(id))) end)
    if not ok or api.IsSecret(bind) then return nil end
    return tonumber(bind)
end

---------------------------------------------------------------------------
-- Bags, item details, loot and equipment sets (Disenchant.lua). All
-- existence-checked: each returns nil / 0 / false when the client can't say.
---------------------------------------------------------------------------
function api.BagSlots(bag)
    local fn = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    if not fn then return 0 end
    local ok, n = pcall(fn, bag)
    n = ok and tonumber(n)
    return n or 0
end

-- Free slots in a bag, or nil when the client can't say. Second result:
-- the bag's family (0 = a normal bag; anything else is a quiver, ammo
-- pouch, soul bag or the like), or nil.
function api.BagFreeSlots(bag)
    local fn = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
    if not fn then return nil end
    local ok, n, family = pcall(fn, bag)
    n = ok and tonumber(n)
    if not n or api.IsSecret(n) then return nil end
    family = tonumber(family)
    if family and api.IsSecret(family) then family = nil end
    return n, family
end

-- The item ID of the bag sitting in bag slot `bag` (1-4 in your bags,
-- 5-10 in the bank), or nil (empty slot, or the client can't say).
function api.ContainerBagItemID(bag)
    local toInv = (C_Container and C_Container.ContainerIDToInventoryID) or ContainerIDToInventoryID
    if not toInv or not GetInventoryItemID then return nil end
    local ok, slot = pcall(toInv, bag)
    if not ok or type(slot) ~= "number" or api.IsSecret(slot) then return nil end
    local ok2, id = pcall(GetInventoryItemID, "player", slot)
    id = ok2 and tonumber(id)
    if not id or api.IsSecret(id) then return nil end
    return id
end

-- How many bank bag slots this character has bought, or nil.
function api.BankSlotsBought()
    if not GetNumBankSlots then return nil end
    local ok, n = pcall(GetNumBankSlots)
    n = ok and tonumber(n)
    if not n or api.IsSecret(n) then return nil end
    return n
end

-- An item quality number, or nil (old clients answer -1 for "ask GetItemInfo").
local function Quality(q)
    q = tonumber(q)
    if q and q >= 0 then return q end
    return nil
end

-- The item in a bag slot: { link, id, count, quality, locked, bound }, or
-- nil when the slot is empty. bound is nil when the client can't tell.
function api.BagItem(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
        if not ok then return nil end
        if type(info) ~= "table" or type(info.hyperlink) ~= "string" or api.IsSecret(info.hyperlink) then return nil end
        local bound
        if info.isBound ~= nil and not api.IsSecret(info.isBound) then bound = info.isBound and true or false end
        return { link = info.hyperlink, id = tonumber(info.itemID) or LinkID(info.hyperlink),
            count = tonumber(info.stackCount) or 1, quality = Quality(info.quality),
            locked = info.isLocked and true or false,
            bound = bound }
    end
    if not (GetContainerItemLink and GetContainerItemInfo) then return nil end
    local okL, link = pcall(GetContainerItemLink, bag, slot)
    if not okL or type(link) ~= "string" then return nil end
    local ok, _, count, locked, quality = pcall(GetContainerItemInfo, bag, slot)
    if not ok then return nil end
    return { link = link, id = LinkID(link), count = tonumber(count) or 1, quality = Quality(quality),
        locked = locked and true or false }
end

-- The id of the one copy of an item in a bag slot: it stays the same when
-- the item moves (a bag sort). nil when the client can't say.
function api.BagItemGUID(bag, slot)
    if not (C_Item and C_Item.GetItemGUID and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return nil end
    local ok, guid = pcall(function()
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        if C_Item.DoesItemExist and not C_Item.DoesItemExist(loc) then return nil end
        return C_Item.GetItemGUID(loc)
    end)
    if not ok or type(guid) ~= "string" or api.IsSecret(guid) or guid == "" then return nil end
    return guid
end

-- The item id worn in an equipment slot (1-19), or nil.
function api.WornItemID(slot)
    if not GetInventoryItemID then return nil end
    local ok, id = pcall(GetInventoryItemID, "player", slot)
    if not ok or id == nil or api.IsSecret(id) then return nil end
    return tonumber(id)
end

-- True only when the game says nothing is worn in that slot (not when it
-- won't say).
function api.WornSlotEmpty(slot)
    if not GetInventoryItemID then return false end
    local ok, id = pcall(GetInventoryItemID, "player", slot)
    return ok and not api.IsSecret(id) and id == nil
end

-- True only when the game says that bag slot is empty.
function api.BagSlotEmpty(bag, slot)
    local fn = (C_Container and C_Container.GetContainerItemInfo) or GetContainerItemInfo
    if not fn then return false end
    local ok, info = pcall(fn, bag, slot)
    return ok and not api.IsSecret(info) and info == nil
end

-- On your own mount (a flight path doesn't count).
function api.Riding()
    local function Yes(fn, ...)
        if not fn then return false end
        local ok, v = pcall(fn, ...)
        return ok and not api.IsSecret(v) and v and true or false
    end
    return Yes(IsMounted) and not Yes(UnitOnTaxi, "player")
end

function api.DeadOrGhost()
    if not UnitIsDeadOrGhost then return false end
    local ok, v = pcall(UnitIsDeadOrGhost, "player")
    return ok and not api.IsSecret(v) and v and true or false
end

-- True while gear shouldn't be swapped: casting, something on the cursor, or
-- a spell waiting for a target.
function api.HandsBusy()
    if CursorHasItem then
        local ok, v = pcall(CursorHasItem)
        if ok and not api.IsSecret(v) and v then return true end
    end
    return api.IsCasting() or api.SpellTargeting()
end

-- Puts on an item from your bags, by id, in that slot. Out of combat only.
-- True only means the game was asked: look at the slot to see if it worked.
-- (This client has only the C_Item version.)
function api.EquipItem(id, slot)
    if api.InCombat() then return false end
    local fn = (C_Item and C_Item.EquipItemByName) or _G["EquipItemByName"]
    if not fn then return false end
    return (pcall(fn, id, slot))
end

-- Takes off what's in that slot, into an empty bag slot. Out of combat only.
function api.TakeOff(slot, bag, bagSlot)
    local put = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem
    if api.InCombat() or not (put and PickupInventoryItem and CursorHasItem and ClearCursor) then return false end
    local ok = pcall(PickupInventoryItem, slot) and pcall(put, bag, bagSlot)
    -- Still holding it: put it back where it was.
    local okC, held = pcall(CursorHasItem)
    if okC and not api.IsSecret(held) and held then pcall(ClearCursor); return false end
    return ok
end

-- { name, quality, ilvl, sellPrice, classID, equipLoc, icon } for an item
-- link or id. Any field can be nil while the game is still loading it.
function api.ItemDetails(item)
    if item == nil or api.IsSecret(item) then return {} end
    local d = {}
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if instant then
        local ok, _, _, _, equipLoc, icon, classID = pcall(instant, item)
        if ok then
            d.equipLoc, d.icon, d.classID = equipLoc, icon, tonumber(classID)
        end
    end
    local info = GetItemInfo or (C_Item and C_Item.GetItemInfo)
    if info then
        local ok, name, _, quality, ilvl, _, _, _, _, equipLoc, icon, sellPrice, classID = pcall(info, item)
        if ok and name then
            d.name, d.quality, d.ilvl, d.sellPrice = name, tonumber(quality), tonumber(ilvl), tonumber(sellPrice)
            d.equipLoc = d.equipLoc or equipLoc
            d.icon = d.icon or icon
            d.classID = d.classID or tonumber(classID)
        end
    end
    return d
end

-- Resolve raid loot IDs through the same cache and request path as reagents.
function api.RaidItemName(id) return ItemName(id) end

-- Whether the game's own equipment manager puts this bag slot in a set.
-- Classic clients may have no equipment manager at all: then false.
function api.BagSlotInEquipmentSet(bag, slot)
    local fn = (C_Container and C_Container.GetContainerItemEquipmentSetInfo) or GetContainerItemEquipmentSetInfo
    if not fn then return false end
    local ok, inSet = pcall(fn, bag, slot)
    return ok and inSet and not api.IsSecret(inSet) and true or false
end

-- Item ids used by any of the game's own equipment sets: { [id] = setName }.
function api.EquipmentSetItemIDs()
    local ids = {}
    local es = C_EquipmentSet
    if not (es and es.GetEquipmentSetIDs and es.GetItemIDs) then return ids end
    local ok, setIDs = pcall(es.GetEquipmentSetIDs)
    if not ok or type(setIDs) ~= "table" then return ids end
    for _, setID in pairs(setIDs) do
        local name
        if es.GetEquipmentSetInfo then
            local okN, n = pcall(es.GetEquipmentSetInfo, setID)
            if okN then name = n end
        end
        local okI, items = pcall(es.GetItemIDs, setID)
        if okI and type(items) == "table" then
            for _, id in pairs(items) do
                id = tonumber(id)
                if id and id > 0 then ids[id] = type(name) == "string" and name or "equipment set" end
            end
        end
    end
    return ids
end

function api.KnowsSpell(spellID)
    local fn = IsPlayerSpell or IsSpellKnown
    if not fn then return true end   -- can't tell: let the game decide
    local ok, known = pcall(fn, spellID)
    if not ok then return true end
    return known and true or false
end

-- Whether you know a profession recipe: true, false, or nil when this
-- client can't say (KnowsSpell above says true then).
function api.KnowsRecipe(spellID)
    local sure
    for _, fn in ipairs({ C_SpellBook and C_SpellBook.IsSpellKnown or false, IsPlayerSpell or false, IsSpellKnown or false }) do
        if fn then
            local ok, known = pcall(fn, spellID)
            if ok and not api.IsSecret(known) then
                if known then return true end
                sure = false
            end
        end
    end
    return sure
end

-- Your crafting professions: { [skill line id] = { skill, highest it can go now } },
-- or nil while the game hasn't loaded them (right after a loading screen).
do
    local SPELLS = { [171] = 2259, [164] = 2018, [185] = 2550, [333] = 7411, [202] = 4036, [129] = 3273,
        [165] = 2108, [197] = 3908 }
    local enteredAt
    ns.On("PLAYER_ENTERING_WORLD", function() enteredAt = GetTime() end)

    local function Fine(rank, cap)
        return type(rank) == "number" and type(cap) == "number" and not api.IsSecret(rank) and not api.IsSecret(cap) and rank > 0
    end

    function api.ProfessionSkills()
        local out, any = {}, false
        if GetProfessions and GetProfessionInfo then
            local slots = { pcall(GetProfessions) }
            for i = 2, table.maxn(slots) do   -- the list has holes
                if slots[1] and type(slots[i]) == "number" then
                    local ok, _, _, rank, cap, _, _, line = pcall(GetProfessionInfo, slots[i])
                    if ok and SPELLS[line] and Fine(rank, cap) then out[line] = { rank, cap }; any = true end
                end
            end
        end
        -- The skill list fills in what's still missing.
        if GetNumSkillLines and GetSkillLineInfo then
            local byName = {}
            for line, spell in pairs(SPELLS) do
                local name = api.SpellName(spell)
                if name then byName[name] = line end
            end
            local okN, n = pcall(GetNumSkillLines)
            for i = 1, (okN and type(n) == "number") and n or 0 do
                local ok, name, isHeader, _, rank, _, _, cap = pcall(GetSkillLineInfo, i)
                if ok and not isHeader and type(name) == "string" and not api.IsSecret(name) and byName[name]
                    and not out[byName[name]] and Fine(rank, cap) then
                    out[byName[name]] = { rank, cap }
                    any = true
                end
            end
        end
        -- Still nothing a while after loading: this character has none.
        if any or (enteredAt and GetTime() - enteredAt > 15) then return out end
        return nil
    end
end

-- True while you're casting or channelling anything.
function api.IsCasting()
    local function Busy(fn)
        if not fn then return false end
        local ok, name = pcall(fn, "player")
        return ok and name ~= nil
    end
    return Busy(UnitCastingInfo) or Busy(UnitChannelInfo)
end

-- What's in the loot window right now: { { link, id, count, fromItem }, ... }.
-- fromItem: true when the game says the loot came out of an item (a
-- disenchant), false when it came from something else, nil if it can't say.
-- Second result: how many slots the window has (more than the list when some
-- have no link: coins, or already looted).
function api.LootSlots()
    local list = {}
    if not (GetNumLootItems and GetLootSlotLink) then return list, 0 end
    local okN, n = pcall(GetNumLootItems)
    for i = 1, (okN and tonumber(n) or 0) do
        local okL, link = pcall(GetLootSlotLink, i)
        if okL and type(link) == "string" and not api.IsSecret(link) then
            local count = 1
            if GetLootSlotInfo then
                local okI, _, _, quantity = pcall(GetLootSlotInfo, i)
                if okI and tonumber(quantity) then count = tonumber(quantity) end
            end
            local fromItem
            if GetLootSourceInfo then
                local okS, guid = pcall(GetLootSourceInfo, i)
                if okS and type(guid) == "string" and not api.IsSecret(guid) then
                    fromItem = guid:find("^Item%-") ~= nil
                end
            end
            list[#list + 1] = { link = link, id = LinkID(link), count = math.max(count, 1), fromItem = fromItem }
        end
    end
    return list, okN and tonumber(n) or 0
end

---------------------------------------------------------------------------
-- Key bindings (Keybinds.lua). Thin, existence-checked wrappers; none of
-- these have a C_ version on this client. Each returns safely if missing.
---------------------------------------------------------------------------
function api.HasBindings()
    return GetBindingAction and SetBinding and SaveBindings and true or false
end

-- What a key (e.g. "SHIFT-1") is bound to: "JUMP", "SPELL Fireball",
-- "MACRO name", "CLICK Button:LeftButton"... or nil when unbound.
function api.BindingAction(key)
    if not GetBindingAction then return nil end
    local ok, action = pcall(GetBindingAction, key)
    if ok and type(action) == "string" and action ~= "" then return action end
    return nil
end

-- Every key bound to a command, as a list.
function api.BindingKeys(command)
    if not GetBindingKey then return {} end
    local ok, a, b, c, d = pcall(GetBindingKey, command)
    if not ok then return {} end
    local keys = {}
    for _, k in ipairs({ a, b, c, d }) do
        if type(k) == "string" and k ~= "" then keys[#keys + 1] = k end
    end
    return keys
end

-- The names of all commands the Key Bindings screen lists (game + addons).
function api.BindingCommands()
    local list = {}
    if not (GetNumBindings and GetBinding) then return list end
    local okN, n = pcall(GetNumBindings)
    for i = 1, (okN and tonumber(n) or 0) do
        local ok, command = pcall(GetBinding, i)
        if ok and type(command) == "string" and command ~= "" and not command:find("^HEADER_") then
            list[#list + 1] = command
        end
    end
    return list
end

-- Binds key to action, or unbinds it when action is nil. Returns true if
-- the client accepted it.
function api.SetBinding(key, action)
    if not SetBinding then return false end
    local ok, result
    if action then
        ok, result = pcall(SetBinding, key, action)
    else
        ok, result = pcall(SetBinding, key)
    end
    return ok and result ~= false
end

-- 1 = account-wide set, 2 = this character's own set.
function api.BindingSet()
    local set = GetCurrentBindingSet and GetCurrentBindingSet()
    if set == 1 or set == 2 then return set end
    return 1
end

function api.SaveBindings(set)
    if SaveBindings then SaveBindings(set) end
end

-- Throws away unsaved binding changes by reloading the saved set.
function api.LoadBindings(set)
    if LoadBindings then pcall(LoadBindings, set) end
end

function api.InCombat()
    return InCombatLockdown and InCombatLockdown() and true or false
end

---------------------------------------------------------------------------
-- Your own buffs (Raid mode). In combat this client hides them, and a
-- hidden buff can look the same as no buff, so "missing" is only ever said
-- while the game confirms buffs can be read.
---------------------------------------------------------------------------
-- A yes/no answer from C_Secrets, or nil when it can't be told.
local function AskSecrets(name, ...)
    local fn = C_Secrets and C_Secrets[name]
    if not fn then return nil end
    local ok, v = pcall(fn, ...)
    if not ok or api.IsSecret(v) or type(v) ~= "boolean" then return nil end
    return v
end

-- True while buffs (or this one: a spell id) can't be trusted to be readable.
function api.BuffsHidden(spellID)
    local hidden = AskSecrets("ShouldAurasBeSecret")
    if hidden == nil then hidden = api.InCombat() end
    if hidden and type(spellID) == "number" and AskSecrets("ShouldSpellAuraBeSecret", spellID) == false then
        return false
    end
    return hidden
end

-- A buff on you, by spell id or by name: "up" and when it ends (GetTime()
-- based, nil = no time limit), "missing", or nil when it can't be told.
function api.PlayerBuff(which)
    local A = C_UnitAuras
    if not A then return nil end
    local ok, aura
    if type(which) == "number" then
        if not A.GetPlayerAuraBySpellID then return nil end
        ok, aura = pcall(A.GetPlayerAuraBySpellID, which)
    else
        if not A.GetAuraDataBySpellName then return nil end
        ok, aura = pcall(A.GetAuraDataBySpellName, "player", which, "HELPFUL")
    end
    if not ok or api.IsSecret(aura) then return nil end
    if type(aura) ~= "table" then
        if api.BuffsHidden(which) then return nil end
        return "missing"
    end
    local okE, ends = pcall(function() return aura.expirationTime end)
    if not okE or api.IsSecret(ends) or (ends ~= nil and type(ends) ~= "number") then return nil end
    return "up", ends and ends > 0 and ends or nil
end

-- Seconds left on the oil or stone on your main hand, false when there is
-- none, nil when it can't be told.
function api.WeaponEnchantLeft()
    if C_Item and C_Item.GetWeaponEnchantInfo and Enum and Enum.WeaponSlot and Enum.WeaponSlot.MainHand then
        local ok, list = pcall(C_Item.GetWeaponEnchantInfo, Enum.WeaponSlot.MainHand)
        if not ok or api.IsSecret(list) then return nil end
        -- An empty answer only counts while buffs can be read.
        local none = false
        if api.BuffsHidden() then none = nil end
        if type(list) ~= "table" then return none end
        local temporary = Enum.ItemEnchantType and Enum.ItemEnchantType.Temporary
        for _, e in ipairs(list) do
            local has, kind, left = e.hasEnchant, e.enchantType, e.timeLeft
            if api.IsSecret(has) or api.IsSecret(kind) or api.IsSecret(left) then return nil end
            if has and type(left) == "number" and left > 0 and (temporary == nil or kind == temporary) then
                return left / 1000
            end
        end
        return none
    end
    if not GetWeaponEnchantInfo then return nil end
    local ok, has, left = pcall(GetWeaponEnchantInfo)
    if not ok or api.IsSecret(has) or api.IsSecret(left) then return nil end
    if has and type(left) == "number" and left > 0 then return left / 1000 end
    return false
end

---------------------------------------------------------------------------
-- The game's own damage meter (RaidFight.lua, RaidReview.lua). In combat the amounts in a
-- session are secret: hand them to a widget, never compare or add them.
---------------------------------------------------------------------------
-- One fight's list for "DamageDone", "HealingDone", "DamageTaken",
-- "Interrupts", "Dispels" or "Deaths": the current
-- one, or by session id. A table with combatSources, or nil.
function api.MeterSession(kind, id)
    local M = C_DamageMeter
    local kinds, sessions = Enum and Enum.DamageMeterType, Enum and Enum.DamageMeterSessionType
    if not (M and kinds and sessions and kinds[kind]) then return nil end
    local ok, s
    if id then
        if not M.GetCombatSessionFromID then return nil end
        ok, s = pcall(M.GetCombatSessionFromID, id, kinds[kind])
    else
        if not (M.GetCombatSessionFromType and sessions.Current) then return nil end
        ok, s = pcall(M.GetCombatSessionFromType, sessions.Current, kinds[kind])
    end
    if not ok or api.IsSecret(s) or type(s) ~= "table" then return nil end
    if api.IsSecret(s.combatSources) or type(s.combatSources) ~= "table" then return nil end
    return s
end

-- How long the current fight has lasted by the meter, or nil.
function api.MeterSeconds()
    local M, sessions = C_DamageMeter, Enum and Enum.DamageMeterSessionType
    if not (M and M.GetSessionDurationSeconds and sessions and sessions.Current) then return nil end
    local ok, v = pcall(M.GetSessionDurationSeconds, sessions.Current)
    if not ok or api.IsSecret(v) or type(v) ~= "number" then return nil end
    return v
end

-- The fights it remembers: { { id =, seconds = or nil when hidden }, ... }.
function api.MeterSessions()
    local out = {}
    local M = C_DamageMeter
    if not (M and M.GetAvailableCombatSessions) then return out end
    local ok, list = pcall(M.GetAvailableCombatSessions)
    if not ok or api.IsSecret(list) or type(list) ~= "table" then return out end
    for _, s in ipairs(list) do
        local id, seconds = s.sessionID, s.durationSeconds
        if api.IsSecret(seconds) or type(seconds) ~= "number" then seconds = nil end
        if not api.IsSecret(id) and type(id) == "number" then
            out[#out + 1] = { id = id, seconds = seconds }
        end
    end
    return out
end

-- The last hits and heals before a death in the meter's list, newest first:
-- { spell, from, amount, heal, before (seconds before the newest one) }.
-- Nil when there are none or the game keeps them secret.
function api.DeathRecap(id)
    local recaps = C_DeathRecap
    if not (recaps and recaps.GetRecapEvents) or api.IsSecret(id) or type(id) ~= "number" or id <= 0 then return nil end
    local ok, list = pcall(recaps.GetRecapEvents, id)
    if not ok or api.IsSecret(list) or type(list) ~= "table" then return nil end
    local function Known(v, kind)
        if api.IsSecret(v) or type(v) ~= kind then return nil end
        return v
    end
    local out, newest = {}, nil
    local done = pcall(function()
        for _, ev in ipairs(list) do
            local kind, at = Known(ev.event, "string") or "", Known(ev.timestamp, "number")
            local amount = Known(ev.amount, "number")
            newest = newest or at
            local spell = Known(ev.spellName, "string")
            if not spell or spell == "" then
                spell = kind:find("^SWING") and "Melee"
                    or kind:find("^ENVIRONMENTAL") and (Known(ev.environmentalType, "string") or "Environment")
                    or api.SpellName(Known(ev.spellId, "number") or 0)
            end
            out[#out + 1] = { spell = spell or "", from = Known(ev.sourceName, "string") or "",
                amount = amount and math.abs(amount), heal = kind:find("_HEAL") ~= nil,
                before = at and newest and math.max(0, newest - at) or 0 }
        end
    end)
    return done and #out > 0 and out or nil
end

-- A unit's GUID, or nil while the game keeps it secret.
function api.PlainGUID(unit)
    local ok, v = pcall(UnitGUID, unit)
    if not ok or api.IsSecret(v) or type(v) ~= "string" then return nil end
    return v
end

-- Whether someone in the group is feigning death. Nil when it isn't said.
function api.IsFeigning(unit)
    if not UnitIsFeignDeath then return nil end
    local ok, v = pcall(UnitIsFeignDeath, unit)
    if not ok or api.IsSecret(v) then return nil end
    return v and true or false
end

-- The first boss unit there is, and whether there are more; nil = none.
function api.BossUnit()
    local first
    for i = 1, 5 do
        local ok, there = pcall(UnitExists, "boss" .. i)
        if ok and not api.IsSecret(there) and there then
            if first then return first, true end
            first = "boss" .. i
        end
    end
    return first, false
end

-- Writes a unit's health as "41%" on a font string. The number may be
-- secret, so it goes straight there. False when the game won't give it.
function api.SetHealthPercent(fs, unit)
    if not (UnitHealthPercent and CurveConstants and CurveConstants.ScaleTo100) then return false end
    return (pcall(function()
        fs:SetFormattedText("%d%%", UnitHealthPercent(unit, true, CurveConstants.ScaleTo100))
    end))
end

---------------------------------------------------------------------------
-- /poogey debug: everything needed to diagnose tracking problems in one go.
---------------------------------------------------------------------------
local function Has(path)
    local v = _G
    for part in path:gmatch("[^%.]+") do
        if type(v) ~= "table" then return "no" end
        v = v[part]
    end
    return v ~= nil and "yes" or "no"
end

-- Poogey Raid ships this file too, but has none of the character helpers
-- the debug command reads: it stays Poogey Tools only.
if not ns.POOGEY_RAID then
ns.AddCommand("debug", "print diagnostic info (send this when reporting a problem)", function()
    local function line(label, value)
        DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100" .. label .. ":|r " .. tostring(value))
    end
    local version, build, _, iface = GetBuildInfo()
    ns.Print("debug info")
    line("client", tostring(version) .. " build " .. tostring(build) .. " interface " .. tostring(iface))
    local name, realmFromName = UnitName("player")
    line("UnitName", tostring(name) .. " / " .. tostring(realmFromName))
    line("GetRealmName", "'" .. tostring(GetRealmName and GetRealmName()) .. "'")
    line("realm used", "'" .. ns.RealmName() .. "'  key: " .. ns.CharKey())
    local fullRealm = UnitFullName and select(2, UnitFullName("player"))
    line("names", "GetNormalizedRealmName='" .. tostring(GetNormalizedRealmName and GetNormalizedRealmName())
        .. "'  UnitFullName realm='" .. tostring(fullRealm) .. "'  "
        .. (ns.RealmIsSurname() and "realm is treated as the surname" or "realm is a real realm"))

    local px, py, continent = api.PlayerSpot()
    line("position", px and string.format("%.0f, %.0f on %s, facing %.2f", px, py, tostring(continent), api.Facing() or -1) or "not given here")
    line("region and ruleset", tostring(api.Region()) .. " / " .. tostring(api.Ruleset()))
    line("rep API", "C_Reputation.GetFactionDataByIndex=" .. Has("C_Reputation.GetFactionDataByIndex")
        .. "  GetFactionInfo=" .. Has("GetFactionInfo"))
    local okN, n = pcall(api.NumFactions)
    line("faction rows", okN and n or ("error: " .. tostring(n)))
    line("last rep scan", ns.repScanInfo and ns.repScanInfo.result or "?")

    line("profession API", "GetTradeSkillInfo=" .. Has("GetTradeSkillInfo")
        .. "  C_TradeSkillUI.GetAllRecipeIDs=" .. Has("C_TradeSkillUI.GetAllRecipeIDs")
        .. "  C_TradeSkillUI.GetRecipeCooldown=" .. Has("C_TradeSkillUI.GetRecipeCooldown"))
    line("craft from the ready box", "C_TradeSkillUI.OpenRecipe=" .. Has("C_TradeSkillUI.OpenRecipe")
        .. "  C_TradeSkillUI.CraftRecipe=" .. Has("C_TradeSkillUI.CraftRecipe")
        .. "  last: " .. (ns.lastCraftInfo or "none yet"))
    line("last profession scan", ns.cdScanInfo and ns.cdScanInfo.result or "?")
    line("cooldown fixes", string.format("%d saved repaired at login, %d bad readings skipped",
        ns.cdRepaired or 0, ns.cdBadReads or 0))
    line("reagent API", "GetCraftNumReagents=" .. Has("GetCraftNumReagents")
        .. "  GetTradeSkillNumReagents=" .. Has("GetTradeSkillNumReagents")
        .. "  C_TradeSkillUI.GetRecipeNumReagents=" .. Has("C_TradeSkillUI.GetRecipeNumReagents")
        .. "  C_TradeSkillUI.GetRecipeSchematic=" .. Has("C_TradeSkillUI.GetRecipeSchematic"))
    local saved = ns.CurrentChar().enchantLink
    line("profession link API", "C_TradeSkillUI.GetTradeSkillListLink=" .. Has("C_TradeSkillUI.GetTradeSkillListLink")
        .. "  GetTradeSkillListLink=" .. Has("GetTradeSkillListLink")
        .. "  Enchanting link saved: " .. ((type(saved) == "string" and saved ~= "") and "yes" or "no"))
    line("skill API", "GetCraftDisplaySkillLine=" .. Has("GetCraftDisplaySkillLine")
        .. "  GetTradeSkillLine=" .. Has("GetTradeSkillLine")
        .. "  C_TradeSkillUI.GetTradeSkillLine=" .. Has("C_TradeSkillUI.GetTradeSkillLine")
        .. "  GetSkillLineInfo=" .. Has("GetSkillLineInfo")
        .. "  Enchanting skill: " .. tostring(api.ProfessionRank(api.SpellName(7411) or "Enchanting")))
    line("spell API", "C_Spell.GetSpellCooldown=" .. Has("C_Spell.GetSpellCooldown")
        .. "  GetSpellCooldown=" .. Has("GetSpellCooldown"))
    local okS, start, duration = pcall(api.SpellCooldown, 18560)
    line("Mooncloth spell cooldown", okS and (tostring(start) .. " / " .. tostring(duration)) or ("error: " .. tostring(start)))

    local c = ns.CurrentChar()
    local nReps, nCds = 0, 0
    for _ in pairs(c.reps or {}) do nReps = nReps + 1 end
    for _ in pairs(c.cooldowns or {}) do nCds = nCds + 1 end
    line("this character", nReps .. " reps, " .. nCds .. " cooldowns saved")
    local okC, chans = pcall(api.JoinedChannels)
    if okC then
        local parts = {}
        for _, ch in ipairs(chans) do parts[#parts + 1] = ch[1] .. ". " .. ch[2] end
        line("channels", (#parts > 0 and table.concat(parts, ", ") or "none found")
            .. "  (GetChannelList=" .. Has("GetChannelList") .. ")")
    else
        line("channels", "error: " .. tostring(chans))
    end
    line("group finder", api.HasGroupFinder() and ("yes (C_LFGList), " .. #api.GroupFinderResults() .. " results readable, "
        .. api.groupFinderHidden .. " hidden from addons") or "no")
    if ns.MatsDebugInfo then
        local okM, info = pcall(ns.MatsDebugInfo)
        line("enchant mats", okM and info or ("error: " .. tostring(info)))
    end
    if ns.RaidModeDebugInfo then
        local okR, info = pcall(ns.RaidModeDebugInfo)
        line("raid mode", okR and info or ("error: " .. tostring(info)))
    end
    line("unknown events", #ns.unknownEvents > 0 and table.concat(ns.unknownEvents, ", ") or "none")
    if #ns.errors > 0 then
        for i, err in ipairs(ns.errors) do line("error " .. i, err) end
    else
        line("errors", "none this session")
    end
    if ns.ErrorCount then
        line("Lua errors", ns.ErrorCount() .. " from Poogey Tools this session ("
            .. (type(BugGrabber) == "table" and "BugSack" or "own catcher") .. "); /poogey errors to copy them")
    end
end)
end
