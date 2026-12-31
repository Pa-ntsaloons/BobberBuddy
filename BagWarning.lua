--[[
    BobberBuddy - Low bag space warning
    A message near the top of the screen (the bobber sits lower, around the middle) while you're
    fishing: when free slots drop to your limit, and again each time one more fills.
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy

local SHOW_FOR = 4        -- seconds before it starts to fade
local STILL_FISHING = 30  -- seconds after a cast that looting still counts as fishing

local frame
local warnedAt -- free slots at the last warning (nil: not low)

-- General bags only, like the tracker: a profession bag won't take your catch
local function FreeSlots()
    local Free = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
    local free = 0
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local n, family = Free(bag)
        if n and (family or 0) == 0 then free = free + n end
    end
    return free
end

local function Create()
    local f = CreateFrame("Frame", "BobberBuddyBagWarning", UIParent)
    BB:KeepVisibleWhileFishing(f)
    f:SetSize(600, 40)
    f:SetPoint("TOP", UIParent, "TOP", 0, -140)
    f:SetFrameStrata("HIGH")
    f:EnableMouse(false)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    f.text:SetPoint("CENTER")
    f:Hide()
    f:SetScript("OnUpdate", function(self)
        local age = GetTime() - self.shownAt
        if age > SHOW_FOR + 1 then self:Hide()
        else self:SetAlpha(math.min(1, SHOW_FOR + 1 - age)) end
    end)
    return f
end

local function Show(free)
    frame = frame or Create()
    -- Red at one slot or none, caution yellow above that
    local color = free <= 1 and "|cFFFF2020" or "|cFFFFD100"
    if free == 0 then
        frame.text:SetText(color .. "Bags are full!|r")
    else
        frame.text:SetText(color .. "Bag space low: " .. free .. (free == 1 and " slot" or " slots") .. " free|r")
    end
    frame.shownAt = GetTime()
    frame:SetAlpha(1)
    frame:Show()
end

local function Check(casting)
    local limit = BB.db and BB:GetSetting("bagWarnSlots") or 0
    local free = FreeSlots()
    if limit <= 0 or free > limit then
        warnedAt = nil
        if frame then frame:Hide() end
        return
    end
    -- Full bags are worth saying on every cast
    if not warnedAt or free < warnedAt or (casting and free == 0) then Show(free) end
    warnedAt = free
end

local watcher = CreateFrame("Frame")
watcher:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
watcher:RegisterEvent("BAG_UPDATE_DELAYED")
watcher:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "UNIT_SPELLCAST_CHANNEL_START" then
        if BB:IsFishingSpell(spellID) then Check(true) end
    elseif UnitChannelInfo("player") or GetTime() - (BB.lastFishingStop or -STILL_FISHING) < STILL_FISHING then
        Check(false)
    end
end)
