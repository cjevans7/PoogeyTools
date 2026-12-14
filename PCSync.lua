-- PoogeyTools: PC sync
-- For PCs that are never in game at the same time, so the in-game sync
-- (Sync.lua) can't run between them. PCSync.ps1, outside the game, copies
-- each PC's saved data to a shared folder (OneDrive) and puts the other
-- PCs' copies into PCSyncData.lua, which the .toc loads just before this
-- file. At login this reads their Demand and Sales and merges them the same
-- way the in-game sync would (salesLog.remote / askLog.remote under their
-- account ID). Nothing else is taken from their data.
--   ns.db.pcLinks = { [accountId] = { from = "<PC>-<account>", at = time } }
--   accounts met this way; their copies count like a linked account's.
-- Their saved data is read in an empty sandbox: it can only set its own
-- PoogeyToolsDB, never touch ours or call anything. Nothing here sends a
-- message.

local _, ns = ...

local MAX_DAYS, MAX_WEEKS = 400, 60   -- read from one PC, at most

local function Links()
    if type(ns.db.pcLinks) ~= "table" then ns.db.pcLinks = {} end
    return ns.db.pcLinks
end

-- Their PoogeyToolsDB, or nil if the copy is broken or half synced.
local function ReadCopy(text)
    if type(text) ~= "string" or text == "" then return nil end
    local fn = loadstring(text, "PCSync")
    if not fn then return nil end
    local env = {}
    setfenv(fn, env)
    if not pcall(fn) then return nil end
    local db = env.PoogeyToolsDB
    return type(db) == "table" and db or nil
end

-- Their own Sales days newer than ours: returns how many were taken.
local function ImportSales(account, salesLog)
    local own = type(salesLog) == "table" and salesLog.own
    if type(own) ~= "table" or not ns.SalesMerge then return 0 end
    local n, seen = 0, 0
    for day, p in pairs(own) do
        seen = seen + 1
        if seen > MAX_DAYS then break end
        if type(day) == "string" and type(p) == "table" and tonumber(p.rev) then
            local rev = tonumber(p.rev)
            local log = ns.db.salesLog
            local held = type(log) == "table" and type(log.remote) == "table" and type(log.remote[account]) == "table"
                and log.remote[account][day]
            if not (type(held) == "table" and (tonumber(held.rev) or 0) >= rev) then
                ns.SalesMerge(account, { day = day, rev = rev, c = p.c, x = p.x, v = p.v })
                log = ns.db.salesLog
                held = type(log) == "table" and type(log.remote) == "table" and type(log.remote[account]) == "table"
                    and log.remote[account][day]
                if type(held) == "table" and (tonumber(held.rev) or 0) >= rev then n = n + 1 end
            end
        end
    end
    return n
end

-- Their own Demand weeks (at most MAX_WEEKS, newest kept by DemandMerge).
local function ImportDemand(account, askLog)
    local weeks = type(askLog) == "table" and askLog.weeks
    if type(weeks) ~= "table" or not ns.DemandImport then return 0 end
    local keys = {}
    for k in pairs(weeks) do
        if type(k) == "string" then keys[#keys + 1] = k end
    end
    table.sort(keys, function(a, b) return a > b end)
    local pick = {}
    for i = 1, math.min(MAX_WEEKS, #keys) do pick[keys[i]] = weeks[keys[i]] end
    return ns.DemandImport(account, pick)
end

local function Run()
    local inbox = ns.pcSyncInbox
    ns.pcSyncInbox = nil   -- the copies are big: let them go once read
    if not ns.db or type(inbox) ~= "table" then return end
    -- PC copy -> { at = file time, note = problem }: a copy already read is
    -- skipped until it changes, so login stays quick.
    if type(ns.db.pcSeen) ~= "table" then ns.db.pcSeen = {} end
    local seen = ns.db.pcSeen
    for _, entry in ipairs(inbox) do
        local from = type(entry) == "table" and entry.from
        local s = type(from) == "string" and seen[from]
        if type(from) == "string" and not (type(s) == "table" and s.at == entry.at and entry.at) then
            local db = ReadCopy(entry.text)
            entry.text = nil
            local id = db and db.accountId
            s = { at = entry.at }
            seen[from] = s
            if not db then
                s.at = nil   -- half synced: try again next login
                s.note = "couldn't be read (still syncing?)"
            elseif id == ns.db.accountId then
                -- The WTF folder was copied between the PCs: both say they're
                -- the same install, so there's nothing to tell apart.
                s.note = "has this PC's own install ID (WTF folder copied?), skipped"
                ns.Print("PC sync: " .. from .. " has the same install ID as this PC (was the WTF folder copied?), so its data can't be told apart and is skipped.")
            elseif type(id) ~= "string" or id == "" or #id > 40 then
                s.note = "has no install ID yet, skipped"
            end
            if not s.note then
                local link = Links()[id]
                if type(link) ~= "table" then
                    link = {}
                    Links()[id] = link
                end
                link.from = from
                link.at = tonumber(entry.at) or link.at
                -- Only their own data: their remote copies can hold this PC's
                -- data (from an earlier sync), which would then count twice.
                local sales = ImportSales(id, db.salesLog)
                local demand = ImportDemand(id, db.askLog)
                if sales > 0 or demand > 0 then
                    link.merged = time()
                    ns.Print(string.format("PC sync: got %d day(s) of Sales and %d week(s) of Demand from %s.",
                        sales, demand, from))
                end
            end
        end
    end
    if ns.RefreshUI then ns.RefreshUI() end
end

ns.On("PLAYER_LOGIN", function()
    local ok, err = ns.Call(Run)
    if not ok then ns.ReportError(err) end
end)

ns.AddCommand("pcsync", "show PC sync status (forget: stop counting other PCs' data)", function(arg)
    arg = strtrim(arg or ""):lower()
    if arg == "forget" then
        ns.db.pcLinks, ns.db.pcSeen = {}, {}
        ns.Print("PC sync: other PCs' Demand and Sales are hidden now. They come back at your next login or /reload while PC sync is still set up (double-click Set-Up-PC-Sync.bat and pick 4 to turn it off).")
        if ns.RefreshUI then ns.RefreshUI() end
        return
    end
    local any = false
    for _, link in pairs(Links()) do
        if type(link) == "table" then
            any = true
            ns.Print(string.format("PC sync: %s, its data saved %s, new data last merged %s.", link.from or "?",
                link.at and date("%b %d %H:%M", link.at) or "?",
                link.merged and date("%b %d %H:%M", link.merged) or "never"))
        end
    end
    if type(ns.db.pcSeen) == "table" then
        for from, s in pairs(ns.db.pcSeen) do
            if type(s) == "table" and s.note then
                any = true
                ns.Print("PC sync: " .. tostring(from) .. " " .. s.note .. ".")
            end
        end
    end
    if not any then
        ns.Print("PC sync: no data from another PC yet. Double-click Set-Up-PC-Sync.bat in the PoogeyTools folder on each PC (see Guide > PC sync).")
    end
end)
