# AGENTS.md

Notes for AI agents (Claude Code, Codex, Cursor …) working on ForeverGearAH ("ForeverGear: Auction House Upgrades").

## What the addon does

An unofficial companion for ForeverGear (author Loyftwa). In the auction house browse list it scores every weapon and
armor piece with ForeverGear and shows the upgrades: colored top-5 rows in the Blizzard list and a side window next to
the auction house ("Je Slot" / "Einkaufsliste"). Product intent, principles and decisions are in `PRODUCT.md`.

- `ForeverGearAH.lua`: scoring, ranking, scan queue, auto filter, search repeat, slash commands (`/fgah`).
- `ForeverGearAH_Panel.lua`: the side window.
- `Shots.lua`: `/fgah shots`, the screenshots for the gallery (see "Gallery" below).
- `Icon.tga`: addon list icon (64×64). Logo and icon are rendered from `media/logo-fg.html` (`?icon` for the small
  variant) and built on the ForeverGear medallion in `media/src/`, artwork by Loyftwa, used with permission.

How scoring works: an invisible tooltip (`ForeverGearAHProbeTip`, owned by `WorldFrame`; ForeverGear skips tooltips
named "scan"/"hidden") is filled per item key while ForeverGear is switched to its compact format for a moment, and
the per-spec lines are read back. ForeverGear decides what is an upgrade; this addon has no stat weights.

Things that look odd but are on purpose:

- Items with an affix ("… der Magie") are scored only from a real link: the server's sample link
  (`C_AuctionHouse.GetItemKeySampleLink`) or a mouseover on that row. A link built from the suffix number has the right
  name but the stats of another tier, which gave wrong percentages. Never build such links.
- The server sends sample links mostly on a second identical search, so the addon re-sends the player's last browse
  query once (`C_AuctionHouse.SendBrowseQuery`, hooked to remember it), not through Blizzard's search button.
- Scan order: never-scanned items, then items without a result yet, then re-checks of "no upgrade". Only real tooltip
  scans count against the per-frame time budget. Breaking this order makes long lists stall ("checking 12/740").

## Rules

- **English in the repo** for new text: commit messages, `AGENTS.md`, `CHANGELOG.md`, `README.md`, workflow files and
  new code comments. The existing Lua comments are German (written before the repo).
- In-game texts are English in the code as `L["..."]`; `Locale.lua` (loads first) holds the German ones. A new text
  needs its German line there, `tests/locale_test.lua` checks that.
- Played and tested only on WoW: Forever (Interface 16001, Blizzard UI source: Gethe/wow-ui-source, branch `forever`).
- Commit messages follow Conventional Commits (`feat:`, `fix:`, `chore:` …).
- The README is also the **CurseForge project description**. After README changes, remind the maintainer to paste
  it there by hand. Leave out the title and the logo there: the CurseForge page already shows them.

## Checks

In-game behavior can only be checked in the client; say so honestly.

- **Scan test:** `luajit tests/scan_test.lua ForeverGearAH.lua <klein|gross|wiederholen>` runs the scan queue with
  stubbed WoW APIs (also in CI). Extend it when touching `Evaluate`, `Rerank`, `ScanQueue` or the search repeat.
- **Tooltip test:** `luajit tests/tooltip_test.lua ForeverGearAH.lua` reads ForeverGear's lines in both known layouts and
  with every tooltip setting that could hide them (also in CI). A new ForeverGear tooltip option goes into
  `TIP_SETTINGS` and into this test.
- **Shots test:** `luajit tests/shots_test.lua Shots.lua` runs `/fgah shots` with stubbed frames and timers (also in
  CI): one picture per entry of `SHOTS`, everything put back afterwards and when the auction house closes mid-run.
- **Panel test:** `luajit tests/panel_test.lua ForeverGearAH.lua ForeverGearAH_Panel.lua` checks when the side window
  shows (also in CI): on by default after a gear search, X only until the next visit, `/fgah panel` never turns off a
  window the player can't see.
- **Locale test:** `luajit tests/locale_test.lua` compares the texts in the code with `Locale.lua` (also in CI).
- **luacheck:** `.luacheckrc` lists every global the addon uses; add new globals there.
  Locally without a Lua install via Docker:
  `docker run --rm -v "$PWD:/data" -w /data ghcr.io/lunarmodules/luacheck .`

## Gallery

The README and CurseForge images in `media/gallery/` are real screenshots, made the same way as in the
maintainer's other addons:

1. In the game: open the auction house, search for weapons or armor, wait until the side window no longer says
   "prüfe", move the mouse off the windows and type `/fgah shots`. A plain dark sheet covers the screen, frames other
   addons hang on the auction house (extra tabs, mode bars) turn invisible for the run (`BLIZZARD_KEYS` in `Shots.lua`
   lists what is Blizzard's), and three
   pictures are taken two seconds apart: auction house with the side window, the side window alone per slot, and
   the shopping list.
2. `python media/gallery/gallery.py "<WoW folder>/_forever_/Screenshots"` (needs Pillow and numpy) copies the newest
   run to `media/gallery/src/` (git-ignored) and builds `01-overview.jpg` and `02-views.jpg` (1920×1080).

The picture names in `Shots.lua` (`SHOTS`) and in `gallery.py` must match.

## Release

Publishing is automatic via `.github/workflows/release.yml` (BigWigsMods/packager) to CurseForge and GitHub
Releases (CurseForge project ID in the TOC as `## X-Curse-Project-ID`), **only on tags** `v*`, never on a plain push.

1. Add the new version to `CHANGELOG.md` and commit.
2. Create an annotated tag `vX.Y.Z` and push it; that starts the upload.

Don't replace `## Version: @project-version@` by hand, the packager sets it from the tag. It sits in a `#@non-debug@`
block so a source checkout shows `dev` instead of the raw placeholder.
Tags and pushes only after the maintainer approves.
