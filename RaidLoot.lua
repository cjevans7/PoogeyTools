-- Raid loot for the full addon. Every crew mate with the plan (saved, or in
-- your group running the addon) can
-- change reserves, drops and results; changes travel between them as small
-- crew messages (S2, D2, digest D0) and the newest change to a record wins.
-- Saved separately from the expiring plan; rolls and loot previews are local.
local _, ns = ...
local api = ns.API
local L = {}
ns.RaidLoot = L
local MAX_RUNS, MAX_DROPS, MAX_PICKS = 10, 80, 120
local MAX_GONE, MAX_REV = 240, 1000000
local MAX_SLOTS = 200   -- drop numbers accepted from saved data and crew (a later build may raise MAX_DROPS)
local demo, demoPlan, active, inbox, lastPost, collecting
-- Removed: a drop added by mistake. There is no record for deleting a drop,
-- so it is a result like the others (older builds show it in History).
local outcomes = { Award = true, DE = true, Unclaimed = true, Removed = true }
local function Text(v)
    return type(v) == "string" and not api.IsSecret(v) and v or ""
end
local function Number(v, max)
    if type(v) ~= "number" and type(v) ~= "string" then return end
    local n = tonumber(v)
    if n and n >= 1 and n <= max and n == math.floor(n) then return n end
end
local function Name(v)
    local s = strtrim(Text(v)):match("^([^%s%-]+)")
    if s and #s <= 24 and not s:find("[%c%p%d]") then return s:sub(1,1):upper() .. s:sub(2):lower() end
end
local function Me() return Name(UnitName("player")) end
local function Owner(id)
    local n = Text(id):match("^([^:]+):%d+$")
    if n and #id <= 40 and Name(n) and Name(n):lower() == n:lower() then return Name(n) end
end
local function Boss(v)
    local b = strtrim(Text(v))
    if #b <= 48 and b ~= "" and not b:find("[%c|]") then return b end
end
function L.Item(v)
    local s = strtrim(Text(v))
    return Number(s:match("|Hitem:(%d+)") or s:match("^item:(%d+)") or s, 9999999)
end
-- Text as people type it, made comparable: small letters, no colour codes,
-- no apostrophes, other punctuation turned into single spaces.
local function Plain(v)
    local s = Text(v):lower()
    s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
    s = s:gsub("|[rh]", "")
    s = s:gsub("['`]", "")
    s = s:gsub("[%p%c]", " ")
    s = s:gsub("%s+", " ")
    return strtrim(s)
end
-- An item is its number, or plain typed text for something with no number
-- to hand (not on the loot list, or the list is behind): 3 to 40 letters,
-- already in Plain form so every PC holds the same text for it.
local function ItemVal(v)
    local n = Number(v, 9999999)
    if n then return n end
    local s = Text(v)
    if #s >= 3 and #s <= 40 and s:find("[%a\128-\255]") and s == Plain(s) then return s end
end
L.ItemVal = ItemVal
-- What someone typed, as a typed item (nil when too short or too long).
function L.Typed(text) return ItemVal(Plain(text)) end
local function Title(s)
    return (s:gsub("(%a)(%w*)", function(a, b) return a:upper() .. b end))
end
-- Item names, kept once known. An unknown one is asked for again at most
-- every 5 seconds (the screen redraws often while a roll runs).
local itemNames, asked, plainNames, quality = {}, {}, {}, {}
local retry, retries = false, 0
-- A name that isn't loaded yet: look again shortly, a few times, so lists
-- fill in by themselves (the game also says when a name arrives, below).
local function Redraw()
    retry = false
    if ns.RefreshRaidLoot then ns.RefreshRaidLoot() end
end
local function Waiting()
    if retry or retries >= 8 then return end
    retry, retries = true, retries + 1
    C_Timer.After(6, ns.Safe(Redraw))   -- longer than the 5 second re-ask gap
end
-- The game says a name arrived (or that there is no such item). Each
-- number gets three of these at most, so a number that is no item can't
-- keep the screen redrawing.
local noItem, heard, firstAsked = {}, {}, {}
ns.On("GET_ITEM_INFO_RECEIVED", function(_, id, ok)
    id = tonumber(id)
    if not id or not asked[id] or itemNames[id] or noItem[id] then return end
    if ok == false then noItem[id] = true; return end
    heard[id] = (heard[id] or 0) + 1
    if heard[id] > 3 then return end
    asked[id] = nil
    if not retry then
        retry = true
        C_Timer.After(0.5, ns.Safe(Redraw))
    end
end)
function L.Known(id)
    if type(id) == "string" then return Title(id) end
    if type(id) ~= "number" then return end
    if itemNames[id] then return itemNames[id] end
    if noItem[id] then return end
    local now = GetTime()
    if asked[id] and now - asked[id] < 5 then return end
    asked[id] = now
    firstAsked[id] = firstAsked[id] or now
    local ok, name = pcall(api.RaidItemName, id)
    if ok and Text(name) ~= "" then
        itemNames[id] = name
        retries = 0
        return name
    end
    Waiting()
end
-- The name as a list shows it: in the item's quality colour like a link,
-- grey with "typed" for a typed item, the number while the name loads.
function L.Show(id)
    if type(id) == "string" then return "|cffbbbbbb[" .. Title(id) .. "]|r |cff888888typed|r" end
    local name = L.Known(id)
    if not name then return "|cff888888Item #" .. tostring(id) .. " (name loading)|r" end
    quality[id] = quality[id] or api.ItemDetails(id).quality
    local c = quality[id] and type(ITEM_QUALITY_COLORS) == "table" and ITEM_QUALITY_COLORS[quality[id]]
    return (type(c) == "table" and type(c.hex) == "string" and c.hex or "|cffffffff") .. "[" .. name .. "]|r"
end
-- A typed item and a numbered one are the same thing when the number's
-- name is the typed text (a hard reserve typed as "onyxia scale" holds
-- when the real one is added as a drop).
local function Same(a, b)
    if a == b then return true end
    if type(a) == type(b) then return false end
    local text, id = a, b
    if type(a) == "number" then text, id = b, a end
    if not itemNames[id] then return false end
    plainNames[id] = plainNames[id] or Plain(itemNames[id])
    local name = plainNames[id]
    if name == text then return true end
    -- Or, for two words and more, every typed word starts a word of the
    -- name ("onyxias scales" is Scale of Onyxia): a plural or possessive
    -- s at the end is let go. One loose word alone would fit too much.
    if not text:find(" ", 1, true) then return false end
    for w in text:gmatch("%S+") do
        if #w > 3 and w:sub(-1) == "s" then w = w:sub(1, -2) end
        if not (" " .. name):find(" " .. w, 1, true) then return false end
    end
    return true
end
-- A typed reserve can only be compared with a numbered item once that
-- item's name is loaded. True while one that matters for this item isn't.
local function Unsure(run, item)
    for _, r in ipairs(run.picks) do
        if type(r.item) ~= type(item) then
            local id = type(item) == "number" and item or r.item
            -- Asked straight from the game (L.Known waits between tries).
            -- A name that hasn't come after ten seconds isn't waited for.
            if not L.Known(id) and not noItem[id] then
                local ok, name = pcall(api.RaidItemName, id)
                if ok and Text(name) ~= "" then itemNames[id] = name
                elseif GetTime() - (firstAsked[id] or 0) < 10 then return true end
            end
        end
    end
end
local LOADING = "An item's name is still loading. Try again in a moment."
function L.Label(id)
    return L.Known(id) or ("Item #" .. tostring(id))
end
function L.Tables(raid)
    local t = type(ns.RaidLootTables) == "table" and ns.RaidLootTables[raid]
    return type(t) == "table" and t or {}
end
function L.Source(raid, id)
    for _, entry in ipairs(L.Tables(raid)) do
        for _, item in ipairs(entry[2]) do if id == item then return entry[1] end end
    end
end
-- Ask the game for every name on a raid's loot list, once: typed names
-- can only be matched against names that are loaded.
local warmedAt = {}
function L.Warm(raid)
    if warmedAt[raid] then return end
    warmedAt[raid] = GetTime()
    for _, entry in ipairs(L.Tables(raid)) do
        for _, id in ipairs(entry[2]) do L.Known(id) end
    end
end
-- The item someone means by a link, a number or a typed name. Names are
-- matched against the raid's loot list: the whole name, or every typed
-- word somewhere in it. Returns the item, or nil and why:
--   "short"   fewer than 3 letters      "loading"  names still arriving
--   "many"    fits several (third value lists them, 6 at most, and the
--             fourth is how many)       "none"     nothing on the list
function L.Find(raid, text)
    local id = L.Item(text)
    if id then return id end
    local want = Plain(text)
    if #want:gsub(" ", "") < 3 then return nil, "short" end
    L.Warm(raid)
    local words, seen, exact, fits, loading = {}, {}, {}, {}, 0
    for w in want:gmatch("%S+") do words[#words + 1] = w end
    for _, entry in ipairs(L.Tables(raid)) do
        for _, item in ipairs(entry[2]) do
            if not seen[item] then
                seen[item] = true
                local name = L.Known(item)
                if not name then loading = loading + 1
                else
                    plainNames[item] = plainNames[item] or Plain(name)
                    local n, all = plainNames[item], true
                    if n == want then exact[#exact + 1] = item
                    else
                        for _, w in ipairs(words) do
                            -- "rings" finds Ring: a last s is let go
                            if #w > 3 and w:sub(-1) == "s" then w = w:sub(1, -2) end
                            if not n:find(w, 1, true) then all = false; break end
                        end
                        if all then fits[#fits + 1] = item end
                    end
                end
            end
        end
    end
    local list = #exact > 0 and exact or fits
    if #exact == 1 then return exact[1] end
    -- A partial match isn't safe while other names are still loading (it
    -- may only look like the one that fits). A name that never loads
    -- stops holding things up after ten seconds.
    if #exact == 0 and loading > 0 and GetTime() - (warmedAt[raid] or 0) < 10 then return nil, "loading" end
    if #list == 1 then return list[1] end
    if #list > 1 then
        local few = {}
        for i = 1, math.min(#list, 6) do few[i] = list[i] end
        return nil, "many", few, #list
    end
    return nil, "none"
end
local function Changed()
    if ns.RaidPlanChanged then ns.RaidPlanChanged() end
end
-- A drop's id, the same on every crew mate's PC: "<who added it>.<time>.<n>".
local function Uid(v)
    local u = Text(v)
    if #u <= 40 and u:find("^[^%s%.%c|]+%.%d+%.%d+$") then return u end
end
local function Rev(v) return v == 0 and 0 or v == "0" and 0 or Number(v, MAX_REV) or 0 end
local function PickKey(name, item) return name .. ":" .. item end
-- Does a change (rev, at, by) replace the record held? More changes wins,
-- then the later one, then the name: every PC must pick the same one.
local function Beats(rev, at, by, old)
    if not old then return true end
    local o = old.rev or 0
    if rev ~= o then return rev > o end
    local t = old.at or 0
    if at ~= t then return at > t end
    return (by or "") > (old.by or "")
end

-- Keep bad saved rows from blocking the rest of the ledger. The saved file
-- can come from a newer build on the other PC, so rows that read fine are
-- kept as they are (fields this build doesn't know included), a result
-- this build doesn't know stays a closed result, and only rows that can't
-- be read at all are left out.
local checked = setmetatable({}, { __mode = "k" })
local function Check(run)
    if type(run) ~= "table" or not Owner(run.id) or not ns.RaidInfo(run.raid) then return end
    if checked[run] then return run end
    checked[run] = true
    run.at = Number(run.at, 9999999999) or time()
    local picks, drops = {}, {}
    if type(run.picks) == "table" then
        for i = 1, MAX_PICKS do
            local r = run.picks[i]
            if type(r) == "table" and Name(r.name) and ItemVal(r.item) then
                r.name, r.item, r.hard = Name(r.name), ItemVal(r.item), r.hard == true
                r.at, r.rev, r.by = Number(r.at, 9999999999) or run.at, Rev(r.rev), Name(r.by)
                picks[#picks + 1] = r
            end
        end
    end
    if type(run.drops) == "table" then
        for i = 1, MAX_SLOTS do
            local d = run.drops[i]
            if type(d) == "table" and ItemVal(d.item) and Boss(d.boss) then
                d.item, d.boss = ItemVal(d.item), Boss(d.boss)
                d.at = Number(d.at, 9999999999) or run.at
                d.roll, d.max = Number(d.roll, 100), Number(d.max, 100)
                d.winner = Name(d.winner)
                if d.result ~= nil and (type(d.result) ~= "string" or d.result == "" or #d.result > 24) then
                    d.result = nil
                end
                d.rev, d.by = Rev(d.rev), Name(d.by)
                -- Made before drops had ids: the same id on every PC that holds it.
                d.u = Uid(d.u) or (Owner(run.id):lower() .. "." .. d.at .. "." .. i)
                drops[i] = d
            end
        end
    end
    -- Removed reserves, kept so a crew mate's older copy can't bring one back.
    local gone, n = {}, 0
    if type(run.gone) == "table" then
        for k, g in pairs(run.gone) do
            local name, item = Text(k):match("^([^:]+):(.+)$")
            if n < MAX_GONE and type(g) == "table" and Name(name) == name and ItemVal(item) then
                g.rev, g.at, g.by = Rev(g.rev), Number(g.at, 9999999999) or run.at, Name(g.by)
                gone[k] = g
                n = n + 1
            end
        end
    end
    run.picks, run.drops, run.gone = picks, drops, gone
    -- Reserves locked: who did it and when, so the newest switch wins.
    local k = run.lock
    if type(k) == "table" then
        k.on, k.rev, k.at, k.by = k.on == true, Rev(k.rev), Number(k.at, 9999999999) or run.at, Name(k.by)
    else run.lock = nil end
    return run
end
local function Logs()
    if type(ns.db.raidLoot) ~= "table" then ns.db.raidLoot = {} end
    return ns.db.raidLoot
end
local draft
local function Save(run)
    if not run or run ~= draft then return end
    local logs = Logs()
    for i = MAX_RUNS, 2, -1 do logs[i] = logs[i-1] end
    logs[1], draft = run, nil
end
local function Lookup(plan, create)
    if not plan or not Owner(plan.id) or not ns.RaidInfo(plan.raid) then return end
    local logs = Logs()
    for i = 1, MAX_RUNS do
        local r = logs[i]
        if type(r) == "table" and r.id == plan.id and r.raid == plan.raid then return Check(r) end
    end
    if draft and draft.id == plan.id and draft.raid == plan.raid then return draft end
    if not create then return end
    local r = { id = plan.id, raid = plan.raid, at = time(), drops = {}, picks = {}, gone = {} }
    draft = r
    return Check(r)
end
local function Testing()
    local st = ns.CrewStore()
    return demo or (st and st.testOn)
end
-- The raid test (made-up players) is on: nothing is recorded meanwhile.
function L.RaidTest()
    local st = ns.CrewStore()
    return not demo and st ~= nil and st.testOn == true
end
function L.Current(create)
    if demo then return demo, demoPlan, true end
    local p = ns.RaidPlan()
    local edit = p ~= nil and Owner(p.id) ~= nil and not Testing()
    return Lookup(p, create and edit), p, edit
end
function L.Runs()
    if demo then return { demo } end
    local list, logs = {}, Logs()
    for i = 1, MAX_RUNS do
        local r = Check(logs[i])
        if r then list[#list + 1] = r end
    end
    return list
end
function L.Drops(run)
    local out = {}
    for i = MAX_SLOTS, 1, -1 do
        if run and run.drops[i] then out[#out + 1] = i end
    end
    return out
end
function L.Limit(p)
    return p and Number(p.sr, 3) or 0
end
-- The loot rules Raid groups picks for the plan, in short: "2 SR each" or
-- "MS>OS", and the hard reserves typed there ("" when none). The HR text
-- is the crew's own words, so it is only ever shown, never matched.
function L.Rules(p)
    local n = L.Limit(p)
    local hr = p and strtrim((Text(p.hr):gsub("[|%c]", " "))) or ""
    -- 60 bytes at most, never ending halfway through a letter.
    if #hr > 60 then hr = strtrim((hr:sub(1, 60):gsub("[\192-\255][\128-\191]*$", ""))) end
    if n > 0 then return n .. " SR each", hr, true end
    -- 0 picked on purpose is MS>OS; nothing picked yet rolls the same way.
    return "MS>OS", hr, p ~= nil and tonumber(p.sr) == 0
end
function L.Members(groupOnly)
    local members = {}
    if demo then
        for _, n in ipairs({ "Faketank", "Fakeheals", "Fakemage" }) do members[n] = true end
    else
        local me = Me()
        if me then members[me] = true end
        for _, m in ipairs(api.GroupMembers()) do
            local n = Name(m.name)
            if n and not ns.IsTestPlayer(n) then members[n] = true end
        end
        if not groupOnly then
            for _, m in ipairs(ns.RaidRoster()) do
                local n = Name(m.name)
                if n and not m.archived and m.status == "coming" and not ns.IsTestPlayer(n) then members[n] = true end
            end
        end
    end
    return members
end
function L.Wins(run, name)
    local n = 0
    for _, d in pairs(run and run.drops or {}) do if d.result == "Award" and d.winner == name then n = n + 1 end end
    return n
end
-- Who may roll on an item: names, "HR" / "SR" / "MS/OS", and true when
-- reserves clash (two hard reserves, or a hard and a soft one: two crew
-- mates can add those at the same moment). The earliest hard reserve is
-- named, so every PC shows the same player.
function L.Reserved(run, item, limit)
    local hards, names = {}, {}
    for _, r in ipairs(run.picks) do
        if Same(r.item, item) then
            if r.hard then hards[#hards + 1] = r
            elseif limit > 0 then names[#names + 1] = r.name end
        end
    end
    if #hards > 0 then
        table.sort(hards, function(a, b)
            if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) < (b.at or 0) end
            return a.name < b.name
        end)
        return { hards[1].name }, "HR", (#hards > 1 or #names > 0) or nil
    end
    table.sort(names)
    return names, #names > 0 and "SR" or "MS/OS"
end
local CLASH = "Two reserves clash on this item. Remove one on Reserves first."
local function Writable(run)
    local current, p, edit = L.Current()
    if run and edit and current == run then return p end
end
-- How long a round takes rolls, in seconds: the Timer choice on Drops &
-- rolls, each player's own in settings.lootRollTime. Three minutes unless set.
-- L.RollTime(seconds) sets it; returns the time in use and the choices.
local ROLL_TIMES = { 30, 60, 90, 120, 180, 300 }
function L.RollTime(set)
    local s = ns.db and ns.db.settings
    if type(s) ~= "table" then return 180, ROLL_TIMES end
    for _, t in ipairs(ROLL_TIMES) do if t == set then s.lootRollTime = t end end
    local now = tonumber(s.lootRollTime)
    for _, t in ipairs(ROLL_TIMES) do if t == now then return t, ROLL_TIMES end end
    return 180, ROLL_TIMES
end
-- The round for this run. When its time is up (L.RollTime) it stops taking
-- /roll lines from chat but keeps the rolls it has, until Award, Reroll or
-- Stop roll.
function L.Active(run)
    if active and not Writable(active.run) then active = nil end
    if active then active.closed = GetTime() >= active.untilAt end
    if active and active.run == run then return active end
end
function L.Rolling() return active ~= nil and GetTime() < active.untilAt end

---------------------------------------------------------------------------
-- Sharing with the crew. Hidden addon messages only, to saved crew mates.
--   S2 <plan> <raid> <n>  then reserves of n fields: name, item, flag
--                          (s soft, h hard, x removed), at, by, rev
--   D2 <plan> <raid> <n>  then drops of n fields: id, item, boss, result
--                          ("" = none yet), winner, roll, max, at, by, rev
--   D0 <plan> <raid> drops reserves removed checksum   (a digest)
--   K2 <plan> <raid> on at by rev   reserves locked (1) or open (0); not
--                          part of the digest, sent along with it instead
-- n lets a later build append fields: only the ones known here are read.
-- Changes are sent a few seconds after they're made, one message a second
-- per crew mate. A digest that doesn't match makes both sides send their
-- whole list, so someone who was offline catches up.
---------------------------------------------------------------------------
local dirtyDrops, dirtyPicks, flushing, dirtyLock = {}, {}, false, false
local outbox, pumping = {}, false          -- crew mate -> { to = name, msgs }
local fullAt, digestAt, digestDue = {}, {}, false
-- The plan whose loot is shared: the one held, ended or not (a result
-- saved just before End plan still has to reach everyone). Changing it
-- needs the active plan (L.Current); this is only for sending.
local function Real()
    local st = ns.CrewStore()
    local p = st and st.plan
    if type(p) ~= "table" or not Owner(p.id) or not ns.RaidInfo(p.raid) or L.RaidTest() then return end
    return Lookup(p), p
end
-- Who gets loot changes: saved crew mates and group members running the
-- addon. A plan taken from a group you joined stays inside that group.
local function Peers()
    local st = ns.CrewStore()
    local p = st and st.plan
    if ns.CrewOnlineCrew then return ns.CrewOnlineCrew(type(p) == "table" and p.guest == true) end
    return ns.CrewOnlineSaved and ns.CrewOnlineSaved() or {}
end
local function Empty(run)
    return not run or (next(run.drops) == nil and #run.picks == 0 and next(run.gone) == nil)
end
local pumpLast
-- One message a second, to one crew mate at a time in turn, and only
-- while the crew's shared queue has plenty of room for the plan's own news.
local function Pump()
    pumping = false
    local online, keys = {}, {}
    for _, to in ipairs(Peers()) do
        local k = Name(to)
        if k then online[k] = true end
    end
    for k, box in pairs(outbox) do
        if not online[k] or #box.msgs == 0 then outbox[k] = nil else keys[#keys + 1] = k end
    end
    table.sort(keys)
    local turn = keys[1]
    for _, k in ipairs(keys) do
        if pumpLast and k > pumpLast then turn = k; break end
    end
    if turn and (ns.CrewQueueRoom and ns.CrewQueueRoom() or 0) > 30 then
        local box = outbox[turn]
        pumpLast = turn
        if ns.CrewSendTo(box.to, { box.msgs[1] }) then table.remove(box.msgs, 1) end
    end
    if next(outbox) and not pumping then
        pumping = true
        C_Timer.After(1, ns.Safe(Pump))
    end
end
local function Enqueue(to, msgs)
    local k = Name(to)
    if not k or #msgs == 0 or not ns.CrewSendTo then return end
    local box = outbox[k] or { to = to, msgs = {} }
    if #box.msgs + #msgs > 200 then return end   -- a later digest catches them up
    for _, m in ipairs(msgs) do box.msgs[#box.msgs + 1] = m end
    outbox[k] = box
    if not pumping then
        pumping = true
        C_Timer.After(1, ns.Safe(Pump))
    end
end
local function Pack(kind, p, n, records, msgs)
    local head = kind .. "\t" .. p.id .. "\t" .. p.raid .. "\t" .. n
    local cur = head
    for _, rec in ipairs(records) do
        local part = "\t" .. table.concat(rec, "\t")
        if #head + #part <= 250 then
            if #cur + #part > 240 and cur ~= head then
                msgs[#msgs + 1] = cur
                cur = head
            end
            cur = cur .. part
        end
    end
    if cur ~= head then msgs[#msgs + 1] = cur end
    return msgs
end
local function DropRec(d)
    return { d.u, d.item, d.boss, d.result or "", d.winner or "", d.roll or "", d.max or "", d.at, d.by or "", d.rev or 0 }
end
local function PickRec(r)
    return { r.name, r.item, r.hard and "h" or "s", r.at or 0, r.by or "", r.rev or 0 }
end
local function GoneRec(key, g)
    local name, item = key:match("^([^:]+):(.+)$")
    return { name, item, "x", g.at or 0, g.by or "", g.rev or 0 }
end
local function LockMsg(run, p)
    local k = run and run.lock
    if not k then return end
    return table.concat({ "K2", p.id, p.raid, k.on and 1 or 0, k.at or 0, k.by or "", k.rev or 0 }, "\t")
end
-- Everything (keys nil), or only the records named in the two sets.
local function Messages(run, p, dropKeys, pickKeys)
    local drops, picks = {}, {}
    for _, d in pairs(run.drops) do
        if d.u and (not dropKeys or dropKeys[d.u]) then drops[#drops + 1] = DropRec(d) end
    end
    for _, r in ipairs(run.picks) do
        if not pickKeys or pickKeys[PickKey(r.name, r.item)] then picks[#picks + 1] = PickRec(r) end
    end
    for key, g in pairs(run.gone) do
        if not pickKeys or pickKeys[key] then picks[#picks + 1] = GoneRec(key, g) end
    end
    local msgs = Pack("D2", p, 10, drops, Pack("S2", p, 6, picks, {}))
    if not dropKeys and not pickKeys and run.lock then msgs[#msgs + 1] = LockMsg(run, p) end
    return msgs
end
-- Counts and a checksum that doesn't depend on order. Each record adds
-- its key and what it says, so two different lists don't look alike.
local function Digest(run, p)
    local nd, np, ng, sum = 0, 0, 0, 0
    local function Add(x, text)
        local h = 7
        for i = 1, #text do h = (h * 31 + text:byte(i)) % 1000003 end
        sum = (sum + h + (x.rev or 0) * 131 + (x.at or 0)) % 1000000000
    end
    if run then
        for _, d in pairs(run.drops) do
            nd = nd + 1
            Add(d, (d.u or "") .. "/" .. (d.result or "") .. "/" .. (d.winner or ""))
        end
        for _, r in ipairs(run.picks) do
            np = np + 1
            Add(r, PickKey(r.name, r.item) .. (r.hard and "h" or "s"))
        end
        for key, g in pairs(run.gone) do
            ng = ng + 1
            Add(g, key .. "x")
        end
    end
    return table.concat({ "D0", p.id, p.raid, nd, np, ng, sum }, "\t")
end
local function SendDigest(to)
    local run, p = Real()
    local k = Name(to)
    if not p or not k or not ns.CrewSendTo then return end
    local msgs = { Digest(run, p) }
    msgs[2] = LockMsg(run, p)   -- tiny, and the digest doesn't cover it
    if ns.CrewSendTo(to, msgs) then
        digestAt[k] = GetTime()
        return true
    end
end
local function DigestAll()
    local n = 0
    for _, to in ipairs(Peers()) do
        if SendDigest(to) then n = n + 1 end
    end
    return n
end
-- A while after changes went out, compare lists with everyone: heals
-- anything a crew mate missed. Waits until nothing is still on its way,
-- or the lists would differ for no reason.
local function DigestLater()
    digestDue = false
    if flushing or next(outbox) or next(dirtyDrops) or next(dirtyPicks) or dirtyLock then
        digestDue = true
        C_Timer.After(20, ns.Safe(DigestLater))
        return
    end
    DigestAll()
end
local function Flush()
    flushing = false
    local run, p = Real()
    if not run then return end   -- raid test on: kept for the next change
    if next(dirtyDrops) or next(dirtyPicks) or dirtyLock then
        local msgs = Messages(run, p, dirtyDrops, dirtyPicks)
        if dirtyLock and run.lock then table.insert(msgs, 1, LockMsg(run, p)) end
        for _, to in ipairs(Peers()) do Enqueue(to, msgs) end
        if not digestDue then
            digestDue = true
            C_Timer.After(20, ns.Safe(DigestLater))
        end
    end
    wipe(dirtyDrops)
    wipe(dirtyPicks)
    dirtyLock = false
end
-- A record of the real plan changed here: send it soon (never practice).
local function Mark(run, dropId, pickKey, lock)
    if run == demo then return end
    if dropId then dirtyDrops[dropId] = true end
    if pickKey then dirtyPicks[pickKey] = true end
    if lock then dirtyLock = true end
    if not flushing then
        flushing = true
        C_Timer.After(3, ns.Safe(Flush))
    end
end
function L.CrewOnline() return #Peers() end
local lastSync
-- From the Sync button: ask every crew mate online to compare lists.
function L.Sync()
    if demo then return nil, "Practice sends nothing." end
    if L.RaidTest() then return nil, "Turn off the raid test first." end
    if not select(2, Real()) then return nil, "Start a raid plan first." end
    if lastSync and GetTime() - lastSync < 30 then return nil, "Wait a moment before syncing again." end
    lastSync = GetTime()
    local n = DigestAll()
    if n == 0 then return true, "No crew mates online to sync with." end
    return true, "Comparing loot lists with " .. n .. " crew mate" .. (n == 1 and "" or "s") .. ". Differences fill in over the next minute."
end
-- Shared checks for everything received: from saved crew or a group member
-- with the addon (Crew.lua lets nobody else through), for the plan held.
local function Parse(text, kind, saved, peer)
    if not (saved or peer) or #text > 255 then return end
    local f = {}
    for part in (text .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = part end
    local st = ns.CrewStore()
    local p = st and st.plan
    if f[1] ~= kind or type(p) ~= "table" or f[2] ~= p.id or f[3] ~= p.raid
        or not Owner(p.id) or not ns.RaidInfo(p.raid) then return end
    return f, p
end
local emptyAsk
local function OnDigest(sender, name, text, saved, peer)
    local f, p = Parse(text, "D0", saved, peer)
    local k = Name(sender)
    if not f or not k or #f < 7 or L.RaidTest() then return end
    local run = Lookup(p)
    if Digest(run, p) == table.concat(f, "\t", 1, 7) then return end
    local now = GetTime()
    local busy = outbox[k] and #outbox[k].msgs > 0   -- still sending to them
    if run and not busy and (not fullAt[k] or now - fullAt[k] > 60) then
        fullAt[k] = now
        Enqueue(name, Messages(run, p))
    end
    -- Holding nothing yet (just joined): one crew mate's list is enough,
    -- so ask only one of them a minute rather than all at once.
    if Empty(run) then
        if emptyAsk and now - emptyAsk < 60 then return end
        if SendDigest(name) then emptyAsk = now end
        return
    end
    if not digestAt[k] or now - digestAt[k] > 60 then SendDigest(name) end
end
local function DropNumber(run, d)
    for i, x in pairs(run.drops) do if x == d then return i end end
end
local function OnDrops(_, _, text, saved, peer)
    local f, p = Parse(text, "D2", saved, peer)
    local n = f and Number(f[4], 40)
    if not n or n < 10 then return end
    local run = Lookup(p, true)
    if not run then return end
    local any
    for at0 = 5, #f - n + 1, n do
        local u, item, boss, result = Uid(f[at0]), ItemVal(f[at0 + 1]), Boss(f[at0 + 2]), f[at0 + 3]
        local winner, roll, max = Name(f[at0 + 4]), Number(f[at0 + 5], 100), Number(f[at0 + 6], 100)
        local at, by, rev = Number(f[at0 + 7], 9999999999), Name(f[at0 + 8]), Rev(f[at0 + 9])
        if result == "" then result = nil end
        local fine = u and item and boss and at and (not result or (#result <= 24 and not result:find("[^%a]")))
            and (result ~= "Award" or winner)
        if fine then
            local old, free
            for i = 1, MAX_SLOTS do
                local d = run.drops[i]
                if d and d.u == u then old = d; break end
                if not d and not free then free = i end
            end
            if Beats(rev, at, by, old) and (old or free) then
                local d = old or {}
                local was, wasWinner = d.result, d.winner
                local wasText = was and L.Outcome(d)
                d.u, d.item, d.boss, d.result, d.winner = u, item, boss, result, result == "Award" and winner or nil
                d.roll, d.max, d.at, d.by, d.rev = result and roll or nil, result and max or nil, at, by, rev
                if not old then run.drops[free] = d end
                any = true
                local num = DropNumber(run, d) or 0
                if d.result == "Deleted" then
                    -- Deleted from History by a crew mate. Said once, not for
                    -- every deleted drop a full list brings along.
                    local stopped = active and active.run == run and run.drops[active.i] == d
                    if stopped then active = nil end
                    if old and was ~= "Deleted" then
                        ns.Print((by or "A crew mate") .. " deleted Drop " .. num .. " (" .. L.Label(item) .. ") from History." .. (stopped and " Your roll on it was stopped." or ""))
                    end
                elseif active and active.run == run and run.drops[active.i] == d and d.result then
                    active = nil
                    ns.Print((by or "A crew mate") .. " saved a result for Drop " .. num .. " (" .. L.Label(item) .. "). Your roll on it was stopped.")
                elseif was and not d.result then
                    ns.Print((by or "A crew mate") .. " reopened Drop " .. num .. " (" .. L.Label(item) .. "). It was: " .. wasText .. ". It is back on Drops & rolls.")
                elseif was and (was ~= d.result or wasWinner ~= d.winner) then
                    ns.Print((by or "A crew mate") .. " changed the result of Drop " .. num .. " (" .. L.Label(item) .. "). Check History.")
                end
            end
        end
    end
    if any then
        Save(run)
        Changed()
    end
end
local function OnPicks(_, _, text, saved, peer)
    local f, p = Parse(text, "S2", saved, peer)
    local n = f and Number(f[4], 40)
    if not n or n < 6 then return end
    local run = Lookup(p, true)
    if not run then return end
    local any
    for at0 = 5, #f - n + 1, n do
        local name, item, flag = Name(f[at0]), ItemVal(f[at0 + 1]), f[at0 + 2]
        local at, by, rev = Number(f[at0 + 3], 9999999999), Name(f[at0 + 4]), Rev(f[at0 + 5])
        if name and name == f[at0] and item and at and (flag == "s" or flag == "h" or flag == "x") then
            local key = PickKey(name, item)
            local row, index
            for i, r in ipairs(run.picks) do
                if r.name == name and r.item == item then row, index = r, i; break end
            end
            if Beats(rev, at, by, row or run.gone[key]) then
                if flag == "x" then
                    local held = 0
                    for _ in pairs(run.gone) do held = held + 1 end
                    if run.gone[key] or held < MAX_GONE then
                        if index then table.remove(run.picks, index) end
                        run.gone[key] = { rev = rev, at = at, by = by }
                        any = true
                    end
                elseif row or #run.picks < MAX_PICKS then
                    row = row or {}
                    row.name, row.item, row.hard, row.at, row.by, row.rev = name, item, flag == "h", at, by, rev
                    if not index then run.picks[#run.picks + 1] = row end
                    run.gone[key] = nil
                    any = true
                end
            end
        end
    end
    if any then
        Save(run)
        Changed()
    end
end
-- A crew mate locked or opened reserves. The newest switch wins; if the
-- one held here is newer, they get it back (at most every 10 seconds).
local lockTold = {}
local function OnLock(sender, name, text, saved, peer)
    local f, p = Parse(text, "K2", saved, peer)
    if not f or #f < 7 or (f[4] ~= "1" and f[4] ~= "0") or L.RaidTest() then return end
    local at, by, rev = Number(f[5], 9999999999), Name(f[6]), Rev(f[7])
    if not at then return end
    local run = Lookup(p, true)
    if not run then return end
    local on, old = f[4] == "1", run.lock
    if Beats(rev, at, by, old) then
        run.lock = { on = on, at = at, by = by, rev = rev }
        Save(run)
        if on ~= (old ~= nil and old.on == true) then
            if on and collecting == run then collecting = nil end
            ns.Print((by or "A crew mate") .. (on and " locked the reserves." or " opened the reserves again."))
        end
        Changed()
    elseif old and (old.rev ~= rev or old.at ~= at or (old.by or "") ~= (by or "")) then
        local k, now = Name(sender), GetTime()
        if k and (not lockTold[k] or now - lockTold[k] > 10) and ns.CrewSendTo then
            lockTold[k] = now
            ns.CrewSendTo(name, { LockMsg(run, p) })
        end
    end
end
if ns.CrewRegister then
    ns.CrewRegister("K2", OnLock)
    ns.CrewRegister("D0", OnDigest)
    ns.CrewRegister("D2", OnDrops)
    ns.CrewRegister("S2", OnPicks)
end
-- A crew mate's addon was just heard (saved, or a group member's): if
-- there is a list here, compare it with theirs. With nothing held, wait
-- for their digest instead, so a newcomer isn't sent every list at once.
if ns.CrewOnPeer then
    ns.CrewOnPeer(function(name, saved, peer)
        if not (saved or peer) then return end
        local run, p = Real()
        if not p or (Empty(run) and not (run and run.lock)) then return end
        if p.guest and not (ns.CrewInGroup and ns.CrewInGroup(name)) then return end
        SendDigest(name)
    end)
end

local LOCKED = "Reserves are locked. Click Unlock on Reserves to change them."
function L.Locked(run)
    return run ~= nil and type(run.lock) == "table" and run.lock.on == true
end
-- Lock or open the reserves for everyone in the crew. Locked: nobody adds,
-- removes or imports a reserve and !sr whispers are turned away.
function L.Lock(run, on)
    if not Writable(run) then return nil, "Start a raid plan first." end
    on = on == true
    if L.Locked(run) == on then return true end
    local old = run.lock
    run.lock = { on = on, at = time(), by = Me(), rev = math.min((old and old.rev or 0) + 1, MAX_REV) }
    if on and collecting == run then collecting = nil end
    Save(run)
    Mark(run, nil, nil, true)
    Changed()
    if run == demo then return true, on and "Practice reserves locked." or "Practice reserves open." end
    return true, (on and "Reserves locked" or "Reserves open again") .. (L.CrewOnline() > 0 and " for your whole crew." or ". No crew mates are online to hear it yet.")
end
local function AddPick(list, name, id, hard, limit)
    local used = 0
    for _, r in ipairs(list) do
        if Same(r.item, id) and (hard or r.hard or name == r.name) then
            return nil, "Already reserved, or hard reserved for someone. Remove that reserve first."
        end
        if r.name == name and not r.hard then used = used + 1 end
    end
    if not hard and used >= limit then return nil, name .. " has no reserves left. The number each is set on Raid groups." end
    if #list >= MAX_PICKS then return nil, "The reserve list is full (" .. MAX_PICKS .. ")." end
    list[#list + 1] = { name = name, item = id, hard = hard }
    return true
end
-- A reserve just added here: stamp it (one more change than whatever was
-- held for that player and item, a removal included) and send it.
local function Stamp(run, row)
    local key = PickKey(row.name, row.item)
    local g = run.gone and run.gone[key]
    row.at, row.by, row.rev = time(), Me(), math.min((g and g.rev or 0) + 1, MAX_REV)
    if g then run.gone[key] = nil end
    Mark(run, nil, key)
end
function L.Pick(run, player, id, hard)
    local p, name = Writable(run), Name(player)
    if not p then return nil, "Start a raid plan first." end
    if L.Active(run) then return nil, "Stop the roll before changing reserves." end
    if L.Locked(run) then return nil, LOCKED end
    if not name or not L.Members()[name] then return nil, "Pick a player in the group or marked Coming." end
    if not ItemVal(id) then return nil, "Pick an item first, or type its name (3 to 40 letters)." end
    local ok, err = AddPick(run.picks, name, ItemVal(id), hard, L.Limit(p))
    if ok then
        Stamp(run, run.picks[#run.picks])
        Save(run)
    end
    Changed()
    return ok, err
end
function L.Remove(run, row)
    if not Writable(run) or L.Active(run) then return end
    if L.Locked(run) then return nil, LOCKED end
    for i, r in ipairs(run.picks) do
        if r == row then
            table.remove(run.picks, i)
            local key = PickKey(r.name, r.item)
            if run.gone then
                -- Keep the list of removed reserves bounded: the oldest goes.
                local held, oldKey, oldAt = 0, nil, nil
                for k, g in pairs(run.gone) do
                    held = held + 1
                    if not oldAt or (g.at or 0) < oldAt then oldKey, oldAt = k, g.at or 0 end
                end
                if held >= MAX_GONE and oldKey then run.gone[oldKey] = nil end
                run.gone[key] = { rev = math.min((r.rev or 0) + 1, MAX_REV), at = time(), by = Me() }
            end
            Mark(run, nil, key)
            Changed()
            return true
        end
    end
end

-- Soft reserve CSV interchange. Quoted fields may contain commas.
local function Fields(line)
    local out, buf, quote = {}, "", false
    for i = 1, #line do
        local c = line:sub(i,i)
        if c == '"' then quote = not quote
        elseif c == "," and not quote then out[#out+1], buf = strtrim(buf), ""
        else buf = buf .. c end
    end
    if quote then return {} end
    out[#out+1] = strtrim(buf)
    return out
end
function L.Export(run)
    local lines = { "ItemId,Name,Class,Note,Plus" }
    for _, r in ipairs(run and run.picks or {}) do
        -- Typed items have no number, so a sheet has no column for them.
        if not r.hard and type(r.item) == "number" then lines[#lines+1] = r.item .. "," .. r.name .. ",,,0" end
    end
    return table.concat(lines, "\n")
end
function L.Import(run, text)
    local p = Writable(run)
    if not p then return nil, "Start a raid plan first." end
    if L.Active(run) then return nil, "Stop the roll before importing." end
    if L.Locked(run) then return nil, LOCKED end
    if #text > 16000 then return nil, "That's too much text at once. Paste it in smaller parts." end
    local list = {}
    for _, r in ipairs(run.picks) do list[#list+1] = r end
    local row, item, player, plus = 0, 1, 2, 5
    for line in text:gmatch("[^\r\n]+") do
        row = row + 1
        if #line > 512 then return nil, "Line " .. row .. " is too long." end
        local fields = Fields(line)
        if row == 1 and not L.Item(fields[1]) then
            item, player, plus = nil, nil, nil
            for i, field in ipairs(fields) do
                local k = field:lower():gsub("[%s_]", "")
                if k == "itemid" then item = i elseif k == "name" or k == "player" or k == "raidername" then player = i
                elseif k == "plus" then plus = i end
            end
            if not item or not player then return nil, "The first line needs ItemId and Name columns." end
        else
            local id, n = L.Item(fields[item]), Name(fields[player])
            -- Any name is fine here: sheets are filled before invites go
            -- out. Who may roll or win is checked at roll and award time.
            if not id or not n then return nil, "Check the item and the name on line " .. row .. "." end
            if plus and (fields[plus] or "") ~= "" and tonumber(fields[plus]) ~= 0 then
                return nil, "Line " .. row .. " has a roll bonus (Plus). Those aren't used here: set it to 0."
            end
            local ok, why = AddPick(list, n, id, false, L.Limit(p))
            if not ok then return nil, "Line " .. row .. ". " .. why end
        end
    end
    local added = #list - #run.picks
    if added == 0 then return nil, "Paste the reserves into the box first." end
    for i = #run.picks + 1, #list do Stamp(run, list[i]) end
    run.picks = list
    Save(run)
    Changed()
    return true, "Added " .. added .. " reserve" .. (added == 1 and "" or "s") .. "."
end

-- Opt in for this run only. Closing collection never changes existing picks.
function L.Collect(run, on)
    if on and (not Writable(run) or L.Active(run) or demo or L.Locked(run)) then return end
    collecting = on and run or nil
    if on then
        local p = Writable(run)
        if p then L.Warm(p.raid) end
    end
    Changed()
end
function L.Open(run)
    return run and run == collecting and Writable(run) and not L.Active(run) and not L.Locked(run)
end
-- Whisper text, safe and short enough to show in a chat line.
local function Quote(v)
    local s = Text(v):gsub("[|%c]", "")
    if #s > 40 then s = s:sub(1, 40):gsub("[\128-\255]+$", "") .. "..." end
    return '"' .. s .. '"'
end

-- Removed picks also count. A lock change has its own timestamp and
-- must not make the list of picks look newer than it is.
local function LastChange(run, player)
    local at = 0
    for _, r in ipairs(run.picks) do
        if not player or player == r.name then at = math.max(at, r.at or 0) end
    end
    for key, g in pairs(run.gone or {}) do
        if not player or player == key:match("^([^:]+):") then at = math.max(at, g.at or 0) end
    end
    if at == 0 then return "No reserve changes yet" end
    local age = math.max(0, time() - at)
    local ago = age < 60 and (age .. "s ago") or age < 3600 and (math.floor(age / 60) .. "m ago")
        or (math.floor(age / 3600) .. "h " .. math.floor(age / 60 % 60) .. "m ago")
    return "Last reserve change " .. ago
end

-- These whispers aren't recruitment replies ("!srs Inv" must never
-- auto-invite the sender). Keep outgoing reports out of crew chat too.
function L.IsReserveText(text)
    local word = strtrim(Text(text)):lower():match("^%S+")
    return word == "!sr" or word == "!srs" or word == "!mysr" or word == "[sr]"
end

-- Read-only requests stay on this PC for ten minutes, including while
-- reserves are locked. One click answers one page to the original sender.
local requests, lastAnswer = {}, nil
function L.Requests(run)
    if not run or Testing() then return {} end
    for i = #requests, 1, -1 do
        local q = requests[i]
        if q.run ~= run or GetTime() - q.at >= 600 then table.remove(requests, i) end
    end
    return requests
end

local function Request(sender, name, player)
    local run, _, edit = L.Current(true)
    if not run or not edit or not L.Members()[name] then return end
    for _, q in ipairs(L.Requests(run)) do
        if q.sender == sender and q.player == player then return end
    end
    if #requests >= 40 then return end
    local what = player and (player .. "'s SRs") or "all SRs"
    requests[#requests + 1] = { run = run, sender = sender, player = player, at = GetTime(),
        label = name .. " asked for " .. what, page = 1 }
    ns.Print(name .. " asked for " .. what .. ". Click Reply in Loot > Reserves.")
    Changed()
end

local function Pages(run, player)
    local entries = {}
    for _, r in ipairs(run.picks) do
        if not r.hard and (not player or player == r.name) then
            local item = L.Label(r.item)
            if #item > 120 then item = "Item #" .. tostring(r.item) end
            entries[#entries + 1] = (player and "" or (r.name .. " ")) .. "[" .. item .. "]"
        end
    end
    table.sort(entries)
    local pages = {}
    local line = ""
    for _, entry in ipairs(entries) do
        if #line + #entry + 2 > 158 then
            pages[#pages + 1], line = line, ""
        end
        line = line == "" and entry or line .. ", " .. entry
    end
    pages[#pages + 1] = line ~= "" and line or "None"
    return pages
end

function L.Reply(q)
    if Testing() or not q or not Writable(q.run) then return nil, "No active raid for this request." end
    local index
    for i, pending in ipairs(L.Requests(q.run)) do if q == pending then index = i end end
    if not index then return nil, "That request has expired." end
    if not L.Members()[Name(q.sender)] or ns.IsTestPlayer(q.sender) then
        table.remove(requests, index)
        return nil, "That player is no longer in the group or marked Coming."
    end
    if lastAnswer and GetTime() - lastAnswer < 0.7 then return nil, "Wait a moment before replying again." end
    local pages = Pages(q.run, q.player)
    local sig = table.concat(pages, "\n")
    if sig ~= q.sig then q.page, q.sig = 1, sig end
    local part = #pages > 1 and (" " .. q.page .. "/" .. #pages) or ""
    local text = "[SR] " .. (q.player or "All") .. part .. ": " .. pages[q.page] .. ". " .. LastChange(q.run, q.player)
    if #text > 250 then return nil, "That reply is too long." end
    local ok, sent = pcall(api.SendChat, text, "WHISPER", nil, q.sender)
    if not ok or sent == false then return nil, "Couldn't whisper the reserve list. Try again." end
    lastAnswer = GetTime()
    if q.page == #pages then table.remove(requests, index)
    else q.page = q.page + 1 end
    Changed()
    return true
end

-- Typed !sr requests that fit nothing on the loot list: the Reserves page
-- lists them with an "Add as typed" button. Kept here only, ten minutes.
local asks = {}
function L.Asks(run)
    local now, mine = GetTime(), {}
    for i = #asks, 1, -1 do
        if now - asks[i].at > 600 or L.Locked(asks[i].run) then table.remove(asks, i) end
    end
    for _, a in ipairs(asks) do
        if a.run == run then mine[#mine + 1] = a end
    end
    return mine
end
function L.Answer(ask, add)
    for i, a in ipairs(asks) do
        if a == ask then
            if add then
                local ok, why = L.Pick(a.run, a.name, a.item, false)
                if not ok then return nil, why end
            end
            table.remove(asks, i)
            Changed()
            return true
        end
    end
end
ns.On("CHAT_MSG_WHISPER", function(_, text, sender)
    if Testing() then return end
    local query = strtrim(Text(text)):lower()
    local other = query:match("^!srs%s+([^%s%-]+)$")
    if query == "!mysr" or query == "!srs" or (other and Name(other)) then
        local name = Name(sender)
        if name and not ns.IsTestPlayer(sender) then
            Request(sender, name, query == "!mysr" and name or Name(other))
        end
        return
    end
    if not collecting then return end
    local value = Text(text):match("^%s*![Ss][Rr]%s+(.+)$")
    if not value then return end
    local name = Name(sender)
    if not name or not L.Members()[name] then return end
    if L.Locked(collecting) then
        collecting = nil
        Changed()
        return
    end
    local p = Writable(collecting)
    if not p or not L.Open(collecting) then return end
    local id, why, list, count = L.Find(p.raid, value)
    if id then
        local ok, err = L.Pick(collecting, name, id, false)
        if ok then ns.Print(name .. " reserved " .. L.Show(id) .. ".")
        else ns.Print(name .. "'s !sr for " .. L.Show(id) .. " wasn't added. " .. err) end
    elseif why == "many" then
        local labels = {}
        for i, item in ipairs(list) do labels[i] = L.Label(item) end
        ns.Print(name .. "'s !sr " .. Quote(value) .. " fits " .. count .. " items: " .. table.concat(labels, ", ")
            .. (count > #labels and (" and " .. (count - #labels) .. " more") or "") .. ". Ask which one. Nothing was added.")
    elseif why == "loading" then
        ns.Print(name .. "'s !sr " .. Quote(value) .. ": item names are still loading. Ask them to whisper it again in a few seconds.")
    elseif why == "short" then
        ns.Print(name .. "'s !sr " .. Quote(value) .. " is too short to match an item.")
    else
        local typed = L.Typed(value)
        if not typed then
            ns.Print(name .. "'s !sr " .. Quote(value) .. " isn't on this raid's loot list and can't be added as typed (that takes 3 to 40 letters).")
            return
        end
        for _, a in ipairs(L.Asks(collecting)) do
            if a.name == name and a.item == typed then return end
        end
        if #asks >= 20 then table.remove(asks, 1) end
        asks[#asks + 1] = { run = collecting, name = name, item = typed, at = GetTime() }
        ns.Print(name .. "'s !sr " .. Quote(value) .. " isn't on this raid's loot list. Nothing was added: it's at the top of Reserves, where Add as typed takes it as written.")
        Changed()
    end
end)
local links = {}   -- item links seen in loot windows this session, for Announce
ns.On("LOOT_OPENED", function()
    if Testing() or not api.InGroup() then return end
    local _, plan, edit = L.Current()
    if not edit then return end
    local items = {}
    for _, slot in ipairs(api.LootSlots()) do
        -- Rare and better only (or quality not known yet): no trash loot.
        local q = api.ItemDetails(slot.link).quality
        if not slot.fromItem and Number(slot.id, 9999999) and #items < 40 and (not q or q >= 3) then
            items[#items+1] = slot.id
            if type(slot.link) == "string" and #slot.link < 200 then links[slot.id] = slot.link end
        end
    end
    if #items > 0 then
        -- Looking at the same corpse again (nothing new in it) keeps the
        -- time it was first seen: Add all uses it to tell what's already added.
        local at, old = time(), {}
        if inbox and inbox.id == plan.id and inbox.raid == plan.raid then
            for _, id in ipairs(inbox.items) do old[id] = true end
            at = tonumber(inbox.at) or at
            for _, id in ipairs(items) do if not old[id] then at = time() end end
        end
        inbox = { id = plan.id, raid = plan.raid, items = items, at = at }
        Changed()
    end
end)
function L.Seen(p)
    if not demo and p and inbox and inbox.id == p.id and inbox.raid == p.raid then return inbox.items end
    return {}
end
local dupAsk, dupAt, uidCount = nil, 0, 0
function L.Add(run, item, boss)
    if not Writable(run) then return nil, "Start a raid plan first." end
    if not ItemVal(item) then return nil, "Pick an item first, or type its name (3 to 40 letters)." end
    if not Boss(boss) then return nil, "Pick or type a boss first (48 letters at most)." end
    item, boss = ItemVal(item), Boss(boss)
    -- A crew mate may have added the same drop a moment ago: ask once.
    local dupKey = item .. "/" .. boss
    for _, d in pairs(run.drops) do
        if d.item == item and d.boss == boss and not d.result and d.by and d.by ~= Me()
            and time() - (d.at or 0) < 300 and not (dupAsk == dupKey and GetTime() - dupAt < 15) then
            dupAsk, dupAt = dupKey, GetTime()
            return nil, d.by .. " already added this drop. If a second one dropped, click Add drop again."
        end
    end
    dupAsk = nil
    -- Drops removed as added by mistake keep their number (a crew mate may
    -- still hold them) but don't count toward the limit.
    local live = 0
    for _, d in pairs(run.drops) do if d.result ~= "Removed" and d.result ~= "Deleted" then live = live + 1 end end
    for i = 1, live < MAX_DROPS and MAX_SLOTS or 0 do
        if not run.drops[i] then
            uidCount = uidCount + 1
            run.drops[i] = { item = item, boss = boss, at = time(), by = Me(), rev = 1,
                u = (Me() or "x"):lower() .. "." .. time() .. "." .. uidCount }
            Mark(run, run.drops[i].u)
            Save(run)
            Changed()
            return i
        end
    end
    return nil, "This raid already has " .. MAX_DROPS .. " drops."
end


-- Add all: everything Last loot holds, as drops, from one click. Safe to
-- click twice or after looking at the corpse again: a copy that came onto
-- the list since that loot was first seen (by anyone) is not added a second
-- time, and one removed as a mistake stays out (Reopen brings it back).
-- The boss is the one the loot list names, else the typed one.
function L.AddSeen(run, boss)
    local p = Writable(run)
    if not p then return 0, "Start a raid plan first." end
    local list = L.Seen(p)
    if #list == 0 then return 0, "No loot seen yet. Loot the boss first." end
    -- A drop's time only moves forward, so "changed since the loot was seen"
    -- holds however long the rolls take. Two minutes of slack for clocks.
    local since = (tonumber(inbox and inbox.at) or time()) - 120
    local have, gone, had, del = {}, {}, {}, {}
    for _, d in pairs(run.drops) do
        if (tonumber(d.at) or 0) >= since then
            local k = tostring(d.item) .. "/" .. tostring(d.boss)
            had[k] = true
            local t = d.result == "Removed" and gone or d.result == "Deleted" and del or have
            t[k] = (t[k] or 0) + 1
        end
    end
    local added, there, out, noBoss, failed, why, wiped = 0, 0, 0, 0, 0, nil, 0
    local bosses, one = 0, nil
    for _, id in ipairs(list) do
        local from = Boss(L.Source(p.raid, id) or boss)
        local k = tostring(id) .. "/" .. tostring(from)
        if not from then
            noBoss = noBoss + 1
        elseif (have[k] or 0) > 0 then
            have[k], there = have[k] - 1, there + 1
        elseif (gone[k] or 0) > 0 then
            gone[k], out = gone[k] - 1, out + 1
        elseif (del[k] or 0) > 0 then
            del[k], wiped = del[k] - 1, wiped + 1
        else
            -- L.Add asks once when a crew mate has the same drop. Where copies
            -- were counted above this is one more copy, so the second call
            -- is the answer; otherwise theirs is the drop.
            local i, reason = L.Add(run, id, from)
            local theirs = not i and type(reason) == "string" and reason:find("already added this drop", 1, true)
            if theirs and had[k] then i, reason = L.Add(run, id, from) end
            if theirs and not i then
                -- A crew mate added it before this loot was seen here.
                there = there + 1
            elseif i then
                added = added + 1
                if one ~= from then bosses, one = bosses + 1, from end
            else
                failed, why = failed + 1, reason
            end
        end
    end
    local msg = "Added " .. added .. " drop" .. (added == 1 and "" or "s")
        .. (bosses == 1 and (" from " .. one) or " from the last loot") .. "."
    if there > 0 then msg = msg .. " " .. there .. " already on the list." end
    if out > 0 then msg = msg .. " " .. out .. " you removed earlier left out (Reopen on History brings one back)." end
    if wiped > 0 then msg = msg .. " " .. wiped .. " you deleted left out (Add drop adds one again)." end
    if noBoss > 0 then msg = msg .. " " .. noBoss .. " not added: pick the boss in the Boss box and add those one at a time." end
    if failed > 0 then msg = msg .. " " .. failed .. " not added: " .. (why or "the list is full.") end
    return added, msg
end

-- One short-lived round. One valid roll per player, MS outranks OS.
-- Snapshot reserve eligibility at Start. A tiebreak is restricted to the tied names.
function L.Leaders(a)
    local list, best = {}, 0
    if a then
        for n, r in pairs(a.rolls) do
            local score = r.roll + (r.max == 100 and 100 or 0)
            if score > best then list, best = {}, score end
            if score == best then list[#list + 1] = n end
        end
    end
    table.sort(list)
    return list
end
local function CheckLimit(run, p)
    if L.Limit(p) == 0 then return end   -- no soft reserves: leftovers are ignored
    local counts = {}
    for _, r in ipairs(run.picks) do
        if not r.hard then
            counts[r.name] = (counts[r.name] or 0) + 1
            if counts[r.name] > L.Limit(p) then
                return r.name .. " has more reserves than the number each allows. Remove one on Reserves first."
            end
        end
    end
end
function L.Begin(run, i, tie)
    local p = Writable(run)
    local d = run and run.drops[i]
    if not p or not d or d.result then return nil, "Select a drop that has no result yet." end
    local a = L.Active(run)
    if Unsure(run, d.item) then return nil, LOADING end
    local names, mode, clash = L.Reserved(run, d.item, L.Limit(p))
    local sig = mode .. ":" .. table.concat(names, ",")
    if tie then
        if not a or a.i ~= i then return nil, "No roll is running for this drop." end
        if a.limit ~= L.Limit(p) then return nil, "The number of reserves each changed. Stop this roll first." end
        if a.sig ~= sig then return nil, "The reserves for this item changed. Click Stop roll and start it again." end
        names, mode = L.Leaders(a), "Tie"
        if #names < 2 then return nil, "There is no tie." end
    elseif a then return nil, "Stop the current roll first." end
    if clash then return nil, CLASH end
    if mode == "HR" then return nil, "Hard reserved for " .. names[1] .. ". No roll needed: click Award." end
    local excess = CheckLimit(run, p)
    if excess then return nil, excess end
    local allow = {}
    for _, n in ipairs(names) do allow[n] = true end
    active = { run = run, i = i, rolls = {}, allow = allow, mode = mode, names = names,
        untilAt = GetTime() + (L.RollTime()), limit = L.Limit(p), sig = sig }
    collecting = nil
    Changed()
    return true
end
function L.Stop()
    active = nil
    Changed()
end
function L.Roll(run, player, roll, max)
    local a = L.Active(run)
    local name = Name(player)
    if not a then return nil, "Start a roll first." end
    if a.closed then return nil, "Rolling closed. Award, reroll a tie or stop the roll." end
    if not name then return nil, "Pick a player first." end
    if not L.Members(true)[name] then return nil, "Only group members can roll." end
    if a.mode ~= "MS/OS" and not a.allow[name] then return nil, name .. " can't roll in this round." end
    if max ~= 100 and (max ~= 99 or a.mode ~= "MS/OS") then return nil, "Rolls are /roll 100 (main spec) or /roll 99 (off spec)." end
    if a.rolls[name] then return nil, name .. " already rolled. Only the first roll counts." end
    if not Number(roll, max) then return nil, "Type the roll as a number, like 87 or 87/99." end
    a.rolls[name] = { roll = tonumber(roll), max = max }
    Changed()
    return true
end
-- Practice only. Use the same eligibility, timer and first-roll checks
-- as a roll entered by hand. Never call the game's /roll command.
function L.Simulate(run, tie)
    if not demo or run ~= demo then return nil, "Simulated rolls are for practice only." end
    local a = L.Active(run)
    if not a then return nil, "Click Start roll first." end
    if a.closed then return nil, "Rolling closed. Stop the roll to start again." end
    local names = {}
    for name in pairs(L.Members(true)) do
        if not a.rolls[name] and (a.mode == "MS/OS" or a.allow[name]) then
            names[#names + 1] = name
        end
    end
    if tie and (next(a.rolls) or #names < 2) then
        return nil, "To practice a tie, start a fresh round with at least two eligible players."
    end
    if #names == 0 then return nil, "No eligible players left to roll." end
    table.sort(names)
    for i, name in ipairs(names) do
        local max = a.mode == "MS/OS" and name == "Fakemage" and not tie and 99 or 100
        local roll = tie and (i <= 2 and 90 or 65) or math.random(1, max)
        local ok, why = L.Roll(run, name, roll, max)
        if not ok then return nil, why end
    end
    return true
end

-- "Name rolls 87 (1-100)" in the game's own language (RANDOM_ROLL_RESULT),
-- English if that string is missing or has numbered placeholders.
local rollPattern
local function RollPattern()
    if not rollPattern then
        local f = Text(RANDOM_ROLL_RESULT)
        if f == "" or f:find("%%%d") or not f:find("%%s") then f = "%s rolls %d (%d-%d)" end
        f = f:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
        f = f:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
        rollPattern = "^" .. f .. "%.?$"
    end
    return rollPattern
end
ns.On("CHAT_MSG_SYSTEM", function(_, msg)
    if not active or Testing() or not L.Rolling() then return end
    local n, v, low, max = Text(msg):match(RollPattern())
    if n and low == "1" then L.Roll(active.run, n, tonumber(v), tonumber(max)) end
end)
local function RollMessage(a)
    local id = a.run.drops[a.i].item
    local label = "[" .. L.Label(id) .. "]"
    local item = links[id] or label
    local rules = "Main spec /roll 100, off spec /roll 99."
    if a.mode ~= "MS/OS" then
        rules = a.mode == "Tie" and "Reroll /roll 100, tied players only" or "Soft reserves only, /roll 100"
        local names = ": " .. table.concat(a.names, ", ")
        if #item + 3 + #rules + #names > 250 then item = label end
        if #item + 3 + #rules + #names <= 250 then rules = rules .. names end
    end
    local msg = item .. " - " .. rules
    -- How long is left to roll, when it still fits in one chat line.
    local left = math.floor((tonumber(a.untilAt) or 0) - GetTime() + 0.5)
    if left > 0 and not a.closed then
        local t = left % 60 == 0 and (left / 60 .. " min") or left >= 120 and ("about " .. math.floor(left / 60 + 0.5) .. " min") or (left .. " sec")
        local tail = (msg:sub(-1) == "." and " " or ". ") .. t .. " to roll."
        if #msg + #tail <= 250 then msg = msg .. tail end
    end
    return msg
end

local function PostLine(msg)
    if Testing() or not api.InGroup() then return nil, "No live group to announce to." end
    if #msg > 250 then return nil, "That message is too long to post." end
    local ok, sent = pcall(api.SendChat, msg, api.InRaid() and "RAID" or "PARTY")
    if not ok or sent == false then return nil, "Could not post to group chat." end
    return true
end

function L.Announce(run)
    local a = L.Active(run)
    if Testing() then return nil, "Practice never posts to chat." end
    if not a or not api.InGroup() then return nil, "Start a roll first, in a group." end
    if a.closed then return nil, "Rolling closed. Start a new roll before announcing." end
    if a.limit ~= L.Limit(Writable(run)) then return nil, "The number of reserves each changed. Stop this roll first." end
    if lastPost and GetTime() - lastPost < 4 then return nil, "Wait four seconds between announcements." end
    local d = run.drops[a.i]
    if not d or (not links[d.item] and not L.Known(d.item)) then
        return nil, "The item's name is still loading. Try again in a moment."
    end
    lastPost = GetTime()
    return PostLine(RollMessage(a))
end

-- Only a direct click starts a public announcement. No timer retries.
function L.StartFromButton(run, i, tie)
    local ok, why = L.Begin(run, i, tie)
    if not ok then return nil, why end
    if demo then return true, "Practice preview: " .. RollMessage(active) end
    if not api.InGroup() then return true, "Roll started locally. Join a group to announce it." end
    local posted, reason = L.Announce(run)
    if not posted then return true, "Roll started without a post. " .. reason .. " Click Remind to retry." end
    return true
end

-- Receiving a crew mate's lock never echoes it back into chat.
function L.ToggleLockFromButton(run)
    local on = not L.Locked(run)
    local ok, why = L.Lock(run, on)
    if not ok then return nil, why end
    local msg = (on and "Reserves locked. No more changes. " or "Reserves unlocked. ") .. LastChange(run)
    if demo then return true, "Practice preview: " .. msg end
    if not api.InGroup() then return true, why end
    -- Same four-second gap as every other post: fast clicks change the
    -- lock but don't fill raid chat.
    if lastPost and GetTime() - lastPost < 4 then
        return true, tostring(why) .. " Not announced in chat: too soon after the last post."
    end
    lastPost = GetTime()
    local sent, err = PostLine(msg)
    if not sent then return true, why .. " " .. err end
    return true, why
end

-- Tell: one line saying reserves are open (and how to whisper one in) or
-- locked. Opening them this way also starts taking !sr whispers here.
function L.Tell(run)
    local p = Writable(run)
    if Testing() then return nil, "Practice never posts to chat." end
    if not p then return nil, "Start a raid plan first." end
    if not api.InGroup() then return nil, "Join the group first: this posts in party or raid chat." end
    if lastPost and GetTime() - lastPost < 4 then return nil, "Wait a moment before posting again." end
    local limit = L.Limit(p)
    local msg
    local soft, who = 0, {}
    for _, r in ipairs(run.picks) do
        if not r.hard then
            soft = soft + 1
            who[r.name] = true
        end
    end
    local players = 0
    for _ in pairs(who) do players = players + 1 end
    local _, hr, set = L.Rules(p)
    if limit == 0 and set then
        -- MS>OS picked on purpose: one line with the rules, nothing to
        -- collect, locked or not.
        if L.Active(run) then return nil, "Stop the roll first." end
        lastPost = GetTime()
        return PostLine("Loot is MS>OS: /roll 100 main spec, /roll 99 off spec, main spec wins."
            .. (hr ~= "" and (" HR: " .. hr .. ".") or ""))
    elseif L.Locked(run) then
        msg = "Reserves are locked: " .. soft .. " in from " .. players .. " player" .. (players == 1 and "" or "s") .. ". No more changes."
    else
        if L.Active(run) then return nil, "Stop the roll first." end
        if limit == 0 then return nil, "Pick 1 SR, 2 SR, 3 SR or MS>OS on Raid groups first." end
        if not L.Open(run) then L.Collect(run, true) end
        if not L.Open(run) then return nil, "Couldn't start taking !sr whispers." end
        msg = "Soft reserves are open, " .. limit .. " each. Whisper " .. (Me() or "me")
            .. ":  !sr  and the item name or link, one item per whisper. " .. soft .. " in so far."
    end
    lastPost = GetTime()
    msg = msg .. " " .. LastChange(run) .. "."
    -- Say whom to whisper: a lookup typed in raid chat reaches nobody.
    local hint = " To look up, whisper " .. (Me() or "me") .. ": !srs, !mysr or !srs Name."
    local fits = #msg + #hint <= 250
    -- The hard reserves typed on Raid groups, when the line still has room.
    local room = hr == "" or #msg + #hr + 6 + (fits and #hint or 0) <= 250
    if hr ~= "" and room then msg = msg .. " HR: " .. hr .. "." end
    if fits then msg = msg .. hint end
    local ok, why = PostLine(msg)
    if ok and not room then why = "Posted, but the HR text didn't fit on the line. It still shows at the top of Loot." end
    return ok, why
end
-- Post: the whole reserve list, an item and its players at a time, in as
-- few lines as fit (8 at most), a line every second and a half.
local posting, lastList, postAsked
function L.Post(run)
    local p = Writable(run)
    if Testing() then return nil, "Practice never posts to chat." end
    if not p then return nil, "Start a raid plan first." end
    if not api.InGroup() then return nil, "Join the group first: this posts in party or raid chat." end
    if posting and GetTime() - posting < 20 then return nil, "The list is still being posted." end
    if lastList and GetTime() - lastList < 30 then return nil, "Wait half a minute before posting the list again." end
    if lastPost and GetTime() - lastPost < 4 then return nil, "Wait a moment before posting again." end
    if #run.picks == 0 then return nil, "There are no reserves to post yet." end
    -- Names that are still loading would post as numbers: ask once to wait.
    local unknown = false
    for _, r in ipairs(run.picks) do
        if not L.Known(r.item) then unknown = true end
    end
    if unknown and not (postAsked and GetTime() - postAsked < 60) then
        postAsked = GetTime()
        return nil, "Some item names are still loading. Click Post list again in a few seconds (a name that never loads posts as its number)."
    end
    local order, by = {}, {}
    for _, r in ipairs(run.picks) do
        local key = (r.hard and "h" or "s") .. tostring(r.item)
        if not by[key] then
            by[key] = { item = r.item, hard = r.hard, names = {} }
            order[#order + 1] = by[key]
        end
        table.insert(by[key].names, r.name)
    end
    table.sort(order, function(a, b)
        if a.hard ~= b.hard then return a.hard end
        return L.Label(a.item) < L.Label(b.item)
    end)
    local lines = {}
    local cur = (L.Locked(run) and "Reserves (locked). " or "Reserves so far. ") .. LastChange(run) .. ": "
    local left = 0
    for _, e in ipairs(order) do
        table.sort(e.names)
        local part = "[" .. L.Label(e.item) .. "] " .. (e.hard and "HR " or "") .. table.concat(e.names, ", ")
        if #part > 200 then part = part:sub(1, 200):gsub("[\128-\255]+$", "") .. "..." end
        if #cur + #part + 2 > 240 then
            if #lines >= 7 then left = left + 1
            else
                lines[#lines + 1] = cur
                cur = part
            end
        elseif cur:sub(-2) == ": " then cur = cur .. part
        else cur = cur .. "; " .. part end
    end
    if left > 0 then cur = cur .. " ...and " .. left .. " more" end
    lines[#lines + 1] = cur
    local channel = api.InRaid() and "RAID" or "PARTY"
    lastPost, lastList = GetTime(), GetTime()
    posting = GetTime()
    local i = 0
    local function Next()
        i = i + 1
        if not lines[i] or not api.InGroup() then posting = nil; return end
        api.SendChat(lines[i], channel)
        if lines[i + 1] then C_Timer.After(1.5, ns.Safe(Next)) else posting = nil end
    end
    Next()
    return true, #lines > 1 and ("Posting the list in " .. #lines .. " lines.") or nil
end

-- Preview and accept re-evaluate the exact same decision. A late roll, a
-- changed reserve or a different plan must never silently change the award.
function L.Decision(run, i, result, player)
    local p = Writable(run)
    local d = run and run.drops[i]
    if not p or not d or d.result or not outcomes[result] then return nil, "Select a drop that has no result yet." end
    local a = L.Active(run)
    if a and (a.i ~= i or a.limit ~= L.Limit(p)) then return nil, "Stop the roll that is running first." end
    if a and result == "Removed" then return nil, "Stop the roll first." end   -- no misclick mid-roll
    local name, roll
    if result == "Award" then
        local excess = CheckLimit(run, p)
        if excess then return nil, excess end
        if Unsure(run, d.item) then return nil, LOADING end
        local names, mode, clash = L.Reserved(run, d.item, L.Limit(p))
        if clash then return nil, CLASH end
        if a and a.sig ~= mode .. ":" .. table.concat(names, ",") then
            return nil, "The reserves for this item changed. Click Stop roll and start it again."
        end
        local leaders = L.Leaders(a)
        if #leaders > 1 then return nil, "It's a tie. Click Reroll first." end
        name = leaders[1] or Name(player)
        if leaders[1] and not L.Members(true)[name] then
            return nil, name .. " rolled highest but left the group. Click Stop roll, then give it by hand."
        end
        if not name or not L.Members(true)[name] then return nil, "Pick a player in your group first." end
        if a and not leaders[1] then return nil, "Nobody rolled yet. Click Stop roll to give it to someone without a roll." end
        if mode == "HR" and names[1] ~= name then return nil, "Hard reserved for " .. names[1] end
        if mode == "SR" then
            local ok = false
            for _, n in ipairs(names) do if n == name then ok = true end end
            if not ok then return nil, "Only players who reserved this can win it." end
        end
        roll = a and a.rolls[name]
    end
    local label = name and (name .. (roll and (" (rolled " .. roll.roll .. (roll.max == 99 and ", off spec" or "") .. ")")
        or " (no roll)")) or (result == "DE" and "Disenchanted") or (result == "Removed" and "Removed (added by mistake)") or "Unclaimed"
    return { run = run, i = i, d = d, result = result, name = name, roll = roll, label = label, round = a }
end
function L.Confirm(q)
    local now = L.Decision(q.run, q.i, q.result, q.name)
    if not now or now.d ~= q.d or now.round ~= q.round or now.label ~= q.label then
        return nil, "Something changed since you clicked. Check the drop and try again."
    end
    local d = now.d
    d.result, d.winner, d.at = now.result, now.name, time()
    d.by, d.rev = Me(), math.min((d.rev or 0) + 1, MAX_REV)
    if now.roll then d.roll, d.max = now.roll.roll, now.roll.max end
    active = nil
    if d.u then Mark(q.run, d.u) end
    Changed()
    if demo then return true, "Practice result saved. Nothing was sent." end
    return true, "Saved. " .. (L.CrewOnline() > 0 and "Your crew gets it in a few seconds." or "No crew mates are online to get it.")
end

-- What a saved result says, as History shows it.
function L.Outcome(d)
    if d.result == "Award" then return "Won by " .. (d.winner or "?") end
    if d.result == "Removed" then return "Removed (added by mistake)" end
    if d.result == "Deleted" then return "Deleted from History" end
    return d.result == "DE" and "Disenchanted" or d.result or "No result yet"
end
-- Reopen: take a saved result off a drop, so it can be rolled or given
-- again. Travels as the same drop record with no result and one more
-- change, which every build already takes. q = { run, i, d, rev } as it
-- was when the user clicked: anything changed since, and nothing happens.
function L.Reopen(q)
    local run, d = q.run, q.d
    if not Writable(run) then return nil, "Only the raid plan that is running can be changed." end
    if L.Active(run) then return nil, "Stop the roll that is running first." end
    if run.drops[q.i] ~= d or not d.result or d.result == "Deleted" or (d.rev or 0) ~= q.rev then
        return nil, "Something changed since you clicked. Check the drop and try again."
    end
    local was = L.Outcome(d)
    d.result, d.winner, d.roll, d.max = nil, nil, nil, nil
    d.at, d.by, d.rev = time(), Me(), math.min((d.rev or 0) + 1, MAX_REV)
    if d.u then Mark(run, d.u) end
    Changed()
    if demo then return true, "Practice drop reopened (it was: " .. was .. "). Nothing was sent." end
    return true, "Drop " .. q.i .. " is open again (it was: " .. was .. "). "
        .. (L.CrewOnline() > 0 and "Your crew gets it in a few seconds." or "No crew mates are online to get it.")
end

-- Delete (History): a drop leaves History for good. There is no record
-- for taking a drop away, so it stays in its place as a drop with the
-- result "Deleted" that nothing shows: every build already takes that, and
-- an older copy can't bring it back. (A build without Delete shows it as a
-- closed result it can Reopen.) Where it goes: "crew" for the plan that is
-- held, running or ended, since its loot is still shared; "local" for an
-- older saved raid; "practice"; or nil and why not.
function L.DeleteScope(run)
    if type(run) ~= "table" or type(run.drops) ~= "table" then return nil, "Pick a raid first." end
    if run == demo then return "practice" end
    local st = ns.CrewStore()
    local p = st and st.plan
    if type(p) == "table" and p.id == run.id and p.raid == run.raid then
        if L.RaidTest() then return nil, "The raid test is on. Turn it off first." end
        return "crew"
    end
    return "local"
end
-- q = { run, i, d, rev } as it was when the user clicked.
function L.Delete(q)
    local run, d = q.run, q.d
    local scope, why = L.DeleteScope(run)
    if not scope then return nil, why end
    if active and active.run == run then return nil, "Stop the roll that is running first." end
    if run.drops[q.i] ~= d or d.result == "Deleted" or (d.rev or 0) ~= q.rev then
        return nil, "Something changed since you clicked. Check the drop and try again."
    end
    d.result, d.winner, d.roll, d.max = "Deleted", nil, nil, nil
    d.at, d.by, d.rev = time(), Me(), math.min((d.rev or 0) + 1, MAX_REV)
    if scope == "crew" and d.u then Mark(run, d.u) end
    Changed()
    if scope == "practice" then return true, "Practice drop deleted. Nothing was sent." end
    if scope == "local" then return true, "Drop " .. q.i .. " is deleted from that raid's History on this PC." end
    return true, "Drop " .. q.i .. " is deleted from History. "
        .. (L.CrewOnline() > 0 and "Your crew gets it in a few seconds." or "No crew mates are online to get it yet.")
end

function L.Demo() return demo ~= nil end
ns.AddCommand("loot", "open Raid Builder > Loot; test starts a private practice raid, test off leaves it", function(arg)
    arg = strtrim(arg or ""):lower()
    if arg == "test" then
        if not demo and active and L.Active(active.run) then ns.Print("Stop the current roll first.") return end
        if not demo then
            collecting = nil
            demoPlan = { id = "practice:1", raid = "ony", sr = 1 }
            demo = { id = demoPlan.id, raid = "ony", at = time(), picks = {}, drops = {}, gone = {} }
            L.Pick(demo, "Faketank", 17078, false)
            L.Pick(demo, "Fakeheals", 17078, false)
            L.Add(demo, 17078, "Onyxia")
        end
        if ns.ShowPracticeRolls then ns.ShowPracticeRolls() end
    elseif arg == "test off" then
        if demo then active, demo, demoPlan = nil, nil, nil end
    elseif arg ~= "" then
        local cmd = ns.LOOT_CMD or "/poogey loot"
        ns.Print("Use " .. cmd .. ", " .. cmd .. " test or " .. cmd .. " test off.")
        return
    end
    if ns.OpenRaidLoot then ns.OpenRaidLoot() end
end)
