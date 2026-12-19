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
    { name = "Fakeleader", class = "PALADIN", text = "LFM Hyjal Summit need 2 heals and dps", age = 150,
        size = 12, max = 20, counts = { tank = 2, heal = 3, dps = 7 } },
}

-- Keep practice exchanges out of the saved contact and whisper stores.
-- Only the Raid Builder screens read these. Never fake a chat event.
local chats = {}
ns.RaidTestChats = chats

local function Reply(k, chat, text, which)
    local msg = text:lower()
    if which == "exp" or msg:find("done .-before") or msg:find("experience") then
        if k == "fakedruid" then return "First time here. Can someone call out the mechanics?" end
        return "Yep, cleared it last week."
    end
    if chat.status == "said yes" then
        if msg:find("where") then return "I'll meet you at the entrance.", "said yes" end
        if msg:find("summon") then return "Thanks, I'll wait for the summon.", "said yes" end
        return "Great, see you there!", "said yes"
    end
    if k == "fakeleader" then
        if not chat.asked then
            chat.asked = true
            return "Still need heals and DPS for Hyjal. Which can you do?"
        end
        if msg:find("tank") then return "Both tank spots are taken, sorry!", "said no" end
        if msg:find("heal") or msg:find("dps") or msg:find("damage") then
            return "Perfect, you're in! Meet at the entrance.", "said yes"
        end
        return "Can you heal or DPS? We're full on tanks."
    end
    if k == "fakeheals" then return "Sorry, already in a group. Good luck!", "said no" end
    if k == "fakelock" then return "Going to pass tonight, thanks for asking.", "said no" end
    if k == "fakedruid" or k == "fakemage" or k == "fakeshammy" then
        local now = msg:find("%f[%a]now%f[%A]")
        if not msg:find("%d") and not now and not msg:find("%f[%a]soon%f[%A]") then
            return "What time are you starting? I need a few minutes to get ready."
        end
        if now then return "Can't make it right now, sorry.", "said no" end
        return "That works for me, count me in!", "said yes"
    end
    if k == "faketank" then return "Yep, I'll tank. Inv pls!", "said yes" end
    if k == "fakepally" then return "Sure, I'll heal. Got a summon?", "said yes" end
    return "Sounds good, invite me for DPS!", "said yes"
end

function ns.RaidTestWhisper(name, text, which)
    if not ns.IsTestPlayer(name) then return false end
    local short = name:match("^[^%-%s]+")
    local k = short:lower()
    local chat = chats[k] or { name = short, mine = true, lines = {}, turns = 0 }
    local answer, status = Reply(k, chat, text, which)
    chat.at, chat.status, chat.turns = time(), status or "replied", chat.turns + 1
    local lines = chat.lines
    lines[#lines + 1] = { mine = true, dir = "o", text = text, at = chat.at }
    lines[#lines + 1] = { mine = true, dir = "i", text = answer, at = chat.at }
    while #lines > 40 do table.remove(lines, 1) end
    chats[k] = chat
    if ns.GroupTestReply then ns.GroupTestReply(name, answer) end
    if which and ns.GroupRaidOpenTalk then ns.GroupRaidOpenTalk(name) end
    return true
end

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

local function Clear()
    wipe(chats)
    if ns.GroupTestPosts then ns.GroupTestPosts(nil) end
    for _, m in ipairs(MATES) do if ns.CrewTestClear then ns.CrewTestClear(m) end end
    -- Conversations: CrewOnForget (via CrewTestClear) drops the mates' lines.
    if ns.RaidTestClear then ns.RaidTestClear() end
    if ns.ClearRaidTestSelection then ns.ClearRaidTestSelection() end
end

local function Off()
    Clear()
    Mark(false)
    local st = Store()
    if st then st.testOn = nil end
    ns.Print("test players removed.")
end

local function On()
    local loot = ns.RaidLoot
    if loot and not loot.Demo() and loot.Active(loot.Current()) then
        ns.Print("Finish or stop the current loot roll before starting the raid test.")
        return
    end
    if next(ns.testPlayers) then Clear() end
    Mark(true)
    local st = Store()
    if st then st.testOn = true end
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
    ns.Print("Click Whisper on a [TEST] post in Find people. Try Fakeleader under Groups, then reply DPS in Whispers."
        .. " Practice messages stay local. " .. (ns.RAID_CMD or "/poogey raid") .. " test off removes the samples."
        .. " Try rolls with " .. (ns.LOOT_CMD or "/poogey loot") .. " test.")
end

function ns.RaidTestRun(arg)
    if (arg or ""):lower() == "off" then Off() else On() end
end
