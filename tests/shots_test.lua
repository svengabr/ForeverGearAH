-- /fgah shots test, run outside the game with stubbed WoW APIs.
-- Usage (from the repo root): luajit tests/shots_test.lua Shots.lua
-- Checks: the run refuses to start while it can't show anything useful; a run takes one screenshot per entry of
-- SHOTS with the side window in the right view; afterwards (or when the auction house closes during the run)
-- strata, alpha, the saved settings and the "screen captured" message are back as they were.

local file = arg[1] or "Shots.lua"
local failures = 0
local function check(ok, what)
  if not ok then failures = failures + 1; print("FAIL: " .. what) end
end

local printed = {}
function print(...) local t = {} for i = 1, select("#", ...) do t[i] = tostring(select(i, ...)) end printed[#printed + 1] = table.concat(t, " ") end

-- timers run when the test says so
local timers = {}
C_Timer = { After = function(delay, fn) timers[#timers + 1] = { at = delay, fn = fn } end }
local function RunTimers(upTo)
  table.sort(timers, function(a, b) return a.at < b.at end)
  while timers[1] and timers[1].at <= upTo do table.remove(timers, 1).fn() end
end

local function Frame(fields)
  local f = fields or {}
  f.alpha, f.strata, f.level, f.shown = f.alpha or 1, f.strata or "MEDIUM", f.level or 5, f.shown ~= false
  function f:SetAlpha(a) self.alpha = a end
  function f:GetAlpha() return self.alpha end
  function f:GetName() return self.name end
  function f:SetFrameStrata(s) self.strata = s end
  function f:GetFrameStrata() return self.strata end
  function f:SetFrameLevel(l) self.level = l end
  function f:GetFrameLevel() return self.level end
  function f:IsShown() return self.shown end
  function f:Show() self.shown = true end
  function f:Hide() self.shown = false end
  function f:SetAllPoints() end
  function f:SetPoint() end
  function f:EnableMouse() end
  function f:SetColorTexture() end
  function f:CreateTexture() return Frame() end
  return f
end

UIParent = Frame()
function CreateFrame() return Frame() end
AuctionHouseFrame = Frame({ strata = "HIGH", level = 7 })
ForeverGearAHPanel = Frame({ name = "ForeverGearAHPanel" })
-- children: one of Blizzard's, a tab and a hidden frame of other addons, and the side window
AuctionHouseFrame.BuyTab = Frame({ name = "AuctionHouseFrameBuyTab" })
local otherTab = Frame({ name = "AuctionatorTabs_Shopping", alpha = 0.9 })
local otherHidden = Frame({ name = "OtherAddonHidden", shown = false })
function AuctionHouseFrame:GetChildren() return self.BuyTab, otherTab, otherHidden, ForeverGearAHPanel end
function ForeverGearAHPanel:SetIgnoreParentAlpha(on) self.ignoreParentAlpha = on end
ForeverGearAHPanelScroll = { SetVerticalScroll = function(self, v) self.scroll = v end, scroll = 120 }
GameTooltip = { Hide = function() end }
local registered = true
ActionStatus = {
  UnregisterEvent = function(_, e) if e == "SCREENSHOT_SUCCEEDED" then registered = false end end,
  RegisterEvent = function(_, e) if e == "SCREENSHOT_SUCCEEDED" then registered = true end end,
}

-- each screenshot notes what a picture would show
local pictures = {}
function Screenshot()
  pictures[#pictures + 1] = {
    view = ForeverGearAHDB.panelView, spec = ForeverGearAHDB.panelSpec, sort = ForeverGearAHDB.slotSort,
    ahAlpha = AuctionHouseFrame.alpha, panelOwnAlpha = ForeverGearAHPanel.ignoreParentAlpha,
    strata = AuctionHouseFrame.strata, scroll = ForeverGearAHPanelScroll.scroll,
    otherTab = otherTab.alpha, buyTab = AuctionHouseFrame.BuyTab.alpha, panel = ForeverGearAHPanel.alpha,
  }
  ForeverGearAHPanelScroll.scroll = 50 -- the player scrolls between runs; each picture must start at the top
end

ForeverGearAHDB = { panelView = "shop", panelSpec = "Tank", slotSort = "pct", shopSort = "slot" }
local refreshed = 0
local gear = true
local NS = {
  stats = { total = 100, done = 60, waiting = 0 },
  upgrades = { {} },
  IsGearActive = function() return gear end,
  Panel = { Refresh = function() refreshed = refreshed + 1 end },
}
GetLocale = function() return "enUS" end
assert(loadfile("Locale.lua"))("ForeverGearAH", NS)
assert(loadfile(file))("ForeverGearAH", NS)
local SHOTS = NS.SHOTS
check(type(SHOTS) == "table" and #SHOTS == 3, "three shots")

-- refuses while the list is still being checked
NS.TakeShots()
RunTimers(100)
check(#pictures == 0, "no pictures while checking")
check(printed[#printed]:find("checking", 1, true) ~= nil, "says to wait for the check: " .. tostring(printed[#printed]))

-- refuses without the auction house
NS.stats.done = 100
AuctionHouseFrame.shown = false
NS.TakeShots()
RunTimers(100)
check(#pictures == 0, "no pictures without the auction house")
AuctionHouseFrame.shown = true

-- a whole run
NS.TakeShots()
check(not registered, "screen captured message off during the run")
check(AuctionHouseFrame.strata == "FULLSCREEN_DIALOG", "auction house in front of the sheet")
RunTimers(100)
check(#pictures == 3, "three pictures, got " .. #pictures)
local want = {
  { view = "slots", ahAlpha = 1, own = false },
  { view = "slots", ahAlpha = 0, own = true },
  { view = "shop", ahAlpha = 0, own = true },
}
for i, w in ipairs(want) do
  local p = pictures[i] or {}
  check(p.view == w.view, ("picture %d view %s, want %s"):format(i, tostring(p.view), w.view))
  check(p.ahAlpha == w.ahAlpha, ("picture %d auction house alpha %s"):format(i, tostring(p.ahAlpha)))
  check(p.panelOwnAlpha == w.own, ("picture %d side window alpha"):format(i))
  check(p.spec == nil, ("picture %d all specs"):format(i))
  check(p.strata == "FULLSCREEN_DIALOG", ("picture %d in front of the sheet"):format(i))
  check(p.otherTab == 0, ("picture %d hides the other addon's tab"):format(i))
  check(p.buyTab == 1 and p.panel == 1, ("picture %d keeps Blizzard's tab and the side window"):format(i))
  check(p.scroll == 0, ("picture %d scrolled to the top"):format(i))
end
check(registered, "screen captured message back")
check(AuctionHouseFrame.strata == "HIGH" and AuctionHouseFrame.level == 7, "strata and level back")
check(AuctionHouseFrame.alpha == 1 and ForeverGearAHPanel.ignoreParentAlpha == false, "alpha back")
check(otherTab.alpha == 0.9 and otherHidden.alpha == 1, "other addons' frames back as they were")
check(table.concat(printed, "\n"):find("AuctionatorTabs_Shopping", 1, true) ~= nil, "names the hidden frames")
check(ForeverGearAHDB.panelView == "shop" and ForeverGearAHDB.panelSpec == "Tank"
  and ForeverGearAHDB.slotSort == "pct" and ForeverGearAHDB.shopSort == "slot", "settings back")

-- the auction house closes in the middle of a run
pictures, timers = {}, {}
NS.TakeShots()
RunTimers(1)
NS.ShotsAbort()
RunTimers(100)
check(#pictures == 1, "no pictures after closing, got " .. #pictures)
check(registered and AuctionHouseFrame.strata == "HIGH" and AuctionHouseFrame.alpha == 1 and otherTab.alpha == 0.9, "put back after closing")
check(ForeverGearAHDB.panelView == "shop" and ForeverGearAHDB.panelSpec == "Tank", "settings back after closing")

-- a new run right after the abort: the stopped run's timers are still pending and must stay out of it
pictures, timers = {}, {}
NS.TakeShots()
RunTimers(1)
NS.ShotsAbort()
NS.TakeShots()
RunTimers(100)
check(#pictures == 4, "one picture of the stopped run, three of the new one, got " .. #pictures)
check(pictures[2] and pictures[2].view == "slots" and pictures[2].ahAlpha == 1, "new run starts with the overview")
check(pictures[4] and pictures[4].view == "shop", "new run ends with the shopping list")
check(registered and AuctionHouseFrame.strata == "HIGH" and ForeverGearAHDB.panelView == "shop", "put back after the new run")

io.write(table.concat(printed, "\n"), "\n")
if failures > 0 then io.write(("FAIL (%d)\n"):format(failures)); os.exit(1) end
io.write("OK\n")
