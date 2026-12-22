-- ForeverGear AH: Seitenfenster rechts neben dem Auktionshaus.
--
-- Zwei Ansichten ueber dieselben Daten (NS.upgrades aus ForeverGearAH.lua),
-- beide als Tabelle mit festen Spalten: Item | Gewinn | Preis | pro Gold.
--   * "Je Slot":       je Slot eine Kopfzeile (was du traegst, wie viele
--                      Angebote), darunter die besten Angebote nach
--                      Preis-Leistung oder Staerke; aufklappbar.
--   * "Einkaufsliste": alle Upgrades; je Slot wird das lohnendste vorgemerkt,
--                      bis das Gold im Beutel (minus Reserve) verbraucht ist.
-- Klick auf ein Angebot oeffnet es im AH wie ein Klick in der Blizzard-Liste.

local _, NS = ...
local L = NS.L

local Panel = {}
NS.Panel = Panel

local PANEL_WIDTH = 500
local ROW, ROW_HEAD, ROW_COLS = 20, 24, 18
local SHOW_ROWS = 3   -- Angebote je Slot, immer sichtbar
local MAX_ROWS = 15   -- aufgeklappt

-- Spalten (rechte Kante, Breite) relativ zur rechten Zeilenkante
local COL_VALUE = { -4, 58 }
local COL_PRICE = { -66, 86 }
local COL_GAIN = { -156, 74 }
local NAME_RIGHT = -234

local GOLD = { 1, 0.82, 0 }

-- equipLoc -> Slot (Name, Gruppe, Reihenfolge, Inventarslots fuer "traegst")
local SLOTS = {
  INVTYPE_HEAD = { L["Head"], 1, 1, { 1 } },
  INVTYPE_SHOULDER = { L["Shoulders"], 1, 2, { 3 } },
  INVTYPE_CLOAK = { L["Back"], 1, 3, { 15 } },
  INVTYPE_CHEST = { L["Chest"], 1, 4, { 5 } },
  INVTYPE_ROBE = { L["Chest"], 1, 4, { 5 } },
  INVTYPE_WRIST = { L["Wrists"], 1, 5, { 9 } },
  INVTYPE_HAND = { L["Hands"], 1, 6, { 10 } },
  INVTYPE_WAIST = { L["Waist"], 1, 7, { 6 } },
  INVTYPE_LEGS = { L["Legs"], 1, 8, { 7 } },
  INVTYPE_FEET = { L["Feet"], 1, 9, { 8 } },
  INVTYPE_NECK = { L["Neck"], 2, 10, { 2 } },
  INVTYPE_FINGER = { L["Finger"], 2, 11, { 11, 12 } },
  INVTYPE_TRINKET = { L["Trinket"], 2, 12, { 13, 14 } },
  INVTYPE_2HWEAPON = { L["Two-Hand"], 3, 13, { 16 } },
  INVTYPE_WEAPON = { L["One-Hand"], 3, 14, { 16, 17 } },
  INVTYPE_WEAPONMAINHAND = { L["Main Hand"], 3, 15, { 16 } },
  INVTYPE_WEAPONOFFHAND = { L["Off Hand"], 3, 16, { 17 } },
  INVTYPE_SHIELD = { L["Off Hand"], 3, 16, { 17 } },
  INVTYPE_HOLDABLE = { L["Off Hand"], 3, 16, { 17 } },
  INVTYPE_RANGED = { L["Ranged"], 3, 17, { 18 } },
  INVTYPE_RANGEDRIGHT = { L["Ranged"], 3, 17, { 18 } },
  INVTYPE_THROWN = { L["Ranged"], 3, 17, { 18 } },
  INVTYPE_RELIC = { L["Relic"], 3, 18, { 18 } },
}

local frame, scroll, content, statusText
local viewButtons, filterButtons, slotSortButtons, shopSortButtons = {}, {}, {}, {}
local budgetFrame, actionButton, colHeader
local rows = {}
local expanded = {}  -- Slotname -> true
local manual = {}    -- keyString -> true/false (eigener Haken in der Einkaufsliste)
local lastSignature

local function DB() return ForeverGearAHDB end

---------------------------------------------------------------------------
-- Daten aufbereiten
---------------------------------------------------------------------------

local pendingInfo = false -- Item-Daten fehlten beim Zeichnen: beim naechsten Tick neu zeichnen

local function QualityColor(q)
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

-- Name, Farbe (r, g, b) und Icon eines Angebots. Reihenfolge:
--   1) AH-Daten zur Variante, 2) Beispiel-Link (Name + Farbe stehen im Link),
--   3) Item-Cache. Das Icon kommt notfalls sofort aus GetItemInfoInstant.
-- Fehlt der Name, werden die Daten angefordert und spaeter neu gezeichnet.
local function ItemInfo(res)
  local k = res.itemKey
  local name, quality, icon
  if C_AuctionHouse.GetItemKeyInfo then
    local ok, info = pcall(C_AuctionHouse.GetItemKeyInfo, k)
    if ok and info then name, quality, icon = info.itemName, info.quality, info.iconFileID end
  end
  local r, g, b
  if not name and NS.LinkFor then
    local link = NS.LinkFor(k)
    if link then
      name = link:match("|h%[(.-)%]|h")
      local hex = link:match("|c%x%x(%x%x%x%x%x%x)")
      if hex then
        r, g, b = tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
      else
        -- neues Format "|cnIQ2:" = Qualitaet 2
        quality = quality or tonumber(link:match("|cnIQ(%d+):"))
      end
    end
  end
  if not name then
    local n, _, q, _, _, _, _, _, _, tex = C_Item.GetItemInfo(k.itemID)
    name, quality, icon = n, quality or q, icon or tex
  end
  if not icon then
    local _, _, _, _, tex = C_Item.GetItemInfoInstant(k.itemID)
    icon = tex
  end
  if not name then
    pendingInfo = true
    if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, k.itemID) end
    name = "…"
  end
  if not r then r, g, b = QualityColor(quality or 1) end
  return name, r, g, b, icon or 134400
end

local function Equipped(slot)
  for _, inv in ipairs(slot[4]) do
    local link = GetInventoryItemLink("player", inv)
    if link then return link:match("|h%[(.-)%]|h") end
  end
end

local function Money(copper)
  copper = copper or 0
  if GetMoneyString then
    local ok, s = pcall(GetMoneyString, copper - copper % 100, true) -- Kupfer weglassen
    if ok and s then return s end
  end
  return ("%dg %ds"):format(math.floor(copper / 10000), math.floor(copper / 100) % 100)
end

local function SpecTags()
  local seen, tags = {}, {}
  for _, u in ipairs(NS.upgrades) do
    for _, s in ipairs(u.specs) do
      if not seen[s.tag] then seen[s.tag] = true; tags[#tags + 1] = s.tag end
    end
  end
  table.sort(tags)
  return tags
end

-- staerkster Gewinn je Item fuer den Skillungsfilter (nil = passt nicht)
local function BestSpec(u, tag)
  local best
  for _, s in ipairs(u.specs) do
    if (not tag or s.tag == tag) and (not best or s.pct > best.pct) then best = s end
  end
  return best
end

local function Gold(u) return math.max((u.res.minPrice or 0) / 10000, 0.01) end

-- Alle Upgrades je Slot; jeder Eintrag: { u, spec, pct, value (% pro Gold) }
local function BySlot(tag, sortMode)
  local slots = {}
  for _, u in ipairs(NS.upgrades) do
    local _, _, _, equipLoc = C_Item.GetItemInfoInstant(u.res.itemKey.itemID)
    local slot = SLOTS[equipLoc]
    local spec = slot and BestSpec(u, tag)
    if spec then
      local e = slots[slot[1]]
      if not e then
        e = { slot = slot, list = {} }
        slots[slot[1]] = e
      end
      e.list[#e.list + 1] = { u = u, spec = spec, pct = spec.pct, value = spec.pct / Gold(u), slot = slot }
    end
  end
  local ordered = {}
  for _, e in pairs(slots) do
    local bestValue
    for _, c in ipairs(e.list) do
      if not bestValue or c.value > bestValue.value then bestValue = c end
    end
    bestValue.bestValue = true
    table.sort(e.list, function(a, b)
      if sortMode == "pct" then
        if a.pct ~= b.pct then return a.pct > b.pct end
        return a.value > b.value
      end
      if a.value ~= b.value then return a.value > b.value end
      return a.pct > b.pct
    end)
    ordered[#ordered + 1] = e
  end
  table.sort(ordered, function(a, b) return a.slot[3] < b.slot[3] end)
  return ordered
end

---------------------------------------------------------------------------
-- Zeilen (ein Pool, drei Arten: Slot-Kopf, Angebot, "weitere")
---------------------------------------------------------------------------

local function Cell(row, col, template)
  local fs = row:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  fs:SetJustifyH("RIGHT")
  fs:SetWordWrap(false)
  fs:SetPoint("RIGHT", row, "RIGHT", col[1], 0)
  fs:SetWidth(col[2])
  return fs
end

local function GetRow(i)
  local row = rows[i]
  if row then return row end
  row = CreateFrame("Button", nil, content)
  row:RegisterForClicks("LeftButtonUp")
  row.bg = row:CreateTexture(nil, "BACKGROUND")
  row.bg:SetAllPoints()
  row.hl = row:CreateTexture(nil, "HIGHLIGHT")
  row.hl:SetAllPoints()
  row.hl:SetColorTexture(1, 0.82, 0, 0.10)
  row.bar = row:CreateTexture(nil, "ARTWORK")
  row.bar:SetPoint("TOPLEFT"); row.bar:SetPoint("BOTTOMLEFT")
  row.bar:SetWidth(3)
  row.line = row:CreateTexture(nil, "BORDER")
  row.line:SetPoint("BOTTOMLEFT"); row.line:SetPoint("BOTTOMRIGHT")
  row.line:SetHeight(1)
  row.check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
  row.check:SetSize(20, 20)
  row.check:SetPoint("LEFT", 4, 0)
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(16, 16)
  row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
  row.extra = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  row.extra:SetJustifyH("LEFT"); row.extra:SetWordWrap(false)
  row.gain = Cell(row, COL_GAIN)
  row.price = Cell(row, COL_PRICE)
  row.value = Cell(row, COL_VALUE)
  row:SetScript("OnEnter", function(self)
    if not self.res then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    -- wie Blizzards eigene Liste (AuctionHouseUtil.SetAuctionHouseTooltip):
    -- zuerst ein echter Link mit Affix (Beispiel-Auktion, sonst der Link, mit
    -- dem das Addon bewertet hat). SetItemKey ist nur der Notnagel und zeigt
    -- auf Forever oft nur das Grund-Item.
    local k = self.res.itemKey
    local link = NS.LinkFor and NS.LinkFor(k)
    if link then
      pcall(GameTooltip.SetHyperlink, GameTooltip, link, nil, nil, true) -- Haendlerpreis aus, wie Blizzard
    else
      local reqLevel
      if C_AuctionHouse.GetItemKeyRequiredLevel then
        local ok, lvl = pcall(C_AuctionHouse.GetItemKeyRequiredLevel, k)
        if ok then reqLevel = lvl end
      end
      pcall(GameTooltip.SetItemKey, GameTooltip, k.itemID, k.itemLevel or 0, k.itemSuffix or 0, reqLevel)
    end
    GameTooltip:AddLine(L["Click: open in the auction house"], 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", GameTooltip_Hide)
  rows[i] = row
  return row
end

local function ResetRow(row)
  row.res = nil
  row:SetScript("OnClick", nil)
  row:SetAlpha(1)
  row.bg:Hide(); row.bar:Hide(); row.line:Hide(); row.hl:Show()
  row.check:Hide(); row.check:SetScript("OnClick", nil)
  row.icon:Hide()
  for _, fs in ipairs({ row.name, row.extra, row.gain, row.price, row.value }) do
    fs:SetText(""); fs:SetTextColor(1, 1, 1)
  end
  row.name:SetFontObject("GameFontHighlightSmall")
  row.gain:SetFontObject("GameFontHighlightSmall")
end

local function Place(row, y, height)
  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -y)
  row:SetPoint("RIGHT", content, "RIGHT", 0, 0)
  row:SetHeight(height)
  row:Show()
  return y + height
end

-- Kopfzeile je Slot: "Kopf   traegst: Bogenschuetzen-Kappe ...    24 Angebote"
local function SlotHeader(i, y, slotName, equipped, count)
  local row = GetRow(i)
  ResetRow(row)
  row.hl:Hide()
  row.bg:SetColorTexture(1, 1, 1, 0.04); row.bg:Show()
  row.line:SetColorTexture(1, 0.82, 0, 0.30); row.line:Show()
  row.name:SetFontObject("GameFontNormal")
  row.name:ClearAllPoints()
  row.name:SetPoint("LEFT", 8, 0)
  row.name:SetText(slotName)
  row.extra:ClearAllPoints()
  row.extra:SetPoint("LEFT", row.name, "RIGHT", 10, 0)
  row.extra:SetPoint("RIGHT", row, "RIGHT", -90, 0)
  row.extra:SetText(equipped and (L["wearing: "] .. equipped) or L["slot is empty"])
  row.value:SetWidth(84)
  row.value:SetText(count == 1 and L["1 offer"] or (count .. L[" offers"]))
  row.value:SetTextColor(0.6, 0.6, 0.6)
  return Place(row, y, ROW_HEAD)
end

-- Angebot als Tabellenzeile
-- opts: c (Eintrag aus BySlot), showSpec, slotLabel, check = { on=, onClick= }, dim
local function OfferRow(i, y, opts)
  local row = GetRow(i)
  ResetRow(row)
  local c = opts.c
  local name, nr, ng, nb, icon = ItemInfo(c.u.res)
  row.value:SetWidth(COL_VALUE[2])
  row.line:SetColorTexture(1, 1, 1, 0.04); row.line:Show()
  -- Rangfarbe (Top 5 je Skillung) als schmaler Balken links
  local rank = NS.specRank[c.u.ks] and NS.specRank[c.u.ks][c.spec.tag]
  if rank then
    local col = NS.RANK_COLORS[rank]
    row.bar:SetColorTexture(col[1], col[2], col[3], 1); row.bar:Show()
  end
  local x = 10
  if opts.check then
    row.check:Show()
    row.check:SetChecked(opts.check.on)
    row.check:SetScript("OnClick", opts.check.onClick)
    x = 28
  end
  if opts.slotLabel then
    row.extra:ClearAllPoints()
    row.extra:SetPoint("LEFT", x, 0)
    row.extra:SetWidth(70)
    row.extra:SetText(opts.slotLabel)
    x = x + 74
  end
  row.icon:SetTexture(icon); row.icon:Show()
  row.icon:ClearAllPoints(); row.icon:SetPoint("LEFT", x, 0)
  row.name:ClearAllPoints()
  row.name:SetPoint("LEFT", x + 20, 0)
  row.name:SetPoint("RIGHT", row, "RIGHT", NAME_RIGHT, 0)
  row.name:SetText(name)
  row.name:SetTextColor(nr, ng, nb)
  row.gain:SetText(opts.showSpec and ("%s +%.0f%%"):format(c.spec.tag, c.pct) or ("+%.0f%%"):format(c.pct))
  row.gain:SetTextColor(0.25, 1, 0.25)
  row.price:SetText(Money(c.u.res.minPrice))
  row.value:SetText(("+%.1f%%"):format(c.value))
  if c.bestValue then row.value:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) else row.value:SetTextColor(0.6, 0.6, 0.6) end
  -- Twinks haben selten viel Gold: was nicht bezahlbar ist, tritt zurueck
  local tooExpensive = GetMoney and (c.u.res.minPrice or 0) > GetMoney()
  if tooExpensive then row.price:SetTextColor(1, 0.3, 0.3) end
  if opts.dim or tooExpensive then row:SetAlpha(0.55) end
  row.res = c.u.res
  row:SetScript("OnClick", function(self) NS.SelectResult(self.res) end)
  return Place(row, y, ROW)
end

local function ToggleRow(i, y, text, onClick)
  local row = GetRow(i)
  ResetRow(row)
  row.name:SetFontObject("GameFontNormalSmall")
  row.name:ClearAllPoints()
  row.name:SetPoint("LEFT", 30, 0)
  row.name:SetText(text)
  row.name:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
  row:SetScript("OnClick", onClick)
  return Place(row, y, ROW)
end

---------------------------------------------------------------------------
-- Ansicht "Je Slot"
---------------------------------------------------------------------------

local function RenderSlots(multiSpec)
  local n, y = 0, 0
  local slots = BySlot(DB().panelSpec, DB().slotSort or "value")
  for _, e in ipairs(slots) do
    local slotName = e.slot[1]
    n = n + 1
    y = SlotHeader(n, y, slotName, Equipped(e.slot), #e.list)
    local limit = expanded[slotName] and MAX_ROWS or SHOW_ROWS
    local shown = math.min(#e.list, limit)
    for i = 1, shown do
      n = n + 1
      y = OfferRow(n, y, { c = e.list[i], showSpec = multiSpec })
    end
    local hidden = #e.list - shown
    if hidden > 0 or (expanded[slotName] and #e.list > SHOW_ROWS) then
      n = n + 1
      y = ToggleRow(n, y, hidden > 0 and (L["+ show %d more"]):format(hidden) or L["show less"], function()
        expanded[slotName] = not expanded[slotName] or nil
        lastSignature = nil
        Panel:Refresh()
      end)
    end
    y = y + 6 -- Luft zwischen den Slots
  end
  return n, y, #slots
end

---------------------------------------------------------------------------
-- Ansicht "Einkaufsliste"
---------------------------------------------------------------------------

-- Alle Upgrades; automatisch vorgemerkt wird je Slot nur das lohnendste,
-- bis das Gold (minus Reserve) aufgebraucht ist. Haken von Hand gehen immer.
local function ShoppingList()
  local list = {}
  for _, e in ipairs(BySlot(nil, "value")) do
    for _, c in ipairs(e.list) do list[#list + 1] = c end
  end
  local mode = DB().shopSort or "value"
  table.sort(list, function(a, b)
    if mode == "pct" and a.pct ~= b.pct then return a.pct > b.pct end
    if mode == "slot" and a.slot[3] ~= b.slot[3] then return a.slot[3] < b.slot[3] end
    return a.value > b.value
  end)
  -- Vormerken immer nach Preis-Leistung, unabhaengig von der Anzeige-Sortierung
  local byValue = {}
  for i, c in ipairs(list) do byValue[i] = c end
  table.sort(byValue, function(a, b) return a.value > b.value end)
  local money = GetMoney and GetMoney() or 0
  local left = money - (DB().reserve or 0) * 10000
  local total, picked = 0, 0
  for _, c in ipairs(byValue) do
    local price = c.u.res.minPrice or 0
    local on = manual[c.u.ks]
    if on == nil then on = c.bestValue and price <= left end
    c.on = on and true or false
    if c.on then
      left = left - price
      total = total + price
      picked = picked + 1
    end
  end
  return list, total, picked, money
end

local function RenderShopping(multiSpec)
  local list, total, picked, money = ShoppingList()
  budgetFrame.sum:SetText((L["Marked: %d  %s"]):format(picked, Money(total)))
  budgetFrame.money:SetText(L["In your bags: "] .. Money(money)
    .. ((DB().reserve or 0) > 0 and (L["  ·  Reserve %dg"]):format(DB().reserve) or ""))
  local w = budgetFrame.track:GetWidth() or 1
  local frac = money > 0 and math.min(total / money, 1) or 0
  budgetFrame.fill:SetWidth(math.max(w * frac, 1))
  budgetFrame.fill:SetShown(frac > 0)
  local n, y = 0, 0
  local firstOn
  for _, c in ipairs(list) do
    local ks = c.u.ks
    n = n + 1
    y = OfferRow(n, y, {
      c = c, showSpec = multiSpec, slotLabel = c.slot[1], dim = not c.on,
      check = { on = c.on, onClick = function(self)
        manual[ks] = self:GetChecked() and true or false
        lastSignature = nil
        Panel:Refresh()
      end },
    })
    if c.on and not firstOn then firstOn = c.u.res end
  end
  actionButton.res = firstOn
  actionButton:SetEnabled(firstOn ~= nil)
  return n, y, #list
end

---------------------------------------------------------------------------
-- Aufbau
---------------------------------------------------------------------------

local function StyleToggle(btn, on)
  local fs = btn:GetFontString()
  if fs then
    if on then fs:SetTextColor(1, 1, 1) else fs:SetTextColor(1, 0.82, 0) end
  end
  if on then btn:LockHighlight() else btn:UnlockHighlight() end
end

local function MakeButton(parent, text, width)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  return b
end

local function UpdateControls(tags)
  local view = DB().panelView or "slots"
  StyleToggle(viewButtons.slots, view == "slots")
  StyleToggle(viewButtons.shop, view == "shop")
  for _, b in ipairs(slotSortButtons) do
    b:SetShown(view == "slots")
    StyleToggle(b, (DB().slotSort or "value") == b.mode)
  end
  for _, b in ipairs(shopSortButtons) do
    b:SetShown(view == "shop")
    StyleToggle(b, (DB().shopSort or "value") == b.mode)
  end
  -- Skillungsfilter nur, wenn es mehr als eine Skillung gibt
  local spec = DB().panelSpec
  if spec and not tContains(tags, spec) then spec = nil; DB().panelSpec = nil end
  local multi = #tags > 1
  for i, b in ipairs(filterButtons) do
    local tag = i > 1 and tags[i - 1] or nil
    local show = view == "slots" and multi and (i == 1 or tag ~= nil)
    b:SetShown(show)
    if show then
      b.tag = tag
      b:SetText(tag or L["All"])
      StyleToggle(b, spec == tag)
    end
  end
  budgetFrame:SetShown(view == "shop")
  actionButton:SetShown(view == "shop")
  colHeader.slot:SetShown(view == "shop")
  colHeader.name:ClearAllPoints()
  colHeader.name:SetPoint("LEFT", view == "shop" and 122 or 30, 0)
  local top = view == "shop" and -46 or -4
  colHeader:ClearAllPoints()
  colHeader:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT", 4, top)
  colHeader:SetPoint("RIGHT", frame.Inset, "RIGHT", -26, 0)
  scroll:ClearAllPoints()
  scroll:SetPoint("TOPLEFT", frame.Inset, "TOPLEFT", 4, top - ROW_COLS)
  scroll:SetPoint("BOTTOMRIGHT", frame.Inset, "BOTTOMRIGHT", -26, 4)
end

local function ButtonRow(list, defs, onClick)
  for i, def in ipairs(defs) do
    local b = MakeButton(frame, def[2], def[3])
    b.mode = def[1]
    if i == 1 then b:SetPoint("TOPLEFT", 12, -58) else b:SetPoint("LEFT", list[i - 1], "RIGHT", 4, 0) end
    b:SetScript("OnClick", onClick)
    list[i] = b
  end
end

function Panel:Create(parent)
  if frame then return end
  frame = CreateFrame("Frame", "ForeverGearAHPanel", parent, "ButtonFrameTemplate")
  frame:SetWidth(PANEL_WIDTH)
  frame:SetPoint("TOPLEFT", parent, "TOPRIGHT", 2, 0)
  frame:SetPoint("BOTTOMLEFT", parent, "BOTTOMRIGHT", 2, 0)
  if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(frame) end
  if ButtonFrameTemplate_HideButtonBar then ButtonFrameTemplate_HideButtonBar(frame) end
  if frame.SetTitle then frame:SetTitle("ForeverGear") elseif frame.TitleText then frame.TitleText:SetText("ForeverGear") end
  if frame.CloseButton then
    frame.CloseButton:SetScript("OnClick", function()
      NS.ClosePanel()
      print(L["FGAH: side window closed, it is back the next time you open the auction house. /fgah panel brings it back right away."])
    end)
  end
  frame.Inset:ClearAllPoints()
  frame.Inset:SetPoint("TOPLEFT", 8, -88)
  frame.Inset:SetPoint("BOTTOMRIGHT", -6, 34)

  -- Ansicht
  viewButtons.slots = MakeButton(frame, L["Per slot"], 120)
  viewButtons.slots:SetPoint("TOPLEFT", 12, -30)
  viewButtons.shop = MakeButton(frame, L["Shopping list"], 120)
  viewButtons.shop:SetPoint("LEFT", viewButtons.slots, "RIGHT", 4, 0)
  for key, b in pairs(viewButtons) do
    b:SetScript("OnClick", function()
      DB().panelView = key
      lastSignature = nil
      Panel:Refresh()
    end)
  end

  -- Sortierung "Je Slot"
  ButtonRow(slotSortButtons, { { "value", L["Value"], 120 }, { "pct", L["Strength"], 90 } }, function(self)
    DB().slotSort = self.mode
    lastSignature = nil
    Panel:Refresh()
  end)
  -- Sortierung Einkaufsliste
  ButtonRow(shopSortButtons, { { "value", L["Value"], 120 }, { "pct", L["Strength"], 90 }, { "slot", L["By slot"], 90 } },
    function(self)
      DB().shopSort = self.mode
      lastSignature = nil
      Panel:Refresh()
    end)

  -- Skillungsfilter rechts ("Alle" + bis zu 3 Skillungen), nur bei mehreren Skillungen
  for i = 1, 4 do
    local b = MakeButton(frame, "", i == 1 and 50 or 70)
    if i == 1 then b:SetPoint("TOPRIGHT", -232, -58) else b:SetPoint("LEFT", filterButtons[i - 1], "RIGHT", 4, 0) end
    b:SetScript("OnClick", function(self)
      DB().panelSpec = self.tag
      lastSignature = nil
      Panel:Refresh()
    end)
    filterButtons[i] = b
  end

  -- Budget (nur Einkaufsliste)
  budgetFrame = CreateFrame("Frame", nil, frame.Inset)
  budgetFrame:SetPoint("TOPLEFT", 8, -6)
  budgetFrame:SetPoint("TOPRIGHT", -8, -6)
  budgetFrame:SetHeight(36)
  budgetFrame.sum = budgetFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  budgetFrame.sum:SetPoint("TOPLEFT")
  budgetFrame.money = budgetFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  budgetFrame.money:SetPoint("TOPRIGHT", 0, -2)
  budgetFrame.track = budgetFrame:CreateTexture(nil, "BACKGROUND")
  budgetFrame.track:SetPoint("BOTTOMLEFT", 0, 4)
  budgetFrame.track:SetPoint("BOTTOMRIGHT", 0, 4)
  budgetFrame.track:SetHeight(8)
  budgetFrame.track:SetColorTexture(0, 0, 0, 0.6)
  budgetFrame.fill = budgetFrame:CreateTexture(nil, "ARTWORK")
  budgetFrame.fill:SetPoint("TOPLEFT", budgetFrame.track, "TOPLEFT")
  budgetFrame.fill:SetPoint("BOTTOMLEFT", budgetFrame.track, "BOTTOMLEFT")
  budgetFrame.fill:SetColorTexture(1, 0.82, 0, 0.9)

  -- Spaltenkoepfe (bleiben beim Scrollen stehen)
  colHeader = CreateFrame("Frame", nil, frame.Inset)
  colHeader:SetHeight(ROW_COLS)
  local function head(text, col, left)
    local fs = colHeader:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    fs:SetText(text)
    if col then
      fs:SetJustifyH("RIGHT"); fs:SetPoint("RIGHT", colHeader, "RIGHT", col[1], 0); fs:SetWidth(col[2])
    else
      fs:SetPoint("LEFT", left or 0, 0)
    end
    return fs
  end
  colHeader.slot = head(L["Slot"], nil, 28)
  colHeader.name = head(L["Offer"], nil, 30)
  head(L["Gain"], COL_GAIN)
  head(L["Price"], COL_PRICE)
  head(L["per gold"], COL_VALUE)
  local hl = colHeader:CreateTexture(nil, "BORDER")
  hl:SetPoint("BOTTOMLEFT"); hl:SetPoint("BOTTOMRIGHT"); hl:SetHeight(1)
  hl:SetColorTexture(1, 1, 1, 0.12)

  -- Liste
  scroll = CreateFrame("ScrollFrame", "ForeverGearAHPanelScroll", frame.Inset, "UIPanelScrollFrameTemplate")
  content = CreateFrame("Frame", nil, scroll)
  content:SetSize(PANEL_WIDTH - 44, 1)
  scroll:SetScrollChild(content)

  statusText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  statusText:SetPoint("BOTTOMLEFT", 14, 12)
  actionButton = MakeButton(frame, L["Buy next"], 130)
  actionButton:SetPoint("BOTTOMRIGHT", -10, 7)
  actionButton:SetScript("OnClick", function(self) NS.SelectResult(self.res) end)

  frame:Hide()
end

function Panel:IsVisible() return frame ~= nil and frame:IsVisible() end

function Panel:SetShown(show)
  if not frame then return end
  show = show and true or false
  if frame:IsShown() == show then return end
  frame:SetShown(show)
  if show then lastSignature = nil; self:Refresh() end
end

-- Neu zeichnen nur, wenn sich Daten, Ansicht oder Gold geaendert haben
local function Signature()
  local db = DB()
  local parts = { db.panelView or "slots", tostring(db.panelSpec), db.shopSort or "value", db.slotSort or "value",
                  db.reserve or 0, GetMoney and GetMoney() or 0, NS.stats.done, NS.stats.total, NS.stats.waiting or 0 }
  for _, u in ipairs(NS.upgrades) do
    local r, t = NS.specRank[u.ks], {}
    for tag, rank in pairs(r or {}) do t[#t + 1] = tag .. rank end
    table.sort(t)
    parts[#parts + 1] = u.ks .. "=" .. table.concat(t, ",") .. "@" .. tostring(u.res.minPrice)
  end
  for k in pairs(expanded) do parts[#parts + 1] = "x" .. k end
  for k, v in pairs(manual) do parts[#parts + 1] = "m" .. k .. tostring(v) end
  return table.concat(parts, "|")
end

function Panel:Refresh()
  if not (frame and frame:IsShown()) then return end
  local sig = Signature()
  if sig == lastSignature then return end
  lastSignature = sig
  pendingInfo = false
  local tags = SpecTags()
  UpdateControls(tags)
  local multiSpec = #tags > 1
  local view = DB().panelView or "slots"
  local n, height, count
  if view == "shop" then n, height, count = RenderShopping(multiSpec) else n, height, count = RenderSlots(multiSpec) end
  for i = n + 1, #rows do rows[i]:Hide() end
  content:SetHeight(math.max(height, 1))
  local s = NS.stats
  -- angesehen: bewertet oder Affix-Item, das auf einen echten Link wartet
  local seen = s.done + (s.waiting or 0)
  local txt
  if #NS.upgrades == 0 and seen >= s.total then
    txt = L["No upgrades in this search"]
  else
    txt = (L["%d upgrades in %d slots"]):format(#NS.upgrades, view == "shop" and #BySlot(nil, "value") or count)
  end
  if seen < s.total then txt = txt .. (L[" · checking %d/%d"]):format(seen, s.total) end
  if (s.waiting or 0) > 0 then txt = txt .. (L[" · %d with affix pending"]):format(s.waiting) end
  statusText:SetText(txt)
  -- fehlten Item-Daten, beim naechsten Tick (0,25 s) erneut zeichnen
  if pendingInfo then lastSignature = nil end
end
