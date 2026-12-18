-- PoogeyTools: raid crew test mode (also ships in Poogey Raid)
-- /poogey raid test (Poogey Raid: /praid raid test) fills Find people with made-up players so you can try
-- the raid screens without anyone online: LFG posts on Find people, two
-- made-up crew mates who "asked" some of them, their conversations on
-- Whispers, and roster marks. /poogey raid test off removes it all.
-- Every made-up player is in ns.testPlayers: the addon never whispers,
-- invites or sends anything about them (Group.lua, GroupRaid.lua,
-- Crew.lua, CrewTalk.lua and RaidPlan.lua check it). Their contacts and
-- lines expire in 2 hours, roster marks with the plan; the names stay
-- guarded after a /reload while test mode is on (crew store testOn).

local _, ns = ...

local MATES = { "Fakekel", "Fakedupp" }

local PLAYERS = {
    { name = "Faketank", class = "WARRIOR", text = "LFG Hyjal, prot warrior tank, geared, exp", age = 60 },
    { name = "Fakeheals", class = "PRIEST", text = "holy priest LF raid Barrow Deeps or Hyjal", age = 120 },
    { name = "Fakedruid", class = "DRUID", text = "resto druid lfg hyjal, first time", age = 200 },
    { name = "Fakehunter", class = "HUNTER", text = "LFG hyjal hunter dps", age = 30 },
    { name = "Fakemage", class = "MAGE", text = "mage LF raid, can do hyjal or ony", age = 400 },
    { name = "Fakelock", class = "WARLOCK", text = "lfg barrow deeps warlock", age = 500 },
    { name = "Fakerogue", class = "ROGUE", text = "rogue lf hyjal", age = 90 },
    { name = "Fakepally", class = "PALADIN", text = "holy pala LFG raid hyjal heals", age = 240 },
    { name = "Fakeshammy", class = "SHAMAN", text = "resto shaman lfg ony/hyjal", age = 700 },
}
local GROUPS = {
    { name = "Fakeleader", class = "PALADIN", text = "LFM Hyjal Summit need 2 heals and dps, 12/20", age = 150 },
}

local function Mark(on)
    for _, p in ipairs(PLAYERS) do ns.testPlayers[p.name:lower()] = on or nil end
    for _, p in ipairs(GROUPS) do ns.testPlayers[p.name:lower()] = on or nil end
    for _, m in ipairs(MATES) do ns.testPlayers[m:lower()] = on or nil end
end

local function Store()
    local st = ns.CrewStore and ns.CrewStore()
    return type(st) == "table" and st or nil
end

-- Still guarded after a /reload while test entries are saved.
ns.On("PLAYER_LOGIN", ns.Safe(function()
    local st = Store()
    if st and st.testOn then Mark(true) end
end))

local function Off()
    if ns.GroupTestPosts then ns.GroupTestPosts(nil) end
    for _, m in ipairs(MATES) do if ns.CrewTestClear then ns.CrewTestClear(m) end end
    -- Conversations: CrewOnForget (via CrewTestClear) drops the mates' lines.
    if ns.RaidTestClear then ns.RaidTestClear() end
    if ns.ClearRaidTestSelection then ns.ClearRaidTestSelection() end
    Mark(false)
    local st = Store()
    if st then st.testOn = nil end
    ns.Print("test players removed.")
end

local function On()
    Mark(true)
    local st = Store()
    if st then st.testOn = true end
    -- Running it again starts the conversations fresh instead of doubling them.
    for _, m in ipairs(MATES) do if ns.CrewTestClear then ns.CrewTestClear(m) end end
    local list = {}
    for _, p in ipairs(PLAYERS) do list[#list + 1] = p end
    for _, p in ipairs(GROUPS) do list[#list + 1] = p end
    if ns.GroupTestPosts then ns.GroupTestPosts(list) end
    -- Made-up crew mates already asked some of them.
    if ns.CrewTestPut then
        ns.CrewTestPut("Faketank", "Fakekel", "yes", "offer", 4 * 60)
        ns.CrewTestPut("Fakeheals", "Fakedupp", "no", "offer", 22 * 60)
        ns.CrewTestPut("Fakedruid", "Fakekel", "replied", "offer", 3 * 60)
        ns.CrewTestPut("Fakemage", "Fakedupp", "whispered", "offer", 40)
    end
    if ns.CrewTalkTestAdd then
        ns.CrewTalkTestAdd("Faketank", "Fakekel", "o", "Hey! Need a tank for Hyjal Summit, want an invite?", 5 * 60)
        ns.CrewTalkTestAdd("Faketank", "Fakekel", "i", "yes pls, I have 2 sets of [Onslaught Breastplate] lol", 4 * 60)
        ns.CrewTalkTestAdd("Faketank", "Fakekel", "o", "great, invite coming at 9", 4 * 60 - 20)
        ns.CrewTalkTestAdd("Fakeheals", "Fakedupp", "o", "Need a healer for Hyjal tonight?", 23 * 60)
        ns.CrewTalkTestAdd("Fakeheals", "Fakedupp", "i", "no thanks, already in a group", 22 * 60)
        ns.CrewTalkTestAdd("Fakedruid", "Fakekel", "o", "Resto druid for Hyjal? first time is fine", 4 * 60)
        ns.CrewTalkTestAdd("Fakedruid", "Fakekel", "i", "maybe, what time?", 3 * 60)
    end
    local plan = ns.RaidPlan and ns.RaidPlan()
    if plan and ns.RaidTestMark then
        ns.RaidTestMark("Faketank", "coming", "tank", "Fakekel", 4 * 60)
        ns.RaidTestMark("Fakehunter", "coming", "dps", "Fakedupp", 10 * 60)
        ns.RaidTestMark("Fakerogue", "coming", "dps", "Fakedupp", 9 * 60)
        ns.RaidTestMark("Fakedruid", "maybe", "heal", "Fakekel", 3 * 60)
        ns.RaidTestMark("Fakeheals", "declined", "heal", "Fakedupp", 22 * 60)
        if ns.RaidLink then ns.RaidLink("Fakehunter", "Fakerogue") end
    end
    ns.Print("test players added: " .. #PLAYERS + #GROUPS .. " posts on Find people ([TEST]), made-up crew mates "
        .. "Fakekel and Fakedupp, their conversations on Whispers"
        .. (plan and ", and roster marks." or ". Start a raid plan and run it again for roster marks.")
        .. " Nothing is ever whispered or sent to them. " .. (ns.RAID_CMD or "/poogey raid") .. " test off removes them.")
end

function ns.RaidTestRun(arg)
    if (arg or ""):lower() == "off" then Off() else On() end
end
