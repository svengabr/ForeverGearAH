-- Reads ForeverGear's result whatever the player's tooltip settings are,
-- run outside the game with stubbed WoW APIs.
-- Usage (from the repo root): luajit tests/tooltip_test.lua ForeverGearAH.lua
-- The ForeverGear stub renders like CompactTooltip.lua / Tooltip.lua:
--   split: "Spec •" in the left column, the value in the right one (since 2.0.21)
--   line:  "Spec • value" in a single left line (before that)

local addonFile = arg[1] or "ForeverGearAH.lua"
local TIP = "ForeverGearAHProbeTip"
local CHARACTER = "Ran Fred"
local BULLET = "|cff777777\226\128\162|r"

local function noop() end
local function Stub(fields)
  return setmetatable(fields or {}, { __index = function() return noop end })
end

local now = 100
function GetTime() return now end
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
hooksecurefunc = noop
GetLocale = function() return "enUS" end
UnitLevel = function() return 23 end
GameTooltip, WorldFrame, SlashCmdList = {}, {}, {}
Enum = { ItemClass = { Weapon = 2, Armor = 4 } }

-- item 1 is an upgrade, item 2 is worse, item 3 fills an empty slot
local VALUES = {
  { text = "+41.3%", color = "|cff00ff00" },
  { text = "-3.0%", color = "|cffff6666" },
  { text = "Upgrade: empty equipment slot", color = "|cff00ff00" },
}

local layout, left, right, tipLink
local function Link(id) return "|cff1eff00|Hitem:" .. id .. "::::::::|h[Item" .. id .. "]|h|r" end

local function Render(id)
  local db = ForeverGearDB
  left, right, tipLink = { "Item" .. id }, {}, Link(id)
  if not db.tooltipEnabled then return end
  left[#left + 1] = " "
  local v = VALUES[id]
  if not db.compactTooltip then
    left[#left + 1] = v.color .. "Upgrade: " .. v.text .. "|r"
    return
  end
  local options = db.compactScoreOptions and db.compactScoreOptions[CHARACTER] or {}
  local text, color = v.text, v.color
  if options.raw == true then
    if options.percent == false then text, color = "63.4", "|cfff0f0f2"
    else text = text .. " |cfff0f0f2(63.4)|r" end
  elseif options.percent == false then return end
  if db.showTooltipProfile == false then
    left[#left + 1] = color .. text .. "|r"
  elseif layout == "split" then
    left[#left + 1] = "|cffffffffShadow|r " .. BULLET
    right[#left] = color .. text .. "|r"
  else
    left[#left + 1] = "|cffffffffShadow|r " .. BULLET .. " " .. color .. text .. "|r"
  end
end

local eventFrame
function CreateFrame(kind)
  if kind == "GameTooltip" then
    return Stub({
      ClearLines = function() left, right, tipLink = {}, {}, nil end,
      SetItemKey = function(_, id) Render(id) end,
      SetHyperlink = function(_, link) Render(tonumber(link:match("item:(%d+)"))) end,
      NumLines = function() return #left end,
      GetItem = function() return nil, tipLink end,
    })
  end
  local fr = Stub({})
  fr.SetScript = function(_, what, fn) if what == "OnEvent" then eventFrame = fn end end
  fr.CreateFontString = function() return Stub({}) end
  fr.CreateTexture = function() return Stub({}) end
  return fr
end
for i = 1, 6 do
  _G[TIP .. "TextLeft" .. i] = { GetText = function() return left[i] end }
  _G[TIP .. "TextRight" .. i] = { GetText = function() return right[i] end }
end

ForeverGearAPI = { IsReady = function() return true end, RegisterCallback = noop }
C_Item = {
  GetItemInfo = function(id) return "Item" .. id, Link(id), 2, 23, 23, "Armor", "Cloth", 1, "INVTYPE_SHOULDER" end,
  GetItemInfoInstant = function(id) return id, "Armor", "Cloth", "INVTYPE_SHOULDER", 0, 4 end,
}
local results = {}
for id = 1, #VALUES do
  results[id] = { itemKey = { itemID = id, itemLevel = 23, itemSuffix = 0 }, minPrice = 10000 }
end
C_AuctionHouse = {
  GetBrowseResults = function() return results end,
  HasFullBrowseResults = function() return true end,
  GetItemKeyInfo = function(k) return { itemName = "Item" .. k.itemID } end,
  GetItemKeyRequiredLevel = function() return 23 end,
}

local function Copy(v)
  if type(v) ~= "table" then return v end
  local c = {}
  for k, x in pairs(v) do c[k] = Copy(x) end
  return c
end
local function Same(a, b)
  if type(a) ~= "table" or type(b) ~= "table" then return a == b end
  for k, v in pairs(a) do if not Same(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return getmetatable(a) == getmetatable(b)
end

local function Run(settings)
  ForeverGearDB = { compactTooltip = false, showTooltipProfile = true, tooltipEnabled = true, compactScoreOptions = {} }
  for k, v in pairs(settings) do ForeverGearDB[k] = v end
  local before = Copy(ForeverGearDB)
  local onUpdate
  ForeverGearAHDB = nil
  AuctionHouseFrame = {
    BrowseResultsFrame = { ItemList = { IsVisible = function() return true end, ScrollBox = { ForEachFrame = noop } } },
    HookScript = function(_, what, fn) if what == "OnUpdate" then onUpdate = fn end end,
  }
  local NS = {}
  assert(loadfile("Locale.lua"))("ForeverGearAH", NS)
  assert(loadfile(addonFile))("ForeverGearAH", NS)
  eventFrame(nil, "ADDON_LOADED", "ForeverGearAH")
  eventFrame(nil, "AUCTION_HOUSE_SHOW")
  for _ = 1, 120 do now = now + 0.05; onUpdate(nil, 0.05) end
  local got = {}
  for _, u in ipairs(NS.upgrades) do
    got[#got + 1] = ("%d %s %.1f"):format(u.res.itemKey.itemID, u.best.tag, u.best.pct)
  end
  table.sort(got)
  return table.concat(got, ", "), Same(before, ForeverGearDB)
end

local CASES = {
  { "defaults", {} },
  { "compact", { compactTooltip = true } },
  { "profile name off", { compactTooltip = true, showTooltipProfile = false } },
  { "ForeverGear tooltip off", { tooltipEnabled = false } },
  { "raw score on", { compactScoreOptions = { [CHARACTER] = { raw = true } } } },
  { "percent off", { compactScoreOptions = { [CHARACTER] = { percent = false } } } },
  { "raw score instead of percent", { compactScoreOptions = { [CHARACTER] = { raw = true, percent = false } } } },
}
local WANTED = "1 Shadow 41.3, 3 Shadow 100.0"
local failed = false
for _, l in ipairs({ "split", "line" }) do
  layout = l
  for _, case in ipairs(CASES) do
    local got, restored = Run(case[2])
    local ok = got == WANTED and restored
    if not ok then failed = true end
    print(("%s  %s, %s: %s%s"):format(ok and "ok  " or "FAIL", l, case[1], got == "" and "no upgrades" or got,
      restored and "" or " (settings not restored)"))
  end
end
if failed then os.exit(1) end
print("OK")
