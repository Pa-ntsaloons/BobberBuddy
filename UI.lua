--[[
    BobberBuddy - UI Module
    The session tracker window: fishing skill, session stats and this session's catches.
    The frame around it is Window.lua.
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy

-- "Sells about 4.2 a day (region, 31% of listings): ~6 days for 25." nil when the sell rate isn't known
-- (it comes from TradeSkillMaster). Returns the text and how many days it takes.
local function SellThroughLine(itemID, units)
    local st = BB:GetSellThrough(itemID)
    if not st then return nil end
    local rate = st.rate and string.format(", %d%% of listings sell", math.floor(st.rate * 100 + 0.5)) or ""
    if st.perDay <= 0 then
        return "|cFFFF8040Rarely sells: TradeSkillMaster shows none sold a day" .. rate .. ".|r", math.huge
    end
    local per = st.perDay < 10 and string.format("%.1f", st.perDay) or tostring(math.floor(st.perDay + 0.5))
    local text = "Sells about " .. per .. " a day region-wide" .. rate
    if not units or units <= 0 then return text .. ".", 0 end
    local days = units / st.perDay
    local long
    if days < 1 then long = "under a day"
    elseif days < 14 then long = "~" .. math.ceil(days) .. (math.ceil(days) == 1 and " day" or " days")
    else long = "~" .. math.floor(days / 7 + 0.5) .. " weeks" end
    local line = text .. ": " .. long .. " for " .. math.floor(units + 0.5) .. "."
    if days > 14 then line = "|cFFFF8040" .. line .. "|r" end
    return line, days
end

-- How what a Profit row tells you to sell actually sells (TradeSkillMaster), or nil without TSM
local function ProfitSellLine(advice)
    if not (TSM_API and TSM_API.GetCustomPriceValue) then return nil end
    local itemID, units = advice.itemID, advice.count
    local step = (advice.verdict == "cook" or advice.learn) and advice.best or nil
    while step do
        itemID, units = step.details.output, math.floor(units / step.need) * step.made
        step = step.nextStep
    end
    local name = BB.compat.GetItemInfo(itemID) or ("item " .. itemID)
    return name .. ": " .. (SellThroughLine(itemID, math.floor(units)) or "TradeSkillMaster has no sales data.")
end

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

    -- The Fishing tab: everything below is on this page, so the Profit tab can take its place
    local page = CreateFrame("Frame", nil, frame)
    page:SetAllPoints(frame)
    ui.fishingPage = page

    local zone = Text(page, "GameFontHighlightSmall")
    zone:SetPoint("TOPLEFT")
    zone:SetPoint("TOPRIGHT")
    zone:SetWordWrap(false)
    zone:SetTextColor(0.8, 0.8, 0.8)
    ui.zoneText = zone

    -- Fishing skill: heading, a skill bar with "89 / 150" on it, and the next skill-up estimate
    local skillLabel = SectionLabel(page, "Fishing Skill")
    skillLabel:SetPoint("TOPLEFT", 0, -18)

    local barBorder = CreateFrame("Frame", nil, page, "BackdropTemplate")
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

    local nextUp = Text(page, "GameFontHighlightSmall")
    nextUp:SetPoint("TOPLEFT", barBorder, "BOTTOMLEFT", 2, -5)
    nextUp:SetJustifyH("LEFT")
    ui.nextSkillText = nextUp

    local skillHover = CreateFrame("Frame", nil, page)
    skillHover:SetPoint("TOPLEFT", skillLabel, "TOPLEFT", 0, 2)
    skillHover:SetPoint("BOTTOMRIGHT", nextUp, "BOTTOMRIGHT", 0, -2)
    skillHover:EnableMouse(true)
    skillHover:SetScript("OnEnter", function(self) BB:ShowSkillTooltip(self) end)
    skillHover:SetScript("OnLeave", GameTooltip_Hide)
    window:DragFrom(skillHover)

    -- What's left to fish with: lures in your bags, and empty bag slots for the catch
    local supplies = Text(page, "GameFontHighlightSmall")
    supplies:SetPoint("TOPLEFT", nextUp, "BOTTOMLEFT", 0, -3)
    supplies:SetJustifyH("LEFT")
    ui.suppliesText = supplies
    local suppliesHover = CreateFrame("Frame", nil, page)
    suppliesHover:SetPoint("TOPLEFT", supplies, "TOPLEFT")
    suppliesHover:SetPoint("BOTTOMRIGHT", supplies, "BOTTOMRIGHT")
    Tooltip(suppliesHover, "Lures and bag room", "Fishing lures in your bags, and empty bag slots left for what you fish up.")
    local suppliesWatcher = CreateFrame("Frame")
    suppliesWatcher:RegisterEvent("BAG_UPDATE_DELAYED")
    suppliesWatcher:SetScript("OnEvent", function() BB:UpdateSupplies() end)

    -- Session stats grid
    local statsLabel = SectionLabel(page, "Session")
    statsLabel:SetPoint("TOPLEFT", supplies, "BOTTOMLEFT", 0, -12)

    local cells = {
        catches = StatCell(page, "Catches:"),
        total = StatCell(page, "Lifetime:"),
        casts = StatCell(page, "Casts:"),
        time = StatCell(page, "Time:"),
        value = StatCell(page, "Value:"),
        perHour = StatCell(page, "|TInterface\\MoneyFrame\\UI-GoldIcon:0|t/hr:"),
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
    local listLabel = SectionLabel(page, "This Session")
    listLabel:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -12)
    ui.listLabel = listLabel

    local moreText = Text(page, "GameFontDisableSmall")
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
    local scroll = CreateFrame("ScrollFrame", nil, page)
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

    self:CreateProfitPage(frame)
    self:CreateFlipPage(frame)
    self:CreateTrackerTabs(window)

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
    if ui.profitContent then
        ui.profitStatus:SetWidth(width)
        ui.profitContent:SetWidth(width)
        ui.profitEmpty:SetWidth(width - 4)
        if ui.profitPage:IsShown() then self:UpdateProfitPage() end
    end
    if ui.flipContent then
        ui.flipStatus:SetWidth(width)
        ui.flipContent:SetWidth(width)
        ui.flipEmpty:SetWidth(width - 4)
        if ui.flipPage:IsShown() then self:UpdateFlipPage() end
    end
    ui.scroll:UpdateScrollChildRect()
    ui.scroll:SetVerticalScroll(math.min(ui.scroll:GetVerticalScroll(), ui.scroll:GetVerticalScrollRange()))
    self:UpdateMoreText()
end

-- Skill, stats and value; cheap enough to refresh every second
function BB:UpdateSupplies()
    local ui = self.ui
    if not (ui and ui.suppliesText) then return end
    local GetCount = (C_Item and C_Item.GetItemCount) or GetItemCount
    local lures = 0
    for itemID in pairs(self.LURES) do lures = lures + (GetCount and GetCount(itemID) or 0) end
    local Free = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
    local free = 0
    for bag = 0, NUM_BAG_SLOTS or 4 do
        local n, family = nil, nil
        if Free then n, family = Free(bag) end
        if n and (family or 0) == 0 then free = free + n end -- general bags only: fish don't go in the others
    end
    local function Colored(n, low) return (n <= low and (n == 0 and "|cFFFF4040" or "|cFFFFB040") or "|cFFFFFFFF") .. n .. "|r" end
    -- Bag space: caution yellow from three slots, red at one or none
    local function FreeColored(n)
        return (n <= 1 and "|cFFFF2020" or n <= 3 and "|cFFFFD100" or "|cFFFFFFFF") .. n .. "|r"
    end
    -- The reagent bag takes fish (crafting reagents) but not other loot, so it's shown apart
    local reagent = 0
    local rbag = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if Free and rbag then reagent = Free(rbag) or 0 end
    ui.suppliesText:SetText("Lures: " .. Colored(lures, 2) .. "    Bag slots free: " .. FreeColored(free) ..
        (reagent > 0 and (" (+" .. reagent .. " reagent bag)") or ""))
end

function BB:UpdateStatsLine()
    local ui = self.ui
    if not ui or not ui.cells then return end
    local cells = ui.cells
    self:UpdateSupplies()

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
            ui.nextSkillText:SetText(skill.max >= 300 and ""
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

---------------------------------------------------------------------------
-- Tabs: Fishing (the tracker), Profit (sell raw or cook?) and Flip (buy fish, cook, sell)
---------------------------------------------------------------------------
local TAB_FISHING, TAB_PROFIT, TAB_FLIP = 1, 2, 3

function BB:CreateTrackerTabs(frame)
    -- Blizzard's tab buttons hanging under the window, like the character window's
    local template = "CharacterFrameTabButtonTemplate"
    if C_XMLUtil and C_XMLUtil.GetTemplateInfo and C_XMLUtil.GetTemplateInfo("PanelTabButtonTemplate") then
        template = "PanelTabButtonTemplate"
    end
    local tabs = {}
    for i, label in ipairs({ "Fishing", "Profit", "Flip" }) do
        local tab = CreateFrame("Button", frame:GetName() .. "Tab" .. i, frame, template)
        tab:SetID(i)
        tab:SetText(label)
        tab:SetScript("OnClick", function(t) BB:SelectTrackerTab(t:GetID()) end)
        if i == 1 then
            tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 8, 2)
        else
            tab:SetPoint("LEFT", tabs[i - 1], "RIGHT", -14, 0)
        end
        if PanelTemplates_TabResize then PanelTemplates_TabResize(tab, 0) end
        tabs[i] = tab
    end
    frame.Tabs = tabs
    if PanelTemplates_SetNumTabs then PanelTemplates_SetNumTabs(frame, #tabs) end
    Tooltip(tabs[TAB_PROFIT], "Profit",
        "Fish in your bags that you or your alts can cook or craft: sell them raw on the auction house, " ..
        "or cook them first? Below them, recipes nobody knows yet that would earn more. Needs Altoholic for your characters' recipes, and Auctionator or TradeSkillMaster for prices.")
    Tooltip(tabs[TAB_FLIP], "Flip",
        "Cooking flips: buy the fish on the auction house, cook it, and sell the dish. Every fish recipe you or " ..
        "your alts know, with what one cook earns at today's prices, best first. Below them, fish recipes nobody " ..
        "knows yet that would pay. Needs Altoholic for your characters' recipes, and auction prices.")
    self:SelectTrackerTab(TAB_FISHING)
end

function BB:SelectTrackerTab(id)
    local ui = self.ui
    ui.selectedTab = id
    if PanelTemplates_SetTab then PanelTemplates_SetTab(ui.trackerFrame, id) end
    ui.fishingPage:SetShown(id == TAB_FISHING)
    ui.profitPage:SetShown(id == TAB_PROFIT)
    ui.flipPage:SetShown(id == TAB_FLIP)
    if id == TAB_PROFIT then
        self:RefreshLegacyRanks()
        self:UpdateProfitPage()
    elseif id == TAB_FLIP then
        self:RefreshLegacyRanks()
        self:UpdateFlipPage()
    end
end

-- Profit rows: icon, "Fish x12", and the advice on the right; hover for the sums
-- "Fish x20" with the gold on the right; "Mail to <alt>" when someone else crafts it; then the
-- plan, wrapped over as many lines as it needs. Rows are as tall as their text.
local PROFIT_ROW_HEIGHT = 30 -- the smallest a row gets
local function CreateProfitRow(parent)
    local row = CreateFishRow(parent)
    row:SetHeight(PROFIT_ROW_HEIGHT)
    row.icon:ClearAllPoints()
    row.icon:SetPoint("TOPLEFT", 2, -2)
    row.countText:ClearAllPoints()
    row.countText:SetPoint("TOPRIGHT", -4, -3)
    row.nameText:ClearAllPoints()
    row.nameText:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -1)
    row.nameText:SetPoint("RIGHT", row.countText, "LEFT", -6, 0)
    local mail = Text(row, "GameFontHighlightSmall")
    mail:SetPoint("TOPLEFT", row.nameText, "BOTTOMLEFT", 0, -3)
    mail:SetWidth(row:GetWidth() - 30)
    mail:SetJustifyH("LEFT")
    mail:SetTextColor(0.55, 0.8, 1)
    row.mailText = mail
    local detail = Text(row, "GameFontHighlightSmall")
    detail:SetWidth(row:GetWidth() - 30) -- a fixed width, so the wrapped height can be measured
    detail:SetJustifyH("LEFT")
    detail:SetJustifyV("TOP")
    detail:SetWordWrap(true)
    detail:SetNonSpaceWrap(true)
    detail:SetTextColor(0.7, 0.7, 0.7)
    row.detailText = detail
    local have = Text(row, "GameFontHighlightSmall")
    have:SetWidth(row:GetWidth() - 30)
    have:SetJustifyH("LEFT")
    have:SetWordWrap(true)
    have:SetTextColor(0.5, 0.9, 0.5)
    have:SetPoint("TOPLEFT", detail, "BOTTOMLEFT", 0, -3)
    row.haveText = have
    row:SetScript("OnEnter", function(self) BB:ShowProfitTooltip(self, self.advice, self.mailTo) end)
    -- Click at a mailbox: attach the stack to a mail for whoever crafts it next. Shift-click still links.
    row:SetScript("OnClick", function(self)
        if IsModifiedClick and IsModifiedClick() then
            local link = self.itemID and select(2, BB.compat.GetItemInfo(self.itemID))
            if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
        elseif self.mailTo then
            BB:AttachToMail(self.mailTo.name, self.mailTo.itemID, self.mailTo.count)
        end
    end)
    return row
end

local function Money(copper)
    return BB.FormatMoneyShort and BB.FormatMoneyShort(copper) or BB.FormatMoney(copper)
end

-- A small warning icon for characters Altoholic has no recipes saved for. Hover lists them; hidden when none.
local function CreateScanWarning(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    local tex = b:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetTexture("Interface\\DialogFrame\\DialogAlertIcon")
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("No recipes saved yet", 1, 0.5, 0.25)
        for _, name in ipairs(self.names or {}) do GameTooltip:AddLine(name, 1, 1, 1) end
        GameTooltip:AddLine(self.hint or "Open that profession window once so Altoholic records it.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:Hide()
    return b
end

-- The Profit tab's three lists
local PROFIT_GROUPS = {
    { key = "cooking", title = "Cooking" },
    { key = "alchemy", title = "Alchemy" },
    { key = "other", title = "Other" },
}

function BB:CreateProfitPage(frame)
    local ui = self.ui
    local innerWidth = WIDTH - BB.Window.LEFT - BB.Window.RIGHT -- until the window is laid out
    local page = CreateFrame("Frame", nil, frame)
    page:SetAllPoints(frame)
    page:Hide()
    ui.profitPage = page

    local heading = SectionLabel(page, "Sell Raw or Cook?")
    heading:SetPoint("TOPLEFT", 0, -2)

    local status = Text(page, "GameFontDisableSmall")
    status:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -4)
    status:SetWidth(innerWidth)
    status:SetJustifyH("LEFT")
    ui.profitStatus = status
    ui.profitScanWarn = CreateScanWarning(page)
    ui.profitScanWarn:SetPoint("TOPRIGHT", 0, -2)

    local scroll = CreateFrame("ScrollFrame", nil, page)

    ui.profitGroups = {}
    for i, group in ipairs(PROFIT_GROUPS) do
        local button = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
        button:SetSize((innerWidth - 8) / 3, 20)
        if i == 1 then
            button:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -6)
        else
            button:SetPoint("LEFT", ui.profitGroups[i - 1], "RIGHT", 4, 0)
        end
        button.key, button.title = group.key, group.title
        button:SetText(group.title)
        button:SetScript("OnClick", function()
            BB.db.profitGroup = group.key
            scroll:SetVerticalScroll(0)
            BB:UpdateProfitPage()
        end)
        ui.profitGroups[i] = button
    end

    scroll:SetPoint("TOPLEFT", ui.profitGroups[1], "BOTTOMLEFT", 0, -6)
    scroll:SetPoint("BOTTOMRIGHT")
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(innerWidth, ROW_HEIGHT)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        local range = s:GetVerticalScrollRange()
        s:SetVerticalScroll(math.min(math.max(s:GetVerticalScroll() - delta * ROW_HEIGHT * 2, 0), range))
    end)
    ui.profitContent = content
    ui.profitRows = {}

    local empty = Text(content, "GameFontDisableSmall")
    empty:SetPoint("TOPLEFT", 2, -4)
    empty:SetWidth(innerWidth - 4)
    empty:SetJustifyH("LEFT")
    ui.profitEmpty = empty

    -- Prices and bags change: redraw (at most twice a second) while the tab is open
    local pending = false
    page:RegisterEvent("BAG_UPDATE_DELAYED")
    page:SetScript("OnEvent", function()
        if pending or not page:IsShown() then return end
        pending = true
        C_Timer.After(0.5, function()
            pending = false
            if page:IsShown() then BB:UpdateProfitPage() end
        end)
    end)
end

local function ItemNameOf(itemID)
    return BB.compat.GetItemInfo(itemID) or ("item " .. itemID)
end

function BB:UpdateProfitPage()
    local ui = self.ui
    if not (ui and ui.profitPage and ui.profitPage:IsShown()) then return end
    for _, row in ipairs(ui.profitRows) do row:Hide() end

    if not self:HasDataStore() then
        ui.profitStatus:SetText("")
        ui.profitEmpty:SetText("This tab needs Altoholic (its DataStore modules) to know which recipes " ..
            "you and your alts have. Open each character's Cooking and Alchemy windows once so Altoholic records them.")
        ui.profitEmpty:Show()
        ui.profitScanWarn:Hide()
        return
    end

    local rank, detected = self:GetMasterChefRank(BB.MyCharName())
    local _, _, unscanned = self:GetKnownRecipes()
    ui.profitStatus:SetText("Master Chef rank " .. rank .. (detected and "" or " (set in options)") ..
        ". Auction prices after the 5% cut. Hover a fish for the sums.")
    ui.profitScanWarn.names, ui.profitScanWarn.hint = unscanned, "Open that profession window once so Altoholic records it."
    ui.profitScanWarn:SetShown(#unscanned > 0)

    local all = self:GetProfitAdvice()
    local selected = self.db.profitGroup or "cooking"
    local counts, rows = {}, {}
    for _, advice in ipairs(all) do
        counts[advice.group] = (counts[advice.group] or 0) + 1
        if advice.group == selected then rows[#rows + 1] = advice end
    end
    for _, button in ipairs(ui.profitGroups) do
        button:SetWidth((ui.profitContent:GetWidth() - 8) / 3)
        button:SetText(button.title .. " (" .. (counts[button.key] or 0) .. ")")
        if button.key == selected then button:LockHighlight() else button:UnlockHighlight() end
    end

    local me = BB.MyCharName()
    local top = 0
    for i, advice in ipairs(rows) do
        ui.profitRows[i] = ui.profitRows[i] or CreateProfitRow(ui.profitContent)
        local row = ui.profitRows[i]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", ui.profitContent, "TOPLEFT", 0, -top)
        local rowWidth = ui.profitContent:GetWidth()
        row:SetWidth(rowWidth)
        row.mailText:SetWidth(rowWidth - 30)
        row.detailText:SetWidth(rowWidth - 30)
        row.haveText:SetWidth(rowWidth - 30)
        row:Show()

        -- Who does each step, in order, leaving out repeats: "Mail to Bob, then Ann"
        -- (you're left out: your own steps need no mail)
        local crafters, step = {}, (advice.verdict == "cook" or advice.learn) and advice.best or nil
        while step do
            local who = step.char.name
            if who ~= me and who ~= crafters[#crafters] then crafters[#crafters + 1] = who end
            step = step.nextStep
        end

        -- What to mail, and to whom: the input of the first step someone else does
        row.mailTo = nil
        step = (advice.verdict == "cook" or advice.learn) and advice.best or nil
        local input, amount = advice.itemID, advice.count
        while step do
            if step.char.name ~= me then
                row.mailTo = { name = step.char.name, itemID = input, count = amount }
                break
            end
            input, amount = step.details.output, nil
            step = step.nextStep
        end
        if advice.mailName then -- a material for an alt's trade
            crafters[1] = advice.mailName
            row.mailTo = { name = advice.mailName, itemID = advice.itemID, count = advice.count }
        end
        if row.mailTo and not row.mailTo.count then
            local GetCount = (C_Item and C_Item.GetItemCount) or GetItemCount
            row.mailTo.count = GetCount and GetCount(row.mailTo.itemID) or 0
        end
        row.mailText:SetText(#crafters > 0 and ("Mail to " .. table.concat(crafters, ", then ")) or "")
        row.mailText:SetShown(#crafters > 0)
        row.detailText:ClearAllPoints()
        row.detailText:SetPoint("TOPLEFT", #crafters > 0 and row.mailText or row.nameText, "BOTTOMLEFT", 0, -3)
        row.advice, row.itemID, row.count = advice, advice.itemID, advice.count

        local name, _, quality = BB.compat.GetItemInfo(advice.itemID)
        row.icon:SetTexture(select(5, BB.compat.GetItemInfoInstant(advice.itemID)) or 134400)
        local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        row.nameText:SetTextColor(color and color.r or 1, color and color.g or 1, color and color.b or 1)
        row.nameText:SetText((name or ("item " .. advice.itemID)) .. " x" .. advice.count)
        if advice.learn then
            local recipe
            local step = advice.best
            while step and not recipe do
                if step.char.unlearned then recipe = step.details.name or ItemNameOf(step.details.output) end
                step = step.nextStep
            end
            local plan = {}
            step = advice.best
            while step do
                plan[#plan + 1] = ItemNameOf(step.details.output)
                step = step.nextStep
            end
            if advice.locked then
                -- Can't be learned until a character levels up: greyed out
                row.nameText:SetTextColor(0.5, 0.5, 0.5)
                row.detailText:SetText("|cFF808080Learn " .. (recipe or "?") .. ": " .. table.concat(plan, " > ") .. "|r")
                row.countText:SetText("|cFF808080Learn +" .. Money(advice.learnGain) .. "|r")
            else
                row.detailText:SetText("|cFFFFD100Learn|r " .. (recipe or "?") .. ": > " .. table.concat(plan, " > "))
                row.countText:SetText("|cFFFFD100Learn +" .. Money(advice.learnGain) .. "|r")
            end
        elseif advice.verdict == "cook" then
            local made = advice.best.char.profession
            local verb = advice.best.details.knife and "Cut" or made == "cooking" and "Cook"
                or made == "fishing" and "Build" or "Craft"
            -- Name what to sell in the end: "Firefin Snapper x20 > Fire Oil > Elixir of Fire Power"
            local chain, step = {}, advice.best
            while step do
                chain[#chain + 1] = ItemNameOf(step.details.output)
                step = step.nextStep
            end
            row.detailText:SetText(verb .. ": > " .. table.concat(chain, " > ") .. ", then sell")
            row.countText:SetText("|cFF40FF40+" .. Money(advice.gain) .. "|r")
        else
            row.detailText:SetText(advice.note or "Sell as is: nothing you can make earns more")
            local now = advice.mat and (" " .. Money((advice.rawEach or 0) * advice.count)) or " raw"
            row.countText:SetText("|cFFA0A0A0Sell" .. now .. "|r")
        end

        local bank = advice.bank
        if bank then
            local cook = bank.option.char.name
            local dish = ItemNameOf(bank.option.details.output) .. (cook ~= me and (" (" .. cook .. ")") or "")
            local full = bank.fullFish .. " fill an oven: +" .. Money(bank.gain)
            local text
            if advice.verdict == "cook" and advice.best.details.oven then
                text = "Or bank them: " .. full .. ". You have " .. bank.held .. "."
            elseif bank.held < bank.breakFish then
                text = "Bank for Iron Oven " .. dish .. ": pays from " .. bank.breakFish .. ", you have " ..
                    bank.held .. " (" .. (bank.breakFish - bank.held) .. " more). " .. full .. "."
            else
                text = "Enough for Iron Oven " .. dish .. ": you have " .. bank.held .. " (pays from " ..
                    bank.breakFish .. "), gather them and cook. " .. full .. "."
            end
            if advice.verdict == "cook" then
                row.detailText:SetText((row.detailText:GetText() or "") .. "\n|cFF80C0FF" .. text .. "|r")
            else
                row.detailText:SetText("|cFF80C0FF" .. text .. "|r")
                row.countText:SetText("|cFF80C0FFBank|r")
            end
        end

        local sells = ProfitSellLine(advice)
        if sells then
            row.detailText:SetText((row.detailText:GetText() or "") .. "\n|cFF999999" .. sells .. "|r")
        end

        -- What your characters already have of the things this plan makes
        local have, step2 = {}, (advice.verdict == "cook" or advice.learn) and advice.best or nil
        while step2 do
            local holdings = self:GetHoldings(step2.details.output)
            if #holdings > 0 then
                have[#have + 1] = ItemNameOf(step2.details.output) .. ": " .. BB.DescribeHoldings(holdings)
            end
            step2 = step2.nextStep
        end
        row.haveText:SetText(#have > 0 and ("Have " .. table.concat(have, "; ")) or "")
        row.haveText:SetShown(#have > 0)

        -- As tall as the wrapped text
        local height = 3 + (row.nameText:GetStringHeight() or 12) + 3 + (row.detailText:GetStringHeight() or 12) + 5
        if #have > 0 then height = height + (row.haveText:GetStringHeight() or 12) + 3 end
        if #crafters > 0 then height = height + (row.mailText:GetStringHeight() or 12) + 3 end
        height = math.max(PROFIT_ROW_HEIGHT, math.ceil(height))
        row:SetHeight(height)
        top = top + height
    end
    ui.profitEmpty:SetText(#all == 0 and "No fish or pearls in your bags." or "Nothing in your bags for this list.")
    ui.profitEmpty:SetShown(#rows == 0)
    ui.profitContent:SetHeight(math.max(top, PROFIT_ROW_HEIGHT))
    self:UpdateKnifeButton(all)
end

---------------------------------------------------------------------------
-- The Chef's Knife button: when the Profit tab says to cut a fish, one click per fish.
-- Using items needs a secure button. It stands on its own beside the window rather than inside it,
-- because a window holding a secure button can't be closed or scrolled in combat.
---------------------------------------------------------------------------
local CHEFS_KNIFE = 273636
local knife -- the button, made the first time it's needed
local knifeFish -- the fish the Profit tab says to cut

local function KnifeCount()
    local GetCount = (C_Item and C_Item.GetItemCount) or GetItemCount
    return GetCount and GetCount(CHEFS_KNIFE) or 0
end

local function FindInBags(itemID)
    for bag = 0, NUM_TOTAL_EQUIPPED_BAG_SLOTS or 5 do
        for slot = 1, BB.compat.GetContainerNumSlots(bag) or 0 do
            local info = C_Container and C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and not info.isLocked then return bag, slot end
        end
    end
end

-- With one of these open, "/use" on a bag slot would sell, mail or move the fish instead
local function BusyWindow()
    for _, name in ipairs({ "MerchantFrame", "MailFrame", "BankFrame", "AuctionHouseFrame", "AuctionFrame",
        "TradeFrame", "GuildBankFrame" }) do
        local frame = _G[name]
        if frame and frame:IsShown() then return true end
    end
end

local function WhereIsKnife()
    for _, h in ipairs(BB:HasDataStore() and BB:GetHoldings(CHEFS_KNIFE) or {}) do
        if h.name == BB.MyCharName() and h.bank > 0 then return "It's in your bank." end
        if h.name == BB.MyCharName() and h.mail > 0 then return "It's in your mail." end
    end
    return "A vendor sells it."
end

local function CreateKnifeButton()
    local button = CreateFrame("Button", "BobberBuddyKnifeButton", UIParent,
        "SecureActionButtonTemplate,BackdropTemplate")
    button:SetSize(190, 44)
    button:SetFrameStrata("HIGH")
    button:SetClampedToScreen(true)
    button:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    button:SetBackdropColor(0, 0, 0, 0.9)
    button:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(32, 32)
    icon:SetPoint("LEFT", 6, 0)
    button.icon = icon
    local label = Text(button, "GameFontHighlightSmall")
    label:SetPoint("LEFT", icon, "RIGHT", 6, 0)
    label:SetPoint("RIGHT", -6, 0)
    label:SetJustifyH("LEFT")
    button.label = label

    button:RegisterForClicks("AnyUp", "AnyDown")
    button:SetAttribute("type", "macro")
    button:SetScript("PreClick", function(btn, _, down)
        if down ~= nil and down ~= GetCVarBool("ActionButtonUseKeyDown") then return end
        if InCombatLockdown() then return end
        local text = ""
        local bag, slot = FindInBags(knifeFish)
        if KnifeCount() == 0 then
            print("|cFFFF8080Bobber Buddy:|r put your Chef's Knife in your bags. " .. WhereIsKnife())
        elseif BusyWindow() then
            print("|cFFFF8080Bobber Buddy:|r close the vendor, mail, bank, auction or trade window first.")
        elseif bag then
            text = "/use item:" .. CHEFS_KNIFE .. "\n/use " .. bag .. " " .. slot
        end
        btn:SetAttribute("macrotext", text)
    end)

    -- Keep beside the window, and go when the Profit tab does (never touched in combat)
    button:SetScript("OnUpdate", function(btn)
        if InCombatLockdown() then return end
        local page = BB.ui and BB.ui.profitPage
        if not (page and page:IsVisible()) then btn:Hide() return end
        local window = BB.ui.trackerFrame
        local scale = window:GetEffectiveScale() / UIParent:GetEffectiveScale()
        local left, right, top = window:GetLeft(), window:GetRight(), window:GetTop()
        if not (left and right and top) then return end
        local x = right * scale + 4
        if x + btn:GetWidth() > UIParent:GetWidth() then x = left * scale - btn:GetWidth() - 4 end
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, top * scale - 40)
    end)

    -- Gone before combat locks it, back after
    button:RegisterEvent("PLAYER_REGEN_DISABLED")
    button:RegisterEvent("PLAYER_REGEN_ENABLED")
    button:SetScript("OnEvent", function(btn, event)
        if event == "PLAYER_REGEN_DISABLED" then
            btn:Hide()
        else
            BB:UpdateProfitPage()
        end
    end)

    if BB.KeepVisibleWhileFishing then BB:KeepVisibleWhileFishing(button) end
    button:Hide()
    return button
end

function BB:UpdateKnifeButton(rows)
    if InCombatLockdown() then return end
    local me, row = BB.MyCharName(), nil
    for _, advice in ipairs(rows) do
        if advice.verdict == "cook" and advice.best.details.knife and advice.best.char.name == me then
            row = advice
            break
        end
    end
    if not row then
        if knife then knife:Hide() end
        return
    end
    knife = knife or CreateKnifeButton()
    knifeFish = row.itemID
    if KnifeCount() > 0 then
        knife.icon:SetTexture(select(5, BB.compat.GetItemInfoInstant(row.itemID)) or 134400)
        knife.label:SetText("Cut " .. ItemNameOf(row.itemID) .. "\n|cFF999999" .. row.count ..
            " left, one click each|r")
    else
        knife.icon:SetTexture(select(5, BB.compat.GetItemInfoInstant(CHEFS_KNIFE)) or 134400)
        knife.label:SetText("|cFFFFD100Put your Chef's Knife in your bags|r\n|cFF999999" .. WhereIsKnife() .. "|r")
    end
    knife:Show()
end

-- The sums behind a row's advice: the chosen chain step by step, what you'd get selling after
-- each step, and the other things each step's result could be made into
local function ItemName(itemID)
    return BB.compat.GetItemInfo(itemID) or ("item " .. itemID)
end

-- Per fish, if step k of the chain is swapped for `alt` (alt's own best continuation after it)
local function PerFishWith(steps, k, alt)
    local value = alt.perCraft / alt.need
    for i = k - 1, 1, -1 do
        value = (value * steps[i].made - steps[i].otherCost) / steps[i].need
    end
    return value
end

-- "Where to get it" for a recipe, from the recipe data: one line per way of getting it
local function ZoneName(areaID)
    local name = C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(areaID)
    return name or ("zone " .. areaID)
end

local function FactionName(factionID)
    if C_Reputation and C_Reputation.GetFactionDataByID then
        local data = C_Reputation.GetFactionDataByID(factionID)
        if data and data.name then return data.name end
    end
    if GetFactionInfoByID then
        local name = GetFactionInfoByID(factionID)
        if name then return name end
    end
    return "faction " .. factionID
end

local SOURCE_TEXT = { drop = "Drops in the world (check the auction house)", world_object = "Found in the world" }

local function RecipeSourceLines(info)
    local lines = {}
    local sources = {}
    for kind in (info.sources or ""):gmatch("[^,]+") do sources[kind] = true end
    if sources.trainer then
        lines[#lines + 1] = "Trainer" .. (info.trainerCost and (": " .. Money(info.trainerCost)) or "")
    end
    if sources.vendor then
        local what = info.item and ItemName(info.item) or "Recipe"
        local price = info.favor and (info.favor .. " Merchant's Favor") or (info.itemCost and Money(info.itemCost))
        -- Vendors for your side (and neutral ones); everyone's if none are
        local mine = UnitFactionGroup("player") == "Horde" and "H" or "A"
        local places, all = {}, {}
        for _, v in ipairs(info.vendors or {}) do
            local text = ZoneName(v[1]) .. (v[2] == "H" and " (Horde)" or v[2] == "A" and " (Alliance)" or "")
            all[#all + 1] = text
            if v[2] == "" or v[2] == mine then places[#places + 1] = ZoneName(v[1]) end
        end
        if #places == 0 then places = all end
        lines[#lines + 1] = "Vendor: " .. what .. (price and (", " .. price) or "") ..
            (#places > 0 and (" - " .. table.concat(places, ", ")) or "")
    end
    for _, q in ipairs(info.quests or {}) do
        local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(q[1])
        lines[#lines + 1] = "Quest: " .. (title or ("quest " .. q[1])) .. (q[2] > 0 and (" (level " .. q[2] .. ")") or "")
    end
    for kind, text in pairs(SOURCE_TEXT) do
        if sources[kind] then lines[#lines + 1] = text .. (info.item and (": " .. ItemName(info.item)) or "") end
    end
    if info.rep then
        local needs = {}
        for i = 1, #info.rep, 2 do
            needs[#needs + 1] = (_G["FACTION_STANDING_LABEL" .. info.rep[i + 1]] or "") .. " with " .. FactionName(info.rep[i])
        end
        lines[#lines + 1] = "Needs " .. table.concat(needs, " or ")
    end
    return lines
end

function BB:ShowProfitTooltip(owner, advice, mailTo)
    if not advice then return end
    local white, green, red = { 1, 1, 1 }, { 0.25, 1, 0.25 }, { 1, 0.4, 0.4 }
    local function Line(left, right, color)
        color = color or white
        GameTooltip:AddDoubleLine(left, right, 0.5, 0.8, 1, color[1], color[2], color[3])
    end
    local rawEach = advice.rawEach or 0
    local rawTotal = rawEach * advice.count

    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    -- A recipe nobody knows: show the recipe itself and where it comes from
    local unlearnedStep = advice.learn and advice.best
    while unlearnedStep and not unlearnedStep.char.unlearned do unlearnedStep = unlearnedStep.nextStep end
    local recipeID = unlearnedStep and unlearnedStep.details.id
    if not (recipeID and pcall(GameTooltip.SetSpellByID, GameTooltip, recipeID) and GameTooltip:NumLines() > 0) then
        GameTooltip:SetItemByID(advice.itemID)
    end
    if recipeID then
        local info = BB.GetRecipeLearnInfo(recipeID)
        local lines = info and RecipeSourceLines(info) or {}
        if #lines == 0 and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSourceText then
            local ok, text = pcall(C_TradeSkillUI.GetRecipeSourceText, recipeID)
            if ok and type(text) == "string" and text ~= "" then lines[1] = text end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Where to get it:", 1, 0.82, 0)
        if #lines == 0 then lines[1] = "Not known. Check a trainer, the profession's vendors, or the auction house." end
        for _, line in ipairs(lines) do GameTooltip:AddLine(line, 1, 1, 1, true) end
        GameTooltip:AddLine("For: " .. ItemName(advice.itemID) .. " x" .. advice.count, 0.5, 0.8, 1)
    end
    GameTooltip:AddLine(" ")
    if advice.learn then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("A recipe nobody on this realm knows yet would earn " .. Money(advice.learnGain) ..
            " more from these than your best option now.", 1, 0.82, 0, true)
    end
    Line("Sell raw (" .. (advice.rawProvider or advice.rawSource or "?") .. "):",
        advice.count .. " x " .. Money(rawEach) .. " = " .. Money(rawTotal))

    local best = advice.best
    if best then
        -- The whole batch at `perFish` per fish (oven cost on the first step, leftovers sold raw)
        local used = best.crafts * best.need
        local ovenTotal = (best.details.oven and best.oven and best.oven.share or 0) * best.crafts
        local function Batch(perFish) return perFish * used - ovenTotal + rawEach * (advice.count - used) end

        local steps, names = {}, {}
        local step = best
        while step do
            steps[#steps + 1] = step
            names[#names + 1] = ItemName(step.details.output)
            step = step.nextStep
        end

        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Best: " .. table.concat(names, " > "), 1, 0.82, 0, true)
        for i, st in ipairs(steps) do
            local made = st.char.profession
            local verb = st.details.knife and "Cut into" or made == "cooking" and "Cook"
                or made == "fishing" and "Build" or "Craft"
            GameTooltip:AddLine((#steps > 1 and ("Step " .. i .. ": ") or "") .. verb .. " " .. names[i] ..
                " (" .. BB.DescribeCook(st.char) .. ")", 1, 1, 1)
            if st.char.unlearned then
                local who = {}
                for _, c in ipairs(st.char.learners or {}) do
                    local bits = {}
                    if c.level then bits[#bits + 1] = "level " .. c.level end
                    if c.skill then bits[#bits + 1] = "skill " .. c.skill end
                    who[#who + 1] = c.name .. (#bits > 0 and (" (" .. table.concat(bits, ", ") .. ")") or "")
                end
                GameTooltip:AddLine("  Not learned yet - could be learned by " .. table.concat(who, ", ") .. ".",
                    1, 0.5, 0.25, true)
                if st.char.needSkill then
                    GameTooltip:AddLine("  Learned at skill " .. st.char.needSkill .. ", which needs character level " ..
                        st.char.needLevel .. ".", 1, 0.5, 0.25, true)
                end
                if st.char.locked then
                    GameTooltip:AddLine("  None of them is level " .. st.char.needLevel .. " yet.", 0.6, 0.6, 0.6, true)
                end
            end
            local made = string.format("%.2f", st.made):gsub("%.?0+$", "")
            Line("  Uses " .. st.need .. ", makes " .. made ..
                (st.chefRank > 0 and (" (Master Chef " .. st.chefRank .. ")") or ""),
                i == 1 and (best.crafts .. " times") or "")
            for _, r in ipairs(st.others or {}) do
                Line("  " .. r.count .. " x " .. ItemName(r.id) .. " (" .. r.source .. "):",
                    Money(r.each * r.count) .. " each time")
            end
            if i == 1 and st.details.oven and st.oven and st.oven.share then
                Line("  Iron Oven (" .. st.oven.how .. "):", st.oven.ovens .. " x " .. Money(st.oven.each))
                if st.oven.ovens > 1 then
                    GameTooltip:AddLine("  Needs " .. st.oven.ovens .. " ovens (15 min each) - only one can be placed per hour.",
                        1, 0.5, 0.25, true)
                end
            end
            if st.details.knife then
                GameTooltip:AddLine("  Needs a Chef's Knife (from a vendor).", 0.6, 0.6, 0.6, true)
            end
            if st.char.profession == "cooking" then
                Line("  Cook time:", string.format("%.1fs each", st.castTime) ..
                    (st.speed > 0 and string.format(" (%d%% faster, Stirring Rod)", st.speed * 100) or ""))
            end
        end

        -- Stop after any step: one may pay and the next not
        if #steps > 1 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Selling after each step:", 1, 0.82, 0)
            Line("  Raw:", Money(rawTotal))
            for i = 1, #steps do
                local total = Batch(BB.ValueIfStoppedAt(best, i))
                Line("  " .. names[i] .. ":", Money(total), i == #steps and green or (total < rawTotal and red or white))
            end
        end

        -- Everything else each step's input could have gone into
        for i, st in ipairs(steps) do
            local alternatives = i == 1 and (advice.options or {}) or (steps[i - 1].nextOptions or {})
            local shown = false
            for _, alt in ipairs(alternatives) do
                if alt ~= st then
                    if not shown then
                        GameTooltip:AddLine(" ")
                        GameTooltip:AddLine("Other uses of " .. (i == 1 and ItemName(advice.itemID) or names[i - 1]) .. ":",
                            1, 0.82, 0)
                        shown = true
                    end
                    local perFish = i == 1 and (alt.perCraft / alt.need) or PerFishWith(steps, i, alt)
                    local label = "  " .. ItemName(alt.details.output) .. " (" .. alt.char.name .. ")" ..
                        ((i == 1 and alt.details.oven) and " + oven" or "")
                    Line(label, Money(Batch(perFish)))
                end
            end
        end

        if advice.gain then
            GameTooltip:AddLine(" ")
            local verb = best.details.knife and "Cutting" or best.char.profession == "cooking" and "Cooking"
                or best.char.profession == "fishing" and "Building" or "Crafting"
            Line(verb .. (advice.gain > 0 and " earns:" or " loses:"), Money(math.abs(advice.gain)) .. " vs selling raw",
                advice.gain > 0 and green or red)
        end
    end
    if advice.note then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(advice.note, 1, 0.5, 0.25, true)
    end
    if mailTo then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("At a mailbox, click to put the " .. ItemName(mailTo.itemID) .. " in a mail to " ..
            mailTo.name .. ".", 0.55, 0.8, 1, true)
    end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Flip tab: buy fish on the auction house, cook, sell the dish.
-- Two modes: Fire (no oven) and Iron Oven (a plan for one oven's 15 minutes per cook).
---------------------------------------------------------------------------
local FLIP_ROW_HEIGHT = 30
local IRON_OVEN_ICON_ITEM = 279982
local OVEN_FULL = 15 * 60 - 30 -- within half a minute of full counts as full

local function CreateFlipRow(parent)
    local row = CreateFishRow(parent)
    row:SetHeight(FLIP_ROW_HEIGHT)
    row.icon:ClearAllPoints()
    row.icon:SetPoint("TOPLEFT", 2, -2)
    row.countText:ClearAllPoints()
    row.countText:SetPoint("TOPRIGHT", -4, -3)
    row.nameText:ClearAllPoints()
    row.nameText:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, -1)
    row.nameText:SetPoint("RIGHT", row.countText, "LEFT", -6, 0)
    local function Line(r, g, b)
        local fs = Text(row, "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        fs:SetWordWrap(true)
        fs:SetNonSpaceWrap(true)
        fs:SetTextColor(r, g, b)
        return fs
    end
    row.whoText = Line(0.55, 0.8, 1)
    row.detailText = Line(0.7, 0.7, 0.7)
    row.qtyText = Line(0.6, 0.9, 0.6)
    local band = row:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    band:SetColorTexture(1, 0.5, 0.1, 0.08)
    row.ovenBand = band
    row:SetScript("OnEnter", function(self)
        if self.plan then BB:ShowOvenTooltip(self, self.plan)
        elseif self.dish then BB:ShowOvenDishTooltip(self, self.dish, self.dishPlan)
        else BB:ShowFlipTooltip(self, self.flip) end
    end)
    return row
end

local function ModeButton(parent, label)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(62, 18)
    b:SetText(label)
    b:SetNormalFontObject("GameFontNormalSmall")
    b:SetHighlightFontObject("GameFontHighlightSmall")
    b:SetDisabledFontObject("GameFontHighlightSmall")
    return b
end

function BB:CreateFlipPage(frame)
    local ui = self.ui
    local innerWidth = WIDTH - BB.Window.LEFT - BB.Window.RIGHT
    local page = CreateFrame("Frame", nil, frame)
    page:SetAllPoints(frame)
    page:Hide()
    ui.flipPage = page

    -- Fire | Iron Oven, and Check quantities on the right
    local fire = ModeButton(page, "Fire")
    fire:SetPoint("TOPLEFT", 0, 0)
    local oven = ModeButton(page, "Iron Oven")
    oven:SetPoint("LEFT", fire, "RIGHT", 2, 0)
    fire:SetScript("OnClick", function() BB:SetSetting("flipMode", "fire"); BB:UpdateFlipPage() end)
    oven:SetScript("OnClick", function() BB:SetSetting("flipMode", "oven"); BB:UpdateFlipPage() end)
    Tooltip(fire, "Fire", "Recipes that need no oven, the best flip first: buy the fish, cook, sell the dish.")
    Tooltip(oven, "Iron Oven", "For each cook, a plan for one oven's 15 minutes: the fish already in their bags " ..
        "first, then fish to buy from what's listed. It's only worth it if, after the oven and the vendor " ..
        "ingredients, it earns more than selling those fish or cooking them on a fire, and more than fire flips " ..
        "in the same cooking time.")
    ui.flipFire, ui.flipOven = fire, oven

    -- Iron Oven only: how much room the plan may use. Click to cycle.
    local room = ModeButton(page, "")
    room:SetSize(150, 18)
    room:SetPoint("TOPLEFT", fire, "BOTTOMLEFT", 0, -4)
    room:SetScript("OnClick", function()
        local nextMode = { any = "bags", bags = "bank", bank = "any" }
        BB:SetSetting("flipOvenSpace", nextMode[BB:GetSetting("flipOvenSpace")] or "bags")
        BB:UpdateFlipPage()
    end)
    Tooltip(room, "Room for the plan", "Every fish and ingredient in an oven plan has to be carried at once. " ..
        "Click to change what the plan may use:\n|cFFFFFFFFNo limit|r - ignore inventory space.\n" ..
        "|cFFFFFFFFBags only|r - the cook's empty bag slots (stacks already in bags count as room for more of the same).\n" ..
        "|cFFFFFFFFBags + bank|r - bag and bank slots together, for camping next to the bank and swapping; fish " ..
        "already in the bank count too. The bank is as Altoholic last saw it: open it once. Camp next to a bank, " ..
        "e.g. Ratchet in the Barrens (neutral, with a bank by the docks), so you can swap fish and spices in as your bags empty.\n" ..
        "Dishes aren't counted - cooking frees more room than it takes.")
    ui.flipRoom = room

    -- With a locked plan and Auctionator: the fish still to buy, as an Auctionator shopping list
    local shop = ModeButton(page, "AH list")
    shop:SetSize(80, 18)
    shop:SetPoint("LEFT", room, "RIGHT", 4, 0)
    shop:SetScript("OnClick", function() BB:BuildShoppingList() end)
    Tooltip(shop, "Auctionator shopping list", "Puts the fish this locked plan still has to buy in an Auctionator " ..
        "shopping list called \"Bobber Buddy Oven\", each with its quantity and the most the plan pays for one " ..
        "(what you already hold is taken off). Search it in Auctionator's Shopping tab at the auction house. " ..
        "Vendor ingredients aren't in it.")
    ui.flipShop = shop

    -- Iron Oven, Bags + bank: a second row. Lock keeps the plan as it is; the other button then does the
    -- bank moves for the stage you're at (set up the cook, then each swap between phases).
    local lockBtn = ModeButton(page, "Lock plan")
    lockBtn:SetSize(70, 18)
    lockBtn:SetPoint("TOPLEFT", room, "BOTTOMLEFT", 0, -3)
    lockBtn:SetScript("OnClick", function()
        if BB:HasBankSwapLock() then
            BB:UnlockBankSwap()
        elseif not BB:LockBankSwapPlan(BB:GetMyOvenPlan()) then
            print("|cFF80FF80Bobber Buddy|r: no Bags + bank plan to lock.")
        end
    end)
    Tooltip(lockBtn, "Lock plan", "Remembers this Iron Oven plan as it is now. The live plan changes as you buy and " ..
        "cook, so lock it once the plan looks right, before you buy. Click again to unlock.")
    ui.flipLock = lockBtn

    local swap = ModeButton(page, "")
    swap:SetSize(160, 18)
    swap:SetPoint("LEFT", lockBtn, "RIGHT", 3, 0)
    swap:SetScript("OnClick", function()
        if BB:IsBankSwapDone() then BB:UnlockBankSwap() else BB:RunBankSwap() end
    end)
    Tooltip(swap, "Bank moves", "At the bank, with a locked plan:\n|cFFFFFFFFSet up cook|r - after buying, puts phase 1's " ..
        "ingredients in your bags and the ingredients for later phases in the bank.\n|cFFFFFFFFBank swap|r - after cooking a " ..
        "phase, puts the finished dishes in the bank and takes the next phase's ingredients out. When the bank has room " ..
        "for everything going in it goes in first; otherwise ingredients come out first to make room, and it repeats.\n" ..
        "Only the plan's own dishes and ingredients are moved, a stack at a time.\n" ..
        "|cFFFF8040Untested in game: if nothing moves it stops and says so.|r")
    ui.flipSwap = swap

    -- How stocked the bags are for the locked plan
    local progress = Text(page, "GameFontHighlightSmall")
    progress:SetPoint("TOPLEFT", lockBtn, "BOTTOMLEFT", 0, -3)
    progress:SetWidth(innerWidth)
    progress:SetJustifyH("LEFT")
    progress:Hide()
    ui.flipProgress = progress

    -- Fire only: show or hide the recipes nobody knows yet but a character could learn now
    local learn = ModeButton(page, "")
    learn:SetSize(150, 18)
    learn:SetPoint("TOPLEFT", fire, "BOTTOMLEFT", 0, -4)
    learn:SetScript("OnClick", function()
        BB:SetSetting("flipShowLearn", not BB:GetSetting("flipShowLearn"))
        BB:UpdateFlipPage()
    end)
    Tooltip(learn, "Learnable recipes", "Recipes none of your characters knows yet but one could learn now, " ..
        "and that would pay. Click to show or hide them.")
    ui.flipLearn = learn

    -- At the auction house: search every flip's fish and dishes for how many are listed at each price
    local check = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    check:SetSize(96, 18)
    check:SetPoint("TOPRIGHT", 0, 0)
    check:SetText("Check quantities")
    check:SetNormalFontObject("GameFontNormalSmall")
    check:SetHighlightFontObject("GameFontHighlightSmall")
    check:SetDisabledFontObject("GameFontDisableSmall")
    check:SetScript("OnClick", function()
        BB:CheckQuantities(BB:GetFlipAdvice().toCheck)
    end)
    check:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Check quantities")
        GameTooltip:AddLine("At the auction house: searches every fish, ingredient and dish on this tab, to see how " ..
            "many are listed at each price. The break-even quantities and the Iron Oven plans are worked out from " ..
            "that. Searching an item yourself (or with another addon) updates it too.", 1, 1, 1, true)
        if not BB:IsAuctionHouseOpen() then GameTooltip:AddLine("Open the auction house first.", 1, 0.5, 0.25, true) end
        GameTooltip:Show()
    end)
    check:SetScript("OnLeave", GameTooltip_Hide)
    ui.flipCheck = check
    ui.flipScanWarn = CreateScanWarning(page)
    ui.flipScanWarn:SetPoint("RIGHT", check, "LEFT", -4, 0)

    local status = Text(page, "GameFontDisableSmall")
    status:SetPoint("TOPLEFT", fire, "BOTTOMLEFT", 0, -6)
    status:SetWidth(innerWidth)
    status:SetJustifyH("LEFT")
    ui.flipStatus = status

    local scroll = CreateFrame("ScrollFrame", nil, page)
    scroll:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -8)
    scroll:SetPoint("BOTTOMRIGHT")
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(innerWidth, ROW_HEIGHT)
    scroll:SetScrollChild(content)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(s, delta)
        local range = s:GetVerticalScrollRange()
        s:SetVerticalScroll(math.min(math.max(s:GetVerticalScroll() - delta * ROW_HEIGHT * 2, 0), range))
    end)
    ui.flipContent = content
    ui.flipRows = {}

    local empty = Text(content, "GameFontDisableSmall")
    empty:SetPoint("TOPLEFT", 2, -4)
    empty:SetWidth(innerWidth - 4)
    empty:SetJustifyH("LEFT")
    ui.flipEmpty = empty

    -- New prices come in after the auction house (a scan) or a vendor, fish come and go: redraw then
    local pending = false
    page:RegisterEvent("AUCTION_HOUSE_CLOSED")
    page:RegisterEvent("MERCHANT_CLOSED")
    page:RegisterEvent("BAG_UPDATE_DELAYED")
    page:SetScript("OnEvent", function()
        if pending or not page:IsShown() then return end
        pending = true
        C_Timer.After(0.5, function()
            pending = false
            if page:IsShown() then BB:UpdateFlipPage() end
        end)
    end)
end

function BB:UpdateFlipScanButton()
    local ui = self.ui
    if not (ui and ui.flipCheck) then return end
    local checking, done, total = self:IsCheckingQuantities()
    if checking then
        ui.flipCheck:SetText(string.format("Checking %d/%d", done, total))
        ui.flipCheck:Disable()
    else
        ui.flipCheck:SetText("Check quantities")
        ui.flipCheck:SetEnabled(self:IsAuctionHouseOpen())
    end
end

local function Ago(when)
    if not when then return nil end
    return BB.FormatDuration(time() - when) .. " ago"
end

-- "Pays up to 14s per Raw Redgill: 37 fish, 37 cooks, +4g 12s"
local function QuantityLine(flip)
    local bp = flip.breakpoint
    if not bp then
        local sell = SellThroughLine(flip.details.output, nil)
        return "|cFFFF8040How many: unknown. At the auction house, click Check quantities.|r" ..
            (sell and ("\n" .. sell) or "")
    end
    local fish = bp.fishID and ItemName(bp.fishID)
    local text = bp.breakEven and ("Pays up to " .. Money(bp.breakEven) .. " per " .. fish) or
        ("Pays while ingredients cost under " .. Money(flip.best.revenue) .. " a cook")
    if bp.cooks == 0 then
        local sell = SellThroughLine(flip.details.output, nil)
        return "|cFFFF8040" .. text .. ": none listed that cheap now.|r" .. (sell and ("\n" .. sell) or "")
    end
    local atLeast = bp.stop == "partial" and "at least " or ""
    local soldOut = (bp.stop == "soldout" and ", all that's listed" or "") ..
        (bp.stop == "bags" and ", all your bags have room for" or "")
    local bought = bp.fishBought and (atLeast .. bp.fishBought .. " fish" .. soldOut .. ", ") or atLeast
    local line = text .. ": " .. bought .. bp.cooks .. " cooks, +" .. Money(bp.profit)
    local sell = SellThroughLine(flip.details.output, bp.cooks * (flip.best.made or 1))
    return sell and (line .. "\n" .. sell) or line
end

local function ItemIcon(itemID)
    return select(5, BB.compat.GetItemInfoInstant(itemID)) or 134400
end

local function SetItemName(row, itemID, fallback, prefix)
    local name, _, quality = BB.compat.GetItemInfo(itemID)
    local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    row.nameText:SetTextColor(color and color.r or 1, color and color.g or 1, color and color.b or 1)
    row.nameText:SetText((prefix or "") .. (name or fallback or ("item " .. itemID)))
    row.icon:SetTexture(ItemIcon(itemID))
end

-- "30 Raw Redgill, 12 Raw Sunscale Salmon"
local function FishList(counts)
    local parts = {}
    for fishID, n in pairs(counts) do
        if n > 0 then parts[#parts + 1] = n .. " " .. ItemName(fishID) end
    end
    table.sort(parts)
    return table.concat(parts, ", ")
end

-- Each Fill function sets the name, icon and gold, and returns the who, detail and quantity lines
-- (nil hides a line)
local function FillFireRow(row, flip, me)
    row.flip = flip
    SetItemName(row, flip.details.output, flip.details.name)
    local buys = {}
    for _, r in ipairs(flip.reagents) do
        buys[#buys + 1] = r.count .. " " .. ItemName(r.id) ..
            (r.each and (" (" .. Money(r.each) .. ")") or " (|cFFFF8040no price|r)")
    end
    local best = flip.best
    if flip.missing then
        row.nameText:SetTextColor(0.5, 0.5, 0.5)
        row.countText:SetText("|cFF808080no price|r")
        return nil, "|cFF808080No price for " .. flip.missing .. " yet - scan the auction house or visit a vendor that sells it.|r"
    end
    local made = string.format("%.2f", best.made):gsub("%.?0+$", "")
    local detail = "Buy " .. table.concat(buys, ", ") .. " > sell " .. made .. " at " .. Money(flip.sellEach) ..
        (flip.sellSource == "vendor" and " (vendor)" or "")
    local gain = best.profit
    if best.castTime and best.castTime > 0 then
        detail = detail .. ". " .. string.format("%.1fs", best.castTime) .. " a cook: " ..
            (gain > 0 and "+" or "-") .. Money(math.abs(gain) / best.castTime * 60) .. " a minute"
    end
    local who
    if flip.learn then
        row.countText:SetText("|cFFFFD100+" .. Money(gain) .. "|r")
        who = "|cFFFFD100Learn" .. (best.char.needSkill and (" (skill " .. best.char.needSkill .. ")") or "") ..
            ": " .. best.char.name .. "|r"
    else
        row.countText:SetText((gain > 0 and "|cFF40FF40+" or "|cFFFF6060-") .. Money(math.abs(gain)) .. "|r")
        if best.char.name ~= me then who = "Cooked by " .. best.char.name end
    end
    return who, detail, gain > 0 and QuantityLine(flip) or nil
end

local function FillOvenHeader(self, row, plan, me)
    row.plan = plan
    row.ovenBand:Show()
    row.icon:SetTexture(ItemIcon(IRON_OVEN_ICON_ITEM))
    row.nameText:SetTextColor(1, 0.82, 0)
    row.nameText:SetText(self:GetIronOvenName() .. (plan.cook.name ~= me and (" - " .. plan.cook.name) or ""))
    local who
    if next(plan.unchecked) then
        local n = 0
        for _ in pairs(plan.unchecked) do n = n + 1 end
        who = "|cFFFF8040" .. n .. (n == 1 and " fish hasn't" or " fish haven't") ..
            " been checked: click Check quantities at the auction house.|r"
    end
    if plan.cooks == 0 then
        row.countText:SetText("|cFF808080--|r")
        return who, "Nothing to cook that beats selling the fish or cooking them on a fire, with the fish in " ..
            (plan.cook.name == me and "your" or "their") .. (plan.space == "bank" and " bags and bank" or " bags") ..
            " and what's listed now" .. (plan.limited and ", in the room there is" or "") .. "."
    end
    local partial = plan.seconds < OVEN_FULL
    local lines = {}
    lines[#lines + 1] = "Fills " .. BB.FormatDuration(plan.seconds) .. " of 15m" ..
        (partial and " (|cFFFF8040only part of it|r)" or "") .. ": " .. plan.cooks .. " cooks" ..
        ((plan.swapSeconds or 0) > 0 and (", plus about " .. BB.FormatDuration(plan.swapSeconds) .. " at the bank") or "") .. "." ..
        (plan.trimmedFrom and (" |cFFFF8040Cut from " .. plan.trimmedFrom ..
            " cooks so it all fits the bags and the 15 minutes.|r") or "")
    local slowest, slowLine, slowDays
    for _, rec in ipairs(plan.dishes) do
        local line, days = SellThroughLine(rec.details.output, rec.plan.cooks * (rec.best.made or 1))
        if line and (not slowDays or days > slowDays) then slowest, slowLine, slowDays = rec, line, days end
    end
    if slowest then
        lines[#lines + 1] = "Slowest to sell, " .. (slowest.details.name or ItemName(slowest.details.output)) ..
            ": " .. slowLine
    end
    if plan.partial and next(plan.partial) then
        local parts = {}
        for id, rem in pairs(plan.partial) do parts[#parts + 1] = rem .. " " .. ItemName(id) end
        table.sort(parts)
        lines[#lines + 1] = "|cFFB0B0B0Partial stack left over: " .. table.concat(parts, ", ") .. ".|r"
    end
    if plan.balanceDays then
        lines[#lines + 1] = "|cFFB0B0B0Balanced so the dishes sell in about " .. plan.balanceDays .. " day" ..
            (plan.balanceDays == 1 and "" or "s") .. " (keeps " .. math.floor(plan.extra / math.max(plan.greedyExtra, 1) * 100 + 0.5) ..
            "% of the greedy profit).|r"
    elseif plan.noSellData then
        lines[#lines + 1] = "|cFFB0B0B0No sell-through data (needs TradeSkillMaster), so the cooks are picked on profit alone.|r"
    end
    -- Shopping and holding lists, then the cook order
    local need, vendor = {}, {}
    for _, rec in ipairs(plan.route) do
        for _, r in ipairs(rec.reagents) do
            need[r.id] = (need[r.id] or 0) + r.count
            if not r.fish then vendor[r.id] = (vendor[r.id] or 0) + r.count end
        end
    end
    local function Section(title, counts, note)
        local items = {}
        for id, n in pairs(counts) do
            if n > 0 then items[#items + 1] = "   " .. n .. " " .. ItemName(id) end
        end
        if #items == 0 then return end
        table.sort(items)
        lines[#lines + 1] = "\n|cFFFFD100" .. title .. "|r" .. (note or "") .. "\n" .. table.concat(items, "\n")
    end
    Section("Buy at the auction house" .. (plan.spend and (" (" .. Money(plan.spend) .. ")") or ""), plan.buy)
    Section("Buy from the cooking vendor" .. (plan.matsCost > 0 and (" (" .. Money(plan.matsCost) .. ")") or ""), vendor)
    local st = plan.start
    Section(st and "In your bags at the start" or "Have on you at the start", st and st.bags or need)
    if st and st.bankSlots > 0 then
        Section("In your bank at the start", st.bank,
            "\n   Camp next to a bank and swap as your bags empty - Ratchet in the Barrens has one, and it's neutral.")
    end
    local phases = plan.phases or {}
    local out = {}
    local function Take(items)
        local parts = {}
        for id, n in pairs(items) do parts[#parts + 1] = n .. " " .. ItemName(id) end
        table.sort(parts)
        return table.concat(parts, ", ")
    end
    for i, ph in ipairs(phases) do
        local cooks = {}
        for _, c in ipairs(ph.cooks) do
            cooks[#cooks + 1] = c.n .. " x " .. (c.rec.details.name or ItemName(c.rec.details.output))
        end
        out[#out + 1] = "|cFFFFD100" .. (#phases > 1 and ("Cook phase " .. i) or "Cook") .. ":|r " ..
            table.concat(cooks, ", ")
        if ph.endOpen then
            local low = ph.endOpen < (plan.reserve or 0)
            out[#out + 1] = "   " .. (low and "|cFFFF8040" or "|cFFB0B0B0") .. "Ends with at least " ..
                math.max(0, ph.endOpen) .. " bag slots open.|r"
        end
        if ph.swap then
            for n, step in ipairs(ph.swap) do
                if step.kind == "deposit" then
                    out[#out + 1] = "   |cFFFF8040" .. n .. ". Put " .. (step.rest == 0 and "all the finished dishes" or
                        ("about " .. step.slots .. " slots of the finished dishes")) .. " in the bank.|r"
                else
                    out[#out + 1] = "   |cFFFF8040" .. n .. ". Take out:|r " .. Take(step.items)
                end
            end
            if ph.swapOpen and not ph.short then
                out[#out + 1] = "   |cFFB0B0B0Then " .. ph.swapOpen .. " bag slots are open for phase " .. (i + 1) .. ".|r"
            end
            if ph.short then
                out[#out + 1] = "   |cFFFF4040Not enough bank room: free " .. ph.short .. " more bank slots first.|r"
            end
        end
    end
    lines[#lines + 1] = "\n" .. table.concat(out, "\n") .. "\n"
    if plan.space ~= "any" then
        if plan.limited then
            lines[#lines + 1] = "|cFFFF8040More cooks wouldn't fit in the room there is.|r"
        end
        if plan.space == "bank" and plan.bankSeen == false then
            lines[#lines + 1] = "|cFFFF8040Altoholic hasn't seen their bank: open it once so its empty slots count.|r"
        end
        if not plan.slotsFree then
            lines[#lines + 1] = "|cFFFF8040Can't tell their empty slots (Altoholic's container data is missing), so no limit was applied.|r"
        end
    end
    local qty
    if plan.net then
        local costs = {}
        if plan.spend then costs[#costs + 1] = "fish " .. Money(plan.spend) end
        if plan.matsCost > 0 then costs[#costs + 1] = "vendor ingredients " .. Money(plan.matsCost) end
        costs[#costs + 1] = "oven " .. Money(plan.oven.each)
        lines[#lines + 1] = "Sells for " .. Money(plan.revenue) .. "; costs " .. table.concat(costs, ", ") ..
            ". Fish from your bags count as free."
        local profit = plan.profit or 0
        row.countText:SetText((profit >= 0 and "|cFF40FF40+" or "|cFFFF6060-") .. Money(math.abs(profit)) .. "|r")
        qty = plan.advantage > 0 and "|cFF40FF40Worth an oven: it beats selling those fish or cooking them on a fire.|r" or
            "|cFFFF6060Not worth an oven: selling the fish or cooking them on a fire earns more.|r"
    else
        row.countText:SetText("|cFF808080?|r")
        qty = "|cFFFF8040Oven cost unknown (" .. (plan.oven.how or "no price") .. ").|r"
    end
    return who, table.concat(lines, " "), qty
end

local function FillOvenDish(row, rec, plan)
    row.dish, row.dishPlan = rec, plan
    local p = rec.plan
    SetItemName(row, rec.details.output, rec.details.name, "   ")
    if p.cooks == 0 then
        row.nameText:SetTextColor(0.5, 0.5, 0.5)
        row.countText:SetText("|cFF808080--|r")
        return nil, "|cFF808080Not in the plan: doesn't beat selling these fish or cooking them on a fire.|r"
    end
    local profit = p.profit or 0
    row.countText:SetText((profit >= 0 and "|cFF40FF40+" or "|cFFFF6060-") .. Money(math.abs(profit)) .. "|r")
    local parts = {}
    local own, buy = FishList(p.own), FishList(p.buy)
    if own ~= "" then parts[#parts + 1] = own .. " from bags" end
    if buy ~= "" then
        local most = 0
        for _, v in pairs(p.maxPaid) do most = math.max(most, v) end
        parts[#parts + 1] = "buy " .. buy .. (most > 0 and (" (up to " .. Money(most) .. ")") or "")
    end
    return nil, "Cook " .. p.cooks .. " (" .. BB.FormatDuration(p.cooks * rec.best.castTime) .. "): " ..
        table.concat(parts, "; "), (SellThroughLine(rec.details.output, p.cooks * (rec.best.made or 1)))
end

-- Recipes that don't make the plan (or have no price yet), all in one row
local function FillOvenGroup(row, recipes, title, why)
    row.icon:SetTexture(ItemIcon(IRON_OVEN_ICON_ITEM))
    row.nameText:SetTextColor(0.5, 0.5, 0.5)
    row.nameText:SetText(title .. " (" .. #recipes .. ")")
    row.countText:SetText("|cFF808080--|r")
    local names = {}
    for _, rec in ipairs(recipes) do names[#names + 1] = rec.details.name or ItemName(rec.details.output) end
    table.sort(names)
    return nil, "|cFF808080" .. why .. table.concat(names, ", ") .. ".|r"
end

-- Your own Iron Oven plan from the latest advice
function BB:GetMyOvenPlan()
    local advice = self.lastFlipAdvice or self:GetFlipAdvice()
    for _, plan in ipairs(advice.ovens or {}) do
        if plan.cook.name == BB.MyCharName() then return plan end
    end
end

function BB:UpdateSwapButton()
    local ui = self.ui
    if not (ui and ui.flipSwap) then return end
    local oven = self:GetSetting("flipMode") == "oven"
    local plan = oven and self:GetMyOvenPlan()
    local usable = plan and plan.space == "bank" and plan.phases and #plan.phases >= 1
    local show = oven and (usable or self:HasBankSwapLock()) and true or false
    ui.flipLock:SetShown(show)
    ui.flipSwap:SetShown(show)
    if ui.flipShop then ui.flipShop:SetShown(oven and self:HasBankSwapLock() and self:HasAuctionatorList() or false) end
    local prog = show and self:HasBankSwapLock() and self:GetShoppingProgress() or nil
    if prog then
        local text
        if prog.ready then
            text = "|cFF40FF40Stocked: " .. prog.have .. " of " .. prog.need .. " slots filled. Ready to cook.|r"
        elseif prog.full then
            text = "|cFFFF8040Out of room at " .. prog.have .. " of " .. prog.need .. " slots filled: free some " ..
                "slots, then Check quantities and lock again to rescan.|r"
        else
            text = "Stocked: " .. prog.have .. " of " .. prog.need .. " slots filled, " .. prog.free .. " open."
        end
        ui.flipProgress:SetText(text)
    end
    ui.flipProgress:SetShown(prog and true or false)
    if ui.flipStatus and oven then
        ui.flipStatus:ClearAllPoints()
        ui.flipStatus:SetPoint("TOPLEFT", prog and ui.flipProgress or (show and ui.flipLock or ui.flipRoom), "BOTTOMLEFT", 0, -6)
    end
    if not show then return end
    local locked = self:HasBankSwapLock()
    ui.flipLock:SetText(locked and "Unlock" or "Lock plan")
    ui.flipLock:SetEnabled(not self:IsBankSwapRunning())
    local open = BB.IsBankOpen and BB.IsBankOpen() or false
    if not locked then
        ui.flipSwap:SetText("Lock first")
        ui.flipSwap:SetEnabled(false)
    elseif self:IsBankSwapDone() then
        ui.flipSwap:SetText("All done (clear)")
        ui.flipSwap:SetEnabled(true)
    elseif self:IsBankSwapRunning() then
        ui.flipSwap:SetText("Moving...")
        ui.flipSwap:SetEnabled(false)
    else
        local i = self:GetBankSwapIndex()
        ui.flipSwap:SetText(i == 0 and "Set up cook" or ("Bank swap " .. i .. " > " .. (i + 1)))
        ui.flipSwap:SetEnabled(open)
    end
end

function BB:UpdateFlipPage()
    local ui = self.ui
    if not (ui and ui.flipPage and ui.flipPage:IsShown()) then return end
    for _, row in ipairs(ui.flipRows) do row:Hide() end
    self:UpdateFlipScanButton()
    local mode = self:GetSetting("flipMode") == "oven" and "oven" or "fire"
    ui.flipFire:SetEnabled(mode ~= "fire")
    ui.flipOven:SetEnabled(mode ~= "oven")
    local space = self:GetSetting("flipOvenSpace")
    if space ~= "bags" and space ~= "bank" then space = "any" end
    ui.flipRoom:SetShown(mode == "oven")
    ui.flipRoom:SetText("Room: " .. ({ any = "No limit", bags = "Bags only", bank = "Bags + bank" })[space])
    local showLearn = self:GetSetting("flipShowLearn") ~= false
    ui.flipLearn:SetShown(mode == "fire")
    ui.flipLearn:SetText("Learnable recipes: " .. (showLearn and "shown" or "hidden"))
    ui.flipStatus:ClearAllPoints()
    ui.flipStatus:SetPoint("TOPLEFT", mode == "oven" and ui.flipRoom or ui.flipLearn, "BOTTOMLEFT", 0, -6)

    if not self:HasDataStore() then
        ui.flipStatus:SetText("")
        ui.flipScanWarn:Hide()
        ui.flipEmpty:SetText("This tab needs Altoholic (its DataStore modules) to know which cooking recipes " ..
            "you and your alts have. Open each character's Cooking window once so Altoholic records them.")
        ui.flipEmpty:Show()
        return
    end

    local advice = self:GetFlipAdvice()
    self.lastFlipAdvice = advice
    self:UpdateSwapButton()
    local cookUnscanned = {}
    local cookingName = BB.compat.GetSpellName(2550) or "Cooking"
    for _, entry in ipairs(advice.unscanned) do
        if entry:find(cookingName, 1, true) then cookUnscanned[#cookUnscanned + 1] = entry end
    end
    local warn = ""
    ui.flipScanWarn.names, ui.flipScanWarn.hint = cookUnscanned, "Open that Cooking window once so Altoholic records it."
    ui.flipScanWarn:SetShown(#cookUnscanned > 0)
    local me = BB.MyCharName()

    -- The rows to show, in order: { kind = "fire"/"plan"/"dish", ... }
    local list = {}
    if mode == "fire" then
        ui.flipStatus:SetText("No oven: buy the fish, cook, sell the dish. Best earner per second of cooking first. Per cook, after the 5% cut, " ..
            self:GetPriceSource().label .. " prices." .. warn)
        for _, flip in ipairs(advice.fire) do
            if showLearn or not flip.learn then list[#list + 1] = { kind = "fire", flip = flip } end
        end
        ui.flipEmpty:SetText("None of your characters knows a cooking recipe without an oven that uses fish. " ..
            "Open each character's Cooking window once so Altoholic records their recipes.")
    else
        ui.flipStatus:SetText("One oven, 15 minutes: fish " .. (space == "bank" and "in bags and bank" or "in bags") ..
            " first, then what's listed" .. (space ~= "any" and ", within the room to carry it" or "") .. ". Compared with selling " ..
            "the fish, cooking them on a fire, and fire flips." .. warn)
        for _, plan in ipairs(advice.ovens) do
            list[#list + 1] = { kind = "plan", plan = plan }
            for _, rec in ipairs(plan.dishes) do list[#list + 1] = { kind = "dish", rec = rec, plan = plan } end
            if #plan.skipped > 0 then
                list[#list + 1] = { kind = "group", recipes = plan.skipped, title = "Not in the plan",
                    why = "None beat selling the fish or cooking them on a fire: " }
            end
        end
        if #(advice.ovenMissing or {}) > 0 then
            list[#list + 1] = { kind = "group", recipes = advice.ovenMissing, title = "No price yet",
                why = "Scan the auction house or visit a vendor for a price: " }
        end
        ui.flipEmpty:SetText("None of your characters knows an Iron Oven recipe that uses fish.")
    end

    local top = 0
    local rowWidth = ui.flipContent:GetWidth()
    for i, entry in ipairs(list) do
        ui.flipRows[i] = ui.flipRows[i] or CreateFlipRow(ui.flipContent)
        local row = ui.flipRows[i]
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", ui.flipContent, "TOPLEFT", 0, -top)
        row:SetWidth(rowWidth)
        for _, fs in ipairs({ row.whoText, row.detailText, row.qtyText }) do fs:SetWidth(rowWidth - 30) end
        row:Show()
        row.flip, row.plan, row.dish, row.dishPlan = nil, nil, nil, nil
        row.ovenBand:Hide()
        local who, detail, qty
        if entry.kind == "fire" then
            who, detail, qty = FillFireRow(row, entry.flip, me)
            row.itemID = entry.flip.details.output
        elseif entry.kind == "plan" then
            who, detail, qty = FillOvenHeader(self, row, entry.plan, me)
            row.itemID = IRON_OVEN_ICON_ITEM
        elseif entry.kind == "group" then
            who, detail, qty = FillOvenGroup(row, entry.recipes, entry.title, entry.why)
            row.itemID = nil
        else
            who, detail, qty = FillOvenDish(row, entry.rec, entry.plan)
            row.itemID = entry.rec.details.output
        end

        row.whoText:SetText(who or "")
        row.whoText:SetShown(who ~= nil)
        row.detailText:SetText(detail or "")
        row.qtyText:SetText(qty or "")
        row.qtyText:SetShown(qty ~= nil)
        row.whoText:ClearAllPoints()
        row.whoText:SetPoint("TOPLEFT", row.nameText, "BOTTOMLEFT", 0, -3)
        row.detailText:ClearAllPoints()
        row.detailText:SetPoint("TOPLEFT", who and row.whoText or row.nameText, "BOTTOMLEFT", 0, -3)
        row.qtyText:ClearAllPoints()
        row.qtyText:SetPoint("TOPLEFT", row.detailText, "BOTTOMLEFT", 0, -3)

        local height = 3 + (row.nameText:GetStringHeight() or 12) + 3 + (row.detailText:GetStringHeight() or 12) + 5
        if who then height = height + (row.whoText:GetStringHeight() or 12) + 3 end
        if qty then height = height + (row.qtyText:GetStringHeight() or 12) + 3 end
        height = math.max(FLIP_ROW_HEIGHT, math.ceil(height))
        row:SetHeight(height)
        top = top + height
    end
    ui.flipEmpty:SetShown(#list == 0)
    ui.flipContent:SetHeight(math.max(top, FLIP_ROW_HEIGHT))
end

local FLIP_WHITE, FLIP_GREEN, FLIP_RED = { 1, 1, 1 }, { 0.25, 1, 0.25 }, { 1, 0.4, 0.4 }
local function FlipLine(left, right, color)
    color = color or FLIP_WHITE
    GameTooltip:AddDoubleLine(left, right, 0.5, 0.8, 1, color[1], color[2], color[3])
end

-- What's listed of an item, for tooltips: "37 listed, 8s 10c to 14s"
local function ListedText(itemID)
    local depth = BB:GetAuctionDepth(itemID)
    if not depth then return nil end
    local total = 0
    for _, t in ipairs(depth.tiers) do total = total + t[2] end
    if total == 0 then return "none listed (" .. Ago(depth.time) .. ")" end
    local low, high = depth.tiers[1][1], depth.tiers[#depth.tiers][1]
    return (depth.full and "" or "at least ") .. total .. " listed, " .. Money(low) ..
        (high > low and (" to " .. Money(high)) or "") .. " (" .. Ago(depth.time) .. ")"
end

function BB:ShowOvenTooltip(owner, plan)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self:GetIronOvenName() .. " - " .. plan.cook.name)
    GameTooltip:AddLine("One oven lasts 15 minutes; only one can be placed an hour. The plan uses the fish in " ..
        plan.cook.name .. "'s bags first, each counted at what it would earn without an oven (sold raw or cooked " ..
        "on a fire), then buys from what's listed, always taking the cook that earns most per second over that.",
        1, 1, 1, true)
    GameTooltip:AddLine(" ")
    for _, rec in ipairs(plan.dishes) do
        FlipLine("  " .. ItemName(rec.details.output) .. " x" .. rec.plan.cooks,
            (rec.plan.profit >= 0 and "+" or "-") .. Money(math.abs(rec.plan.profit)) ..
            " (" .. BB.FormatDuration(rec.plan.cooks * rec.best.castTime) .. ")")
    end
    FlipLine("Cooking time:", BB.FormatDuration(plan.seconds) .. " of 15m", plan.seconds < OVEN_FULL and FLIP_RED or FLIP_WHITE)
    FlipLine("Dishes sell for:", Money(plan.revenue))
    if plan.spend then FlipLine("  Fish to buy:", "-" .. Money(plan.spend)) end
    FlipLine("  Vendor ingredients:", "-" .. Money(plan.matsCost))
    FlipLine("  Oven (" .. (plan.oven.how or "?") .. "):", plan.oven.each and ("-" .. Money(plan.oven.each)) or "unknown")
    if plan.profit then
        FlipLine("Profit:", (plan.profit >= 0 and "" or "-") .. Money(math.abs(plan.profit)), plan.profit > 0 and FLIP_GREEN or FLIP_RED)
        GameTooltip:AddLine("  Fish from bags count as free.", 0.6, 0.6, 0.6, true)
    end
    local advice = self.lastFlipAdvice
    if next(plan.own) and advice then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Fish from bags, and what each would earn otherwise:", 1, 0.82, 0)
        for fishID, n in pairs(plan.own) do
            if n > 0 then
                local value, how = advice.fishValue(fishID)
                FlipLine("  " .. n .. " x " .. ItemName(fishID), Money(value) .. " " .. how)
            end
        end
    end
    if next(plan.unchecked) then
        GameTooltip:AddLine(" ")
        local names = {}
        for fishID in pairs(plan.unchecked) do names[#names + 1] = ItemName(fishID) end
        GameTooltip:AddLine("Not checked yet, so none are bought: " .. table.concat(names, ", ") ..
            ". Click Check quantities at the auction house.", 1, 0.5, 0.25, true)
    end
    GameTooltip:Show()
end

function BB:ShowOvenDishTooltip(owner, rec, plan)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetItemByID(rec.details.output)
    local best, p = rec.best, rec.plan
    local advice = self.lastFlipAdvice
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("One cook needs:", 1, 0.82, 0)
    for _, r in ipairs(rec.reagents) do
        FlipLine("  " .. r.count .. " x " .. ItemName(r.id) .. (r.source and (" (" .. r.source .. ")") or ""),
            r.each and Money(r.each * r.count) or "no price")
        local listed = r.fish and ListedText(r.id)
        if listed then GameTooltip:AddLine("    " .. listed, 0.7, 0.7, 0.7) end
        if r.fish and advice then
            local value, how = advice.fishValue(r.id)
            GameTooltip:AddLine("    Without an oven one earns " .. Money(value) .. " " .. how .. ".", 0.7, 0.7, 0.7, true)
        end
    end
    local made = string.format("%.2f", best.made):gsub("%.?0+$", "")
    FlipLine("Sell " .. made .. " (" .. (rec.sellProvider or rec.sellSource or "?") .. "):",
        Money(rec.sellEach) .. " each = " .. Money(best.revenue))
    local listed = ListedText(rec.details.output)
    if listed then GameTooltip:AddLine("    Competing: " .. listed, 0.7, 0.7, 0.7) end
    local sell = SellThroughLine(rec.details.output, p.cooks > 0 and p.cooks * (best.made or 1) or nil)
    if sell then GameTooltip:AddLine("    " .. sell, 0.7, 0.7, 0.7, true) end
    if best.chefRank > 0 then GameTooltip:AddLine("  Counts Master Chef rank " .. best.chefRank .. ".", 0.7, 0.7, 0.7) end
    FlipLine("Cook time:", string.format("%.1fs", best.castTime))
    GameTooltip:AddLine(" ")
    if p.cooks > 0 then
        local profit = p.profit or 0
        FlipLine("In the plan:", p.cooks .. " cooks, " .. (profit >= 0 and "+" or "-") .. Money(math.abs(profit)),
            profit >= 0 and FLIP_GREEN or FLIP_RED)
        GameTooltip:AddLine("  Sales less the fish bought and vendor ingredients, before the oven (the oven is paid once, on the oven row).",
            0.6, 0.6, 0.6, true)
    else
        GameTooltip:AddLine("Not in the plan: no cook of it earns more than its fish would without an oven, " ..
            "with what's in the bags and listed now.", 1, 0.5, 0.25, true)
    end
    GameTooltip:AddLine("Cook: " .. BB.DescribeCook(best.char), 1, 1, 1, true)
    GameTooltip:Show()
end

function BB:ShowFlipTooltip(owner, flip)
    if not flip then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    if not (flip.learn and pcall(GameTooltip.SetSpellByID, GameTooltip, flip.recipeID) and GameTooltip:NumLines() > 0) then
        GameTooltip:SetItemByID(flip.details.output)
    end
    local best = flip.best

    if flip.learn and best then
        local info = BB.GetRecipeLearnInfo(flip.recipeID)
        local lines = info and RecipeSourceLines(info) or {}
        if #lines == 0 and C_TradeSkillUI and C_TradeSkillUI.GetRecipeSourceText then
            local ok, text = pcall(C_TradeSkillUI.GetRecipeSourceText, flip.recipeID)
            if ok and type(text) == "string" and text ~= "" then lines[1] = text end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Not learned yet. Where to get it:", 1, 0.82, 0)
        if #lines == 0 then lines[1] = "Not known. Check a cooking trainer, cooking vendors, or the auction house." end
        for _, line in ipairs(lines) do GameTooltip:AddLine(line, 1, 1, 1, true) end
        local who = {}
        for _, c in ipairs(best.char.learners or {}) do
            local bits = {}
            if c.level then bits[#bits + 1] = "level " .. c.level end
            if c.skill then bits[#bits + 1] = "skill " .. c.skill end
            who[#who + 1] = c.name .. (#bits > 0 and (" (" .. table.concat(bits, ", ") .. ")") or "")
        end
        GameTooltip:AddLine("Can be learned now by " .. table.concat(who, ", ") .. ".", 1, 0.5, 0.25, true)
    end

    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Buy, for one cook:", 1, 0.82, 0)
    for _, r in ipairs(flip.reagents) do
        FlipLine("  " .. r.count .. " x " .. ItemName(r.id) .. (r.source and (" (" .. r.source .. ")") or ""),
            r.each and Money(r.each * r.count) or "no price", r.each and FLIP_WHITE or FLIP_RED)
        local listed = r.source ~= "vendor" and ListedText(r.id)
        if listed then GameTooltip:AddLine("    " .. listed, 0.7, 0.7, 0.7) end
    end
    if best then
        FlipLine("  Cost:", Money(best.cost))
        GameTooltip:AddLine(" ")
        local made = string.format("%.2f", best.made):gsub("%.?0+$", "")
        FlipLine("Sell " .. made .. " (" .. (flip.sellProvider or flip.sellSource or "?") .. "):",
            Money(flip.sellEach) .. " each = " .. Money(best.revenue))
        local listed = ListedText(flip.details.output)
        if listed then GameTooltip:AddLine("    Competing: " .. listed, 0.7, 0.7, 0.7) end
        local bp = flip.breakpoint
        local sell = SellThroughLine(flip.details.output, bp and bp.cooks > 0 and bp.cooks * (best.made or 1) or nil)
        if sell then GameTooltip:AddLine("    " .. sell, 0.7, 0.7, 0.7, true) end
        if best.chefRank > 0 then
            GameTooltip:AddLine("  Counts Master Chef rank " .. best.chefRank .. " (extra dishes).", 0.7, 0.7, 0.7, true)
        end
        GameTooltip:AddLine(" ")
        local gain = best.profit
        FlipLine(gain >= 0 and "Earns per cook:" or "Loses per cook:", Money(math.abs(gain)), gain >= 0 and FLIP_GREEN or FLIP_RED)
        if best.roi then FlipLine("Return on cost:", string.format("%d%%", best.roi * 100), gain >= 0 and FLIP_GREEN or FLIP_RED) end
        FlipLine("Cook time:", string.format("%.1fs", best.castTime) ..
            (best.speed > 0 and string.format(" (%d%% faster, Stirring Rod)", best.speed * 100) or ""))
        if gain > 0 then FlipLine("Per hour of cooking:", Money(best.perHour), FLIP_GREEN) end

        local bp = flip.breakpoint
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("How many:", 1, 0.82, 0)
        if not bp then
            GameTooltip:AddLine("Not known: the fish's listings haven't been checked. At the auction house, click " ..
                "Check quantities.", 1, 0.5, 0.25, true)
        else
            if bp.breakEven then
                FlipLine("  Break-even price per " .. ItemName(bp.fishID) .. ":", Money(bp.breakEven))
            end
            FlipLine("  Cooks that pay:", (bp.stop == "partial" and "at least " or "") .. bp.cooks)
            if bp.cooks > 0 then
                if bp.fishBought then FlipLine("  Fish to buy:", bp.fishBought) end
                if bp.fishMaxPaid then FlipLine("  Dearest one bought:", Money(bp.fishMaxPaid)) end
                FlipLine("  Spend:", Money(bp.cost))
                FlipLine("  Earns:", Money(bp.profit), FLIP_GREEN)
            end
            local why = bp.stop == "price" and "Past that, the next fish listed costs more than a cook earns." or
                bp.stop == "soldout" and "That's every one listed." or
                bp.stop == "bags" and "That's all your empty bag slots hold with the dishes as they're made." or
                bp.stop == "partial" and "The auction house only sent part of the list; there may be more." or nil
            if why then GameTooltip:AddLine("  " .. why, 0.7, 0.7, 0.7, true) end
            if bp.time then GameTooltip:AddLine("  Listings checked " .. Ago(bp.time) .. ".", 0.7, 0.7, 0.7) end
            GameTooltip:AddLine("  Selling many at once may mean undercutting: check the dishes already listed.",
                0.6, 0.6, 0.6, true)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Cook: " .. BB.DescribeCook(best.char), 1, 1, 1, true)
    end
    if flip.missing then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("No price for " .. flip.missing .. " yet.", 1, 0.5, 0.25, true)
    end
    GameTooltip:Show()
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
