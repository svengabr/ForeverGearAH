-- /fgah shots: takes the screenshots the gallery images are made from (media/gallery/gallery.py picks them up from
-- the game's Screenshots folder). It uses the player's own search: open the auction house, search for weapons or
-- armor, wait until the side window no longer says "prüfe", then type /fgah shots.
-- A plain dark sheet covers the whole screen, the auction house and the side window sit in front of it, so the
-- pictures show nothing else and gallery.py finds the windows by looking for what is not sheet.
-- The game names a screenshot after the second it was taken in, so the pictures are two seconds apart.
local _, NS = ...

local STEP = 2 -- seconds per picture: shown, one second to settle, the picture, one second to the next
local running -- number of the run in progress; timers of an earlier, stopped run see a different one
local runs = 0
local backdrop
local saved -- what the run changes and puts back afterwards

local function Print(text) print("|cff33ff99FGAH|r shots: " .. text) end

local function PanelFrame() return rawget(_G, "ForeverGearAHPanel") end

-- The sheet, one strata below the auction house, which is raised to the same strata for the run.
local function Backdrop(on)
  local ah = AuctionHouseFrame
  if not on then
    if backdrop then backdrop:Hide() end
    if saved and saved.strata then
      pcall(ah.SetFrameStrata, ah, saved.strata)
      pcall(ah.SetFrameLevel, ah, saved.level)
    end
    return
  end
  if not backdrop then
    backdrop = CreateFrame("Frame", nil, UIParent)
    backdrop:SetAllPoints(UIParent)
    backdrop.Fill = backdrop:CreateTexture(nil, "BACKGROUND")
    -- beyond UIParent's edges too (an ultrawide screen, a UI scale that leaves a margin)
    backdrop.Fill:SetPoint("TOPLEFT", -2000, 2000)
    backdrop.Fill:SetPoint("BOTTOMRIGHT", 2000, -2000)
    backdrop.Fill:SetColorTexture(0.07, 0.07, 0.08, 1)
    backdrop:EnableMouse(true) -- nothing behind it lights up under the mouse
  end
  backdrop:SetFrameStrata("FULLSCREEN_DIALOG")
  backdrop:SetFrameLevel(0)
  ah:SetFrameStrata("FULLSCREEN_DIALOG")
  ah:SetFrameLevel(20)
  backdrop:Show()
end

-- Blizzard's own children of AuctionHouseFrame, by parentKey (Blizzard_AuctionHouseFrame.xml and
-- PortraitFrameTemplate). Everything else hanging on the auction house comes from other addons (extra tabs, mode
-- bars) and turns invisible for the run, so the pictures don't suggest it belongs to this addon.
local BLIZZARD_KEYS = {
  "MoneyFrameInset", "MoneyFrameBorder", "BuyTab", "SellTab", "AuctionsTab", "SearchBar", "CategoriesList",
  "BrowseResultsFrame", "WoWTokenResults", "CommoditiesBuyFrame", "ItemBuyFrame", "ItemSellFrame", "ItemSellList",
  "CommoditiesSellFrame", "CommoditiesSellList", "WoWTokenSellFrame", "AuctionsFrame", "DialogOverlay", "BuyDialog",
  "DummyMoneyDisplayFrame", "NineSlice", "PortraitContainer", "FrameGlow", "TitleContainer", "LeftJumpHint",
  "RightJumpHint", "FocusJumpHint", "Bg", "CloseButton",
}

local function Foreign(on)
  local ah = AuctionHouseFrame
  if not on then
    for child, alpha in pairs(saved and saved.foreign or {}) do pcall(child.SetAlpha, child, alpha) end
    return
  end
  local own = { [PanelFrame() or ah] = true }
  for _, key in ipairs(BLIZZARD_KEYS) do
    local child = rawget(ah, key)
    if child then own[child] = true end
  end
  local names = {}
  for _, child in ipairs({ ah:GetChildren() }) do
    if not own[child] and child:IsShown() and child:GetAlpha() > 0 then
      saved.foreign[child] = child:GetAlpha()
      child:SetAlpha(0)
      names[#names + 1] = child:GetName() or "?"
    end
  end
  return names
end

-- The side window alone: the auction house turns invisible, the side window (its child) keeps its own alpha.
local function PanelAlone(on)
  local ah, panel = AuctionHouseFrame, PanelFrame()
  if not (panel and panel.SetIgnoreParentAlpha) then return end
  panel:SetIgnoreParentAlpha(on)
  ah:SetAlpha(on and 0 or 1)
end

-- Switches the side window to a view, all specs, sorted by value for money, scrolled to the top.
local function View(view)
  local db = ForeverGearAHDB
  db.panelView, db.panelSpec = view, nil
  db.slotSort, db.shopSort = "value", "value"
  NS.Panel:Refresh()
  local scroll = rawget(_G, "ForeverGearAHPanelScroll")
  if scroll and scroll.SetVerticalScroll then scroll:SetVerticalScroll(0) end
end

-- name of the picture (gallery.py reads this list), then what shows it
local SHOTS = {
  -- the auction house list with the marked rows, the side window per slot next to it
  { "01-overview", function()
    PanelAlone(false)
    View("slots")
  end },
  -- the side window alone, per slot
  { "02-slots", function()
    PanelAlone(true)
    View("slots")
  end },
  -- the side window alone, the shopping list
  { "03-shopping", function()
    PanelAlone(true)
    View("shop")
  end },
}
NS.SHOTS = SHOTS

-- Why a run can't start now, or nil.
local function Blocker()
  local ah = AuctionHouseFrame
  if not (ah and ah:IsShown()) then return "erst das Auktionshaus öffnen und nach Waffen oder Rüstung suchen." end
  if not rawget(_G, "Screenshot") then return "dieser Client hat kein Screenshot()." end
  local panel = PanelFrame()
  if not (NS.IsGearActive() and panel and panel:IsShown()) then
    return "das Seitenfenster ist nicht zu sehen. Nach Waffen oder Rüstung suchen (und /fgah panel, falls es aus ist)."
  end
  local s = NS.stats
  if s.done + (s.waiting or 0) < s.total then return "die Liste wird noch geprüft, warte, bis \"prüfe\" weg ist." end
  if #NS.upgrades == 0 then return "diese Suche hat keine Upgrades, es gibt nichts zu zeigen." end
end

local function Restore()
  running = nil
  local status = rawget(_G, "ActionStatus")
  if status and status.RegisterEvent then status:RegisterEvent("SCREENSHOT_SUCCEEDED") end
  pcall(PanelAlone, false)
  pcall(Backdrop, false)
  pcall(Foreign, false)
  local db = ForeverGearAHDB
  db.panelView, db.panelSpec, db.slotSort, db.shopSort = saved.panelView, saved.panelSpec, saved.slotSort, saved.shopSort
  if NS.Panel then NS.Panel:Refresh() end
  saved = nil
end

function NS.TakeShots()
  if running then return end
  local why = Blocker()
  if why then return Print(why) end
  runs = runs + 1
  local run = runs
  running = run
  local ah, db = AuctionHouseFrame, ForeverGearAHDB
  saved = {
    strata = ah:GetFrameStrata(), level = ah:GetFrameLevel(),
    panelView = db.panelView, panelSpec = db.panelSpec, slotSort = db.slotSort, shopSort = db.shopSort,
    foreign = {}, -- frame -> alpha before the run
  }
  -- the "screen captured" line of one picture would be in the next one
  local status = rawget(_G, "ActionStatus")
  if status and status.UnregisterEvent then status:UnregisterEvent("SCREENSHOT_SUCCEEDED") end
  Print(("%d Bilder, etwa %d Sekunden. Maus aus den Fenstern nehmen und dort lassen."):format(#SHOTS, #SHOTS * STEP))
  Backdrop(true)
  local ok, hidden = pcall(Foreign, true)
  if ok and hidden and #hidden > 0 then
    Print(("blende %d %s anderer Addons am Auktionshaus aus: %s"):format(#hidden, #hidden == 1 and "Teil" or "Teile",
      table.concat(hidden, ", ")))
  end
  for index, shot in ipairs(SHOTS) do
    C_Timer.After((index - 1) * STEP, function()
      if running ~= run then return end
      pcall(shot[2])
      if GameTooltip then GameTooltip:Hide() end
    end)
    C_Timer.After((index - 1) * STEP + 1, function()
      if running ~= run then return end
      if GameTooltip then GameTooltip:Hide() end -- of whatever the resting mouse is on
      pcall(rawget(_G, "Screenshot"))
    end)
  end
  C_Timer.After(#SHOTS * STEP, function()
    if running ~= run then return end
    Restore()
    Print("fertig. Galerie bauen mit: python media/gallery/gallery.py \"<Screenshots-Ordner>\"")
  end)
end

-- Closing the auction house during a run puts everything back at once.
function NS.ShotsAbort()
  if not running then return end
  Restore()
  Print("abgebrochen, das Auktionshaus wurde geschlossen.")
end
