--[[
    BobberBuddy - Prices
    What your catches sell for. Auction prices come from Auction Sage, Auctionator, TradeSkillMaster or our own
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

-- Automatic uses the first one installed, so our own scanner comes last. Whichever is chosen, an item
-- the source has no price for (say, Auction Sage before its first scan) falls through to the next one.
-- age(itemID) is how old that source's price is, in seconds (nil when it can't say); Latest uses it.
BB.PRICE_SOURCES = {
    {
        key = "auctionsage", label = "Auction Sage",
        installed = function() return AuctionSageAPI ~= nil and type(AuctionSageAPI.GetPrice) == "function" end,
        price = function(itemID) return AuctionSageAPI.GetPrice(itemID) end,
        age = function(itemID)
            local info = AuctionSageAPI.GetPriceInfo and AuctionSageAPI.GetPriceInfo(itemID)
            return info and info.time and math.max(0, GetServerTime() - info.time) or nil
        end,
    },
    {
        key = "auctionator", label = "Auctionator",
        installed = function()
            local api = AuctionatorAPI()
            return api ~= nil and type(api.GetAuctionPriceByItemID) == "function"
        end,
        price = function(itemID) return AuctionatorAPI().GetAuctionPriceByItemID(CALLER, itemID) end,
        age = function(itemID) -- in days, nil past three weeks
            local api = AuctionatorAPI()
            local days = api.GetAuctionAgeByItemID and api.GetAuctionAgeByItemID(CALLER, itemID)
            return days and days * 86400 or nil
        end,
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
        age = function(itemID)
            local _, days = LibAHPrices:GetPrice(itemID)
            return days and days * 86400 or nil
        end,
    },
}

-- How fast an item sells, from TradeSkillMaster's AuctionDB data (the only addon here that has it):
-- { perDay = average number sold a day across the region, rate = share of listings that sell (0 to 1) },
-- or nil when TradeSkillMaster isn't installed or has nothing on the item. The figures are region-wide,
-- so one realm sees only part of them. TSM hands out whole numbers, so ask for them times 1000.
function BB:GetSellThrough(itemID)
    if not (TSM_API and type(TSM_API.GetCustomPriceValue) == "function") then return nil end
    local function Ask(source)
        local ok, value = pcall(TSM_API.GetCustomPriceValue, source .. " * 1000", "i:" .. itemID)
        return ok and type(value) == "number" and value / 1000 or nil
    end
    local perDay = Ask("DBRegionSoldPerDay")
    if not perDay then return nil end
    return { perDay = perDay, rate = Ask("DBRegionSaleRate") }
end

local LATEST = { key = "latest", label = "Latest scan", installed = function() return true end }

-- The source in use: the one chosen in the settings when it's installed, else the first that is.
-- Latest isn't one source: see GetAuctionPrice.
function BB:GetPriceSource()
    if self:GetSetting("priceSource") == "latest" then return LATEST end
    local first
    for _, source in ipairs(self.PRICE_SOURCES) do
        if source.installed() then
            if source.key == self:GetSetting("priceSource") then return source end
            first = first or source
        end
    end
    return first
end

-- The auction price of one item in copper, and the label of the source it came from; nil if none has it.
-- The chosen source goes first and the others follow in order when it has nothing. With Latest every
-- installed source is asked and the newest price wins (a source that can't say how old its price is
-- counts as oldest).
function BB:GetAuctionPrice(itemID)
    local mode = self:GetSetting("priceSource")
    local function Ask(source)
        local ok, price = pcall(source.price, itemID)
        if ok and type(price) == "number" and price > 0 then return price end
    end
    if mode == "latest" then
        local best, bestAge, bestSource
        for _, source in ipairs(self.PRICE_SOURCES) do
            if source.installed() then
                local price = Ask(source)
                if price then
                    local ok, age = pcall(source.age, itemID)
                    age = ok and type(age) == "number" and age or math.huge
                    if not best or age < bestAge then best, bestAge, bestSource = price, age, source end
                end
            end
        end
        return best, bestSource and bestSource.label
    end
    local chosen = self:GetPriceSource()
    local price = chosen.installed() and Ask(chosen)
    if price then return price, chosen.label end
    for _, source in ipairs(self.PRICE_SOURCES) do
        if source ~= chosen and source.installed() then
            price = Ask(source)
            if price then return price, source.label end
        end
    end
end

-- One line about where prices come from right now
function BB:GetPriceSourceText()
    local source = self:GetPriceSource()
    if source.key == "latest" then
        return "Now using the newest price from any of Auction Sage, Auctionator, TradeSkillMaster and the built-in scanner, item by item."
    end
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
        local price, label = self:GetAuctionPrice(itemID)
        if price then
            price = price * (1 - self:GetSetting("ahCut") / 100)
            if price >= vendor then return price, "auction", label end
        end
    end
    return vendor, "vendor"
end

-- The Scan prices button at the auction house is only there when our own scanner is used
function BB:UpdatePriceSource()
    LibAHPrices:SetScanButtonShown("Bobber Buddy", (self:GetPriceSource().key == "builtin" or self:GetSetting("priceSource") == "latest"))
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
