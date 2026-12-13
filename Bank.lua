-- PoogeyTools: Bank
-- "What's in my bank": what each character has in its bank and bags, saved
-- when you open the bank (bags: whenever they change), shared with your
-- linked accounts and PCs, and shown in one searchable list on the Bank view (Characters tab).
--
-- Saved in ns.db.inv[charKey] (not on the character record: Sync replaces
-- those whole when they come from another install):
--   { rev = number (bumped on every change), owner = account id,
--     bags = { [itemID] = count }, bagsAt = time,
--     bank = { [itemID] = count } or nil (never opened), bankAt = time }
-- Items are grouped by item ID, so "of the Monkey" and "of the Bear"
-- versions of an item count as one.

local _, ns = ...
local api = ns.API

local BANK = BANK_CONTAINER or -1
local NBAGS = NUM_BAG_SLOTS or 4
local NBANK = NUM_BANKBAGSLOTS or 6
local MAX_ROWS = 300          -- rows drawn at most; the search narrows it down
local ROW_H = ns.Skin.ROW_H

local dataVer = 0             -- bumped whenever any snapshot changes (redraw)

local function Store()
    if type(ns.db.inv) ~= "table" then ns.db.inv = {} end
    return ns.db.inv
end

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------
-- Adds up the items in a list of bag containers: itemID -> count. The
-- second result is false when nothing could be read, or when some slots
-- are full but their items aren't loaded yet (right after login): then
-- the caller keeps the old snapshot instead of saving a partial one.
local function ScanContainers(list)
    local items, any = {}, false
    for _, bag in ipairs(list) do
        local n = api.BagSlots(bag)
        if n > 0 then any = true end
        local found = 0
        for slot = 1, n do
            local it = api.BagItem(bag, slot)
            local id, count = it and it.id, it and it.count
            if type(id) == "number" and type(count) == "number"
                and not api.IsSecret(id) and not api.IsSecret(count) and id > 0 and count > 0 then
                items[id] = (items[id] or 0) + count
                found = found + 1
            end
        end
        local free = api.BagFreeSlots(bag)
        if free and found < n - free then return items, false end
    end
    return items, any
end

local function BagList()
    local l = {}
    for b = 0, NBAGS do l[#l + 1] = b end
    return l
end

local function BankList()
    local l = { BANK }
    for b = NBAGS + 1, NBAGS + NBANK do l[#l + 1] = b end
    return l
end

local function SameItems(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for id, n in pairs(a) do if b[id] ~= n then return false end end
    for id in pairs(b) do if a[id] == nil then return false end end
    return true
end

local QueueLive   -- defined below (sync): QueueLive(which)

-- Stores this character's bags or bank. A bank visit always counts as a
-- change (its "last seen" time should reach the other PC too); bags only
-- when what's in them changed.
local function Save(which, items)
    local _, key = ns.CurrentChar()
    local inv = Store()
    local e = inv[key]
    if type(e) ~= "table" then
        e = {}
        inv[key] = e
    end
    local now = time()
    e.owner = ns.db.accountId
    e[which .. "At"] = now
    if which == "bank" or not SameItems(e[which], items) then
        e[which] = items
        local old = tonumber(e.rev) or 0
        e.rev = (now > old) and now or (old + 1)
        dataVer = dataVer + 1
        QueueLive(which)
    end
end

local bankOpen = false

local Later        -- defined below
local bagTries = 0
local function ScanBags()
    local items, ok = ScanContainers(BagList())
    if ok then
        bagTries = 0
        Save("bags", items)
    elseif bagTries < 3 then
        -- Items still loading (just after login): try again shortly.
        bagTries = bagTries + 1
        Later("bagsRetry", 5, ScanBags)
    end
end

-- closing: the last look as the bank closes. If it suddenly reads empty
-- while the saved bank wasn't, the game has already let go of it: keep
-- the saved one.
local function ScanBank(closing)
    if not bankOpen then return end
    -- The bank's own slots read as 0 when it isn't really open: keep the
    -- old snapshot rather than save an empty bank.
    if api.BagSlots(BANK) <= 0 then return end
    local items, ok = ScanContainers(BankList())
    if not ok then return end
    if closing and next(items) == nil then
        local e = Store()[ns.CharKey()]
        if type(e) == "table" and type(e.bank) == "table" and next(e.bank) ~= nil then return end
    end
    Save("bank", items)
end

-- One timer per job, so a burst of BAG_UPDATEs scans once.
local pending = {}
Later = function(job, delay, fn)
    if pending[job] then return end
    pending[job] = true
    C_Timer.After(delay, ns.Safe(function()
        pending[job] = nil
        fn()
    end))
end

ns.On("PLAYER_LOGIN", function()
    Later("bags", 5, ScanBags)
end)

ns.On("BAG_UPDATE", function()
    Later("bags", 2, ScanBags)
    if bankOpen then Later("bank", 1, ScanBank) end
end)

ns.On("BANKFRAME_OPENED", function()
    bankOpen = true
    Later("bank", 0.5, ScanBank)
end)

ns.On("PLAYERBANKSLOTS_CHANGED", function()
    if bankOpen then Later("bank", 1, ScanBank) end
end)

ns.On("BANKFRAME_CLOSED", function()
    -- The bank is still readable while this event runs: take a last look.
    if bankOpen then
        ScanBank(true)
        bankOpen = false
    end
end)

ns.On("PLAYER_LOGOUT", function()
    ScanBags()
end)

---------------------------------------------------------------------------
-- Sync: one INV message per character
--   { key, o = owner account, r = rev, ga = bagsAt, ba = bankAt,
--     d = "id:bags:bank;id:bags:bank;..." }   (ba missing = bank never seen)
-- HELLO's iHave = { [key] = rev } (Sync.lua); the other side answers with
-- every snapshot it holds that's newer. Old versions ignore both.
---------------------------------------------------------------------------
local function Payload(key, e)
    if type(e) ~= "table" or type(e.rev) ~= "number" then return nil end
    local ids = {}
    local bags = type(e.bags) == "table" and e.bags or {}
    local bank = type(e.bank) == "table" and e.bank or {}
    for id in pairs(bags) do ids[id] = true end
    for id in pairs(bank) do ids[id] = true end
    local parts = {}
    for id in pairs(ids) do
        if type(id) == "number" then
            parts[#parts + 1] = id .. ":" .. (tonumber(bags[id]) or 0) .. ":" .. (tonumber(bank[id]) or 0)
        end
    end
    return { type = "INV", key = key, o = type(e.owner) == "string" and e.owner or nil, r = e.rev,
        ga = tonumber(e.bagsAt), ba = type(e.bank) == "table" and tonumber(e.bankAt) or nil,
        d = table.concat(parts, ";") }
end

-- What we hold, for HELLO: { [key] = rev }.
function ns.InvHave()
    local have = {}
    if not ns.db then return have end
    for key, e in pairs(Store()) do
        if type(key) == "string" and type(e) == "table" and type(e.rev) == "number" then have[key] = e.rev end
    end
    return have
end

-- Every snapshot newer than what the other side holds, except the ones
-- that belong to that install (it has the real thing), and only for
-- characters we know (a renamed or merged character's old key is skipped).
function ns.InvFull(theirs, account)
    local out = {}
    if type(theirs) ~= "table" then return out end
    for key, e in pairs(Store()) do
        local t = tonumber(theirs[key]) or -1
        if type(key) == "string" and type(e) == "table" and type(e.rev) == "number" and e.rev > t
            and e.owner ~= account and type(ns.db.chars[key]) == "table" then
            local p = Payload(key, e)
            if p then out[#out + 1] = p end
        end
    end
    return out
end

local MAX_ITEMS = 600   -- different items per character taken from sync

local function Merge(_, p)
    local key, rev = p.key, tonumber(p.r)
    if type(key) ~= "string" or #key > 80 or not key:match("^.+%-[^%-]+$") then return end
    if not rev or type(p.d) ~= "string" or #p.d > 30000 then return end
    -- The character you're on is read from the game, never from sync.
    if key == ns.CharKey() then return end
    local deletedAt = ns.db.deleted and ns.db.deleted[key]
    if type(deletedAt) == "number" and rev <= deletedAt then return end
    local inv = Store()
    local e = inv[key]
    if type(e) == "table" and (tonumber(e.rev) or 0) >= rev then return end
    local bags, bank = {}, {}
    local n = 0
    for id, g, b in p.d:gmatch("(%d+):(%d+):(%d+)") do
        n = n + 1
        if n > MAX_ITEMS then break end
        id, g, b = tonumber(id), tonumber(g), tonumber(b)
        if id and id > 0 and id < 10000000 then
            if g and g > 0 and g < 1000000 then bags[id] = g end
            if b and b > 0 and b < 1000000 then bank[id] = b end
        end
    end
    local owner = p.o
    if not (type(owner) == "string" and #owner <= 32 and owner:match("^%x+$")) then owner = p.account end
    -- A PC that has never seen this character's bank sends none: keep the
    -- bank we have if it's newer than the one that came in.
    local bankAt = tonumber(p.ba)
    local newBank = bankAt and bank or nil
    if type(e) == "table" and type(e.bank) == "table" and type(e.bankAt) == "number"
        and (not bankAt or e.bankAt > bankAt) then
        newBank, bankAt = e.bank, e.bankAt
    end
    inv[key] = { rev = rev, owner = owner, bags = bags, bagsAt = tonumber(p.ga),
        bank = newBank, bankAt = bankAt }
    dataVer = dataVer + 1
    if ns.RefreshUI then ns.RefreshUI() end
end

if ns.SyncRegister then ns.SyncRegister("INV", Merge) end

-- Live updates of the character you're on, picked up by Sync.lua's live
-- tick (ns.InvLive) and sent only to installs that understand them. A bank
-- visit goes out at the next tick; bag changes at most every BAG_GAP
-- seconds, so farming doesn't keep the sync queue busy.
local BAG_GAP, BANK_GAP = 180, 20
local lastSent, dueAt = -BAG_GAP, nil
QueueLive = function(which)
    local now = GetTime()
    local due = math.max(now, lastSent + ((which == "bank") and BANK_GAP or BAG_GAP))
    if not dueAt or due < dueAt then dueAt = due end
end

function ns.InvLive()
    if not dueAt or GetTime() < dueAt or not ns.db then return nil end
    dueAt = nil
    lastSent = GetTime()
    local key = ns.CharKey()
    return Payload(key, Store()[key])
end
-- A deleted character's snapshot goes with it (Core.lua's ns.DeleteChar).
function ns.InvForget(key)
    if ns.db and type(ns.db.inv) == "table" then ns.db.inv[key] = nil end
    dataVer = dataVer + 1
end

---------------------------------------------------------------------------
-- Item names, icons and prices
---------------------------------------------------------------------------
local itemInfo, namesKnown = {}, 0   -- id -> { name, q, icon, link } once the game knows it

local function Info(id)
    local i = itemInfo[id]
    if i then return i end
    local d = api.ItemDetails(id)
    if type(d.name) == "string" and not api.IsSecret(d.name) then
        local link
        if GetItemInfo then
            local ok, _, l = pcall(GetItemInfo, id)
            if ok and type(l) == "string" and not api.IsSecret(l) then link = l end
        end
        i = { name = d.name, lname = d.name:lower(), q = d.quality, icon = d.icon, link = link }
        itemInfo[id] = i
        namesKnown = namesKnown + 1
        return i
    end
    -- Not loaded yet (GetItemInfo above asked the server for it).
    return { icon = d.icon }
end

-- Names arrive from the server a moment after they're asked for: redraw
-- then (once per burst).
ns.On("GET_ITEM_INFO_RECEIVED", function()
    Later("names", 0.5, function()
        dataVer = dataVer + 1
        if ns.RefreshBankPanel then ns.RefreshBankPanel() end
    end)
end)

local function QualityHex(q)
    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if type(c) == "table" and type(c.hex) == "string" then return c.hex end
    return "|cffffffff"
end

local prices, pricesAt = {}, 0       -- id -> copper or false, refreshed every minute
local function Price(id)
    if GetTime() - pricesAt > 60 then
        wipe(prices)
        pricesAt = GetTime()
    end
    local p = prices[id]
    if p == nil then
        local i = itemInfo[id]
        p = ns.AHPrice and ns.AHPrice(i and i.link, id) or false
        if type(p) ~= "number" or api.IsSecret(p) then p = false end
        prices[id] = p
    end
    return p or nil
end

local function GoldText(v)
    if v >= 10000 then return (ns.FormatMoney(v - v % 10000):gsub(" .*$", "")) end
    return ns.FormatMoney(v)
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local panel
local drawnSig
local query = ""

local SCOPES = {
    { "all", "All", "Show what's in each character's bank and bags together." },
    { "bank", "Bank", "Show only what's in the banks." },
    { "bags", "Bags", "Show only what's in the bags." },
}

local COLUMNS = {
    { "item", "Item", 210, false, "Every item your characters have. Hover a row for who has it; shift-click puts its link in an open chat box." },
    { "total", "Total", 52, true, "How many of it all your characters have together." },
    { "bank", "Bank", 48, true, "How many are in banks." },
    { "bags", "Bags", 48, true, "How many are in bags." },
    { "value", "AH value", 84, true, "Total count times its price from your last Auctionator scan. Soulbound items count too, even though they can't be sold." },
    { "where", "Who has it", 0, false, "The characters that have it, most first. Hover the row for the full list." },
}
local PAD = 12

local function Scope()
    local s = ns.db.settings.bankScope
    if s == "bank" or s == "bags" then return s end
    return "all"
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

local function CharName(key, c)
    if type(c) == "table" then return ns.ClassColored(ns.CharFullName(c, key), c.class) end
    -- Not in the character list (yet): show the name part of "Realm-Name".
    return (key:match("([^%-]+)$")) or key
end

local function RowEnter(self)
    local r = self.data
    if not r then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if not pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. r.id) then
        GameTooltip:AddLine(r.name or ("item #" .. r.id))
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Your characters have " .. r.total .. ":", 1, 0.82, 0)
    local now = time()
    for _, h in ipairs(r.holders) do
        local parts = {}
        if h.bank > 0 then parts[#parts + 1] = h.bank .. " in bank" end
        if h.bags > 0 then parts[#parts + 1] = h.bags .. " in bags" end
        local seen = h.bankAt and (h.bank > 0) and ("  |cff888888bank seen " .. ns.TimeAgo(h.bankAt) .. "|r") or ""
        if h.bankAt and now - h.bankAt < 60 then seen = "" end
        GameTooltip:AddDoubleLine(h.label, table.concat(parts, ", ") .. seen, 1, 1, 1, 1, 1, 1)
    end
    if r.price then
        GameTooltip:AddLine("AH: " .. ns.FormatMoney(r.price) .. " each, " .. ns.FormatMoney(r.price * r.total) .. " for all", 0.7, 0.7, 0.7)
    end
    GameTooltip:AddLine("Shift-click: link it in an open chat box.", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function RowClick(self)
    local r = self.data
    local i = r and itemInfo[r.id]
    if i and i.link and HandleModifiedItemClick then
        pcall(HandleModifiedItemClick, i.link)
    end
end

local function SetupRow(i)
    local row = CreateFrame("Button", nil, panel.list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", panel.list, "RIGHT", 0, 0)
    row.hl = row:CreateTexture(nil, "BORDER")
    row.hl:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.hl:SetVertexColor(1, 1, 1, 0.06)
    row.hl:SetAllPoints()
    row.hl:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ROW_H - 4, ROW_H - 4)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.cells = {}
    for c = 1, #COLUMNS do
        local fs = Text(row)
        if COLUMNS[c][4] then fs:SetJustifyH("RIGHT") end
        row.cells[c] = fs
    end
    row:SetScript("OnEnter", function(self) self.hl:Show(); RowEnter(self) end)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
    row:SetScript("OnClick", RowClick)
    ns.Skin.Fonts(row, 1)
    return row
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(panel)
    local TW, TG = ns.Skin.TILE_W, ns.Skin.TILE_GAP

    panel.tiles = {}
    for i, t in ipairs({ { "items", "items" }, { "value", "AH value" }, { "banks", "banks seen" } }) do
        local tile = ns.Skin.Tile(panel, t[2])
        tile:SetPoint("TOPLEFT", 4 + (i - 1) * (TW + TG), -2)
        tile.id = t[1]
        Tip(tile, function(self) return panel.tileTips and panel.tileTips[self.id] end)
        panel.tiles[t[1]] = tile
    end

    -- All / Bank / Bags switch, top right.
    panel.scopes = {}
    for i, s in ipairs(SCOPES) do
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetSize(44, 20)
        b:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4 - (#SCOPES - i) * 48, -6)
        b:SetText(s[2])
        b:SetScript("OnClick", function()
            ns.db.settings.bankScope = (s[1] ~= "all") and s[1] or nil
            ns.RefreshBankPanel()
        end)
        Tip(b, { s[2], s[3] })
        ns.Skin.Button(b)
        panel.scopes[s[1]] = b
    end

    -- Search box.
    local label = Text(panel, "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 8, -40)
    label:SetText("Search:")
    local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    box:SetAutoFocus(false)
    box:SetSize(170, 20)
    box:SetPoint("LEFT", label, "RIGHT", 10, 0)
    box:SetMaxLetters(40)
    box:SetScript("OnTextChanged", function(self)
        query = strtrim(self:GetText() or ""):lower()
        ns.RefreshBankPanel()
    end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    Tip(box, { "Search", "Type part of an item's name to find it on every character.",
        "Or type the start of a character's name (3 letters or more) to list only what that character has.",
        "Escape clears it." })
    ns.Skin.Edit(box)
    panel.box = box
    panel.hint = Text(panel)
    panel.hint:SetPoint("LEFT", box, "RIGHT", 10, 0)
    panel.hint:SetPoint("RIGHT", panel, "TOPRIGHT", -8, -46)
    panel.hint:SetTextColor(0.6, 0.6, 0.6)

    panel.heads = {}
    for c, col in ipairs(COLUMNS) do
        local h = CreateFrame("Frame", nil, panel)
        h:SetSize(math.max(col[3], 10), 14)
        h.text = Text(h, "GameFontNormalSmall")
        h.text:SetAllPoints()
        h.text:SetText(col[2])
        if col[4] then h.text:SetJustifyH("RIGHT") end
        Tip(h, { col[2], col[5] })
        panel.heads[c] = h
    end

    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsBankScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -80)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(1, 1)
    scroll:SetScrollChild(list)
    ns.Skin.Scroll(scroll)
    panel.scroll, panel.list, panel.rows = scroll, list, {}

    panel.empty = Text(list)
    panel.empty:SetPoint("TOPLEFT", 4, -4)
    if panel.empty.SetWordWrap then panel.empty:SetWordWrap(true) end
    return panel
end

function ns.CreateBankPanel(parent)
    if not panel then
        Build(parent)
        if query ~= "" then panel.box:SetText(query) end
    end
    ns.Skin.Fonts(panel, 3)
    for _, t in pairs(panel.tiles) do ns.Skin.Font(t.num, 16) end
    return panel
end

-- Puts text in the search box (for /poogey bank <search>).
function ns.SetBankSearch(text)
    if panel then panel.box:SetText(text or "") else query = strtrim(text or ""):lower() end
end

-- Characters shown: every visible character with a snapshot. A snapshot
-- without a character record (renamed, deleted or merged) isn't shown.
local function Characters()
    local list = {}
    for key, e in pairs(Store()) do
        local c = ns.db.chars[key]
        if type(key) == "string" and type(e) == "table" and type(c) == "table" and ns.IsVisible(key, c) then
            list[#list + 1] = { key = key, c = c, e = e, name = ns.CharFullName(c, key) }
        end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function ns.RefreshBankPanel()
    if not panel or not panel:IsShown() or not ns.db then return end
    local scope = Scope()
    local width = math.floor(panel.scroll:GetWidth() + 0.5)
    local hidden = 0
    if type(ns.db.settings.hiddenChars) == "table" then
        for _ in pairs(ns.db.settings.hiddenChars) do hidden = hidden + 1 end
    end
    local sig = table.concat({ dataVer, scope, query, width, namesKnown, hidden,
        tostring(ns.db.settings.currentRealmOnly), math.floor(time() / 60) }, "|")
    for k, b in pairs(panel.scopes) do ns.Skin.SetSelected(b, k == scope) end
    if sig == drawnSig then return end
    drawnSig = sig

    -- Which characters: all, or the ones whose name starts with the search.
    local chars = Characters()
    local only
    if #query >= 3 then
        for _, ch in ipairs(chars) do
            local first = (ch.c and type(ch.c.name) == "string" and ch.c.name or ch.name):lower()
            if first:sub(1, #query) == query or ch.name:lower():sub(1, #query) == query then
                only = only or {}
                only[ch.key] = ch
            end
        end
    end

    -- Add up every item.
    local byId = {}
    local banksSeen, oldestBank = 0, nil
    for _, ch in ipairs(chars) do
        local e = ch.e
        if type(e.bankAt) == "number" and type(e.bank) == "table" then
            banksSeen = banksSeen + 1
            if not oldestBank or e.bankAt < oldestBank then oldestBank = e.bankAt end
        end
        if not only or only[ch.key] then
            local label = ch.c and ns.ClassColored(ch.name, ch.c.class) or CharName(ch.key)
            local function Add(t, field)
                if type(t) ~= "table" then return end
                for id, n in pairs(t) do
                    if type(id) == "number" and type(n) == "number" and n > 0 then
                        local r = byId[id]
                        if not r then
                            r = { id = id, total = 0, bank = 0, bags = 0, holders = {}, by = {} }
                            byId[id] = r
                        end
                        local h = r.by[ch.key]
                        if not h then
                            h = { label = label, short = ch.c and type(ch.c.name) == "string" and ch.c.name or label,
                                class = ch.c and ch.c.class, bank = 0, bags = 0, bankAt = e.bankAt }
                            r.by[ch.key] = h
                            r.holders[#r.holders + 1] = h
                        end
                        h[field] = h[field] + n
                        r[field] = r[field] + n
                        r.total = r.total + n
                    end
                end
            end
            if scope ~= "bags" then Add(e.bank, "bank") end
            if scope ~= "bank" then Add(e.bags, "bags") end
        end
    end

    -- Filter by name, sort, price.
    local list, totalValue, priced, nItems = {}, 0, 0, 0
    for id, r in pairs(byId) do
        local i = Info(id)
        r.name = i.name
        r.q, r.icon = i.q, i.icon
        if only or query == "" or (i.lname and i.lname:find(query, 1, true)) then
            nItems = nItems + 1
            r.price = Price(id)
            if r.price then
                r.value = r.price * r.total
                totalValue = totalValue + r.value
                priced = priced + 1
            end
            list[#list + 1] = r
        end
    end
    table.sort(list, function(a, b)
        if a.total ~= b.total then return a.total > b.total end
        local an, bn = a.name or "~", b.name or "~"
        if an ~= bn then return an < bn end
        return a.id < b.id
    end)

    -- Tiles.
    local tiles = panel.tiles
    tiles.items.num:SetText(tostring(nItems))
    tiles.value.num:SetText(priced > 0 and GoldText(totalValue) or "-")
    tiles.banks.num:SetText(banksSeen .. "/" .. #chars)
    local bankTip = { "Banks seen", "Each character's bank is saved when you open it. Open it once on every character to fill this in." }
    for _, ch in ipairs(chars) do
        local e = ch.e
        local label = ch.c and ns.ClassColored(ch.name, ch.c.class) or CharName(ch.key)
        local bankTxt = (type(e.bankAt) == "number" and type(e.bank) == "table") and ("bank " .. ns.TimeAgo(e.bankAt))
            or "|cffff8040bank not seen yet|r (open it on that character; your other PC needs this version too)"
        bankTip[#bankTip + 1] = label .. ":  " .. bankTxt .. ", bags " .. ns.TimeAgo(tonumber(e.bagsAt))
    end
    panel.tileTips = {
        items = { "Items", "Different items shown below" .. (scope == "all" and "" or (" (" .. scope .. " only)")) .. ".",
            "Items with random bonuses (\"of the Monkey\"...) count as one item." },
        value = priced > 0 and { "AH value", ns.FormatMoney(totalValue),
            priced .. " of " .. nItems .. " items have a price from your last Auctionator scan. Soulbound items are counted too." }
            or { "AH value", "Needs the Auctionator addon and a scan at the auction house." },
        banks = bankTip,
    }
    tiles.value:SetShown(true)

    -- Hint next to the search box.
    if only then
        local names = {}
        for _, ch in pairs(only) do names[#names + 1] = ch.c and ns.ClassColored(ch.name, ch.c.class) or ch.name end
        table.sort(names)
        panel.hint:SetText("Showing what " .. table.concat(names, ", ") .. " has")
    elseif #list > MAX_ROWS then
        panel.hint:SetText("Showing the top " .. MAX_ROWS .. " of " .. #list .. ". Search to narrow it down.")
    elseif oldestBank == nil and #chars > 0 then
        panel.hint:SetText("Open your bank to add what's in it.")
    else
        panel.hint:SetText("")
    end

    -- Columns that show, and where.
    local showValue = priced > 0
    local active, widths, x = {}, {}, 6

    for c, col in ipairs(COLUMNS) do
        local id = col[1]
        local shown = (id ~= "bank" or scope == "all") and (id ~= "bags" or scope == "all")
            and (id ~= "value" or showValue)
        local h = panel.heads[c]
        if shown then
            local w = col[3]
            if id == "where" then
                w = math.max(80, width - x - 4)
                x = x + PAD
                w = w - PAD
            end
            widths[c] = w
            active[c] = x
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", x, -64)
            h:SetWidth(w)
            h:Show()
            x = x + w
        else
            h:Hide()
        end
    end
    -- In a single-scope view, "Total" says it: rename for clarity.
    panel.heads[2].text:SetText(scope == "all" and "Total" or (scope == "bank" and "In bank" or "In bags"))

    -- Rows.
    local rows = panel.rows
    local n = math.min(#list, MAX_ROWS)
    for i = 1, n do
        local r = list[i]
        local row = rows[i] or SetupRow(i)
        rows[i] = row
        row.data = r
        table.sort(r.holders, function(a, b)
            local ta, tb = a.bank + a.bags, b.bank + b.bags
            if ta ~= tb then return ta > tb end
            return a.short < b.short
        end)
        local where = {}
        for _, h in ipairs(r.holders) do
            where[#where + 1] = ns.ClassColored(h.short, h.class) .. " " .. (h.bank + h.bags)
        end
        local texts = {
            item = r.name and (QualityHex(r.q) .. r.name .. "|r") or ("|cff888888item #" .. r.id .. "|r"),
            total = tostring(r.total),
            bank = r.bank > 0 and tostring(r.bank) or "|cff555555-|r",
            bags = r.bags > 0 and tostring(r.bags) or "|cff555555-|r",
            value = r.value and GoldText(r.value) or "|cff555555-|r",
            where = table.concat(where, ", "),
        }
        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.icon:SetTexture(r.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        for ci, fs in ipairs(row.cells) do
            local col = COLUMNS[ci]
            local cx = active[ci]
            if cx then
                local indent = (col[1] == "item") and (ROW_H + 2) or 0
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", row, "LEFT", cx - 4 + indent, 0)
                fs:SetWidth(widths[ci] - indent - (col[4] and 0 or 4))
                fs:SetText(texts[col[1]])
                fs:Show()
            else
                fs:Hide()
            end
        end
        row:Show()
    end
    for i = n + 1, #rows do
        rows[i].data = nil
        rows[i]:Hide()
    end

    local emptyText
    if #chars == 0 then
        emptyText = "Nothing saved yet. Bags are saved by themselves; open the bank on each character to add what's in it."
    elseif #list == 0 and query ~= "" then
        emptyText = "No item matches \"" .. query .. "\"."
    elseif #list == 0 then
        emptyText = scope == "bank" and "No bank saved yet. Open the bank on each character to add it." or "No items."
    end
    panel.empty:SetText(emptyText and ("|cff888888" .. emptyText .. "|r") or "")
    panel.empty:SetWidth(math.max(100, width - 8))
    panel.empty:SetShown(emptyText ~= nil)
    panel.list:SetWidth(math.max(1, width))
    panel.list:SetHeight(math.max(1, n * ROW_H))
end

ns.AddCommand("bank", "[search] open the Bank view (Characters tab): every character's bank and bags (optionally searched)", function(arg)
    if ns.ShowTab then ns.ShowTab("bank") end
    if arg and arg ~= "" then ns.SetBankSearch(arg) end
end)
