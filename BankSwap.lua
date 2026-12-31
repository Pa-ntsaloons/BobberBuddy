--[[
    BobberBuddy - Moving things between your bags and the bank for an Iron Oven plan, done for you.

    "Lock plan" remembers the plan as it is now (the live plan changes as you buy and cook). Then, at the
    bank, two jobs use the same mover:
      Set up cook (index 0): after buying, put your bags in the starting position: phase 1's ingredients in
        the bags, the ingredients of later phases in the bank.
      Bank swap N > N+1 (after cooking phase N): put the finished dishes in the bank and take phase N+1's
        ingredients out.
    One stack at a time. When the bank has room for everything going in it goes in first; otherwise
    ingredients come out first to make room, and it repeats. Only the plan's own dishes and ingredients
    are ever moved (never more ingredients than the later phases need, so spare stock stays put).

    How the moves are made follows Baganator's transfers (Baganator/Transfers/FromBagsToBags.lua), which
    works on WoW Forever: pick the stack up, put it down on a chosen target slot (an empty one, or a stack
    of the same item with room), clear the cursor, then wait for the game's bag update before the next move.
    Forever's bank is the character bank tabs (Enum.BagIndex.CharacterBankTab_1..9), as in Syndicator.
    Moves stop in combat, skip locked stacks, and give up if nothing moves.
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy
local C = C_Container

local MAX_IDLE = 4          -- ticks with nothing moved before giving up

local lock                  -- { phases = { { mats = {id = n} } }, dishes = { [id] = true }, index = 1 }
local running

local function ReagentBagID()
    return Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
end

-- Your bags, the reagent bag last (it only takes crafting reagents: fish and ingredients, not dishes)
local function BagIDs()
    local ids = {}
    for bag = 0, NUM_BAG_SLOTS or 4 do ids[#ids + 1] = bag end
    local reagent = ReagentBagID()
    if reagent then ids[#ids + 1] = reagent end
    return ids
end

-- The bank's containers: on Forever and Retail the character bank tabs, on Classic the bank and its bags
local function BankIDs()
    return BB.GetBankBagIDs()
end

local function SlotCount(bag)
    return (C and C.GetContainerNumSlots and C.GetContainerNumSlots(bag)) or
        (GetContainerNumSlots and GetContainerNumSlots(bag)) or 0
end

-- itemID, count at a slot (nil when empty)
local function ItemAt(bag, slot)
    local info = C and C.GetContainerItemInfo and C.GetContainerItemInfo(bag, slot)
    if type(info) == "table" then return info.itemID, info.stackCount or 1, info.isLocked end
    if GetContainerItemInfo then
        local _, count, locked, _, _, _, _, _, _, itemID = GetContainerItemInfo(bag, slot)
        return itemID, count or 1, locked
    end
end

local function StackMax(itemID)
    local size = C_Item and C_Item.GetItemMaxStackSizeByID and C_Item.GetItemMaxStackSizeByID(itemID)
    if not size and C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
    return size or (BB.STACK_SIZES and BB.STACK_SIZES[itemID]) or 20
end

local function IsLocked(bag, slot)
    if C_Item and C_Item.IsLocked and ItemLocation then
        local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
        return C_Item.DoesItemExist(loc) and C_Item.IsLocked(loc) or false
    end
    return select(3, ItemAt(bag, slot)) and true or false
end

-- A look at both sides: the stacks, the empty slots and how many of each ingredient the bags hold
local function Survey(bagIDs, bankIDs)
    local s = { bag = {}, bank = {}, bagCount = {}, bankCount = {}, bagEmpty = {}, bankEmpty = {} }
    local function Scan(ids, stacks, empty, counts)
        for _, bag in ipairs(ids) do
            local family = 0
            if C and C.GetContainerNumFreeSlots then _, family = C.GetContainerNumFreeSlots(bag) end
            for slot = 1, SlotCount(bag) do
                local id, count = ItemAt(bag, slot)
                if id then
                    stacks[#stacks + 1] = { bag = bag, slot = slot, id = id, count = count }
                    if counts then counts[id] = (counts[id] or 0) + count end
                elseif (family or 0) == 0 or bag == ReagentBagID() then
                    empty[#empty + 1] = { bag = bag, slot = slot, reagentOnly = bag == ReagentBagID() or nil }
                end
            end
        end
    end
    Scan(bagIDs, s.bag, s.bagEmpty, s.bagCount)
    Scan(bankIDs, s.bank, s.bankEmpty, s.bankCount)
    return s
end

-- Where `count` of a stack's item can go on the other side: a stack of it with room for all of them, else
-- an empty slot, else a stack with some room (the rest stays behind)
local function TargetFor(it, count, stacks, empty)
    local max = StackMax(it.id)
    local partial
    for _, t in ipairs(stacks) do
        if t.id == it.id and t.count < max then
            if t.count + count <= max then return t end
            partial = partial or t
        end
    end
    -- An empty slot: the reagent bag first for ingredients (it keeps the ordinary bags free), and never for
    -- anything that isn't a crafting reagent
    local reagent = BB.IsCraftingReagent(it.id)
    local fallback
    for _, e in ipairs(empty) do
        if e.reagentOnly then
            if reagent then return e end
        else
            fallback = fallback or e
        end
    end
    return fallback or partial
end

-- Tracked from the game's events, as Baganator does (Forever's bank window isn't the old BankFrame)
local bankOpen = false
local function IsBankOpen()
    return bankOpen or (BankFrame and BankFrame:IsShown()) or false
end
function BB.IsBankOpen() return IsBankOpen() end

function BB:HasBankSwapLock() return lock ~= nil end
function BB:IsBankSwapDone() return lock and lock.done or false end
function BB:GetBankSwapIndex() return lock and lock.index end
function BB:GetBankSwapPhaseCount() return lock and #lock.phases or 0 end
function BB:IsBankSwapRunning() return running and true or false end

local function Say(text) print("|cFF80FF80Bobber Buddy|r: " .. text) end

local function Refresh()
    if BB.UpdateSwapButton then BB:UpdateSwapButton() end
end

-- Remember this plan's phases. index 0 = still to set up the cook.
function BB:LockBankSwapPlan(plan)
    if not (plan and plan.phases and #plan.phases >= 1) then return false end
    lock = { phases = {}, dishes = {}, index = 0, total = {}, buy = {}, maxPaid = {}, char = plan.cook, space = plan.space }
    for id, n in pairs(plan.buy or {}) do
        if n > 0 then lock.buy[id] = n end
    end
    for _, rec in ipairs(plan.dishes or {}) do
        for id, price in pairs(rec.plan.maxPaid or {}) do
            lock.maxPaid[id] = math.max(lock.maxPaid[id] or 0, price)
        end
    end
    for i, ph in ipairs(plan.phases) do
        lock.phases[i] = { mats = {} }
        for id, n in pairs(ph.mats) do
            lock.phases[i].mats[id] = n
            lock.total[id] = (lock.total[id] or 0) + n
        end
        for id in pairs(ph.dishes or {}) do lock.dishes[id] = true end
    end
    Refresh()
    return true
end

function BB:UnlockBankSwap()
    lock, running = nil, nil
    Refresh()
end

local function Finish(ok, text)
    running = nil
    if ok and lock then
        lock.index = lock.index + 1
        if lock.index >= #lock.phases then lock.done = true end
    end
    Say(text)
    Refresh()
end

local function Tick(token)
    if not running or running.token ~= token then return end
    if not IsBankOpen() then return Finish(false, "bank swap stopped: the bank isn't open.") end
    if InCombatLockdown and InCombatLockdown() then return Finish(false, "bank swap stopped: you're in combat.") end
    local goal = lock.index + 1
    local mats = lock.phases[goal].mats
    local s = Survey(BagIDs(), BankIDs())

    -- What's still to do: dishes to the bank, ingredients of later phases to the bank (what the bank doesn't
    -- already hold of them), and this phase's ingredients to the bags
    local later = {}
    for i = goal + 1, #lock.phases do
        for id, n in pairs(lock.phases[i].mats) do later[id] = (later[id] or 0) + n end
    end
    local dishes, excess, needed, needsAny = {}, {}, {}, false
    for _, it in ipairs(s.bag) do
        if lock.dishes[it.id] then dishes[#dishes + 1] = it end
    end
    for id, n in pairs(later) do
        local over = math.min((s.bagCount[id] or 0) - (mats[id] or 0), n - (s.bankCount[id] or 0))
        if over > 0 then excess[id] = over end
    end
    for id, n in pairs(mats) do
        local short = n - (s.bagCount[id] or 0)
        if short > 0 then needed[id] = short; needsAny = true end
    end
    if #dishes == 0 and not next(excess) and not needsAny then
        if lock.index == 0 then
            return Finish(true, "set up: phase 1's ingredients are in your bags, the rest is in the bank.")
        end
        return Finish(true, "bank swap done: the finished dishes are banked and phase " .. goal ..
            "'s ingredients are in your bags.")
    end

    -- Signature of the state, to tell whether the last move did anything
    local sig = #s.bankEmpty .. ":" .. #s.bagEmpty .. ":" .. #dishes
    for id, n in pairs(needed) do sig = sig .. ":" .. id .. "=" .. n end
    for id, n in pairs(excess) do sig = sig .. ":x" .. id .. "=" .. n end
    if running.sig == sig then
        running.idle = running.idle + 1
        if running.idle >= MAX_IDLE then
            return Finish(false, "bank swap stopped: nothing moved. Is something locked, or is there no room?")
        end
    else
        running.sig, running.idle = sig, 0
    end

    -- The next move on each side, if there is one
    local deposit, depositTo, depositCount
    local function TryDeposit(it, count)
        if deposit or IsLocked(it.bag, it.slot) then return end
        local target = TargetFor(it, count, s.bank, s.bankEmpty)
        if target then deposit, depositTo, depositCount = it, target, count end
    end
    for _, it in ipairs(dishes) do TryDeposit(it, it.count) end
    local left = {}
    for id, n in pairs(excess) do left[id] = n end
    local excessStacks = 0
    for _, it in ipairs(s.bag) do
        if left[it.id] and left[it.id] > 0 then
            local count = math.min(it.count, left[it.id])
            left[it.id] = left[it.id] - count
            excessStacks = excessStacks + 1
            TryDeposit(it, count)
        end
    end
    local withdraw, withdrawTo, withdrawCount
    for _, b in ipairs(s.bank) do
        if needed[b.id] and not IsLocked(b.bag, b.slot) then
            local count = math.min(b.count, needed[b.id])
            local target = TargetFor(b, count, s.bag, s.bagEmpty)
            if target then withdraw, withdrawTo, withdrawCount = b, target, count break end
        end
    end

    -- A bank with room for every dish takes them first; otherwise make room by taking ingredients out
    local roomForAll = #s.bankEmpty >= #dishes + excessStacks
    local function Move(src, count, target)
        if count < src.count and C and C.SplitContainerItem then
            C.SplitContainerItem(src.bag, src.slot, count)
        else
            C.PickupContainerItem(src.bag, src.slot)
        end
        C.PickupContainerItem(target.bag, target.slot)
        if ClearCursor then ClearCursor() end
    end
    if deposit and (roomForAll or not withdraw) then
        Move(deposit, depositCount, depositTo)
    elseif withdraw then
        Move(withdraw, withdrawCount, withdrawTo)
    elseif deposit then
        Move(deposit, depositCount, depositTo)
    else
        return Finish(false, "bank swap stopped: no room to move anything. Free a slot in your bags or the bank.")
    end

    -- Wait for the game's bag update before the next move (or a second, if it never comes)
    running.seq = (running.seq or 0) + 1
    local seq = running.seq
    running.pending = seq
    C_Timer.After(1, function()
        if running and running.token == token and running.pending == seq then
            running.pending = nil
            Tick(token)
        end
    end)
end

-- Do the swap into the next phase of the locked plan
function BB:RunBankSwap()
    if not lock or lock.done then return end
    if running then return end
    if not IsBankOpen() then Say("open the bank first.") return end
    if InCombatLockdown and InCombatLockdown() then Say("not in combat.") return end
    running = { token = {}, idle = 0 }
    Say(lock.index == 0 and "setting up the cook..." or ("bank swap, phase " .. lock.index .. " to " .. (lock.index + 1) .. "..."))
    Refresh()
    Tick(running.token)
end

-- The button's Bank swap is only usable with the bank open
local events = CreateFrame("Frame")
events:RegisterEvent("BANKFRAME_OPENED")
events:RegisterEvent("BANKFRAME_CLOSED")
events:RegisterEvent("BAG_UPDATE_DELAYED")
events:SetScript("OnEvent", function(_, event)
    if event == "BAG_UPDATE_DELAYED" then
        if lock then C_Timer.After(0, Refresh) end
        -- The last move has landed: do the next one
        if running and running.pending then
            local token = running.token
            running.pending = nil
            C_Timer.After(0.05, function() Tick(token) end)
        end
        return
    end
    bankOpen = event == "BANKFRAME_OPENED"
    if event == "BANKFRAME_CLOSED" then running = nil end
    C_Timer.After(0, Refresh)
end)


---------------------------------------------------------------------------
-- An Auctionator shopping list of the fish still to buy (the way Mastercraft and SkillUp fill theirs)
---------------------------------------------------------------------------
local LIST_NAME, CALLER = "Bobber Buddy Oven", "BobberBuddy"

local function AuctionatorAPI()
    local ok, api = pcall(function() return Auctionator and Auctionator.API and Auctionator.API.v1 end)
    return ok and type(api) == "table" and type(api.CreateShoppingList) == "function" and
        type(api.ConvertToSearchString) == "function" and api or nil
end

function BB:HasAuctionatorList() return AuctionatorAPI() ~= nil end

-- Puts the locked plan's fish still to buy (what the plan needs less what you hold, bags and bank) in the
-- Auctionator list "Bobber Buddy Oven", each with its quantity and the most the plan pays for one. Creating the
-- list replaces one of the same name, and starts searching if the auction house is open.
function BB:BuildShoppingList()
    local api = AuctionatorAPI()
    if not api then Say("Auctionator isn't installed.") return end
    if not lock then Say("lock the plan first.") return end
    local GetCount = (C_Item and C_Item.GetItemCount) or GetItemCount
    local searches, pending, ids = {}, false, {}
    for id in pairs(lock.buy) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local want = (lock.total[id] or lock.buy[id]) - (GetCount and GetCount(id, true) or 0)
        want = math.min(want, lock.buy[id])
        if want > 0 then
            local name = BB.compat.GetItemInfo(id)
            if not name then
                pending = true
                if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
            else
                local ok, text = pcall(api.ConvertToSearchString, CALLER, {
                    searchString = name, isExact = true, quantity = want,
                    maxPrice = lock.maxPaid[id] and lock.maxPaid[id] > 0 and math.ceil(lock.maxPaid[id]) or nil,
                })
                searches[#searches + 1] = ok and type(text) == "string" and text or ('"' .. name .. '"')
            end
        end
    end
    if pending then Say("some item names are still loading: click again in a moment.") return end
    if #searches == 0 then Say("nothing left to buy: you already hold what the plan needs.") return end
    if pcall(api.CreateShoppingList, CALLER, LIST_NAME, searches) then
        Say("Auctionator: " .. #searches .. (#searches == 1 and " fish" or " fish") .. ' in the shopping list "' ..
            LIST_NAME .. '" - search it in Auctionator\'s Shopping tab at the auction house.')
    else
        Say("Auctionator wouldn't make the shopping list.")
    end
end

-- How stocked the bags (or bags + bank) are for the locked plan, in slots: the slots the plan's ingredients
-- fill now against the slots they need in all. One slot is kept open, so with that or less left and the plan
-- still not stocked, the shopping has run out of room: move things and rescan.
function BB:GetShoppingProgress()
    if not (lock and lock.char and BB.StackSizeOf) then return nil end
    local need, have = 0, 0
    for id, n in pairs(lock.total) do
        local stack = BB.StackSizeOf(id)
        local held = BB.HeldCountFor(lock.char, id, lock.space) or 0
        need = need + math.ceil(n / stack)
        have = have + math.ceil(math.min(n, held) / stack)
    end
    local free = BB.FreeSlotsFor(lock.char, lock.space)
    if not free then return nil end
    free = free + (BB.ReagentFreeFor(lock.char) or 0)
    return { have = have, need = need, free = free, ready = have >= need, full = have < need and free <= 1 }
end
