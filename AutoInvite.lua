-- PoogeyTools: auto-invite from chat posts
-- Invites someone the moment they post that they want an enchant you know.
-- The owner asked for this (Dec 2026), off until it's switched on
-- (trade.autoInvitePosts). It never whispers anyone.
--   * ns.BuyerAsk decides. Much stricter than the Board's word lists, and
--     not made from them: whatever is unclear gets no invite, only its
--     place on the Board. The word lists below are the criteria agreed with
--     the owner: ask before loosening them.
--   * ns.AutoInvitePost sends the invite, from Trade.lua's OnPublic.

local _, ns = ...
local api = ns.API

---------------------------------------------------------------------------
-- The criteria. Phrases are whole words, lowercase, without punctuation.
---------------------------------------------------------------------------
local function Phrases(str)
    local list = {}
    for p in str:gmatch("[^,]+") do list[#list + 1] = " " .. strtrim((p:gsub("%s+", " "))) .. " " end
    return list
end

-- 1. They're really asking.
local ASK = Phrases([[lf, lfe, wtb, iso, looking for, looking to buy, looking to get, want to buy, buying,
    in need of, need, needing, can anyone, can any1, can anybody, can someone, can some1, can somebody,
    could anyone, could someone, who can, any enchanter, any enchanters, any chanter, any chanters,
    anyone able to, anyone who can, anyone that can, someone who can, someone that can, someone to,
    anyone selling, any1 selling, anybody selling, someone selling, who is selling, whos selling]])

-- 2. Asking for an enchanter or enchants without naming one: one of these,
-- at most this many words after the asking phrase.
local NOUN = {}
for w in ("enchanter enchanters chanter chanters enchant enchants ench enchs chant chants enchantment enchantments enchanting"):gmatch("%a+") do
    NOUN[w] = true
end
local NEAR = 4

-- 3. What rules a post out, with the reason shown on the Board.
local NOT = {
    { "looks like an advert", Phrases([[lfw, lf work, lf customers, lf buyers, lf people, lf ppl, lf anyone, wts,
        your mats, ur mats, your own mats, yourmats, urmats, tips appreciated, tip appreciated, tips welcome, tips are,
        tips accepted, for tips, tips only, free enchants, free enchanting, free chants, for free, enchanter here, enchanter lf,
        enchanter available, enchanter for hire, enchanter at, enchanter in org with, offering, i can do, i can enchant, can do all,
        all enchants, pst for, whisper me for, whisper for, hmu for, msg me for, pm me for, open for business,
        at your service, need any, need mats, need customers, need buyers, need work, need to sell,
        anyone need, anyone needs, anyone needing, any1 need, any1 needs, any one need, anybody need, anybody needs, someone need,
        everyone need, who need, who needs, you need, u need, yall need, ya need, you needing,
        anyone want, anyone wants, who wants, you want, anyone looking for, anyone lf, you looking for, you are looking for,
        youre looking for, u looking for, ur looking for]]) },
    { "looks like a group or guild post", Phrases([[lfm, lfg, lf more, lf group, need more, more for, guild, guilds, guildies, recruit,
        recruiting, recruitment, raid, raids, raiding, raiders, tank, tanks, healer, healers, heals, dps, boost, boosts,
        boosting, carry, dungeon, dungeons, quest, quests, elite, summon, summons, port, portal, portals, runs, spot, spots,
        strat, stratholme, scholo, scholomance, ubrs, lbrs, brd, brs, dm, dme, dmw, dmn, dire maul, mc, molten core, bwl, ony,
        onyxia, zg, aq, hyjal, mara, zf, ulda, sm, rfd, rfk, gnomer, sfk, bfd, wsg, ab, av, bg, bgs, premade]]) },
    { "wants an item, mats or another service", Phrases([[formula, formulas, formulae, recipe, recipes, pattern, patterns, plans, schematic,
        dust, dusts, essence, essences, shard, shards, orb, orbs, materials, core, cores, ore, bar, bars, leather, enchanted, plate,
        rod, rods, wand, wands, oil, oils, scroll, scrolls, potion, potions, elixir, elixirs, flask, flasks, war axe,
        de, disenchant, disenchants, disenchanter, disenchanting, disenchanted, dis enchant, craft, crafted, crafter, crafting,
        blacksmith, bs, tailor, leatherworker, lw, alchemist, alch, engineer, jewelcrafter, strike, aura, scarlet, argent,
        trainer, teach, learn, leveling, levelling, power level, skill up, skill ups, need to level, to level, skillup, skillups]]) },
    { "doesn't need it any more", Phrases([[nvm, nevermind, never mind, found, found one, got it, all set, no longer, dont need, do not need,
        not looking]]) },
    { "a question, not an order", Phrases([[do i need, what do, which enchant, what enchant, where can, where do, where is,
        price check, worth it, think, should i, thoughts]]) },
}

-- "Selling" is an advert, except in "anyone selling fiery?".
local BUYER_SELLING = Phrases([[anyone selling, any1 selling, anybody selling, someone selling, who is selling, whos selling]])

-- "Who can do crusader?" asks; any other "can do" offers.
local CAN_DO = { who = true, that = true, anyone = true, any1 = true, anybody = true, someone = true, some1 = true, somebody = true }

-- "Mats" is fine beside these ("have the mats", "mats ready"); otherwise
-- they may be after the mats ("wtb crusader mats").
local MATS_AFTER, MATS_BEFORE = {}, {}
for w in ("my have got the own all with w has both having mine these those bring bringing brought provide providing supply"):gmatch("%a+") do
    MATS_AFTER[w] = true
end
for w in ("ready provided in on and plus included supplied here tip"):gmatch("%a+") do MATS_BEFORE[w] = true end

local function HasAny(text, list)
    for _, p in ipairs(list) do
        if text:find(p, 1, true) then return p end
    end
end

-- Links and colours out of a raw chat line. Item links go completely (an
-- item called "Crusader..." isn't the enchant); enchant links keep their
-- name. Returns the text, whether an item was linked, whether a profession,
-- and the names of the linked items as words.
local function Clean(raw)
    local item, prof, items = false, false, " "
    local text = raw:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", "")
    text = text:gsub("|H([^:|]+)[^|]*|h(.-)|h", function(kind, label)
        if kind == "trade" then prof = true end
        if kind == "item" then
            item = true
            local l = label:lower()
            if not (l:find("formula", 1, true) or l:find("recipe", 1, true)) then
                items = items .. l:gsub("['`]", ""):gsub("[^%w]+", " ") .. " "
                return " "
            end
        end
        return label
    end)
    text = text:gsub("|[hr]", ""):lower()
    -- "[Enchanting]" on its own is a profession link however it was sent.
    if text:find("[enchanting]", 1, true) then prof = true end
    return text, item, prof, items
end

-- "Need enchants? Whisper me": an offer, unless they also say it's for them.
local OWN = Phrases([[anyone, any1, someone, pls, plz, please, my mats, have mats, got mats, i need, lf, wtb, will tip]])
local function Offer(text, words)
    local first = strtrim(text)
    if not (first:find("^need%f[%W]") or first:find("^needing%f[%W]") or first:find("^looking for%f[%W]")) then return false end
    return first:match("^[^%?%.!,]+(%p)") == "?" and not HasAny(words, OWN)
end

-- An enchanter or enchants, right after an asking phrase.
local function PlainAsk(words)
    for _, p in ipairs(ASK) do
        local from = 1
        while true do
            local a, b = words:find(p, from, true)
            if not a then break end
            -- "Any enchanter" says it by itself.
            for w in p:gmatch("%S+") do if NOUN[w] then return true end end
            local n = 0
            for w in words:sub(b):gmatch("%S+") do
                n = n + 1
                if n > NEAR then break end
                if NOUN[w] then return true end
            end
            from = b
        end
    end
    return false
end

-- "WTB agility gloves", "need healing bracers": gear, or an enchant for it?
-- With a piece of gear named, something else has to say it's an enchant.
local GEAR = Phrases([[glove, gloves, hands, bracer, bracers, wrist, wrists, boot, boots, chest, cloak, cape, back, shield,
    neck, necklace, amulet, weapon, wep, 2h, 1h, staff, sword, mace, axe, dagger, offhand, ring, rings,
    trinket, belt, waist, helm, helmet, head, legs, leggings, pants, shoulder, shoulders, robe, robes, tunic, gear, item, items]])
local SURE = Phrases([[to, on, mats, crusader, crus, fiery, lifesteal, lifestealing, icy, unholy, minor speed, run speed]])
-- No Enchanting recipe goes on these slots: helm, leg and shoulder enchants
-- come from items (arcanums, librams). The slots recipes do cover: weapon,
-- shield, bracer, gloves, boots, chest, cloak and necklace. Any mention means
-- no invite, even beside an enchant you do have.
local NO_ENCHANT = Phrases([[helm, helms, helmet, helmets, head, hat, hood, headpiece, leg, legs, legging, leggings, pant, pants, trousers,
    shoulder, shoulders, sholder, sholders, shoulderpad, shoulderpads, pauldron, pauldrons,
    spaulder, spaulders, belt, belts, waist, ring, rings,
    trinket, trinkets, arcanum, arcanums, libram, librams]])
-- "I can head to org" isn't a helm.
local GOING = { can = true, could = true, will = true, ill = true, gonna = true, ["then"] = true }
local function WrongSlot(words, items)
    local said = words:gsub("(%S+) head ", function(w) if GOING[w] then return w .. " " end end)
    -- A linked helm counts too ("LF enchanter for [Lionheart Helm]").
    return HasAny(said, NO_ENCHANT) ~= nil or HasAny(items, NO_ENCHANT) ~= nil
end
local ROBE = Phrases([[robe, robes]])
local STAT = {}
for w in ("agi agility str strength stam stamina sta int intellect spi spirit stats stat all sp spell healing heal speed hp health mana def defense armor resist damage dmg skinning herb mining fishing"):gmatch("%a+") do
    STAT[w] = true
end
local function MaybeGear(text, words)
    if HasAny(words, ROBE) and not text:find("[enchant", 1, true) then return true end
    if not HasAny(words, GEAR) or HasAny(words, SURE) or text:find("[enchant", 1, true) then return false end
    for w in words:gmatch("%d+ ?(%a+)") do if STAT[w] then return false end end   -- "+9 str bracers"
    for w in words:gmatch("%S+") do if NOUN[w] or w == "enchanting" then return false end end
    return true
end

local RIDING = Phrases([[glove, gloves, hands, enchant, ench, enchanter, chant]])

-- The one-hand spell power and healing power enchants are rare and dear. The
-- owner doesn't have them and wants nobody invited who asks for one, not even
-- beside an enchant he does have. Learning them lifts this by itself.
local RARE = { ["Enchant Weapon - Spell Power"] = true, ["Enchant Weapon - Healing Power"] = true }
local CASTER = Phrases([[sp, spell, spells, spellpower, spellpwr, spellpow, spelldamage, spelldam, spelldmg, heal, healing, healpower, healingpower]])
-- A correction of yours (EnchantFix.lua) that says "that isn't spell power"
-- only counts here when their words name another slot ("sp to bracer").
local OTHER_SLOT = Phrases([[bracer, bracers, wrist, wrists, neck, necklace, amulet, 2h, 2 h, two hand, two handed, 2 hand, 2 handed, staff,
    glove, gloves, hands, boot, boots, chest, cloak, cape, back, shield, offhand, off hand]])
local function StillRare(dropped)
    for name, part in pairs(dropped) do
        if RARE[name] and ns.EnchantKnown and ns.EnchantKnown(name) == false
            and not HasAny(" " .. tostring(part):gsub("[^%w]+", " ") .. " ", OTHER_SLOT) then return true end
    end
    return false
end
local function LacksRare()
    for name in pairs(RARE) do
        if ns.EnchantKnown and ns.EnchantKnown(name) == false then return true end
    end
    return false
end
-- Does this bit of a message ask for spell or healing power, and does it say
-- what for?
local function CasterPart(part)
    local said = " " .. tostring(part):gsub("[^%w]+", " "):gsub("(%d)(%a)", "%1 %2") .. " "
    if not HasAny(said, CASTER) then return false, false end
    return true, HasAny(said, OTHER_SLOT) or said:find(" 2 h ", 1, true) ~= nil
end
-- "LF 30sp enchant" reads as nothing by itself. Corrected to one you have, it
-- could still be the weapon one for the next person who writes it.
local function FixedCaster(fixed)
    for _, part in pairs(fixed) do
        local caster, slot = CasterPart(part)
        if caster and not slot then return LacksRare() end
    end
    return false
end
-- "LF crusader and 30sp enchant": the spell power has no slot, so it's most
-- likely the weapon one. Every spell or healing ask in the message has to be
-- read as an enchant for something else ("enchant bracers, healing power"),
-- or there's no invite. Lifted once you know both one-hand enchants.
local function LooseCaster(text, wants)
    local loose, slotted, have, school = 0, 0, 0, 0
    local function Count(part)
        local caster, slot = CasterPart(part)
        if caster and slot then slotted = slotted + 1 elseif caster then loose = loose + 1 end
    end
    local s = text:gsub("[%.!%?]+%s", ","):gsub(" and ", ","):gsub(" also ", ","):gsub(" plus ", ","):gsub("%+%s", ",")
    for part in s:gmatch("[^,;&|]+") do
        -- "bracer sp/healing" is one ask, "crusader/30sp" is two.
        local together = true
        for bit in part:gmatch("[^/]+") do if not CasterPart(bit) then together = false end end
        if together then Count(part) else for bit in part:gmatch("[^/]+") do Count(bit) end end
    end
    if loose + slotted == 0 then return false end
    for _, w in ipairs(wants) do
        if not RARE[w] and (w:find("Spell ?[Pp]ower") or w:find("Healing", 1, true)) then have = have + 1
        elseif w:find(" Power", 1, true) then school = school + 1 end   -- "shadow spell power gloves"
    end
    return (slotted > have + school or (loose > 0 and (slotted > 0 or loose > have))) and LacksRare()
end

-- The owner sells in Orgrimmar: a post that names only Undercity or Thunder
-- Bluff gets no invite; "org or uc" does, "uc, not org" doesn't.
local OTHER_CITY = Phrases([[uc, undercity, under city, tb, thunder bluff, thunderbluff]])
local ORG = Phrases([[org, orgrimmar, orgrimar, orgri, ogri, og]])
local NOT_ORG = Phrases([[not org, not orgrimmar, not og, not in org, not in orgrimmar, not in og, no org, instead of org,
    cant get to org, cant come to org, cant make it to org, cant go to org]])
local function OnlyOtherCity(words)
    return HasAny(words, OTHER_CITY) and (not HasAny(words, ORG) or HasAny(words, NOT_ORG))
end

-- Is this someone who wants an enchant from you? `raw` is the chat line as
-- it came. Returns true, or false and the reason in a few words.
function ns.BuyerAsk(raw)
    if type(raw) ~= "string" or api.IsSecret(raw) then return false, "can't be read" end
    local text, item, prof, items = Clean(raw)
    local words = " " .. text:gsub("['`]", ""):gsub("[^%w\128-\255]+", " ") .. " "
    words = words:gsub("%s+", " "):gsub(" dm me ", " ")   -- not Dire Maul

    if prof then return false, "looks like an advert" end
    if words:find(" lf%d+m? ") or words:find(" lf %d+ more ") or words:find(" need %d+ more ") then
        return false, "looks like a group or guild post"
    end
    for _, n in ipairs(NOT) do
        if HasAny(words, n[2]) then return false, n[1] end
    end
    if words:find(" selling ", 1, true) and not HasAny(words, BUYER_SELLING) then return false, "looks like an advert" end
    for before in words:gmatch("(%S+) can do ") do
        if not CAN_DO[before] then return false, "looks like an advert" end
    end
    if Offer(text, words) then return false, "looks like an advert" end
    for before, after in words:gmatch("(%S*) mats%f[%s] ?(%S*)") do
        if not MATS_AFTER[before] and not MATS_BEFORE[after] then return false, "wants an item, mats or another service" end
    end
    if item and HasAny(words, { " wtb ", " buying " }) then return false, "wants an item, mats or another service" end

    if not HasAny(words, ASK) then return false, "isn't clearly asking for an enchant" end
    if OnlyOtherCity(words) then return false, "wants it in Undercity or Thunder Bluff" end
    if WrongSlot(words, items) then return false, "names a slot enchanters can't do" end

    local wants, dropped, fixed = {}, {}, {}
    if ns.EnchantsIn then wants, dropped, fixed = ns.EnchantsIn(text) end
    local unread, known, rare = false, false, StillRare(dropped) or FixedCaster(fixed) or LooseCaster(text, wants)
    for _, w in ipairs(wants) do
        local k = ns.EnchantKnown and ns.EnchantKnown(w)
        -- "Need 100g for riding" isn't about the gloves.
        local riding = w:find("Riding", 1, true) and not HasAny(words, RIDING) and not text:find("[enchant", 1, true)
        if k == false and RARE[w] then rare = true end
        if k == nil then unread = true elseif k and not riding then known = true end
    end
    if rare then return false, "wants an enchant you don't have" end
    if known then
        if MaybeGear(text, words) then return false, "could be after an item, not an enchant" end
        return true
    end
    if unread then return false, "open your Enchanting window once, so I know what you can do" end
    if #wants > 0 then return false, "wants an enchant you don't have" end
    if not PlainAsk(words) then return false, "isn't clearly asking for an enchant" end
    -- "LF healing enchant", "LF 30sp enchant": no slot, so most likely the weapon one.
    if (HasAny(words, CASTER) or words:find(" %d+sp ")) and LacksRare() then return false, "wants an enchant you don't have" end
    -- Nothing named: only for someone who can enchant.
    if not next(type(ns.CurrentChar().enchants) == "table" and ns.CurrentChar().enchants or {}) then
        return false, "open your Enchanting window once, so I know what you can do"
    end
    return true
end

---------------------------------------------------------------------------
-- The invite
---------------------------------------------------------------------------
local GAP = 30 * 60        -- one invite per person in this many seconds
local WAIT = 60            -- an invite counts as unanswered this long
local fullName = {}        -- the same key -> their name as the game had it
local skip = {}            -- squashed name -> true: declined, or you took them off the Board (this session)

-- squashed name -> time() of your last invite, however it was sent. Saved, so a
-- /reload doesn't invite anyone again; older than half an hour is dropped.
local function Invited()
    local s = ns.TradeSettings()
    if type(s.invitedAt) ~= "table" then s.invitedAt = {} end
    local now = time()
    for key, at in pairs(s.invitedAt) do
        if type(at) ~= "number" or now - at >= GAP or at > now + 60 then s.invitedAt[key] = nil end
    end
    return s.invitedAt
end

-- "Bob-Smith", "Bob Smith" and "bobsmith" are one person.
local function Squash(name) return (name:gsub("[%s%-]", ""):lower()) end

function ns.AutoInvitePostsOn()
    return ns.db ~= nil and ns.TradeSettings().autoInvitePosts == true
end
-- When you last invited them, if that's within the last half hour.
function ns.AutoInvitedAt(name)
    return type(name) == "string" and ns.db and Invited()[Squash(name)] or nil
end
-- You took their post off the Board, or blocked them: leave them alone.
function ns.AutoInviteSkip(name)
    if type(name) == "string" then skip[Squash(name)] = true end
end
function ns.AutoInviteUnskip(name)
    if type(name) == "string" then skip[Squash(name)] = nil end
end

-- Invites that could still be accepted: together with your group they never
-- go over the five of a party.
local function Waiting()
    local n, now = 0, time()
    for key, at in pairs(Invited()) do
        if now - at < WAIT and not skip[key] and not api.InGroupWith(fullName[key] or key) then n = n + 1 end
    end
    return n
end

-- Called from Trade.lua as a buyer's post reaches the Board: post.ask and
-- post.askWhy (for the row's tooltip), then the invite when it's switched on.
-- sender: the full name from the chat event.
function ns.AutoInvitePost(post, sender)
    local s = ns.TradeSettings()
    post.ask, post.askWhy = ns.BuyerAsk(post.text)
    if not post.ask or s.autoInvitePosts ~= true then return end
    if not (ns.TradeWorking and ns.TradeWorking()) then return end
    if (ns.GphPaused and ns.GphPaused()) or (ns.GphAutoOff and ns.GphAutoOff()) then return end
    if select(3, ns.TradeAutoState()) then return end        -- the game blocked one this session
    local key = Squash(sender)
    if skip[key] or skip[Squash(post.name)] or ns.AutoInvitedAt(sender) then return end
    if ns.TradeIsOwnChar(post.name) or ns.TradeIsOwnChar((post.name:match("^[^%s%-]+"))) or ns.TradeJustDone(post.name) then return end
    if api.InInstance() or api.InRaid() then return end      -- never a stranger into a raid or dungeon
    if api.InGroupWith(post.name) or api.InGroupWith(sender) or not api.CanInvite() then return end
    if #api.GroupMembers() + Waiting() >= 4 then return end   -- no free spot left for them
    Invited()[key], fullName[key] = time(), sender
    if api.Invite(sender) then
        ns.Print("sent " .. post.name .. " an invite (" .. tostring(post.channel) .. ": \"" .. post.text .. "\").")
    end
end

-- Your other invites count for the half hour too. A post-hook: the game's
-- own invite is untouched.
local function OnInvite(who)
    if type(who) ~= "string" or api.IsSecret(who) or not ns.db then return end
    local key = Squash(who)
    Invited()[key], fullName[key] = time(), who
end
if hooksecurefunc then
    if InviteUnit then pcall(hooksecurefunc, "InviteUnit", ns.Safe(OnInvite)) end
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        pcall(hooksecurefunc, C_PartyInfo, "InviteUnit", ns.Safe(OnInvite))
    end
end

-- "Bob declines your group invitation.": not again this session.
ns.On("CHAT_MSG_SYSTEM", function(_, msg)
    local fmt = ERR_DECLINE_GROUP_S
    if type(msg) ~= "string" or api.IsSecret(msg) or type(fmt) ~= "string" then return end
    local a, b = fmt:find("%s", 1, true)
    if not a then return end
    local head, tail = fmt:sub(1, a - 1), fmt:sub(b + 1)
    if #msg <= #head + #tail or msg:sub(1, #head) ~= head or msg:sub(-#tail) ~= tail then return end
    local who = msg:sub(#head + 1, #msg - #tail)
    skip[Squash(who)] = true
    -- Only a first name: whoever you invited lately with that first name.
    if not who:find("[%s%-]") then
        for key in pairs(Invited()) do
            local first = (fullName[key] or ""):match("^[^%s%-]+")
            if first and first:lower() == who:lower() then skip[key] = true end
        end
    end
end)
