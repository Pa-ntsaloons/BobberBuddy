--[[
    BobberBuddy - Fishing Log
    Every fish (and anything else) you've ever pulled out of the water, how many,
    and where. Only counts loot from your own fishing casts - never bought,
    traded, mailed or quest items.

    Open with /bb log, the book on the tracker, or click the minimap button.
    The frame around it is Window.lua, with the tracker's look and settings.
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy
local C = BB.compat

local ROW_HEIGHT = 34
local WIDTH, HEIGHT = 380, 460
local GAP = 14         -- between the columns of numbers
local SCROLL_BAR = 16  -- room for it, right of the list
local SORTS = {
    { label = "Most caught", key = "count" },
    { label = "Name",        key = "name" },
    { label = "Recent",      key = "recent" },
}

---------------------------------------------------------------------------
-- Data
---------------------------------------------------------------------------
-- Every catch of the characters in view: a list of { name, itemID, count, zones = { {zone, count}, ... },
-- characters = { {name, count}, ... }, first, last }, and the totals { casts, seconds, zoneTime }
local function BuildEntries(characters)
    local byName = {}
    local totals = { casts = 0, seconds = 0, zoneTime = {} }
    for _, character in ipairs(characters) do
        local data, stats = character.db.fishData, character.db.stats or {}
        totals.casts = totals.casts + (stats.fishingCasts or 0)
        totals.seconds = totals.seconds + (character.db == BB.db and BB:GetTimeSpentFishing() or stats.timeSpentFishing or 0)
        for zone, seconds in pairs(stats.zoneTime or {}) do
            totals.zoneTime[zone] = (totals.zoneTime[zone] or 0) + seconds
        end

        for name, count in pairs(data.lifetime or {}) do
            local entry = byName[name]
            if not entry then
                entry = { name = name, count = 0, zoneCounts = {}, characters = {} }
                byName[name] = entry
            end
            entry.count = entry.count + count
            entry.itemID = entry.itemID or (data.itemIDs and data.itemIDs[name]) or BB:GetFishItemID(name)
            table.insert(entry.characters, { name = character.name, count = count })
            local first, last = data.firstCaught and data.firstCaught[name], data.lastCaught and data.lastCaught[name]
            if first then entry.first = math.min(entry.first or first, first) end
            if last then entry.last = math.max(entry.last or last, last) end
        end
        for zone, fishes in pairs(data.zoneData or {}) do
            for name, count in pairs(fishes) do
                local entry = byName[name]
                if entry then entry.zoneCounts[zone] = (entry.zoneCounts[zone] or 0) + count end
            end
        end
    end

    local function MostFirst(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return (a.zone or a.name) < (b.zone or b.name)
    end
    local list = {}
    for _, entry in pairs(byName) do
        entry.zones = {}
        for zone, count in pairs(entry.zoneCounts) do
            table.insert(entry.zones, { zone = zone, count = count })
        end
        table.sort(entry.zones, MostFirst)
        table.sort(entry.characters, MostFirst)
        table.insert(list, entry)
    end
    return list, totals
end

-- The views, with the name each has for this character
local SCOPES = {
    { key = "character", label = function() return "Character: " .. UnitName("player") end },
    { key = "ruleset", label = function()
        return BB.db.ruleset and ("Ruleset: " .. BB.db.ruleset) or ("Realm: " .. GetRealmName())
    end },
    { key = "account", label = function() return "Account: all characters" end },
}

local function Matches(entry, filter)
    if filter == "" then return true end
    if entry.name:lower():find(filter, 1, true) then return true end
    for _, z in ipairs(entry.zones) do
        if z.zone:lower():find(filter, 1, true) then return true end
    end
    return false
end

local function ZoneSummary(entry)
    local parts = {}
    for i, z in ipairs(entry.zones) do
        if i > 3 then
            parts[#parts + 1] = "+" .. (#entry.zones - 3) .. " more"
            break
        end
        parts[#parts + 1] = z.zone .. " (" .. z.count .. ")"
    end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
local function CreateLogRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_HEIGHT)

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("LEFT", 2, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) -- trim the default icon border
    row.icon = icon

    local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    name:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -1)
    name:SetPoint("RIGHT", row, "RIGHT", -60, 0)
    name:SetJustifyH("LEFT")
    name:SetWordWrap(false)
    row.name = name

    local zones = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    zones:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, 1)
    zones:SetPoint("RIGHT", row, "RIGHT", -60, 0)
    zones:SetJustifyH("LEFT")
    zones:SetWordWrap(false)
    row.zones = zones

    local count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    count:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.count = count

    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 0.85, 0.6, 0.08)

    local line = row:CreateTexture(nil, "BACKGROUND")
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(1)
    local r, g, b = unpack(BB.Window.BRONZE)
    line:SetColorTexture(r, g, b, 0.15)

    row:SetScript("OnEnter", function(self)
        local e = self.entry
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if e.itemID then GameTooltip:SetItemByID(e.itemID) else GameTooltip:SetText(e.name) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Caught in total:", e.count, 0.5, 0.8, 1, 1, 1, 1)
        for _, z in ipairs(e.zones) do
            GameTooltip:AddDoubleLine("   " .. z.zone, z.count, 1, 0.82, 0, 1, 1, 1)
        end
        if #e.characters > 1 then
            GameTooltip:AddLine("By character:", 0.5, 0.8, 1)
            for _, c in ipairs(e.characters) do
                GameTooltip:AddDoubleLine("   " .. c.name, c.count, 1, 0.82, 0, 1, 1, 1)
            end
        end
        if e.first then
            GameTooltip:AddDoubleLine("First caught:", date("%b %d, %Y", e.first), 0.5, 0.8, 1, 1, 1, 1)
        end
        if e.last then
            GameTooltip:AddDoubleLine("Last caught:", date("%b %d, %Y %H:%M", e.last), 0.5, 0.8, 1, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
        local link = self.entry.itemID and select(2, C.GetItemInfo(self.entry.itemID))
        if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
    end)
    BB.logFrame:DragFrom(row)
    return row
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
-- Hover for the time spent fishing in each zone
local function ShowTimeTooltip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Time spent fishing")
    local zones = {}
    for zone, seconds in pairs(BB.logFrame.zoneTime) do
        zones[#zones + 1] = { zone = zone, seconds = seconds }
    end
    table.sort(zones, function(a, b) return a.seconds > b.seconds end)
    for _, z in ipairs(zones) do
        GameTooltip:AddDoubleLine(z.zone, SecondsToTime(z.seconds), 1, 0.82, 0, 1, 1, 1)
    end
    if #zones == 0 then
        GameTooltip:AddLine("Nothing recorded yet.", 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
end

function BB:CreateFishingLog()
    local window = BB.Window:Create("BobberBuddyLogFrame", {
        title = "Fishing Log",
        width = WIDTH, height = HEIGHT,
        minWidth = 320, minHeight = 270, maxWidth = 700, maxHeight = 900,
        place = self.db.logPlace, settings = BB.windowSettings,
        onLayout = function() BB:LayoutFishingLog() end,
        onSettings = function() BB:OpenSettings() end,
    })
    self.logFrame = window
    window:SetFrameStrata("HIGH")
    if not self.db.logPlace.x then
        window:ClearAllPoints()
        window:SetPoint("CENTER")
    end
    table.insert(UISpecialFrames, "BobberBuddyLogFrame") -- Escape closes it

    -- No buttons along the bottom, so the list can use that room
    local frame = window.content
    frame:SetPoint("BOTTOMRIGHT", -BB.Window.RIGHT, 14)

    -- Whose catches to show
    local scopeMenu = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
    scopeMenu:SetPoint("TOPLEFT")
    scopeMenu:SetPoint("TOPRIGHT")
    scopeMenu:SetupMenu(function(_, root)
        for _, scope in ipairs(SCOPES) do
            root:CreateRadio(scope.label(), function() return BB:GetSetting("logScope") == scope.key end, function()
                BB:SetSetting("logScope", scope.key)
                BB:UpdateFishingLog()
            end)
        end
    end)

    -- Lifetime numbers, three across
    local cells = {
        caught = BB.StatCell(frame, "Caught:"),
        kinds = BB.StatCell(frame, "Kinds:"),
        zones = BB.StatCell(frame, "Zones:"),
        time = BB.StatCell(frame, "Time:"),
        casts = BB.StatCell(frame, "Casts:"),
        perHour = BB.StatCell(frame, "Per hour:"),
    }
    window.cells = cells
    cells.time:EnableMouse(true)
    cells.time:SetScript("OnEnter", ShowTimeTooltip)
    cells.time:SetScript("OnLeave", GameTooltip_Hide)
    window:DragFrom(cells.time)

    local divider = frame:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", 0, -74)
    divider:SetPoint("TOPRIGHT", 0, -74)
    divider:SetHeight(1)
    local r, g, b = unpack(BB.Window.BRONZE)
    divider:SetColorTexture(r, g, b, 0.45)

    -- Sort menu, and search (fish or zone name) in the rest of the line
    window.sort = SORTS[1]
    local sortMenu = CreateFrame("DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
    sortMenu:SetWidth(130)
    sortMenu:SetPoint("TOPRIGHT", 0, -81)
    sortMenu:SetupMenu(function(_, root)
        for _, sort in ipairs(SORTS) do
            root:CreateRadio(sort.label, function() return window.sort == sort end, function()
                window.sort = sort
                BB:UpdateFishingLog()
            end)
        end
    end)

    local search = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
    search:SetHeight(20)
    search:SetPoint("TOPLEFT", 6, -84)
    search:SetPoint("TOPRIGHT", -140, -84)
    search:SetAutoFocus(false)
    local hint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", 2, 0)
    hint:SetText("Search fish or zone...")
    search:SetScript("OnTextChanged", function(box)
        hint:SetShown(box:GetText() == "")
        BB:UpdateFishingLog()
    end)
    search:SetScript("OnEscapePressed", function(box) box:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(box) box:ClearFocus() end)
    window.search = search

    -- List, with the game's slim scroll bar
    local scroll = CreateFrame("ScrollFrame", "BobberBuddyLogScroll", frame, "ScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 0, -112)
    window.scroll = scroll
    scroll:SetPoint("BOTTOMRIGHT", -SCROLL_BAR, 0)
    if scroll.ScrollBar and scroll.ScrollBar.SetHideIfUnscrollable then
        scroll.ScrollBar:SetHideIfUnscrollable(true)
    end
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(WIDTH, 100)
    scroll:SetScrollChild(list)
    window.list = list
    window.rows = {}

    local empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    empty:SetPoint("TOPLEFT", 10, -30)
    empty:SetPoint("TOPRIGHT", -10, -30)
    window.empty = empty

    local note = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("BOTTOMLEFT")
    window.note = note

    window:HookScript("OnShow", function() BB:UpdateFishingLog() end)
    self:LayoutFishingLog()
end

-- Fits everything to the window's width
function BB:LayoutFishingLog()
    local window = self.logFrame
    if not window or not window.list then return end -- still being made
    local width = window:GetWidth() - BB.Window.LEFT - BB.Window.RIGHT
    local column = (width - 2 * GAP) / 3
    local cells = window.cells
    for rowIndex, row in ipairs({ { "caught", "kinds", "zones" }, { "time", "casts", "perHour" } }) do
        for index, key in ipairs(row) do
            cells[key]:SetPoint("TOPLEFT", (index - 1) * (column + GAP), -32 - (rowIndex - 1) * 18)
            cells[key]:SetWidth(column)
        end
    end
    window.list:SetWidth(width - SCROLL_BAR)
end

function BB:UpdateFishingLog()
    local frame = self.logFrame
    if not frame or not frame:IsShown() then return end

    local characters, unknown = self:GetLogCharacters(self:GetSetting("logScope"))
    local all, totals = BuildEntries(characters)
    frame.zoneTime = totals.zoneTime
    local zoneSet, total = {}, 0
    for _, e in ipairs(all) do
        total = total + e.count
        for _, z in ipairs(e.zones) do zoneSet[z.zone] = true end
    end
    local zoneCount = 0
    for _ in pairs(zoneSet) do zoneCount = zoneCount + 1 end
    local cells = frame.cells
    cells.caught.value:SetText(total)
    cells.kinds.value:SetText(#all)
    cells.zones.value:SetText(zoneCount)

    local seconds = totals.seconds
    cells.time.value:SetText(BB.FormatDuration(seconds))
    cells.casts.value:SetText(totals.casts)
    cells.perHour.value:SetText(seconds >= 60 and string.format("%.0f", total * 3600 / seconds) or "|cFF808080--|r")

    -- Filter and sort
    local filter = strtrim(frame.search:GetText() or ""):lower()
    local list = {}
    for _, e in ipairs(all) do
        if Matches(e, filter) then list[#list + 1] = e end
    end
    local sort = frame.sort
    table.sort(list, function(a, b)
        if sort.key == "name" then return a.name < b.name end
        if sort.key == "recent" and (a.last or 0) ~= (b.last or 0) then return (a.last or 0) > (b.last or 0) end
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
    end)

    -- Rows
    for _, row in ipairs(frame.rows) do row:Hide() end
    for i, e in ipairs(list) do
        frame.rows[i] = frame.rows[i] or CreateLogRow(frame.list)
        local row = frame.rows[i]
        row.entry = e
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_HEIGHT)
        row.icon:SetTexture((e.itemID and select(5, C.GetItemInfoInstant(e.itemID))) or 134400)
        local quality = e.itemID and select(3, C.GetItemInfo(e.itemID))
        local color = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        row.name:SetTextColor(color and color.r or 1, color and color.g or 1, color and color.b or 1)
        row.name:SetText(e.name)
        row.zones:SetText(ZoneSummary(e))
        row.count:SetText(e.count)
        row:Show()
    end
    -- Characters from before 1.1.0, whose ruleset isn't known yet
    frame.note:SetText(unknown == 0 and "" or unknown == 1 and "1 character is missing: log in to it once to add it here."
        or unknown .. " characters are missing: log in to each once to add them here.")
    frame.scroll:SetPoint("BOTTOMRIGHT", -SCROLL_BAR, unknown > 0 and 16 or 0)
    frame.list:SetHeight(math.max(#list * ROW_HEIGHT, 100))

    if #all == 0 then
        frame.empty:SetText("Nothing caught yet.\nEverything you fish up will be logged here, with where you caught it.")
    elseif #list == 0 then
        frame.empty:SetText("Nothing matches \"" .. filter .. "\".")
    end
    frame.empty:SetShown(#list == 0)
end

function BB:ToggleFishingLog()
    if not self.logFrame then self:CreateFishingLog() end
    self.logFrame:SetShown(not self.logFrame:IsShown())
end
