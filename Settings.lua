--[[
    BobberBuddy - Settings Module
    Options panel (Game Menu > Options > AddOns > Bobber Buddy)
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy

local function CreateCheckbox(parent, label, tooltip, settingKey, onChange)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    local text = cb.text or cb.Text
    if text then text:SetText(label) end
    cb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tooltip, nil, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", GameTooltip_Hide)
    cb:SetScript("OnClick", function(self)
        BB:SetSetting(settingKey, self:GetChecked() and true or false)
        if onChange then onChange() end
    end)
    cb.settingKey = settingKey
    return cb
end

local function CreateButton(parent, label, onClick)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(170, 24)
    button:SetText(label)
    button:SetScript("OnClick", onClick)
    return button
end

-- A "label  [ KEY ]" row: click the button, press a key, and it's bound (saved like the Key Bindings menu does)
local MODIFIER_KEYS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
    LMETA = true, RMETA = true, UNKNOWN = true }
local MOUSE_KEYS = { LeftButton = "BUTTON1", RightButton = "BUTTON2", MiddleButton = "BUTTON3",
    Button4 = "BUTTON4", Button5 = "BUTTON5" }

local function SaveBindingsNow()
    if SaveBindings and GetCurrentBindingSet then SaveBindings(GetCurrentBindingSet()) end
end

-- Held modifiers in the game's binding order, e.g. "ALT-SHIFT-"
local function ModifierPrefix()
    return (IsAltKeyDown() and "ALT-" or "") .. (IsControlKeyDown() and "CTRL-" or "")
        .. (IsShiftKeyDown() and "SHIFT-" or "")
end

-- A see-through layer over the whole screen, shown ONLY while a binding button is waiting,
-- so a mouse button (or wheel) pressed anywhere is captured - not just on the button itself.
local mouseCatcher
local function GetMouseCatcher()
    if not mouseCatcher then
        mouseCatcher = CreateFrame("Frame", nil, UIParent)
        mouseCatcher:SetAllPoints(UIParent)
        mouseCatcher:SetFrameStrata("FULLSCREEN_DIALOG")
        mouseCatcher:EnableMouse(true)
        mouseCatcher:EnableMouseWheel(true)
        mouseCatcher:Hide()
        mouseCatcher:SetScript("OnMouseDown", function(self, mouseButton)
            if self.onMouse then self.onMouse(mouseButton) end
        end)
        mouseCatcher:SetScript("OnMouseWheel", function(self, delta)
            if self.onWheel then self.onWheel(delta) end
        end)
    end
    return mouseCatcher
end

function BB:CreateKeybindButton(parent, action, labelText)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(440, 24)

    local label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT")
    label:SetWidth(200)
    label:SetJustifyH("LEFT")
    label:SetText(labelText)

    local button = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    button:SetSize(160, 22)
    button:SetPoint("LEFT", label, "RIGHT", 6, 0)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp", "Button4Up", "Button5Up")

    local function Refresh()
        local key = GetBindingKey(action)
        button:SetText(key and GetBindingText and GetBindingText(key) or key or "|cFF808080Not bound|r")
    end

    -- IMPORTANT: the key handler only exists while capturing. A frame with an OnKeyDown
    -- script can take keyboard input away from the game, so it must never linger.
    local function ReleaseKeyboard()
        button:SetScript("OnKeyDown", nil)
        button:EnableKeyboard(false)
        if button.SetPropagateKeyboardInput then button:SetPropagateKeyboardInput(true) end
        local catcher = GetMouseCatcher()
        if catcher.owner == button then
            catcher.owner, catcher.onMouse, catcher.onWheel = nil, nil, nil
            catcher:Hide()
        end
    end

    -- fromKey: we're inside a key press. Release the keyboard on the next frame, so the
    -- key that ended the capture (Escape, or the key you bound) doesn't also reach the game
    -- - otherwise Escape would close the options window.
    local function StopCapture(fromKey)
        button.capturing = false
        button.pendingKey = nil
        button:UnlockHighlight()
        Refresh()
        if fromKey then C_Timer.After(0, ReleaseKeyboard) else ReleaseKeyboard() end
    end

    local function NameOfAction(bindingAction)
        return _G["BINDING_NAME_" .. bindingAction] or bindingAction
    end

    local function Bind(key, fromKey)
        if InCombatLockdown() then
            print("|cFF80FF80Bobber Buddy|r: Can't change key bindings in combat.")
            return StopCapture(fromKey)
        end
        local shown = GetBindingText and GetBindingText(key) or key
        local previous = GetBindingAction(key)

        -- Key already does something else (e.g. W = Move Forward)? Ask before taking it.
        if previous and previous ~= "" and previous ~= action and button.pendingKey ~= key then
            button.pendingKey = key
            button:SetText("|cFFFF8040" .. shown .. " again to replace|r")
            print("|cFF80FF80Bobber Buddy|r: |cFFFFFF00" .. shown .. "|r is already used for |cFFFFFF00" ..
                NameOfAction(previous) .. "|r. Press it again to use it for " .. labelText ..
                " instead, or press another key. Escape cancels.")
            return -- keep capturing
        end

        -- One key per action: drop our old key(s) first
        for _, oldKey in ipairs({ GetBindingKey(action) }) do SetBinding(oldKey) end
        if SetBinding(key, action) then
            SaveBindingsNow()
            if previous and previous ~= "" and previous ~= action then
                print("|cFF80FF80Bobber Buddy|r: " .. shown .. " is now " .. labelText ..
                    " (it was " .. NameOfAction(previous) .. ").")
            end
        end
        StopCapture(fromKey)
    end

    button:SetScript("OnClick", function(self, mouseButton)
        -- Right-click clears (when not already waiting for a key)
        if mouseButton == "RightButton" then
            row.Clear()
            return
        end
        if mouseButton ~= "LeftButton" or self.capturing then return end

        self.capturing = true
        self:SetText("|cFFFFFF00Press a key or mouse button...|r")
        self:LockHighlight()

        -- Keyboard
        self:SetScript("OnKeyDown", function(btn, key)
            -- Keep this key press to ourselves (Escape must not close the options window)
            if btn.SetPropagateKeyboardInput then btn:SetPropagateKeyboardInput(false) end
            if not btn.capturing or MODIFIER_KEYS[key] then return end
            if key == "ESCAPE" then return StopCapture(true) end
            Bind(ModifierPrefix() .. key, true)
        end)
        self:EnableKeyboard(true)
        if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(false) end

        -- Mouse buttons and wheel, anywhere on screen
        local catcher = GetMouseCatcher()
        catcher.owner = self
        catcher.onMouse = function(pressed)
            local mods = ModifierPrefix()
            -- Plain left/right click can't be a binding (you'd lose camera and clicking) - it cancels
            if (pressed == "LeftButton" or pressed == "RightButton") and mods == "" then
                return StopCapture()
            end
            if MOUSE_KEYS[pressed] then Bind(mods .. MOUSE_KEYS[pressed]) end
        end
        catcher.onWheel = function(delta)
            Bind(ModifierPrefix() .. (delta > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN"))
        end
        catcher:Show()
    end)
    button:SetScript("OnHide", function(self) if self.capturing then StopCapture() end end)

    -- Start with the keyboard fully off (no capture yet)
    button:EnableKeyboard(false)

    -- Remove every key bound to this action, and check that it actually worked
    function row.Clear()
        if InCombatLockdown() then
            print("|cFF80FF80Bobber Buddy|r: Can't change key bindings in combat.")
            return
        end
        if button.capturing then StopCapture() end
        local keys = { GetBindingKey(action) }
        if #keys == 0 then return end
        for _, key in ipairs(keys) do
            SetBinding(key)
            if GetBindingAction(key) == action and GetCurrentBindingSet then
                SetBinding(key, nil, GetCurrentBindingSet()) -- some clients want the binding set spelled out
            end
        end
        SaveBindingsNow()
        Refresh()

        local stillBound = GetBindingKey(action)
        local shown = {}
        for _, key in ipairs(keys) do shown[#shown + 1] = GetBindingText and GetBindingText(key) or key end
        if stillBound then
            print("|cFF80FF80Bobber Buddy|r: Couldn't clear that key here - clear it under Options > Key Bindings > Bobber Buddy.")
        else
            print("|cFF80FF80Bobber Buddy|r: Cleared " .. table.concat(shown, ", ") .. " from " .. labelText ..
                ". If that key used to do something else (like W for Move Forward), set it again under Options > Key Bindings.")
        end
    end

    local clear = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    clear:SetSize(56, 22)
    clear:SetPoint("LEFT", button, "RIGHT", 6, 0)
    clear:SetText("Clear")
    clear:SetScript("OnClick", function() row.Clear() end)

    row.Refresh = Refresh
    Refresh()
    return row
end

function BB:InitSettings()
    -- The page the options window shows. Everything lives inside a scroll area so the page
    -- fits any window size or UI scale instead of spilling past the bottom.
    local outer = CreateFrame("Frame", "BobberBuddyOptionsPanel")
    outer:Hide() -- the options window shows it when you open the page; never active before that
    outer.name = "Bobber Buddy"
    self.optionsPanel = outer

    local scroll = CreateFrame("ScrollFrame", "BobberBuddyOptionsScroll", outer, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -4)
    scroll:SetPoint("BOTTOMRIGHT", -28, 4)
    local panel = CreateFrame("Frame", nil, scroll)
    panel:SetSize(640, 760) -- height is corrected to fit the content in Relayout
    scroll:SetScrollChild(panel)
    scroll:SetScript("OnSizeChanged", function(_, width) if width and width > 0 then panel:SetWidth(width) end end)

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Bobber Buddy")

    local version = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    version:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    version:SetText("Version " .. self.version)

    -- Checkboxes
    local checkboxes = {
        CreateCheckbox(panel, "Automatically apply fishing lures",
            "When your pole has no lure, or its lure would run out before your next fish is likely to bite, the fishing key applies the best lure in your bags first. Bobber Buddy learns how late into a cast your fish bite (see /bb lure).",
            "enableAutoLure"),
        CreateCheckbox(panel, "Wear fishing gear",
            "Puts on any hats, boots, gloves, rings or trinkets in your bags that add Fishing skill. Use /bb gear (or its key binding) to swap back.",
            "enableFishingGear"),
        CreateCheckbox(panel, "Use fishing buff food and drink",
            "Eats or drinks the best item in your bags that adds Fishing skill when you have no fishing buff, " ..
            "or when yours would run out before your next fish is likely to bite.",
            "enableBuffItems"),
        CreateCheckbox(panel, "Use your best fishing food over a weaker buff",
            "If the best fishing food or drink in your bags adds more Fishing than the buff you already have, " ..
            "use it anyway. Untick to keep any fishing buff until it's about to run out.",
            "buffBestOverExisting"),
        CreateCheckbox(panel, "Make the bobber easier to hear",
            "While fishing, mutes music, ambience and dialog and turns sound effects up to full. Your volumes come back a little after your last cast (you can set how long below), or as soon as you enter combat.",
            "fishingSound", function()
                if not BB:GetSetting("fishingSound") then BB:RestoreSound() end
            end),
        CreateCheckbox(panel, "One-key reel in",
            "While your bobber is out, the fishing key acts as Interact With Target, so pressing it again when the bobber splashes reels in your catch.",
            "oneKeyReel"),
        CreateCheckbox(panel, "Open boxes with the fishing key",
            "Before casting, the fishing key opens one clam, crate, chest or bloated fish you fished up (one per press). " ..
            "Only things in your fishing log are opened, never lockboxes or bags from anywhere else. " ..
            "Nothing is opened at a vendor, bank, mailbox or trade window, or when your bags are full.",
            "openWithFishingKey"),
        CreateCheckbox(panel, "Unlock locked boxes too",
            "When a box you fished up is locked, the fishing key unlocks it first with Pick Lock, or the weakest skeleton key " ..
            "or seaforium charge in your bags that's strong enough. The next press opens it. " ..
            "The \"Open a box\" key always does this, whether or not this is ticked.",
            "unlockBoxes"),
        CreateCheckbox(panel, "Open boxes by themselves (WoW Forever)",
            "Opens unlocked boxes you fished up as soon as they land in your bags, without a key press. " ..
            "Only WoW Forever allows this; on Retail the game blocks it, so use the fishing key or the \"Open a box\" key there. " ..
            "Locked boxes always need a key press, because unlocking is a spell.",
            "autoOpenBoxes", function() BB:TryAutoOpen() end),
        CreateCheckbox(panel, "Show fish tracker window",
            "Shows the window listing what you've caught this session.",
            "showTracker", function() BB:UpdateTrackerVisibility() end),
        CreateCheckbox(panel, "Show tracker when you equip a pole or cast",
            "Opens the fish tracker window when a fishing pole goes into your hands, and when you start a cast " ..
            "(so it also appears if the pole was already equipped).",
            "showTrackerWithPole"),
        CreateCheckbox(panel, "Close tracker when you unequip the fishing pole",
            "Closes the fish tracker window when the pole leaves your hands - by swapping back to your weapons or unequipping it.",
            "hideTrackerWithoutPole"),
        CreateCheckbox(panel, "Windows turn solid on mouse-over",
            "The fish tracker and fishing log are see-through until you point at them, then fade back. How much is set by the sliders on the right.",
            "trackerHoverSolid", function() BB:ApplyWindowSettings() end),
        CreateCheckbox(panel, "Lock the windows",
            "The fish tracker and fishing log can't be moved or resized.",
            "trackerLocked", function() BB:ApplyWindowSettings() end),
        CreateCheckbox(panel, "Show minimap button",
            "Left-click opens your fishing log, shift-click the tracker, right-click these settings, and ctrl-click swaps back to normal gear. Drag to move it. You can also type /bb minimap.",
            "showMinimapButton", function() BB:UpdateMinimapButton() end),
    }
    -- Opening by itself only works on WoW Forever; grey it out elsewhere
    for _, cb in ipairs(checkboxes) do
        if cb.settingKey == "autoOpenBoxes" and not BB:CanAutoOpen() then
            cb:Disable()
            local text = cb.text or cb.Text
            if text then text:SetText("Open boxes by themselves (WoW Forever only)") end
            if text and text.SetTextColor then text:SetTextColor(0.5, 0.5, 0.5) end
        end
    end

    local last = version
    for i, cb in ipairs(checkboxes) do
        cb:SetPoint("TOPLEFT", last, "BOTTOMLEFT", i == 1 and -2 or 0, i == 1 and -16 or -4)
        last = cb
    end

    -- Where auction prices come from, and what that means right now
    local prices = CreateFrame("Frame", nil, panel)
    prices:SetSize(310, 84)
    prices:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -12)
    last = prices
    local pricesTitle = prices:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    pricesTitle:SetPoint("TOPLEFT", 2, 0)
    pricesTitle:SetText("Auction prices from:")
    local pricesNote = prices:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    pricesNote:SetPoint("TOPLEFT", 2, -50)
    pricesNote:SetWidth(290)
    pricesNote:SetJustifyH("LEFT")
    local pricesMenu = CreateFrame("DropdownButton", nil, prices, "WowStyle1DropdownTemplate")
    pricesMenu:SetWidth(200)
    pricesMenu:SetPoint("TOPLEFT", 2, -18)
    pricesMenu:SetupMenu(function(_, root)
        local function Add(label, key)
            return root:CreateRadio(label, function() return BB:GetSetting("priceSource") == key end, function()
                BB:SetSetting("priceSource", key)
                BB:UpdatePriceSource()
                pricesNote:SetText(BB:GetPriceSourceText())
            end)
        end
        Add("Automatic", "auto")
        Add("Latest (newest price)", "latest")
        for _, source in ipairs(BB.PRICE_SOURCES) do
            local installed = source.installed()
            local radio = Add(source.label .. (installed and "" or " (not installed)"), source.key)
            if not installed then radio:SetEnabled(false) end
        end
    end)
    pricesMenu:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Automatic uses Auction Sage, Auctionator or TradeSkillMaster when you have one of them (in that order), and the built-in scanner when you don't. Latest asks every one you have and takes the newest price for each item. Whichever you pick, an item it has no price for (before a first scan, say) uses the next one that does.", nil, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    pricesMenu:HookScript("OnLeave", GameTooltip_Hide)

    -- The card of what you just caught or opened: which side of the tracker, or off
    local popup = CreateFrame("Frame", nil, panel)
    popup:SetSize(310, 46)
    popup:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -8)
    last = popup
    local popupTitle = popup:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    popupTitle:SetPoint("TOPLEFT", 2, 0)
    popupTitle:SetText("Show catch pop-up:")
    local popupMenu = CreateFrame("DropdownButton", nil, popup, "WowStyle1DropdownTemplate")
    popupMenu:SetWidth(200)
    popupMenu:SetPoint("TOPLEFT", 2, -18)
    popupMenu:SetupMenu(function(_, root)
        for _, option in ipairs({ { "On the right of the tracker", "right" }, { "On the left of the tracker", "left" },
            { "Off", "off" } }) do
            root:CreateRadio(option[1], function() return BB:GetCatchPopupSide() == option[2] end, function()
                BB:SetSetting("catchPopupSide", option[2])
                BB:RefreshCatchPopup()
            end)
        end
    end)
    popupMenu:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("A card beside the tracker window for a few seconds: what you just fished up, or what came out of a box you opened.", nil, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    popupMenu:HookScript("OnLeave", GameTooltip_Hide)

    -- Fading the interface out while you fish
    local hide = CreateFrame("Frame", nil, panel)
    hide:SetSize(310, 46)
    hide:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -8)
    last = hide
    local hideTitle = hide:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    hideTitle:SetPoint("TOPLEFT", 2, 0)
    hideTitle:SetText("While fishing, hide:")
    local hideMenu = CreateFrame("DropdownButton", nil, hide, "WowStyle1DropdownTemplate")
    hideMenu:SetWidth(290)
    hideMenu:SetPoint("TOPLEFT", 2, -18)
    hideMenu:SetupMenu(function(_, root)
        for _, option in ipairs(BB.HIDE_UI_CHOICES) do
            root:CreateRadio(option[1], function() return BB:GetSetting("hideUIMode") == option[2] end, function()
                BB:ShowUIAfterFishing()
                BB:SetSetting("hideUIMode", option[2])
            end)
        end
    end)
    hideMenu:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Casting hides the interface. It comes back when you stop fishing for a while, enter combat or unequip the pole, and also if you open your bags, the game menu or the map, or start typing in chat. Bobber Buddy's windows always show. The loot window is hidden only when boxes open by themselves and auto loot is on.", nil, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    hideMenu:HookScript("OnLeave", GameTooltip_Hide)

    -- Second column: sounds to mute while fishing
    local muteTitle = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    muteTitle:SetPoint("TOPLEFT", checkboxes[1], "TOPLEFT", 330, 0)
    muteTitle:SetText("While fishing, also mute:")

    -- Changing these mid-fishing takes effect on your next cast
    local function ResetMutes() BB:RestoreSound() end
    local muteBoxes = {
        CreateCheckbox(panel, "Crafting sounds (anvils, forges)",
            "Blacksmithing hammering, town forges and other profession sounds, from you or anyone nearby.",
            "muteCrafting", ResetMutes),
        CreateCheckbox(panel, "Spell sounds",
            "All spell sounds - other players' and your own. Your fishing cast and the bobber splash are not affected.",
            "muteSpells", ResetMutes),
        CreateCheckbox(panel, "Footsteps",
            "Footsteps of every player, NPC and mount, including yours.",
            "muteFootsteps", ResetMutes),
        CreateCheckbox(panel, "Character voices and emotes",
            "Player grunts, battle cries, /emote voices and clapping.",
            "muteVoices", ResetMutes),
    }
    local muteLast = muteTitle
    for i, cb in ipairs(muteBoxes) do
        cb:SetPoint("TOPLEFT", muteLast, "BOTTOMLEFT", i == 1 and -2 or 0, i == 1 and -6 or -4)
        muteLast = cb
        table.insert(checkboxes, cb) -- so OnShow refreshes them too
    end

    local muteNote = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    muteNote:SetPoint("TOPLEFT", muteLast, "BOTTOMLEFT", 2, -6)
    muteNote:SetWidth(260)
    muteNote:SetJustifyH("LEFT")
    muteNote:SetText("Everything comes back when you enter combat, or after the delay below. The bobber splash is never muted.")

    -- Sliders: { label, min, max, step, low text, high text, format(value), load(), save(value), tooltip }
    local sliders = {}
    local function CreateSlider(anchor, opts)
        local label = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        label:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -18)

        local slider = CreateFrame("Slider", nil, panel, "BackdropTemplate")
        slider:SetOrientation("HORIZONTAL")
        slider:SetSize(180, 17)
        slider:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -8)
        slider:SetHitRectInsets(0, 0, -10, -10)
        slider:SetBackdrop({
            bgFile = "Interface\\Buttons\\UI-SliderBar-Background",
            edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
            tile = true, tileSize = 8, edgeSize = 8,
            insets = { left = 3, right = 3, top = 6, bottom = 6 },
        })
        slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
        slider:SetMinMaxValues(opts.min, opts.max)
        slider:SetValueStep(opts.step)
        slider:SetObeyStepOnDrag(true)
        -- No mouse wheel: the page scrolls, and wheeling over a slider would change it by accident

        local low = slider:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        low:SetPoint("TOPLEFT", slider, "BOTTOMLEFT", 0, -2)
        low:SetText(opts.lowText)
        local high = slider:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        high:SetPoint("TOPRIGHT", slider, "BOTTOMRIGHT", 0, -2)
        high:SetText(opts.highText)

        -- Typeable box next to the slider. It only takes the keyboard while you've clicked into it,
        -- and lets go on Enter, Escape, clicking elsewhere or closing settings.
        local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
        box:SetSize(40, 20)
        box:SetPoint("LEFT", slider, "RIGHT", 14, 0)
        box:SetAutoFocus(false)
        box:SetNumeric(true)
        box:SetMaxLetters(3)
        box:SetJustifyH("CENTER")
        local unit = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        unit:SetPoint("LEFT", box, "RIGHT", 4, 0)
        unit:SetText(opts.unit)

        local function SetLabel(value)
            label:SetText(opts.label .. ": |cFFFFFFFF" .. opts.format(value) .. "|r")
            if not box:HasFocus() then box:SetText(tostring(value)) end
        end

        local function ApplyTyped()
            local typed = tonumber(box:GetText())
            if typed then
                typed = math.min(math.max(math.floor(typed), opts.min), opts.max)
                slider:SetValue(typed)
            end
            box:SetText(tostring(math.floor(slider:GetValue() + 0.5)))
        end
        box:SetScript("OnEnterPressed", function(b) ApplyTyped(); b:ClearFocus() end)
        box:SetScript("OnEscapePressed", function(b)
            b:ClearFocus()
            b:SetText(tostring(math.floor(slider:GetValue() + 0.5))) -- undo what was typed
        end)
        box:SetScript("OnEditFocusLost", ApplyTyped)
        box:SetScript("OnHide", function(b) b:ClearFocus() end)

        slider:SetScript("OnValueChanged", function(_, value)
            -- Dragging still snaps to steps (SetObeyStepOnDrag); typed values can be any whole number
            value = math.floor(value + 0.5)
            SetLabel(value)
            opts.save(value)
        end)
        slider:SetScript("OnEnter", function(s)
            GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
            GameTooltip:SetText(opts.tooltip, nil, nil, nil, nil, true)
            GameTooltip:Show()
        end)
        slider:SetScript("OnLeave", GameTooltip_Hide)

        -- Called from the panel's OnShow
        slider.Refresh = function()
            -- Some sliders work out their top end when shown (e.g. how loud the game can still go)
            if opts.getMax then
                opts.max = math.max(opts.getMax(), opts.min)
                slider:SetMinMaxValues(opts.min, opts.max)
                high:SetText(opts.max .. opts.unit)
            end
            local value = math.min(math.max(opts.load(), opts.min), opts.max)
            slider:SetValue(value)
            SetLabel(value)
        end
        table.insert(sliders, slider)
        return low -- anchor for whatever goes below
    end

    -- Fishing volume, relative to your normal volume (100% = unchanged)
    local below = CreateSlider(muteNote, {
        label = "Fishing volume", min = 50, max = 400, step = 10, lowText = "50%", highText = "400%", unit = "%",
        -- Top of the slider = as loud as WoW can go from your normal volume (it can't pass master 100%)
        getMax = function() return math.min(BB:GetMaxUsefulBoost(), 400) end,
        format = function(v)
            if v == 100 then return "100% (normal)" end
            return v .. "%"
        end,
        load = function() return BB:GetSetting("fishingVolumeBoost") or 100 end,
        save = function(v)
            BB:SetSetting("fishingVolumeBoost", v)
            BB:ApplyFishingVolume() -- hear the change right away if you're fishing
        end,
        tooltip = "How loud the game is while fishing, compared to your normal volume. " ..
            "100% = normal. The right end is the loudest the game can go.",
    })

    -- How long after your last cast before sounds come back
    below = CreateSlider(below, {
        label = "Sound comes back after", min = 5, max = 120, step = 5, lowText = "5 sec", highText = "2 min", unit = "sec",
        format = function(v) return v .. " sec" end,
        load = function() return BB:GetSetting("soundRestoreDelay") or 15 end,
        save = function(v) BB:SetSetting("soundRestoreDelay", v) end,
        tooltip = "How long after your last cast ends before your normal volumes and muted sounds come back. " ..
            "Casting again within this time keeps everything as it is. Entering combat always brings sound back right away.",
    })

    -- How long after your last cast the hidden interface comes back
    below = CreateSlider(below, {
        label = "Interface comes back after", min = 2, max = 60, step = 1, lowText = "2 sec", highText = "1 min", unit = "sec",
        format = function(v) return v .. " sec" end,
        load = function() return BB:GetSetting("hideUIDelay") or 10 end,
        save = function(v) BB:SetSetting("hideUIDelay", v) end,
        tooltip = "How long after you stop fishing before the hidden interface comes back. Eating, putting a lure " ..
            "on and pressing the fishing key all count as still fishing.",
    })

    below = CreateSlider(below, {
        label = "Warn at free bag slots", min = 0, max = 20, step = 1, lowText = "Off", highText = "20", unit = "slots",
        format = function(v) return v == 0 and "Off" or tostring(v) end,
        load = function() return BB:GetSetting("bagWarnSlots") or 3 end,
        save = function(v) BB:SetSetting("bagWarnSlots", v) end,
        tooltip = "While fishing, a warning near the top of the screen when your empty bag slots drop to this " ..
            "many, and again as each one fills. 0 turns it off.",
    })

    -- Taken off auction prices
    below = CreateSlider(below, {
        label = "Auction house cut", min = 0, max = 20, step = 1, lowText = "0%", highText = "20%", unit = "%",
        format = function(v) return v .. "%" end,
        load = function() return BB:GetSetting("ahCut") end,
        save = function(v) BB:SetSetting("ahCut", v) end,
        tooltip = "The share of a sale the auction house keeps. It's taken off auction prices, as you don't get it.",
    })

    -- Iron Oven: how much profit to give up so the dishes sell at about the same time
    below = CreateSlider(below, {
        label = "Oven plan: profit kept", min = 50, max = 100, step = 5, lowText = "50%", highText = "100%", unit = "%",
        format = function(v) return v == 100 and "100% (profit only)" or (v .. "%") end,
        load = function() return BB:GetSetting("ovenKeepPercent") or 90 end,
        save = function(v) BB:SetSetting("ovenKeepPercent", v) end,
        tooltip = "The Iron Oven plan picks the cooks that earn most, but dishes that sell slowly pile up. With less " ..
            "than 100% it makes fewer of the slow sellers and more of the fast ones, so everything sells in about the " ..
            "same number of days, as long as the plan keeps at least this share of the greedy plan's profit. " ..
            "Needs TradeSkillMaster for how fast each dish sells. 100% turns it off.",
    })

    -- Oven time a bank trip takes, for the Iron Oven plans
    below = CreateSlider(below, {
        label = "Bank trip time", min = 10, max = 60, step = 5, lowText = "10 sec", highText = "60 sec", unit = "sec",
        format = function(v) return v .. " sec" end,
        load = function() return BB:GetSetting("bankTripSeconds") or 10 end,
        save = function(v) BB:SetSetting("bankTripSeconds", math.max(10, math.floor(v / 5 + 0.5) * 5)) end,
        tooltip = "How much of the Iron Oven's 15 minutes one trip to the bank costs you: open it, move the stacks, " ..
            "close it. Each swap between cooking phases is counted this many seconds per trip, and the plan is cut " ..
            "if the cooking plus the trips won't fit.",
    })

    -- The windows' look
    below = CreateSlider(below, {
        label = "Window opacity", min = 0, max = 100, step = 5, lowText = "0%", highText = "100%", unit = "%",
        format = function(v) return v .. "%" end,
        load = function() return BB:GetSetting("trackerOpacity") end,
        save = function(v)
            BB:SetSetting("trackerOpacity", v)
            BB:ApplyWindowSettings()
        end,
        tooltip = "How solid the frame and background of the fish tracker and fishing log are. Text always stays solid.",
    })
    local rightBottom = CreateSlider(below, {
        label = "Windows fade back after", min = 0, max = 15, step = 1, lowText = "0 sec", highText = "15 sec", unit = "sec",
        format = function(v) return v .. " sec" end,
        load = function() return BB:GetSetting("trackerFadeDelay") end,
        save = function(v) BB:SetSetting("trackerFadeDelay", v) end,
        tooltip = "How long a window stays solid after the mouse leaves it.",
    })

    -- Opening by itself stops while your bags are nearly full, leaving room for your catch
    rightBottom = CreateSlider(rightBottom, {
        label = "Auto-open needs free bag slots", min = 1, max = 20, step = 1, lowText = "1", highText = "20",
        unit = "slots",
        format = function(v) return tostring(v) end,
        load = function() return BB:GetSetting("autoOpenMinFreeSlots") or 3 end,
        save = function(v) BB:SetSetting("autoOpenMinFreeSlots", v) end,
        tooltip = "Boxes only open by themselves while at least this many bag slots are empty, so their " ..
            "contents don't fill the space your catch needs. The fishing key and the \"Open a box\" key " ..
            "still open boxes as long as one slot is free.",
    })

    -- Legacy "Master Chef", for when the game won't say (the Legacy tree loads when its panel opens)
    rightBottom = CreateSlider(rightBottom, {
        label = "Master Chef rank", min = 0, max = 5, step = 1, lowText = "0", highText = "5", unit = "",
        format = function(v)
            local rank, detected = BB:GetMasterChefRank(UnitName("player"))
            return v .. (detected and (" (detected: " .. rank .. ")") or "")
        end,
        load = function() return BB:GetSetting("masterChefRank") or 0 end,
        save = function(v) BB:SetSetting("masterChefRank", v) end,
        tooltip = "Your Legacy Master Chef rank (10% chance per rank of an extra cooked result), used by the " ..
            "Profit tab. It's read from the game when possible - open the Legacy panel once on each character " ..
            "- and this is only used when it can't be.",
    })

    -- Key bindings (starts below whichever column is longer - see Relayout)
    local keybindTitle = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    keybindTitle:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 2, -20)
    keybindTitle:SetText("Key bindings")

    local fishKey = BB:CreateKeybindButton(panel, BB.BINDING, "Fish (cast / reel in)")
    fishKey:SetPoint("TOPLEFT", keybindTitle, "BOTTOMLEFT", 0, -8)
    local raceKey = BB:CreateKeybindButton(panel, BB.RACE_BINDING, "Fish now (skip food and lures)")
    raceKey:SetPoint("TOPLEFT", fishKey, "BOTTOMLEFT", 0, -6)
    local openKey = BB:CreateKeybindButton(panel, BB.OPEN_BINDING, "Open a box you fished up")
    openKey:SetPoint("TOPLEFT", raceKey, "BOTTOMLEFT", 0, -6)
    local restoreKey = BB:CreateKeybindButton(panel, "BOBBERBUDDY_RESTORE", "Swap back to normal gear")
    restoreKey:SetPoint("TOPLEFT", openKey, "BOTTOMLEFT", 0, -6)
    local keybindButtons = { fishKey, raceKey, openKey, restoreKey }

    local keybindInfo = panel:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    keybindInfo:SetPoint("TOPLEFT", restoreKey, "BOTTOMLEFT", 0, -6)
    keybindInfo:SetWidth(580)
    keybindInfo:SetJustifyH("LEFT")
    keybindInfo:SetText("Click a button, then press a key or mouse button (middle, 4, 5, wheel, or Shift/Ctrl/Alt + any click). Hold Shift, Ctrl or Alt while pressing to bind a combination, e.g. Shift-F. Escape or a plain click cancels; Clear removes it. A key that is already in use needs pressing twice. " ..
        "\"Fish now\" is for racing someone to a pool: it puts your pole on if needed, then casts straight away, stopping any eating or lure and skipping food, lures, other gear and boxes. With one-key reel in it reels in too. " ..
        "These are also under Key Bindings > Bobber Buddy.")

    -- Stats
    local statsTitle = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    statsTitle:SetPoint("TOPLEFT", keybindInfo, "BOTTOMLEFT", 0, -16)
    statsTitle:SetText("Fishing statistics")

    local statsText = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    statsText:SetPoint("TOPLEFT", statsTitle, "BOTTOMLEFT", 0, -6)
    statsText:SetWidth(580)
    statsText:SetJustifyH("LEFT")

    -- Buttons, 2 x 2
    local restoreGear = CreateButton(panel, "Swap Back to Normal Gear", function() BB:RestoreGear() end)
    restoreGear:SetPoint("TOPLEFT", statsText, "BOTTOMLEFT", 0, -16)

    local resetPos = CreateButton(panel, "Reset Tracker Position", function() BB:ResetTrackerPosition() end)
    resetPos:SetPoint("LEFT", restoreGear, "RIGHT", 10, 0)

    local clearSession = CreateButton(panel, "Reset Session", function() BB:AskResetSession() end)
    clearSession:SetPoint("TOPLEFT", restoreGear, "BOTTOMLEFT", 0, -6)

    local resetAll = CreateButton(panel, "Reset All Data", function()
        StaticPopup_Show("BOBBERBUDDY_CONFIRM_RESET")
    end)
    resetAll:SetPoint("LEFT", clearSession, "RIGHT", 10, 0)

    -- The right column (mute options + sliders) can be longer than the checkbox column;
    -- push the bottom sections down so they never run underneath it.
    local function Relayout()
        local leftBottom, rightBottomY = last:GetBottom(), rightBottom:GetBottom()
        local extra = 0
        if leftBottom and rightBottomY and rightBottomY < leftBottom then
            extra = leftBottom - rightBottomY
        end
        keybindTitle:ClearAllPoints()
        keybindTitle:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 2, -20 - extra)

        -- Make the scroll area exactly as tall as the content (plus a little room)
        local top, bottom = panel:GetTop(), clearSession:GetBottom()
        if top and bottom then panel:SetHeight(top - bottom + 24) end
    end

    -- Refresh everything whenever the page is shown
    outer:SetScript("OnShow", function()
        for _, cb in ipairs(checkboxes) do
            cb:SetChecked(BB:GetSetting(cb.settingKey))
        end
        for _, slider in ipairs(sliders) do slider.Refresh() end
        pricesMenu:GenerateMenu()
        popupMenu:GenerateMenu()
        hideMenu:GenerateMenu()
        pricesNote:SetText(BB:GetPriceSourceText())
        Relayout()
        C_Timer.After(0, Relayout) -- again once the game has finished laying the page out

        for _, kb in ipairs(keybindButtons) do kb.Refresh() end

        local stats = BB.db.stats
        statsText:SetText(
            "Session catches: " .. BB:GetSessionTotal() .. "   |   Lifetime catches: " .. BB:GetLifetimeTotal() .. "\n" ..
            "Casts: " .. (stats.fishingCasts or 0) .. "   |   Lures used: " .. (stats.luresUsed or 0) ..
            "   |   Time fishing: " .. SecondsToTime(BB:GetTimeSpentFishing()))
    end)

    -- Register with whichever options system this client has
    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(outer, outer.name)
        Settings.RegisterAddOnCategory(category)
        self.settingsCategory = category
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(outer)
    end
end

function BB:OpenSettings()
    if self.settingsCategory then
        Settings.OpenToCategory(self.settingsCategory:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        InterfaceOptionsFrame_OpenToCategory(self.optionsPanel)
        InterfaceOptionsFrame_OpenToCategory(self.optionsPanel) -- first call often lands on the wrong page
    end
end
