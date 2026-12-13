--[[
    BobberBuddy - Prices
    What your catches sell for. Auction prices come from Auctionator, TradeSkillMaster or our own
    scans (Libs/LibAHPrices, which shares one scan with other addons that include it).
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy

local CALLER = "BobberBuddy"
-- The cheapest listed now, else what it usually goes for
local TSM_PRICE = "first(DBMinBuyout, DBMarket, DBRegionMarketAvg)"

local function AuctionatorAPI()
    return Auctionator and Auctionator.API and Auctionator.API.v1
end

-- Automatic uses the first one installed, so our own scanner comes last
BB.PRICE_SOURCES = {
    {
        key = "auctionator", label = "Auctionator",
        installed = function()
            local api = AuctionatorAPI()
            return api ~= nil and type(api.GetAuctionPriceByItemID) == "function"
        end,
        price = function(itemID) return AuctionatorAPI().GetAuctionPriceByItemID(CALLER, itemID) end,
    },
    {
        key = "tsm", label = "TradeSkillMaster",
        installed = function() return TSM_API ~= nil and type(TSM_API.GetCustomPriceValue) == "function" end,
        price = function(itemID) return (TSM_API.GetCustomPriceValue(TSM_PRICE, "i:" .. itemID)) end,
    },
    {
        key = "builtin", label = "Built-in scanner",
        installed = function() return true end,
        price = function(itemID) return (LibAHPrices:GetPrice(itemID)) end,
    },
}

-- The source in use: the one chosen in the settings when it's installed, else the first that is
function BB:GetPriceSource()
    local first
    for _, source in ipairs(self.PRICE_SOURCES) do
        if source.installed() then
            if source.key == self:GetSetting("priceSource") then return source end
            first = first or source
        end
    end
    return first
end

-- One line about where prices come from right now
function BB:GetPriceSourceText()
    local source = self:GetPriceSource()
    if source.key ~= "builtin" then return "Now using " .. source.label .. "." end
    if not LibAHPrices.supported then return "Now using vendor prices only." end
    local scanned = LibAHPrices:LastScanText()
    if scanned then return "Now using the built-in scanner. Last scan: " .. scanned .. "." end
    return "Now using the built-in scanner. Open the auction house and click Scan prices at the top."
end

-- Price of one item in copper, and "auction" or "vendor": the auction price less the auction
-- house's cut, or what a vendor pays when that's more. 0 when unknown.
function BB:GetItemValue(itemID)
    if not itemID then return 0, "vendor" end
    local vendor, _, _, bind = select(11, BB.compat.GetItemInfo(itemID))
    vendor = vendor or 0
    if bind ~= 1 and bind ~= 4 then -- soulbound and quest items can't be auctioned
        local ok, price = pcall(self:GetPriceSource().price, itemID)
        if ok and type(price) == "number" and price > 0 then
            price = price * (1 - self:GetSetting("ahCut") / 100)
            if price >= vendor then return price, "auction" end
        end
    end
    return vendor, "vendor"
end

-- The Scan prices button at the auction house is only there when our own scanner is used
function BB:UpdatePriceSource()
    LibAHPrices:SetScanButtonShown("Bobber Buddy", self:GetPriceSource().key == "builtin")
    self:UpdateFishTrackerUI()
end

-- Which auction house this character uses is only known once you're in the game
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent", function()
    BobberBuddyDB.auctionPrices = BobberBuddyDB.auctionPrices or {}
    LibAHPrices:RegisterStorage("Bobber Buddy", BobberBuddyDB.auctionPrices)
    LibAHPrices:Listen(function(event)
        if event == "prices" then BB:UpdateFishTrackerUI() end
    end)
    BB:UpdatePriceSource()
end)
