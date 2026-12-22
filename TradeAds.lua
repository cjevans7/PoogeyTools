-- PoogeyTools: Trade ads
-- The Post ad button (Trade tab, floating window) and /poogey ad.
--   * One click or command = one message to the Trade channel. Nothing is
--     ever posted automatically: the game only allows posting to public
--     channels from a click or key press, and automating it breaks the rules.
--   * After posting, the button counts down (3 minutes by default) and plays
--     a sound when you can post again. Shift-click posts early.
--   * The ad text can use {loc} (your spot, e.g. "Org AH" / "UC AH") and
--     {enchants} (the best enchants this character knows, most requested
--     first, as many as fit in one message).
-- Settings live in the Trade settings (Trade.lua S()) and are edited in the
-- editor under Settings > Trade ad (ns.CreateAdEditor below).

local _, ns = ...
local api = ns.API

local MAX_LEN = 255
local FALLBACK_ENCHANTS = "all enchants"
local DEMAND_CAP = 100       -- halve all demand counts once one passes this

---------------------------------------------------------------------------
-- Enchant catalogue: popular classic enchants, most requested first.
--   name  - exact recipe name (anchored, so "Greater Agility" never matches
--           "Agility")
--   label - what the ad says
--   keys  - for learning demand from the Board: each key is a list of
--           words that must all appear (whole words) in a buyer's post.
--           Words shared by several enchants ("agility", "stam") are only
--           counted together with a slot word.
---------------------------------------------------------------------------
local CATALOGUE = {
    { "Weapon - Crusader", "Crusader", { { "crusader" }, { "crus" } } },
    { "Chest - Greater Stats", "+4 Stats Chest", { { "chest", "stats" }, { "4", "stats" } } },
    { "Boots - Minor Speed", "Minor Speed", { { "minor speed" }, { "minor", "speed" }, { "run speed" },
        { "boots", "speed" }, { "boot", "speed" }, { "8", "speed" } }, generic = "Enchant Boots - Speed" },
    { "Weapon - Fiery Weapon", "Fiery", { { "fiery" } } },
    { "Weapon - Spell Power", "Spell Power", { { "spell power" }, { "spellpower" } } },
    { "Weapon - Healing Power", "Healing Power", { { "weapon", "healing" } } },
    { "Weapon - Lifestealing", "Lifesteal", { { "lifesteal" }, { "lifestealing" } } },
    { "Bracer - Healing Power", "Bracer Healing", { { "bracer", "healing" }, { "bracers", "healing" } } },
    { "Gloves - Riding Skill", "Riding Gloves", { { "riding" } } },
    { "2H Weapon - Agility", "2H Agility", { { "2h", "agi" }, { "2h", "agility" }, { "25", "agi" }, { "25", "agility" } } },
    { "Weapon - Mighty Intellect", "Mighty Int", { { "mighty int" }, { "mighty intellect" } } },
    { "Boots - Greater Stamina", "Boots Stam", { { "boots", "stam" }, { "boots", "stamina" }, { "7", "stam" } } },
    { "Bracer - Superior Strength", "Bracer Str", { { "bracer", "str" }, { "bracer", "strength" },
        { "bracers", "str" }, { "bracers", "strength" }, { "9", "str" } } },
    { "Bracer - Superior Stamina", "Bracer Stam", { { "bracer", "stam" }, { "bracer", "stamina" },
        { "bracers", "stam" }, { "bracers", "stamina" }, { "9", "stam" } } },
    { "Gloves - Greater Agility", "Gloves Agi", { { "gloves", "agi" }, { "gloves", "agility" } } },
    { "Weapon - Icy Chill", "Icy Chill", { { "icy chill" }, { "icy" } } },
    { "Weapon - Unholy Weapon", "Unholy", { { "unholy" } } },
    { "2H Weapon - Superior Impact", "Superior Impact", { { "impact" } } },
    { "Boots - Greater Agility", "Boots Agi", { { "boots", "agi" }, { "boots", "agility" } } },
    { "Chest - Major Health", "+100 HP Chest", { { "chest", "health" }, { "chest", "hp" }, { "100", "hp" }, { "100", "health" } } },
    { "Chest - Major Mana", "+100 Mana Chest", { { "chest", "mana" } } },
    { "Bracer - Greater Intellect", "Bracer Int", { { "bracer", "int" }, { "bracer", "intellect" },
        { "bracers", "int" }, { "bracers", "intellect" } } },
    { "Shield - Greater Stamina", "Shield Stam", { { "shield", "stam" }, { "shield", "stamina" } } },
    { "Cloak - Subtlety", "Subtlety", { { "subtlety" } } },
    { "Gloves - Threat", "Threat Gloves", { { "threat" } } },
    { "Gloves - Fire Power", "Fire Power Gloves", { { "gloves", "fire" } } },
    { "Gloves - Shadow Power", "Shadow Power Gloves", { { "gloves", "shadow" } } },
    { "Gloves - Frost Power", "Frost Power Gloves", { { "gloves", "frost" } } },
    { "Gloves - Healing Power", "Gloves Healing", { { "gloves", "healing" } } },
    { "Gloves - Superior Agility", "Gloves Superior Agi", { { "gloves", "15", "agi" },
        { "gloves", "15", "agility" }, { "glove", "15", "agi" } } },
    { "Cloak - Greater Resistance", "Cloak Resist", { { "cloak", "resist" }, { "cloak", "resistance" } } },
    { "Cloak - Superior Defense", "Cloak Defense", { { "cloak", "defense" } } },
    { "Weapon - Agility", "1H Agility", { { "15", "agi" }, { "15", "agility" } } },
    { "Weapon - Superior Striking", "Superior Striking", { { "striking" } } },
    { "Weapon - Strength", "Weapon Str", {} },
    { "2H Weapon - Major Intellect", "2H Int", { { "2h", "int" }, { "2h", "intellect" } } },
    { "Weapon - Mighty Spirit", "Mighty Spirit", { { "mighty spirit" } } },
    { "Bracer - Mana Regeneration", "Bracer MP5", { { "bracer", "mp5" }, { "bracers", "mp5" } } },
}
local byName = {}
for i, e in ipairs(CATALOGUE) do
    e.name, e.label, e.keys, e.order = "Enchant " .. e[1], e[2], e[3], i
    byName[e.name] = e
end

-- Tags saved under a name this client doesn't have -> the real recipe.
local OLD_NAMES = { ["Enchant Bracer - Superior Healing"] = "Enchant Bracer - Healing Power" }
function ns.EnchantNameNow(name) return OLD_NAMES[name] or name end

local function S() return ns.TradeSettings() end

local function Changed()
    if ns.RefreshUI then ns.RefreshUI() end
    if ns.RefreshTradePanel then ns.RefreshTradePanel() end
end

local function FormatLeft(sec)
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

---------------------------------------------------------------------------
-- Known enchants: read from the Enchanting window, saved per character as
-- c.enchants = { [recipe name] = true }. Scans only ever add: a collapsed
-- header or "have materials" filter hides recipes, and enchants can't be
-- unlearned (dropping Enchanting is the exception: /poogey adforget).
---------------------------------------------------------------------------
local function SaveEnchants(names)
    if not names then return end
    -- The Recipes view (RecipeBook.lua) also saves rods, oils and wands,
    -- and the Enchanting skill, from the same scan.
    if ns.RecipeBookSave then ns.Safe(ns.RecipeBookSave)(names) end
    local c = ns.CurrentChar()
    local added = 0
    for _, n in ipairs(names) do
        -- Only Enchanting: hunters' Beast Training uses the same window.
        if type(n) == "string" and n:find("^Enchant ") then
            if type(c.enchants) ~= "table" then c.enchants = {} end
            if not c.enchants[n] then
                c.enchants[n] = true
                added = added + 1
            end
        end
    end
    if added > 0 then Changed() end
end

-- A link fit to whisper: a hyperlink string short enough for one message.
local function GoodLink(link)
    return type(link) == "string" and link:find("|Htrade:", 1, true) ~= nil and #link <= 255
end

-- Whether the open window lists "Enchant ..." recipes.
local function HasEnchants(names)
    for _, n in ipairs(names or {}) do
        if type(n) == "string" and n:find("^Enchant ") then return true end
    end
    return false
end

-- Whether a profession link is for Enchanting: its skill line (333) in the
-- link data, its name matching the Enchanting spell's, or (when neither
-- tells) the window listing "Enchant ..." recipes.
local function IsEnchantingLink(link, names)
    local data = link:match("|H([^|]*)|h") or ""
    if (data .. ":"):find(":333:", 1, true) then return true end
    local spell = api.SpellName(7411)
    if spell and link:find("[" .. spell .. "]", 1, true) then return true end
    return HasEnchants(names)
end

-- Saves your Enchanting window's link on this character (c.enchantLink),
-- refreshed every time your own window opens so it lists new recipes.
-- Never cleared: if the game gives no link this time, the old one stays.
local noLink = false   -- the game gave no link while Enchanting was open
local function SaveEnchantLink(names)
    local link = api.TradeSkillListLink()
    if not GoodLink(link) then
        if HasEnchants(names) then noLink = true end
        return
    end
    if not IsEnchantingLink(link, names) then return end
    -- A link carrying another player's GUID isn't yours.
    local guid = UnitGUID and UnitGUID("player")
    if link:find("Player-", 1, true) and guid and not link:find(guid, 1, true) then return end
    noLink = false
    ns.CurrentChar().enchantLink = link
end

-- True once this session's Enchanting window opened without the game
-- giving a link (the client can't make them).
function ns.EnchantLinkMissing() return noLink end

-- This character's saved Enchanting link, or nil (Shift-click on a
-- Board/Requests row whispers it).
function ns.EnchantLink()
    local link = ns.CurrentChar().enchantLink
    if GoodLink(link) then return link end
end

local function ScanCraft() SaveEnchants(api.CraftRecipes()) end
local function ScanTradeSkill()
    -- Someone else's profession opened from a link isn't ours to save.
    local linked = (C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillLinked) or IsTradeSkillLinked
    if linked and linked() then return end
    local list = api.TradeSkillRecipes()
    if not list then return end
    local names = {}
    for _, r in ipairs(list) do names[#names + 1] = r.name end
    SaveEnchants(names)
    -- A guild member's or NPC's window isn't your recipe book either.
    local T = C_TradeSkillUI
    if T and ((T.IsTradeSkillGuild and T.IsTradeSkillGuild()) or (T.IsNPCCrafting and T.IsNPCCrafting())) then return end
    SaveEnchantLink(names)
end

-- The recipe list can arrive a moment after the window opens.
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
ns.On("TRADE_SKILL_LIST_UPDATE", ScanTradeSkill)

local NONE = {}   -- never written to
local function KnownEnchants()
    local e = ns.CurrentChar().enchants
    return type(e) == "table" and e or NONE
end

-- Entry for any known recipe: the catalogue one, or for enchants not in the
-- catalogue (rare ones like Spellblasting, or old low-level ones) one made
-- from the recipe name. Those only go in the ad once ticked in the Ad view.
local extras = {}
local function Entry(name)
    if byName[name] then return byName[name] end
    local e = extras[name]
    if e then return e end
    local slot, effect = name:match("^Enchant (.-) %- (.+)$")
    local label, keys
    if not slot then
        label = name:gsub("^Enchant ", "")
        keys = { { label:lower() } }
    elseif slot == "Weapon" then
        label, keys = effect, { { effect:lower() } }
    elseif slot == "2H Weapon" then
        label, keys = "2H " .. effect, { { "2h", effect:lower() } }
    else
        label, keys = slot .. " " .. effect, { { slot:lower(), effect:lower() } }
    end
    e = { name = name, label = label, keys = keys, order = 10000, extra = true }
    extras[name] = e
    return e
end

local function KnownEntries()
    local list = {}
    for name in pairs(KnownEnchants()) do list[#list + 1] = Entry(name) end
    return list
end

---------------------------------------------------------------------------
-- Demand: when a new buyer post reaches the Board, count which enchants it
-- asks for. Ranking = demand, then catalogue order.
---------------------------------------------------------------------------
-- Slot names buyers use, rewritten to the catalogue's own words so they're
-- all interchangeable: wrist(s)/bracers = bracer, hands/glove = gloves,
-- back/cape = cloak, neck/amulet = necklace, boot = boots. "Two hand" forms
-- become "2h" first, so "2 hands" stays a weapon. A lone "hand" is left
-- alone ("main hand", "off hand" are weapons). Text is lowercase.
local BACK = "%f[%w]back%f[%W]"
local SLOT_SYNONYMS = {
    { "%f[%w]off[%s%-]*hands?%f[%W]", "off-hand" },
    { "%f[%w]two[%s%-]*hand%a*", "2h" }, { "%f[%w]2[%s%-]*hand%a*", "2h" }, { "%f[%w]2h[dr]%f[%W]", "2h" },
    { "%f[%w]wrists?%f[%W]", "bracer" }, { "%f[%w]bracers%f[%W]", "bracer" },
    { "%f[%w]brace%f[%W]", "bracer" }, { "%f[%w]wirsts?%f[%W]", "bracer" },
    { "%f[%w]hands%f[%W]", "gloves" }, { "%f[%w]glove%f[%W]", "gloves" },
    { BACK, "cloak" }, { "%f[%w]capes?%f[%W]", "cloak" }, { "%f[%w]cloaks%f[%W]", "cloak" },
    { "%f[%w]necks?%f[%W]", "necklace" }, { "%f[%w]necklaces%f[%W]", "necklace" },
    { "%f[%w]amulets?%f[%W]", "necklace" },
    { "%f[%w]boot%f[%W]", "boots" },
}
-- keepBack: leave "back" as it is. Used for the "other slot named" check,
-- where a plain-English "back in 5" mustn't count as a cloak.
local function Canon(text, keepBack)
    for _, s in ipairs(SLOT_SYNONYMS) do
        if not (keepBack and s[1] == BACK) then text = text:gsub(s[1], s[2]) end
    end
    return text
end
-- For the recipe search (TradeMats.lua).
function ns.EnchantSlotWords(text)
    if type(text) ~= "string" then return "" end
    return Canon(text:lower())
end

local keyPatterns = {}   -- word -> whole-word pattern
local function HasWord(text, word)
    local p = keyPatterns[word]
    if not p then
        p = ns.TradeWordPattern(Canon(word))
        keyPatterns[word] = p
    end
    return text:find(p) ~= nil
end

local function Demand()
    local s = S()
    if type(s.demand) ~= "table" then s.demand = {} end
    return s.demand
end

-- Popular enchants first, then known extras (so the "popular first" rule
-- below works).
local function AllEntries()
    local entries = {}
    for _, e in ipairs(CATALOGUE) do entries[#entries + 1] = e end
    for _, e in ipairs(KnownEntries()) do
        if e.extra then entries[#entries + 1] = e end
    end
    return entries
end

-- Entries whose keys appear in `text` (lowercased), each at most once.
-- Text already matched to a popular enchant isn't also matched to a lesser
-- one with the same words ("Chest - Stats" vs "+4 Stats Chest").
-- Slot words. A key starting with a bare number ("15 agi") is shorthand,
-- and only counts when no other slot is named ("+15 agi gloves" is the
-- gloves enchant, not the weapon one). The same goes for "spell power",
-- which necklaces, bracers and two-handers have too.
local SHARED_KEYS = { ["spell power"] = true, spellpower = true }
local SLOT_WORDS = {
    weapon = { "weapon" }, ["2h weapon"] = { "2h" }, boots = { "boots", "boot" },
    bracer = { "bracer", "bracers" }, gloves = { "gloves", "glove" },
    chest = { "chest" }, cloak = { "cloak" }, shield = { "shield" },
    necklace = { "necklace" }, ["off-hand"] = { "off-hand" },
}
local function OtherSlotNamed(text, e)
    local own = (e.name:match("^Enchant (.-) %- ") or ""):lower()
    for _, w in ipairs(SLOT_WORDS[own] or {}) do
        if HasWord(text, w) then return false end
    end
    for slot, words in pairs(SLOT_WORDS) do
        if slot ~= own then
            for _, w in ipairs(words) do
                if HasWord(text, w) then return true end
            end
        end
    end
    return false
end

-- A plain ask ("boots speed", "run speed") on a catalogue entry with a
-- `generic` recipe goes to that recipe when this character knows it: on
-- clients with "Enchant Boots - Speed", that's what such buyers get. Asks
-- naming "minor" stay Minor Speed. Uses this character's own recipe book,
-- so an alt whose Enchanting window was never opened keeps Minor Speed.
local function Resolve(e, key)
    local alt = e.generic
    if not alt then return e end
    for _, w in ipairs(key) do
        if w:find("minor", 1, true) then return e end
    end
    if KnownEnchants()[alt] == true then return Entry(alt) end
    return e
end

local function MatchText(text, entries)
    local slotText = Canon(text, true)
    text = Canon(text)
    local hits, popularHit = {}, false
    for _, e in ipairs(entries) do
        if e.extra and popularHit then break end
        for _, key in ipairs(e.keys) do
            local all = #key > 0
            if all and (SHARED_KEYS[key[1]] or key[1]:find("^%d+$")) and OtherSlotNamed(slotText, e) then all = false end
            for _, word in ipairs(key) do
                if not HasWord(text, word) then all = false; break end
            end
            if all then
                hits[#hits + 1] = { e = e, key = key }
                if not e.extra then popularHit = true end
                break
            end
        end
    end
    -- A hit whose words are all part of another hit's longer key is the
    -- vaguer guess: "+15 agi gloves" is Superior Agility, not also Greater.
    local function Within(small, big)
        if #small >= #big then return false end
        for _, w in ipairs(small) do
            local found = false
            for _, b in ipairs(big) do if b == w then found = true; break end end
            if not found then return false end
        end
        return true
    end
    local out = {}
    for i, h in ipairs(hits) do
        local covered = false
        for j, o in ipairs(hits) do
            if i ~= j and Within(h.key, o.key) then covered = true; break end
        end
        if not covered then out[#out + 1] = Resolve(h.e, h.key) end
    end
    return out
end

-- `plain` is the lowercased post text (Trade.lua OnPublic).
function ns.AdNoteDemand(plain)
    if type(plain) ~= "string" then return end
    local demand, top = Demand(), 0
    -- The same reading as the tags. "Boots - Speed" counts for the ad's
    -- Minor Speed entry, which is what the ad lists.
    local listed = {}
    for _, e in ipairs(CATALOGUE) do if e.generic then listed[e.generic] = e end end
    for _, name in ipairs(ns.EnchantsIn(plain)) do
        local label = (listed[name] or Entry(name)).label
        demand[label] = (tonumber(demand[label]) or 0) + 1
        top = math.max(top, demand[label])
    end
    if top > DEMAND_CAP then
        for label, n in pairs(demand) do
            n = math.floor((tonumber(n) or 0) / 2)
            demand[label] = n > 0 and n or nil
        end
    end
end

-- An enchant you actually gave in a completed trade (TradeDemand.lua):
-- counts like one more ask for it.
function ns.AdNoteGiven(recipe)
    if type(recipe) ~= "string" or not ns.db then return end
    local label = Entry(recipe).label
    if type(label) ~= "string" then return end
    local demand = Demand()
    demand[label] = (tonumber(demand[label]) or 0) + 1
    if demand[label] > DEMAND_CAP then
        for l, n in pairs(demand) do
            n = math.floor((tonumber(n) or 0) / 2)
            demand[l] = n > 0 and n or nil
        end
    end
end

---------------------------------------------------------------------------
-- What a buyer asks for, for the tags on Board and Requests rows (Trade.lua).
-- Returns recipe names ("Enchant Weapon - Crusader"), at most MAX_WANTS.
--   1. linked recipes/formulas are exact: "[Formula: Enchant Boots - X]"
--   2. the rest is split into clauses ("bracer str and boots stam") and each
--      clause matched on its own, so words from two requests don't combine
--   3. if no clause matched, the whole message is tried once
---------------------------------------------------------------------------
local MAX_WANTS = 6
ns.TradeMaxWants = MAX_WANTS

-- Learned names (the recipe basket, RecipeBasket.lua): what buyers called
-- a recipe that the tags missed, saved when you send it:
-- S().recipeAliases = { ["+10 bracers"] = { r = recipe name, t = time() } }.
-- At most MAX_ALIASES; the oldest goes first.
local MAX_ALIASES = 60
local function Aliases()
    local s = S()
    if type(s.recipeAliases) ~= "table" then s.recipeAliases = {} end
    return s.recipeAliases
end

-- Both sides in slot words (Canon), so "+10 wrists" learned still matches
-- "+10 bracers" and the other way round. `text` must already be Canon'd.
local canonKeys = {}   -- learned name -> its Canon form
local function AliasMatches(text, key)
    local any = false
    local ck = canonKeys[key]
    if not ck then ck = Canon(key); canonKeys[key] = ck end
    for w in ck:gmatch("%S+") do
        if not HasWord(text, w) then return false end
        any = true
    end
    return any
end

-- Saves `key` (lowercase words) as a name for `recipe`. True if new or changed.
function ns.RecipeAliasAdd(key, recipe)
    if type(key) ~= "string" or type(recipe) ~= "string" or not ns.db then return false end
    key = strtrim((key:lower():gsub("%s+", " ")))
    if key == "" or #key > 40 then return false end
    -- At least two words, one of them a real word (3+ letters): a lone
    -- "10" or "str" would tag far too many posts.
    local count, word = 0, false
    for w in key:gmatch("%S+") do
        count = count + 1
        if w:find("%a%a%a") then word = true end
    end
    if count < 2 or not word then return false end
    local list = Aliases()
    local old = list[key]
    if type(old) == "table" and old.r == recipe then old.t = time() return false end
    list[key] = { r = recipe, t = time() }
    local n, oldestKey, oldestT = 0, nil, nil
    for k, v in pairs(list) do
        n = n + 1
        local t = type(v) == "table" and tonumber(v.t) or 0
        if not oldestT or t < oldestT then oldestKey, oldestT = k, t end
    end
    if n > MAX_ALIASES and oldestKey then list[oldestKey] = nil end
    return true
end

-- Forgets the names for `recipe` that appear in `plain` (a buyer's
-- lowercased text): you took that guess out of the basket. Returns how many.
function ns.RecipeAliasForget(recipe, plain)
    if type(recipe) ~= "string" or type(plain) ~= "string" or not ns.db then return 0 end
    local text, n = Canon((plain:gsub("%b[]", " "))), 0
    local list = Aliases()
    for k, v in pairs(list) do
        if type(k) == "string" and type(v) == "table" and v.r == recipe and AliasMatches(text, k) then
            list[k] = nil
            n = n + 1
        end
    end
    return n
end

-- Forgets one name exactly as listed. True if it was there.
function ns.RecipeAliasDrop(key)
    if type(key) ~= "string" or not ns.db then return false end
    key = strtrim((key:lower():gsub("%s+", " ")))
    local list = Aliases()
    if list[key] == nil then return false end
    list[key] = nil
    return true
end

-- { {key, recipe}, ... } A-Z, for /poogey aliases. clear=true forgets all.
function ns.RecipeAliasList(clear)
    if not ns.db then return {} end
    if clear then S().recipeAliases = {} return {} end
    local out = {}
    for k, v in pairs(Aliases()) do
        if type(k) == "string" and type(v) == "table" and type(v.r) == "string" then out[#out + 1] = { k, v.r } end
    end
    table.sort(out, function(a, b) return a[1] < b[1] end)
    return out
end

-- Extra words the recipe search looks in: the catalogue keys buyers use
-- ("9 str", "bracer healing") and learned names. "" when none.
function ns.EnchantSearchWords(name)
    if type(name) ~= "string" then return "" end
    local parts = {}
    local e = byName[name]
    for _, key in ipairs(e and e.keys or {}) do parts[#parts + 1] = table.concat(key, " ") end
    if ns.db then
        for k, v in pairs(Aliases()) do
            if type(k) == "string" and type(v) == "table" and v.r == name then parts[#parts + 1] = k end
        end
    end
    return table.concat(parts, " ")
end

-- Second result: { [index] = true } for clauses that start a new sentence.
local function Clauses(text)
    local s = " " .. text .. " "
    s = s:gsub("|", " "):gsub("[%.!%?]+%s", " ,| "):gsub(" and ", " , "):gsub(" also ", " , "):gsub("[;/&]", ",")
    local list, fresh, new = {}, {}, false
    for part in s:gmatch("[^,]+") do
        if part:find("|", 1, true) then new = true; part = part:gsub("|", " ") end
        if part:find("%w") then
            list[#list + 1] = part
            fresh[#list] = new or nil
            new = false
        end
    end
    return list, fresh
end

---------------------------------------------------------------------------
-- Slot + effect asks ("9 agi wrist", "spell power to neck", "superior str
-- bracer"), for every recipe there is. Reads each clause as slots, effects,
-- tier words and numbers, pairs them up, then picks the recipe:
--   the tier they named, else the number they named, else the best one this
--   character knows, else the best there is (its tag shows red).
---------------------------------------------------------------------------
local AskReader, EffectKey      -- see below
do
    local BASE = 3              -- tier of a plain name ("Agility")
    local TIER = { inferior = 0, minor = 1, lesser = 2, advanced = 4, greater = 5, superior = 6,
        excellent = 6, major = 7, mighty = 8, adv = 4, sup = 6 }
    -- What people type -> the word used here. Recipe names go through the
    -- same table, so both sides always agree.
    local WORD = { agi = "agility", agil = "agility", str = "strength", stam = "stamina", sta = "stamina",
        int = "intellect", intel = "intellect", intell = "intellect", intelligence = "intellect",
        spi = "spirit", spir = "spirit", sp = "spellpower", def = "deflection", defense = "deflection", defence = "deflection", deflect = "deflection",
        armor = "deflection", resist = "resistance", resists = "resistance", resistances = "resistance",
        res = "resistance", herb = "herbalism", herbs = "herbalism", hp = "health", stat = "stats",
        movement = "speed", movespeed = "speed", ms = "speed", nature = "natural", crit = "critical",
        lifesteal = "lifestealing" }
    -- Words in recipe names that say nothing by themselves.
    local QUIET = { power = true, skill = true, strike = true, regeneration = true, regen = true,
        weapon = true, damage = true, dmg = true }
    local SLOT = { weapon = "weapon", weapons = "weapon", wep = "weapon", weap = "weapon", wpn = "weapon",
        oneh = "weapon", twoh = "2h weapon", boots = "boots", bracer = "bracer", gloves = "gloves",
        chest = "chest", cloak = "cloak", shield = "shield", necklace = "necklace", offhand = "off-hand" }
    local JOIN = { to = true, on = true, my = true, ["for"] = true, the = true, a = true }
    -- Allowed between a number or tier and its effect ("minor move speed").
    local PASS = { move = true, run = true, all = true, of = true }
    -- A number followed by one of these is a price or a count.
    local UNIT = { g = true, gold = true, s = true, silver = true, c = true, k = true, x = true, min = true, mins = true }
    -- Numbers per tier, for recipes whose effect text isn't saved here.
    local NUMBER = { bracer = { [9] = 6, [7] = 5, [5] = BASE }, gloves = { [15] = 6, [10] = 5, [7] = BASE },
        boots = { [7] = 5, [5] = BASE }, chest = { [10] = 7, [8] = 6, [6] = 5 },
        stats = { [4] = 5, [3] = BASE, [2] = 2, [1] = 1 } }
    -- "Agi gloves" means the usual +10, not the dear +15.
    local USUAL = { ["gloves|agility"] = 5, ["gloves|strength"] = 5 }
    -- Said without a slot, these are usually about potions and the like.
    local VAGUE = { mana = true, health = true, resistance = true, protection = true, absorption = true }
    local POTIONS = { "potion", "potions", "pot", "pots", "elixir", "elixirs", "flask", "flasks", "oil", "scroll", "juju" }

    local function Tokens(text)
        text = Canon(text, true):gsub("%f[%w]off%-hand%f[%W]", "offhand"):gsub("%f[%w]2h%f[%W]", "twoh")
            :gsub("%f[%w]1h%f[%W]", "oneh"):gsub("%f[%w]one[%s%-]*hand%a*", "oneh")
            :gsub("%f[%w]1[%s%-]*hand%a*", "oneh"):gsub("%f[%w]mp5%f[%W]", "mana")
            :gsub("spell[%s%-]*power", "spellpower"):gsub("spell[%s%-]*damage", "spellpower")
            :gsub("spell[%s%-]*dmg", "spellpower"):gsub("'", "")
            :gsub("(%d)(%a)", "%1 %2"):gsub("(%a)(%d)", "%1 %2")
        local out = {}
        for w in text:gmatch("%w+") do
            -- "holypower" is "holy power".
            if w ~= "spellpower" then w = w:match("^(%a+)power$") or w end
            out[#out + 1] = WORD[w] or w
        end
        return out
    end

    -- "Enchant Bracer - Greater Spellpower" -> { slot = "bracer",
    -- tier = 5, words = { "spellpower" }, key = "spellpower" }
    local read = {}
    local function Read(name)
        local r = read[name]
        if r ~= nil then return r end
        r = false
        local slot, effect = name:match("^Enchant (.-) %- (.+)$")
        if slot then
            r = { name = name, slot = slot:lower(), effect = effect:lower(), tier = BASE, words = {} }
            for i, w in ipairs(Tokens(r.effect)) do
                if i == 1 and TIER[w] then r.tier = TIER[w]
                elseif not QUIET[w] then r.words[#r.words + 1] = w end
            end
            table.sort(r.words)
            r.key = table.concat(r.words, " ")
            if r.key == "" then r = false end
        end
        read[name] = r
        return r
    end
    function EffectKey(name)
        local r = Read(name)
        return r and r.key or nil
    end

    -- Every recipe: the full list (RecipeBook.lua) plus what this character
    -- knows. Rebuilt when that grows or on another character.
    local index
    local function Index()
        local known, n = KnownEnchants(), 0
        for _ in pairs(known) do n = n + 1 end
        if index and index.known == known and index.n == n then return index end
        index = { known = known, n = n, bySlot = {}, vocab = {}, pair = {}, byEffect = {} }
        local seen = {}
        local function Take(name)
            local r = type(name) == "string" and not seen[name] and Read(name)
            if not r then return end
            seen[name] = true
            index.bySlot[r.slot] = index.bySlot[r.slot] or {}
            table.insert(index.bySlot[r.slot], r)
            for _, w in ipairs(r.words) do
                index.vocab[w] = true
                for _, o in ipairs(r.words) do if o ~= w then index.pair[w .. " " .. o] = true end end
            end
            if r.tier ~= BASE and not VAGUE[r.words[#r.words]] then
                -- "mighty healing" is as good as "mighty healing power".
                for _, e in ipairs({ r.effect, (r.effect:gsub(" power$", "")) }) do
                    local l = index.byEffect[e] or {}
                    index.byEffect[e] = l
                    if l[#l] ~= r then l[#l + 1] = r end
                end
            end
        end
        for name in pairs(known) do Take(name) end
        for _, name in ipairs(ns.AllEnchantNames and ns.AllEnchantNames() or {}) do Take(name) end
        return index
    end

    local function HasNumber(r, num)
        local eff = ns.db and type(ns.db.enchantEffects) == "table" and ns.db.enchantEffects[r.name]
        if type(eff) == "string" then
            for d in eff:gmatch("%d+") do if tonumber(d) == num then return true end end
            return false
        end
        local t = r.key == "stats" and NUMBER.stats or NUMBER[r.slot]
        return t ~= nil and t[num] == r.tier
    end

    -- One recipe out of several for the same slot and effect.
    local function Choose(list, eff, ix)
        local function Best(test)
            local best, bestKnown
            for _, r in ipairs(list) do
                if test(r) then
                    local k = ix.known[r.name] == true
                    if not best or (k and not bestKnown) or (k == bestKnown and r.tier > best.tier) then
                        best, bestKnown = r, k
                    end
                end
            end
            return best
        end
        local hit = eff.tier and Best(function(r) return r.tier == eff.tier end)
        if hit then return hit end
        if eff.num then
            hit = Best(function(r) return HasNumber(r, eff.num) end)
            if hit then return hit end
            if eff.num > 110 then return nil end     -- no enchant: "499 frost sp"
        end
        local usual = USUAL[list[1].slot .. "|" .. list[1].key]
        hit = usual and Best(function(r) return r.tier == usual end)
        if hit and (ix.known[hit.name] or not Best(function(r) return ix.known[r.name] == true end)) then return hit end
        return Best(function() return true end)
    end

    -- The recipes for one effect on one slot, added to `out`.
    local function Pair(slot, eff, ix, out, sibling)
        local groups, any = {}, false
        for _, r in ipairs(ix.bySlot[slot] or {}) do
            local all = true
            for _, w in ipairs(r.words) do if not eff.words[w] then all = false; break end end
            if all then
                groups[r.key] = groups[r.key] or {}
                table.insert(groups[r.key], r)
                any = any or not eff.num or HasNumber(r, eff.num)
            end
        end
        -- A two-hander takes the weapon recipes too: "crusader on my 2h",
        -- "15 agi to 2h", and "greater impact to weapon" is the 2H one.
        local other = (slot == "2h weapon" and "weapon") or (slot == "weapon" and "2h weapon")
        if not any and other and not sibling then
            for _, r in ipairs(ix.bySlot[other] or {}) do
                local all = not eff.num or HasNumber(r, eff.num) or next(groups) == nil
                for _, w in ipairs(r.words) do if not eff.words[w] then all = false end end
                if all then return Pair(other, eff, ix, out, true) end
            end
        end
        for key, list in pairs(groups) do
            -- "Fire resistance" isn't also plain Resistance.
            local covered = false
            for key2, o in pairs(groups) do
                if key2 ~= key and #o[1].words > #list[1].words then covered = true end
            end
            local r = not covered and Choose(list, eff, ix)
            if r then out[#out + 1] = r.name end
        end
    end

    -- A clause's slots and effects, in order.
    local function Parse(part, ix)
        local t = Tokens(part)
        local slots, effs = {}, {}
        local cur, last, tier, num
        local function IsEffect(w) return w ~= nil and ix.vocab[w] == true end
        for i, w in ipairs(t) do
            local slot = SLOT[w]
            if w == "back" then
                -- Only a cloak right next to an effect ("agi to back"),
                -- never "brb back" or "back in 5".
                local p, a, b = i - 1, t[i + 1], t[i + 2]
                while p > 0 and JOIN[t[p]] do p = p - 1 end
                if (IsEffect(t[p]) and (a == nil or p < i - 1)) or IsEffect(a) or ((TIER[a or ""] or tonumber(a)) and IsEffect(b)) then
                    slot = "cloak"
                end
            end
            if slot then
                local prev = slots[#slots]
                if prev and prev.i == i - 1 and (slot == "weapon" and prev.slot:find("weapon", 1, true)) then
                    prev.i = i                      -- "2h weapon"
                elseif prev and prev.i == i - 1 and slot == "2h weapon" and prev.slot == "weapon" then
                    prev.slot, prev.i = slot, i     -- "weapon 2h"
                else
                    slots[#slots + 1] = { slot = slot, i = i }
                end
                cur = nil
            elseif TIER[w] then
                tier, cur = TIER[w], nil
            elseif tonumber(w) then
                local nxt = t[i + 1]
                if not UNIT[nxt or ""] then
                    if cur and not cur.num and not (IsEffect(nxt) or TIER[nxt or ""]) then
                        cur.num = tonumber(w)       -- "stam 9"
                    else
                        num = tonumber(w)
                    end
                end
                cur = nil
            elseif IsEffect(w) then
                if cur and (cur.words[w] or ix.pair[last .. " " .. w]) then
                    cur.words[w] = true             -- "fire resistance"
                else
                    cur = { words = { [w] = true }, tier = tier, num = num, i = i }
                    effs[#effs + 1] = cur
                    tier, num = nil, nil
                end
                last = w
            elseif not QUIET[w] then
                cur = nil
                -- "2 enchants, stats to chest": that 2 wasn't about stats.
                if not JOIN[w] and not PASS[w] then tier, num = nil, nil end
            end
        end
        -- A name typed out in full ("Enchant Bracer - Strength") is that one.
        if part:find("enchant [%w ]-%s*%-%s*%w") then
            for _, e in ipairs(effs) do e.tier = e.tier or BASE end
        end
        return slots, effs, #t
    end

    local function PairUp(slots, effs, ix, out)
        if #effs == 1 or #slots == 1 then
            for _, s in ipairs(slots) do
                for _, e in ipairs(effs) do Pair(s.slot, e, ix, out) end
            end
        elseif #effs == #slots then
            for i, s in ipairs(slots) do Pair(s.slot, effs[i], ix, out) end
        elseif #slots > 0 then
            -- Uneven: effects go with the slot after them when the clause
            -- starts with an effect ("9 str bracer ..."), else the one before.
            local after = #effs > 0 and effs[1].i < slots[1].i
            for _, e in ipairs(effs) do
                local pick
                for _, s in ipairs(slots) do
                    if after and s.i > e.i then pick = s; break end
                    if not after and s.i < e.i then pick = s end
                end
                pick = pick or slots[#slots]
                Pair(pick.slot, e, ix, out)
            end
        end
    end

    -- "Superior deflection" with no slot: fine when only one recipe is
    -- called that.
    local function Unslotted(part, ix, out)
        for _, w in ipairs(POTIONS) do if HasWord(part, w) then return end end
        for effect, l in pairs(ix.byEffect) do
            if #l == 1 and HasWord(part, effect) then out[#out + 1] = l[1].name end
        end
    end

    -- A reader for one message: call it clause by clause. Remembers just
    -- enough for "7 str to gloves and bracer" and "neck and bracer def".
    function AskReader()
        local ix = Index()
        local lastEff, waiting
        return function(part, fresh)
            if fresh then lastEff, waiting = nil, nil end
            local out = {}
            local slots, effs, n = Parse(part, ix)
            if #slots > 0 and #effs == 0 then
                if n > 4 then lastEff, waiting = nil, nil return out end
                if lastEff then
                    PairUp(slots, { lastEff }, ix, out)
                else
                    waiting = waiting or {}
                    for _, s in ipairs(slots) do waiting[#waiting + 1] = s end
                end
                return out
            end
            if #effs > 0 then
                if waiting then PairUp(waiting, { effs[1] }, ix, out) end
                waiting = nil
                lastEff = effs[#effs]
                PairUp(slots, effs, ix, out)
                if #slots == 0 and #out == 0 then Unslotted(part, ix, out) end
            end
            return out
        end
    end

    -- Any "Enchant ..." recipe by its lowercased name, or nil.
    function ns.EnchantByLowerName(lower)
        local slot = type(lower) == "string" and lower:match("^enchant (.-) %- ")
        for _, r in ipairs(slot and Index().bySlot[slot] or {}) do
            if r.name:lower() == lower then return r.name end
        end
    end
end

-- `plain` is lowercased with colour codes and link codes removed (the
-- link's visible "[...]" text stays).
function ns.EnchantsIn(plain)
    if type(plain) ~= "string" then return {} end
    local names, seen = {}, {}
    local function Add(name)
        if #names < MAX_WANTS and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    -- 1. Links. Recipe names are matched case-insensitively.
    for inner in plain:gmatch("%[([^%]]+)%]") do
        -- "[Formula: ...]", "[Enchanting: ...]" and the like: drop the prefix.
        local n = inner:gsub("^[%a ]+:%s*", ""):gsub("^%s+", ""):gsub("%s+$", "")
        local proper
        for name in pairs(byName) do
            if name:lower() == n then proper = name; break end
        end
        if not proper then
            for name in pairs(KnownEnchants()) do
                if type(name) == "string" and name:lower() == n then proper = name; break end
            end
        end
        proper = proper or ns.EnchantByLowerName(n)   -- one you don't know (red tag)
        if proper then Add(proper) end
    end
    -- 2. and 3. Words, with links taken out so their words don't count twice.
    local text = plain:gsub("%b[]", " ")
    -- Names you taught it in the recipe basket ("+10 bracers") count first,
    -- clause by clause like the catalogue: all of a name's words, as whole
    -- words. In a clause a name matched, the catalogue's guesses for that
    -- same slot are dropped (the name is what you said it means).
    local aliases = {}
    for key, v in pairs(Aliases()) do
        if type(key) == "string" and type(v) == "table" and type(v.r) == "string" then
            aliases[#aliases + 1] = { key, ns.EnchantNameNow(v.r) }
        end
    end
    local function Slot(r) return r:match("^Enchant (.-) %- ") or r end
    local entries, any = AllEntries(), false
    local ReadAsk = AskReader()
    local function Match(part, whole, fresh)
        local hit, slots = false, {}
        -- Slot words made the same once per clause, for the learned names
        -- (MatchText does its own, keeping "back" out of the slot check).
        local canonPart = Canon(part)
        for _, a in ipairs(aliases) do
            if AliasMatches(canonPart, a[1]) then
                Add(a[2])
                slots[Slot(a[2])] = true
                hit = true
            end
        end
        -- Slot + effect asks, then the catalogue's words for the rest
        -- ("crusader"), leaving out effects already read: "spell power to
        -- neck" isn't also the weapon one.
        local done, bySlot = {}, {}
        for _, name in ipairs(whole and {} or ReadAsk(part, fresh)) do
            local key = EffectKey(name) or name
            done[key] = true
            bySlot[Slot(name)] = (bySlot[Slot(name)] or "") .. " " .. key
            if not slots[Slot(name)] then Add(name) end
            hit = true
        end
        for _, e in ipairs(MatchText(part, entries)) do
            local key = EffectKey(e.name) or e.name
            -- (Fire resistance on a cloak isn't also plain resistance.)
            local covered = done[key] or (bySlot[Slot(e.name)] or ""):find(key, 1, true)
            if not slots[Slot(e.name)] and not covered then Add(e.name) end
            hit = true
        end
        return hit
    end
    local clauses, fresh = Clauses(text)
    for i, clause in ipairs(clauses) do
        if Match(clause, false, fresh[i]) then any = true end
    end
    if not any then Match(text, true) end
    return names
end

-- Short label for a recipe name ("Crusader", "Boots Stam").
function ns.EnchantLabel(name)
    if type(name) ~= "string" then return "?" end
    return Entry(name).label
end

-- True / false whether this character has the recipe; nil when we can't
-- tell (its Enchanting window has never been scanned). "false" really means
-- "not seen in the Enchanting window", so callers word it that way.
function ns.EnchantKnown(name)
    local known = KnownEnchants()
    if type(name) ~= "string" or next(known) == nil then return nil end
    return known[name] == true
end

-- Ad view picker choices: popular enchants are in the ad unless unticked
-- (adExclude); other enchants are out unless ticked (adInclude).
local function Excluded()
    local s = S()
    if type(s.adExclude) ~= "table" then s.adExclude = {} end
    return s.adExclude
end
local function Included()
    local s = S()
    if type(s.adInclude) ~= "table" then s.adInclude = {} end
    return s.adInclude
end

local function InAd(e)
    if e.extra then return Included()[e.label] == true end
    return not Excluded()[e.label]
end

-- Every enchant this character knows, best first: ticked rare ones (you
-- chose them on purpose), then by demand, then popularity.
local function RankedAll()
    local demand, list = Demand(), KnownEntries()
    local tier = {}   -- worked out once, not on every comparison
    for _, e in ipairs(list) do tier[e] = (e.extra and InAd(e)) and 0 or 1 end
    table.sort(list, function(a, b)
        local ta, tb = tier[a], tier[b]
        if ta ~= tb then return ta < tb end
        local da, db = tonumber(demand[a.label]) or 0, tonumber(demand[b.label]) or 0
        if da ~= db then return da > db end
        if a.order ~= b.order then return a.order < b.order end
        return a.label < b.label
    end)
    return list
end

local function Ranked()
    local list = {}
    for _, e in ipairs(RankedAll()) do
        if InAd(e) then list[#list + 1] = e end
    end
    return list
end

---------------------------------------------------------------------------
-- Location: {loc} = the text for your zone from the places setting
-- ("Orgrimmar = Org AH, Undercity = UC AH"), or the zone name.
---------------------------------------------------------------------------
local placesCache = {}
local function Places()
    local src = S().places or ""
    if placesCache.src ~= src then
        placesCache = { src = src, map = {} }
        for part in src:gmatch("[^,]+") do
            local zone, text = part:match("^([^=]+)=(.*)$")
            if zone then
                zone, text = strtrim(zone):lower(), strtrim(text)
                if zone ~= "" and text ~= "" then placesCache.map[zone] = text end
            end
        end
    end
    return placesCache.map
end

local function Zone()
    local z = GetRealZoneText and GetRealZoneText()
    if not z or z == "" then z = GetZoneText and GetZoneText() end
    return z or ""
end

local function Location()
    local zone = Zone()
    return Places()[zone:lower()] or zone
end

---------------------------------------------------------------------------
-- Building the message
---------------------------------------------------------------------------
-- "|" starts an escape code in chat and breaks the message; "||" is a plain
-- bar. Edit boxes may already hand back "||", so collapse first.
local function Clean(text)
    text = text:gsub("[\r\n]+", " "):gsub("||", "|")
    return (text:gsub("|", "||"))
end

local function Fill(template, enchants)
    return (template:gsub("{enchants}", function() return enchants end))
end

-- Returns msg, listed labels; or nil, reason.
local function BuildAd()
    local s = S()
    local template = strtrim(s.ad or "")
    if template == "" then return nil, "your ad is empty. Write one under Settings > Trade ad (Edit ad in Conversations)." end
    local loc = Location()
    template = Clean(template:gsub("{loc}", function() return loc end))

    local labels = {}
    if template:find("{enchants}", 1, true) then
        local max = math.max(1, tonumber(s.adMax) or 8)
        for _, e in ipairs(Ranked()) do
            if #labels >= max then break end
            labels[#labels + 1] = e.label
            if #Fill(template, table.concat(labels, ", ")) > MAX_LEN then
                labels[#labels] = nil
                break
            end
        end
    end
    local msg = Fill(template, #labels > 0 and table.concat(labels, ", ") or FALLBACK_ENCHANTS)
    if #msg > MAX_LEN then
        return nil, string.format("your ad is %d characters; Trade allows %d. Shorten it under Settings > Trade ad.",
            #msg, MAX_LEN)
    end
    return msg, labels
end

---------------------------------------------------------------------------
-- Timer: last post time per character (survives /reload and relogging).
---------------------------------------------------------------------------
local function LastAd()
    local c = ns.CurrentChar()
    return c.trade and tonumber(c.trade.lastAd)
end

local function Remaining()
    local last = LastAd()
    if not last then return 0 end
    local interval = math.max(1, tonumber(S().adInterval) or 3) * 60
    return math.max(0, last + interval - time())
end

-- One reminder per post: a newer post (or stopping work) makes older
-- timers do nothing when they fire.
local function ScheduleReminder()
    local left, stamp = Remaining(), LastAd()
    if left <= 0 or not stamp then return end
    C_Timer.After(left + 0.5, ns.Safe(function()
        if LastAd() ~= stamp then return end
        -- The interval was raised since posting: wait for the new time.
        if Remaining() > 0 then ScheduleReminder() return end
        Changed()
        if ns.TradeWorking() and S().adSound then
            pcall(PlaySound, SOUNDKIT and SOUNDKIT.READY_CHECK or 8960)
        end
    end))
end

ns.On("PLAYER_LOGIN", function() C_Timer.After(3, ns.Safe(ScheduleReminder)) end)

---------------------------------------------------------------------------
-- Which channel to post in: the Channel setting (a name or number, e.g.
-- "World" or "4") or, when it's blank, Trade. Returns number, name, how;
-- or nil, a reason to show the player.
---------------------------------------------------------------------------
local function AdChannel()
    local want = strtrim(S().adChannel or "")
    if want == "" then
        local id, name, how = api.TradeChannel()
        if id then return id, name, how end
        return nil, "can't find your Trade channel (it only works in cities). "
            .. "Type its number (e.g. 8) under Settings > Trade ad, Post in channel; "
            .. "/poogey debug lists your channels."
    end
    local num, lower = tonumber(want), want:lower()
    for _, ch in ipairs(api.JoinedChannels()) do
        if (num and ch[1] == num) or (not num and ch[2]:lower():find(lower, 1, true) == 1) then
            return ch[1], ch[2], "Channel setting"
        end
    end
    return nil, "you're not in channel '" .. want .. "' (Settings > Trade ad, Post in channel)."
end

---------------------------------------------------------------------------
-- Posting: only ever from a click or typed command (force = Shift-click or
-- "/poogey ad now").
---------------------------------------------------------------------------
function ns.TradePostAd(force)
    local left = Remaining()
    if left > 0 and not force then
        ns.Print("ad ready again in " .. FormatLeft(left) .. ". Shift-click Post ad (or /poogey ad now) to post anyway.")
        return
    end
    local yell = S().adYell and true or false
    local id, nameOrWhy = AdChannel()
    if not id and not yell then
        ns.Print(nameOrWhy)
        return
    end
    local msg, err = BuildAd()
    if not msg then
        ns.Print(err)
        return
    end
    -- Both sends happen right here, inside the same click or key press.
    local sent = false
    if id then
        local ok, sendErr = pcall(api.SendChat, msg, "CHANNEL", nil, id)
        if ok then sent = true else ns.ReportError("posting ad: " .. tostring(sendErr)) end
    else
        ns.Print(nameOrWhy .. " Yelling it only.")
    end
    if yell then
        local ok, sendErr = pcall(api.SendChat, msg, "YELL")
        if ok then sent = true else ns.Print("couldn't /yell your ad: " .. tostring(sendErr)) end
    end
    if not sent then return end
    local c = ns.CurrentChar()
    c.trade = c.trade or {}
    c.trade.lastAd = time()
    ScheduleReminder()
    Changed()
end

---------------------------------------------------------------------------
-- Button (Trade panel and floating window)
---------------------------------------------------------------------------
local function ButtonTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Post ad")
    local left = Remaining()
    if left > 0 then
        GameTooltip:AddLine("Ready again in " .. FormatLeft(left) .. ". Shift-click to post now.", 1, 0.82, 0, true)
    else
        GameTooltip:AddLine("Click to post this once:", 0, 1, 0, true)
    end
    local id, nameOrWhy = AdChannel()
    local yell = S().adYell and "  +  /yell" or ""
    if id then
        GameTooltip:AddLine("To: /" .. id .. " " .. nameOrWhy .. yell, 0.7, 0.7, 0.7)
    else
        GameTooltip:AddLine(nameOrWhy:gsub("^%l", string.upper), 1, 0.3, 0.3, true)
        if yell ~= "" then GameTooltip:AddLine("Will /yell it only.", 0.7, 0.7, 0.7) end
    end
    local msg, labelsOrErr = BuildAd()
    if msg then
        GameTooltip:AddLine(msg, 1, 1, 1, true)   -- "||" displays as "|"
        if #labelsOrErr == 0 and msg:find(FALLBACK_ENCHANTS, 1, true) then
            GameTooltip:AddLine("Open your Enchanting window once so your enchants can be listed.", 0.7, 0.7, 0.7, true)
        end
    else
        GameTooltip:AddLine(labelsOrErr, 1, 0.3, 0.3, true)
    end
    local key = ns.AdHotkey()
    if key then
        GameTooltip:AddLine("Hotkey: " .. key, 0.7, 0.7, 0.7)
    else
        GameTooltip:AddLine("Tip: bind a key in Key Bindings > AddOns > Poogey Tools.", 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

function ns.CreateAdButton(parent, width, height)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, height)
    -- ns.Safe is a plain pcall, so the post still happens inside the click.
    b:SetScript("OnClick", ns.Safe(function() ns.TradePostAd(IsShiftKeyDown and IsShiftKeyDown()) end))
    b:SetScript("OnEnter", ns.Safe(ButtonTooltip))
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Button(b)
    ns.RefreshAdButton(b)
    return b
end

-- Called from the panels' 1-second refreshes.
function ns.RefreshAdButton(b)
    if not b then return end
    local left = Remaining()
    if left > 0 then
        b:SetText("|cffaaaaaaAd " .. FormatLeft(left) .. "|r")
    else
        b:SetText("|cff00ff00Post ad|r")
    end
end

---------------------------------------------------------------------------
-- Ad view (Trade panel): editor, preview, settings and the enchant picker.
-- Returns the scroll frame and its content; content.Refresh() is safe to
-- call every second (it never overwrites a box you're typing in).
---------------------------------------------------------------------------
local PICK_ROW = 20

function ns.CreateAdEditor(parent)
    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsAdScroll", parent, "UIPanelScrollFrameTemplate")
    local f = CreateFrame("Frame", nil, scroll)
    f:SetSize(560, 400)
    scroll:SetScrollChild(f)
    scroll:SetScript("OnSizeChanged", function(_, w) f:SetWidth(w) end)
    f.boxes = {}

    local function Label(text, x, y, font)
        local fs = f:CreateFontString(nil, "OVERLAY", font or ns.Skin.HEAD_SMALL)
        fs:SetPoint("TOPLEFT", x, y)
        fs:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y)
        fs:SetJustifyH("LEFT")
        fs:SetText(text)
        return fs
    end
    local function Button(text, width, onClick, tip)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(width, 20)
        b:SetText(text)
        b:SetScript("OnClick", ns.Safe(onClick))
        if tip then
            b:SetScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine(tip, 1, 1, 1, true)
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        ns.Skin.Button(b)
        return b
    end
    -- One-line box bound to a setting; saved on Enter or when you click away.
    local function SettingBox(key, width, numeric)
        local eb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        eb:SetSize(width, 20)
        eb:SetAutoFocus(false)
        if numeric then eb:SetNumeric(true) end
        eb:SetMaxLetters(numeric and 3 or 500)
        eb.Get = function() return tostring(S()[key] or "") end
        local function Save(self)
            local v = self:GetText()
            if numeric then v = math.max(1, tonumber(v) or 1) end
            S()[key] = v
        end
        eb:SetScript("OnEnterPressed", function(self) Save(self); self:ClearFocus() end)
        eb:SetScript("OnEditFocusLost", Save)
        eb:SetScript("OnEscapePressed", function(self) self:SetText(self.Get()); self:ClearFocus() end)
        table.insert(f.boxes, eb)
        ns.Skin.Edit(eb)
        return eb
    end

    -- The ad itself: a big box that wraps. Chat is one line, so Enter
    -- finishes editing instead of adding a line. Saved as you type.
    Label("Your ad: one Trade message, sent once each time you click Post ad", 4, -4)
    local frame = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    frame:SetPoint("TOPLEFT", 4, -20)
    frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -20)
    frame:SetHeight(80)
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        frame:SetBackdropColor(ns.Skin.Color("panel"))
    end
    ns.Skin.Panel(frame)
    local ad = CreateFrame("EditBox", nil, frame)
    ad:SetMultiLine(true)
    ad:SetAutoFocus(false)
    ad:SetFontObject(ChatFontNormal or "GameFontHighlight")
    ad:SetMaxLetters(255)   -- Trade's limit; with {enchants} filled it's checked again
    ad:SetPoint("TOPLEFT", 8, -7)
    ad:SetPoint("BOTTOMRIGHT", -8, 7)
    -- Pasted line breaks become spaces (chat is one line).
    local function OneLine(text) return (text:gsub("[\r\n]+", " ")) end
    ad:SetScript("OnTextChanged", ns.Safe(function(self, userInput)
        if userInput then S().ad = OneLine(self:GetText()) end
    end))
    -- Enter inserts its line break before this runs: drop it, then finish.
    ad:SetScript("OnEnterPressed", ns.Safe(function(self)
        local text = self:GetText():gsub("[\r\n]", "", 1)
        S().ad = OneLine(text)
        self:ClearFocus()
    end))
    ad:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    ad:SetScript("OnEditFocusLost", ns.Safe(function(self)
        self:SetText(S().ad or "")
    end))
    -- Clicking anywhere in the frame starts editing.
    frame:EnableMouse(true)
    frame:SetScript("OnMouseDown", function() ad:SetFocus() end)
    f.ad = ad

    local function Insert(token)
        ad:SetFocus()
        ad:Insert(token)
        S().ad = OneLine(ad:GetText())
    end
    local locBtn = Button("Insert {loc}", 110, function() Insert("{loc}") end,
        "Insert {loc} at the cursor: becomes where you are (Org AH, UC AH...).")
    locBtn:SetPoint("TOPLEFT", 4, -106)
    local enchBtn = Button("Insert {enchants}", 130, function() Insert("{enchants}") end,
        "Insert {enchants} at the cursor: becomes your ticked enchants below, most requested first, "
        .. "as many as fit in one message.")
    enchBtn:SetPoint("LEFT", locBtn, "RIGHT", 4, 0)
    local resetBtn = Button("Default text", 100, function()
        ad:ClearFocus()   -- first: losing focus rewrites the box from S().ad
        S().ad = ns.TradeDefaultAd
        ad:SetText(S().ad)
    end, "Replace your ad with the default text.")
    resetBtn:SetPoint("LEFT", enchBtn, "RIGHT", 4, 0)

    -- Fixed room (about 5 lines) so a long preview can't run into Places.
    f.preview = Label("", 4, -132, "GameFontHighlightSmall")
    f.preview:SetHeight(64)
    f.preview:SetJustifyV("TOP")

    -- Settings
    Label("Places for {loc}  (Zone = text, comma separated; other zones use the zone name)", 4, -200)
    local places = SettingBox("places", 300)
    places:SetPoint("TOPLEFT", 10, -214)
    places:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -214)

    local chText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    chText:SetPoint("TOPLEFT", 4, -248)
    chText:SetText("Post in channel")
    local channel = SettingBox("adChannel", 120)
    channel:SetPoint("LEFT", chText, "RIGHT", 10, 0)
    local chHint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    chHint:SetPoint("LEFT", channel, "RIGHT", 8, 0)
    chHint:SetText("blank = Trade; or a name/number, e.g. World or 4")

    local intText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    intText:SetPoint("TOPLEFT", 4, -274)
    intText:SetText("Ready again after")
    local interval = SettingBox("adInterval", 34, true)
    interval:SetPoint("LEFT", intText, "RIGHT", 10, 0)
    local minText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    minText:SetPoint("LEFT", interval, "RIGHT", 4, 0)
    minText:SetText("min (Shift-click posts early).   List at most")
    local maxBox = SettingBox("adMax", 34, true)
    maxBox:SetPoint("LEFT", minText, "RIGHT", 8, 0)
    local maxText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    maxText:SetPoint("LEFT", maxBox, "RIGHT", 4, 0)
    maxText:SetText("enchants")

    local sound = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    sound:SetSize(22, 22)
    sound:SetPoint("TOPLEFT", 2, -292)
    sound.label = sound:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sound.label:SetPoint("LEFT", sound, "RIGHT", 2, 0)
    sound.label:SetText("Sound when I can post my ad again (while working)")
    sound:SetScript("OnClick", function(self) S().adSound = self:GetChecked() and true or false end)
    ns.Skin.Check(sound)

    local yell = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    yell:SetSize(22, 22)
    yell:SetPoint("TOPLEFT", 2, -312)
    yell.label = yell:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    yell.label:SetPoint("LEFT", yell, "RIGHT", 2, 0)
    yell.label:SetText("Also /yell it (players around you) with each Post ad")
    yell:SetScript("OnClick", function(self) S().adYell = self:GetChecked() and true or false end)
    ns.Skin.Check(yell)

    -- Enchant picker
    local pickLabel = Label("Enchants the ad lists, best first (tick / untick to choose)", 4, -342)
    pickLabel:SetPoint("TOPRIGHT", f, "TOPRIGHT", -150, -342)
    f.pickEmpty = Label("", 10, -362, "GameFontDisableSmall")
    f.picks = {}
    local PICK_TOP = -362

    -- Other known enchants (not on the popular list) stay hidden until asked
    -- for: an enchanter knows dozens of low-level ones.
    f.showAll = false
    f.allBtn = Button("Show all", 136, function()
        f.showAll = not f.showAll
        f.Refresh()
    end, "Show every enchant this character knows, including rare ones like "
        .. "Spellblasting. Tick one to add it to your ad; ticked ones go first.")
    f.allBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -338)

    local function Pick(i)
        local cb = f.picks[i]
        if cb then return cb end
        cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        cb:SetSize(20, 20)
        cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        cb:SetScript("OnClick", ns.Safe(function(self)
            local e, on = self.entry, self:GetChecked() and true or false
            if e.extra then
                Included()[e.label] = on or nil
            else
                Excluded()[e.label] = (not on) or nil
            end
            f.Refresh()
        end))
        ns.Skin.Check(cb)
        f.picks[i] = cb
        return cb
    end

    -- Live bits; boxes are only reloaded when you aren't typing in them.
    function f.Refresh()
        if not ad:HasFocus() then
            local text = S().ad or ""
            if ad:GetText() ~= text then ad:SetText(text) end
        end
        for _, eb in ipairs(f.boxes) do
            if not eb:HasFocus() then eb:SetText(eb.Get()) end
        end
        sound:SetChecked(S().adSound and true or false)
        yell:SetChecked(S().adYell and true or false)
        f.preview:SetText(ns.AdPreview())

        local all, list, hidden, demand = RankedAll(), {}, 0, Demand()
        for _, e in ipairs(all) do
            if not e.extra or InAd(e) or f.showAll then
                list[#list + 1] = e
            else
                hidden = hidden + 1
            end
        end
        if f.showAll then
            f.allBtn:SetText("Popular only")
            f.allBtn:Show()
        else
            f.allBtn:SetText("Show all (" .. hidden .. " more)")
            f.allBtn:SetShown(hidden > 0)
        end
        local cols = f:GetWidth() >= 440 and 2 or 1
        local colW = (f:GetWidth() - 20) / cols
        for i, e in ipairs(list) do
            local cb = Pick(i)
            local row, col = math.floor((i - 1) / cols), (i - 1) % cols
            cb:ClearAllPoints()
            cb:SetPoint("TOPLEFT", 8 + col * colW, PICK_TOP - row * PICK_ROW)
            cb.entry = e
            cb:SetChecked(InAd(e))
            local asked = tonumber(demand[e.label]) or 0
            cb.label:SetText((e.extra and "|cffa335ee" .. e.label .. "|r" or e.label)
                .. (asked > 0 and ("  |cff888888asked " .. asked .. "x|r") or ""))
            cb:Show()
        end
        for i = #list + 1, #f.picks do f.picks[i]:Hide() end
        if #list == 0 then
            f.pickEmpty:SetText("Open your Enchanting window once so your enchants show here.")
            f.pickEmpty:Show()
        else
            f.pickEmpty:Hide()
        end
        local rows = math.ceil(#list / cols)
        f:SetHeight(-PICK_TOP + math.max(rows, 1) * PICK_ROW + 12)
    end
    f:SetScript("OnShow", ns.Safe(function() f.Refresh() end))
    ns.Skin.Fonts(f, 0)
    return scroll, f
end

---------------------------------------------------------------------------
-- Preview and /poogey debug
---------------------------------------------------------------------------
function ns.AdPreview()
    local known, catalogued = 0, 0
    for name in pairs(KnownEnchants()) do
        known = known + 1
        if byName[name] then catalogued = catalogued + 1 end
    end
    local lines = {}
    if known == 0 then
        lines[1] = "|cffffd100Open your Enchanting window once|r so {enchants} can list what you know."
    else
        lines[1] = string.format("%d enchants known, %d of them popular ones the ad can list.", known, catalogued)
    end
    local msg, labelsOrErr = BuildAd()
    if msg then
        lines[2] = string.format("Preview (%d/%d): |cffffffff%s|r", #msg, MAX_LEN, msg)
    else
        lines[2] = "|cffff4040" .. labelsOrErr .. "|r"
    end
    -- Hotkey first: the preview may be cut off at the bottom of its space.
    local key = ns.AdHotkey()
    local hotkey = key and ("Hotkey: |cffffd100" .. key .. "|r")
        or "Hotkey: none yet (Esc > Key Bindings > AddOns > Poogey Tools)"
    return lines[1] .. "  " .. hotkey .. "\n" .. lines[2]
end

function ns.AdDebugInfo()
    local id, nameOrWhy, how = AdChannel()
    local channel = id and ("/" .. id .. " " .. nameOrWhy .. " (by " .. how .. ")") or ("no channel: " .. nameOrWhy)
    local known, catalogued, unmatched = 0, 0, {}
    for n in pairs(KnownEnchants()) do
        known = known + 1
        if byName[n] then catalogued = catalogued + 1 else table.insert(unmatched, (n:gsub("^Enchant ", ""))) end
    end
    table.sort(unmatched)
    local extra = #unmatched > 0 and ("; not in list: " .. table.concat(unmatched, ", ", 1, math.min(#unmatched, 8))
        .. (#unmatched > 8 and ", ..." or "")) or ""
    return string.format("%s; zone '%s' -> '%s'; %d enchants known, %d catalogued%s",
        channel, Zone(), Location(), known, catalogued, extra)
end

---------------------------------------------------------------------------
-- Key bindings (Bindings.xml): Esc > Key Bindings > AddOns > Poogey Tools.
-- Blizzard reads these globals for the names shown there.
---------------------------------------------------------------------------
BINDING_HEADER_POOGEYTOOLS = "Poogey Tools"
BINDING_NAME_POOGEYTOOLS_POSTAD = "Post trade ad"
BINDING_NAME_POOGEYTOOLS_POSTAD_NOW = "Post trade ad now (even if the timer isn't up)"

-- "F5" / "Shift-F5" for the Post ad binding (or the "now" one, if that's
-- the only one set), or nil if neither is bound.
function ns.AdHotkey()
    if not GetBindingKey then return nil end
    local key, suffix = GetBindingKey("POOGEYTOOLS_POSTAD"), ""
    if not key then
        key, suffix = GetBindingKey("POOGEYTOOLS_POSTAD_NOW"), " (now)"
    end
    if not key then return nil end
    return (GetBindingText and GetBindingText(key) or key) .. suffix
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
ns.AddCommand("ad", "[now] post your trade ad (now: even if the timer isn't up)", function(arg)
    ns.TradePostAd((arg or ""):lower() == "now")
end)

ns.AddCommand("adforget", "forget this character's known enchants and its Recipes checklist (reopen Enchanting to re-read)", function()
    local c = ns.CurrentChar()
    c.enchants, c.enchCrafts, c.enchSkill = nil, nil, nil   -- enchCrafts/enchSkill: Recipes view
    if ns.RefreshRecipeBookPanel then ns.RefreshRecipeBookPanel(true) end
    ns.Print("forgot this character's enchants. Open your Enchanting window to read them again.")
    Changed()
end)
