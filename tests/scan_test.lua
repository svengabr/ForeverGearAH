-- Scan-order regression test, run outside the game with stubbed WoW APIs.
-- Usage (from the repo root): luajit tests/scan_test.lua ForeverGearAH.lua [klein|gross|wiederholen]
--   klein:       228 entries, 14 with an affix at the top; nothing may block the rest,
--                and the progress count never goes down
--   gross:       740 entries, 700 with an affix; plain items still get checked quickly,
--                and waiting affix items resolve once the server sends sample links
--   wiederholen: sample links only come with a second search; the addon repeats it once

local addonFile = arg[1] or "ForeverGearAH.lua"
local now = 100
function GetTime() return now end
-- Profil-Uhr in ms; jeder Tooltip-Scan kostet hier angenommene 0,5 ms
local ms = 0
function debugprofilestop() return ms end

local function noop() end
local function Stub(fields)
  return setmetatable(fields or {}, { __index = function() return noop end })
end

-- Browse-Liste wie im Screenshot: 1 normales Item, 14 Affix-Items, 61 normale
-- Szenario "gross" (arg[2]): 740 Eintraege wie bei der Suche nach Leder,
-- 700 davon Affix-Items, dazwischen 40 ohne Affix
local scenario = arg[2] or "klein"
local results = {}
local function add(id, suffix) results[#results + 1] = { itemKey = { itemID = id, itemLevel = 35, itemSuffix = suffix }, minPrice = 15000 } end
local expected
if scenario == "gross" or scenario == "wiederholen" then
  local id, plain = 1000, 0
  for i = 1, 740 do
    if i % 18 == 0 and plain < 40 then plain = plain + 1; add(i, 0)
    else add(id + (i % 50), i) end
  end
  for i = #results + 1, 740 do add(i, 0); plain = plain + 1 end
  expected = plain
else
  add(1, 0)
  for i = 1, 14 do add(2, i) end
  for i = 3, 215 do add(i, 0) end -- 228 Eintraege
  expected = 214
end

local function BaseName(id) return "Item" .. id end
local function VariantName(k) return k.itemSuffix > 0 and (BaseName(k.itemID) .. " des Affen" .. k.itemSuffix) or BaseName(k.itemID) end
local function Link(name) return "|cff1eff00|Hitem:1::::::::|h[" .. name .. "]|h|r" end

-- Tooltip: SetItemKey liefert bei Affix-Items nur das Grund-Item (wie auf Forever)
local TIP = "ForeverGearAHProbeTip"
local lines, tipLink = {}, nil
local scans = 0
local function Tooltip()
  return Stub({
    ClearLines = function() lines = {}; tipLink = nil end,
    SetItemKey = function(_, id)
      scans = scans + 1; ms = ms + 0.5
      tipLink = Link(BaseName(id))
      lines = { BaseName(id), "Wildheit DPS \226\128\162 |cffff0000-3%|r" }
    end,
    SetHyperlink = function(_, link) scans = scans + 1; ms = ms + 0.5; tipLink = link; lines = { "x", "Wildheit DPS \226\128\162 |cffff0000-3%|r" } end,
    NumLines = function() return #lines end,
    GetItem = function() return nil, tipLink end,
  })
end
for i = 1, 5 do
  _G[TIP .. "TextLeft" .. i] = { GetText = function() return lines[i] end }
end

local eventFrame
queries, samplesOn = 0, false
function CreateFrame(kind)
  if kind == "GameTooltip" then return Tooltip() end
  local fr = Stub({})
  fr.SetScript = function(self, what, fn) if what == "OnEvent" then eventFrame = fn end end
  fr.CreateFontString = function() return Stub({}) end
  fr.CreateTexture = function() return Stub({}) end
  return fr
end

wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
function hooksecurefunc(tbl, name, fn)
  local orig = tbl[name]
  tbl[name] = function(...) local r = { orig(...) }; fn(...); return unpack(r) end
end
UnitLevel = function() return 35 end
GameTooltip = {}
GameTooltip_Hide = noop
WorldFrame = {}
SlashCmdList = {}
Enum = { ItemClass = { Weapon = 2, Armor = 4 } }
ForeverGearAPI = { IsReady = function() return true end, RegisterCallback = noop }
C_Item = {
  GetItemInfo = function(id) return BaseName(id), Link(BaseName(id)), 2, 35, 30, "Waffe", "Axt", 1, "INVTYPE_2HWEAPON" end,
  GetItemInfoInstant = function(id) return id, "Waffe", "Axt", "INVTYPE_2HWEAPON", 0, 2 end,
}
C_AuctionHouse = {
  GetBrowseResults = function() return results end,
  HasFullBrowseResults = function() return true end,
  GetItemKeyInfo = function(k) return { itemName = VariantName(k) } end,
  -- Szenario "wiederholen": Beispiel-Links gibt es erst ab der zweiten
  -- Browse-Anfrage (wie im Spiel beobachtet)
  GetItemKeySampleLink = function(k) if samplesOn then return Link(VariantName(k)) end end,
  SendBrowseQuery = function() queries = queries + 1; if queries >= 2 then samplesOn = true end end,
  GetItemKeyRequiredLevel = function() return 30 end,
}

local onUpdate
local list = { IsVisible = function() return true end, ScrollBox = { ForEachFrame = noop } }
AuctionHouseFrame = {
  BrowseResultsFrame = { ItemList = list },
  HookScript = function(_, what, fn) if what == "OnUpdate" then onUpdate = fn end end,
}

GetLocale = function() return "enUS" end
local NS = {}
assert(loadfile("Locale.lua"))("ForeverGearAH", NS)
assert(loadfile(addonFile))("ForeverGearAH", NS)
eventFrame(nil, "ADDON_LOADED", "ForeverGearAH")
eventFrame(nil, "AUCTION_HOUSE_SHOW")
assert(onUpdate, "OnUpdate nicht gehookt")

if scenario == "wiederholen" then
  -- Spieler klickt einmal auf Suchen; das Addon soll genau einmal nachfassen
  C_AuctionHouse.SendBrowseQuery({ searchString = "" })
  for _ = 1, 120 * 16 do now = now + 0.01625; onUpdate(nil, 0.01625) end
  print(("nach einem Klick: Anfragen %d, geprueft %d/%d, wartend %d"):format(queries, NS.stats.done, NS.stats.total, NS.stats.waiting))
  if queries ~= 2 or NS.stats.done ~= NS.stats.total or NS.stats.waiting ~= 0 then print("FAIL"); os.exit(1) end
  print("OK")
  os.exit(0)
end

-- 30 s (klein) bzw. 60 s (gross) Ticker laufen lassen; der Fortschritt darf nie zurueckgehen
local last, drops, doneAt = 0, 0, nil
local TICKS = scenario == "gross" and 240 or 120
for tick = 1, TICKS do
  for _ = 1, 16 do now = now + 0.01625; onUpdate(nil, 0.01625) end
  local d = NS.stats.done
  if d < last then drops = drops + 1; print(("  Tick %d: zurueck von %d auf %d"):format(tick, last, d)) end
  if d >= expected and not doneAt then doneAt = tick end
  last = d
end

print(("geprueft %d/%d, wartend %d, Tooltip-Scans %d, Rueckgaenge %d, fertig nach %s s"):format(
  NS.stats.done, NS.stats.total, NS.stats.waiting or -1, scans, drops, doneAt and ("%.1f"):format(doneAt * 0.26) or "nie"))
if NS.stats.done ~= expected or drops > 0 or not doneAt then
  print("FAIL")
  os.exit(1)
end
-- Danach liefert der Server Beispiel-Links: die wartenden Affix-Items
-- muessen jetzt bewertet werden
if scenario == "gross" then
  C_AuctionHouse.GetItemKeySampleLink = function(k) return Link(VariantName(k)) end
  for _ = 1, 120 * 16 do now = now + 0.01625; onUpdate(nil, 0.01625) end
  print(("mit Beispiel-Links: geprueft %d/%d, wartend %d"):format(NS.stats.done, NS.stats.total, NS.stats.waiting))
  if NS.stats.done ~= NS.stats.total or NS.stats.waiting ~= 0 then print("FAIL"); os.exit(1) end
end
if os.getenv("FGAH_DEBUG") then SlashCmdList.FOREVERGEARAH("debug") end
print("OK")
