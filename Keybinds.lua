-- PoogeyTools: Copy key bindings to your linked account
-- One way and on request only: `/poogey keybinds send` on the account whose
-- keys are right sends every bound key to the linked account that's online.
-- That account asks before replacing anything, keeps a backup for
-- `/poogey keybinds undo`, and waits until you're out of combat.
-- Nothing is ever sent automatically, so two accounts can't keep
-- overwriting each other.
--
-- Bindings go over the wire key by key ("SHIFT-1" -> "ACTIONBUTTON1",
-- "F" -> "CLICK BT4Button5:LeftButton", "Q" -> "MACRO Heal"...), so keys
-- bound to spells, macros and action bar addons travel too, not only the
-- commands on the Key Bindings screen.

local _, ns = ...
local api = ns.API

local MIN_KEYS = 10       -- refuse a set this small: it's garbled, not real
local MAX_KEYS = 2000     -- and one this big

---------------------------------------------------------------------------
-- Which keys to look at. GetBindingAction needs a key name to ask about,
-- so this lists every ordinary key with every modifier combination. Keys
-- bound to Key Bindings screen commands are added from the game itself,
-- which catches anything unusual (extra mouse buttons, odd keyboards).
---------------------------------------------------------------------------
local BASE_KEYS = {
    "SPACE", "TAB", "ESCAPE", "ENTER", "BACKSPACE", "INSERT", "DELETE", "HOME",
    "END", "PAGEUP", "PAGEDOWN", "UP", "DOWN", "LEFT", "RIGHT", "PRINTSCREEN",
    "CAPSLOCK", "NUMLOCK", "SCROLLLOCK", "PAUSE",
    "`", "-", "=", "[", "]", "\\", ";", "'", ",", ".", "/",
    "NUMPADDECIMAL", "NUMPADPLUS", "NUMPADMINUS", "NUMPADMULTIPLY", "NUMPADDIVIDE",
    "BUTTON1", "BUTTON2", "BUTTON3", "BUTTON4", "BUTTON5",
    "MOUSEWHEELUP", "MOUSEWHEELDOWN",
}
for c = string.byte("A"), string.byte("Z") do BASE_KEYS[#BASE_KEYS + 1] = string.char(c) end
for i = 0, 9 do
    BASE_KEYS[#BASE_KEYS + 1] = tostring(i)
    BASE_KEYS[#BASE_KEYS + 1] = "NUMPAD" .. i
end
for i = 1, 24 do BASE_KEYS[#BASE_KEYS + 1] = "F" .. i end
for i = 6, 31 do BASE_KEYS[#BASE_KEYS + 1] = "BUTTON" .. i end   -- extra mouse buttons

-- The order WoW writes modifiers in: ALT, then CTRL, then SHIFT.
local MODIFIERS = { "", "SHIFT-", "CTRL-", "CTRL-SHIFT-", "ALT-", "ALT-SHIFT-", "ALT-CTRL-", "ALT-CTRL-SHIFT-" }

-- Every key worth asking about on this client, as a set.
local function AllKeys()
    local keys = {}
    for _, mod in ipairs(MODIFIERS) do
        for _, base in ipairs(BASE_KEYS) do keys[mod .. base] = true end
    end
    for _, command in ipairs(api.BindingCommands()) do
        for _, key in ipairs(api.BindingKeys(command)) do keys[key] = true end
    end
    return keys
end

-- { [key] = action } for every bound key, and how many there are.
local function ReadBindings()
    local map, n = {}, 0
    for key in pairs(AllKeys()) do
        local action = api.BindingAction(key)
        if action then
            map[key] = action
            n = n + 1
        end
    end
    return map, n
end

local function SetName(set)
    return set == 2 and "this character's own keybinds" or "account-wide keybinds"
end

---------------------------------------------------------------------------
-- Applying a set of bindings
---------------------------------------------------------------------------
-- The Key Bindings screen (a page of Settings on this client) keeps its own copy and would undo our change
-- when you press Okay, so don't apply while it's open.
local function BindingScreenOpen()
    local function Shown(f) return f and f.IsShown and f:IsShown() end
    return Shown(SettingsPanel) or Shown(KeyBindingFrame)
end

-- Replaces this character's current binding set with map, saving what it
-- replaces as the undo backup first. Returns applied, failed counts, or
-- nil and a reason. Runs only after a click/command, never in combat.
local function Apply(map, label)
    if api.InCombat() then return nil, "in combat" end
    if BindingScreenOpen() then return nil, "the Settings / Key Bindings window is open (close it first)" end

    local set = api.BindingSet()
    -- Every key we'll touch: everything bound here now, plus the new keys.
    local current = ReadBindings()
    local touched = {}
    for key in pairs(current) do touched[key] = true end
    for key in pairs(map) do touched[key] = true end

    local backup = {}
    for key, action in pairs(current) do backup[key] = action end

    -- Never leave Escape (the game menu) unbound by accident.
    if not map.ESCAPE then touched.ESCAPE = nil end

    local applied, failed, saved = 0, 0, false
    local ok, err = pcall(function()
        for key in pairs(touched) do api.SetBinding(key, nil) end
        for key, action in pairs(map) do
            if api.SetBinding(key, action) then
                applied = applied + 1
            else
                failed = failed + 1
            end
        end
        -- Most of it refused: keep the old keys rather than save a near-empty set.
        if applied >= MIN_KEYS and failed <= applied then
            api.SaveBindings(set)
            saved = true
        end
    end)
    if ok and not saved then
        api.LoadBindings(set)
        return nil, "this client refused " .. failed .. " of " .. (applied + failed) .. " keys, so nothing was changed", true
    end
    if not ok then
        -- Throw away the half-done change: reload the saved set as it was.
        api.LoadBindings(set)
        ns.ReportError("keybinds: " .. tostring(err))
        return nil, "something went wrong, so nothing was changed"
    end
    ns.db.keybindBackup = { at = time(), set = set, b = backup, label = label,
        char = set == 2 and ns.CharKey() or nil }
    return applied, failed, set
end

---------------------------------------------------------------------------
-- Receiving: hold the incoming set until the player accepts it.
---------------------------------------------------------------------------
local pending          -- { from = name, map = {...}, n = count, account = id }
local applyAfterCombat = false

-- Turns the wire list ("KEY\tACTION" strings) into a map, ignoring junk.
local function ParseWire(list)
    if type(list) ~= "table" then return nil, 0 end
    local map, n = {}, 0
    for _, entry in pairs(list) do
        if type(entry) == "string" and #entry < 300 then
            local key, action = entry:match("^([^\t]+)\t([^\t]+)$")
            if key and action and not map[key] then
                map[key] = action
                n = n + 1
                if n > MAX_KEYS then return nil, n end
            end
        end
    end
    return map, n
end

local function Reply(to, result, applied, failed)
    if ns.SyncSend then
        ns.SyncSend({ type = "KEYBINDSACK", result = result, applied = applied, failed = failed }, to)
    end
end

local function ApplyPending()
    local p = pending
    if not p then return end
    if api.InCombat() then
        applyAfterCombat = true
        ns.Print("keybinds from " .. p.from .. " will be copied when you leave combat.")
        return
    end
    local applied, failed, set = Apply(p.map, p.from)
    if not applied then
        -- failed holds the reason here; set is true when retrying won't help
        if set == true then
            pending = nil
            ns.Print("keybinds from " .. p.from .. " not copied: " .. tostring(failed) .. ".")
            Reply(p.from, "refused")
            return
        end
        ns.Print("keybinds not copied: " .. tostring(failed) .. ". Type /poogey keybinds accept to try again.")
        return
    end
    pending = nil
    local msg = "copied " .. applied .. " keybinds from " .. p.from .. " into " .. SetName(set) .. "."
    if failed > 0 then
        msg = msg .. " " .. failed .. " were skipped (usually an addon that isn't installed here)."
    end
    ns.Print(msg .. " /poogey keybinds undo puts the old ones back (type /reload now so that backup is saved).")
    Reply(p.from, "applied", applied, failed)
end

StaticPopupDialogs["POOGEYTOOLS_KEYBINDS"] = {
    text = "Copy keybinds from %s?\n\nThey replace %s. "
        .. "/poogey keybinds undo puts them back.",
    button1 = ACCEPT or "Accept",
    button2 = DECLINE or "Decline",
    OnAccept = function() ns.Safe(ApplyPending)() end,
    OnCancel = function(_, _, reason)
        -- Only a real click on Decline (not the popup being replaced).
        if reason == "clicked" and pending then
            ns.Print("didn't copy keybinds from " .. pending.from .. ".")
            Reply(pending.from, "declined")
            pending = nil
        end
    end,
    timeout = 0,           -- you may need time to walk over to this PC
    whileDead = true,
    hideOnEscape = false,  -- Escape shouldn't silently throw it away
    preferredIndex = 3,
}

ns.On("PLAYER_REGEN_ENABLED", function()
    if applyAfterCombat then
        applyAfterCombat = false
        ApplyPending()
    end
end)

if ns.SyncRegister then
    ns.SyncRegister("KEYBINDS", function(from, p)
        if not api.HasBindings() then return end
        local map, n = ParseWire(p.b)
        if not map or n < MIN_KEYS then
            ns.Print("ignored keybinds from " .. from .. ": the list looked incomplete.")
            Reply(from, "bad")
            return
        end
        -- A newer send replaces one still waiting.
        pending = { from = from, map = map, n = n }
        applyAfterCombat = false
        ns.Print(from .. " sent you their keybinds. Accept the popup, or type /poogey keybinds accept.")
        StaticPopup_Show("POOGEYTOOLS_KEYBINDS", from .. " (" .. n .. " keys)", "the " .. SetName(api.BindingSet()) .. " used here")
    end)

    ns.SyncRegister("KEYBINDSACK", function(from, p)
        if p.result == "applied" then
            local msg = from .. " copied your keybinds (" .. (tonumber(p.applied) or 0) .. " keys)."
            local failed = tonumber(p.failed) or 0
            if failed > 0 then
                msg = msg .. " " .. failed .. " were skipped there (an addon not installed on that account?)."
            end
            ns.Print(msg)
        elseif p.result == "declined" then
            ns.Print(from .. " declined your keybinds.")
        elseif p.result == "refused" then
            ns.Print(from .. " couldn't use most of your keybinds, so nothing changed there.")
        elseif p.result == "bad" then
            ns.Print(from .. " couldn't read your keybinds. Try sending again.")
        end
    end)
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
local function Send()
    if not api.HasBindings() then
        ns.Print("this game client doesn't let addons read keybinds.")
        return
    end
    local map, n = ReadBindings()
    if n < MIN_KEYS then
        ns.Print("only " .. n .. " keys are bound here, so nothing was sent.")
        return
    end
    local list = {}
    for key, action in pairs(map) do
        -- Tabs can't appear in key names or actions; skip anything odd.
        if not key:find("\t") and not action:find("\t") then list[#list + 1] = key .. "\t" .. action end
    end
    local sent = ns.SyncSend and ns.SyncSend({ type = "KEYBINDS", b = list }) or 0
    if sent == 0 then
        ns.Print("your other account isn't online. Log in on it (same realm and faction), "
            .. "wait for \"syncing with ...\", then try again. /poogey sync looks for it now.")
        return
    end
    ns.Print("sending " .. #list .. " keybinds (" .. SetName(api.BindingSet()) .. ") to your other account. "
        .. "This takes about " .. math.max(5, math.ceil(#list / 10)) .. " seconds; then accept the popup there. "
        .. "If no popup shows, update Poogey Tools on that account.")
end

local function Undo()
    local b = ns.db.keybindBackup
    if type(b) ~= "table" or type(b.b) ~= "table" then
        ns.Print("there's no keybind backup to go back to.")
        return
    end
    if b.set and b.set ~= api.BindingSet() then
        ns.Print("the backup was of " .. SetName(b.set) .. ", but this character now uses "
            .. SetName(api.BindingSet()) .. ". Undo it on a character that uses the same set.")
        return
    end
    if b.set == 2 and type(b.char) == "string" and b.char ~= ns.CharKey() then
        ns.Print("the backup is " .. b.char .. "'s own keybinds. Undo it on that character.")
        return
    end
    local map, n = {}, 0
    for key, action in pairs(b.b) do
        if type(key) == "string" and type(action) == "string" then
            map[key] = action
            n = n + 1
        end
    end
    if n < MIN_KEYS then
        ns.Print("the backup looks incomplete (" .. n .. " keys), so it wasn't used.")
        return
    end
    -- Apply saves what's bound now as the new backup, so undo can be undone.
    local applied, failed = Apply(map, "undo")
    if not applied then
        ns.Print("keybinds not restored: " .. tostring(failed) .. ".")
        return
    end
    ns.Print("put back the keybinds from " .. date("%b %d %H:%M", tonumber(b.at) or time()) .. " ("
        .. applied .. " keys). Type it again to swap back.")
end

local function KeybindsCommand(arg)
    arg = strtrim(arg or ""):lower()
    if arg == "send" then
        Send()
    elseif arg == "accept" then
        if not pending then
            ns.Print("no keybinds are waiting to be copied.")
        else
            ApplyPending()
        end
    elseif arg == "undo" then
        Undo()
    else
        ns.Print("/poogey keybinds send - copy this account's keybinds to your linked account (it asks first)")
        ns.Print("/poogey keybinds accept - copy keybinds your other account sent (same as the popup)")
        ns.Print("/poogey keybinds undo - put back the keybinds from before the last copy")
        local b = ns.db.keybindBackup
        if type(b) == "table" and b.at then
            ns.Print("backup saved " .. date("%b %d %H:%M", tonumber(b.at) or time()) .. ".")
        end
    end
end
ns.AddCommand("keybinds", "send | accept | undo  copy your keybinds to your linked account", KeybindsCommand)
ns.AddCommand("kb", "short for /poogey keybinds", KeybindsCommand)
