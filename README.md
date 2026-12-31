# Bobber Buddy

A World of Warcraft fishing addon. One key does the busywork: it equips your pole and fishing gear, uses fishing-buff food, applies your best lure, casts, and reels in when the bobber splashes. It also makes the splash easier to hear and logs everything you catch.

Built for **WoW Forever**, and it also works on Retail.

## Features

- **One-key fishing**: each press does the next thing needed: pole and fishing gear, buff food, lure, cast. Press again when the bobber splashes to reel in.
- **Race key**: a second key (Shift/Ctrl/Alt combinations work) that skips food, lures and boxes and casts straight away, stopping any eating or lure in progress. For racing someone to a pool.
- **Open what you fish up**: clams, crates, chests and bloated fish open with the fishing key or their own key, and locked ones are unlocked with Pick Lock, a skeleton key or a seaforium charge. On WoW Forever they can open by themselves. Only things in your fishing log are ever opened.
- **Profit tab**: for the fish and pearls in your bags, whether to sell raw on the auction house, cook or use in alchemy first, or bank them until there are enough to pay for an Iron Oven. It uses the recipes you and your alts know (needs Altoholic), auction prices, Master Chef and Cookie's Stirring Rod, is split into Cooking, Alchemy and Other lists, and shows how well each result sells when TradeSkillMaster is installed. It also covers Seasonal Fish Steaks (with a one-click-per-fish **Cut** button for the Chef's Knife) and the Fishing Rack and Fishing Hut.
- **Flip tab**: cooking flips with fish bought on the auction house, over a fire or planned around an Iron Oven.
- **Fishing gear and food** are recognised from item tooltips, so new or Forever-only items just work. Swap back to your normal gear (weapons included) with one key.
- **Hear the bobber**: while fishing, music, ambience and dialog are muted, sound effects turned up and the volume raised by your chosen amount. Optionally mute crafting sounds, spell sounds, footsteps and voices too. Bobber sounds are never muted.
- **Session tracker**: what you've caught this session with icons and tooltips, casts, time, session value and gold per hour. Auction prices come from Auction Sage, [Auctionator](https://www.curseforge.com/wow/addons/auctionator), TradeSkillMaster, or its own **Scan prices** button at the auction house. Vendor prices are used when they're higher.
- **Fishing log**: every catch you've ever made, how many and where, with search, sorting and time spent fishing by zone. Only your own fishing loot counts, never bought or mailed items.
- **Catch pop-up**: a card beside the tracker shows what you just fished up, or got out of a box.
- **Clear view**: the interface is hidden while you fish and comes back when you stop, enter combat, unequip the pole or open your bags, the menu or the map.
- **Bag space warning** while fishing when your bags are nearly full.
- **Minimap button**, an options page, and its own section in Key Bindings.

## Installation

1. Download the latest release.
2. Extract the `BobberBuddy` folder into:
   - WoW Forever: `World of Warcraft\_forever_\Interface\AddOns\`
   - Retail: `World of Warcraft\_retail_\Interface\AddOns\`
3. Make sure the folder is named `BobberBuddy`, then restart the game.

## Usage

Open **Options > AddOns > Bobber Buddy**, set your fishing key, and tick the features you want. Lures, fishing gear, buff food, one-key reel in, the bobber sound options and the tracker start **off**. Hiding the interface while fishing and the bag space warning start **on**; change them under **While fishing, hide** and **Warn at free bag slots**.

Then stand by water and press your key. Each press does the next thing you've turned on (gear, boxes, food, lure), then casts; with one-key reel in on, press it again when the bobber splashes. Pressing the key while you're sitting and eating does nothing, so it never interrupts your food. To cast right away instead, use the **Fish now** key.

### Slash commands

| Command | What it does |
|---|---|
| `/bb` | Show help |
| `/bb config` | Open the options |
| `/bb log` | Open your fishing log |
| `/bb lure` | Show your lure status (handy if lures aren't going on) |
| `/bb open` | Show why boxes are or aren't opening by themselves |
| `/bb profit` | Show what the Profit tab has detected |
| `/bb stacks` | List cooking ingredients missing from the stack size table |
| `/bb gear` | Swap back to your normal gear |
| `/fish` or `/bb toggle` | Show or hide the session tracker |
| `/bb stats` | Print your fishing statistics |
| `/bb minimap` | Show or hide the minimap button |
| `/bb reset` | Reset the tracker's size and position |
| `/bb clear` | Reset this session's catches (asks first) |
| `/bb clearall` | Reset all data (asks first) |

## Building a release

Update `## Version:` in `BobberBuddy.toc`, add a matching `## <version>` section at the top of `CHANGELOG.md`, then run:

```powershell
powershell -ExecutionPolicy Bypass -File .\build.ps1
```

This creates `releases\BobberBuddy-<version>.zip`, ready to upload to CurseForge, and copies that version's changelog to the clipboard for the upload form.

`SoundLists.lua` is generated from the [wowdev/wow-listfile](https://github.com/wowdev/wow-listfile) community listfile.

## Reporting bugs

Please open an issue with any Lua error text and what you were doing.

## License

[MIT](LICENSE)
