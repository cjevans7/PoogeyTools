-- Raid Builder > Loot. Fixed controls above a reusable list. Nothing here gives items.
local _, ns = ...
local L = ns.RaidLoot
local ui, kit, run, plan, edit, picked, player, history, previous
local page = "sr"
local ROW = 25
-- A player's first and last name in their class colour, when known.
local function C(n)
    return ns.RaidNameColored(n)
end
-- For a small button: the first name, or what the button picks.
local function Picked(n)
    return n and ns.RaidNameColored(n, true) or "Player"
end
local function Cs(names)
    local out = {}
    for i, n in ipairs(names) do out[i] = C(n) end
    return table.concat(out, ", ")
end
local function Say(ok, why)
    if why then ns.Print(why) elseif not ok then ns.Print("Check the current plan and selection.") end
    ns.RefreshRaidLoot()
end

-- Poogey Raid loads this same file: each addon keeps its own popup, so the
-- one that loaded last doesn't answer for the other.
local POPUP = ns.POOGEY_RAID and "POOGEYRAID_LOOT_RESULT" or "POOGEYTOOLS_LOOT_RESULT"
StaticPopupDialogs[POPUP] = {
    text = "%s\n\nSave this result? This does not move the item. If it turns out wrong, Reopen it on History.",
    button1 = "Save", button2 = "Cancel", timeout = 0, whileDead = 1, hideOnEscape = true, preferredIndex = 3,
    OnAccept = ns.Safe(function(_, decision) Say(L.Confirm(decision)) end),
}
-- Reopen (History): takes a saved result off again. On yes, straight to
-- Drops & rolls with that drop selected.
local REOPEN = ns.POOGEY_RAID and "POOGEYRAID_LOOT_REOPEN" or "POOGEYTOOLS_LOOT_REOPEN"
StaticPopupDialogs[REOPEN] = {
    text = "%s\n\nReopen this drop? Its result is removed for your whole crew and it goes back to Drops & rolls, to roll or give again. This does not take the item back. Nothing is posted in raid or party chat: crew mates only get a note in their own chat window.",
    button1 = "Reopen", button2 = "Cancel", timeout = 0, whileDead = 1, hideOnEscape = true, preferredIndex = 3,
    OnAccept = ns.Safe(function(_, q)
        local ok, msg = L.Reopen(q)
        if ok then
            page, picked, player = "drops", q.i, nil
            if ui then ui.scroll:SetVerticalScroll(0) end
        end
        Say(ok, msg)
    end),
}
-- Delete (History): the drop leaves History for good. The popup's words
-- depend on whose History it is, so the whole text is passed in.
local DELETE = ns.POOGEY_RAID and "POOGEYRAID_LOOT_DELETE" or "POOGEYTOOLS_LOOT_DELETE"
StaticPopupDialogs[DELETE] = {
    text = "%s",
    button1 = "Delete", button2 = "Cancel", timeout = 0, whileDead = 1, hideOnEscape = true, preferredIndex = 3,
    OnAccept = ns.Safe(function(_, q) Say(L.Delete(q)) end),
}
-- Who the selected drop goes to without a roll: the player you picked, or
-- for a hard reserved drop the one player it is kept for (no pick needed).
-- Worked out each time and never stored, so it can't carry over to the next
-- drop or to the Reserves page. Second value: it is the hard reserve's player.
local function Receiver()
    local d = run and run.drops[picked]
    if d and not d.result and not L.Active(run) then
        local names, mode, clash = L.Reserved(run, d.item, L.Limit(plan))
        if mode == "HR" and not clash and L.Members(true)[names[1]] then return names[1], true end
    end
    return player, false
end
local function Confirm(result)
    local q, why = L.Decision(run, picked, result, (Receiver()))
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
local function Button(f, x, y, w, title, tip, fn, height)
    local b = kit.button(f, title, w, function(self)
        if run ~= L.Current() or (f.needRun and not (run and plan)) then ns.RefreshRaidLoot(); return end
        fn(self)
        ns.RefreshRaidLoot()
    end, tip, false, height or 22)
    b:SetPoint("TOPLEFT", x, -y)
    -- A greyed-out button still shows its tooltip.
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
    return b
end
-- A thin upright line between two groups of buttons on one bar.
local function Divider(f, x, y)
    local t = f:CreateTexture(nil, "ARTWORK")
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    t:SetVertexColor(1, 1, 1, 0.18)
    t:SetSize(1, 18)
    t:SetPoint("TOPLEFT", x, -(y or 2))
end
-- A tooltip that also says why its button is greyed out right now, and
-- (named) which drop it would act on. Able() sets both for one button.
local greyed, selected = {}, nil
local function Tips(key, text, named)
    return function()
        local t = text
        if named and selected then t = t .. "\n\nSelected: " .. selected end
        if greyed[key] then t = t .. "\n\n|cffff7777Not now: " .. greyed[key] .. "|r" end
        return t
    end
end
local function Able(key, reason)
    greyed[key] = reason or nil
    ui[key]:SetEnabled(not reason)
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
    f.needRun, f.y = needRun, y
    return f
end
-- Stat tiles above the bars of Reserves and Drops & rolls. They push those
-- bars down by TILES; a short window has no room for them, so there they
-- stay away and the list keeps its lines.
local TILES, TILES_MIN = 28, 300
local function BuildTiles()
    ui.tiles = {}
    for i, t in ipairs({ { "reserved", { 0.3, 0.7, 1 } }, { "drops waiting", { 1, 0.63, 0 } }, { "awarded", { 0.25, 1, 0.25 } } }) do
        local tile = ns.Skin.Tile(ui, t[1], t[2])
        tile:SetHeight(24)
        tile:SetPoint("TOPLEFT", 4 + (i - 1) * (ns.Skin.TILE_W + ns.Skin.TILE_GAP), -27)
        kit.tip(tile, function() return tile.tip end)
        ui.tiles[i] = tile
    end
end
-- Soft reserves so far: how many each player has, who still has to pick
-- (sorted), and how many players there are.
local function Picks(limit)
    local used, missing, total = {}, {}, 0
    for _, r in ipairs(run.picks) do
        if not r.hard then used[r.name] = (used[r.name] or 0) + 1 end
    end
    for n in pairs(L.Members()) do
        total = total + 1
        if (used[n] or 0) < limit then missing[#missing+1] = n end
    end
    table.sort(missing)
    return used, missing, total
end
-- Fills or hides the tiles; returns how far down they push the bars.
local function DrawTiles()
    local on = run ~= nil and (page == "sr" or page == "drops") and (ui:GetHeight() or 0) >= TILES_MIN
    for _, t in ipairs(ui.tiles) do t:SetShown(on) end
    if on then
        local limit = L.Limit(plan)
        local sr, wait, won = ui.tiles[1], ui.tiles[2], ui.tiles[3]
        local hard, waiting, awarded, de, left = 0, 0, 0, 0, 0
        for _, r in ipairs(run.picks) do if r.hard then hard = hard + 1 end end
        for _, d in pairs(run.drops) do
            if not d.result then waiting = waiting + 1
            elseif d.result == "Award" then awarded = awarded + 1
            elseif d.result == "DE" then de = de + 1
            elseif d.result == "Unclaimed" then left = left + 1 end
        end
        if limit > 0 then
            local _, missing, total = Picks(limit)
            sr.num:SetText((total - #missing) .. "/" .. total)
            sr.label:SetText("reserved")
            sr.tip = { "Reserved", (total - #missing) .. " of " .. total .. " players (your group and everyone marked Coming) have all their reserves, "
                .. limit .. " each.",
                #missing > 0 and ("Still to pick: " .. Cs(missing)) or "Nobody still has to pick." }
        else
            sr.num:SetText(hard)
            sr.label:SetText("hard reserved")
            sr.tip = { "Hard reserved", "Items kept for one player. This raid rolls MS>OS, so there are no soft reserves to wait for." }
        end
        wait.num:SetText(waiting)
        wait.label:SetText(waiting == 1 and "drop waiting" or "drops waiting")
        wait.tip = { "Waiting", "Drops on the list with no result yet. Roll on them or give them out on Drops & rolls." }
        won.num:SetText(awarded)
        won.tip = { "Awarded", "Drops a player got this raid. Also " .. de .. " disenchanted and " .. left .. " unclaimed. History lists them all." }
    end
    local off = on and TILES or 0
    for _, f in ipairs({ ui.inputs, ui.sr, ui.drops, ui.finish }) do
        f:SetPoint("TOPLEFT", 0, -(f.y + off))
        f:SetPoint("TOPRIGHT", 0, -(f.y + off))
    end
    return off
end
local function Who(b)
    local names, options = {}, {}
    for n in pairs(L.Members(page ~= "sr")) do names[#names+1] = n end
    table.sort(names)
    for _, n in ipairs(names) do
        options[#options+1] = { C(n) .. "  (" .. L.Wins(run, n) .. " wins)", n, n == player }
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
local function TimeText(t)
    return t < 60 and (t .. " sec") or t % 60 == 0 and (t / 60 .. " min") or (t .. " sec")
end
-- The loot list of the boss in the Boss box.
local function BossItems(button)
    for _, e in ipairs(plan and L.Tables(plan.raid) or {}) do
        if e[1] == ui.boss:GetText() then Items(button, e[2]); return end
    end
    ns.Print("Choose a boss from the Boss list first.")
end
local function BuildInputs()
    local f = Bar(28, true)
    ui.inputs = f
    local items
    ns.Skin.ChoiceButton(Button(f, 4, 0, 62, "Boss", "Pick a boss: its loot list opens next. For anything else that dropped loot, type its name in the box.", function(self)
        local choices = {}
        L.Warm(plan.raid)   -- ask for the item names now, for the list that opens next
        for _, e in ipairs(L.Tables(plan.raid)) do
            choices[#choices+1] = { e[1], e[1], ui.boss:GetText() == e[1] }
        end
        Choose(self, choices, function(name)
            ui.boss:SetText(name)
            ui.boss:ClearFocus()
            ui.item:SetText("")
            BossItems(items)   -- straight on to what this boss drops
        end)
    end))
    ui.boss = kit.edit(f, 104, 48)
    ui.boss:SetPoint("TOPLEFT", 74, -1)
    kit.tip(ui.boss, "Boss or other source for the next drop. You can type any name here.")
    items = Button(f, 186, 0, 66, "Items", "Choose from what the boss in the box can drop. If a line says Item and a number, its name is still loading: open the list again.", BossItems)
    ns.Skin.ChoiceButton(items)
    ui.item = kit.edit(f, 100, 250)
    ui.item:SetPoint("TOPLEFT", 260, -1)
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
    ui.seen = Button(f, 368, 0, 112, "Last loot", "Rare and better items from the last corpse or chest you looted in your group. Pick one and the boss is filled in when the addon knows it: check it. On Drops & rolls, Add all (last in the list) puts every one of them on the list in one click, for one person to do. Safe to click again: a copy already added from this loot is not added twice, and one you removed stays out.", function(self)
        local seen, opts = L.Seen(plan), {}
        for _, id in ipairs(seen) do opts[#opts+1] = { L.Label(id), id, id == ItemPicked() } end
        if page == "drops" and #seen > 1 then opts[#opts+1] = { "|cffffd100Add all " .. #seen .. " as drops|r", "*all" } end
        Choose(self, opts, function(id)
            if id ~= "*all" then PickItem(id, true); return end
            local _, msg = L.AddSeen(run, ui.boss:GetText())
            ns.Print(msg)
        end)
    end)
    ns.Skin.ChoiceButton(ui.seen)
    ui.itemText = Line(f, 486, 4, 4)

    -- Reserves: one by hand on the left, the whole raid's on the right, in
    -- the order of the night (announce, collect, post the list, lock).
    f = Bar(54, true)
    ui.sr = f
    ui.srPlayer = Button(f, 4, 0, 104, "Player", "Who the reserve is for: yourself, a group member or a player marked Coming.", Who)
    ns.Skin.ChoiceButton(ui.srPlayer)
    ui.reserve = Button(f, 111, 0, 66, "Reserve", Tips("reserve", "Soft reserve the item above for this player. How many each player gets is set on Raid groups."), function()
        Reserve(false)
    end)
    ui.hard = Button(f, 180, 0, 90, "Hard reserve", Tips("hard", "Keep the item above for this player only: nobody rolls on it. Doesn't count against their soft reserves."), function()
        Reserve(true)
    end)
    Divider(f, 278)
    local whole = kit.label(f)
    whole:SetPoint("TOPLEFT", 286, -5)
    whole:SetText("|cffaaaaaaWhole raid|r")
    Button(f, 352, 0, 74, "Announce", "Post one line in raid or party chat. While reserves are open it says so and how to whisper one to you (and starts taking !sr whispers here). While they are locked it says they are locked. In an MS>OS raid it posts the roll rules instead. The HR text from Raid groups is added when it fits. Anyone in the crew can click it, whenever they like. Never posts in practice.", function()
        Say(L.Tell(run))
    end)
    ui.collect = Button(f, 429, 0, 76, "Take !sr", Tips("collect", "While this is on, a whisper to you that says !sr and an item (its name or part of it, a link, or its number) from someone in your group or marked Coming adds their reserve. One item per whisper. Nothing is whispered back: chat tells you what was added, and a name that fits several items or none is not added. Click again to stop."), function()
        if L.Demo() then ns.Print("Practice ignores all whispers."); return end
        if L.Locked(run) then ns.Print("Reserves are locked. Click Unlock first."); return end
        if L.Limit(plan) == 0 then ns.Print("This raid rolls MS>OS, with no soft reserves. Pick 1 SR, 2 SR or 3 SR on Raid groups to use them."); return end
        L.Collect(run, not L.Open(run))
    end)
    ui.post = Button(f, 508, 0, 66, "Post list", Tips("post", "Post every reserve in raid or party chat: each item with who reserved it, in as few lines as fit (8 at most). Anyone in the crew can click it. Never posts in practice."), function()
        Say(L.Post(run))
    end)
    ui.lock = Button(f, 577, 0, 58, "Lock", "Lock or unlock reserves for your crew and announce the change in raid or party chat. Lookups still work. After unlocking, click Take !sr to collect again. Practice gives a private preview.", function()
        Say(L.ToggleLockFromButton(run))
    end)

    -- Drops: this bar is the drop and its roll, the next one is who gets it.
    -- Start roll and Award are the big ones; the rest sit level with them.
    f = Bar(54, true)
    f:SetHeight(28)
    ui.drops = f
    ui.add = Button(f, 4, 3, 80, "Add drop", "Add the item above as a drop from the boss above. Add it once for each copy that dropped.", function()
        local i, why = L.Add(run, (ItemPicked()), ui.boss:GetText())
        if i then
            if not L.Active(run) then picked, player = i, nil end
            ui.item:SetText("")
        else ns.Print(why) end
    end)
    Divider(f, 92, 5)
    ui.start = Button(f, 100, 1, 78, "Start roll", Tips("start", "Announce the selected drop and the roll rules in raid or party chat. Watch rolls until the Timer runs out (three minutes unless you change it) and stop taking !sr picks. Reroll asks only tied players. Practice shows a private preview.", true), function()
        local a = L.Active(run)
        Say(L.StartFromButton(run, picked, a ~= nil))
    end, 26)
    ui.announce = Button(f, 181, 3, 76, "Remind", "Repeat the roll request in raid or party chat. Wait four seconds between posts.", function() Say(L.Announce(run)) end)
    ui.simulate = Button(f, 181, 3, 76, "Simulate", "Roll for eligible practice players who haven't rolled yet. Shift-click in a fresh round to force a tie. Nothing goes to chat.", function()
        Say(L.Simulate(run, IsShiftKeyDown and IsShiftKeyDown()))
    end)
    ui.stop = Button(f, 260, 3, 72, "Stop roll", Tips("stop", "Throw away this round's rolls. The drop stays open, with no result."), function() L.Stop() end)
    ui.timer = Button(f, 335, 3, 98, "Timer 3 min", "Timer: how long Start roll takes rolls before it closes by itself. Used for the next roll you start, and said in its announcement. Only for you: crew mates set their own.", function(self)
        local now, times = L.RollTime()
        local opts = {}
        for _, t in ipairs(times) do opts[#opts+1] = { TimeText(t), t, t == now } end
        Choose(self, opts, function(t) L.RollTime(t) end)
    end)
    ns.Skin.ChoiceButton(ui.timer)
    ui.round = Line(f, 440, 8, 4)

    f = Bar(84, true)
    f:SetHeight(28)
    ui.finish = f
    ui.roller = Button(f, 4, 3, 112, "Player", "Who gets the selected drop when there's no roll, or whose missed roll you are typing in. A hard reserved drop fills this in by itself. During a roll, Award goes to the highest roll instead.", Who)
    ns.Skin.ChoiceButton(ui.roller)
    ui.award = Button(f, 119, 1, 68, "Award", Tips("award", "Give the selected drop to the highest roll, or to the picked player when no roll is running. Asks first. Only writes it down: hand the item over yourself.", true), function() Confirm("Award") end, 26)
    ui.de = Button(f, 190, 3, 86, "Disenchant", Tips("de", "Write down that the selected drop was disenchanted. Asks first. Doesn't disenchant anything.", true), function() Confirm("DE") end)
    ui.unclaimed = Button(f, 279, 3, 84, "Unclaimed", Tips("unclaimed", "Write down that nobody took the selected drop. Asks first.", true), function() Confirm("Unclaimed") end)
    ui.remove = Button(f, 366, 3, 92, "Remove drop", Tips("remove", "Added the selected drop by mistake? Take it off the list for your whole crew. Asks first. It also leaves History's normal list: History says how many were removed, and Show there lets you Reopen one.", true), function() Confirm("Removed") end)
    Divider(f, 466, 5)
    ui.value = kit.edit(f, 56, 7)
    ui.value:SetPoint("TOPLEFT", 480, -4)
    kit.tip(ui.value, "A roll that chat missed: pick the Player, type their roll here, like 87 (main spec) or 87/99 (off spec), and press Enter. Only a player's first roll counts.")
    local function EnterRoll()
        local v, max = ui.value:GetText():match("^(%d+)/(%d+)$")
        local ok, why = L.Roll(run, player, tonumber(v or ui.value:GetText()), tonumber(max) or 100)
        if ok then ui.value:SetText(""); ui.value:ClearFocus() end
        Say(ok, why)
    end
    ui.value:SetScript("OnEnterPressed", ns.Safe(EnterRoll))
    ui.addRoll = Button(f, 542, 3, 66, "Add roll", Tips("addRoll", "Add the typed roll for the picked player, before the roll's time is up. Works in practice."), EnterRoll)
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
    for _, t in ipairs({ { "sr", "Reserves", 76, "Who reserved what. How many soft reserves each player gets is set on Raid groups. Anyone in your crew can change them." },
        { "drops", "Drops & rolls", 100, "Add what dropped, watch the rolls and save who got it. Anyone in your crew can." },
        { "history", "History", 64, "Every drop and its result for the last ten raids, ended plans included." },
        { "csv", "Import / Export", 104, "Paste soft reserves from a sheet, or copy them out." } }) do
        local b = Button(ui, x, 1, t[3], t[2], t[4], function() ShowPage(t[1]) end)
        b.x = x
        ui.tabs[t[1]] = b
        x = x + t[3] + 3
    end
    ui.statusX = x + 4
    ui.status = Line(ui, x + 4, 6, 4)
    BuildTiles()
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

local ALT = "|cff999999Alt-click: remove this reserve.|r"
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
        kit.tip(r, function() return r.alt and (r.text .. "\n\n" .. ALT) or r.text end)
        -- A line about an item shows the item's own tooltip instead.
        r:HookScript("OnEnter", function(self)
            if type(self.item) ~= "number" or not L.Known(self.item) then return end
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            if not pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.item) then
                GameTooltip:AddLine(self.text or "", 1, 1, 1, true)
            elseif self.label.IsTruncated and self.label:IsTruncated() then
                GameTooltip:AddLine(self.text or "", 1, 1, 1, true)   -- the line was cut off: all of it here
            end
            if self.alt then GameTooltip:AddLine(ALT, 1, 1, 1, true) end
            GameTooltip:Show()
        end)
        r.label = Line(r, 88, 6, 4)
        r.btn = Button(r, 0, 1, 82, "", function() return r.hint end, function()
            if r.down == r.record and r.fn then r.fn() end
        end)
        r.btn:HookScript("OnMouseDown", function() r.down = r.record end)
        -- A second, smaller button (History's Delete). Shown by Second().
        r.btn2 = Button(r, 85, 1, 52, "", function() return r.hint2 end, function()
            if r.down2 == r.record and r.fn2 then r.fn2() end
        end)
        r.btn2:HookScript("OnMouseDown", function() r.down2 = r.record end)
        -- A row marked "whole" (a drop to select) also takes a click
        -- anywhere on its line. A row that removes something only ever has
        -- "alt": Alt-click, like archiving on the other raid lists.
        r:SetScript("OnMouseDown", function() r.rowDown = r.record end)
        r:SetScript("OnMouseUp", ns.Safe(function(_, mouse)
            local go = (r.whole and r.fn) or (r.alt and mouse == "LeftButton" and IsAltKeyDown and IsAltKeyDown() and r.alt)
            local same = go and r.rowDown ~= nil and r.rowDown == r.record
            r.rowDown = nil
            if not same or run ~= L.Current() then return end
            go()
            ns.RefreshRaidLoot()
        end))
        ui.rows[i] = r
    end
    r.fn, r.text, r.hint, r.record, r.item, r.whole = fn, text, hint, record, item, nil
    r.fn2, r.hint2, r.alt = nil, nil, nil
    r.btn2:Hide()
    r.btn:SetShown(fn ~= nil)
    r.btn:SetText(action or "")
    r.label:SetPoint("TOPLEFT", fn and 88 or 5, -6)
    r.label:SetText(text)
    r:Show()
end

-- Gives the line just added a second button, after its first one.
local function Second(title, fn, hint)
    local r = ui.rows[ui.used]
    local x = r.fn and 85 or 0
    r.fn2, r.hint2 = fn, hint
    r.btn2:ClearAllPoints()
    r.btn2:SetPoint("TOPLEFT", x, -1)
    r.btn2:SetText(title)
    r.btn2:Show()
    r.label:SetPoint("TOPLEFT", x + 58, -6)
end

local removedAt
local function Reserves()
    local totals = {}
    local limit = L.Limit(plan)
    local used, missing = Picks(limit)
    ui.collect:SetText(L.Open(run) and "Stop !sr" or "Take !sr")
    ui.lock:SetText(L.Locked(run) and "Unlock" or "Lock")
    ui.srPlayer:SetText(Picked(player))
    local locked = L.Locked(run) and "reserves are locked. Click Unlock first."
    local off = limit == 0 and "this raid is MS>OS, with no soft reserves. Choose 1 SR, 2 SR or 3 SR on Raid groups."
    local rolling = L.Active(run) and "a roll is running. Stop it on Drops & rolls first."
    Able("reserve", rolling or locked or off)
    Able("hard", rolling or locked)
    Able("collect", rolling or (not L.Open(run) and (locked or off)))
    Able("post", #run.picks == 0 and "there are no reserves to post yet.")
    for _, r in ipairs(run.picks) do
        totals[r.item] = (totals[r.item] or 0) + 1
    end
    for i, n in ipairs(missing) do missing[i] = C(n) .. " " .. (used[n] or 0) .. "/" .. limit end
    local k = run.lock
    local state = (L.Locked(run) and ("|cffff7777Locked" .. (k.by and (" by " .. C(k.by)) or "") .. "|r: no changes until someone clicks Unlock"))
        or (L.Open(run) and "|cff40ff40Open: taking !sr whispers here|r") or "Open"
    if limit == 0 then
        Row(state .. "   |cffffd100MS>OS|r: no soft reserves (Raid groups sets that). Hard reserve still works.")
    else
        Row(state .. "   " .. limit .. " each   " .. #missing .. " still to pick")
    end
    -- The hard reserves typed on Raid groups are plain words: shown as a
    -- reminder, since they can't be matched to items.
    local _, hr = L.Rules(plan)
    if hr ~= "" then Row("|cffffa050HR on Raid groups:|r " .. hr .. "   |cff888888Hard reserve it for a player here to keep it off the rolls.|r") end
    for _, q in ipairs(L.Requests(run)) do
        Row(q.label, q.page == 1 and "Reply" or ("Next " .. q.page),
            function() Say(L.Reply(q)) end, "Whisper one page of soft reserves to " .. q.sender .. ". Click again for each remaining page. Requests expire after ten minutes.", q)
    end
    for _, a in ipairs(L.Asks(run)) do
        Row(C(a.name) .. " asked for " .. L.Show(a.item) .. "   |cffffd100not on the loot list|r", "Add as typed",
            function() Say(L.Answer(a, true)) end, "Reserve it for them exactly as they wrote it. If it was a typo, leave it: the line goes away after ten minutes.", a)
    end
    if #missing > 0 and not L.Locked(run) then
        for i = 1, #missing, 3 do Row("|cffffd100Waiting|r   " .. table.concat(missing, ", ", i, math.min(i+2, #missing))) end
    end
    -- Shown by player, so someone's two picks sit together. Names are read
    -- once before sorting: one that loads halfway would confuse the sort.
    local shown = {}
    for i, r in ipairs(run.picks) do
        shown[i] = { r = r, name = tostring(r.name), hard = r.hard and 0 or 1, at = tonumber(r.at) or 0, i = i }
    end
    table.sort(shown, function(x, y)
        if x.name ~= y.name then return x.name < y.name end
        if x.hard ~= y.hard then return x.hard < y.hard end
        if x.at ~= y.at then return x.at < y.at end
        return x.i < y.i
    end)
    for _, s in ipairs(shown) do
        local r = s.r
        local flag = r.hard and "|cffffa050Hard reserve|r" or "Reserve"
        if totals[r.item] > 1 then flag = flag .. "  |cffffd100" .. totals[r.item] .. " want this|r" end
        if not r.hard and limit == 0 then flag = flag .. "  |cff888888ignored: soft reserves are off|r"
        elseif not r.hard and used[r.name] > limit then flag = flag .. "  |cffff7777Too many|r" end
        if select(3, L.Reserved(run, r.item, limit)) then flag = flag .. "  |cffff7777Clash: remove one|r" end
        local function Remove()
            -- A double click must not remove the reserve that slid under the mouse too.
            if removedAt and GetTime() - removedAt < 0.5 then return end
            removedAt = GetTime()
            Say(L.Remove(run, r))
        end
        Row(C(r.name) .. "   " .. flag .. "   " .. L.Show(r.item), "Remove", Remove,
            "Remove this reserve (Alt-click anywhere on its line does the same). Not during a roll, and not while reserves are locked.", r, r.item)
        ui.rows[ui.used].alt = Remove
    end
    if #run.picks == 0 and not L.Locked(run) then
        if limit > 0 and not L.Demo() and not L.Open(run) then
            Row("|cffffd100Next:|r click Announce, so players whisper you !sr and an item. Reserves they send show up here.")
        end
        Row("To add one yourself: Boss, Items, then Player, then Reserve or Hard reserve.")
    end
end

local function DropText(i, d, plain)
    return "Drop " .. i .. "   " .. d.boss .. "   /   " .. (plain and L.Label(d.item) or L.Show(d.item))
end
local MODE = { ["MS/OS"] = "MS>OS", SR = "Reserved by", HR = "Hard reserved for", Tie = "Tiebreak" }
local KIND = { ["MS/OS"] = "MS>OS", SR = "reserved", HR = "hard reserved", Tie = "tiebreak" }
-- What to click next for the selected drop, as the first line of the list.
local function NextStep(a, leaders, names, mode, blocked, held)
    local demo, tied, first = L.Demo(), #leaders > 1, leaders[1]
    if blocked then return blocked end
    if tied then
        return demo and "Tie! Click Reroll, then Simulate for the tied players."
            or ("Tie between " .. Cs(leaders) .. ": click Reroll, and only they roll again.")
    elseif not a then
        if mode == "HR" then
            local kept = "Hard reserved for " .. tostring(C(names[1]))
            if not greyed.award then return kept .. ": click Award to save it." end
            return held and (kept .. ". " .. greyed.award) or (kept .. ", who isn't in your group right now.")
        end
        return demo and "Click Start roll, then Simulate. Shift-click Simulate to practice a tie."
            or "Click Start roll to ask for rolls in chat. No roll needed? Pick a Player, then click Award."
    elseif first then
        local lead = C(first) .. " leads with " .. tostring(a.rolls[first] and a.rolls[first].roll) .. ". "
        if demo then return lead .. "Click Award to save it in practice History." end
        -- No nudge to award while rolls still come in: undoing it takes a Reopen.
        return lead .. (a.closed and "Rolling is closed: click Award to save it." or "Wait for the other rolls, then click Award.")
    elseif a.closed then
        return "Nobody rolled. Click Disenchant or Unclaimed, or Stop roll to give it by hand."
    end
    return demo and "Click Simulate for practice rolls, or pick a Player and add a roll by hand."
        or ("Waiting for rolls: /roll 100 main spec" .. (a.mode == "MS/OS" and ", /roll 99 off spec" or "")
            .. ". Chat missed one? Pick the Player, type it, Add roll.")
end
local function Drops()
    local a = L.Active(run)
    local pending = {}
    for _, i in ipairs(L.Drops(run)) do
        if not run.drops[i].result then pending[#pending+1] = i end
    end
    if a then
        picked = a.i
    else
        -- A drop that got its result is no longer selected, and the player
        -- picked for it is not carried over to the next drop.
        if picked and not (run.drops[picked] and not run.drops[picked].result) then picked, player = nil, nil end
        -- Only one drop is waiting: it needs no Select click.
        if not picked and #pending == 1 then picked = pending[1] end
    end
    local leaders = L.Leaders(a)
    local tied = #leaders > 1
    local d = run.drops[picked]
    local open = d ~= nil and not d.result
    local to, held = Receiver()
    ui.roller:SetText(Picked(to))
    ui.timer:SetText("Timer " .. TimeText((L.RollTime())))
    ui.start:SetText(tied and "Reroll" or "Start roll")
    ui.announce:SetShown(not L.Demo())
    ui.announce:SetEnabled(a ~= nil and not a.closed and not L.Demo())
    ui.simulate:SetShown(L.Demo())
    ui.simulate:SetEnabled(a ~= nil and not a.closed)
    Able("stop", not a and "no roll is running.")
    Able("addRoll", (not a and "no roll is running.") or (a.closed and "rolling is closed."))
    selected = open and ("Drop " .. picked .. "  " .. L.Show(d.item)) or nil
    if not open then
        local none = #pending > 0 and "select a drop first." or "add a drop first."
        Able("start", none)
        for _, key in ipairs({ "award", "de", "unclaimed", "remove" }) do Able(key, none) end
        ui.round:SetText("")
        if #pending > 0 then Row("|cffffd100Next:|r click Select on the drop you want to roll for or give out.") end
    else
        local names, mode, clash = L.Reserved(run, d.item, L.Limit(plan))
        -- The save buttons are lit exactly when the save would go through:
        -- the same check the popup makes, and its words when it wouldn't.
        local blocked
        for key, result in pairs({ award = "Award", de = "DE", unclaimed = "Unclaimed", remove = "Removed" }) do
            local q, no = L.Decision(run, picked, result, to)
            Able(key, not q and (no or "not possible right now."))
        end
        if clash then blocked = "Two reserves clash on this item. Remove one on Reserves first." end
        Able("start", (a and not tied and "a roll is already running.") or (not a and blocked)
            or (not a and mode == "HR" and ("hard reserved for " .. tostring(names[1]) .. (held and ". No roll needed: click Award." or ". They aren't in your group."))))
        local clock = a and (a.closed and "|cffff7777rolling closed|r" or (math.ceil(a.untilAt - GetTime()) .. "s left"))
        ui.round:SetText((a and (KIND[a.mode] .. "   " .. clock) or KIND[mode]) .. "   " .. L.Show(d.item))
        Row("|cffffd100Next:|r " .. NextStep(a, leaders, names, mode, blocked, held))
        if a and a.mode == "Tie" then Row("Only these roll again: " .. Cs(a.names)) end
        if #names > 0 then Row(MODE[mode] .. "   " .. Cs(names)) end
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
                Row("Roll   " .. C(n) .. "    " .. r.roll .. (r.max == 99 and "  off spec" or "") .. "    won " .. L.Wins(run,n) .. " so far")
            end
        end
    end
    for _, i in ipairs(pending) do
        local drop = run.drops[i]
        local names, mode = L.Reserved(run, drop.item, L.Limit(plan))
        local plain = {}   -- the selected line is all gold: names without their own colour
        for at, n in ipairs(names) do plain[at] = ns.RaidFullName(n) end
        local title = DropText(i, drop) .. "    " .. MODE[mode] .. "  " .. (i == picked and table.concat(plain, ", ") or Cs(names))
        Row(i == picked and "|cffffd100" .. title .. "|r" or title, i == picked and "Selected" or "Select", function()
            if i == picked then return end
            if L.Active(run) then ns.Print("Stop or finish the active roll first."); return end
            picked, player = i, nil
            ui.scroll:SetVerticalScroll(0)
        end, "Select this drop, to roll on it or save its result. Clicking anywhere on its line does the same.", drop, drop.item)
        ui.rows[ui.used].whole = true
    end
    if #pending == 0 then
        if L.Demo() then Row("See History for results. Pick a boss and item, then click Add drop to practice again.")
        else Row("Click Last loot for what just dropped, or pick a boss and an item above. Then click Add drop.") end
        if #L.Drops(run) > 0 then Row("Saved a wrong result, or removed a drop you wanted? Reopen it on History.") end
    end
end

local function History()
    history = history or L.Runs()[1]
    ui.run:SetText(history and RunLabel(history) or "No raids saved")
    local filter = strtrim(ui.filter:GetText()):lower()
    local count, hidden = 0, 0
    local scope = history and L.DeleteScope(history)
    for _, i in ipairs(L.Drops(history)) do
        local d = history.drops[i]
        local outcome = L.Outcome(d)
        local rolled = d.roll and d.max and (" (rolled " .. d.roll .. (d.max == 99 and ", off spec" or "") .. ")") or ""
        local text = DropText(i, d) .. "    " .. (d.result == "Award" and ("Won by " .. C(d.winner or "?")) or outcome) .. rolled
        outcome = outcome .. rolled
        if d.result and d.by then text = text .. "   |cff888888saved by " .. C(d.by) .. "|r"
        -- A drop is added with one change; an open one with more was reopened.
        elseif not d.result and d.by and (tonumber(d.rev) or 0) > 1 then text = text .. "   |cff888888reopened by " .. C(d.by) .. "|r" end
        -- Drops removed as added by mistake stay out of the plain list; any
        -- search shows the ones it matches.
        if d.result == "Deleted" then
            outcome = nil   -- deleted from History: never listed
        elseif d.result == "Removed" and filter == "" then
            hidden = hidden + 1
        elseif (DropText(i, d, true) .. " " .. outcome .. " " .. (ns.RaidFullName(d.winner) or "")):lower():find(filter, 1, true) then
            count = count + 1
            if not (edit and history == run) then
                Row(text, nil, nil, nil, d, d.item)   -- an ended raid, or you can only look
            elseif d.result then
                Row(text, "Reopen", function()
                    if L.Active(run) then ns.Print("Stop the roll that is running first."); return end
                    local q = { run = run, i = i, d = d, rev = d.rev or 0 }
                    if not StaticPopup_Show(REOPEN, DropText(i, d, true) .. "\n" .. outcome, nil, q) then
                        ns.Print("The game couldn't show the question right now. Close other popups and click again.")
                    end
                end, "Saved the wrong result? Take it off again, so the drop can be rolled or given again on Drops & rolls. Asks first. Your whole crew gets the change, with a note in their own chat window. Nothing is posted in raid or party chat.", d, d.item)
            else
                Row(text, "Select", function()
                    if L.Active(run) then ns.Print("Stop or finish the active roll first."); return end
                    page, picked, player = "drops", i, nil
                    ui.scroll:SetVerticalScroll(0)
                end, "Go to Drops & rolls with this drop selected, to roll on it or save its result.", d, d.item)
            end
            if scope then
                Second("Delete", function()
                    if L.Active(history) then ns.Print("Stop the roll that is running first."); return end
                    local ask = DropText(i, d, true) .. "\n" .. outcome .. "\n\nDelete this drop from History? "
                        .. (scope == "crew" and "It is gone for every crew mate who holds this plan, and can't be brought back from here (a crew mate on an older version still can)."
                            or scope == "local" and "That raid is over, so it is deleted on this PC only. It can't be brought back."
                            or "Practice only.")
                        .. (d.result == "Award" and d.winner and (" " .. d.winner .. " then has one win fewer.") or "")
                        .. " This does not move the item, and nothing is posted in raid or party chat."
                    if not StaticPopup_Show(DELETE, ask, nil, { run = history, i = i, d = d, rev = d.rev or 0 }) then
                        ns.Print("The game couldn't show the question right now. Close other popups and click again.")
                    end
                end, "Delete this drop from History for good: it is no longer listed or counted. Asks first. For the raid plan you hold, your whole crew gets it; for an older raid it is deleted on this PC. To only take a misclick off the list and keep a way back, use Remove drop on Drops & rolls instead.")
            end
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
    if hidden > 0 then
        Row("|cff888888" .. hidden .. (hidden == 1 and " drop was" or " drops were") .. " removed as added by mistake.|r", "Show", function()
            ui.filter:SetText("removed")
        end, "List the removed drops (it types removed in the search box). Reopen on one puts it back.", history)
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
        -- Mid-raid (reserves locked, or something already dropped) the
        -- page to be on is Drops & rolls, after a /reload too.
        local raiding = run and (L.Locked(run) or next(run.drops) ~= nil or (plan and tonumber(plan.sr) == 0))   -- MS>OS: nothing to reserve
        ShowPage(edit and (raiding and "drops" or "sr") or "history")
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
        local rules, hr, set = L.Rules(plan)   -- what Raid groups picked for this raid
        status = ns.RaidInfo(plan.raid).short .. "   |cffffd100" .. rules .. "|r"
            .. (not set and " (nothing picked on Raid groups yet)" or "")
        -- What is going on right now comes before the HR words: the line is cut at its right end.
        if a and page ~= "drops" then status = status .. "   Rolling on drop " .. a.i end
        if L.Open(run) then status = status .. "   |cff40ff40Taking !sr whispers|r" end
        if hr ~= "" then status = status .. "   HR: " .. hr end
    end
    if (L.Demo() or not plan) and a and page ~= "drops" then status = status .. "   Rolling on drop " .. a.i end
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
    local off = DrawTiles()
    if csv then return end
    if sr or drops then
        ui.seen:SetText("Last loot (" .. #L.Seen(plan) .. ")")
        local _, shown = ItemPicked()
        ui.itemText:SetText(shown)
    end
    ui.scroll:SetPoint("TOPLEFT", 4, -(sr and 80 + off or drops and 114 + off or 56))
    ui.list:SetWidth(math.max(1, ui.scroll:GetWidth()))
    ui.used = 0
    if sr then Reserves() elseif drops then Drops() else History() end
    for i = ui.used + 1, #ui.rows do ui.rows[i]:Hide() end
    ui.list:SetHeight(math.max(1, ui.used * ROW))
end
