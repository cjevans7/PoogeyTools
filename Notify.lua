-- PoogeyTools: Notifications
-- A chat summary of ready cooldowns at login, and an on-screen alert (with
-- optional sound) when a cooldown on any alt becomes ready while you play.

local _, ns = ...

local CHECK_INTERVAL = 30   -- seconds between ready checks
local alerted = {}          -- cooldowns already announced this session

-- Settings default to on; only an explicit false turns them off.
local function Enabled(setting)
    return ns.db.settings[setting] ~= false
end

-- Identity for one cooldown occurrence. Transmutes ready at the same minute
-- count as one, since they may share a cooldown.
local function CdId(key, cdKey, cd)
    if cd.name:find("^Transmute") then
        return key .. "|transmute|" .. math.floor(cd.readyAt / 60)
    end
    return key .. "|" .. cdKey .. "|" .. cd.readyAt
end

local function DisplayName(cd)
    return cd.name:find("^Transmute") and "Transmute" or cd.name
end

-- Every ready cooldown on visible characters: { id, key, c, name }.
local function ReadyCooldowns()
    local now, list, seen = time(), {}, {}
    for _, e in ipairs(ns.SortedChars()) do
        for cdKey, cd in pairs(e.c.cooldowns or {}) do
            if cd.readyAt <= now then
                local id = CdId(e.key, cdKey, cd)
                if not seen[id] then
                    seen[id] = true
                    table.insert(list, { id = id, key = e.key, c = e.c, name = DisplayName(cd),
                        readyAt = cd.readyAt })
                end
            end
        end
    end
    return list
end

local function LoginSummary()
    local ready = ReadyCooldowns()
    -- Anything already ready at login is covered by the summary, not alerts.
    for _, r in ipairs(ready) do alerted[r.id] = true end
    if not Enabled("loginSummary") or #ready == 0 then return end

    -- Group by character: "Alice (Mooncloth, Transmute), Bob (Salt Shaker)".
    local order, byChar = {}, {}
    for _, r in ipairs(ready) do
        if not byChar[r.key] then
            byChar[r.key] = { c = r.c, names = {} }
            table.insert(order, r.key)
        end
        table.insert(byChar[r.key].names, r.name)
    end
    local parts = {}
    for _, key in ipairs(order) do
        local g = byChar[key]
        table.insert(parts, string.format("%s (%s)",
            ns.ClassColored(g.c.name or key, g.c.class), table.concat(g.names, ", ")))
    end
    ns.Print("|cff00ff00ready:|r " .. table.concat(parts, ", "))
end

local function Alert(r)
    local msg = string.format("%s is ready on %s", r.name, r.c.name or r.key)
    if RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo["RAID_WARNING"])
    end
    ns.Print(msg .. ".")
    if Enabled("alertSound") then
        PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
    end
end

local function CheckReady()
    for _, r in ipairs(ReadyCooldowns()) do
        if not alerted[r.id] then
            alerted[r.id] = true
            -- readyAt 0 means "first seen already ready" (e.g. opening a
            -- profession for the first time): nothing actually just finished.
            if r.readyAt > 0 and Enabled("readyAlert") then Alert(r) end
        end
    end
end

ns.On("PLAYER_LOGIN", function()
    -- Wait for the chat frame and the first cooldown scans to settle.
    C_Timer.After(6, function()
        LoginSummary()
        C_Timer.NewTicker(CHECK_INTERVAL, CheckReady)
    end)
end)
