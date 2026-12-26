-- ForeverGear AH: markiert in der Browse-Liste des Auktionshauses alle Items,
-- die laut ForeverGear fuer eine deiner getrackten Skillungen ein Upgrade sind.
--
-- Bewertung genau wie beim Mouseover: ein unsichtbarer Tooltip wird mit
-- SetItemKey gefuellt (wie es das AH tut), ForeverGear schreibt seine Zeilen
-- hinein, und wir lesen sie aus. Waehrend des Scans schalten wir ForeverGear
-- kurz auf das Kompaktformat, das je Profil eine Zeile liefert:
--   * "Wildheit DPS • +12.3%"  (gruen = Upgrade laut ForeverGear)
--     (since ForeverGear 2.0.21 the value sits in the right column)
--
-- Achtung (ForeverGear >= 1.5.9): Tooltips, deren Name "scan" oder "hidden"
-- enthaelt oder deren Owner fehlt/UIParent ist, werden von ForeverGear
-- uebersprungen. Darum heisst unser Tooltip "ForeverGearAHProbeTip" und
-- gehoert dem WorldFrame.
--
-- Rangfolge nach prozentualer Verbesserung: Platz 1 legendaer (orange),
-- 2 episch (lila), 3 selten (blau), 4 gruen, alle weiteren Upgrades grau.

local ADDON, NS = ...
local L = NS.L

local cache = {}       -- keyString -> result table | false
local negTries = {}    -- keyString -> Anzahl Versuche mit "kein Upgrade"
local negUntil = {}    -- keyString -> GetTime(), bis wann "false" gilt
local rankByKey = {}   -- keyString -> 1..n
local wrongVariant = {} -- keyString -> erwarteter Name, wenn der Tooltip nur das Grund-Item zeigte
local wrongUntil = {}   -- keyString -> GetTime(), vorher kein neuer Versuch
local hooked = false

local NEG_RETRIES, NEG_DELAY = 4, 2

-- Platz 1..5 je Skillung; alles dahinter wird nicht markiert
local RANK_COLORS = {
  { 1.00, 0.50, 0.00 }, -- legendaer
  { 0.64, 0.21, 0.93 }, -- episch
  { 0.00, 0.44, 0.87 }, -- selten
  { 0.12, 1.00, 0.00 }, -- gruen
  { 0.85, 0.85, 0.85 }, -- grau
}
local MAX_RANK = #RANK_COLORS

---------------------------------------------------------------------------
-- Hilfsfunktionen
---------------------------------------------------------------------------

local function API()
  local api = _G.ForeverGearAPI
  if api and api.IsReady and api:IsReady() then return api end
end

local function KeyString(k)
  if type(k) ~= "table" or not k.itemID then return nil end
  return k.itemID .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0)
end

local function Strip(s)
  if not s then return "" end
  -- Farbcodes: "|cffRRGGBB" und das neue Format "|cnIQ2:" (Qualitaet 2)
  return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", ""):gsub("|T.-|t", ""))
end

-- "Druide · Wildheit Tank · L60" -> "Tank"
local function ShortTag(label)
  label = Strip(label)
  local parts = {}
  for p in label:gmatch("[^·]+") do
    parts[#parts + 1] = p:match("^%s*(.-)%s*$")
  end
  local spec = parts[2] or parts[1] or label
  return spec:match("(%S+)$") or spec
end

---------------------------------------------------------------------------
-- Tooltip lesen
---------------------------------------------------------------------------

local TIP_NAME = "ForeverGearAHProbeTip" -- kein "scan"/"hidden" im Namen, s.o.
local scanTip = CreateFrame("GameTooltip", TIP_NAME, nil, "GameTooltipTemplate")

-- Fills scanTip via fill() while ForeverGear renders in the one format we can
-- read. Every ForeverGear setting that changes or hides those lines is
-- overridden, so the result never depends on the player's tooltip options.
-- They are put back right away, the player does not notice.
local COMPACT_OPTIONS = { raw = false, percent = true, equipped = false }
local TIP_SETTINGS = {
  tooltipEnabled = true,
  compactTooltip = true,
  showTooltipProfile = true,
  -- stored per character name: answer every name with the same options
  compactScoreOptions = setmetatable({}, { __index = function() return COMPACT_OPTIONS end }),
}

local function WithCompactTooltip(fill)
  local db = _G.ForeverGearDB
  if type(db) ~= "table" then return pcall(fill) end
  local old = {}
  for key, value in pairs(TIP_SETTINGS) do old[key] = db[key]; db[key] = value end
  local ok, err = pcall(fill)
  for key in pairs(TIP_SETTINGS) do db[key] = old[key] end
  return ok, err
end

local BULLET = "\226\128\162" -- "•"
local GREEN = "|cff00ff00"

-- Liest die Kompaktzeilen von ForeverGear aus scanTip.
-- Rueckgabe: { rows={ {tag,pct,up}, ... }, link=, hasLines= }
local function ReadScanTip()
  local out = { rows = {} }
  local n = scanTip:NumLines() or 0
  out.hasLines = n > 0
  for i = 2, n do
    local l = _G[TIP_NAME .. "TextLeft" .. i]
    local raw = l and l:GetText() or ""
    local label, value = raw:match("^(.-)" .. BULLET .. "(.*)$")
    if label and value then
      -- ForeverGear >= 2.0.21 puts the value into the right column
      if not Strip(value):find("%S") then
        local r = _G[TIP_NAME .. "TextRight" .. i]
        value = r and r:GetText() or ""
      end
      local text = Strip(value)
      local pct = tonumber(text:match("([%+%-][%d%.]+)%%"))
      if not pct then
        -- Vergleichswert 0: ForeverGear zeigt Punkte statt Prozent
        local pts = tonumber(text:match("([%+%-][%d%.]+) pts"))
        if pts then pct = pts * 100 end
      end
      local up = value:find(GREEN, 1, true) ~= nil
      if up and not pct then pct = 100 end -- "Upgrade: leerer Slot"
      out.rows[#out.rows + 1] = { tag = ShortTag(label), pct = pct, up = up and pct > 0, text = text }
    end
  end
  if TooltipUtil and TooltipUtil.GetDisplayedItem then
    local ok, _, link = pcall(TooltipUtil.GetDisplayedItem, scanTip)
    if ok then out.link = link end
  end
  if not out.link then out.link = select(2, scanTip:GetItem()) end
  return out
end

local ScanLink
local learnedLinks = {} -- keyString -> echter Link aus einem Mouseover
local usedLinks = {}    -- keyString -> { link=, source= } der letzten gueltigen Bewertung

-- Name der Variante laut AH ("Efeustoffumhang der Beweglichkeit");
-- nil, solange der Client die Info noch nicht hat (wird dann angefordert)
local function KeyInfoName(k)
  if not (C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo) then return nil end
  local ok, info = pcall(C_AuctionHouse.GetItemKeyInfo, k)
  return ok and info and info.itemName or nil
end

-- Mouseover auswerten: echten Link merken und Zuordnung Nummer -> Bonus lernen
local IsGearKey -- weiter unten definiert

local function Learn(itemID, itemLevel, itemSuffix, link)
  if not link or not itemID then return end
  local key = { itemID = itemID, itemLevel = itemLevel, itemSuffix = itemSuffix }
  if not IsGearKey(key) then return end
  local ks = KeyString(key)
  if learnedLinks[ks] == link then return end
  -- nur Links lernen, deren Name zur AH-Variante passt
  local wanted = KeyInfoName(key)
  if not wanted or link:match("|h%[(.-)%]|h") ~= wanted then return end
  learnedLinks[ks] = link
  cache[ks] = nil
  wrongVariant[ks] = nil
  wrongUntil[ks] = nil -- gleich mit dem echten Link neu bewerten
end

-- Beispiel-Auktion als echter Link inkl. Affix, wie Blizzards Zeilen-Tooltip
-- sie nutzt. Nur genommen, wenn der Name zur AH-Variante passt.
local function SampleLink(k)
  if not (C_AuctionHouse and C_AuctionHouse.GetItemKeySampleLink) then return nil end
  local ok, link = pcall(C_AuctionHouse.GetItemKeySampleLink, k)
  if not (ok and type(link) == "string") then return nil end
  local wanted = KeyInfoName(k)
  if wanted and link:match("|h%[(.-)%]|h") ~= wanted then return nil end
  return link
end
NS.SampleLink = SampleLink

-- Link fuer Tooltips: Beispiel-Auktion, sonst der Link, mit dem bewertet wurde
function NS.LinkFor(k)
  local link = SampleLink(k)
  if link then return link end
  local ks = KeyString(k)
  if ks and learnedLinks[ks] then return learnedLinks[ks] end
  local used = ks and usedLinks[ks]
  return used and used.link
end

local function ScanItemKey(k)
  local ks = KeyString(k)
  -- 1) Link aus einem echten Mouseover bekannt: der ist garantiert richtig
  if ks and learnedLinks[ks] then
    local out = ScanLink(learnedLinks[ks])
    if out then out.link = learnedLinks[ks]; out.trusted = true; out.source = "Mouseover" end
    return out
  end
  -- 1b) Beispiel-Auktion vom Server (Name geprueft): ebenfalls der echte Link
  local sample = KeyInfoName(k) and SampleLink(k)
  if sample then
    local out = ScanLink(sample)
    if out then out.link = sample; out.trusted = true; out.source = "Beispiel-Auktion"; return out end
  end
  -- Keine selbst gebauten Links mehr: Die Suffix-Nummer steht nur fuer den
  -- Namen ("der Magie"), nicht fuer die Stufe. Ein gebauter Link hatte den
  -- richtigen Namen, aber Werte einer anderen Stufe (+19 statt +5), und
  -- damit voellig falsche Prozente. Ohne echten Link bleibt das Item offen.
  -- 2) wie das AH selbst: SetItemKey inkl. Mindeststufe (zaehlt nur, wenn der
  --    Link-Name zur Variante passt, also bei Items ohne Affix)
  local reqLevel
  if C_AuctionHouse and C_AuctionHouse.GetItemKeyRequiredLevel then
    local ok, lvl = pcall(C_AuctionHouse.GetItemKeyRequiredLevel, k)
    if ok then reqLevel = lvl end
  end
  scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
  scanTip:ClearLines()
  local ok = WithCompactTooltip(function()
    scanTip:SetItemKey(k.itemID, k.itemLevel or 0, k.itemSuffix or 0, reqLevel)
  end)
  local out = ok and ReadScanTip() or nil
  -- Massgeblich ist der Name IM LINK, nicht die Tooltip-Zeile: die Zeile
  -- zeigt die Variante korrekt, der Link (mit dem ForeverGear rechnet) aber
  -- oft nur das Grund-Item.
  if out then
    out.name = out.link and out.link:match("|h%[(.-)%]|h") or ""
    out.source = "SetItemKey"
  end
  scanTip:Hide()
  return out
end

ScanLink = function(link)
  scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
  scanTip:ClearLines()
  local ok = WithCompactTooltip(function() scanTip:SetHyperlink(link) end)
  local out = ok and ReadScanTip() or nil
  if out then out.name = link:match("|h%[(.-)%]|h") end
  scanTip:Hide()
  return out
end

---------------------------------------------------------------------------
-- Bewertung
---------------------------------------------------------------------------

-- nil = noch nicht auswertbar, false = kein Upgrade, table = Upgrade
-- Ergebnis: { specs = { {tag,pct}, ... }, tag=, pct= (bester Wert) } oder false
-- Ob etwas ein Upgrade ist, entscheidet ForeverGear selbst (gruene Zeile,
-- inkl. seiner Mindestschwelle).
local function EvaluateScan(_, scan)
  if not scan or not scan.hasLines then return nil end
  local specs, seenTag = {}, {}
  for _, row in ipairs(scan.rows) do
    if row.up and not seenTag[row.tag] then
      seenTag[row.tag] = true
      specs[#specs + 1] = { tag = row.tag, pct = row.pct }
    end
  end
  if #specs == 0 then return false end

  local best = specs[1]
  for _, s in ipairs(specs) do
    if s.pct > best.pct then best = s end
  end
  return { specs = specs, tag = best.tag, pct = best.pct }
end

-- Zweiter Rueckgabewert: true, wenn ein Tooltip-Scan lief. Nur der kostet
-- etwas und zaehlt gegen das Budget pro Tick. Sonst blockieren Items, die
-- (noch) nicht bewertbar sind, jeden Tick das Budget, und alles dahinter in
-- der Liste wird nie geprueft ("pruefe 1/76" bleibt stehen).
local function Evaluate(itemKey)
  local ks = KeyString(itemKey)
  if not ks then return nil end
  local v = cache[ks]
  if v == false and negUntil[ks] and GetTime() >= negUntil[ks] then v = nil end
  if v ~= nil then return v end
  if wrongUntil[ks] and GetTime() < wrongUntil[ks] and not learnedLinks[ks] then return nil end
  -- Affix-Item, bei dem SetItemKey nur das Grund-Item lieferte: ein neuer
  -- Scan bringt erst etwas, wenn ein echter Link da ist (Mouseover oder
  -- Beispiel-Auktion). Bis dahin nur nachsehen, ohne Tooltip und Budget.
  if wrongVariant[ks] and not learnedLinks[ks] and not SampleLink(itemKey) then
    wrongUntil[ks] = GetTime() + 3
    return nil
  end

  local api = API()
  if not api then return nil end
  if not C_Item.GetItemInfo(itemKey.itemID) then
    if C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemKey.itemID) end
    return nil
  end
  local _, _, _, _, _, _, _, _, equipLoc = C_Item.GetItemInfo(itemKey.itemID)
  if equipLoc == "" then cache[ks] = false; negUntil[ks] = nil; return false end

  local scan = ScanItemKey(itemKey)
  -- Hat der Tooltip die falsche Variante erwischt (nur Grundname statt
  -- "... der Beweglichkeit"), ist das kein "kein Upgrade", sondern unbekannt.
  -- wrongUntil: nach einem erfolglosen Scan nicht jeden Tick neu versuchen
  if scan and scan.name and not scan.trusted then
    local wanted = KeyInfoName(itemKey)
    if not wanted then wrongUntil[ks] = GetTime() + 1; return nil, true end
    if scan.name ~= wanted then
      wrongVariant[ks] = wanted
      wrongUntil[ks] = GetTime() + 3
      return nil, true
    end
  end
  wrongVariant[ks] = nil
  if scan and scan.link then usedLinks[ks] = { link = scan.link, source = scan.source } end
  v = EvaluateScan(api, scan)
  if v == nil then wrongUntil[ks] = GetTime() + 1; return nil, true end
  wrongUntil[ks] = nil
  cache[ks] = v
  if v == false then
    negTries[ks] = (negTries[ks] or 0) + 1
    negUntil[ks] = negTries[ks] < NEG_RETRIES and (GetTime() + NEG_DELAY) or nil
  else
    negUntil[ks] = nil
  end
  return v, true
end

---------------------------------------------------------------------------
-- Ganze Liste + Rangfolge
---------------------------------------------------------------------------

local lastMoreRequest = 0

-- Nur bei Waffen und Ruestungen aktiv: Sucht man Traenke, Kraeuter usw.,
-- bleibt das Addon komplett passiv (keine Buttons, kein Filter, kein
-- Nachladen der Liste).
local CLASS_WEAPON = (Enum and Enum.ItemClass and Enum.ItemClass.Weapon) or 2
local CLASS_ARMOR = (Enum and Enum.ItemClass and Enum.ItemClass.Armor) or 4
local gearActive = false

IsGearKey = function(k)
  if type(k) ~= "table" or not k.itemID then return false end
  local _, _, _, equipLoc, _, classID = C_Item.GetItemInfoInstant(k.itemID)
  return (classID == CLASS_WEAPON or classID == CLASS_ARMOR) and equipLoc ~= nil and equipLoc ~= ""
end

-- true, wenn die aktuelle Ergebnisliste mindestens eine Waffe/Ruestung enthaelt
local function DetectGear()
  if not (C_AuctionHouse and C_AuctionHouse.GetBrowseResults) then return false end
  for _, res in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
    if IsGearKey(res.itemKey) then return true end
  end
  return false
end

-- Der Server liefert die Browse-Liste seitenweise; Blizzard laedt den Rest
-- erst beim Runterscrollen nach. Wir fordern ihn direkt an, damit die
-- Rangfolge ueber die ganze Liste geht.
local function RequestRemainingResults()
  if ForeverGearAHDB.fullList == false then return end
  if not (C_AuctionHouse.HasFullBrowseResults and C_AuctionHouse.RequestMoreBrowseResults) then return end
  if C_AuctionHouse.HasFullBrowseResults() then return end
  local now = GetTime()
  if now - lastMoreRequest < 1 then return end
  lastMoreRequest = now
  C_AuctionHouse.RequestMoreBrowseResults()
end

-- waiting: Affix-Items, die auf einen echten Link warten (Mouseover oder
-- Beispiel-Auktion); sie sind angesehen, aber nicht bewertbar
local stats = { total = 0, done = 0, ups = 0, waiting = 0, fresh = 0 }

local metricByKey = {} -- keyString -> bester Ranking-Wert (Staerke oder Preis-Leistung)
local specRank = {}    -- keyString -> { [tag] = Platz 1..MAX_RANK }
local upgrades = {}    -- alle Upgrades der Liste: { ks=, res=, specs=, best= }
local specCount = 0    -- wie viele Skillungen in der Liste Upgrades haben

-- Rangfolge der Top 5: standardmaessig Preis-Leistung (Prozent pro Silber),
-- weil das Addon vor allem beim Twinken mit wenig Gold benutzt wird.
-- Folgt der Sortierung, die im Seitenfenster gerade aktiv ist: steht die
-- auf "Staerke", zaehlt nur der Prozentgewinn.
local function ByStrength()
  local db = ForeverGearAHDB
  local mode = db.panelView == "shop" and db.shopSort or db.slotSort
  return mode == "pct"
end

-- Scan-Warteschlange: Rerank (4x pro Sekunde) legt fest, was als Naechstes
-- gescannt wird; ScanQueue arbeitet sie in jedem Frame ab, so lange, wie
-- das Zeitbudget reicht. So passt sich das Tempo dem Rechner an, statt
-- fest 10 Items pro Viertelsekunde zu pruefen.
local SCAN_MS_PER_FRAME = 4  -- Millisekunden Scan-Zeit pro Frame
local SCAN_MAX_PER_FRAME = 60 -- Obergrenze, falls die Zeitmessung fehlt
local scanQueue, scanPos = {}, 1

local function ScanQueue()
  if scanPos > #scanQueue then return end
  local clock = _G.debugprofilestop
  local stop = clock and (clock() + SCAN_MS_PER_FRAME)
  local scans = 0
  while scanPos <= #scanQueue do
    local k = scanQueue[scanPos]
    scanPos = scanPos + 1
    local _, scanned = Evaluate(k)
    if scanned then
      scans = scans + 1
      if scans >= SCAN_MAX_PER_FRAME or (stop and clock() >= stop) or not clock and scans >= 10 then break end
    end
  end
end

local function Rerank()
  wipe(rankByKey)
  wipe(metricByKey)
  wipe(specRank)
  wipe(upgrades)
  wipe(scanQueue)
  scanPos = 1
  stats.total, stats.done, stats.ups, stats.waiting, stats.fresh = 0, 0, 0, 0, 0
  if not C_AuctionHouse or not C_AuctionHouse.GetBrowseResults then return end
  if not gearActive then return end
  RequestRemainingResults()
  -- pro Skillung eine eigene Rangliste
  local bySpec = {} -- tag -> { {ks, pct, delta}, ... }
  local seen = {}
  -- Reihenfolge der Warteschlange, sonst kommen bei langen Listen die
  -- hinteren Items nie dran ("pruefe 12/740"):
  --   1. fresh: noch nie gescannte Items
  --   2. pending: gescannt, aber noch ohne Ergebnis (Affix ohne echten
  --      Link, Daten fehlten); billig, solange kein Link da ist
  --   3. recheck: "kein Upgrade" wird ein paar Mal nachgeprueft
  --      (NEG_RETRIES), weil ForeverGear beim ersten Tooltip nicht immer
  --      fertig gerechnet hat. Bis dahin gilt das Item als geprueft, sonst
  --      springt der Fortschritt zurueck.
  local fresh, pending, recheck = {}, {}, {}
  for _, res in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
    local ks = KeyString(res.itemKey)
    if ks and not seen[ks] and IsGearKey(res.itemKey) then
      seen[ks] = true
      local r = cache[ks]
      if r == nil and wrongUntil[ks] then
        if GetTime() >= wrongUntil[ks] then pending[#pending + 1] = res.itemKey end
      elseif r == nil then
        fresh[#fresh + 1] = res.itemKey
      elseif r == false and negUntil[ks] and GetTime() >= negUntil[ks] then
        recheck[#recheck + 1] = res.itemKey
      end
      stats.total = stats.total + 1
      if r ~= nil then stats.done = stats.done + 1 end
      if r == nil and wrongVariant[ks] then stats.waiting = stats.waiting + 1 end
      if r and r.specs then stats.ups = stats.ups + 1 end
      if r and r.specs then
        -- Preis-Leistung: Prozent Verbesserung pro Silber (guenstigstes Angebot)
        local silver = math.max((res.minPrice or 0) / 100, 1)
        local best = 0
        for _, s in ipairs(r.specs) do
          local metric = ByStrength() and s.pct or (s.pct / silver)
          if metric > best then best = metric end
          bySpec[s.tag] = bySpec[s.tag] or {}
          table.insert(bySpec[s.tag], { ks = ks, pct = s.pct, tag = s.tag, metric = metric })
        end
        metricByKey[ks] = best
        upgrades[#upgrades + 1] = { ks = ks, res = res, specs = r.specs, best = r }
      end
    end
  end
  for _, list in ipairs({ fresh, pending, recheck }) do
    for _, k in ipairs(list) do scanQueue[#scanQueue + 1] = k end
  end
  stats.fresh = #fresh
  specCount = 0
  for _ in pairs(bySpec) do specCount = specCount + 1 end
  -- Top MAX_RANK je Skillung; ist ein Item in beiden, zaehlt der bessere Platz
  for _, list in pairs(bySpec) do
    table.sort(list, function(a, b) return a.metric > b.metric end)
    for i = 1, math.min(#list, MAX_RANK) do
      local e = list[i]
      specRank[e.ks] = specRank[e.ks] or {}
      specRank[e.ks][e.tag] = i
      local cur = rankByKey[e.ks]
      if not cur or i < cur.rank or (i == cur.rank and e.metric > cur.metric) then
        rankByKey[e.ks] = { rank = i, tag = e.tag, pct = e.pct, metric = e.metric }
      end
    end
  end
end

---------------------------------------------------------------------------
-- Zeilen dekorieren
---------------------------------------------------------------------------

local nameColumnOffset

local function EnsureWidgets(row)
  if row.FGAH_Text then return end
  local holder = CreateFrame("Frame", nil, row)
  holder:SetAllPoints(row)
  holder:SetFrameLevel(row:GetFrameLevel() + 10)
  local text = holder:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  text:SetJustifyH("RIGHT")
  row.FGAH_Text = text
  local tint = row:CreateTexture(nil, "BACKGROUND", nil, 1)
  tint:SetAllPoints(row)
  row.FGAH_Tint = tint
  local bar = holder:CreateTexture(nil, "OVERLAY")
  bar:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
  bar:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
  bar:SetWidth(3)
  row.FGAH_Bar = bar
end

-- Text immer an der eigenen Zeile verankern: Zellen werden beim Scrollen
-- zwischen Zeilen getauscht.
local function PlaceText(row)
  row.FGAH_Text:ClearAllPoints()
  if ForeverGearAHDB.textInName then
    if not nameColumnOffset then
      local cell = type(row.cells) == "table" and row.cells[2]
      local rr, cr = row:GetRight(), cell and cell.GetRight and cell:GetRight()
      if rr and cr and rr > cr then nameColumnOffset = rr - cr end
    end
    row.FGAH_Text:SetPoint("RIGHT", row, "RIGHT", -((nameColumnOffset or 0) + 6), 0)
  else
    row.FGAH_Text:SetPoint("RIGHT", row, "RIGHT", -4, 0)
  end
end

-- "+11%" bzw. "Tank +11%", wenn mehrere Skillungen Upgrades haben
local function RowLabel(tag, pct)
  if specCount > 1 and tag and tag ~= "" then return ("%s +%.0f%%"):format(tag, pct) end
  return ("+%.0f%%"):format(pct)
end

local function Decorate(row)
  if not row then return end
  local data = row.rowData
  if not data and row.GetElementData then
    local ok, d = pcall(row.GetElementData, row)
    if ok then data = d end
  end
  local ks = type(data) == "table" and KeyString(data.itemKey)
  local rk = ks and rankByKey[ks]
  local enabled = ForeverGearAHDB.enabled ~= false and gearActive
  -- markiert werden nur die Top 5 je Skillung
  local show = (enabled and rk) and true or false

  if show then EnsureWidgets(row) end
  if not row.FGAH_Text then return end

  if show then
    local c = RANK_COLORS[rk.rank]
    row.FGAH_Tint:SetColorTexture(c[1], c[2], c[3], rk.rank < MAX_RANK and 0.18 or 0.10)
    row.FGAH_Bar:SetColorTexture(c[1], c[2], c[3], 1)
    PlaceText(row)
    row.FGAH_Text:SetText(RowLabel(rk.tag, rk.pct))
    row.FGAH_Text:SetTextColor(c[1], c[2], c[3])
  end
  row.FGAH_Text:SetShown(show)
  row.FGAH_Tint:SetShown(show)
  row.FGAH_Bar:SetShown(show)
end

---------------------------------------------------------------------------
-- Sichtbarkeit & Aktualisierung
---------------------------------------------------------------------------
-- Die Blizzard-Liste bleibt unangetastet; wir markieren nur Zeilen. Status
-- und Bedienung (Sortierung, Ansichten) stecken im Seitenfenster.

local RefreshList -- weiter unten definiert

-- The side window is on by default. Only /fgah panel turns it off for good
-- (ForeverGearAHDB.panelOff); its X closes it until the AH is opened again.
local panelClosed = false

local function UpdatePanelShown()
  if NS.Panel then NS.Panel:SetShown(gearActive and not panelClosed and not ForeverGearAHDB.panelOff) end
end

function NS.ClosePanel()
  panelClosed = true
  UpdatePanelShown()
end

-- Prueft, ob die aktuelle Liste Waffen/Ruestungen enthaelt.
local function UpdateGearActive()
  local now = DetectGear()
  if now == gearActive then return end
  gearActive = now
  if not now then
    wipe(rankByKey)
    wipe(metricByKey)
  end
  UpdatePanelShown()
end

-- Suche einmal wiederholen: Beispiel-Links (der echte Link eines
-- Affix-Items) liefert der Server nur mit, wenn der Client das Item schon
-- kennt. Bei der ersten Suche fehlen sie darum oft fuer die meisten
-- Affix-Items, bei einer zweiten Suche sind sie da. Wir merken uns die
-- Anfrage des Spielers und schicken sie genau einmal erneut, sobald die
-- Liste durchgeprueft ist und Affix-Items ohne Link uebrig sind. Direkt an
-- den Server, nicht ueber Blizzards Such-Button: der wuerde aus einem
-- geoeffneten Item zurueck in die Liste springen.
local lastQuery      -- letzte Browse-Anfrage (Blizzards Tabelle, nur gelesen)
local repeatArmed = false
local ownRepeat = false

local function OnBrowseQuery(query)
  if ownRepeat then ownRepeat = false; repeatArmed = false; return end
  lastQuery = query
  repeatArmed = type(query) == "table"
end

local function MaybeRepeatSearch()
  if not repeatArmed or ForeverGearAHDB.autoRepeat == false then return end
  if stats.fresh > 0 or stats.waiting == 0 then return end
  if C_AuctionHouse.HasFullBrowseResults and not C_AuctionHouse.HasFullBrowseResults()
    and ForeverGearAHDB.fullList ~= false then return end
  -- liefert der Server schon Links, klaert sich das ohne neue Anfrage
  for _, res in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
    local ks = KeyString(res.itemKey)
    if ks and wrongVariant[ks] and cache[ks] == nil and SampleLink(res.itemKey) then return end
  end
  repeatArmed = false
  ownRepeat = true
  C_AuctionHouse.SendBrowseQuery(lastQuery)
end

RefreshList = function()
  local frame = AuctionHouseFrame and AuctionHouseFrame.BrowseResultsFrame
  local list = frame and frame.ItemList
  local box = list and list.ScrollBox
  if box and box.ForEachFrame and list:IsVisible() then
    UpdateGearActive()
    Rerank()
    if gearActive then MaybeRepeatSearch() end
    box:ForEachFrame(Decorate)
    if NS.Panel then NS.Panel:Refresh() end
  end
end

local function Invalidate()
  wipe(cache)
  wipe(negTries)
  wipe(negUntil)
  RefreshList()
end

---------------------------------------------------------------------------
-- Automatischer Suchfilter fuer Waffen/Ruestungen
---------------------------------------------------------------------------
-- Waehlt man links eine Waffen- oder Ruestungskategorie, setzen wir im
-- Blizzard-Filter "Nur benutzbare" und Stufe (eigene Stufe - 5) bis eigene
-- Stufe. Das sieht man im Filter-Dropdown und kann es dort aendern. Verlaesst
-- man die Kategorie (oder schliesst das AH), stellen wir den vorherigen
-- Zustand wieder her, sofern man unsere Werte nicht selbst geaendert hat.

local AUTO_LEVEL_SPAN = 5
local autoSaved   -- Filterzustand vor unserem Eingriff
local autoApplied -- was wir gesetzt haben: { usable=, minLevel=, maxLevel= }

local function UsableFilter()
  return Enum and Enum.AuctionHouseFilter and Enum.AuctionHouseFilter.UsableOnly
end

local function IsGearCategory(list)
  if not (list and list.GetCategoryFilterData) then return false end
  local filters = list:GetCategoryFilterData()
  if type(filters) ~= "table" or #filters == 0 then return false end
  for _, flt in ipairs(filters) do
    if flt.classID ~= CLASS_WEAPON and flt.classID ~= CLASS_ARMOR then return false end
  end
  return true
end

local function UpdateClearButton()
  local bar = AuctionHouseFrame and AuctionHouseFrame.SearchBar
  if bar and bar.UpdateClearFiltersButton then pcall(bar.UpdateClearFiltersButton, bar) end
end

local function RestoreAutoFilter()
  local g = _G.g_auctionHouseFilters
  if not (autoApplied and autoSaved and g) then autoApplied, autoSaved = nil, nil; return end
  local usable = UsableFilter()
  -- nur zuruecksetzen, was noch unser Wert ist
  if usable and g.filters and g.filters[usable] == autoApplied.usable then g.filters[usable] = autoSaved.usable end
  if g.minLevel == autoApplied.minLevel and g.maxLevel == autoApplied.maxLevel then
    g.minLevel, g.maxLevel = autoSaved.minLevel, autoSaved.maxLevel
  end
  autoApplied, autoSaved = nil, nil
  UpdateClearButton()
end

local function ApplyAutoFilter()
  if ForeverGearAHDB.autoFilter == false then return end
  local g = _G.g_auctionHouseFilters
  local list = AuctionHouseFrame and AuctionHouseFrame.CategoriesList
  if not (g and g.filters) then return end
  if not IsGearCategory(list) then RestoreAutoFilter(); return end
  if autoApplied then return end -- schon gesetzt (Wechsel zwischen Gear-Kategorien)
  local usable = UsableFilter()
  local level = UnitLevel("player") or 1
  autoSaved = { usable = usable and g.filters[usable], minLevel = g.minLevel, maxLevel = g.maxLevel }
  autoApplied = { usable = true, minLevel = math.max(1, level - AUTO_LEVEL_SPAN), maxLevel = level }
  if usable then g.filters[usable] = true end
  g.minLevel, g.maxLevel = autoApplied.minLevel, autoApplied.maxLevel
  UpdateClearButton()
end

-- Schnittstelle fuer das Seitenfenster (ForeverGearAH_Panel.lua)
NS.upgrades = upgrades
NS.specRank = specRank
NS.stats = stats
NS.RANK_COLORS = RANK_COLORS
NS.MAX_RANK = MAX_RANK
function NS.IsGearActive() return gearActive end
-- Oeffnet ein Angebot wie ein Klick in der Blizzard-Liste. Ist links schon
-- ein Item offen, bricht Blizzards SetDisplayMode ab (gleicher Modus), das
-- Kauffenster wird nicht neu gezeigt und laedt die Angebote nicht nach.
-- Darum erst zurueck zur Liste, wie beim Klick auf "Zurueck".
function NS.SelectResult(res)
  local ah = AuctionHouseFrame
  if not (res and ah and ah.SelectBrowseResult) then return end
  local modes = _G.AuctionHouseFrameDisplayMode
  if modes and ah.GetDisplayMode and ah.SetDisplayMode then
    local mode = ah:GetDisplayMode()
    if mode == modes.ItemBuy or mode == modes.CommoditiesBuy then
      pcall(ah.SetDisplayMode, ah, modes.Buy)
    end
  end
  pcall(ah.SelectBrowseResult, ah, res)
end

local function Hook()
  if hooked or not AuctionHouseFrame then return end
  hooked = true
  if NS.Panel then
    NS.Panel:Create(AuctionHouseFrame)
    UpdatePanelShown()
  end
  if C_AuctionHouse.SendBrowseQuery then
    hooksecurefunc(C_AuctionHouse, "SendBrowseQuery", OnBrowseQuery)
  end
  -- Favoritensuche: keine Anfrage zum Wiederholen
  if C_AuctionHouse.SearchForFavorites then
    hooksecurefunc(C_AuctionHouse, "SearchForFavorites", function() repeatArmed = false end)
  end
  local cats = AuctionHouseFrame.CategoriesList
  if cats and cats.SetSelectedCategory then
    hooksecurefunc(cats, "SetSelectedCategory", ApplyAutoFilter)
  end
  AuctionHouseFrame:HookScript("OnHide", function()
    RestoreAutoFilter()
    panelClosed = false
    UpdatePanelShown()
    if NS.ShotsAbort then NS.ShotsAbort() end
  end)
  -- Neue Ergebnisse, Scrollen: Blizzard ruft RefreshScrollFrame, dann sofort
  -- die ersten Items pruefen, nicht erst beim naechsten Tick
  local list = AuctionHouseFrame.BrowseResultsFrame and AuctionHouseFrame.BrowseResultsFrame.ItemList
  if list and list.RefreshScrollFrame then
    hooksecurefunc(list, "RefreshScrollFrame", function() RefreshList() end)
  end
  -- Jede Zeile sofort neu dekorieren, wenn die ScrollBox sie (wieder)verwendet
  if list and list.ScrollBox and ScrollUtil and ScrollUtil.AddInitializedFrameCallback then
    ScrollUtil.AddInitializedFrameCallback(list.ScrollBox, function(_, row) Decorate(row) end, ADDON, false)
  end
  -- nachgeladene Ergebnisse / Item-Daten: gedrosselt nachziehen
  local elapsed = 0
  -- Rangfolge, Markierungen und Seitenfenster 4x pro Sekunde; gescannt
  -- wird in jedem Frame (Ergebnisse erscheinen beim naechsten Durchgang)
  AuctionHouseFrame:HookScript("OnUpdate", function(_, dt)
    elapsed = elapsed + dt
    if elapsed > 0.25 then
      elapsed = 0
      RefreshList()
    end
    if gearActive then ScanQueue() end
  end)
end

---------------------------------------------------------------------------
-- Events & Befehle
---------------------------------------------------------------------------

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("AUCTION_HOUSE_SHOW")
f:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
f:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == ADDON then
      ForeverGearAHDB = ForeverGearAHDB or { enabled = true }
      ForeverGearAHDB.valueMode = nil -- alt (<= 0.4): Preis-Leistung als Filter, jetzt Standard-Rang
      ForeverGearAHDB.suffixBonus = nil -- alt (<= 0.5.5): geratene Affix-Zuordnungen, oft falsche Stufe
      ForeverGearAHDB.onlyUpgrades = nil -- alt (<= 0.6.1): Filter-Button im AH, Liste jetzt im Seitenfenster
      ForeverGearAHDB.rankStrength = nil -- alt (<= 0.6.1): Rang-Button, folgt jetzt der Sortierung im Seitenfenster
      ForeverGearAHDB.panel = nil -- old (<= 1.0.0): "off" was also saved by the X and by typing /fgah panel to open it
      -- echte AH-Mouseover mitlesen: liefert den richtigen Link inkl. Bonus.
      -- Egal wie das AH den Tooltip fuellt: wir nehmen den Link aus den
      -- Tooltip-Daten und die Variante aus der Zeile unter der Maus.
      if TooltipDataProcessor and Enum and Enum.TooltipDataType then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
          if tip ~= GameTooltip or not data or not data.hyperlink then return end
          local list = AuctionHouseFrame and AuctionHouseFrame:IsShown()
            and AuctionHouseFrame.BrowseResultsFrame and AuctionHouseFrame.BrowseResultsFrame.ItemList
          if not (list and list.ScrollBox and list:IsVisible()) then return end
          local hovered
          list.ScrollBox:ForEachFrame(function(row)
            if not hovered and row:IsMouseOver() then hovered = row end
          end)
          local k = hovered and hovered.rowData and hovered.rowData.itemKey
          if k then Learn(k.itemID, k.itemLevel, k.itemSuffix, data.hyperlink) end
        end)
      end
      if GameTooltip.SetItemKey then
        hooksecurefunc(GameTooltip, "SetItemKey", function(tip, itemID, itemLevel, itemSuffix)
          local link
          if TooltipUtil and TooltipUtil.GetDisplayedItem then
            local ok, _, l = pcall(TooltipUtil.GetDisplayedItem, tip)
            if ok then link = l end
          end
          Learn(itemID, itemLevel, itemSuffix, link or select(2, tip:GetItem()))
        end)
      end
      if _G.ForeverGearAPI and ForeverGearAPI.RegisterCallback then
        ForeverGearAPI:RegisterCallback(ADDON, Invalidate)
      end
    elseif arg1 == "Blizzard_AuctionHouseUI" then
      Hook()
    end
  elseif event == "AUCTION_HOUSE_SHOW" then
    Hook()
    RefreshList()
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    Invalidate()
  end
end)

local function PrintScan(title, scan)
  if not scan then print(title .. ": Tooltip leer") return end
  local name = scan.link and scan.link:match("|h%[(.-)%]|h")
  print(("%s  zeilen=%d  profile=%d"):format(title, scanTip:NumLines() or 0, #scan.rows))
  print(("    Link: %s  (Quelle: %s)"):format(tostring(name), tostring(scan.source or "Link")))
  print("    roh: " .. tostring(scan.link and scan.link:gsub("|", "||")))
  for _, row in ipairs(scan.rows) do
    print(("    %s: \"%s\"  -> %s %s"):format(row.tag, tostring(row.text), tostring(row.pct), row.up and "Upgrade" or "-"))
  end
  local r = EvaluateScan(nil, scan)
  print("    Ergebnis: " .. (r and ("%s +%.0f%%"):format(r.tag, r.pct) or tostring(r)))
  -- Gegencheck ueber ForeverGears oeffentliche API (aktive Skillung)
  local api = API()
  if api and scan.link then
    local state, itemScore, cmp, reason = api:GetUpgradeState(scan.link)
    local eqName = cmp and cmp.link and cmp.link:match("|h%[(.-)%]|h")
    print(("    API: Item %s · angelegt %s (%s) · Status %s %s"):format(tostring(itemScore),
      tostring(cmp and cmp.score), tostring(eqName or (cmp and "leer") or "-"), tostring(state), tostring(reason or "")))
  end
end

SLASH_FOREVERGEARAH1 = "/fgah"
SlashCmdList.FOREVERGEARAH = function(msg)
  msg = msg or ""
  local scanLink = msg:match("^scan%s+(.+)$")
  if scanLink then
    -- /fgah scan <Shift-Klick-Link>
    PrintScan("FGAH scan", ScanLink(scanLink))
    return
  end
  local find = msg:match("^find%s+(.+)$")
  if find then
    -- /fgah find <Namensteil>: Eintraege der aktuellen AH-Liste pruefen
    find = find:lower()
    local hits = 0
    for _, res in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
      local wanted = KeyInfoName(res.itemKey) or ""
      if wanted:lower():find(find, 1, true) then
        hits = hits + 1
        local scan = ScanItemKey(res.itemKey)
        PrintScan(("FGAH %s (Nr. %s) -> Tooltip zeigt: %s"):format(wanted,
          tostring(res.itemKey.itemSuffix), tostring(scan and scan.name)), scan)
      end
    end
    print("FGAH find: " .. hits .. " Treffer")
    return
  end
  if msg == "hover" then
    -- /fgah hover: Maus auf eine AH-Zeile, dann per Makro/Tastenbind ausfuehren
    -- (oder: Zeile anklicken, Maus drauf lassen, Enter + /fgah hover)
    local link
    if TooltipUtil and TooltipUtil.GetDisplayedItem then
      local ok, _, l = pcall(TooltipUtil.GetDisplayedItem, GameTooltip)
      if ok then link = l end
    end
    link = link or select(2, GameTooltip:GetItem())
    print("FGAH hover roh: " .. tostring(link and link:gsub("|", "||")))
    local info = GameTooltip.GetTooltipData and GameTooltip:GetTooltipData()
    if info then
      print(("    typ=%s id=%s hyperlink=%s"):format(tostring(info.type), tostring(info.id),
        tostring(info.hyperlink and info.hyperlink:gsub("|", "||"))))
    end
    return
  end
  if msg == "debug" then
    local total, pending, no, up = 0, 0, 0, 0
    for _, res in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
      total = total + 1
      local ks = KeyString(res.itemKey)
      local r = ks and cache[ks]
      if r == nil then pending = pending + 1
      elseif r == false then no = no + 1
      else up = up + 1 end
    end
    print(("FGAH Liste: %d Ergebnisse, %d Upgrades, %d kein Upgrade, %d unbewertet"):format(total, up, no, pending))
    -- Affix-Items in dieser Liste: wie viele warten, bei wie vielen liefert
    -- der Server inzwischen eine Beispiel-Auktion (dann klappt der naechste Scan)
    local affix, waiting, withSample, learned = 0, 0, 0, 0
    -- bewertete Affix-Items nach Herkunft des Links; "SetItemKey" waere ein
    -- Fehler (Werte des Grund-Items bzw. falscher Stufe)
    local bySource, suspicious = {}, nil
    for _, res in ipairs(C_AuctionHouse.GetBrowseResults() or {}) do
      local k = res.itemKey
      local ks = KeyString(k)
      if ks and (k.itemSuffix or 0) ~= 0 then
        affix = affix + 1
        if wrongVariant[ks] and cache[ks] == nil then
          waiting = waiting + 1
          if SampleLink(k) then withSample = withSample + 1 end
        elseif cache[ks] ~= nil then
          local used = usedLinks[ks]
          local src = (learnedLinks[ks] and "Mouseover") or (used and used.source) or "?"
          bySource[src] = (bySource[src] or 0) + 1
          if src ~= "Mouseover" and src ~= "Beispiel-Auktion" and not suspicious then
            suspicious = ("%s -> Link %s"):format(tostring(KeyInfoName(k)),
              tostring(used and used.link and used.link:match("|h%[(.-)%]|h")))
          end
        end
      end
    end
    for _ in pairs(learnedLinks) do learned = learned + 1 end
    print(("FGAH: %d Affix-Items, %d warten auf echten Link (%d davon mit Beispiel-Auktion), %d Links per Mouseover gelernt")
      :format(affix, waiting, withSample, learned))
    local parts = {}
    for src, n in pairs(bySource) do parts[#parts + 1] = ("%s %d"):format(src, n) end
    table.sort(parts)
    print("FGAH: bewertete Affix-Items nach Quelle: " .. (#parts > 0 and table.concat(parts, ", ") or "keine"))
    if suspicious then print("FGAH: Beispiel ohne echten Link: " .. suspicious) end
    return
  end
  if msg == "pos" then
    ForeverGearAHDB.textInName = not ForeverGearAHDB.textInName
    print(L["FGAH: label "] .. (ForeverGearAHDB.textInName and L["in the name column"] or L["in the Available column"]))
    RefreshList()
    return
  end
  if msg == "repeat" then
    ForeverGearAHDB.autoRepeat = ForeverGearAHDB.autoRepeat == false
    print(L["FGAH: repeat the search once when affix items stay without a link: "]
      .. (ForeverGearAHDB.autoRepeat and L["on"] or L["off"]))
    return
  end
  if msg == "full" then
    ForeverGearAHDB.fullList = ForeverGearAHDB.fullList == false
    print(L["FGAH: load the whole list automatically: "] .. (ForeverGearAHDB.fullList and L["on"] or L["off"]))
    return
  end
  local reserve = msg:match("^reserve%s+(%d+)$")
  if reserve then
    ForeverGearAHDB.reserve = tonumber(reserve)
    print((L["FGAH: the shopping list leaves %dg in your bags"]):format(ForeverGearAHDB.reserve))
    if NS.Panel then NS.Panel:Refresh() end
    return
  end
  if msg == "panel" then
    -- only a window the player can see is turned off: typed to open it, the
    -- command must never do the opposite
    if NS.Panel and NS.Panel:IsVisible() then
      ForeverGearAHDB.panelOff = true
      UpdatePanelShown()
      print(L["FGAH: side window off. /fgah panel brings it back."])
      return
    end
    ForeverGearAHDB.panelOff = nil
    panelClosed = false
    UpdatePanelShown()
    if NS.Panel and NS.Panel:IsVisible() then
      print(L["FGAH: side window on"])
    else
      print(L["FGAH: side window on. It appears in the auction house after a search for weapons or armor."])
    end
    return
  end
  if msg == "filter" then
    ForeverGearAHDB.autoFilter = ForeverGearAHDB.autoFilter == false
    if not ForeverGearAHDB.autoFilter then RestoreAutoFilter() end
    print(L["FGAH: auto filter (usable, level -%d) for weapons and armor: "]:format(AUTO_LEVEL_SPAN)
      .. (ForeverGearAHDB.autoFilter and L["on"] or L["off"]))
    return
  end
  if msg == "shots" then
    -- /fgah shots: Bilder fuer die Galerie (Shots.lua)
    if NS.TakeShots then NS.TakeShots() end
    return
  end
  if msg == "reset" then
    Invalidate()
    print(L["FGAH: cache cleared"])
    return
  end
  ForeverGearAHDB.enabled = not ForeverGearAHDB.enabled
  print("|cff33ff99ForeverGear AH|r: " .. (ForeverGearAHDB.enabled and L["on"] or L["off"]))
  RefreshList()
end
