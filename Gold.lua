-- PoogeyTools: Gold
-- Records the current character's money and prints an all-alts report.

local _, ns = ...

local GOLD   = "|cffffd700g|r"
local SILVER = "|cffc7c7cfs|r"
local COPPER = "|cffeda55fc|r"

-- Formats copper as "1,234g 56s 78c", skipping leading zero units.
function ns.FormatMoney(copper)
    copper = copper or 0
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then
        local gs = tostring(g):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
        table.insert(parts, gs .. GOLD)
    end
    if g > 0 or s > 0 then table.insert(parts, s .. SILVER) end
    table.insert(parts, c .. COPPER)
    return table.concat(parts, " ")
end

-- Signed, colored, compact change: "+1,234g" / "-56s 78c". Whole gold only
-- once the change is at least 1g, so the column stays narrow.
function ns.FormatMoneyDelta(copper)
    if not copper then return "|cff888888-|r" end
    if copper == 0 then return "|cff8888880|r" end
    local abs = math.abs(copper)
    local text
    if abs >= 10000 then
        text = ns.FormatMoney(abs - abs % 10000):gsub(" .*$", "")
    else
        text = ns.FormatMoney(abs)
    end
    if copper > 0 then return "|cff40ff40+|r" .. text end
    return "|cffff4040-|r" .. text
end

---------------------------------------------------------------------------
-- Daily history: c.goldHistory[YYYYMMDD] = last gold seen on that day.
---------------------------------------------------------------------------
local HISTORY_DAYS = 40

local function DayKey(t)
    return tonumber(date("%Y%m%d", t))
end

-- Records a character's gold for the day containing time t (default now).
function ns.RecordGold(c, gold, t)
    if type(gold) ~= "number" then return end
    t = t or time()
    c.goldHistory = type(c.goldHistory) == "table" and c.goldHistory or {}
    c.goldHistory[DayKey(t)] = gold
    local cutoff = DayKey(t - HISTORY_DAYS * 86400)
    for day in pairs(c.goldHistory) do
        if day < cutoff then c.goldHistory[day] = nil end
    end
end

-- Gold change over a period, or nil if there's no earlier snapshot to
-- compare against. days = 1: since the end of yesterday (i.e. today's
-- change). days = 7: since the end of the day a week ago.
function ns.GoldDelta(c, days)
    local h = c.goldHistory
    if type(h) ~= "table" then return nil end
    local before = DayKey(time() - (days - 1) * 86400)
    local best
    for day in pairs(h) do
        if day < before and (not best or day > best) then best = day end
    end
    if not best then return nil end
    return (c.gold or 0) - h[best]
end

-- Characters saved before gold history existed get one starting snapshot:
-- the gold they had when last seen. Gold can't change while logged out, so
-- that's their real balance at the end of that day. If that was today, it
-- goes on yesterday instead, so "Today" works right away (counting from
-- the last logout rather than midnight). Runs once per load, after Core's
-- ADDON_LOADED handler has set up ns.db and before PLAYER_LOGIN updates
-- lastSeen and gold for the current character.
local seeded = false
ns.On("ADDON_LOADED", function()
    if seeded or not ns.db then return end
    seeded = true
    local today = DayKey(time())
    local yesterday = time() - 86400
    for _, c in pairs(ns.db.chars) do
        if type(c) == "table" and type(c.gold) == "number" and type(c.lastSeen) == "number" then
            local hasEarlier = false
            if type(c.goldHistory) == "table" then
                for day in pairs(c.goldHistory) do
                    if type(day) == "number" and day < today then hasEarlier = true end
                end
            end
            if not hasEarlier then
                ns.RecordGold(c, c.gold, math.min(c.lastSeen, yesterday))
            end
        end
    end
end)

local function SaveMoney()
    local c = ns.CurrentChar()
    c.gold = GetMoney()
    c.lastSeen = time()
    ns.RecordGold(c, c.gold, c.lastSeen)
end

ns.On("PLAYER_LOGIN", SaveMoney)
ns.On("PLAYER_MONEY", SaveMoney)

local function GoldReport()
    -- Group characters by realm.
    local realms, realmNames = {}, {}
    for key, c in pairs(ns.db.chars) do
        if ns.IsVisible(key, c) then
            local realm = c.realm or "?"
            if not realms[realm] then
                realms[realm] = {}
                table.insert(realmNames, realm)
            end
            table.insert(realms[realm], { key = key, c = c })
        end
    end
    table.sort(realmNames)

    local grand = 0
    local current = ns.CharKey()
    for _, realm in ipairs(realmNames) do
        local list = realms[realm]
        table.sort(list, function(a, b) return (a.c.gold or 0) > (b.c.gold or 0) end)

        local subtotal = 0
        DEFAULT_CHAT_FRAME:AddMessage("|cffffff00" .. realm .. "|r")
        for _, e in ipairs(list) do
            local c = e.c
            subtotal = subtotal + (c.gold or 0)
            local seen = (e.key == current) and "|cff00ff00online|r" or ns.TimeAgo(c.lastSeen)
            local day = ns.GoldDelta(c, 1)
            DEFAULT_CHAT_FRAME:AddMessage(string.format("  %s (%s) - %s%s  |cff888888%s|r",
                ns.ClassColored(c.name or e.key, c.class),
                tostring(c.level or "?"),
                ns.FormatMoney(c.gold),
                (day and day ~= 0) and (" (" .. ns.FormatMoneyDelta(day) .. " today)") or "",
                seen))
        end
        DEFAULT_CHAT_FRAME:AddMessage("  Realm total: " .. ns.FormatMoney(subtotal))
        grand = grand + subtotal
    end

    if #realmNames > 1 then
        ns.Print("Account total: " .. ns.FormatMoney(grand))
    end
end

ns.AddCommand("gold", "print gold on every character to chat", GoldReport)
