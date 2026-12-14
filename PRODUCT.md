# Product

<!-- impeccable:product-schema 1 -->

## Platform

web

(Mocks are built as HTML. The real product is a World of Warcraft: Forever addon, Lua/XML in the game client, interface 16001.)

## Users
WoW: Forever players who use ForeverGear to score their gear and track one or more specs (e.g. Feral DPS + Feral Tank). They open the auction house to look for gear upgrades. **Main use: leveling alts.** Players want a few cheap upgrades from the AH on the way. A typical alt has little gold. Only a player who already has a max-level character and plenty of gold cares about the strongest ("best") items. The addon is meant to be published later (e.g. CurseForge), so it has to make sense to players other than the author.

## Product Purpose
ForeverGear AH links the auction house to ForeverGear's scoring. It shows which listed weapons and armor are upgrades for the tracked specs, and by how much. It works only on weapon and armor searches. Searches for potions, materials and similar items get no overlay, side window or extra loading.

## Positioning
It takes ForeverGear's own verdict per tracked spec (its upgrade threshold, percent gain) and applies it to the whole AH result list, not just the item under the mouse.

## Operating Context
- Sits next to the Blizzard auction house frame (Browse tab), inside the game UI, at typical 1080p–1440p resolutions with UI scale.
- Reads ForeverGear data by probing tooltips. ForeverGear (>= 1.5.9) skips tooltips with "scan"/"hidden" in their name.
- Results arrive in pages from the server, and evaluation runs over several frames, so progress states are real.
- Items with an affix ("… der Magie") are scored and shown only from real server links: the auction's sample link or a mouseover on that exact row. The suffix number stands only for the variant's name, not its tier. Links built from it carried the right name with the stats of a different tier (+19 instead of +5), which produced wrong percentages (+600%). Since 0.6.0 such links are no longer built.

## Capabilities and Constraints
- Per tracked spec: top-5 ranking, marked in color in the Blizzard list. The ranking follows the sort chosen in the side window: value (percent per silver, default) or strength (percent gain). Since 0.6.2 the AH frame itself has no buttons of its own (the "upgrades only" filter and the rank toggle are gone); all controls and the progress line live in the side window.
- Evaluation budget per tick counts only real tooltip scans. Items that cannot be scored yet (affix without a real link, item data still loading) back off for 1–3 s and no longer block the rest of the list. A "no upgrade" verdict is re-checked a few times (ForeverGear may not be done on the first tooltip); those items still count as checked, and re-checks only get the budget left over by unchecked items, so the progress count never goes down (0.6.3). Scan order per tick (0.6.4): never-scanned items first, then items scanned without a result (affix without a real link: re-checked only by asking for a sample link, no tooltip scan), then "no upgrade" re-checks. The side window shows affix items waiting for a link separately ("N mit Affix offen") instead of leaving the progress count stuck; `/fgah debug` shows how many of them already have a sample auction. Since 0.6.5 scanning is no longer a fixed 10 items per 0.25 s: ranking, row marks and the side window update 4 times a second, and a scan queue (same order) is worked off every frame for up to 4 ms, so speed follows the machine while the frame rate stays usable. Since 0.6.6: the server sends an affix item's sample link only for items the client already knows, so after the first search most affix items have none; a second identical search brings them. The addon therefore re-sends the player's last browse query once (directly via C_AuctionHouse.SendBrowseQuery, not the search button) when the list is fully checked and affix items without a link remain and none of them has a sample link yet. `/fgah repeat` turns this off.
- Auto filter: picking a weapon or armor category sets Blizzard's search filter to "usable only" and item level (own level − 5) to own level. Without it the list is far too long. The filter is reverted when the player leaves the category or closes the AH. `/fgah filter` turns it off.
- Side window to the right of the AH (since 0.3.0), combining mocks A and C (chosen 2026-12-12) in two tabs:
  - **Per slot** (main job): a table with the columns Offer | Gain | Price | Per gold. Each slot gets a header row (what is worn, number of offers) and its top 3, sorted by value or by strength; more can be expanded. The best deal per slot is gold. The spec filter and spec names appear only when there are several specs.
  - **Shopping list**: the most worthwhile offer per slot (gain per gold), marked for purchase up to the gold in the bags minus a reserve (`/fgah reserve N`), with check marks that can be set by hand.
- The colored rows in the Blizzard list stay, alongside the side window.
- Constrained to Blizzard UI widgets, fonts (Friz Quadrata, Arial Narrow) and textures. No web fonts in the real addon.

## Brand Commitments
Name "ForeverGear: Auction House Upgrades" (folder and slash command stay ForeverGearAH / `/fgah`). An unofficial companion: it extends ForeverGear (author Loyftwa) and uses ForeverGear's gold accent (#d79b35) for its own label. Item quality colors follow WoW conventions.

## Evidence on Hand
Two real gallery images from the author's own play, made with /fgah shots and media/gallery/gallery.py: the auction house with the side window, and the side window per slot and as a shopping list. No users or reviews yet. Don't invent any.

## Product Principles
1. Stay silent unless the search is about gear.
2. ForeverGear decides what counts as an upgrade. This addon only displays and ranks it.
3. Look native to the game UI. It should not feel like a web page inside WoW.
4. Answer per slot first: "Is there something better for my head slot?"
5. Value for money comes first. Value is the default sort. Raw strength is opt-in. Items the player can't afford step back (red price, dimmed).

## Accessibility & Inclusion
Never rely on color alone. The ranking also shows the rank number and the percent value.
