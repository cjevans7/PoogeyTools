-- PoogeyTools: the Leveling arrow
-- A small arrow on screen that points at the place for what you have to do
-- now on your Leveling route: the trainer, auction house, vendor or bank. It
-- moves on by itself when that's done. Our own frame: it never touches the
-- game's map pin or another addon's arrow, and it only shows the way, in a
-- straight line. Places are plain data in LevelPlaces.lua (classic NPCs).
-- Saved per character: c.levelArrow = the profession it follows, nil = off.
-- Its spot is settings.levelArrowWindow = { point, relative point, x, y }.

local _, ns = ...
local api = ns.API
local L = ns.Leveling

local NEAR = 8           -- yards: you're there
local TURN = 0.04        -- seconds between turns of the arrow
local LOOK = 0.5         -- seconds between looks at what has changed
local ART = "Interface\\AddOns\\PoogeyTools\\LevelArrow"

---------------------------------------------------------------------------
-- Places
---------------------------------------------------------------------------
local npcs
local function Npcs()
    if npcs then return npcs end
    npcs = {}
    for _, line in ipairs(ns.LEVEL_PLACES and ns.LEVEL_PLACES.npc or {}) do
        for id, side, cont, x, y, map, name in line:gmatch("(%d+),(%u),(%d+),(%-?%d+),(%-?%d+),(%d+),([^;]+);") do
            npcs[tonumber(id)] = { side = side, cont = tonumber(cont), x = tonumber(x), y = tonumber(y),
                map = tonumber(map), name = name }
        end
    end
    return npcs
end

-- Who can help with a task: { [npc id] = how many of its items they have }.
local function Candidates(prof, place)
    local all, out = ns.LEVEL_PLACES, {}
    if not all then return out end
    local function Add(ids)
        for id in tostring(ids or ""):gmatch("%d+") do
            id = tonumber(id)
            out[id] = (out[id] or 0) + 1
        end
    end
    if place.kind == "trainer" then
        for id, cap in ((all.trainer and all.trainer[prof]) or ""):gmatch("(%d+):(%d+)") do
            if tonumber(cap) >= place.cap then out[tonumber(id)] = 1 end
        end
    elseif place.kind == "sold" then
        for _, it in ipairs(place.items) do Add(all.sold and all.sold[it.id]) end
    elseif place.kind == "npc" then
        Add(place.ids)
    else
        Add(all[place.kind])
    end
    return out
end

-- The best place for a task: on your continent first, then who has the most
-- of what you need, then the nearest.
local function BestPlace(prof, task)
    if not task or not task.place then return nil end
    local side = (UnitFactionGroup("player") or ""):sub(1, 1)
    local px, py, cont = api.PlayerSpot()
    local best, score
    for id, n in pairs(Candidates(prof, task.place)) do
        local p = Npcs()[id]
        if p and (p.side == "B" or p.side == side) then
            local here = cont == p.cont
            local far = here and px and math.sqrt((p.x - px) ^ 2 + (p.y - py) ^ 2) or 99999
            local s = (here and 1e9 or 0) + n * 1e6 - far - id / 1e6
            if not score or s > score then best, score = p, s end
        end
    end
    return best
end

local now = {}          -- the arrow's: task, key, cont, place

local function Following()
    local p = ns.db and ns.CurrentChar().levelArrow
    return type(p) == "number" and L.PROF_NAME[p] and p or nil
end

-- What a place was picked for. Another kind of place, or other items (another
-- vendor may have the rest), means picking again; fewer of the same doesn't.
local function TaskKey(prof, step, task)
    local place = task.place
    local key = prof .. "|" .. (step and step.r and step.r.id or 0) .. "|" .. task.key .. "|" .. (place and place.kind or "")
    if place and place.kind == "sold" then
        for _, it in ipairs(place.items) do key = key .. "|" .. it.id end
    end
    return key
end

local function PlaceName(p, task)
    local zone = api.MapName(p.map)
    local who = task.place.kind == "auction" and "Auction house" or task.place.kind == "bank" and "Bank" or p.name
    return who .. (zone and (", " .. zone) or "")
end

-- For the page: "Zamja, Orgrimmar", or nil.
function ns.LevelPlaceText(prof, step, task)
    if not task.place then return nil end
    -- The arrow's own pick when it's on this very task.
    local p = Following() == prof and now.key == TaskKey(prof, step, task) and now.place or BestPlace(prof, task)
    return p and PlaceName(p, task) or nil
end

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------
local win
local lastSig

-- What the task is, short enough for two lines.
local function TaskText(t)
    local i = t.items and #t.items > 0 and t.items[1]
    if i and (t.key == "auction" or t.key == "vendor" or t.key == "bank" or t.key == "first") then
        local info = ns.BankItemInfo and ns.BankItemInfo(i.id) or {}
        local verb = t.key == "bank" and "Get " or t.key == "first" and "Craft " or "Buy "
        return verb .. i.n .. " " .. (info.name or "...") .. (#t.items > 1 and (" and " .. (#t.items - 1) .. " more") or "")
    end
    return t.text
end

-- Looks again at what to do, when something it depends on has changed.
local function Look()
    local prof = Following()
    if not prof then return end
    local skills = api.ProfessionSkills()
    local k = skills and skills[prof]
    local _, inv = nil, 0
    if ns.InvOf then _, inv = ns.InvOf(ns.CharKey()) end
    local a, b, c = L.Versions()
    local _, _, cont = api.PlayerSpot()
    local route = k and L.SavedRoute(prof, k[1])
    local sig = table.concat({ prof, k and k[1] or 0, k and k[2] or 0, inv or 0, a, b, c, tostring(cont), tostring(skills ~= nil), tostring(route), route and route.stop or 0 }, "|")
    if sig == lastSig then return end
    lastSig = sig

    local stop, task, step = L.TaskNow(prof)
    local key = task and TaskKey(prof, step, task) or nil
    -- The same place until the task is done, also when another gets nearer or
    -- the game stops saying where you are (a dungeon).
    if key ~= now.key or not now.place or (cont and cont ~= now.cont) then
        now.place, now.cont = BestPlace(prof, task), cont
    end
    now.key, now.task = key, task
    if not k then
        win.text:SetText(skills and "This character doesn't have " .. L.ProfName(prof) or "Waiting for the game...")
    elseif not stop then
        win.text:SetText("Open Leveling to make a route")
    elseif not task then
        win.text:SetText(k[1] >= stop and ("|cff40ff40" .. L.ProfName(prof) .. " " .. stop .. " reached|r") or "Nothing to do")
    else
        local text = TaskText(task)
        if task.place and task.key == "learn" .. (step and step.r and step.r.id or 0) then
            text = "Learn " .. (api.SpellName(step.r.id) or "the recipe")
        end
        win.text:SetText(text)
    end
    win.place:SetText(now.place and PlaceName(now.place, task) or "")
    win.far:SetText("")
    win.lastFar = nil
end

-- Turns the arrow and counts the yards.
local function Turn()
    local p = now.task and now.place
    local x, y, cont = nil, nil, nil
    if p then x, y, cont = api.PlayerSpot() end
    local text, show = "", false
    if p and x and cont == p.cont then
        local north, west = p.x - x, p.y - y
        local far = math.sqrt(north * north + west * west)
        if far <= NEAR then
            text = "|cff40ff40You're here|r"
        else
            local facing = api.Facing()
            if facing then
                win.arrow:SetRotation(math.atan2(west, north) - facing)
                show = true
            end
            text = math.floor(far + 0.5) .. " yards"
        end
    elseif p then
        text = x and "on another continent" or "no arrow in here"
    end
    win.arrow:SetShown(show)
    if text ~= win.lastFar then
        win.lastFar = text
        win.far:SetText(text)
    end
end

local function Place()
    local pos = ns.db.settings.levelArrowWindow
    win:ClearAllPoints()
    if type(pos) == "table" and type(pos[1]) == "string" and type(pos[2]) == "string"
            and type(pos[3]) == "number" and type(pos[4]) == "number" then
        win:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        win:SetPoint("TOP", UIParent, "TOP", 0, -150)
    end
end

local function Build()
    win = CreateFrame("Frame", "PoogeyToolsLevelArrowFrame", UIParent)
    win:SetSize(230, 108)
    win:SetFrameStrata("MEDIUM")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", ns.Safe(function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        ns.db.settings.levelArrowWindow = { point, rel, x, y }
    end))
    win.arrow = win:CreateTexture(nil, "ARTWORK")
    win.arrow:SetSize(50, 50)
    win.arrow:SetPoint("TOP", 0, -4)
    if win.arrow:SetTexture(ART) == false then win.arrow:SetTexture("Interface\\Minimap\\MinimapArrow") end
    win.arrow:SetVertexColor(1, 0.82, 0)
    win.arrow:Hide()
    local function Line(y, font, r, g, b)
        local fs = win:CreateFontString(nil, "OVERLAY", font)
        ns.Skin.Font(fs)
        fs:SetPoint("TOP", 0, y)
        fs:SetWidth(226)
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        fs:SetShadowOffset(1, -1)
        fs:SetTextColor(r, g, b)
        return fs
    end
    win.text = Line(-58, "GameFontHighlight", 1, 1, 1)
    win.place = Line(-75, "GameFontHighlightSmall", 0.8, 0.8, 0.8)
    win.far = Line(-90, "GameFontHighlightSmall", 1, 0.82, 0)

    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetSize(18, 18)
    close:SetPoint("TOPRIGHT", 0, 0)
    close:SetScript("OnClick", ns.Safe(function() ns.LevelArrowSet(nil) end))
    close:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Hide the arrow. Show arrow in Leveling brings it back.", 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    close:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Close(close)

    win:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Leveling arrow", 1, 0.82, 0)
        if now.task then
            GameTooltip:AddLine(now.task.text, 1, 1, 1, true)
            for _, it in ipairs(now.task.items or {}) do
                local i = ns.BankItemInfo and ns.BankItemInfo(it.id) or {}
                GameTooltip:AddLine(it.n .. " x " .. (i.name or "..."), 0.8, 0.8, 0.8)
            end
            if now.task.note then GameTooltip:AddLine(now.task.note, 0.7, 0.7, 0.7, true) end
        end
        GameTooltip:AddLine("It points in a straight line, not around walls. Drag to move it. Learned a recipe and it didn't notice? Open the profession's window once.",
            0.5, 0.5, 0.5, true)
        GameTooltip:Show()
    end)
    win:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local turn, look = 0, 0
    local update = ns.Safe(function(dt)
        turn, look = turn + dt, look + dt
        if look >= LOOK then look = 0; Look() end
        if turn >= TURN then turn = 0; Turn() end
    end)
    win:SetScript("OnUpdate", function(_, dt) update(dt) end)
    win:Hide()
    Place()
end

function ns.RefreshLevelArrow()
    if not ns.db then return end
    if not Following() then
        if win then win:Hide() end
        return
    end
    if not win then Build() end
    lastSig, now.key, now.place = nil, nil, nil
    win:Show()
    Look()
end

-- Follow this profession's route, or nil to hide the arrow.
function ns.LevelArrowSet(prof)
    ns.CurrentChar().levelArrow = prof
    ns.RefreshLevelArrow()
    if ns.RefreshUI then ns.RefreshUI() end
end
function ns.LevelArrowProf() return Following() end

-- Back to its first spot (/poogey resetwindows).
function ns.LevelArrowReset()
    ns.db.settings.levelArrowWindow = nil
    if win then Place() end
end

ns.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(3, ns.Safe(ns.RefreshLevelArrow)) end)
