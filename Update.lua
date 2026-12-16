-- PoogeyTools: Update notice
-- WoW addons can't download or change their own files, so this only tells
-- you when a newer Poogey Tools is out there. It learns that two ways:
--   * Your linked account (Sync.lua HELLO carries its build stamp). Your
--     own PCs run the `live` branch, so any newer build there counts.
--   * Other Poogey Tools users in your guild or group, over hidden addon
--     messages on their own prefix. Their builds may be unreleased test
--     code, so from them only a higher version number counts.
-- Updating itself happens outside the game: Update-PoogeyTools.bat in the
-- addon folder (a git checkout) pulls the newest code, then you /reload.

local _, ns = ...

local PREFIX = "PoogeyToolsV"    -- not Sync's prefix: old installs never see it
local MIN_BUILD = 202001010000
local EXPIRE = 14 * 86400        -- forget a sighting after two weeks
local GROUP_GAP = 60             -- seconds between announcements to a group
local REPLY_GAP = 5              -- seconds between replies to anyone

local SendAddon = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
local RegisterPrefix = (C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix) or RegisterAddonMessagePrefix
if RegisterPrefix then pcall(RegisterPrefix, PREFIX) end

local announced = false   -- chat line already printed this session
local replied = {}        -- sender -> true once we told them our version
local lastReply = 0
local lastGroupSend = 0
local lastGuildSend = 0
local lastGroupSize = 0

local function NoticeOn()
    return ns.db and ns.db.settings and ns.db.settings.updateNotice ~= false
end

-- "2.10.3" -> { 2, 10, 3 }; nil for anything that isn't a plain version.
local function ParseVersion(v)
    if type(v) ~= "string" or #v > 16 or not v:match("^%d+[%.%d]*$") then return nil end
    local t = {}
    for n in v:gmatch("%d+") do t[#t + 1] = tonumber(n) end
    return t
end

-- True if version string a is higher than b. Unreadable counts as not newer.
local function VersionNewer(a, b)
    local pa, pb = ParseVersion(a), ParseVersion(b)
    if not pa or not pb then return false end
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x ~= y then return x > y end
    end
    return false
end

-- A build stamp we can believe: a number between 2020 and a day from now
-- (a stamp from the future would never be caught up with).
local function CleanBuild(b)
    b = tonumber(b)
    if not b or b < MIN_BUILD then return nil end
    local limit = tonumber(date("!%Y%m%d%H%M", time() + 86400))
    if limit and b > limit then return nil end
    return math.floor(b)
end

local function CleanVersion(v)
    return ParseVersion(v) and v or nil
end

-- 202612120300 (UTC) -> "Dec 12 22:00" in your local time.
local function FormatBuild(b)
    b = tonumber(b)
    if not b then return "?" end
    local y, mo, d = math.floor(b / 100000000), math.floor(b / 1000000) % 100, math.floor(b / 10000) % 100
    local h, mi = math.floor(b / 100) % 100, b % 100
    local ok, stamp = pcall(time, { year = y, month = mo, day = d, hour = h, min = mi, isdst = false })
    if not ok or not stamp then return tostring(b) end
    -- time() read those fields as local time; shift by the UTC offset.
    local offset = time() - time(date("!*t"))
    return date("%b %d %H:%M", stamp + offset)
end

-- Our own build stamp as a number. It has been written as a string before,
-- which made every compare with a peer's build error out.
local function MyBuild()
    return tonumber(ns.BUILD) or 0
end

-- The saved sighting, if it's valid and still newer than what's installed.
local function Seen()
    local s = ns.db and ns.db.updateSeen
    if type(s) ~= "table" then return nil end
    local build, at = tonumber(s.build), tonumber(s.at) or 0
    if time() - at > EXPIRE then return nil end
    if s.linked and build and build > MyBuild() then return s end
    if VersionNewer(s.ver, ns.AddonVersion()) then return s end
    return nil
end

-- True when a newer Poogey Tools has been seen and the notice is on.
function ns.UpdateAvailable()
    return NoticeOn() and Seen() ~= nil
end

local function Describe(s)
    local what = "Poogey Tools " .. (type(s.ver) == "string" and s.ver or "?")
    if s.linked and tonumber(s.build) then what = what .. " (build " .. FormatBuild(s.build) .. ")" end
    return what
end

local function Steps()
    ns.Print("  PoogeyTools folder is a git checkout: double-click |cffffd100Update-PoogeyTools.bat|r in it, then type |cffffd100/reload|r (or restart WoW if it says so).")
    ns.Print("  Otherwise: update in WowUp, or download the newest zip from github.com/cjevans7/PoogeyTools.")
end

local function Announce()
    if announced or not ns.UpdateAvailable() then return end
    announced = true
    local s = Seen()
    ns.Print("|cffffd100Update available:|r " .. Describe(s) .. " is on " .. (type(s.from) == "string" and s.from or "another player") .. ".")
    Steps()
end

-- Called with what another install runs (Sync.lua for linked accounts, the
-- gossip below for everyone else). Every field is untrusted.
function ns.NoteVersion(from, build, ver, linked)
    if not ns.db then return end
    build, ver = CleanBuild(build), CleanVersion(ver)
    if type(from) ~= "string" or #from > 64 then from = nil end
    local newer = (linked and build and build > MyBuild()) or VersionNewer(ver, ns.AddonVersion())
    if not newer then return end
    local old = Seen()
    -- Keep the best sighting: a higher version, or the same version with a
    -- later build from a linked account.
    if old then
        local better = VersionNewer(ver, old.ver)
            or (linked and build and not VersionNewer(old.ver, ver) and build > (tonumber(old.build) or 0))
        if not better then
            old.at = time()   -- still out there: keep it from expiring
            return
        end
    end
    ns.db.updateSeen = { build = build, ver = ver, from = from, linked = linked and true or nil, at = time() }
    announced = false
    Announce()
    if ns.RefreshUI then ns.RefreshUI() end
end

---------------------------------------------------------------------------
-- Gossip with other Poogey Tools users: "V1\t<build>\t<version>"
---------------------------------------------------------------------------
local function Message()
    return "V1\t" .. ns.BUILD .. "\t" .. ns.AddonVersion()
end

local function Send(channel, target)
    if not SendAddon then return end
    pcall(SendAddon, PREFIX, Message(), channel, target)
end

local function SendToGroup()
    if not ns.API.InGroup() then return end
    lastGroupSend = time()
    Send(ns.API.InRaid() and "RAID" or "PARTY")
end

ns.On("CHAT_MSG_ADDON", function(_, prefix, text, channel, sender)
    local IsSecret = ns.API.IsSecret
    if IsSecret(prefix) or IsSecret(text) or IsSecret(channel) or IsSecret(sender) then return end
    if prefix ~= PREFIX or type(text) ~= "string" or type(sender) ~= "string" then return end
    local from = sender:match("^[^%-]+") or sender
    if from == UnitName("player") then return end
    local build, ver = text:match("^V1\t(%d+)\t([^\t]*)")
    if not build then return end
    local linked = ns.SyncOnline and ns.SyncOnline[from] ~= nil
    ns.NoteVersion(from, build, ver, linked)
    -- They're behind us: tell them once (a whisper on this hidden prefix),
    -- so a newer install teaches older ones. Never in reply to a reply.
    if channel ~= "WHISPER" and not replied[from] and time() - lastReply >= REPLY_GAP then
        local theirs = tonumber(build) or 0
        if VersionNewer(ns.AddonVersion(), ver) or (linked and MyBuild() > theirs) then
            replied[from] = true
            lastReply = time()
            Send("WHISPER", from)
        end
    end
end)

local started = false
ns.On("PLAYER_ENTERING_WORLD", function()
    if started then return end
    started = true
    if ns.db and type(ns.db.updateSeen) == "table" and not Seen() then
        ns.db.updateSeen = nil   -- caught up, or too old to trust
    end
    C_Timer.After(15, ns.Safe(function()
        Announce()
        if ns.API.InGuild() then
            lastGuildSend = time()
            Send("GUILD")
        end
        lastGroupSize = ns.API.GroupSize()
        if lastGroupSize > 0 then SendToGroup() end
    end))
end)

-- Someone joined your group: say hello to the group (at most once a minute).
local function RosterChanged()
    local size = ns.API.GroupSize()
    local grew = size > lastGroupSize
    lastGroupSize = size
    if not grew or not started or time() - lastGroupSend < GROUP_GAP then return end
    lastGroupSend = time()   -- block a burst of roster events right away
    C_Timer.After(3, ns.Safe(SendToGroup))
end
ns.On("GROUP_ROSTER_UPDATE", RosterChanged)
ns.On("PARTY_MEMBERS_CHANGED", RosterChanged)   -- older clients
ns.On("RAID_ROSTER_UPDATE", RosterChanged)

ns.AddCommand("update", "check whether a newer Poogey Tools is out, and how to update", function()
    ns.Print("you have Poogey Tools " .. ns.AddonVersion() .. ", build " .. FormatBuild(ns.BUILD) .. ".")
    local s = Seen()
    if s then
        ns.Print("|cffffd100Update available:|r " .. Describe(s) .. ", seen on " .. (type(s.from) == "string" and s.from or "another player")
            .. " " .. ns.TimeAgo(s.at) .. ".")
        Steps()
        if not NoticeOn() then ns.Print("  (the update notice is off in /poogey config.)") end
    else
        ns.Print("no newer version seen. Your linked account and Poogey Tools users in your guild or group are checked automatically.")
    end
    -- Ask around now (at most once a minute per channel).
    if ns.API.InGuild() and time() - lastGuildSend >= GROUP_GAP then
        lastGuildSend = time()
        Send("GUILD")
    end
    if time() - lastGroupSend >= GROUP_GAP then SendToGroup() end
end)
