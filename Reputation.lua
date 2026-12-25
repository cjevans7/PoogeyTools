-- PoogeyTools: Reputation
-- Snapshots every faction standing on the current character, and reports a
-- faction (or your watched factions) across all alts.

local _, ns = ...

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------
local api = ns.API
local scanning = false
local scanQueued = false
local QueueScan
ns.repScanInfo = { result = "not run yet" }   -- shown by /poogey debug

local function DoScan()
    -- Expand every collapsed header so all factions are visible, remembering
    -- which ones we opened so the player's reputation pane is left as it was.
    -- Expanding inserts rows, so the loop re-reads the count each pass.
    local opened = {}
    local i = 1
    while i <= api.NumFactions() do
        local f = api.FactionInfo(i)
        if f and f.isHeader and f.isCollapsed and f.name then
            opened[f.name] = true
            api.ExpandFaction(i)
        end
        i = i + 1
    end

    -- Also remember which reputation-screen section each faction sits under
    -- ("Alliance", "Steamwheedle Cartel", "Other", ...) and its position, so
    -- the window can group factions the same way.
    local reps, count = {}, 0
    local topHeader, lastHeader
    local total = api.NumFactions()
    for idx = 1, total do
        local f = api.FactionInfo(idx)
        if f then
            local group = lastHeader
            if f.isHeader then
                group = topHeader   -- a header with its own rep belongs to its parent
                lastHeader = f.name
                if not f.isChild then topHeader = f.name end
            end
            -- Plain headers ("Alliance", "Other") have no standing of their own.
            if f.name and f.standing and f.value and (not f.isHeader or f.hasRep) then
                reps[f.name] = {
                    standing = f.standing,
                    value = f.value,
                    min = f.min,
                    max = f.max,
                    id = f.id,
                    group = group,
                    order = idx,
                }
                count = count + 1
            end
        end
    end

    -- Collapse back from the bottom up so indices stay valid while we go.
    for idx = api.NumFactions(), 1, -1 do
        local f = api.FactionInfo(idx)
        if f and f.isHeader and not f.isCollapsed and f.name and opened[f.name] then
            api.CollapseFaction(idx)
        end
    end

    ns.repScanInfo = { result = count .. " factions saved (of " .. total .. " rows)", at = time() }
    -- Right after login the list can briefly be empty; don't wipe good data.
    if count > 0 then
        local c = ns.CurrentChar()
        c.reps = reps
        c.repsScanned = time()
    elseif total == 0 then
        -- Not loaded yet; try again shortly.
        C_Timer.After(5, function() QueueScan() end)
    end
end

local function ScanReputation(force)
    scanQueued = false
    if scanning then return end

    -- Expanding headers while the player is looking at the reputation pane
    -- would visibly shuffle it, so wait until it's closed (unless asked
    -- directly). IsVisible, not IsShown: the pane keeps its "shown" flag
    -- after the character window closes.
    if not force and ReputationFrame and ReputationFrame:IsVisible() then
        QueueScan()
        return
    end

    scanning = true
    local ok, err = pcall(DoScan)
    scanning = false   -- always reset, or one error would stop all future scans
    if not ok then
        ns.repScanInfo = { result = "error: " .. tostring(err), at = time() }
        ns.ReportError(err)
    end
end
ns.ScanReputation = ScanReputation

-- UPDATE_FACTION fires in bursts (and from our own expand/collapse calls),
-- so coalesce them into one scan a moment later.
QueueScan = function()
    if scanning or scanQueued then return end
    scanQueued = true
    C_Timer.After(1, function() ScanReputation(false) end)
end

ns.On("PLAYER_ENTERING_WORLD", QueueScan)
ns.On("UPDATE_FACTION", QueueScan)

---------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------
local function StandingText(rep)
    local id = rep.standing
    local label = _G["FACTION_STANDING_LABEL" .. id] or ("Standing " .. id)
    local color = FACTION_BAR_COLORS and FACTION_BAR_COLORS[id]
    if color then
        label = string.format("|cff%02x%02x%02x%s|r",
            color.r * 255, color.g * 255, color.b * 255, label)
    end
    local span = (rep.max or 0) - (rep.min or 0)
    if span > 0 then
        label = string.format("%s %d/%d", label, rep.value - rep.min, span)
    end
    return label
end

---------------------------------------------------------------------------
-- Faction lookup across all saved characters
---------------------------------------------------------------------------
local function AllFactionNames()
    local set, list = {}, {}
    for _, c in pairs(ns.db.chars) do
        for name in pairs(c.reps or {}) do
            if not set[name] then
                set[name] = true
                table.insert(list, name)
            end
        end
    end
    table.sort(list)
    return list
end

-- Returns the single faction name matching `query`, or nil plus the
-- list of candidates (exact match wins, then a unique substring match).
local function FindFaction(query)
    local q = query:lower()
    local matches = {}
    for _, name in ipairs(AllFactionNames()) do
        local n = name:lower()
        if n == q then return name end
        if n:find(q, 1, true) then table.insert(matches, name) end
    end
    if #matches == 1 then return matches[1] end
    return nil, matches
end

local function SortedChars()
    local list = {}
    for key, c in pairs(ns.db.chars) do
        if ns.IsVisible(key, c) then
            table.insert(list, { key = key, c = c })
        end
    end
    local surnames = ns.RealmIsSurname()
    table.sort(list, function(a, b)
        if not surnames and (a.c.realm or "") ~= (b.c.realm or "") then
            return (a.c.realm or "") < (b.c.realm or "")
        end
        local an, bn = ns.CharFullName(a.c, a.key), ns.CharFullName(b.c, b.key)
        if an ~= bn then return an < bn end
        return a.key < b.key
    end)
    return list
end

local function PrintFaction(faction)
    DEFAULT_CHAT_FRAME:AddMessage("|cffffff00" .. faction .. "|r")
    for _, e in ipairs(SortedChars()) do
        local c = e.c
        local who = ns.ClassColored(ns.CharFullName(c, e.key), c.class)
        local rep = c.reps and c.reps[faction]
        local text
        if rep then
            text = StandingText(rep)
        elseif not c.repsScanned then
            text = "|cff888888no data yet (log in once)|r"
        else
            text = "|cff888888not met|r"
        end
        DEFAULT_CHAT_FRAME:AddMessage("  " .. who .. " - " .. text)
    end
end

-- Factions watched out of the box: the usual endgame rep grinds, plus the
-- battleground factions for both sides (those only show once a character
-- has met them, so the other side's never clutters the list).
-- Names must match the in-game (English) faction names exactly.
local DEFAULT_WATCHED = {
    "Argent Dawn",
    "Timbermaw Hold",
    "Cenarion Circle",
    "Thorium Brotherhood",
    "Zandalar Tribe",
    "Brood of Nozdormu",
    "Hydraxian Waterlords",
    "Shen'dralar",
    "Wintersaber Trainers",
    "Silverwing Sentinels",
    "Warsong Outriders",
    "League of Arathor",
    "The Defilers",
    "Stormpike Guard",
    "Frostwolf Clan",
}

local function Watched()
    local s = ns.db.settings
    s.watchedFactions = s.watchedFactions or {}
    -- Added once, on top of anything already watched. After that the list is
    -- yours: taking a default off removes it for good.
    if not s.defaultWatchSeeded then
        for _, name in ipairs(DEFAULT_WATCHED) do s.watchedFactions[name] = true end
        s.defaultWatchSeeded = true
    end
    return s.watchedFactions
end

-- Whether any visible character has met this faction.
local function AnyoneMet(faction)
    for _, e in ipairs(SortedChars()) do
        if e.c.reps and e.c.reps[faction] then return true end
    end
    return false
end
ns.AnyoneMetFaction = AnyoneMet

-- Shared with the UI.
ns.StandingText = StandingText
ns.SortedChars = SortedChars
ns.WatchedFactions = Watched

local function ResolveOrComplain(query)
    local faction, matches = FindFaction(query)
    if faction then return faction end
    if matches and #matches > 1 then
        ns.Print("'" .. query .. "' matches several factions: " .. table.concat(matches, ", "))
    else
        ns.Print("no saved character has met a faction matching '" .. query .. "'.")
    end
end

-- The watched factions as text ("Argent Dawn, Timbermaw Hold"), for the box
-- on the Settings page.
function ns.WatchedFactionsText()
    local names = {}
    for name in pairs(Watched()) do names[#names + 1] = tostring(name) end
    table.sort(names)
    return table.concat(names, ", ")
end

-- That box, saved: the list becomes exactly these. A name already on it
-- stays even when no character has met that faction; a new one can be part
-- of a name. What can't be told is left out, with a chat line saying so.
function ns.SetWatchedFactionsText(text)
    local w, keep = Watched(), {}
    local lower = {}
    for name in pairs(w) do lower[tostring(name):lower()] = name end
    for part in tostring(text or ""):gmatch("[^,]+") do
        part = strtrim(part)
        if part ~= "" then
            local name = lower[part:lower()] or ResolveOrComplain(part)
            if name then keep[name] = true end
        end
    end
    wipe(w)
    for name in pairs(keep) do w[name] = true end
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
ns.AddCommand("rep", "[faction] one faction across alts, or all watched factions", function(arg)
    if arg ~= "" then
        local faction = ResolveOrComplain(arg)
        if faction then PrintFaction(faction) end
        return
    end
    local names = {}
    for name in pairs(Watched()) do table.insert(names, name) end
    if #names == 0 then
        ns.Print("no watched factions. Add some in Settings > Characters.")
        return
    end
    table.sort(names)
    local shown = 0
    for _, name in ipairs(names) do
        if AnyoneMet(name) then
            PrintFaction(name)
            shown = shown + 1
        end
    end
    if shown == 0 then
        ns.Print("none of your characters have met a watched faction yet.")
    end
end)

ns.AddCommand("watch", "[faction] add a faction to /poogey rep, or list watched", function(arg)
    if arg == "" then
        local names = {}
        for name in pairs(Watched()) do table.insert(names, name) end
        table.sort(names)
        ns.Print("watched: " .. (#names > 0 and table.concat(names, ", ") or "none"))
        return
    end
    local faction = ResolveOrComplain(arg)
    if faction then
        Watched()[faction] = true
        ns.Print("watching " .. faction .. ".")
    end
end)

ns.AddCommand("unwatch", "<faction> remove a watched faction", function(arg)
    local w = Watched()
    for name in pairs(w) do
        if name:lower() == arg:lower() or name:lower():find(arg:lower(), 1, true) then
            w[name] = nil
            ns.Print("stopped watching " .. name .. ".")
            return
        end
    end
    ns.Print("'" .. arg .. "' isn't on your watch list.")
end)

ns.AddCommand("rescan", "re-read this character's reputations now", function()
    ScanReputation(true)
    ns.Print("reputation rescanned.")
end)
