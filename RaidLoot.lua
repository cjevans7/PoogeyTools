-- Raid loot for the full addon. Only the plan starter writes the ledger.
-- Saved separately from the expiring plan; rolls and loot previews are local.
local _, ns = ...
local api = ns.API
local L = {}
ns.RaidLoot = L
local MAX_RUNS, MAX_DROPS, MAX_PICKS = 10, 80, 120
local MAX_SLOTS = 200   -- drop numbers accepted from saved data and crew (a later build may raise MAX_DROPS)
local demo, demoPlan, active, inbox, lastPost
local outcomes = { Award = true, DE = true, Unclaimed = true }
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
-- Item names, kept once known. An unknown one is asked for again at most
-- every 5 seconds (the screen redraws often while a roll runs).
local itemNames, asked = {}, {}
function L.Known(id)
    if itemNames[id] then return itemNames[id] end
    local now = GetTime()
    if asked[id] and now - asked[id] < 5 then return end
    asked[id] = now
    local ok, name = pcall(api.RaidItemName, id)
    if ok and Text(name) ~= "" then
        itemNames[id] = name
        return name
    end
end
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
local function Changed()
    if ns.RaidPlanChanged then ns.RaidPlanChanged() end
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
            if type(r) == "table" and Name(r.name) and Number(r.item, 9999999) then
                r.name, r.item, r.hard = Name(r.name), tonumber(r.item), r.hard == true
                picks[#picks + 1] = r
            end
        end
    end
    if type(run.drops) == "table" then
        for i = 1, MAX_SLOTS do
            local d = run.drops[i]
            if type(d) == "table" and Number(d.item, 9999999) and Boss(d.boss) then
                d.item, d.boss = tonumber(d.item), Boss(d.boss)
                d.at = Number(d.at, 9999999999) or run.at
                d.roll, d.max = Number(d.roll, 100), Number(d.max, 100)
                d.winner = Name(d.winner)
                if d.result ~= nil and (type(d.result) ~= "string" or d.result == "" or #d.result > 24) then
                    d.result = nil
                end
                drops[i] = d
            end
        end
    end
    run.picks, run.drops = picks, drops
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
    local r = { id = plan.id, raid = plan.raid, at = time(), drops = {}, picks = {} }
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
    local own = p and Owner(p.id)
    local edit = own and own == Me() and not Testing()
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
    return p and Number(p.sr, 2) or 0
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
function L.Reserved(run, item, limit)
    local names = {}
    for _, r in ipairs(run.picks) do
        if r.item == item then
            if r.hard then return { r.name }, "HR" end
            if limit > 0 then names[#names + 1] = r.name end
        end
    end
    table.sort(names)
    return names, #names > 0 and "SR" or "MS/OS"
end
local function Writable(run)
    local current, p, edit = L.Current()
    if run and edit and current == run then return p end
end
-- The round for this run. When its three minutes are up it stops taking
-- /roll lines from chat but keeps the rolls it has, until Award, Reroll or
-- Stop roll.
function L.Active(run)
    if active and not Writable(active.run) then active = nil end
    if active then active.closed = GetTime() >= active.untilAt end
    if active and active.run == run then return active end
end
function L.Rolling() return active ~= nil and GetTime() < active.untilAt end
local function AddPick(list, name, id, hard, limit)
    local used = 0
    for _, r in ipairs(list) do
        if r.item == id and (hard or r.hard or name == r.name) then
            return nil, "Already reserved, or hard reserved for someone. Remove that reserve first."
        end
        if r.name == name and not r.hard then used = used + 1 end
    end
    if not hard and used >= limit then return nil, name .. " has no reserves left. The number each is set on Roster." end
    if #list >= MAX_PICKS then return nil, "The reserve list is full (" .. MAX_PICKS .. ")." end
    list[#list + 1] = { name = name, item = id, hard = hard }
    return true
end
function L.Pick(run, player, id, hard)
    local p, name = Writable(run), Name(player)
    if not p or L.Active(run) then return nil, "Only whoever started the plan can change reserves, and not during a roll." end
    if not name or not L.Members()[name] then return nil, "Pick a player in the group or marked Coming." end
    if not Number(id, 9999999) then return nil, "Pick an item first." end
    local ok, err = AddPick(run.picks, name, tonumber(id), hard, L.Limit(p))
    if ok then Save(run) end
    Changed()
    return ok, err
end
function L.Remove(run, row)
    if not Writable(run) or L.Active(run) then return end
    for i, r in ipairs(run.picks) do
        if r == row then table.remove(run.picks, i); Changed(); return true end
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
        if not r.hard then lines[#lines+1] = r.item .. "," .. r.name .. ",,,0" end
    end
    return table.concat(lines, "\n")
end
function L.Import(run, text)
    local p = Writable(run)
    if not p or L.Active(run) then return nil, "Only whoever started the plan can import, and not during a roll." end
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
    run.picks = list
    Save(run)
    Changed()
    return true, "Added " .. added .. " reserve" .. (added == 1 and "" or "s") .. "."
end

-- Opt in for this run only. Closing collection never changes existing picks.
local collecting
function L.Collect(run, on)
    if on and (not Writable(run) or L.Active(run) or demo) then return end
    collecting = on and run or nil
    Changed()
end
function L.Open(run) return run and run == collecting and Writable(run) and not L.Active(run) end
ns.On("CHAT_MSG_WHISPER", function(_, text, sender)
    if not collecting or Testing() or not L.Open(collecting) then return end
    local value = Text(text):match("^![Ss][Rr]%s+(.+)$")
    if not value then return end
    local name = Name(sender)
    if not name or not L.Members()[name] then return end
    local ok, err = L.Pick(collecting, name, L.Item(value), false)
    ns.Print(name .. " reserve: " .. (ok and "added." or err))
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
        inbox = { id = plan.id, raid = plan.raid, items = items }
        Changed()
    end
end)
function L.Seen(p)
    if not demo and p and inbox and inbox.id == p.id and inbox.raid == p.raid then return inbox.items end
    return {}
end
function L.Add(run, item, boss)
    if not Writable(run) then return nil, "Only whoever started the plan can add a drop." end
    if not Number(item, 9999999) then return nil, "Pick an item first." end
    if not Boss(boss) then return nil, "Pick or type a boss first (48 letters at most)." end
    for i = 1, MAX_DROPS do
        if not run.drops[i] then
            run.drops[i] = { item = tonumber(item), boss = Boss(boss), at = time() }
            Save(run)
            Changed()
            return i
        end
    end
    return nil, "This raid already has " .. MAX_DROPS .. " drops."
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
    local names, mode = L.Reserved(run, d.item, L.Limit(p))
    if tie then
        if not a or a.i ~= i then return nil, "No roll is running for this drop." end
        if a.limit ~= L.Limit(p) then return nil, "The number of reserves each changed. Stop this roll first." end
        names, mode = L.Leaders(a), "Tie"
        if #names < 2 then return nil, "There is no tie." end
    elseif a then return nil, "Stop the current roll first." end
    if mode == "HR" then return nil, "Hard reserved for " .. names[1] .. ". Pick them under Player and click Award." end
    local excess = CheckLimit(run, p)
    if excess then return nil, excess end
    local allow = {}
    for _, n in ipairs(names) do allow[n] = true end
    active = { run = run, i = i, rolls = {}, allow = allow, mode = mode, names = names,
        untilAt = GetTime() + 180, limit = L.Limit(p) }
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
function L.Announce(run)
    local a = L.Active(run)
    if Testing() then return nil, "Practice never posts to chat." end
    if not a or not api.InGroup() then return nil, "Start a roll first, in a group." end
    if a.limit ~= L.Limit(Writable(run)) then return nil, "The number of reserves each changed. Stop this roll first." end
    if lastPost and GetTime() - lastPost < 4 then return nil, "Wait a moment before posting again." end
    local d = run.drops[a.i]
    local item = links[d.item] or (L.Known(d.item) and ("[" .. L.Known(d.item) .. "]"))
    if not item then return nil, "The item's name is still loading. Try again in a moment." end
    local msg = item .. " - "
    if a.mode == "MS/OS" then msg = msg .. "Main spec /roll 100, off spec /roll 99."
    else
        local names = table.concat(a.names, ", ")
        msg = msg .. a.mode .. " only: /roll 100. "
        if #msg + #names <= 250 then msg = msg .. names end
    end
    if #msg > 250 then return nil, "That message is too long to post." end
    lastPost = GetTime()
    api.SendChat(msg, api.InRaid() and "RAID" or "PARTY")
    return true
end

-- One immutable outcome per numbered drop. Only mutually saved crew running
-- full Poogey Tools receive it. No automatic catch-up flood on login.
local function Packet(run, i)
    local d = run.drops[i]
    return table.concat({ "D1", run.id, run.raid, i, d.item, d.boss, d.result, d.winner or "",
        d.roll or "", d.max or "", d.at }, "\t")
end
function L.CanShare(run)
    local st = ns.CrewStore()
    local p = st and st.plan
    return not Testing() and type(p) == "table" and run and run.id == p.id and run.raid == p.raid and Owner(run.id) == Me()
end
function L.Share(run, i)
    if not L.CanShare(run) or not run.drops[i] or not run.drops[i].result then
        return nil, "Only whoever started the plan can share its results."
    end
    local packet = Packet(run, i)
    if #packet > 240 then return nil, "That result is too long to send." end
    local sent, missed = 0, 0
    if ns.CrewBroadcastSaved then sent, missed = ns.CrewBroadcastSaved({ packet }) end
    if (missed or 0) > 0 then return nil, "Too much is being sent to your crew right now. Click Share in History in a moment." end
    sent = sent or 0
    if sent == 0 then return true, "No crew mates online to send it to." end
    return true, "Sent to " .. sent .. " crew mate" .. (sent == 1 and "" or "s") .. "."
end
-- From the plan starter only. Fields after the 11th (a later build) are
-- ignored. A result for a drop already held replaces it only when it is
-- newer, so a later build can send a correction. Practice and the raid
-- test don't block this: it only ever goes to the real plan's log.
local function OnResult(sender, _, text, saved)
    if not saved or #text > 240 then return end
    local f = {}
    for s in (text .. "\t"):gmatch("([^\t]*)\t") do f[#f+1] = s end
    local st = ns.CrewStore()
    local p = st and st.plan
    if #f < 11 or f[1] ~= "D1" or type(p) ~= "table" or f[2] ~= p.id or f[3] ~= p.raid
        or not Owner(p.id) or Owner(p.id):lower() ~= sender or Owner(p.id) == Me() then return end
    local i, item, boss = Number(f[4], MAX_SLOTS), Number(f[5], 9999999), Boss(f[6])
    local result, winner, roll, max = f[7], Name(f[8]), Number(f[9], 100), Number(f[10], 100)
    local at = Number(f[11], 9999999999)
    if not i or not item or not boss or not outcomes[result] or not at then return end
    if result == "Award" then
        if not winner or winner ~= f[8] then return end
    elseif f[8] ~= "" or f[9] ~= "" then return end
    if (f[9] ~= "" or f[10] ~= "") and (not roll or (max ~= 99 and max ~= 100) or roll > max) then return end
    local r = Lookup(p, true)
    local old = r and r.drops[i]
    if not r or (old and (old.at or 0) >= at) then return end
    r.drops[i] = { item = item, boss = boss, result = result, winner = winner, roll = roll, max = max, at = at }
    Save(r)
    Changed()
end
if ns.CrewRegister then ns.CrewRegister("D1", OnResult) end

-- Preview and accept re-evaluate the exact same decision. A late roll, a
-- changed reserve or a different plan must never silently change the award.
function L.Decision(run, i, result, player)
    local p = Writable(run)
    local d = run and run.drops[i]
    if not p or not d or d.result or not outcomes[result] then return nil, "Select a drop that has no result yet." end
    local a = L.Active(run)
    if a and (a.i ~= i or a.limit ~= L.Limit(p)) then return nil, "Stop the roll that is running first." end
    local name, roll
    if result == "Award" then
        local excess = CheckLimit(run, p)
        if excess then return nil, excess end
        local names, mode = L.Reserved(run, d.item, L.Limit(p))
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
        or " (no roll)")) or (result == "DE" and "Disenchanted" or "Unclaimed")
    return { run = run, i = i, d = d, result = result, name = name, roll = roll, label = label, round = a }
end
function L.Confirm(q)
    local now = L.Decision(q.run, q.i, q.result, q.name)
    if not now or now.d ~= q.d or now.round ~= q.round or now.label ~= q.label then
        return nil, "Something changed since you clicked. Check the drop and try again."
    end
    local d = now.d
    d.result, d.winner, d.at = now.result, now.name, time()
    if now.roll then d.roll, d.max = now.roll.roll, now.roll.max end
    active = nil
    Changed()
    if demo then return true, "Practice result saved. Nothing was sent." end
    local _, why = L.Share(q.run, q.i)
    return true, "Saved. " .. (why or "")
end

function L.Demo() return demo ~= nil end
ns.AddCommand("loot", "open Group > Loot; test starts a private practice raid, test off leaves it", function(arg)
    arg = strtrim(arg or ""):lower()
    if arg == "test" then
        if active and L.Active(active.run) then ns.Print("Stop the current roll first.") return end
        if not demo then
            collecting = nil
            demoPlan = { id = "practice:1", raid = "ony", sr = 1 }
            demo = { id = demoPlan.id, raid = "ony", at = time(), picks = {}, drops = {} }
            L.Pick(demo, "Faketank", 17078, false)
            L.Pick(demo, "Fakeheals", 17078, false)
            L.Add(demo, 17078, "Onyxia")
        end
    elseif arg == "test off" then
        if demo then active, demo, demoPlan = nil, nil, nil end
    elseif arg ~= "" then ns.Print("Use /poogey loot, /poogey loot test or /poogey loot test off.") return end
    if ns.OpenRaidLoot then ns.OpenRaidLoot() end
end)
