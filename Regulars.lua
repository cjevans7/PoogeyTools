-- PoogeyTools: Regulars (repeat customers)
-- Remembers everyone who bought from you, so the Trade tab can celebrate the
-- ones who come back.
--   * A customer is someone who, in a completed trade, paid you gold, got an
--     enchant on their item, or got conjured food/water from you (counted by
--     Sales.lua's trade-complete handler, working or not). Free mats-only
--     trades don't count on their own.
--   * Trades with the same person within 2 hours of their last one are one
--     visit (the gold adds up, the visit count doesn't).
--   * Trade tab: on a regular's row (2+ visits) a star and what they pay per
--     visit, a red "no tip xN" for anyone you clicked Poor on, and a gold
--     "Back!" when they post or whisper after 2+ hours away (this session
--     only). A cheer in chat at visit 3, 5, 10, 25, 50 and 100, and a
--     special thank-you whisper for regulars (sent only by your Done / Ty
--     click).
--   * Sales tab: the Customers view lists everyone.
-- Saved account-wide in ns.db.regulars:
--   own    = { [name] = { v = visits, g = copper paid, f = first, l = last,
--                         p = times you clicked Poor (optional) } }
--   remote = { [accountId] = { [name] = same } }   copies from linked accounts
-- Names are as the Trade tab shows them (realm dropped on your own realm).
-- Linked accounts swap records through Sync.lua (HELLO's rHave, REGS
-- messages: r = { [name] = "v:g:f:l" }, plus optional p = { [name] = no-tips },
-- which older versions ignore); what's shown adds every account together. Everything received
-- is type-checked. Nothing here whispers anyone.

local _, ns = ...

local VISIT_GAP = 7200        -- trades this close together are one visit
local REGULAR_AT = 2          -- visits that make a regular (they came back)
local MAX_OWN = 1000          -- people kept per account
local MAX_FULL = 200          -- records sent per sync exchange (newest first)
local PAGE = 25               -- records per REGS message
local MAX_RECV = 60           -- records read from one received message
local MAX_ROWS = 300          -- rows drawn in the list
local MAX_POOR = 999
local ROW_H = ns.Skin.ROW_H
local STAR = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:12:12|t"
local MILESTONES = { 3, 5, 10, 25, 50, 100 }
local CHEERS = {
    [3] = "that's three visits, they're officially a regular!",
    [5] = "five visits! Your fan club has a president.",
    [10] = "TEN visits. Legend status. Maybe throw in a freebie?",
    [25] = "25 visits?! Name a goblet after them.",
    [50] = "50 visits. At this point they owe you rent... or you owe them a discount.",
    [100] = "100 visits. Frame it. Put it on the bank wall.",
}
local DEFAULT_THANKS = "Welcome back! That's visit #{n}, thanks for being a regular, king. GL!"

local rev = 0                 -- bumps on every change (the list redraws on it)
local greeted = {}            -- names that came back this session: [name] = visit # (not saved)
local list                    -- the Regulars list frame, once built

local function Num(v)
    v = tonumber(v)
    if not v or v ~= v or v == math.huge or v == -math.huge or v < 0 then return 0 end
    return math.floor(v)
end

-- A name safe to keep, print and send: no spaces or escape codes.
local function CleanName(k)
    return type(k) == "string" and #k > 0 and #k <= 48 and k:find("^[^%s|]+$") ~= nil
end

local function S()
    return ns.TradeSettings and ns.TradeSettings() or {}
end

local function AlertsOn() return S().regAlert ~= false end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
local function Store()
    local db = ns.db
    if type(db.regulars) ~= "table" then db.regulars = {} end
    local st = db.regulars
    if type(st.own) ~= "table" then st.own = {} end
    if type(st.remote) ~= "table" then st.remote = {} end
    if type(st.have) ~= "table" then st.have = {} end   -- [accountId] = newest "last seen" received
    return st
end

-- A record as read: numbers only (nil if it isn't a usable record).
local function Read(r)
    if type(r) ~= "table" then return nil end
    local v, g, f, l = Num(r.v), Num(r.g), Num(r.f), Num(r.l)
    if v < 1 then return nil end
    if f == 0 or f > l then f = l end
    return v, g, f, l
end

-- Everything known about a name, every account added together:
-- { v = visits, g = copper, f = first seen, l = last seen, p = no-tips } or nil.
local function Combined(name)
    if not ns.db or not CleanName(name) then return nil end
    local st = Store()
    local out
    local function Add(r)
        local v, g, f, l = Read(r)
        if not v then return end
        local p = math.min(Num(r.p), MAX_POOR)
        if not out then
            out = { v = v, g = g, f = f, l = l, p = p }
        else
            out.v, out.g, out.p = out.v + v, out.g + g, out.p + p
            out.f, out.l = math.min(out.f, f), math.max(out.l, l)
        end
    end
    Add(st.own[name])
    for _, acct in pairs(st.remote) do
        if type(acct) == "table" then Add(acct[name]) end
    end
    return out
end
ns.RegularInfo = Combined

-- Keeps a table at `max` people: one-time customers go first (oldest
-- first), then everyone else by when they were last seen. `keep` is never
-- dropped (the person just added).
local function Prune(tbl, max, keep)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    if n <= max then return end
    local all = {}
    for k, r in pairs(tbl) do
        local v, _, _, l = Read(r)
        all[#all + 1] = { k = k, v = v or 0, l = l or 0 }
    end
    table.sort(all, function(a, b)
        local a1, b1 = a.v <= 1, b.v <= 1
        if a1 ~= b1 then return a1 end
        if a.l ~= b.l then return a.l < b.l end
        return tostring(a.k) < tostring(b.k)
    end)
    local drop = n - max
    for _, e in ipairs(all) do
        if drop <= 0 then break end
        if e.k ~= keep then
            tbl[e.k] = nil
            drop = drop - 1
        end
    end
end

local function Changed()
    rev = rev + 1
    if list and list:IsVisible() then list.Refresh() end
end

---------------------------------------------------------------------------
-- Text helpers
---------------------------------------------------------------------------
local function Gold(copper)
    copper = Num(copper)
    if copper >= 10000 then return math.floor(copper / 10000) .. "g" end
    if copper >= 100 then return math.floor(copper / 100) .. "s" end
    return copper .. "c"
end

local function Ago(t)
    t = Num(t)
    if t == 0 then return "?" end
    local d = math.max(0, time() - t)
    if d < 3600 then return "just now" end
    if d < 86400 then return math.floor(d / 3600) .. "h ago" end
    local days = math.floor(d / 86400)
    if days == 1 then return "yesterday" end
    if days < 60 then return days .. " days ago" end
    return math.floor(days / 30) .. " months ago"
end

local function Ordinal(n)
    return "#" .. n
end

---------------------------------------------------------------------------
-- What the Trade tab asks
---------------------------------------------------------------------------
-- The visit someone is on right now: the counted visits, plus one if their
-- last one was over 2 hours ago (this visit isn't counted until a trade
-- completes). 1 for someone new.
local function VisitNow(name)
    local c = Combined(name)
    if not c then return 1 end
    if time() - c.l > VISIT_GAP then return c.v + 1 end
    return c.v
end
ns.RegularVisitNow = VisitNow

-- What goes at the start of someone's row text on the Trade tab (nil when
-- there's nothing to say): "Back!" if they came back this session, a star
-- and their gold per visit if they're a regular, "no tip xN" if you've
-- clicked Poor on them.
function ns.RegularTag(name)
    local c = Combined(name)
    if not c then return nil end
    local bits = {}
    if greeted[name] then bits[#bits + 1] = "|cffffd100Back!|r" end
    if c.v >= REGULAR_AT then
        bits[#bits + 1] = STAR .. "|cffffd100" .. Gold(c.g / c.v) .. "/visit|r"
    end
    if c.p > 0 then bits[#bits + 1] = "|cffff4040no tip x" .. c.p .. "|r" end
    if #bits == 0 then return nil end
    return table.concat(bits, " ")
end

-- Just a star, for tight spots like the Party panel's chips (nil unless
-- they're a regular: 2+ visits).
function ns.RegularBadge(name)
    local c = Combined(name)
    if not c or c.v < REGULAR_AT then return nil end
    return STAR .. " "
end

-- One tooltip line (nil for new faces). The visit number matches "Back!"
-- and the regular thank-you: the visit they're on now.
function ns.RegularLine(name)
    local c = Combined(name)
    if not c then return nil end
    local who = c.v >= REGULAR_AT and "Regular" or "Past customer"
    local n = VisitNow(name)
    local line = STAR .. " " .. who .. ": " .. (n > c.v and ("visit " .. Ordinal(n) .. " now, ") or "")
        .. c.v .. (c.v == 1 and " visit" or " visits") .. " counted, "
        .. Gold(c.g) .. " paid in all (" .. Gold(c.g / c.v) .. " per visit), last seen " .. Ago(c.l)
        .. (c.v > 1 and (", first " .. Ago(c.f)) or "") .. "."
    if c.p > 0 then
        line = line .. " |cffff4040You clicked Poor on them " .. c.p .. (c.p == 1 and " time." or " times.") .. "|r"
    end
    return line
end

-- The thank-you for `name`: your regular thank-you (Setup) on their 2nd
-- visit or later, with {n} as the visit number; otherwise `normal`.
-- Used for both the button tooltip and the click, so they always match.
function ns.RegularThanks(name, normal)
    local msg = strtrim(tostring(S().regThanks or ""))
    if msg == "" or not CleanName(name) then return normal end
    local n = VisitNow(name)
    if n < REGULAR_AT then return normal end
    return (msg:gsub("{n}", tostring(n)))
end

-- A past customer just posted on the Board or whispered you (Trade.lua):
-- marks them so their row shows "Back!" for the rest of this session.
-- Nothing is printed or sent to them.
function ns.RegularWelcome(name)
    if not ns.db or not AlertsOn() or not CleanName(name) or greeted[name] then return end
    local c = Combined(name)
    if not c then return end
    if time() - c.l < VISIT_GAP then return end   -- still the same visit
    greeted[name] = c.v + 1
end

local function Milestone(name, old, new)
    if not AlertsOn() then return end
    local hit
    for _, m in ipairs(MILESTONES) do
        if old < m and new >= m then hit = m end
    end
    if hit then
        ns.Print("|cffffd100" .. STAR .. " " .. name .. " just hit visit " .. Ordinal(hit) .. "!|r " .. CHEERS[hit])
        pcall(PlaySound, SOUNDKIT and SOUNDKIT.UI_QUEST_ROLLING_FORWARD_01 or 888)
    end
end

---------------------------------------------------------------------------
-- Counting (called by Sales.lua when a trade completes)
---------------------------------------------------------------------------
local function Pack(r)
    local v, g, f, l = Read(r)
    if not v then return nil end
    -- %.0f, not %d: %d can wrap above 2^31 on some builds.
    return string.format("%.0f:%.0f:%.0f:%.0f", v, g, f, l)
end

-- Live copy to a linked account that's online (old versions ignore it).
local function SendLive(name, r)
    local packed = Pack(r)
    if not packed or not ns.SyncSend then return end
    local msg = { type = "REGS", live = true, r = { [name] = packed } }
    local p = math.min(Num(r.p), MAX_POOR)
    if p > 0 then msg.p = { [name] = p } end
    ns.SyncSend(msg)
end

local function NoteTrade(name, gold, enchanted, food)
    gold = Num(gold)
    if gold <= 0 and not enchanted and not food then return end
    local own = Store().own
    local now = time()
    local before = Combined(name)
    local r = own[name]
    if type(r) ~= "table" or not Read(r) then
        r = { v = 0, g = 0, f = now, l = 0 }
        own[name] = r
    end
    local newVisit = Num(r.v) == 0 or now - Num(r.l) > VISIT_GAP
    if newVisit then r.v = Num(r.v) + 1 end
    r.g = Num(r.g) + gold
    if Num(r.f) == 0 then r.f = now end
    r.l = now
    Prune(own, MAX_OWN, name)
    Changed()
    if newVisit then
        local after = Combined(name)
        Milestone(name, before and before.v or 0, after and after.v or 0)
    end
    SendLive(name, r)
end

-- You clicked Poor on them (Trade.lua): one more no-tip on their record.
-- Someone with no record yet (a free portal, say) becomes a customer with
-- one visit. "Last seen" moves to now only within their current visit, so
-- a Poor click never swallows their next real visit.
local function NotePoor(name)
    local own = Store().own
    local now = time()
    local r = own[name]
    if type(r) ~= "table" or not Read(r) then
        r = { v = 1, g = 0, f = now, l = now }
        own[name] = r
    elseif now - Num(r.l) <= VISIT_GAP then
        r.l = now
    end
    r.p = math.min(Num(r.p) + 1, MAX_POOR)
    Prune(own, MAX_OWN, name)
    Changed()
    SendLive(name, r)
end

function ns.RegularsNotePoor(name)
    if not ns.db or not CleanName(name) then return end
    local ok, err = pcall(NotePoor, name)
    if not ok then ns.ReportError(err) end
end

function ns.RegularsNoteTrade(name, gold, enchanted, food)
    if not ns.db or not CleanName(name) then return end
    -- Errors stay here: the caller still has its own counting to do.
    local ok, err = pcall(NoteTrade, name, gold, enchanted, food)
    if not ok then ns.ReportError(err) end
end

---------------------------------------------------------------------------
-- Sync (Sync.lua checks the link first)
---------------------------------------------------------------------------
-- The newest "last seen" ever received from an account: it sends only newer
-- ones. Kept apart from the records, so someone you took off the list
-- doesn't come back until they trade there again.
function ns.RegularsHave(account)
    if type(account) ~= "string" then return 0 end
    return Num(Store().have[account])
end

-- Our own records seen after `since`, oldest first (so the other side's
-- "newest received" moves forward page by page), as REGS pages.
function ns.RegularsFull(since)
    since = Num(since)
    local picked = {}
    for k, r in pairs(Store().own) do
        local v, _, _, l = Read(r)
        if v and l > since and CleanName(k) then picked[#picked + 1] = { k = k, l = l } end
    end
    table.sort(picked, function(a, b)
        if a.l ~= b.l then return a.l < b.l end
        return a.k < b.k
    end)
    local pages, page, n = {}, nil, 0
    for i = 1, math.min(#picked, MAX_FULL) do
        if not page or n >= PAGE then
            page, n = { r = {} }, 0
            pages[#pages + 1] = page
        end
        local r = Store().own[picked[i].k]
        page.r[picked[i].k] = Pack(r)
        local p = math.min(Num(r.p), MAX_POOR)
        if p > 0 then
            page.p = page.p or {}
            page.p[picked[i].k] = p
        end
        n = n + 1
    end
    return pages
end

local function Merge(_, p)
    if type(p.account) ~= "string" or p.account == ns.db.accountId or type(p.r) ~= "table" then return end
    local st = Store()
    local acct = st.remote[p.account]
    if type(acct) ~= "table" then
        acct = {}
        st.remote[p.account] = acct
    end
    -- Optional no-tip counts (newer versions only), read for names in r.
    local poor = type(p.p) == "table" and p.p or nil
    local n, any, newest = 0, false, Num(st.have[p.account])
    for k, packed in pairs(p.r) do
        n = n + 1
        if n > MAX_RECV then break end
        if CleanName(k) and type(packed) == "string" then
            local v, g, f, l = packed:match("^(%d+):(%d+):(%d+):(%d+)$")
            v, g, f, l = Num(v), Num(g), Num(f), Num(l)
            if v >= 1 and l > 0 then
                if f == 0 or f > l then f = l end
                -- A message without p (an older version) keeps the count we had.
                local old = acct[k]
                local pc = (type(old) == "table") and Num(old.p) or 0
                if poor and poor[k] ~= nil then pc = Num(poor[k]) end
                pc = math.min(pc, MAX_POOR)
                acct[k] = { v = v, g = g, f = f, l = l, p = pc > 0 and pc or nil }
                any = true
                -- A live copy doesn't move it: older records may still be on their way.
                if l > newest and not p.live then newest = l end
            end
        end
    end
    if any then
        st.have[p.account] = newest
        Prune(acct, MAX_OWN)
        Changed()
    end
end

ns.On("PLAYER_LOGIN", function()
    if ns.SyncRegister then ns.SyncRegister("REGS", Merge) end
end)

---------------------------------------------------------------------------
-- The Customers list (a view on the Sales tab, placed by Sales.lua)
---------------------------------------------------------------------------
-- id, title, width, header tooltip. "nopay" shows only when someone has one.
local COLS = {
    { "name", "Customer", 150, "Everyone who paid you, or got an enchant or food from you, on both accounts. "
        .. "Click to whisper, Alt-click or X to take them off." },
    { "visits", "Visits", 52, "Visits counted (trades within 2 hours of each other are one visit)." },
    { "paid", "Paid", 64, "All gold they've paid you." },
    { "per", "Per visit", 64, "Gold per visit, on average." },
    { "nopay", "No tip", 52, "Times you clicked Poor on them." },
    { "seen", "Last seen", 96, "When they last traded you (or you clicked Poor)." },
}

local function Everyone()
    local names = {}
    local st = Store()
    for k in pairs(st.own) do names[k] = true end
    for _, acct in pairs(st.remote) do
        if type(acct) == "table" then
            for k in pairs(acct) do names[k] = true end
        end
    end
    local out = {}
    for k in pairs(names) do
        local c = Combined(k)
        if c then
            c.name = k
            out[#out + 1] = c
        end
    end
    table.sort(out, function(a, b)
        if a.v ~= b.v then return a.v > b.v end
        if a.g ~= b.g then return a.g > b.g end
        return a.name < b.name
    end)
    return out
end

-- Takes someone off the list on this account (your copy of the linked
-- account's record too; it comes back if they trade there again).
local function Forget(name)
    local st = Store()
    st.own[name] = nil
    for _, acct in pairs(st.remote) do
        if type(acct) == "table" then acct[name] = nil end
    end
    greeted[name] = nil
    Changed()
    ns.Print(name .. " taken off your customers.")
end

local function RowTooltip(row)
    local c = row.entry
    if not c then return end
    GameTooltip:SetOwner(row, "ANCHOR_CURSOR")
    GameTooltip:AddLine(c.name)
    local line = ns.RegularLine(c.name)
    if line then GameTooltip:AddLine(line, 1, 0.82, 0, true) end
    local normal = strtrim(tostring(S().thanks or ""))
    local nextMsg = normal ~= "" and ns.RegularThanks(c.name, normal) or nil
    if nextMsg then
        GameTooltip:AddLine("Next Done / Ty thank-you: \"" .. nextMsg .. "\"", 0.6, 0.8, 1, true)
    end
    GameTooltip:AddLine("Click to whisper " .. c.name .. ". Alt-click (or the X) takes them off this list.",
        0.5, 0.8, 1, true)
    GameTooltip:Show()
end

local function HeadTip(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine(self.title, 1, 0.82, 0)
    GameTooltip:AddLine(self.tip, 1, 1, 1, true)
    GameTooltip:Show()
end

local function CreateRow(box, i)
    local row = CreateFrame("Button", nil, box.content)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.cells = {}
    for c in ipairs(COLS) do
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        row.cells[c] = fs
    end
    -- Remove: a red X at the right end (one click, like the Trade tab's).
    row.x = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    row.x:SetSize(20, 20)
    row.x:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.x:SetScript("OnClick", ns.Safe(function()
        if row.entry then
            GameTooltip:Hide()
            Forget(row.entry.name)
        end
    end))
    row.x:SetScript("OnEnter", function(self)
        if not row.entry then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Take " .. row.entry.name .. " off your customers (on this account). "
            .. "They come back if they trade with you again.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.x:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Close(row.x)
    row:SetScript("OnClick", ns.Safe(function()
        local c = row.entry
        if not c then return end
        if IsAltKeyDown and IsAltKeyDown() then
            GameTooltip:Hide()
            Forget(c.name)
        elseif ChatFrame_SendTell then
            ChatFrame_SendTell(c.name)
        elseif ChatFrame_OpenChat then
            ChatFrame_OpenChat("/w " .. c.name .. " ")
        end
    end))
    row:SetScript("OnEnter", RowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Row(row)
    ns.Skin.Fonts(row, 0)
    box.rows[i] = row
    return row
end

-- Places the header and every row's cells, skipping hidden columns.
local function Layout(box, show)
    local key = ""
    for c in ipairs(COLS) do key = key .. (show[c] and "1" or "0") end
    if box.layoutKey == key and box.laidRows == #box.rows then return end
    box.layoutKey, box.laidRows = key, #box.rows
    local x = 2
    for c, col in ipairs(COLS) do
        local h = box.heads[c]
        h:ClearAllPoints()
        h:SetShown(show[c])
        if show[c] then
            h:SetPoint("TOPLEFT", box, "TOPLEFT", x, -(ns.Skin.TILE_H + 8))
            for _, row in ipairs(box.rows) do
                local fs = row.cells[c]
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", x, 0)
                fs:SetWidth(col[3] - 4)
            end
            x = x + col[3]
        end
        for _, row in ipairs(box.rows) do row.cells[c]:SetShown(show[c]) end
    end
end

-- Built once by Sales.lua; it places the frame and calls Refresh.
function ns.CreateRegularsList(parent)
    if list then return list end
    local box = CreateFrame("Frame", nil, parent)
    box:Hide()
    -- Stat tiles.
    box.tiles = {}
    local tiles = { { "count", "customers" }, { "back", "came back" }, { "top", "top fan" }, { "avg", "avg / visit" } }
    local tips = {
        count = { "Customers", "Everyone who paid you, or got an enchant or food from you, on both accounts." },
        back = { "Came back", "Customers with 2 or more visits: your regulars (they get the star)." },
        top = { "Top fan", "Your customer with the most visits." },
        avg = { "Gold per visit", "All gold paid by everyone, divided by all their visits." },
    }
    for i, t in ipairs(tiles) do
        local tile = ns.Skin.Tile(box, t[2])
        tile:SetPoint("TOPLEFT", 4 + (i - 1) * (ns.Skin.TILE_W + ns.Skin.TILE_GAP), 0)
        local tip = tips[t[1]]
        tile:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(tip[1], 1, 0.82, 0)
            GameTooltip:AddLine(tip[2], 1, 1, 1, true)
            if t[1] == "top" and box.topName then GameTooltip:AddLine(box.topName, 1, 1, 1) end
            GameTooltip:Show()
        end)
        tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
        box.tiles[t[1]] = tile
    end
    box.heads = {}
    for c, col in ipairs(COLS) do
        local h = CreateFrame("Frame", nil, box)
        h:SetSize(col[3], 14)
        h:EnableMouse(true)
        h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        h.text:SetAllPoints()
        h.text:SetJustifyH("LEFT")
        h.text:SetText(col[2])
        h.title, h.tip = col[2], col[4]
        h:SetScript("OnEnter", HeadTip)
        h:SetScript("OnLeave", function() GameTooltip:Hide() end)
        box.heads[c] = h
    end
    local headY = ns.Skin.TILE_H + 8
    box.scroll = CreateFrame("ScrollFrame", "PoogeyToolsRegularsScroll", box, "UIPanelScrollFrameTemplate")
    box.scroll:SetPoint("TOPLEFT", 0, -(headY + 16))
    box.scroll:SetPoint("BOTTOMRIGHT", -22, 0)
    box.content = CreateFrame("Frame", nil, box.scroll)
    box.content:SetSize(1, 1)
    box.scroll:SetScrollChild(box.content)
    box.scroll:SetScript("OnSizeChanged", function(_, w) box.content:SetWidth(w) end)
    box.rows = {}
    box.empty = box:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    box.empty:SetPoint("TOPLEFT", 4, -(headY + 20))
    box.empty:SetPoint("RIGHT", box, "RIGHT", -4, 0)
    box.empty:SetJustifyH("LEFT")
    box.empty:SetText("No customers yet. Anyone who pays you, or gets an enchant or food from you "
        .. "in a trade, lands here. Get out there and sell something!")

    function box.Refresh()
        if not ns.db then return end
        -- Redrawn when something changed, or hourly for the "last seen" ages.
        local sig = rev .. "|" .. date("%Y-%m-%d %H")
        if box.drawn == sig then return end
        box.drawn = sig
        local all = Everyone()
        local back, gold, visits, anyPoor = 0, 0, 0, false
        for _, c in ipairs(all) do
            if c.v >= REGULAR_AT then back = back + 1 end
            gold, visits = gold + c.g, visits + c.v
            if c.p > 0 then anyPoor = true end
        end
        local top = all[1]
        box.tiles.count.num:SetText(#all)
        box.tiles.back.num:SetText(back)
        box.tiles.top.num:SetText((top and top.v >= REGULAR_AT) and (STAR .. top.v) or "-")
        box.topName = (top and top.v >= REGULAR_AT) and (top.name .. ": " .. top.v .. " visits") or nil
        box.tiles.avg.num:SetText(visits > 0 and Gold(gold / visits) or "-")
        local n = math.min(#all, MAX_ROWS)
        for i = 1, n do
            if not box.rows[i] then CreateRow(box, i) end
        end
        local show = {}
        for c, col in ipairs(COLS) do show[c] = col[1] ~= "nopay" or anyPoor end
        Layout(box, show)
        for i = 1, n do
            local c = all[i]
            local row = box.rows[i]
            row.entry = c
            local cells = row.cells
            local reg = c.v >= REGULAR_AT
            cells[1]:SetText((reg and (STAR .. " ") or "     ") .. c.name)
            cells[2]:SetText(reg and ("|cffffd100" .. c.v .. "|r") or c.v)
            cells[3]:SetText(Gold(c.g))
            cells[4]:SetText(Gold(c.g / math.max(1, c.v)))
            cells[5]:SetText(c.p > 0 and ("|cffff4040" .. c.p .. "|r") or "")
            cells[6]:SetText(Ago(c.l))
            row:Show()
        end
        for i = n + 1, #box.rows do box.rows[i]:Hide() end
        box.content:SetHeight(math.max(1, n * ROW_H))
        box.empty:SetShown(#all == 0)
    end
    box:SetScript("OnShow", function() box.drawn = nil; box.Refresh() end)
    ns.Skin.Scroll(box.scroll)
    ns.Skin.Fonts(box, 1)
    for _, t in pairs(box.tiles) do ns.Skin.Font(t.num, 16) end
    list = box
    return box
end

ns.RegularsDefaultThanks = DEFAULT_THANKS

ns.AddCommand("regulars", "open your repeat customers (the Customers view on the Sales tab)", function()
    if ns.ShowSalesView then ns.ShowSalesView("customers") end
end)
