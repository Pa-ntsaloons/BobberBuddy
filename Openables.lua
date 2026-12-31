--[[
    BobberBuddy - Openables Module
    Opens the clams, crates, chests and bloated fish you fished up, and unlocks
    locked ones with a skeleton key, a seaforium charge or Pick Lock.

    Only items that are in your fishing log are ever opened, so lockboxes from
    elsewhere, gifts and other containers you're keeping are left alone.

    Retail only lets a bag item be used from a real key press, so opening goes
    through the fishing key or the "Open a box" key, the same way casting does.
    WoW Forever still lets addons open unlocked containers by themselves (as
    Open Sesame and Clam Opener do), so there it can also be automatic.
    Unlocking always takes a key press: it's a spell.
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy
local C = BB.compat

local PICK_LOCK = 1804
local LAST_BAG = NUM_BAG_SLOTS or 4 -- backpack and the four bags (reagent bags hold no boxes)

C.GetContainerNumFreeSlots = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
C.UseContainerItem = (C_Container and C_Container.UseContainerItem) or UseContainerItem

-- itemID, has loot (can be opened), and whether the item is greyed out (being moved/used)
local function GetSlotInfo(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info then return info.itemID, info.hasLoot, info.isLocked end
    elseif GetContainerItemInfo then
        local _, _, busy, _, _, lootable, _, _, _, itemID = GetContainerItemInfo(bag, slot)
        return itemID, lootable, busy
    end
end

-- Everything you've ever fished up, by item ID
local function GetFishingFinds()
    local finds = {}
    for _, itemID in pairs(BB.db.fishData.itemIDs) do finds[itemID] = true end
    return finds
end

-- Is this box locked, and how much lockpicking does it need (nil if the tooltip doesn't say)?
local LOCKED_TEXT = LOCKED or "Locked"
local function ReadLock(bag, slot)
    local locked, required = false, nil
    local lines = BB.GetBagItemTooltipLines(bag, slot)
    for _, text in ipairs(lines) do
        if text == LOCKED_TEXT then locked = true end
        local lower = text:lower()
        if lower:find("lockpicking", 1, true) then
            required = tonumber(lower:match("(%d+)")) or required
        end
    end
    return locked, required, #lines > 1
end

-- Item types seen with nothing to open and no lock (fish, mostly), so their tooltips
-- aren't read again on every press
local plainItems = {}

-- For a fished-up item: "open", "locked" (plus the lockpicking it needs), or nil
local function BoxState(bag, slot, itemID, hasLoot)
    if plainItems[itemID] then return nil end
    local locked, required, loaded = ReadLock(bag, slot)
    if locked then return "locked", required end
    if hasLoot then return "open" end
    if loaded then plainItems[itemID] = true end
end

---------------------------------------------------------------------------
-- Unlocking tools
---------------------------------------------------------------------------
-- Items whose "Use:" line talks about locks (skeleton keys, seaforium charges). Returns the
-- lockpicking they're good for, 0 if the tooltip doesn't say, or false if it isn't a tool.
local toolCache = {}
function BB:GetUnlockPower(itemID)
    if toolCache[itemID] ~= nil then return toolCache[itemID] end
    local lines = BB.GetItemTooltipLines(itemID)
    local usePrefix = (ITEM_SPELL_TRIGGER_ONUSE or "Use:"):lower()
    local power = false
    for _, text in ipairs(lines) do
        local lower = text:lower()
        -- "lock", "locked", "locks", "unlock", but not "block" or "clock"
        if lower:sub(1, #usePrefix) == usePrefix and lower:find("%f[%a]u?n?lock") then
            power = tonumber(lower:match("(%d+)")) or 0
            break
        end
    end
    if #lines > 1 then toolCache[itemID] = power end -- only once the tooltip has loaded
    return power
end

local function KnowsPickLock()
    if IsPlayerSpell then return IsPlayerSpell(PICK_LOCK) end
    return IsSpellKnown and IsSpellKnown(PICK_LOCK)
end

-- Tools that didn't work on a kind of box this session: ["boxID:tool"] = true
local failedUnlocks = {}

-- The cheapest way to unlock this box: Pick Lock (free) first, then the weakest key or charge
-- that's strong enough. Tools whose strength we can't read go last.
function BB:FindUnlockTool(boxID, required)
    if KnowsPickLock() and not failedUnlocks[boxID .. ":spell"] then
        local name = C.GetSpellName(PICK_LOCK)
        if name then return { macro = "/cast " .. name, key = "spell", name = name } end
    end
    local tools, seen = {}, {}
    self.ForEachBagItem(function(itemID)
        if seen[itemID] then return end
        seen[itemID] = true
        local power = self:GetUnlockPower(itemID)
        if power and not failedUnlocks[boxID .. ":" .. itemID] and self:MeetsLevel(itemID)
            and (power == 0 or not required or power >= required) then
            tools[#tools + 1] = { id = itemID, power = power }
        end
    end)
    table.sort(tools, function(a, b)
        if (a.power == 0) ~= (b.power == 0) then return b.power == 0 end
        return a.power < b.power
    end)
    local best = tools[1]
    if best then
        local name = C.GetItemInfo(best.id) or ("item " .. best.id)
        return { macro = "/use item:" .. best.id, key = best.id, name = name }
    end
end

-- A tool didn't work (lockpicking too low, wrong kind of lock...): skip it for this box from now on.
-- Errors that just mean "not right now" don't count.
local NOT_NOW = {}
for _, name in ipairs({ "SPELL_FAILED_MOVING", "SPELL_FAILED_INTERRUPTED", "SPELL_FAILED_SPELL_IN_PROGRESS",
    "SPELL_FAILED_NOT_READY", "ERR_ITEM_COOLDOWN", "ERR_SPELL_COOLDOWN", "ERR_ABILITY_COOLDOWN",
    "SPELL_FAILED_NOT_STANDING" }) do
    local text = _G[name] -- not every client has every message
    if text then NOT_NOW[text] = true end
end

function BB:OnUnlockError(message)
    local attempt = self.unlockAttempt
    if not attempt or GetTime() - attempt.time > 1.5 then return end
    if not message or C.IsSecret(message) or NOT_NOW[message] then return end
    self.unlockAttempt = nil
    failedUnlocks[attempt.box .. ":" .. attempt.tool] = true
    local box = select(2, C.GetItemInfo(attempt.box)) or "that box"
    print("|cFF80FF80Bobber Buddy|r: " .. attempt.name .. " couldn't open " .. box .. " (\"" .. message ..
        "\"). I'll try something else on it next time.")
end

---------------------------------------------------------------------------
-- Opening
---------------------------------------------------------------------------
-- Using a bag item here would sell, bank, mail or trade it instead of opening it
local BLOCKING_FRAMES = { "MerchantFrame", "BankFrame", "MailFrame", "TradeFrame", "AuctionFrame",
    "AuctionHouseFrame", "GuildBankFrame" }

local function FreeBagSlots()
    local free = 0
    for bag = 0, LAST_BAG do
        free = free + (C.GetContainerNumFreeSlots(bag) or 0)
    end
    return free
end

-- Why we can't open anything right now, or nil if we can
function BB:WhyCantOpen()
    if InCombatLockdown() then return "you're in combat" end
    if self.lootWindowOpen then
        local stillOpen = (LootFrame and LootFrame:IsShown()) or (GetNumLootItems and GetNumLootItems() > 0)
        if stillOpen then return "a loot window is open" end
        self.lootWindowOpen = false -- the close was missed
    end
    for _, name in ipairs(BLOCKING_FRAMES) do
        local frame = _G[name]
        if frame and frame.IsShown and frame:IsShown() then return "a vendor, bank, mailbox or trade window is open" end
    end
end

-- Builds a macro that opens the next unlocked box you fished up, or (allowUnlock) unlocks
-- the next locked one you have a tool for. nil if there's nothing to do.
function BB:BuildOpenMacro(allowUnlock)
    self.openBlockedReason = self:WhyCantOpen()
    if self.openBlockedReason then return end

    local finds = GetFishingFinds()
    local bagsFull = FreeBagSlots() == 0
    local locked = {}
    for bag = 0, LAST_BAG do
        for slot = 1, C.GetContainerNumSlots(bag) or 0 do
            local itemID, hasLoot, busy = GetSlotInfo(bag, slot)
            if itemID and finds[itemID] and not busy then
                local state, required = BoxState(bag, slot, itemID, hasLoot)
                if state == "locked" then
                    locked[#locked + 1] = { bag = bag, slot = slot, id = itemID, required = required }
                elseif state == "open" and not bagsFull then
                    self:NoteContainerOpened(itemID)
                    return "/use " .. bag .. " " .. slot
                end
            end
        end
    end

    self.openBlockedReason = bagsFull and "your bags are full" or nil
    if not allowUnlock then return end
    for _, box in ipairs(locked) do
        local tool = self:FindUnlockTool(box.id, box.required)
        if tool then
            self.unlockAttempt = { box = box.id, tool = tool.key, name = tool.name, time = GetTime() }
            return tool.macro .. "\n/use " .. box.bag .. " " .. box.slot
        end
    end
    if #locked > 0 and not self.openBlockedReason then
        self.openBlockedReason = "the locked ones need a key, a seaforium charge or Pick Lock"
    end
end

-- The open key found nothing to do: say why (once in a while, not on every press)
function BB:ExplainNothingToOpen()
    if self.lastOpenExplain and GetTime() - self.lastOpenExplain < 3 then return end
    self.lastOpenExplain = GetTime()
    print("|cFF80FF80Bobber Buddy|r: Nothing to open" ..
        (self.openBlockedReason and (" - " .. self.openBlockedReason) or ". Only things you've fished up are opened.") .. ".")
end

---------------------------------------------------------------------------
-- Box contents: what's inside a box you fished up replaces the box in your
-- session list and log (a Mithril chest becomes its cloth, leather and BoEs)
---------------------------------------------------------------------------
-- Our own press is about to open this box (used when the loot window can't say where it came from)
function BB:NoteContainerOpened(boxID)
    self.containerOpenedAt = GetTime()
    self.openingBox = boxID
end

-- Where the open loot window came from: "bag" (an item in your bags) with that item's ID and
-- GUID when the game says, "world" (a bobber, a corpse, a chest on the ground), or nil if it
-- can't tell. Works for boxes you open yourself too, not just ones we open.
local function LootSource()
    if not (GetLootSourceInfo and GetNumLootItems) then return nil end
    for slot = 1, GetNumLootItems() do
        local ok, guid = pcall(GetLootSourceInfo, slot)
        if ok and type(guid) == "string" and not C.IsSecret(guid) then
            if guid:sub(1, 5) ~= "Item-" then return "world" end
            local itemID
            if C_Item and C_Item.GetItemIDByGUID then
                local ok2, id = pcall(C_Item.GetItemIDByGUID, guid)
                if ok2 and type(id) == "number" then itemID = id end
            end
            return "bag", itemID, guid
        end
    end
end

-- The zone to file a box's contents under: where you caught it (this zone if you've caught
-- one here, otherwise wherever you've caught the most)
local function ZoneOfCatch(name)
    local here = BB.cache.lastZone or GetRealZoneText() or "Unknown"
    local zones = BB.db.fishData.zoneData
    if zones[here] and (zones[here][name] or 0) > 0 then return here end
    local best, bestCount
    for zone, fishes in pairs(zones) do
        local count = fishes[name] or 0
        if count > 0 and (not bestCount or count > bestCount) then best, bestCount = zone, count end
    end
    return best or here
end

local replacedBoxes = {} -- box GUIDs already taken out of the log (a box left half-looted reopens)

-- A box you fished up has been opened: take it out of the log and return the zone its contents go to
function BB:ReplaceBoxInLog(boxID, guid)
    local name
    for itemName, itemID in pairs(self.db.fishData.itemIDs) do
        if itemID == boxID then name = itemName break end
    end
    if not name then return nil end
    local zone = ZoneOfCatch(name)
    if guid and replacedBoxes[guid] then return zone end
    if guid then replacedBoxes[guid] = true end
    self:RemoveFishFromDatabase(name, 1, zone)
    return zone
end

function BB:IsContainerLoot()
    return self.containerLootOpen or GetTime() - (self.containerLootClosedAt or 0) < 1
end

function BB:OnLootWindowOpened()
    self.lootWindowOpen = true
    self.lastLootOpened = GetTime()
    local source, boxID, guid = LootSource()
    local ourPress = GetTime() - (self.containerOpenedAt or 0) < 2
    if source == nil and ourPress then source = "bag" end -- this client can't say; trust our own press
    if source == "bag" and not boxID and ourPress then boxID = self.openingBox end
    self.openingBox, self.containerOpenedAt = nil, nil

    self.containerLootOpen = source == "bag"
    self.lootBox, self.lootBoxZone = nil, nil
    -- Only boxes you fished up count; loot from any other bag item is ignored
    if self.containerLootOpen and boxID and GetFishingFinds()[boxID] then
        self.lootBox = boxID
        self.lootBoxZone = self:ReplaceBoxInLog(boxID, guid)
    end
end

-- Something came out of a box you fished up: log it like a catch (no extra catch is counted
-- for the skill estimate - the box was the catch)
function BB:AddBoxContents(name, quantity, itemID)
    if not self.lootBox then return end
    self:AddFishToDatabase(name, quantity, self.lootBoxZone, itemID)
    self:ShowCatchPopup("box", name, quantity, itemID, (BB.compat.GetItemInfo(self.lootBox)) or "a box")
end

function BB:AddBoxCoins(copper)
    if self.lootBox then self:AddFishingMoney(copper) end
end

function BB:OnLootWindowClosed()
    self.lootWindowOpen = false
    if self.containerLootOpen then self.containerLootClosedAt = GetTime() end
    self.containerLootOpen = false
end

---------------------------------------------------------------------------
-- Opening by itself (WoW Forever only)
---------------------------------------------------------------------------
-- Retail blocks this (and shows a "blocked an action" warning), so it's only offered on Forever
function BB:CanAutoOpen()
    local interface = select(4, GetBuildInfo())
    return interface ~= nil and interface < 20000
end

local autoTried = {} -- "bag:slot:itemID" -> time, so a box that won't open isn't hammered
local AUTO_ANSWER_TIME = 2  -- seconds for a loot window to appear after we open something
local AUTO_FAILS_TO_WARN = 3

-- Why auto-open won't open anything right now, or nil if it would try
function BB:WhyNoAutoOpen()
    if not self.db then return "not loaded yet" end
    if not self:GetSetting("autoOpenBoxes") then return "the \"open by themselves\" option is off" end
    if not self:CanAutoOpen() then return "this game version doesn't allow it (interface " .. tostring(select(4, GetBuildInfo())) .. ")" end
    local why = self:WhyCantOpen()
    if why then return why end
    if UnitCastingInfo("player") or UnitChannelInfo("player") then return "you're casting (or fishing)" end
    if self.reelMode then return "the bobber is out (reel mode)" end
    if self:IsEating() then return "you're eating or drinking" end
    local free, need = FreeBagSlots(), self:GetSetting("autoOpenMinFreeSlots") or 3
    if free < need then return "only " .. free .. " free bag slots (the option needs " .. need .. ")" end
end

function BB:TryAutoOpen()
    if self:WhyNoAutoOpen() then return end
    local finds = GetFishingFinds()
    for bag = 0, LAST_BAG do
        for slot = 1, C.GetContainerNumSlots(bag) or 0 do
            local itemID, hasLoot, busy = GetSlotInfo(bag, slot)
            local tryKey = bag .. ":" .. slot .. ":" .. tostring(itemID)
            if itemID and hasLoot and not busy and finds[itemID]
                and GetTime() - (autoTried[tryKey] or 0) > 10 and BoxState(bag, slot, itemID, hasLoot) == "open" then
                autoTried[tryKey] = GetTime()
                self:NoteContainerOpened(itemID)
                local sentAt = GetTime()
                self.lastAutoOpen = { time = sentAt, itemID = itemID }
                C.UseContainerItem(bag, slot)
                -- The game may ignore it (a client that only lets a key press open things): notice
                C_Timer.After(AUTO_ANSWER_TIME, function()
                    if (BB.lastLootOpened or 0) >= sentAt then
                        BB.autoOpenFails = 0
                        BB.lastAutoOpen.result = "opened"
                        return
                    end
                    BB.lastAutoOpen.result = "nothing happened"
                    BB.autoOpenFails = (BB.autoOpenFails or 0) + 1
                    if BB.autoOpenFails >= AUTO_FAILS_TO_WARN and not BB.warnedAutoOpen then
                        BB.warnedAutoOpen = true
                        print("|cFF80FF80Bobber Buddy|r: The game isn't opening boxes for me any more (" ..
                            BB.autoOpenFails .. " tries, no loot window). It may only allow it from a key press " ..
                            "now: the fishing key and the \"Open a box\" key still open them. /bb open shows more.")
                    end
                end)
                return -- one at a time; the bag update afterwards opens the next
            end
        end
    end
end

local pending = false
local function ScheduleAutoOpen()
    if pending then return end
    pending = true
    C_Timer.After(0.5, function()
        pending = false
        BB:TryAutoOpen()
    end)
end

local watcher = CreateFrame("Frame")
watcher:RegisterEvent("BAG_UPDATE_DELAYED")
watcher:RegisterEvent("LOOT_CLOSED")
watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
watcher:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
watcher:RegisterEvent("ADDON_ACTION_BLOCKED")
watcher:RegisterEvent("ADDON_ACTION_FORBIDDEN")
watcher:SetScript("OnEvent", function(_, event, addon)
    if event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        -- This client doesn't allow it after all: stop trying, and say so once
        if addon == BB.name and BB.db and BB:GetSetting("autoOpenBoxes") then
            BB:SetSetting("autoOpenBoxes", false)
            print("|cFF80FF80Bobber Buddy|r: This game client won't let addons open boxes by themselves, " ..
                "so I've turned that off. The fishing key and the \"Open a box\" key still work.")
        end
        return
    end
    ScheduleAutoOpen()
end)

-- /bb open: what auto-open sees, and why it isn't opening
function BB:PrintOpenStatus()
    print("|cFF80FF80Bobber Buddy opening:|r")
    print("  Client: " .. (select(1, GetBuildInfo()) or "?") .. " build " .. (select(2, GetBuildInfo()) or "?") ..
        ", interface " .. tostring(select(4, GetBuildInfo())))
    local why = self:WhyNoAutoOpen()
    print("  Open by themselves: " .. (why and ("|cFFFF8040not now - " .. why .. "|r") or "|cFF40FF40ready|r"))
    local finds, found = GetFishingFinds(), 0
    for bag = 0, LAST_BAG do
        for slot = 1, C.GetContainerNumSlots(bag) or 0 do
            local itemID, hasLoot, busy = GetSlotInfo(bag, slot)
            if itemID and finds[itemID] then
                local state = BoxState(bag, slot, itemID, hasLoot)
                if state or hasLoot then
                    found = found + 1
                    local name = C.GetItemInfo(itemID) or ("item " .. itemID)
                    print(string.format("  Bag %d slot %d: %s - %s%s%s", bag, slot, name, state or "no state",
                        hasLoot and ", has loot" or ", no loot flag", busy and ", busy" or ""))
                end
            end
        end
    end
    if found == 0 then print("  Nothing you've fished up that can be opened is in your bags.") end
    local last = self.lastAutoOpen
    if last then
        print(string.format("  Last try: %s, %ds ago: %s", C.GetItemInfo(last.itemID) or last.itemID,
            GetTime() - last.time, last.result or "waiting"))
    end
    if (self.autoOpenFails or 0) > 0 then print("  Tries in a row with no loot window: " .. self.autoOpenFails) end
end
