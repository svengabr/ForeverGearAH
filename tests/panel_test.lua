-- Side window visibility test, run outside the game with stubbed WoW APIs.
-- Usage (from the repo root): luajit tests/panel_test.lua ForeverGearAH.lua ForeverGearAH_Panel.lua
-- The window is on by default and must not stay off by accident: X closes it only until the
-- auction house is opened again, /fgah panel turns a window that is not visible on, never off.

local mainFile, panelFile = arg[1] or "ForeverGearAH.lua", arg[2] or "ForeverGearAH_Panel.lua"
local now = 100
function GetTime() return now end
function debugprofilestop() return 0 end
local function noop() end

local printed = {}
local realPrint = print
print = function(s) printed[#printed + 1] = tostring(s) end

-- Frames with a real shown state; every other method is a no-op
local events
local function Frame(parent)
  local fr = { shown = true, scripts = {} }
  function fr:Show() self.shown = true end
  function fr:Hide() self.shown = false end
  function fr:SetShown(on) self.shown = on and true or false end
  function fr:IsShown() return self.shown end
  function fr:IsVisible() return self.shown and (not parent or parent:IsVisible()) end
  function fr:SetScript(what, fn) self.scripts[what] = fn; if what == "OnEvent" then events = fn end end
  function fr:HookScript(what, fn) self.scripts[what] = fn end
  function fr:CreateFontString() return Frame(self) end
  function fr:CreateTexture() return Frame(self) end
  function fr:NumLines() return 0 end
  function fr:GetItem() end
  function fr:GetFontString() end
  return setmetatable(fr, { __index = function() return noop end })
end
function CreateFrame(_, name, parent)
  local fr = Frame(parent)
  fr.Inset, fr.CloseButton = Frame(fr), Frame(fr)
  if name then _G[name] = fr end
  return fr
end

wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
tContains = function(t, v) for _, x in ipairs(t) do if x == v then return true end end return false end
function hooksecurefunc(tbl, name, fn)
  local orig = tbl[name]
  tbl[name] = function(...) orig(...); fn(...) end
end
GameTooltip, WorldFrame, SlashCmdList = {}, {}, {}
Enum = { ItemClass = { Weapon = 2, Armor = 4 } }
C_Item = {
  GetItemInfo = noop,
  -- item 1 is an axe, item 2 a potion
  GetItemInfoInstant = function(id) if id == 1 then return id, "", "", "INVTYPE_2HWEAPON", 0, 2 end return id, "", "", "", 0, 0 end,
}
local results = {}
GetLocale = function() return "enUS" end
C_AuctionHouse = {
  GetBrowseResults = function() return results end,
  HasFullBrowseResults = function() return true end,
  SendBrowseQuery = noop,
}

local failed = false
local function check(ok, what)
  if not ok then failed = true; realPrint("FAIL: " .. what) end
end

local GEAR = { { itemKey = { itemID = 1, itemLevel = 35, itemSuffix = 0 }, minPrice = 100 } }
local POTION = { { itemKey = { itemID = 2, itemLevel = 1, itemSuffix = 0 }, minPrice = 100 } }

-- Fresh login with the given saved settings
local function Login(db)
  ForeverGearAHDB, ForeverGearAHPanel, results = db, nil, {}
  AuctionHouseFrame = Frame()
  local list = Frame(AuctionHouseFrame)
  list.ScrollBox = Frame(list)
  list.RefreshScrollFrame = noop
  AuctionHouseFrame.BrowseResultsFrame = { ItemList = list }
  AuctionHouseFrame.CategoriesList = {}
  AuctionHouseFrame:Hide()
  local NS = {}
  assert(loadfile("Locale.lua"))("ForeverGearAH", NS)
  assert(loadfile(mainFile))("ForeverGearAH", NS)
  assert(loadfile(panelFile))("ForeverGearAH", NS)
  events(nil, "ADDON_LOADED", "ForeverGearAH")
end
local function OpenAH() results = {}; AuctionHouseFrame:Show(); events(nil, "AUCTION_HOUSE_SHOW") end
local function CloseAH() AuctionHouseFrame:Hide(); AuctionHouseFrame.scripts.OnHide(AuctionHouseFrame) end
local function Search(r) results = r; AuctionHouseFrame.BrowseResultsFrame.ItemList:RefreshScrollFrame() end
local function Visible() return ForeverGearAHPanel ~= nil and ForeverGearAHPanel:IsVisible() end
local function Slash() printed = {}; SlashCmdList.FOREVERGEARAH("panel"); return table.concat(printed, "\n") end
local function ClickX() ForeverGearAHPanel.CloseButton.scripts.OnClick(ForeverGearAHPanel.CloseButton) end

-- 1. fresh install: on after a gear search, silent otherwise
Login(nil); OpenAH()
check(not Visible(), "no window before a search")
Search(POTION); check(not Visible(), "no window for potions")
Search(GEAR); check(Visible(), "fresh install shows the window after a gear search")

-- 2. X closes it for this visit only
ClickX(); check(not Visible(), "X closes the window")
Search(GEAR); check(not Visible(), "X holds for this visit")
Search(POTION); Search(GEAR); check(not Visible(), "X holds across searches of this visit")
CloseAH(); OpenAH(); Search(GEAR); check(Visible(), "the window is back at the next visit after X")

-- 3. X, then the command in the same visit
ClickX(); check(Slash():find("side window on", 1, true), "the command says on after X")
check(Visible(), "the command brings the window back after X")

-- 4. typed to open the window before any search: must not turn it off
Login(nil); OpenAH()
check(Slash():find("after a search", 1, true), "the command says the window needs a search")
Search(GEAR); check(Visible(), "the command before a search keeps the window on")

-- 5. a visible window can still be turned off for good
check(Slash():find("side window off", 1, true), "the command says off")
check(not Visible(), "the command hides a visible window")
CloseAH(); Login(ForeverGearAHDB); OpenAH(); Search(GEAR)
check(not Visible(), "turned off by command stays off after a login")
Slash(); check(Visible(), "the command turns it on again")

-- 6. "off" saved by an old version (X or the old toggle) is dropped once
Login({ enabled = true, panel = false }); OpenAH(); Search(GEAR)
check(Visible(), "an old saved off no longer hides the window")

if failed then os.exit(1) end
realPrint("OK")
