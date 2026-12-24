-- PoogeyTools: the raid crew screens on the Raid Builder tab (also ships in Poogey Raid)
-- Adds, on top of the Raid Builder tab's Find people list (Group.lua):
--   * a header: Whispers | Loot, then the smaller Find people | Raid groups, and the crew
--     line (green = connected, amber "Name +" = in your group with the addon
--     but not in your saved crew: click to add);
--   * the raid strip while a plan is on (raid, time, leader, count, role
--     counters, whose turn to post the ad, Post ad);
--   * Whispers (what it opens on): everyone the crew talked to with their
--     answer, one merged conversation per player, crew message chips, a reply
--     box, Copy names, and in a wide window the LFG posts beside it;
--   * Raid groups ("roster" in the code): the raid groups, who's coming / maybe / in the raid / declined, came-with,
--     the plan card and the shared messages card;
--   * Loot: reserves, drops, rolls and history (RaidLoot.lua, RaidLootUI.lua).
-- Data comes from Crew.lua, CrewTalk.lua and RaidPlan.lua. Every whisper,
-- invite and post here happens only from a click or Enter.

local _, ns = ...

local HEAD_H = 26
local STRIP_H = 46
local ROW_H = 30
local CLICK_GAP = 1.5
local RIGHT_W = 236
local SIDE_W = RIGHT_W + 24   -- space for the plan scrollbar in short windows

local STATUS_COLOR = { coming = "ffd100", maybe = "aaaaaa", declined = "ff5050", ingroup = "40ff40" }
local STATUS_WORD = { coming = "Coming", maybe = "Maybe", declined = "Can't", ingroup = "In the raid" }
local ROLE_LETTER = { tank = "|cff4da6ffT|r", heal = "|cff40ff40H|r", dps = "|cffff6060D|r" }
local GROUP_COLORS = { { 0.95, 0.6, 0.2 }, { 0.4, 0.7, 1 }, { 0.8, 0.45, 1 }, { 0.3, 0.9, 0.7 }, { 1, 0.45, 0.6 } }

local outer, find
local head, strip, talkView, rosterView, lootView
local view, firstView = "talk", false
local POSTS_W = 330        -- the posts beside Whispers...
local WIDE = 1000          -- ...from this window width on
local selected            -- the player open in Whispers
local drafts = {}         -- unsent replies stay with their recipient
local linkFrom            -- "Came with...": waiting for the second player
local EditShared          -- (kind) open Ad / Offer / Ask to join for editing on Raid groups; set in BuildRoster
local lastClick = {}
local sentAt = {}         -- player key -> GetTime() an invite went out (the slot says Sent for a while)
local dirty, drawnSig = 0, nil

local function Short(name)
    if type(name) ~= "string" then return nil end
    return name:match("^[^%-%s]+") or name
end
local function Key(name)
    local s = Short(name)
    return s and strtrim(s) ~= "" and strtrim(s):lower() or nil
end

-- An invite sent from Find people (Group.lua) counts for the slot too.
function ns.RaidInviteSent(name) sentAt[Key(name) or ""] = GetTime() end
local function Pretty(name)
    local s = strtrim(Short(name) or "")
    return (s:sub(1, 1):upper() .. s:sub(2))
end
local function Changed() dirty = dirty + 1 end
-- A click or key press of yours: redraw on the next frame (Group.lua's
-- ns.GroupRedrawSoon). Never call it from drawing code. Things that happen
-- by themselves use Changed() and wait for the once-a-second tick.
local function Acted()
    Changed()
    if ns.GroupRedrawSoon then ns.GroupRedrawSoon() end
end

local function Age(t)
    if type(t) ~= "number" then return "" end
    local d = math.max(0, time() - t)
    if d < 60 then return "now" end
    if d < 3600 then return math.floor(d / 60) .. "m ago" end
    return math.floor(d / 3600) .. "h ago"
end

local function Tip(frame, lines)
    frame:SetScript("OnEnter", function(self)
        local l = lines
        if type(l) == "function" then l = l(self) end
        if not l then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if type(l) == "table" then
            GameTooltip:AddLine(l[1], 1, 0.82, 0)
            for i = 2, #l do GameTooltip:AddLine(l[i], 1, 1, 1, true) end
        else
            GameTooltip:AddLine(l, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local BIG = 26   -- action buttons (Post ad, Invite, Send...): big and easy to hit
local function Button(parent, text, width, onClick, tip, rightClick, height)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, height or 20)
    b:SetText(text)
    if rightClick and b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    b:SetScript("OnClick", ns.Safe(function(self, mouse) onClick(self, mouse); Acted() end))
    Tip(b, tip)
    ns.Skin.Button(b)
    return b
end

local function Label(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    ns.Skin.Font(fs)
    return fs
end

local function Edit(parent, width, maxLetters)
    local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    e:SetAutoFocus(false)
    e:SetSize(width, 20)
    e:SetMaxLetters(maxLetters or 150)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    ns.Skin.Edit(e)
    return e
end

local function Guard(key)
    local now = GetTime()
    if lastClick[key] and now - lastClick[key] < CLICK_GAP then return false end
    lastClick[key] = now
    return true
end

---------------------------------------------------------------------------
-- Actions (each only from a click)
---------------------------------------------------------------------------
local function IsMe(name) return name ~= nil and Key(name) == Key(UnitName("player")) end

-- A name typed in a whisper box: "Kick" or "Kick Puncherr". Returns the
-- first name (what the addon goes by), or nil after saying why. A typed
-- last name is remembered: the game only finds a player by both.
local function TypedName(text)
    text = strtrim(text or "")
    local first = text:match("^[^%s%-]+")
    if not first or #first > 24 or text:find("[,;|]") then ns.Print("type the player's first and last name.") return nil end
    if IsMe(first) then ns.Print("that's you.") return nil end
    local last = text:match("^[^%s%-]+[%s%-]+([^%s%-]+)")
    if last and #last <= 24 and not (ns.IsTestPlayer and ns.IsTestPlayer(first)) then
        local full = Pretty(first) .. " " .. last
        if ns.API.NoteName then ns.API.NoteName(full) end
        if ns.RaidNoteFull then ns.RaidNoteFull(full, true) end
    end
    return first
end

local function Invite(name)
    if not name or IsMe(name) or not Guard("inv " .. name) then return end
    if ns.IsTestPlayer and ns.IsTestPlayer(name) then ns.Print(Pretty(name) .. " is a test player: no invite.") return end
    if ns.API.InGroupWith(name) then return end
    if not ns.API.CanInvite() then
        ns.Print("can't invite " .. Pretty(name) .. ": your group is full or you're not the leader.")
        return
    end
    if ns.API.Invite(name) then
        sentAt[Key(name) or ""] = GetTime()
        if ns.CrewNoteSent then ns.CrewNoteSent(name, "offer", "invited") end
    end
end

-- Everyone marked Coming who isn't in your group yet (not you, not test
-- players, not archived).
local function ToInvite()
    local list = {}
    for _, e in ipairs(ns.RaidRoster and ns.RaidRoster() or {}) do
        if e.status == "coming" and not e.archived and not e.me and not IsMe(e.name)
            and not (ns.IsTestPlayer and ns.IsTestPlayer(e.name)) and not ns.API.InGroupWith(e.name) then
            list[#list + 1] = e.name
        end
    end
    return list
end

-- Invite all: one invite each, one pass, only from the click on the button
-- (the user asked for this, Dec 2026). Stops at the room the group has: a
-- party takes 5, so the rest wait until it is a raid and another click.
local function InviteAll()
    if not Guard("invite all") then return end
    local list = ToInvite()
    if #list == 0 then ns.Print("nobody marked Coming is waiting for an invite.") return end
    if not ns.API.CanInvite() then
        ns.Print("can't invite: your group is full or you're not the leader or an assistant.")
        return
    end
    local room = (ns.API.InRaid() and 40 or 5) - math.max(ns.API.GroupSize(), 1)
    local sent = 0
    for _, name in ipairs(list) do
        if sent >= room then break end
        if ns.API.Invite(name) then
            sent = sent + 1
            lastClick["inv " .. name] = GetTime()
            sentAt[Key(name) or ""] = GetTime()
            if ns.CrewNoteSent then ns.CrewNoteSent(name, "offer", "invited") end
        end
    end
    local left = #list - sent
    ns.Print("invited " .. sent .. " marked Coming." .. (left > 0 and (" " .. left .. " more didn't fit: "
        .. (ns.API.InRaid() and "the raid is full." or "make the group a raid, then click Invite all again.")) or ""))
end

-- Is this player someone the crew is recruiting (so the crew reads the
-- conversation)? A [TEST] player never is.
local function Recruit(name)
    if not name or (ns.IsTestPlayer and ns.IsTestPlayer(name)) then return false end
    local kind = ns.CrewMyKind and ns.CrewMyKind(name)
    if kind and kind ~= "manual" then return true end
    if ns.RaidOnRoster and ns.RaidOnRoster(name) then return true end
    local k = Key(name)
    for _, t in ipairs(ns.CrewTalkList and ns.CrewTalkList() or {}) do
        if Key(t.name) == k then return true end
    end
    return false
end

-- recruit: a raid message (Ad, Offer, Ask to join), so it counts as
-- recruiting. A reply you typed only does when they already are a recruit.
local function Whisper(name, text, recruit)
    text = strtrim(tostring(text or ""))
    if not name or text == "" then return false end
    if ns.IsTestPlayer and ns.IsTestPlayer(name) then
        return ns.RaidTestWhisper and ns.RaidTestWhisper(name, text)
    end
    if not Guard("w " .. name .. text) then return false end
    recruit = recruit or Recruit(name)
    if ns.RaidInboxOpen then ns.RaidInboxOpen(name) end   -- keep this conversation in Whispers
    local ok, err = pcall(ns.API.SendChat, text, "WHISPER", nil, name)
    if not ok then
        ns.ReportError("whispering " .. tostring(name) .. ": " .. tostring(err))
        return false
    end
    -- A recruiting whisper: the crew sees who you asked (and the words,
    -- if you share them). Anything else stays on your screen.
    if recruit and ns.CrewNoteSent then ns.CrewNoteSent(name, recruit == "join" and "join" or "offer", "whispered") end
    return true
end

local function Archive(name)
    if not ns.RaidArchive or IsMe(name) then return end
    -- A double click must not archive the row that slid under the mouse too.
    if lastClick.archive and GetTime() - lastClick.archive < 0.5 then return end
    lastClick.archive = GetTime()
    local on = not ns.RaidArchived(name)
    ns.RaidArchive(Short(name), on)
    -- Archiving the conversation you have open closes it.
    if on and selected and Key(selected) == Key(name) then selected = nil end
end

-- "Kel asked 4m ago: said no" for the Find people "Asked already?" column.
function ns.GroupAskedText(name)
    if not ns.CrewList then return "" end
    local k = Key(name)
    local best = ns.RaidTestChats and ns.RaidTestChats[k]
    for _, e in ipairs(ns.CrewList()) do
        if Key(e.name) == k and (not best or e.at > best.at) then best = e end
    end
    if not best then return "" end
    local who = best.mine and "You" or best.by
    local color = (best.status == "said no") and "ff6060" or (best.status == "said yes" and "40ff40")
        or ((time() - best.at < 15 * 60) and "ffa000" or "999999")
    local said = (best.status ~= "whispered") and (": " .. best.status) or ""
    return "|cff" .. color .. who .. " asked " .. Age(best.at) .. said .. "|r"
end

---------------------------------------------------------------------------
-- Right-click menu for roster / people rows
---------------------------------------------------------------------------
-- "Note...": your own note on a player (RaidInbox.lua keeps it).
StaticPopupDialogs["POOGEYTOOLS_RAID_NOTE"] = {
    text = "Note on %s (only you see it). Empty clears it.",
    button1 = ACCEPT or "Accept", button2 = _G.CANCEL or "Cancel",
    hasEditBox = true, maxLetters = 120, editBoxWidth = 260,
    timeout = 0, whileDead = true, hideOnEscape = true,
    OnShow = function(self, data)
        local eb = self.editBox or self.EditBox
        data = data or self.data
        if eb then
            eb:SetText(type(data) == "string" and ns.RaidPlayerNote and ns.RaidPlayerNote(data) or "")
            eb:SetFocus()
        end
    end,
    OnAccept = function(self, data)
        local eb = self.editBox or self.EditBox
        data = data or self.data
        if eb and type(data) == "string" and ns.RaidSetPlayerNote then ns.RaidSetPlayerNote(data, eb:GetText()) end
    end,
    EditBoxOnEnterPressed = function(self)
        local dialog = self:GetParent()
        if dialog and type(dialog.data) == "string" and ns.RaidSetPlayerNote then ns.RaidSetPlayerNote(dialog.data, self:GetText()) end
        if dialog then dialog:Hide() end
    end,
    EditBoxOnEscapePressed = function(self)
        local dialog = self:GetParent()
        if dialog then dialog:Hide() end
    end,
}

local menu
local function HideMenu() if menu then menu:Hide() end end

-- The one right-click menu of the raid screens. Find people (Group.lua)
-- opens it too, with a plan on or not, and adds its own lines (extra):
--   top      { { text, tip, fn }, ... } lines above the rest, its Invite included
--   role     the role picked for them there; setRole(role) sets it
--   marking  called before they're marked on the plan
--   cursor   true: open at the mouse (its rows are as wide as the window)
local function OpenMenu(name, owner, extra)
    if IsMe(name) then return end   -- nothing on the menu is for yourself
    ns.RaidPlayerLinksHide()        -- it could cover the menu
    if not menu then
        menu = CreateFrame("Frame", "PoogeyToolsRaidMenu", UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:SetSize(170, 10)
        menu:SetClampedToScreen(true)
        menu:EnableMouse(true)
        menu.items, menu.chips, menu.heads, menu.lines = {}, {}, {}, {}
        -- A solid panel with a thin edge, so it reads over the slots behind it.
        local solid = menu:CreateTexture(nil, "BACKGROUND", nil, -8)
        solid:SetTexture("Interface\\Buttons\\WHITE8x8")
        solid:SetVertexColor(ns.Skin.Color("control"))
        solid:SetAllPoints()
        local edge = menu:CreateTexture(nil, "BACKGROUND", nil, -8)
        edge:SetTexture("Interface\\Buttons\\WHITE8x8")
        edge:SetVertexColor(ns.Skin.Color("popEdge"))
        edge:SetPoint("TOPLEFT", -1, 1)
        edge:SetPoint("BOTTOMRIGHT", 1, -1)
        solid:SetDrawLayer("BACKGROUND", -7)
        menu.title = Label(menu, ns.Skin.HEAD)
        menu.title:SetPoint("TOPLEFT", 10, -7)
        menu.title:SetWidth(216)
        -- Click anywhere else to close it.
        menu.catcher = CreateFrame("Button", nil, UIParent)
        menu.catcher:SetAllPoints(UIParent)
        menu.catcher:SetFrameStrata("FULLSCREEN_DIALOG")
        menu.catcher:SetFrameLevel(19)
        if menu.catcher.RegisterForClicks then menu.catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        menu.catcher:SetScript("OnClick", function() menu:Hide() end)
        menu.catcher:Hide()
        menu:SetScript("OnShow", function() menu.catcher:Show() end)
        menu:SetScript("OnHide", function(self)
            menu.catcher:Hide()
            if self.EnableKeyboard then self:EnableKeyboard(false) end
            GameTooltip:Hide()
        end)
        -- Escape closes just the menu, not the window behind it.
        menu:SetScript("OnKeyDown", function(self, key)
            if InCombatLockdown and InCombatLockdown() then
                self:Hide()
                return
            end
            if key == "ESCAPE" then self:Hide() end
            pcall(self.SetPropagateKeyboardInput, self, key ~= "ESCAPE")
        end)
        menu:SetFrameLevel(20)
        menu:Hide()
        if UISpecialFrames then table.insert(UISpecialFrames, "PoogeyToolsRaidMenu") end
    end
    -- Only what applies to this player, in short sections. Rows:
    --   { kind = "pick", label =, options = { { text, tip, fn, on } } }  one line of small buttons
    --   { kind = "item", text =, tip =, fn = }                           one line
    --   { kind = "line" }                                                a divider
    local rows = {}
    local function Add(label, tip, fn, on)
        rows[#rows + 1] = { kind = "item", text = (on and "|cffffd100> |r" or "") .. label, tip = tip, fn = fn }
    end
    local function Line()
        if #rows > 0 and rows[#rows].kind ~= "line" then rows[#rows + 1] = { kind = "line" } end
    end
    menu.name, menu.owner = Pretty(name), owner
    local who = menu.name
    if extra then
        for _, line in ipairs(extra.top) do Add(line[1], line[2], line[3]) end
        Line()
    end
    local e, status
    local planOn = ns.RaidPlan and ns.RaidPlan() ~= nil
    if planOn then
        for _, r in ipairs(ns.RaidRoster()) do
            if Key(r.name) == Key(name) then e = r end
        end
        status = e and ((e.mark and e.mark ~= "none" and e.mark) or (not e.inGroup and e.status)) or nil
        local pick = { kind = "pick", label = "Status", options = {} }
        for _, st in ipairs({ "coming", "maybe", "declined" }) do
            pick.options[#pick.options + 1] = { STATUS_WORD[st], "Mark them " .. STATUS_WORD[st] .. " on the raid plan, for your whole crew.",
                function()
                    if extra then extra.marking() end
                    ns.RaidMark(who, st)
                end, status == st }
        end
        rows[#rows + 1] = pick
    end
    if extra or (e and ns.RaidSetRole) then
        local now = extra and extra.role
        if e and e.role and not e.guessedRole then now = e.role end
        local pick = { kind = "pick", label = "Role", options = {} }
        for _, r in ipairs({ { "tank", "Tank" }, { "heal", "Healer" }, { "dps", "DPS" } }) do
            pick.options[#pick.options + 1] = { r[2], "Count them as " .. r[2] .. (e and " for this raid, for your whole crew."
                    or ". Your crew sees it once they're marked Coming or Maybe."),
                function() if extra then extra.setRole(r[1]) else ns.RaidSetRole(who, r[1]) end end, now == r[1] }
        end
        rows[#rows + 1] = pick
    end
    Line()
    if planOn then
        Add("Came with...", "Then click the player they came with on Raid groups. Both get the same coloured bar.", function()
            linkFrom = who
            view = "roster"
            ns.Print("click the player " .. who .. " came with on Raid groups (right-click cancels).")
        end)
        if e and e.with then
            Add("Unlink", "They didn't come with " .. table.concat(e.with, ", ") .. " after all.", function() ns.RaidUnlink(who) end)
        end
    end
    Add("Set class...", "Pick their class yourself, also when they're offline. Only on your screen.", function()
        local choices = {}
        local now = ns.RaidInboxClass and ns.RaidInboxClass(who)
        for _, c in ipairs(ns.RAID_CLASSES or {}) do
            choices[#choices + 1] = { ns.ClassColored(c.name, c.token), c.token, c.token == now }
        end
        ns.Skin.Choose(menu.owner or menu, choices, function(token)
            if ns.RaidInboxSet then ns.RaidInboxSet(who, token) end
            if ns.InvalidateGroupFeed then ns.InvalidateGroupFeed() end
            Acted()
        end)
    end)
    Add("Look up class (/who)", "One /who search for their class. They have to be online.", function()
        if not ns.RaidLookupClass then return end
        local ok, why = ns.RaidLookupClass(who)
        ns.Print(ok and ("looking up " .. who .. " with /who...") or why)
    end)
    if not (ns.IsTestPlayer and ns.IsTestPlayer(name)) then
        Add("Armory / Warcraft Logs...", "Links to their armory page and their logs, ready to copy into your browser.", function()
            ns.RaidPlayerLinks(name)
        end)
    end
    Add("Note...", "Write a short note on them. It shows on their row on Raid groups, on this PC only.", function()
        if StaticPopup_Show then StaticPopup_Show("POOGEYTOOLS_RAID_NOTE", who, nil, who) end
    end, ns.RaidPlayerNote and ns.RaidPlayerNote(who) ~= nil)
    Line()
    -- On Raid groups the slot has its own Invite button (and Ctrl-click): no line for it here.
    if not extra and not e and not ns.API.InGroupWith(name) then
        Add("Invite", "Invite them to your group (one click, one invite).", function() Invite(who) end)
    end
    local archived = ns.RaidArchived and ns.RaidArchived(name)
    Add(archived and "Restore" or "Archive", archived and "Bring them back to everyone's lists."
        or "Hide them from your whole crew's lists. A whisper from them brings them back.", function() Archive(who) end)
    if status then
        Add("Remove from the plan", e.inGroup and "Clears their mark and the role you set, for your whole crew. They stay on Raid groups while they're in your group."
            or "Takes them off the plan, for your whole crew.",
            function() ns.RaidMark(who, nil) end)
    end
    menu.title:SetText(ns.RaidNameColored(name))
    for _, pool in ipairs({ menu.items, menu.chips, menu.heads, menu.lines }) do
        for _, f in ipairs(pool) do f:Hide() end
    end
    local function ShowTip(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(self.tip or "", 1, 1, 1, true)
        GameTooltip:Show()
    end
    local function Run(fn)
        return ns.Safe(function()
            menu:Hide()
            fn()
            if ns.InvalidateGroupFeed then ns.InvalidateGroupFeed() end   -- Find people keeps its own redraw count
            Acted()
        end)
    end
    local W = 236
    local y, nItem, nChip, nHead, nLine = -28, 0, 0, 0, 0
    for _, row in ipairs(rows) do
        if row.kind == "line" then
            nLine = nLine + 1
            local t = menu.lines[nLine]
            if not t then
                t = menu:CreateTexture(nil, "ARTWORK")
                t:SetTexture("Interface\\Buttons\\WHITE8x8")
                t:SetVertexColor(1, 1, 1, 0.14)
                t:SetHeight(1)
                menu.lines[nLine] = t
            end
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", 8, y - 4)
            t:SetPoint("TOPRIGHT", -8, y - 4)
            t:Show()
            y = y - 9
        elseif row.kind == "pick" then
            nHead = nHead + 1
            local h = menu.heads[nHead]
            if not h then
                h = Label(menu)
                h:SetTextColor(0.6, 0.6, 0.6)
                menu.heads[nHead] = h
            end
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", 10, y - 4)
            h:SetText(row.label)
            h:Show()
            local x = 56
            for _, o in ipairs(row.options) do
                nChip = nChip + 1
                local b = menu.chips[nChip]
                if not b then
                    b = CreateFrame("Button", nil, menu)
                    b:SetSize(56, 20)
                    b.bg = b:CreateTexture(nil, "BACKGROUND")
                    b.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
                    b.bg:SetAllPoints()
                    b.text = Label(b, "GameFontHighlightSmall")
                    b.text:SetPoint("CENTER")
                    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
                    b:SetScript("OnEnter", ShowTip)
                    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
                    menu.chips[nChip] = b
                end
                b:ClearAllPoints()
                b:SetPoint("TOPLEFT", x, y)
                b.text:SetText(o[4] and ("|cffffd100" .. o[1] .. "|r") or o[1])
                if o[4] then b.bg:SetVertexColor(1, 0.82, 0, 0.28) else b.bg:SetVertexColor(1, 1, 1, 0.08) end
                b.tip = o[2]
                b:SetScript("OnClick", Run(o[3]))
                b:Show()
                x = x + 58
            end
            y = y - 23
        else
            nItem = nItem + 1
            local b = menu.items[nItem]
            if not b then
                b = CreateFrame("Button", nil, menu)
                b:SetSize(W - 8, 20)
                b.text = Label(b, "GameFontHighlight")
                b.text:SetPoint("LEFT", 6, 0)
                b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
                b:SetScript("OnEnter", ShowTip)
                b:SetScript("OnLeave", function() GameTooltip:Hide() end)
                menu.items[nItem] = b
            end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 4, y)
            b.text:SetText(row.text)
            b.tip = row.tip
            b:SetScript("OnClick", Run(row.fn))
            b:Show()
            y = y - 20
        end
    end
    menu:SetWidth(W)
    menu:SetHeight(-y + 6)
    menu:ClearAllPoints()
    if extra and extra.cursor then
        local scale = UIParent:GetEffectiveScale()
        local x, cy = GetCursorPosition()
        menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale - 4, cy / scale + 4)
    else
        menu:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 20, 0)
    end
    GameTooltip:Hide()
    menu:Show()
    local canKeys = menu.SetPropagateKeyboardInput and menu.EnableKeyboard
        and not (InCombatLockdown and InCombatLockdown())
    if canKeys and pcall(menu.SetPropagateKeyboardInput, menu, true) then
        menu:EnableKeyboard(true)
    end
end
ns.GroupRaidMenu = OpenMenu

---------------------------------------------------------------------------
-- Header: view switch and crew line
---------------------------------------------------------------------------
local function SetView(v)
    view = v
    HideMenu()
    Acted()
end

local function BuildHead()
    head = CreateFrame("Frame", nil, outer)
    head:SetPoint("TOPLEFT", 0, 0)
    head:SetPoint("TOPRIGHT", 0, 0)
    head:SetHeight(HEAD_H)
    head.tabs = {}
    local x = 4
    for _, t in ipairs({ { "talk", "Whispers", 96, "Everyone you or your crew asked, and everyone who whispered you about the raid. "
            .. "A green number means whispers you haven't opened yet." },
        { "loot", "Loot", 60, "Reserves, drops and rolls for the raid plan, and who got what in past raids." },
        { "find", "Find people", 84, "All posts from LookingForGroup and other channels, and whispers that look like LFG. "
            .. "Also for 5-player dungeon groups. In a wide window the newest posts show beside Whispers too." },
        { "roster", "Raid groups", 84, "The raid plan: the raid groups, Move raid and Invite all, what you need, the ad and the whisper wording." } }) do
        if t[1] ~= "loot" or ns.BuildRaidLoot then
            local b = Button(head, t[2], t[3], function() SetView(t[1]) end, t[4])
            b:SetPoint("TOPLEFT", x, -2)
            x = x + t[3] + (t[1] == "loot" and 14 or 2)
            head.tabs[t[1]] = b
        end
    end
    head.start = Button(head, "Start a raid plan", 126, function(self)
        local options = {}
        -- Raids from the raid website first (Raid Sync, WebSync.lua).
        for _, o in ipairs(ns.WebChoices and ns.WebChoices() or {}) do options[#options + 1] = o end
        for _, r in ipairs(ns.RAID_LIST or {}) do
            options[#options + 1] = { r.name .. " (" .. r.size .. ")", r.key }
        end
        ns.Skin.Choose(self, options, function(key)
            local webId = type(key) == "string" and key:match("^web:(.+)$")
            if webId then
                if ns.WebUseId then ns.WebUseId(webId) end
            elseif not ns.RaidPlan() then
                ns.RaidPlanSet({ raid = key })
            end
            Acted()
        end)
    end, { "Start a raid plan", "Choose a raid to plan with your crew: friends you added, and group members running the addon.",
        "Website: raids from the raid website (after Raid Sync). From the day before, picking one brings in its time, roster and Came with links, and keeps them updated from the website." }, nil, 22)
    head.start:SetPoint("TOPLEFT", x + 8, -2)
    ns.Skin.ChoiceButton(head.start)
    -- Crew line on the right: "+" chips for group members to add, then names.
    head.crew = Label(head)
    head.crew:SetPoint("TOPRIGHT", -4, -6)
    head.crew:SetJustifyH("RIGHT")
    head.crewLeft = x + 8 + 130   -- right of Start a raid plan
    head.crewHit = CreateFrame("Frame", nil, head)
    head.crewHit:SetAllPoints(head.crew)
    head.crewHit:EnableMouse(true)
    Tip(head.crewHit, function()
        local names = {}
        for _, m in ipairs(ns.CrewMembers and ns.CrewMembers() or {}) do
            if not m.group then names[#names + 1] = ns.RaidNameColored(m.name) end
        end
        return { "Your raid crew", #names > 0 and table.concat(names, ", ") or "Nobody yet.",
            "In colour or green: connected right now. Grey: not heard from lately.",
            "Add friends under " .. (ns.CREW_SETTINGS_HINT or "Raid crew in Settings") .. ", or with "
                .. (ns.CREW_CMD or "/poogey crew") .. " add Name. They need to add you too." }
    end)
    head.chips = {}
    for i = 1, 2 do
        local c = Button(head, "", 70, function(self)
            if self.who and ns.CrewCommand then ns.CrewCommand("add " .. self.who, ns.CREW_CMD or "/poogey crew") end
        end, function(self)
            return self.who and { self.who .. " runs the addon", "In your group, so they share the plan and loot with you until one of you leaves. "
                .. "Click to add them to your crew for good. They need to add you too." } or nil
        end)
        c:Hide()
        head.chips[i] = c
    end
end

local function DrawHead(planOn)
    for k, b in pairs(head.tabs) do ns.Skin.SetSelected(b, view == k) end
    local unread = ns.RaidInboxUnread and ns.RaidInboxUnread() or 0
    head.tabs.talk:SetText(unread > 0 and ("Whispers |cff40ff40(" .. unread .. ")|r") or "Whispers")
    head.start:SetShown(not planOn and not (view == "loot" and ns.RaidLoot and ns.RaidLoot.Demo()))
    local names, adds = {}, {}
    for _, m in ipairs(ns.CrewMembers and ns.CrewMembers() or {}) do
        if m.group then
            adds[#adds + 1] = m.name
        else
            -- Online: the class colour when it's known, else green. Offline: grey.
            -- First names only: the line is short (its tooltip has them in full).
            names[#names + 1] = (m.online and ns.RaidClassOf(m.name)) and ns.RaidNameColored(m.name, true)
                or ((m.online and "|cff40ff40" or "|cff888888") .. (Short(m.name) or "?") .. "|r")
        end
    end
    local crewName = ns.CrewName and ns.CrewName()
    head.crew:SetText(#names > 0 and ((crewName and ("|cffffd100" .. crewName .. "|r") or "Crew") .. ": " .. table.concat(names, " "))
        or "|cff888888No crew yet|r")
    local x = planOn and (head.crewLeft - 130) or head.crewLeft
    for i, c in ipairs(head.chips) do
        local who = adds[i] and Short(adds[i])
        c.who = who
        local w = 70
        if who then
            -- As wide as its name, so the text can't spill over its neighbours.
            c:SetText("|cffffa000" .. who .. " +|r")
            local fs = c:GetFontString()
            if fs then
                fs:SetWidth(0)
                w = math.max(56, math.min(120, math.floor((fs:GetStringWidth() or 52) + 18)))
                fs:SetWidth(w - 8)
                if fs.SetWordWrap then fs:SetWordWrap(false) end
            end
            c:SetWidth(w)
        end
        if who and x + w + 4 < head:GetWidth() - 12 then
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", x, -2)
            c:Show()
            x = x + w + 4
        else
            c:Hide()
        end
    end
    head.crew:ClearAllPoints()
    head.crew:SetPoint("TOPLEFT", x + 4, -6)
    head.crew:SetPoint("TOPRIGHT", -4, -6)
    head.crew:SetShown(x + 40 < head:GetWidth())
end

---------------------------------------------------------------------------
-- Raid strip
---------------------------------------------------------------------------
local function BuildStrip()
    strip = CreateFrame("Frame", nil, outer)
    strip:SetPoint("TOPLEFT", 0, -HEAD_H)
    strip:SetPoint("TOPRIGHT", 0, -HEAD_H)
    strip:SetHeight(STRIP_H)
    local bg = strip:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    bg:SetVertexColor(ns.Skin.Color("control"))
    bg:SetAllPoints()
    strip.raid = Label(strip, ns.Skin.HEAD)
    strip.raid:SetPoint("TOPLEFT", 8, -6)
    strip.when = Label(strip)
    strip.when:SetPoint("TOPLEFT", strip.raid, "BOTTOMLEFT", 0, -3)
    strip.when:SetTextColor(0.7, 0.7, 0.7)
    strip.count = Label(strip, "GameFontHighlightLarge")
    strip.raid:SetWidth(216)
    strip.when:SetWidth(216)
    strip.count:SetPoint("TOPLEFT", 226, -6)
    ns.Skin.Font(strip.count, 18)
    strip.barBg = strip:CreateTexture(nil, "ARTWORK")
    strip.barBg:SetTexture("Interface\\Buttons\\WHITE8x8")
    strip.barBg:SetVertexColor(1, 1, 1, 0.1)
    strip.barBg:SetSize(120, 6)
    strip.barBg:SetPoint("TOPLEFT", strip.count, "BOTTOMLEFT", 0, -4)
    strip.barComing = strip:CreateTexture(nil, "ARTWORK")
    strip.barComing:SetTexture("Interface\\Buttons\\WHITE8x8")
    strip.barComing:SetVertexColor(0.25, 1, 0.25, 0.35)
    strip.barComing:SetPoint("LEFT", strip.barBg, "LEFT")
    strip.barComing:SetHeight(6)
    strip.bar = strip:CreateTexture(nil, "OVERLAY")
    strip.bar:SetTexture("Interface\\Buttons\\WHITE8x8")
    strip.bar:SetVertexColor(0.25, 1, 0.25, 1)
    strip.bar:SetPoint("LEFT", strip.barBg, "LEFT")
    strip.bar:SetHeight(6)
    strip.roles = {}
    -- Each counter starts where the one before ends ("10/25 healers" is wide).
    local before
    for _, r in ipairs({ "tank", "heal", "dps" }) do
        local t = Label(strip)
        if before then t:SetPoint("TOPLEFT", before, "TOPRIGHT", 12, 0) else t:SetPoint("TOPLEFT", 356, -16) end
        before = t
        strip.roles[r] = t
    end
    strip.infoHit = CreateFrame("Frame", nil, strip)
    strip.infoHit:SetPoint("TOPLEFT", 4, -4)
    strip.infoHit:SetSize(344, 38)
    strip.infoHit:EnableMouse(true)
    Tip(strip.infoHit, function()
        local p = ns.RaidPlan and ns.RaidPlan()
        local prog = p and ns.RaidPlanProgress()
        if not prog then return nil end
        local lines = { prog.raidName .. " (" .. prog.size .. ")", prog.inGroup .. " in your group (you included), "
            .. prog.coming .. " more coming, " .. prog.maybe .. " maybe, " .. prog.declined .. " can't.",
            "Led by " .. ns.RaidNameColored(prog.lead or p.by or "?") .. "." }
        if type(p.note) == "string" and p.note ~= "" then lines[#lines + 1] = "Note: " .. p.note end
        lines[#lines + 1] = "|cff999999The bar is bright for who's in and pale for who's coming. Change the raid, time and note on Raid groups.|r"
        return lines
    end)
    strip.rolesHit = CreateFrame("Frame", nil, strip)
    strip.rolesHit:SetPoint("TOPLEFT", 352, -6)
    strip.rolesHit:SetSize(204, 34)
    strip.rolesHit:EnableMouse(true)
    Tip(strip.rolesHit, { "Roles", "In your group plus everyone marked coming, against what the crew wants "
        .. "(type new numbers under Want on Raid groups, or " .. (ns.RAID_CMD or "/poogey raid") .. " slots 3 5 12).",
        "Amber means short, green means full. Click a role letter on Raid groups to correct it for the crew." })
    strip.post = Button(strip, "Post ad", 110, function(self)
        -- Words still in the Starts, HR or Note box count for this post.
        if rosterView and rosterView.plan then
            for _, k in ipairs({ "start", "hr", "note" }) do
                local box = rosterView.plan[k]
                if box:HasFocus() then
                    box:ClearFocus()
                    if box.failed then return end   -- it said why; don't post the old words
                end
            end
        end
        local info = ns.RaidAdInfo()
        local force = info and info.mateRecent and self.armed and GetTime() - self.armed < 5
        local ok, why = ns.RaidPostAd(force)
        if ok then
            self.armed = nil
        elseif info and info.mateRecent and not force and why and why:find("anyway") then
            self.armed = GetTime()
            C_Timer.After(5.1, ns.Safe(Changed))
        else
            ns.Print(why or "couldn't post.")
        end
    end, function()
        local info = ns.RaidAdInfo and ns.RaidAdInfo()
        if not info then return nil end
        local lines = { info.mine and "Post your own version of the ad" or "Post the crew's ad", "\"" .. info.text .. "\"" }
        lines[#lines + 1] = info.channel and ("Goes to " .. info.channel .. ". " .. (info.channelName or ""))
            or ("|cffff6060" .. (info.channelWhy or "no channel") .. "|r")
        for _, ch in ipairs(info.channel and info.also or {}) do
            lines[#lines + 1] = "Also to " .. ch[1] .. ". " .. tostring(ch[2] or "")
        end
        if info.mateRecent then
            lines[#lines + 1] = "|cffffa000" .. (info.by or "A crew mate") .. " posted it " .. Age(info.at) .. ". The first click only warns.|r"
        end
        lines[#lines + 1] = ns.RaidGuest(ns.RaidPlan()) and "Posts the suggested ad once. Only saved crew can edit it."
            or "Posts once per click. Change the words on Raid groups."
        lines[#lines + 1] = "|cff999999The grey line by the button says when the ad was last posted, and by whom.|r"
        return lines
    end, nil, BIG)
    strip.post:SetPoint("TOPRIGHT", -8, -4)
    strip.turn = Label(strip)
    strip.turn:SetPoint("RIGHT", strip.post, "LEFT", -8, 0)   -- beside the button; DrawStrip puts it under it when that's too tight
    strip.turn:SetJustifyH("RIGHT")
end

local function DrawStrip(p, prog)
    local r = ns.RaidInfo(p.raid)
    local webNote = ns.WebPlanNote and ns.WebPlanNote()
    strip.raid:SetText(r.name .. " |cffaaaaaa(" .. r.size .. ")|r" .. (webNote and " |cff888888website|r" or ""))
    strip.when:SetText((p.start and ("Starts " .. ns.RaidTimeText(p.start)) or "No start time")
        .. ", led by " .. ns.RaidNameColored(prog.lead or p.by or "?"))
    local have = math.min(prog.inGroup, r.size)
    strip.count:SetText(have .. "/" .. r.size .. (prog.coming > 0 and ("  +" .. prog.coming) or ""))
    local w = 120
    strip.bar:SetWidth(math.max(1, w * have / r.size))
    strip.barComing:SetWidth(math.max(1, w * math.min(r.size, have + prog.coming) / r.size))
    local words = { tank = "tanks", heal = "healers", dps = "DPS" }
    for role, t in pairs(strip.roles) do
        local rr = prog.roles and prog.roles[role]
        if rr then
            local col = rr.have >= rr.want and "40ff40" or "ffa000"
            t:SetText("|cff" .. col .. rr.have .. "/" .. rr.want .. "|r " .. words[role])
        else
            t:SetText("")
        end
    end
    local info = ns.RaidAdInfo()
    -- When the ad was last posted and by whom (amber right after a crew mate did).
    if info and info.at then
        strip.turn:SetText(((info.mateRecent and "|cffffa000") or "|cff999999") .. "posted " .. Age(info.at) .. " by "
            .. ((info.by and IsMe(info.by)) and "you" or (ns.RaidNameColored(info.by or "?")
                .. ((info.mateRecent and "|cffffa000") or "|cff999999"))) .. "|r")
    else
        strip.turn:SetText("|cff999999not posted yet|r")
    end
    -- Beside Post ad when there's room, otherwise right under it, so it
    -- never runs into the role counters.
    local rolesEnd = 356 + 24
    for _, t in pairs(strip.roles) do rolesEnd = rolesEnd + (t:GetStringWidth() or 0) end
    if rolesEnd > (strip:GetWidth() or 0) - 126 then   -- big raid, narrow window: T, H and D
        rolesEnd = 356 + 24
        for role, t in pairs(strip.roles) do
            t:SetText(((t:GetText() or ""):gsub(" %a+$", " " .. ROLE_LETTER[role])))
            rolesEnd = rolesEnd + (t:GetStringWidth() or 0)
        end
    end
    strip.rolesHit:SetWidth(math.max(60, rolesEnd - 348))
    strip.turn:SetWidth(0)
    local tw = math.min(200, math.ceil(strip.turn:GetStringWidth() or 0) + 2)
    strip.turn:SetWidth(tw)
    strip.turn:ClearAllPoints()
    if rolesEnd + 10 + tw <= (strip:GetWidth() or 0) - 126 then
        strip.turn:SetPoint("RIGHT", strip.post, "LEFT", -8, 0)
    else
        strip.turn:SetPoint("TOPRIGHT", strip.post, "BOTTOMRIGHT", 0, -2)
    end
    local armed = strip.post.armed and GetTime() - strip.post.armed < 5
    strip.post:SetText(armed and "|cffffa000Post anyway?|r" or (info and info.mateRecent and "|cffffa000Post ad|r" or "Post ad"))
end

---------------------------------------------------------------------------
-- Whispers view
---------------------------------------------------------------------------
local function BuildTalk()
    local v = CreateFrame("Frame", nil, outer)
    talkView = v
    v.people = {}
    local listBg = v:CreateTexture(nil, "BACKGROUND")
    listBg:SetTexture("Interface\\Buttons\\WHITE8x8")
    listBg:SetVertexColor(1, 1, 1, 0.03)
    listBg:SetPoint("TOPLEFT", 0, 0)
    listBg:SetPoint("BOTTOMLEFT", 0, 0)
    v.listBg = listBg
    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsRaidPeopleScroll", v, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -52)
    scroll:SetPoint("BOTTOMLEFT", 0, 34)
    v.scroll, v.held, v.show = scroll, {}, "all"
    v.list = CreateFrame("Frame", nil, scroll)
    v.list:SetSize(1, 1)
    scroll:SetScrollChild(v.list)
    ns.Skin.Scroll(scroll)
    -- Start a conversation with anyone: type a name, press Enter.
    v.to = Edit(v, 202, 50)
    v.to:SetPoint("TOPLEFT", 10, -4)
    v.to.hint = v.to:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    v.to.hint:SetPoint("LEFT", 4, 0)
    v.to.hint:SetText("Whisper someone: First Last")
    v.to:HookScript("OnEditFocusGained", function(self) self.hint:Hide() end)
    v.to:HookScript("OnEditFocusLost", function(self) self.hint:SetShown((self:GetText() or "") == "") end)
    v.to:SetScript("OnEnterPressed", ns.Safe(function(self)
        local text = strtrim(self:GetText() or "")
        self:SetText("")
        self:ClearFocus()
        local name = text ~= "" and TypedName(text) or nil
        if not name then return end
        ns.GroupRaidOpenTalk(name)
        v.reply:SetFocus()
    end))
    Tip(v.to, { "Whisper someone", "Type a player's first and last name (the game needs both) and press Enter to open a conversation with them here. "
        .. "Nothing is sent until you type a message or click one of the message buttons." })
    v.empty = Label(v)
    v.empty:SetPoint("TOPLEFT", 8, -60)
    v.empty:SetWidth(182)
    if v.empty.SetWordWrap then v.empty:SetWordWrap(true) end
    v.empty:SetTextColor(0.6, 0.6, 0.6)
    v.filters = {}
    local fx = 5
    for _, f in ipairs({ { "all", "Everyone", 68, "Everyone you or your crew asked, and everyone who whispered you." },
        { "yes", "Coming", 82, "Only players who are coming or already in the raid." },
        { "wait", "Waiting", 60, "Only players with no answer yet: nobody wrote back, or nobody marked them Coming, Maybe or Can't." } }) do
        local b = Button(v, f[2], f[3], function() v.show, v.held = f[1], {} end, f[4])
        b:SetPoint("TOPLEFT", fx, -28)
        fx = fx + f[3] + 2
        v.filters[f[1]] = b
    end
    v.copy = Button(v, "Copy names", 130, function() ns.RaidCopyNames() end, { "Copy names",
        "Everyone who is coming or in the raid, as a list to paste into Discord or anywhere else. "
            .. "Gold means there are names you haven't copied yet." }, nil, BIG)
    v.copy:SetPoint("BOTTOMLEFT", 4, 4)
    v.archBtn = Button(v, "", 80, function() v.showArch, v.held = not v.showArch, {} end,
        "Players your crew archived (Alt-click). Click to show them; Alt-click one to bring it back.", nil, BIG)
    v.archBtn:SetPoint("LEFT", v.copy, "RIGHT", 4, 0)
    v.pick = Label(v, "GameFontDisable")

    -- Right: header, conversation, chips, reply.
    local right = CreateFrame("Frame", nil, v)
    v.right = right
    v.pick:SetPoint("CENTER", right)
    v.pick:SetText("Click someone on the left to read and reply.")
    v.title = Label(right, ns.Skin.HEAD)
    -- Role and class under the name: read from their whispers when they
    -- say, otherwise yours to pick.
    v.roleBtn = Button(right, "Role?", 64, function(self)
        local who = selected
        if not who then return end
        local options = {}
        for index, choice in ipairs({ { "Tank", "tank" }, { "Healer", "heal" }, { "DPS", "dps" } }) do
            options[index] = { choice[1], choice[2], choice[2] == self.role }
        end
        -- A second role they can also play (off-spec). Only on your screen.
        for _, choice in ipairs({ { "Also: Tank", "tank" }, { "Also: Healer", "heal" }, { "Also: DPS", "dps" } }) do
            if self.role and choice[2] ~= self.role then options[#options + 1] = { choice[1], "o:" .. choice[2], choice[2] == self.off } end
        end
        if self.off then options[#options + 1] = { "No second role", "o:", false } end
        ns.Skin.Choose(self, options, function(role)
            if selected ~= who or type(role) ~= "string" then return end
            local off = role:match("^o:(.*)$")
            if off then
                if ns.RaidInboxSet then ns.RaidInboxSet(who, nil, nil, off ~= "" and off or false) end
            else
                if ns.RaidInboxSet then ns.RaidInboxSet(who, nil, role) end
                if ns.RaidPlan() and ns.RaidSetRole then ns.RaidSetRole(who, role) end   -- on the plan: the crew sees it
            end
            Acted()
        end)
    end, { "Their role", "Tank, Healer or DPS. Read from their whisper when they say it; click to set or correct it. "
        .. "Once they're marked Coming or Maybe, your crew sees the role too.",
        "\"Also\" adds a second role they can play (off-spec), shown small after the first, like H/d. "
        .. "It's a note on your screen only: the raid counts them in their first role." })
    v.roleBtn:SetPoint("TOPLEFT", 0, -32)
    ns.Skin.ChoiceButton(v.roleBtn)
    v.classBtn = Button(right, "Class?", 92, function(self)
        local who = selected
        if not who then return end
        local options = {}
        for index, c in ipairs(ns.RAID_CLASSES or {}) do
            options[index] = { c.name, c.token, c.token == self.class }
        end
        ns.Skin.Choose(self, options, function(class)
            if selected ~= who then return end
            if ns.RaidInboxSet then ns.RaidInboxSet(who, class, nil) end
            Acted()
        end)
    end, { "Their class", "Known when they whisper you, post in chat or join your group. Click to set it yourself "
        .. "when it isn't. Only on your screen." })
    v.classBtn:SetPoint("LEFT", v.roleBtn, "RIGHT", 3, 0)
    ns.Skin.ChoiceButton(v.classBtn)
    v.armory = Button(right, "Armory", 62, function() ns.RaidPlayerLinks(selected) end, { "Armory and Warcraft Logs",
        "Links to their armory page and their logs. The game can't open a website, so copy the link into your browser." })
    v.armory:SetPoint("LEFT", v.classBtn, "RIGHT", 3, 0)
    v.pill = Label(right)
    v.invite = Button(right, "Invite", 64, function() Invite(selected) end, "Invite them to your group (one click, one invite).", nil, BIG)
    v.invite:SetPoint("TOPRIGHT", 0, -2)
    v.marks = {}
    local prev = v.invite
    for _, m in ipairs({ { "declined", "Can't" }, { "maybe", "Maybe" }, { "coming", "Coming" } }) do
        local b = Button(right, m[2], 62, function()
            if not ns.RaidPlan() then ns.Print("start a raid plan first.") return end
            ns.RaidMark(selected, m[1])
        end, "Mark them " .. m[2]:lower() .. " on the raid plan, for your whole crew.", nil, BIG)
        b:SetPoint("RIGHT", prev, "LEFT", -4, 0)
        prev = b
        v.marks[m[1]] = b
    end
    -- The name gets the rest of the top row; the line about this
    -- conversation sits under it, after Role and Class (placed in DrawTalk).
    v.title:SetPoint("LEFT", right, "TOPLEFT", 4, -15)
    v.title:SetPoint("RIGHT", prev, "LEFT", -6, 0)
    v.pillHit = CreateFrame("Frame", nil, right)
    v.pillHit:SetAllPoints(v.pill)
    v.pillHit:EnableMouse(true)
    Tip(v.pillHit, function() return v.pillTip end)

    local bg = right:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    bg:SetVertexColor(ns.Skin.Color("panel"))
    bg:SetPoint("TOPLEFT", 0, -56)
    bg:SetPoint("BOTTOMRIGHT", 0, 60)
    local smf = CreateFrame("ScrollingMessageFrame", nil, right)
    smf:SetPoint("TOPLEFT", bg, "TOPLEFT", 6, -4)
    smf:SetPoint("BOTTOMRIGHT", bg, "BOTTOMRIGHT", -6, 4)
    smf:SetFontObject(ChatFontNormal)
    smf:SetJustifyH("LEFT")
    smf:SetFading(false)
    smf:SetMaxLines(200)
    smf:EnableMouseWheel(true)
    smf:SetScript("OnMouseWheel", function(self, delta)
        if delta > 0 then self:ScrollUp() else self:ScrollDown() end
    end)
    if smf.SetIndentedWordWrap then smf:SetIndentedWordWrap(true) end
    smf:HookScript("OnSizeChanged", function() Changed() end)   -- short conversations are re-padded to the top
    v.smf = smf

    -- Crew message chips: click = whisper it now, Shift-click = edit first.
    v.chips = {}
    for i = 1, 6 do
        local c = Button(right, "", 90, function(self, mouse)
            -- The last button when they don't all fit: pick one of the rest.
            if self.more then
                local who, list, options = selected, self.more, {}
                if not who then return end
                for n, o in ipairs(list) do options[n] = { o.name, n } end
                ns.Skin.Choose(self, options, function(n)
                    local o = list[n]
                    if selected ~= who or not o then return end
                    v.reply:SetText(o.fill and ns.GroupFillText and ns.GroupFillText(o.text, who) or o.text)
                    v.reply:SetFocus()
                end)
                return
            end
            local m = self.msg
            if not m or not selected then return end
            if mouse == "RightButton" then
                -- Change the wording: raid messages on Raid groups, crew messages right here.
                if m.kind then
                    EditShared(m.kind)
                else
                    v.editor.name:SetText(m.name or "")
                    v.editor.text:SetText(m.text or "")
                    if v.grp then v.grp:Hide() end
                    v.editor:Show()
                    v.editor.text:SetFocus()
                end
                return
            end
            local text = m.fill and ns.GroupFillText and ns.GroupFillText(m.text, selected) or m.text
            if IsShiftKeyDown and IsShiftKeyDown() then
                v.reply:SetText(text)
                v.reply:SetFocus()
                return
            end
            Whisper(selected, text, m.kind)
        end, function(self)
            if self.more then
                return { "More messages", "The ones that don't fit in this row. Pick one to put it in the box below: "
                    .. "nothing is sent until you click Send. A wider window shows more buttons." }
            end
            return self.msg and { self.msg.name, "\"" .. self.msg.text .. "\"", (self.msg.by or "?")
                .. ". Click: whisper it to " .. (selected or "them") .. " now. Shift-click: put it in the box to edit first. "
                .. "Right-click: change the wording." } or nil
        end, true, BIG)
        local fs = c:GetFontString()
        if fs then   -- a long name is cut at the button's edge
            fs:SetWidth(82)
            if fs.SetWordWrap then fs:SetWordWrap(false) end
        end
        c:SetPoint("BOTTOMLEFT", (i - 1) * 94, 30)
        c:Hide()
        v.chips[i] = c
    end
    v.edit = Button(right, "Messages...", 84, function()
        v.editor:SetShown(not v.editor:IsShown())
        if v.editor:IsShown() and v.grp then v.grp:Hide() end
        if ns.CrewMsgsFetch then ns.CrewMsgsFetch() end
    end, { "Crew messages", "Add or change the copy-pastes your whole crew shares (raid rules, where to meet...)." })
    v.edit:SetPoint("BOTTOMRIGHT", 0, 30)
    v.edit:SetHeight(BIG)

    v.reply = Edit(right, 100, 240)
    v.reply:SetPoint("BOTTOMLEFT", 6, 2)
    v.reply:SetPoint("BOTTOMRIGHT", -70, 2)
    v.reply:SetScript("OnEnterPressed", ns.Safe(function(self)
        if selected and Whisper(selected, self:GetText()) then self:SetText("") end
        self:ClearFocus()
        Acted()
    end))
    Tip(v.reply, "Press Enter to whisper them (from you). The line under their name says whether your crew reads this "
        .. "conversation. A [TEST] player replies only on your screen.")
    v.send = Button(right, "Send", 62, function()
        if selected and Whisper(selected, v.reply:GetText()) then v.reply:SetText("") end
    end, "Whisper this to them now. A [TEST] player replies locally.", nil, BIG)
    v.send:SetPoint("BOTTOMRIGHT", 0, 0)

    -- Crew message editor (name + text, Send to crew).
    local ed = CreateFrame("Frame", nil, right)
    ed:SetPoint("BOTTOMLEFT", 0, 58)
    ed:SetPoint("BOTTOMRIGHT", 0, 58)
    ed:SetHeight(76)
    ed:SetFrameLevel(right:GetFrameLevel() + 5)
    ns.Skin.DarkBg(ed)
    ed:EnableMouse(true)
    ed.hint = Label(ed)
    ed.hint:SetPoint("TOPLEFT", 6, -4)
    ed.hint:SetPoint("TOPRIGHT", -6, -4)
    ed.hint:SetText("Crew message: a short name, then the words. Empty words delete it.")
    ed.hint:SetTextColor(0.7, 0.7, 0.7)
    ed.name = Edit(ed, 110, 24)
    ed.name:SetPoint("TOPLEFT", 8, -20)
    ed.name:SetScript("OnTextChanged", function(self, user)
        if not user or not ns.CrewMsgs then return end
        local n = strtrim(self:GetText() or ""):lower()
        for _, m in ipairs(ns.CrewMsgs()) do
            if m.name:lower() == n then ed.text:SetText(m.text) end
        end
    end)
    ed.text = Edit(ed, 100, 150)
    ed.text:SetPoint("LEFT", ed.name, "RIGHT", 8, 0)
    ed.text:SetPoint("RIGHT", ed, "RIGHT", -8, 0)
    Tip(ed.name, { "Name", "What the button says. A name that's already used loads its words, so you can change them." })
    Tip(ed.text, { "Words", "What the button whispers. Leave it empty and click Send to crew to delete the message for everyone." })
    ed.share = Button(ed, "Send to crew", 100, function()
        local ok, why = ns.CrewMsgShare(ed.name:GetText(), ed.text:GetText())
        if ok then ed:Hide() else ns.Print(why) end
    end, "Save it and send it to every connected crew mate. Nothing is whispered to any player.")
    ed.share:SetPoint("BOTTOMRIGHT", -8, 6)
    ed.close = Button(ed, "Close", 60, function() ed:Hide() end, "Close without sending.")
    ed.close:SetPoint("RIGHT", ed.share, "LEFT", -4, 0)
    ed:Hide()
    v.editor = ed

    -- Add their group: the player you're talking to speaks for several.
    -- One click adds one player as Coming, with role and class, linked to
    -- them as "came together". Nothing is whispered and nobody is invited.
    do
        local grp = CreateFrame("Frame", nil, right)
        grp:SetPoint("BOTTOMLEFT", 0, 58)
        grp:SetPoint("BOTTOMRIGHT", 0, 58)
        grp:SetHeight(76)
        grp:SetFrameLevel(right:GetFrameLevel() + 5)
        ns.Skin.DarkBg(grp)
        grp:EnableMouse(true)
        grp.added = {}
        grp.hint = Label(grp)
        grp.hint:SetPoint("TOPLEFT", 6, -4)
        grp.hint:SetPoint("RIGHT", -6, 0)
        grp.hint:SetTextColor(0.7, 0.7, 0.7)
        grp.name = Edit(grp, 170, 50)
        grp.name:SetPoint("TOPLEFT", 8, -20)
        grp.name.hint = grp.name:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        grp.name.hint:SetPoint("LEFT", 4, 0)
        grp.name.hint:SetText("First Last")
        grp.name:HookScript("OnEditFocusGained", function(self) self.hint:Hide() end)
        grp.name:HookScript("OnEditFocusLost", function(self) self.hint:SetShown((self:GetText() or "") == "") end)
        Tip(grp.name, { "Their name", "Type the player's name, first and last if you know it (invites and whispers need both). "
            .. "Enter adds them." })
        grp.roleBtn = Button(grp, "Role?", 76, function(self)
            local options = {}
            for index, choice in ipairs({ { "Tank", "tank" }, { "Healer", "heal" }, { "DPS", "dps" } }) do
                options[index] = { choice[1], choice[2], choice[2] == self.role }
            end
            ns.Skin.Choose(self, options, function(role)
                self.role = role
                self:SetText(({ tank = "Tank", heal = "Healer", dps = "DPS" })[role] or "Role?")
            end)
        end, "The role this player comes as. It goes on the raid plan with them, for your whole crew.")
        grp.roleBtn:SetPoint("LEFT", grp.name, "RIGHT", 6, 0)
        ns.Skin.ChoiceButton(grp.roleBtn)
        grp.classBtn = Button(grp, "Class?", 96, function(self)
            local options = {}
            for index, c in ipairs(ns.RAID_CLASSES or {}) do
                options[index] = { c.name, c.token, c.token == self.class }
            end
            ns.Skin.Choose(self, options, function(class)
                self.class = class
                for _, c in ipairs(ns.RAID_CLASSES or {}) do
                    if c.token == class then self:SetText(c.name) end
                end
            end)
        end, "This player's class. Kept on your screen (the game fills it in for everyone once they join the raid).")
        grp.classBtn:SetPoint("LEFT", grp.roleBtn, "RIGHT", 3, 0)
        ns.Skin.ChoiceButton(grp.classBtn)
        local function AddOne()
            local who = selected
            if not who then return end
            if not ns.RaidPlan() then ns.Print("start a raid plan first.") return end
            local typed = strtrim(grp.name:GetText() or "")
            local first = typed:match("^[^%s%-]+")
            if not first or #first > 24 or typed:find("[,;|]") then ns.Print("type the player's name first.") return end
            if IsMe(first) then ns.Print("that's you.") return end
            if ns.IsTestPlayer and (ns.IsTestPlayer(first) or ns.IsTestPlayer(who)) then
                ns.Print("test players can't be mixed with real ones.")
                return
            end
            if Key(first) == Key(who) then ns.Print("that's the player you're talking to: use Coming at the top for them.") return end
            local role, class = grp.roleBtn.role, grp.classBtn.class
            -- Class and role first, so a class that can only be DPS gets its role on the plan.
            if ns.RaidInboxSet then ns.RaidInboxSet(first, class, role) end
            if not ns.RaidMark(first, "coming", role) then ns.Print("couldn't add " .. first .. ": check the name.") return end
            -- "First Last": whispers and invites need both names, also after a /reload.
            local last = typed:match("^[^%s%-]+[%s%-]+([^%s%-]+)")
            if last then
                local full = Pretty(first) .. " " .. last
                if ns.API.NoteName then ns.API.NoteName(full) end
                if ns.RaidNoteFull then ns.RaidNoteFull(full) end
            end
            do
                -- The link needs both ends on the roster.
                if ns.RaidOnRoster and not ns.RaidOnRoster(who) then ns.RaidMark(who, "coming") end
                if ns.RaidLink then ns.RaidLink(who, first) end
            end
            if grp.forWho ~= Key(who) then grp.forWho, grp.added = Key(who), {} end
            grp.added[#grp.added + 1] = Pretty(first) .. (role and (" " .. ROLE_LETTER[role]) or "")
            grp.done:SetText("|cff40ff40Added as Coming:|r " .. table.concat(grp.added, ", "))
            grp.name:SetText("")
            grp.roleBtn.role, grp.classBtn.class = nil, nil
            grp.roleBtn:SetText("Role?")
            grp.classBtn:SetText("Class?")
            grp.name:SetFocus()
        end
        grp.name:SetScript("OnEnterPressed", ns.Safe(function() AddOne() Acted() end))
        grp.name:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
        grp.add = Button(grp, "Add", 60, AddOne, { "Add this player",
            "Marks them Coming on the raid plan with that role, for your whole crew, and notes they came with the player "
                .. "you're talking to (who is marked Coming too, if not on the plan yet). One click, one player. Nothing is whispered and nobody is invited." })
        grp.add:SetPoint("LEFT", grp.classBtn, "RIGHT", 6, 0)
        grp.close = Button(grp, "Close", 60, function() grp:Hide() end, "Close this. Everyone you added stays on the plan (right-click them on Raid groups to take one off).")
        grp.close:SetPoint("BOTTOMRIGHT", -8, 6)
        grp.done = Label(grp)
        grp.done:SetPoint("BOTTOMLEFT", 8, 10)
        grp.done:SetPoint("RIGHT", grp.close, "LEFT", -8, 0)
        grp:Hide()
        v.grp = grp
        v.grpBtn = Button(right, "Add their group", 112, function()
            if not grp:IsShown() and not ns.RaidPlan() then ns.Print("start a raid plan first.") return end
            grp:SetShown(not grp:IsShown())
            if grp:IsShown() then
                ed:Hide()
                grp.name:SetFocus()
            end
        end, { "Add their group", "When the player you're talking to speaks for several: add each one by name, with role and class. "
            .. "They go on the raid plan as Coming, noted as coming together. Nothing is whispered and nobody is invited." })
        v.grpBtn:SetPoint("RIGHT", v.edit, "LEFT", -4, 0)
        v.grpBtn:SetHeight(BIG)
    end
end

local function SelectTalk(name)
    if talkView and Key(name) ~= Key(selected) then
        local box = talkView.reply
        local old, new = Key(selected), Key(name)
        if old then drafts[old] = box:GetText() ~= "" and box:GetText() or nil end
        box:ClearFocus()
        box:SetText(drafts[new] or "")
        if new then drafts[new] = nil end
    end
    selected = name
end

-- People: everyone with a shared conversation or a crew contact, newest first.
local function People()
    local seen, out = {}, {}
    local function add(name, at, by, status)
        local k = Key(name)
        if not k then return end
        local e = seen[k]
        if not e then
            e = { name = Pretty(name), at = at or 0, by = by, status = status }
            seen[k] = e
            out[#out + 1] = e
        elseif (at or 0) > e.at then
            e.at, e.by = at, by or e.by
            e.status = status or e.status
        end
    end
    for _, t in pairs(ns.RaidTestChats or {}) do add(t.name, t.at, "You", t.status) end
    -- Your own inbox: whispers about the raid, crew or no crew.
    for _, t in ipairs(ns.RaidInboxList and ns.RaidInboxList() or {}) do
        add(t.name, t.at)
        local e = seen[Key(t.name) or ""]
        if e then e.new = t.new end
    end
    for _, t in ipairs(ns.CrewTalkList and ns.CrewTalkList() or {}) do add(t.name, t.at, t.by) end
    for _, c in ipairs(ns.CrewList and ns.CrewList() or {}) do add(c.name, c.at, c.mine and "You" or c.by, c.status) end
    table.sort(out, function(a, b) return a.at > b.at end)
    return out
end

local PERSON_H = 41

-- The newest line with this player, yours or a crew mate's: text, "i"/"o", time.
local function LastLine(name)
    local best
    local test = ns.RaidTestChats and ns.RaidTestChats[Key(name)]
    for _, lines in ipairs({ ns.RaidInboxLines and ns.RaidInboxLines(name) or {}, ns.CrewTalk and ns.CrewTalk(name) or {},
        test and test.lines or {} }) do
        local l = lines[#lines]
        if l and (not best or l.at >= best.at) then best = l end
    end
    if not best then return nil end
    return (best.text or ""):gsub("|", "||"), best.dir, best.at
end

-- What they said, for the right side of their row: word, colour, and which
-- filter they're under ("yes", "no" or "wait"). Marks on the plan come first.
local function Answer(p, mark, dir)
    if mark and STATUS_WORD[mark.status] then
        local st = mark.status
        return STATUS_WORD[st], STATUS_COLOR[st], (st == "coming" or st == "ingroup") and "yes" or "no"
    end
    -- With a plan on, only the plan says who's coming: someone taken off it
    -- (or who left the raid) isn't, whatever they once answered.
    if not (ns.RaidPlan and ns.RaidPlan()) then
        if ns.API.InGroupWith(p.name) then return STATUS_WORD.ingroup, STATUS_COLOR.ingroup, "yes" end
        if p.status == "said yes" then return "Coming", STATUS_COLOR.coming, "yes" end
    end
    if p.status == "said no" then return "Can't", STATUS_COLOR.declined, "no" end
    if p.status == "invited" then return "Invited", STATUS_COLOR.coming, "wait" end
    if dir == "i" or p.status == "answered" or p.status == "said yes" or p.status == "joined" then
        return (p.by or p.status) and "Wrote back" or "Whispered you", "66ccff", "wait"
    end
    return p.fresh and "" or "No answer", "999999", "wait"
end

local function PersonRow(i)
    local v = talkView
    local b = CreateFrame("Button", nil, v.list)
    b:SetHeight(PERSON_H - 1)
    b:SetPoint("TOPLEFT", 2, -2 - (i - 1) * PERSON_H)
    b:SetPoint("RIGHT", v.list, "RIGHT", -2, 0)
    if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    b.bg:SetAllPoints()
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.name = Label(b, "GameFontHighlight")
    b.name:SetPoint("TOPLEFT", 4, -5)
    b.answer = Label(b)
    b.answer:SetPoint("TOPRIGHT", -4, -6)
    b.answer:SetJustifyH("RIGHT")
    b.name:SetPoint("RIGHT", b.answer, "LEFT", -4, 0)
    b.sub = Label(b)
    b.sub:SetPoint("BOTTOMLEFT", 4, 5)
    b.asked = Label(b)
    b.asked:SetPoint("BOTTOMRIGHT", -4, 5)
    b.asked:SetJustifyH("RIGHT")
    b.sub:SetPoint("RIGHT", b.asked, "LEFT", -6, 0)
    b:SetScript("OnClick", ns.Safe(function(self, mouse)
        if not self.who then return end
        if mouse == "RightButton" then OpenMenu(self.who, self) return end
        if IsAltKeyDown and IsAltKeyDown() then
            Archive(self.who)
        elseif IsControlKeyDown and IsControlKeyDown() then
            Invite(self.who)
        else
            SelectTalk(self.who)
            if ns.CrewTalkFetch then ns.CrewTalkFetch(self.who) end
        end
        Acted()
    end))
    Tip(b, function(self)
        if not self.who then return nil end
        local lines = { ns.RaidNameColored(self.who) }
        for _, l in ipairs(ns.CrewLines and ns.CrewLines(self.who) or {}) do lines[#lines + 1] = l end
        if self.last then lines[#lines + 1] = "Last: \"" .. self.last .. "\"" end
        lines[#lines + 1] = "|cff999999Click: open. Ctrl-click: invite. Alt-click: archive. Right-click for more.|r"
        return lines
    end)
    v.people[i] = b
    return b
end

local function TalkHover()
    return view == "talk" and talkView.scroll:IsVisible() and talkView.scroll:IsMouseOver() and true or false
end

---------------------------------------------------------------------------
-- Copy names: everyone coming, selected in a box to copy with Ctrl+C (an
-- addon can't put text on the clipboard itself).
---------------------------------------------------------------------------
do
    local box
    local KEEP_NAMES = 12 * 3600   -- with no raid plan, a copied name is new again after this

    -- The names copied for this raid plan: key -> when. A new plan starts empty.
    local function Copied()
        local st = ns.CrewStore and ns.CrewStore()
        if type(st) ~= "table" then return {} end
        local p = ns.RaidPlan and ns.RaidPlan()
        local id = p and tostring(p.id) or "none"
        local c = st.copied
        if type(c) ~= "table" or c.id ~= id or type(c.names) ~= "table" then
            c = { id = id, names = {} }
            st.copied = c
        end
        if not p then
            for k, at in pairs(c.names) do
                if type(at) ~= "number" or time() - at > KEEP_NAMES then c.names[k] = nil end
            end
        end
        return c.names
    end

    -- Everyone coming or in the raid (not you, not archived), by name, and
    -- how many of them you haven't copied yet.
    function ns.RaidNamesToCopy()
        local out, fresh, copied, seen = {}, 0, Copied(), {}
        local function add(name, role, class)
            local k = Key(name)
            if not k or seen[k] or IsMe(name) or (ns.RaidArchived and ns.RaidArchived(name)) then return end
            seen[k] = true
            local new = not copied[k]
            if new then fresh = fresh + 1 end
            out[#out + 1] = { key = k, name = ns.RaidFullName(name), new = new,
                role = role or (ns.RaidInboxRole and (ns.RaidInboxRole(name))) or nil, class = class or ns.RaidClassOf(name) }
        end
        if ns.RaidPlan and ns.RaidPlan() then
            for _, e in ipairs(ns.RaidRoster()) do
                if e.status == "coming" or e.status == "ingroup" then add(e.name, e.role, e.class) end
            end
        else
            for _, p in ipairs(People()) do
                if p.status == "said yes" or ns.API.InGroupWith(p.name) then add(p.name) end
            end
        end
        table.sort(out, function(a, b) return a.name < b.name end)
        return out, fresh
    end

    local function Fill()
        local list, fresh = ns.RaidNamesToCopy()
        if box.newOnly and fresh == 0 then box.newOnly = false end
        local lines, keys = {}, {}
        for _, e in ipairs(list) do
            if e.new or not box.newOnly then
                local extra = {}
                if box.detail then
                    if e.role then extra[1] = ({ tank = "Tank", heal = "Healer", dps = "DPS" })[e.role] end
                    for _, c in ipairs(ns.RAID_CLASSES or {}) do
                        if c.token == e.class then extra[#extra + 1] = c.name end
                    end
                end
                lines[#lines + 1] = e.name .. (#extra > 0 and (" - " .. table.concat(extra, " ")) or "")
                keys[#keys + 1] = e.key
            end
        end
        box.keys, box.text = keys, table.concat(lines, "\n")
        box.onlyNew:SetText("New (" .. fresh .. ")")
        box.onlyNew:SetEnabled(fresh > 0)
        box.everyone:SetText("Everyone (" .. #list .. ")")
        ns.Skin.SetSelected(box.onlyNew, box.newOnly)
        ns.Skin.SetSelected(box.everyone, not box.newOnly)
        ns.Skin.SetSelected(box.plain, not box.detail)
        ns.Skin.SetSelected(box.full, box.detail)
        box.done:SetEnabled(#keys > 0)
        box.hint:SetText(#keys > 0 and "Already selected. Press Ctrl+C, then paste it where you want."
            or "Nobody is coming yet. Mark someone Coming first.")
        box.edit:SetText(box.text)
        box.edit:SetFocus()
        box.edit:HighlightText()
    end

    local function BuildBox()
        box = CreateFrame("Frame", "PoogeyToolsCopyNames", UIParent)
        box:SetSize(340, 380)
        box:SetFrameStrata("FULLSCREEN_DIALOG")   -- the main window is DIALOG: this goes over it
        box:SetClampedToScreen(true)
        box:EnableMouse(true)
        local solid = box:CreateTexture(nil, "BACKGROUND")
        solid:SetTexture("Interface\\Buttons\\WHITE8x8")
        solid:SetVertexColor(ns.Skin.Color("control"))
        solid:SetAllPoints()
        local edge = box:CreateTexture(nil, "BACKGROUND", nil, -8)
        edge:SetTexture("Interface\\Buttons\\WHITE8x8")
        edge:SetVertexColor(ns.Skin.Color("popEdge"))
        edge:SetPoint("TOPLEFT", -1, 1)
        edge:SetPoint("BOTTOMRIGHT", 1, -1)
        box.title = Label(box, ns.Skin.HEAD)
        box.title:SetPoint("TOPLEFT", 12, -10)
        box.title:SetText("Copy names")
        box.hint = Label(box)
        box.hint:SetPoint("TOPLEFT", 12, -28)
        box.hint:SetPoint("RIGHT", -12, 0)
        box.onlyNew = Button(box, "New", 100, function() box.newOnly = true Fill() end, "Only the names you haven't copied yet for this raid.")
        box.onlyNew:SetPoint("TOPLEFT", 12, -48)
        box.everyone = Button(box, "Everyone", 110, function() box.newOnly = false Fill() end, "Everyone who is coming or in the raid.")
        box.everyone:SetPoint("LEFT", box.onlyNew, "RIGHT", 4, 0)
        box.plain = Button(box, "Names only", 100, function() box.detail = false Fill() end, "One name on each line.")
        box.plain:SetPoint("TOPLEFT", 12, -72)
        box.full = Button(box, "With role and class", 140, function() box.detail = true Fill() end,
            "Adds their role and class after the name, when the addon knows them.")
        box.full:SetPoint("LEFT", box.plain, "RIGHT", 4, 0)
        local scroll = CreateFrame("ScrollFrame", "PoogeyToolsCopyNamesScroll", box, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 14, -100)
        scroll:SetPoint("BOTTOMRIGHT", -32, 44)
        ns.Skin.Scroll(scroll)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetFontObject(ChatFontNormal)
        edit:SetWidth(290)
        edit:SetScript("OnEscapePressed", function() box:Hide() end)
        edit:SetScript("OnTextChanged", function(self, user)   -- a stray key must not change the list
            if user then
                self:SetText(box.text or "")
                self:HighlightText()
            end
        end)
        edit:SetScript("OnMouseUp", function(self) self:HighlightText() end)
        scroll:SetScrollChild(edit)
        box.edit = edit
        box.done = Button(box, "Done, copied", 120, function()
            local copied = Copied()
            for _, k in ipairs(box.keys or {}) do copied[k] = time() end
            box:Hide()
        end, "Closes this and remembers these names as copied, so next time New shows only who said yes since.", nil, BIG)
        box.done:SetPoint("BOTTOMRIGHT", -10, 10)
        box.close = Button(box, "Close", 70, function() box:Hide() end, "Close without marking anyone as copied.", nil, BIG)
        box.close:SetPoint("RIGHT", box.done, "LEFT", -4, 0)
        box:Hide()
        if UISpecialFrames then table.insert(UISpecialFrames, "PoogeyToolsCopyNames") end
    end

    function ns.RaidCopyNames()
        if not box then BuildBox() end
        if box:IsShown() then box:Hide() return end
        box:ClearAllPoints()
        box:SetPoint("CENTER", outer or UIParent, "CENTER")
        box.newOnly = true
        box:Show()
        if box.Raise then box:Raise() end
        Fill()
    end

    function ns.RaidCopyNamesHide() if box then box:Hide() end end
end

---------------------------------------------------------------------------
-- A player's armory and Warcraft Logs pages, as links to copy (an addon
-- can't open a browser). Both sites go by region and first and last name;
-- Warcraft Logs by ruleset too.
---------------------------------------------------------------------------
do
    local box

    -- "First", "Last" or nil. The last name in the name itself wins, then
    -- the one the raid screens show for them (so the link is for who you
    -- see), then your group's, then a post's.
    local function FullName(name)
        local function split(n)
            if type(n) ~= "string" then return nil end
            return n:match("^([^%-%s|]+)[%-%s]+([^%-%s|]+)$")
        end
        local first, last = split(name)
        if first then return first, last end
        first, last = split(ns.RaidFullName(name))
        if first then return first, last end
        local k, found, count = Key(name), nil, 0
        for _, m in ipairs(ns.API.GroupMembers()) do
            if Key(m.name) == k then found, count = m.name, count + 1 end
        end
        if count == 1 then
            first, last = split(found)
            if first then return first, last end
        end
        return split(ns.API.WhisperName(name))
    end

    -- Lua's lower() leaves accented capitals (two bytes each) alone.
    local function Lower(text)
        return (text:lower():gsub("\195([\128-\158])", function(c)
            return c ~= "\151" and "\195" .. string.char(c:byte() + 32) or nil
        end))
    end
    local function Encode(text)
        return (text:gsub("[^A-Za-z0-9_.~-]", function(c) return string.format("%%%02X", c:byte()) end))
    end

    local function LinkRow(y, title, tip)
        local label = Label(box)
        label:SetPoint("TOPLEFT", 14, y)
        label:SetText(title)
        local e = Edit(box, 100, 500)
        e:SetPoint("TOPLEFT", 18, y - 16)
        e:SetPoint("RIGHT", -14, 0)
        e:SetScript("OnEscapePressed", function() box:Hide() end)
        e:SetScript("OnTextChanged", function(self, user)   -- a stray key must not change the link
            if user then
                self:SetText(self.shown or "")
                self:HighlightText()
            end
        end)
        e:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        e:SetScript("OnEditFocusLost", function(self) self:HighlightText(0, 0) end)
        e:SetScript("OnMouseUp", function(self) self:HighlightText() end)
        e:SetScript("OnTabPressed", function(self)
            local other = self == box.armory and box.logs or box.armory
            if other.link then other:SetFocus() end
        end)
        Tip(e, tip)
        return e
    end

    local function BuildLinks()
        box = CreateFrame("Frame", "PoogeyToolsPlayerLinks", UIParent)
        box:SetSize(480, 196)
        box:SetFrameStrata("FULLSCREEN_DIALOG")   -- over the main window, which is DIALOG
        box:SetClampedToScreen(true)
        box:EnableMouse(true)
        local solid = box:CreateTexture(nil, "BACKGROUND")
        solid:SetTexture("Interface\\Buttons\\WHITE8x8")
        solid:SetVertexColor(ns.Skin.Color("control"))
        solid:SetAllPoints()
        local edge = box:CreateTexture(nil, "BACKGROUND", nil, -8)
        edge:SetTexture("Interface\\Buttons\\WHITE8x8")
        edge:SetVertexColor(ns.Skin.Color("popEdge"))
        edge:SetPoint("TOPLEFT", -1, 1)
        edge:SetPoint("BOTTOMRIGHT", 1, -1)
        box.title = Label(box, ns.Skin.HEAD)
        box.title:SetPoint("TOPLEFT", 14, -10)
        box.title:SetPoint("RIGHT", -14, 0)
        box.hint = Label(box)
        box.hint:SetPoint("TOPLEFT", 14, -30)
        box.hint:SetPoint("RIGHT", -14, 0)
        box.hint:SetText("Press Ctrl+C, then paste it into your browser. Click a link to select it.")
        box.armory = LinkRow(-54, "Armory", "Their page on Blizzard's armory. Click to select it, then press Ctrl+C.")
        box.logs = LinkRow(-100, "Warcraft Logs", "Their page on Warcraft Logs. Click to select it, then press Ctrl+C.")
        box.foot = Label(box)
        box.foot:SetPoint("BOTTOMLEFT", 14, 16)
        box.foot:SetTextColor(0.6, 0.6, 0.6)
        box.foot:SetText("No page? Check the last name, or they may not have one yet.")
        box.close = Button(box, "Close", 70, function() box:Hide() end, "Close this.", nil, BIG)
        box.close:SetPoint("BOTTOMRIGHT", -10, 10)
        box:Hide()
        if UISpecialFrames then table.insert(UISpecialFrames, "PoogeyToolsPlayerLinks") end
    end

    -- name: as whole as the caller has it ("First-Last" beats "First").
    function ns.RaidPlayerLinks(name)
        if not name or (ns.IsTestPlayer and ns.IsTestPlayer(name)) then return end
        local first, last = FullName(name)
        if not first then
            ns.Print("the armory needs " .. Pretty(name) .. "'s last name too. Type both names in the \"Whisper someone\" box on Whispers, "
                .. "press Enter, then click Armory. Nothing is sent.")
            return
        end
        local region, ruleset = ns.API.Region(), ns.API.Ruleset()
        if not region then
            ns.Print("the game doesn't say which region you play in, so there's no link to give.")
            return
        end
        if not box then BuildLinks() end
        box.title:SetText("Links for " .. ns.ClassColored(first .. " " .. last, ns.RaidClassOf(name)))
        box.armory.link = "https://worldofwarcraft.blizzard.com/forever/" .. region .. "/armory/character/"
            .. Encode(Lower(first)) .. "-" .. Encode(Lower(last))
        box.logs.link = ruleset and ("https://forever.warcraftlogs.com/character/" .. region .. "/" .. ruleset .. "/"
            .. Encode(first .. " " .. last)) or nil
        box.armory.shown = box.armory.link
        box.logs.shown = box.logs.link or "No link: the game didn't say which ruleset you play on."
        box.armory:SetText(box.armory.shown)
        box.logs:SetText(box.logs.shown)
        box.armory:SetCursorPosition(0)
        box.logs:SetCursorPosition(0)
        if not box:IsShown() then
            box:ClearAllPoints()
            box:SetPoint("CENTER", outer or UIParent, "CENTER")
            box:Show()
        end
        if box.Raise then box:Raise() end
        box.armory:SetFocus()
        box.armory:HighlightText()
    end

    function ns.RaidPlayerLinksHide() if box then box:Hide() end end
end

local function DrawTalk()
    local v = talkView
    -- Looking at a conversation reads it (the tab's count follows on the next tick).
    if selected and ns.RaidInboxSeen and ns.RaidInboxSeen(selected) then Changed() end
    -- A wider list when there's room: the last words fit beside who asked.
    local listW = (v:GetWidth() or 0) >= 700 and 300 or 220
    if v.listW ~= listW then
        v.listW = listW
        v.listBg:SetWidth(listW)
        v.scroll:SetWidth(listW - 24)
        v.list:SetWidth(listW - 24)
        v.to:SetWidth(listW - 18)
        v.empty:SetWidth(listW - 38)
        v.right:ClearAllPoints()
        v.right:SetPoint("TOPLEFT", listW + 6, 0)
        v.right:SetPoint("BOTTOMRIGHT", -4, 0)
    end
    local all = People()
    local roster = ns.RaidRoster and ns.RaidRoster() or {}
    local markOf = {}
    for _, e in ipairs(roster) do markOf[Key(e.name) or ""] = e end
    -- On the plan with no whispers here: still on the list. Raid members you
    -- never whispered only show under Coming, or a full raid buries the rest.
    local talked = {}
    for _, p in ipairs(all) do talked[Key(p.name)] = true end
    for _, e in ipairs(roster) do
        if not talked[Key(e.name) or ""] and not e.me and not IsMe(e.name) and (e.status ~= "ingroup" or v.show == "yes") then
            all[#all + 1] = { name = e.name, at = e.at, by = e.by }
        end
    end
    local list, arch = {}, 0
    local found = false
    for _, p in ipairs(all) do
        local a = ns.RaidArchived and ns.RaidArchived(p.name)
        if a then arch = arch + 1 end
        local open = selected and Key(p.name) == Key(selected)
        p.last, p.dir = LastLine(p.name)
        p.word, p.color, p.kind = Answer(p, markOf[Key(p.name)], p.dir)
        -- The conversation you have open is always in the list, archived or not.
        if open or ((not a or v.showArch) and (v.show == "all" or v.show == p.kind)) then list[#list + 1] = p end
        if open then found = true end
    end
    -- A conversation you just opened by name has no lines yet: show it on top.
    if selected and not found then table.insert(list, 1, { name = selected, at = nil, fresh = true }) end
    local roleBy = {}
    for _, e in ipairs(roster) do
        if e.role and Key(e.name) then roleBy[Key(e.name)] = e.role end
    end
    local function RoleFor(name)
        return roleBy[Key(name) or ""] or (ns.RaidInboxRole and (ns.RaidInboxRole(name))) or nil
    end
    -- "H" or, with a second role, "H/d" (the second small and grey).
    local function RoleText(name)
        local role = RoleFor(name)
        if not role then return nil end
        local off = ns.RaidInboxOff and ns.RaidInboxOff(name)
        if off == role then off = nil end
        return ROLE_LETTER[role] .. (off and ("|cff999999/" .. ({ tank = "t", heal = "h", dps = "d" })[off] .. "|r") or ""), role, off
    end
    -- Rows stay put while the mouse is over them (Group.lua's ns.HoldOrder).
    list = ns.HoldOrder(v.held, list, function(p) return Key(p.name) end, TalkHover())
    local n = #list
    v.list:SetHeight(math.max(1, n * PERSON_H + 2))
    for i = 1, n do
        local b = v.people[i] or PersonRow(i)
        local p = list[i]
        b:SetShown(p and true or false)
        b.who = p and p.name or nil
        if p then
            local new = tonumber(p.new) or 0
            local prole = RoleText(p.name)
            if p.fresh then p.word, p.color = Answer(p, markOf[Key(p.name)]) end
            b.name:SetText(ns.RaidNameColored(p.name) .. (prole and (" " .. prole) or ""))
            b.answer:SetText("|cff" .. p.color .. p.word .. "|r")
            b.last = p.last
            local archived = ns.RaidArchived and ns.RaidArchived(p.name)
            local fromYou = p.dir == "o" and "" or "|cffffffff"
            b.sub:SetText(p.fresh and "|cff999999nothing sent yet|r" or ((new > 0 and ("|cff40ff40" .. new .. " new|r ") or "")
                .. (archived and "|cff999999archived|r " or "")
                .. (p.last and (fromYou ~= "" and (fromYou .. p.last .. "|r") or ("|cff999999" .. p.last .. "|r")) or "")))
            b.asked:SetText(p.fresh and "" or ("|cff999999" .. (p.by or "") .. (p.by and p.at and ", " or "") .. Age(p.at) .. "|r"))
            if selected and Key(selected) == Key(p.name) then
                b.bg:SetVertexColor(1, 1, 1, 0.18)
            else
                b.bg:SetVertexColor(1, 1, 1, i % 2 == 0 and 0.06 or 0)
            end
        end
    end
    for i = n + 1, #v.people do v.people[i]:Hide() v.people[i].who = nil end
    for k, b in pairs(v.filters) do ns.Skin.SetSelected(b, v.show == k) end
    local names, fresh = ns.RaidNamesToCopy()
    v.filters.yes:SetText("Coming (" .. #names .. ")")
    v.copy:SetText(fresh > 0 and ("|cffffd100Copy names (" .. fresh .. " new)|r") or "Copy names")
    v.empty:SetShown(#list == 0)
    v.empty:SetText(#all > arch and "Nobody under this filter. Click Everyone to see the rest."
        or arch > 0 and ("No open conversations. " .. arch .. " archived: click Archived below to see them.")
        or "Nobody yet. Players who whisper you while a raid plan is on show up here. Type a name above to start one.")
    v.archBtn:SetShown(arch > 0)
    v.archBtn:SetText((v.showArch and "Hide" or "Archived") .. " (" .. arch .. ")")

    -- Nothing opens by itself: opening a conversation marks it read.
    v.right:SetShown(selected ~= nil)
    v.pick:SetShown(selected == nil and #list > 0)
    if not selected then return end
    local testTalk = ns.IsTestPlayer and ns.IsTestPlayer(selected)
    v.grpBtn:SetShown(not testTalk)
    if testTalk then v.grp:Hide() end
    if v.grp:IsShown() then
        v.grp.hint:SetText("Players coming with " .. Pretty(selected) .. ": name, role, class, then Add. One at a time; they go on the plan as Coming.")
        if v.grp.forWho ~= Key(selected) then v.grp.done:SetText("") end
    end
    local mark
    for _, e in ipairs(roster) do
        if Key(e.name) == Key(selected) then mark = e end
    end
    local test = ns.IsTestPlayer and ns.IsTestPlayer(selected)
    local chat = ns.RaidTestChats and ns.RaidTestChats[Key(selected)]
    v.title:SetText((test and "|cff00ffff[TEST]|r " or "") .. ns.RaidNameColored(selected))
    local sclass = ns.RaidClassOf(selected)
    local stext, srole, soff = RoleText(selected)
    v.roleBtn.role, v.roleBtn.off, v.classBtn.class = srole, soff, sclass
    v.roleBtn:SetText(stext or "Role?")
    local cname
    for _, c in ipairs(ns.RAID_CLASSES or {}) do
        if c.token == sclass then cname = c.name end
    end
    v.classBtn:SetText(sclass and (ns.ClassColored and ns.ClassColored(cname or sclass, sclass) or cname or sclass) or "Class?")
    v.roleBtn:SetShown(not test)
    v.classBtn:SetShown(not test)
    v.armory:SetShown(not test)
    local talking
    for _, c in ipairs(ns.CrewList and ns.CrewList() or {}) do
        if Key(c.name) == Key(selected) and (not talking or c.at > talking.at) then talking = c end
    end
    local pill, about = "", nil
    if mark then pill = "  |cff" .. (STATUS_COLOR[mark.status] or "aaaaaa") .. (STATUS_WORD[mark.status] or "") .. "|r" end
    if talking then
        about = ((time() - talking.at < 15 * 60) and "|cffffa000" or "|cff999999")
            .. (talking.mine and "You" or talking.by) .. " " .. (talking.mine and "are" or "is") .. " talking to them, " .. Age(talking.at) .. "|r"
    end
    -- Who reads this conversation: your saved crew for recruits (when you
    -- share the words), otherwise nobody but you.
    local shared = Recruit(selected) and ns.CrewTalkSharing and ns.CrewTalkSharing()
        and ns.CrewMembersText and ns.CrewMembersText() ~= ""
    pill = (shared and "|cff66ccffYour crew reads this|r" or "|cff888888Only you see this|r") .. pill   -- first: never the part that's cut off
    v.pill:SetText(test and (chat and chat.status or "Practice") or (pill .. (about and ("  " .. about) or "")))
    v.pillTip = { ns.RaidNameColored(selected), test and "A practice player. Nothing you type here is sent." or (shared
        and "Your saved crew reads this conversation, because it's about the raid."
        or "Only you see this conversation. Your crew reads along once it's about the raid and sharing is on in the crew settings.") }
    if mark and not test then v.pillTip[#v.pillTip + 1] = "On the plan: " .. (STATUS_WORD[mark.status] or "?") end
    if about and not test then v.pillTip[#v.pillTip + 1] = about end
    v.pill:ClearAllPoints()
    if test then v.pill:SetPoint("LEFT", v.right, "TOPLEFT", 4, -42) else v.pill:SetPoint("LEFT", v.armory, "RIGHT", 8, 0) end
    v.pill:SetPoint("RIGHT", v.right, "TOPRIGHT", -4, -42)
    v.invite:SetShown(not ns.API.InGroupWith(selected))
    local sent = sentAt[Key(selected) or ""]
    v.invite:SetText(sent and GetTime() - sent < 30 and "Sent" or "Invite")
    local planOn = ns.RaidPlan() ~= nil
    for st, b in pairs(v.marks) do
        b:SetShown(planOn)
        ns.Skin.SetSelected(b, mark ~= nil and mark.mark == st)
    end

    local lines = ns.CrewTalk and ns.CrewTalk(selected) or {}
    -- Your own side comes from your inbox when it has this player (it keeps
    -- every line, shared or not); the crew's lines are added around it.
    local own = ns.RaidInboxLines and ns.RaidInboxLines(selected) or {}
    if #own > 0 then
        local first = own[1].at
        local merged = {}
        for _, l in ipairs(lines) do
            -- Lines of yours from before the inbox started are kept too.
            if not l.mine or (type(l.at) == "number" and l.at < first - 30) then merged[#merged + 1] = l end
        end
        for _, l in ipairs(own) do merged[#merged + 1] = l end
        for i, l in ipairs(merged) do l.order = i end
        table.sort(merged, function(a, b)
            if a.at ~= b.at then return a.at < b.at end
            return a.order < b.order
        end)
        lines = merged
    end
    local sig = selected .. (ns.GroupPostOf and ns.GroupPostOf(selected) or "") .. #lines .. (lines[#lines] and lines[#lines].at or 0)
    if chat then
        for _, line in ipairs(chat.lines) do lines[#lines + 1] = line end
        sig = sig .. ":" .. chat.turns
    end
    -- The pane fills from the bottom up, so in a tall window a short
    -- conversation sat far below the name and the pane looked empty. Blank
    -- lines after it push it up to the top (redone when the pane is resized).
    local _, fontH = v.smf:GetFont()
    local lineH = (tonumber(fontH) or 14) + (v.smf.GetSpacing and tonumber((v.smf:GetSpacing())) or 0)
    local paneW, paneH = v.smf:GetWidth() or 0, v.smf:GetHeight() or 0
    local fitLines = (lineH > 0 and paneW > 50) and math.floor(paneH / lineH) or 0
    sig = sig .. ":" .. fitLines .. ":" .. math.floor(paneW / 40)
    if v.drawnTalk ~= sig then
        v.drawnTalk = sig
        v.smf:Clear()
        local used = 0
        local function Add(text, r, g, b)
            -- Wrapped lines counted on the safe side (8 pixels a letter).
            local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            used = used + 1 + math.floor(#plain * 8 / math.max(60, paneW))
            v.smf:AddMessage(text, r, g, b)
        end
        if test then
            Add("|cff00ffffPractice only. Type below for a simulated reply. Nothing goes to this player or your crew.|r")
        elseif #lines == 0 then
            local post, at = nil, nil
            if ns.GroupPostOf then post, at = ns.GroupPostOf(selected) end
            if post then Add("|cff888888Posted at " .. date("%H:%M", at) .. ":|r " .. post:gsub("|", "||"), 0.9, 0.9, 0.9) end
            Add("|cff888888No whispers with " .. selected .. " here yet. Type below, or click a message button, "
                .. "to whisper them.|r")
        end
        for _, l in ipairs(lines) do
            local stamp = "|cff666666" .. date("%H:%M", l.at) .. "|r "
            local text = (l.text or ""):gsub("|", "||")
            if l.dir == "o" then
                if l.mine then
                    Add(stamp .. "|cffffd100You|r: " .. text, 1, 0.9, 0.6)
                else
                    Add(stamp .. "|cff66ccff" .. l.by .. "|r: " .. text, 0.72, 0.86, 1)
                end
            else
                Add(stamp .. "|cffff80ff" .. ((ns.RaidInboxFull and ns.RaidInboxFull(selected)) or selected) .. "|r |cff888888to " .. (l.mine and "you" or l.by) .. "|r: " .. text, 1, 0.75, 1)
            end
        end
        for _ = 1, math.min(80, fitLines - used - 1) do v.smf:AddMessage(" ") end
    end

    -- Chips: offer/join wording plus the crew messages.
    -- Raid messages first: the ad (while a plan is on), then Offer a spot
    -- and Ask to join in the crew's wording, or the standard one.
    local msgs = {}
    local ad = ns.RaidAdInfo and ns.RaidAdInfo()
    if ad and type(ad.text) == "string" and ad.text ~= "" then
        msgs[#msgs + 1] = { name = "Ad", text = ad.text, by = (ad.mine and "Your own version of the ad") or (ad.custom and "The crew's ad") or "The ad, made from the plan", kind = "ad" }
    end
    for _, k in ipairs({ "offer", "join" }) do
        local t, by = nil, nil
        if ns.RaidSharedText then t, by = ns.RaidSharedText(k) end
        local crew = t ~= nil
        if not t and ns.GroupText and (k == "offer" or not ad) then t = ns.GroupText(k) end
        if type(t) == "string" and t ~= "" then
            msgs[#msgs + 1] = { name = k == "offer" and "Offer a spot" or "Ask to join", text = t,
                by = crew and ((by or "?") .. "'s wording for the crew")
                    or ((k == "offer" and ad and t:find("{need}", 1, true)) and "The offer, made from the plan" or "The standard wording"),
                fill = true, kind = k }
        end
    end
    for _, m in ipairs(ns.CrewMsgs and ns.CrewMsgs() or {}) do msgs[#msgs + 1] = m end
    local fit = math.max(1, math.floor(((v.right:GetWidth() or 400) - 206) / 94))   -- room for Add their group and Messages...
    fit = math.min(fit, #v.chips)
    local last = #msgs > fit and fit - 1 or #msgs   -- the rest go behind More
    for i, c in ipairs(v.chips) do
        local m = i <= last and msgs[i] or nil
        c.msg, c.more = m, nil
        if i == last + 1 and #msgs > last then
            c.more = {}
            for j = last + 1, #msgs do c.more[#c.more + 1] = msgs[j] end
            c:SetText("More (" .. #c.more .. ")")
            c:Show()
        elseif m then
            c:SetText(m.name)
            c:Show()
        else
            c:Hide()
        end
    end
end

---------------------------------------------------------------------------
-- Roster view
---------------------------------------------------------------------------
local function RosterRow(i)
    local v = rosterView
    local row = CreateFrame("Button", nil, v.content)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
    if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.bg:SetAllPoints()
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.bar = row:CreateTexture(nil, "ARTWORK")
    row.bar:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.bar:SetPoint("TOPLEFT")
    row.bar:SetPoint("BOTTOMLEFT")
    row.bar:SetWidth(3)
    row.head = Label(row, ns.Skin.HEAD)
    row.head:SetPoint("LEFT", 6, 0)
    row.head:SetPoint("RIGHT", -6, 0)
    row.role = Button(row, "?", 38, function(self)
        local e, plan = row.entry, ns.RaidPlan()
        if not e or not plan then return end
        local options = {}
        for index, choice in ipairs({ { "Tank", "tank" }, { "Healer", "heal" }, { "DPS", "dps" } }) do
            options[index] = { choice[1], choice[2], choice[2] == e.role }
        end
        ns.Skin.Choose(self, options, function(role)
            if ns.RaidPlan() ~= plan or row.who ~= e.name then return end
            ns.RaidSetRole(e.name, role)
            Acted()
        end)
    end, "Choose Tank, Healer or DPS for this raid. Your crew sees the change. A question mark means no role yet.")
    row.role:SetPoint("LEFT", 4, 0)
    ns.Skin.ChoiceButton(row.role)
    -- The raid group planned for them (1-8), shared with the crew.
    row.sub = Button(row, "-", 38, function(self)
        local e, plan = row.entry, ns.RaidPlan()
        if not e or not plan or not ns.RaidSubLayout then return end
        local lay = ns.RaidSubLayout()
        local options = { { "No group", 0, not e.planSub } }
        for n = 1, lay.count do
            options[#options + 1] = { "Group " .. n .. " (" .. #lay.subs[n] .. "/5)", n, e.planSub == n }
        end
        ns.Skin.Choose(self, options, function(sub)
            if ns.RaidPlan() ~= plan or row.who ~= e.name then return end
            local ok, why = ns.RaidSetSub(e.name, sub)
            if not ok then ns.Print(why) end
            Acted()
        end)
    end, function()
        local e = row.entry
        if not e then return nil end
        local lines = { e.planSub and ("Planned for raid group " .. e.planSub) or "No raid group planned" }
        if e.planSub and e.realSub and e.realSub ~= e.planSub then
            lines[#lines + 1] = "|cffffa000In group " .. e.realSub .. " now.|r Move raid puts them right."
        elseif e.realSub then
            lines[#lines + 1] = "In group " .. e.realSub .. " now."
        end
        if e.sub and e.subBy then lines[#lines + 1] = "Set by " .. e.subBy .. "." end
        lines[#lines + 1] = "Click to choose the group. Your crew sees the change."
        return lines
    end)
    row.sub:SetPoint("LEFT", row.role, "RIGHT", 2, 0)
    ns.Skin.ChoiceButton(row.sub)
    row.name = Label(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", row.sub, "RIGHT", 4, 0)
    row.name:SetWidth(96)
    row.status = Button(row, "", 84, function(self, mouse)
        local r = self:GetParent()
        if linkFrom then r:Click(mouse) return end
        if r.who then OpenMenu(r.who, self) end
    end, function(self)
        local e = self:GetParent().entry
        if not e then return nil end
        if e.me then return { "You", "You're always on your roster. Click your role on the left to change it for this raid." } end
        if e.lead then return { "Leading", e.name .. " started this plan, so they count as coming. Click to mark them otherwise." } end
        return { STATUS_WORD[e.status] or "", e.by and ("Set by " .. e.by .. (e.at and (", " .. ns.RaidTimeText(e.at)) or "")) or
            (e.fromYes and "Said yes to a crew whisper." or "In your group."), "Click to change it for the whole crew." }
    end, true)
    row.status:SetPoint("LEFT", row.name, "RIGHT", 4, 0)
    row.with = Label(row)
    row.with:SetPoint("LEFT", row.status, "RIGHT", 8, 0)
    row.with:SetTextColor(0.7, 0.7, 0.7)
    row.action = Button(row, "", 72, function(self, mouse)
        local r = self:GetParent()
        if linkFrom then r:Click(mouse) return end
        if not r.who then return end
        if r.entry and r.entry.status == "coming" then Invite(r.who) else ns.GroupRaidOpenTalk(r.who) end
    end, function(self)
        local r = self:GetParent()
        if not r.entry then return nil end
        return r.entry.status == "coming" and ("Invite " .. r.who .. " (one click, one invite).")
            or ("Open the conversation with " .. r.who .. ".")
    end, nil, BIG)
    row.action:SetPoint("RIGHT", -4, 0)
    row.with:SetPoint("RIGHT", row.action, "LEFT", -6, 0)
    row:SetScript("OnClick", ns.Safe(function(self, mouse)
        if self.toggle then self.toggle() Acted() return end
        if not self.who then return end
        if mouse == "RightButton" then
            if linkFrom then linkFrom = nil else OpenMenu(self.who, self) end
            Acted()
            return
        end
        if linkFrom then
            if Key(linkFrom) ~= Key(self.who) and ns.RaidLink(linkFrom, self.who) then
                ns.Print(linkFrom .. " and " .. self.who .. " came together.")
            end
            linkFrom = nil
        elseif self.entry and self.entry.me then
            return
        elseif IsAltKeyDown and IsAltKeyDown() then
            Archive(self.who)
        elseif IsControlKeyDown and IsControlKeyDown() then
            Invite(self.who)
        else
            ns.GroupRaidOpenTalk(self.who)
        end
        Acted()
    end))
    Tip(row, function(self)
        local e = self.entry
        if not e then return nil end
        local lines = { e.name }
        if e.with then lines[#lines + 1] = "Came with " .. table.concat(e.with, ", ") end
        if e.by then lines[#lines + 1] = "Last change: " .. e.by .. (e.at and (", " .. ns.RaidTimeText(e.at)) or "") end
        if e.archived then lines[#lines + 1] = "Archived by " .. (e.archivedBy or "?") .. ". Alt-click to bring back." end
        lines[#lines + 1] = "|cff999999Click: conversation. Ctrl-click: invite. Alt-click: archive. Right-click: status, Came with...|r"
        return lines
    end)
    v.rows[i] = row
    return row
end

---------------------------------------------------------------------------
-- Roster > Groups: the planned raid groups as a grid of boxes, like the
-- game's raid page. Drag a player onto another group (or onto someone in a
-- full group to swap), or onto "No group yet". It only changes the plan,
-- shared with the crew: Move raid is still what moves real raid members.
---------------------------------------------------------------------------
local grid = {}
do
    local SLOT_H, TITLE_H = 22, 22
    local BOX_H = TITLE_H + 5 * SLOT_H + 6
    local boxes, pool, ghost, drag = {}, nil, nil, nil
    local draggedAt = 0
    local classNames

    local function ClassName(token)
        if not classNames then
            classNames = {}
            for _, c in ipairs(ns.RAID_CLASSES or {}) do classNames[c.token] = c.name end
        end
        return token and classNames[token] or nil
    end

    -- What the mouse is over: a group number (0 = the pool) and the player
    -- in the slot under it, if any. nil when it's over nothing.
    local function Target()
        local v = rosterView
        if not v or not v.scroll:IsVisible() or not v.scroll:IsMouseOver() then return nil end
        for n, box in ipairs(boxes) do
            if box:IsShown() and box:IsMouseOver() then
                for _, s in ipairs(box.slots) do
                    if s.entry and s:IsMouseOver() then return n, s.entry.name end
                end
                return n
            end
        end
        if pool and pool:IsShown() and pool:IsMouseOver() then return 0 end
        return nil
    end

    local function Glow(target)
        for n, box in ipairs(boxes) do box.hl:SetShown(target == n) end
        if pool then pool.hl:SetShown(target == 0) end
    end

    -- The drag is over: drop = true puts the player where the mouse is.
    -- People who came together get one colour each group of them (per draw).
    local LINK_COLORS = { { 0.3, 0.8, 1 }, { 1, 0.5, 0.9 }, { 0.6, 1, 0.4 }, { 1, 0.6, 0.2 }, { 0.7, 0.6, 1 }, { 1, 1, 0.4 } }
    local linkColor, linkCount, allSlots = {}, 0, {}

    local function Finish(drop, byHand)
        local d = drag
        if not d then return end
        drag = nil
        draggedAt = GetTime()
        if ghost then ghost:Hide() end
        if not drop then Glow(nil) return end   -- cancelled from drawing code: no redraw from here
        local to, onto = Target()
        Glow(nil)
        -- The plan as it is now, not as it was drawn when the drag began.
        local lay = (to and ns.RaidPlan() == d.plan) and ns.RaidSubLayout() or nil
        if not lay or to > lay.count then Acted() return end
        local from, list, ontoThere = 0, lay.subs[to] or {}, false
        for n = 1, lay.count do
            for _, e in ipairs(lay.subs[n]) do
                if Key(e.name) == Key(d.name) then from = n end
            end
        end
        for _, e in ipairs(list) do
            if onto and Key(e.name) == Key(onto) then ontoThere = true end
        end
        -- Boxes show the real raid: the plan's own group is what changes.
        local dEntry
        for _, e in ipairs(ns.RaidRoster()) do if Key(e.name) == Key(d.name) then dEntry = e end end
        local planFrom = dEntry and dEntry.planSub or 0
        if to == from and to == planFrom then Acted() return end
        local ok, why
        if to == 0 or #list < 5 then
            ok, why = ns.RaidSetSub(d.name, to)
        elseif ontoThere then
            local n
            if not (dEntry and dEntry.realSub) then
                -- Someone not in the raid can't take a real member's place.
                ns.Print("group " .. to .. " is full in the raid. Move someone out of it first.")
                Acted()
                return
            end
            ok, n = ns.RaidSetSubs({ [d.name] = to, [onto] = from })   -- full: swap the two
            if ok and n ~= 2 then ok, why = false, "couldn't swap " .. d.name .. " and " .. onto .. ". Check the groups." end
            if not ok and not why then why = n end
        else
            ok, why = false, "group " .. to .. " is full. Drop on someone in it to swap places."
        end
        if not ok and why then ns.Print(why) end
        -- In the raid already: their real group follows the drag (RaidGroups.lua). Only when the mouse release itself got here, not the fallback that watches the button.
        if ok and byHand and to > 0 and ns.RaidMoveNow then
            local moved = ns.RaidMoveNow(d.name, to, ontoThere and onto or nil)
            if not moved and dEntry and dEntry.realSub and dEntry.realSub ~= to
                and not (ns.API.CanArrangeRaid and ns.API.CanArrangeRaid()) then
                ns.Print(d.name .. " is planned for group " .. to .. "; Move raid puts them there (leader or assistant).")
            end
        end
        Acted()
    end

    local function StartDrag(slot)
        local e = slot.entry
        if not e or drag then return end
        if slot.fixed then
            ns.Print(e.archived and (e.name .. " is archived: Alt-click to bring them back, then give them a group.")
                or ("mark " .. e.name .. " Coming or Maybe first (right-click), then give them a group."))
            return
        end
        local ok, why = ns.RaidCanSetSubs()
        if not ok then ns.Print(why) return end
        if not ghost then
            ghost = CreateFrame("Frame", nil, UIParent)
            ghost:SetFrameStrata("TOOLTIP")
            ghost:SetSize(140, 20)
            ghost:EnableMouse(false)
            ns.Skin.DarkBg(ghost)
            ghost.text = Label(ghost, "GameFontHighlight")
            ghost.text:SetPoint("LEFT", 6, 0)
            -- Follows the mouse; a released button ends the drag even if
            -- the slot it started on was redrawn away.
            ghost:SetScript("OnUpdate", ns.Safe(function(self)
                if not drag then self:Hide() return end
                if not IsMouseButtonDown("LeftButton") then Finish(true) return end
                local x, y = GetCursorPosition()
                local s = UIParent:GetEffectiveScale()
                self:ClearAllPoints()
                self:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x / s + 14, y / s - 10)
                Glow((Target()))
            end))
        end
        drag = { name = e.name, plan = ns.RaidPlan() }
        GameTooltip:Hide()
        ghost.text:SetText(ns.ClassColored(e.full or e.name, e.class))
        ghost:Show()
    end

    local function SlotTip(self)
        local e = self.entry
        if not e then return nil end
        local lines = { e.full or e.name }
        local what = (e.role == "tank" and "Tank") or (e.role == "heal" and "Healer") or (e.role == "dps" and "DPS") or "No role yet"
        lines[#lines + 1] = what .. (ClassName(e.class) and (", " .. ClassName(e.class)) or "") .. ". "
            .. (e.me and "You" or STATUS_WORD[e.status] or "") .. "."
        if e.planSub and e.realSub and e.realSub ~= e.planSub then
            lines[#lines + 1] = "|cffffa000In raid group " .. e.realSub .. " now, planned for " .. e.planSub .. ".|r Move raid puts them right."
        elseif e.planSub and e.realSub then
            lines[#lines + 1] = "|cff40ff40In their planned group.|r"
        end
        if e.sub and e.subBy then lines[#lines + 1] = "Group set by " .. e.subBy .. "." end
        if e.with then lines[#lines + 1] = "Came with " .. table.concat(e.with, ", ") .. "." end
        local note = ns.RaidPlayerNote and ns.RaidPlayerNote(e.name)
        if note then lines[#lines + 1] = "|cffffd100Note:|r " .. note end
        if e.by then lines[#lines + 1] = "Last change: " .. e.by .. (e.at and (", " .. ns.RaidTimeText(e.at)) or "") end
        if e.archived then lines[#lines + 1] = "Archived by " .. (e.archivedBy or "?") .. ". Alt-click to bring back." end
        if self.fixed then
            lines[#lines + 1] = "|cff999999Click: conversation. Right-click: status (Coming or Maybe puts them back). Alt-click: archive.|r"
        else
            lines[#lines + 1] = "|cff999999Drag to another group, onto someone to swap, or to No group yet. Click the letter for their role. "
                .. "Click: conversation. Ctrl-click: invite. Alt-click: archive. Right-click: status, Came with...|r"
        end
        return lines
    end

    local function MakeSlot(parent)
        local s = CreateFrame("Button", nil, parent)
        s:SetHeight(SLOT_H - 2)
        if s.RegisterForClicks then s:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
        s:RegisterForDrag("LeftButton")
        s.bg = s:CreateTexture(nil, "BACKGROUND")
        s.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
        s.bg:SetAllPoints()
        s.link = s:CreateTexture(nil, "BORDER")
        s.link:SetTexture("Interface\\Buttons\\WHITE8x8")
        s.link:SetPoint("TOPLEFT", 0, -1)
        s.link:SetPoint("BOTTOMLEFT", 0, 1)
        s.link:SetWidth(3)
        s.link:Hide()
        s:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        -- The role letter is its own small button: click to choose the role.
        s.roleBtn = CreateFrame("Button", nil, s)
        s.roleBtn:SetPoint("LEFT", 1, 0)
        s.roleBtn:SetSize(22, SLOT_H - 2)
        s.roleBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        s.role = Label(s.roleBtn, "GameFontHighlight")
        s.role:SetPoint("CENTER")
        s.role:SetJustifyH("CENTER")
        s.role:SetWidth(14)
        s.roleBtn:SetScript("OnClick", ns.Safe(function(self)
            local e, plan = s.entry, ns.RaidPlan()
            if not e or not plan then return end
            local options = {}
            for index, choice in ipairs({ { "Tank", "tank" }, { "Healer", "heal" }, { "DPS", "dps" } }) do
                options[index] = { choice[1], choice[2], choice[2] == e.role }
            end
            ns.Skin.Choose(self, options, function(role)
                if ns.RaidPlan() ~= plan or not s.entry or s.entry.name ~= e.name then return end
                ns.RaidSetRole(e.name, role)
                Acted()
            end)
        end))
        Tip(s.roleBtn, "Choose Tank, Healer or DPS for this raid. Your crew sees the change. A question mark means no role yet.")
        -- Invite, for someone coming who isn't in your group yet.
        s.inv = CreateFrame("Button", nil, s)
        s.inv:SetSize(40, SLOT_H - 2)
        s.inv:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        s.inv.text = Label(s.inv)
        s.inv.text:SetPoint("CENTER")
        s.inv.text:SetText("|cff40ff40Invite|r")
        s.inv:SetScript("OnClick", ns.Safe(function()
            if s.entry then Invite(s.entry.name) end
            Acted()
        end))
        Tip(s.inv, function()
            if not s.entry then return nil end
            return (s.sent and "You just invited them. Click to invite " or "Invite ") .. s.entry.name
                .. (s.sent and " again." or " (one click, one invite).")
        end)
        s.dot = s:CreateTexture(nil, "ARTWORK")
        s.dot:SetTexture("Interface\\Buttons\\WHITE8x8")
        s.dot:SetSize(7, 7)
        s.dot:SetPoint("RIGHT", -5, 0)
        s.class = Label(s)
        s.class:SetPoint("RIGHT", s.dot, "LEFT", -5, 0)
        s.class:SetJustifyH("RIGHT")
        s.class:SetTextColor(0.6, 0.6, 0.6)
        s.name = Label(s, "GameFontHighlight")
        s.inv:SetPoint("RIGHT", s.dot, "LEFT", -3, 0)
        s.name:SetPoint("LEFT", s.roleBtn, "RIGHT", 2, 0)
        s.name:SetPoint("RIGHT", s.class, "LEFT", -4, 0)
        s:SetScript("OnDragStart", ns.Safe(function(self) StartDrag(self) end))
        s:SetScript("OnDragStop", ns.Safe(function() Finish(true, true) end))
        s:SetScript("OnClick", ns.Safe(function(self, mouse)
            local e = self.entry
            if not e or drag or GetTime() - draggedAt < 0.3 then return end
            if linkFrom then
                if mouse ~= "RightButton" and Key(linkFrom) ~= Key(e.name) and ns.RaidLink(linkFrom, e.name) then
                    ns.Print(linkFrom .. " and " .. e.name .. " came together.")
                end
                linkFrom = nil
            elseif mouse == "RightButton" then
                OpenMenu(e.name, self)
            elseif e.me then
                return
            elseif IsAltKeyDown and IsAltKeyDown() then
                Archive(e.name)
            elseif IsControlKeyDown and IsControlKeyDown() then
                Invite(e.name)
            else
                ns.GroupRaidOpenTalk(e.name)
            end
            Acted()
        end))
        Tip(s, SlotTip)
        -- Hovering someone lights up everyone who came with them.
        allSlots[#allSlots + 1] = s
        s:HookScript("OnEnter", function(self)
            local g = self.entry and self.entry.with and self.entry.group
            if not g then return end
            for _, o in ipairs(allSlots) do
                if o.entry and o.entry.group == g and o:IsShown() then o.bg:SetVertexColor(0.3, 0.8, 1, 0.3) end
            end
        end)
        s:HookScript("OnLeave", function()
            for _, o in ipairs(allSlots) do o.bg:SetVertexColor(1, 1, 1, o.entry and 0.07 or 0.025) end
        end)
        return s
    end

    local function FillSlot(s, e)
        s.entry = e
        if not e then
            s.role:SetText("")
            s.name:SetText("")
            s.class:SetText("")
            s.dot:Hide()
            s.roleBtn:Hide()
            s.inv:Hide()
            s.bg:SetVertexColor(1, 1, 1, 0.025)
            s.link:Hide()
            return
        end
        s.roleBtn:Show()
        local invite = e.status == "coming" and not e.archived and not (e.me or ns.API.InGroupWith(e.name))
        s.inv:SetShown(invite and true or false)
        local sent = sentAt[Key(e.name) or ""]
        s.sent = sent ~= nil and GetTime() - sent < 30
        s.inv.text:SetText(s.sent and "|cff999999Sent|r" or "|cff40ff40Invite|r")
        s.class:SetShown(not invite)
        s.name:ClearAllPoints()
        s.name:SetPoint("LEFT", s.roleBtn, "RIGHT", 2, 0)
        s.name:SetPoint("RIGHT", invite and s.inv or s.class, "LEFT", -4, 0)
        s.name:SetAlpha(e.archived and 0.5 or 1)
        s.role:SetText(e.role and ROLE_LETTER[e.role] or "|cff666666?|r")
        s.role:SetAlpha(e.guessedRole and 0.6 or 1)
        local noted = ns.RaidPlayerNote and ns.RaidPlayerNote(e.name)   -- your note, in grey after the name
        noted = noted and ("  |cff999999" .. noted .. "|r") or ""
        s.name:SetText(ns.ClassColored(e.full or e.name, e.class) .. noted)
        s.class:SetText(ClassName(e.class) or "")
        -- Green: in the raid (and in this group). Amber: in the raid, in
        -- another group. Gold: coming. Grey: maybe.
        if e.status == "ingroup" then
            if e.planSub and e.realSub and e.realSub ~= e.planSub then
                s.dot:SetVertexColor(1, 0.63, 0)
            else
                s.dot:SetVertexColor(0.25, 1, 0.25)
            end
        elseif e.status == "coming" then
            s.dot:SetVertexColor(1, 0.82, 0)
        elseif e.status == "declined" then
            s.dot:SetVertexColor(1, 0.3, 0.3)
        else
            s.dot:SetVertexColor(0.55, 0.55, 0.55)
        end
        s.dot:Show()
        s.bg:SetVertexColor(1, 1, 1, 0.07)
        -- Came together: the same coloured bar on the left of each of them.
        if e.group and e.with then
            local c = linkColor[e.group]
            if not c then
                linkCount = linkCount + 1
                c = LINK_COLORS[(linkCount - 1) % #LINK_COLORS + 1]
                linkColor[e.group] = c
            end
            s.link:SetVertexColor(c[1], c[2], c[3])
            -- And who, after the name, in the same colour.
            s.name:SetText(ns.ClassColored(e.full or e.name, e.class) .. noted .. string.format("  |cff%02x%02x%02x+ %s|r",
                c[1] * 255, c[2] * 255, c[3] * 255, table.concat(e.with, ", ")))
            s.link:Show()
        else
            s.link:Hide()
        end
    end

    local function Panel(parent)
        local f = CreateFrame("Frame", nil, parent)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetTexture("Interface\\Buttons\\WHITE8x8")
        bg:SetVertexColor(ns.Skin.Color("panel"))
        ns.Skin.Edge(f)
        bg:SetAllPoints()
        f.hl = f:CreateTexture(nil, "BORDER")
        f.hl:SetTexture("Interface\\Buttons\\WHITE8x8")
        f.hl:SetVertexColor(1, 0.82, 0, 0.14)
        f.hl:SetAllPoints()
        f.hl:Hide()
        f.title = Label(f, ns.Skin.HEAD)
        f.title:SetPoint("TOPLEFT", 6, -5)
        f.tags = Label(f)
        f.tags:SetPoint("TOPRIGHT", -6, -6)
        f.tags:SetPoint("LEFT", f.title, "RIGHT", 6, 0)
        f.tags:SetJustifyH("RIGHT")
        f.slots = {}
        return f
    end

    -- Two columns: left half and right half of the parent, y down from its top.
    local function Place(f, parent, col, y, inset)
        f:ClearAllPoints()
        if col == 0 then
            f:SetPoint("TOPLEFT", parent, "TOPLEFT", inset, y)
            f:SetPoint("TOPRIGHT", parent, "TOP", -2, y)
        else
            f:SetPoint("TOPLEFT", parent, "TOP", 2, y)
            f:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -inset, y)
        end
    end

    local function byName(a, b) return a.name < b.name end

    -- A panel of slots in two columns under the boxes: No group yet,
    -- Declined, Archived. open = false folds it to its title. Returns its height.
    local function DrawList(f, y, list, title, hint, fixed, open)
        local content = rosterView.content
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
        f:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, y)
        table.sort(list, byName)
        local n = open and #list or 0
        f.title:SetText(title)
        f.tags:SetText(hint or "")
        for i = 1, n do
            local s = f.slots[i]
            if not s then
                s = MakeSlot(f)
                f.slots[i] = s
            end
            s.fixed = fixed
            Place(s, f, (i - 1) % 2, -TITLE_H - math.floor((i - 1) / 2) * SLOT_H, 4)
            FillSlot(s, list[i])
            s:Show()
        end
        for i = n + 1, #f.slots do
            f.slots[i]:Hide()
            f.slots[i].entry = nil
        end
        local h = TITLE_H + ((open and not fixed) and math.max(1, math.ceil(n / 2)) or math.ceil(n / 2)) * SLOT_H + 6
        f:SetHeight(h)
        f:Show()
        return h
    end

    local declinedBox, archBox, showArch

    function grid.Hide()
        Finish(false)
        for _, box in ipairs(boxes) do box:Hide() end
        if pool then pool:Hide() end
        if declinedBox then declinedBox:Hide() end
        if archBox then archBox:Hide() end
    end

    -- Draws the grid into the roster's scroll child; returns its height.
    function grid.Draw(lay, declined, archived)
        local v = rosterView
        local content = v.content
        for k in pairs(linkColor) do linkColor[k] = nil end
        linkCount = 0
        for n = 1, lay.count do
            local box = boxes[n]
            if not box then
                box = Panel(content)
                box:SetHeight(BOX_H)
                for i = 1, 5 do
                    local s = MakeSlot(box)
                    s:SetPoint("TOPLEFT", 4, -TITLE_H - (i - 1) * SLOT_H)
                    s:SetPoint("TOPRIGHT", -4, -TITLE_H - (i - 1) * SLOT_H)
                    box.slots[i] = s
                end
                -- Group-only buffs as icons: lit when someone in the group brings it.
                box.buffs = {}
                for i = 1, 3 do
                    local ic = CreateFrame("Frame", nil, box)
                    ic:SetSize(16, 16)
                    ic:SetPoint("TOPRIGHT", -5 - (3 - i) * 19, -3)
                    ic:EnableMouse(true)
                    ic.tex = ic:CreateTexture(nil, "ARTWORK")
                    ic.tex:SetAllPoints()
                    ic.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                    Tip(ic, function(self)
                        local b = self.buff
                        if not b then return nil end
                        return { b.buffs, b.on and ("|cff40ff40In this group:|r " .. table.concat(b.who, ", ") .. " (" .. b.name .. ").")
                            or ("|cffffa000Not in this group:|r no " .. b.name .. " here."),
                            "|cff888888Only reaches their own group. Goes by class and the role set here, not by anyone's real spec.|r" }
                    end)
                    box.buffs[i] = ic
                end
                boxes[n] = box
            end
            Place(box, content, (n - 1) % 2, -math.floor((n - 1) / 2) * (BOX_H + 4), 0)
            local list = lay.subs[n] or {}
            table.sort(list, byName)
            box.count = #list
            box.title:SetText("Group " .. n .. " |cff888888" .. #list .. "/5|r")
            box.tags:SetText("")
            local buffs = ns.RaidSubBuffs and ns.RaidSubBuffs(list) or {}
            for i, ic in ipairs(box.buffs) do
                local b = buffs[i]
                ic.buff = b
                ic:SetShown(b ~= nil)
                if b then
                    ic.tex:SetTexture("Interface\\Icons\\" .. b.icon)
                    if ic.tex.SetDesaturated then ic.tex:SetDesaturated(not b.on) end
                    local lit = b.on and 1 or 0.4
                    ic.tex:SetVertexColor(lit, lit, lit)
                    ic:SetAlpha(b.on and 1 or 0.5)
                end
            end
            for i = 1, 5 do FillSlot(box.slots[i], list[i]) end
            box:Show()
        end
        for n = lay.count + 1, #boxes do boxes[n]:Hide() end
        local y = -math.ceil(lay.count / 2) * (BOX_H + 4) - 4
        if not pool then pool = Panel(content) end
        local n = #lay.none
        y = y - 4 - DrawList(pool, y, lay.none, "|cffaaaaaaNo group yet|r |cff888888" .. n .. "|r",
            n == 0 and "|cff888888Drag here to take someone out of a group|r" or "", nil, true)
        if declined and #declined > 0 then
            declinedBox = declinedBox or Panel(content)
            y = y - 4 - DrawList(declinedBox, y, declined, "|cffff5050Can't|r |cff888888" .. #declined .. "|r", "", true, true)
        elseif declinedBox then
            declinedBox:Hide()
        end
        if archived and #archived > 0 then
            if not archBox then
                archBox = Panel(content)
                archBox:EnableMouse(true)
                archBox:SetScript("OnMouseUp", ns.Safe(function()
                    showArch = not showArch
                    Acted()
                end))
            end
            y = y - 4 - DrawList(archBox, y, archived, "|cff888888Archived " .. #archived .. "|r",
                "|cff888888Click here to " .. (showArch and "hide" or "show") .. " them|r", true, showArch and true or false)
        elseif archBox then
            archBox:Hide()
        end
        return -y
    end
end

local function Card(parent, title, y, h)
    local c = CreateFrame("Frame", nil, parent)
    c:SetPoint("TOPLEFT", 0, y)
    c:SetPoint("TOPRIGHT", 0, y)
    c:SetHeight(h)
    local bg = c:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    bg:SetVertexColor(ns.Skin.Color("control"))
    bg:SetAllPoints()
    c.title = Label(c, ns.Skin.HEAD)
    c.title:SetPoint("TOPLEFT", 6, -6)
    c.title:SetText(title)
    return c
end

local function BuildRoster()
    local v = CreateFrame("Frame", nil, outer)
    rosterView = v
    v.rows = {}
    -- Above the list while a plan is on: List | Groups, and in the Groups
    -- view the buttons that fill the planned groups and move the raid.
    v.bar = CreateFrame("Frame", nil, v)
    v.bar:SetPoint("TOPLEFT", 0, -2)
    v.bar:SetPoint("TOPRIGHT", -(SIDE_W + 30), -2)
    v.bar:SetHeight(28)
    v.bar.fill = Button(v.bar, "Fill groups", 84, function()
        if not ns.RaidSuggestSubs then return end
        local all = IsShiftKeyDown and IsShiftKeyDown() and true or false
        local n, why = ns.RaidSuggestSubs(all)
        if not n then ns.Print(why) return end
        ns.Print(ns.RaidSuggestText(n, why, "Shift-click Fill groups: that"))
    end, { "Fill groups", "Puts everyone in the raid or coming who has no group into one, for the whole crew.",
        "Tanks and melee go together with a Shaman for Windfury. Healers go together with a Shadow Priest. "
            .. "Hunters fill the melee groups, casters take the rest.",
        "It goes by the roles on this list: a Priest counts as a Shadow Priest once their role is DPS. "
            .. "Someone whose class isn't known yet goes by role alone.",
        "|cffffa000Shift-click starts over|r and replaces the groups you set by hand." }, nil, BIG)
    v.bar.fill:SetPoint("LEFT", 4, 0)
    v.bar.move = Button(v.bar, "Move raid", 98, function()
        if not ns.RaidArrange then return end
        local moved, left = ns.RaidArrange()
        if not moved then ns.Print(left) return end
        ns.Print(ns.RaidArrangeText(moved, left, "click Move raid"))
    end, function()
        local info = ns.RaidArrangeInfo and ns.RaidArrangeInfo()
        if not info then return nil end
        local lines = { "Move raid", "Moves everyone in the raid into the group planned for them, swapping people where a group is full. "
            .. "One click, one pass: click again if someone is still out of place." }
        lines[#lines + 1] = info.wrong > 0 and ("|cffffa000" .. info.wrong .. " in the raid aren't in their planned group.|r")
            or "Everyone in the raid with a planned group is in it."
        if not info.can then lines[#lines + 1] = "|cffff6060" .. (info.why or "") .. "|r" end
        return lines
    end, nil, BIG)
    v.bar.move:SetPoint("LEFT", v.bar.fill, "RIGHT", 3, 0)
    v.bar.invite = Button(v.bar, "Invite all", 98, InviteAll, function()
        local list = ToInvite()
        local lines = { "Invite all", "Invites everyone marked Coming who isn't in your group yet: one invite each, once per click." }
        lines[#lines + 1] = #list > 0 and ("Waiting: " .. table.concat(list, ", ", 1, math.min(#list, 12)) .. (#list > 12 and "..." or "") .. ".")
            or "Nobody is waiting for an invite."
        lines[#lines + 1] = "A party holds 5: make it a raid, then click again for the rest."
        return lines
    end, nil, BIG)
    v.bar.invite:SetPoint("LEFT", v.bar.move, "RIGHT", 3, 0)
    v.bar.hint = Label(v.bar)
    v.bar.hint:SetPoint("LEFT", v.bar.invite, "RIGHT", 8, 0)
    v.bar.credit = CreateFrame("Frame", nil, v.bar)
    v.bar.credit:SetPoint("RIGHT", -4, 0)
    v.bar.credit:SetSize(10, 18)
    v.bar.credit:EnableMouse(true)
    v.bar.credit.text = Label(v.bar.credit)
    v.bar.credit.text:SetPoint("RIGHT")
    Tip(v.bar.credit, function(self)
        if (self.names or "") == "" then return nil end
        return { "Recruited", self.names, "Who invited the people coming or in the raid: each one counts for the crew mate (or you) who sent them the group invite. Whispers and marks don't count." }
    end)
    v.bar.hint:SetPoint("RIGHT", v.bar.credit, "LEFT", -8, 0)
    v.bar.hint:SetTextColor(0.6, 0.6, 0.6)
    v.bar.hint:SetText("Drag players between groups. Click a letter for the role.")
    v.bar:Hide()
    -- "Came with...": a pinned line over the list while it waits for the click.
    v.linkBar = CreateFrame("Frame", nil, v)
    v.linkBar:SetPoint("TOPLEFT", 0, -2)
    v.linkBar:SetPoint("TOPRIGHT", -(SIDE_W + 30), -2)
    v.linkBar:SetHeight(22)
    local lbg = v.linkBar:CreateTexture(nil, "BACKGROUND")
    lbg:SetTexture("Interface\\Buttons\\WHITE8x8")
    lbg:SetVertexColor(1, 0.63, 0, 0.18)
    lbg:SetAllPoints()
    v.linkBar.text = Label(v.linkBar)
    v.linkBar.text:SetPoint("LEFT", 6, 0)
    v.linkBar.text:SetTextColor(1, 0.75, 0.3)
    v.linkBar:EnableMouse(true)
    v.linkBar:SetScript("OnMouseUp", ns.Safe(function() linkFrom = nil Acted() end))
    v.linkBar:Hide()
    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsRaidRosterScroll", v, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT", -(SIDE_W + 30), 32)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    scroll:SetScript("OnSizeChanged", function(self, w) content:SetWidth(w or self:GetWidth()) end)
    ns.Skin.Scroll(scroll)
    v.scroll, v.content = scroll, content
    v.empty = Label(content)
    v.empty:SetPoint("TOPLEFT", 8, -8)
    v.empty:SetWidth(300)
    if v.empty.SetWordWrap then v.empty:SetWordWrap(true) end
    v.empty:SetTextColor(0.6, 0.6, 0.6)
    -- No plan yet and the website has a raid tonight: one click takes it.
    v.webUse = Button(content, "Use it", 62, function()
        local id = ns.WebTonight and ns.WebTonight()
        if id and ns.WebUseId then ns.WebUseId(id) end
    end, { "Use the website's raid", "Starts the raid plan from the website raid shown above: raid, time, soft reserves, "
        .. "and everyone marked Coming, Maybe or Can't there. It keeps taking the website's answers at each login. Your crew gets it like any plan." }, nil, 24)
    v.webUse:SetPoint("TOPLEFT", v.empty, "BOTTOMLEFT", 0, -6)
    v.webUse:Hide()

    -- Add someone by hand (whispered in normal chat, met in town...).
    -- A first and last name keeps both: the plan goes by the first.
    v.add = Edit(v, 120, 50)
    v.add:SetPoint("BOTTOMLEFT", 8, 6)
    v.add.hint = v.add:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    v.add.hint:SetPoint("LEFT", 4, 0)
    v.add.hint:SetText("Add by name")
    local function AddHint() v.add.hint:SetShown(not v.add:HasFocus() and (v.add:GetText() or "") == "") end
    v.add:HookScript("OnEditFocusGained", AddHint)
    v.add:HookScript("OnEditFocusLost", AddHint)
    v.add:HookScript("OnTextChanged", AddHint)
    local function AddByName(status)
        local text = strtrim(v.add:GetText() or "")
        local name = text:match("^[^%s%-]+")
        if not name then ns.Print("type a name first.") return end
        if not ns.RaidPlan() then ns.Print("start a raid plan first.") return end
        if not ns.RaidMark(name, status) then ns.Print("\"" .. text .. "\" isn't a player name.") return end
        -- "Kel tank": a role or status isn't a last name.
        local last = (text:match("^%S+%s+(%S+)$") or ""):lower()
        local word = last == "tank" or last == "heal" or last == "heals" or last == "healer" or last == "dps"
            or last == "coming" or last == "maybe" or last == "declined" or last == "cant" or last == "invite"
            or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[last:upper()] ~= nil)
        if ns.RaidNoteFull and not word then ns.RaidNoteFull(text) end
        v.add:SetText("")
    end
    v.add:SetScript("OnEnterPressed", ns.Safe(function() AddByName("coming") Acted() end))
    Tip(v.add, { "Add by name", "Type a player's name and press Enter to mark them Coming, or click Coming, Maybe or Can't. "
        .. "Your whole crew sees it. Nothing is sent to the player." })
    v.addRow = { v.add }
    local prev = v.add
    for _, m in ipairs({ { "coming", "Coming" }, { "maybe", "Maybe" }, { "declined", "Can't" } }) do
        local b = Button(v, m[2], 62, function() AddByName(m[1]) end,
            "Mark the typed name " .. m[2] .. " for the whole crew.", nil, 24)
        b:SetPoint("LEFT", prev, "RIGHT", 6, 0)
        prev = b
        v.addRow[#v.addRow + 1] = b
    end

    -- Right column: plan card and shared messages card.
    local side = CreateFrame("ScrollFrame", "PoogeyToolsRaidPlanScroll", v, "UIPanelScrollFrameTemplate")
    side:SetPoint("TOPRIGHT", -26, -2)
    side:SetPoint("BOTTOMRIGHT", -26, 2)
    side:SetWidth(RIGHT_W)
    local right = CreateFrame("Frame", nil, side)
    right:SetSize(RIGHT_W, 450)
    side:SetScrollChild(right)
    side:SetScript("OnSizeChanged", function(_, _, h) right:SetHeight(math.max(450, h or 0)) end)
    ns.Skin.Scroll(side)
    v.right = side
    local plan = Card(right, "Raid plan", 0, 298)
    v.plan = plan
    plan.guest = Label(plan)
    plan.guest:SetPoint("TOPLEFT", 8, -28)
    plan.guest:SetText("Guest plan - raid set by the crew")
    plan.raids = {}
    local x = 6
    for _, r in ipairs(ns.RAID_LIST or {}) do
        local b = Button(plan, r.short .. " " .. r.size, 72, function() ns.RaidPlanSet({ raid = r.key }) end,
            "Switch the plan to " .. r.name .. " (" .. r.size .. ").")
        b:SetPoint("TOPLEFT", x, -26)
        x = x + 75
        plan.raids[r.key] = b
    end
    -- Starts, HR and Note save on Enter and when you leave the box (another
    -- box, another view, closing the window). Escape keeps the old words.
    -- Never into a different plan than the one you typed them for.
    local function SaveOnLeave(box, save)
        box:HookScript("OnEditFocusGained", function(self)
            local p = ns.RaidPlan()
            self.planId, self.before, self.drop = p and p.id, self:GetText() or "", nil
        end)
        box:SetScript("OnEnterPressed", ns.Safe(function(self) self:ClearFocus() Acted() end))
        box:SetScript("OnEscapePressed", ns.Safe(function(self)
            self.drop = true
            self:ClearFocus()
            Acted()
        end))
        box:HookScript("OnEditFocusLost", ns.Safe(function(self)
            local p, text = ns.RaidPlan(), self:GetText() or ""
            local keep = not self.drop and p ~= nil and p.id == self.planId and text ~= self.before
            self.drop, self.planId, self.failed = nil, nil, nil
            if keep then
                local ok, why = save(text)
                if not ok and why then ns.Print(why) end
                self.failed = not ok
            end
            Changed()   -- not Acted(): this also runs when a redraw hides the box
        end))
    end
    local sl = Label(plan)
    sl:SetPoint("TOPLEFT", 8, -50)
    sl:SetText("Starts")
    plan.start = Edit(plan, 90, 12)
    plan.start:SetPoint("TOPLEFT", 50, -46)
    SaveOnLeave(plan.start, function(text)
        local t = false   -- an emptied box: no start time
        if strtrim(text) ~= "" then t = ns.RaidParseTime(text) end
        if t == nil then return nil, "didn't understand that time (try 9pm, 21:00 or in 30)." end
        return ns.RaidPlanSet({ start = t })
    end)
    Tip(plan.start, "Type 9pm, 21:00 or in 30 and press Enter. Empty the box for no start time. Escape keeps the old one.")
    plan.startHint = plan.start:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    plan.startHint:SetPoint("LEFT", 6, 0)
    plan.startHint:SetText("9pm")
    plan.start:HookScript("OnEditFocusGained", function() plan.startHint:Hide() end)
    plan.start:HookScript("OnEditFocusLost", function()
        plan.startHint:SetShown((plan.start:GetText() or "") == "")
    end)
    local ll = Label(plan)
    ll:SetPoint("TOPLEFT", 8, -74)
    ll:SetText("Reserves")
    plan.loot = {}
    local lx = 62
    for _, n in ipairs({ 1, 2, 3, 0 }) do
        local b = Button(plan, n == 0 and "MS>OS" or (n .. " SR"), n == 0 and 52 or 36, function() ns.RaidPlanSet({ sr = n }) end,
            { n == 0 and "Main spec over off spec" or "Soft reserves per person", n == 0 and "No soft reserves: plain main spec over off spec (/roll 100 main, /roll 99 off). The ad made from the plan says \"MS>OS\"."
                or (n .. " soft reserve" .. (n > 1 and "s" or "") .. " each. The ad made from the plan says \"" .. n .. " SR\"."),
                n == 3 and "Every PC in the crew needs this update before 3 works on Loot." or nil })
        b:SetPoint("TOPLEFT", lx, -70)
        lx = lx + 38
        plan.loot[n] = b
    end
    -- Hard reserves for the ad: plain words, as typed.
    local hl = Label(plan)
    hl:SetPoint("TOPLEFT", 8, -98)
    hl:SetText("HR")
    plan.hr = Edit(plan, 170, 60)
    plan.hr:SetPoint("TOPLEFT", 50, -94)
    SaveOnLeave(plan.hr, function(text) return ns.RaidPlanSet({ hr = text }) end)
    Tip(plan.hr, { "Hard reserves, in your own words", "Type what's hard reserved (like Ashes, Onyxia bag) and press Enter. "
        .. "The ad made from the plan says \"HR: \" and your words. Empty it and press Enter for none.",
        "Words for the ad only. To hold an item for someone, use Hard reserve on Loot." })
    local nl = Label(plan)
    nl:SetPoint("TOPLEFT", 8, -122)
    nl:SetText("Note")
    plan.note = Edit(plan, 170, 80)
    plan.note:SetPoint("TOPLEFT", 50, -118)
    SaveOnLeave(plan.note, function(text) return ns.RaidPlanSet({ note = text }) end)
    Tip(plan.note, "A short note for the crew: press Enter to save it. They see it here and when they hover the raid's name at the top.")
    -- How many tanks / healers / DPS the crew wants (shared with the plan).
    local rl = Label(plan)
    rl:SetPoint("TOPLEFT", 8, -146)
    rl:SetText("Want")
    plan.slots = {}
    -- Saved as you type (it used to need Enter, and anything else quietly
    -- put the old number back). Nothing is sent when the numbers are the
    -- ones the plan already has.
    -- Only the box you're typing in is read; the other two numbers come
    -- from the plan. A number the plan refuses (over 40, or all three 0)
    -- puts back what the box had when you clicked into it.
    local function SaveSlots(role, box)
        local prog = ns.RaidPlanProgress and ns.RaidPlanProgress()
        if not prog or not prog.roles then return end
        local vals = {}
        for _, r in ipairs({ "tank", "heal", "dps" }) do vals[r] = prog.roles[r] and prog.roles[r].want end
        local typed = tonumber(box:GetText() or "")
        if not typed or typed == vals[role] then return end   -- an emptied box keeps its number
        vals[role] = typed
        local p, why = ns.RaidPlanSet({ slots = vals })
        if p then return end
        ns.Print(why)
        if box.before and box.before ~= prog.roles[role].want then
            vals[role] = box.before
            ns.RaidPlanSet({ slots = vals })
        end
    end
    local sx = 46
    local slotBoxes = {}
    for _, role in ipairs({ { "tank", "T", "Tanks" }, { "heal", "H", "Healers" }, { "dps", "D", "DPS" } }) do
        local l = Label(plan)
        l:SetPoint("TOPLEFT", sx, -146)
        l:SetText(role[2])
        local b = Edit(plan, 26, 2)
        b:SetNumeric(true)
        b:SetPoint("TOPLEFT", sx + 12, -142)
        b:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
        b:SetScript("OnTextChanged", ns.Safe(function(self, typed)
            if not typed then return end   -- the screen filling the box in
            SaveSlots(role[1], self)
            Acted()
        end))
        b:HookScript("OnEditFocusGained", function(self)
            self.before = tonumber(self:GetText() or "")
            self:HighlightText()
        end)
        b:HookScript("OnEditFocusLost", ns.Safe(function(self)
            self:HighlightText(0, 0)
            Acted()   -- an emptied or refused box gets the plan's number back
        end))
        Tip(b, role[3] .. " the crew wants. Type a number: it's saved as you type and changes the plan "
            .. "for the whole crew. Tab goes to the next box.")
        plan.slots[role[1]] = b
        slotBoxes[#slotBoxes + 1] = b
        sx = sx + 44
    end
    for i, b in ipairs(slotBoxes) do
        b:SetScript("OnTabPressed", function() slotBoxes[i % #slotBoxes + 1]:SetFocus() end)
    end
    plan.slotsReset = Button(plan, "Default", 52, function()
        local p, why = ns.RaidPlanSet({ slots = false })
        if not p then ns.Print(why) end
        Acted()
    end, "Back to this raid size's numbers (10: 2/3/5, 20: 3/5/12, 40: 5/10/25).")
    plan.slotsReset:SetPoint("TOPLEFT", sx + 2, -142)
    -- Classes: how many of each are in the raid; click one to ask for it
    -- in the ad (shared with the plan). Under it, the buffs nobody brings.
    local cl = Label(plan)
    cl:SetPoint("TOPLEFT", 8, -170)
    cl:SetText("Classes |cff888888(click to ask for one)|r")
    plan.classes = {}
    local function ClassTip(self)
        local c = self.class
        local prog = ns.RaidPlanProgress and ns.RaidPlanProgress()
        local n = prog and prog.classes[c.token] or 0
        local lines = { c.name, "In the raid or coming: " .. n .. "." }
        lines[#lines + 1] = c.buff and ("Brings " .. c.buff .. ".") or "Brings no raid-wide buff."
        if prog and prog.askedAny[c.token] then
            -- Each thing asked for of this class, and whether it's here.
            local function Line(key, name)
                if not prog.asked[key] then return end
                lines[#lines + 1] = prog.hereAsk[key] and ("|cff40ff40Asked for and here:|r " .. name .. ".")
                    or ("|cffffd100Asking for:|r " .. name .. ". The ad says LF " .. name .. " until one joins.")
            end
            Line(c.token, c.name)
            for s in ipairs(c.specs) do Line(c.token .. s, ns.RaidAskName(c, s)) end
            lines[#lines + 1] = "Click to stop asking. Right-click to choose a spec."
        else
            lines[#lines + 1] = "Click to ask for a " .. c.name .. " in the ad, for the whole crew. Right-click to ask for a spec."
        end
        lines[#lines + 1] = c.pure and ("|cff888888The game doesn't show anyone's spec, so any " .. c.name
                .. " in the raid counts for a spec.|r")
            or ("|cff888888The game doesn't show anyone's spec, so a spec counts as here when a "
                .. c.name .. " in the raid has the role it plays set on Raid groups.|r")
        local info = ns.RaidAdInfo and ns.RaidAdInfo()
        if info and info.mine then
            lines[#lines + 1] = "|cffffa000You post your own version of the ad: classes show in it only where you put {lf}.|r"
        elseif info and info.custom then
            lines[#lines + 1] = "|cffffa000The ad has crew wording, so classes aren't added to it. Clear the ad's wording to use them.|r"
        end
        return lines
    end
    -- Right-click: any of the class, or one of its specs (each pick turns
    -- that one on or off; right-click again for another spec).
    local function SpecMenu(self)
        local c = self.class
        local prog = ns.RaidPlanProgress and ns.RaidPlanProgress()
        local asked = prog and prog.asked or {}
        local options = { { "Any " .. c.name, c.token, asked[c.token] and true or false } }
        for s in ipairs(c.specs) do
            options[#options + 1] = { ns.RaidAskName(c, s), c.token .. s, asked[c.token .. s] and true or false }
        end
        ns.Skin.Choose(self, options, function(key)
            local now = ns.RaidPlanProgress and ns.RaidPlanProgress()
            local p, why = ns.RaidPlanSet({ ask = key, on = not (now and now.asked[key]) })
            if not p then ns.Print(why) end
            Acted()
        end)
    end
    for i, c in ipairs(ns.RAID_CLASSES or {}) do
        local b = Button(plan, c.name, 72, function(self, mouse)
            if mouse == "RightButton" then SpecMenu(self) return end
            local prog = ns.RaidPlanProgress and ns.RaidPlanProgress()
            local p, why = ns.RaidPlanSet({ ask = c.token, on = not (prog and prog.askedAny[c.token]) })
            if not p then ns.Print(why) end
        end, ClassTip, true)
        b.class = c
        b:SetPoint("TOPLEFT", 6 + ((i - 1) % 3) * 75, -186 - math.floor((i - 1) / 3) * 22)
        b.asked = b:CreateTexture(nil, "ARTWORK")
        b.asked:SetTexture("Interface\\Buttons\\WHITE8x8")
        b.asked:SetVertexColor(1, 0.82, 0, 0.3)
        b.asked:SetPoint("TOPLEFT", 1, -1)
        b.asked:SetPoint("BOTTOMRIGHT", -1, 1)
        b.asked:Hide()
        plan.classes[c.token] = b
    end
    -- Raid buffs: one icon per class that brings one, lit when that class
    -- is in the raid, grey when it isn't. Hover says which buff and class.
    plan.buffs = CreateFrame("Frame", nil, plan)
    plan.buffs:SetPoint("TOPLEFT", 8, -254)
    plan.buffs:SetSize(RIGHT_W - 16, 38)
    plan.buffs.icons = {}
    plan.buffs.label = Label(plan.buffs)
    plan.buffs.label:SetPoint("TOPLEFT", 0, -7)
    plan.buffs.label:SetText("Buffs")
    do
        local ICONS = { PRIEST = "Spell_Holy_WordFortitude", MAGE = "Spell_Holy_MagicalSentry", DRUID = "Spell_Nature_Regeneration",
            PALADIN = "Spell_Holy_FistOfJustice", SHAMAN = "Spell_Nature_Windfury", WARRIOR = "Ability_Warrior_BattleShout",
            WARLOCK = "INV_Stone_04" }
        local n = 0
        for _, c in ipairs(ns.RAID_CLASSES or {}) do
            if c.buff then
                local ic = CreateFrame("Frame", nil, plan.buffs)
                ic:SetSize(22, 22)
                ic:SetPoint("TOPLEFT", 40 + n * 25, -2)
                ic:EnableMouse(true)
                ic.tex = ic:CreateTexture(nil, "ARTWORK")
                ic.tex:SetAllPoints()
                ic.tex:SetTexture("Interface\\Icons\\" .. (ICONS[c.token] or "INV_Misc_QuestionMark"))
                ic.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                ic.class = c
                if c.token == "PALADIN" then
                    ic.count = Label(ic, "GameFontHighlightSmall")
                    ic.count:SetPoint("BOTTOM", 0, -11)
                end
                Tip(ic, function(self)
                    local prog = ns.RaidPlanProgress and ns.RaidPlanProgress()
                    local here = prog and prog.classes[self.class.token] or 0
                    local lines = { self.class.buff, here > 0 and ("|cff40ff40In the raid or coming:|r " .. here .. " " .. self.class.name .. ".")
                        or ("|cffffa000Missing:|r no " .. self.class.name .. " in the raid or coming."),
                        "|cff888888Goes by the class of everyone in the raid or marked Coming, not by the buffs on anyone.|r" }
                    if self.count then
                        table.insert(lines, 3, "Each Paladin keeps up one blessing: " .. math.min(here, 4) .. " of 4 covered (Kings, Might, Wisdom, Light)"
                            .. (here < 4 and (", so " .. (4 - here) .. " more Paladin" .. (4 - here > 1 and "s" or "") .. " for all four.") or "."))
                    end
                    return lines
                end)
                plan.buffs.icons[c.token] = ic
                n = n + 1
            end
        end
    end
    plan.endBtn = Button(plan, "End plan", 120, function(self)
        local p = ns.RaidPlan()
        if not p then return end
        if self.armed and self.plan == p and self.guest == ns.RaidGuest(p) and GetTime() - self.armed < 5 then
            local _, why = ns.RaidPlanEnd()
            if why then ns.Print(why) end
            self.armed = nil
        else
            self.armed, self.plan, self.guest = GetTime(), p, ns.RaidGuest(p)
            C_Timer.After(5.1, ns.Safe(Changed))
        end
    end, function()
        return ns.RaidGuest(ns.RaidPlan()) and "Leave this plan on your screen only. Click twice within 5 seconds. You stay in the group."
            or "End the raid plan for everyone. Click twice within 5 seconds to confirm."
    end)
    plan.endBtn:SetPoint("TOPRIGHT", -4, -3)

    -- Shared messages: Ad | Offer | Ask to join.
    local msg = Card(right, "Shared messages", -302, 10)
    msg:SetHeight(266)   -- its own height: the words need a few lines, not the rest of the window
    v.msg = msg
    msg.title:SetText("Messages")
    msg.kind = "ad"
    msg.tabs = {}
    -- The card: the words in a box (Edit opens it with those words in it),
    -- then how to send them: Post ad and its channel, and Whisper it to a name.
    do
        -- Room for all of that, however tall the plan card above is.
        local MSG_MIN = 266
        local function Fit()
            local _, _, _, _, top = msg:GetPoint(1)
            right:SetHeight(math.max(right:GetHeight() or 0, MSG_MIN - (tonumber(top) or 0)))
        end
        side:HookScript("OnSizeChanged", Fit)
        Fit()

        local tx = 6
        for _, k in ipairs({ { "ad", "Ad", "The LFG ad the crew posts in a channel." },
            { "offer", "Offer", "What a Whisper button tells a player you want: an offer of a spot." },
            { "join", "Ask to join", "What a Whisper button tells a group you'd like to join." } }) do
            local b = Button(msg, k[2], k[1] == "join" and 86 or 60, function()
                msg.kind, msg.editing, msg.wantEdit = k[1], false, nil
            end, k[3])
            b:SetPoint("TOPLEFT", tx, -24)
            tx = tx + (k[1] == "join" and 90 or 64)
            msg.tabs[k[1]] = b
        end

        local frame = CreateFrame("Frame", nil, msg, BackdropTemplateMixin and "BackdropTemplate" or nil)
        frame:SetPoint("TOPLEFT", 6, -48)
        frame:SetPoint("BOTTOMRIGHT", -6, 100)
        if frame.SetBackdrop then
            frame:SetBackdrop({
                bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                tile = true, tileSize = 16, edgeSize = 12,
                insets = { left = 3, right = 3, top = 3, bottom = 3 },
            })
            frame:SetBackdropColor(ns.Skin.Color("panel"))
        end
        ns.Skin.Panel(frame)
        msg.text = Label(frame)
        msg.text:SetPoint("TOPLEFT", 7, -6)
        msg.text:SetPoint("BOTTOMRIGHT", -7, 6)
        if msg.text.SetWordWrap then msg.text:SetWordWrap(true) end
        msg.text:SetJustifyV("TOP")
        local box = CreateFrame("EditBox", nil, frame)
        box:SetMultiLine(true)
        box:SetAutoFocus(false)
        box:SetFontObject(ChatFontNormal)
        box:SetMaxLetters(150)
        box:SetPoint("TOPLEFT", 7, -6)
        box:SetPoint("BOTTOMRIGHT", -7, 6)
        box:Hide()
        msg.box = box

        -- Chat is one line: line breaks become spaces.
        local function OneLine(s) return strtrim((tostring(s or ""):gsub("[\r\n]+", " "))) end
        local function Cancel()
            msg.editing, msg.wantEdit = false, nil
            box:ClearFocus()
        end
        -- mineOnly == true: the Just me button. Words that came from your own
        -- version of the ad go back there, never to the crew.
        local function Save(mineOnly)
            if not msg.editing then return end
            local text = OneLine(box:GetText())
            local toMine = msg.kind == "ad" and (mineOnly == true or msg.mine) and ns.RaidSetMyAd
            local newMine = toMine and not msg.mine
            Cancel()
            -- Words you didn't change stay what they were (an ad made from
            -- the plan keeps updating itself).
            if text == OneLine(msg.orig) and not newMine then return end
            local ok
            if toMine then
                if text == "" and newMine then return end
                ok = ns.RaidSetMyAd(text)
            elseif msg.kind == "ad" then
                ok = ns.RaidSetAd(text)
            else
                ok = ns.RaidShareText(msg.kind, text)
            end
            if not ok then
                ns.Print("couldn't save: only saved crew can change the wording, while a raid plan is on.")
            elseif msg.kind ~= "ad" and text ~= "" and ns.RaidUseShared and not ns.RaidUseShared() then
                ns.Print("saved for your crew. Your own Whisper buttons keep the standard wording, because you turned the crew's wording off (Raid crew settings).")
            end
        end
        box:SetScript("OnEnterPressed", ns.Safe(function() Save() Acted() end))
        box:SetScript("OnEscapePressed", ns.Safe(function() Cancel() Acted() end))
        frame:EnableMouse(true)
        frame:SetScript("OnMouseDown", ns.Safe(function()
            if msg.editing then box:SetFocus() return end
            local p = ns.RaidPlan and ns.RaidPlan()
            if not p or ns.RaidGuest(p) then return end
            msg.wantEdit = true
            Acted()
        end))

        msg.by = Label(msg)
        msg.by:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 2, -3)
        msg.by:SetPoint("BOTTOMRIGHT", msg, "BOTTOMRIGHT", -8, 56)
        if msg.by.SetWordWrap then msg.by:SetWordWrap(true) end
        msg.by:SetJustifyV("TOP")
        msg.by:SetTextColor(0.6, 0.6, 0.6)

        -- Row 1, reading: Edit | Post ad | channel. Editing: Save | Cancel | Reset.
        msg.editBtn = Button(msg, "Edit", 42, function() msg.wantEdit = true end,
            "Change these words. The box opens with the words you see now, so you only fix what you want. "
                .. "Nothing is sent to any player.")
        msg.editBtn:SetPoint("BOTTOMLEFT", 6, 30)
        msg.post = Button(msg, "Post ad", 64, function()
            -- The strip's Post ad button, so both share one "posted just now" guard.
            local fn = strip and strip.post:GetScript("OnClick")
            if fn then fn(strip.post, "LeftButton") end
        end, function()
            local info = ns.RaidAdInfo and ns.RaidAdInfo()
            if not info then return nil end
            local lines = { "Post the ad", info.channel and ("Posts it once in " .. info.channel .. ". " .. (info.channelName or "") .. ".")
                or ("|cffff6060" .. (info.channelWhy or "no channel") .. "|r") }
            if info.mateRecent then
                lines[#lines + 1] = "|cffffa000" .. (info.by or "A crew mate") .. " posted it " .. Age(info.at) .. ". The first click only warns.|r"
            end
            return lines
        end)
        msg.post:SetPoint("LEFT", msg.editBtn, "RIGHT", 3, 0)
        msg.chan = Button(msg, "", 110, function(self)
            local list, picked = {}, nil
            if ns.RaidAdChannels then list, picked = ns.RaidAdChannels() end
            local options = { { "Automatic (LFG, World or General)", 0, picked == nil } }
            for _, ch in ipairs(list) do
                options[#options + 1] = { ch[1] .. ". " .. tostring(ch[2]), ch[1], picked == ch[1] }
            end
            -- More channels for the same click ("a:<number>"): on or off each.
            local info = ns.RaidAdInfo and ns.RaidAdInfo()
            local also = ns.RaidAdAlso and ns.RaidAdAlso() or {}
            for _, ch in ipairs(ns.RaidToggleAdAlso and list or {}) do
                if not (info and info.channel == ch[1]) then
                    options[#options + 1] = { "Also post in: " .. ch[1] .. ". " .. tostring(ch[2]), "a:" .. ch[1], also[ch[1]] == true }
                end
            end
            ns.Skin.Choose(self, options, function(num)
                if type(num) == "string" then
                    local ok, why = ns.RaidToggleAdAlso(tonumber(num:match("^a:(%d+)$")))
                    if not ok and why then ns.Print(why) end
                elseif ns.RaidSetAdChannel then
                    ns.RaidSetAdChannel(num ~= 0 and num or nil)
                end
                Acted()
            end)
        end, function()
            local info = ns.RaidAdInfo and ns.RaidAdInfo()
            local lines = { "Where the ad goes", "Choose the chat channel Post ad uses. Automatic takes LookingForGroup, World or General, "
                .. "whichever you're in first. \"Also post in\" adds up to two more channels to the same click. "
                .. "This is your own choice, not the crew's." }
            if info and info.channel then
                lines[#lines + 1] = "|cff40ff40Now: " .. info.channel .. ". " .. tostring(info.channelName or "") .. "|r"
                for _, ch in ipairs(info.also or {}) do
                    lines[#lines + 1] = "|cff40ff40Also: " .. ch[1] .. ". " .. tostring(ch[2] or "") .. "|r"
                end
            end
            return lines
        end)
        -- "LookingForGroup" is too long for the button: LFG, and no zone part.
        msg.ChanShort = function(name)
            name = tostring(name or "")
            if name:lower():find("lookingforgroup", 1, true) then return "LFG" end
            name = strtrim(name:match("^[^%-]+") or name)
            return #name > 12 and (name:sub(1, 11) .. ".") or name
        end
        msg.chan:SetPoint("LEFT", msg.post, "RIGHT", 3, 0)
        ns.Skin.ChoiceButton(msg.chan)
        local cfs = msg.chan:GetFontString()
        if cfs then
            cfs:SetWidth(100)
            if cfs.SetWordWrap then cfs:SetWordWrap(false) end
        end
        msg.save = Button(msg, "Save", 46, Save, function()
            if msg.kind == "ad" and msg.mine then
                return "Save these words as your own version of the ad. Only you post it; the crew's ad is unchanged. Nothing is posted yet."
            end
            return msg.kind == "ad" and "Save these words as the crew's ad and send them to every connected crew mate. Nothing is posted yet."
                or "Save these words for the whole crew's Whisper buttons, for this raid. Nothing is whispered to any player."
        end)
        msg.save:SetPoint("BOTTOMLEFT", 6, 30)
        msg.justMe = Button(msg, "Just me", 56, function() Save(true) end, { "Your own version of the ad",
            "Save these words for your own posts only, so the crew's ads don't all read the same. The crew's ad is unchanged "
                .. "and nothing is sent to anyone.",
            "Put {raid}, {count}, {need}, {lf}, {sr}, {hr} or {time} in the words and they are filled in from the plan each time you post." })
        msg.justMe:SetPoint("LEFT", msg.save, "RIGHT", 3, 0)
        msg.cancel = Button(msg, "Cancel", 52, Cancel, "Close the box and keep the words as they were.")
        msg.cancel:SetPoint("LEFT", msg.save, "RIGHT", 3, 0)
        msg.reset = Button(msg, "Reset", 48, function()
            local kind = msg.kind
            local mine = msg.mine
            Cancel()
            if kind == "ad" and mine and ns.RaidSetMyAd then
                ns.RaidSetMyAd("")
            elseif kind == "ad" then
                ns.RaidSetAd("")
            else
                ns.RaidShareText(kind, "")
            end
        end, function()
            if msg.kind == "ad" and msg.mine then return "Drop your own version. You post the crew's ad again; theirs is unchanged." end
            return msg.kind == "ad" and "Drop the crew's wording. The ad is made from the plan again and keeps up as people join."
                or "Drop the crew's wording. Whisper buttons go back to the standard wording."
        end)
        msg.reset:SetPoint("LEFT", msg.cancel, "RIGHT", 3, 0)

        -- Row 2: whisper the message on this tab to one player.
        msg.to = Edit(msg, 126, 50)
        msg.to:SetPoint("BOTTOMLEFT", 12, 6)
        msg.to.hint = msg.to:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        msg.to.hint:SetPoint("LEFT", 4, 0)
        msg.to.hint:SetText("To: First Last")
        msg.to:HookScript("OnEditFocusGained", function(self) self.hint:Hide() end)
        msg.to:HookScript("OnEditFocusLost", function(self) self.hint:SetShown((self:GetText() or "") == "") end)
        local function SendTo()
            local name = TypedName(msg.to:GetText())
            if not name then return end
            local text = msg.shown or ""
            if msg.kind ~= "ad" and ns.GroupFillText then text = ns.GroupFillText(text, name) end
            if Whisper(Pretty(name), text, msg.kind) then
                msg.to:SetText("")
                msg.to:ClearFocus()
                msg.to.hint:Show()
            end
        end
        msg.to:SetScript("OnEnterPressed", ns.Safe(function() SendTo() Acted() end))
        Tip(msg.to, "Type a player's first and last name (the game needs both), then press Enter or click Whisper to send them the message on this tab, once.")
        msg.send = Button(msg, "Whisper", 76, SendTo, function()
            return { "Whisper it", "Sends the message on this tab to the name in the box, once. The saved words go out, "
                .. "not ones you're still editing. The conversation then shows on the Whispers page." }
        end)
        msg.send:SetPoint("BOTTOMRIGHT", -6, 4)
    end

    EditShared = function(kind)
        local p = ns.RaidPlan and ns.RaidPlan()
        if not p then
            ns.Print(kind == "ad" and "start a raid plan first: the ad belongs to it."
                or "start a raid plan first: without one, Whisper buttons use the standard wording.")
            return
        end
        if ns.RaidGuest(p) then ns.Print("only saved crew can change the wording.") return end
        msg.kind, msg.editing, msg.wantEdit = kind, false, true
        view = "roster"
    end
end

local function DrawRoster(p)
    local v = rosterView
    local roster = ns.RaidRoster()
    local groups = { coming = {}, maybe = {}, ingroup = {}, declined = {} }
    local archived = {}
    for _, e in ipairs(roster) do
        if e.archived and e.status ~= "ingroup" then
            archived[#archived + 1] = e
        elseif groups[e.status] then
            table.insert(groups[e.status], e)
        end
    end
    -- Linked players sit together inside each group.
    for _, g in pairs(groups) do
        table.sort(g, function(a, b)
            local ga, gb = a.group or a.name, b.group or b.name
            if ga ~= gb then return ga < gb end
            return a.name < b.name
        end)
    end
    local colorOf, nColors = {}, 0
    local items = {}
    local function heading(text, toggle)
        items[#items + 1] = { head = text, toggle = toggle }
    end
    -- Groups: the planned raid groups as a grid of boxes (no rows at all).
    -- (The rows below are only for the roster with no plan on.)
    local gridOn = (p and ns.RaidSubLayout) and true or false
    local gridH = 0
    if gridOn then
        gridH = grid.Draw(ns.RaidSubLayout(), groups.declined, archived)
    else
        grid.Hide()
        for _, st in ipairs({ "coming", "maybe", "ingroup" }) do
            if #groups[st] > 0 then
                heading("|cff" .. STATUS_COLOR[st] .. STATUS_WORD[st] .. "|r (" .. #groups[st] .. ")")
                for _, e in ipairs(groups[st]) do items[#items + 1] = { entry = e } end
            end
        end
    end
    if #groups.declined > 0 and not gridOn then
        local names = {}
        for _, e in ipairs(groups.declined) do names[#names + 1] = e.name end
        heading("|cffff5050Can't|r (" .. #names .. "): " .. table.concat(names, ", ") .. (v.showDeclined and "" or "  |cff888888Show|r"),
            function() v.showDeclined = not v.showDeclined end)
        if v.showDeclined then
            for _, e in ipairs(groups.declined) do items[#items + 1] = { entry = e } end
        end
    end
    if #archived > 0 and not gridOn then
        heading("|cff888888Archived (" .. #archived .. ")  " .. (v.showArch and "Hide" or "Show") .. "|r",
            function() v.showArch = not v.showArch end)
        if v.showArch then
            for _, e in ipairs(archived) do items[#items + 1] = { entry = e } end
        end
    end
    local n = #items
    for i = 1, n do
        local row = v.rows[i] or RosterRow(i)
        local it = items[i]
        row.toggle, row.entry, row.who = it.toggle, it.entry, it.entry and it.entry.name or nil
        local e = it.entry
        row.head:SetShown(it.head ~= nil)
        row.head:SetText(it.head or "")
        for _, w in ipairs({ row.role, row.sub, row.name, row.status, row.with, row.action }) do w:SetShown(e ~= nil) end
        row.bar:Hide()
        if e then
            -- Planned raid group: green when they're in it, amber when
            -- they're in the raid but in another group.
            local ps = e.planSub
            local subColor = (ps and e.realSub) and (ps == e.realSub and "40ff40" or "ffa000") or "ffffff"
            row.sub:SetText(ps and ("|cff" .. subColor .. ps .. "|r") or "|cff666666-|r")
            row.sub:SetShown(e.status ~= "declined" and not (e.archived and e.status ~= "ingroup"))
            row.role:SetText(e.role and ROLE_LETTER[e.role] or "|cff666666?|r")
            row.role:SetAlpha(e.guessedRole and 0.6 or 1)
            row.name:SetText(e.name)
            row.status:SetText("|cff" .. (STATUS_COLOR[e.status] or "aaaaaa")
                .. (e.me and "You" or (e.lead and "Leading") or STATUS_WORD[e.status] or e.status) .. "|r")
            row.with:SetText(e.with and ("with " .. table.concat(e.with, ", ")) or "")
            if e.group then
                if not colorOf[e.group] then
                    nColors = nColors + 1
                    colorOf[e.group] = GROUP_COLORS[(nColors - 1) % #GROUP_COLORS + 1]
                end
                local c = colorOf[e.group]
                row.bar:SetVertexColor(c[1], c[2], c[3], 0.9)
                row.bar:Show()
            end
            local inGroup = e.me or ns.API.InGroupWith(e.name)
            row.action:SetShown(not inGroup)
            row.action:SetText(e.status == "coming" and "|cff40ff40Invite|r" or "Whisper")
            if linkFrom and Key(linkFrom) == Key(e.name) then
                row.bg:SetVertexColor(1, 0.63, 0, 0.25)
            else
                row.bg:SetVertexColor(1, 1, 1, e.archived and 0.02 or (i % 2 == 0 and 0.04 or 0.01))
            end
            row.name:SetAlpha(e.archived and 0.5 or 1)
        else
            row.bg:SetVertexColor(0, 0, 0, 0)
        end
        row:Show()
    end
    for i = n + 1, #v.rows do v.rows[i]:Hide() v.rows[i].who = nil v.rows[i].entry = nil v.rows[i].toggle = nil end
    v.content:SetWidth(math.max(v.scroll:GetWidth(), 1))
    v.content:SetHeight(math.max(n * ROW_H, gridH, 1))
    v.empty:SetShown(n == 0 and not gridOn)
    local webId, webLine
    if not p and ns.WebTonight then webId, webLine = ns.WebTonight() end
    v.webUse:SetShown(webId ~= nil and n == 0 and not gridOn)
    v.empty:SetText(webLine and (webLine .. ". Click Use it to start the plan from it, or Start a raid plan above for another.") or p and "Nobody on the plan yet. Mark players Coming or Maybe from Whispers, the box below, "
        .. "or right-click a row. Anyone who says yes to a crew whisper counts as coming." or
        "No raid plan. Click Start a raid plan above. Saved friends and group members with the addon can share it.")
    if not p then linkFrom = nil end
    v.linkBar:SetShown(linkFrom ~= nil)
    v.linkBar.text:SetText(linkFrom and ("Click who " .. linkFrom .. " came with. Right-click or click here cancels.") or "")
    -- The Fill groups | Move raid bar sits on top while a plan is on.
    local top = p and 30 or 0
    v.bar:SetShown(p ~= nil)
    for _, w in ipairs(v.addRow) do w:SetShown(p ~= nil) end
    if p then
        local info = ns.RaidArrangeInfo and ns.RaidArrangeInfo()
        v.bar.move:SetText((info and info.wrong > 0) and ("|cffffa000Move raid (" .. info.wrong .. ")|r") or "Move raid")
        local waiting = #ToInvite()
        v.bar.invite:SetText(waiting > 0 and ("|cff40ff40Invite all (" .. waiting .. ")|r") or "Invite all")
        local credit, brief = {}, {}
        for i, c in ipairs(ns.RaidRecruitTally and ns.RaidRecruitTally() or {}) do
            credit[i] = ns.RaidNameColored(c.name) .. " " .. c.n
            brief[i] = ns.RaidNameColored(c.name, true) .. " " .. c.n
        end
        -- Room right of the buttons. Too little for the full names: first
        -- names, then just the word (the tooltip always has them in full).
        local room = (v.bar:GetWidth() or 0) - 302
        v.bar.credit.names = table.concat(credit, ", ")
        v.bar.credit.text:SetText("")
        for _, t in ipairs(#credit > 0 and { ": |r" .. table.concat(credit, ", "), ": |r" .. table.concat(brief, ", "), "|r" } or {}) do
            v.bar.credit.text:SetText("|cffffd100Recruited" .. t)
            if (v.bar.credit.text:GetStringWidth() or 0) <= room then break end
        end
        local cw = math.max(10, v.bar.credit.text:GetStringWidth() or 10)
        v.bar.credit:SetWidth(cw)
        v.bar.hint:SetShown(room - cw >= 305)   -- cut off otherwise; the slots' tooltips say it too
    end
    v.linkBar:ClearAllPoints()
    v.linkBar:SetPoint("TOPLEFT", 0, -2 - top)
    v.linkBar:SetPoint("TOPRIGHT", -(SIDE_W + 30), -2 - top)
    v.scroll:ClearAllPoints()
    v.scroll:SetPoint("TOPLEFT", 0, (linkFrom and -26 or -2) - top)
    v.scroll:SetPoint("BOTTOMRIGHT", -(SIDE_W + 30), 32)

    v.right:SetShown(p ~= nil)
    if not p then
        v.msg.editing, v.msg.wantEdit = false, nil   -- half-typed words don't follow you to the next plan
        return
    end
    local plan = v.plan
    local guest = ns.RaidGuest(p)
    plan.guest:SetShown(guest)
    for k, b in pairs(plan.raids) do
        b:SetShown(not guest)
        ns.Skin.SetSelected(b, p.raid == k)
    end
    if not plan.start:HasFocus() then plan.start:SetText(p.start and ns.RaidTimeText(p.start) or "") end
    if not plan.note:HasFocus() then plan.note:SetText(p.note or "") end
    if not plan.hr:HasFocus() then plan.hr:SetText(type(p.hr) == "string" and p.hr or "") end
    if plan.hr.SetEnabled then plan.hr:SetEnabled(not guest) end   -- the crew's to set: it goes in the public ad
    local prog = ns.RaidPlanProgress and ns.RaidPlanProgress()
    for role, b in pairs(plan.slots) do
        local want = prog and prog.roles and prog.roles[role] and prog.roles[role].want
        if not b:HasFocus() then b:SetText(want and tostring(want) or "") end
    end
    plan.slotsReset:SetShown(prog and prog.customSlots or false)
    for token, b in pairs(plan.classes) do
        local here = prog and prog.classes and prog.classes[token] or 0
        b:SetText(ns.ClassColored(b.class.name, token) .. (here > 0 and (" " .. here) or " |cff8080800|r"))
        b.asked:SetShown((prog and prog.askedAny and prog.askedAny[token]) and true or false)
    end
    for token, ic in pairs(plan.buffs.icons) do
        local here = (prog and prog.classes and prog.classes[token] or 0) > 0
        if ic.tex.SetDesaturated then ic.tex:SetDesaturated(not here) end
        ic.tex:SetVertexColor(here and 1 or 0.45, here and 1 or 0.45, here and 1 or 0.45)
        ic:SetAlpha(here and 1 or 0.6)
        -- Blessings: one per Paladin, so the icon says how many of the four are covered.
        if ic.count then
            local pal = prog and prog.classes and prog.classes[token] or 0
            ic.count:SetText((pal >= 4 and "|cff40ff40" or "|cffffa000") .. math.min(pal, 4) .. "/4|r")
        end
    end
    local sr = tonumber(p.sr)   -- nothing picked yet: none lit, nothing about loot in the ad
    for cnt, b in pairs(plan.loot) do ns.Skin.SetSelected(b, cnt == sr) end
    local btn = plan.endBtn
    local armed = btn.armed and btn.plan == p and btn.guest == guest and GetTime() - btn.armed < 5
    if guest then btn:SetText(armed and "|cffffa000Leave plan?|r" or "Leave plan")
    else btn:SetText(armed and "|cffffa000End for everyone?|r" or "End plan") end
    plan.startHint:SetShown(not plan.start:HasFocus() and (plan.start:GetText() or "") == "")

    local msg = v.msg
    if guest then msg.editing, msg.wantEdit = false, nil end
    for k, b in pairs(msg.tabs) do ns.Skin.SetSelected(b, msg.kind == k) end
    local kind = msg.kind
    local info = ns.RaidAdInfo()
    -- shown: the words that go out now. custom: the crew set them.
    local shown, custom, by
    if kind == "ad" then
        shown = info and info.text or ""
        custom = info and info.custom or false
        msg.mine = (info and info.mine and not guest) and true or false
        -- Your own version opens with its {fill-ins}, not the numbers they became.
        msg.template = msg.mine and info.myText or nil
        by = (msg.mine and "Your own version: only you post this.") or (custom and "The crew's wording.")
            or "Made from the plan; keeps up as people join."
    else
        msg.mine = false
        local t, who, when = ns.RaidSharedText(kind)
        custom = t ~= nil
        -- No crew wording: the offer is made from the plan, like the ad.
        local made = (not t and kind == "offer" and ns.RaidOfferText and ns.RaidUseShared and ns.RaidUseShared())
            and ns.RaidOfferText(true) or nil
        shown = t or made or (ns.GroupText and ns.GroupText(kind)) or ""
        msg.template = made and ns.RaidOfferText() or nil
        by = t and ((who or "?") .. "'s wording for the crew, sent " .. Age(when) .. ".")
            or (made and "Made from the plan; keeps up as people join. Each player is told the role you need from them.")
            or "The standard wording, until your crew writes its own with Edit."
    end
    shown = tostring(shown or "")
    msg.shown, msg.custom = shown, custom
    local starting = msg.wantEdit and not guest
    msg.wantEdit = nil
    if starting then msg.editing, msg.orig = true, shown end
    local editing = msg.editing and true or false
    msg.text:SetShown(not editing)
    msg.box:SetShown(editing)
    if starting then
        -- Open with the words on screen in it, cursor at the end.
        msg.box:SetMaxLetters((kind == "ad" and (msg.mine and 200 or 140)) or 150)
        -- The plan-made offer opens with {need} in it, so saved words still name each player's role.
        msg.box:SetText(msg.template or shown)
        msg.orig = msg.box:GetText() or shown   -- what the box really holds (it may have cut long words)
        msg.box:SetFocus()
        if msg.box.SetCursorPosition then msg.box:SetCursorPosition(#msg.orig) end
    end
    msg.text:SetText((shown:gsub("|", "||")))
    if editing then
        by = (kind == "ad" and msg.mine and "Enter saves your own version. {raid} {count} {need} {lf} {sr} {hr} {time} are filled in.")
            or (kind == "ad" and "Enter saves it for the crew. Just me keeps it to your own posts.")
            or "Enter saves it for the crew, for this raid. {need}, {role} and {dungeon} are filled in for each player."
    elseif guest then
        by = "Only saved crew can change the wording. You can still send it."
    end
    msg.by:SetText(by or "")
    msg.editBtn:SetShown(not editing and not guest)
    msg.save:SetShown(editing)
    msg.cancel:SetShown(editing)
    msg.reset:SetShown(editing and (custom or msg.mine))
    local justMe = editing and kind == "ad" and not msg.mine and ns.RaidSetMyAd ~= nil
    msg.justMe:SetShown(justMe)
    msg.cancel:ClearAllPoints()
    msg.cancel:SetPoint("LEFT", justMe and msg.justMe or msg.save, "RIGHT", 3, 0)
    local adRow = kind == "ad" and not editing
    msg.post:SetShown(adRow)
    msg.chan:SetShown(adRow)
    if adRow then
        local adArmed = strip.post.armed and GetTime() - strip.post.armed < 5
        msg.post:SetText(adArmed and "|cffffa000Anyway?|r" or (info and info.mateRecent and "|cffffa000Post ad|r" or "Post ad"))
        local more = info and info.channel and #(info.also or {}) or 0
        msg.chan:SetText(info and info.channel and (msg.ChanShort(info.channelName or info.channel) .. (more > 0 and (" +" .. more) or ""))
            or "|cffff6060no channel|r")
    end
end

---------------------------------------------------------------------------
-- Wiring
---------------------------------------------------------------------------
function ns.GroupRaidAttach(o, f)
    outer, find = o, f
    BuildHead()
    BuildStrip()
    BuildTalk()
    BuildRoster()
    if ns.BuildRaidLoot then
        lootView = ns.BuildRaidLoot(outer, { button = Button, label = Label, tip = Tip, edit = Edit })
    end
    for _, fr in ipairs({ head, strip, talkView, rosterView }) do ns.Skin.Fonts(fr, 3) end
    ns.Skin.Font(strip.count, 18)
    outer:SetScript("OnHide", function()
        HideMenu()
        ns.RaidCopyNamesHide()
        ns.RaidPlayerLinksHide()
        talkView.held, find.held = {}, {}   -- opened again under the mouse: no old gaps
    end)
end

-- Open a player's conversation in Whispers.
function ns.GroupRaidOpenTalk(name)
    if not name then return end
    SelectTalk(Pretty(name))
    if ns.CrewTalkFetch then ns.CrewTalkFetch(name) end
    SetView("talk")
    if ns.ShowTab then pcall(ns.ShowTab, "group") end
    if ns.RefreshGroupPanel then ns.RefreshGroupPanel() end
end

-- "See all" on the posts beside Whispers.
function ns.GroupRaidOpenFind() SetView("find") end

function ns.OpenRaidLoot()
    if not ns.BuildRaidLoot then return end
    SetView("loot")
    if ns.ShowTab then ns.ShowTab("group") end
end

function ns.RaidPlanChanged()
    Changed()
    if ns.InvalidateGroupFeed then ns.InvalidateGroupFeed() end
end

-- Called after the sample contacts and marks are gone, while their names
-- are still guarded. No old row or reply may target a former test player.
function ns.ClearRaidTestSelection()
    HideMenu()
    for k in pairs(ns.testPlayers) do drafts[k] = nil end
    if ns.IsTestPlayer(linkFrom) then linkFrom = nil end
    if ns.IsTestPlayer(selected) then
        selected = nil
        if talkView then
            talkView.drawnTalk = nil
            talkView.smf:Clear()
            talkView.reply:ClearFocus()
            talkView.reply:SetText("")
            talkView.right:Hide()
        end
    end
    if rosterView and ns.IsTestPlayer(rosterView.add:GetText()) then rosterView.add:SetText("") end
    for _, rows in ipairs({ talkView and talkView.people or {}, rosterView and rosterView.rows or {} }) do
        for _, row in ipairs(rows) do
            if ns.IsTestPlayer(row.who) then
                row.who, row.entry = nil, nil
                row:Hide()
            end
        end
    end
    Acted()
end

function ns.GroupRaidRefresh()
    if not outer then return end
    local p = ns.RaidPlan and ns.RaidPlan()
    local planOn = p ~= nil
    local wide = (outer:GetWidth() or 0) >= WIDE
    -- It opens on Whispers. With no raid plan, nobody asked yet and no room
    -- for the posts beside it, that's empty: start on Find people then.
    if not firstView then
        firstView = true
        if view == "talk" and not selected and not planOn and not wide and #People() == 0 then view = "find" end
    end
    local beside = view == "talk" and wide   -- the posts sit to the right of the conversation
    find.side = beside
    local top = HEAD_H + (planOn and STRIP_H or 0)
    local sig = table.concat({ dirty, view, tostring(planOn), math.floor(GetTime() / 5),
        ns.CrewTalkList and #ns.CrewTalkList() or 0, math.floor(outer:GetWidth()), math.floor(outer:GetHeight()),
        tostring(TalkHover()) }, "|")
    for _, fr in ipairs({ find, talkView, rosterView }) do
        fr:ClearAllPoints()
        fr:SetPoint("TOPLEFT", 0, -top)
        fr:SetPoint("BOTTOMRIGHT", 0, 0)
    end
    if beside then
        talkView:SetPoint("BOTTOMRIGHT", -(POSTS_W + 4), 0)
        find:SetPoint("TOPLEFT", outer, "TOPRIGHT", -POSTS_W, -top)
    end
    find:SetShown(view == "find" or beside)
    talkView:SetShown(view == "talk")
    rosterView:SetShown(view == "roster")
    strip:SetShown(planOn and view ~= "loot")
    -- The loot rows are redrawn when something changed (and every 5 seconds,
    -- for item names still loading); every second only while a roll counts down.
    if lootView then
        lootView:SetShown(view == "loot")
        if view == "loot" and (sig ~= drawnSig or ns.RaidLoot.Rolling()) then ns.RefreshRaidLoot() end
    end
    if sig == drawnSig then return end
    drawnSig = sig
    DrawHead(planOn)
    local prog = planOn and ns.RaidPlanProgress() or nil
    if planOn then DrawStrip(p, prog) end
    if view == "talk" then DrawTalk() elseif view == "roster" then DrawRoster(p) end
end

-- Crew data changed (Group.lua's ns.CrewChanged also redraws Find people).
local oldCrewChanged = ns.CrewChanged
function ns.CrewChanged()
    Changed()
    if oldCrewChanged then oldCrewChanged() end
end

-- The crew switches, shared by Poogey Tools' Settings page (Raid crew) and
-- Poogey Raid's Crew settings, so both show the same rows and tooltips.
-- kind "row": a text box (get/set strings); kind "check": a tick box.
function ns.CrewSettingsList()
    local cmd = ns.CREW_CMD or "/poogey crew"
    return {
        { kind = "note", label = "Group members with the addon share the raid plan, loot and who was asked. Recruiting text, "
            .. "and ending a plan someone else started, are for friends added below." },
        { kind = "row", label = "Crew", tip = "First and last names, separated by commas (Kel Smith, Dupp Jones). Press Enter to save. Same as " .. cmd .. " add <first last>. "
            .. "Add each other to share plans before you're grouped, and recruiting text.",
            get = function() return ns.CrewMembersText and ns.CrewMembersText() or "" end,
            set = function(v) if ns.CrewSetMembersText then ns.CrewSetMembersText(v) end end },
        { kind = "check", label = "People in my group or raid who run the addon join my crew while we're grouped",
            get = function() return ns.CrewAutoGroup and ns.CrewAutoGroup() or false end,
            set = function(v) if ns.CrewSetAutoGroup then ns.CrewSetAutoGroup(v) end end,
            tip = "On: no need to add them. Anyone in your party or raid running Poogey Tools or Poogey Raid shares the raid plan, "
                .. "loot and who-was-asked with you until one of you leaves the group. Off: only the names above." },
        { kind = "check", label = "Share everyone I whisper with my crew (not just whispers from Find people buttons)",
            get = function() return ns.CrewSharing and ns.CrewSharing() or false end,
            set = function(v) if ns.CrewSetSharing then ns.CrewSetSharing(v) end end,
            tip = "On: your crew sees who you whispered in the last 2 hours and whether they said yes or no (the words only for "
                .. "recruiting chats, see the next box). Left out: your own characters, Trade customers, enchant whispers, "
                .. "and anything while you're clocked in." },
        { kind = "check", label = "Share my whispers with players I'm recruiting (the words, not just who)",
            get = function() return ns.CrewTalkSharing and ns.CrewTalkSharing() or false end,
            set = function(v) if ns.CrewTalkSetSharing then ns.CrewTalkSetSharing(v) end end,
            tip = "On: your saved crew reads your whispers with players from Find people buttons, the raid plan's roster, and people "
                .. "answering the raid ad, and you read theirs. Other chats, guildmates, Trade customers and anything while "
                .. "you're clocked in are never shared. Off: also takes your lines off their screens." },
        { kind = "check", label = "Use my crew's offer and ask-to-join wording while a raid plan is on",
            get = function() return ns.RaidUseShared and ns.RaidUseShared() or false end,
            set = function(v) if ns.RaidSetUseShared then ns.RaidSetUseShared(v) end end,
            tip = "On: when someone in your crew sends new wording (" .. (ns.RAID_CMD or "/poogey raid") .. " offer <text>), your "
                .. "Whisper buttons use it until the raid plan ends. Off: always the standard wording." },
        { kind = "check", label = "Invite people I offered a spot when they say yes",
            get = function() return ns.GroupAutoInvite and ns.GroupAutoInvite() or false end,
            set = function(v) if ns.GroupSetAutoInvite then ns.GroupSetAutoInvite(v) end end,
            tip = "On: when someone you whispered an offer to (in the last 10 minutes) answers with a short yes, like \"inv\", "
                .. "\"yes pls\" or \"sure\", they're invited once. Nobody else is ever auto-invited from Raid Builder. Off: you invite them yourself." },
    }
end
