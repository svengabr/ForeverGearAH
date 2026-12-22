-- Checks Locale.lua against the texts the code uses, run outside the game.
-- Usage (from the repo root): luajit tests/locale_test.lua
-- Every L["..."] in the code needs a German text with the same placeholders, and no German text may be left over.

local failed = false
local function check(ok, what)
  if not ok then failed = true; print("FAIL: " .. what) end
end
local function Load(locale)
  GetLocale = function() return locale end
  local NS = {}
  assert(loadfile("Locale.lua"))("ForeverGearAH", NS)
  return NS.L
end
local function Placeholders(text)
  local list = {}
  for p in text:gmatch("%%[%d%.]*%a") do list[#list + 1] = p end
  return table.concat(list, " ")
end

local en, de = Load("enUS"), Load("deDE")
local SAME = { Finger = true, Slot = true, ["  ·  Reserve %dg"] = true } -- the same word in German
local used = {}
for _, file in ipairs({ "ForeverGearAH.lua", "ForeverGearAH_Panel.lua", "Shots.lua" }) do
  local handle = assert(io.open(file, "rb"))
  local code = handle:read("*a")
  handle:close()
  for literal in code:gmatch('L%[(".-[^\\]")%]') do
    local key = assert(loadstring("return " .. literal))()
    used[key] = true
    check(en[key] == key, "English is not the key: " .. key)
    local text = rawget(de, key)
    check(text or SAME[key], file .. " has no German text for: " .. key)
    check(Placeholders(text or key) == Placeholders(key), "other placeholders: " .. key)
  end
end
check(next(used) ~= nil, "no texts found")
for key in pairs(de) do check(used[key], "unused German text: " .. key) end
check(next(en) == nil, "an English client gets no translated text")

if failed then os.exit(1) end
print("OK")
