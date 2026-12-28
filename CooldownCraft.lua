-- Poogey Tools: make it from the "Cooldowns ready" box
-- A left click on a line of that box (Notify.lua) makes the thing: the
-- game's own profession window opens on the recipe and one is crafted, both
-- during YOUR click (this client refuses crafting from a timer). Nothing here
-- ever crafts from an event, and a failed click is never repeated for you.
--
-- The Salt Shaker is an item, and addon code can't use items. So while your
-- mouse is on its line, a secure button lies over that line and your click
-- uses the shaker (same idea as TradeClick.lua).

local ADDON_NAME, ns = ...
local api = ns.API

local MOONCLOTH, ARCANITE = 18560, 17187
local FREE_TRANSMUTE = 25146       -- Transmute: Elemental Fire has no cooldown
local COVER_NAME = "PoogeyToolsCooldownItemButton"
local WATCH_FOR = 2                -- seconds a cast gets to start
local FRESH = 0.5                  -- a line that only just appeared ignores clicks

-- What an item with a cooldown uses up, for "you're missing ...".
local ITEM_MATS = {
    [15846] = { { id = 8150, name = "Deeprock Salt", count = 1 } },   -- Salt Shaker
}

-- A transmute without a cooldown is always "ready": the box skips it.
function ns.IsFreeTransmute(cd)
    return cd.spellID == FREE_TRANSMUTE or cd.name == api.SpellName(FREE_TRANSMUTE)
end

-- The recipe id behind a saved cooldown. Older saved data has none: the two
-- usual ones are known by name, the rest after opening the profession once.
local function RecipeID(cd)
    if type(cd.spellID) == "number" then return cd.spellID end
    for _, id in ipairs({ MOONCLOTH, ARCANITE }) do
        if api.SpellName(id) == cd.name then return id end
    end
    return nil
end

-- What a click on this line makes. The tooltip and the click both ask here,
-- so they always agree. Returns { name, spellID or itemID }, or nil and why:
-- "other" (another character's), "pick" (which transmute?), "unread" (the
-- profession hasn't been opened yet), "gone" (not ready any more).
local function Resolve(line)
    if line.key ~= ns.CharKey() then return nil, "other" end
    local c, now = ns.CurrentChar(), time()
    local transmute = line.name == "Transmute"
    local ready, count, only = {}, 0, nil
    for key, cd in pairs(type(c.cooldowns) == "table" and c.cooldowns or {}) do
        if cd.readyAt <= now then
            if transmute then
                if cd.name:find("^Transmute") and not ns.IsFreeTransmute(cd) then
                    ready[cd.name], count, only = cd, count + 1, cd
                end
            elseif cd.name == line.name then
                local itemID = type(key) == "string" and tonumber(key:match("^item:(%d+)$"))
                if itemID then return { name = cd.name, itemID = itemID } end
                only = cd
            end
        end
    end
    if not only then return nil, "gone" end
    local cd = only
    if transmute then
        -- The one you made last, else Arcanite, else the only one you have.
        cd = c.lastTransmute and ready[c.lastTransmute]
        if not cd then
            for _, r in pairs(ready) do
                if RecipeID(r) == ARCANITE then cd = r end
            end
        end
        if not cd then
            if count > 1 then return nil, "pick" end
            cd = only
        end
    end
    local id = RecipeID(cd)
    if not id then return nil, "unread", cd.name end
    return { name = cd.name, spellID = id }
end

local function MatsOf(what)
    if what.itemID then return ITEM_MATS[what.itemID] end
    return api.RecipeMats(what.spellID)
end

local function InBags(id)
    if not (api.ItemCount and id) then return nil end
    local ok, n = pcall(api.ItemCount, id)
    if ok and not api.IsSecret(n) and type(n) == "number" then return n end
    return nil
end

-- "Felcloth (0 of 2 in your bags)" for everything your bags lack, or nil when
-- nothing is known to be missing (the game then has the last word).
local function Missing(what)
    local short = {}
    if what.itemID and InBags(what.itemID) == 0 then short[1] = "the " .. what.name end
    for _, m in ipairs(MatsOf(what) or {}) do
        local have = InBags(m.id)
        if have and have < m.count then
            short[#short + 1] = string.format("%s (%d of %d in your bags)", m.name, have, m.count)
        end
    end
    return #short > 0 and table.concat(short, ", ") or nil
end

local function WhyNot(line, why, name)
    if why == "other" then
        return line.name .. " is ready on " .. ns.CharFullName(line.c, line.key) .. ": log in there to make it."
    elseif why == "pick" then
        return "you know more than one transmute. Make the one you want by hand once; after that a click here makes that one."
    elseif why == "unread" then
        return "open the profession window for " .. name .. " once, then a click here makes it."
    end
    return line.name .. " isn't ready any more."
end

-- Tooltip lines for a row: what a click does, and the mats (or nil).
function ns.CraftCooldownTip(line)
    local what, why, name = Resolve(line)
    if not what then
        local text = WhyNot(line, why, name)
        return text:sub(1, 1):upper() .. text:sub(2)
    end
    local mats = {}
    for _, m in ipairs(MatsOf(what) or {}) do
        local have = InBags(m.id)
        local text = m.count .. " " .. m.name
        if have then
            text = (have < m.count and "|cffff7070" or "|cff40ff40") .. text .. " (you have " .. have .. ")|r"
        end
        mats[#mats + 1] = text
    end
    local uses = #mats > 0 and "Uses " .. table.concat(mats, ", ") .. "." or nil
    if what.itemID then return "Click: use the " .. what.name .. " now.", uses end
    return "Click: make 1 " .. what.name .. " now. The game's profession window opens with it.", uses
end

---------------------------------------------------------------------------
-- After a click: did a cast start? Quiet when it did, one line when not.
---------------------------------------------------------------------------
local watch            -- { name, spellID (nil for an item), said, blocked }

local function Finish(result)
    ns.lastCraftInfo = watch.name .. ": " .. result   -- for /poogey debug
    watch = nil
end

local function Failed(w)
    if watch ~= w then return end
    Finish(w.blocked and "blocked by the game" or w.said or "no cast started")
    if w.blocked then
        ns.Print("the game blocked making " .. w.name .. " from here. Make it from the profession window.")
    elseif w.said then
        ns.Print(w.name .. " wasn't made. The game said: " .. w.said)
    else
        ns.Print(w.name .. " didn't start. Click it once more.")
    end
end

local function Watch(what)
    local w = { name = what.name, spellID = what.spellID }
    watch = w
    C_Timer.After(WATCH_FOR, ns.Safe(function() Failed(w) end))
    return w
end

local function CastSeen(_, unit, _, spellID)
    if not watch or api.IsSecret(unit) or unit ~= "player" then return end
    if watch.spellID and not api.IsSecret(spellID) and spellID ~= watch.spellID then return end
    Finish("cast started")
end
ns.On("UNIT_SPELLCAST_START", CastSeen)
ns.On("UNIT_SPELLCAST_SUCCEEDED", CastSeen)

-- The game's red error text ("Requires Moonwell") is the best reason there
-- is. A moment's grace, in case the cast starts anyway.
ns.On("UI_ERROR_MESSAGE", function(_, a, b)
    local w = watch
    if not w or w.said then return end
    local text = type(b) == "string" and b or a
    if api.IsSecret(text) or type(text) ~= "string" or text == "" then return end
    w.said = text
    C_Timer.After(0.4, ns.Safe(function() Failed(w) end))
end)
local function Blocked(_, addon)
    if watch and addon == ADDON_NAME then watch.blocked = true end
end
ns.On("ADDON_ACTION_BLOCKED", Blocked)
ns.On("ADDON_ACTION_FORBIDDEN", Blocked)

---------------------------------------------------------------------------
-- The click. Call ONLY from a left click on a row.
---------------------------------------------------------------------------
function ns.CraftCooldown(line)
    if watch then return end           -- the last click is still on its way
    local what, why, name = Resolve(line)
    if not what then
        ns.Print(WhyNot(line, why, name))
        if why == "gone" then ns.RefreshReadyBox() end
        return
    end
    if api.InCombat() then
        ns.Print("can't make " .. what.name .. " in combat.")
        return
    end
    if api.IsCasting() then
        ns.Print("you're already casting something. Click again when it's done.")
        return
    end
    local short = Missing(what)
    if short then
        ns.Print("can't make " .. what.name .. ", you're missing: " .. short .. ".")
        return
    end
    if what.itemID then
        -- The secure button wasn't over the line (it only gets there when the
        -- mouse moves onto it out of combat).
        ns.Print("move the mouse off the " .. what.name .. " line and back, then click it.")
        return
    end
    -- Another transmute can have started the cooldown they share.
    local left = ns.CraftCooldownLeft(what.name, what.spellID)
    if left then
        ns.Print(what.name .. " isn't ready yet: " .. ns.FormatRemaining(left) .. " left.")
        ns.RefreshReadyBox()
        return
    end
    local w = Watch(what)              -- first: an error can come during the call
    if not api.CraftOne(what.spellID) and watch == w then
        watch = nil
        ns.lastCraftInfo = what.name .. ": the game has no way to craft from a click"
        ns.Print("the game didn't take that. Make " .. what.name .. " from the profession window.")
    end
end

-- True while a row only just appeared or changed under the mouse.
function ns.CooldownRowFresh(row)
    return GetTime() - (row.freshAt or 0) < FRESH
end

---------------------------------------------------------------------------
-- Salt Shaker: the secure button over its line. Parented to UIParent and
-- placed by numbers, so the box never becomes protected. Only set up, moved
-- or hidden out of combat.
---------------------------------------------------------------------------
local cover, owner, ownerLk, atX, atY, using

local function Disarm()
    if not cover or not owner or api.InCombat() then return end
    owner:UnlockHighlight()
    owner = nil
    cover:SetAttribute("type", nil)
    cover:Hide()
end

local function CreateCover()
    cover = CreateFrame("Button", COVER_NAME, UIParent, "SecureActionButtonTemplate")
    cover:Hide()
    cover:SetFrameStrata("LOW")        -- the box's own
    cover:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    cover:RegisterForDrag("LeftButton")
    cover:SetAttribute("useOnKeyDown", false)   -- or a drag would use it
    -- "type" is only set for a left click, just before the game acts on it.
    cover:SetScript("PreClick", ns.Safe(function(self, button)
        using = nil
        if api.InCombat() then return end
        self:SetAttribute("type", nil)
        local line = owner and owner.line
        if button ~= "LeftButton" or not line or line.lk ~= ownerLk or owner:GetParent().dragged
            or ns.CooldownRowFresh(owner) or watch or api.IsCasting() then return end
        local what = Resolve(line)
        if not (what and what.itemID) or Missing(what) then return end
        self:SetAttribute("item", "item:" .. what.itemID)
        self:SetAttribute("type", "item")
        using = true
        Watch(what)
    end))
    cover:SetScript("PostClick", ns.Safe(function(_, button)
        -- Not used: the line's own click says why (or hides it, right-click).
        if not using and owner then owner:GetScript("OnClick")(owner, button) end
        using = nil
    end))
    cover:SetScript("OnMouseDown", ns.Safe(function()
        if owner then owner:GetScript("OnMouseDown")(owner) end
    end))
    cover:SetScript("OnDragStart", ns.Safe(function()
        if not owner then return end
        cover.dragging = true
        owner:GetScript("OnDragStart")(owner)
    end))
    cover:SetScript("OnDragStop", ns.Safe(function()
        if not cover.dragging then return end
        cover.dragging = nil
        if owner then owner:GetScript("OnDragStop")(owner) end
        Disarm()
    end))
    cover:SetScript("OnEnter", ns.Safe(function()
        if owner then owner:GetScript("OnEnter")(owner) end
    end))
    cover:SetScript("OnLeave", ns.Safe(function()
        GameTooltip:Hide()
        if not cover.dragging then Disarm() end
    end))
    -- The line went away, moved or shows something else: out of the way.
    cover:SetScript("OnUpdate", ns.Safe(function()
        if cover.dragging or not owner or api.InCombat() then return end
        if not owner:IsVisible() or not owner.line or owner.line.lk ~= ownerLk
            or owner:GetLeft() ~= atX or owner:GetBottom() ~= atY then
            Disarm()
        end
    end))
end

-- The mouse came onto a line. Does nothing unless it's your own Salt Shaker.
function ns.CooldownRowEnter(row)
    if api.InCombat() or owner == row or not row.line or row.line.more then return end
    local what = Resolve(row.line)
    if not (what and what.itemID) then return end
    local x, y, w, h = row:GetLeft(), row:GetBottom(), row:GetWidth(), row:GetHeight()
    if not (x and y and w and h) then return end
    if not cover then CreateCover() end
    Disarm()
    local scale = row:GetEffectiveScale() / UIParent:GetEffectiveScale()
    owner, ownerLk, atX, atY = row, row.line.lk, x, y
    cover:SetFrameLevel(row:GetFrameLevel() + 5)
    cover:ClearAllPoints()
    cover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x * scale, y * scale)
    cover:SetSize(w * scale, h * scale)
    cover:Show()
    row:LockHighlight()
end

-- Fires just before the game locks secure buttons for the fight.
ns.On("PLAYER_REGEN_DISABLED", function()
    if cover and cover.dragging and owner then
        cover.dragging = nil
        owner:GetScript("OnDragStop")(owner)
    end
    Disarm()
end)
