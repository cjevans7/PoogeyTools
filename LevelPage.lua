-- PoogeyTools: the Leveling page
-- The Leveling view on the Characters tab: one card with what to do now, and
-- the rest of the route below it, quietly. Leveling.lua finds the route and
-- the tasks; this file only draws them.

local _, ns = ...
local api = ns.API
local L = ns.Leveling
local MAX_SKILL, Money = L.MAX_SKILL, L.Money

local ROW_H = ns.Skin.ROW_H
local TASK_H = 24
local CARD_TOP = 62        -- the card's heading: icon, name, skills

local panel
local drawnSig
local data = {}   -- what's drawn: prof, name, skill, cap, known, stop, route, steps, tasks, rows, shop, ...

local function ItemText(id)
    local i = ns.BankItemInfo and ns.BankItemInfo(id) or {}
    local c = i.q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[i.q]
    local hex = type(c) == "table" and type(c.hex) == "string" and c.hex or "|cffffffff"
    return i.name and (hex .. i.name .. "|r") or "|cff888888loading...|r", i.icon, i.name, i.link
end

local function Text(parent, template, size)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    ns.Skin.Font(fs, size)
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

local function Solid(parent, layer, kind, alpha)
    local t = parent:CreateTexture(nil, layer)
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    t:SetVertexColor(ns.Skin.Color(kind, alpha))
    return t
end

local function Rerouted()
    drawnSig = nil
    GameTooltip:Hide()
    ns.RefreshUI()
end

---------------------------------------------------------------------------
-- Working it out
---------------------------------------------------------------------------
-- Where a recipe you don't know comes from: a short tag, and a sentence.
local function LearnText(r)
    if L.Known(r) or r.src == "A" then return nil end
    local cost, _, auction = L.LearnCost(r)
    if auction then
        return "|cff66bbffrecipe at AH|r", "You don't know it yet. Its recipe was on the auction house for " .. Money(cost)
            .. " (your last Auctionator scan). Check it's still there before you buy the mats."
    end
    if r.src == "T" then
        return "trainer", "You don't know it yet. A trainer teaches it from skill " .. r.learn .. " for about " .. Money(r.fee) .. "."
    end
    if r.src == "V" then
        return "|cffff8040recipe vendor|r", "You don't know it yet. A vendor sells the recipe for about " .. Money(r.fee)
            .. ". Some have only one at a time."
    end
    if r.src == "Q" then
        return "|cffff8040find recipe|r", "You don't know it yet, and where it's taught isn't in the addon's list. Ask a trainer, or look it up on Wowhead."
    end
    return "|cffff8040find recipe|r", "You don't know it yet, and there's no fresh auction price for its recipe. Press New route for one without it."
end

local freshKey, freshTotal   -- what a new route would cost, and what that was worked out from

local function Update(prof, skill, cap)
    local route
    if data.known then route = L.SavedRoute(prof, skill) else route = L.looking[prof] end
    data.stop = route and (route.stop or MAX_SKILL) or L.StopOf(prof)
    data.steps, data.total, data.fees, data.better, data.tasks, data.rows = {}, 0, 0, nil, {}, {}
    data.shop, data.shopTotal, data.gap, data.noRecipe, data.days, data.C = {}, 0, false, false, nil, nil
    data.skips = data.known and L.SkippedList(prof) or {}
    if skill >= data.stop then return end

    route = route or L.NewRoute(prof, skill, data.known)
    local env = L.Env(prof, route.craft, data.known)
    data.steps, data.total = L.Walk(prof, route, skill, env)
    -- Would a new route be clearly cheaper? Only asked again when something
    -- it depends on has changed.
    local a, b = L.Versions()
    local key = table.concat({ prof, skill, data.stop, a, b }, "|")
    if key ~= freshKey then
        local free = L.Env(prof, nil, data.known)
        local _, sum = L.Walk(prof, L.FindRoute(prof, skill, free, nil, data.stop), skill, free)
        freshKey, freshTotal = key, sum
    end
    if data.total > freshTotal * 1.1 and data.total - freshTotal > 5000 then data.better = data.total - freshTotal end
    data.C = function(r) return env.costing(math.max(skill, r.learn)) end
    for _, e in ipairs(data.steps) do
        data.fees = data.fees + (e.fee or 0)
        if not e.r or not e.cost then data.gap = true end
        if not e.r then data.noRecipe = true end
        for _, m in ipairs(e.r and e.r.mats or {}) do
            local _, from, days = L.Each(m[1])
            if from == "auc" and days and days > (data.days or -1) then data.days = days end
        end
    end
    local first = data.steps[1]
    if not first then return end
    data.tasks = L.StepTasks(prof, route, first, skill, cap, env, data.known)

    -- Below the card: the steps after this one with the ranks to train in
    -- between, or the mats for all of it.
    data.shop, data.shopTotal = L.Shopping(data.steps, skill, env, L.Own)
    if ns.db.settings.levelAll then
        for _, s in ipairs(data.shop) do data.rows[#data.rows + 1] = { item = s } end
        if #data.skips > 0 then data.rows[#data.rows + 1] = { skipped = data.skips } end
        return
    end
    for i = 2, #data.steps do
        local e = data.steps[i]
        for _, rank in ipairs(L.RANKS) do
            if rank[1] >= cap and rank[1] >= data.steps[i - 1].to and rank[1] < e.to and rank[1] <= e.from then
                data.rows[#data.rows + 1] = { rank = rank }
            end
        end
        data.rows[#data.rows + 1] = e
        for _, rank in ipairs(L.RANKS) do
            if rank[1] >= cap and rank[1] > e.from and rank[1] < e.to then data.rows[#data.rows + 1] = { rank = rank } end
        end
    end
    data.rows[#data.rows + 1] = { stop = data.stop }
    if #data.skips > 0 then data.rows[#data.rows + 1] = { skipped = data.skips } end
end

local function Hint(skills)
    if not (ns.HasAHPrices and ns.HasAHPrices()) then return "|cffff8040Prices need the Auctionator addon.|r" end
    if not skills then return "|cffff8040Your professions haven't loaded yet.|r" end
    if not data.known then return "This character doesn't have " .. data.name .. ". This is the route from 1." end
    if data.skill >= data.stop then return "" end
    if data.better then return "|cff40ff40A new route would be about " .. Money(data.better) .. " cheaper with today's prices.|r Press New route to switch." end
    if data.noRecipe and #data.skips > 0 then return "|cffff8040Part of the route has no recipe. Bring back a skipped one, or scan the auction house and press New route.|r" end
    if data.gap then return "|cffff8040Some mats have no price. Do a full Auctionator scan at the auction house, then press New route.|r" end
    if data.days and data.days >= 3 then return "|cffff8040Some prices are " .. data.days .. " days old. Scan the auction house, then press New route.|r" end
    local e = ns.InvOf and ns.InvOf(ns.CharKey())
    if not (type(e) == "table" and type(e.bank) == "table") then return "|cffff8040Open your bank once to count what's in it.|r" end
    return ""
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------
local function StepTip(self, e)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if e.rank then
        GameTooltip:AddLine("Train " .. e.rank[2], 1, 0.82, 0)
        GameTooltip:AddLine("Your skill stops at " .. e.rank[1] .. " until you learn the next rank.", 1, 1, 1, true)
    elseif e.stop then
        GameTooltip:AddLine("The route ends at " .. e.stop, 1, 0.82, 0)
        GameTooltip:AddLine("Change it with the Stop at button at the top.", 1, 1, 1, true)
    elseif e.skipped then
        GameTooltip:AddLine("Skipped recipes", 1, 0.82, 0)
        for _, r in ipairs(e.skipped) do GameTooltip:AddLine(api.SpellName(r.id) or "?", 1, 1, 1) end
        GameTooltip:AddLine("Click to choose one to use again. That works out a new route from your skill now. A recipe you learn counts again by itself.", 0.5, 0.5, 0.5, true)
    elseif not e.r then
        GameTooltip:AddLine("Nothing with a price", 1, 0.82, 0)
        GameTooltip:AddLine("No recipe you can get has a price for all its mats here. Do a full Auctionator scan at the auction house, then press New route.", 1, 1, 1, true)
        if #data.skips > 0 then
            GameTooltip:AddLine("You skipped some recipes. Bringing one back (last line of the list) may fill it.", 1, 1, 1, true)
        end
    else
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
        local p = math.floor(L.Chance(r, e.from) * 100 + 0.5)
        local q = math.floor(L.Chance(r, e.to - 1) * 100 + 0.5)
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
        local rod = L.MissingRod(r)
        if rod then GameTooltip:AddLine("Needs a " .. ItemText(rod) .. " (or a better rod). You don't have one in your bags or bank.", 1, 0.5, 0.25, true) end
    end
    GameTooltip:Show()
end

local function ItemTip(self, id, line)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. id) then GameTooltip:AddLine((ItemText(id))) end
    GameTooltip:AddLine(" ")
    if line then GameTooltip:AddLine(line, 1, 1, 1, true) end
    GameTooltip:AddLine("Shift-click: put its link in the chat box you're typing in.", 0.5, 0.5, 0.5, true)
    GameTooltip:Show()
end

local function ShopLine(s)
    local line = "Need " .. s.need .. ", you have " .. s.have .. " in bags and bank."
    if s.make then return line .. " Craft it " .. s.make .. " times first: that's cheaper than buying it. Its mats are on this list." end
    if s.buy > 0 then
        return line .. " Buy " .. s.buy .. (s.cost and (" for about " .. Money(s.cost) .. (s.vendor and ", from a vendor" or "")) or ". No price seen") .. "."
    end
    return line
end

---------------------------------------------------------------------------
-- Clicks
---------------------------------------------------------------------------
local lastSkip = 0
local function Skip(e)
    -- What's next moves under the mouse: a double click must not skip two.
    if not e or not e.r or not data.known or GetTime() - lastSkip < 0.6 then return end
    lastSkip = GetTime()
    L.SkipRecipe(data.prof, data.skill, e.r)
    Rerouted()
end

local function SkipTip(e)
    if not e or not e.r then return nil end
    return { "Skip this recipe", "Can't get " .. (api.SpellName(e.r.id) or "it") .. "? This leaves it out and works out the rest of the route without it.",
        "Steps before it stay the same. To bring it back, click Skipped at the end of the list." }
end

local function BringBack(self, list)
    local prof, choices = data.prof, {}
    if #list > 1 then choices[1] = { "All of them", 0 } end
    for _, r in ipairs(list) do choices[#choices + 1] = { api.SpellName(r.id) or "?", r.id } end
    ns.Skin.Choose(self, choices, function(id)
        local t = L.Skips(prof)
        if not t or data.prof ~= prof or not data.known then return end
        if id == 0 then wipe(t) else t[id] = nil end
        L.RecipesChanged()
        if data.skill < data.stop then L.NewRoute(prof, data.skill, true, nil, data.stop) end
        Rerouted()
    end)
end

local function LinkItem(id)
    local _, _, _, link = ItemText(id)
    if link and HandleModifiedItemClick then pcall(HandleModifiedItemClick, link) end
end

-- Writes what's left to buy to an Auctionator shopping list (click only).
local function SendList(whole)
    local a = _G["Auctionator"]
    local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
    if type(v1) ~= "table" or type(v1.CreateShoppingList) ~= "function" or type(v1.ConvertToSearchString) ~= "function" then
        ns.Print("the shopping list needs the Auctionator addon.")
        return
    end
    local want = {}
    if whole then
        for _, s in ipairs(data.shop) do
            if s.buy > 0 and not s.vendor then want[#want + 1] = { id = s.id, n = s.buy } end
        end
    else
        for _, t in ipairs(data.tasks) do
            if t.place and t.place.kind == "auction" and not t.done then
                for _, it in ipairs(t.items or {}) do want[#want + 1] = it end
            end
        end
    end
    local terms, waiting = {}, 0
    for _, w in ipairs(want) do
        local _, _, name = ItemText(w.id)
        if name then
            local ok, term = pcall(v1.ConvertToSearchString, "PoogeyTools", { searchString = name, isExact = true, quantity = w.n })
            if ok and type(term) == "string" then terms[#terms + 1] = term end
        else
            waiting = waiting + 1
        end
    end
    if waiting > 0 then
        ns.Print("some item names are still loading. Click again in a moment.")
    elseif #terms == 0 then
        ns.Print("nothing to buy at the auction house.")
    else
        local ok = pcall(v1.CreateShoppingList, "PoogeyTools", "Poogey Tools", terms)
        ns.Print(ok and ("Auctionator's shopping list \"Poogey Tools\" now has " .. #terms .. (#terms == 1 and " item." or " items."))
            or "Auctionator didn't take the list. Open its Shopping tab at the auction house once and try again.")
    end
end

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
local function Button(parent, width, label, tip, click)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(label)
    b:SetScript("OnClick", ns.Safe(click))
    Tip(b, tip)
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
    ns.Skin.Button(b)
    return b
end

-- A line of the card or of the list below. row.data says what it is:
-- { task =, now = } { it = item of a task } or a row of data.rows.
local function MakeRow(parent, rows, i)
    local row = CreateFrame("Button", nil, parent)
    row.now = Solid(row, "BACKGROUND", "text")
    row.now:SetVertexColor(1, 0.82, 0.2, 0.12)
    row.now:SetAllPoints()
    row.hl = Solid(row, "BORDER", "text", 0.06)
    row.hl:SetAllPoints()
    row.hl:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ROW_H - 4, ROW_H - 4)
    row.left, row.mid, row.right = Text(row), Text(row), Text(row)
    row.right:SetJustifyH("RIGHT")
    row:SetScript("OnEnter", ns.Safe(function(self)
        local d = self.data
        if not d then return end
        self.hl:Show()
        if d.it then
            ItemTip(self, d.it.id)
        elseif d.item then
            ItemTip(self, d.item.id, ShopLine(d.item))
        elseif d.task then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(d.task.text, 1, 0.82, 0, true)
            if d.where then GameTooltip:AddLine(d.where .. ". Show arrow points there.", 1, 1, 1, true) end
            if not d.where and d.task.place and not d.task.done then
                GameTooltip:AddLine("The addon doesn't know where that is for your side.", 1, 1, 1, true)
            end
            if d.task.note then GameTooltip:AddLine(d.task.note, 0.7, 0.7, 0.7, true) end
            GameTooltip:Show()
        else
            StepTip(self, d)
        end
    end))
    row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
    row:SetScript("OnClick", ns.Safe(function(self)
        local d = self.data
        if not d then return end
        if d.skipped then
            BringBack(self, d.skipped)
        elseif d.it or d.item then
            LinkItem((d.it or d.item).id)
        end
    end))
    rows[i] = row
    return row
end

-- A row at a height, cleared of what it was before.
local function GetRow(parent, rows, i, y, h, d)
    local row = rows[i] or MakeRow(parent, rows, i)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 10, -y)
    row:SetPoint("RIGHT", parent, "RIGHT", -10, 0)
    row:SetHeight(h)
    row.data = d
    row.now:Hide()
    row.icon:Hide()
    row.mid:SetText("")
    row.right:SetText("")
    if row.x then row.x:Hide() end
    row:Show()
    return row
end

local function Place(fs, row, x, w, text, right)
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", row, "LEFT", x, 0)
    fs:SetWidth(math.max(1, w))
    fs:SetJustifyH(right and "RIGHT" or "LEFT")
    fs:SetText(text)
end

local function Icon(row, x, texture)
    row.icon:ClearAllPoints()
    row.icon:SetPoint("LEFT", x, 0)
    row.icon:SetTexture(texture or "Interface\\Icons\\INV_Misc_QuestionMark")
    row.icon:Show()
end

local function RowX(row)
    if row.x then return row.x end
    local x = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    x:SetSize(ROW_H, ROW_H)
    x:SetPoint("RIGHT", 0, 0)
    x:SetScript("OnClick", ns.Safe(function() Skip(row.data) end))
    Tip(x, function() return SkipTip(row.data) end)
    ns.Skin.Close(x)
    row.x = x
    return x
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(panel)

    panel.pick = Button(panel, 150, "", { "Profession", "Choose which profession to level. The ones this character has come first, with their skill." }, function(self)
        local skills = api.ProfessionSkills() or {}
        local choices = {}
        for pass = 1, 2 do
            for _, p in ipairs(L.PROFS) do
                local k = skills[p]
                if (pass == 1) == (k ~= nil) then
                    choices[#choices + 1] = { k and (L.ProfName(p) .. "  " .. k[1]) or ("|cff888888" .. L.ProfName(p) .. "|r"), p, p == data.prof }
                end
            end
        end
        ns.Skin.Choose(self, choices, function(p)
            L.Pick(p)
            ns.RefreshUI()
        end)
    end)
    panel.pick:SetPoint("TOPLEFT", 4, -4)
    ns.Skin.ChoiceButton(panel.pick)
    panel.skill = Text(panel, ns.Skin.HEAD)
    panel.skill:SetPoint("LEFT", panel.pick, "RIGHT", 10, 0)
    panel.skill:SetTextColor(ns.Skin.Color("text"))

    panel.stop = Button(panel, 110, "", { "Stop at", "Choose the skill the route ends at. Its costs and mats end there too.",
        "The steps up to there stay the same, so mats you bought stay useful." }, function(self)
        local prof, choices = data.prof, {}
        for s = 25, MAX_SKILL, 25 do
            if s > data.skill then choices[#choices + 1] = { "Stop at " .. s, s, s == data.stop } end
        end
        ns.Skin.Choose(self, choices, function(s)
            if data.prof ~= prof or s <= data.skill or s == data.stop then return end
            L.SetStop(prof, data.skill, s, data.known)
            Rerouted()
        end)
    end)
    panel.stop:SetPoint("LEFT", panel.skill, "RIGHT", 8, 0)
    ns.Skin.ChoiceButton(panel.stop)

    panel.fresh = Button(panel, 90, "New route", { "New route", "Works out the cheapest route again from your skill now, with your latest auction prices and the recipes you know. Recipes you skipped stay out.",
        "Your route never changes by itself, so mats you bought for it stay useful." }, function()
        if data.prof and data.skill < data.stop then
            L.NewRoute(data.prof, data.skill, data.known, nil, data.stop)
            if panel.scroll.SetVerticalScroll then panel.scroll:SetVerticalScroll(0) end
            Rerouted()
        end
    end)
    panel.fresh:SetPoint("TOPRIGHT", -4, -4)
    panel.sum = Text(panel, "GameFontHighlight")
    panel.sum:SetPoint("LEFT", panel.stop, "RIGHT", 10, 0)
    panel.sum:SetPoint("RIGHT", panel.fresh, "LEFT", -8, 0)
    panel.hint = Text(panel)
    panel.hint:SetPoint("TOPLEFT", 6, -31)
    panel.hint:SetPoint("RIGHT", -6, 0)
    panel.hint:SetTextColor(0.6, 0.6, 0.6)

    panel.scroll = CreateFrame("ScrollFrame", "PoogeyToolsLevelScroll", panel, "UIPanelScrollFrameTemplate")
    panel.scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    panel.list = CreateFrame("Frame", nil, panel.scroll)
    panel.list:SetSize(1, 1)
    panel.scroll:SetScrollChild(panel.list)
    ns.Skin.Scroll(panel.scroll)

    -- The card.
    local card = CreateFrame("Frame", nil, panel.list)
    panel.card = card
    card:SetPoint("TOPLEFT", 0, 0)
    card:SetPoint("RIGHT", panel.list, "RIGHT", 0, 0)
    local edge = Solid(card, "BACKGROUND", "popEdge")
    edge:SetAllPoints()
    local fill = Solid(card, "BORDER", "control")
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    local mark = Solid(card, "ARTWORK", "text")
    mark:SetVertexColor(1, 0.82, 0, 1)
    mark:SetPoint("TOPLEFT")
    mark:SetPoint("BOTTOMLEFT")
    mark:SetWidth(3)
    card.icon = card:CreateTexture(nil, "ARTWORK")
    card.icon:SetSize(40, 40)
    card.icon:SetPoint("TOPLEFT", 14, -12)
    card.label = Text(card, ns.Skin.HEAD_SMALL)
    card.label:SetPoint("TOPLEFT", 64, -12)
    card.name = Text(card, ns.Skin.HEAD_LARGE, 16)
    card.name:SetPoint("TOPLEFT", 64, -28)
    card.name:SetTextColor(1, 1, 1)
    card.range = Text(card, ns.Skin.HEAD_LARGE, 16)
    card.range:SetPoint("TOPRIGHT", -14, -12)
    card.range:SetTextColor(1, 1, 1)
    card.crafts = Text(card)
    card.crafts:SetPoint("TOPRIGHT", -14, -36)
    card.crafts:SetTextColor(0.7, 0.7, 0.7)
    -- Hover the heading for the recipe itself.
    card.head = CreateFrame("Frame", nil, card)
    card.head:SetPoint("TOPLEFT", 4, -4)
    card.head:SetPoint("TOPRIGHT", -4, -4)
    card.head:SetHeight(CARD_TOP - 8)
    card.head:EnableMouse(true)
    card.head:SetScript("OnEnter", ns.Safe(function(self)
        if data.steps and data.steps[1] then StepTip(self, data.steps[1]) end
    end))
    card.head:SetScript("OnLeave", function() GameTooltip:Hide() end)
    card.rows = {}

    panel.arrow = Button(card, 100, "Show arrow", { "Arrow", "Shows or hides an arrow on your screen that points to the place for what's highlighted, and moves on when that's done.",
        "It points in a straight line. Drag it where you want it." }, function()
        if not ns.LevelArrowSet or not data.known then return end
        ns.LevelArrowSet(ns.LevelArrowProf() ~= data.prof and data.prof or nil)
    end)
    panel.arrow:SetPoint("BOTTOMLEFT", 12, 10)
    panel.send = Button(card, 140, "Auctionator list", { "Auctionator list", "Puts what's left to buy in an Auctionator shopping list called \"Poogey Tools\" (it replaces the one from last time). You choose: this step or the whole route.",
        "At the auction house, Auctionator starts searching for it right away. Vendor items aren't on it." }, function(self)
        ns.Skin.Choose(self, { { "This step", 1 }, { "Whole route", 2 } }, function(n) SendList(n == 2) end)
    end)
    panel.send:SetPoint("LEFT", panel.arrow, "RIGHT", 6, 0)
    ns.Skin.ChoiceButton(panel.send)
    panel.cant = Button(card, 100, "Can't get it", function() return SkipTip(data.steps and data.steps[1]) end,
        function() Skip(data.steps and data.steps[1]) end)
    panel.cant:SetPoint("BOTTOMRIGHT", -12, 10)

    -- Below the card.
    panel.after = Button(panel.list, 90, "After that", { "After that", "The rest of the route, step by step." }, function()
        ns.db.settings.levelAll = nil
        Rerouted()
    end)
    panel.all = Button(panel.list, 90, "All mats", { "All mats", "Everything you need from your skill now to where you stop, what you have, and what's left to buy." }, function()
        ns.db.settings.levelAll = true
        Rerouted()
    end)
    panel.all:SetPoint("LEFT", panel.after, "RIGHT", 2, 0)
    panel.shopSum = Text(panel.list)
    panel.shopSum:SetPoint("LEFT", panel.all, "RIGHT", 10, 0)
    panel.rows = {}
    return panel
end

function ns.CreateLevelingPanel(parent)
    return panel or Build(parent)
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function DrawCard(w)
    local card, e = panel.card, data.steps[1]
    local rows, n, y = card.rows, 0, CARD_TOP
    local inside = w - 20
    if e then
        local r = e.r
        card.label:SetText("DO THIS NOW")
        card.name:SetText(r and (api.SpellName(r.id) or "?") or "No recipe with a price")
        local _, itemIcon = nil, nil
        if r and r.out > 0 then _, itemIcon = ItemText(r.out) end
        card.icon:SetTexture(itemIcon or (r and api.SpellIcon(r.id)) or "Interface\\Icons\\INV_Misc_QuestionMark")
        card.range:SetText(e.from .. " |cff999999to|r " .. e.to)
        card.crafts:SetText(r and ("about " .. e.crafts .. " crafts   " .. (e.cost and Money(e.cost) or "no price")) or "")
        card.name:SetWidth(math.max(60, w - 64 - 150))
        local current
        for i, t in ipairs(data.tasks) do
            n = n + 1
            local now = not t.done and not current
            if now then current = true end
            local where = not t.done and ns.LevelPlaceText and ns.LevelPlaceText(data.prof, e, t) or nil
            local row = GetRow(card, rows, n, y, TASK_H, { task = t, where = where })
            row.now:SetShown(now)
            local colour = now and "|cffffffff" or "|cff999999"
            if t.done then
                Icon(row, 4, "Interface\\RaidFrame\\ReadyCheck-Ready")
                Place(row.left, row, 4, 1, "")
            else
                Place(row.left, row, 8, 20, (now and "|cffffd100" or "|cff999999") .. i .. "|r")
            end
            local whereW = where and math.floor(inside * 0.4) or 0
            Place(row.mid, row, 30, inside - 34 - whereW, colour .. t.text .. "|r")
            Place(row.right, row, inside - whereW - 6, whereW, where and ("|cff999999" .. where .. "|r") or "", true)
            y = y + TASK_H
            for _, it in ipairs(not t.done and t.items or {}) do
                n = n + 1
                local item = GetRow(card, rows, n, y, ROW_H, { it = it })
                item.now:SetShown(now)
                local name, icon = ItemText(it.id)
                Icon(item, 30, icon)
                Place(item.left, item, 52, 40, it.n, true)
                Place(item.mid, item, 98, inside - 98 - 80, name)
                Place(item.right, item, inside - 76, 70, it.cost and Money(it.cost) or "", true)
                y = y + ROW_H
            end
        end
    else
        card.icon:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
        card.label:SetText(data.ready and "DONE" or "")
        card.name:SetWidth(math.max(60, w - 80))
        card.name:SetText(data.ready and (data.name .. " is at " .. data.skill .. ".") or "Loading...")
        card.range:SetText("")
        card.crafts:SetText("")
        if data.ready and data.stop < MAX_SKILL then
            n = n + 1
            Place(GetRow(card, rows, n, y, TASK_H, nil).left, rows[n], 8, inside - 16, "You stop at " .. data.stop .. ". To go on, pick a higher skill with Stop at.")
            y = y + TASK_H
        end
    end
    for i = n + 1, #rows do rows[i].data = nil; rows[i]:Hide() end
    for _, b in ipairs({ panel.arrow, panel.send, panel.cant }) do b:SetShown(e ~= nil) end
    panel.arrow:SetShown(e ~= nil and data.known and ns.LevelArrowSet ~= nil)
    panel.arrow:SetText(ns.LevelArrowProf and ns.LevelArrowProf() == data.prof and "Hide arrow" or "Show arrow")
    panel.cant:SetShown(e ~= nil and e.r ~= nil and data.known and LearnText(e.r) ~= nil)
    if e then y = y + 42 else y = y + 8 end
    card:SetHeight(y)
    return y
end

local function DrawRows(w, y)
    local rows, inside = panel.rows, w - 20
    local n = 0
    for _, d in ipairs(data.rows) do
        n = n + 1
        local row = GetRow(panel.list, rows, n, y, ROW_H + 2, d)
        local costX = inside - 70 - ROW_H   -- room for the X on every row, so prices line up
        if d.item then
            local s = d.item
            local name, icon = ItemText(s.id)
            Icon(row, 2, icon)
            Place(row.left, row, 24, inside - 24 - 180, name)
            Place(row.mid, row, inside - 176, 96, s.make and ("|cff66bbffcraft " .. s.make .. "|r")
                or (s.buy > 0 and ("buy " .. s.buy) or "|cff40ff40have it|r"), true)
            Place(row.right, row, inside - 76, 70, s.make and "" or (s.buy > 0 and (s.cost and Money(s.cost) or "?") or ""), true)
        elseif d.rank then
            Place(row.left, row, 4, 40, "|cffffd100" .. d.rank[1] .. "|r")
            Place(row.mid, row, 50, inside - 54, "|cffffd100Train " .. d.rank[2] .. " by then|r")
        elseif d.stop then
            Place(row.left, row, 4, 40, "|cff999999" .. d.stop .. "|r")
            Place(row.mid, row, 50, inside - 54, "|cff999999" .. (d.stop < MAX_SKILL and "Stop here" or "Done") .. "|r")
        elseif d.skipped then
            Place(row.left, row, 4, 1, "")
            Place(row.mid, row, 50, inside - 54, "|cff888888Skipped: " .. #d.skipped .. (#d.skipped == 1 and " recipe" or " recipes") .. ". Click to bring back.|r")
        elseif not d.r then
            Place(row.left, row, 4, 40, "|cff999999" .. d.from .. "|r")
            Place(row.mid, row, 50, inside - 54, "|cffff8040No recipe with a price|r")
        else
            local tag = LearnText(d.r)
            if L.MissingRod(d.r) then tag = "|cffff8040rod|r" end
            Place(row.left, row, 4, 40, "|cff999999" .. d.from .. "|r")
            Place(row.mid, row, 50, costX - 54, (api.SpellName(d.r.id) or "?") .. " |cff999999x" .. d.crafts .. "|r"
                .. (tag and ("   |cff999999" .. tag .. "|r") or ""))
            Place(row.right, row, costX, 66, d.cost and Money(d.cost) or "?", true)
            if data.known and LearnText(d.r) then RowX(row):Show() end
        end
        y = y + ROW_H + 2
    end
    for i = n + 1, #rows do rows[i].data = nil; rows[i]:Hide() end
    return y
end

function ns.RefreshLevelingPanel()
    if not panel or not panel:IsShown() or not ns.db then return end
    local skills = api.ProfessionSkills()
    local prof = L.Shown(skills or {})
    local k = skills and skills[prof]
    local skill, cap = k and k[1] or 1, k and k[2] or 0
    local _, invVer = nil, 0
    if ns.InvOf then _, invVer = ns.InvOf(ns.CharKey()) end
    local wide = math.floor(panel:GetWidth() + 0.5)
    local a, b, c = L.Versions()
    local _, _, cont = api.PlayerSpot()
    local sig = table.concat({ prof, skill, cap, tostring(k ~= nil), tostring(skills ~= nil), a, b, c, invVer or 0, wide, tostring(cont),
        tostring(ns.db.settings.levelAll), tostring(ns.LevelArrowProf and ns.LevelArrowProf()) }, "|")
    if sig == drawnSig then return end
    drawnSig = sig

    data.prof, data.name, data.skill, data.known = prof, L.ProfName(prof), skill, k ~= nil
    -- Not before the game has told us the skill: it would save a route from 1.
    data.ready = skills ~= nil and #L.Book(prof).list > 0
    if data.ready then
        Update(prof, skill, cap)
    else
        data.stop, data.steps, data.tasks, data.rows, data.shop, data.skips = L.StopOf(prof), {}, {}, {}, {}, {}
        data.total, data.fees, data.shopTotal, data.better, data.gap, data.noRecipe, data.days = 0, 0, 0, nil, false, false, nil
    end
    local going = #data.steps > 0

    panel.pick:SetText(data.name)
    panel.skill:SetText(data.ready and (skill .. " |cff999999to|r") or "")
    panel.stop:SetText("Stop at " .. data.stop)
    panel.stop:SetEnabled(data.ready and skill < MAX_SKILL)
    panel.fresh:SetEnabled(data.ready and skill < data.stop)
    panel.sum:SetText(going and ("|cff999999about|r " .. Money(data.total)
        .. (data.fees > 0 and ("   |cff999999" .. Money(data.fees) .. " recipes + " .. Money(data.total - data.fees) .. " mats|r") or "")
        .. (data.gap and " |cff999999and what has no price|r" or "")) or "")
    local hint = Hint(skills)
    panel.hint:SetText(hint)
    panel.scroll:SetPoint("TOPLEFT", 4, hint ~= "" and -50 or -34)

    local w = math.max(200, wide - 34)
    panel.list:SetWidth(w)
    local y = DrawCard(w) + 12
    for _, f in ipairs({ panel.after, panel.all, panel.shopSum }) do f:SetShown(going) end
    if going then
        panel.after:ClearAllPoints()
        panel.after:SetPoint("TOPLEFT", 0, -y)
        ns.Skin.SetSelected(panel.after, not ns.db.settings.levelAll)
        ns.Skin.SetSelected(panel.all, ns.db.settings.levelAll == true)
        panel.shopSum:SetText(ns.db.settings.levelAll and ("|cff999999To buy: about|r " .. Money(data.shopTotal)) or "")
        y = y + 26
    end
    panel.list:SetHeight(DrawRows(w, y) + 8)
end
