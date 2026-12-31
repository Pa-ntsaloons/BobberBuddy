--[[
    BobberBuddy - Fishing Gear Module
    Finds fishing gear (pole, clothes, trinkets) and fishing-buff food/drink
    by reading item tooltips, so new or Forever-only items work without a list.
    Remembers what you were wearing so you can swap back.
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy
local C = BB.compat

C.EquipItemByName = (C_Item and C_Item.EquipItemByName) or EquipItemByName
C.GetItemSpell = (C_Item and C_Item.GetItemSpell) or GetItemSpell

-- Equip location -> inventory slots it can go in
local SLOT_GROUPS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
}
local MAINHAND, OFFHAND = INVSLOT_MAINHAND or 16, INVSLOT_OFFHAND or 17
-- Restore weapons first, then armor
local RESTORE_ORDER = { MAINHAND, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15 }

-- Fallback bonuses for items whose tooltip can't be read yet
local KNOWN_GEAR = {
    [6256]  = 0,  -- Fishing Pole
    [12225] = 3,  -- Blump Family Fishing Pole
    [6365]  = 5,  -- Strong Fishing Pole
    [6366]  = 15, -- Darkwood Fishing Pole
    [6367]  = 20, -- Big Iron Fishing Pole
    [19022] = 25, -- Nat Pagle's Extreme Angler FC-5000
    [19970] = 35, -- Arcanite Fishing Pole
    [19972] = 5,  -- Lucky Fishing Hat
    [19969] = 5,  -- Nat Pagle's Extreme Anglin' Boots
    [33820] = 5,  -- Weather-Beaten Fishing Hat
}
local KNOWN_BUFF_ITEMS = {
    [34832] = 10, -- Captain Rumsey's Lager
}

---------------------------------------------------------------------------
-- Tooltip reading
---------------------------------------------------------------------------
local scanTip
local function GetTooltipLines(itemID)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local data = C_TooltipInfo.GetItemByID(itemID)
        for _, line in ipairs(data and data.lines or {}) do
            if line.leftText and not C.IsSecret(line.leftText) then
                lines[#lines + 1] = line.leftText
            end
        end
    else
        scanTip = scanTip or CreateFrame("GameTooltip", "BobberBuddyScanTip", nil, "GameTooltipTemplate")
        scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
        scanTip:ClearLines()
        scanTip:SetItemByID(itemID)
        for i = 1, scanTip:NumLines() do
            local fs = _G["BobberBuddyScanTipTextLeft" .. i]
            local text = fs and fs:GetText()
            if text then lines[#lines + 1] = text end
        end
        scanTip:Hide()
    end
    return lines
end

BB.GetItemTooltipLines = GetTooltipLines

-- The same for an item in a bag slot (shows that item's own state, e.g. "Locked")
function BB.GetBagItemTooltipLines(bag, slot)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetBagItem then
        local data = C_TooltipInfo.GetBagItem(bag, slot)
        for _, line in ipairs(data and data.lines or {}) do
            if line.leftText and not C.IsSecret(line.leftText) then lines[#lines + 1] = line.leftText end
        end
    else
        scanTip = scanTip or CreateFrame("GameTooltip", "BobberBuddyScanTip", nil, "GameTooltipTemplate")
        scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
        scanTip:ClearLines()
        scanTip:SetBagItem(bag, slot)
        for i = 1, scanTip:NumLines() do
            local fs = _G["BobberBuddyScanTipTextLeft" .. i]
            local text = fs and fs:GetText()
            if text then lines[#lines + 1] = text end
        end
        scanTip:Hide()
    end
    return lines
end

local function StartsWith(text, prefix)
    return text:sub(1, #prefix) == prefix
end

-- The number that goes with "Fishing": "+5 Fishing", "Fishing +5", "Fishing skill by 10"
local function FishingAmount(lower, pos)
    local head = lower:sub(1, pos - 1)
    -- A number right before the word: "+5 Fishing", "gain 15 Fishing skill for 30 min"
    local adjacent = head:match("(%d+)%s*$")
    if adjacent then return tonumber(adjacent) end
    local before = head:match("(%d+)%D*$")
    local after = lower:sub(pos):match("^%D*(%d+)")
    -- Then a "+N" a little before the word, otherwise the first number after it
    if before and head:match("%+%s*" .. before .. "%D*$") then
        return tonumber(before)
    end
    return tonumber(after or before)
end

local function ParseDuration(lower)
    local hours = lower:match("(%d+)%s*hour")
    if hours then return tonumber(hours) * 3600 end
    local mins = lower:match("(%d+)%s*min")
    if mins then return tonumber(mins) * 60 end
end

local infoCache = {}

-- Returns { equip = bonus when worn, use = bonus when used, duration, isLure }
function BB:GetFishingInfo(itemID)
    if infoCache[itemID] then return infoCache[itemID] end

    local info = { equip = KNOWN_GEAR[itemID] or 0, use = KNOWN_BUFF_ITEMS[itemID] or 0 }
    if self.LURES[itemID] then
        info.isLure = true
        return info
    end

    local lines = GetTooltipLines(itemID)
    local fishing = self:GetFishingSpellName():lower()
    local equipPrefix = (ITEM_SPELL_TRIGGER_ONEQUIP or "Equip:"):lower()
    local usePrefix = (ITEM_SPELL_TRIGGER_ONUSE or "Use:"):lower()

    for _, text in ipairs(lines) do
        local lower = text:lower()
        local pos = lower:find(fishing, 1, true)
        if pos then
            local amount = FishingAmount(lower, pos)
            if amount and StartsWith(lower, usePrefix) then
                if lower:find("teach", 1, true) or lower:find("learn", 1, true) then
                    -- a recipe or skill book, not a buff
                elseif lower:find("pole", 1, true) or lower:find("applied", 1, true) then
                    info.isLure = true -- a lure we don't know yet; leave it to the lure logic
                    self.LURES[itemID] = amount
                else
                    info.use = math.max(info.use, amount)
                    info.duration = ParseDuration(lower:sub(pos))
                end
            elseif amount and (StartsWith(lower, equipPrefix) or lower:match("^%+%d")) then
                info.equip = math.max(info.equip, amount)
            end
        end
    end

    -- Only cache once the tooltip has actually loaded
    if #lines > 1 then infoCache[itemID] = info end
    return info
end

function BB:IsFishingGear(itemID)
    return itemID ~= nil and (self:IsFishingPole(itemID) or self:GetFishingInfo(itemID).equip > 0)
end

---------------------------------------------------------------------------
-- Gear swapping
---------------------------------------------------------------------------
-- Remember what was in a slot before we put fishing gear there (only the first time)
local function SaveSlot(slot)
    local saved = BB.db.savedGear
    if saved[slot] ~= nil then return end
    local current = GetInventoryItemID("player", slot)
    if current and not BB:IsFishingGear(current) then
        saved[slot] = GetInventoryItemLink("player", slot)
    end
end

-- Gear we can actually wear: level requirement met and not refused earlier this session
function BB:CanWear(itemID)
    return not self.failedLures[itemID] and self:MeetsLevel(itemID)
end

-- Builds a macro that equips everything better than what's worn, or nil if nothing to do.
-- Also returns { {slot, id}, ... } so the swap can be checked afterwards.
-- includeGear: put on clothes/rings/trinkets even if the setting is off (the tracker's gear button)
-- poleOnly: just the pole, nothing else (the race key)
function BB:BuildGearMacro(includeGear, poleOnly)
    local lines, attempts = {}, {}

    -- No pole in your hands means you're in your normal outfit: forget anything saved from an
    -- earlier fishing trip, so what gets saved now is what you're wearing today
    if not self:IsFishingPoleEquipped() then wipe(self.db.savedGear) end

    -- Pole (always, so you can cast at all)
    local bestPole, bestPoleScore = nil, -1
    self.ForEachBagItem(function(itemID)
        if self:IsFishingPole(itemID) and self:CanWear(itemID) then
            local score = self:GetFishingInfo(itemID).equip
            if score > bestPoleScore then bestPole, bestPoleScore = itemID, score end
        end
    end)
    local current = GetInventoryItemID("player", MAINHAND)
    local currentScore = self:IsFishingPole(current) and self:GetFishingInfo(current).equip or -1
    if bestPole and bestPoleScore > currentScore then
        SaveSlot(MAINHAND)
        SaveSlot(OFFHAND)
        lines[#lines + 1] = "/equip item:" .. bestPole
        attempts[#attempts + 1] = { slot = MAINHAND, id = bestPole }
    end

    -- Clothes, rings, trinkets
    if not poleOnly and (includeGear or self:GetSetting("enableFishingGear")) then
        local candidates = {} -- equipLoc -> { {id, bonus}, ... }
        self.ForEachBagItem(function(itemID)
            local _, _, _, equipLoc = C.GetItemInfoInstant(itemID)
            if SLOT_GROUPS[equipLoc] and self:CanWear(itemID) then
                local bonus = self:GetFishingInfo(itemID).equip
                if bonus > 0 then
                    candidates[equipLoc] = candidates[equipLoc] or {}
                    table.insert(candidates[equipLoc], { id = itemID, bonus = bonus })
                end
            end
        end)

        for equipLoc, list in pairs(candidates) do
            table.sort(list, function(a, b) return a.bonus > b.bonus end)
            -- Current bonus in each slot this item type can use
            local slotBonus = {}
            for _, slot in ipairs(SLOT_GROUPS[equipLoc]) do
                local worn = GetInventoryItemID("player", slot)
                slotBonus[slot] = worn and self:GetFishingInfo(worn).equip or 0
            end
            -- Put each candidate into the weakest slot it beats
            for _, cand in ipairs(list) do
                local weakest
                for slot, bonus in pairs(slotBonus) do
                    if not weakest or bonus < slotBonus[weakest] then weakest = slot end
                end
                if weakest and cand.bonus > slotBonus[weakest] then
                    SaveSlot(weakest)
                    lines[#lines + 1] = "/equipslot " .. weakest .. " item:" .. cand.id
                    attempts[#attempts + 1] = { slot = weakest, id = cand.id }
                    slotBonus[weakest] = cand.bonus
                end
            end
        end
    end

    if #lines > 0 then return table.concat(lines, "\n"), attempts end
end

-- Gear can't change in combat or while a cast or fishing channel is going
function BB:CanSwapGear()
    if InCombatLockdown() then
        print("|cFF80FF80Bobber Buddy|r: Can't change gear in combat.")
        return false
    end
    if UnitChannelInfo("player") or UnitCastingInfo("player") then
        print("|cFF80FF80Bobber Buddy|r: Can't change gear while you're fishing or casting. Try again once your bobber is gone.")
        return false
    end
    return true
end

local function ItemIDOf(item)
    if type(item) == "number" then return item end
    return item and (tonumber(item:match("item:(%d+)")) or C.GetItemInfoInstant(item))
end

local GetItemCount = (C_Item and C_Item.GetItemCount) or GetItemCount

-- Still carrying it? (sold, banked or mailed items can't go back on)
local function HaveItem(item)
    local id = ItemIDOf(item)
    return id ~= nil and (GetItemCount(id) or 0) > 0
end

function BB:RestoreGear()
    if not self:CanSwapGear() then return end
    local saved = self.db.savedGear
    local swapped = false

    -- Forget saved items you no longer have, so they don't block swapping back forever
    for slot, item in pairs(saved) do
        if not HaveItem(item) then saved[slot] = nil end
    end
    local normal = self.db.normalWeapons
    if normal[MAINHAND] and not HaveItem(normal[MAINHAND]) then normal[MAINHAND] = nil end
    if normal[OFFHAND] and not HaveItem(normal[OFFHAND]) then normal[OFFHAND] = nil end
    local expected = {} -- slot -> item we asked for, checked a moment later

    -- Weapons: if a pole is in your hands, put your weapons back. Use what we saved
    -- when the pole went on, or else the last weapons we saw you wearing.
    if self:IsFishingPole(GetInventoryItemID("player", MAINHAND)) then
        local mainhand = saved[MAINHAND] or normal[MAINHAND]
        local offhand = saved[OFFHAND] or (not saved[MAINHAND] and normal[OFFHAND]) or nil
        if mainhand then
            -- Both in the same moment, like a /equipslot weapon-swap macro;
            -- the game won't allow it from a timer afterwards.
            C.EquipItemByName(mainhand, MAINHAND)
            if offhand then C.EquipItemByName(offhand, OFFHAND) end
            swapped = true
            expected[MAINHAND] = mainhand
        end
    end

    -- Armor: only put back slots that still hold fishing gear (you may have changed things yourself)
    for _, slot in ipairs(RESTORE_ORDER) do
        local item = saved[slot]
        if slot ~= MAINHAND and item then
            local current = GetInventoryItemID("player", slot)
            if current == nil or self:IsFishingGear(current) then
                C.EquipItemByName(item, slot)
                swapped = true
                expected[slot] = item
            else
                saved[slot] = nil -- you've put something else on there yourself; leave it
            end
        end
    end

    if not swapped then
        print("|cFF80FF80Bobber Buddy|r: Nothing to swap back.")
        return
    end

    -- Only say it worked once the items are really on; keep anything that didn't go on saved
    -- so the next try puts it back
    C_Timer.After(1, function()
        local failed = 0
        for slot, item in pairs(expected) do
            if GetInventoryItemID("player", slot) == ItemIDOf(item) then
                if saved[slot] == item then saved[slot] = nil end
                if slot == MAINHAND then saved[OFFHAND] = nil end
            else
                failed = failed + 1
            end
        end
        if failed == 0 then
            print("|cFF80FF80Bobber Buddy|r: Swapped back to your normal gear.")
        else
            print("|cFF80FF80Bobber Buddy|r: |cFFFF4040Couldn't swap " .. failed .. " item(s) back.|r Try again in a moment.")
        end
        if BB.UpdateGearButton then BB:UpdateGearButton() end
    end)
end

-- Remember your real weapons whenever they change, so we can always put them back
-- (even if the pole went on by hand). Read a moment later, once both hands have settled.
local function SnapshotWeapons()
    if not BB.db then return end
    local mainhand = GetInventoryItemID("player", MAINHAND)
    if mainhand and not BB:IsFishingPole(mainhand) then
        BB.db.normalWeapons[MAINHAND] = GetInventoryItemLink("player", MAINHAND)
        BB.db.normalWeapons[OFFHAND] = GetInventoryItemLink("player", OFFHAND) or false
    end
end

local weaponWatcher = CreateFrame("Frame")
weaponWatcher:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
weaponWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
weaponWatcher:SetScript("OnEvent", function(_, event, slot)
    if event == "PLAYER_ENTERING_WORLD" or slot == MAINHAND or slot == OFFHAND then
        C_Timer.After(1, SnapshotWeapons)
    end
end)

---------------------------------------------------------------------------
-- Fishing buff food and drink
---------------------------------------------------------------------------
local function GetPlayerAura(spellID)
    if spellID and C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
        return C_UnitAuras.GetPlayerAuraBySpellID(spellID)
    end
end

function BB:IsBuffItemActive(itemID)
    local _, spellID = C.GetItemSpell(itemID)
    if GetPlayerAura(spellID) then return true end
    -- Food gives "Well Fed" (a different aura) after you finish eating, so also
    -- trust our own record of when we last used it
    local used = self.db.buffUsed[itemID]
    local duration = self:GetFishingInfo(itemID).duration or 600
    return used ~= nil and time() - used < duration
end

-- Names of the "sitting and eating/drinking" auras, in your game's language
local eatingNames
local function GetEatingNames()
    if not eatingNames then
        eatingNames = { Food = true, Drink = true, ["Food & Drink"] = true, Refreshment = true }
        for _, spellID in ipairs({ 433, 430 }) do -- Food, Drink
            local name = C.GetSpellName(spellID)
            if name and not C.IsSecret(name) then eatingNames[name] = true end
        end
    end
    return eatingNames
end

-- The eating aura is short (about 30 seconds); a long aura from the same item is the buff itself
local EATING_MAX_DURATION = 35

local function AuraIsEating(name, duration, spellID, pending)
    if C.IsSecret(name) then name = nil end
    if C.IsSecret(spellID) then spellID = nil end
    if name and GetEatingNames()[name] then return true end
    if not pending then return false end
    local matches = (pending.spellID ~= nil and spellID == pending.spellID)
        or (pending.spellName ~= nil and name == pending.spellName)
    if not matches then return false end
    -- Duration the game won't show us: assume eating, so the key never stands you up by mistake
    if duration == nil or C.IsSecret(duration) then return true end
    return duration > 0 and duration <= EATING_MAX_DURATION
end

-- When a timed aura went on (GetTime() scale), or nil if the game won't say
local function AuraStart(expires, duration)
    if C.IsSecret(expires) or C.IsSecret(duration) or not expires or not duration then return nil end
    if expires == 0 or duration == 0 then return nil end
    return expires - duration
end

-- Reads every buff; secret (hidden) values make comparisons error, so callers wrap this in pcall.
-- Returns whether you're eating, and when the latest eating aura started (nil if unknown)
local function ScanForEating(pending)
    local eating, started = false, nil
    local function see(name, duration, spellID, expires)
        if not AuraIsEating(name, duration, spellID, pending) then return end
        eating = true
        local start = AuraStart(expires, duration)
        if start and (not started or start > started) then started = start end
    end
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
            local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
            if not aura then break end
            see(aura.name, aura.duration, aura.spellId, aura.expirationTime)
        end
    elseif UnitBuff then
        for i = 1, 40 do
            local name, _, _, _, duration, expires, _, _, _, spellID = UnitBuff("player", i)
            if not name then break end
            see(name, duration, spellID, expires)
        end
    end
    return eating, started
end

-- Between the food press and the game confirming it (the item's cast succeeding and your buffs
-- updating) a press could still stand you up, so that moment counts as eating. It normally lasts
-- about your latency; this is only the longest we'll wait if the confirmation never comes.
local EATING_CONFIRM_TIMEOUT = 1

-- Sitting and eating or drinking anything (ours or food you ate yourself)? Don't interrupt it.
function BB:IsEating()
    local pending = self.pendingBuff
    if pending and not pending.settled and GetTime() - pending.time < EATING_CONFIRM_TIMEOUT then
        return true
    end
    -- Food can't be eaten in combat, and buff details are hidden from addons there
    if InCombatLockdown() then return false end
    local ok, eating, started = pcall(ScanForEating, pending)
    if not (ok and eating) then return false end
    -- The fishing buff arrives a few seconds into a meal and stays if you stand up, so once it's on
    -- there's nothing left to wait for. A buff that went on since you sat down is this meal's,
    -- however you ate it; an older one you already had doesn't count.
    local need = pending and pending.id and BB:GetFishingInfo(pending.id).use
    local now = GetTime()
    for _, buff in ipairs(BB:GetFishingBuffs(BB:GetFishingSpellName():lower())) do
        if not buff.eating then
            if started and buff.applied and buff.applied >= started - 1 then return false end
            -- Start times unreadable: go by the food the key used
            if need and buff.amount >= need and (not buff.expires or buff.expires - now > 60) then return false end
        end
    end
    return true
end

-- How much time a lure or buff needs left to cover your next cast. Fish rarely bite near the
-- end of a cast, so once you've made a few catches this is how late your bites usually come
-- (the 90th percentile of your recent catches, so one slow reaction doesn't stretch it),
-- otherwise the whole cast. Plus a little time to press the key.
local DEFAULT_CAST_LENGTH = 30
local REBUFF_MARGIN = 3
local MIN_BITES = 5

-- Seconds into a cast your fish usually bite by, and how many catches that's from (nil if too few yet)
function BB:GetLateBite()
    local bites = self.db and self.db.biteTimes
    if not bites or #bites < MIN_BITES then return nil end
    local sorted = {}
    for i, t in ipairs(bites) do sorted[i] = t end
    table.sort(sorted)
    return sorted[math.ceil(#sorted * 0.9)], #sorted
end

function BB:GetRebuffWindow()
    local castLength = self.fishingCastLength or DEFAULT_CAST_LENGTH
    local lateBite = self:GetLateBite()
    return math.min(castLength, lateBite or castLength) + REBUFF_MARGIN
end

-- After trying to put a stronger buff over a weaker one, wait this long before trying that item
-- again (in case the game won't let it replace the one you have)
local UPGRADE_RETRY = 60

local NewBuffCameFrom -- defined below, with the buff-name reader it uses

-- What the fishing key should eat or drink now, or nil:
--  * no fishing buff that will last through your next cast -> your best fishing food
--  * "best buff over existing" on and your best food beats the buff you have -> that food
function BB:FindBuffItem()
    local best, bestBonus = nil, 0
    self.ForEachBagItem(function(itemID)
        local info = self:GetFishingInfo(itemID)
        if not info.isLure and info.use > bestBonus and self:CanUseItem(itemID) then
            best, bestBonus = itemID, info.use
        end
    end)
    if not best then return nil end

    -- No way to read buffs on this client: fall back to when we last used the item
    if not self:CanReadBuffs() then
        if not self:IsBuffItemActive(best) then return best end
        return nil
    end

    local now, window = GetTime(), self:GetRebuffWindow()
    local current = 0 -- strongest fishing buff that will still be on when the next cast ends
    for _, buff in ipairs(self:GetFishingBuffs(self:GetFishingSpellName():lower())) do
        if not buff.eating and (not buff.expires or buff.expires - now > window) then
            current = math.max(current, buff.amount)
        end
    end
    if current == 0 then
        local used = self.db.buffUsed[best]
        local duration = self:GetFishingInfo(best).duration or 600
        if used and time() - used < duration and NewBuffCameFrom(best, window) then return nil end
        if self.buffFound then self.buffFound[best] = nil end
        return best
    end
    if self:GetSetting("buffBestOverExisting") and bestBonus > current then
        local used = self.db.buffUsed[best]
        if not used or time() - used > UPGRADE_RETRY then return best end
    end
end

-- Names of your helpful auras that aren't the short "sitting and eating" one (nil if they can't be read)
local function ReadBuffNames()
    if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) or InCombatLockdown() then return nil end
    local names, eating = {}, GetEatingNames()
    for i = 1, 40 do
        local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
        if not ok or not aura then break end
        local name = aura.name
        if name and not C.IsSecret(name) and not eating[name] then
            local expires = aura.expirationTime
            if C.IsSecret(expires) or not expires or expires == 0 then expires = nil end
            names[name] = expires or true
        end
    end
    return names
end

-- When the tooltip of the buff that came from eating can't be read, a new long aura that wasn't
-- on before we ate still shows the food worked, so the key doesn't eat again
local FALLBACK_SECONDS = 90 -- how long after eating the new buff is looked for
NewBuffCameFrom = function(itemID, window)
    local now = ReadBuffNames()
    if not now then return false end
    local t = GetTime()
    local function Lasting(name)
        local expires = now[name]
        return expires ~= nil and (expires == true or expires - t > window)
    end
    -- Once found, only that buff counts: when it's gone (cancelled, died) the food is needed again
    local found = BB.buffFound and BB.buffFound[itemID]
    if found then
        if Lasting(found) then return true end
        BB.buffFound[itemID] = nil
        return false
    end
    local before = BB.buffBefore and BB.buffBefore[itemID]
    local used = BB.db.buffUsed[itemID]
    if not before or not used or time() - used > FALLBACK_SECONDS then return false end
    for name in pairs(now) do
        if not before[name] and Lasting(name) then
            BB.buffFound = BB.buffFound or {}
            BB.buffFound[itemID] = name
            return true
        end
    end
    return false
end

function BB:MarkBuffUsed(itemID)
    self.buffBefore = self.buffBefore or {}
    self.buffBefore[itemID] = ReadBuffNames()
    if self.buffFound then self.buffFound[itemID] = nil end
    local spellName, spellID = C.GetItemSpell(itemID)
    self.pendingBuff = { id = itemID, spellID = spellID, spellName = spellName, time = GetTime() }
    self.db.buffUsed[itemID] = time()
end

local function IsPendingBuffSpell(pending, spellID)
    if not pending or not spellID or C.IsSecret(spellID) then return false end
    if pending.spellID and spellID == pending.spellID then return true end
    local name = pending.spellName and C.GetSpellName(spellID)
    return name ~= nil and not C.IsSecret(name) and name == pending.spellName
end

-- The food or drink went through: the buff arrives with the next buff update, and from then on
-- the buff itself says whether you're sitting and eating
function BB:OnBuffCastSucceeded(spellID)
    local pending = self.pendingBuff
    if not IsPendingBuffSpell(pending, spellID) then return end
    pending.succeeded = true
    -- The buff update may have come first: if the buff is already on, we're done waiting
    local ok, eating = pcall(ScanForEating, pending)
    local okBuff, buff = pcall(GetPlayerAura, pending.spellID)
    if (ok and eating) or (okBuff and buff ~= nil) then pending.settled = true end
end

function BB:OnPlayerAuraChanged()
    local pending = self.pendingBuff
    if pending and pending.succeeded then pending.settled = true end
end

-- If using the item failed (moved, in combat...), allow trying again
function BB:OnSpellFailed(spellID)
    local pending = self.pendingBuff
    if pending and pending.spellID and spellID == pending.spellID then
        self.db.buffUsed[pending.id] = nil
        self.pendingBuff = nil
    end
end

---------------------------------------------------------------------------
-- Fishing skill breakdown: what each item, lure and buff adds right now
---------------------------------------------------------------------------
local function LinesFromData(data)
    local lines = {}
    for _, line in ipairs(data and data.lines or {}) do
        if line.leftText and not C.IsSecret(line.leftText) then lines[#lines + 1] = line.leftText end
    end
    return lines
end

local function ScanLines(setter)
    scanTip = scanTip or CreateFrame("GameTooltip", "BobberBuddyScanTip", nil, "GameTooltipTemplate")
    scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
    scanTip:ClearLines()
    setter(scanTip)
    local lines = {}
    for i = 1, scanTip:NumLines() do
        local fs = _G["BobberBuddyScanTipTextLeft" .. i]
        local text = fs and fs:GetText()
        if text and not C.IsSecret(text) then lines[#lines + 1] = text end
    end
    scanTip:Hide()
    return lines
end

-- The lure on your pole: its line on the pole's tooltip, e.g. "Fishing Lure (+100 Fishing Skill) (9 min)"
local function GetLureBonus(fishing)
    if not GetWeaponEnchantInfo() then return nil end
    local lines
    if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
        lines = LinesFromData(C_TooltipInfo.GetInventoryItem("player", MAINHAND))
    else
        lines = ScanLines(function(tip) tip:SetInventoryItem("player", MAINHAND) end)
    end
    local equipPrefix = (ITEM_SPELL_TRIGGER_ONEQUIP or "Equip:"):lower()
    for i = 2, #lines do
        local lower = lines[i]:lower()
        local pos = lower:find(fishing, 1, true)
        if pos and not StartsWith(lower, equipPrefix) and not lower:match("^%+%d")
            and (lower:find("lure", 1, true) or lower:find("%(")) then
            local amount = FishingAmount(lower, pos)
            if amount then
                return (lines[i]:match("^(.-)%s*%(") or "Lure"), amount
            end
        end
    end
    return "Lure", nil -- a lure is on but its bonus couldn't be read
end

local function GetAuraLines(index, aura)
    if C_TooltipInfo and C_TooltipInfo.GetUnitBuffByAuraInstanceID and aura.auraInstanceID then
        return LinesFromData(C_TooltipInfo.GetUnitBuffByAuraInstanceID("player", aura.auraInstanceID))
    end
    return ScanLines(function(tip) tip:SetUnitBuff("player", index) end)
end

-- Which lure is on the pole: the one you last applied if its bonus matches, otherwise a lure
-- in your bags with that bonus, otherwise any known lure with that bonus
function BB:IdentifyLure(amount)
    local last = self.db and self.db.lastLureID
    if last and (not amount or self.LURES[last] == amount) then return last end
    if not amount then return nil end
    local found
    self.ForEachBagItem(function(itemID)
        if not found and self.LURES[itemID] == amount then found = itemID end
    end)
    if found then return found end
    for itemID, bonus in pairs(self.LURES) do
        if bonus == amount then return itemID end
    end
end

-- Your buffs that add Fishing skill: { name, amount, icon }. The game hides buff details from
-- addons in combat (and some buffs always), and reading them then is an error, so in combat - or
-- if a read is refused - this keeps the last list it could read.
local lastFishingBuffs = {}
-- spell ID -> Fishing it adds (false = none), so each buff's tooltip is read once, not every press
local buffAmounts = {}
local buffMisses = {} -- spell ID -> when its tooltip last showed no Fishing; read again after a while
local MISS_RETRY = 2

local function AuraFishingAmount(index, aura, fishing)
    local spellID = aura.spellId
    if C.IsSecret(spellID) then spellID = nil end
    if spellID and buffAmounts[spellID] then return buffAmounts[spellID] end
    if spellID and buffAmounts[spellID] == false and GetTime() - (buffMisses[spellID] or 0) < MISS_RETRY then return nil end
    local lines = GetAuraLines(index, aura)
    local amount
    for j = 2, #lines do
        local lower = lines[j]:lower()
        local pos = lower:find(fishing, 1, true)
        amount = pos and FishingAmount(lower, pos)
        if amount then break end
    end
    if spellID and #lines > 1 then
        buffAmounts[spellID] = amount or false
        buffMisses[spellID] = GetTime()
    end
    return amount
end

-- Each fishing buff: { name, amount, icon, expires (GetTime() it runs out, nil if it doesn't),
-- eating (the short "sitting and eating" aura, whose tooltip also mentions the Fishing it will give) }
local function ReadFishingBuffs(fishing)
    local buffs = {}
    for i = 1, 40 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura then break end
        if aura.name and not C.IsSecret(aura.name) then
            local amount = AuraFishingAmount(i, aura, fishing)
            if amount then
                local expires = aura.expirationTime
                if C.IsSecret(expires) or not expires or expires == 0 then expires = nil end
                buffs[#buffs + 1] = { name = aura.name, amount = amount, icon = aura.icon,
                    expires = expires, applied = AuraStart(aura.expirationTime, aura.duration), eating = GetEatingNames()[aura.name] == true }
            end
        end
    end
    return buffs
end

-- /bb buffs: what the key sees when it decides whether to eat
function BB:PrintBuffStatus()
    local function say(t) print(t) end
    say("|cFF80FF80Bobber Buddy buffs:|r")
    if not self:CanReadBuffs() then say("  This client can't read buffs.") return end
    if InCombatLockdown() then say("  In combat: buffs can't be read.") return end
    local fishing = self:GetFishingSpellName():lower()
    local now, window = GetTime(), self:GetRebuffWindow()
    for i = 1, 40 do
        local aura = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
        if not aura then break end
        local name = (aura.name and not C.IsSecret(aura.name)) and aura.name or "?"
        local amount = AuraFishingAmount(i, aura, fishing)
        local expires = aura.expirationTime
        local left = (expires and not C.IsSecret(expires) and expires > 0) and string.format("%.0fs left", expires - now) or "no timer"
        say(string.format("  %s: fishing %s, %s%s", name, amount and ("+" .. amount) or "none", left,
            GetEatingNames()[name] and " (eating aura)" or ""))
    end
    local ok, result = pcall(ReadFishingBuffs, fishing)
    if not ok then
        say("  |cFFFF4040Reading your buffs failed:|r " .. tostring(result))
        say("  (the key then keeps its last list of " .. #lastFishingBuffs .. " fishing buff(s))")
    else
        say("  Fishing buffs the key counts: " .. #result)
        for _, b in ipairs(result) do
            say(string.format("    %s +%d, %s%s", b.name, b.amount,
                b.expires and string.format("%.0fs left", b.expires - now) or "no timer", b.eating and " (eating)" or ""))
        end
    end
    say("  Last list kept by the key: " .. #lastFishingBuffs .. " buff(s)")
    local best, bestBonus
    self.ForEachBagItem(function(itemID)
        local info = self:GetFishingInfo(itemID)
        if not info.isLure and info.use > 0 and (not bestBonus or info.use > bestBonus) then best, bestBonus = itemID, info.use end
    end)
    say("  Best fishing food in bags: " .. (best and (select(1, C.GetItemName and C.GetItemName(best)) or best) .. " (+" .. bestBonus .. ")" or "none") ..
        "; usable: " .. tostring(best and self:CanUseItem(best) or false))
    say("  Setting 'use buff items': " .. tostring(self:GetSetting("enableBuffItems")) ..
        ", best over existing: " .. tostring(self:GetSetting("buffBestOverExisting")))
    local item = self:FindBuffItem()
    say("  Needs to eat now: " .. (item and (C.GetItemName and C.GetItemName(item) or tostring(item)) or "no") ..
        "  (renews with under " .. math.floor(window) .. "s left)")
end

function BB:CanReadBuffs()
    return C_UnitAuras ~= nil and C_UnitAuras.GetAuraDataByIndex ~= nil
end

function BB:GetFishingBuffs(fishing)
    if not self:CanReadBuffs() or InCombatLockdown() then
        return lastFishingBuffs
    end
    local ok, buffs = pcall(ReadFishingBuffs, fishing)
    if ok then lastFishingBuffs = buffs end
    return lastFishingBuffs
end

-- Returns a list of { name, amount, icon, itemID } and their total
function BB:GetFishingSkillBreakdown()
    local list, total = {}, 0
    local fishing = self:GetFishingSpellName():lower()
    local function Add(name, amount, icon)
        if amount and amount ~= 0 then
            list[#list + 1] = { name = name, amount = amount, icon = icon }
            total = total + amount
        end
    end

    -- Worn gear and the pole
    for slot = 1, 17 do
        local itemID = GetInventoryItemID("player", slot)
        if itemID then
            local bonus = self:GetFishingInfo(itemID).equip
            if bonus > 0 then
                local name = C.GetItemInfo(itemID) or ("item " .. itemID)
                Add(name, bonus, GetInventoryItemTexture("player", slot))
                list[#list].itemID = itemID
            end
        end
    end

    -- Lure on the pole
    if self:IsFishingPoleEquipped() then
        local lureName, lureBonus = GetLureBonus(fishing)
        if lureName then
            local lureID = self:IdentifyLure(lureBonus)
            local icon = lureID and select(5, C.GetItemInfoInstant(lureID)) or 136243 -- generic lure icon
            if lureID then lureName = C.GetItemInfo(lureID) or lureName end
            if lureBonus then
                Add(lureName, lureBonus, icon)
            else
                list[#list + 1] = { name = lureName, unknown = true, icon = icon }
            end
            list[#list].itemID = lureID
        end
    end

    -- Buffs (fishing food and drink, and anything else that mentions Fishing)
    for _, buff in ipairs(self:GetFishingBuffs(fishing)) do
        if not buff.eating then Add(buff.name, buff.amount, buff.icon) end -- not yours until you've eaten
    end

    return list, total
end
