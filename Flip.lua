--[[
    BobberBuddy - Flip Module
    Cooking flips: buy the fish (and anything else a dish needs) on the auction house, cook it,
    and sell the dish. For every fish recipe you or your alts know (from Altoholic's DataStore),
    what one cook earns at today's prices, best first. Below them, fish recipes nobody knows yet
    that would pay.

    How many to buy: the auction house's own search lists every price and how many are up at it.
    Those lists are saved when you (or another addon) search an item, or for every flip at once
    with Check quantities. From them: the most a fish can cost before a cook stops paying, and how
    many cooks the listings under that price allow.

    Two modes. Fire: recipes that need no oven, best flip first. Iron Oven: for each cook, a plan
    for one oven's 15 minutes - the fish already in their bags first (each counted at what it would
    earn without an oven: sold raw or cooked on a fire), then fish bought from what's listed. It's
    only worth it if, after the oven and the vendor ingredients, it beats selling those fish or
    cooking them on a fire, and beats spending the same cooking time on fire flips. Nothing is
    assumed about fish that aren't listed.

    Inventory limit (Iron Oven only): every fish and ingredient a plan uses has to be held at once,
    so the plan can be held to the room a cook has: "bags" counts their empty bag slots, "bank"
    adds the bank's empty slots too (camp next to the bank and swap). Stacks already in storage
    count as room for more of the same item. Dishes are ignored: cooking frees more room than it
    takes.
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy
local C = BB.compat

local OVEN_LIFETIME = 15 * 60
local CAST_OVERHEAD = 0.3
local MASTER_CHEF_PER_RANK = 0.10
-- Bag slots kept empty on top of the worst-case walk below. None: the bags may fill right up (briefly),
-- because the walk already makes sure a dish always has a slot to land in.
local BAG_RESERVE = 0
local MAX_COOKS = 2000          -- stop counting cooks past this
local SEARCH_TIMEOUT = 6        -- seconds to wait for one auction house search

-- Raw fish (and the clam meat from fished-up clams) that cooking recipes use. Anything any of your
-- characters has fished up also counts, so fish added on WoW Forever are caught too.
local FISH = {
    [6291] = true,  -- Raw Brilliant Smallfish
    [6303] = true,  -- Raw Slitherskin Mackerel
    [6289] = true,  -- Raw Longjaw Mud Snapper
    [6317] = true,  -- Raw Loch Frenzy
    [6361] = true,  -- Raw Rainbow Fin Albacore
    [6308] = true,  -- Raw Bristle Whisker Catfish
    [6362] = true,  -- Raw Rockscale Cod
    [21071] = true, -- Raw Sagefish
    [21153] = true, -- Raw Greater Sagefish
    [8365] = true,  -- Raw Mithril Head Trout
    [4603] = true,  -- Raw Spotted Yellowtail
    [6358] = true,  -- Oily Blackmouth
    [6359] = true,  -- Firefin Snapper
    [13422] = true, -- Stonescale Eel
    [13757] = true, -- Lightning Eel
    [273295] = true, -- Seasonal Fish Steaks (WoW Forever)
    [251524] = true, -- Whimsyfin (new on WoW Forever)
    [13890] = true, -- Raw Plated Armorfish
    [6522] = true,  -- Deviate Fish
    [12238] = true, -- Darkshore Grouper
    [8959] = true,  -- Raw Spinefin Halibut
    [13754] = true, -- Raw Glossy Mightfish
    [13755] = true, -- Winter Squid
    [13756] = true, -- Raw Summer Bass
    [13758] = true, -- Raw Redgill
    [13759] = true, -- Raw Nightfin Snapper
    [13760] = true, -- Raw Sunscale Salmon
    [13888] = true, -- Darkclaw Lobster
    [13889] = true, -- Raw Whitescale Salmon
    [13893] = true, -- Large Raw Mightfish
    [5503] = true,  -- Clam Meat
    [5504] = true,  -- Tangy Clam Meat
    [7974] = true,  -- Zesty Clam Meat
}

-- Everything any of your characters has fished up, by item ID
local function CaughtItems()
    local caught = {}
    for _, db in pairs(BobberBuddyDB and BobberBuddyDB.characters or {}) do
        local ids = db.fishData and db.fishData.itemIDs
        for _, itemID in pairs(ids or {}) do caught[itemID] = true end
    end
    return caught
end

BB.CaughtItems = CaughtItems

function BB:IsFish(itemID, caught)
    return FISH[itemID] or (caught and caught[itemID]) or false
end

---------------------------------------------------------------------------
-- What's listed: every price on the auction house and how many are up at it
---------------------------------------------------------------------------
-- Saved per auction house (realm and faction): [itemID] = { time, full, tiers = { {price, count}, ... } }
local function DepthStore()
    BobberBuddyDB.auctionDepth = BobberBuddyDB.auctionDepth or {}
    local key = (GetRealmName() or "") .. "|" .. (UnitFactionGroup("player") or "")
    BobberBuddyDB.auctionDepth[key] = BobberBuddyDB.auctionDepth[key] or {}
    return BobberBuddyDB.auctionDepth[key]
end

function BB:GetAuctionDepth(itemID)
    return BobberBuddyDB and DepthStore()[itemID]
end

-- Cheapest first, one entry per price. Your own auctions are left out: you wouldn't buy them.
local function SaveTiers(itemID, listings, full)
    table.sort(listings, function(a, b) return a[1] < b[1] end)
    local tiers = {}
    for _, l in ipairs(listings) do
        local last = tiers[#tiers]
        if last and last[1] == l[1] then last[2] = last[2] + l[2] else tiers[#tiers + 1] = { l[1], l[2] } end
    end
    DepthStore()[itemID] = { time = time(), full = full and true or false, tiers = tiers }
end

local function ReadCommodity(itemID)
    local AH = C_AuctionHouse
    local listings = {}
    for i = 1, AH.GetNumCommoditySearchResults(itemID) or 0 do
        local info = AH.GetCommoditySearchResultInfo(itemID, i)
        if info and info.unitPrice and info.unitPrice > 0 then
            local count = (info.quantity or 0) - (info.numOwnerItems or 0)
            if count > 0 then listings[#listings + 1] = { info.unitPrice, count } end
        end
    end
    SaveTiers(itemID, listings, AH.HasFullCommoditySearchResults and AH.HasFullCommoditySearchResults(itemID))
end

local function ReadItems(itemKey)
    local AH = C_AuctionHouse
    local listings = {}
    for i = 1, AH.GetNumItemSearchResults(itemKey) or 0 do
        local info = AH.GetItemSearchResultInfo(itemKey, i)
        if info and info.buyoutAmount and info.buyoutAmount > 0 and not info.containsOwnerItem then
            local count = math.max(info.quantity or 1, 1)
            listings[#listings + 1] = { info.buyoutAmount / count, count }
        end
    end
    SaveTiers(itemKey.itemID, listings, AH.HasFullItemSearchResults and AH.HasFullItemSearchResults(itemKey))
end

-- Check quantities: search each item in turn, waiting for the auction house between searches
local scan -- { queue, done, waiting, sentAt }
local ahOpen = false

function BB:IsAuctionHouseOpen() return ahOpen end

function BB:IsCheckingQuantities()
    return scan ~= nil, scan and scan.done or 0, scan and #scan.queue or 0
end

local function SendNextSearch()
    if not scan or scan.waiting then return end
    local AH = C_AuctionHouse
    local itemID = scan.queue[scan.done + 1]
    if not itemID then
        scan = nil
        BB:UpdateFlipPage()
        return
    end
    if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() then return end
    scan.waiting, scan.sentAt = itemID, GetTime()
    local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
    local ok = pcall(AH.SendSearchQuery, AH.MakeItemKey(itemID), sorts, true)
    if not ok then scan.waiting = nil; scan.done = scan.done + 1 end
end

local function SearchAnswered(itemID)
    if scan and scan.waiting == itemID then
        scan.waiting = nil
        scan.done = scan.done + 1
        if BB.UpdateFlipScanButton then BB:UpdateFlipScanButton() end
        C_Timer.After(0.2, SendNextSearch)
    end
end

function BB:CheckQuantities(itemIDs)
    if scan or not (ahOpen and C_AuctionHouse and C_AuctionHouse.SendSearchQuery) then return false end
    if #itemIDs == 0 then return false end
    scan = { queue = itemIDs, done = 0 }
    SendNextSearch()
    self:UpdateFlipPage()
    return true
end

local depthWatcher = CreateFrame("Frame")
depthWatcher:RegisterEvent("COMMODITY_SEARCH_RESULTS_UPDATED")
depthWatcher:RegisterEvent("ITEM_SEARCH_RESULTS_UPDATED")
depthWatcher:RegisterEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
depthWatcher:RegisterEvent("AUCTION_HOUSE_SHOW")
depthWatcher:RegisterEvent("AUCTION_HOUSE_CLOSED")
depthWatcher:SetScript("OnEvent", function(_, event, arg)
    if not BobberBuddyDB then return end
    if event == "COMMODITY_SEARCH_RESULTS_UPDATED" and arg then
        pcall(ReadCommodity, arg)
        SearchAnswered(arg)
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" and type(arg) == "table" and arg.itemID then
        pcall(ReadItems, arg)
        SearchAnswered(arg.itemID)
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        SendNextSearch()
    elseif event == "AUCTION_HOUSE_CLOSED" then
        scan, ahOpen = nil, false
        BB:UpdateFlipPage()
    elseif event == "AUCTION_HOUSE_SHOW" then
        ahOpen = true
        if BB.UpdateFlipScanButton then BB:UpdateFlipScanButton() end
    end
end)
depthWatcher:SetScript("OnUpdate", function()
    if scan and scan.waiting and GetTime() - scan.sentAt > SEARCH_TIMEOUT then
        -- No answer: skip it (nothing saved, so it stays unknown)
        scan.waiting = nil
        scan.done = scan.done + 1
        SendNextSearch()
    elseif scan and not scan.waiting then
        SendNextSearch()
    end
end)

---------------------------------------------------------------------------
-- One cook
---------------------------------------------------------------------------
-- What one cook earns for this character (before any Iron Oven, which is paid per oven)
local function PriceCook(self, details, char, costEach, sellEach, ovenCosts, known)
    local made = details.made
    local chefRank, detected = self:GetMasterChefRank(char.name)
    made = made * (1 + MASTER_CHEF_PER_RANK * chefRank)
    local speed = self:GetCookSpeedBonus(char.name, char.key) or 0
    local castTime = details.castTime * (1 - speed) + CAST_OVERHEAD
    local oven
    if details.oven then
        local cached = ovenCosts[char.name]
        if not cached then
            local each, how = self:GetOvenCost(char.name, known)
            cached = { each = each, how = how }
            ovenCosts[char.name] = cached
        end
        oven = cached
    end
    local revenue = sellEach * made
    local profit = revenue - costEach
    return {
        char = char, made = made, chefRank = chefRank, chefDetected = detected, speed = speed,
        castTime = castTime, oven = oven, revenue = revenue, cost = costEach, profit = profit,
        perHour = profit * 3600 / castTime, roi = costEach > 0 and (profit / costEach) or nil,
    }
end

-- Better cook for this recipe: more money, and on a tie the character you're playing
local function BetterCook(a, b)
    if not b then return true end
    if math.abs(a.profit - b.profit) >= 1 then return a.profit > b.profit end
    local me = BB.MyCharName()
    return a.char.name == me and b.char.name ~= me
end

-- For a recipe nobody knows: who would learn it. Only characters whose level and skill let them
-- learn it now; nil if nobody can (then it isn't suggested).
local function PickLearner(recipeID, who)
    local need = BB.GetRecipeLearnSkill(recipeID)
    local best, able = nil, {}
    for _, char in ipairs(who) do
        if BB.CanLearnNow(char, need) then
            able[#able + 1] = char
            if not best or (char.skill or 0) > (best.skill or 0) or
                ((char.skill or 0) == (best.skill or 0) and (char.level or 0) > (best.level or 0)) then
                best = char
            end
        end
    end
    if not best then return nil end
    local learner = { unlearned = true, learners = able, needSkill = need, locked = false,
        needLevel = need and BB.LevelForSkill(need), learnInfo = BB.GetRecipeLearnInfo(recipeID) }
    for k, v in pairs(best) do learner[k] = v end
    return learner
end

---------------------------------------------------------------------------
-- How many: buy up the listings, cook by cook, until a cook stops paying
---------------------------------------------------------------------------
-- Returns nil when a fish's listings haven't been checked. Otherwise
-- { cooks, profit, cost, marginal = { profit of cook 1, 2, ... }, stop = "price"/"soldout"/"partial",
--   fishID, breakEven (most one fish can cost), fishBought, fishMaxPaid, time (oldest list) }
local function Breakpoint(self, row)
    local best = row.best
    local cursors, oldest = {}, nil
    local fishCount, fishID, otherCost = 0, nil, 0
    for _, r in ipairs(row.reagents) do
        local vendor = self:GetVendorBuyPrice(r.id)
        local depth = self:GetAuctionDepth(r.id)
        if r.fish then
            fishCount, fishID = fishCount + r.count, fishID or r.id
            if fishID ~= r.id then fishID = false end -- two different fish
            if not depth and not vendor then return nil end
        else
            otherCost = otherCost + (r.each or 0) * r.count
        end
        if depth then oldest = math.min(oldest or depth.time, depth.time) end
        cursors[#cursors + 1] = { r = r, vendor = vendor, tiers = depth and depth.tiers, full = depth and depth.full,
            tier = 1, left = depth and depth.tiers[1] and depth.tiers[1][2] or 0, bought = 0, maxPaid = 0 }
    end

    local result = { cooks = 0, profit = 0, cost = 0, marginal = {}, time = oldest }
    if fishID then
        result.fishID = fishID
        result.breakEven = (best.revenue - otherCost) / fishCount
    end
    for i = 1, MAX_COOKS do
        local cost, stop, takes = 0, nil, {}
        for _, c in ipairs(cursors) do
            local need, tier, left, maxPaid, paid = c.r.count, c.tier, c.left, c.maxPaid, 0
            while need > 0 do
                local listed = c.tiers and c.tiers[tier] and c.tiers[tier][1]
                if c.vendor and (not listed or c.vendor <= listed) then
                    paid, maxPaid, need = paid + c.vendor * need, math.max(maxPaid, c.vendor), 0
                elseif listed then
                    local n = math.min(need, left)
                    paid, need, left, maxPaid = paid + listed * n, need - n, left - n, math.max(maxPaid, listed)
                    if left <= 0 then
                        tier = tier + 1
                        left = c.tiers[tier] and c.tiers[tier][2] or 0
                    end
                elseif not c.tiers then
                    -- Not a fish and never checked: its current price, as many as needed
                    paid, need = paid + (c.r.each or 0) * need, 0
                else
                    stop = c.full and "soldout" or "partial"
                    break
                end
            end
            if stop then break end
            takes[#takes + 1] = { c = c, tier = tier, left = left, maxPaid = maxPaid }
            cost = cost + paid
        end
        if stop then result.stop = stop break end
        local profit = best.revenue - cost
        if profit <= 0 then result.stop = "price" break end
        for _, t in ipairs(takes) do
            t.c.tier, t.c.left, t.c.maxPaid = t.tier, t.left, t.maxPaid
            t.c.bought = t.c.bought + t.c.r.count
            if t.c.r.fish then result.fishBought = (result.fishBought or 0) + t.c.r.count end
            if t.c.r.id == fishID then result.fishMaxPaid = t.maxPaid end
        end
        result.cooks, result.profit, result.cost = i, result.profit + profit, result.cost + cost
        result.marginal[i] = profit
    end
    return result
end

---------------------------------------------------------------------------
-- Iron Oven plans
---------------------------------------------------------------------------
-- How many of an item a character has in their bags right now (yours live, alts' from Altoholic)
local function BagCount(char, itemID)
    if char.name == BB.MyCharName() then
        local GetCount = (C_Item and C_Item.GetItemCount) or GetItemCount
        return GetCount and GetCount(itemID) or 0
    end
    if not (DataStore and DataStore.GetContainerItemCount) then return 0 end
    local ok, bags, _, reagentBag = pcall(DataStore.GetContainerItemCount, DataStore, char.key, itemID)
    return ok and ((bags or 0) + (reagentBag or 0)) or 0
end

-- How many of an item a character holds in the place the plan is limited to: bags, or bags + bank
local function HeldCount(char, itemID, space)
    local bags = BagCount(char, itemID)
    if space ~= "bank" then return bags end
    if char.name == BB.MyCharName() then
        local GetCount = (C_Item and C_Item.GetItemCount) or GetItemCount
        return GetCount and GetCount(itemID, true) or bags
    end
    if not (DataStore and DataStore.GetContainerItemCount) then return bags end
    local ok, inBags, inBank, reagentBag = pcall(DataStore.GetContainerItemCount, DataStore, char.key, itemID)
    return ok and ((inBags or 0) + (inBank or 0) + (reagentBag or 0)) or bags
end

-- Reagent bag (the extra bag slot on Forever and Retail): it only takes crafting reagents, which fish and
-- cooking ingredients should be but finished dishes are not. So ingredients can use it and dishes can't.
-- The game's own flag is what's checked (the same one Baganator uses to pick bags); an item the game hasn't
-- loaded is treated as not fitting.
local reagentFlags = {}
function BB.IsCraftingReagent(itemID)
    local flag = reagentFlags[itemID]
    if flag == nil then
        local name, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, isReagent = C.GetItemInfo(itemID)
        flag = isReagent and true or false
        if name then reagentFlags[itemID] = flag end -- only once the game has the item loaded
    end
    return flag
end

-- Your reagent bag: its empty slots and what it holds by item. Alts' bags aren't known: nothing.
local function ReagentBag(char)
    if char.name ~= BB.MyCharName() then return 0, {} end
    local bag = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    local CC = C_Container
    if not (bag and CC and CC.GetContainerNumSlots and CC.GetContainerItemInfo) then return 0, {} end
    local slots = CC.GetContainerNumSlots(bag) or 0
    if slots == 0 then return 0, {} end
    local free = CC.GetContainerNumFreeSlots and CC.GetContainerNumFreeSlots(bag) or 0
    local counts = {}
    for slot = 1, slots do
        local info = CC.GetContainerItemInfo(bag, slot)
        if info and info.itemID then counts[info.itemID] = (counts[info.itemID] or 0) + (info.stackCount or 1) end
    end
    return free, counts
end

-- The bank's container IDs: on WoW Forever and Retail the character bank tabs (as Syndicator uses them), on
-- Classic the bank and its bags
function BB.GetBankBagIDs()
    local ids = {}
    if Enum and Enum.BagIndex and Enum.BagIndex.CharacterBankTab_1 then
        for i = 1, 9 do
            local id = Enum.BagIndex["CharacterBankTab_" .. i]
            if id then ids[#ids + 1] = id end
        end
        return ids
    end
    ids[1] = BANK_CONTAINER or -1
    local first = (NUM_BAG_SLOTS or 4) + 1
    for bag = first, (NUM_BAG_SLOTS or 4) + (NUM_BANKBAGSLOTS or 7) do ids[#ids + 1] = bag end
    return ids
end

-- Empty slots a character has for the plan: bags, plus the bank for "bank". Returns nil when it can't be
-- told (no Altoholic container data), and whether the bank has ever been seen.
local function FreeSlots(char, space)
    local free, bankSeen
    if char.name == BB.MyCharName() then
        local Free = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
        if Free then
            free = 0
            for bag = 0, NUM_BAG_SLOTS or 4 do
                local n, family = Free(bag)
                if n and (family or 0) == 0 then free = free + n end
            end
        end
    elseif DataStore and DataStore.GetNumFreeBagSlots then
        local ok, n = pcall(DataStore.GetNumFreeBagSlots, DataStore, char.key)
        if ok then free = n end
    end
    if not free then return nil end
    if space ~= "bank" then return free end
    if not (DataStore and DataStore.GetNumFreeBankSlots and DataStore.GetNumBankSlots) then return free, false end
    local ok, total = pcall(DataStore.GetNumBankSlots, DataStore, char.key)
    bankSeen = ok and (total or 0) > 0
    if not bankSeen then return free, false end
    local ok2, bankFree = pcall(DataStore.GetNumFreeBankSlots, DataStore, char.key)
    -- With your own bank open the game knows better than Altoholic's last visit
    if char.name == BB.MyCharName() and BB.IsBankOpen and BB.IsBankOpen() then
        local Free = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
        if Free then
            local live = 0
            for _, bag in ipairs(BB.GetBankBagIDs()) do
                local n, family = Free(bag)
                if n and (family or 0) == 0 then live = live + n end
            end
            return free + live, true
        end
    end
    return free + (ok2 and bankFree or 0), true
end

local stackSizes, stackSeen, stackFallback = {}, {}, {}

local function StackSize(itemID)
    stackSeen[itemID] = true
    local size = stackSizes[itemID]
    if size and stackFallback[itemID] then
        -- A guess so far: look again, but only every so often (the game call is slow in a loop)
        local now = GetTime and GetTime() or 0
        if now - (stackFallback[itemID] == true and 0 or stackFallback[itemID]) > 5 or stackFallback[itemID] == true then
            local real = select(8, C.GetItemInfo(itemID))
            if real and real > 0 then
                stackSizes[itemID], stackFallback[itemID] = real, nil
                return real
            end
            stackFallback[itemID] = now
        end
    end
    if not size then
        size = select(8, C.GetItemInfo(itemID))
        if size and size > 0 then
            stackSizes[itemID] = size
        else
            -- Not loaded yet: our own table, else the usual 20, and ask the game for the real one
            size = BB.STACK_SIZES and BB.STACK_SIZES[itemID] or 20
            stackSizes[itemID] = size -- until the game has the item (asked for below, once)
            stackFallback[itemID] = true
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
        end
    end
    return size
end

BB.StackSizeOf = function(itemID) return StackSize(itemID) end
BB.FreeSlotsFor = function(char, space) return FreeSlots(char, space) end
BB.HeldCountFor = function(char, itemID, space) return HeldCount(char, itemID, space) end
BB.ReagentFreeFor = function(char) return (ReagentBag(char)) end

-- /bb stacks: every item the planner has asked a stack size for that StackData.lua lacks or gets wrong
function BB:PrintStackReport()
    local report = {}
    local function Out(text)
        report[#report + 1] = text
        print(text)
    end
    local ok, err = pcall(self.GetFlipAdvice, self)
    if not ok then Out("|cFFFF4040Bobber Buddy|r stacks: the Flip tab hit an error: " .. tostring(err)) end
    local missing, differs, notReagent = {}, {}, {}
    local seen = 0
    for id in pairs(stackSeen) do
        seen = seen + 1
        local name = C.GetItemInfo(id) or ("item " .. id)
        local game = select(8, C.GetItemInfo(id))
        local ours = BB.STACK_SIZES and BB.STACK_SIZES[id]
        local reagent = BB.IsCraftingReagent(id)
        if not reagent then notReagent[#notReagent + 1] = "[" .. id .. "] " .. name end
        if not ours then
            missing[#missing + 1] = "[" .. id .. "] " .. name .. (game and (" - the game says " .. game) or " - not loaded")
        elseif game and game ~= ours then
            differs[#differs + 1] = "[" .. id .. "] " .. name .. ": StackData says " .. ours .. ", the game says " .. game
        end
    end
    table.sort(missing); table.sort(differs); table.sort(notReagent)
    Out("|cFF80FF80Bobber Buddy|r stack sizes: asked about " .. seen .. " items, " .. #missing ..
        " missing from StackData.lua, " .. #differs .. " wrong.")
    for _, line in ipairs(missing) do Out("  missing " .. line) end
    for _, line in ipairs(differs) do Out("  wrong " .. line) end
    Out("Not flagged as crafting reagents (no reagent bag): " .. (#notReagent > 0 and table.concat(notReagent, ", ") or "none"))
    -- Also saved, so it can be read from the SavedVariables file after /reload
    BobberBuddyDB.stackReport = report
end

-- The best that one of this fish earns without an oven: sold raw, or cooked in a fire recipe someone knows
local function FishFireValue(self, fishID, fireRows, cache)
    if cache[fishID] then return cache[fishID].value, cache[fishID].how end
    local value, how = self:GetSellPrice(fishID) or 0, "sold raw"
    for _, row in ipairs(fireRows) do
        local count, other = 0, 0
        for _, r in ipairs(row.reagents) do
            if r.id == fishID then count = count + r.count else other = other + (r.each or 0) * r.count end
        end
        if count > 0 and row.best then
            local each = (row.best.revenue - other) / count
            if each > value then value, how = each, "as " .. (C.GetItemInfo(row.details.output) or "a dish") end
        end
    end
    cache[fishID] = { value = value, how = how }
    return value, how
end

-- The best fire flips (buying the fish) that fit in `seconds` of cooking
local function FireFlipsIn(fireRows, seconds)
    local cooks = {}
    for _, row in ipairs(fireRows) do
        if row.breakpoint then
            for _, p in ipairs(row.breakpoint.marginal) do
                cooks[#cooks + 1] = { profit = p, seconds = row.best.castTime }
            end
        end
    end
    table.sort(cooks, function(a, b) return a.profit / a.seconds > b.profit / b.seconds end)
    local used, total = 0, 0
    for _, c in ipairs(cooks) do
        if used + c.seconds <= seconds then used, total = used + c.seconds, total + c.profit end
    end
    return total
end

-- One cook's 15 minutes: their own fish first (each counted at what it would earn without an oven),
-- then fish bought from what's listed, cook by cook, always the cook that earns most per second
-- over its fire alternative, until the oven's time is up or nothing more pays.
local function CountSlots(counts)
    local n = 0
    for id, q in pairs(counts) do if q > 0 then n = n + math.ceil(q / StackSize(id)) end end
    return n
end

-- Dishes after `n` cooks of a recipe, at the high end of Master Chef luck. A cook gives `made` dishes on
-- average (a whole number plus a chance of one more); the count used is the average plus two standard
-- deviations, so it's beaten about one run in forty and never goes past the most a cook can give.
local function DishesFor(rec, n)
    local made = rec.best.made or 1
    local base = math.floor(made)
    local p = made - base
    if p < 0.0001 then return n * base end
    local high = math.ceil(n * made + 2 * math.sqrt(n * p * (1 - p)) - 1e-9)
    return math.min(high, n * math.ceil(made))
end

-- Groups cooks by recipe (in order of first use) and walks them cook by cook, counting the bag slots in
-- use: the ingredients left (each cook takes its recipe's amounts, so stacks empty as the cooking goes) plus
-- the finished dishes, which are the recipe's yield with Master Chef at its high end. The ingredients are
-- taken before the dish lands, so a dish needs an empty slot only when its stack is full or it's the first.
-- The slots may reach zero open, but a dish never has nowhere to go: the peak is the most slots in use at
-- any point. Returns the cook list, that peak and the dishes at the end.
-- The ordinary bag slots the ingredients need: whatever the reagent bag (`R` slots for ingredients) can't hold
local function GeneralMats(mats, R)
    if not R or R <= 0 then return CountSlots(mats) end
    local fits, rest = {}, {}
    for id, q in pairs(mats) do
        if BB.IsCraftingReagent(id) then fits[id] = q else rest[id] = q end
    end
    return math.max(0, CountSlots(fits) - R) + CountSlots(rest)
end

local function WalkCooks(picks, R)
    local cooks, at = {}, {}
    for _, rec in ipairs(picks) do
        if not at[rec] then
            cooks[#cooks + 1] = { rec = rec, n = 0 }
            at[rec] = cooks[#cooks]
        end
        at[rec].n = at[rec].n + 1
    end
    local mats = {}
    for _, rec in ipairs(picks) do
        for _, r in ipairs(rec.reagents) do mats[r.id] = (mats[r.id] or 0) + r.count end
    end
    local peak, made, dishes = GeneralMats(mats, R), {}, {}
    for _, c in ipairs(cooks) do
        for _ = 1, c.n do
            for _, r in ipairs(c.rec.reagents) do mats[r.id] = mats[r.id] - r.count end
            made[c.rec] = (made[c.rec] or 0) + 1
            dishes = {}
            for rec, n in pairs(made) do
                local out = rec.details.output
                dishes[out] = (dishes[out] or 0) + DishesFor(rec, n)
            end
            peak = math.max(peak, GeneralMats(mats, R) + CountSlots(dishes))
        end
    end
    return cooks, peak, dishes
end

-- Splits the cooks (in route order) into phases that fit in `room` slots at every moment, counting the
-- dishes as they're made. Between phases the player banks the dishes and draws out the next ingredients.
-- Returns { { mats = {id = n}, cooks = { {rec, n} }, peak = slots } }
local function PlanPhases(route, room, R)
    local phases, idx, total = {}, 1, #route
    while idx <= total do
        local function Take(k)
            local picks = {}
            for i = idx, idx + k - 1 do picks[#picks + 1] = route[i] end
            return picks
        end
        -- The most cooks that fit (what fits only shrinks as cooks are added, so halve the range)
        local best = { WalkCooks(Take(1), R) }
        local lo, hi = 1, total - idx + 1
        local all = { WalkCooks(Take(hi), R) }
        if all[2] <= room then
            lo, best = hi, all
        else
            while hi - lo > 1 do
                local mid = math.floor((lo + hi) / 2)
                local try = { WalkCooks(Take(mid), R) }
                if try[2] <= room then lo, best = mid, try else hi = mid end
            end
        end
        local mats = {}
        for _, rec in ipairs(Take(lo)) do
            for _, r in ipairs(rec.reagents) do mats[r.id] = (mats[r.id] or 0) + r.count end
        end
        phases[#phases + 1] = { mats = mats, cooks = best[1], peak = best[2], dishes = best[3] }
        idx = idx + lo
    end
    return phases
end

-- Getting from the end of one phase to the start of the next with the fewest trips to the bank. At the end
-- the bags hold the finished dishes (`dishSlots`); the next phase's ingredients (`mats`, taken in `order`)
-- are in the bank. `cap` is the bag slots the plan can use, `bankFree` the empty bank slots. Deposit what the
-- bank has room for, take out what the bags have room for, and repeat: a full bank gets its room from the
-- ingredients taken out.
-- Returns steps ({ kind = "deposit", slots, rest } or { kind = "withdraw", items = {id = n} }), the bank's
-- empty slots afterwards, and how many slots short it was when it couldn't finish (nil when it did).
local function PlanSwap(dishSlots, mats, order, cap, bankFree)
    local f, b, dLeft = cap - dishSlots, bankFree, dishSlots
    local left = {}
    for id, q in pairs(mats) do left[id] = q end
    local steps = {}
    local function Deposit()
        local y = math.min(b, dLeft)
        if y <= 0 then return false end
        b, f, dLeft = b - y, f + y, dLeft - y
        steps[#steps + 1] = { kind = "deposit", slots = y, rest = dLeft }
        return true
    end
    local function Withdraw()
        local x = math.min(f, CountSlots(left))
        if x <= 0 then return false end
        local items, k = {}, x
        for _, id in ipairs(order) do
            if (left[id] or 0) > 0 and k > 0 then
                local take = math.min(left[id], StackSize(id) * k)
                items[id], left[id] = take, left[id] - take
                k = k - math.ceil(take / StackSize(id))
            end
        end
        local used = x - k
        if used <= 0 then return false end
        b, f = b + used, f - used
        steps[#steps + 1] = { kind = "withdraw", items = items }
        return true
    end
    for _ = 1, 12 do
        if dLeft == 0 and CountSlots(left) == 0 then return steps, b, nil, f end
        -- A bank with room for all the dishes takes them first. Otherwise, as is likely, it's the bank that
        -- is full: pull ingredients out first to make the room, then put dishes in, and repeat.
        local moved
        if b >= dLeft then
            moved = Deposit()
            moved = Withdraw() or moved
        else
            moved = Withdraw()
            moved = Deposit() or moved
        end
        if not moved then break end
    end
    return steps, b, math.max(dLeft, CountSlots(left), 1), f
end

local function PlanOvenOnce(self, char, recipes, fireRows, valueCache, space, maxCooks, caps, cookCaps)
    local plan = { cook = char, space = space, dishes = {}, seconds = 0, cooks = 0, extra = 0, boughtSeconds = 0,
        own = {}, buy = {}, unchecked = {}, matsCost = 0, skipped = {}, route = {}, revenue = 0 }
    local owned, ladders = {}, {}
    -- Room: every reagent of the plan is held at once, so count the slots it needs beyond what the same
    -- items already fill
    local limit, bankSeen
    if space ~= "any" then
        limit, bankSeen = FreeSlots(char, space)
        if limit then limit = limit + (ReagentBag(char)) end -- the reagent bag holds ingredients too
        plan.slotsFree, plan.bankSeen = limit, bankSeen
        if limit then limit = math.max(0, limit - BAG_RESERVE) end
    end
    local need, held = {}, {}
    local function Held(itemID)
        if held[itemID] == nil then held[itemID] = HeldCount(char, itemID, space) end
        return held[itemID]
    end
    local function SlotsOver(add)
        local total, seen = 0, {}
        for id, q in pairs(need) do
            seen[id] = true
            q = q + (add[id] or 0)
            total = total + math.max(0, math.ceil(q / StackSize(id)) - math.ceil(Held(id) / StackSize(id)))
        end
        for id, q in pairs(add) do
            if not seen[id] then
                total = total + math.max(0, math.ceil(q / StackSize(id)) - math.ceil(Held(id) / StackSize(id)))
            end
        end
        return total
    end
    local function Ladder(fishID)
        if ladders[fishID] == nil then
            local depth = self:GetAuctionDepth(fishID)
            ladders[fishID] = depth and { tiers = depth.tiers, tier = 1,
                left = depth.tiers[1] and depth.tiers[1][2] or 0 } or false
        end
        return ladders[fishID]
    end
    for _, rec in ipairs(recipes) do
        for _, r in ipairs(rec.reagents) do
            if r.fish and owned[r.id] == nil then owned[r.id] = Held(r.id) end
        end
        rec.plan = { cooks = 0, extra = 0, own = {}, buy = {}, maxPaid = {}, revenue = 0, paid = 0, vendor = 0 }
    end

    -- What the next cook of this recipe would take and earn (over its fire alternative), without taking it
    local function NextCook(rec)
        local cost, takes, bought = 0, {}, false
        for _, r in ipairs(rec.reagents) do
            if r.fish then
                local fireValue = FishFireValue(self, r.id, fireRows, valueCache)
                local have = owned[r.id] - (takes[r.id] and takes[r.id].own or 0)
                local ladder = Ladder(r.id)
                local tier = ladder and (takes[r.id] and takes[r.id].tier or ladder.tier)
                local left = ladder and (takes[r.id] and takes[r.id].left or ladder.left)
                local t = takes[r.id] or { own = 0, buy = 0, paid = 0, maxPaid = 0 }
                for _ = 1, r.count do
                    local listed = ladder and ladder.tiers[tier] and ladder.tiers[tier][1]
                    if have > 0 and (not listed or fireValue <= listed) then
                        have, t.own, cost = have - 1, t.own + 1, cost + fireValue
                    elseif listed then
                        t.buy, t.paid, cost = t.buy + 1, t.paid + listed, cost + listed
                        t.maxPaid = math.max(t.maxPaid, listed)
                        left = left - 1
                        if left <= 0 then
                            tier = tier + 1
                            left = ladder.tiers[tier] and ladder.tiers[tier][2] or 0
                        end
                        bought = true
                    else
                        return nil, (not ladder and have <= 0) and r.id or nil
                    end
                end
                t.tier, t.left = tier, left
                takes[r.id] = t
            else
                cost = cost + (r.each or 0) * r.count
            end
        end
        return { extra = rec.best.revenue - cost, takes = takes, bought = bought }
    end

    -- The next cook of a recipe, if it can be taken: it fits the oven's time, the room and the day cap, and
    -- earns something over its fire alternative
    local function Consider(rec)
        if plan.seconds + rec.best.castTime > OVEN_LIFETIME then return nil end
        local cook, unchecked = NextCook(rec)
        if unchecked then plan.unchecked[unchecked] = true end
        if cook and limit then
            local add = {}
            for _, r in ipairs(rec.reagents) do add[r.id] = (add[r.id] or 0) + r.count end
            if SlotsOver(add) > limit then
                cook, plan.limited = nil, true
            end
        end
        -- Selling evenly: no recipe makes more dishes than sell in the chosen number of days
        if cook and caps and caps[rec] and (rec.plan.cooks + 1) * (rec.best.made or 1) > caps[rec] then
            cook = nil
        end
        -- Held back by the stack polish: this recipe stops at that many cooks
        if cook and cookCaps and cookCaps[rec] and rec.plan.cooks >= cookCaps[rec] then cook = nil end
        if cook and cook.extra <= 0 then cook = nil end
        return cook
    end

    -- Take that cook
    local function Apply(pick, pickCook)
        local p = pick.plan
        p.cooks, p.extra = p.cooks + 1, p.extra + pickCook.extra
        p.revenue = p.revenue + pick.best.revenue
        plan.revenue = plan.revenue + pick.best.revenue
        for fishID, t in pairs(pickCook.takes) do
            p.paid = p.paid + (t.paid or 0)
            owned[fishID] = owned[fishID] - t.own
            p.own[fishID] = (p.own[fishID] or 0) + t.own
            p.buy[fishID] = (p.buy[fishID] or 0) + t.buy
            p.maxPaid[fishID] = math.max(p.maxPaid[fishID] or 0, t.maxPaid)
            plan.own[fishID] = (plan.own[fishID] or 0) + t.own
            plan.buy[fishID] = (plan.buy[fishID] or 0) + t.buy
            if t.buy > 0 then plan.spend = (plan.spend or 0) + t.paid end
            local ladder = Ladder(fishID)
            if ladder and t.buy > 0 then ladder.tier, ladder.left = t.tier, t.left end
        end
        for _, r in ipairs(pick.reagents) do
            need[r.id] = (need[r.id] or 0) + r.count
            if not r.fish then
                plan.matsCost = plan.matsCost + (r.each or 0) * r.count
                pick.plan.vendor = pick.plan.vendor + (r.each or 0) * r.count
            end
        end
        plan.route[#plan.route + 1] = pick
        plan.seconds = plan.seconds + pick.best.castTime
        if pickCook.bought then plan.boughtSeconds = plan.boughtSeconds + pick.best.castTime end
        plan.cooks, plan.extra = plan.cooks + 1, plan.extra + pickCook.extra
    end

    -- Greedy first: always the cook that earns most per second over its fire alternative
    while plan.seconds < OVEN_LIFETIME and plan.cooks < maxCooks do
        local pick, pickCook
        for _, rec in ipairs(recipes) do
            local cook = Consider(rec)
            if cook and (not pickCook or cook.extra / rec.best.castTime > pickCook.extra / pick.best.castTime) then
                pick, pickCook = rec, cook
            end
        end
        if not pick then break end
        Apply(pick, pickCook)
    end

    -- Then top up to whole stacks: a fish bought in a partial stack wastes a bag slot, so where a few more
    -- cooks of a recipe that pays would round a bought fish up to a full stack (and still fit the time, the
    -- room and the day caps), take them. What can't be completed is left as it is.
    local function Copy(t)
        local c = {}
        for k, v in pairs(t) do c[k] = v end
        return c
    end
    local function Wipe(t) for k in pairs(t) do t[k] = nil end end
    local SCALARS = { "seconds", "cooks", "extra", "boughtSeconds", "matsCost", "revenue", "spend", "limited" }
    local function Snapshot()
        local snap = { scalars = {}, owned = Copy(owned), need = Copy(need), own = Copy(plan.own),
            buy = Copy(plan.buy), route = #plan.route, ladders = {}, recs = {} }
        for _, k in ipairs(SCALARS) do snap.scalars[k] = plan[k] end
        for id, l in pairs(ladders) do if l then snap.ladders[id] = { l.tier, l.left } end end
        for _, rec in ipairs(recipes) do
            local p = rec.plan
            snap.recs[rec] = { cooks = p.cooks, extra = p.extra, revenue = p.revenue, paid = p.paid, vendor = p.vendor,
                own = Copy(p.own), buy = Copy(p.buy), maxPaid = Copy(p.maxPaid) }
        end
        return snap
    end
    local function Restore(snap)
        for _, k in ipairs(SCALARS) do plan[k] = snap.scalars[k] end
        Wipe(owned); for k, v in pairs(snap.owned) do owned[k] = v end
        Wipe(need); for k, v in pairs(snap.need) do need[k] = v end
        Wipe(plan.own); for k, v in pairs(snap.own) do plan.own[k] = v end
        Wipe(plan.buy); for k, v in pairs(snap.buy) do plan.buy[k] = v end
        for i = #plan.route, snap.route + 1, -1 do plan.route[i] = nil end
        for id, t in pairs(snap.ladders) do ladders[id].tier, ladders[id].left = t[1], t[2] end
        for rec, saved in pairs(snap.recs) do
            local p = rec.plan
            p.cooks, p.extra, p.revenue, p.paid, p.vendor = saved.cooks, saved.extra, saved.revenue, saved.paid, saved.vendor
            Wipe(p.own); for k, v in pairs(saved.own) do p.own[k] = v end
            Wipe(p.buy); for k, v in pairs(saved.buy) do p.buy[k] = v end
            Wipe(p.maxPaid); for k, v in pairs(saved.maxPaid) do p.maxPaid[k] = v end
        end
    end
    local failed = {}
    for _ = 1, 8 do
        local best
        for id, n in pairs(plan.buy) do
            local stack = StackSize(id)
            if n > 0 and not failed[id] and (need[id] or 0) % stack ~= 0 then
                local found = false
                for _, rec in ipairs(recipes) do
                    for _, r in ipairs(rec.reagents) do
                        if r.fish and r.id == id then
                            for k = 1, stack do
                                if ((need[id] or 0) + k * r.count) % stack == 0 then
                                    found = true
                                    if not best or k < best.k then best = { id = id, rec = rec, k = k } end
                                    break
                                end
                            end
                        end
                    end
                end
                if not found then failed[id] = true end
            end
        end
        if not best then break end
        local snap, ok = Snapshot(), plan.cooks + best.k <= maxCooks
        if ok then
            for _ = 1, best.k do
                local cook = Consider(best.rec)
                if not cook then ok = false break end
                Apply(best.rec, cook)
            end
        end
        if not ok then
            Restore(snap)
            failed[best.id] = true
        end
    end
    -- Bought fish still in a partial stack
    plan.partial = {}
    for id, n in pairs(plan.buy) do
        local rem = (need[id] or 0) % StackSize(id)
        if n > 0 and rem ~= 0 then plan.partial[id] = rem end
    end

    for _, rec in ipairs(recipes) do
        if rec.plan.cooks > 0 then plan.dishes[#plan.dishes + 1] = rec else plan.skipped[#plan.skipped + 1] = rec end
    end
    for _, rec in ipairs(plan.dishes) do rec.plan.profit = rec.plan.revenue - rec.plan.paid - rec.plan.vendor end
    table.sort(plan.dishes, function(a, b) return a.plan.profit > b.plan.profit end)
    plan.slotsUsed = limit and SlotsOver({}) or nil
    plan.feasible, plan.swapSeconds = true, 0

    -- How to lay the cook out: what to hold at the start, split between bags and bank, and the phases.
    -- The plan never counts on selling or mailing anything: it has to fit the bag room (and for Bags +
    -- bank, the bank room) as it is. The cook order is free (the oven doesn't care), so several orders
    -- are tried and the one with the fewest phases and bank trips is used.
    -- (Master Chef's extra dishes need no extra ingredients, so they're already in the counts.)
    local bagFree = space ~= "any" and plan.cooks > 0 and (FreeSlots(char, "bags")) or nil
    if bagFree then
        local function Slots(counts)
            local n = 0
            for id, q in pairs(counts) do if q > 0 then n = n + math.ceil(q / StackSize(id)) end end
            return n
        end
        local reagentFree, reagentHeld = ReagentBag(char)
        local room, R = bagFree, reagentFree
        for id in pairs(need) do
            local inReagent = math.min(BagCount(char, id), reagentHeld[id] or 0)
            R = R + math.ceil(inReagent / StackSize(id))
            room = room + math.ceil((BagCount(char, id) - inReagent) / StackSize(id))
        end
        plan.roomSlots, plan.reserve, plan.reagentSlots = room, BAG_RESERVE, R
        local roomLimit = math.max(1, room - BAG_RESERVE)

        local function Layout(route)
            local phases = PlanPhases(route, roomLimit, R)
            local inBags = phases[1] and phases[1].mats or {}
            local inBank = {}
            for id, q in pairs(need) do
                if q - (inBags[id] or 0) > 0 then inBank[id] = q - (inBags[id] or 0) end
            end
            local start = { bags = inBags, bank = inBank, bagSlots = Slots(inBags), bankSlots = Slots(inBank), room = room }
            local bankFree = 0
            if space == "bank" then
                local both, seen = FreeSlots(char, "bank")
                if both and seen then bankFree = math.max(0, both - bagFree) end
                local inBankNow = 0
                for id in pairs(inBank) do
                    inBankNow = inBankNow + math.ceil(math.max(0, HeldCount(char, id, "bank") - BagCount(char, id)) / StackSize(id))
                end
                bankFree = math.max(0, bankFree - math.max(0, start.bankSlots - inBankNow))
            end
            local lay = { phases = phases, start = start, bankFree = bankFree, steps = 0, short = false }
            for i, ph in ipairs(phases) do
                ph.endOpen = room - CountSlots(ph.dishes) -- ordinary bags: dishes can't use the reagent bag
                local nextPhase = phases[i + 1]
                if nextPhase then
                    local order, seenID = {}, {}
                    for _, c in ipairs(nextPhase.cooks) do
                        for _, r in ipairs(c.rec.reagents) do
                            if not seenID[r.id] then seenID[r.id] = true; order[#order + 1] = r.id end
                        end
                    end
                    ph.swap, bankFree, ph.short, ph.swapOpen = PlanSwap(CountSlots(ph.dishes), nextPhase.mats, order, room + R, bankFree)
                    lay.steps = lay.steps + #ph.swap
                    if ph.short then lay.short = true end
                end
            end
            return lay
        end

        -- Candidate cook orders: the planner's own, and the cooks grouped by recipe either most
        -- slot-freeing first or biggest ingredient load first
        local function Load(rec)
            local mats, dish = 0, math.ceil(rec.best.made or 1) / StackSize(rec.details.output)
            for _, r in ipairs(rec.reagents) do mats = mats + r.count / StackSize(r.id) end
            return mats, dish
        end
        local function Grouped(less)
            local recs = {}
            for _, rec in ipairs(plan.dishes) do recs[#recs + 1] = rec end
            table.sort(recs, less)
            local route = {}
            for _, rec in ipairs(recs) do
                for _ = 1, rec.plan.cooks do route[#route + 1] = rec end
            end
            return route
        end
        local candidates = {
            plan.route,
            Grouped(function(a, b)
                local am, ad = Load(a); local bm, bd = Load(b)
                return (am - ad) > (bm - bd)
            end),
            Grouped(function(a, b) return (Load(a)) > (Load(b)) end),
        }
        local best
        for _, route in ipairs(candidates) do
            local lay = Layout(route)
            if not best or (lay.short and 1 or 0) < (best.short and 1 or 0) or
                ((lay.short and 1 or 0) == (best.short and 1 or 0) and
                    (#lay.phases < #best.phases or (#lay.phases == #best.phases and lay.steps < best.steps))) then
                best = lay
            end
        end
        plan.phases, plan.start, plan.bankFree = best.phases, best.start, best.bankFree
        plan.swapSeconds = best.steps * (BB:GetSetting("bankTripSeconds") or 10)
        -- Fits only if nothing has to leave the bags: no bank trips in Bags only, and no stuck swap
        if space == "bags" and #best.phases > 1 then plan.feasible = false end
        if best.short then plan.feasible = false end
    end
    if plan.seconds + plan.swapSeconds > OVEN_LIFETIME then plan.feasible = false end
    local oven = recipes[1] and recipes[1].best.oven or {}
    plan.oven = oven
    plan.fireSame = FireFlipsIn(fireRows, plan.boughtSeconds)
    if oven.each then
        plan.net = plan.extra - oven.each
        plan.advantage = plan.net - plan.fireSame
        -- What it actually earns: sales less what's bought, the vendor ingredients and the oven. Fish already
        -- in the bags cost nothing here. (Beating the fire alternatives is only used to decide what to cook.)
        plan.profit = plan.revenue - (plan.spend or 0) - plan.matsCost - oven.each
    end
    return plan
end

-- The plan for one cook's oven. The planner picks cooks greedily (best extra profit per second), but what
-- matters in the end is that all of it gets cooked inside the oven's 15 minutes, including the trips to
-- the bank, and fits the bags. So when the layout doesn't fit, cooks are cut from the end (the least
-- profitable per second) until it does: the most cooking that fits.
local function PlanOven(self, char, recipes, fireRows, valueCache, space)
    -- The most cooking that fits, for the dish caps given (nil: none) and the per-recipe cook limits
    local function Solve(caps, cookCaps)
        local plan = PlanOvenOnce(self, char, recipes, fireRows, valueCache, space, math.huge, caps, cookCaps)
        if plan.feasible then return plan end
        local total = plan.cooks
        local lo, hi = 0, total
        while hi - lo > 1 do
            local mid = math.floor((lo + hi) / 2)
            if PlanOvenOnce(self, char, recipes, fireRows, valueCache, space, mid, caps, cookCaps).feasible then lo = mid else hi = mid end
        end
        plan = PlanOvenOnce(self, char, recipes, fireRows, valueCache, space, lo, caps, cookCaps)
        plan.trimmedFrom = total
        return plan
    end

    local base = Solve(nil)
    if base.cooks == 0 then return base end
    local keep = (self:GetSetting("ovenKeepPercent") or 90) / 100

    -- How fast each dish sells (TradeSkillMaster's region figures)
    local perDay, any = {}, false
    for _, rec in ipairs(recipes) do
        local st = self:GetSellThrough(rec.details.output)
        if st then perDay[rec] = st.perDay; any = true end
    end

    -- Balance greed with selling: start with a day or two and let it grow until the plan keeps enough of
    -- the profit: the smallest number of days that does is the one where every dish sells at about the same time.
    local chosen, dayCaps, ran = base, nil, base -- ran: the plan whose dish rows are in place right now
    if keep < 1 and not any then
        base.noSellData = true
    elseif keep < 1 then
        for _, days in ipairs({ 1, 2, 4, 7, 14, 28 }) do
            local caps = {}
            for rec, rate in pairs(perDay) do caps[rec] = rate * days end
            local plan = Solve(caps)
            ran = plan
            if plan.extra >= base.extra * keep then
                plan.balanceDays, plan.greedyExtra = days, base.extra
                chosen, dayCaps = plan, caps
                break
            end
        end
    end

    -- Stack polish: a very small partial stack of a bought fish wastes a bag slot. Taking a few cooks off the
    -- recipe that uses it can open that slot (or the time) for another recipe's full stack, and can even out
    -- how fast the dishes sell. Each way of doing it is planned out in full and kept if it earns about as much and
    -- leaves fewer partial stacks or a more even sell-through, or if it simply earns more.
    local function Imbalance(plan)
        local lowest, highest
        for _, rec in ipairs(plan.dishes) do
            local rate = perDay[rec]
            if rate and rate > 0 then
                local days = rec.plan.cooks * (rec.best.made or 1) / rate
                lowest, highest = math.min(lowest or days, days), math.max(highest or days, days)
            end
        end
        return lowest and (highest - lowest) or 0
    end
    local function Partials(plan)
        local n = 0
        for _ in pairs(plan.partial or {}) do n = n + 1 end
        return n
    end
    local cookCaps, current = nil, chosen
    local lastRun = ran
    for _ = 1, 2 do
        if Partials(current) == 0 then break end
        -- Read what each recipe is doing before planning anything else changes the numbers
        local cooks, fishNeed = {}, {}
        for _, rec in ipairs(current.dishes) do cooks[rec] = rec.plan.cooks end
        for id in pairs(current.partial) do fishNeed[id] = (current.own[id] or 0) + (current.buy[id] or 0) end
        local candidates = {}
        for id, rem in pairs(current.partial) do
            local stack = StackSize(id)
            if rem <= math.max(1, math.floor(stack / 4)) then -- a very low partial
                for _, rec in ipairs(current.dishes) do
                    for _, r in ipairs(rec.reagents) do
                        if r.fish and r.id == id and cooks[rec] then
                            for k = 1, cooks[rec] do
                                if (fishNeed[id] - k * r.count) % stack == 0 then
                                    candidates[#candidates + 1] = { rec = rec, to = cooks[rec] - k }
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end
        local best, bestPlan
        local curExtra, curPartials, curImb = current.extra, Partials(current), Imbalance(current)
        for i = 1, math.min(#candidates, 4) do
            local limits = {}
            for rec, n in pairs(cookCaps or {}) do limits[rec] = n end
            limits[candidates[i].rec] = candidates[i].to
            local plan = Solve(dayCaps, limits)
            lastRun = plan
            local better = plan.extra > curExtra * 1.0001 or
                (plan.extra >= curExtra * 0.97 and (Partials(plan) < curPartials or Imbalance(plan) < curImb * 0.9) and
                    Partials(plan) <= curPartials)
            if better and (not bestPlan or plan.extra > bestPlan.extra) then
                best, bestPlan = limits, plan
                plan.balanceDays, plan.greedyExtra, plan.noSellData = current.balanceDays, current.greedyExtra, current.noSellData
            end
        end
        if not bestPlan then break end
        cookCaps, current = best, bestPlan
        lastRun = nil
    end
    if lastRun ~= current then
        -- The last plan tried wasn't the one kept: plan the kept one again so its dish rows are the ones shown
        local plan = Solve(dayCaps, cookCaps)
        plan.balanceDays, plan.greedyExtra, plan.noSellData = current.balanceDays, current.greedyExtra, current.noSellData
        current = plan
    end
    return current
end

---------------------------------------------------------------------------
-- The advice
---------------------------------------------------------------------------
-- Returns {
--   fire = rows for recipes without an oven: known flips best first, then ones a character can learn
--          now, then ones missing a price,
--   ovens = one plan per cook who knows Iron Oven recipes (you first),
--   unscanned = characters with no recipe list saved, toCheck = items worth searching at the auction house }
-- A flip row: { recipeID, details, reagents = { {id, count, each, source, fish} }, costEach,
--   sellEach, sellSource, sellProvider, best = cook, breakpoint, learn, missing }
-- Flips left out. Spinefin Halibut has no cooking recipe on WoW Forever yet, so the only "flip" is buying
-- the cooked fish from the fisherman, fishing supplies and innkeeper NPCs who sell it and relisting it,
-- and it should sell slowly (Filet of Redgill gives the same buff). Remove the entry once Blizzard
-- patches the recipe in.
local EXCLUDED_FLIPS = { ["Spinefin Halibut"] = true }
function BB.IsExcludedFlip(details)
    if details.name and EXCLUDED_FLIPS[details.name] then return true end
    local out = details.output and C.GetItemInfo(details.output)
    if out and EXCLUDED_FLIPS[out] then return true end
    for _, r in ipairs(details.reagents or {}) do
        local name = C.GetItemInfo(r.id)
        if name and EXCLUDED_FLIPS[name] then return true end
    end
    return false
end

-- A fire flip never plans more cooks than fit the cook's bags: the ingredients plus the dishes as they pile
-- up (dishes at their high-end yield) in the empty general bag slots, keeping BAG_RESERVE slots free.
-- Nothing is ever planned around selling or mailing to make room.
local function CapByBags(row)
    local bp, char = row.breakpoint, row.best and row.best.char
    if not (bp and bp.cooks > 0 and char) then return end
    local room = FreeSlots(char, "bags")
    if not room then return end
    local mats = {}
    for _, r in ipairs(row.reagents) do mats[r.id] = r.count end
    local R, reagentHeld = ReagentBag(char)
    for id in pairs(mats) do
        local inReagent = math.min(BagCount(char, id), reagentHeld[id] or 0)
        R = R + math.ceil(inReagent / StackSize(id))
        room = room + math.ceil((BagCount(char, id) - inReagent) / StackSize(id))
    end
    room = math.max(1, room - BAG_RESERVE)
    local rec = { reagents = row.reagents, details = row.details, best = row.best }
    local function Fits(k)
        local picks = {}
        for i = 1, k do picks[i] = rec end
        local _, peak = WalkCooks(picks, R)
        return peak <= room
    end
    local n = bp.cooks
    if not Fits(n) then
        local lo, hi = 0, n -- lo fits, hi doesn't
        while hi - lo > 1 do
            local mid = math.floor((lo + hi) / 2)
            if Fits(mid) then lo = mid else hi = mid end
        end
        n = lo
    end
    if n >= bp.cooks then return end
    bp.cooks, bp.stop, bp.profit, bp.cappedBy = n, "bags", 0, n
    for i = #bp.marginal, n + 1, -1 do bp.marginal[i] = nil end
    bp.cost = 0
    for i = 1, n do
        bp.profit = bp.profit + bp.marginal[i]
        bp.cost = bp.cost + row.best.revenue - bp.marginal[i] -- each cook earns revenue minus what it cost
    end
    if bp.fishBought then
        local perCook = 0
        for _, r in ipairs(row.reagents) do if r.fish then perCook = perCook + r.count end end
        bp.fishBought = n * perCook
    end
end

function BB:GetFlipAdvice()
    local advice = { fire = {}, ovens = {}, unscanned = {}, toCheck = {} }
    if not self:HasDataStore() then return advice end
    local known, unlearned, unscanned = self:GetKnownRecipes()
    advice.unscanned = unscanned
    local caught = CaughtItems()
    local ovenCosts = {}
    local fireRows, learnRows, missingRows, ovenMissing = {}, {}, {}, {}
    local ovenByCook = {} -- cook name -> { char, recipes }
    local queued = {}
    local function Check(itemID)
        if not queued[itemID] then queued[itemID] = true; advice.toCheck[#advice.toCheck + 1] = itemID end
    end

    local function Consider(recipeID, chars, learn)
        local cooks = {}
        for _, char in ipairs(chars) do
            if char.profession == "cooking" then cooks[#cooks + 1] = char end
        end
        if #cooks == 0 then return end
        local details = self:GetRecipeDetails(recipeID)
        if not details then return end
        if learn and details.oven then return end -- the oven plans are for recipes someone knows
        local hasFish = false
        for _, r in ipairs(details.reagents) do
            if self:IsFish(r.id, caught) then hasFish = true break end
        end
        if BB.IsExcludedFlip(details) then return end
        if not hasFish then return end
        if learn then
            local learner = PickLearner(recipeID, cooks)
            if not learner then return end
            cooks = { learner }
        end

        local row = { recipeID = recipeID, details = details, reagents = {}, costEach = 0, learn = learn }
        for _, r in ipairs(details.reagents) do
            local each, source = self:GetBuyPrice(r.id)
            local fish = self:IsFish(r.id, caught)
            row.reagents[#row.reagents + 1] = { id = r.id, count = r.count, each = each, source = source, fish = fish }
            if each then
                row.costEach = row.costEach + each * r.count
            else
                row.missing = row.missing or (C.GetItemInfo(r.id) or "a reagent")
            end
            if source ~= "vendor" then Check(r.id) end
        end
        Check(details.output)
        local sell, sellSource, provider = self:GetSellPrice(details.output)
        row.sellEach, row.sellSource, row.sellProvider = sell or 0, sellSource, provider
        if not sell or sell <= 0 then row.missing = row.missing or (C.GetItemInfo(details.output) or "the dish") end
        if row.missing then
            if details.oven then ovenMissing[#ovenMissing + 1] = row
            elseif not learn then missingRows[#missingRows + 1] = row end
            return
        end

        if details.oven then
            -- Priced separately for each cook who knows it (their Master Chef rank and speed)
            for _, char in ipairs(cooks) do
                local entry = ovenByCook[char.name]
                if not entry then
                    entry = { char = char, recipes = {} }
                    ovenByCook[char.name] = entry
                end
                local copy = { recipeID = recipeID, details = details, reagents = row.reagents, costEach = row.costEach,
                    sellEach = row.sellEach, sellSource = sellSource, sellProvider = provider }
                copy.best = PriceCook(self, details, char, row.costEach, row.sellEach, ovenCosts, known)
                entry.recipes[#entry.recipes + 1] = copy
            end
            return
        end
        for _, char in ipairs(cooks) do
            local cook = PriceCook(self, details, char, row.costEach, row.sellEach, ovenCosts, known)
            if BetterCook(cook, row.best) then row.best = cook end
        end
        row.breakpoint = Breakpoint(self, row)
        CapByBags(row)
        if learn then
            if row.best.profit > 0 then learnRows[#learnRows + 1] = row end
        else
            fireRows[#fireRows + 1] = row
        end
    end

    for recipeID, who in pairs(known) do Consider(recipeID, who, false) end
    for recipeID, who in pairs(unlearned) do Consider(recipeID, who, true) end

    -- Best earner per second of cooking first: a quick dish beats a slow one that earns a little more a cook
    local function PerSecond(row) return row.best.profit / math.max(row.best.castTime or 0, 0.1) end
    table.sort(fireRows, function(a, b) return PerSecond(a) > PerSecond(b) end)
    table.sort(learnRows, function(a, b) return PerSecond(a) > PerSecond(b) end)
    local function ByName(a, b)
        return (C.GetItemInfo(a.details.output) or "") < (C.GetItemInfo(b.details.output) or "")
    end
    table.sort(missingRows, ByName)
    table.sort(ovenMissing, ByName)
    for _, row in ipairs(fireRows) do advice.fire[#advice.fire + 1] = row end
    for _, row in ipairs(learnRows) do advice.fire[#advice.fire + 1] = row end
    for _, row in ipairs(missingRows) do advice.fire[#advice.fire + 1] = row end

    local valueCache = {}
    local me = BB.MyCharName()
    local space = self:GetSetting("flipOvenSpace")
    if space ~= "bags" and space ~= "bank" then space = "any" end
    for _, entry in pairs(ovenByCook) do
        advice.ovens[#advice.ovens + 1] = PlanOven(self, entry.char, entry.recipes, fireRows, valueCache, space)
    end
    table.sort(advice.ovens, function(a, b)
        if (a.cook.name == me) ~= (b.cook.name == me) then return a.cook.name == me end
        return (a.advantage or -1e12) > (b.advantage or -1e12)
    end)
    advice.ovenMissing = ovenMissing
    advice.fishValue = function(fishID) return FishFireValue(self, fishID, fireRows, valueCache) end
    return advice
end
