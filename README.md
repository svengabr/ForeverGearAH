# ForeverGear: Auction House Upgrades

<img src="https://raw.githubusercontent.com/svengabr/ForeverGearAH/refs/heads/main/media/logo.png" alt="ForeverGear: Auction House Upgrades logo" width="128">

Finds the gear upgrades in the auction house of **World of Warcraft: Forever**. It asks ForeverGear (by Loyftwa) for every weapon and armor piece in your search result and shows which ones are upgrades for your specs, by how much, and which ones are worth the gold.

Made for leveling alts: a few cheap upgrades on the way, without hovering over hundreds of items.

![The auction house with the side window per slot](https://raw.githubusercontent.com/svengabr/ForeverGearAH/refs/heads/main/media/gallery/01-overview.jpg)

## Requirements

- ForeverGear (by Loyftwa) with at least one tracked spec. This addon only shows what ForeverGear decides; it has no stat weights of its own.
- This is an unofficial companion addon. It is not made by the author of ForeverGear.
- The interface is in German for now.

## Usage

Open the auction house, pick a weapon or armor category (or search by name) and click **Search**. A window opens next to the auction house:

- **Je Slot** (per slot): for every slot with an upgrade, what you wear now and the best offers, with gain, price and gain per gold. Sort by **Preis-Leistung** (value for money, default) or **Stärke** (strength). With several specs you can filter by spec.
- **Einkaufsliste** (shopping list): the most worthwhile offer per slot, marked for purchase up to the gold in your bags. **Nächstes kaufen** opens the next one.

Click an offer to open it in the auction house. The top 5 offers per spec are also marked in color in the auction house list.

When you pick a weapon or armor category, the addon sets the search filter to "usable only" and to your level minus 5 up to your level, so the list stays short. Leaving the category or closing the auction house puts your filter back.

Searches for anything else (potions, herbs, …) are left alone.

### Items with an affix

Items like "… of the Monkey" can only be scored with their real item link, because the affix name alone does not tell its strength. The server sends these links for most items only on a second search, so the addon repeats your search once by itself when such items are left open. Hovering over a row in the auction house also gives the addon the link.

## Commands

| Command | What it does |
| --- | --- |
| `/fgah` | Turn the markings in the auction house list on or off |
| `/fgah panel` | Show the side window, or turn it off while it is visible |
| `/fgah reserve 50` | Keep 50 gold in your bags for the shopping list |
| `/fgah filter` | Turn the automatic search filter on or off |
| `/fgah repeat` | Turn the automatic second search on or off |
| `/fgah full` | Load the whole result list or only what Blizzard loads |
| `/fgah reset` | Check everything again |
| `/fgah debug` | Print counts for the current list |

![The side window per slot and as a shopping list](https://raw.githubusercontent.com/svengabr/ForeverGearAH/refs/heads/main/media/gallery/02-views.jpg)

## Credits

The logo is built on the ForeverGear artwork by Loyftwa, used with permission.

## About me

I'm Sven. I've been a software developer for over 20 years, and I write and maintain my World of Warcraft addons in my free time. They are free and open source, and they will stay that way.

Found a bug or have an idea? Open an [issue](https://github.com/svengabr/ForeverGearAH/issues) or send me a DM on [CurseForge](https://www.curseforge.com/members/conoar).

## Support

The addon is free and always will be. If it made your game a bit nicer, you can [buy me a coffee](https://buymeacoffee.com/conoar) or send something via [PayPal](https://paypal.me/svengabr).
