-- PoogeyTools: Leveling
-- The Leveling view (Characters tab): the cheapest recipes to craft to raise
-- a profession from where you are to 300 (or the skill you stop at), and what
-- to do for each. This file finds the route and the tasks; LevelPage.lua draws
-- them and LevelArrow.lua points at the place for the current one.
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
--       craft = { [item id] = true },        mats to craft, not buy
--       stop = skill,                        where it ends (nil = 300)
--       got = recipe spell id } }            the step whose mats you had
--   c.levelStop = { [skill line id] = skill } where you want to stop (nil = 300)
--   c.levelSkip                              see Skips below
--   c.levelArrow = skill line id             the arrow is on, for this one
-- (id 0 = nothing with a price raises you there.) It isn't synced.
-- Settings: levelProf = skill line id shown last, levelAll = true to show the
-- mats of the whole route instead of the steps, levelArrowWindow = its spot.
-- The recipes themselves are plain data in LevelData.lua.

local _, ns = ...
local api = ns.API

local MAX_SKILL = 300
local SWITCH = 1000          -- copper: how much cheaper a change of recipe must be
local TRIP = 20000           -- copper: the same for going to a recipe vendor
local GAP = 1e12             -- a skill point nothing with a price gives
local FORMULA_DAYS = 3       -- a recipe's auction price older than this isn't trusted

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

-- `now`: your real skill, when the route starts later than that. `stop`: the
-- skill it ends at.
local function FindRoute(prof, from, env, now, stop)
    stop = stop or MAX_SKILL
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
    for s = from, stop - 1 do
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
    local steps, craft, s = {}, {}, stop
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
    return { from = from, steps = steps, craft = craft, stop = stop < MAX_SKILL and stop or nil }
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

local function Routes(create)
    local c = ns.CurrentChar()
    if type(c.levelRoute) ~= "table" then
        if not create then return nil end
        c.levelRoute = {}
    end
    return c.levelRoute
end

-- The skill you want to stop at.
local function StopOf(prof)
    local t = ns.CurrentChar().levelStop
    local n = type(t) == "table" and t[prof]
    if type(n) == "number" and n >= 2 and n < MAX_SKILL and n % 1 == 0 then return n end
    return MAX_SKILL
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
    if last ~= (t.stop or MAX_SKILL) then return nil end
    if type(t.craft) ~= "table" then t.craft = {} end
    return t
end

-- Routes for professions this character doesn't have (as far as the game
-- says): only to look at, never saved, so they can't replace a real one.
local looking = {}

local function NewRoute(prof, skill, has, now, stop)
    local t = FindRoute(prof, skill, Env(prof, nil, has), now, stop or StopOf(prof))
    t.at = time()
    if has then Routes(true)[prof] = t else looking[prof] = t end
    return t
end

-- Keeps these steps of a route and works out the rest, from skill `at` on.
local function Continue(prof, skill, old, keep, craft, at, stop)
    local t = NewRoute(prof, at, true, skill, stop)
    t.from, t.got = old and old.from or at, old and old.got
    if #keep > 0 and t.steps[1] and t.steps[1].id == keep[#keep].id then keep[#keep] = nil end   -- one line, not two
    for i = #keep, 1, -1 do table.insert(t.steps, 1, keep[i]) end
    for id in pairs(craft) do t.craft[id] = true end
end

-- Another skill to stop at (above yours). The steps up to there stay.
local function SetStop(prof, skill, stop, has)
    local c = ns.CurrentChar()
    if type(c.levelStop) ~= "table" then c.levelStop = {} end
    c.levelStop[prof] = stop < MAX_SKILL and stop or nil
    looking[prof] = nil
    local old = has and SavedRoute(prof, skill)
    if not old then return end   -- made when it's shown
    local was = old.stop or MAX_SKILL
    if stop > was then
        Continue(prof, skill, old, old.steps, old.craft, math.max(skill, was), stop)
    elseif stop < was then
        local steps = {}
        for _, st in ipairs(old.steps) do
            steps[#steps + 1] = { id = st.id, to = math.min(st.to, stop) }
            if st.to >= stop then break end
        end
        old.steps, old.stop = steps, stop
    end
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
    local stop = old and old.stop or old and MAX_SKILL or StopOf(prof)
    if at < stop then Continue(prof, skill, old, keep, craft, at, stop) end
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
-- What to do for a step, one thing at a time
---------------------------------------------------------------------------
local function Money(c)
    c = math.floor((tonumber(c) or 0) + 0.5)
    local g, s = math.floor(c / 10000), math.floor((c % 10000) / 100)
    if g >= 100 then return g .. "|cffffd100g|r" end
    if g > 0 then return g .. "|cffffd100g|r" .. (s > 0 and (" " .. s .. "|cffc0c0c0s|r") or "") end
    if s > 0 then return s .. "|cffc0c0c0s|r" end
    return c .. "|cffb87333c|r"
end

-- How many of an item are in this character's bags, and in the bank.
local function InBags(id)
    local e = ns.InvOf and ns.InvOf(ns.CharKey())
    return type(e) == "table" and type(e.bags) == "table" and tonumber(e.bags[id]) or 0
end

local function InBank(id)
    local e = ns.InvOf and ns.InvOf(ns.CharKey())
    return type(e) == "table" and type(e.bank) == "table" and tonumber(e.bank[id]) or 0
end

local function Own(id) return InBags(id) + InBank(id) end

-- The rod an enchant needs that you don't have (a better one does too).
local function MissingRod(r)
    if r.rod == 0 then return nil end
    for i = r.rod, #RODS do
        if Own(RODS[i]) > 0 then return nil end
    end
    return RODS[r.rod]
end

-- The rank to train when your skill can't go past `cap`.
local function RankAfter(cap)
    for i, r in ipairs(RANKS) do
        if cap <= r[1] then return i end
    end
end

-- Tasks are { key =, text =, done = true or nil, items = { { id =, n =, cost = } },
--   note = "one more line", place = where (for LevelArrow.lua):
--   { kind = "trainer", cap = } { kind = "sold", items } { kind = "npc", ids = } "auction" "bank" }
local function RankTask(prof, i, before)
    local places = ns.LEVEL_PLACES or {}
    local t = { key = "rank" .. i, text = "Train " .. RANKS[i][2] .. (before and (" before " .. RANKS[i][1]) or "") }
    local need = places.rank and places.rank[prof] and places.rank[prof][i] or 0
    if need > 0 then
        t.place = { kind = "trainer", cap = need }
    elseif i == 2 and places.book and places.book[prof] then
        local book = places.book[prof]
        if InBags(book) > 0 then
            t.text = t.text .. ": use the book in your bags"
        else
            t.text = t.text .. ": a vendor sells the book"
            t.items = { { id = book, n = 1 } }
            t.place = { kind = "sold", items = t.items }
        end
    elseif i == 3 and places.quest and places.quest[prof] then
        t.text = t.text .. ": it's a quest"
        t.place = { kind = "npc", ids = places.quest[prof] }
    end
    return t
end

local function LearnTask(r, main)
    local name = api.SpellName(r.id) or "the recipe"
    local t = { key = "learn" .. r.id, text = main and "Learn the recipe" or ("Learn " .. name) }
    if Known(r) then
        t.done = true
        return t
    end
    if r.item > 0 and InBags(r.item) > 0 then
        t.text = t.text .. ": use it from your bags"
        return t
    elseif r.item > 0 and InBank(r.item) > 0 then
        t.text, t.place = t.text .. ": it's in your bank", { kind = "bank" }
        return t
    end
    local cost, _, auction = LearnCost(r)
    if auction then
        t.text, t.place = t.text .. ": buy it at the auction house", { kind = "auction" }
        t.items = { { id = r.item, n = 1, cost = cost } }
    elseif r.src == "T" then
        t.text, t.place = t.text .. " from a trainer, about " .. Money(r.fee), { kind = "trainer", cap = r.learn }
    elseif r.src == "V" then
        t.text = t.text .. ": a vendor sells it"
        t.items = { { id = r.item, n = 1, cost = r.fee } }
        t.place = { kind = "sold", items = t.items }
    elseif r.src == "S" and r.item > 0 then
        t.text, t.place = t.text .. ": look for it at the auction house", { kind = "auction" }
        t.items = { { id = r.item, n = 1 } }
        t.note = "There's no fresh price for it. Not there? Leave it out."
    else
        t.note = "Where it comes from isn't in the addon's list. Look it up, or leave it out."
    end
    return t
end

-- Whether n crafts of a recipe are possible with what `own` says you have.
local function CanCraft(r, skill, env, own)
    for _, row in ipairs((Shopping({ { r = r, crafts = 1 } }, skill, env, own))) do
        if row.buy > 0 then return false end
    end
    return true
end

-- The tasks for one step of a route, in order. `has`: you have the profession.
local function StepTasks(prof, route, e, skill, cap, env, has)
    local tasks = {}
    local function Add(t) tasks[#tasks + 1] = t end
    local r = e.r
    local rank = has and RankAfter(cap) or nil
    if not has then
        Add({ key = "start", text = "Learn " .. ProfName(prof) .. " from a trainer", place = { kind = "trainer", cap = 0 } })
    elseif rank and skill >= cap then
        Add(RankTask(prof, rank))
    end
    if not r then
        Add({ key = "gap", text = "No recipe with a price from " .. e.from .. " to " .. e.to,
            note = "Do a full Auctionator scan, then press New route." })
        return tasks
    end

    -- The recipe, and those for mats you craft yourself.
    if r.src ~= "A" then Add(LearnTask(r, true)) end   -- A: comes with the profession
    local subs = {}
    for by in pairs(env.costing(math.max(skill, r.learn)).Subs(r, 1, {})) do
        if by.src ~= "A" and not Known(by) then subs[#subs + 1] = by end
    end
    table.sort(subs, function(a, b) return a.id < b.id end)
    for _, by in ipairs(subs) do Add(LearnTask(by)) end

    -- Crafts are an average. So once you've had all the mats, bad luck only
    -- sends you shopping again when you can't craft even one more.
    local rows = Shopping({ e }, skill, env, Own)
    local missing = false
    for _, row in ipairs(rows) do missing = missing or row.buy > 0 end
    if not missing then
        route.got = r.id
    elseif route.got == r.id and not CanCraft(r, skill, env, Own) then
        route.got = nil
    end
    local got = route.got == r.id

    local bank, auction, vendor, first = {}, {}, {}, {}
    local fetch = not (got and CanCraft(r, skill, env, InBags))
    for _, row in ipairs(rows) do
        local n = math.min(InBank(row.id), math.max(0, row.need - InBags(row.id)))
        if fetch and n > 0 then bank[#bank + 1] = { id = row.id, n = n } end
        if row.buy > 0 and not got then
            local list = row.vendor and vendor or auction
            list[#list + 1] = { id = row.id, n = row.buy, cost = row.cost }
        end
        if row.make then
            local _, by = env.costing(math.max(skill, r.learn)).Unit(row.id)
            -- Once you've had the mats: only when what you hold of it isn't
            -- enough for one more craft, or its own mats are there.
            local short = false
            for _, m in ipairs(r.mats) do
                if m[1] == row.id then short = Own(row.id) < m[2] end
            end
            if by and (not got or short or CanCraft(by, skill, env, InBags)) then
                first[#first + 1] = { id = row.id, n = row.make * by.n }
            end
        end
    end
    if #bank > 0 then Add({ key = "bank", text = "Get from your bank", items = bank, place = { kind = "bank" } }) end
    if #auction > 0 then
        Add({ key = "auction", text = "Buy at the auction house", items = auction, place = { kind = "auction" },
            note = "Bought it already? It's in your mailbox." })
    end
    if #vendor > 0 then
        Add({ key = "vendor", text = "Buy from a vendor", items = vendor, place = { kind = "sold", items = vendor } })
    end
    if #bank + #auction + #vendor == 0 then Add({ key = "mats", text = "You have the mats", done = true }) end
    local rod = MissingRod(r)
    if rod then Add({ key = "rod", text = "Get the rod it needs (a better one works too)", items = { { id = rod, n = 1 } } }) end

    -- A rank can be trained some time before you need it.
    local soon = rank and skill < cap and cap < e.to and RankTask(prof, rank, true) or nil
    if soon and skill >= cap - 25 then Add(soon); soon = nil end
    if #first > 0 then Add({ key = "first", text = "Craft these first", items = first }) end
    Add({ key = "craft", text = "Craft about " .. e.crafts .. " " .. (api.SpellName(r.id) or "") })
    if soon then Add(soon) end
    return tasks
end

-- For the arrow: what to do now for a profession, wherever you are. Never
-- makes a route. Returns nil when there's none yet (or the game hasn't said
-- your skill), else the first task that isn't done (nil at the end of the
-- route), and the skill it stops at.
local function TaskNow(prof)
    local skills = api.ProfessionSkills()
    local k = skills and skills[prof]
    if not k then return nil end
    local route = SavedRoute(prof, k[1])
    if not route then return nil end
    local stop = route.stop or MAX_SKILL
    if k[1] >= stop then return stop end
    local env = Env(prof, route.craft, true)
    local e = Walk(prof, route, k[1], env)[1]
    if not e then return nil end
    for _, t in ipairs(StepTasks(prof, route, e, k[1], k[2], env, true)) do
        if not t.done then return stop, t, e end
    end
    return stop
end

-- Goes up when prices, known recipes or item names change.
local function Versions() return priceVer, knownVer, nameVer end
local function RecipesChanged() knownVer = knownVer + 1 end

ns.Leveling = {
    MAX_SKILL = MAX_SKILL, PROFS = PROFS, PROF_NAME = PROF_NAME, RANKS = RANKS,
    Book = Book, Chance = Chance, FindRoute = FindRoute, Walk = Walk, Shopping = Shopping, Env = Env,
    Each = Each, Known = Known, LearnCost = LearnCost, Skips = Skips, SkippedList = SkippedList,
    StopOf = StopOf, SetStop = SetStop, SavedRoute = SavedRoute, NewRoute = NewRoute, SkipRecipe = SkipRecipe, looking = looking,
    ProfName = ProfName, Shown = Shown, Money = Money, Own = Own, MissingRod = MissingRod,
    StepTasks = StepTasks, TaskNow = TaskNow, Versions = Versions, RecipesChanged = RecipesChanged,
    Pick = function(prof) pickedNow = prof; ns.db.settings.levelProf = prof end,
}
