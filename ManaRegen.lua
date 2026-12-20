local ADDON = ...

local MANA = Enum.PowerType.Mana
local FIVE_SECOND_RULE = 5
local GetSpellPowerCost = C_Spell and C_Spell.GetSpellPowerCost or GetSpellPowerCost

local DEFAULTS = {
  show = true,
  format = "percent", -- one of FORMATS
  size = 12,          -- font size
  x = 0,              -- offset from the default spot right of the mana bar
  y = 0,
}
local FORMATS = {
  { "percent", "Percent of max mana per second" },
  { "persec", "Mana per second" },
  { "mp5", "Mana per 5 seconds" },
}
local MIN_SIZE, MAX_SIZE = 8, 24
local MAX_OFFSET = 200

local db
local bar, frame, fs
local fontFile, fontFlags
local idleRegen, castingRegen, maxMana
local lastManaSpend = -FIVE_SECOND_RULE

local function FindPlayerManaBar()
  if PlayerFrame then
    if PlayerFrame.manabar then return PlayerFrame.manabar end
    local c = PlayerFrame.PlayerFrameContent
    local area = c and c.PlayerFrameContentMain and c.PlayerFrameContentMain.ManaBarArea
    if area and area.ManaBar then return area.ManaBar end
  end
  return _G.PlayerFrameManaBar
end

local function Readable(v)
  if issecretvalue(v) then return false end
  return v ~= nil
end

local function CostsMana(spellID)
  for _, cost in ipairs(GetSpellPowerCost(spellID) or {}) do
    if cost.type == MANA and cost.cost > 0 then return true end
  end
  return false
end

-- Regen and max mana can be secret in combat, and secrets can't be divided, so keep the last readable values.
local function Update()
  if not fs or not db.show then return end
  local idle, casting = GetManaRegen()
  if Readable(idle) then idleRegen = idle end
  if Readable(casting) then castingRegen = casting end
  local max = UnitPowerMax("player", MANA)
  if Readable(max) then maxMana = max end

  if not idleRegen or not maxMana or maxMana <= 0 then
    fs:SetText("")
    return
  end
  local inFiveSecondRule = GetTime() - lastManaSpend < FIVE_SECOND_RULE
  local regen = inFiveSecondRule and castingRegen or idleRegen
  if db.format == "persec" then
    fs:SetFormattedText("%.1f/s", regen)
  elseif db.format == "mp5" then
    fs:SetFormattedText("%.0f/5s", regen * 5)
  else
    fs:SetFormattedText("%.2f%%/s", regen / maxMana * 100)
  end
end

local function Refresh()
  if not frame then return end
  frame:ClearAllPoints()
  if bar then
    frame:SetPoint("LEFT", bar, "RIGHT", 6 + db.x, db.y)
  else
    frame:SetPoint("CENTER", UIParent, "CENTER", db.x, -155 + db.y)
  end
  if fontFile then fs:SetFont(fontFile, db.size, fontFlags) end
  frame:SetShown(db.show)
  Update()
end

local function Build()
  bar = FindPlayerManaBar()
  local host = bar or UIParent
  frame = CreateFrame("Frame", nil, host)
  frame:SetSize(100, 20)
  frame:SetFrameLevel(host:GetFrameLevel() + 7)
  fs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("LEFT", frame, "LEFT", 0, 0)
  fs:SetTextColor(0.45, 0.75, 1)
  local file, _, flags = fs:GetFont()
  fontFile, fontFlags = file, flags
end

------------------------------------------------------------------------------------------------
-- Settings panel (Esc > Options > AddOns > ManaRegen)
------------------------------------------------------------------------------------------------
local function RegisterSettings()
  if not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
  local category = Settings.RegisterVerticalLayoutCategory("ManaRegen")

  local function Add(key, name)
    local setting = Settings.RegisterAddOnSetting(category, "ManaRegen_" .. key, key, ManaRegenDB,
      type(DEFAULTS[key]), name, DEFAULTS[key])
    setting:SetValueChangedCallback(Refresh)
    return setting
  end
  local function Slider(key, name, min, max, tooltip)
    if not (Settings.CreateSlider and Settings.CreateSliderOptions) then return end
    local options = Settings.CreateSliderOptions(min, max, 1)
    if MinimalSliderWithSteppersMixin then
      options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right)
    end
    Settings.CreateSlider(category, Add(key, name), options, tooltip)
  end

  Settings.CreateCheckbox(category, Add("show", "Show mana regeneration"),
    "Show the readout next to your mana bar. It is always hidden on characters without mana.")
  Settings.CreateDropdown(category, Add("format", "Display"), function()
    local c = Settings.CreateControlTextContainer()
    for _, f in ipairs(FORMATS) do c:Add(f[1], f[2]) end
    return c:GetData()
  end, "How your regeneration is written.")
  Slider("size", "Text size", MIN_SIZE, MAX_SIZE, "Font size of the readout.")
  Slider("x", "Horizontal offset", -MAX_OFFSET, MAX_OFFSET,
    "Moves the readout left (negative) or right of its usual spot next to the mana bar.")
  Slider("y", "Vertical offset", -MAX_OFFSET, MAX_OFFSET,
    "Moves the readout down (negative) or up from its usual spot next to the mana bar.")

  Settings.RegisterAddOnCategory(category)
end

local function Clamp(v, min, max)
  return math.max(min, math.min(max, math.floor(v + 0.5)))
end

local function CleanSettings()
  for k, v in pairs(DEFAULTS) do
    if type(db[k]) ~= type(v) then db[k] = v end
  end
  local known = false
  for _, f in ipairs(FORMATS) do
    if f[1] == db.format then known = true end
  end
  if not known then db.format = DEFAULTS.format end
  db.size = Clamp(db.size, MIN_SIZE, MAX_SIZE)
  db.x = Clamp(db.x, -MAX_OFFSET, MAX_OFFSET)
  db.y = Clamp(db.y, -MAX_OFFSET, MAX_OFFSET)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, arg1, _, spellID)
  if event == "ADDON_LOADED" then
    if arg1 ~= ADDON then return end
    self:UnregisterEvent("ADDON_LOADED")
    ManaRegenDB = ManaRegenDB or {}
    db = ManaRegenDB
    CleanSettings()
    RegisterSettings()
    return
  end
  if event == "PLAYER_LOGIN" then
    Build()
    Refresh()
    self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    C_Timer.NewTicker(0.25, Update)
    return
  end
  -- If the cost can't be read (secret spell ID or cost), assume the cast spent mana.
  local ok, costsMana = pcall(CostsMana, spellID)
  if not ok or costsMana then
    lastManaSpend = GetTime()
    Update()
  end
end)
