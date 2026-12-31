--[[
    BobberBuddy - Stack sizes of the fish and cooking ingredients the Flip tab plans with.
    The Iron Oven planner counts bag and bank slots from these. The game's own figure wins when it has
    loaded the item; this table covers the moments it hasn't, and anything not listed is taken as 20.
    Type /bb stacks in game to list the ingredients that are missing here or that differ from the game.
    Add a line:  [itemID] = stack size,  -- name
]]

BobberBuddy = BobberBuddy or {}
BobberBuddy.STACK_SIZES = {
    -- Fish. 20 is the usual, and assumed for any not yet checked in game.
    [6291] = 20,  -- Raw Brilliant Smallfish
    [6303] = 20,  -- Raw Slitherskin Mackerel
    [6289] = 20,  -- Raw Longjaw Mud Snapper
    [6317] = 20,  -- Raw Loch Frenzy
    [6361] = 20,  -- Raw Rainbow Fin Albacore
    [6308] = 20,  -- Raw Bristle Whisker Catfish
    [6362] = 20,  -- Raw Rockscale Cod
    [21071] = 20, -- Raw Sagefish
    [21153] = 20, -- Raw Greater Sagefish
    [8365] = 20,  -- Raw Mithril Head Trout
    [4603] = 20,  -- Raw Spotted Yellowtail
    [6358] = 20,  -- Oily Blackmouth
    [6359] = 20,  -- Firefin Snapper
    [6522] = 20,  -- Deviate Fish
    [12238] = 20, -- Darkshore Grouper
    [8959] = 20,  -- Raw Spinefin Halibut
    [13754] = 20, -- Raw Glossy Mightfish
    [13755] = 20, -- Winter Squid
    [13756] = 20, -- Raw Summer Bass
    [13758] = 20, -- Raw Redgill
    [13759] = 20, -- Raw Nightfin Snapper
    [13760] = 20, -- Raw Sunscale Salmon
    [13888] = 20, -- Darkclaw Lobster
    [13889] = 20, -- Raw Whitescale Salmon
    [13893] = 20, -- Large Raw Mightfish
    [5503] = 20,  -- Clam Meat
    [5504] = 20,  -- Tangy Clam Meat
    [7974] = 20,  -- Zesty Clam Meat
    [13422] = 20, -- Stonescale Eel
    [273295] = 20, -- Seasonal Fish Steaks
    [2678] = 20, -- Mild Spices
    [2692] = 20, -- Hot Spices
    [3713] = 20, -- Soothing Spices
    [159] = 20,  -- Refreshing Spring Water

    -- Dishes and drink the plans make or use (the game says 20 for each)
    [1179] = 20,   -- Ice Cold Milk
    [13927] = 20,  -- Cooked Glossy Mightfish
    [13930] = 20,  -- Filet of Redgill
    [13931] = 20,  -- Nightfin Soup
    [13934] = 20,  -- Mightfish Steak
    [16766] = 20,  -- Undermine Clam Chowder
    [21072] = 20,  -- Smoked Sagefish
    [21217] = 20,  -- Sagefish Delight
    [250081] = 20, -- Clam Linguine
    [4594] = 20,   -- Rockscale Cod
    [5095] = 20,   -- Rainbow Fin Albacore
    [5526] = 20,   -- Clam Chowder
    [5527] = 20,   -- Goblin Deviled Clams
    [6316] = 20,   -- Loch Frenzy Delight
    [6657] = 20,   -- Savory Deviate Delight
    [8364] = 20,   -- Mithril Head Trout
    [787] = 20,    -- Slitherskin Mackerel
    [2683] = 20,   -- Crab Cake
    [4592] = 20,   -- Longjaw Mud Snapper
    [4593] = 20,   -- Bristle Whisker Catfish
    [5525] = 20,   -- Boiled Clams
    [6038] = 20,   -- Giant Clam Scorcho
    [6290] = 20,   -- Brilliant Smallfish
    [8957] = 20,   -- Spinefin Halibut
    [13546] = 20,  -- Bloodbelly Fish
    [13928] = 20,  -- Grilled Squid
    [13932] = 20,  -- Poached Sunscale Salmon
    [13935] = 20,  -- Baked Salmon
    [16971] = 20,  -- Clamlette Surprise
    [274971] = 20, -- Briny Seafood Stew
    [286152] = 20, -- Plated Armorfish
}
