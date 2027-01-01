-- PoogeyTools: Carrot on a Stick
-- Puts the Carrot on a Stick in your bottom trinket slot while you ride, and
-- your own trinket back when you get off. Only with the carrot in your bags,
-- and never in combat (the game doesn't allow it): if a fight starts while
-- the carrot is on, your trinket comes back when the fight ends.
--
-- Saved per character: c.carrotSwap = { id = the trinket it replaced, 0 for
-- an empty slot }, from just before the carrot goes on until the trinket is
-- back, so a /reload or logout in between loses nothing. Not synced.
-- The switch is settings.carrot (nil = on). It only stops new swaps: a
-- trinket that's waiting always goes back.

local ADDON_NAME, ns = ...
local api = ns.API

local CARROT = 11122
local TOP, SLOT = 13, 14     -- the trinket slots; the carrot goes in the bottom one
local IN_FLIGHT = 3          -- seconds a swap gets to show up
local LATE = 15              -- a slow server may still do a swap this long after
local MAX_TRIES = 5          -- swaps tried in a row before waiting for something to change

local ready = false          -- gear and bags can be trusted (a few seconds after loading)
local loads = 0              -- loading screens seen
local stopped = false        -- the game blocked a swap: none until /reload
local waiting = false        -- a look is already planned
local wasRiding = false
local done = false           -- the carrot was on during this ride: leave the slot alone now
local tries = 0
local swap                   -- a swap under way: { want = item id or 0, till = GetTime() }
local askedAt = -100         -- when the last swap was asked for
local askedFor               -- and for what
local saidMissing, saidFailed, saidFull = false, false, false
local Check

local function On()
    return ns.db.settings.carrot ~= false
end

local function Later()
    if waiting then return end
    waiting = true
    C_Timer.After(1, ns.Safe(function()
        waiting = false
        Check()
    end))
end

-- Is the item in your bags? Second result: it's locked (being moved).
local function InBags(id)
    for bag = 0, 4 do
        for slot = 1, api.BagSlots(bag) do
            local it = api.BagItem(bag, slot)
            if it and it.id == id then return true, it.locked end
        end
    end
    return false
end

-- An empty spot in a normal bag, or nil.
local function FreeSpot()
    for bag = 0, 4 do
        local free, family = api.BagFreeSlots(bag)
        if free and free > 0 and (family or 0) == 0 then
            for slot = 1, api.BagSlots(bag) do
                if api.BagSlotEmpty(bag, slot) then return bag, slot end
            end
        end
    end
end

-- Asks the game for the swap. want = 0 takes the trinket off into a bag.
local function Swap(want, bag, slot)
    tries = tries + 1
    askedAt, askedFor = GetTime(), want
    swap = { want = want, till = askedAt + IN_FLIGHT }
    if want == 0 then api.TakeOff(SLOT, bag, slot) else api.EquipItem(want, SLOT) end
    Later()
end

local function MountUp(c, worn)
    if worn == CARROT or api.WornItemID(TOP) == CARROT then
        done = true
        if type(c.carrotSwap) == "table" and not ns.db.settings.carrotTold then
            ns.db.settings.carrotTold = true
            ns.Print("put on your Carrot on a Stick for the ride. Your own trinket goes back when you get off. "
                .. "To turn this off: Settings > Automatic.")
        end
        return
    end
    if done or tries >= MAX_TRIES then return end
    if not worn and not api.WornSlotEmpty(SLOT) then return Later() end
    local there, locked = InBags(CARROT)
    if not there then return end
    if locked or api.HandsBusy() then return Later() end
    c.carrotSwap = { id = worn or 0 }   -- before the swap, so it can't be lost
    Swap(CARROT)
end

local function GetOff(c, rec, worn)
    if worn ~= CARROT then
        -- The carrot may still be on its way: keep the record until it can't be.
        if askedFor == CARROT and GetTime() - askedAt < LATE then return Later() end
        -- Your trinket is back, or you changed the slot yourself.
        if worn or (api.WornSlotEmpty(SLOT) and InBags(CARROT)) then c.carrotSwap = nil end
        return
    end
    if tries >= MAX_TRIES then
        if not saidFailed then
            saidFailed = true
            ns.Print("couldn't take your Carrot on a Stick off. Put your own trinket back on yourself.")
        end
        return
    end
    if api.HandsBusy() then return Later() end
    local id = tonumber(rec.id) or 0
    if id > 0 then
        local there, locked = InBags(id)
        if locked then return Later() end
        if there then return Swap(id) end
        -- Not in the bags: in the other trinket slot (then the carrot just
        -- comes off), or in the bank or sold.
        if api.WornItemID(TOP) ~= id then
            if not saidMissing then
                saidMissing = true
                ns.Print("your " .. (api.ItemDetails(id).name or "own trinket") .. " isn't in your bags, so the Carrot on a Stick stays on. "
                    .. "Put it back in your bags, or put on another trinket yourself.")
            end
            return
        end
    end
    local bag, slot = FreeSpot()
    if bag then return Swap(0, bag, slot) end
    if not saidFull then   -- a bag change looks again
        saidFull = true
        ns.Print("your bags are full, so the Carrot on a Stick stays on until there's a free spot.")
    end
end

-- One look at how things are, and at most one swap. Safe to call any time.
function Check()
    if not ready or stopped or not ns.db then return end
    if api.InCombat() then return end   -- the end of the fight looks again
    local c = ns.CurrentChar()
    local rec = type(c.carrotSwap) == "table" and c.carrotSwap or nil
    local riding = On() and api.Riding()
    if riding ~= wasRiding then
        wasRiding, done, tries = riding, false, 0
    end
    if not riding and not rec then return end

    local worn = api.WornItemID(SLOT)
    if swap then
        -- Wait for the last swap to land before judging the slot.
        local landed = worn == swap.want or (swap.want == 0 and not worn and api.WornSlotEmpty(SLOT))
        if not landed and GetTime() < swap.till then return Later() end
        swap = nil
    end
    if api.DeadOrGhost() then return end   -- coming back to life looks again
    if riding then MountUp(c, worn) else GetOff(c, rec, worn) end
end

-- Something changed that could make a swap work now.
local function Fresh()
    tries = 0
    Check()
end

-- The game can answer "mounted?" or "dead?" a moment late, so look twice.
local function LookTwice()
    C_Timer.After(0.2, ns.Safe(Fresh))
    C_Timer.After(1, ns.Safe(Check))
end
ns.On("PLAYER_MOUNT_DISPLAY_CHANGED", LookTwice)
ns.On("PLAYER_CONTROL_GAINED", LookTwice)   -- off a flight path
ns.On("PLAYER_REGEN_ENABLED", function() C_Timer.After(0.2, ns.Safe(Fresh)) end)
ns.On("PLAYER_ALIVE", LookTwice)
ns.On("PLAYER_UNGHOST", LookTwice)
ns.On("PLAYER_EQUIPMENT_CHANGED", function(_, slot)
    if slot == TOP or slot == SLOT then Check() end
end)
ns.On("BAG_UPDATE_DELAYED", function() Check() end)   -- a trinket back from the bank, or room in the bags

ns.On("PLAYER_ENTERING_WORLD", function()
    ready = false
    loads = loads + 1
    local this = loads
    C_Timer.After(4, ns.Safe(function()
        if this ~= loads then return end
        ready = true
        Fresh()
    end))
end)

local function Blocked(_, addon)
    if addon ~= ADDON_NAME or stopped or GetTime() - askedAt > 1 then return end
    stopped = true
    ns.Print("the game blocked swapping your Carrot on a Stick, so that's off until you /reload. Check your trinkets.")
end
ns.On("ADDON_ACTION_BLOCKED", Blocked)
ns.On("ADDON_ACTION_FORBIDDEN", Blocked)

-- Settings.lua: the switch was clicked.
function ns.CarrotChanged()
    Fresh()
end

-- Disenchant.lua: true for a trinket that's only in the bags because of this
-- (the carrot itself, or the one it replaced).
function ns.CarrotKeeps(id)
    if id == CARROT then return On() end
    local rec = ns.CurrentChar().carrotSwap
    return type(rec) == "table" and rec.id == id
end
