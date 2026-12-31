# Changelog

## Unreleased

### Interface
- Casting now hides the interface, keeping the minimap, buffs, debuffs and Bobber Buddy's own windows, pop-up and minimap button. It comes back 10 seconds after you stop fishing, when combat starts when you unequip the pole, or when you open your bags, the game menu or the map. **While fishing, hide** in the settings chooses what stays, or turns it off.
- The loot window is hidden too when boxes open by themselves and auto loot is on. It appears if it stays open (full bags, something to confirm).
- **Bag space warning** near the top of the screen while fishing, at 3 free slots by default (**Warn at free bag slots**). It and the tracker's free slot count are caution yellow from 3 slots and red at 1.

### Fishing tab
- "Max skill reached" is gone from the tracker. A new line shows the lures in your bags and your empty bag slots (orange when low, red at none).
- **Catch pop-up**: a card beside the tracker window shows what you just fished up, and what came out of a box you opened (and coins): the item's icon and quality colour, what it's worth or "First catch!", and how many. It fades in over a quarter of a second, stays up for 6 seconds and fades out over half a second, and the mouse goes through it. **Show catch pop-up** in the settings puts it on the right (default) or left of the tracker, or turns it off.

### Eating
- The fishing key stops waiting as soon as the food's fishing buff appears, so the next press puts on a lure or casts. This now also works for food you ate yourself and after `/reload`, not only food the key ate.

### Opening boxes
- `/bb open` shows why clams and boxes are or aren't opening by themselves: the option, the client version, what's blocking it (loot window, casting, eating, free bag slots) and each openable item in your bags.
- If the game quietly ignores auto-open (no loot window after 3 tries), Bobber Buddy says so once, instead of doing nothing. The fishing key and the "Open a box" key still open them.
- A loot window that closed without the game saying so no longer stops auto-open for the rest of the session.

### Profit tab
- The tab is split into **Cooking**, **Alchemy** and **Other** lists.
- **Pearls** in your bags show which alt to mail them to (the highest level Tailor, Leatherworker or Blacksmith, unless you are one) and what they would sell for now.
- Each row shows how what you'd sell actually sells (TradeSkillMaster's region sales), when TSM is installed. It doesn't change the ranking.
- **Bank for Iron Oven** is a third choice for fish with an oven dish, beside selling and cooking now: how many it takes to pay for an oven, how many your characters already hold, and what a full oven would earn.
- **Cut button**: when the tab says to cut a fish, a button beside the window uses the Chef's Knife on it, one click per fish. If the knife isn't in your bags it says so.
- Lists every fish in your bags, including the reagent bag: not just ones this character caught, and fish with no known recipe show as "Sell raw".
- **Fishing Rack** and **Fishing Hut** are options for Raw Mithril Head Trout and Seasonal Fish Steaks, for characters who know how to build them (log in on each once).
- **Chef's Knife**: cutting Raw Winter Squid or Raw Summer Bass into Seasonal Fish Steaks is an option, for characters who are level 35 with Fishing 275. Each fish makes 1 steak.
- Stonescale Eel, Lightning Eel, Whimsyfin and Raw Plated Armorfish are on the built-in fish list, as are Seasonal Fish Steaks. Stack sizes added for them and more fish dishes.
- When several alts can make the same thing for the same money, the mail goes to the highest level one.
- Recipes nobody knows are only suggested when a character can learn them now: their level allows the skill (150 at 10, 225 at 20, 300 at 35) and, when Altoholic knows their skill, they already have it. No more "mail to" an alt for a recipe they can't learn yet.

### Flip tab
- Plans never rely on selling or mailing to make room. Fire flips are capped at the cooks that fit your empty bag slots (ingredients plus dishes as they pile up). Iron Oven plans try several cook orders to need the fewest phases and bank trips, count about 10 seconds of oven time per bank trip, and if it won't all fit the bags and the 15 minutes the least profitable cooks are cut until it does.
- Iron Oven room is worked out cook by cook: each cook takes its recipe's ingredients and gives its dishes (Master Chef at the high end: average plus two standard deviations), so open slots can fall to zero briefly but a dish always has somewhere to land. No fixed spare slot any more.
- Bank trip time is an option (10 to 60 seconds in 5 second steps, default 10).
- Bank moves for Bags + bank plans, on their own row: **Lock plan / Unlock** keeps the plan as it is; then at the bank **Set up cook** (after buying: phase 1's ingredients in the bags, later phases' in the bank) and **Bank swap N > N+1** (after cooking a phase: dishes into the bank, the next ingredients out; ingredients first when the bank is too full). It moves a stack at a time the way Baganator's transfers do, with Forever's character bank tabs and the reagent bag. Untested in game.
- The reagent bag counts: fish and cooking ingredients that the game flags as crafting reagents can use its slots (dishes can't), in the Iron Oven room, the Fire flip limit, the bank swap and the Fishing tab's free slots. `/bb stacks` lists any item that isn't flagged.
- Iron Oven plans balance greed with selling: with less than 100% "Oven plan: profit kept" (default 90%), it caps each dish at what sells in a number of days (TradeSkillMaster's region figures) and uses the fewest days that keep that share of the greedy profit, so the dishes sell at about the same time before the next cycle.
- Iron Oven rows show actual profit (dishes sold less fish bought, vendor ingredients and the oven; fish from your bags count as free), not profit over the fire alternative. Beating the fire alternatives now only decides what's cooked and what goes in the "Not in the plan" group; the header just says whether it's worth an oven.
- Once a plan is locked and Auctionator is installed, an **AH list** button builds an Auctionator shopping list ("Bobber Buddy Oven") of the fish still to buy: each with its quantity (less what you already hold) and the most the plan pays for one, ready to search in Auctionator's Shopping tab.
- The Iron Oven planner tops cooks up to whole stacks: after the greedy pass, where a few more cooks of a recipe that pays would round a bought fish up to a full stack (and still fit the time, the room and the sell-through caps), it takes them, so fewer bag slots are wasted on partial stacks. The plan lists any partial stack left.
- Stack polish also works the other way: a very small partial stack of a bought fish (a quarter of a stack or less) can be cut by taking cooks off the recipe that uses it, which can free a slot or oven time for another recipe's full stack or even out how fast the dishes sell. Each such change is planned out in full and kept if it earns more, or about as much (97%) with fewer partial stacks or a more even sell-through.
- With a plan locked, a line shows how stocked you are: slots the plan's ingredients fill against the slots it needs. If the open slots run out first it says so, so you know to free room and rescan.
- Stack sizes for the fish and cooking ingredients live in `StackData.lua` (the game's own figure wins once loaded). `/bb stacks` lists any ingredient the recipes use that the table lacks or has wrong.
- Spinefin Halibut is left out of the Flip tab: its recipe is missing on WoW Forever, so the only flip was buying the cooked fish from NPCs and relisting it, which should sell slowly. Remove it from `EXCLUDED_FLIPS` in `Flip.lua` once the recipe is patched in.
- A third tab, **Flip**: cooking flips with fish, in two modes.
- **Fire**: recipes that need no oven, the best flip first. Each shows what one cook earns buying the fish and other ingredients (auction house, or a vendor when cheaper) and selling the dish after the 5% cut, the most a fish can cost before a cook stops paying, and how many fish are listed under that. Then recipes a character can learn now that would pay, then recipes missing a price.
- **Iron Oven**: for each cook, a plan for one oven's 15 minutes. It uses the fish already in their bags first, each counted at what it would earn without an oven (sold raw or cooked on a fire), then buys from what's listed, always the cook that earns most per second over that. The oven row says how much of the 15 minutes is filled, what to take from bags and what to buy, and whether it's worth an oven: after the oven and vendor ingredients it must beat selling or fire-cooking those fish, and beat fire flips in the cooking time spent on bought fish. Fish that haven't been checked aren't bought.
- **Check quantities**: at the auction house, searches every fish, ingredient and dish for how many are listed at each price. Searching an item yourself (or with another addon) updates it too. Your own auctions are left out.
- Iron Oven: recipes that don't beat selling the fish or cooking them on a fire are one row ("Not in the plan") listing their names, instead of a row each.
- **Sell-through**: when TradeSkillMaster is installed, rows show how many of the dish sell a day (region-wide), the share of listings that sell, and roughly how long the cooks planned would take to sell (flagged when over two weeks). The Iron Oven row names the slowest dish. Without TradeSkillMaster nothing is shown.
- Fire: recipes are sorted by what they earn per second of cooking (shown as gold a minute), not by profit a cook, and each shows the sell-through line (a day count when the quantities are known).
- Fire: a button at the top shows or hides the recipes a character could learn now.
- Iron Oven: recipes with no price yet are one row too, not one each.
- **Auction prices from: Latest** takes the newest price for each item from whichever of Auction Sage, Auctionator, TradeSkillMaster and the built-in scanner you have (TradeSkillMaster can't say how old its prices are, so it counts as oldest).
- Whichever price source is chosen, an item it has no price for (Auction Sage before its first scan, say) now uses the next source that has one, instead of showing no price.
- Iron Oven plans are laid out under headers: Buy at the auction house, Buy from the cooking vendor, In your bags at the start, In your bank at the start (Bags + bank only, with a Ratchet in the Barrens reminder), then the cook in phases. One bag slot is kept empty for the dishes (the plan is packed for the worst case: dishes at their high end from Master Chef luck, landing while ingredients still hold their slots), each phase says how many bag slots it ends with open, and between phases the bank swap is listed step by step (a full bank is emptied first: take ingredients out to make room, then put dishes in, and repeat).
- **Room** (Iron Oven): holds a plan to the space a cook has to carry it. **Bags only** counts their empty bag slots; **Bags + bank** adds the bank's empty slots (for camping next to a bank and swapping) and counts fish already in the bank. Fish and ingredients (spices, water, flour) all count, stacks already held count as room for more of the same, and a plan says how many slots it needs and whether more cooks wouldn't fit. Click the button under the tabs to switch; **No limit** is the old behaviour.
- Counts Master Chef's extra dishes and Cookie's Stirring Rod for whoever cooks.
- A fish is any of the classic raw fish (and clam meat), plus anything any of your characters has fished up.

## 1.2.0 — 2026-12-26

### Auction prices
- **Auction Sage** works as a price source: choose it under **Auction prices from** in the settings. Automatic uses it first when it's installed, then Auctionator, then TradeSkillMaster.

## 1.1.1 — 2026-12-13


### Profit tab
- The tracker now has two tabs: **Fishing** (as before) and **Profit**. Profit lists the fish in your bags that you or your alts can cook or craft (Cooking and Alchemy), and says whether to sell them raw on the auction house or cook them first, and by whom. Hover a fish for the sums.
- Needs Altoholic (its DataStore modules) for your characters' recipes. Open each character's Cooking and Alchemy window once so Altoholic records them. Prices come from your chosen price source, after the auction house cut.
- Counts other ingredients, the Legacy **Master Chef** perk (10% chance per rank of an extra result, read from the game, or set in options), and Cookie's Stirring Rod (25% faster cooking, for classes that can use wands).
- Dishes that need an **Iron Oven** carry its cost: the oven's materials if the cook knows the Iron Oven recipe, otherwise the oven's auction price. An oven lasts 15 minutes and only one can be placed per hour, so cooking time decides how many ovens a batch needs.
- Crafting chains are followed up to three steps: a fish that becomes an oil, which goes into a potion. Each result is valued at its best use (sell it, or make it into something worth more), and an oil used in several potions is valued at the best of them. The tooltip shows every step, what you'd get selling after each step, and the other things each step could make.
- Vendor ingredients (water, spices, flour, vials) are priced at the cheaper of the vendor and the auction house. Bobber Buddy remembers vendor prices when you visit one, as well as using Auctionator's.
- A character's recipe only counts if it's learned and they still have the profession (a dropped profession can leave an old recipe list in Altoholic). The tooltip shows each cook's skill and the recipe's skill-up colour.
- Recipes your characters have seen but nobody has learned are listed after the known ones when they'd earn more than your best option now. Their tooltip shows the recipe and where to get it. A recipe needing more skill than any of your characters' levels allow (150 at level 10, 225 at 20, 300 at 35) is greyed out at the bottom. Learn skills, trainer fees and where to get each recipe (vendor zones, quests, drops, reputation, Merchant's Favor) come from Bobber Buddy's own recipe data, built from WhatsTraining's WoW Forever tables (MIT; see THIRD_PARTY_NOTICES.md) by `tools/build_recipe_data.py`.
- Prices come from whichever source you chose in the settings (Auctionator, TradeSkillMaster or the built-in scanner), as for the gold counters.
- Tailoring and Leatherworking recipes are checked too (Fire Oil goes into a lot of tailoring; Stonescale and Deviate items into leatherworking).
- Each row says who to mail the fish to, and the plan wraps instead of being cut off. At a mailbox, clicking a row fills in that character's name and attaches the fish (or the result of your own step) to a mail; you press Send. Rows also list what your characters already have of each product, in bags, bank and mail (from Altoholic).
- `/bb profit` shows what was found: each character's skill and recipes, Master Chef, cooking speed and oven cost.

### Fishing key
- The key no longer waits for the "Food" aura to finish: as soon as the fishing buff from the food you ate is on, it moves on to the lure and casting (the buff stays if you stand up).
- Eating again right after a meal: if the game's "Well Fed" buff couldn't be read, the key ate again. A buff that shows up after eating now counts even when its Fishing bonus can't be read, and an unreadable buff is read again after 20 seconds instead of being ignored for the whole session. `/bb buffs` shows what the key sees.
- Pressing the fishing key while you're eating or drinking no longer stands you up. This now works for any food or drink, including food you ate yourself, right from the moment you sit down, and when the game hides the buff's details. The key works again as soon as the game confirms the food or drink went on (about your latency), so instant buff drinks don't hold you up.

### Lures
- A new lure goes on before a cast the current one would run out during, instead of only when under 10 seconds were left.
- Fish rarely bite near the end of a cast, so Bobber Buddy learns how late into a cast you usually reel in (from your last 30 catches) and only renews lures and fishing buffs with less than that left. Until you've made 5 catches it uses the whole cast. `/bb lure` shows the current timing.

### Fishing buff food
- Your fishing buff is now read from your actual buffs, so food you ate yourself counts, and after dying or the buff ending early it's renewed straight away.
- The buff is renewed just before a cast it would run out during, using the same learned timing as lures.
- New option, on by default: **Use your best fishing food over a weaker buff**. Untick it to keep any fishing buff until it's about to run out.
- Fixed reading the bonus from food that says "gain 15 Fishing skill for 30 min" (it could take the 30).
- The skill breakdown no longer counts the food you're still eating as a bonus.

### Fish now (race key)
- New key: **Fish now (skip food and lures)**. It casts straight away, stopping any eating or lure in progress, and skips food, lures, fishing clothes and boxes. It still puts your pole on first if it isn't in your hands. With one-key reel in it reels in too. Bind it to a Shift, Ctrl or Alt combination if you like.

### Opening boxes
- New option: **Open boxes with the fishing key**. Before casting, each press opens one clam, crate, chest or bloated fish you fished up.
- New option: **Unlock locked boxes too**. Locked boxes are unlocked with Pick Lock, or the weakest skeleton key or seaforium charge in your bags that's strong enough. A tool that doesn't work on a box isn't tried on it again this session.
- New key: **Open a box you fished up** opens or unlocks one box per press.
- New option (WoW Forever only): **Open boxes by themselves** opens unlocked boxes as soon as they land in your bags. It only does this while you have at least 3 empty bag slots, which you can change with the **Auto-open needs free bag slots** slider (1 to 20).
- Only things in your fishing log are ever opened. Nothing is opened at a vendor, bank, mailbox or trade window, or with full bags. When a box you fished up is opened (by Bobber Buddy or by you), what's inside it replaces the box in your session list, fishing log, value and gold per hour: a clam becomes its clam meat and pearls, a Mithril chest becomes its cloth, leather and BoE items. Contents are filed under the zone where you caught the box, and don't count as extra catches for the skill-up estimate.

## 1.1.0 — 2026-12-13

### Auction prices
- New built-in price scanner: click **Scan prices** at the top of the auction house. You no longer need another addon for auction prices.
- TradeSkillMaster prices work too. Choose between Auctionator, TradeSkillMaster and the built-in scanner in the settings, or leave it on Automatic.
- Session value and gold per hour now take off the auction house's cut (5%, adjustable), and use the vendor price when that's more.
- One scan is shared with Profession Sage and Farming Sage.

### Minimap button
- Its clicks now match Profession Sage and Farming Sage: **left-click** opens the fishing log, **shift-click** the tracker, **right-click** the settings. **Ctrl-click** swaps back to your normal gear.

### Fish tracker and fishing log
- `/fish` shows or hides the tracker.
- New look for both windows: the bronze frame of WoW Forever's own windows (retail keeps its metal one).
- Resize them by dragging the bottom right corner.
- They're see-through until you point at them, then fade back. Set how much and how fast in the settings, or lock them in place.
- The fishing log is tidier: its numbers are in columns, and it has a slim scroll bar and a menu to sort it. It remembers its size and place.
- Settings is now the gear next to the close button.
- The fishing log can show this character, every character on your ruleset (or realm, on retail), or your whole account. Characters you haven't played since this update join the ruleset view once you log in to them.
- In WoW Forever, two characters with the same first name no longer share one log. The first one you log in to keeps what was logged so far.
- Clear is now called Reset, and asks for confirmation first.
- Your logged catches and statistics are unchanged.

## 1.0.5 — 2026-12-12

### Fixes
- Swapping back to normal gear works again after you've changed your gear since your last fishing trip. Each trip now remembers what you're wearing that day, instead of keeping gear saved from an earlier trip.
- Gear you no longer carry (sold, banked or mailed) is skipped when swapping back, instead of blocking the swap.

## 1.0.4 — 2026-11-26

### Fixes
- Fixed a repeated "Auras cannot be accessed when secret" error. The game hides buff details from addons in combat (and some buffs always), and the skill breakdown tried to read them anyway. Fishing buffs gained or lost in combat now show once combat ends.

## 1.0.3 — 2026-11-22

### Fishing skill
- The skill bar shows your effective skill like the character window does: base skill, then your bonus in green (225 (+95) / 300).
- The bonus counts your fishing pole, which the game's own number can leave out.
- Hover the skill bar for a breakdown: your pole, each piece of fishing gear, the lure on your pole (by name) and any fishing buffs, with your total bonus and effective skill.
- The next skill-up estimate counts catches instead of casts, since only catches earn skill, with fishing time shown beside it (~7 catches (~2m)). It shows time only until you've had two skill-ups with the new count.
- The estimate uses your typical skill-up rather than the average, so one long dry spell no longer pushes it way up.

### Tracker
- New gear button: "Fishing Gear" puts on your best pole and any fishing gear in your bags; once the pole is on it becomes "Normal Gear" and swaps you back.
- The Fishing Log is now a book button at the top-left of the tracker's title bar.

### Fixes
- Resetting all data also clears the saved skill-ups, so the estimate starts fresh instead of going wrong.
- Swapping back to normal gear while fishing or casting no longer says it worked when it didn't. Chat now tells you to wait until your bobber is gone.
- Chat only says you swapped back once the gear is really on. If something didn't go back on, chat says so and the next try puts it back (before, a failed swap forgot your normal gear).

## 1.0.2 — 2026-11-22

### Fixes
- Pressing the fishing key right after a lure finishes applying no longer puts a second lure on.
- Closing the options window (or pressing Escape) no longer closes the tracker too. Close the tracker with its close button, the minimap button or `/bb toggle`.
- The gold-per-hour amount no longer overlaps its label on the tracker.

### Tracker
- Gold per hour is labelled with a gold coin icon ("/hr") and sits beside Value.
- Value and gold per hour drop copper once you're into gold (19g 30s instead of 19g 30s 40c), so they fit neatly.

## 1.0.1 — 2026-11-22

### Fishing skill
- The tracker shows your Fishing skill on a skill bar (for example 89 / 150).
- An estimate of your next skill-up, in fishing time and casts, based on how long your recent skill-ups took. It appears after your second skill-up and improves as you fish.
- At your cap, it reminds you to train the next rank.

### Tracker
- Redesigned in the standard WoW window style: title bar, close button, gold labels with white values, and the usual red buttons.
- Session stats in a tidy grid: catches, lifetime, casts, time, value and gold per hour.
- The catch list scrolls with the mouse wheel and shows how many more there are below.
- Times are shorter and easier to read (33m 45s instead of 33 Min 45 Sec), including in `/bb stats`.
- The tracker now opens when you cast, not only when you equip a pole, so it appears even if your pole was already on.

### Lures
- Lures are no longer quietly skipped for the rest of the session. If applying a lure gets interrupted (moving, jumping), the next press just tries again.
- A lure that fails to go on twice in a row is rested for 2 minutes, then tried again, and chat says so.
- Lures are found in every bag, including the extra bag slot.
- A lure with under 10 seconds left is replaced before you cast.
- New `/bb lure` command shows whether your pole has a lure, how long is left, and the status of every lure in your bags.

### Defaults
- New installs and new characters start with every feature off except the minimap button, so Bobber Buddy only does what you turn on.
- Characters that already used 1.0.0 keep their current behaviour, and settings you've chosen are never changed.

## 1.0.0 — 2026-11-21

First release, built for WoW Forever.

### One-key fishing
- One key equips your best pole, puts on fishing gear, uses fishing-buff food or drink, applies your best lure, then casts.
- Press the same key again when the bobber splashes to reel in.
- Fishing gear (hats, boots, gloves, rings, trinkets, cloaks) and buff food are found by reading item tooltips, so new or Forever-only items work too.
- Swap back to your normal gear, weapons included, with a key binding, `/bb gear` or Shift-click on the minimap button.
- Items you can't use yet (level or skill) are skipped, and chat says which one.

### Hearing the bobber
- While fishing: music, ambience and dialog are muted, sound effects turned up, and the game's volume raised by a percentage you choose.
- Optionally mute crafting sounds (anvils, forges), spell sounds, footsteps, and character voices and emotes while you fish. Bobber and fishing sounds are never muted.
- Choose how long after your last cast your sound comes back; it always comes back straight away in combat.

### Tracking
- Session tracker with item icons, tooltips, casts, time spent fishing, session value and gold per hour (Auctionator prices when available, otherwise vendor prices).
- Fishing log: every catch, how many, and which zones, with first and last caught dates, search and sorting, plus time spent fishing by zone.
- Only loot from your own fishing counts. Bought, mailed and quest items never do.
- The tracker can open when you equip a fishing pole and close when you put it away.

### Settings
- Options page under AddOns, with a scrollable layout.
- Set both key bindings right in the options; they also have their own Bobber Buddy section in Key Bindings.
- Typeable boxes next to the sliders.
- Minimap button: left-click tracker, right-click settings, Ctrl-click log, Shift-click swap gear.
