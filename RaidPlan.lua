-- PoogeyTools: Raid plan (shared by Poogey Tools and the raid-only addon)
-- One raid plan per crew: which WoW Forever raid, when, a note, a shared
-- LFG ad, and a roster shared with saved friends and group members.
--
-- THIS FILE SHIPS IN TWO ADDONS (like Crew.lua): Poogey Tools loads it from
-- its .toc after Crew.lua; the PoogeyRaid release zip gets a copy. It uses
-- only Crew.lua's exports, ns.Print/Safe/On, ns.API.IsSecret/InGroupWith/
-- SendChat/JoinedChannels, and these optional host hooks:
--   ns.GroupRoleOf(name, class)  your own role or a group member’s role
--   ns.GroupSetTarget(size, key) point the Raid Builder tab at the raid (Poogey Tools)
--   ns.RaidPlanChanged()         redraw (the screens implement it)
--   ns.RAID_CMD                  how to type the command, for chat lines
-- No frames here: the screens are built separately.
--
-- Wire (crew whispers, prefix PoogeyCrew, each under 255 bytes, ages in seconds):
--   P1 id raid startInMin|- age ended(0/1) by note
--   A1 id textAge postAge|- postBy postChan ad
--   R1 id name,status,role,age;...   (the sender's OWN marks; status "none" = cleared)
--   L1 id name,group,age;...         (the sender's OWN "came with" links; group "" = alone)
--   Z1 name,on(1/0),age;...         (the sender's OWN archive clicks; no plan id: works without a plan)
--   M1 id kind age by text           (crew wording for a canned whisper: kind offer|join)
--   G1 id name,sub,age;...           (the sender's OWN planned raid groups: sub 1-8, 0 = none)
-- P1 also carries, appended later: lead (who started the plan), sr (soft
-- reserves each: 0 = plain MS > OS, 1 to 3), guest, slots "t/h/d", asks
-- (one letter per class asked for, "-" = none), hr (hard reserves as
-- typed, for the ad; saved as plan.hr). Missing fields are fine.
-- Saved in the crew store: plan = { id, raid, start, note, by, at, ended,
--   ad, adTextAt, adAt, adBy, adChan, lead, sr, posts = { [key] = time },
--   msgs = { offer = { text, by, at }, join = {...} } },
--   links = { [playerKey] = { [byKey] = { n, g, at } } } ("came with": same g = joined together)
--   subs = { [playerKey] = { [byKey] = { n, g, at, by } } } (planned raid group: g 1-8, 0 = none)
--   archive = { [playerKey] = { [byKey] = { n, on, at } } } (Alt-click archive; newest wins,
--     cleared on a new plan, forgotten after 12 hours), roster = { [playerKey] = { [byKey] =
--   { n, st, role, at } } }, adChannel (a channel number you picked).

local _, ns = ...

local KEEP = 12 * 60 * 60       -- a plan (and its marks) lasts this long after its last change
local FLUSH_DELAY = 3
local HR_MAX = 60               -- hard reserves text on the plan
local MATE_POSTED = 120         -- a crew mate posted the ad this recently: ask before posting again
local POST_COOLDOWN = 30        -- your own repeat clicks
local MSG_MAX = 240
local PLAN_MAX = 250             -- the plan message (P1) with its HR text; the game's limit is 255
local ME = "@me"

local RAIDS = {
    { key = "bd", name = "Barrow Deeps", short = "Barrow", size = 10, bosses = 9 },
    { key = "hyjal", name = "Hyjal Summit", short = "Hyjal", size = 20, bosses = 13 },
    { key = "ony", name = "Onyxia's Lair", short = "Onyxia", size = 40, bosses = 1 },
}
local RAID_BY_KEY = {}
for _, r in ipairs(RAIDS) do RAID_BY_KEY[r.key] = r end
ns.RAID_LIST = RAIDS
-- Slots per size, the same as the Raid Builder tab's Raid 10 / 20 / 40.
local SLOTS = { [10] = { tank = 2, heal = 3, dps = 5 }, [20] = { tank = 3, heal = 5, dps = 12 },
    [40] = { tank = 5, heal = 10, dps = 25 } }
-- A plan's own slots (p.slots = { tank, heal, dps }) replace these: on the
-- wire "t/h/d" in P1 field 12 ("" = back to the size's numbers).
local SLOT_MAX = 40
local function ParseSlots(v)
    if type(v) ~= "string" then return nil end
    local t, h, d = v:match("^(%d+)/(%d+)/(%d+)$")
    t, h, d = tonumber(t), tonumber(h), tonumber(d)
    if not (t and h and d) or t > SLOT_MAX or h > SLOT_MAX or d > SLOT_MAX or t + h + d == 0 then return nil end
    return { tank = t, heal = h, dps = d }
end
local function PlanSlots(p, size)
    if type(p) == "table" and type(p.slots) == "table" then
        local t, h, d = tonumber(p.slots.tank), tonumber(p.slots.heal), tonumber(p.slots.dps)
        if t and h and d then return { tank = t, heal = h, dps = d }, true end
    end
    return SLOTS[size], false
end
-- Classes the crew can ask for, and the raid buff each one brings (worked
-- out from who is in the raid, never from the buffs on anyone). A plan's
-- asks (p.asks = { SHAMAN = true }) go on the wire in P1 field 13 as one
-- letter per class, "-" for none.
--
-- A spec can be asked for too ("Resto Shaman"): p.asks.SHAMAN3, on the wire
-- the class letter and the spec's number ("S3"). THE ORDER OF EACH specs
-- LIST IS WIRE FORMAT: never reorder or insert, only append. A build from
-- before specs reads "S3" as any Shaman. The addon can't see anyone's
-- spec, so a spec counts as here by class and roster role (roles below).
local T, H, D = { tank = true }, { heal = true }, { dps = true }
local function Spec(name, full, roles, alt) return { name = name, full = full, roles = roles, alt = alt } end
local CLASSES = {
    { token = "WARRIOR", letter = "W", name = "Warrior", buff = "Battle Shout", short = "Shout",
        specs = { Spec("Arms", "arms", D), Spec("Fury", "fury", D), Spec("Prot", "protection", T) } },
    { token = "PALADIN", letter = "P", name = "Paladin", buff = "Blessings", short = "Blessings",
        specs = { Spec("Holy", "holy", H), Spec("Prot", "protection", T), Spec("Ret", "retribution", D) } },
    { token = "HUNTER", letter = "H", name = "Hunter",
        specs = { Spec("BM", "beastmastery", D, "bm"), Spec("MM", "marksmanship", D, "mm"), Spec("Survival", "survival", D) } },
    { token = "ROGUE", letter = "R", name = "Rogue",
        specs = { Spec("Assassination", "assassination", D), Spec("Combat", "combat", D), Spec("Subtlety", "subtlety", D) } },
    { token = "PRIEST", letter = "I", name = "Priest", buff = "Power Word: Fortitude", short = "Fortitude",
        specs = { Spec("Disc", "discipline", H), Spec("Holy", "holy", H), Spec("Shadow", "shadow", D) } },
    { token = "SHAMAN", letter = "S", name = "Shaman", buff = "Totems", short = "Totems",
        specs = { Spec("Ele", "elemental", D), Spec("Enh", "enhancement", D), Spec("Resto", "restoration", H) } },
    { token = "MAGE", letter = "M", name = "Mage", buff = "Arcane Intellect", short = "Intellect",
        specs = { Spec("Arcane", "arcane", D), Spec("Fire", "fire", D), Spec("Frost", "frost", D) } },
    { token = "WARLOCK", letter = "L", name = "Warlock", buff = "Healthstones and summons", short = "Healthstones",
        specs = { Spec("Affliction", "affliction", D), Spec("Demo", "demonology", D), Spec("Destro", "destruction", D, "destro") } },
    { token = "DRUID", letter = "D", name = "Druid", buff = "Mark of the Wild", short = "Mark",
        specs = { Spec("Balance", "balance", D, "boomkin"), Spec("Feral", "feral", { tank = true, dps = true }),
            Spec("Resto", "restoration", H) } },
}
local CLASS_BY_TOKEN, CLASS_BY_LETTER = {}, {}
for _, c in ipairs(CLASSES) do
    CLASS_BY_TOKEN[c.token], CLASS_BY_LETTER[c.letter] = c, c
    -- Every spec the same role (a Mage is always DPS): any of the class will do.
    c.pure = true
    for _, s in ipairs(c.specs) do
        if s.roles ~= c.specs[1].roles then c.pure = false end
    end
end
ns.RAID_CLASSES = CLASSES
local ASK_MAX = 8   -- 8 asks x 2 characters: field 13 stays within the 16 a receiver takes
-- "SHAMAN" -> class entry; "SHAMAN3" -> class entry, 3. nil if it's neither.
local function AskInfo(key)
    if type(key) ~= "string" then return nil end
    local token, n = key:match("^(%u+)(%d?)$")
    local c = token and CLASS_BY_TOKEN[token]
    if not c then return nil end
    if n == "" then return c end
    n = tonumber(n)
    if not c.specs[n] then return nil end
    return c, n
end
local function AskName(c, n)
    return n and (c.specs[n].name .. " " .. c.name) or c.name
end
ns.RaidAskName = AskName
local function AsksCode(p)
    local out = ""
    if type(p) == "table" and type(p.asks) == "table" then
        for _, c in ipairs(CLASSES) do
            if p.asks[c.token] then out = out .. c.letter end
            for n in ipairs(c.specs) do
                if p.asks[c.token .. n] then out = out .. c.letter .. n end
            end
        end
    end
    return out ~= "" and out or "-"
end
-- "S3M" -> { SHAMAN3 = true, MAGE = true }; nil when there are none.
local function ParseAsks(v)
    local out
    for letter, n in v:gmatch("(%a)(%d?)") do
        local c = CLASS_BY_LETTER[letter]
        if c and (n == "" or c.specs[tonumber(n)]) then
            out = out or {}
            out[c.token .. n] = true
        end
    end
    return out
end
-- A spec of this class from a typed word: "resto", "prot", "bm", "destro".
local function SpecFromWord(c, w)
    w = tostring(w or ""):lower()
    if #w < 2 then return nil end
    for n, s in ipairs(c.specs) do
        if s.full:sub(1, #w) == w or s.alt == w or s.name:lower() == w then return n end
    end
end
-- A class from what someone typed: "shaman", "Shamans", "sham", "lock".
local function ClassFromWord(w)
    w = tostring(w or ""):lower():gsub("s$", "")
    if #w < 3 then return nil end
    if w == "lock" then return CLASS_BY_TOKEN.WARLOCK end
    for _, c in ipairs(CLASSES) do
        if c.name:lower():sub(1, #w) == w then return c end
    end
end
local STATUSES = { coming = true, maybe = true, declined = true, none = true }
local ROLES = { tank = true, heal = true, dps = true }
local ORDER = { ingroup = 1, coming = 2, maybe = 3, declined = 4 }
local RAID_WORDS = { bd = "bd", barrow = "bd", deeps = "bd", ["barrow deeps"] = "bd", hyjal = "hyjal",
    hs = "hyjal", summit = "hyjal", ["hyjal summit"] = "hyjal", ony = "ony", onyxia = "ony", onyxias = "ony" }

local function IsSecret(v) return ns.API and ns.API.IsSecret and ns.API.IsSecret(v) or false end

local function Short(name)
    if type(name) ~= "string" then return nil end
    return name:match("^[^%-%s]+") or name
end
local function Key(name)
    local s = Short(name)
    s = s and strtrim(s)
    if not s or s == "" then return nil end
    return s:lower()
end
local function Pretty(name)
    local s = strtrim(Short(name) or "")
    return (s:sub(1, 1):upper() .. s:sub(2))
end
local function Clean(s, max)
    s = tostring(s or ""):gsub("[|\t\r\n]", ""):gsub("[;,]", " ")
    return strtrim(s):sub(1, max)
end
-- Free text (notes, the ad): commas are fine, only tabs/pipes/newlines go.
local function Text(s, max)
    s = tostring(s or ""):gsub("[|\t\r\n]", "")
    return strtrim(s):sub(1, max)
end
-- The first max bytes of s, without cutting a multi-byte letter in half.
local function CutText(s, max)
    if #s <= max then return s end
    while max > 0 and s:byte(max + 1) >= 128 and s:byte(max + 1) < 192 do max = max - 1 end
    return s:sub(1, max)
end
-- The plan's hard reserves text, safe to send and show ("" = none; a lone
-- "-" is how the wire says none).
local function HrText(s)
    if type(s) ~= "string" then return "" end
    s = strtrim(CutText(Text(s, 200), HR_MAX))
    return s == "-" and "" or s
end
-- A character name the crew can receive: one word, no separators.
local function ValidName(name)
    return type(name) == "string" and name ~= "" and #name <= 24 and not name:find("[%s,;|]")
end
local function Me() return Pretty(UnitName("player") or "?") end

local function Store()
    local st = ns.CrewStore and ns.CrewStore()
    if type(st) ~= "table" then return nil end
    if type(st.roster) ~= "table" then st.roster = {} end
    if type(st.links) ~= "table" then st.links = {} end
    if type(st.archive) ~= "table" then st.archive = {} end
    if type(st.subs) ~= "table" then st.subs = {} end
    return st
end

local function Changed()
    if ns.RaidPlanChanged then pcall(ns.RaidPlanChanged) end
end

-- The plan, ended or not, while it's under KEEP old; nil otherwise.
local function RawPlan()
    local st = Store()
    local p = st and st.plan
    if type(p) ~= "table" or type(p.at) ~= "number" or type(p.id) ~= "string" or not RAID_BY_KEY[p.raid] then
        return nil
    end
    if p.at < time() - KEEP then
        st.plan, st.roster, st.subs = nil, {}, {}
        return nil
    end
    return p
end

-- The active plan (not ended), or nil.
function ns.RaidPlan()
    local p = RawPlan()
    if not p or p.ended then return nil end
    return p
end

function ns.RaidGuest(p)
    return p and p.guest == true and Key(p.lead) ~= Key(Me()) or false
end

function ns.RaidInfo(key) return RAID_BY_KEY[key] end

---------------------------------------------------------------------------
-- Sending to the crew, with wording for saved friends only
---------------------------------------------------------------------------
local dirtyPlan, dirtyAd, dirtyMarks, dirtyMsgs, dirtyLinks, flushing = false, false, {}, {}, {}, false
local dirtyArchive = {}
local dirtySubs = {}   -- planned raid groups I changed (G1)
local SHARED_KINDS = { offer = "offer whisper", join = "ask-to-join whisper" }

local function PlanMsg(p)
    local now = time()
    local startIn = type(p.start) == "number" and tostring(math.floor((p.start - now) / 60 + 0.5)) or "-"
    local msg = "P1\t" .. p.id .. "\t" .. p.raid .. "\t" .. startIn .. "\t" .. math.max(0, now - p.at) .. "\t"
        .. (p.ended and "1" or "0") .. "\t" .. Clean(p.by, 24) .. "\t" .. Text(p.note, 80)
        .. "\t" .. Clean(p.lead, 24) .. "\t" .. (tonumber(p.sr) and tostring(p.sr) or "")
        .. "\t" .. (p.guest and "1" or "")   -- 11: I hold this as a guest of the group
        .. "\t" .. (type(p.slots) == "table" and ((tonumber(p.slots.tank) or 0) .. "/" .. (tonumber(p.slots.heal) or 0)
            .. "/" .. (tonumber(p.slots.dps) or 0)) or "")   -- 12: the crew's own tank/heal/DPS numbers
        .. "\t" .. AsksCode(p)   -- 13: classes the crew asks for ("-" = none)
    -- 14: hard reserves as typed ("-" = none). RaidPlanSet keeps it short
    -- enough to fit; if it still doesn't (never cut here: the receiver would
    -- keep the cut text as the real one), the field is left off and the
    -- receiver keeps what it has.
    local hr = HrText(p.hr)
    if hr == "" then hr = "-" end
    if #msg + 1 + #hr > PLAN_MAX then return msg end
    return msg .. "\t" .. hr
end

-- Shortens the plan's HR text until the plan fits one message. True when cut.
local function FitHr(p)
    local hr = HrText(p.hr)
    local cut = false
    p.hr = ""
    -- PlanMsg sent "-" (1 byte) for none. 8 spare: the age and start-time
    -- numbers in the message grow as the plan gets older.
    local room = PLAN_MAX - 8 - #PlanMsg(p) + 1
    if #hr > room then hr, cut = strtrim(CutText(hr, math.max(0, room))), true end
    p.hr = hr ~= "" and hr or nil
    return cut
end

local function AdMsg(p, saved)
    local now = time()
    return "A1\t" .. p.id .. "\t" .. (saved and math.max(0, now - (p.adTextAt or p.at)) or "-") .. "\t"
        .. (type(p.adAt) == "number" and tostring(math.max(0, now - p.adAt)) or "-") .. "\t"
        .. Clean(p.adBy, 24) .. "\t" .. Clean(p.adChan, 20) .. "\t" .. (saved and Text(p.ad, 140) or "")
end

-- Crew wording for one canned whisper, or nil when there's none.
local function SharedMsg(p, kind)
    local m = type(p.msgs) == "table" and p.msgs[kind]
    if type(m) ~= "table" or type(m.at) ~= "number" then return nil end
    return "M1\t" .. p.id .. "\t" .. kind .. "\t" .. math.max(0, time() - m.at) .. "\t" .. Clean(m.by, 24)
        .. "\t" .. Text(m.text, 150)
end

-- My marks (target keys in `keys`, or all of them) as R1 messages.
local function MarkMsgs(p, keys)
    local st = Store()
    if not st then return {} end
    local now = time()
    local head = "R1\t" .. p.id .. "\t"
    local msgs, cur = {}, head
    local function Add(pk)
        local row = st.roster[pk]
        local e = type(row) == "table" and row[ME]
        if type(e) ~= "table" or type(e.at) ~= "number" then return end
        if ns.IsTestPlayer and ns.IsTestPlayer(e.n) then return end   -- test mode: stays here
        local item = Clean(e.n, 24) .. "," .. (STATUSES[e.st] and e.st or "none") .. "," .. (ROLES[e.role] and e.role or "")
            .. "," .. math.max(0, now - e.at)
        if #cur + #item + 1 > MSG_MAX and cur ~= head then
            msgs[#msgs + 1] = cur
            cur = head
        end
        cur = cur .. (cur == head and "" or ";") .. item
    end
    if keys then
        for pk in pairs(keys) do Add(pk) end
    else
        for pk in pairs(st.roster) do Add(pk) end
    end
    if cur ~= head then msgs[#msgs + 1] = cur end
    return msgs
end

-- My "came with" links as L1 messages (same chunking as marks).
local function LinkMsgs(p, keys)
    local st = Store()
    if not st or type(st.links) ~= "table" then return {} end
    local now = time()
    local head = "L1\t" .. p.id .. "\t"
    local msgs, cur = {}, head
    local function Add(pk)
        local row = st.links[pk]
        local e = type(row) == "table" and row[ME]
        if type(e) ~= "table" or type(e.at) ~= "number" then return end
        if ns.IsTestPlayer and ns.IsTestPlayer(e.n) then return end
        local item = Clean(e.n, 24) .. "," .. Clean(e.g, 30) .. "," .. math.max(0, now - e.at)
        if #cur + #item + 1 > MSG_MAX and cur ~= head then
            msgs[#msgs + 1] = cur
            cur = head
        end
        cur = cur .. (cur == head and "" or ";") .. item
    end
    if keys then
        for pk in pairs(keys) do Add(pk) end
    else
        for pk in pairs(st.links) do Add(pk) end
    end
    if cur ~= head then msgs[#msgs + 1] = cur end
    return msgs
end

-- My planned raid groups as G1 messages (same chunking as marks):
--   G1 id name,sub,age;...   sub 1-8, 0 = no group. Newest wins.
local function SubMsgs(p, keys)
    local st = Store()
    if not st then return {} end
    local now = time()
    local head = "G1\t" .. p.id .. "\t"
    local msgs, cur = {}, head
    local function Add(pk)
        local row = st.subs[pk]
        local e = type(row) == "table" and row[ME]
        if type(e) ~= "table" or type(e.at) ~= "number" then return end
        if ns.IsTestPlayer and ns.IsTestPlayer(e.n) then return end
        local item = Clean(e.n, 24) .. "," .. (tonumber(e.g) or 0) .. "," .. math.max(0, now - e.at)
        if #cur + #item + 1 > MSG_MAX and cur ~= head then
            msgs[#msgs + 1] = cur
            cur = head
        end
        cur = cur .. (cur == head and "" or ";") .. item
    end
    if keys then
        for pk in pairs(keys) do Add(pk) end
    else
        for pk in pairs(st.subs) do Add(pk) end
    end
    if cur ~= head then msgs[#msgs + 1] = cur end
    return msgs
end

-- My archive clicks as Z1 messages.
local function ArchiveMsgs(keys)
    local st = Store()
    if not st then return {} end
    local now = time()
    local head = "Z1\t"
    local msgs, cur = {}, head
    local function Add(pk)
        local row = st.archive[pk]
        local e = type(row) == "table" and row[ME]
        if type(e) ~= "table" or type(e.at) ~= "number" or now - e.at > KEEP then return end
        if ns.IsTestPlayer and ns.IsTestPlayer(e.n) then return end
        local item = Clean(e.n, 24) .. "," .. (e.on and "1" or "0") .. "," .. math.max(0, now - e.at)
        if #cur + #item + 1 > MSG_MAX and cur ~= head then
            msgs[#msgs + 1] = cur
            cur = head
        end
        cur = cur .. (cur == head and "" or ";") .. item
    end
    if keys then
        for pk in pairs(keys) do Add(pk) end
    else
        for pk in pairs(st.archive) do Add(pk) end
    end
    if cur ~= head then msgs[#msgs + 1] = cur end
    return msgs
end

local function Flush()
    flushing = false
    if next(dirtyArchive) and ns.CrewBroadcastSaved then
        local am = ArchiveMsgs(dirtyArchive)
        if #am > 0 then ns.CrewBroadcastSaved(am) end
    end
    wipe(dirtyArchive)
    local p = RawPlan()
    if not p or not ns.CrewBroadcastSaved then
        dirtyPlan, dirtyAd = false, false
        wipe(dirtyMarks)
        wipe(dirtyMsgs)
        wipe(dirtyLinks)
        wipe(dirtySubs)
        return
    end
    -- Share the time of a post with everyone, but its wording and the
    -- offer/join templates only with saved friends. Keep P1 first.
    local msgs, guest = {}, {}
    local function Both(m)
        msgs[#msgs + 1], guest[#guest + 1] = m, m
    end
    if dirtyPlan and not (p.ended and ns.RaidGuest(p)) then Both(PlanMsg(p)) end
    if dirtyAd then
        msgs[#msgs + 1] = AdMsg(p, true)
        guest[#guest + 1] = AdMsg(p, false)
    end
    for kind in pairs(dirtyMsgs) do
        local m = SharedMsg(p, kind)
        if m then msgs[#msgs + 1] = m end
    end
    wipe(dirtyMsgs)
    if next(dirtyMarks) then
        for _, m in ipairs(MarkMsgs(p, dirtyMarks)) do Both(m) end
    end
    if next(dirtyLinks) then
        for _, m in ipairs(LinkMsgs(p, dirtyLinks)) do Both(m) end
    end
    local subsSent = next(dirtySubs) ~= nil
    if subsSent then
        for _, m in ipairs(SubMsgs(p, dirtySubs)) do Both(m) end
    end
    dirtyPlan, dirtyAd = false, false
    wipe(dirtyMarks)
    wipe(dirtyLinks)
    wipe(dirtySubs)
    if #msgs > 0 then
        -- Saved crew and group members with the addon; a guest plan stays in the group.
        local missed = {}
        for _, to in ipairs(ns.CrewOnlineCrew(p.guest == true)) do
            local batch = ns.CrewIsSaved(to) and msgs or guest
            if #batch > 0 and not ns.CrewSendTo(to, batch) then missed[#missed + 1] = to end
        end
        -- A full queue took none of it. A stale raid layout on someone's
        -- screen matters (they may move the raid by it): send them the
        -- whole layout once more a little later.
        if subsSent and #missed > 0 then
            local id = p.id
            C_Timer.After(20, ns.Safe(function()
                local now = RawPlan()
                if not now or now.id ~= id then return end
                local all = SubMsgs(now)
                if #all == 0 then return end
                for _, to in ipairs(missed) do ns.CrewSendTo(to, all) end
            end))
        end
    end
end

local function Schedule()
    if flushing then return end
    flushing = true
    C_Timer.After(FLUSH_DELAY, ns.Safe(Flush))
end

-- A crew mate came online, or a group member's addon said hello: send
-- them the whole plan (the archive only to saved crew).
if ns.CrewOnPeer then
    local function SendAll(name, saved, peer, again)
        if not (saved or peer) or not ns.CrewSendTo then return end
        if saved and not again then
            local am = ArchiveMsgs()
            if #am > 0 then ns.CrewSendTo(name, am) end
        end
        local p = RawPlan()
        if not p then return end
        if p.ended and ns.RaidGuest(p) then return end
        local grouped = ns.CrewInGroup and ns.CrewInGroup(name)
        if (p.guest or not saved) and not grouped then return end
        local isSaved = saved and ns.CrewIsSaved(name)
        local msgs = { PlanMsg(p), AdMsg(p, isSaved) }
        if isSaved then
            for kind in pairs(SHARED_KINDS) do
                local m = SharedMsg(p, kind)
                if m then msgs[#msgs + 1] = m end
            end
        end
        for _, m in ipairs(MarkMsgs(p)) do msgs[#msgs + 1] = m end
        for _, m in ipairs(LinkMsgs(p)) do msgs[#msgs + 1] = m end
        for _, m in ipairs(SubMsgs(p)) do msgs[#msgs + 1] = m end
        -- A full queue takes none of it: try once more a little later,
        -- built afresh (they may have left the group meanwhile).
        if not ns.CrewSendTo(name, msgs) and not again then
            C_Timer.After(20, ns.Safe(function() SendAll(name, saved, peer, true) end))
        end
    end
    ns.CrewOnPeer(SendAll)
end

---------------------------------------------------------------------------
-- Changing the plan yourself
---------------------------------------------------------------------------
local function NewPlan(raid)
    local st = Store()
    if not st then return nil end
    local now = time()
    st.plan = { id = (Key(UnitName("player")) or "x") .. ":" .. now, raid = raid, at = now, by = Me(), lead = Me() }
    st.roster = {}
    st.links = {}
    st.subs = {}
    st.archive = {}
    st.archiveSince = time()
    return st.plan
end

-- fields: { raid = "bd"|"hyjal"|"ony", start = time or false (clear), note = text }.
-- Starts a plan when there's none (needs a raid). Returns the plan or nil, why.
function ns.RaidPlanSet(fields)
    if type(fields) ~= "table" then return nil, "nothing to change" end
    local p = ns.RaidPlan()
    if fields.raid ~= nil and not RAID_BY_KEY[fields.raid] then return nil, "unknown raid" end
    if fields.raid and ns.RaidGuest(p) and fields.raid ~= p.raid then
        return nil, "Only the starter or their saved crew can switch raids. Leave this plan first to start your own."
    end
    -- The HR text goes out in the public ad: the starter and saved crew only.
    local guest = ns.RaidGuest(p)
    if fields.hr ~= nil and guest then
        return nil, "Only the starter or their saved crew can set the HR text: it goes in the public ad."
    end
    local sr = fields.sr ~= nil and tonumber(fields.sr) or nil
    if fields.sr ~= nil and (not sr or sr < 0 or sr > 3) then return nil, "soft reserves: 0 (MS > OS), 1, 2 or 3" end
    local slots
    if type(fields.slots) == "table" then
        slots = ParseSlots((tonumber(fields.slots.tank) or -1) .. "/" .. (tonumber(fields.slots.heal) or -1)
            .. "/" .. (tonumber(fields.slots.dps) or -1))
        if not slots then return nil, "tanks, healers and DPS: whole numbers from 0 to " .. SLOT_MAX .. " (not all 0)" end
    end
    -- ask = "SHAMAN" (any) or "SHAMAN3" (a spec) with on = true/false;
    -- asks = false drops them all. Any and a spec of one class don't mix:
    -- the newer ask replaces the other, and "SHAMAN" off drops its specs too.
    local askClass, askSpec
    if fields.ask ~= nil then
        askClass, askSpec = AskInfo(fields.ask)
        if not askClass then return nil, "unknown class or spec" end
        if fields.on and p and type(p.asks) == "table" and not p.asks[fields.ask] then
            local n = 0
            for key in pairs(p.asks) do
                local c, s = AskInfo(key)
                -- What this ask would replace doesn't count.
                if c and not (c == askClass and (askSpec == nil or s == nil)) then n = n + 1 end
            end
            if n >= ASK_MAX then return nil, "the ad can ask for " .. ASK_MAX .. " classes or specs at most. Drop one first." end
        end
    end
    if not p then
        if not fields.raid then return nil, "no raid plan yet. Start one: " .. (ns.RAID_CMD or "/poogey raid") .. " bd|hyjal|ony" end
        p = NewPlan(fields.raid)
        if not p then return nil, "not ready yet" end
        dirtyAd = true
    end
    -- A different raid size starts again from that size's numbers.
    if fields.raid and fields.raid ~= p.raid and RAID_BY_KEY[p.raid] and RAID_BY_KEY[p.raid].size ~= RAID_BY_KEY[fields.raid].size then
        p.slots = nil
    end
    if fields.raid then p.raid = fields.raid end
    if slots then p.slots = slots elseif fields.slots == false then p.slots = nil end
    if fields.asks == false then p.asks = nil end
    if askClass then
        local asks = type(p.asks) == "table" and p.asks or {}
        if askSpec then
            if fields.on then asks[askClass.token] = nil end
        else
            for n in ipairs(askClass.specs) do asks[askClass.token .. n] = nil end
        end
        asks[fields.ask] = fields.on and true or nil
        p.asks = next(asks) and asks or nil
    end
    if fields.start == false then p.start = nil elseif type(fields.start) == "number" then p.start = fields.start end
    if fields.note ~= nil then p.note = Text(fields.note, 80) end
    if fields.hr ~= nil then p.hr = HrText(fields.hr) end   -- hard reserves for the ad, in the crew's own words ("" = none)
    if sr then p.sr = math.floor(sr) end
    -- The plan travels as one message: the HR text gives way when it's full.
    -- (A guest's copy isn't touched: theirs is never taken by anyone.)
    if not guest and FitHr(p) then
        ns.Print("the HR text was shortened to fit: " .. (p.hr or "(nothing fits; shorten the note first)"))
    end
    p.at, p.by, p.ended = time(), Me(), nil
    dirtyPlan = true
    if fields.raid and ns.GroupSetTarget then
        local r = RAID_BY_KEY[fields.raid]
        pcall(ns.GroupSetTarget, r.size, r.key)
    end
    Schedule()
    Changed()
    return p
end

function ns.RaidPlanEnd()
    local p = ns.RaidPlan()
    if not p then return false end
    if ns.WebPlanEnded then pcall(ns.WebPlanEnded, p.id) end
    if ns.RaidGuest(p) then
        -- Local exit. Never queue or snapshot an end for someone else's plan.
        -- Retain the run for pending loot updates and ignore later edits to
        -- this same guest plan. A different plan can still be adopted.
        p.ended = true
        dirtyPlan = false
        Changed()
        return true, "You left the plan. The group still has it."
    end
    p.ended, p.at, p.by = true, time(), Me()
    dirtyPlan = true
    Schedule()
    Changed()
    return true
end

function ns.RaidSetAd(text)
    local p = ns.RaidPlan()
    if not p then return false end
    if ns.RaidGuest(p) then return false end
    p.ad = Text(text, 140)
    p.adTextAt = time()
    dirtyAd = true
    Schedule()
    Changed()
    return true
end

-- Send new wording for a canned whisper (kind "offer" or "join") to the
-- crew; "" clears it (everyone goes back to their own). Only from a click
-- or command. Nothing is whispered to anyone: it's only the wording.
function ns.RaidShareText(kind, text)
    local p = ns.RaidPlan()
    if not p or ns.RaidGuest(p) or not SHARED_KINDS[kind] then return false end
    if type(p.msgs) ~= "table" then p.msgs = {} end
    p.msgs[kind] = { text = Text(text, 150), by = Me(), at = time() }
    dirtyMsgs[kind] = true
    Schedule()
    Changed()
    return true
end

-- The crew's wording for kind while a plan is active, for the Raid Builder tab's
-- Whisper buttons. nil = use the standard text (also when you turned
-- the crew's messages off). Returns text, by, at.
function ns.RaidSharedText(kind)
    local st = Store()
    local p = ns.RaidPlan()
    if not p or not st or st.useShared == false or type(p.msgs) ~= "table" then return nil end
    local m = p.msgs[kind]
    if type(m) ~= "table" or type(m.text) ~= "string" or m.text == "" then return nil end
    return m.text, m.by, m.at
end

function ns.RaidUseShared()
    local st = Store()
    return not st or st.useShared ~= false
end
function ns.RaidSetUseShared(on)
    local st = Store()
    if not st then return end
    if on then st.useShared = nil else st.useShared = false end
    Changed()
end

-- "Came with": players who joined together (WoW Forever invites one at a
-- time, so it's set by hand). Each player has at most one group id; the
-- newest link anyone in the crew set wins.
local function LinkOf(st, pk)
    local row = st.links[pk]
    local best
    if type(row) == "table" then
        for _, e in pairs(row) do
            if type(e) == "table" and type(e.at) == "number" and (not best or e.at > best.at) then best = e end
        end
    end
    return best and type(best.g) == "string" and best.g ~= "" and best.g or nil
end

local function SetLink(st, name, g)
    name = Short(name)
    local pk = ValidName(name) and Key(name)
    if not pk then return end
    local row = st.links[pk]
    if type(row) ~= "table" then
        row = {}
        st.links[pk] = row
    end
    row[ME] = { n = Pretty(name), g = g or "", at = time() }
    dirtyLinks[pk] = true
end

-- Link two (or more) players: they join the first one's group, or a new one.
function ns.RaidLink(...)
    local st = Store()
    if not ns.RaidPlan() or not st then return false end
    local names = {}
    for i = 1, select("#", ...) do
        local n = Short(select(i, ...))
        if ValidName(n) and Key(n) then names[#names + 1] = n end
    end
    if #names < 2 then return false end
    if ns.IsTestPlayer then
        local tests = 0
        for _, n in ipairs(names) do if ns.IsTestPlayer(n) then tests = tests + 1 end end
        if tests > 0 and tests < #names then
            ns.Print("test players can only be linked to each other.")
            return false
        end
    end
    local g
    for _, n in ipairs(names) do g = g or LinkOf(st, Key(n)) end
    g = g or (Key(names[1]) .. time() % 100000)
    for _, n in ipairs(names) do SetLink(st, n, g) end
    Schedule()
    Changed()
    return true
end

-- Take a player out of their "came with" group.
function ns.RaidUnlink(name)
    name = Short(name)
    local st = Store()
    if not ns.RaidPlan() or not st or not ValidName(name) then return false end
    SetLink(st, name, "")
    Schedule()
    Changed()
    return true
end

-- name -> list of the others they came with (only groups of 2 or more).
local function LinkGroups(st)
    local byGroup, of = {}, {}
    for pk, row in pairs(st.links) do
        local g = LinkOf(st, pk)
        if g then
            local best
            for _, e in pairs(row) do
                if type(e) == "table" and type(e.at) == "number" and (not best or e.at > best.at) then best = e end
            end
            byGroup[g] = byGroup[g] or {}
            table.insert(byGroup[g], best.n or pk)
            of[pk] = g
        end
    end
    return byGroup, of
end

-- Planned raid groups ("subs", so they aren't mixed up with the "came
-- with" groups above): which of the raid's groups 1-8 each player should
-- sit in. Per player, the newest choice anyone allowed made wins; 0 = no
-- group. Read them through ns.RaidRoster()'s e.sub, which also drops what
-- doesn't fit (a 6th player, a group the raid size doesn't have).
local function SubEntry(st, pk)
    local row = st.subs[pk]
    local best
    if type(row) == "table" then
        for _, e in pairs(row) do
            if type(e) == "table" and type(e.at) == "number" and (not best or e.at > best.at) then best = e end
        end
    end
    return best
end

function ns.RaidSubCount(p)
    p = p or ns.RaidPlan()
    local r = p and RAID_BY_KEY[p.raid]
    return r and math.floor(r.size / 5) or 0
end

-- Who may plan the groups: the starter and their saved crew, and in a
-- plan you hold as a guest only the raid's leader and assistants.
function ns.RaidCanSetSubs()
    local p = ns.RaidPlan()
    if not p then return false, "no raid plan yet." end
    if ns.RaidGuest(p) and not (ns.API.CanArrangeRaid and ns.API.CanArrangeRaid()) then
        return false, "Only the starter, their saved crew, or the raid's leader and assistants can plan the groups."
    end
    return true
end

local function SetSub(st, name, sub)
    name = Short(name)
    local pk = ValidName(name) and Key(name)
    if not pk then return false end
    local row = st.subs[pk]
    if type(row) ~= "table" then
        row = {}
        st.subs[pk] = row
    end
    row[ME] = { n = Pretty(name), g = sub, at = time(), by = Me() }
    dirtySubs[pk] = true
    return true
end

-- Put a player in planned group 1-8 (0 or nil = no group). Returns true,
-- or false and why.
function ns.RaidSetSub(name, sub)
    local st = Store()
    local ok, why = ns.RaidCanSetSubs()
    if not ok or not st then return false, why or "not ready yet" end
    sub = math.floor(tonumber(sub) or 0)
    local max = ns.RaidSubCount()
    if sub < 0 or sub > max then return false, "this raid has groups 1 to " .. max .. "." end
    if sub > 0 then
        local n = 0
        for _, e in ipairs(ns.RaidRoster()) do
            if e.planSub == sub and Key(e.name) ~= Key(name) then n = n + 1 end   -- the plan's 5, not the real raid's
        end
        if n >= 5 then return false, "group " .. sub .. " is full (5). Move someone out first." end
    end
    if not SetSub(st, name, sub) then return false, "that isn't a player name." end
    Schedule()
    Changed()
    return true
end

-- Many at once: map = { [name] = sub }. The caller keeps groups to 5.
function ns.RaidSetSubs(map)
    local st = Store()
    local ok, why = ns.RaidCanSetSubs()
    if not ok or not st or type(map) ~= "table" then return false, why or "not ready yet" end
    local max = ns.RaidSubCount()
    local n = 0
    for name, sub in pairs(map) do
        sub = math.floor(tonumber(sub) or 0)
        if sub >= 0 and sub <= max and SetSub(st, name, sub) then n = n + 1 end
    end
    Schedule()
    Changed()
    return true, n
end

-- Shared archive (Alt-click on the raid lists). on = true archives,
-- false restores. Works with or without a plan. Only from a click.
local function ArchiveEntry(st, pk)
    local row = st.archive[pk]
    local best
    if type(row) == "table" then
        for _, e in pairs(row) do
            if type(e) == "table" and type(e.at) == "number" and time() - e.at <= KEEP
                and e.at >= (tonumber(st.archiveSince) or 0) and (not best or e.at > best.at) then best = e end
        end
    end
    return best
end

function ns.RaidArchive(name, on)
    name = Short(name)
    local st = Store()
    local pk = ValidName(name) and Key(name)
    if not st or not pk then return false end
    for k, r in pairs(st.archive) do   -- forget old clicks
        if k ~= pk and not ArchiveEntry(st, k) then st.archive[k] = nil end
        if type(r) ~= "table" then st.archive[k] = nil end
    end
    local row = st.archive[pk]
    if type(row) ~= "table" then
        row = {}
        st.archive[pk] = row
    end
    row[ME] = { n = Pretty(name), on = on and true or false, at = time(), by = Me() }
    dirtyArchive[pk] = true
    Schedule()
    Changed()
    return true
end

-- Archived? Returns true, by, at (or false).
function ns.RaidArchived(name)
    local st = Store()
    local pk = Key(name)
    if not st or not pk then return false end
    local e = ArchiveEntry(st, pk)
    if e and e.on then return true, e.by or "?", e.at end
    return false
end

-- Everyone archived, newest first: { name, by, at }.
function ns.RaidArchivedList()
    local st = Store()
    local out = {}
    if not st then return out end
    for pk in pairs(st.archive) do
        local e = ArchiveEntry(st, pk)
        if e and e.on then out[#out + 1] = { name = e.n or pk, by = e.by or "?", at = e.at } end
    end
    table.sort(out, function(a, b) return a.at > b.at end)
    return out
end

-- A player whispered you: bring them back from the archive for everyone
-- (only when they were archived, so chatty players send nothing more).
ns.On("CHAT_MSG_WHISPER", function(_, text, name)
    if IsSecret(text) or IsSecret(name) or not ValidName(Short(name)) or ns.IsTestPlayer(name) then return end
    if ns.RaidArchived(name) then ns.RaidArchive(name, false) end
end)

-- When YOU last posted the crew's ad (for "answers to my ad"), or nil.
function ns.RaidMyPostAt()
    local p = ns.RaidPlan()
    if not p or type(p.posts) ~= "table" then return nil end
    return tonumber(p.posts[Key(Me())])
end

-- Test mode: a made-up crew mate's mark (never sent), or clear them all.
function ns.RaidTestMark(name, status, role, byName, age)
    local st = Store()
    local pk, bk = Key(name), Key(byName)
    if not ns.RaidPlan() or not st or not pk or not bk or not STATUSES[status] then return end
    if type(st.roster[pk]) ~= "table" then st.roster[pk] = {} end
    st.roster[pk][bk] = { n = Pretty(name), st = status, role = ROLES[role] and role or nil,
        at = time() - (age or 0), by = Pretty(byName) }
    Changed()
end
function ns.RaidTestClear()
    local st = Store()
    if not st then return end
    for _, tbl in ipairs({ st.roster, st.links, st.archive, st.subs }) do
        for pk, row in pairs(tbl) do
            local test = ns.IsTestPlayer and ns.IsTestPlayer(pk)
            if type(row) == "table" then
                for bk in pairs(row) do
                    if test or (ns.IsTestPlayer and ns.IsTestPlayer(bk)) then row[bk] = nil end
                end
                if next(row) == nil then tbl[pk] = nil end
            end
        end
    end
    Changed()
end

local function LatestMark(row)
    local best
    if type(row) == "table" then
        for _, e in pairs(row) do
            if type(e) == "table" and type(e.at) == "number" and STATUSES[e.st]
                and (not best or e.at > best.at or (e.at == best.at and tostring(e.by) > tostring(best.by))) then
                best = e
            end
        end
    end
    return best
end

-- Direct lookup for Find people and whisper text. Building the roster
-- here would recurse through the player's default role.
function ns.RaidMarkedRole(name)
    local st = Store()
    if not st or not ns.RaidPlan() then return end
    local e = LatestMark(st.roster[Key(name)])
    if e and ROLES[e.role] then return e.role end
end

function ns.RaidOnRoster(name)
    local st = Store()
    if not st or not ns.RaidPlan() then return false end
    local e = LatestMark(st.roster[Key(name)])
    return e ~= nil and e.st ~= "none"
end

-- Mark a player for the plan: status coming / maybe / declined, or nil to
-- clear your mark. role: tank / heal / dps or nil (keeps the one you set).
function ns.RaidMark(name, status, role)
    name = Short(name)
    local p = ns.RaidPlan()
    local st = Store()
    local pk = ValidName(name) and Key(name)
    if not p or not st or not pk then return false end
    if status ~= nil and not STATUSES[status] then return false end
    local row = st.roster[pk]
    if type(row) ~= "table" then
        row = {}
        st.roster[pk] = row
    end
    local old = LatestMark(row)
    local chosen = ROLES[role] and role or (status and old and ROLES[old.role] and old.role)
    if not chosen and status and ns.GroupRecruitRole then chosen = ns.GroupRecruitRole(name) end
    row[ME] = { n = Pretty(name), st = status or "none", role = chosen or nil,
        at = time(), by = Me() }
    dirtyMarks[pk] = true
    Schedule()
    Changed()
    return true
end

---------------------------------------------------------------------------
-- Receiving from saved friends and group members
---------------------------------------------------------------------------
-- When each crew mate last posted the ad (p.posts[key] = time), for "whose turn".
local function NotePost(p, name, at)
    local k = Key(name)
    if not k or type(at) ~= "number" then return end
    if type(p.posts) ~= "table" then p.posts = {} end
    if (tonumber(p.posts[k]) or 0) < at then p.posts[k] = at end
end

local function Fields(text)
    local out = {}
    for f in (text .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = f end
    return out
end

-- Plans from a group member who isn't saved crew ("peer") are taken with
-- care: theirs never replaces a plan you have going, they can't end yours
-- or change who started it, and a plan taken that way is marked guest so
-- it's passed on only inside the group, never to your own saved crew.
local otherPlanTold = {}
local function OnPlan(_, fromName, text, saved, peer)
    if not (saved or peer) then return end
    local f = Fields(text)
    local id, raid, startIn, age, ended, by, note, lead, sr = f[2], f[3], f[4], tonumber(f[5]), f[6], f[7], f[8], f[9], tonumber(f[10])
    if type(id) ~= "string" or #id < 3 or #id > 40 or not RAID_BY_KEY[raid] or not age or age < 0 or age > KEEP then return end
    local now = time()
    local at = now - age
    local st = Store()
    if not st then return end
    local cur = RawPlan()
    -- A saved mate who holds it as a guest of some group passes it on as a
    -- guest plan too, or it would spread to the rest of our crew.
    local fromPeer, adopt = (not saved) or f[11] == "1", false
    -- Is the sender this plan's starter (as I know it, or as a new plan names it)?
    local hrLead = f[9]
    if cur and cur.id == id then hrLead = cur.lead end
    local hrStarter = type(hrLead) == "string" and hrLead ~= "" and Key(hrLead) == Key(fromName)
    if fromPeer then
        if cur and cur.id == id then
            if cur.ended and ns.RaidGuest(cur) then return end
            local lk = type(cur.lead) == "string" and Key(cur.lead) or nil
            local starter = lk ~= nil and lk == Key(fromName)
            if not starter then
                -- Not the starter: no ending or reviving it, no new
                -- starter, no switching the raid.
                if ended == "1" or cur.ended then return end
                lead, raid = nil, cur.raid
            end
        elseif ended == "1" then
            return
        elseif cur and not cur.ended and not (cur.guest and not (type(cur.lead) == "string"
            and ns.CrewInGroup and ns.CrewInGroup(cur.lead))) then
            -- I have a plan going (not a leftover from a group I've left).
            local fk = Key(fromName) or "?"
            if not otherPlanTold[fk] or now - otherPlanTold[fk] > 600 then
                otherPlanTold[fk] = now
                ns.Print(Pretty(Clean(fromName, 24)) .. "'s group has its own raid plan. You still have yours; end it ("
                    .. (ns.RAID_CMD or "/poogey raid") .. " end) to get theirs.")
            end
            return
        else
            adopt = true   -- nothing going here: take the group's plan
        end
    elseif cur and cur.guest and cur.id ~= id then
        adopt = true       -- my own crew's plan always replaces a guest one
    elseif cur and cur.id ~= id and not cur.ended and ended == "1" then
        return             -- a crew mate's old, ended plan never wipes the one I have going
    end
    if cur and not adopt and (cur.at > at or (cur.at == at and cur.id >= id)) then return end
    local newPlan = not cur or cur.id ~= id
    local old = cur and { raid = cur.raid, start = cur.start } or nil
    local mins = tonumber(startIn)
    local start = (mins and mins > -720 and mins < 2880) and (now + mins * 60) or nil
    if newPlan then
        st.plan = { id = id, raid = raid, at = at }
        st.roster = {}
        st.links = {}
        st.subs = {}
        if not fromPeer then   -- the archive is the saved crew's: a guest plan leaves it be
            st.archive = {}
            st.archiveSince = time()
        end
    end
    local p = st.plan
    if newPlan then p.guest = fromPeer or nil elseif not fromPeer then p.guest = nil end
    p.raid, p.start, p.at, p.ended = raid, start, at, ended == "1" or nil
    p.by = Pretty(Clean((by and by ~= "") and by or fromName, 24))
    p.note = Text(note, 80)
    if sr and sr >= 0 and sr <= 3 then p.sr = math.floor(sr) end
    -- Field 14, the hard reserves as typed: missing (an older sender) keeps
    -- what we have, unless it's a new plan.
    -- It goes out in the public ad, so only saved crew and the plan's
    -- starter may set it, like the ad itself.
    if newPlan then p.hr = nil end
    if type(f[14]) == "string" and (not fromPeer or hrStarter) then
        local hr = HrText(f[14])
        p.hr = hr ~= "" and hr or nil
    end
    -- Field 12, the crew's own slots: "" = the size's numbers; missing (an
    -- older sender) keeps what we have, unless it's a new plan.
    if f[12] ~= nil then
        p.slots = ParseSlots(f[12])
    elseif newPlan or (old and RAID_BY_KEY[old.raid] and RAID_BY_KEY[old.raid].size ~= RAID_BY_KEY[raid].size) then
        p.slots = nil   -- an older sender switched the raid size
    end
    -- Field 13, the classes the crew asks for: missing (an older sender)
    -- keeps what we have. Only letters we know count.
    if type(f[13]) == "string" and f[13] ~= "" and #f[13] <= 16 then p.asks = ParseAsks(f[13]) end
    -- Who started it (field 9; older senders don't have it).
    if lead and lead ~= "" then p.lead = Pretty(Clean(lead, 24)) elseif newPlan then p.lead = p.by end
    -- One chat line for news (not for the same plan arriving again at login).
    local moved = old and old.start and start and math.abs(old.start - start) > 90
    if not p.ended and (newPlan or (old and old.raid ~= raid) or moved or (old and (old.start == nil) ~= (start == nil))) then
        local r = RAID_BY_KEY[raid]
        ns.Print(p.by .. " planned " .. r.name .. " (" .. r.size .. ")"
            .. (start and (" at " .. ns.RaidTimeText(start)) or "") .. ". " .. (ns.RAID_CMD or "/poogey raid") .. " for the plan.")
    elseif p.ended and cur and not cur.ended then
        ns.Print(p.by .. " ended the raid plan.")
    end
    Changed()
end

local function OnAd(_, fromName, text, saved, peer)
    if not (saved or peer) then return end
    local f = Fields(text)
    local p = RawPlan()
    if not p or f[2] ~= p.id then return end
    local now = time()
    local textAge, postAge = tonumber(f[3]), tonumber(f[4])
    -- The ad's wording is posted in public by whoever clicks next: only saved crew may set it.
    if saved and textAge and textAge >= 0 and textAge <= KEEP and now - textAge > (p.adTextAt or 0) then
        p.ad = Text(f[7], 140)
        p.adTextAt = now - textAge
    end
    -- Someone not saved can only report their own post, not another player's.
    local postName = (saved and f[5] and f[5] ~= "") and f[5] or fromName
    local postBy = Clean(postName, 24)
    if postAge and postAge >= 0 and postAge <= KEEP then NotePost(p, postBy, now - postAge) end
    if postAge and postAge >= 0 and postAge <= KEEP and now - postAge > (p.adAt or 0) then
        p.adAt = now - postAge
        p.adBy = Pretty(Clean(postName, 24))
        p.adChan = Clean(f[6], 30)
    end
    Changed()
end

local function OnMarks(fromKey, fromName, text, saved, peer)
    if not (saved or peer) then return end
    local id, body = text:match("^R1\t([^\t]+)\t(.*)$")
    local p = RawPlan()
    local st = Store()
    if not p or not st or id ~= p.id or not body then return end
    local now = time()
    for item in body:gmatch("[^;]+") do
        local name, status, role, age = item:match("^([^,]+),([^,]*),([^,]*),(%d+)$")
        age = tonumber(age)
        if name and STATUSES[status] and age and age <= KEEP and #name <= 24 and not name:find("[%s|]") then
            local pk = Key(name)
            if pk then
                local row = st.roster[pk]
                if type(row) ~= "table" then
                    row = {}
                    st.roster[pk] = row
                end
                row[fromKey] = { n = Pretty(name), st = status, role = ROLES[role] and role or nil,
                    at = now - age, by = Pretty(fromName) }
            end
        end
    end
    Changed()
end

local function OnLinks(fromKey, _, text, saved, peer)
    if not (saved or peer) then return end
    local id, body = text:match("^L1\t([^\t]+)\t(.*)$")
    local p = RawPlan()
    local st = Store()
    if not p or not st or id ~= p.id or not body then return end
    local now = time()
    for item in body:gmatch("[^;]+") do
        local name, g, age = item:match("^([^,]+),([^,]*),(%d+)$")
        age = tonumber(age)
        if name and age and age <= KEEP and #name <= 24 and #g <= 30 and not name:find("[%s|]") then
            local pk = Key(name)
            if pk then
                local row = st.links[pk]
                if type(row) ~= "table" then
                    row = {}
                    st.links[pk] = row
                end
                row[fromKey] = { n = Pretty(name), g = g, at = now - age }
            end
        end
    end
    Changed()
end

-- Planned raid groups. These can end up moving real people when the
-- leader clicks, so a group member who isn't saved crew only counts when
-- they started the plan or are the raid's leader or an assistant now.
local function OnSubs(fromKey, fromName, text, saved, peer)
    if not (saved or peer) then return end
    local id, body = text:match("^G1\t([^\t]+)\t(.*)$")
    local p = RawPlan()
    local st = Store()
    if not p or not st or id ~= p.id or not body then return end
    if not saved then
        local fk = Key(fromName)
        local allowed = fk ~= nil and type(p.lead) == "string" and fk == Key(p.lead)
        if not allowed and ns.API.RaidUnits then
            for _, u in ipairs(ns.API.RaidUnits()) do
                if Key(u.name) == fk and u.rank > 0 then allowed = true break end
            end
        end
        if not allowed then return end
    end
    local now = time()
    local by = Pretty(Clean(fromName, 24))
    local n = 0
    for item in body:gmatch("[^;]+") do
        local name, sub, age = item:match("^([^,]+),(%d),(%d+)$")
        sub, age = tonumber(sub), tonumber(age)
        n = n + 1
        if n > 80 then break end
        if name and sub and sub <= 8 and age and age <= KEEP and ValidName(name) then
            local pk = Key(name)
            if pk then
                local row = st.subs[pk]
                if type(row) ~= "table" then
                    row = {}
                    st.subs[pk] = row
                end
                row[fromKey] = { n = Pretty(name), g = sub, at = now - age, by = by }
            end
        end
    end
    Changed()
end

local function OnArchive(fromKey, fromName, text, saved)
    if not saved then return end
    local body = text:match("^Z1\t(.*)$")
    local st = Store()
    if not body or not st then return end
    local now = time()
    for item in body:gmatch("[^;]+") do
        local name, on, age = item:match("^([^,]+),([01]),(%d+)$")
        age = tonumber(age)
        if name and age and age <= KEEP and ValidName(name) then
            local pk = Key(name)
            if pk then
                local row = st.archive[pk]
                if type(row) ~= "table" then
                    row = {}
                    st.archive[pk] = row
                end
                row[fromKey] = { n = Pretty(name), on = on == "1", at = now - age, by = Pretty(Clean(fromName, 24)) }
            end
        end
    end
    Changed()
end

local function OnShared(_, fromName, text, saved)
    if not saved then return end
    local f = Fields(text)
    local p = RawPlan()
    local kind, age = f[3], tonumber(f[4])
    if not p or f[2] ~= p.id or not SHARED_KINDS[kind] or not age or age < 0 or age > KEEP then return end
    local at = time() - age
    if type(p.msgs) ~= "table" then p.msgs = {} end
    local cur = p.msgs[kind]
    if type(cur) == "table" and type(cur.at) == "number" and cur.at >= at then return end
    local by = Pretty(Clean((f[5] and f[5] ~= "") and f[5] or fromName, 24))
    local t = Text(f[6], 150)
    p.msgs[kind] = { text = t, by = by, at = at }
    if not p.ended then
        ns.Print(by .. (t == "" and (" cleared the crew's " .. SHARED_KINDS[kind] .. ".")
            or (" changed the crew's " .. SHARED_KINDS[kind] .. ": \"" .. t .. "\"")))
    end
    Changed()
end

if ns.CrewRegister then
    ns.CrewRegister("M1", OnShared)
    ns.CrewRegister("L1", OnLinks)
    ns.CrewRegister("G1", OnSubs)
    ns.CrewRegister("Z1", OnArchive)
    ns.CrewRegister("P1", OnPlan)
    ns.CrewRegister("A1", OnAd)
    ns.CrewRegister("R1", OnMarks)
end

---------------------------------------------------------------------------
-- Reading: roster and progress
---------------------------------------------------------------------------
-- A correction changes only the role. Group members without an attendance
-- mark keep "none" so leaving the group does not promise them a spot.
function ns.RaidSetRole(name, role)
    local p = ns.RaidPlan()
    if not p or not ROLES[role] then return end
    for _, e in ipairs(ns.RaidRoster()) do
        if Key(e.name) == Key(name) then
            local status = e.mark or (e.inGroup and "none" or e.status)
            if not e.mark and Key(name) == Key(p.lead) then status = "coming" end
            return ns.RaidMark(name, status, role)
        end
    end
end

-- Every player the plan knows about, sorted: in your group, coming, maybe,
-- declined. Each: { name, status, role, by, at, inGroup, fromYes }.
function ns.RaidRoster()
    local out, seen, removed = {}, {}, {}
    local st = Store()
    local p = ns.RaidPlan()
    if not p or not st then return out end
    local inGroup, classes = {}, {}
    local mk = Key(UnitName("player"))
    if mk then
        inGroup[mk] = Me()
        local okC, _, mine = pcall(UnitClass, "player")
        if okC and type(mine) == "string" and not IsSecret(mine) then classes[mk] = mine end
    end
    for _, m in ipairs(ns.API.GroupMembers()) do
        local k = Key(m.name)
        if k then inGroup[k], classes[k] = m.name, m.class end
        if k and ns.RaidNoteFull then ns.RaidNoteFull(m.name) end
    end
    for pk, row in pairs(st.roster) do
        local best = LatestMark(row)
        if best and best.st == "none" then removed[pk] = true end
        if best and (best.st ~= "none" or inGroup[pk]) then
            seen[pk] = true
            out[#out + 1] = { name = best.n or pk, status = inGroup[pk] and "ingroup" or best.st, mark = best.st,
                role = ROLES[best.role] and best.role or nil, by = best.by or "?", at = best.at, inGroup = inGroup[pk] ~= nil }
        end
    end
    for pk, n in pairs(inGroup) do
        if not seen[pk] then
            seen[pk] = true
            out[#out + 1] = { name = Pretty(n), status = "ingroup", inGroup = true }
        end
    end
    for _, e in ipairs(out) do
        if Key(e.name) == mk then e.me = true end
    end
    -- Whoever started the plan is coming unless they say otherwise.
    local lk = type(p.lead) == "string" and Key(p.lead) or nil
    if lk and not seen[lk] and not removed[lk] then
        seen[lk] = true
        out[#out + 1] = { name = Pretty(p.lead), status = "coming", by = Pretty(p.lead), at = p.at, lead = true }
    end
    -- Crew contacts who said yes (or were invited) count as coming.
    if ns.CrewList then
        for _, c in ipairs(ns.CrewList()) do
            local pk = Key(c.name)
            if pk and not seen[pk] and not removed[pk] and (c.status == "said yes" or c.status == "invited") and c.at >= p.at - 3600 then
                seen[pk] = true
                out[#out + 1] = { name = c.name, status = "coming", by = c.by, at = c.at, fromYes = true }
            end
        end
    end
    for _, e in ipairs(out) do
        if e.inGroup then e.class = classes[Key(e.name)] end
        -- Not in the group yet: the class from their post or a whisper, and
        -- their first and last name when a whisper gave it. Your screen
        -- only; the Classes count still takes people in the raid.
        if not e.class then
            local mine, firm = nil, false
            if ns.RaidInboxClass then mine, firm = ns.RaidInboxClass(e.name) end
            local cl = (firm and mine) or (ns.GroupClassOf and ns.GroupClassOf(e.name)) or mine
            if CLASS_BY_TOKEN[cl or ""] then e.class = cl end
        end
        e.full = ns.RaidInboxFull and ns.RaidInboxFull(e.name) or nil
        if not e.role and e.inGroup and ns.GroupRoleOf then
            e.role, e.guessedRole = ns.GroupRoleOf(e.name, e.class)
        elseif not e.role and (e.status == "coming" or e.status == "maybe") and ns.GroupRecruitRole then
            e.role = ns.GroupRecruitRole(e.name)
        end
        local a, aby = ns.RaidArchived(e.name)
        if a then e.archived, e.archivedBy = true, aby end
    end
    -- Archived players are off the plan (Chris, raid night): only someone
    -- already in the group stays. Restore brings them back with their mark.
    for i = #out, 1, -1 do
        local e = out[i]
        if e.archived and e.status ~= "ingroup" and not e.me then table.remove(out, i) end
    end
    -- Raid groups: e.sub = the box they show in, e.planSub = the group planned for them (1-8), e.realSub =
    -- the group they're in now. Only people in the raid, coming or maybe
    -- hold a planned place; a group keeps its first five.
    local maxSub = ns.RaidSubCount(p)
    local realSub = {}
    if ns.API.RaidUnits then
        for _, u in ipairs(ns.API.RaidUnits()) do
            local k = Key(u.name)
            if k then realSub[k] = u.sub end
        end
    end
    -- The groups mirror the real raid (Chris, raid night): someone in the
    -- raid sits in the group they're really in (e.sub); their saved plan
    -- group is e.planSub, which Move raid uses. People not in the raid yet
    -- fill what's left of their planned group.
    local planned, realCount = {}, {}
    for _, e in ipairs(out) do
        local k = Key(e.name)
        e.realSub = k and realSub[k] or nil
        local s = k and e.status ~= "declined" and not (e.archived and e.status ~= "ingroup") and SubEntry(st, k) or nil
        local g = s and tonumber(s.g)
        if g and (g < 1 or g > maxSub) then g = nil end
        if e.realSub then
            e.planSub = g
            if e.realSub <= maxSub then
                e.sub = e.realSub
                realCount[e.realSub] = (realCount[e.realSub] or 0) + 1
            end
            if g and s then e.subBy, e.subAt = s.by, s.at end
        elseif g then
            e.planSub, e.subBy, e.subAt = g, s.by, s.at   -- kept even when the box is full of real members
            planned[g] = planned[g] or {}
            table.insert(planned[g], { e = e, at = s.at, by = s.by })
        end
    end
    for g, list in pairs(planned) do
        table.sort(list, function(a, b)
            if a.at ~= b.at then return a.at < b.at end
            return a.e.name < b.e.name
        end)
        for i = 1, math.min(#list, 5 - (realCount[g] or 0)) do
            list[i].e.sub = g
        end
    end
    -- "Came with": e.with = the others in their group (2 or more), e.group = its id.
    local byGroup, of = LinkGroups(st)
    for _, e in ipairs(out) do
        local g = of[Key(e.name)]
        if g and #byGroup[g] >= 2 then
            e.group = g
            e.with = {}
            for _, n in ipairs(byGroup[g]) do
                if Key(n) ~= Key(e.name) then e.with[#e.with + 1] = n end
            end
        end
    end
    table.sort(out, function(a, b)
        local oa, ob = ORDER[a.status] or 9, ORDER[b.status] or 9
        if oa ~= ob then return oa < ob end
        return a.name < b.name
    end)
    return out
end

-- A name in its class colour, for crew mates and anyone else: the class
-- from your group, your own characters, the Whispers view (Set class) or
-- their post. Unknown classes stay as they are.
local classCache, classCacheAt = {}, 0
function ns.RaidClassOf(name)
    local k = Key(name)
    if not k then return nil end
    local now = GetTime()
    if now - classCacheAt > 2 then
        classCache, classCacheAt = {}, now
        local mk = Key(UnitName("player"))
        local okC, _, mine = pcall(UnitClass, "player")
        if mk and okC and type(mine) == "string" and not IsSecret(mine) then classCache[mk] = mine end
        for _, m in ipairs(ns.API.GroupMembers()) do
            local gk = Key(m.name)
            if gk and m.class then classCache[gk] = m.class end
        end
        local chars = type(ns.db) == "table" and ns.db.chars
        if type(chars) == "table" then
            for ck, c in pairs(chars) do
                local ak = type(ck) == "string" and Key(ck)
                if ak and not classCache[ak] and type(c) == "table" and CLASS_BY_TOKEN[c.class or ""] then classCache[ak] = c.class end
            end
        end
    end
    local cl = classCache[k]
    if not cl then
        -- The roster's order: a class you set, their post, a guess from a whisper.
        local mine, firm = nil, false
        if ns.RaidInboxClass then mine, firm = ns.RaidInboxClass(name) end
        cl = (firm and mine) or (ns.GroupClassOf and ns.GroupClassOf(name)) or mine
    end
    return CLASS_BY_TOKEN[cl or ""] and cl or nil
end
-- "First Last" for show: the last name that came with the name ("Kick-Puncherr"),
-- else the one remembered for this first name, else the name as it is.
function ns.RaidFullName(name)
    if type(name) ~= "string" then return name end
    local first, last = name:match("^([^%-%s|]+)[%-%s]+([^%-%s|]+)$")
    if first then return first .. " " .. last end
    local known = ns.RaidInboxFull and ns.RaidInboxFull(name)
    if known then return known end
    -- A crew mate you added as "First Last" (Crew.lua keeps "First-Last").
    local st, k = ns.CrewStore and ns.CrewStore(), Key(name)
    local full = k and type(st) == "table" and type(st.full) == "table" and st.full[k]
    if type(full) == "string" and not full:find("|", 1, true) then
        first, last = full:match("^([^%-%s]+)[%-%s]+([^%-%s]+)$")
        if first then return first .. " " .. last end
    end
    return name
end
-- How every raid screen shows a player: first and last name in class colour.
-- short: the first name only, for a small button or a tight line.
function ns.RaidNameColored(name, short)
    if type(name) ~= "string" then return name end
    local shown = short and (name:match("^[^%-%s]+") or name) or ns.RaidFullName(name)
    return ns.ClassColored(shown, ns.RaidClassOf(name))
end

-- Who built the raid: for everyone coming or in the group, the crew mate
-- (or you) who invited them. Nobody else gets credit (Chris, raid night).
-- Returns a list of { name, n }, most first.
function ns.RaidRecruitTally()
    local out, by = {}, {}
    if not ns.RaidPlan() or not ns.CrewInviter then return out end
    for _, e in ipairs(ns.RaidRoster()) do
        if (e.status == "coming" or e.status == "ingroup") and not e.archived then
            local pk = Key(e.name)
            local who = pk and ns.CrewInviter(e.name)
            local wk = who and Key(who)
            if wk and wk ~= pk then
                if not by[wk] then
                    by[wk] = { name = Pretty(who), n = 0 }
                    out[#out + 1] = by[wk]
                end
                by[wk].n = by[wk].n + 1
            end
        end
    end
    table.sort(out, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.name < b.name
    end)
    return out
end

local ROLE_LETTER = { tank = "T", heal = "H", dps = "D" }

-- Whose turn it is to post the ad: of you and your online saved crew, the
-- one who posted it least recently (never = first), ties by name.
-- Returns that name and whether it's you.
function ns.RaidAdTurn()
    local p = ns.RaidPlan()
    if not p then return nil, false end
    local posts = type(p.posts) == "table" and p.posts or {}
    local me = Me()
    local best, bestAt = me, tonumber(posts[Key(me)]) or 0
    if ns.CrewMembers then
        for _, m in ipairs(ns.CrewMembers()) do
            if m.online and not m.group and type(m.name) == "string" then
                local at = tonumber(posts[Key(m.name)]) or 0
                if at < bestAt or (at == bestAt and m.name:lower() < best:lower()) then best, bestAt = m.name, at end
            end
        end
    end
    return best, best == me
end

function ns.RaidPlanProgress()
    local p = ns.RaidPlan()
    if not p then return nil end
    local r = RAID_BY_KEY[p.raid]
    local res = { raid = r.key, raidName = r.name, short = r.short, size = r.size, inGroup = 1,
        coming = 0, maybe = 0, declined = 0 }
    local counts = { tank = 0, heal = 0, dps = 0 }
    local classes, sure = {}, {}   -- sure[class][role]: someone here with a role that was set, not guessed
    for _, e in ipairs(ns.RaidRoster()) do
        if (e.status == "ingroup" or (e.status == "coming" and not e.archived)) and CLASS_BY_TOKEN[e.class or ""] then   -- coming counts once their class is known
            classes[e.class] = (classes[e.class] or 0) + 1
            if ROLES[e.role] and not e.guessedRole then
                sure[e.class] = sure[e.class] or {}
                sure[e.class][e.role] = true
            end
        end
        if (e.status == "ingroup" or e.status == "coming") and ROLES[e.role] then
            counts[e.role] = counts[e.role] + 1
        end
        if e.status == "ingroup" then
            if not e.me then res.inGroup = res.inGroup + 1 end
        elseif e.status == "coming" then
            res.coming = res.coming + 1
        elseif e.status == "maybe" then
            res.maybe = res.maybe + 1
        elseif e.status == "declined" then
            res.declined = res.declined + 1
        end
    end
    local text = r.short .. " " .. math.min(res.inGroup, 99) .. "/" .. r.size
        .. (res.coming > 0 and (", " .. res.coming .. " coming") or "")
    local slots, custom = PlanSlots(p, r.size)
    res.customSlots = custom
    res.need, res.roles = {}, {}
    local bits = {}
    for _, role in ipairs({ "tank", "heal", "dps" }) do
        local have = counts[role]
        res.roles[role] = { have = have, want = slots[role] }
        local n = math.max(0, slots[role] - have)
        res.need[role] = n
        if n > 0 then bits[#bits + 1] = n .. ROLE_LETTER[role] end
    end
    if #bits > 0 then text = text .. ", need " .. table.concat(bits, " ") end
    -- Classes in the raid now, the buffs nobody here brings, and the
    -- classes and specs the crew asked for that still aren't here.
    --   asked[key]    exactly what is asked ("SHAMAN", "SHAMAN3")
    --   askedAny[tok] the class or any of its specs is asked
    --   asking        { name = "Resto Shaman", class = entry, spec = n } still wanted
    --   hereAsk[key]  an asked one that is here
    res.classes, res.asked, res.missing, res.asking = classes, {}, {}, {}
    res.askedAny, res.hereAsk = {}, {}
    local asks = type(p.asks) == "table" and p.asks or {}
    for _, c in ipairs(CLASSES) do
        local here = (classes[c.token] or 0) > 0
        if c.buff and not here then res.missing[#res.missing + 1] = c end
        if asks[c.token] then
            res.asked[c.token], res.askedAny[c.token] = true, true
            if here then res.hereAsk[c.token] = true else res.asking[#res.asking + 1] = { name = c.name, class = c } end
        end
        for n, s in ipairs(c.specs) do
            local key = c.token .. n
            if asks[key] then
                res.asked[key], res.askedAny[c.token] = true, true
                -- A spec is here when one of the class is, in a role the
                -- spec plays that someone set (a guess from the class
                -- doesn't count), or always when the class has one role.
                local got = here and c.pure
                if here and not got and sure[c.token] then
                    for role in pairs(s.roles) do
                        if sure[c.token][role] then got = true end
                    end
                end
                if got then res.hereAsk[key] = true else res.asking[#res.asking + 1] = { name = AskName(c, n), class = c, spec = n } end
            end
        end
    end
    res.lead = p.lead or p.by
    res.turnName, res.myTurn = ns.RaidAdTurn()
    res.text = text
    return res
end

---------------------------------------------------------------------------
-- Times: "9pm", "9:30 pm", "21:00", "in 30", "45m", "now"
---------------------------------------------------------------------------
function ns.RaidTimeText(t)
    if type(t) ~= "number" then return "" end
    local s = date("%I:%M %p", t):gsub("^0", "")
    return s
end

-- Returns a time, false for "none"/"clear", or nil if it can't be read.
function ns.RaidParseTime(text)
    text = strtrim(tostring(text or "")):lower()
    if text == "" then return nil end
    if text == "none" or text == "clear" or text == "-" then return false end
    local now = time()
    if text == "now" then return now end
    local mins = text:match("^in%s*(%d+)%s*m?i?n?s?$") or text:match("^(%d+)%s*m$") or text:match("^(%d+)%s*min")
    if mins then return now + tonumber(mins) * 60 end
    local h, m, ap = text:match("^(%d%d?):(%d%d)%s*([ap]?)m?$")
    if not h then
        h, ap = text:match("^(%d%d?)%s*([ap])m?$")
        m = "0"
    end
    h, m = tonumber(h), tonumber(m)
    if not h or not m or m > 59 then return nil end
    if ap == "p" and h < 12 then h = h + 12 elseif ap == "a" and h == 12 then h = 0 end
    if h > 23 then return nil end
    local d = date("*t", now)
    d.hour, d.min, d.sec = h, m, 0
    local t = time(d)
    if t < now - 30 * 60 then t = t + 24 * 60 * 60 end   -- "9pm" after 9:30 pm means tomorrow
    return t
end

---------------------------------------------------------------------------
-- The shared LFG ad
---------------------------------------------------------------------------
local lastPost = 0

local CHANNEL_NAMES = { "lookingforgroup", "world", "general" }

-- Channel number and name to post in, or nil and why.
local function AdChannel()
    local st = Store()
    local list = ns.API.JoinedChannels and ns.API.JoinedChannels() or {}
    local want = st and tonumber(st.adChannel)
    if want then
        for _, ch in ipairs(list) do
            if ch[1] == want then return ch[1], ch[2] end
        end
        return nil, "you're not in channel " .. want .. " (" .. (ns.RAID_CMD or "/poogey raid") .. " channel <number>, or channel clear)."
    end
    for _, n in ipairs(CHANNEL_NAMES) do
        for _, ch in ipairs(list) do
            if type(ch[2]) == "string" and ch[2]:lower():find(n, 1, true) == 1 then return ch[1], ch[2] end
        end
    end
    return nil, "no LookingForGroup, World or General channel found. Join one, or pick one by number: "
        .. (ns.RAID_CMD or "/poogey raid") .. " channel <number>."
end

-- Pick the channel the ad goes to by its number (yours only, not the
-- crew's); nil = back to LookingForGroup, World or General by itself.
function ns.RaidSetAdChannel(num)
    local st = Store()
    if not st then return end
    st.adChannel = tonumber(num)
    Changed()
end

-- Channels the ad could go to: list of { number, name }, and the number
-- you picked (nil = automatic).
function ns.RaidAdChannels()
    local st = Store()
    return ns.API.JoinedChannels and ns.API.JoinedChannels() or {}, st and tonumber(st.adChannel) or nil
end

-- More channels one Post ad click also posts in (yours only): at most
-- ALSO_MAX besides the main one. Saved as adAlso = { [number] = true }.
local ALSO_MAX = 2
local function AlsoSet()
    local st = Store()
    if not st then return nil end
    if type(st.adAlso) ~= "table" then st.adAlso = {} end
    return st.adAlso
end
-- The extra channels you're in right now, without the main one: { { number, name } }.
local function AlsoChannels(main)
    local out = {}
    local set = AlsoSet()
    if not set then return out end
    for _, ch in ipairs(ns.API.JoinedChannels and ns.API.JoinedChannels() or {}) do
        if set[ch[1]] == true and ch[1] ~= main and #out < ALSO_MAX then out[#out + 1] = ch end
    end
    return out
end
-- { [number] = true } for the channel picker.
function ns.RaidAdAlso()
    local out = {}
    for num, on in pairs(AlsoSet() or {}) do
        if on == true and type(num) == "number" then out[num] = true end
    end
    return out
end
-- Add or drop an extra channel. Returns false and why when it's full.
function ns.RaidToggleAdAlso(num)
    local set = AlsoSet()
    num = tonumber(num)
    if not set or not num then return false, "not ready yet" end
    -- Channels you left (or made the main one) can't be seen in the list: drop them, so they don't count.
    local joined = {}
    for _, ch in ipairs(ns.API.JoinedChannels and ns.API.JoinedChannels() or {}) do joined[ch[1]] = true end
    local main = AdChannel()
    for k in pairs(set) do
        if not joined[k] or k == main then set[k] = nil end
    end
    if set[num] then
        set[num] = nil
    else
        local n = 0
        for _ in pairs(set) do n = n + 1 end
        if n >= ALSO_MAX then return false, "the ad goes to " .. (ALSO_MAX + 1) .. " channels at most. Take one off first." end
        set[num] = true
    end
    Changed()
    return true
end

-- Your own version of the ad (never sent to the crew): only what YOU post.
-- Saved for this plan only, as myAd = { id = plan id, text }. {raid},
-- {count}, {need}, {sr}, {hr} and {time} in it are filled in from the plan,
-- so the numbers keep up.
local MY_AD_MAX = 200
local function MyAd(p)
    local st = Store()
    local m = st and st.myAd
    if type(m) ~= "table" or m.id ~= p.id or type(m.text) ~= "string" then return nil end
    local t = Text(m.text, MY_AD_MAX)
    return t ~= "" and t or nil
end
function ns.RaidMyAd()
    local p = ns.RaidPlan()
    return p and MyAd(p) or nil
end
-- "" clears it. Nothing is posted or sent to anyone.
function ns.RaidSetMyAd(text)
    local p = ns.RaidPlan()
    local st = Store()
    if not p or not st then return false end
    local t = Text(text, MY_AD_MAX)
    st.myAd = t ~= "" and { id = p.id, text = t } or nil
    Changed()
    return true
end
local function FillMyAd(template, p)
    local r = RAID_BY_KEY[p.raid]
    local prog = ns.RaidPlanProgress()
    local sr = tonumber(p.sr)
    local values = {
        raid = r.name,
        count = (prog and math.min(prog.inGroup, r.size) or 1) .. "/" .. r.size,
        need = ns.RaidOfferNeed(nil),
        sr = (sr and sr > 0) and (sr .. " SR") or (sr == 0 and "MS>OS" or ""),
        hr = HrText(p.hr),
        time = p.start and ns.RaidTimeText(p.start) or "",
    }
    local lf = {}
    for _, c in ipairs(prog and prog.asking or {}) do lf[#lf + 1] = c.name end
    values.lf = table.concat(lf, ", ")
    local function Fill()
        local out = template:gsub("{(%a+)}", function(k) return values[k] end)
        return strtrim((out:gsub("%s%s+", " ")))
    end
    local out = Fill()
    -- Too long for one chat line: the HR text gives way first, as in the crew's ad.
    if #out > 255 and values.hr ~= "" then
        values.hr = strtrim(CutText(values.hr, math.max(0, #values.hr - (#out - 255))))
        out = Fill()
    end
    return CutText(out, 255)
end

-- The text that would go out: your own version, the crew's saved ad, or
-- one made from the plan.
local function AdText(p, crewOnly)
    local mine = not crewOnly and MyAd(p)
    if mine then return FillMyAd(mine, p) end
    if type(p.ad) == "string" and p.ad ~= "" then return p.ad end
    local r = RAID_BY_KEY[p.raid]
    local prog = ns.RaidPlanProgress()
    local need = {}
    if prog and prog.need then
        if prog.need.tank > 0 then need[#need + 1] = prog.need.tank .. " tank" .. (prog.need.tank > 1 and "s" or "") end
        if prog.need.heal > 0 then need[#need + 1] = prog.need.heal .. " healer" .. (prog.need.heal > 1 and "s" or "") end
        if prog.need.dps > 0 then need[#need + 1] = prog.need.dps .. " DPS" end
    end
    local lf = {}
    for _, c in ipairs(prog and prog.asking or {}) do lf[#lf + 1] = c.name end
    local text = "LFM " .. r.name .. " (" .. (prog and math.min(prog.inGroup, r.size) or 1) .. "/" .. r.size .. ")"
        .. (#need > 0 and (", need " .. table.concat(need, ", ")) or "")
        .. (#lf > 0 and (", LF " .. table.concat(lf, ", ")) or "")
    -- Loot rules: "2 SR" (soft reserves each) and the crew's hard reserves, as typed.
    -- MS>OS is said only once someone picked it (sr 0); a plan nobody set says nothing.
    local sr = tonumber(p.sr)
    text = text .. ((sr and sr > 0) and (", " .. sr .. " SR") or (sr == 0 and ", MS>OS" or ""))
    local tail = (p.start and (", starting " .. ns.RaidTimeText(p.start)) or "") .. ". Whisper me!"
    -- The HR text gives way first when the line is full, never the ending.
    local hr = strtrim(CutText(HrText(p.hr), math.max(0, 255 - #text - #tail - 6)))
    return (text .. (hr ~= "" and (", HR: " .. hr) or "") .. tail):sub(1, 255)
end

-- The offer whisper, made from the plan like the ad. What the raid still
-- needs, said to one player: "a healer" when their role (tank/heal/dps) is
-- one it needs, else the list ("2 tanks, 1 healer"), else "more".
function ns.RaidOfferNeed(role)
    local names = { tank = "tank", heal = "healer", dps = "DPS" }
    local one = role and names[role] and ("a " .. names[role]) or nil
    local prog = ns.RaidPlan() and ns.RaidPlanProgress()
    local need = prog and prog.need
    if type(need) ~= "table" then return one or "more" end
    if one and (tonumber(need[role]) or 0) > 0 then return one end
    local list = {}
    local tank, heal, dps = tonumber(need.tank) or 0, tonumber(need.heal) or 0, tonumber(need.dps) or 0
    if tank > 0 then list[#list + 1] = tank .. " tank" .. (tank > 1 and "s" or "") end
    if heal > 0 then list[#list + 1] = heal .. " healer" .. (heal > 1 and "s" or "") end
    if dps > 0 then list[#list + 1] = dps .. " DPS" end
    if #list > 0 then return table.concat(list, ", ") end
    return one or "more"
end

-- The wording, with {need} left for each player (Group.lua fills it in),
-- or filled with the whole list when `filled`. nil without a plan.
function ns.RaidOfferText(filled)
    local p = ns.RaidPlan()
    local r = p and RAID_BY_KEY[p.raid]
    if not r then return nil end
    local prog = ns.RaidPlanProgress()
    local sr = tonumber(p.sr)
    local head = "Hey! Need {need} for " .. r.name .. " (" .. (prog and math.min(prog.inGroup, r.size) or 1) .. "/" .. r.size .. ")"
        .. ((sr and sr > 0) and (", " .. sr .. " SR") or (sr == 0 and ", MS>OS" or ""))
    local tail = (p.start and (", starting " .. ns.RaidTimeText(p.start)) or "") .. ". Want an invite?"
    -- Room for the longest {need} (about 30); the HR text gives way first.
    local hr = strtrim(CutText(HrText(p.hr), math.max(0, 255 - #head - 30 - #tail - 6)))
    local text = head .. (hr ~= "" and (", HR: " .. hr) or "") .. tail
    if filled then
        local need = ns.RaidOfferNeed(nil)
        text = text:gsub("{need}", function() return need end)
    end
    return text
end

function ns.RaidAdInfo()
    local p = ns.RaidPlan()
    if not p then return nil end
    local id, nameOrWhy = AdChannel()
    local now = time()
    return { text = AdText(p), custom = type(p.ad) == "string" and p.ad ~= "", at = p.adAt, by = p.adBy,
        mine = MyAd(p) ~= nil, myText = MyAd(p), crewText = AdText(p, true), also = AlsoChannels(id),
        chan = p.adChan, channel = id, channelName = id and nameOrWhy or nil, channelWhy = (not id) and nameOrWhy or nil,
        mateRecent = type(p.adAt) == "number" and now - p.adAt < MATE_POSTED and p.adBy ~= Me(),
        cooldown = math.max(0, POST_COOLDOWN - (now - lastPost)) }
end

-- Post the ad once. Call it straight from a click or a typed command:
-- public channels only accept messages then. force: post even though a
-- crew mate just did (the second click). Returns true when sent, or
-- false and a reason to show.
function ns.RaidPostAd(force)
    local p = ns.RaidPlan()
    if not p then return false, "no raid plan yet." end
    local info = ns.RaidAdInfo()
    if info.cooldown > 0 then return false, "you just posted it; wait " .. info.cooldown .. "s." end
    if info.mateRecent and not force then
        return false, (info.by or "A crew mate") .. " posted it " .. math.floor((time() - info.at) / 60 + 0.5)
            .. "m ago. Post again to send it anyway."
    end
    if not info.channel then return false, info.channelWhy end
    local send = ns.API.SendChat
    if not send then return false, "can't send chat on this client." end
    local ok, err = pcall(send, info.text, "CHANNEL", nil, info.channel)
    if not ok then return false, "couldn't post: " .. tostring(err) end
    -- The extra channels you picked: the same click, the same words, once
    -- each (two more at most). One that fails is only reported.
    for _, ch in ipairs(info.also or {}) do
        local ok2, err2 = pcall(send, info.text, "CHANNEL", nil, ch[1])
        if not ok2 then ns.Print("couldn't post in " .. tostring(ch[2] or ch[1]) .. ": " .. tostring(err2)) end
    end
    lastPost = time()
    p.adAt, p.adBy, p.adChan = time(), Me(), Clean(info.channelName, 30)
    NotePost(p, Me(), p.adAt)
    dirtyAd = true
    Schedule()
    Changed()
    return true
end

---------------------------------------------------------------------------
-- Command (/poogey raid ... and /praid ...)
---------------------------------------------------------------------------
local function Status()
    local p = ns.RaidPlan()
    local cmd = ns.RAID_CMD or "/poogey raid"
    if not p then
        ns.Print("no raid plan. Start one: " .. cmd .. " bd|hyjal|ony [time], e.g. " .. cmd .. " hyjal 9pm")
        return
    end
    local prog = ns.RaidPlanProgress()
    ns.Print(prog.text .. (p.start and (", starts " .. ns.RaidTimeText(p.start)) or "")
        .. (p.note and p.note ~= "" and (". " .. p.note) or "") .. " |cff999999(set by " .. (p.by or "?") .. ")|r")
    local parts = {}
    for _, e in ipairs(ns.RaidRoster()) do
        if e.status ~= "ingroup" then
            parts[#parts + 1] = e.name .. " " .. e.status .. (e.with and (" (with " .. table.concat(e.with, ", ") .. ")") or "")
        end
    end
    if #parts > 0 then ns.Print("  " .. table.concat(parts, ", ")) end
    if p.sr then ns.Print("  loot: " .. (p.sr == 0 and "MS > OS, no soft reserves" or (p.sr .. " soft reserve" .. (p.sr > 1 and "s" or "") .. " each"))) end
    ns.Print("  " .. cmd .. " coming|maybe|no|clear <name>, with <name> <name>, alone <name>, time <9pm>, note <text>, sr 0|1|2|3, hr <text>, slots <tanks> <heals> <dps>, need <class> [class], groups [suggest|move|<name> <n>], offer|join <text>, ad <text>, post, channel <n>, end")
end

function ns.RaidCommand(arg)
    local cmd = ns.RAID_CMD or "/poogey raid"
    local verb, rest = strtrim(arg or ""):match("^(%S*)%s*(.-)$")
    verb = (verb or ""):lower()
    local raid = RAID_WORDS[verb]
    if verb == "" or verb == "status" then
        Status()
    elseif raid then
        local start
        if rest ~= "" then
            start = ns.RaidParseTime(rest)
            if start == nil then ns.Print("didn't understand the time \"" .. rest .. "\" (try 9pm, 21:00 or in 30).") return end
        end
        local p, why = ns.RaidPlanSet({ raid = raid, start = start })
        if not p then ns.Print(why) return end
        Status()
    elseif verb == "time" then
        local t = ns.RaidParseTime(rest)
        if t == nil then ns.Print("didn't understand the time \"" .. rest .. "\" (try 9pm, 21:00, in 30 or none).") return end
        local p, why = ns.RaidPlanSet({ start = t })
        if not p then ns.Print(why) return end
        Status()
    elseif verb == "note" then
        local p, why = ns.RaidPlanSet({ note = rest })
        if not p then ns.Print(why) return end
        Status()
    elseif verb == "coming" or verb == "maybe" or verb == "no" or verb == "declined" or verb == "clear" then
        if rest == "" then ns.Print("whose? " .. cmd .. " " .. verb .. " <name>") return end
        local status = (verb == "no" or verb == "declined") and "declined" or (verb ~= "clear" and verb or nil)
        rest = rest:match("^%S+")
        if ns.RaidMark(rest, status) then
            ns.Print(Pretty(rest) .. ": " .. (status or "mark cleared") .. ".")
        elseif ns.RaidPlan() then
            ns.Print("\"" .. rest .. "\" isn't a player name.")
        else
            ns.Print("no raid plan yet. Start one: " .. cmd .. " bd|hyjal|ony")
        end
    elseif verb == "with" then
        local names = {}
        for n in rest:gmatch("%S+") do names[#names + 1] = n end
        if #names < 2 then ns.Print("who came together? " .. cmd .. " with <name> <name> ...") return end
        if ns.RaidLink(unpack(names)) then
            for i, n in ipairs(names) do names[i] = Pretty(n) end
            ns.Print(table.concat(names, ", ") .. " came together.")
        else
            ns.Print("no raid plan yet.")
        end
    elseif verb == "alone" then
        if rest == "" then ns.Print("whose? " .. cmd .. " alone <name>") return end
        rest = rest:match("^%S+")
        if ns.RaidUnlink(rest) then ns.Print(Pretty(rest) .. " isn't linked to anyone now.") else ns.Print("no raid plan yet.") end
    elseif verb == "archive" or verb == "restore" then
        rest = rest:match("^%S+")
        if not rest then
            local list = ns.RaidArchivedList()
            local names = {}
            for _, a in ipairs(list) do names[#names + 1] = a.name .. " (" .. a.by .. ")" end
            ns.Print(#names > 0 and ("archived: " .. table.concat(names, ", ")) or "nobody archived.")
            return
        end
        if ns.RaidArchive(rest, verb == "archive") then
            ns.Print(Pretty(rest) .. (verb == "archive" and " archived for your crew." or " is back on your crew's lists."))
        end
    elseif verb == "test" then
        if ns.RaidTestRun then ns.RaidTestRun(rest) else ns.Print("test mode is only in Poogey Tools.") end
    elseif verb == "slots" or verb == "roles" then
        local w = rest:lower()
        local t, h, d = w:match("^(%d+)[%s/,]+(%d+)[%s/,]+(%d+)$")
        local fields
        if w == "reset" or w == "default" then
            fields = { slots = false }
        elseif t then
            fields = { slots = { tank = tonumber(t), heal = tonumber(h), dps = tonumber(d) } }
        else
            ns.Print("how many tanks, healers and DPS? " .. cmd .. " slots 3 5 12 (reset = the raid size's numbers)")
            return
        end
        local p, why = ns.RaidPlanSet(fields)
        if not p then ns.Print(why) return end
        local sl = PlanSlots(p, RAID_BY_KEY[p.raid].size)
        ns.Print("the crew wants " .. sl.tank .. " tanks, " .. sl.heal .. " healers, " .. sl.dps .. " DPS.")
    elseif verb == "group" or verb == "groups" then
        if ns.RaidSubsCommand then ns.RaidSubsCommand(rest, cmd) else ns.Print("raid groups aren't loaded.") end
    elseif verb == "need" or verb == "class" or verb == "classes" then
        -- need shaman mage | need resto shaman | need off shaman | need clear | need (lists them)
        local w = rest:lower()
        local p = ns.RaidPlan()
        local why
        if not p then ns.Print("no raid plan yet. Start one: " .. cmd .. " bd|hyjal|ony") return end
        if w == "clear" or w == "none" or w == "reset" then
            p, why = ns.RaidPlanSet({ asks = false })
            if not p then ns.Print(why) return end
        elseif w ~= "" then
            -- A class word alone is any of that class; a word before it
            -- that isn't a class is its spec ("resto shaman").
            local on, found, words = true, {}, {}
            for word in w:gmatch("[%a]+") do words[#words + 1] = word end
            local i = 1
            while i <= #words do
                local word = words[i]
                if word == "off" or word == "no" or word == "not" then
                    on = false
                else
                    -- A spec and its class first ("sha priest" is Shadow
                    -- Priest, not Shaman and Priest), then a class alone.
                    local c = words[i + 1] and ClassFromWord(words[i + 1])
                    local spec = c and SpecFromWord(c, word)
                    if spec then
                        i = i + 1
                    else
                        c = ClassFromWord(word)
                    end
                    if not c then
                        ns.Print("don't know \"" .. word .. "\". " .. cmd .. " need shaman mage, need resto shaman, need off shaman, need clear")
                        return
                    end
                    found[#found + 1] = { c.token .. (spec or ""), on }
                end
                i = i + 1
            end
            for _, f in ipairs(found) do
                p, why = ns.RaidPlanSet({ ask = f[1], on = f[2] })
                if not p then ns.Print(why) return end
            end
        end
        local prog = ns.RaidPlanProgress()
        local asked, miss = {}, {}
        for _, c in ipairs(CLASSES) do
            if prog and prog.asked[c.token] then
                asked[#asked + 1] = c.name .. (prog.hereAsk[c.token] and " (here)" or "")
            end
            for n in ipairs(c.specs) do
                local key = c.token .. n
                if prog and prog.asked[key] then
                    asked[#asked + 1] = AskName(c, n) .. (prog.hereAsk[key] and " (here)" or "")
                end
            end
        end
        for _, c in ipairs(prog and prog.missing or {}) do miss[#miss + 1] = c.short .. " (" .. c.name .. ")" end
        ns.Print(#asked > 0 and ("the crew asks for: " .. table.concat(asked, ", ") .. ".")
            or ("no class asked for. " .. cmd .. " need shaman mage adds some to the ad."))
        ns.Print(#miss > 0 and ("  buffs nobody in the raid brings: " .. table.concat(miss, ", ") .. ".")
            or "  every raid buff has its class in the raid.")
    elseif verb == "names" or verb == "name" then
        -- names: fill in full names from this PC. name Kick Puncherr: type one in.
        if not ns.RaidNoteFull then ns.Print("full names aren't loaded.") return end
        if rest ~= "" then
            if ns.RaidNoteFull(rest) then
                ns.Print("got it: " .. (ns.RaidInboxFull(rest) or rest) .. ".")
                Changed()
            else
                ns.Print("type the first and last name, e.g. " .. cmd .. " name Kick Puncherr")
            end
            return
        end
        local n = ns.RaidFillNames()
        ns.Print(n .. " full name" .. (n == 1 and "" or "s") .. " filled in from your group and saved conversations. One missing? "
            .. cmd .. " name <first> <last>, or right-click them on Raid groups and pick Look up (/who).")
    elseif verb == "setclass" or verb == "lookup" or verb == "who" then
        -- class Kick warrior: set it by hand. lookup Kick: one /who for them.
        local who, word = rest:match("^(%S+)%s*(%S*)")
        if not who then ns.Print("whose? " .. cmd .. " setclass <name> <class>, or " .. cmd .. " lookup <name>") return end
        if verb == "setclass" and word ~= "" then
            local c = ClassFromWord(word:lower())
            if not c then ns.Print("don't know the class \"" .. word .. "\".") return end
            if ns.RaidInboxSet then ns.RaidInboxSet(who, c.token) end
            ns.Print(Pretty(who) .. " is a " .. c.name .. " (on your screen).")
            return
        end
        if not ns.RaidLookupClass then ns.Print("the class lookup isn't loaded.") return end
        local ok, why = ns.RaidLookupClass(who)
        ns.Print(ok and ("looking up " .. Pretty(who) .. " with /who...") or why)
    elseif verb == "hr" then
        local w = rest:lower()
        if w == "" then
            local cur = ns.RaidPlan()
            ns.Print((cur and (cur.hr or "") ~= "") and ("hard reserves: " .. cur.hr .. ". " .. cmd .. " hr clear removes them.")
                or ("no hard reserves in the ad. " .. cmd .. " hr <text> adds some."))
            return
        end
        local p, why = ns.RaidPlanSet({ hr = (w == "clear" or w == "none") and "" or rest })
        if not p then ns.Print(why) return end
        ns.Print((p.hr or "") ~= "" and ("hard reserves: " .. p.hr .. " (in the ad as HR).") or "no hard reserves in the ad.")
    elseif verb == "sr" then
        local w = rest:lower()
        local n = (w == "none" or w == "off" or w == "ms" or w == "0") and 0 or tonumber(w)
        local p, why = ns.RaidPlanSet({ sr = n or -1 })
        if not p then ns.Print(why) return end
        ns.Print(p.sr == 0 and "loot: no soft reserves, plain main spec over off spec."
            or ("loot: " .. p.sr .. " soft reserve" .. (p.sr > 1 and "s" or "") .. " each."))
    elseif verb == "offer" or verb == "join" then
        local text = rest
        if text:lower() == "clear" then text = "" end
        if text == "" and rest:lower() ~= "clear" then
            local t, by = ns.RaidSharedText(verb)
            ns.Print(t and (by .. "'s " .. SHARED_KINDS[verb] .. " for the crew: \"" .. t .. "\"")
                or ("no crew " .. SHARED_KINDS[verb] .. ". Send one: " .. cmd .. " " .. verb .. " <text> (clear to drop it)."))
            return
        end
        if ns.RaidGuest(ns.RaidPlan()) then ns.Print("Only saved crew can change the wording.") return end
        if ns.RaidShareText(verb, text) then
            ns.Print(text == "" and ("crew " .. SHARED_KINDS[verb] .. " cleared.") or ("sent your " .. SHARED_KINDS[verb] .. " to the crew."))
        else
            ns.Print("no raid plan yet.")
        end
    elseif verb == "shared" then
        local w = rest:lower()
        if w == "on" or w == "off" then ns.RaidSetUseShared(w == "on") end
        ns.Print("crew wording for whispers: " .. (ns.RaidUseShared() and "used while a plan is on" or "off (always the standard wording)") .. ".")
    elseif verb == "myad" then
        local w = rest:lower()
        if w == "" then
            local mine = ns.RaidMyAd()
            ns.Print(mine and ("your own ad: " .. mine .. " (" .. cmd .. " myad clear drops it.)")
                or ("no ad of your own: you post the crew's. " .. cmd .. " myad <text> sets one, with {raid} {count} {need} {lf} {sr} {hr} {time} filled in."))
            return
        end
        if ns.RaidSetMyAd(w == "clear" and "" or rest) then
            ns.Print(w == "clear" and "your own ad is gone: you post the crew's again." or "saved as your own ad. Only you post it; the crew's ad is unchanged.")
        else
            ns.Print("no raid plan yet.")
        end
    elseif verb == "ad" then
        if ns.RaidGuest(ns.RaidPlan()) then ns.Print("Only saved crew can change the ad.") return end
        if ns.RaidSetAd(rest) then
            ns.Print(rest == "" and "ad cleared: it's made from the plan now." or "ad saved for your crew.")
        else
            ns.Print("no raid plan yet.")
        end
    elseif verb == "post" then
        local ok, why = ns.RaidPostAd(rest:lower() == "now")
        if not ok then
            ns.Print(why .. ((why and why:find("anyway")) and (" (" .. cmd .. " post now)") or ""))
        end
    elseif verb == "channel" then
        local st = Store()
        if not st then return end
        if rest == "" or rest:lower() == "clear" then
            st.adChannel = nil
            ns.Print("the ad goes to LookingForGroup, World or General, whichever you're in first.")
        elseif tonumber(rest) then
            st.adChannel = tonumber(rest)
            ns.Print("the ad goes to channel " .. rest .. ".")
        else
            ns.Print("type the channel's number, e.g. " .. cmd .. " channel 4")
        end
    elseif verb == "end" then
        local ended, why = ns.RaidPlanEnd()
        ns.Print(why or (ended and "raid plan ended (for your crew too)." or "no raid plan to end."))
    else
        ns.Print("raids: bd (Barrow Deeps, 10), hyjal (Hyjal Summit, 20), ony (Onyxia's Lair, 40).")
        Status()
    end
end
