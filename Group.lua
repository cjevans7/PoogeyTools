-- PoogeyTools: Group
-- The Raid Builder (Raid tab): a group finder built from chat.
--
--   * Feed: LFG / LFM posts from any chat channel (LookingForGroup, General,
--     Trade...), LFG-looking whispers, and the game's Group Finder results
--     (read only), one row per player, newest first. Each row guesses the
--     player's role (from their words, else their class), the dungeon or
--     raid, and any experience hints ("exp", "cleared", "first time").
--   * Builder: pick a size (Dungeon 1/1/3 ... Raid 40) and a dungeon. The
--     tiles count tank / healer / DPS in your group; rows that would fill
--     an open slot light up green and sort first.
--   * Rows: Whisper (your canned offer, or your "can I join" line on a
--     group's post) and Invite. Right-click for more (ask about experience,
--     set their role, hide them).
--   * Someone you offered a spot who answers "inv" / "yes" / "sure" is
--     invited once (Settings > Raid crew, on by default). Nobody else is.
--
-- Everything on the feed lasts for this session only (posts expire after
-- 20 minutes). Saved: ns.db.settings.group (choices, and
-- autoInvite: nil = on, false = off; offer/join/exp there are from the old
-- "My wording" screen and no longer read).

local addonName, ns = ...

local MAX_POSTS = 80
local EXPIRE = 20 * 60          -- seconds a post stays on the feed
local CONTACT_TIME = 10 * 60    -- how long a whisper from this tab counts as "talking to them"
local SEND_GUARD = 10           -- seconds: a double-click doesn't whisper twice
local ROW_H = 22
local SIDE_ROW_H = 56           -- the posts beside the whispers: a name line and two lines of words
local MAX_CHIPS = 4             -- group member buttons next to the tiles

local DEFAULT_OFFER = "Hey! Need a {role} for {dungeon}, want an invite?"
local DEFAULT_JOIN = "Hi! {level} {myrole} {class} here, got room for me in {dungeon}?"
local DEFAULT_EXP = "Hey, have you done {dungeon} before?"

local PRESETS = {
    { name = "Dungeon", tank = 1, heal = 1, dps = 3 },
    { name = "Raid 10", tank = 2, heal = 3, dps = 5 },
    { name = "Raid 20", tank = 3, heal = 5, dps = 12 },
    { name = "Raid 40", tank = 5, heal = 10, dps = 25 },
}

local ROLES = { "tank", "heal", "dps" }
local ROLE_NAME = { tank = "tank", heal = "healer", dps = "DPS" }
local ROLE_LETTER = { tank = "T", heal = "H", dps = "D" }
local ROLE_COLOR = { tank = "4da6ff", heal = "40ff40", dps = "ff6060" }
local ROLE_RGB = { tank = { 0.3, 0.65, 1 }, heal = { 0.25, 1, 0.25 }, dps = { 1, 0.38, 0.38 } }

---------------------------------------------------------------------------
-- Dungeons and raids. Each entry: key, display name, level range, and the
-- words players use for it (lowercase, matched as whole words). More
-- specific words come first: "dm east" must win over "dm".
---------------------------------------------------------------------------
local DUNGEONS = {
    { "dme", "DM East", 55, 60, { "dm east", "dme", "dm e", "dm:e", "dire maul east" } },
    { "dmw", "DM West", 55, 60, { "dm west", "dmw", "dm w", "dm:w", "dire maul west" } },
    { "dmn", "DM North", 55, 60, { "dm north", "dmn", "dm n", "dm:n", "dmt", "tribute", "dire maul north" } },
    { "diremaul", "Dire Maul", 55, 60, { "dire maul", "diremaul" } },
    { "rfc", "Ragefire", 13, 18, { "rfc", "ragefire" } },
    { "wc", "Wailing Caverns", 15, 25, { "wc", "wailing caverns", "wailing" } },
    { "vc", "Deadmines", 15, 23, { "deadmines", "vc", "dm" } },
    { "sfk", "Shadowfang", 18, 25, { "sfk", "shadowfang" } },
    { "stocks", "Stockade", 22, 30, { "stockades", "stockade", "stocks" } },
    { "bfd", "Blackfathom", 20, 30, { "bfd", "blackfathom" } },
    { "gnomer", "Gnomeregan", 24, 34, { "gnomeregan", "gnomer" } },
    { "rfk", "Razorfen Kraul", 24, 34, { "rfk", "razorfen kraul", "kraul" } },
    { "smgy", "SM Graveyard", 26, 36, { "sm graveyard", "sm gy", "smgy", "graveyard", "gy" } },
    { "smlib", "SM Library", 29, 39, { "sm library", "sm lib", "smlib", "library", "lib" } },
    { "smarm", "SM Armory", 32, 42, { "sm armory", "sm arm", "smarm", "armory", "armoury", "arm" } },
    { "smcath", "SM Cathedral", 35, 45, { "sm cathedral", "sm cath", "smcath", "cathedral", "cath" } },
    { "sm", "Scarlet Monastery", 26, 45, { "scarlet monastery", "scarlet", "sm" } },
    { "rfd", "Razorfen Downs", 33, 43, { "rfd", "razorfen downs", "downs" } },
    { "ulda", "Uldaman", 35, 45, { "uldaman", "ulda", "uld" } },
    { "zf", "Zul'Farrak", 42, 50, { "zf", "zul'farrak", "zul farrak", "zulfarrak", "farrak" } },
    { "mara", "Maraudon", 40, 52, { "maraudon", "mara", "princess run" } },
    { "st", "Sunken Temple", 45, 55, { "sunken temple", "sunken", "st" } },
    { "brd", "Blackrock Depths", 48, 60, { "brd", "blackrock depths", "emp run", "arena run" } },
    { "lbrs", "Lower Blackrock", 55, 60, { "lbrs", "lower blackrock" } },
    { "ubrs", "Upper Blackrock", 58, 60, { "ubrs", "upper blackrock", "rend run" } },
    { "strat", "Stratholme", 58, 60, { "stratholme", "strat", "baron run" } },
    { "scholo", "Scholomance", 58, 60, { "scholomance", "scholo" } },
    { "zg", "Zul'Gurub", 60, 60, { "zg", "zul'gurub", "zul gurub", "zulgurub" } },
    { "aq20", "Ruins of AQ", 60, 60, { "aq20", "aq 20", "ruins" } },
    { "mc", "Molten Core", 60, 60, { "mc", "molten core" } },
    { "ony", "Onyxia", 60, 60, { "onyxia", "ony", "onyxias lair" } },
    { "bwl", "Blackwing Lair", 60, 60, { "bwl", "blackwing" } },
    { "aq40", "Temple of AQ", 60, 60, { "aq40", "aq 40", "temple of aq", "temple of ahnqiraj" } },
    { "naxx", "Naxxramas", 60, 60, { "naxxramas", "naxx" } },
    -- WoW Forever's own raids (Barrow Deeps 10, Hyjal Summit 20; Onyxia 40 is above).
    { "bd", "Barrow Deeps", 60, 60, { "barrow deeps", "barrow", "deeps", "bd" } },
    { "hyjal", "Hyjal Summit", 60, 60, { "hyjal summit", "hyjal", "mount hyjal", "summit" } },
}
local DUNGEON_BY_KEY = {}

-- "dm east" -> a pattern that only matches it as whole words.
local function WordPattern(w)
    return "%f[%w]" .. w:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1") .. "%f[%W]"
end
for _, d in ipairs(DUNGEONS) do
    local pats = {}
    for i, w in ipairs(d[5]) do pats[i] = WordPattern(w) end
    d.pats = pats
    DUNGEON_BY_KEY[d[1]] = d
end

-- Role words. A player looking for a group ("LFG BRD resto") describes
-- themselves; a group ("LFM BRD need heals") says what it needs.
local ROLE_WORDS = {
    tank = { "tank", "tanks", "tanking", "prot", "protection", "bear", "mt", "ot" },
    heal = { "heal", "heals", "healer", "healers", "healz", "heala", "resto", "holy", "disc" },
    dps = { "dps", "dd", "damage", "fury", "arms", "ret", "shadow", "boomkin", "balance", "enh",
        "enhance", "ele", "elemental", "cat" },
}
-- Class words in a group's "need ..." list.
local NEED_CLASS = {
    priest = "heal", priests = "heal", warrior = "tank", warr = "tank",
    mage = "dps", mages = "dps", rogue = "dps", rogues = "dps", lock = "dps", warlock = "dps",
    hunter = "dps", hunters = "dps",
}
local function Compile(list)
    local out = {}
    for i, w in ipairs(list) do out[i] = WordPattern(w) end
    return out
end
local ROLE_PATS = {}
for role, words in pairs(ROLE_WORDS) do ROLE_PATS[role] = Compile(words) end
local NEED_CLASS_PATS = {}
for w, role in pairs(NEED_CLASS) do NEED_CLASS_PATS[#NEED_CLASS_PATS + 1] = { WordPattern(w), role } end

local EXP_YES = Compile({ "exp", "experienced", "cleared", "know the fights", "knows the fights",
    "know fights", "geared", "farm", "farmed", "farming", "on farm", "many runs" })
local EXP_NEW = Compile({ "first time", "new to", "never done", "never been", "fresh", "learning" })

-- What each class can be, when they don't say. guess = the role counted
-- for a group member whose role you haven't set.
local CLASS_ROLES = {
    WARRIOR = { roles = { tank = true, dps = true }, guess = "tank" },
    PALADIN = { roles = { tank = true, heal = true, dps = true }, guess = "heal" },
    DRUID = { roles = { tank = true, heal = true, dps = true }, guess = "heal" },
    SHAMAN = { roles = { heal = true, dps = true }, guess = "heal" },
    PRIEST = { roles = { heal = true, dps = true }, guess = "heal" },
    ROGUE = { roles = { dps = true }, guess = "dps" },
    MAGE = { roles = { dps = true }, guess = "dps" },
    WARLOCK = { roles = { dps = true }, guess = "dps" },
    HUNTER = { roles = { dps = true }, guess = "dps" },
    DEATHKNIGHT = { roles = { tank = true, dps = true }, guess = "tank" },
}

---------------------------------------------------------------------------
-- State (this session only)
---------------------------------------------------------------------------
local posts = {}        -- Key(name) -> post (name keeps the realm, for whispers)
local hidden = {}       -- Key(name) -> true (hidden this session)
local roleOf = {}       -- short lowercase name -> role you set for them
local contacts = {}     -- short lowercase name -> { at = time(), offer = bool }
local lastSent = {}     -- name .. kind -> GetTime()
local crewConfirm = {}  -- post key -> GetTime() of a Whisper click that only warned (crew mate asked them)
local invitedAt = {}    -- short lowercase name -> GetTime() of an auto-invite
local inviteBlocked     -- the game refused an auto-invite this session
local dirty = 0
local panel, drawnSig
local showArchived = false   -- Find people: show the rows your crew archived

local function S()
    local s = ns.db.settings
    if type(s.group) ~= "table" then s.group = {} end
    return s.group
end

local function Changed() dirty = dirty + 1 end
ns.InvalidateGroupFeed = Changed
-- A click or key press of yours changed something: redraw on the next
-- frame instead of waiting for the once-a-second tick. Never call this from
-- drawing code (Draw*, Layout, OnShow, OnTextChanged): it would redraw
-- every frame. Things that happen by themselves (chat posts, group changes,
-- crew data) use Changed() and wait for the tick, so rows don't jump about.
local redrawSoon
function ns.GroupRedrawSoon()
    if redrawSoon then redrawSoon:Show() end
end
local function Acted()
    Changed()
    ns.GroupRedrawSoon()
end
local lastArchive = 0   -- a double Alt-click must not archive the row that slid under the mouse

local function Short(name)
    return type(name) == "string" and (name:match("^[^%-%s]+") or name) or nil
end
local function Key(name)
    local s = Short(name)
    return s and s:lower() or nil
end

local IsSecret = ns.API.IsSecret
local function AnySecret(...)
    for i = 1, select("#", ...) do
        if IsSecret((select(i, ...))) then return true end
    end
    return false
end

-- Lowercase text with links and colours reduced to their visible words.
local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|[hr]", ""):lower())
end

local function AnyOf(plain, pats)
    for _, p in ipairs(pats) do
        if plain:find(p) then return true end
    end
    return false
end

local function ClassFromGUID(guid)
    if type(guid) ~= "string" or guid == "" or not GetPlayerInfoByGUID then return nil end
    local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
    return ok and type(class) == "string" and not IsSecret(class) and class or nil
end

local function Preset()
    local i = tonumber(S().preset) or 1
    return PRESETS[i] or PRESETS[1], PRESETS[i] and i or 1
end

local function MyClass()
    local ok, loc, file = pcall(UnitClass, "player")
    if not ok then return nil, nil end
    return file, loc
end

local function MyRole()
    local r = (ns.RaidMarkedRole and ns.RaidMarkedRole(UnitName("player"))) or S().myRole
    if r == "tank" or r == "heal" or r == "dps" then return r, false end
    local cr = CLASS_ROLES[MyClass() or ""]
    return cr and cr.guess or "dps", true
end

local function TargetDungeon()
    return DUNGEON_BY_KEY[S().dungeon or ""]
end

---------------------------------------------------------------------------
-- Parsing a chat line
---------------------------------------------------------------------------
-- All the dungeons a line names, in the order they appear.
local function DungeonsIn(plain)
    local found, taken = {}, {}
    for _, d in ipairs(DUNGEONS) do
        for _, p in ipairs(d.pats) do
            local s, e = plain:find(p)
            -- Words already claimed by a more specific dungeon ("dm" in
            -- "dm east", "sm" in "sm gy") don't count again.
            local free = s ~= nil
            if s then
                for i = s, e do if taken[i] then free = false break end end
            end
            if free then
                for i = s, e do taken[i] = true end
                found[#found + 1] = { d = d, at = s }
                break
            end
        end
    end
    table.sort(found, function(a, b) return a.at < b.at end)
    local list = {}
    for i, f in ipairs(found) do list[i] = f.d end
    return list
end

local LFM_PATS = Compile({ "lfm", "lf1m", "lf2m", "lf3m", "lf4m", "lf 1m", "lf 2m", "lf 3m", "lf 4m",
    "need", "needs", "looking for more", "lf tank", "lf heals", "lf heal", "lf healer", "lf dps",
    "lf1", "lf2", "lf3", "lf4" })
local LFG_PATS = Compile({ "lfg", "looking for group", "looking for a group", "lf group", "lf grp",
    "lf a group", "lf party" })

-- Returns a post table, or nil when the line isn't about grouping up.
local function Parse(text, class)
    local lower = text:lower()
    -- Cheap test first: most chat lines say none of these.
    if not (lower:find("lf", 1, true) or lower:find("need", 1, true) or lower:find("looking", 1, true)) then
        return nil
    end
    local plain = Plain(text)
    local dungeons = DungeonsIn(plain)
    local roles = {}
    for role, pats in pairs(ROLE_PATS) do
        if AnyOf(plain, pats) then roles[role] = true end
    end
    local hasRole = next(roles) ~= nil

    local kind
    if AnyOf(plain, LFM_PATS) then
        kind = "lfm"
    elseif AnyOf(plain, LFG_PATS) then
        kind = "lfg"
    elseif plain:find("%f[%w]lf%f[%W]") and #dungeons > 0 then
        kind = "lfg"   -- "mage lf brd"
    end
    if not kind then return nil end
    -- Selling or buying, not grouping ("WTS ... need gold"), and "LF
    -- enchanter"-style posts: keep only lines with a dungeon or a role.
    if #dungeons == 0 and not hasRole then
        if kind == "lfm" and not plain:find("lfm", 1, true) then return nil end
        if plain:find("%f[%w]wt[sb]%f[%W]") then return nil end
    end

    local post = { kind = kind, dungeons = dungeons, roles = roles, plain = plain }
    if kind == "lfm" then
        for _, cp in ipairs(NEED_CLASS_PATS) do
            if plain:find(cp[1]) then roles[cp[2]] = true end
        end
        if plain:find("%f[%w]need all%f[%W]") then roles.tank, roles.heal, roles.dps = true, true, true end
    elseif not hasRole then
        -- Nothing said: guess from the class (dimmed on the row).
        local cr = CLASS_ROLES[class or ""]
        if cr then
            local n = 0
            for r in pairs(cr.roles) do roles[r] = true n = n + 1 end
            post.guessed = n > 1   -- a rogue is DPS for sure
        end
    end
    if AnyOf(plain, EXP_NEW) then
        post.exp = "new"
    elseif AnyOf(plain, EXP_YES) then
        post.exp = "exp"
    end
    return post
end

local function Expire()
    local cutoff = time() - EXPIRE
    for name, p in pairs(posts) do
        -- Group Finder listings stay while the game lists them (RebuildFinder
        -- drops them when they're gone), however long they've been up.
        if p.time < cutoff and p.src ~= "finder" then
            posts[name] = nil
            dirty = dirty + 1
        end
    end
end

local function Trim()
    local n, oldest, oldestName = 0, nil, nil
    for name, p in pairs(posts) do
        n = n + 1
        local t = p.src == "finder" and time() or p.time
        if not oldest or t < oldest then oldest, oldestName = t, name end
    end
    if n > MAX_POSTS and oldestName then posts[oldestName] = nil end
end

-- Puts a post on the feed, one row per player: the newest post wins (an
-- older one, e.g. a Group Finder listing, never replaces a newer chat
-- post). What you did with them (Whispered, Replied...) carries over.
-- src: "chat", "whisper" or "finder".
local function AddPost(post, name, at, src)
    local k = Key(name)
    if not k then return end
    local old = posts[k]
    if old and old.time > at and old.src ~= src then return end
    post.name, post.key, post.time, post.src = name, k, at, src
    if ns.API.NoteName then ns.API.NoteName(name) end   -- whispers and invites need the last name too
    if old then
        -- A listing over a chat post: keep the post, to put back when the
        -- listing goes.
        if src == "finder" and old.src ~= "finder" then post.prev = old else post.prev = old.prev end
        post.status, post.reply, post.statusAt = old.status, old.reply, old.statusAt
        post.class = post.class or old.class
        post.guid = post.guid or old.guid
    end
    posts[k] = post
    Trim()
    Changed()
end

local function Mine(name)
    if Short(name) == UnitName("player") then return true end
    if type(ns.db) ~= "table" or type(ns.db.chars) ~= "table" then return false end
    local s = Short(name)
    for _, c in pairs(ns.db.chars) do
        if type(c) == "table" and c.name == s then return true end
    end
    return false
end

local function OnChannel(text, sender, guid)
    if type(text) ~= "string" or type(sender) ~= "string" then return end
    if AnySecret(text, sender, guid) then return end
    if Short(sender) == UnitName("player") or hidden[Key(sender)] then return end
    local class = ClassFromGUID(guid) or (posts[Key(sender)] and posts[Key(sender)].class)
    local post = Parse(text, class)
    if not post then return end
    post.text, post.class = text, class
    post.guid = type(guid) == "string" and guid or nil
    AddPost(post, sender, time(), "chat")
end

ns.On("CHAT_MSG_CHANNEL", function(_, text, sender, _, _, _, _, _, _, _, _, _, guid)
    OnChannel(text, sender, guid)
end)

---------------------------------------------------------------------------
-- The game's Group Finder: whatever your last search in its window found
-- shows here too (read only; the addon never searches or signs up).
---------------------------------------------------------------------------
local RAIDS = { zg = true, aq20 = true, mc = true, ony = true, bwl = true, aq40 = true, naxx = true, bd = true, hyjal = true }
local finderPending

local function FinderPost(r)
    local post = { roles = {}, dungeons = {}, src = "finder", size = r.numMembers, max = r.max, counts = r.counts }
    -- "Scarlet Monastery - Graveyard": the wing, not the whole place.
    local found = r.activity and DungeonsIn(r.activity:lower()) or {}
    local d = found[1]
    for _, f in ipairs(found) do
        if f[1] ~= "sm" and f[1] ~= "diremaul" then d = f break end
    end
    if d then post.dungeons = { d } end
    post.activity = r.activity
    post.class = r.class
    if r.numMembers <= 1 then
        -- One player listed on their own: looking for a group.
        post.kind = "lfg"
        if r.wants then
            for role in pairs(r.wants) do post.roles[role] = true end
        else
            local cr = CLASS_ROLES[post.class or ""]
            if cr then
                local n = 0
                for role in pairs(cr.roles) do post.roles[role] = true n = n + 1 end
                post.guessed = n > 1
            end
        end
    else
        -- A group: for a 5-player dungeon, what's missing from 1/1/3.
        post.kind = "lfm"
        if d and not RAIDS[d[1]] and r.counts then
            local have = r.counts
            if have.tank < 1 then post.roles.tank = true end
            if have.heal < 1 then post.roles.heal = true end
            if have.dps < 3 then post.roles.dps = true end
        end
    end
    post.text = r.comment or ""
    return post
end

local function RebuildFinder()
    finderPending = nil
    local seen = {}
    for _, r in ipairs(ns.API.GroupFinderResults()) do
        local k = Key(r.leader)
        if k and not hidden[k] and not Mine(r.leader) and not ns.API.InGroupWith(r.leader) then
            seen[k] = true
            AddPost(FinderPost(r), r.leader, time() - math.max(0, r.age), "finder")
        end
    end
    -- Listings that are gone from the results go from the feed too.
    for k, p in pairs(posts) do
        if p.src == "finder" and not seen[k] then
            local prev = p.prev
            if prev and time() - prev.time < EXPIRE then
                prev.status, prev.reply, prev.statusAt = p.status, p.reply, p.statusAt
                posts[k] = prev
            else
                posts[k] = nil
            end
            Changed()
        end
    end
end

-- Results arrive in bursts (one update per listing): rebuild once.
local function FinderChanged()
    if finderPending then return end
    finderPending = true
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, ns.Safe(RebuildFinder))
    else
        RebuildFinder()
    end
end
ns.On("LFG_LIST_SEARCH_RESULTS_RECEIVED", FinderChanged)
ns.On("LFG_LIST_SEARCH_RESULT_UPDATED", FinderChanged)
ns.On("PLAYER_ENTERING_WORLD", FinderChanged)   -- after a reload the game still holds its last results

---------------------------------------------------------------------------
-- Your group: who fills which slot
---------------------------------------------------------------------------
-- Never fill a raid slot from a class guess before the player joins.
function ns.GroupRecruitRole(name)
    local k = Key(name)
    if not k then return end
    if roleOf[k] then return roleOf[k] end
    -- From the Whispers view: your own pick, a role they named in a whisper,
    -- or a class that can only be DPS.
    -- (A role only guessed from a word in their whisper doesn't count.)
    local said, firm
    if ns.RaidInboxRole then said, firm = ns.RaidInboxRole(name) end
    if said and firm then return said end
    local p = posts[k]
    if not p or p.kind ~= "lfg" or p.guessed or (p.src ~= "finder" and time() - p.time > EXPIRE) then return end
    local role = next(p.roles)
    if role and not next(p.roles, role) then return role end
end

local function RoleFor(name, class)
    local role = ns.GroupRecruitRole(name)
    if role then return role, false end
    local cr = CLASS_ROLES[class or ""]
    return cr and cr.guess or "dps", true
end

-- { tank = { names }, heal = {...}, dps = {...} }, you included.
local function Composition()
    local comp = { tank = {}, heal = {}, dps = {} }
    local mine = MyRole()
    table.insert(comp[mine], "You")
    for _, m in ipairs(ns.API.GroupMembers()) do
        local r = RoleFor(m.name, m.class)
        table.insert(comp[r], m.name)
    end
    return comp
end

local function OpenSlots(comp)
    -- While a raid plan is on: what the crew still needs (its own tank /
    -- healer / DPS numbers, minus the group and everyone marked coming).
    local plan = ns.RaidPlan and ns.RaidPlan()
    if plan and ns.RaidPlanProgress then
        local ok, prog = pcall(ns.RaidPlanProgress)
        if ok and type(prog) == "table" and type(prog.need) == "table" then
            local open = {}
            for _, r in ipairs(ROLES) do open[r] = tonumber(prog.need[r]) or 0 end
            return open
        end
    end
    local p = Preset()
    local open = {}
    for _, r in ipairs(ROLES) do open[r] = math.max(0, (p[r] or 0) - #comp[r]) end
    return open
end

---------------------------------------------------------------------------
-- Whispers and invites (only from your clicks, apart from the opt-in
-- auto-invite of someone you offered a spot)
---------------------------------------------------------------------------
local function Contact(name, offer)
    local k = Key(name)
    if not k then return end
    local c = contacts[k] or {}
    c.at = time()
    if offer then c.offer = true end
    contacts[k] = c
end

-- True if you whispered this player from the Raid Builder in the last few
-- minutes. Trade.lua uses it to keep their replies off Requests and to let
-- their group invite through while you're working.
function ns.GroupContact(name)
    local c = contacts[Key(name) or ""]
    return c ~= nil and time() - c.at < CONTACT_TIME
end

-- The canned line for this post, with {role}, {dungeon} etc. filled in.
local function ChosenRole(name)
    return (ns.RaidMarkedRole and ns.RaidMarkedRole(name)) or roleOf[Key(name)]
end

local function Fill(template, p, name)
    local s = S()
    local tank = (not p or p.kind == "lfg") and ChosenRole(p and p.name or name)
    if not tank and p and p.roles then
        local open = OpenSlots(Composition())
        for _, r in ipairs(ROLES) do
            if p.roles[r] and open[r] > 0 then tank = r break end
        end
        if not tank then
            for _, r in ipairs(ROLES) do if p.roles[r] then tank = r break end end
        end
    end
    local plan = ns.RaidPlan and ns.RaidPlan()
    local d = (plan and DUNGEON_BY_KEY[plan.raid]) or TargetDungeon() or (p and p.dungeons and p.dungeons[1])
    local my = MyRole()
    local _, classLoc = MyClass()
    local values = {
        role = ROLE_NAME[tank or "dps"],
        -- What the raid plan still needs, said to this player ("a healer", or the list).
        need = "a " .. ROLE_NAME[tank or "dps"],
        dungeon = d and d[2] or (s.preset and Preset().name ~= "Dungeon" and "the raid") or "a run",
        myrole = ROLE_NAME[my],
        class = (type(classLoc) == "string" and classLoc ~= "") and classLoc:lower() or "",
        level = tostring(UnitLevel("player") or ""),
    }
    if ns.RaidOfferNeed and template:find("{need}", 1, true) then
        local ok, need = pcall(ns.RaidOfferNeed, tank or nil)
        if ok and type(need) == "string" and need ~= "" then values.need = need end
    end
    local out = template:gsub("{(%a+)}", function(k) return values[k] end)
    out = out:gsub("%s%s+", " ")
    return out:sub(1, 255)   -- the game won't send a longer whisper
end

-- The standard wording.
local function StandardText(which)
    if which == "offer" then return DEFAULT_OFFER end
    if which == "join" then return DEFAULT_JOIN end
    return DEFAULT_EXP
end

-- What a Whisper button sends: the raid crew's shared wording while a raid
-- plan is on (RaidPlan.lua), otherwise the standard one.
local function Text(which)
    if ns.RaidSharedText then
        local ok, t = pcall(ns.RaidSharedText, which)
        if ok and type(t) == "string" and t ~= "" then return t end
    end
    -- No crew wording: while a raid plan is on, the offer is made from the
    -- plan like the ad (what the raid needs, SR, HR, the time). Turning the
    -- crew's wording off gives the standard line.
    if which == "offer" and ns.RaidOfferText and (not ns.RaidUseShared or ns.RaidUseShared()) then
        local ok, t = pcall(ns.RaidOfferText)
        if ok and type(t) == "string" and t ~= "" then return t end
    end
    return StandardText(which)
end

local function SetStatus(p, status)
    p.status, p.statusAt = status, time()
end

-- Whisper `p` one of the canned lines. A second click within a few
-- seconds sends nothing more.
local function Send(p, which)
    if ns.IsTestPlayer and ns.IsTestPlayer(p.name) then
        if ns.RaidTestWhisper then ns.RaidTestWhisper(p.name, Fill(Text(which), p), which) end
        return
    end
    local now = GetTime()
    local guardKey = p.name .. "|" .. which
    if lastSent[guardKey] and now - lastSent[guardKey] < SEND_GUARD then return end
    lastSent[guardKey] = now
    local msg = Fill(Text(which), p)
    local ok, err = pcall(ns.API.SendChat, msg, "WHISPER", nil, p.name)
    if not ok then
        ns.ReportError("whispering " .. tostring(p.name) .. ": " .. tostring(err))
        return
    end
    -- Only an offer to a player looking for a group arms the auto-invite.
    Contact(p.name, which == "offer" and p.kind == "lfg")
    SetStatus(p, which == "exp" and "asked" or "whispered")
    if ns.CrewNoteSent then ns.CrewNoteSent(p.name, which == "exp" and "ask" or which, "whispered") end
    Changed()
end

local function Invite(p)
    if ns.IsTestPlayer and ns.IsTestPlayer(p.name) then
        ns.Print(Short(p.name) .. " is a test player: no invite.")
        return
    end
    if ns.API.InGroupWith(p.name) then return end
    if not ns.API.CanInvite() then
        ns.Print("can't invite " .. Short(p.name) .. ": your group is full or you're not the leader.")
        return
    end
    if ns.API.Invite(p.name) then
        Contact(p.name, false)
        SetStatus(p, "invited")
        if ns.RaidInviteSent then ns.RaidInviteSent(p.name) end   -- the slot on Raid groups says Sent
        if ns.CrewNoteSent then ns.CrewNoteSent(p.name, "offer", "invited") end
    end
    Changed()
end

-- A short "yes": "inv", "yes pls", "sure", "ok". Not "no", "don't", "nah".
local YES_PATS = Compile({ "inv", "invite", "invy", "yes", "yep", "yeah", "yea", "ya", "y", "sure",
    "ok", "okay", "k", "pls", "plz", "please", "sounds good", "down", "id love to", "i'm in", "im in" })
local NO_PATS = Compile({ "no", "nope", "nah", "don't", "dont", "not", "full", "found", "already", "sorry" })

local function SaysYes(text)
    local plain = strtrim(Plain(text))
    if plain == "" or #plain > 30 then return false end
    if AnyOf(plain, NO_PATS) then return false end
    return AnyOf(plain, YES_PATS)
end

local function PostFor(name)
    local k = Key(name)
    return k and posts[k] or nil
end

function ns.GroupTestReply(name, text)
    local p = PostFor(name)
    if not p or p.src ~= "test" then return end
    p.reply = text
    SetStatus(p, "replied")
    Changed()
end

-- Words that make a whisper about grouping up: "can heal for brd, inv?"
local GROUP_WORDS = Compile({ "inv", "invite", "group", "grp", "spot", "room", "join", "run", "party" })
local CORE_ROLES = Compile({ "tank", "tanks", "heal", "heals", "healer", "dps" })
-- Dungeon words that are also everyday chat ("dm me", "1 st"): a whisper
-- needs a clearer name, or an LFG/LFM word, to count.
local AMBIGUOUS = { dm = true, st = true, gy = true, lib = true, arm = true, uld = true, vc = true,
    cath = true, ruins = true, downs = true, sunken = true, tribute = true, ony = true, sm = true,
    bd = true, deeps = true, summit = true }
local CLEAR_DUNGEON = {}
for _, d in ipairs(DUNGEONS) do
    for _, w in ipairs(d[5]) do
        if not AMBIGUOUS[w] then CLEAR_DUNGEON[#CLEAR_DUNGEON + 1] = WordPattern(w) end
    end
end

-- A whisper from someone you haven't contacted that looks like an LFG
-- offer or ask ("can heal for brd", "need a tank for strat?") becomes a
-- row, marked as a whisper. Enchant whispers don't (they're for Trade).
local function OnWhisper(text, sender, guid)
    if Mine(sender) or hidden[Key(sender)] or ns.API.InGroupWith(sender) then return end
    local plain = Plain(text)
    if ns.EnchantsIn and #(ns.EnchantsIn(plain) or {}) > 0 then return end
    -- Someone already on Trade's Requests asking for enchants is a customer.
    if ns.TradeWantsFor then
        local wants = ns.TradeWantsFor(Short(sender))
        if type(wants) == "table" and #wants > 0 then return end
    end
    local class = ClassFromGUID(guid) or (posts[Key(sender)] and posts[Key(sender)].class)
    local post = Parse(text, class)
    if not post then
        if not AnyOf(plain, GROUP_WORDS) then return end
        if not (AnyOf(plain, CLEAR_DUNGEON) or AnyOf(plain, CORE_ROLES)) then return end
        -- Parse needs an LFG word; this one doesn't have one. Re-read the
        -- line as if it said LFG (they offer themselves) or LFM (they ask).
        local asks = plain:find("%f[%w]need%f[%W]") or plain:find("%f[%w]want a%f[%W]")
            or plain:find("%f[%w]looking for a%f[%W]") or plain:find("%f[%w]lf%f[%W]")
        post = Parse((asks and "lfm " or "lfg ") .. text, class)
        if not post then return end
    end
    post.text, post.class = text, class
    post.guid = type(guid) == "string" and guid or nil
    AddPost(post, sender, time(), "whisper")
end

ns.On("CHAT_MSG_WHISPER", function(_, text, sender, ...)
    if type(text) ~= "string" or type(sender) ~= "string" or AnySecret(text, sender) then return end
    if ns.RaidLoot and ns.RaidLoot.IsReserveText(text) then return end
    if not ns.GroupContact(sender) then
        local guid = select(10, ...)
        if not AnySecret(guid) then OnWhisper(text, sender, guid) end
        return
    end
    local k = Key(sender)
    local p = PostFor(sender)
    if p then
        p.reply = text
        if p.status ~= "invited" then SetStatus(p, "replied") end
    end
    Changed()
    local c = contacts[k]
    if not c or not c.offer or S().autoInvite == false or inviteBlocked then return end
    if not SaysYes(text) then return end
    if ns.API.InGroupWith(sender) then return end
    if invitedAt[k] then return end   -- once per person
    if ns.GphAutoOff and ns.GphAutoOff() then   -- the Auto button in Conversations
        ns.Print(Short(sender) .. " said yes, but auto-invite is switched off: Ctrl-click their name to invite them.")
        return
    end
    invitedAt[k] = GetTime()
    if not ns.API.CanInvite() then
        ns.Print(Short(sender) .. " said yes, but your group is full or you're not the leader.")
        return
    end
    if ns.API.Invite(sender) then
        ns.Print("invited " .. Short(sender) .. " (they said \"" .. strtrim(text) .. "\").")
        if p then SetStatus(p, "invited") end
        if ns.RaidInviteSent then ns.RaidInviteSent(sender) end
        if ns.CrewNoteSent then ns.CrewNoteSent(sender, "offer", "invited") end
    end
end)

-- The game says it blocked our invite: stop auto-inviting this session.
local function OnBlocked(_, addon, func)
    if addon ~= addonName or type(func) ~= "string" then return end
    if func:find("InviteUnit", 1, true) and not inviteBlocked then
        inviteBlocked = true
    end
end
ns.On("ADDON_ACTION_FORBIDDEN", OnBlocked)
ns.On("ADDON_ACTION_BLOCKED", OnBlocked)

local function RosterChanged()
    Changed()
    if ns.RaidPlanChanged then ns.RaidPlanChanged() end
end
ns.On("GROUP_ROSTER_UPDATE", RosterChanged)
ns.On("PARTY_MEMBERS_CHANGED", RosterChanged)
ns.On("RAID_ROSTER_UPDATE", RosterChanged)

---------------------------------------------------------------------------
-- Gear score, only when a gear addon already knows it (no inspecting)
---------------------------------------------------------------------------
local function GearScore(p)
    local tt = _G.TT_GS
    if type(tt) == "table" and type(tt.GetScore) == "function" and p.guid then
        local ok, score, ilvl = pcall(tt.GetScore, tt, p.guid)
        if ok and tonumber(score) and tonumber(score) > 0 then
            return tonumber(score), tonumber(ilvl), "TacoTip"
        end
    end
    local gsl = _G.GearScore_GetScore
    if type(gsl) == "function" then
        local unit = ns.API.UnitForName(p.name)
        if unit then
            local ok, score, ilvl = pcall(gsl, Short(p.name), unit)
            if ok and tonumber(score) and tonumber(score) > 0 then
                return tonumber(score), tonumber(ilvl), "GearScore"
            end
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- Which rows show, and in what order
---------------------------------------------------------------------------
local function RolePills(roles, dim, need)
    local parts = {}
    for _, r in ipairs(ROLES) do
        if roles and roles[r] then
            local c = dim and "999999" or ROLE_COLOR[r]
            parts[#parts + 1] = "|cff" .. c .. ROLE_LETTER[r] .. "|r"
        end
    end
    if #parts == 0 then return "|cff777777?|r" end
    local s = table.concat(parts, " ") .. (dim and "?" or "")
    if need then s = "|cffaaaaaaneeds|r " .. s end
    return s
end

-- A group whose size is known: "18/20  2T 3H 13D" (who's in it, not what
-- it needs).
local function GroupPills(p)
    local s = tostring(p.size) .. (p.max and p.max >= p.size and ("/" .. p.max) or "")
    local c = p.counts
    if not c then return s .. "  |cff777777?|r" end
    local parts = {}
    for _, r in ipairs(ROLES) do
        local n = c[r] or 0
        parts[#parts + 1] = "|cff" .. (n > 0 and ROLE_COLOR[r] or "777777") .. n .. ROLE_LETTER[r] .. "|r"
    end
    return s .. "  " .. table.concat(parts, " ")
end

-- The same in words, for the tooltip.
local function GroupWords(p)
    local s = p.size .. (p.max and p.max >= p.size and (" of " .. p.max) or "") .. " in the group"
    local c = p.counts
    if not c then return s .. ". Their roles aren't known." end
    local t, h, d = c.tank or 0, c.heal or 0, c.dps or 0
    local rest = p.size - t - h - d
    return s .. ": " .. t .. (t == 1 and " tank, " or " tanks, ") .. h .. (h == 1 and " healer, " or " healers, ")
        .. d .. " DPS" .. (rest > 0 and (", " .. rest .. " with no role set") or "") .. "."
end

local function Grouped(p) return p.kind == "lfm" and (p.size or 1) > 1 end

local function MatchesDungeon(p, d)
    if not d then return true end
    for _, pd in ipairs(p.dungeons) do
        if pd == d then return true end
        -- "SM" covers every wing, "Dire Maul" every side.
        if (d[1]:find("^sm") and pd[1] == "sm") or (pd[1]:find("^sm") and d[1] == "sm") then return true end
        if (d[1]:find("^dm") and pd[1] == "diremaul") or (pd[1]:find("^dm") and d[1] == "diremaul") then
            return true
        end
    end
    return false
end

-- True if this post fills a hole: a player whose role you still need, or
-- a group that needs your role.
local function Fits(p, roles, open, mine)
    if p.kind == "lfm" then return roles[mine] == true end
    for _, r in ipairs(ROLES) do
        if roles[r] and open[r] > 0 then return true end
    end
    return false
end

local function Visible(comp)
    local s = S()
    local show = s.show or "lfg"
    local plan = ns.RaidPlan and ns.RaidPlan()
    local roleFilter = s.role or (plan and "need" or "all")
    local need
    if roleFilter == "need" then
        if plan and ns.RaidPlanProgress then
            local prog = ns.RaidPlanProgress()
            need = prog and prog.need
        end
        if not need then roleFilter = "all" end
    end
    local archived = 0
    local d = TargetDungeon()
    -- While a raid plan is on, the For/Only-these filter is hidden, so it
    -- doesn't hide anything; posts naming the plan's raid still get marked.
    if plan then d = DUNGEON_BY_KEY[plan.raid or ""] end
    local open, mine = OpenSlots(comp), MyRole()
    local list = {}
    -- For the empty list: how many posts each filter hides by itself
    -- (they'd show if only that one were relaxed), and how many aren't
    -- hidden with "Hide" at all.
    local why = { dungeon = 0, role = 0, kind = 0, arch = 0, any = 0 }
    for _, p in pairs(posts) do
        local okKind = show == "both" or p.kind == show
        local choice = p.kind == "lfg" and ChosenRole(p.name)
        local roles = choice and { [choice] = true } or p.roles
        p.shownRoles, p.shownGuess = roles, not choice and p.guessed
        local okRole = roleFilter == "all" or roles[roleFilter]
        if need then
            okRole = false
            for _, rr in ipairs(ROLES) do
                if roles[rr] and (need[rr] or 0) > 0 then okRole = true end
            end
            if p.kind == "lfm" then okRole = true end
        end
        local arch = ns.RaidArchived and ns.RaidArchived(p.name)
        if arch then archived = archived + 1 end
        if not hidden[p.key] then
            local okArch = not arch or showArchived
            local dmatch = d ~= nil and MatchesDungeon(p, d)
            local okDungeon = not d or dmatch or s.allDungeons or plan ~= nil
            why.any = why.any + 1
            if okKind and okRole and okArch and not okDungeon then why.dungeon = why.dungeon + 1 end
            if okKind and not okRole and okArch and okDungeon then why.role = why.role + 1 end
            if not okKind and okRole and okArch and okDungeon then why.kind = why.kind + 1 end
            if okKind and okRole and not okArch and okDungeon then why.arch = why.arch + 1 end
            if okKind and okRole and okArch then
                p.fits = Fits(p, roles, open, mine)
                p.dmatch = dmatch
                if okDungeon then list[#list + 1] = p end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.dmatch ~= b.dmatch then return a.dmatch end
        if a.fits ~= b.fits then return a.fits end
        return a.time > b.time
    end)
    return list, archived, why
end

-- Nothing may move under the mouse: while it's over a list (hold = true)
-- everyone keeps their row. Someone who dropped off leaves an empty row
-- (false in the returned list) and new ones wait at the bottom; the normal
-- order comes back once the mouse leaves. state: a table kept by the caller.
function ns.HoldOrder(state, list, keyOf, hold)
    if not hold or not state.keys then
        local keys = {}
        for i, e in ipairs(list) do keys[i] = keyOf(e) end
        state.keys = keys
        return list
    end
    local byKey, used, out = {}, {}, {}
    for _, e in ipairs(list) do byKey[keyOf(e)] = e end
    for i, k in ipairs(state.keys) do
        out[i] = byKey[k] or false
        used[k] = true
    end
    for _, e in ipairs(list) do
        local k = keyOf(e)
        if not used[k] then
            used[k] = true
            out[#out + 1] = e
            state.keys[#state.keys + 1] = k
        end
    end
    return out
end

local STATUS_TEXT = {
    whispered = "|cffffd100Whispered|r",
    asked = "|cffffd100Asked exp|r",
    replied = "|cff4dccffReplied|r",
    invited = "|cff40ff40Invited|r",
    ingroup = "|cff40ff40In group|r",
}

local SOURCE_TAG = { whisper = "|cffff80ff[W]|r ", finder = "|cff66ccff[GF]|r ", test = "|cff00ffff[TEST]|r " }
local SOURCE_TIP = {
    whisper = "They whispered you.",
    finder = "From the game's Group Finder. Search there again to refresh it.",
    test = "A made-up test player (raid test). Nothing is ever sent to them.",
}

local function Age(t)
    local d = time() - t
    if d < 60 then return "now" end
    if d < 3600 then return math.floor(d / 60) .. "m" end
    return math.floor(d / 3600) .. "h"
end

---------------------------------------------------------------------------
-- Panel widgets
---------------------------------------------------------------------------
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

-- rightClick: the button also takes right-clicks (onClick gets the mouse
-- button). Others ignore them, so a right-click can't invite or clear.
local function Button(parent, text, width, onClick, tip, rightClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 20)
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

---------------------------------------------------------------------------
-- Right-click menu: the raid screens' one menu (GroupRaid.lua), with Find
-- people's own lines on top
---------------------------------------------------------------------------
-- "\nKel whispered them 4m ago (said no)." in orange, or "" (raid crew).
local function CrewTipLine(p)
    local mate = ns.CrewRecent and ns.CrewRecent(p.name)
    return mate and ("\n|cffffa000" .. ns.CrewDescribe(mate) .. ".|r") or ""
end

local function SetRecruitRole(p, role)
    roleOf[Key(p.name)] = role
    if ns.RaidSetRole then ns.RaidSetRole(p.name, role) end
end

local function OpenWhisper(p)
    if ns.IsTestPlayer and ns.IsTestPlayer(p.name) then
        if ns.GroupRaidOpenTalk then ns.GroupRaidOpenTalk(p.name) end
        return
    end
    ns.API.OpenWhisper(p.name)
end

local function OpenMenu(p, row)
    if not p or not ns.GroupRaidMenu then return end
    local key, kind, name = p.key, p.kind, Short(p.name)
    local which = kind == "lfm" and "join" or "offer"
    local top = {}
    -- The post as it is when you click: nothing happens if it's gone or now
    -- says something else (a player who started a group).
    local function Add(label, tip, run)
        top[#top + 1] = { label, tip, function()
            local now = posts[key]
            if now and now.kind == kind then run(now) else ns.Print(name .. "'s post changed or is gone.") end
        end }
    end
    Add("Whisper my line", "Whisper " .. name .. " right now:\n\"" .. Fill(Text(which), p) .. "\"" .. CrewTipLine(p),
        function(now) Send(now, which) end)
    if kind == "lfg" then
        Add("Ask about experience", "Whisper " .. name .. " right now:\n\"" .. Fill(Text("exp"), p) .. "\"" .. CrewTipLine(p),
            function(now) Send(now, "exp") end)
    end
    Add("Open a whisper", "Start a whisper to " .. name .. " yourself (sends nothing). A small box opens: type and press Enter.", OpenWhisper)
    if not ns.API.InGroupWith(p.name) then
        Add("Invite", "Invite " .. name .. " to your group. (Ctrl-click the row does the same.)", Invite)
    end
    Add("|cffff6060Hide|r", "Hide " .. name .. "'s posts until you /reload. (Alt-click the row archives them for your crew instead.)",
        function() hidden[key] = true end)
    ns.GroupRaidMenu(p.name, row, { top = top, cursor = true, role = roleOf[key],
        setRole = function(role) SetRecruitRole(p, role) end,
        -- Invites and whispers need the last name, also after the post is gone.
        marking = function() if ns.RaidNoteFull then ns.RaidNoteFull(p.name) end end })
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function RowTooltip(row)
    local p = row.post and posts[row.post]
    if not p then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(ns.RaidNameColored(p.name))
    if p.src == "finder" and p.activity then GameTooltip:AddLine(p.activity, 1, 0.82, 0) end
    if p.text and p.text ~= "" then GameTooltip:AddLine(p.text, 1, 1, 1, true) end
    if SOURCE_TIP[p.src or ""] then GameTooltip:AddLine(SOURCE_TIP[p.src], 0.4, 0.8, 1, true) end
    if p.kind == "lfm" then
        if Grouped(p) then GameTooltip:AddLine(GroupWords(p), 1, 1, 1, true) end
        GameTooltip:AddLine("A group looking for more." .. (next(p.roles) and (" Needs: " .. RolePills(p.roles)) or ""), 0.8, 0.8, 0.8, true)
    else
        local how = p.shownGuess and " (guessed from their class)" or ""
        GameTooltip:AddLine("Looking for a group as: " .. RolePills(p.shownRoles or p.roles) .. how, 0.8, 0.8, 0.8, true)
    end
    for _, d in ipairs(p.dungeons) do
        local lv = d[3] == d[4] and tostring(d[3]) or (tostring(d[3]) .. "-" .. tostring(d[4]))
        GameTooltip:AddLine(d[2] .. " |cffaaaaaa(level " .. lv .. ")|r", 1, 0.82, 0)
    end
    if p.exp == "exp" then
        GameTooltip:AddLine("Says they're experienced or geared.", 0.25, 1, 0.25, true)
    elseif p.exp == "new" then
        GameTooltip:AddLine("Says it's their first time.", 1, 0.82, 0, true)
    end
    local score, ilvl, src = GearScore(p)
    if score then
        GameTooltip:AddLine("GearScore " .. score .. (ilvl and ilvl > 0 and ("  (item level " .. ilvl .. ")") or "")
            .. " |cffaaaaaa- " .. src .. "|r", 1, 1, 1)
    end
    if p.reply then GameTooltip:AddLine("They said: \"" .. p.reply .. "\"", 0.3, 0.8, 1, true) end
    if ns.CrewLines then
        for _, line in ipairs(ns.CrewLines(p.name)) do GameTooltip:AddLine("Crew: " .. line, 1, 0.63, 0, true) end
    end
    GameTooltip:AddLine("Posted " .. Age(p.time) .. (Age(p.time) == "now" and "" or " ago")
        .. ". Click: open the conversation. Ctrl-click: invite. Alt-click: archive (for your crew too). Right-click for more.", 0.6, 0.6, 0.6, true)
    GameTooltip:Show()
end

local function MakeRow(parent, i)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
    if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.bg:SetAllPoints()
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    row.name = Label(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", 4, 0)
    row.name:SetWidth(92)
    row.roles = Label(row)
    row.roles:SetPoint("LEFT", row.name, "RIGHT", 4, 0)
    row.roles:SetWidth(58)
    row.dungeon = Label(row)
    row.dungeon:SetPoint("LEFT", row.roles, "RIGHT", 4, 0)
    row.dungeon:SetWidth(84)
    row.status = Label(row)
    row.status:SetPoint("LEFT", row.dungeon, "RIGHT", 4, 0)
    row.status:SetWidth(62)
    -- "Asked already?": which crew mate asked them, when, what they said.
    row.asked = Label(row)
    row.asked:SetPoint("LEFT", row.status, "RIGHT", 4, 0)
    row.asked:SetWidth(128)

    row.invite = Button(row, "Invite", 52, function(self)
        local p = posts[self:GetParent().post or ""]
        if p then Invite(p) end
    end, function(self)
        local p = posts[self:GetParent().post or ""]
        return p and ("Invite " .. Short(p.name) .. " to your group.") or nil
    end)
    row.invite:SetPoint("RIGHT", -2, 0)
    row.whisper = Button(row, "Whisper", 92, function(self, mouse)
        local p = posts[self:GetParent().post or ""]
        if not p then return end
        if mouse == "RightButton" then OpenMenu(p, self:GetParent()) return end
        if IsShiftKeyDown and IsShiftKeyDown() then
            OpenWhisper(p)
            return
        end
        -- A crew mate asked them in the last 15 minutes: the first click
        -- only says so, a second click within 5 seconds sends.
        local mate = ns.CrewRecent and ns.CrewRecent(p.name)
        if mate and not (crewConfirm[p.key] and GetTime() - crewConfirm[p.key] < 5) then
            crewConfirm[p.key] = GetTime()
            ns.Print("|cffffd100heads up:|r " .. ns.CrewDescribe(mate) .. ". Click Send anyway? to send.")
            -- The button itself says so for 5 seconds.
            local b = self
            C_Timer.After(5.1, ns.Safe(function() if b:IsShown() then Changed() end end))
            return
        end
        crewConfirm[p.key] = nil
        Send(p, p.kind == "lfm" and "join" or "offer")
    end, function(self)
        local p = posts[self:GetParent().post or ""]
        if not p then return nil end
        local which = p.kind == "lfm" and "join" or "offer"
        local lines = { "Whisper " .. Short(p.name), "Sends right now:\n\"" .. Fill(Text(which), p) .. "\"" }
        if p.src == "test" then lines[2] = "Practice a conversation locally. Nothing is sent." end
        local mate = ns.CrewRecent and ns.CrewRecent(p.name)
        if mate then
            lines[#lines + 1] = "|cffffa000" .. ns.CrewDescribe(mate) .. ". The first click only warns; click again to send.|r"
        end
        lines[#lines + 1] = "Shift-click to open a blank whisper instead, right-click for more."
        return lines
    end, true)

    row.whisper:SetPoint("RIGHT", row.invite, "LEFT", -4, 0)

    row.msg = Label(row)
    row.msg:SetPoint("LEFT", row.asked, "RIGHT", 4, 0)
    row.msg:SetPoint("RIGHT", row.whisper, "LEFT", -6, 0)
    row.msg:SetTextColor(0.8, 0.8, 0.8)
    row.index = i

    row:SetScript("OnClick", ns.Safe(function(self, mouse)
        local p = posts[self.post or ""]
        if not p then return end
        if mouse == "RightButton" then OpenMenu(p, self) return end
        if IsAltKeyDown and IsAltKeyDown() then
            if GetTime() - lastArchive < 0.5 then return end
            lastArchive = GetTime()
            -- Archive for the whole crew (or just hide it, with no crew addon).
            if ns.RaidArchive then
                ns.RaidArchive(Short(p.name), not (ns.RaidArchived and ns.RaidArchived(p.name)))
            else
                hidden[p.key] = true
            end
        elseif IsControlKeyDown and IsControlKeyDown() then
            Invite(p)
        elseif ns.GroupRaidOpenTalk then
            ns.GroupRaidOpenTalk(p.name)   -- open their conversation (Whispers)
        end
        Acted()
    end))
    row:SetScript("OnEnter", RowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

-- One line with columns (the full list), or a name line over two lines of
-- words (the narrow list beside the whispers).
local function LayoutRow(row, side)
    if row.side == side then return end
    row.side = side
    local h = side and SIDE_ROW_H or ROW_H
    row:SetHeight(h - (side and 2 or 0))
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", 0, -(row.index - 1) * h)
    row:SetPoint("TOPRIGHT", 0, -(row.index - 1) * h)
    for _, w in ipairs({ row.roles, row.dungeon, row.status, row.asked }) do w:SetShown(not side) end
    row.name:ClearAllPoints()
    row.msg:ClearAllPoints()
    row.whisper:ClearAllPoints()
    if row.msg.SetWordWrap then row.msg:SetWordWrap(side) end
    if row.msg.SetMaxLines then row.msg:SetMaxLines(side and 2 or 1) end
    row.msg:SetJustifyV(side and "TOP" or "MIDDLE")
    if side then
        row.whisper:SetPoint("TOPRIGHT", -3, -2)
        row.name:SetPoint("TOPLEFT", 6, -5)
        row.name:SetPoint("RIGHT", row.whisper, "LEFT", -6, 0)
        row.msg:SetPoint("TOPLEFT", 6, -24)
        row.msg:SetPoint("BOTTOMRIGHT", -6, 2)
    else
        row.whisper:SetPoint("RIGHT", row.invite, "LEFT", -4, 0)
        row.name:SetPoint("LEFT", 4, 0)
        row.msg:SetPoint("RIGHT", row.whisper, "LEFT", -6, 0)
        -- DrawRows sets these widths and anchors again.
        row.nameW, row.groupsOn, row.nameOn, row.narrow, row.askedOn = nil, nil, nil, nil, nil
    end
end

-- The auto-invite switch (Settings > Raid crew, through
-- ns.CrewSettingsList in GroupRaid.lua). nil = on.
function ns.GroupAutoInvite() return S().autoInvite ~= false end
function ns.GroupSetAutoInvite(on)
    if on then S().autoInvite = nil else S().autoInvite = false end
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local function DungeonBoxText()
    local d = TargetDungeon()
    return d and d[2] or ""
end

local outer   -- the whole Raid Builder; panel (Find people) sits inside it under the raid header
local function Build(parent)
    outer = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(outer)
    panel = CreateFrame("Frame", nil, outer)
    panel:SetPoint("TOPLEFT", 0, 0)
    panel:SetPoint("BOTTOMRIGHT", 0, 0)
    -- Shown by ns.GroupRedrawSoon: redraws once on the next frame, then
    -- hides again (so it costs nothing while idle, and several changes in
    -- one frame make one redraw). Only runs while the Group screens show.
    redrawSoon = CreateFrame("Frame", nil, outer)
    redrawSoon:Hide()
    redrawSoon:SetScript("OnUpdate", ns.Safe(function(self)
        self:Hide()
        ns.RefreshGroupPanel()
    end))

    -- Top line: size, dungeon, your role ... Clear.
    panel.preset = Button(panel, "Dungeon", 92, function(self)
        local _, cur = Preset()
        local options = {}
        for i, p in ipairs(PRESETS) do
            options[i] = { p.name .. "   " .. p.tank .. "T / " .. p.heal .. "H / " .. p.dps .. "D", i, i == cur }
        end
        ns.Skin.Choose(self, options, function(i)
            S().preset = i ~= 1 and i or nil
            Changed()
            ns.RefreshGroupPanel()
        end)
    end, function()
        local p = Preset()
        return { "Group size: " .. p.name, "Slots: " .. p.tank .. " tank, " .. p.heal .. " healer, " .. p.dps .. " DPS.",
            "Choose the size. T, H and D show how many tanks, healers and DPS you'll need." }
    end)
    panel.preset:SetPoint("TOPLEFT", 4, 0)
    ns.Skin.ChoiceButton(panel.preset)

    local dl = Label(panel)
    panel.forLabel = dl
    dl:SetPoint("LEFT", panel.preset, "RIGHT", 10, 0)
    dl:SetText("For:")
    local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    box:SetAutoFocus(false)
    box:SetSize(118, 20)
    box:SetPoint("LEFT", dl, "RIGHT", 8, 0)
    box:SetMaxLetters(30)
    local function SetDungeon(self)
        local v = strtrim(self:GetText() or "")
        if v == DungeonBoxText() then
            self:ClearFocus()
            return
        end
        if v == "" then
            S().dungeon = nil
        else
            local found = DungeonsIn(v:lower())[1]
            if found then
                S().dungeon = found[1]
            else
                ns.Print("didn't recognise \"" .. v .. "\" as a dungeon. Try a short name like brd, strat, mc.")
            end
        end
        self:SetText(DungeonBoxText())
        self:ClearFocus()
        Acted()
    end
    box:SetScript("OnEnterPressed", SetDungeon)
    box:SetScript("OnEditFocusLost", SetDungeon)
    box:SetScript("OnEscapePressed", function(self) self:SetText(DungeonBoxText()) self:ClearFocus() end)
    Tip(box, { "Dungeon or raid", "Type the one you're building for (brd, strat, scholo, mc, zg...) and press Enter. "
        .. "Matching posts go to the top and it fills {dungeon} in your whispers. Clear it to see everything equally." })
    ns.Skin.Edit(box)
    panel.box = box

    panel.only = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    panel.only:SetSize(22, 22)
    panel.only:SetPoint("LEFT", box, "RIGHT", 6, 0)
    panel.only.text = Label(panel)
    panel.only.text:SetPoint("LEFT", panel.only, "RIGHT", 1, 0)
    panel.only.text:SetText("Only these")
    panel.only:SetScript("OnClick", function(self)
        S().allDungeons = (not self:GetChecked()) and true or nil
        Acted()
    end)
    Tip(panel.only, "Ticked: show only posts for the dungeon you picked. Unticked: show everything, with that dungeon first.")
    ns.Skin.Check(panel.only)

    local function ChooseRole(owner, member)
        local current, guess
        if member then current, guess = RoleFor(member, owner.class) else current, guess = MyRole() end
        local options = {}
        for i, role in ipairs(ROLES) do
            local label = role == "tank" and "Tank" or role == "heal" and "Healer" or "DPS"
            options[i] = { label .. (role == current and guess and " (guessed)" or ""), role, role == current }
        end
        ns.Skin.Choose(owner, options, function(role)
            if member then
                if owner.member ~= member then return end
                roleOf[Key(member)] = role
            else
                S().myRole = role
                if ns.RaidSetRole then ns.RaidSetRole(UnitName("player"), role) end
            end
            Changed()
            ns.RefreshGroupPanel()
        end)
    end
    panel.me = Button(panel, "Me: DPS", 100, function(self) ChooseRole(self) end, function()
        local r, guessed = MyRole()
        return { "Your role: " .. ROLE_NAME[r] .. (guessed and " (guessed from your class)" or ""),
            "Choose how you count in the slots, which groups fit you and what {myrole} says in whispers." }
    end)

    ns.Skin.ChoiceButton(panel.me)
    panel.clear = Button(panel, "Clear", 54, function()
        wipe(posts)
    end, "Empty the list (new posts still come in).")
    panel.clear:SetPoint("TOPRIGHT", -4, 0)
    panel.refresh = Button(panel, "Refresh", 64, function()
        RebuildFinder()   -- what the game's window already lists (the list starts empty after a reload)
        local ok, why = false, "this client has no Group Finder search for addons."
        if ns.API.GroupFinderSearch then ok, why = ns.API.GroupFinderSearch() end
        ns.Print(ok and "searching the Group Finder again..." or why)
    end, "Run the game's Group Finder search again (what you last picked in the game's own Group Finder window), so new listings show here. One search per click, at most every 10 seconds.")
    panel.refresh:SetPoint("RIGHT", panel.clear, "LEFT", -4, 0)

    -- Slot tiles and your group's members.
    panel.tiles = {}
    local x = 4
    for _, r in ipairs(ROLES) do
        local t = ns.Skin.Tile(panel, r == "heal" and "healers" or (r == "tank" and "tanks" or "DPS"), ROLE_RGB[r])
        t:SetSize(100, ns.Skin.TILE_H or 28)
        t:SetPoint("TOPLEFT", x, -28)
        x = x + 100 + (ns.Skin.TILE_GAP or 6)
        Tip(t, function() return t.tip end)
        panel.tiles[r] = t
    end
    panel.chips = {}
    for i = 1, MAX_CHIPS do
        local c = Button(panel, "", 64, function(self)
            if self.member then ChooseRole(self, self.member) end
        end, function(self)
            if not self.member then return nil end
            local r, guessed = RoleFor(self.member, self.class)
            return { Short(self.member) .. ": " .. ROLE_NAME[r] .. (guessed and " (guessed)" or ""),
                "Choose the role they're counted as. A question mark means a guess." }
        end)
        c:SetHeight(ns.Skin.TILE_H or 28)
        local fs = c.GetFontString and c:GetFontString()
        if fs then
            fs:SetWidth(58)
            if fs.SetWordWrap then fs:SetWordWrap(false) end
        end
        c:SetPoint("TOPLEFT", x, -28)
        x = x + 64 + 4
        c:Hide()
        panel.chips[i] = c
    end
    panel.more = Label(panel)
    panel.more:SetPoint("TOPLEFT", x, -36)

    -- Filters: who, and which role.
    panel.showBtns = {}
    local fx = 4
    for _, s in ipairs({ { "lfg", "Players", "Show players looking for a group (people you can invite)." },
        { "lfm", "Groups", "Show groups looking for more (groups you can join)." },
        { "both", "Both", "Show both." } }) do
        local b = Button(panel, s[2], 64, function() S().show = (s[1] ~= "lfg") and s[1] or nil end, s[3])
        b:SetPoint("TOPLEFT", fx, -64)
        fx = fx + 66
        panel.showBtns[s[1]] = b
    end
    fx = fx + 12
    panel.roleBtns = {}
    for _, r in ipairs({ "need", "all", "tank", "heal", "dps" }) do
        local label = r == "need" and "Need" or r == "all" and "All" or ("|cff" .. ROLE_COLOR[r] .. (r == "heal" and "Healer" or (r == "tank" and "Tank" or "DPS")) .. "|r")
        local b = Button(panel, label, 56, function() S().role = r end,
            r == "need" and "Show only roles your raid plan is still short of (the default while a plan is on)."
            or r == "all" and "Show every role." or ("Show only posts with a " .. ROLE_NAME[r] .. "."))
        b:SetPoint("TOPLEFT", fx, -64)
        fx = fx + 58
        panel.roleBtns[r] = b
    end
    panel.archived = Button(panel, "", 96, function()
        showArchived = not showArchived
    end, function()
        return { "Archived", "Players your crew archived (Alt-click a row) are hidden from everyone's lists. "
            .. "Click to show them here; Alt-click a shown one to bring it back. A whisper from them brings them back too." }
    end)
    panel.archived:Hide()
    panel.count = Label(panel)
    panel.count:SetPoint("LEFT", panel.roleBtns.dps, "RIGHT", 10, 0)
    panel.count:SetTextColor(0.6, 0.6, 0.6)

    -- The feed.
    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsGroupScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -90)
    scroll:SetPoint("BOTTOMRIGHT", -24, 2)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    scroll:SetScript("OnSizeChanged", function(self, w) content:SetWidth(w or self:GetWidth()) end)
    ns.Skin.Scroll(scroll)
    panel.scroll, panel.content = scroll, content
    panel.rows = {}
    panel.empty = Label(content)
    panel.empty:SetPoint("TOPLEFT", 8, -8)
    panel.empty:SetPoint("RIGHT", content, "RIGHT", -8, 0)
    if panel.empty.SetWordWrap then panel.empty:SetWordWrap(true) end
    panel.empty:SetTextColor(0.6, 0.6, 0.6)
    -- Under "N posts are hidden...": one click undoes the filter that hides them.
    panel.fix = Button(content, "", 170, function(self)
        if self.run then self.run() end
    end, function(self) return self.tip end)
    panel.fix:SetHeight(26)
    panel.fix:SetPoint("TOPLEFT", panel.empty, "BOTTOMLEFT", 0, -8)
    panel.fix:Hide()

    -- Beside the whispers (a wide window) only these two and the list show.
    panel.sideBg = panel:CreateTexture(nil, "BACKGROUND")
    panel.sideBg:SetTexture("Interface\\Buttons\\WHITE8x8")
    panel.sideBg:SetVertexColor(1, 1, 1, 0.03)
    panel.sideBg:SetAllPoints()
    panel.sideTitle = Label(panel, ns.Skin.HEAD)
    panel.sideTitle:SetPoint("TOPLEFT", 6, -7)
    panel.seeAll = Button(panel, "See all", 64, function()
        if ns.GroupRaidOpenFind then ns.GroupRaidOpenFind() end
    end, { "See all posts", "Opens the full list: players or groups, filter by role, choose a dungeon, search the Group Finder again. "
        .. "This short list leaves out anyone your crew already asked." })
    panel.seeAll:SetPoint("TOPRIGHT", -4, -4)
    panel.sideTitle:SetPoint("RIGHT", panel.seeAll, "LEFT", -6, 0)

    -- GroupRaid.lua: the raid header (view switch, raid strip) and the
    -- Whispers and Roster views.
    if ns.GroupRaidAttach then ns.GroupRaidAttach(outer, panel) end
end

-- While a raid plan is on, the raid strip replaces the size button, the
-- For box and the slot tiles: the filters and the list move up.
local laidOut
local function Layout(planOn, side)
    local how = side and "side" or planOn
    if laidOut == how then return end
    laidOut = how
    for _, w in ipairs({ panel.sideBg, panel.sideTitle, panel.seeAll }) do w:SetShown(side) end
    for _, w in ipairs({ panel.me, panel.clear, panel.refresh, panel.count }) do w:SetShown(not side) end
    if side then
        for _, w in ipairs({ panel.preset, panel.forLabel, panel.box, panel.only, panel.only.text, panel.archived }) do w:Hide() end
        for _, list in ipairs({ panel.tiles, panel.chips, panel.showBtns, panel.roleBtns }) do
            for _, w in pairs(list) do w:Hide() end
        end
        panel.more:SetText("")
        panel.scroll:ClearAllPoints()
        panel.scroll:SetPoint("TOPLEFT", 4, -30)
        panel.scroll:SetPoint("BOTTOMRIGHT", -24, 2)
        return
    end
    for _, b in pairs(panel.showBtns) do b:Show() end
    panel.me:ClearAllPoints()
    if planOn then
        panel.me:SetPoint("TOPLEFT", 4, 0)
    else
        panel.me:SetPoint("LEFT", panel.only.text, "RIGHT", 10, 0)
    end
    for _, w in ipairs({ panel.preset, panel.forLabel, panel.box, panel.only, panel.only.text }) do w:SetShown(not planOn) end
    for _, t in pairs(panel.tiles) do t:SetShown(not planOn) end
    if planOn then
        for _, c in ipairs(panel.chips) do c:Hide() end
        panel.more:SetText("")
    end
    local fy = planOn and -26 or -64
    local fx = 4
    for _, k in ipairs({ "lfg", "lfm", "both" }) do
        panel.showBtns[k]:ClearAllPoints()
        panel.showBtns[k]:SetPoint("TOPLEFT", fx, fy)
        fx = fx + 66
    end
    fx = fx + 12
    for _, k in ipairs({ "need", "all", "tank", "heal", "dps" }) do
        local b = panel.roleBtns[k]
        b:ClearAllPoints()
        if k == "need" and not planOn then
            b:Hide()
        else
            b:Show()
            b:SetPoint("TOPLEFT", fx, fy)
            fx = fx + 58
        end
    end
    panel.archived:ClearAllPoints()
    panel.archived:SetPoint("TOPRIGHT", -4, fy)
    panel.scroll:ClearAllPoints()
    panel.scroll:SetPoint("TOPLEFT", 0, planOn and -50 or -90)
    panel.scroll:SetPoint("BOTTOMRIGHT", -24, 2)
end

local function DrawTiles(comp)
    local p = Preset()
    for _, r in ipairs(ROLES) do
        local t, have, want = panel.tiles[r], #comp[r], p[r]
        local color = have >= want and "40ff40" or (have > 0 and "ffd100" or "ff6060")
        t.num:SetText("|cff" .. color .. have .. "/" .. want .. "|r")
        local names = {}
        for i, n in ipairs(comp[r]) do names[i] = Short(n) end
        t.tip = { (r == "heal" and "Healers" or (r == "tank" and "Tanks" or "DPS")) .. ": " .. have .. " of " .. want,
            #names > 0 and ("Counted: " .. table.concat(names, ", ")) or "Nobody yet.",
            "Roles are guessed from what people posted or their class. Click a name next to the tiles to change it." }
    end
    local members = ns.API.GroupMembers()
    for i, c in ipairs(panel.chips) do
        local m = members[i]
        if m then
            local r, guessed = RoleFor(m.name, m.class)
            c.member, c.class = m.name, m.class
            c:SetText("|cff" .. ROLE_COLOR[r] .. ROLE_LETTER[r] .. "|r" .. (guessed and "? " or " ") .. ns.ClassColored(Short(m.name), m.class))
            c:Show()
        else
            c.member = nil
            c:Hide()
        end
    end
    panel.more:SetText(#members > MAX_CHIPS and ("+" .. (#members - MAX_CHIPS) .. " more") or "")
end

-- Why the list is empty although there are posts: the text, and the one
-- button that brings them back (label, what it does, tooltip).
local function EmptyReason(why)
    local s = S()
    local function Posts(n) return n == 1 and "1 post is hidden" or (n .. " posts are hidden") end
    if why.dungeon > 0 then
        local d = TargetDungeon()
        local name = d and d[2] or "that dungeon"
        local n = why.dungeon
        local planOn = ns.RaidPlan and ns.RaidPlan() ~= nil
        return Posts(n) .. ": " .. (n == 1 and "it isn't" or "none are") .. " for " .. name
            .. (planOn and ", and only posts for your raid are shown." or ", and \"Only these\" is ticked."),
            n == 1 and "Show it" or ("Show all " .. n),
            function() S().allDungeons = true end,
            "Shows posts for every dungeon and raid, with " .. name .. " first."
                .. (planOn and "" or " Same as unticking \"Only these\".")
    end
    if why.role > 0 then
        return Posts(why.role) .. " by the role filter.", "Show all roles",
            function() S().role = "all" end, "Same as clicking All in the role filter."
    end
    if why.kind > 0 then
        local groups = (s.show or "lfg") == "lfm"
        return Posts(why.kind) .. ": you're showing only " .. (groups and "groups" or "players") .. ", and "
            .. (why.kind == 1 and "it's a " .. (groups and "player" or "group") or "they're " .. (groups and "players" or "groups")) .. ".",
            "Show players and groups", function() S().show = "both" end, "Same as clicking Both."
    end
    if why.arch > 0 then
        return Posts(why.arch) .. ": your crew archived " .. (why.arch == 1 and "that player" or "those players") .. ".",
            "Show archived", function() showArchived = true end,
            "Shows archived players again, dimmed. Same as clicking Archived."
    end
    if why.any > 0 then
        return Posts(why.any) .. " by more than one filter.", "Show everything", function()
            local st = S()
            if not (ns.RaidPlan and ns.RaidPlan()) then st.allDungeons = true end
            st.role, st.show = "all", "both"
            showArchived = true
        end, "Shows every dungeon, every role, players and groups, and archived players."
    end
    return "Every post here is one you hid with Hide. They stay hidden until you /reload or new ones come in."
end

-- all: rows from ns.HoldOrder; a false one is an empty row. skipped: how
-- many posts the short list left out because your crew already asked them.
local function DrawRows(all, why, side, skipped)
    local content = panel.content
    content:SetWidth(math.max(panel.scroll:GetWidth(), 1))
    local list = {}   -- the real posts, for the column widths
    for _, p in ipairs(all) do
        if p then list[#list + 1] = p end
    end
    local n = #list
    -- "Kel asked 4m ago" takes a column only while someone on the list was
    -- asked; otherwise the post's own words get the room.
    local asked, askedOn = {}, false
    for i = 1, side and 0 or #all do
        asked[i] = all[i] and ns.GroupAskedText and ns.GroupAskedText(all[i].name) or ""
        if asked[i] ~= "" then askedOn = true end
    end
    -- Who's in each group takes a wider column, only while one is listed.
    -- In a narrow window the raid's name makes room when every row is for
    -- the same one, and it and "asked" get shorter.
    local groupsOn, same = false, n > 0
    for i = 1, n do
        local p = list[i]
        if Grouped(p) then groupsOn = true end
        if #p.dungeons ~= 1 or p.dungeons[1] ~= list[1].dungeons[1] then same = false end
    end
    local narrow = groupsOn and panel:GetWidth() < 760
    local nameOn = not (narrow and same)
    local nameW = panel:GetWidth() >= 760 and 128 or 92   -- first and last name; cut with ... when narrow
    for i = 1, #all do
        local row = panel.rows[i]
        if not row then
            row = MakeRow(content, i)
            ns.Skin.Fonts(row, 2)
            panel.rows[i] = row
        end
        local p = all[i]
        LayoutRow(row, side)
        row.post = p and p.key or nil
        row:SetShown(p and true or false)
        if p then
        if not side and row.nameW ~= nameW then
            row.nameW = nameW
            row.name:SetWidth(nameW)
        end
        if p.fits then
            row.bg:SetVertexColor(0.2, 0.8, 0.2, 0.16)
        elseif i % 2 == 0 then
            row.bg:SetVertexColor(1, 1, 1, 0.03)
        else
            row.bg:SetVertexColor(0, 0, 0, 0)
        end
        row.name:SetText(ns.RaidNameColored(p.name))
        row.roles:SetText(Grouped(p) and GroupPills(p) or RolePills(p.shownRoles, p.shownGuess, p.kind == "lfm"))
        local d = p.dungeons[1]
        local dt = d and d[2] or p.activity or (p.kind == "lfm" and "|cff888888group|r" or "|cff888888any|r")
        if #p.dungeons > 1 then dt = dt .. " |cff888888+" .. (#p.dungeons - 1) .. "|r" end
        if p.dmatch then dt = "|cffffd100" .. dt .. "|r" end
        row.dungeon:SetText(dt)
        local inGroup = ns.API.InGroupWith(p.name)
        row.status:SetText(STATUS_TEXT[inGroup and "ingroup" or (p.status or "")]
            or ("|cff888888" .. Age(p.time) .. "|r"))
        local tag = SOURCE_TAG[p.src or ""] or ""
        local crewRecent = ns.CrewRecent and ns.CrewRecent(p.name) and true or false
        row.asked:SetText(asked[i] or "")
        if side then
            -- Name, role and age share the top line.
            row.name:SetText(ns.RaidNameColored(p.name) .. "  " .. (row.roles:GetText() or "") .. "  " .. (row.status:GetText() or ""))
        elseif row.groupsOn ~= groupsOn or row.nameOn ~= nameOn or row.narrow ~= narrow then
            row.groupsOn, row.nameOn, row.narrow = groupsOn, nameOn, narrow
            row.roles:SetWidth(groupsOn and 116 or 58)
            row.dungeon:SetWidth(narrow and 60 or 84)
            row.asked:SetWidth(narrow and 90 or 128)
            row.dungeon:SetShown(nameOn)
            row.status:SetPoint("LEFT", nameOn and row.dungeon or row.roles, "RIGHT", 4, 0)
        end
        if not side and row.askedOn ~= askedOn then
            row.askedOn = askedOn
            row.asked:SetShown(askedOn)
            row.msg:SetPoint("LEFT", askedOn and row.asked or row.status, "RIGHT", 4, 0)
        end
        if p.exp == "exp" then tag = tag .. "|cff40ff40[exp]|r " elseif p.exp == "new" then tag = tag .. "|cffffd100[new]|r " end
        row.msg:SetText(tag .. (p.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
        row.invite:SetShown(not side and p.kind == "lfg" and not inGroup)
        row.whisper:SetShown(not inGroup)
        local warned = crewConfirm[p.key] and GetTime() - crewConfirm[p.key] < 5
        row.whisper:SetText(warned and "|cffffa000Send anyway?|r" or (crewRecent and "|cffffa000Whisper|r" or "Whisper"))
        if ns.RaidArchived and ns.RaidArchived(p.name) then row.bg:SetVertexColor(0.5, 0.5, 0.5, 0.12) end
        end
    end
    for i = #all + 1, #panel.rows do
        panel.rows[i]:Hide()
        panel.rows[i].post = nil
    end
    content:SetHeight(math.max(#all * (side and SIDE_ROW_H or ROW_H), 1))
    panel.fix:Hide()
    if #all == 0 then
        local any = next(posts) ~= nil
        local text, label, run, tip
        if skipped > 0 and why.dungeon + why.role + why.kind + why.arch == 0 then
            text = "Everyone who posted was asked already or is in your group."
        elseif any then text, label, run, tip = EmptyReason(why or { dungeon = 0, role = 0, kind = 0, arch = 0, any = 0 }) end
        if label then
            panel.fix:SetText(label)
            panel.fix.run, panel.fix.tip = run, { label, tip }
            panel.fix:Show()
            content:SetHeight(120)   -- room for the text and the button, so the button can be clicked
        end
        panel.empty:SetText(any and text
            or "No group posts yet. Posts from LookingForGroup, General and Trade chat that mention LFG, LFM or a dungeon show up here (the last 20 minutes), along with LFG whispers and what your last search in the game's Group Finder found. Join the LookingForGroup channel to see the most.")
        panel.empty:Show()
    else
        panel.empty:Hide()
    end
end

function ns.CreateGroupPanel(parent)
    if not panel then Build(parent) end
    ns.Skin.Fonts(panel, 2)
    for _, t in pairs(panel.tiles) do ns.Skin.Font(t.num, 16) end
    return outer
end

function ns.RefreshGroupPanel()
    if not outer or not outer:IsShown() then return end
    if ns.GroupRaidRefresh then ns.GroupRaidRefresh() end
    if not panel:IsShown() then return end
    local planOn = ns.RaidPlan and ns.RaidPlan() ~= nil or false
    local side = panel.side and true or false   -- beside the whispers (GroupRaid.lua decides)
    Layout(planOn, side)
    local hold = panel.scroll:IsVisible() and panel.scroll:IsMouseOver() and true or false
    if panel.heldSide ~= side then panel.heldSide, panel.held = side, {} end
    if not hold then Expire() end
    local s = S()
    -- Redraws when something changed, or every 20s so ages tick.
    local sig = table.concat({ dirty, math.floor(time() / 20), tostring(s.preset), tostring(s.dungeon), tostring(planOn),
        tostring(showArchived), math.floor(GetTime() / 5), tostring(side), tostring(hold),
        tostring(s.show), tostring(s.role), tostring(s.myRole), tostring(s.allDungeons),
        math.floor(panel:GetWidth() + 0.5) }, "|")
    if sig == drawnSig then return end
    drawnSig = sig

    local p = Preset()
    panel.preset:SetText(p.name)
    if not panel.box:HasFocus() then panel.box:SetText(DungeonBoxText()) end
    panel.only:SetChecked(not s.allDungeons)
    panel.only:SetShown(not side and not planOn and TargetDungeon() ~= nil)
    panel.only.text:SetShown(not side and not planOn and TargetDungeon() ~= nil)
    local r, guessed = MyRole()
    panel.me:SetText("Me: |cff" .. ROLE_COLOR[r] .. (r == "heal" and "Heal" or (r == "tank" and "Tank" or "DPS"))
        .. "|r" .. (guessed and "?" or ""))
    for key, b in pairs(panel.showBtns) do ns.Skin.SetSelected(b, (s.show or "lfg") == key) end
    local roleKey = s.role or (planOn and "need" or "all")
    if roleKey == "need" and not planOn then roleKey = "all" end
    for key, b in pairs(panel.roleBtns) do ns.Skin.SetSelected(b, roleKey == key) end

    local comp = Composition()
    if not planOn and not side then DrawTiles(comp) end
    local list, archived, why = Visible(comp)
    local skipped = 0
    if side then
        -- Asked already, or in your group: they're not looking any more.
        local open = {}
        for _, post in ipairs(list) do
            if ns.API.InGroupWith(post.name) or (ns.GroupAskedText and ns.GroupAskedText(post.name) ~= "") then
                skipped = skipped + 1
            else
                open[#open + 1] = post
            end
        end
        list = open
        panel.sideTitle:SetText((({ lfm = "Groups looking", both = "Newest posts" })[s.show or "lfg"] or "Looking for a raid") .. " |cff888888" .. #list .. "|r")
    end
    panel.archived:SetShown(not side and archived > 0)
    panel.archived:SetText((showArchived and "Hide" or "Archived") .. " (" .. archived .. ")")
    local total = 0
    for _ in pairs(posts) do total = total + 1 end
    panel.count:SetText(#list .. " shown" .. (total > #list and (" of " .. total) or ""))
    panel.count:SetShown(not side and (archived == 0 or panel:GetWidth() >= 730))
    DrawRows(ns.HoldOrder(panel.held, list, function(post) return post.key end, hold), why, side, skipped)
end

-- Poogey Raid loads this file too: its /praid has its own "group" (the
-- crew's auto-join switch), crew and raid commands and its own start.
if not ns.POOGEY_RAID then
ns.AddCommand("group", "same as /poogey raid. Use /poogey group clear to empty Find people", function(arg)
    if (arg or ""):lower() == "clear" then
        wipe(posts)
        Changed()
        ns.Print("group list cleared.")
        return
    end
    if ns.ShowTab then ns.ShowTab("group") end
end)
end

---------------------------------------------------------------------------
-- Raid crew (Crew.lua does the work; this is Poogey Tools' side of it)
---------------------------------------------------------------------------
-- Whispers that aren't about building a group stay private: anything to
-- your own characters, your linked account, Trade customers, enchant
-- whispers, and everything while you're clocked in.
-- private: asked for your own Whispers inbox (RaidInbox.lua), which nobody
-- else reads. Being clocked in or an old customer doesn't hide a whisper
-- there: only your own characters, a customer who asked for an enchant
-- and whispers that name one do.
function ns.CrewSkip(name, text, private)
    local short = Short(name)
    if not short then return true end
    if not private and ns.GphActive and ns.GphActive() then return true end
    if ns.SyncOnline and ns.SyncOnline[short] then return true end
    if ns.db and type(ns.db.chars) == "table" then
        for _, c in pairs(ns.db.chars) do
            if type(c) == "table" and c.name == short then return true end
        end
    end
    if not private then
        -- (While clocked in, Trade makes a "new" row for every stranger who
        -- whispers, so a row by itself says nothing in private mode.)
        if ns.TradeStageOf and ns.TradeStageOf(short) then return true end
        if ns.TradeClosedRecently and ns.TradeClosedRecently(short) then return true end
        if ns.RegularTag and ns.RegularTag(short) then return true end
    end
    if ns.TradeWantsFor then
        local wants = ns.TradeWantsFor(short)
        if type(wants) == "table" and #wants > 0 then return true end
    end
    if ns.EnchantsIn and type(text) == "string" and #(ns.EnchantsIn(Plain(text)) or {}) > 0 then return true end
    return false
end

function ns.CrewChanged()
    Changed()
    if ns.RefreshGroupPanel then ns.RefreshGroupPanel() end
end

if not ns.POOGEY_RAID then
function ns.CrewHostVersion() return ns.AddonVersion() end

ns.On("PLAYER_ENTERING_WORLD", function()
    if ns.CrewStart and ns.db then ns.CrewStart() end
end)

ns.RAID_CMD = "/poogey raid"
ns.CREW_CMD = "/poogey crew"
ns.LOOT_CMD = "/poogey loot"
ns.CREW_SETTINGS_HINT = "Raid crew in Settings"
ns.AddCommand("raid", "open Raid Builder. Use /poogey raid status for the plan in chat", function(arg)
    if arg == "" then
        if ns.ShowTab then ns.ShowTab("group") end
    elseif ns.RaidCommand then
        ns.RaidCommand(arg)
    end
end)

ns.AddCommand("crew", "your raid crew: friends who see who you've whispered (add|remove <name>, share on|off, clear)", function(arg)
    if ns.CrewCommand then ns.CrewCommand(arg, "/poogey crew") end
end)
end

-- Test mode: add made-up posts ({ name, class, text, age }), or remove them all.
function ns.GroupTestPosts(list)
    if not list then
        for k in pairs(ns.testPlayers or {}) do roleOf[k], hidden[k], crewConfirm[k] = nil, nil, nil end
        for k, p in pairs(posts) do
            if p.src == "test" then posts[k] = nil end
        end
        Changed()
        return
    end
    for _, f in ipairs(list) do
        local post = Parse(f.text, f.class)
        if post then
            post.class = f.class
            post.size, post.max, post.counts = f.size, f.max, f.counts
            AddPost(post, f.name, time() - (f.age or 0), "test")
        end
    end
end

-- Fill {role} {dungeon}... in a crew wording for this player (GroupRaid.lua's chips).
function ns.GroupFillText(text, name)
    return Fill(tostring(text or ""), PostFor(name), name)
end

-- What this player posted and when, or nil (shown over an empty conversation).
function ns.GroupPostOf(name)
    local p = PostFor(name)
    if p and type(p.text) == "string" and p.text ~= "" then return p.text, p.time end
    return nil
end

-- The class token ("WARRIOR") seen on this player's post, or nil (for
-- class-coloured names on the Whispers view).
function ns.GroupClassOf(name)
    local p = PostFor(name)
    return p and p.class or nil
end

-- The wording a Whisper button uses now for "offer" or "join": the crew's
-- while a raid plan is on, otherwise the standard line.
function ns.GroupText(which)
    if which ~= "offer" and which ~= "join" then return nil end
    return Text(which)
end

-- RaidPlan supplies the class from its one pass over the group.
function ns.GroupRoleOf(name, class)
    if Key(name) == Key(UnitName("player")) then return MyRole() end
    return RoleFor(name, class)
end

-- size: 10, 20 or 40; key: a dungeon key ("bd", "hyjal", "ony").
function ns.GroupSetTarget(size, key)
    local idx = ({ [10] = 2, [20] = 3, [40] = 4 })[size]
    if idx then S().preset = idx end
    if key and DUNGEON_BY_KEY[key] then S().dungeon = key end
    Changed()
end
