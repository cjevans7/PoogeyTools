-- PoogeyTools: Leveling
-- The Leveling view (Characters tab): the cheapest recipes to craft to raise
-- a profession from where you are to 300, and what to buy for them.
--
-- How a route is found: every recipe's mats are priced once (ns.MatEach in
-- TradeMats.lua: Auctionator, or a vendor). Then, skill point by skill
-- point, the cheapest way to have got there is kept, counting what learning
-- a recipe costs and a little for every change of recipe, so the list stays
-- short. A craft always gives a point until the recipe turns yellow, then
-- less and less often until it's grey (a straight line, so crafts are
-- "about"). Mats the profession makes itself (bolts, bars) are crafted when
-- that's cheaper, and the points those crafts give count too.
--
-- A route stays as it is until you press New route, so it doesn't change
-- under you after you've bought mats. Saved per character, optional:
--   c.levelRoute = { [skill line id] = { from = skill, at = time(),
--       steps = { { id = recipe spell id or 0, to = skill }, ... },
--       craft = { [item id] = true } } }     mats to craft, not buy
-- (id 0 = nothing with a price raises you there.) It isn't synced.
-- Settings: levelProf = skill line id shown last, levelAll = true for the
-- whole route in the shopping list (nil = the next step).
-- The recipes themselves are plain data in LevelData.lua.

local _, ns = ...
local api = ns.API

local MAX_SKILL = 300
local SWITCH = 1000          -- copper: how much cheaper a change of recipe must be
local TRIP = 20000           -- copper: the same for going to a recipe vendor
local GAP = 1e12             -- a skill point nothing with a price gives
local FORMULA_DAYS = 3       -- a recipe's auction price older than this isn't trusted
local ROW_H = ns.Skin.ROW_H

local PROFS = { 171, 164, 185, 333, 202, 129, 165, 197 }
-- A spell with the profession's name, for the game's own word for it.
local PROF_SPELL = { [171] = 2259, [164] = 2018, [185] = 2550, [333] = 7411, [202] = 4036, [129] = 3273,
    [165] = 2108, [197] = 3908 }
local PROF_NAME = { [171] = "Alchemy", [164] = "Blacksmithing", [185] = "Cooking", [333] = "Enchanting", [202] = "Engineering",
    [129] = "First Aid", [165] = "Leatherworking", [197] = "Tailoring" }
local RODS = { 6218, 6339, 11130, 11145, 16207 }   -- copper, silver, golden, truesilver, arcanite
local RANKS = { { 75, "Journeyman" }, { 150, "Expert" }, { 225, "Artisan" } }

local priceVer, knownVer, nameVer = 0, 0, 0   -- go up when prices, known recipes or item names change

---------------------------------------------------------------------------
-- The recipes
---------------------------------------------------------------------------
local books = {}   -- [skill line id] = { list = { recipe, ... }, byID = {}, makes = { [item id] = { recipe, ... } } }

local function Book(prof)
    if books[prof] then return books[prof] end
    local b = { list = {}, byID = {}, makes = {} }
    for _, line in ipairs(ns.LEVEL_DATA and ns.LEVEL_DATA[prof] or {}) do
        for rec in line:gmatch("[^;]+") do
            local id, learn, yellow, grey, src, fee, item, out, n, mats, rod =
                rec:match("^(%d+),(%d+),(%d+),(%d+),(%a),(%d+),(%d+),(%d+),(%d+),([%dx+]+),(%d+)$")
            if id then
                local r = { id = tonumber(id), learn = tonumber(learn), yellow = tonumber(yellow), grey = tonumber(grey),
                    src = src, fee = tonumber(fee), item = tonumber(item), out = tonumber(out), n = tonumber(n),
                    rod = tonumber(rod), mats = {} }
                for mat, count in mats:gmatch("(%d+)x(%d+)") do
                    r.mats[#r.mats + 1] = { tonumber(mat), tonumber(count) }
                end
                b.list[#b.list + 1] = r
                b.byID[r.id] = r
                if r.out > 0 then
                    b.makes[r.out] = b.makes[r.out] or {}
                    table.insert(b.makes[r.out], r)
                end
            end
        end
    end
    books[prof] = b
    return b
end

-- How likely one craft gives a point.
local function Chance(r, skill)
    if skill < r.learn or skill >= r.grey then return 0 end
    if skill < r.yellow then return 1 end
    return (r.grey - skill) / (r.grey - r.yellow)
end

---------------------------------------------------------------------------
-- Finding a route
---------------------------------------------------------------------------
-- What the route needs to know, so it can be worked out without the game:
--   each(item id)   copper for one, or nil     known(recipe)  true/false
--   learn(recipe)   copper to learn it and extra copper for the bother, or nil: can't
--   skipped(recipe) true when you said you can't get it (optional)
--   craft           nil, or the saved { [item id] = true } to stick to
local function Costing(prof, level, env)
    local book = Book(prof)
    local units, busy = {}, {}
    local C = { craft = {} }

    -- The cheapest way to get one of an item: copper, and the recipe that
    -- makes it when crafting it is (or was) cheaper.
    function C.Unit(id)
        local u = units[id]
        if u then return u[1], u[2] end
        if busy[id] then return nil end   -- made from itself, in the end
        busy[id] = true
        local cost, by = env.each(id), nil
        for _, r in ipairs(book.makes[id] or {}) do
            local wanted = env.craft == nil or env.craft[id]
            if wanted and r.learn <= level and not (env.skipped and env.skipped(r)) and (env.known(r) or r.src == "T" or r.src == "A") then
                local c = C.Craft(r)
                if c and (not cost or c / r.n < cost or (env.craft and not by)) then cost, by = c / r.n, r end
            end
        end
        busy[id] = nil
        units[id] = { cost, by }
        if by then C.craft[id] = true end
        return cost, by
    end

    -- Mats for one craft, in copper, or nil when one has no price.
    function C.Craft(r)
        local sum = 0
        for _, m in ipairs(r.mats) do
            local c = C.Unit(m[1])
            if not c then return nil end
            sum = sum + c * m[2]
        end
        return sum
    end

    -- Adds the crafts of its own mats one craft of r needs: { [recipe] = n }.
    function C.Subs(r, n, into, depth)
        depth = depth or 0
        for _, m in ipairs(r.mats) do
            local _, by = C.Unit(m[1])
            if by and by ~= r and depth < 5 then
                local k = n * m[2] / by.n
                into[by] = (into[by] or 0) + k
                C.Subs(by, k, into, depth + 1)
            end
        end
        return into
    end

    -- Points one craft gives on average at a skill, its own mats' crafts included.
    function C.Points(r, subs, skill)
        local p = Chance(r, skill)
        if p <= 0 then return 0 end
        for by, k in pairs(subs) do p = p + k * Chance(by, skill) end
        return p
    end
    return C
end

-- `now`: your real skill, when the route starts later than that.
local function FindRoute(prof, from, env, now)
    local usable = {}
    -- Priced as you'd craft it: at the skill you have, or learn it at.
    for _, r in ipairs(Book(prof).list) do
        local known = env.known(r)
        local fee, bother = 0, 0
        if not known then fee, bother = env.learn(r) end
        if env.skipped and env.skipped(r) then fee = nil end
        if fee and r.grey > from then
            local C = env.costing(math.max(now or from, r.learn))
            local cost = C.Craft(r)
            if cost then
                local subs = C.Subs(r, 1, {})
                for by in pairs(subs) do
                    if not env.known(by) then fee = fee + by.fee end
                end
                usable[#usable + 1] = { r = r, C = C, cost = cost, subs = subs, start = fee + (bother or 0) + SWITCH }
            end
        end
    end
    -- best[s] = cheapest to reach s; by[s] = with which recipe, crafting it since start[s].
    local best, by, start = { [from] = 0 }, {}, {}
    local run, since = {}, {}
    for s = from, MAX_SKILL - 1 do
        local nextBest, nextBy, nextStart = best[s] + GAP, nil, s
        for i, u in ipairs(usable) do
            local p = u.C.Points(u.r, u.subs, s)
            if p > 0 then
                local fresh = best[s] + u.start
                if not run[i] or fresh < run[i] then run[i], since[i] = fresh, s end
                run[i] = run[i] + u.cost / p
                if run[i] < nextBest then nextBest, nextBy, nextStart = run[i], u, since[i] end
            else
                run[i] = nil
            end
        end
        best[s + 1], by[s + 1], start[s + 1] = nextBest, nextBy, nextStart
    end
    -- Walk back from the end.
    local steps, craft, s = {}, {}, MAX_SKILL
    while s > from do
        local u = by[s]
        local first = steps[1]
        if not u and first and first.id == 0 then
            s = start[s]   -- one long gap, not many of one point
        else
            table.insert(steps, 1, { id = u and u.r.id or 0, to = s })
            if u then
                for sub in pairs(u.subs) do craft[sub.out] = true end
            end
            s = start[s]
        end
    end
    return { from = from, steps = steps, craft = craft }
end

-- The route from a skill on, with today's prices: a list of
--   { r = recipe or nil (gap), from =, to =, crafts =, cost = copper or nil }
-- and the total of what has a price. Learning costs are in `cost`.
local function Walk(prof, route, skill, env)
    local out, total, at = {}, 0, skill
    local paid = {}
    local function Learn(r)
        if paid[r] or env.known(r) then return 0 end
        paid[r] = true
        return (env.learn(r)) or r.fee
    end
    for _, st in ipairs(route.steps) do
        if st.to > at then
            local r = Book(prof).byID[st.id]
            local e = { r = r, from = at, to = st.to }
            if r then
                local C = env.costing(math.max(skill, r.learn))
                local subs, crafts = C.Subs(r, 1, {}), 0
                for s = at, st.to - 1 do
                    local p = C.Points(r, subs, s)
                    if p > 0 then crafts = crafts + 1 / p end
                end
                e.crafts = math.max(1, math.ceil(crafts - 0.001))
                local each = C.Craft(r)
                if each then
                    e.fee = Learn(r)
                    for by in pairs(subs) do e.fee = e.fee + Learn(by) end
                    e.cost = each * e.crafts + e.fee
                    total = total + e.cost
                end
            end
            out[#out + 1] = e
            at = st.to
        end
    end
    return out, total
end

-- What a list of steps needs: rows in the order they turn up,
--   { id =, need =, have =, buy =, cost = copper or nil, vendor = true, make = crafts or nil }
-- `own(item id)` = how many you have. Rows with `make` are crafted by you first.
local function Shopping(steps, skill, env, own)
    local left, rows, byItem = {}, {}, {}
    local function Left(id)
        if left[id] == nil then left[id] = own(id) end
        return left[id]
    end
    local function Row(id, make)
        local row = byItem[id]
        if not row then
            row = { id = id, need = 0, have = own(id), buy = 0 }
            byItem[id] = row
            rows[#rows + 1] = row
        end
        if make then row.make = (row.make or 0) + make end
        return row
    end
    local function Take(C, id, n, depth)
        local row = Row(id)
        row.need = row.need + n
        local use = math.min(Left(id), n)
        left[id] = left[id] - use
        n = n - use
        if n <= 0 then return end
        local _, by = C.Unit(id)
        if by and depth < 6 then
            local crafts = math.ceil(n / by.n)
            Row(id, crafts)
            left[id] = left[id] + crafts * by.n - n
            for _, m in ipairs(by.mats) do Take(C, m[1], m[2] * crafts, depth + 1) end
        else
            row.buy = row.buy + n
        end
    end
    for _, e in ipairs(steps) do
        if e.r then
            local C = env.costing(math.max(skill, e.r.learn))
            for _, m in ipairs(e.r.mats) do Take(C, m[1], m[2] * e.crafts, 0) end
            if e.r.out > 0 then left[e.r.out] = Left(e.r.out) + e.crafts * e.r.n end
        end
    end
    local total = 0
    for _, row in ipairs(rows) do
        if row.buy > 0 then
            local each, from = env.each(row.id)
            row.cost, row.vendor = each and each * row.buy, from == "vendor"
            total = total + (row.cost or 0)
        end
    end
    -- What to craft first, then what to buy (dearest first), then what you have.
    local function Group(r) return r.make and 1 or (r.buy > 0 and 2 or 3) end
    for i, row in ipairs(rows) do row.i = i end
    table.sort(rows, function(a, b)
        if Group(a) ~= Group(b) then return Group(a) < Group(b) end
        if a.make then return a.i > b.i end   -- the deepest one first
        if (a.cost or 0) ~= (b.cost or 0) then return (a.cost or 0) > (b.cost or 0) end
        return a.i < b.i
    end)
    return rows, total
end

---------------------------------------------------------------------------
-- What the game says: prices, known recipes, skill
---------------------------------------------------------------------------
local eachCache, eachVer = {}, nil
local function Each(id)
    if eachVer ~= priceVer then wipe(eachCache); eachVer = priceVer end
    local e = eachCache[id]
    if not e then
        e = {}
        if ns.MatEach then e[1], e[2], e[3] = ns.MatEach(id) end
        eachCache[id] = e
    end
    return e[1], e[2], e[3]
end

local seenKnown = {}   -- [spell id] = true: recipes read from a profession window this session
local function Known(r)
    return seenKnown[r.id] == true or api.KnowsRecipe(r.id) == true
end

-- What learning a recipe costs, and how much bother it is; nil = can't (yet).
local function LearnCost(r)
    if r.src == "A" then return 0, 0 end
    if r.src == "T" then return r.fee, 0 end
    if r.src == "Q" then return 0, TRIP end
    if r.item > 0 then
        local each, from, days = Each(r.item)
        if each and from == "auc" and days and days <= FORMULA_DAYS and not (r.src == "V" and r.fee + TRIP < each) then
            return each, 0, true
        end
    end
    if r.src == "V" then return r.fee, TRIP end
    return nil
end

-- Recipes you said you can't get, per character and profession:
-- c.levelSkip = { [skill line] = { [recipe spell id] = true } }.
local function Skips(prof, create)
    local c = ns.CurrentChar()
    if type(c.levelSkip) ~= "table" then
        if not create then return nil end
        c.levelSkip = {}
    end
    local t = c.levelSkip[prof]
    if type(t) ~= "table" then
        if not create then return nil end
        t = {}
        c.levelSkip[prof] = t
    end
    return t
end

-- The ones that still count: learning a recipe after all brings it back.
local function SkippedList(prof)
    local t, out = Skips(prof), {}
    if t then
        for _, r in ipairs(Book(prof).list) do
            if t[r.id] and not Known(r) then out[#out + 1] = r end
        end
    end
    return out
end

-- `has`: the character has this profession, so its skipped recipes count.
local function Env(prof, craft, has)
    local env = { each = Each, known = Known, learn = LearnCost, craft = craft }
    local skips = has and Skips(prof) or nil
    function env.skipped(r) return skips ~= nil and skips[r.id] == true and not Known(r) end
    local made, levels = {}, {}
    -- One price list per skill at which a mat's own recipe can be learned.
    function env.costing(level)
        if levels[level] then return levels[level] end
        local at = 0
        for _, r in ipairs(Book(prof).list) do
            if r.learn <= level and r.learn > at then at = r.learn end
        end
        made[at] = made[at] or Costing(prof, at, env)
        levels[level] = made[at]
        return made[at]
    end
    return env
end

-- For testing outside the game.
ns.LevelingCore = { Book = Book, FindRoute = FindRoute, Walk = Walk, Shopping = Shopping, Costing = Costing }

local function Routes(create)
    local c = ns.CurrentChar()
    if type(c.levelRoute) ~= "table" then
        if not create then return nil end
        c.levelRoute = {}
    end
    return c.levelRoute
end

-- The saved route, if it's whole and still covers this skill.
local function SavedRoute(prof, skill)
    local all = Routes()
    local t = all and all[prof]
    if type(t) ~= "table" or type(t.steps) ~= "table" or type(t.from) ~= "number" or skill < t.from then return nil end
    local last = 0
    for _, st in ipairs(t.steps) do
        if type(st) ~= "table" or type(st.id) ~= "number" or type(st.to) ~= "number" or st.to <= last then return nil end
        if st.id ~= 0 and not Book(prof).byID[st.id] then return nil end
        last = st.to
    end
    if last ~= MAX_SKILL then return nil end
    if type(t.craft) ~= "table" then t.craft = {} end
    return t
end

-- Routes for professions this character doesn't have (as far as the game
-- says): only to look at, never saved, so they can't replace a real one.
local looking = {}

local function NewRoute(prof, skill, has, now)
    local t = FindRoute(prof, skill, Env(prof, nil, has), now)
    t.at = time()
    if has then Routes(true)[prof] = t else looking[prof] = t end
    return t
end

-- Leaves a recipe out and works out the rest again from the first step that
-- used it. The steps before it stay, so mats bought for them stay useful.
local function SkipRecipe(prof, skill, r)
    local old = SavedRoute(prof, skill)
    -- A step's mats in copper, and the recipes that make some of them.
    local function Price(env, st)
        local b = Book(prof).byID[st.id]
        if not b then return nil end
        local C = env.costing(math.max(skill, b.learn))
        return C.Craft(b), C.Subs(b, 1, {})
    end
    local steps, before = old and old.steps or {}, {}
    local env = Env(prof, old and old.craft, true)
    for i, st in ipairs(steps) do before[i] = Price(env, st) end
    Skips(prof, true)[r.id] = true
    knownVer = knownVer + 1
    env = Env(prof, old and old.craft, true)
    local keep, craft, at = {}, {}, skill
    for i, st in ipairs(steps) do
        local cost, subs = Price(env, st)
        -- Steps you've passed stay as they are. One ahead goes when it's this
        -- recipe, or when only this recipe could make one of its mats.
        if st.to > skill and (st.id == r.id or (before[i] and not cost)) then break end
        keep[#keep + 1] = st
        for by in pairs(st.to > skill and subs or {}) do craft[by.out] = true end
        at = math.max(at, st.to)
    end
    if at >= MAX_SKILL then return end
    local t = NewRoute(prof, at, true, skill)
    t.from = old and old.from or at
    if #keep > 0 and t.steps[1] and t.steps[1].id == keep[#keep].id then keep[#keep] = nil end   -- one line, not two
    for i = #keep, 1, -1 do table.insert(t.steps, 1, keep[i]) end
    for id in pairs(craft) do t.craft[id] = true end
end

local function ProfName(prof) return api.SpellName(PROF_SPELL[prof]) or PROF_NAME[prof] end

-- The profession shown: the last one picked, if this character has it (or
-- it was picked just now), else its first.
local pickedNow
local function Shown(skills)
    if pickedNow then return pickedNow end
    local last = ns.db.settings.levelProf
    if PROF_NAME[last] and skills[last] then return last end
    for _, p in ipairs(PROFS) do
        if skills[p] and skills[p][1] < MAX_SKILL then return p end
    end
    for _, p in ipairs(PROFS) do
        if skills[p] then return p end
    end
    return 333
end

---------------------------------------------------------------------------
-- When something changes
---------------------------------------------------------------------------
local function ReadWindow()
    -- Someone else's profession, opened from a link: not your recipes.
    if ns.OthersTradeSkill and ns.OthersTradeSkill() then return end
    local ok, list = pcall(api.TradeSkillRecipes)
    if not ok or type(list) ~= "table" then return end
    for _, e in ipairs(list) do
        if type(e.spellID) == "number" and not seenKnown[e.spellID] then
            seenKnown[e.spellID] = true
            knownVer = knownVer + 1
        end
    end
end
ns.On("TRADE_SKILL_SHOW", function() C_Timer.After(0.5, ns.Safe(ReadWindow)) end)
for _, ev in ipairs({ "NEW_RECIPE_LEARNED", "LEARNED_SPELL_IN_TAB", "SPELLS_CHANGED" }) do
    ns.On(ev, function() knownVer = knownVer + 1 end)
end
ns.On("GET_ITEM_INFO_RECEIVED", function() nameVer = nameVer + 1 end)

-- A scan reports many times while it saves: wait until it's quiet.
local gen = 0
local function PricesChanged()
    gen = gen + 1
    local mine = gen
    C_Timer.After(3, ns.Safe(function()
        if mine == gen then priceVer = priceVer + 1 end
    end))
end
ns.On("PLAYER_LOGIN", function()
    if ns.OnAHPrices then ns.OnAHPrices(ns.Safe(PricesChanged)) end
end)
ns.On("AUCTION_HOUSE_CLOSED", PricesChanged)

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local panel
local drawnSig
local data = {}   -- what's drawn: prof, name, skill, cap, rows, all, shop, ...

local function Money(c)
    c = math.floor((tonumber(c) or 0) + 0.5)
    local g, s = math.floor(c / 10000), math.floor((c % 10000) / 100)
    if g >= 100 then return g .. "|cffffd100g|r" end
    if g > 0 then return g .. "|cffffd100g|r" .. (s > 0 and (" " .. s .. "|cffc0c0c0s|r") or "") end
    if s > 0 then return s .. "|cffc0c0c0s|r" end
    return c .. "|cffb87333c|r"
end

local function ItemText(id)
    local i = ns.BankItemInfo and ns.BankItemInfo(id) or {}
    local c = i.q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[i.q]
    local hex = type(c) == "table" and type(c.hex) == "string" and c.hex or "|cffffffff"
    return i.name and (hex .. i.name .. "|r") or "|cff888888loading...|r", i.icon, i.name, i.link
end

local function Text(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    ns.Skin.Font(fs)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function Tip(f, src)
    f:EnableMouse(true)
    f:SetScript("OnEnter", function(self)
        local l = src
        if type(src) == "function" then l = src(self) end
        if type(l) ~= "table" then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(l[1], 1, 0.82, 0)
        for n = 2, #l do GameTooltip:AddLine(l[n], 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- How many of an item this character has, bags and bank.
local function Own(id)
    local e = ns.InvOf and ns.InvOf(ns.CharKey())
    if type(e) ~= "table" then return 0 end
    return (type(e.bags) == "table" and tonumber(e.bags[id]) or 0) + (type(e.bank) == "table" and tonumber(e.bank[id]) or 0)
end

-- The rod an enchant needs that you don't have (a better one does too).
local function MissingRod(r)
    if r.rod == 0 then return nil end
    for i = r.rod, #RODS do
        if Own(RODS[i]) > 0 then return nil end
    end
    return RODS[r.rod]
end

-- Where a recipe you don't know comes from: a short tag, and a sentence.
local function LearnText(r)
    if Known(r) or r.src == "A" then return nil end
    local cost, _, auction = LearnCost(r)
    if auction then
        return "|cff66bbffAH|r", "You don't know it yet. Its recipe was on the auction house for " .. Money(cost)
            .. " (your last Auctionator scan). Check it's still there before you buy the mats."
    end
    if r.src == "T" then
        return "|cffffd100Trainer|r", "You don't know it yet. A trainer teaches it from skill " .. r.learn .. " for about " .. Money(r.fee) .. "."
    end
    if r.src == "V" then
        return "|cffff8040Vendor|r", "You don't know it yet. A vendor sells the recipe for about " .. Money(r.fee)
            .. ". Some have only one at a time, and some sell to one faction. Look the recipe up on Wowhead to see who."
    end
    if r.src == "Q" then
        return "|cffff8040?|r", "You don't know it yet, and where it's taught isn't in the addon's list. Ask a trainer, or look it up on Wowhead."
    end
    return "|cffff8040Not known|r", "You don't know it yet, and there's no fresh auction price for its recipe. Press New route for one without it."
end

local function StepEnter(self)
    local e = self.data
    if not e then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if e.rank then
        GameTooltip:AddLine("Train " .. e.rank[2], 1, 0.82, 0)
        GameTooltip:AddLine("Your skill stops at " .. e.rank[1] .. " until you learn the next rank from a trainer (or its book).", 1, 1, 1, true)
        GameTooltip:Show()
        return
    end
    if e.skipped then
        GameTooltip:AddLine("Skipped recipes", 1, 0.82, 0)
        for _, r in ipairs(e.skipped) do GameTooltip:AddLine(api.SpellName(r.id) or "?", 1, 1, 1) end
        GameTooltip:AddLine("Click to choose one to use again. That works out a new route from your skill now. A recipe you learn counts again by itself.", 0.5, 0.5, 0.5, true)
        GameTooltip:Show()
        return
    end
    if not e.r then
        GameTooltip:AddLine("Nothing with a price", 1, 0.82, 0)
        GameTooltip:AddLine("No recipe you can get has a price for all its mats here. Do a full Auctionator scan at the auction house, then press New route.", 1, 1, 1, true)
        if data.skips and #data.skips > 0 then
            GameTooltip:AddLine("You skipped some recipes. Bringing one back (last line of this list) may fill it.", 1, 1, 1, true)
        end
        GameTooltip:Show()
        return
    end
    local r = e.r
    if not pcall(GameTooltip.SetHyperlink, GameTooltip, "spell:" .. r.id) then
        GameTooltip:AddLine(api.SpellName(r.id) or "?", 1, 0.82, 0)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("From " .. e.from .. " to " .. e.to .. ": about " .. e.crafts .. " crafts", 1, 0.82, 0)
    if data.C then
        for _, m in ipairs(r.mats) do
            local each, by = data.C(r).Unit(m[1])
            GameTooltip:AddDoubleLine(m[2] .. " x " .. ItemText(m[1]), each and (Money(each) .. " each" .. (by and ", crafted" or "")) or "no price",
                1, 1, 1, 0.8, 0.8, 0.8)
        end
    end
    local p = math.floor(Chance(r, e.from) * 100 + 0.5)
    local q = math.floor(Chance(r, e.to - 1) * 100 + 0.5)
    GameTooltip:AddLine("Chance of a point: about " .. p .. "%" .. (q ~= p and (", down to " .. q .. "% at the end") or "")
        .. ". With bad luck you need a few more.", 1, 1, 1, true)
    if e.cost then
        GameTooltip:AddLine("Cost: about " .. Money(e.cost) .. (e.fee and e.fee > 0 and (", with " .. Money(e.fee) .. " to learn it") or "")
            .. ". What you could sell the results for isn't counted.", 1, 1, 1, true)
    else
        GameTooltip:AddLine("One of its mats has no price now.", 1, 0.5, 0.25, true)
    end
    local _, long = LearnText(r)
    if long then GameTooltip:AddLine(long, 1, 1, 1, true) end
    local rod = MissingRod(r)
    if rod then GameTooltip:AddLine("Needs a " .. ItemText(rod) .. " (or a better rod). You don't have one in your bags or bank.", 1, 0.5, 0.25, true) end
    GameTooltip:Show()
end

local function ShopEnter(self)
    local row = self.data
    if not row then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    if not pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. row.id) then GameTooltip:AddLine((ItemText(row.id))) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Need " .. row.need .. ", you have " .. row.have .. " in bags and bank.", 1, 1, 1, true)
    if row.make then
        GameTooltip:AddLine("Craft it " .. row.make .. " times first: that's cheaper than buying it. Its mats are on this list.", 0.4, 0.73, 1, true)
    elseif row.buy > 0 then
        GameTooltip:AddLine("Buy " .. row.buy .. (row.cost and (" for about " .. Money(row.cost) .. (row.vendor and ", from a vendor" or "")) or ". No price seen") .. ".",
            1, 1, 1, true)
    end
    GameTooltip:AddLine("Shift-click: put its link in the chat box you're typing in.", 0.5, 0.5, 0.5, true)
    GameTooltip:Show()
end

local function MakeRow(list, rows, i, cells, enter)
    local row = CreateFrame("Button", nil, list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    row.now = row:CreateTexture(nil, "BACKGROUND")
    row.now:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.now:SetVertexColor(1, 0.82, 0.2, 0.12)
    row.now:SetAllPoints()
    row.now:Hide()
    row.hl = row:CreateTexture(nil, "BORDER")
    row.hl:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.hl:SetVertexColor(1, 1, 1, 0.06)
    row.hl:SetAllPoints()
    row.hl:Hide()
    row.cells = {}
    for c = 1, cells do row.cells[c] = Text(row) end
    row:SetScript("OnEnter", function(self) self.hl:Show(); enter(self) end)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
    ns.Skin.Fonts(row, 1)
    rows[i] = row
    return row
end

local function Place(fs, row, x, w, text, right)
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", row, "LEFT", x, 0)
    fs:SetWidth(math.max(1, w))
    fs:SetJustifyH(right and "RIGHT" or "LEFT")
    fs:SetText(text)
end

local function Rerouted()
    drawnSig = nil
    GameTooltip:Hide()
    ns.RefreshUI()
end

-- The X on a step you'd still have to learn, and the click on the
-- "Skipped" line at the end.
local lastSkip = 0
local function StepButtons(row)
    local x = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    x:SetSize(ROW_H, ROW_H)
    x:SetPoint("RIGHT", 0, 0)
    x:SetScript("OnClick", ns.Safe(function()
        local e = row.data
        -- The list moves under the mouse: a double click must not skip two.
        if not e or not e.r or not data.known or GetTime() - lastSkip < 0.6 then return end
        lastSkip = GetTime()
        SkipRecipe(data.prof, data.skill, e.r)
        Rerouted()
    end))
    Tip(x, function()
        local e = row.data
        if not e or not e.r then return nil end
        return { "Skip this recipe", "Can't get " .. (api.SpellName(e.r.id) or "it") .. "? This leaves it out and works out the rest of the route without it.",
            "Steps before it stay the same. To bring it back, click Skipped at the end of the list." }
    end)
    ns.Skin.Close(x)
    row.x = x
    row:SetScript("OnClick", ns.Safe(function(self)
        local e = self.data
        if not e or not e.skipped then return end
        local prof, choices = data.prof, {}
        if #e.skipped > 1 then choices[1] = { "All of them", 0 } end
        for _, r in ipairs(e.skipped) do choices[#choices + 1] = { api.SpellName(r.id) or "?", r.id } end
        ns.Skin.Choose(self, choices, function(id)
            local t = Skips(prof)
            if not t or data.prof ~= prof or not data.known then return end
            if id == 0 then wipe(t) else t[id] = nil end
            knownVer = knownVer + 1
            if data.skill < MAX_SKILL then NewRoute(prof, data.skill, true) end
            Rerouted()
        end)
    end))
end

-- Writes what's left to buy to an Auctionator shopping list (click only).
local function SendList()
    local a = _G["Auctionator"]
    local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
    if type(v1) ~= "table" or type(v1.CreateShoppingList) ~= "function" or type(v1.ConvertToSearchString) ~= "function" then
        ns.Print("the shopping list needs the Auctionator addon.")
        return
    end
    local terms, waiting = {}, 0
    for _, row in ipairs(data.shop or {}) do
        if row.buy > 0 and not row.vendor then
            local _, _, name = ItemText(row.id)
            if name then
                local ok, term = pcall(v1.ConvertToSearchString, "PoogeyTools", { searchString = name, isExact = true, quantity = row.buy })
                if ok and type(term) == "string" then terms[#terms + 1] = term end
            else
                waiting = waiting + 1
            end
        end
    end
    if waiting > 0 then
        ns.Print("some item names are still loading. Click again in a moment.")
    elseif #terms == 0 then
        ns.Print("nothing to buy at the auction house for this.")
    else
        local ok = pcall(v1.CreateShoppingList, "PoogeyTools", "Poogey Tools", terms)
        ns.Print(ok and ("Auctionator's shopping list \"Poogey Tools\" now has " .. #terms .. (#terms == 1 and " item." or " items."))
            or "Auctionator didn't take the list. Open its Shopping tab at the auction house once and try again.")
    end
end

local function Scroll(name)
    local scroll = CreateFrame("ScrollFrame", name, panel, "UIPanelScrollFrameTemplate")
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(1, 1)
    scroll:SetScrollChild(list)
    ns.Skin.Scroll(scroll)
    return scroll, list
end

local function Button(width, label, tip, click)
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(label)
    b:SetScript("OnClick", ns.Safe(click))
    Tip(b, tip)
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
    ns.Skin.Button(b)
    return b
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(panel)

    panel.pick = Button(170, "", { "Profession", "Choose which profession to level. The ones this character has come first, with their skill." }, function(self)
        local skills = api.ProfessionSkills() or {}
        local choices = {}
        for pass = 1, 2 do
            for _, p in ipairs(PROFS) do
                local k = skills[p]
                if (pass == 1) == (k ~= nil) then
                    choices[#choices + 1] = { k and (ProfName(p) .. "  " .. k[1]) or ("|cff888888" .. ProfName(p) .. "|r"), p, p == data.prof }
                end
            end
        end
        ns.Skin.Choose(self, choices, function(p)
            pickedNow = p
            ns.db.settings.levelProf = p
            ns.RefreshUI()
        end)
    end)
    panel.pick:SetPoint("TOPLEFT", 4, -4)
    ns.Skin.ChoiceButton(panel.pick)

    panel.fresh = Button(90, "New route", { "New route", "Works out the cheapest route again from your skill now, with your latest auction prices and the recipes you know. Recipes you skipped stay out.",
        "Your route never changes by itself, so mats you bought for it stay useful." }, function()
        if data.prof and data.skill < MAX_SKILL then
            NewRoute(data.prof, data.skill, data.known)
            drawnSig = nil
            if panel.left.SetVerticalScroll then panel.left:SetVerticalScroll(0) end
            ns.RefreshUI()
        end
    end)
    panel.fresh:SetPoint("TOPRIGHT", -4, -4)

    panel.sum = Text(panel, ns.Skin.HEAD_SMALL)
    panel.sum:SetPoint("LEFT", panel.pick, "RIGHT", 10, 0)
    panel.sum:SetPoint("RIGHT", panel.fresh, "LEFT", -8, 0)
    panel.hint = Text(panel)
    panel.hint:SetPoint("TOPLEFT", 6, -31)
    panel.hint:SetPoint("RIGHT", -6, 0)
    panel.hint:SetTextColor(0.6, 0.6, 0.6)

    panel.nextOnly = Button(80, "Next step", { "Next step", "The shopping list covers only the recipe you're on. Best for most professions: nothing is left over if your luck is good." }, function()
        ns.db.settings.levelAll = nil
        ns.RefreshUI()
    end)
    panel.whole = Button(90, "Whole route", { "Whole route", "The shopping list covers everything from your skill now to " .. MAX_SKILL .. "." }, function()
        ns.db.settings.levelAll = true
        ns.RefreshUI()
    end)
    panel.whole:SetPoint("TOPRIGHT", -4, -48)
    panel.nextOnly:SetPoint("RIGHT", panel.whole, "LEFT", -2, 0)

    panel.send = Button(150, "Auctionator list", { "Auctionator list", "Puts what's left to buy in an Auctionator shopping list called \"Poogey Tools\" (it replaces the one from last time).",
        "At the auction house, Auctionator starts searching for it right away. Vendor items aren't on it." }, SendList)
    panel.send:SetPoint("BOTTOMRIGHT", -4, 4)
    panel.shopSum = Text(panel)
    panel.shopSum:SetPoint("RIGHT", panel.send, "LEFT", -8, 0)

    panel.leftHead = Text(panel, ns.Skin.HEAD_SMALL)
    panel.leftHead:SetPoint("TOPLEFT", 6, -53)
    panel.leftHead:SetText("Craft")
    panel.rightHead = Text(panel, ns.Skin.HEAD_SMALL)
    panel.rightHead:SetText("Get")

    panel.left, panel.leftList = Scroll("PoogeyToolsLevelScroll")
    panel.right, panel.rightList = Scroll("PoogeyToolsLevelShopScroll")
    panel.steps, panel.shop = {}, {}
    panel.empty = Text(panel.leftList)
    panel.empty:SetPoint("TOPLEFT", 4, -4)
    if panel.empty.SetWordWrap then panel.empty:SetWordWrap(true) end
    return panel
end

function ns.CreateLevelingPanel(parent)
    return panel or Build(parent)
end

local freshKey, freshTotal, freshGap   -- what a new route would cost (and its points without a price), and what that was worked out from

-- Skill points in a list of steps with no recipe or no price.
local function GapPoints(steps)
    local n = 0
    for _, e in ipairs(steps) do
        if not e.cost then n = n + e.to - e.from end
    end
    return n
end

-- Works out everything that's drawn.
local function Update(prof, skill, cap)
    local route
    if data.known then route = SavedRoute(prof, skill) else route = looking[prof] end
    local env
    if skill >= MAX_SKILL then
        data.steps, data.total, data.better = {}, 0, nil
    else
        route = route or NewRoute(prof, skill, data.known)
        env = Env(prof, route.craft, data.known)
        data.steps, data.total = Walk(prof, route, skill, env)
        -- Would a new route be clearly cheaper? Only asked again when
        -- something it depends on has changed.
        local key = table.concat({ prof, skill, priceVer, knownVer }, "|")
        if key ~= freshKey then
            local free = Env(prof, nil, data.known)
            local steps, sum = Walk(prof, FindRoute(prof, skill, free), skill, free)
            freshKey, freshTotal, freshGap = key, sum, GapPoints(steps)
        end
        -- Only when it leaves no more points without a price: a gap adds
        -- nothing to the total, so it would look cheaper than it is.
        local total = freshTotal
        data.better = (freshGap <= GapPoints(data.steps) and data.total > total * 1.1 and data.total - total > 5000) and (data.total - total) or nil
    end
    data.C = env and function(r) return env.costing(math.max(skill, r.learn)) end or nil
    data.gap, data.noRecipe, data.days = false, false, nil
    for _, e in ipairs(data.steps) do
        if not e.r or not e.cost then data.gap = true end
        if not e.r then data.noRecipe = true end
        for _, m in ipairs(e.r and e.r.mats or {}) do
            local _, from, days = Each(m[1])
            if from == "auc" and days and days > (data.days or -1) then data.days = days end
        end
    end
    -- The rows: the steps, with the next ranks to train in between.
    data.rows = {}
    local n = 1
    for _, e in ipairs(data.steps) do
        while RANKS[n] and RANKS[n][1] < e.to do
            if RANKS[n][1] >= cap then data.rows[#data.rows + 1] = { rank = RANKS[n] } end
            n = n + 1
        end
        data.rows[#data.rows + 1] = e
    end
    data.skips = data.known and SkippedList(prof) or {}
    if #data.skips > 0 and skill < MAX_SKILL then data.rows[#data.rows + 1] = { skipped = data.skips } end
    local list = data.steps
    if not ns.db.settings.levelAll then list = { data.steps[1] } end
    data.shop, data.shopTotal = {}, 0
    if env then data.shop, data.shopTotal = Shopping(list, skill, env, Own) end
end

local function Hint(skills)
    if not (ns.HasAHPrices and ns.HasAHPrices()) then return "|cffff8040Prices need the Auctionator addon.|r" end
    if not skills then return "|cffff8040Your professions haven't loaded yet.|r" end
    if not data.known then return "This character doesn't have " .. data.name .. ". This is the route from 1." end
    if data.skill >= MAX_SKILL then return "" end
    if data.better then return "|cff40ff40A new route would be about " .. Money(data.better) .. " cheaper with today's prices.|r Press New route to switch." end
    if data.noRecipe and #data.skips > 0 then return "|cffff8040Part of the route has no recipe. Bring back a skipped one, or scan the auction house and press New route.|r" end
    if data.gap then return "|cffff8040Some mats have no price. Do a full Auctionator scan at the auction house, then press New route.|r" end
    if data.days and data.days >= 3 then return "|cffff8040Some prices are " .. data.days .. " days old. Scan the auction house, then press New route.|r" end
    local e = ns.InvOf and ns.InvOf(ns.CharKey())
    if not (type(e) == "table" and type(e.bank) == "table") then return "|cffff8040Open your bank once to count what's in it.|r" end
    return "Crafts are an average: with bad luck you need a few more. Prices are the cheapest ones from your last scan."
end

function ns.RefreshLevelingPanel()
    if not panel or not panel:IsShown() or not ns.db then return end
    local skills = api.ProfessionSkills()
    local prof = Shown(skills or {})
    local k = skills and skills[prof]
    local skill, cap = k and k[1] or 1, k and k[2] or 0
    local _, invVer = nil, 0
    if ns.InvOf then _, invVer = ns.InvOf(ns.CharKey()) end
    local wide = math.floor(panel:GetWidth() + 0.5)
    local sig = table.concat({ prof, skill, cap, tostring(k ~= nil), tostring(skills ~= nil), priceVer, knownVer, nameVer, invVer or 0, wide,
        tostring(ns.db.settings.levelAll) }, "|")
    if sig == drawnSig then return end
    drawnSig = sig

    data.prof, data.name, data.skill, data.known = prof, ProfName(prof), skill, k ~= nil
    -- Not before the game has told us the skill: it would save a route from 1.
    local ready = skills ~= nil and #Book(prof).list > 0
    if ready then
        Update(prof, skill, cap)
    else
        data.steps, data.rows, data.shop, data.total, data.shopTotal, data.better, data.gap, data.skips = {}, {}, {}, 0, 0, nil, false, {}
    end

    panel.pick:SetText(data.name)
    panel.sum:SetText(ready and (skill >= MAX_SKILL and (skill .. ": done!")
        or (skill .. " to " .. MAX_SKILL .. "   about " .. Money(data.total) .. (data.gap and " and what has no price" or ""))) or "")
    panel.hint:SetText(Hint(skills))
    panel.fresh:SetEnabled(ready and skill < MAX_SKILL)
    ns.Skin.SetSelected(panel.nextOnly, not ns.db.settings.levelAll)
    ns.Skin.SetSelected(panel.whole, ns.db.settings.levelAll == true)

    -- Left: the route. Right: the shopping list.
    local leftW = math.floor((wide - 12) * 0.56)
    panel.left:ClearAllPoints()
    panel.left:SetPoint("TOPLEFT", 4, -72)
    panel.left:SetPoint("BOTTOM", 0, 6)
    panel.left:SetWidth(leftW - 24)
    panel.right:ClearAllPoints()
    panel.right:SetPoint("TOPLEFT", leftW + 10, -72)
    panel.right:SetPoint("BOTTOMRIGHT", -26, 30)
    panel.rightHead:ClearAllPoints()
    panel.rightHead:SetPoint("TOPLEFT", leftW + 12, -53)
    panel.shopSum:SetWidth(math.max(1, wide - leftW - 180))
    panel.leftList:SetWidth(leftW - 24)
    local rightW = wide - leftW - 36
    panel.rightList:SetWidth(math.max(1, rightW))

    local w = leftW - 24
    for i, e in ipairs(data.rows) do
        local row = panel.steps[i] or MakeRow(panel.leftList, panel.steps, i, 5, StepEnter)
        row.data = e
        if not row.x then StepButtons(row) end
        row.x:SetShown(e.r ~= nil and data.known and LearnText(e.r) ~= nil)
        row.now:SetShown(e == data.steps[1])
        local c = row.cells
        local costX = w - 70 - ROW_H   -- room for the X on every row, so prices line up
        local nameW = costX - 66 - 44 - 62 - 4
        if e.rank then
            Place(c[1], row, 4, 62, "|cffffd100" .. e.rank[1] .. "|r")
            Place(c[2], row, 66, w - 70, "|cffffd100Train " .. e.rank[2] .. " before you get here|r")
            for n = 3, 5 do c[n]:SetText("") end
        elseif e.skipped then
            Place(c[1], row, 4, w - 8, "|cff888888Skipped: " .. #e.skipped .. (#e.skipped == 1 and " recipe" or " recipes") .. ". Click to bring back.|r")
            for n = 2, 5 do c[n]:SetText("") end
        elseif not e.r then
            Place(c[1], row, 4, 62, e.from .. " - " .. e.to)
            Place(c[2], row, 66, w - 70, "|cffff8040No recipe with a price|r")
            for n = 3, 5 do c[n]:SetText("") end
        else
            local tag = LearnText(e.r)
            Place(c[1], row, 4, 62, e.from .. " - " .. e.to)
            Place(c[2], row, 66, nameW, api.SpellName(e.r.id) or "?")
            Place(c[3], row, 66 + nameW, 44, "x" .. e.crafts, true)
            Place(c[4], row, 66 + nameW + 50, 60, MissingRod(e.r) and "|cffff8040Rod|r" or tag or "")
            Place(c[5], row, costX, 66, e.cost and Money(e.cost) or "?", true)
        end
        row:Show()
    end
    for i = #data.rows + 1, #panel.steps do panel.steps[i].data = nil; panel.steps[i]:Hide() end
    panel.leftList:SetHeight(math.max(1, #data.rows * ROW_H))
    panel.empty:SetWidth(math.max(100, w - 8))
    panel.empty:SetText(ready and skill >= MAX_SKILL and ("|cff888888" .. data.name .. " is at " .. MAX_SKILL .. ". Pick another profession at the top left.|r") or "")

    for i, s in ipairs(data.shop) do
        local row = panel.shop[i] or MakeRow(panel.rightList, panel.shop, i, 3, ShopEnter)
        row.data = s
        if not row.icon then
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(ROW_H - 4, ROW_H - 4)
            row.icon:SetPoint("LEFT", 2, 0)
            row:SetScript("OnClick", ns.Safe(function(self)
                local _, _, _, link = ItemText(self.data and self.data.id or 0)
                if link and HandleModifiedItemClick then pcall(HandleModifiedItemClick, link) end
            end))
        end
        local name, icon = ItemText(s.id)
        row.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        local c = row.cells
        Place(c[1], row, ROW_H + 2, rightW - ROW_H - 142, name)
        Place(c[2], row, rightW - 138, 72, s.make and ("|cff66bbffcraft " .. s.make .. "|r")
            or (s.buy > 0 and ("buy " .. s.buy) or "|cff40ff40have it|r"), true)
        Place(c[3], row, rightW - 64, 60, s.make and "" or (s.buy > 0 and (s.cost and Money(s.cost) or "?") or ""), true)
        row:Show()
    end
    for i = #data.shop + 1, #panel.shop do panel.shop[i].data = nil; panel.shop[i]:Hide() end
    panel.rightList:SetHeight(math.max(1, #data.shop * ROW_H))
    panel.shopSum:SetText(#data.shop > 0 and ("To buy: about " .. Money(data.shopTotal)) or "")
    panel.send:SetEnabled(#data.shop > 0)
end
