--[[
    BobberBuddy - Hide UI while fishing
    Casting fades the interface out (Bobber Buddy's own windows stay). It comes back when you've stopped fishing for a while, enter
    combat or put the pole away. Only transparency changes (never Show/Hide), so it's safe to undo
    at any moment and key bindings keep working.
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy

local MAINHAND = INVSLOT_MAINHAND or 16

-- What each choice leaves on screen
local KEEP = {
    all = {},
    minimap = { "MinimapCluster", "Minimap" },
    auras = { "MinimapCluster", "Minimap", "BuffFrame", "DebuffFrame", "TemporaryEnchantFrame" },
}

-- With boxes opening by themselves and auto loot on, the catch pop-up shows what you got and the
-- loot window has nothing for you to do
local function LootWindowUnneeded()
    return BB:CanAutoOpen() and BB:GetSetting("autoOpenBoxes") and not BB.warnedAutoOpen
        and GetCVarBool("autoLootDefault")
end

local LOOT_STUCK = 1.5 -- seconds a loot window stays open before something in it needs you
local lootCount = 0    -- changes whenever a loot window opens or closes

BB.HIDE_UI_CHOICES = {
    { "Everything except minimap, buffs and debuffs", "auras" },
    { "Everything except minimap", "minimap" },
    { "Everything", "all" },
    { "Off", "off" },
}

-- Bobber Buddy's own things never hide: they're marked to ignore the fading as they're made
local ours = {}

function BB:KeepVisibleWhileFishing(frame)
    if not (frame and frame.SetIgnoreParentAlpha) then return end
    ours[frame] = true
    frame:SetIgnoreParentAlpha(true)
end

-- The tracker and the fishing log (this file loads before either is made)
hooksecurefunc(BB.Window, "Create", function(_, name) BB:KeepVisibleWhileFishing(_G[name]) end)

local hidden       -- while hidden: { alpha = UIParent's alpha before, kept = { [frame] = was ignoring } }
local restoreToken = 0

function BB:ShowUIAfterFishing()
    restoreToken = restoreToken + 1 -- forget any countdown
    if not hidden then return end
    UIParent:SetAlpha(hidden.alpha)
    for frame, was in pairs(hidden.kept) do pcall(frame.SetIgnoreParentAlpha, frame, was) end
    GameTooltip:SetIgnoreParentAlpha(false)
    hidden = nil
end

local function Keep(name)
    local frame = _G[name]
    if frame and frame.SetIgnoreParentAlpha and hidden.kept[frame] == nil then
        local was = frame:IsIgnoringParentAlpha()
        if pcall(frame.SetIgnoreParentAlpha, frame, true) then hidden.kept[frame] = was end
    end
end

local function HideUI()
    restoreToken = restoreToken + 1
    local keep = KEEP[BB:GetSetting("hideUIMode")]
    if hidden or not keep or InCombatLockdown() then return end
    hidden = { alpha = UIParent:GetAlpha(), kept = {} }
    for _, name in ipairs(keep) do Keep(name) end
    if not LootWindowUnneeded() then Keep("LootFrame") end
    UIParent:SetAlpha(0)
end

-- (Re)start the countdown to bringing the interface back
local function StartCountdown()
    if not hidden then return end
    restoreToken = restoreToken + 1
    local token = restoreToken
    C_Timer.After(BB:GetSetting("hideUIDelay") or 10, function()
        if token ~= restoreToken then return end
        -- Still eating or putting a lure on: that's part of fishing, so keep waiting
        if UnitCastingInfo("player") or UnitChannelInfo("player") or BB:IsEating() then
            StartCountdown()
        else
            BB:ShowUIAfterFishing()
        end
    end)
end

-- A press of either fishing key (to eat, lure or cast) means you haven't stopped
local function OnFishingKey()
    if hidden and not UnitChannelInfo("player") then StartCountdown() end
end

-- Tooltips for our own windows and minimap button show too; everyone else's stay hidden
local function IsOurs(frame)
    while frame do
        if ours[frame] then return true end
        frame = frame.GetParent and frame:GetParent()
    end
    return false
end

hooksecurefunc(GameTooltip, "SetOwner", function(tooltip, owner)
    if not hidden then return end
    local ok, mine = pcall(IsOurs, owner)
    tooltip:SetIgnoreParentAlpha(ok and mine)
end)

-- You'd be typing or clicking blind in these, so opening one brings the interface back
local hooked = {}
local function HookWindows()
    local function Hook(frame, script)
        if frame and not hooked[frame] then
            hooked[frame] = true
            frame:HookScript(script, function() BB:ShowUIAfterFishing() end)
        end
    end
    Hook(GameMenuFrame, "OnShow")
    Hook(SettingsPanel, "OnShow")
    Hook(WorldMapFrame, "OnShow")
    for i = 1, NUM_CHAT_WINDOWS or 10 do Hook(_G["ChatFrame" .. i .. "EditBox"], "OnEditFocusGained") end
end

-- Opening your bags (B, a bag button) goes through these, whichever bag addon draws them
local function HookBags()
    for _, name in ipairs({ "ToggleAllBags", "ToggleBackpack", "ToggleBag", "OpenAllBags", "OpenBackpack", "OpenBag" }) do
        if type(_G[name]) == "function" then
            hooksecurefunc(name, function() BB:ShowUIAfterFishing() end)
        end
    end
end

local watcher = CreateFrame("Frame")
watcher:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_START", "player")
watcher:RegisterUnitEvent("UNIT_SPELLCAST_CHANNEL_STOP", "player")
watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
watcher:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
watcher:RegisterEvent("PLAYER_LOGIN")
watcher:RegisterEvent("LOOT_OPENED")
watcher:RegisterEvent("LOOT_CLOSED")
watcher:SetScript("OnEvent", function(_, event, arg1, _, spellID)
    if event == "PLAYER_LOGIN" then
        HookWindows()
        HookBags()
        hooksecurefunc(BB, "PrepareButton", OnFishingKey)
        hooksecurefunc(BB, "PrepareRaceButton", OnFishingKey)
    elseif event == "UNIT_SPELLCAST_CHANNEL_START" then
        if BB:IsFishingSpell(spellID) then
            HookWindows() -- some of these only exist once first used
            HideUI()
        end
    elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
        if BB:IsFishingSpell(spellID) then StartCountdown() end
    elseif event == "LOOT_OPENED" then
        -- Still open after a moment (full bags, a roll or a bind to confirm): show it
        lootCount = lootCount + 1
        local this = lootCount
        C_Timer.After(LOOT_STUCK, function()
            if this == lootCount and hidden and not InCombatLockdown() then Keep("LootFrame") end
        end)
    elseif event == "LOOT_CLOSED" then
        lootCount = lootCount + 1
    elseif event == "PLAYER_REGEN_DISABLED" then
        BB:ShowUIAfterFishing() -- this comes just before combat locks protected frames
    elseif event == "PLAYER_EQUIPMENT_CHANGED" then
        if arg1 == MAINHAND and not BB:IsFishingPoleEquipped() then BB:ShowUIAfterFishing() end
    end
end)
