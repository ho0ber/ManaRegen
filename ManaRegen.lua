local MANA = Enum.PowerType.Mana
local FIVE_SECOND_RULE = 5
local GetSpellPowerCost = C_Spell and C_Spell.GetSpellPowerCost or GetSpellPowerCost

local fs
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
  fs:SetFormattedText("%.2f%%/s", regen / maxMana * 100)
end

local function Build()
  local bar = FindPlayerManaBar()
  local host = bar or UIParent
  local frame = CreateFrame("Frame", nil, host)
  frame:SetSize(100, 20)
  frame:SetFrameLevel(host:GetFrameLevel() + 7)
  if bar then
    frame:SetPoint("LEFT", bar, "RIGHT", 6, 0)
  else
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, -155)
  end
  fs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetPoint("LEFT", frame, "LEFT", 0, 0)
  fs:SetTextColor(0.45, 0.75, 1)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(self, event, _, _, spellID)
  if event == "PLAYER_LOGIN" then
    Build()
    self:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
    C_Timer.NewTicker(0.25, Update)
    Update()
    return
  end
  -- If the cost can't be read (secret spell ID or cost), assume the cast spent mana.
  local ok, costsMana = pcall(CostsMana, spellID)
  if not ok or costsMana then
    lastManaSpend = GetTime()
    Update()
  end
end)
