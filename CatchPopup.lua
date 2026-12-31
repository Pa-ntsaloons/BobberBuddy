--[[
    BobberBuddy - Catch pop-up
    A card beside the tracker window for a moment: what you just fished up, or what came out of a box
    you opened. A heading, then a row per item: its icon, its name in its quality's colour, what it's
    worth (or "First catch!"), and how many. Slides in, stays a few seconds, fades; the mouse goes
    through it. Same item again while it's showing adds up. Styled after Mastercraft's catch card.
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy

local ROW, TOP, SLOT, MAX_ROWS = 34, 36, 28, 4
local SLIDE, HOLD, FADE = 0.25, 6, 0.5 -- fade in, fully shown, fade out (seconds)
local GOLD = { 1, 0.82, 0.35 }

local entries = {} -- newest first: { key, name, itemID, quantity, first, copper, icon }
local card, heading

local function QualityColor(itemID)
    local quality = itemID and select(3, BB.compat.GetItemInfo(itemID))
    local c = quality and quality > 1 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if c then return c.r, c.g, c.b end
end

local function Create()
    local f = CreateFrame("Frame", "BobberBuddyCatchCard", UIParent, "BackdropTemplate")
    BB:KeepVisibleWhileFishing(f)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:EnableMouse(false)
    f:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 10, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0.04, 0.04, 0.06, 0.92)
    f:SetBackdropBorderColor(unpack(BB.Window and BB.Window.BRONZE or { 0.6, 0.45, 0.2 }))

    -- a coloured bar down the left: the quality of the newest item
    f.bar = f:CreateTexture(nil, "ARTWORK")
    f.bar:SetWidth(3)
    f.bar:SetPoint("TOPLEFT", 9, -9)
    f.bar:SetPoint("BOTTOMLEFT", 9, 9)

    f.title = f:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 20, -11)
    f.title:SetTextColor(unpack(GOLD))
    f.count = f:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    f.count:SetPoint("TOPRIGHT", -14, -12)
    f.count:SetJustifyH("RIGHT")
    f.line = f:CreateTexture(nil, "ARTWORK")
    f.line:SetHeight(1)
    f.line:SetPoint("TOPLEFT", 20, -TOP + 6)
    f.line:SetPoint("TOPRIGHT", -14, -TOP + 6)
    f.line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.22)

    f.rows = {}
    for i = 1, MAX_ROWS do
        local r = CreateFrame("Frame", nil, f)
        r:SetHeight(ROW)
        r:SetPoint("TOPLEFT", 18, -TOP - (i - 1) * ROW)
        r:SetPoint("TOPRIGHT", -14, -TOP - (i - 1) * ROW)
        r.slot = CreateFrame("Frame", nil, r, "BackdropTemplate")
        r.slot:SetSize(SLOT, SLOT)
        r.slot:SetPoint("LEFT")
        r.slot:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        r.slot:SetBackdropColor(0.1, 0.1, 0.13, 1)
        r.slot:SetBackdropBorderColor(0.3, 0.3, 0.36, 1)
        r.icon = r.slot:CreateTexture(nil, "ARTWORK")
        r.icon:SetPoint("TOPLEFT", 2, -2)
        r.icon:SetPoint("BOTTOMRIGHT", -2, 2)
        r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        r.text = r:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        r.tag = r:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
        r.tag:SetJustifyH("LEFT")
        r.n = r:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        r.n:SetPoint("RIGHT")
        r.n:SetJustifyH("RIGHT")
        f.rows[i] = r
    end

    f:SetScript("OnUpdate", function(self)
        local now = GetTime()
        for i = #entries, 1, -1 do
            if entries[i].expires <= now then table.remove(entries, i) end
        end
        if #entries == 0 then self:Hide() return end
        local t = now - (self.born or now)
        local at = self.at
        if t < SLIDE then -- in: up and into sight
            local k = t / SLIDE
            self:SetAlpha(k)
            self:ClearAllPoints()
            self:SetPoint(at[1], at[2], at[3], at[4], at[5] - 10 * (1 - k))
            return
        elseif not self.landed then
            self.landed = true
            self:ClearAllPoints()
            self:SetPoint(unpack(at))
        end
        local newest = 0
        for _, e in ipairs(entries) do newest = math.max(newest, e.expires) end
        local left = newest - now
        self:SetAlpha(left < FADE and math.max(left / FADE, 0) or 1)
        if self.dirty then self.dirty = nil; BB:RefreshCatchPopup() end
    end)
    f:Hide()
    return f
end

function BB:GetCatchPopupSide()
    local side = self:GetSetting("catchPopupSide")
    return (side == "left" or side == "off") and side or "right"
end

local function AnchorFor(tracker)
    if not tracker then return { "TOP", UIParent, "TOP", 0, -150 } end
    if BB:GetCatchPopupSide() == "left" then return { "TOPRIGHT", tracker, "TOPLEFT", -4, 0 } end
    return { "TOPLEFT", tracker, "TOPRIGHT", 4, 0 }
end

function BB:RefreshCatchPopup()
    if not card then return end
    if #entries == 0 or self:GetCatchPopupSide() == "off" then card:Hide() return end
    local again = card:IsShown() and card.landed
    card.at = AnchorFor(self.ui and self.ui.trackerFrame)
    if again then card:ClearAllPoints(); card:SetPoint(unpack(card.at)) end

    local newest = entries[1]
    card.title:SetText(newest.kind == "box" and ("OPENED: " .. (newest.from or "A BOX")):upper() or "YOUR CATCH")
    card.count:SetText(self:GetSessionTotal() > 0 and (self:GetSessionTotal() .. " this session") or "")
    local n, wide = math.min(#entries, MAX_ROWS), 0
    for i, r in ipairs(card.rows) do
        local e = entries[i]
        if e and i <= n then
            local itemID = e.itemID
            r.icon:SetTexture(e.icon or (itemID and select(5, BB.compat.GetItemInfoInstant(itemID))) or 134400)
            local cr, cg, cb = QualityColor(itemID)
            if i == 1 then
                card.bar:SetColorTexture(cr or GOLD[1], cg or GOLD[2], cb or GOLD[3], 0.95)
            end
            r.text:SetText((itemID and BB.compat.GetItemInfo(itemID)) or e.name or "...")
            if cr then r.text:SetTextColor(cr, cg, cb) else r.text:SetTextColor(1, 1, 1) end
            r.n:SetText(e.quantity > 1 and ("x" .. e.quantity) or "")
            local value = itemID and self:GetItemValue(itemID) or 0
            if e.first then
                r.tag:SetText("First catch!")
                r.tag:SetTextColor(unpack(GOLD))
            elseif e.kind == "money" then
                r.tag:SetText("Coins")
                r.tag:SetTextColor(0.6, 0.6, 0.65)
            elseif value > 0 then
                r.tag:SetText(BB.FormatMoneyShort(math.floor(value * e.quantity)))
                r.tag:SetTextColor(0.6, 0.6, 0.65)
            else
                r.tag:SetText("")
            end
            r.text:ClearAllPoints()
            r.tag:ClearAllPoints()
            if r.tag:GetText() ~= "" then
                r.text:SetPoint("BOTTOMLEFT", r.slot, "RIGHT", 9, 1)
                r.tag:SetPoint("TOPLEFT", r.slot, "RIGHT", 9, -2)
            else
                r.text:SetPoint("LEFT", r.slot, "RIGHT", 9, 0)
            end
            wide = math.max(wide, SLOT + 9 + math.max(r.text:GetStringWidth() or 0, r.tag:GetStringWidth() or 0)
                + ((r.n:GetText() or "") ~= "" and 12 + (r.n:GetStringWidth() or 0) or 0))
            r:Show()
        else
            r:Hide()
        end
    end
    local head = 20 + (card.title:GetStringWidth() or 0) + 16 + (card.count:GetStringWidth() or 0) + 14
    local width = math.max(220, math.min(380, math.max(head, wide + 18 + 14)))
    card:SetSize(width, TOP + n * ROW + 8)
    for _, r in ipairs(card.rows) do
        if r:IsShown() then
            r.text:SetWidth(width - 18 - 14 - SLOT - 9 - ((r.n:GetText() or "") ~= "" and 12 + (r.n:GetStringWidth() or 0) or 0))
        end
    end
    if not again then
        card.born, card.landed = GetTime(), false
        card:SetAlpha(0)
        card:ClearAllPoints()
        card:SetPoint(card.at[1], card.at[2], card.at[3], card.at[4], card.at[5] - 10)
    end
    card:Show()
end

-- kind: "catch", "box" (came out of a box; from = the box's name) or "money"
function BB:ShowCatchPopup(kind, name, quantity, itemID, from, copper, first)
    if self:GetCatchPopupSide() == "off" then return end
    card = card or Create()
    quantity = quantity or 1
    local key = kind .. ":" .. (itemID or name or "money") .. ":" .. (from or "")
    local e = entries[1]
    if e and e.key == key and e.expires > GetTime() then
        e.quantity, e.copper = e.quantity + quantity, (e.copper or 0) + (copper or 0)
    else
        e = { key = key, name = name, itemID = itemID, quantity = quantity, copper = copper, kind = kind,
            from = from, first = first }
        table.insert(entries, 1, e)
        while #entries > MAX_ROWS do table.remove(entries) end
    end
    if kind == "money" then
        e.name, e.quantity = BB.FormatMoneyShort(e.copper or 0), 1
        e.icon = "Interface\\Icons\\INV_Misc_Coin_01"
    end
    local showing = card:IsShown() and card.landed
    e.expires = GetTime() + (showing and 0 or SLIDE) + HOLD + FADE
    self:RefreshCatchPopup()
end
