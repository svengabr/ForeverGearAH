# Changelog

## Unreleased

- Fixed: no upgrades were found with current ForeverGear versions, which show the result in a different place in the tooltip.
- Fixed: the upgrades no longer depend on ForeverGear's tooltip settings. They are found even with its tooltip or the percentages turned off.

## 1.1.0

- New: the interface is in English. On a German client it stays in German. Thanks to danthatdanohman for asking!

## 1.0.1

- Fixed: the side window could stay off for good. Its X now closes it only until you open the auction house again, and `/fgah panel` turns it off only while you can see it. If it was off before this update, it is on again.
- New: `/fgah shots` takes the gallery screenshots.

## 1.0.0

- Initial release: shows which weapons and armor in the auction house are upgrades according to ForeverGear, for every spec ForeverGear tracks.
- Side window next to the auction house with two views: "Je Slot" (per slot: what you wear, the best offers, gain, price and gain per gold) and "Einkaufsliste" (the most worthwhile offer per slot, up to the gold in your bags minus a reserve).
- The top 5 offers per spec are marked in color in the Blizzard list; the ranking follows the sort chosen in the side window (value for money or strength).
- Picking a weapon or armor category sets the search filter to "usable only" and your level range; it is reverted when you leave the category.
- The whole result list is loaded and checked, not only the first page; checking runs a few milliseconds per frame.
- Items with an affix ("… of the Monkey") are scored only from real item links. If the server sends them only on a second search, the addon repeats your search once by itself.
