--[[
    BobberBuddy - UI Module
    The session tracker window: fishing skill, session stats and this session's catches.
    The frame around it is Window.lua.
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy

local WIDTH, HEIGHT = 260, 420
local GAP = 16          -- between the two columns of numbers
local ROW_HEIGHT = 18
local BAR_TEXTURE = "Interface\\TargetingFrame\\UI-StatusBar"

local function Text(parent, font)
    return parent:CreateFontString(nil, "OVERLAY", font)
end

-- Gold section heading, like the ones in the character and profession windows
local function SectionLabel(parent, text)
    local fs = Text(parent, "GameFontNormal")
    fs:SetText(text)
    return fs
end

-- Compact durations: "45s", "12m 05s", "1h 07m"
function BB.FormatDuration(seconds)
    seconds = math.max(math.floor(seconds or 0), 0)
    local h, m, s = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
    if h > 0 then return string.format("%dh %02dm", h, m) end
    if m > 0 then return string.format("%dm %02ds", m, s) end
    return s .. "s"
end

-- Hover tooltip. Adds to (doesn't replace) existing hover scripts, and keeps the window
-- draggable from this area.
local function Tooltip(frame, title, body)
    frame:EnableMouse(true)
    frame:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(title)
        GameTooltip:AddLine(body, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", GameTooltip_Hide)
    if not frame:IsObjectType("Button") then
        BB.ui.trackerFrame:DragFrom(frame)
    end
end

-- One "Label:   value" stat cell - gold label, white value, like the character window
local function StatCell(parent, label)
    local cell = CreateFrame("Frame", nil, parent)
    cell:SetHeight(16)
    local l = Text(cell, "GameFontNormalSmall")
    l:SetPoint("LEFT")
    l:SetText(label)
    local v = Text(cell, "GameFontHighlightSmall")
    v:SetPoint("RIGHT")
    v:SetJustifyH("RIGHT")
    cell.value = v
    return cell
end

BB.StatCell = StatCell -- for the fishing log

function BB:InitUI()
    self.ui = {}
    self:CreateTrackerFrame()
    self:UpdateTrackerVisibility()
end

-- The windows' own settings, read from ours. The tracker and the fishing log share them
local WINDOW_SETTINGS = { opacity = "trackerOpacity", hoverSolid = "trackerHoverSolid",
    fadeDelay = "trackerFadeDelay", locked = "trackerLocked" }
BB.windowSettings = setmetatable({}, { __index = function(_, key) return BB:GetSetting(WINDOW_SETTINGS[key]) end })

function BB:ApplyWindowSettings()
    self.ui.trackerFrame:ApplySettings()
    if self.logFrame then self.logFrame:ApplySettings() end
end

function BB:CreateTrackerFrame()
    local ui = self.ui
    local window = BB.Window:Create("BobberBuddyTrackerFrame", {
        title = "Bobber Buddy",
        width = WIDTH, height = HEIGHT,
        minWidth = 250, minHeight = 300, maxWidth = 500, maxHeight = 800,
        place = self.db.trackerPlace, settings = BB.windowSettings,
        onLayout = function() BB:LayoutTracker() end,
        -- Closing it stays closed
        onClose = function() BB:SetSetting("showTracker", false) end,
        onSettings = function() BB:OpenSettings() end,
    })
    ui.trackerFrame = window

    -- Before 1.1.0 only the position was saved: {point, relativePoint, x, y}, relative to UIParent
    local position = self:GetSetting("trackerPosition")
    if not self.db.trackerPlace.x and type(position) == "table" and #position == 4 then
        window:ClearAllPoints()
        window:SetPoint(position[1], UIParent, position[2], position[3], position[4])
    end

    local frame = window.content

    -- Fishing log: a small book button at the left of the title bar
    local logButton = CreateFrame("Button", nil, window.controls)
    logButton:SetSize(14, 14)
    logButton:SetPoint("TOPLEFT", 12, -4)
    logButton:SetNormalTexture("Interface\\Icons\\INV_Misc_Book_09")
    logButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    logButton:SetScript("OnClick", function() BB:ToggleFishingLog() end)
    Tooltip(logButton, "Fishing Log", "Every catch you've ever made, where, and your time spent fishing.")

    local zone = Text(frame, "GameFontHighlightSmall")
    zone:SetPoint("TOPLEFT")
    zone:SetPoint("TOPRIGHT")
    zone:SetWordWrap(false)
    zone:SetTextColor(0.8, 0.8, 0.8)
    ui.zoneText = zone

    -- Fishing skill: heading, a skill bar with "89 / 150" on it, and the next skill-up estimate
    local skillLabel = SectionLabel(frame, "Fishing Skill")
    skillLabel:SetPoint("TOPLEFT", 0, -18)

    local barBorder = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    barBorder:SetPoint("TOPLEFT", -2, -36)
    barBorder:SetPoint("TOPRIGHT", 2, -36)
    barBorder:SetHeight(20)
    barBorder:SetBackdrop({
        bgFile = BAR_TEXTURE, edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 10, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    barBorder:SetBackdropColor(0, 0, 0, 0.6)
    barBorder:SetBackdropBorderColor(unpack(BB.Window.BRONZE))

    local bar = CreateFrame("StatusBar", nil, barBorder)
    bar:SetPoint("TOPLEFT", 3, -3)
    bar:SetPoint("BOTTOMRIGHT", -3, 3)
    bar:SetStatusBarTexture(BAR_TEXTURE)
    bar:SetStatusBarColor(0.25, 0.4, 0.9) -- the blue of the classic skill bars
    bar:SetMinMaxValues(0, 1)
    ui.skillBar = bar

    local barText = Text(bar, "GameFontHighlightSmall")
    barText:SetPoint("CENTER")
    ui.skillValue = barText

    local nextUp = Text(frame, "GameFontHighlightSmall")
    nextUp:SetPoint("TOPLEFT", barBorder, "BOTTOMLEFT", 2, -5)
    nextUp:SetJustifyH("LEFT")
    ui.nextSkillText = nextUp

    local skillHover = CreateFrame("Frame", nil, frame)
    skillHover:SetPoint("TOPLEFT", skillLabel, "TOPLEFT", 0, 2)
    skillHover:SetPoint("BOTTOMRIGHT", nextUp, "BOTTOMRIGHT", 0, -2)
    skillHover:EnableMouse(true)
    skillHover:SetScript("OnEnter", function(self) BB:ShowSkillTooltip(self) end)
    skillHover:SetScript("OnLeave", GameTooltip_Hide)
    window:DragFrom(skillHover)

    -- Session stats grid
    local statsLabel = SectionLabel(frame, "Session")
    statsLabel:SetPoint("TOPLEFT", nextUp, "BOTTOMLEFT", 0, -12)

    local cells = {
        catches = StatCell(frame, "Catches:"),
        total = StatCell(frame, "Lifetime:"),
        casts = StatCell(frame, "Casts:"),
        time = StatCell(frame, "Time:"),
        value = StatCell(frame, "Value:"),
        perHour = StatCell(frame, "|TInterface\\MoneyFrame\\UI-GoldIcon:0|t/hr:"),
    }
    local order = { { "catches", "total" }, { "casts", "time" }, { "value", "perHour" } }
    local previous = statsLabel
    for i, row in ipairs(order) do
        local left, right = cells[row[1]], row[2] and cells[row[2]]
        left:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, i == 1 and -6 or -3)
        if right then right:SetPoint("LEFT", left, "RIGHT", GAP, 0) end
        previous = left
    end
    ui.cells = cells
    Tooltip(cells.catches, "Catches", "What you've fished up this session.")
    Tooltip(cells.total, "Lifetime", "Everything you've ever fished up. Open the Log for the full list and where.")
    Tooltip(cells.value, "Session value",
        "What this session's catches are worth, plus any coins you fished up: at the auction house after its " ..
        "cut, or to a vendor when that's more. Choose where auction prices come from in the settings.")
    Tooltip(cells.perHour, "Per hour",
        "Session value per hour, measured from your first cast this session. Reset restarts it.")

    -- This session's catches
    local listLabel = SectionLabel(frame, "This Session")
    listLabel:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -12)
    ui.listLabel = listLabel

    local moreText = Text(frame, "GameFontDisableSmall")
    moreText:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
    moreText:SetPoint("BOTTOM", listLabel, "BOTTOM", 0, 0)
    ui.moreText = moreText

    -- Buttons along the bottom
    local buttons = window:SetButtons({
        { text = "Fishing Gear", onClick = function() BB:ToggleFishingGear() end },
        { text = "Reset", tip = "Clears this session's list and value, and starts again. Your lifetime log is kept. Asks first.",
            onClick = function() BB:AskResetSession() end },
    })
    self:SetUpGearButton(buttons[1])

    -- Scrollable list (mouse wheel)
    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", listLabel, "BOTTOMLEFT", 0, -6)
    scroll:SetPoint("BOTTOMRIGHT")
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - BB.Window.LEFT - BB.Window.RIGHT, ROW_HEIGHT)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        local range = s:GetVerticalScrollRange()
        s:SetVerticalScroll(math.min(math.max(s:GetVerticalScroll() - delta * ROW_HEIGHT * 2, 0), range))
        BB:UpdateMoreText()
    end)
    ui.scroll, ui.content = scroll, content

    local empty = Text(content, "GameFontDisableSmall")
    empty:SetPoint("TOPLEFT", 2, -4)
    empty:SetText("Nothing caught yet this session.")
    ui.noFishText = empty

    -- Tick the time once a second while the window is open and you're fishing
    local sinceTick = 0
    window:HookScript("OnUpdate", function(_, elapsed)
        sinceTick = sinceTick + elapsed
        if sinceTick >= 1 then
            sinceTick = 0
            BB:UpdateStatsLine() -- keeps time and the skill bonus current while the window is open
        end
    end)

    -- Not added to UISpecialFrames: Escape (and the game closing its settings window) closes every
    -- window on that list at once, which took the tracker down with the options. Use its close button.

    StaticPopupDialogs["BOBBERBUDDY_CONFIRM_SESSION"] = {
        text = "Reset this fishing session?\nYour lifetime fishing log is kept.",
        button1 = "Yes",
        button2 = "No",
        OnAccept = function()
            BB:ClearSessionData()
            local options = BB.optionsPanel
            if options and options:IsShown() then options:GetScript("OnShow")(options) end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }

    StaticPopupDialogs["BOBBERBUDDY_CONFIRM_RESET"] = {
        text = "Reset all Bobber Buddy data?\nThis clears every catch, your cast count, fishing time and lures used.\nThis cannot be undone!",
        button1 = "Yes",
        button2 = "No",
        OnAccept = function() BB:ClearAllData() end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3, -- avoids clashing with Blizzard's own popups
    }

    ui.listItems = {}
    self:LayoutTracker()
    self:RefreshFishingSkill()
    self:UpdateFishTrackerUI()
end

function BB:AskResetSession()
    StaticPopup_Show("BOBBERBUDDY_CONFIRM_SESSION")
end

-- Fits everything to the window's width
function BB:LayoutTracker()
    local ui = self.ui
    if not ui.listItems then return end -- still being made
    local width = ui.trackerFrame:GetWidth() - BB.Window.LEFT - BB.Window.RIGHT
    ui.nextSkillText:SetWidth(width)
    for _, cell in pairs(ui.cells) do cell:SetWidth((width - GAP) / 2) end
    ui.content:SetWidth(width)
    for _, row in ipairs(ui.listItems) do row:SetWidth(width) end
    ui.scroll:UpdateScrollChildRect()
    ui.scroll:SetVerticalScroll(math.min(ui.scroll:GetVerticalScroll(), ui.scroll:GetVerticalScrollRange()))
    self:UpdateMoreText()
end

-- Skill, stats and value; cheap enough to refresh every second
function BB:UpdateStatsLine()
    local ui = self.ui
    if not ui or not ui.cells then return end
    local cells = ui.cells

    self:UpdateGearButton()
    cells.catches.value:SetText(self:GetSessionTotal())
    cells.total.value:SetText(self:GetLifetimeTotal())
    cells.casts.value:SetText(self.db.stats.fishingCasts or 0)
    cells.time.value:SetText(BB.FormatDuration(self:GetTimeSpentFishing()))
    cells.value.value:SetText(BB.FormatMoneyShort(self:GetSessionValue()))
    local perHour = self:GetGoldPerHour()
    cells.perHour.value:SetText(perHour and BB.FormatMoneyShort(perHour) or "|cFF808080--|r")

    -- Fishing skill
    local skill = self.db.fishingSkill
    if skill.rank then
        -- "225 (+95) / 300", like the character window: base skill, then the bonus in green
        -- The game's own bonus can leave out the pole, so add up pole, gear, lure and buffs
        -- ourselves and use whichever is bigger
        local _, _, liveBonus = self:ReadFishingSkill()
        local _, counted = self:GetFishingSkillBreakdown()
        local bonus = math.max(liveBonus or self.cache.skillBonus or 0, counted)
        self.cache.skillBonus = bonus
        local text = tostring(skill.rank)
        if bonus > 0 then
            text = text .. " |cFF20FF20(+" .. bonus .. ")|r"
        elseif bonus < 0 then
            text = text .. " |cFFFF2020(" .. bonus .. ")|r"
        end
        if skill.max then text = text .. " / " .. skill.max end
        ui.skillValue:SetText(text)
        ui.skillBar:SetValue(skill.max and skill.max > 0 and (skill.rank / skill.max) or 1)
        if skill.max and skill.rank >= skill.max then
            ui.nextSkillText:SetText(skill.max >= 300 and "Max skill reached"
                or "|cFFFFB040At your cap|r - train the next rank to keep going")
        else
            local catches, seconds = self:EstimateNextSkillUp()
            if catches then
                ui.nextSkillText:SetText(catches < 1 and "Next skill-up: any catch now"
                    or ("Next skill-up in ~" .. catches .. (catches == 1 and " catch" or " catches")
                        .. "  |cFFA0A0A0(~" .. BB.FormatDuration(seconds) .. ")|r"))
            elseif seconds then
                ui.nextSkillText:SetText(seconds < 1 and "Next skill-up: any catch now"
                    or ("Next skill-up in |cFFA0A0A0~" .. BB.FormatDuration(seconds) .. "|r"))
            else
                ui.nextSkillText:SetText("|cFFA0A0A0Next skill-up: estimating after a couple of skill-ups|r")
            end
        end
    else
        ui.skillValue:SetText("")
        ui.skillBar:SetValue(0)
        ui.nextSkillText:SetText("|cFFA0A0A0Cast once to read your skill|r")
    end
end

-- Gear button: puts on your fishing gear, or swaps back to your normal gear once the pole is on
function BB:SetUpGearButton(button)
    button:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        if BB:IsFishingPoleEquipped() then
            GameTooltip:AddLine("Normal Gear")
            GameTooltip:AddLine("Swap back to the weapons and gear you wore before fishing.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Fishing Gear")
            GameTooltip:AddLine("Put on your best fishing pole and any fishing gear in your bags.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    self.ui.gearButton = button
end

function BB:UpdateGearButton()
    local button = self.ui and self.ui.gearButton
    if button then button:SetText(self:IsFishingPoleEquipped() and "Normal Gear" or "Fishing Gear") end
end

function BB:ToggleFishingGear()
    if not self:CanSwapGear() then return end
    if self:IsFishingPoleEquipped() then
        self:RestoreGear()
    else
        local _, attempts = self:BuildGearMacro(true)
        if not attempts then
            print("|cFF80FF80Bobber Buddy|r: No fishing pole or fishing gear in your bags.")
            return
        end
        for _, attempt in ipairs(attempts) do
            BB.compat.EquipItemByName(attempt.id, attempt.slot)
        end
    end
    C_Timer.After(0.5, function() BB:UpdateGearButton() end)
end

-- Hover on the skill bar: base skill, what each item, lure and buff adds, and the totals
function BB:ShowSkillTooltip(owner)
    local skill = self.db.fishingSkill
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Fishing Skill")
    if not skill.rank then
        GameTooltip:AddLine("Cast once to read your skill.", 1, 1, 1, true)
        GameTooltip:Show()
        return
    end

    local list, counted = self:GetFishingSkillBreakdown()
    local _, _, gameBonus = self:ReadFishingSkill()
    local bonus = math.max(gameBonus or 0, counted)

    GameTooltip:AddDoubleLine("Base skill", skill.max and (skill.rank .. " / " .. skill.max) or skill.rank,
        1, 0.82, 0, 1, 1, 1)
    if #list > 0 then
        GameTooltip:AddLine(" ")
        for _, entry in ipairs(list) do
            local label = entry.icon and ("|T" .. entry.icon .. ":14:14:0:0|t " .. entry.name) or entry.name
            local amount = entry.unknown and "|cFFA0A0A0?|r" or ("+" .. entry.amount)
            GameTooltip:AddDoubleLine(label, amount, 1, 1, 1, 0.13, 1, 0.13)
        end
        if (gameBonus or 0) > counted then
            GameTooltip:AddDoubleLine("Other", "+" .. (gameBonus - counted), 1, 1, 1, 0.13, 1, 0.13)
        end
    else
        GameTooltip:AddLine("No pole, lure, gear or buff bonus right now.", 0.63, 0.63, 0.63, true)
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Total bonus", "+" .. bonus, 1, 0.82, 0, 0.13, 1, 0.13)
    GameTooltip:AddDoubleLine("Effective skill", skill.rank + bonus, 1, 0.82, 0, 1, 1, 1)

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("The next skill-up estimate is the typical number of catches (and fishing time) " ..
        "your recent skill-ups took. Only catches earn skill, not casts. It appears after your second " ..
        "skill-up.", 0.63, 0.63, 0.63, true)
    GameTooltip:Show()
end

-- One row in the session list: icon, name (quality colored), count; hover for the item tooltip
local function CreateFishRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(parent:GetWidth(), ROW_HEIGHT)

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    icon:SetPoint("LEFT", 2, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- trim the default icon border
    row.icon = icon

    local count = Text(row, "GameFontHighlightSmall")
    count:SetPoint("RIGHT", -4, 0)
    count:SetJustifyH("RIGHT")
    row.countText = count

    local name = Text(row, "GameFontHighlightSmall")
    name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    name:SetPoint("RIGHT", count, "LEFT", -6, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    row.nameText = name

    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.06)

    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.itemID then GameTooltip:SetItemByID(self.itemID) else GameTooltip:SetText(self.fishName) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Caught this session:", self.count, 0.5, 0.8, 1, 1, 1, 1)
        local each, source = BB:GetItemValue(self.itemID)
        if each > 0 then
            GameTooltip:AddDoubleLine("Worth (" .. source .. "):", BB.FormatMoney(each * self.count), 0.5, 0.8, 1, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    -- Shift-click to link it in chat, like a bag item
    row:SetScript("OnClick", function(self)
        local link = self.itemID and select(2, BB.compat.GetItemInfo(self.itemID))
        if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
    end)
    return row
end

-- "+3 more" when the list runs past the bottom (scroll to see them)
function BB:UpdateMoreText()
    local ui = self.ui
    local scroll = ui.scroll
    local hiddenPixels = scroll:GetVerticalScrollRange() - scroll:GetVerticalScroll()
    local hiddenRows = math.floor(hiddenPixels / ROW_HEIGHT + 0.5)
    ui.moreText:SetText(hiddenRows > 0 and ("+" .. hiddenRows .. " more - scroll") or "")
end

function BB:UpdateFishTrackerUI()
    local ui = self.ui
    if not ui or not ui.trackerFrame then return end

    ui.zoneText:SetText(self.cache.lastZone or GetRealZoneText() or "Unknown")
    self:UpdateStatsLine()

    local fishData = self:GetSortedSessionFish()
    for _, row in ipairs(ui.listItems) do row:Hide() end
    for i, fish in ipairs(fishData) do
        ui.listItems[i] = ui.listItems[i] or CreateFishRow(ui.content)
        local row = ui.listItems[i]
        row:SetPoint("TOPLEFT", ui.content, "TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        row:Show()

        local itemID = self:GetFishItemID(fish.name)
        row.itemID, row.fishName, row.count = itemID, fish.name, fish.count

        -- Icon is available instantly; quality color once the game has the item cached
        local icon = itemID and select(5, BB.compat.GetItemInfoInstant(itemID))
        row.icon:SetTexture(icon or 134400) -- question mark until known
        local quality = itemID and select(3, BB.compat.GetItemInfo(itemID))
        local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        row.nameText:SetTextColor(color and color.r or 1, color and color.g or 1, color and color.b or 1)
        row.nameText:SetText(fish.name)
        row.countText:SetText(fish.count)
    end
    ui.noFishText:SetShown(#fishData == 0)
    ui.content:SetHeight(math.max(#fishData * ROW_HEIGHT, ROW_HEIGHT))
    ui.scroll:UpdateScrollChildRect()
    self:UpdateMoreText()
end

function BB:UpdateTrackerVisibility()
    if self.ui and self.ui.trackerFrame then
        self.ui.trackerFrame:SetShown(self:GetSetting("showTracker") and true or false)
    end
end

-- Show the tracker when you pick up a fishing pole (and optionally hide it when you put it away).
-- Only reacts when the main hand actually changes between pole and not-pole.
local poleWatcher = CreateFrame("Frame")
poleWatcher:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
poleWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
poleWatcher:SetScript("OnEvent", function(_, event, slot)
    if not BB.db then return end
    if event == "PLAYER_EQUIPMENT_CHANGED" and slot ~= (INVSLOT_MAINHAND or 16) then return end

    local hasPole = BB:IsFishingPoleEquipped()
    if event == "PLAYER_ENTERING_WORLD" then
        BB.hadPoleEquipped = hasPole -- just remember the starting state
        return
    end
    if hasPole == BB.hadPoleEquipped then return end
    BB.hadPoleEquipped = hasPole

    if hasPole and BB:GetSetting("showTrackerWithPole") then
        BB:SetSetting("showTracker", true)
        BB:UpdateTrackerVisibility()
    elseif not hasPole and BB:GetSetting("hideTrackerWithoutPole") then
        BB:SetSetting("showTracker", false)
        BB:UpdateTrackerVisibility()
    end
end)

function BB:ResetTrackerPosition()
    if self.ui and self.ui.trackerFrame then
        self:SetSetting("trackerPosition", nil) -- from before 1.1.0
        self.ui.trackerFrame:ResetPlace()
        print("|cFF80FF80Bobber Buddy|r: Tracker size and position have been reset.")
    end
end
