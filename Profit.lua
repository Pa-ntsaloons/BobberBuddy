--[[
    BobberBuddy - Profit Module
    For each raw fish in your bags: sell it on the auction house, or cook/craft it
    first? Uses the recipes your characters know (from Altoholic's DataStore), the
    recipe details from the game, and Auctionator prices.

    Costs counted:
      - other reagents (auction price, or what a vendor sells them for)
      - an Iron Oven for dishes that need one: the oven's materials if the cook knows
        the Iron Oven recipe, otherwise the oven's auction price. An oven lasts
        15 minutes and only one can be placed per hour, so dishes that don't fit in
        one oven's time need another oven.
      - the 5% auction house cut on whatever you sell
    Extra results counted:
      - Legacy "Master Chef": 10% chance per rank of an extra cooked result
    Faster cooking:
      - Cookie's Stirring Rod (a wand, so only for classes that can use wands)
]]

BobberBuddy = BobberBuddy or {}
local BB = BobberBuddy
local C = BB.compat

local OVEN_LIFETIME = 15 * 60       -- seconds an Iron Oven stays up
local CAST_OVERHEAD = 0.3           -- seconds between casts (latency, key presses)
local DEFAULT_CAST_TIME = 3         -- if the game won't say how long a recipe takes
local MASTER_CHEF_PER_RANK = 0.10
local STIRRING_ROD = 5198           -- Cookie's Stirring Rod
local STIRRING_ROD_SPEED = 0.25     -- 25% faster cooking (read from its tooltip when possible)
local IRON_OVEN_ITEM = 279982       -- the placeable Iron Oven sold on the auction house
local WAND_SHOOT = 5019             -- "Shoot" (wand): known by every class that can use wands
local WAND_CLASSES = { MAGE = true, PRIEST = true, WARLOCK = true }
local RANGED_SLOT = INVSLOT_RANGED or 18

-- Dishes that need an Iron Oven, by the item they make (classicwowforever.com, client 1.60.1).
-- The game is also asked, so an oven recipe added later is still caught.
local OVEN_DISHES = {
    [13928] = true,  -- Grilled Squid
    [13929] = true,  -- Hot Smoked Bass
    [13932] = true,  -- Poached Sunscale Salmon
    [13935] = true,  -- Baked Salmon
    [13933] = true,  -- Lobster Stew
    [13934] = true,  -- Mightfish Steak
    [21023] = true,  -- Dirge's Kickin' Chimaerok Chops
    [20452] = true,  -- Smoked Desert Dumplings
    [250067] = true, -- Bat Hachee
    [250070] = true, -- Bear Bruscitti
    [250081] = true, -- Clam Linguine
    [250069] = true, -- Flank au Poivre
    [250075] = true, -- Prehistoric Pulled Raptor
    [250068] = true, -- Savory Turtle Stew
    [250066] = true, -- Soaring Pamplona
    [250071] = true, -- Steaming Stag Steak
    [267341] = true, -- Sweetpaw Jam
    [250072] = true, -- Swiftstrike Steak
}

-- Professions we look at, by the name DataStore saves them under (your game's language)
local function ProfessionNames()
    return {
        cooking = C.GetSpellName(2550) or "Cooking",
        alchemy = C.GetSpellName(2259) or "Alchemy",
    }
end

---------------------------------------------------------------------------
-- Prices
---------------------------------------------------------------------------
-- What you'd get selling one on the auction house (after the cut), or from a vendor
-- Returns price, "auction"/"vendor", and a label saying where the price came from
function BB:GetSellPrice(itemID)
    local price, source, label = self:GetItemValue(itemID) -- already less the auction house's cut
    if source == "auction" then return math.floor(price), "auction", label or self:GetPriceSource().label end
    return price, "vendor", "vendor"
end

-- What a vendor sells one for, if you've seen it at a vendor (Bobber Buddy's own record, or
-- Auctionator's). Account-wide: every character sees the same vendors.
function BB:GetVendorBuyPrice(itemID)
    local own = BobberBuddyDB and BobberBuddyDB.vendorPrices and BobberBuddyDB.vendorPrices[itemID]
    if own then return own end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and api.GetVendorPriceByItemID then
        local ok, vendor = pcall(api.GetVendorPriceByItemID, "BobberBuddy", itemID)
        if ok and type(vendor) == "number" and vendor > 0 then return vendor end
    end
end

-- What one costs to buy: the cheaper of the vendor (water, spices, flour, vials...) and the
-- auction house. nil if neither is known.
function BB:GetBuyPrice(itemID)
    local vendor = self:GetVendorBuyPrice(itemID)
    local price, provider = self:GetAuctionPrice(itemID)
    if vendor and (not price or vendor <= price) then return vendor, "vendor" end
    if price then return price, provider end
    return nil
end

-- Remember what vendors sell (only things they always have, priced per item), so recipes that need
-- vendor ingredients can be costed even without Auctionator
local merchantWatcher = CreateFrame("Frame")
merchantWatcher:RegisterEvent("MERCHANT_SHOW")
merchantWatcher:RegisterEvent("MERCHANT_UPDATE")
merchantWatcher:SetScript("OnEvent", function()
    if not (BobberBuddyDB and GetMerchantNumItems and GetMerchantItemID) then return end
    BobberBuddyDB.vendorPrices = BobberBuddyDB.vendorPrices or {}
    local prices = BobberBuddyDB.vendorPrices
    for i = 1, GetMerchantNumItems() do
        local itemID = GetMerchantItemID(i)
        local price, stack, available, extendedCost
        if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
            local info = C_MerchantFrame.GetItemInfo(i)
            if info then
                price, stack, available, extendedCost = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
            end
        elseif GetMerchantItemInfo then
            local _
            _, _, price, stack, available, _, _, extendedCost = GetMerchantItemInfo(i)
        end
        if itemID and type(price) == "number" and price > 0 and available == -1 and not extendedCost then
            prices[itemID] = price / math.max(stack or 1, 1)
        end
    end
end)

---------------------------------------------------------------------------
-- Recipes: who knows what (DataStore), and what each recipe needs (the game)
---------------------------------------------------------------------------
function BB:HasDataStore()
    return DataStore ~= nil and DataStore.GetProfession ~= nil and DataStore.IterateRecipes ~= nil
        and DataStore.GetRecipeInfo ~= nil and DataStore.GetCharacters ~= nil
end

-- recipeID -> { output, made (average), reagents = { {id, count} }, oven, castTime, name } or false
local recipeCache = {}

-- WoW Forever's fishing camp builds that use fish and sell on the auction house. They're Fishing
-- recipes, which Altoholic doesn't list, so each character's are noted when you play them.
local CAMP_RECIPES = {
    [1262990] = { name = "Fishing Rack", output = 279965, -- Simple Wood, Crystal Vial, Raw Mithril Head Trout
        reagents = { { id = 4470, count = 2 }, { id = 8925, count = 1 }, { id = 8365, count = 2 } } },
    [1262998] = { name = "Fishing Hut", output = 279966, -- Simple Wood, Bolt of Runecloth, Seasonal Fish Steaks
        reagents = { { id = 4470, count = 5 }, { id = 14048, count = 2 }, { id = 273295, count = 1 } } },
}

-- The Chef's Knife cuts each of these into 1 Seasonal Fish Steaks. It isn't a profession recipe, so each one
-- gets a made-up (negative) recipe ID.
local SEASONAL_STEAKS = 273295
local KNIFE_SKILL, KNIFE_LEVEL = 275, 35
local KNIFE_RECIPES = {
    [-13755] = 13755, -- Raw Winter Squid
    [-13756] = 13756, -- Raw Summer Bass
}

local function ReadOvenRequirement(recipeID, ovenName)
    local lowerOven = ovenName:lower()
    if C_TradeSkillUI and C_TradeSkillUI.GetRecipeRequirements then
        local ok, reqs = pcall(C_TradeSkillUI.GetRecipeRequirements, recipeID)
        if ok and type(reqs) == "table" then
            for _, req in ipairs(reqs) do
                if req.name and not C.IsSecret(req.name) and req.name:lower():find(lowerOven, 1, true) then
                    return true
                end
            end
        end
    end
    if C_TooltipInfo and C_TooltipInfo.GetSpellByID then
        local ok, data = pcall(C_TooltipInfo.GetSpellByID, recipeID)
        for _, line in ipairs(ok and data and data.lines or {}) do
            local text = line.leftText
            if text and not C.IsSecret(text) and text:lower():find(lowerOven, 1, true) then return true end
        end
    end
    return false
end

function BB:GetRecipeDetails(recipeID)
    local fish = KNIFE_RECIPES[recipeID]
    if fish then
        return { id = recipeID, name = "Chef's Knife", output = SEASONAL_STEAKS, made = 1,
            reagents = { { id = fish, count = 1 } }, castTime = DEFAULT_CAST_TIME, oven = false, knife = true }
    end
    if recipeCache[recipeID] ~= nil then return recipeCache[recipeID] or nil end
    local camp = CAMP_RECIPES[recipeID]
    if camp then
        recipeCache[recipeID] = { id = recipeID, name = camp.name, output = camp.output, made = 1,
            reagents = camp.reagents, castTime = DEFAULT_CAST_TIME, oven = false }
        return recipeCache[recipeID]
    end
    if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then return nil end
    local ok, schematic = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    if not ok or type(schematic) ~= "table" or not schematic.outputItemID then
        recipeCache[recipeID] = false
        return nil
    end
    local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    local reagents = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        local first = slot.reagents and slot.reagents[1]
        if first and first.itemID and (not basic or slot.reagentType == basic) then
            reagents[#reagents + 1] = { id = first.itemID, count = slot.quantityRequired or 1 }
        end
    end
    local castTime = DEFAULT_CAST_TIME
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(recipeID)
        if info and type(info.castTime) == "number" and info.castTime > 0 then castTime = info.castTime / 1000 end
    end
    local min, max = schematic.quantityMin or 1, schematic.quantityMax or schematic.quantityMin or 1
    local details = {
        id = recipeID, name = schematic.name or C.GetSpellName(recipeID), output = schematic.outputItemID,
        made = (min + max) / 2, reagents = reagents, castTime = castTime,
        oven = OVEN_DISHES[schematic.outputItemID] or ReadOvenRequirement(recipeID, self:GetIronOvenName()),
    }
    recipeCache[recipeID] = details
    return details
end

function BB:GetIronOvenName()
    return C.GetItemInfo(IRON_OVEN_ITEM) or "Iron Oven"
end

-- A character's skill in a profession (rank, max), from DataStore. Ranks are refreshed every time
-- the character logs in; the recipe list only when they open the profession window.
-- Returns hasIt (nil if this DataStore can't say), skill, maxSkill. On WoW Forever the game often
-- doesn't give DataStore a skill level, so it saves 0: the profession counts, the skill is unknown (nil).
local function ProfessionSkill(charKey, profName)
    if not DataStore.GetProfessionRank then return nil end
    local ok, rank, maxRank = pcall(DataStore.GetProfessionRank, DataStore, charKey, profName)
    if not ok then return nil end
    if rank == nil then return false end -- not in their profession list: dropped or never learned
    return true, (type(rank) == "number" and rank > 0) and rank or nil,
        (type(maxRank) == "number" and maxRank > 0) and maxRank or nil
end

-- Every Cooking/Alchemy/Tailoring/Leatherworking recipe a character on this realm can make right now: the recipe is learned
-- AND they still have the profession (a dropped profession can leave an old recipe list behind).
-- { [recipeID] = { {name, key, profession, skill, maxSkill, difficulty}, ... } }
-- Also returns the recipes they've seen in their profession window but not learned (and nobody on
-- the realm knows), in the same form: the ones that could be worth learning.
-- Third result: characters who have one of these professions but no recipe list saved yet,
-- as { "Name (Alchemy)", ... }.
-- The highest profession skill a character's level allows on WoW Forever
local SKILL_CAPS = { { 35, 300 }, { 20, 225 }, { 10, 150 }, { 1, 75 } }
local function SkillCapForLevel(level)
    for _, cap in ipairs(SKILL_CAPS) do
        if level >= cap[1] then return cap[2] end
    end
    return 75
end
BB.SkillCapForLevel = SkillCapForLevel
local function LevelForSkill(skill)
    for i = #SKILL_CAPS, 1, -1 do
        if SKILL_CAPS[i][2] >= skill then return SKILL_CAPS[i][1] end
    end
    return SKILL_CAPS[1][1]
end
BB.LevelForSkill = LevelForSkill

-- How a recipe is learned, from Bobber Buddy's recipe data (RecipeData.lua, built from
-- WhatsTraining's WoW Forever tables). nil if the recipe isn't listed.
-- { skill, item, itemCost, sources = "trainer,vendor", trainerCost, favor, rep, vendors, quests }
function BB.GetRecipeLearnInfo(recipeID)
    local d = recipeID and BB.RECIPE_DATA and BB.RECIPE_DATA[recipeID]
    if not (d and d.s) then return nil end
    return { skill = d.s, item = d.i, itemCost = d.c, sources = d.src, trainerCost = d.t, favor = d.m,
        rep = d.rep, vendors = d.v, quests = d.q }
end

function BB.GetRecipeLearnSkill(recipeID)
    local info = BB.GetRecipeLearnInfo(recipeID)
    return info and info.skill
end

-- Can this character learn a recipe needing `need` skill now? Their level must allow that much skill
-- (150 at 10, 225 at 20, 300 at 35) and, when their skill is known, they must already have it.
function BB.CanLearnNow(char, need)
    if not need then return true end
    if char.level and BB.SkillCapForLevel(char.level) < need then return false end
    if char.skill and char.skill < need then return false end
    return true
end

local function CharacterLevel(charKey)
    if not DataStore.GetCharacterLevel then return nil end
    local ok, level = pcall(DataStore.GetCharacterLevel, DataStore, charKey)
    if ok and type(level) == "number" and level > 0 then return level end
end

local MIN_SCANNED_RECIPES = 5 -- fewer than this and the window was probably never opened
function BB:GetKnownRecipes()
    local known, unlearned, unscanned = {}, {}, {}
    if not self:HasDataStore() then return known, unlearned, unscanned end
    local names = ProfessionNames()
    for charName, charKey in pairs(DataStore:GetCharacters()) do
        for kind, profName in pairs(names) do
            local profession = DataStore:GetProfession(charKey, profName)
            local hasIt, skill, maxSkill = ProfessionSkill(charKey, profName)
            local seen = 0
            local level = CharacterLevel(charKey)
            if profession and hasIt ~= false then
                pcall(DataStore.IterateRecipes, DataStore, profession, 0, 0, function(recipeData)
                    seen = seen + 1
                    local difficulty, recipeID, isLearned = DataStore:GetRecipeInfo(recipeData)
                    if recipeID then
                        local list = isLearned and known or unlearned
                        list[recipeID] = list[recipeID] or {}
                        table.insert(list[recipeID], { name = charName, key = charKey, profession = kind,
                            skill = skill, maxSkill = maxSkill, difficulty = difficulty, level = level })
                    end
                end)
            end
            if hasIt and seen < MIN_SCANNED_RECIPES then
                unscanned[#unscanned + 1] = charName .. " (" .. profName .. ")"
            end
        end
    end
    self:AddCampRecipes(known)
    self:AddKnifeRecipes(known)
    for recipeID in pairs(known) do unlearned[recipeID] = nil end
    table.sort(unscanned)
    return known, unlearned, unscanned
end

-- "Cooking 285" and how likely the recipe is to give a skill-up, for tooltips
local DIFFICULTY = {
    [0] = "|cFFFF8040orange: skill-up|r", [1] = "|cFFFFFF00yellow: likely skill-up|r",
    [2] = "|cFF40BF40green: small chance|r", [3] = "|cFF808080grey: no skill-up|r",
}
function BB.DescribeCook(char)
    local names = ProfessionNames()
    local text = char.name
    if char.skill then text = text .. ", " .. names[char.profession] .. " " .. char.skill end
    local colour = DIFFICULTY[char.difficulty]
    return colour and (text .. " - " .. colour) or text
end

---------------------------------------------------------------------------
-- Per character: Master Chef, the Stirring Rod, and what an oven costs them
---------------------------------------------------------------------------
-- Legacy perk rank on this character: the Legacy tree is a talent-style tree, read the same way
-- Blizzard's Legacy panel does. nil if the tree isn't available (it may need the Legacy panel
-- opened once).
function BB:ReadLegacyPerk(perkName)
    local consts = Constants and Constants.LegacyConsts
    local treeID = consts and consts.LEGACY_TREE_PROFESSIONS_ID
    if not (treeID and C_Traits and C_Traits.GetConfigIDByTreeID and C_Traits.GetTreeNodes) then return nil end
    local ok, rank = pcall(function()
        local configID = C_Traits.GetConfigIDByTreeID(treeID)
        if not configID then return nil end
        local wanted = perkName:lower()
        for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
            local node = C_Traits.GetNodeInfo(configID, nodeID)
            if node and node.ID and node.ID ~= 0 then
                local entryID = (node.activeEntry and node.activeEntry.entryID) or (node.entryIDs and node.entryIDs[1])
                local entry = entryID and C_Traits.GetEntryInfo(configID, entryID)
                local def = entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
                local spellID = def and (def.overriddenSpellID or def.spellID)
                local name = (def and def.overrideName) or (spellID and C.GetSpellName(spellID))
                if name and not C.IsSecret(name) and name:lower() == wanted then
                    return node.currentRank or node.ranksPurchased or 0
                end
            end
        end
        return nil -- no perk by that name in the tree
    end)
    if ok then return rank end
end

-- Remember this character's perk ranks, so alts' ranks are known when you're on another character
function BB:RefreshLegacyRanks()
    if not self.db then return end
    local rank = self:ReadLegacyPerk("Master Chef")
    if rank then
        self.db.legacyRanks = self.db.legacyRanks or {}
        self.db.legacyRanks.masterChef = rank
    end
end

-- Bobber Buddy's saved data for another character (nil if they've never logged in with it)
-- On WoW Forever characters have a surname too: UnitName("player") gives first, last, and
-- Altoholic stores "First Last". Bobber Buddy's own saved characters are "First-Realm".
function BB.MyCharName()
    if DataStore and DataStore.ThisChar then return DataStore.ThisChar end
    local first, last = UnitName("player")
    return last and last ~= "" and (first .. " " .. last) or first
end

-- The name to mail a character by: the first name
function BB.MailName(charName)
    return charName and charName:match("^(%S+)") or charName
end

local function SavedCharacter(charName)
    local all = BobberBuddyDB and BobberBuddyDB.characters
    if not (all and charName) then return nil end
    return all[charName .. "-" .. GetRealmName()] or all[BB.MailName(charName) .. "-" .. GetRealmName()]
end

local function KnowsSpell(spellID)
    if IsPlayerSpell and IsPlayerSpell(spellID) then return true end
    local info = C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and C_TradeSkillUI.GetRecipeInfo(spellID)
    return info ~= nil and info.learned == true
end

function BB:AddCampRecipes(known)
    local me, characters = BB.MyCharName(), DataStore:GetCharacters()
    for spellID in pairs(CAMP_RECIPES) do
        if self.db and KnowsSpell(spellID) then
            self.db.campRecipes = self.db.campRecipes or {}
            self.db.campRecipes[spellID] = true
        end
        for charName, charKey in pairs(characters) do
            local saved = charName == me and self.db or SavedCharacter(charName)
            if saved and saved.campRecipes and saved.campRecipes[spellID] then
                known[spellID] = known[spellID] or {}
                table.insert(known[spellID], { name = charName, key = charKey, profession = "fishing",
                    level = CharacterLevel(charKey) })
            end
        end
    end
end

-- Characters who can use the Chef's Knife: level 35 and Fishing 275
function BB:AddKnifeRecipes(known)
    local me, fishing = BB.MyCharName(), C.GetSpellName(7620) or "Fishing"
    for charName, charKey in pairs(DataStore:GetCharacters()) do
        local saved = charName == me and self.db or SavedCharacter(charName)
        local skill = saved and saved.fishingSkill and saved.fishingSkill.rank
        if not skill then
            local hasIt, rank = ProfessionSkill(charKey, fishing)
            skill = hasIt and rank or nil
        end
        local level = CharacterLevel(charKey)
        if skill and skill >= KNIFE_SKILL and (not level or level >= KNIFE_LEVEL) then
            for recipeID in pairs(KNIFE_RECIPES) do
                known[recipeID] = known[recipeID] or {}
                table.insert(known[recipeID], { name = charName, key = charKey, profession = "fishing", level = level })
            end
        end
    end
end

-- Master Chef rank for a character: detected, else the rank set in options
function BB:GetMasterChefRank(charName)
    local saved = SavedCharacter(charName)
    local detected = saved and saved.legacyRanks and saved.legacyRanks.masterChef
    if detected then return detected, true end
    return self:GetSetting("masterChefRank") or 0, false
end

-- How much faster this character cooks: the Stirring Rod, if they have one and can use wands
function BB:GetCookSpeedBonus(charName, charKey)
    local speed = STIRRING_ROD_SPEED
    local lines = BB.GetItemTooltipLines and BB.GetItemTooltipLines(STIRRING_ROD) or {}
    for _, text in ipairs(lines) do
        local lower = text:lower()
        if lower:find("cook", 1, true) then
            local pct = tonumber(lower:match("(%d+)%%"))
            if pct then speed = pct / 100 break end
        end
    end
    if charName == BB.MyCharName() then
        local canWand = (IsPlayerSpell and IsPlayerSpell(WAND_SHOOT)) or WAND_CLASSES[select(2, UnitClass("player"))]
        local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(STIRRING_ROD, true)) or 0
        local has = GetInventoryItemID("player", RANGED_SLOT) == STIRRING_ROD or count > 0
        return (canWand and has) and speed or 0
    end
    if not (DataStore and DataStore.GetCharacterClass) then return 0 end
    local _, classFile = DataStore:GetCharacterClass(charKey)
    if not WAND_CLASSES[classFile] then return 0 end
    local worn = DataStore.GetInventoryItem and DataStore:GetInventoryItem(charKey, RANGED_SLOT)
    local wornID = type(worn) == "number" and worn or (type(worn) == "string" and tonumber(worn:match("item:(%d+)")))
    local bags, bank = 0, 0
    if DataStore.GetContainerItemCount then bags, bank = DataStore:GetContainerItemCount(charKey, STIRRING_ROD) end
    return (wornID == STIRRING_ROD or (bags or 0) + (bank or 0) > 0) and speed or 0
end

-- What one oven costs this character, how, and whether it's known at all
function BB:GetOvenCost(charName, known)
    local ovenName = self:GetIronOvenName()
    for recipeID, who in pairs(known) do
        for _, char in ipairs(who) do
            if char.name == charName and char.profession == "cooking" then
                local details = self:GetRecipeDetails(recipeID)
                local outputName = details and C.GetItemInfo(details.output)
                if details and (details.output == IRON_OVEN_ITEM or outputName == ovenName
                    or details.name == ovenName) then
                    local cost = 0
                    for _, r in ipairs(details.reagents) do
                        local each = self:GetBuyPrice(r.id)
                        if not each then return nil, "materials (some have no price)" end
                        cost = cost + each * r.count
                    end
                    return cost / math.max(details.made, 1), "materials (knows the recipe)"
                end
            end
        end
    end
    local price = self:GetBuyPrice(IRON_OVEN_ITEM)
    if price then return price, "auction house" end
    return nil, "no auction price yet"
end

---------------------------------------------------------------------------
-- The advice
---------------------------------------------------------------------------
-- Backpack, bags and the reagent bag, where fish can go too
local LAST_BAG = NUM_TOTAL_EQUIPPED_BAG_SLOTS or ((NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0))

-- Pearls come out of fished-up clams, so they get advice too
local PEARLS = {
    [4611] = true,  -- Blue Pearl
    [5498] = true,  -- Small Lustrous Pearl
    [5500] = true,  -- Iridescent Pearl
    [7971] = true,  -- Black Pearl
    [13926] = true, -- Golden Pearl
}

-- Tailoring, Leatherworking and Blacksmithing recipes aren't worked out: their materials are just
-- mailed to whoever can use them. (No fish is used by these directly, only pearls.)
local MAT_PROFESSIONS = {
    tailoring = { spell = 3908, name = "Tailoring" },
    leatherworking = { spell = 2108, name = "Leatherworking" },
    blacksmithing = { spell = 2018, name = "Blacksmithing" },
}
local MAT_USERS = {
    [5498] = { "tailoring", "leatherworking", "blacksmithing" },
    [5500] = { "tailoring", "leatherworking", "blacksmithing" },
    [7971] = { "tailoring", "leatherworking", "blacksmithing" },
    [13926] = { "tailoring", "blacksmithing" },
}

-- What's in your bags that's a pearl, a fish, or that any of your characters has fished up (however you
-- came by it: caught this session or long ago, mailed by an alt or bought)
local function FishInBags()
    local caught = BB.CaughtItems()
    local counts = {}
    for bag = 0, LAST_BAG do
        for slot = 1, C.GetContainerNumSlots(bag) or 0 do
            local info = C_Container and C_Container.GetContainerItemInfo and C_Container.GetContainerItemInfo(bag, slot)
            local itemID = info and info.itemID
            if itemID and (PEARLS[itemID] or BB:IsFish(itemID, caught)) then counts[itemID] = (counts[itemID] or 0) + (info.stackCount or 1) end
        end
    end
    return counts
end

-- Is `option` better than `current` (money per item)? Within a copper it's a tie, and a tie goes to
-- the character you're playing, so nothing has to be mailed; between alts, to the highest level one
-- (then the most skilled).
local function Outranks(a, b)
    if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
    return (a.skill or 0) > (b.skill or 0)
end

local function Beats(option, optionValue, current, currentValue)
    if not current then return true end
    if math.abs(optionValue - currentValue) >= 1 then return optionValue > currentValue end
    local me = BB.MyCharName()
    if current.char.name == me then return false end
    return option.char.name == me or Outranks(option.char, current.char)
end

-- Crafting chains: a fish can become an oil, and the oil a potion. Each step is checked, so the
-- advice can be "sell the oil" when the potion isn't worth the extra ingredients.
local MAX_STEPS = 3

local BestValue -- defined below; the two call each other

-- One recipe that uses inputID. Its result is valued at its own best use (sell it, or craft it
-- further). Money per craft is before any Iron Oven, which is added for the whole batch later.
local function EvaluateRecipe(self, ctx, details, char, inputID, depth, visiting)
    local need
    for _, r in ipairs(details.reagents) do
        if r.id == inputID then need = r.count end
    end
    if not need then return nil end
    local sell, sellSource = self:GetSellPrice(details.output)
    local outputValue, nextPlan, nextOptions = BestValue(self, ctx, details.output, depth + 1, visiting)
    if not outputValue or outputValue <= 0 then
        return { missingPrice = "the " .. (C.GetItemInfo(details.output) or "result") }
    end
    local made = details.made
    local chefRank, detected = 0, true
    if char.profession == "cooking" then
        chefRank, detected = self:GetMasterChefRank(char.name)
        made = made * (1 + MASTER_CHEF_PER_RANK * chefRank)
    end
    local otherCost, others = 0, {}
    for _, r in ipairs(details.reagents) do
        if r.id ~= inputID then
            local each, source = self:GetBuyPrice(r.id)
            if not each then return { missingPrice = C.GetItemInfo(r.id) or "a reagent" } end
            otherCost = otherCost + each * r.count
            others[#others + 1] = { id = r.id, count = r.count, each = each, source = source }
        end
    end
    local speed = char.profession == "cooking" and self:GetCookSpeedBonus(char.name, char.key) or 0
    return {
        details = details, char = char, need = need, made = made, sellEach = sell or 0, sellSource = sellSource,
        otherCost = otherCost, others = others, chefRank = chefRank, chefDetected = detected, speed = speed,
        castTime = details.castTime * (1 - speed) + CAST_OVERHEAD,
        nextStep = nextPlan,                              -- what to make from the result, or nil to sell it
        nextOptions = nextOptions,                        -- everything the result could be made into
        perCraft = outputValue * made - otherCost,        -- following the best plan from here on
        perCraftIfSold = (sell or 0) * made - otherCost,  -- selling the result instead
    }
end

-- The most one of this item is worth: sell it, or craft it into something worth more (up to
-- MAX_STEPS crafts). An oil used in several potions is valued at the best of them.
-- Returns the value, the plan (nil = sell it) and every option that was priced (best first).
-- Later steps skip oven dishes: an oven's cost is worked out for the whole batch of the first step.
BestValue = function(self, ctx, itemID, depth, visiting)
    local key = itemID .. ":" .. depth
    local cached = ctx.values[key]
    if cached then return cached.value, cached.plan, cached.options end
    local value, plan, options = self:GetSellPrice(itemID) or 0, nil, {}
    if depth < MAX_STEPS and ctx.uses[itemID] and not visiting[itemID] then
        visiting[itemID] = true
        for _, use in ipairs(ctx.uses[itemID]) do
            if not use.details.oven then
                local option = EvaluateRecipe(self, ctx, use.details, use.char, itemID, depth, visiting)
                if option and not option.missingPrice then
                    options[#options + 1] = option
                    local optionValue = option.perCraft / option.need
                    if (plan and Beats(option, optionValue, plan, value)) or (not plan and optionValue > value) then
                        value, plan = optionValue, option
                    end
                end
            end
        end
        visiting[itemID] = nil
        table.sort(options, function(a, b) return a.perCraft / a.need > b.perCraft / b.need end)
    end
    ctx.values[key] = { value = value, plan = plan, options = options }
    return value, plan, options
end

-- Money per input item if you follow this plan for `steps` crafts and then sell
function BB.ValueIfStoppedAt(option, steps)
    if steps <= 1 or not option.nextStep then return option.perCraftIfSold / option.need end
    local resultValue = BB.ValueIfStoppedAt(option.nextStep, steps - 1)
    return (resultValue * option.made - option.otherCost) / option.need
end

-- The third choice besides selling and cooking now: bank the fish until there are enough to pay
-- for an Iron Oven. Judged for one dish on its own oven, against the best you can do without one.
-- Returns the best such plan for a row, or nil if even a full oven wouldn't pay:
-- { option, each (oven cost), breakFish (fewest that pay), fullFish (one oven's worth),
--   gain (for a full oven), held (on all your characters) }
local function BankForOven(self, row, known)
    local best = row.best
    local alt = math.max(row.rawEach or 0, row.noOven and row.noOven.perFish or 0)
    local plan
    for _, option in ipairs(row.options or {}) do
        local each = option.details.oven and self:GetOvenCost(option.char.name, known)
        if each then
            local perOven = math.max(1, math.floor(OVEN_LIFETIME / option.castTime))
            local perCraft = option.perCraft - alt * option.need -- gained on each cook, before the oven
            local breakEven = perCraft > 0 and math.floor(each / perCraft) + 1
            if breakEven and breakEven <= perOven then
                local gain = math.floor(perCraft * perOven - each)
                local perFish = gain / (perOven * option.need)
                if not plan or perFish > plan.perFish then
                    plan = { option = option, each = each, perFish = perFish, gain = gain,
                        breakFish = breakEven * option.need, fullFish = perOven * option.need }
                end
            end
        end
    end
    if not plan then return nil end
    -- Already cooking a full oven's worth: nothing to wait for
    if best and best.details.oven and row.count >= plan.fullFish then return nil end
    local held = 0
    for _, h in ipairs(self:GetHoldings(row.itemID)) do held = held + h.total end
    plan.held = math.max(held, row.count)
    return plan
end

-- Who to give a material to. If the character you're playing has one of its trades, keep it;
-- otherwise the highest level alt with one. Sets row.note, and row.mailName when it should be mailed.
local function AdviseMat(row)
    row.mat = true
    local me = BB.MyCharName()
    local characters = DataStore:GetCharacters()
    local mine, alts = {}, {}
    for _, kind in ipairs(MAT_USERS[row.itemID]) do
        local prof = MAT_PROFESSIONS[kind]
        local profName = C.GetSpellName(prof.spell) or prof.name
        local best
        for charName, charKey in pairs(characters) do
            local hasIt, skill = ProfessionSkill(charKey, profName)
            if hasIt then
                local char = { name = charName, profName = profName, skill = skill, level = CharacterLevel(charKey) }
                if charName == me then
                    mine[#mine + 1] = profName
                elseif not best or Outranks(char, best) then
                    best = char
                end
            end
        end
        if best then alts[#alts + 1] = best end
    end
    table.sort(alts, Outranks)
    if #mine > 0 then
        row.note = "Keep for your " .. table.concat(mine, " or ") .. ", or sell it now"
    elseif #alts > 0 then
        row.mailName = alts[1].name
        local who = {}
        for _, char in ipairs(alts) do
            who[#who + 1] = char.name .. " (" .. char.profName .. (char.level and (", level " .. char.level) or "") .. ")"
        end
        row.note = "For " .. table.concat(who, " or ") .. ", or sell it now"
    else
        row.note = "Sell it now: none of your characters has a trade that uses it"
    end
end

-- Which tab of the Profit page a row belongs on: what it says to do, or else what the item is for
local function GroupOf(row)
    local kind
    if row.best and (row.learn or row.verdict == "cook") then
        kind = row.best.char.profession
    elseif row.bank then
        kind = "cooking"
    elseif row.usedBy then
        kind = row.usedBy.cooking and "cooking" or row.usedBy.alchemy and "alchemy"
    end
    return (kind == "cooking" or kind == "alchemy") and kind or "other"
end

-- Returns a list of rows, best first:
-- { itemID, count, rawEach, rawSource, best = option or nil, gain, verdict, note }
-- Which recipes use each item (any item, so an oil's recipes are found too). Unlearned recipes are
-- added for the character with the most skill in that profession, marked as not learned.
local function BuildUses(self, known, unlearned)
    local uses = {}
    local function Add(recipeID, chars)
        local details = self:GetRecipeDetails(recipeID)
        if not details then return end
        for _, r in ipairs(details.reagents) do
            uses[r.id] = uses[r.id] or {}
            for _, char in ipairs(chars) do table.insert(uses[r.id], { details = details, char = char }) end
        end
    end
    for recipeID, who in pairs(known) do Add(recipeID, who) end
    for recipeID, who in pairs(unlearned or {}) do
        -- The learner: only characters whose level and skill let them learn it now; the highest
        -- level of them, then the most skilled. Nobody can: the recipe isn't suggested at all.
        local need = BB.GetRecipeLearnSkill(recipeID)
        local best, able = nil, {}
        for _, char in ipairs(who) do
            if BB.CanLearnNow(char, need) then
                able[#able + 1] = char
                if not best or Outranks(char, best) then
                    best = char
                end
            end
        end
        if best then
            local learner = { unlearned = true, learners = able, needSkill = need,
                learnInfo = BB.GetRecipeLearnInfo(recipeID),
                needLevel = need and LevelForSkill(need), locked = false }
            for k, v in pairs(best) do learner[k] = v end
            Add(recipeID, { learner })
        end
    end
    return uses
end

local function HasLockedStep(option)
    while option do
        if option.char.locked then return true end
        option = option.nextStep
    end
    return false
end

local function HasUnlearnedStep(option)
    while option do
        if option.char.unlearned then return true end
        option = option.nextStep
    end
    return false
end

-- Recipes nobody has learned that would beat what you'd do with a fish now. The oven (if the
-- first step needs one) is costed for this batch on its own.
local function FindMissedRecipes(self, known, unlearned, fishCounts, rows)
    local missed = {}
    if not next(unlearned) then return missed end
    local ctx = { uses = BuildUses(self, known, unlearned), values = {} }
    local current = {}
    for _, row in ipairs(rows) do current[row.itemID] = row end
    for itemID, count in pairs(fishCounts) do
        local rawEach, rawSource, rawProvider = self:GetSellPrice(itemID)
        rawEach = rawEach or 0
        local row = current[itemID]
        local nowTotal = rawEach * count + math.max(row and row.gain or 0, 0)
        for _, use in ipairs(ctx.uses[itemID] or {}) do
            local option = EvaluateRecipe(self, ctx, use.details, use.char, itemID, 0, { [itemID] = true })
            if option and not option.missingPrice and HasUnlearnedStep(option) and count >= option.need then
                option.crafts = math.floor(count / option.need)
                local ovenTotal, ok = 0, true
                if option.details.oven then
                    local each, how = self:GetOvenCost(option.char.name, known)
                    local ovens = math.max(1, math.ceil(option.crafts * option.castTime / OVEN_LIFETIME))
                    option.oven = { each = each, how = how, ovens = ovens,
                        share = each and (each * ovens / option.crafts) or nil }
                    ok = each ~= nil
                    ovenTotal = (each or 0) * ovens
                end
                local used = option.crafts * option.need
                local total = option.perCraft / option.need * used - ovenTotal + rawEach * (count - used)
                if ok and total > nowTotal then
                    missed[#missed + 1] = {
                        itemID = itemID, count = count, rawEach = rawEach, rawSource = rawSource,
                        rawProvider = rawProvider, best = option, learn = true, verdict = "learn",
                        locked = HasLockedStep(option), -- needs a character to level up first
                        gain = math.floor(total - rawEach * count), learnGain = math.floor(total - nowTotal),
                    }
                end
            end
        end
    end
    -- Ones that can be learned now first; those waiting on a character's level last
    table.sort(missed, function(a, b)
        if a.locked ~= b.locked then return not a.locked end
        return a.learnGain > b.learnGain
    end)
    return missed
end

function BB:GetProfitAdvice()
    local rows = {}
    if not self:HasDataStore() then return rows, "needs Altoholic" end
    local known, unlearned = self:GetKnownRecipes()
    local fishCounts = FishInBags()

    local ctx = { uses = BuildUses(self, known), values = {} }

    for itemID, count in pairs(fishCounts) do
        if ctx.uses[itemID] then
            local rawEach, rawSource, rawProvider = self:GetSellPrice(itemID)
            local row = { itemID = itemID, count = count, rawEach = rawEach, rawSource = rawSource,
                rawProvider = rawProvider, usedBy = {} }
            for _, use in ipairs(ctx.uses[itemID]) do
                row.usedBy[use.char.profession] = true
                local option = EvaluateRecipe(self, ctx, use.details, use.char, itemID, 0, { [itemID] = true })
                if option and option.missingPrice then
                    row.note = row.note or ("No price for " .. option.missingPrice .. " yet: visit a vendor " ..
                        "that sells it, or scan the auction house with Auctionator.")
                elseif option and math.floor(count / option.need) > 0 then
                    option.crafts = math.floor(count / option.need)
                    option.perFish = option.perCraft / option.need
                    row.options = row.options or {}
                    table.insert(row.options, option)
                    if Beats(option, option.perFish, row.best, row.best and row.best.perFish) then row.best = option end
                    if not option.details.oven and Beats(option, option.perFish, row.noOven, row.noOven and row.noOven.perFish) then
                        row.noOven = option -- fallback if an oven turns out not to be worth it
                    end
                end
            end
            rows[#rows + 1] = row
        elseif PEARLS[itemID] or self:IsFish(itemID) then
            -- A pearl or fish nobody you play has a recipe for still gets an answer: sell it
            local rawEach, rawSource, rawProvider = self:GetSellPrice(itemID)
            rows[#rows + 1] = { itemID = itemID, count = count, rawEach = rawEach, rawSource = rawSource,
                rawProvider = rawProvider, note = "Sell as is: none of your characters knows a recipe for it" }
            if MAT_USERS[itemID] then AdviseMat(rows[#rows]) end
        end
    end

    -- Ovens: spread over every oven dish a character would cook, a new oven for each 15 minutes
    -- of cooking. Dropping a dish that's no longer worth it changes the others' share, so settle it
    -- in a few passes.
    local ovenCosts = {}
    for _ = 1, 3 do
        local perChar = {}
        for _, row in ipairs(rows) do
            local best = row.best
            if best and best.details.oven and not row.ovenDropped then
                local c = perChar[best.char.name] or { crafts = 0, seconds = 0 }
                c.crafts = c.crafts + best.crafts
                c.seconds = c.seconds + best.crafts * best.castTime
                perChar[best.char.name] = c
            end
        end
        for charName, c in pairs(perChar) do
            local each, how = self:GetOvenCost(charName, known)
            c.ovens = math.max(1, math.ceil(c.seconds / OVEN_LIFETIME))
            c.each, c.how = each, how
            c.share = each and (each * c.ovens / c.crafts) or nil
            ovenCosts[charName] = c
        end
        local changed = false
        for _, row in ipairs(rows) do
            local best = row.best
            if best and best.details.oven and not row.ovenDropped then
                local c = ovenCosts[best.char.name]
                best.oven = c
                local perFish = c.share and (best.perCraft - c.share) / best.need
                if not perFish or perFish <= (row.rawEach or 0) then row.ovenDropped, changed = true, true end
            end
        end
        if not changed then break end
    end

    for _, row in ipairs(rows) do
        local rawTotal = (row.rawEach or 0) * row.count
        if row.best and row.best.details.oven and row.ovenDropped then
            local c = ovenCosts[row.best.char.name]
            row.note = (c and not c.each) and ("Iron Oven: " .. c.how) or "not worth an Iron Oven"
            row.best = row.noOven -- the best recipe without an oven, if there is one
        end
        local best = row.best
        if best then
            local ovenShare = best.oven and best.oven.share or 0
            local perFish = (best.perCraft - ovenShare) / best.need
            local cookedTotal = perFish * best.crafts * best.need + (row.rawEach or 0) * (row.count - best.crafts * best.need)
            row.gain = math.floor(cookedTotal - rawTotal)
            row.verdict = row.gain > 0 and "cook" or "sell"
        else
            row.verdict = "sell"
        end
        row.bank = BankForOven(self, row, known)
    end
    table.sort(rows, function(a, b) return (a.gain or -1e12) > (b.gain or -1e12) end)

    -- Then recipes you're missing out on
    for _, row in ipairs(FindMissedRecipes(self, known, unlearned, fishCounts, rows)) do rows[#rows + 1] = row end
    for _, row in ipairs(rows) do row.group = GroupOf(row) end
    return rows
end

---------------------------------------------------------------------------
-- What your characters already have (Altoholic: bags, bank and mailbox, as of each one's last login)
---------------------------------------------------------------------------
-- { { name, bags, bank, mail, total }, ... } for every character holding some, most first
function BB:GetHoldings(itemID)
    local list = {}
    if not (itemID and self:HasDataStore()) then return list end
    for charName, charKey in pairs(DataStore:GetCharacters()) do
        local bags, bank, mail = 0, 0, 0
        if DataStore.GetContainerItemCount then
            local ok, b, k, r = pcall(DataStore.GetContainerItemCount, DataStore, charKey, itemID)
            if ok then bags, bank = (b or 0) + (r or 0), k or 0 end
        end
        if DataStore.GetMailItemCount then
            local ok, m = pcall(DataStore.GetMailItemCount, DataStore, charKey, itemID)
            if ok then mail = m or 0 end
        end
        local total = bags + bank + mail
        if total > 0 then
            list[#list + 1] = { name = charName, bags = bags, bank = bank, mail = mail, total = total }
        end
    end
    table.sort(list, function(a, b) return a.total > b.total end)
    return list
end

-- "Bob 10 (4 in mail), Ann 3"
function BB.DescribeHoldings(list)
    local parts = {}
    for _, h in ipairs(list) do
        local where = {}
        if h.bank > 0 then where[#where + 1] = h.bank .. " in bank" end
        if h.mail > 0 then where[#where + 1] = h.mail .. " in mail" end
        parts[#parts + 1] = h.name .. " " .. h.total .. (#where > 0 and (" (" .. table.concat(where, ", ") .. ")") or "")
    end
    return table.concat(parts, ", ")
end

---------------------------------------------------------------------------
-- Mailing: put the fish (or a step's result) in a mail to the character who crafts it next.
-- Like TSM and Postal: pick each stack up and drop it on the next free attachment slot.
-- Needs the mailbox open; you press Send yourself.
---------------------------------------------------------------------------
function BB:AttachToMail(recipient, itemID, wanted)
    if not (MailFrame and MailFrame:IsShown() and ClickSendMailItemButton) then
        print("|cFFFF8080Bobber Buddy:|r open a mailbox first, then click the row again.")
        return
    end
    if InCombatLockdown() then return end
    -- The Send Mail tab
    if MailFrameTab_OnClick and not (SendMailFrame and SendMailFrame:IsShown()) then MailFrameTab_OnClick(nil, 2) end
    recipient = BB.MailName(recipient)
    if SendMailNameEditBox then SendMailNameEditBox:SetText(recipient) end
    if SendMailSubjectEditBox and SendMailSubjectEditBox:GetText() == "" then
        SendMailSubjectEditBox:SetText(C.GetItemInfo(itemID) or "Fish")
    end
    if CursorHasItem and CursorHasItem() then ClearCursor() end

    local maxAttach = ATTACHMENTS_MAX_SEND or 12
    local used = 0
    for i = 1, maxAttach do
        if GetSendMailItem and GetSendMailItem(i) then used = used + 1 end
    end
    local attached, stacks = 0, 0
    for bag = 0, LAST_BAG do
        for slot = 1, C.GetContainerNumSlots(bag) or 0 do
            if attached >= wanted or used + stacks >= maxAttach then break end
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and not info.isLocked and not info.isBound then
                local Pickup = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem
                Pickup(bag, slot)
                ClickSendMailItemButton()
                if CursorHasItem and CursorHasItem() then ClearCursor() end
                attached, stacks = attached + (info.stackCount or 1), stacks + 1
            end
        end
    end
    local name = C.GetItemInfo(itemID) or "item"
    if attached == 0 then
        print("|cFFFF8080Bobber Buddy:|r no " .. name .. " in your bags that can be mailed.")
    else
        print(string.format("|cFF80FF80Bobber Buddy:|r %d %s attached for %s%s - press Send.", attached, name, recipient,
            attached < wanted and string.format(" (%d wanted; out of attachment slots or stacks)", wanted) or ""))
    end
end

---------------------------------------------------------------------------
-- /bb profit: what was detected, for checking it in game
---------------------------------------------------------------------------
function BB:PrintProfitStatus()
    print("|cFF80FF80Bobber Buddy profit:|r")
    if not self:HasDataStore() then
        print("  Altoholic (DataStore) isn't loaded, so recipes can't be found.")
        return
    end
    local rank, detected = self:GetMasterChefRank(BB.MyCharName())
    print("  Master Chef: rank " .. rank .. (detected and " (detected)" or
        " (from options - open the Legacy panel once so it can be detected)"))
    local known, unlearned, unscanned = self:GetKnownRecipes()
    local perChar, ovenRecipes, unlearnedCount = {}, 0, 0
    for _ in pairs(unlearned) do unlearnedCount = unlearnedCount + 1 end
    for recipeID, who in pairs(known) do
        local details = self:GetRecipeDetails(recipeID)
        if details and details.oven then ovenRecipes = ovenRecipes + 1 end
        for _, char in ipairs(who) do perChar[char.name] = (perChar[char.name] or 0) + 1 end
    end
    local names = ProfessionNames()
    for charName, n in pairs(perChar) do
        local charKey = DataStore:GetCharacters()[charName]
        local skills = {}
        for _, profName in pairs(names) do
            local hasIt, skill, maxSkill = ProfessionSkill(charKey, profName)
            if hasIt then
                skills[#skills + 1] = profName .. (skill and (" " .. skill .. "/" .. (maxSkill or "?")) or "")
            end
        end
        local speed = self:GetCookSpeedBonus(charName, charKey)
        local ovenEach, how = self:GetOvenCost(charName, known)
        print(string.format("  %s: %s; %d recipes; cooks %d%% faster; oven %s (%s)", charName,
            #skills > 0 and table.concat(skills, ", ") or "skill unknown", n, speed * 100,
            ovenEach and BB.FormatMoney(ovenEach) or "?", how))
    end
    print("  Recipes are as of each character's last visit to their profession window; skill as of their last login.")
    print("  Recipes that need an Iron Oven: " .. ovenRecipes)
    print("  Recipes seen but not learned by anyone: " .. unlearnedCount)
    if #unscanned > 0 then
        print("  No recipes saved yet for: " .. table.concat(unscanned, ", ") ..
            ". Log in and open that profession window once.")
    end
    print("  Auction prices: " .. self:GetPriceSourceText())
end
