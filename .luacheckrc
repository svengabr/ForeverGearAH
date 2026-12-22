-- luacheck config: every WoW global the addon touches must be listed here,
-- so a typo or an accidental global fails CI instead of erroring in the client.
std = "lua51"
max_line_length = false
exclude_files = { ".luacheckrc", "tests/**" }

-- methods declared with ':' get an implicit self that is often unused or shadowed by callbacks
ignore = { "212/self", "432/self" }

globals = {
  "ForeverGearAHDB",
  "SLASH_FOREVERGEARAH1",
  "SlashCmdList",
}

read_globals = {
  "AuctionHouseFrame",
  "ButtonFrameTemplate_HideButtonBar",
  "ButtonFrameTemplate_HidePortrait",
  "C_AuctionHouse",
  "C_Item",
  "C_Timer",
  "CreateFrame",
  "Enum",
  "ForeverGearAPI",
  "GameTooltip",
  "GameTooltip_Hide",
  "GetInventoryItemLink",
  "GetLocale",
  "GetMoney",
  "GetMoneyString",
  "GetTime",
  "hooksecurefunc",
  "ITEM_QUALITY_COLORS",
  "ScrollUtil",
  "tContains",
  "TooltipDataProcessor",
  "TooltipUtil",
  "UIParent",
  "UnitLevel",
  "wipe",
  "WorldFrame",
}
