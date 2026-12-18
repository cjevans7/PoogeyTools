-- Raid Builder > Loot. Fixed controls above a reusable list. Nothing here gives items.
local _, ns = ...
local L = ns.RaidLoot
local ui, kit, run, plan, edit, picked, player, history, previous
local page = "sr"
local ROW = 25
local function Say(ok, why)
    if why then ns.Print(why) elseif not ok then ns.Print("Check the current plan and selection.") end
    ns.RefreshRaidLoot()
end

-- Poogey Raid loads this same file: each addon keeps its own popup, so the
-- one that loaded last doesn't answer for the other.
local POPUP = ns.POOGEY_RAID and "POOGEYRAID_LOOT_RESULT" or "POOGEYTOOLS_LOOT_RESULT"
StaticPopupDialogs[POPUP] = {
    text = "%s\n\nSave this result? It can't be changed later. This does not move the item.",
    button1 = "Save", button2 = "Cancel", timeout = 0, whileDead = 1, hideOnEscape = true, preferredIndex = 3,
    OnAccept = ns.Safe(function(_, decision) Say(L.Confirm(decision)) end),
}
local function Confirm(result)
    local q, why = L.Decision(run, picked, result, player)
    if not q then Say(nil, why); return end
    local text = "Drop " .. picked .. "   " .. q.d.boss .. "\n" .. L.Label(q.d.item) .. "\n" .. q.label
    if q.name then text = text .. "   (won " .. L.Wins(run, q.name) .. " so far)" end
    text = text .. (L.Demo() and "\nPractice only" or "\nYour crew mates get this result.")
    if not StaticPopup_Show(POPUP, text, nil, q) then
        ns.Print("The game couldn't show the question right now. Close other popups and click again.")
    end
end

local function Choose(b, options, action)
    if #options == 0 then ns.Print("No choices yet."); return end
    local before, tab = run, page
    ns.Skin.Choose(b, options, function(value)
        if before ~= L.Current() or page ~= tab then ns.Print("Plan changed. Pick again."); return end
        action(value)
        ns.RefreshRaidLoot()
    end)
end
local function Button(f, x, y, w, title, tip, fn)
    local b = kit.button(f, title, w, function(self)
        if run ~= L.Current() or (f.needRun and not (run and plan)) then ns.RefreshRaidLoot(); return end
        fn(self)
        ns.RefreshRaidLoot()
    end, tip, false, 22)
    b:SetPoint("TOPLEFT", x, -y)
    return b
end
local function Line(parent, x, y, right)
    local t = kit.label(parent)
    t:SetPoint("TOPLEFT", x, -y)
    t:SetPoint("TOPRIGHT", -right, -y)
    return t
end
local function Bar(y, needRun)
    local f = CreateFrame("Frame", nil, ui)
    f:SetPoint("TOPLEFT", 0, -y)
    f:SetPoint("TOPRIGHT", 0, -y)
    f:SetHeight(24)
    f.needRun = needRun
    return f
end
local function Who(b)
    local names, options = {}, {}
    for n in pairs(L.Members(page ~= "sr")) do names[#names+1] = n end
    table.sort(names)
    for _, n in ipairs(names) do
        options[#options+1] = { n .. "  (" .. L.Wins(run, n) .. " wins)", n, n == player }
    end
    Choose(b, options, function(n) player = n end)
end
-- The item the box means. One picked from a list or Shift-clicked is kept
-- by its number (the box shows its name); typing over it looks the text up
-- on the raid's loot list, and text that fits nothing there counts as a
-- typed item. Returns the item (or nil), and a line that says which.
local chosen
local function ItemPicked()
    local text = strtrim(ui.item:GetText())
    if chosen and text == chosen.text then return chosen.id, L.Show(chosen.id) end
    if text == "" then return nil, "No item picked" end
    if not plan then
        local n = L.Item(text)
        return n, n and L.Show(n) or "No item picked"
    end
    local id, why, _, count = L.Find(plan.raid, text)
    if id then return id, L.Show(id) end
    if why == "many" then return nil, "|cffffd100" .. count .. " items fit: type more of the name|r" end
    if why == "loading" then return nil, "Item names are loading..." end
    if why == "short" then return nil, "Type at least 3 letters" end
    local typed = L.Typed(text)
    if typed then return typed, "|cffffd100Not on the loot list:|r used as typed" end
    return nil, "|cffff7777Not an item name (3 to 40 letters)|r"
end
local function PickItem(id, autoBoss)
    local text = L.Known(id) or tostring(id)
    chosen = { id = id, text = text }
    ui.item:SetText(text)
    ui.item:ClearFocus()
    local source = autoBoss and plan and L.Source(plan.raid, id)
    if source then ui.boss:SetText(source) end
end
-- Reserve the item in the box for the picked player. A typed item gets
-- its own chat line, so a typo doesn't slip in unnoticed.
local function Reserve(hard)
    local item = ItemPicked()
    local ok, why = L.Pick(run, player, item, hard)
    if ok and type(item) == "string" then
        why = (hard and "Hard reserved" or "Reserved") .. " as typed (it isn't on the loot list): " .. L.Label(item) .. " for " .. tostring(player) .. ". Remove it below if that was a typo."
    end
    Say(ok, why)
end
local function Items(button, list, autoBoss)
    local opts = {}
    for _, id in ipairs(list) do
        opts[#opts+1] = { L.Label(id), id, id == ItemPicked() }
    end
    Choose(button, opts, function(id) PickItem(id, autoBoss) end)
end
local function BuildInputs()
    local f = Bar(28, true)
    ui.inputs = f
    Button(f, 4, 0, 52, "Boss", "Pick a boss to browse its loot, or type a boss in the box.", function(self)
        local choices = {}
        for _, e in ipairs(L.Tables(plan.raid)) do
            choices[#choices+1] = { e[1], e[1], ui.boss:GetText() == e[1] }
        end
        Choose(self, choices, function(name)
            ui.boss:SetText(name)
            ui.boss:ClearFocus()
            ui.item:SetText("")
        end)
    end)
    ui.boss = kit.edit(f, 144, 48)
    ui.boss:SetPoint("TOPLEFT", 64, -1)
    kit.tip(ui.boss, "Boss or other source for the next drop. You can type any name here.")
    Button(f, 218, 0, 60, "Items", "Choose from what this boss can drop. If a line says Item and a number, its name is still loading: open the list again.", function(self)
        for _, e in ipairs(L.Tables(plan.raid)) do
            if e[1] == ui.boss:GetText() then Items(self, e[2]); return end
        end
        ns.Print("Choose a boss from the Boss list first.")
    end)
    ui.item = kit.edit(f, 96, 250)
    ui.item:SetPoint("TOPLEFT", 286, -1)
    kit.tip(ui.item, "The item. Pick it with Items or Last loot, click in this box and Shift-click the item in your bags or in chat, or type part of its name. A name that isn't on this raid's loot list is used as typed, for something the list doesn't have.")
    for _, box in ipairs({ ui.item, ui.boss }) do
        box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    end
    ui.item:SetScript("OnTextChanged", ns.Safe(function() ns.RefreshRaidLoot() end))
    if ns.OnInsertLink then
        ns.OnInsertLink(function(text)
            if ui.item:IsVisible() and ui.item:HasFocus() and L.Item(text) then PickItem(L.Item(text), true) end
        end)
    end
    ui.seen = Button(f, 390, 0, 96, "Last loot", "Rare and better items from the last corpse or chest you looted in your group. The boss is filled in when the addon knows it: check it.", function(self)
        Items(self, L.Seen(plan), true)
    end)
    ui.itemText = Line(f, 492, 4, 4)

    f = Bar(54, true)
    ui.sr = f
    ui.srPlayer = Button(f, 4, 0, 108, "Player", "Choose yourself, a group member or a player marked Coming.", Who)
    Button(f, 115, 0, 66, "Reserve", "Soft reserve the item above for this player. How many each player gets is set on Roster.", function()
        Reserve(false)
    end)
    Button(f, 184, 0, 90, "Hard reserve", "Keep the item above for this player only: nobody rolls on it. Doesn't count against their soft reserves.", function()
        Reserve(true)
    end)
    ui.collect = Button(f, 277, 0, 86, "Take !sr", "While this is on, a whisper to you that says !sr and an item (its name or part of it, a link, or its number) from someone in your group or marked Coming adds their reserve. One item per whisper. Nothing is whispered back: chat tells you what was added, and a name that fits several items or none is not added. Click again to stop.", function()
        if L.Demo() then ns.Print("Practice ignores all whispers."); return end
        if L.Locked(run) then ns.Print("Reserves are locked. Click Unlock first."); return end
        if L.Limit(plan) == 0 then ns.Print("Set 1 or 2 reserves each on Roster first."); return end
        L.Collect(run, not L.Open(run))
    end)
    Button(f, 366, 0, 76, "Announce", "Post one line in raid or party chat. While reserves are open it says so and how to whisper one to you (and starts taking !sr whispers here). While they are locked it says they are locked. Anyone in the crew can click it, whenever they like. Never posts in practice.", function()
        Say(L.Tell(run))
    end)
    Button(f, 445, 0, 70, "Post list", "Post every reserve in raid or party chat: each item with who reserved it, in as few lines as fit (8 at most). Anyone in the crew can click it. Never posts in practice.", function()
        Say(L.Post(run))
    end)
    ui.lock = Button(f, 518, 0, 62, "Lock", "Lock or unlock reserves for your crew and announce the change in raid or party chat. Lookups still work. After unlocking, click Take !sr to collect again. Practice gives a private preview.", function()
        Say(L.ToggleLockFromButton(run))
    end)

    f = Bar(54, true)
    ui.drops = f
    ui.add = Button(f, 4, 0, 84, "Add drop", "Add the item above as a drop from the boss above. Add it once for each copy that dropped.", function()
        local i, why = L.Add(run, (ItemPicked()), ui.boss:GetText())
        if i then
            if not L.Active(run) then picked, player = i, nil end
            ui.item:SetText("")
        else ns.Print(why) end
    end)
    ui.start = Button(f, 92, 0, 82, "Start roll", "Announce this drop and the roll rules in raid or party chat. Watch rolls for three minutes and stop taking !sr picks. Reroll asks only tied players. Practice shows a private preview.", function()
        local a = L.Active(run)
        Say(L.StartFromButton(run, picked, a ~= nil))
    end)
    ui.announce = Button(f, 178, 0, 86, "Announce", "Repeat the roll request in raid or party chat. Wait four seconds between posts.", function() Say(L.Announce(run)) end)
    ui.simulate = Button(f, 178, 0, 86, "Simulate", "Roll for eligible practice players who haven't rolled yet. Shift-click in a fresh round to force a tie. Nothing goes to chat.", function()
        Say(L.Simulate(run, IsShiftKeyDown and IsShiftKeyDown()))
    end)
    ui.roller = Button(f, 268, 0, 120, "Player", "Pick someone in your group, to type their roll in or to give them the drop without a roll. During a roll, Award goes to the highest roll.", Who)
    ui.value = kit.edit(f, 62, 7)
    ui.value:SetPoint("TOPLEFT", 396, -1)
    kit.tip(ui.value, "Type a roll for the picked player, like 87 (main spec) or 87/99 (off spec). Only a player's first roll counts.")
    local function EnterRoll()
        local v, max = ui.value:GetText():match("^(%d+)/(%d+)$")
        local ok, why = L.Roll(run, player, tonumber(v or ui.value:GetText()), tonumber(max) or 100)
        if ok then ui.value:SetText(""); ui.value:ClearFocus() end
        Say(ok, why)
    end
    ui.value:SetScript("OnEnterPressed", ns.Safe(EnterRoll))
    ui.addRoll = Button(f, 466, 0, 72, "Add roll", "Add a missed roll for the picked player before the three minutes are up. Works in practice.", EnterRoll)
    Button(f, 542, 0, 92, "Stop roll", "Throw away this round's rolls. The drop stays open, with no result.", function() L.Stop() end)

    f = Bar(80, true)
    ui.finish = f
    Button(f, 4, 0, 68, "Award", "Give the selected drop to the highest roll, or to the picked player when no roll is running. Asks first. Only writes it down: hand the item over yourself.", function() Confirm("Award") end)
    Button(f, 76, 0, 86, "Disenchant", "Write down that the selected drop was disenchanted. Asks first. Doesn't disenchant anything.", function() Confirm("DE") end)
    Button(f, 166, 0, 90, "Unclaimed", "Write down that nobody took the selected drop. Asks first.", function() Confirm("Unclaimed") end)
    ui.round = Line(f, 264, 4, 4)
end

local function RunLabel(r)
    return ns.RaidInfo(r.raid).short .. "  " .. date("%d %b %H:%M", r.at)
end
local function BuildReview()
    local f = Bar(29)
    ui.review = f
    ui.run = Button(f, 4, 0, 190, "Raid", "Choose one of the last ten raids, ended plans included.", function(self)
        local choices = {}
        for _, r in ipairs(L.Runs()) do choices[#choices+1] = { RunLabel(r), r, r == history } end
        Choose(self, choices, function(r) history = r; ui.filter:SetText(""); ui.scroll:SetVerticalScroll(0) end)
    end)
    ns.Skin.ChoiceButton(ui.run)
    local label = kit.label(f)
    label:SetPoint("LEFT", ui.run, "RIGHT", 10, 0)
    label:SetText("Search")
    ui.filter = kit.edit(f, 185, 60)
    ui.filter:SetPoint("LEFT", label, "RIGHT", 8, 0)
    kit.tip(ui.filter, "Show only lines with this text: a boss, an item, a player or a result.")
    ui.filter:SetScript("OnTextChanged", ns.Safe(function() ui.scroll:SetVerticalScroll(0); ns.RefreshRaidLoot() end))
    ui.filter:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    Button(f, 454, 0, 108, "Sync with crew", "Compare the current plan's loot list with every crew mate who is online, and fill in whatever either side is missing. It happens by itself too; click this if a list looks behind.", function()
        Say(L.Sync())
    end)
    ui.count = Line(f, 570, 4, 4)

    f = Bar(29, true)
    ui.csvBar = f
    Button(f, 4, 0, 80, "Import", "Add the soft reserves pasted in the box below. If any line is wrong, a double or more than a player is allowed, nothing is added and chat says which line.", function()
        Say(L.Import(run, ui.csv:GetText()))
    end)
    Button(f, 88, 0, 80, "Export", "Fill the box below with this plan's soft reserves, selected. Press Ctrl+C to copy them. Typed items (no item number) are left out.", function()
        ui.csv:SetText(L.Export(run)); ui.csv:SetFocus(); ui.csv:HighlightText()
    end)
    Button(f, 172, 0, 60, "Clear", "Empty the box below. Reserves already added stay.", function() ui.csv:SetText("") end)
    Line(f, 242, 4, 4):SetText("Soft reserves from a sheet (CSV). One per line: ItemId,Name")
    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsLootCSV", ui, "UIPanelScrollFrameTemplate")
    ui.csvScroll = scroll
    scroll:SetPoint("TOPLEFT", 10, -62)
    scroll:SetPoint("BOTTOMRIGHT", -28, 5)
    local box = CreateFrame("EditBox", nil, scroll)
    ui.csv = box
    box:SetMultiLine(true)
    box:SetFontObject(ChatFontNormal)
    box:SetAutoFocus(false)
    box:SetWidth(580)
    box:SetMaxLetters(0)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnCursorChanged", function(_, _, y, _, h)
        local top = scroll:GetVerticalScroll()
        if -y < top then scroll:SetVerticalScroll(-y)
        elseif -y + h > top + scroll:GetHeight() then scroll:SetVerticalScroll(math.max(0, -y+h-scroll:GetHeight())) end
    end)
    scroll:SetScrollChild(box)
    scroll:HookScript("OnSizeChanged", function(_, w) if w > 20 then box:SetWidth(w) end end)
    scroll:EnableMouse(true)
    scroll:SetScript("OnMouseDown", function() box:SetFocus() end)
    ns.Skin.DarkBg(scroll)
    ns.Skin.Scroll(scroll)
end

local function ShowPage(tab)
    page = tab
    ui.scroll:SetVerticalScroll(0)
    if tab == "history" then history = run or L.Runs()[1] end
end
function ns.ShowPracticeRolls()
    if ui and L.Demo() then ShowPage("drops") end
end
function ns.BuildRaidLoot(parent, helpers)
    kit = helpers
    ui = CreateFrame("Frame", nil, parent)
    ui:Hide()
    ui:SetPoint("TOPLEFT", 0, -26)
    ui:SetPoint("BOTTOMRIGHT", 0, 0)
    ui.tabs = {}
    local x = 4
    for _, t in ipairs({ { "sr", "Reserves", 76, "Who reserved what. How many soft reserves each player gets is set on Roster." },
        { "drops", "Drops & rolls", 100, "Add what dropped, watch the rolls and save who got it." },
        { "history", "History", 64, "Every drop and its result for the last ten raids, ended plans included." },
        { "csv", "Import / Export", 104, "Paste soft reserves from a sheet, or copy them out." } }) do
        local b = Button(ui, x, 1, t[3], t[2], t[4], function() ShowPage(t[1]) end)
        b.x = x
        ui.tabs[t[1]] = b
        x = x + t[3] + 3
    end
    ui.statusX = x + 4
    ui.status = Line(ui, x + 4, 6, 4)
    BuildInputs()
    BuildReview()
    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsLootList", ui, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -55)
    scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(600, 1)
    scroll:SetScrollChild(list)
    ns.Skin.Scroll(scroll)
    ui.scroll, ui.list, ui.rows = scroll, list, {}
    ui:SetScript("OnHide", function()
        for _, e in ipairs({ ui.boss, ui.item, ui.csv, ui.value, ui.filter }) do e:ClearFocus() end
    end)
    return ui
end

-- Rows are reused. Capture the record on mouse-down so a refresh while
-- clicking cannot remove a different pick or switch to another drop.
local function Row(text, action, fn, hint, record, item)
    local i = ui.used + 1
    ui.used = i
    local r = ui.rows[i]
    if not r then
        r = CreateFrame("Frame", nil, ui.list)
        r:SetPoint("TOPLEFT", 0, -(i-1)*ROW)
        r:SetPoint("TOPRIGHT", 0, -(i-1)*ROW)
        r:SetHeight(ROW)
        if i % 2 == 1 then ns.Skin.DarkBg(r):SetVertexColor(1,1,1,0.045) end
        r:EnableMouse(true)
        kit.tip(r, function() return r.text end)
        -- A line about an item shows the item's own tooltip instead.
        r:HookScript("OnEnter", function(self)
            if type(self.item) ~= "number" or not L.Known(self.item) then return end
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            if not pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.item) then
                GameTooltip:AddLine(self.text or "", 1, 1, 1, true)
            end
            GameTooltip:Show()
        end)
        r.label = Line(r, 88, 6, 4)
        r.btn = Button(r, 0, 1, 82, "", function() return r.hint end, function()
            if r.down == r.record and r.fn then r.fn() end
        end)
        r.btn:HookScript("OnMouseDown", function() r.down = r.record end)
        ui.rows[i] = r
    end
    r.fn, r.text, r.hint, r.record, r.item = fn, text, hint, record, item
    r.btn:SetShown(fn ~= nil)
    r.btn:SetText(action or "")
    r.label:SetPoint("TOPLEFT", fn and 88 or 5, -6)
    r.label:SetText(text)
    r:Show()
end

local function Reserves()
    local used, totals, missing = {}, {}, {}
    local limit = L.Limit(plan)
    ui.collect:SetText(L.Open(run) and "Stop !sr" or "Take !sr")
    ui.lock:SetText(L.Locked(run) and "Unlock" or "Lock")
    ui.srPlayer:SetText(player or "Pick player")
    for _, r in ipairs(run.picks) do
        if not r.hard then used[r.name] = (used[r.name] or 0) + 1 end
        totals[r.item] = (totals[r.item] or 0) + 1
    end
    for n in pairs(L.Members()) do
        local count = used[n] or 0
        if count < limit then missing[#missing+1] = n .. " " .. count .. "/" .. limit end
    end
    table.sort(missing)
    local k = run.lock
    Row((L.Locked(run) and ("|cffff7777Locked" .. (k.by and (" by " .. k.by) or "") .. "|r: no changes until someone clicks Unlock")
        or (L.Open(run) and "|cff40ff40Open: taking !sr whispers here|r" or "Open")) .. "   " .. limit .. " each   " .. #missing .. " still to pick")
    for _, q in ipairs(L.Requests(run)) do
        Row(q.label, q.page == 1 and "Reply" or ("Next " .. q.page),
            function() Say(L.Reply(q)) end, "Whisper one page of soft reserves to " .. q.sender .. ". Click again for each remaining page. Requests expire after ten minutes.", q)
    end
    for _, a in ipairs(L.Asks(run)) do
        Row(a.name .. " asked for " .. L.Show(a.item) .. "   |cffffd100not on the loot list|r", "Add as typed",
            function() Say(L.Answer(a, true)) end, "Reserve it for them exactly as they wrote it. If it was a typo, leave it: the line goes away after ten minutes.", a)
    end
    if #missing > 0 and not L.Locked(run) then
        for i = 1, #missing, 4 do Row("|cffffd100Waiting|r   " .. table.concat(missing, ", ", i, math.min(i+3, #missing))) end
    end
    for _, r in ipairs(run.picks) do
        local flag = r.hard and "|cffffa050Hard reserve|r" or "Reserve"
        if totals[r.item] > 1 then flag = flag .. "  |cffffd100" .. totals[r.item] .. " want this|r" end
        if not r.hard and used[r.name] > limit then flag = flag .. "  |cffff7777Too many|r" end
        if select(3, L.Reserved(run, r.item, limit)) then flag = flag .. "  |cffff7777Clash: remove one|r" end
        Row(r.name .. "   " .. flag .. "   " .. L.Show(r.item), "Remove",
            function() Say(L.Remove(run, r)) end, "Remove this reserve. Not during a roll, and not while reserves are locked.", r, r.item)
    end
    if #run.picks == 0 and not L.Locked(run) then Row("Pick a boss and an item above, then a player, and click Reserve. The number each gets is set on Roster.") end
end

local function DropText(i, d, plain)
    return "Drop " .. i .. "   " .. d.boss .. "   /   " .. (plain and L.Label(d.item) or L.Show(d.item))
end
local MODE = { ["MS/OS"] = "Open roll", SR = "Reserved by", HR = "Hard reserved for", Tie = "Tiebreak" }
local function Drops()
    local a = L.Active(run)
    if a then picked = a.i end
    local leaders = L.Leaders(a)
    local tied = #leaders > 1
    ui.roller:SetText(player or "Pick player")
    ui.start:SetText(tied and "Reroll" or "Start roll")
    ui.start:SetEnabled(not a or tied)
    ui.addRoll:SetEnabled(a ~= nil and not a.closed)
    ui.announce:SetShown(not L.Demo())
    ui.announce:SetEnabled(a ~= nil and not a.closed and not L.Demo())
    ui.simulate:SetShown(L.Demo())
    ui.simulate:SetEnabled(a ~= nil and not a.closed)
    local d = run.drops[picked]
    if not d or d.result then
        ui.round:SetText("Select a drop below.")
    else
        local names, mode = L.Reserved(run, d.item, L.Limit(plan))
        local clock = a and (a.closed and "|cffff7777rolling closed|r" or (math.ceil(a.untilAt - GetTime()) .. "s left"))
        local status = "Drop " .. picked .. "  " .. (a and (MODE[a.mode] .. "  " .. clock) or MODE[mode])
        if tied then status = status .. "   |cffffd100Tie: " .. table.concat(leaders, ", ") .. "|r"
        elseif leaders[1] then status = status .. "   Leading: " .. leaders[1] .. "  " .. a.rolls[leaders[1]].roll
        else status = status .. "   " .. L.Show(d.item) end
        ui.round:SetText(status)
        if L.Demo() then
            if tied then Row("Tie! Click Reroll, then Simulate for the tied players.")
            elseif not a then Row("Click Start roll, then Simulate. Shift-click Simulate to practice a tie.")
            elseif not leaders[1] and not a.closed then Row("Click Simulate for practice rolls, or pick a player and add a roll by hand.")
            elseif leaders[1] then Row("Click Award to record the winner in practice History.") end
        end
        if a and a.mode == "Tie" then Row("Only these roll again: " .. table.concat(a.names, ", ")) end
        if #names > 0 then Row(MODE[mode] .. "   " .. table.concat(names, ", ")) end
        if a then
            local list = {}
            for n in pairs(a.rolls) do list[#list+1] = n end
            table.sort(list, function(x,y)
                local l, r = a.rolls[x], a.rolls[y]
                if l.max ~= r.max then return l.max > r.max end
                if l.roll ~= r.roll then return l.roll > r.roll end
                return x < y
            end)
            for _, n in ipairs(list) do
                local r = a.rolls[n]
                Row("Roll   " .. n .. "    " .. r.roll .. (r.max == 99 and "  off spec" or "") .. "    won " .. L.Wins(run,n) .. " so far")
            end
        end
    end
    local pending = 0
    for _, i in ipairs(L.Drops(run)) do
        local drop = run.drops[i]
        if not drop.result then
            pending = pending + 1
            local names, mode = L.Reserved(run, drop.item, L.Limit(plan))
            local title = DropText(i, drop) .. "    " .. MODE[mode] .. "  " .. table.concat(names, ", ")
            Row(i == picked and "|cffffd100" .. title .. "|r" or title, i == picked and "Selected" or "Select", function()
                if L.Active(run) then ns.Print("Stop or finish the active roll first."); return end
                picked, player = i, nil
                ui.scroll:SetVerticalScroll(0)
            end, "Select this drop, to roll on it or save its result.", drop, drop.item)
        end
    end
    if pending == 0 then
        if L.Demo() then Row("See History for results. Pick a boss and item, then click Add drop to practice again.")
        else Row("Click Last loot for what just dropped, or pick a boss and an item above. Then click Add drop.") end
    end
end

local function History()
    history = history or L.Runs()[1]
    ui.run:SetText(history and RunLabel(history) or "No raids saved")
    local filter = strtrim(ui.filter:GetText()):lower()
    local count = 0
    for _, i in ipairs(L.Drops(history)) do
        local d = history.drops[i]
        local outcome = d.result == "DE" and "Disenchanted" or d.result or "No result yet"
        if d.result == "Award" then outcome = "Won by " .. (d.winner or "?") end
        if d.roll and d.max then outcome = outcome .. " (rolled " .. d.roll .. (d.max == 99 and ", off spec" or "") .. ")" end
        local text = DropText(i, d) .. "    " .. outcome
        if d.result and d.by then text = text .. "   |cff888888saved by " .. d.by .. "|r" end
        if (DropText(i, d, true) .. " " .. outcome):lower():find(filter, 1, true) then
            count = count + 1
            Row(text, nil, nil, nil, nil, d.item)
        end
    end
    ui.count:SetText(count .. " drops")
    if count == 0 then
        if filter ~= "" then Row("No matches. Clear the search to see all results.")
        elseif edit then Row("Nothing yet. Add what drops under Drops & rolls.")
        elseif L.RaidTest() then Row("The raid test is on. Turn it off (" .. (ns.RAID_CMD or "/poogey raid") .. " test off) to record loot.")
        elseif plan then Row("Nothing yet. Anyone in your crew can add what drops under Drops & rolls.")
        else Row("Click Start a raid plan above to record loot, or try it safely with " .. (ns.LOOT_CMD or "/poogey loot") .. " test.") end
    end
end

function ns.RefreshRaidLoot()
    if not ui or not ui:IsVisible() or not ns.db then return end
    local had = run
    run, plan, edit = L.Current(true)
    if run and not had then history = run end   -- tonight's first result just arrived
    local key = plan and (plan.id .. "/" .. plan.raid .. (edit and "/edit" or "/view")) or ""
    if key ~= previous then
        previous, player, picked = key, nil, nil
        history = run or L.Runs()[1]
        ShowPage(edit and "sr" or "history")
        if L.Demo() then page, picked = "drops", 1 end
        for _, e in ipairs({ ui.boss, ui.item, ui.value, ui.csv, ui.filter }) do
            e:ClearFocus()
            if e:GetText() ~= "" then e:SetText("") end
        end
    end
    if not run or not edit then page = "history" end
    -- The pages that change loot need a plan (and no practice or raid test).
    for k, b in pairs(ui.tabs) do
        local all = run ~= nil and not not edit
        b:SetShown(k == "history" or all)
        ns.Skin.SetSelected(b, k == page)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", all and b.x or 4, -1)
    end
    ui.status:SetPoint("TOPLEFT", (run ~= nil and edit) and ui.statusX or 76, -6)
    local a = L.Active(run)
    local status = "Start a plan, or try " .. (ns.LOOT_CMD or "/poogey loot") .. " test"
    if L.Demo() then status = "|cffffd100Practice|r   " .. (ns.LOOT_CMD or "/poogey loot") .. " test off to leave"
    elseif L.RaidTest() then status = "Raid test is on. Practice rolls with " .. (ns.LOOT_CMD or "/poogey loot") .. " test"
    elseif plan then
        status = ns.RaidInfo(plan.raid).short .. "   " .. "Anyone in your crew can change this"
        if L.Open(run) then status = status .. "   |cff40ff40Taking !sr whispers|r" end
    end
    if a and page ~= "drops" then status = status .. "   Rolling on drop " .. a.i end
    ui.status:SetText(status)
    local sr, drops, csv = page == "sr", page == "drops", page == "csv"
    ui.inputs:SetShown(sr or drops)
    ui.sr:SetShown(sr)
    ui.drops:SetShown(drops)
    ui.finish:SetShown(drops)
    ui.review:SetShown(page == "history")
    ui.csvBar:SetShown(csv)
    ui.csvScroll:SetShown(csv)
    ui.scroll:SetShown(not csv)
    if csv then return end
    if sr or drops then
        ui.seen:SetText("Last loot (" .. #L.Seen(plan) .. ")")
        local _, shown = ItemPicked()
        ui.itemText:SetText(shown)
    end
    ui.scroll:SetPoint("TOPLEFT", 4, -(sr and 80 or drops and 106 or 56))
    ui.list:SetWidth(math.max(1, ui.scroll:GetWidth()))
    ui.used = 0
    if sr then Reserves() elseif drops then Drops() else History() end
    for i = ui.used + 1, #ui.rows do ui.rows[i]:Hide() end
    ui.list:SetHeight(math.max(1, ui.used * ROW))
end
