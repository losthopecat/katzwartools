-- KatzWarTools: estimates how long the current target will live.
-- Fits a line through recent health samples. Uses health as a fraction, since
-- the 1.12 client only reports enemy health as a percentage.

local SAMPLE_EVERY = 0.5  -- seconds between samples
local WINDOW = 20         -- seconds of history used
local MIN_TIME = 3        -- seconds of history needed before estimating
local MAX_SHOWN = 600     -- longer estimates are too rough to show
local EXECUTE = 0.2

local defaults = { enabled = true, alert = 30 } -- 30s = Death Wish duration
local db

local samples = {}
local health = 0          -- latest health fraction
local perSecond           -- health fraction lost per second; nil = unknown
local sinceSample = 0

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffc79c6eTime to live:|r " .. msg)
end

local function ClearSamples()
  samples = {}
  perSecond = nil
  sinceSample = SAMPLE_EVERY -- sample on the next update
end

local function ValidTarget()
  return UnitExists("target") and UnitCanAttack("player", "target")
    and not UnitIsDead("target") and UnitAffectingCombat("target")
end

-- Least-squares slope, which smooths out the 1% health steps.
local function Estimate()
  perSecond = nil
  local n = table.getn(samples)
  if n < 3 or samples[n].t - samples[1].t < MIN_TIME then return end
  local sumT, sumH = 0, 0
  for _, s in ipairs(samples) do
    sumT = sumT + s.t
    sumH = sumH + s.h
  end
  local meanT, meanH = sumT / n, sumH / n
  local top, bottom = 0, 0
  for _, s in ipairs(samples) do
    top = top + (s.t - meanT) * (s.h - meanH)
    bottom = bottom + (s.t - meanT) * (s.t - meanT)
  end
  local slope = top / bottom
  if slope < -0.00001 then perSecond = -slope end
end

local function Sample()
  local max = UnitHealthMax("target")
  if not max or max <= 0 then return end
  local now = GetTime()
  health = UnitHealth("target") / max
  table.insert(samples, { t = now, h = health })
  while now - samples[1].t > WINDOW do table.remove(samples, 1) end
  Estimate()
end

local function FormatTime(seconds)
  if seconds > MAX_SHOWN then return ">10m" end
  seconds = math.floor(seconds + 0.5)
  local minutes = math.floor(seconds / 60)
  return string.format("%d:%02d", minutes, seconds - minutes * 60)
end

---------------------------------------------------------------------- display

local frame = CreateFrame("Frame", "KatzWarToolsTTLFrame", UIParent)
frame:Hide()
frame:SetWidth(130)
frame:SetHeight(40)
local bg = frame:CreateTexture(nil, "BACKGROUND")
bg:SetAllPoints(frame)
bg:SetTexture(0, 0, 0, 0.6)
local ttlText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
ttlText:SetPoint("TOP", frame, "TOP", 0, -4)
local executeText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
executeText:SetPoint("BOTTOM", frame, "BOTTOM", 0, 5)

local function Place()
  frame:ClearAllPoints()
  if db.x and db.y then
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.x, db.y)
  else
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, -105)
  end
end

local function Refresh(valid)
  local locked = WarriorToolsDB and WarriorToolsDB.locked -- set by /wt lock
  frame:EnableMouse(not locked)
  if not db.enabled or (locked and not valid) then
    frame:Hide()
    return
  end
  frame:Show()

  local ttl = valid and perSecond and health / perSecond
  ttlText:SetText("TTL " .. (ttl and FormatTime(ttl) or "--"))
  if ttl and ttl <= db.alert then
    ttlText:SetTextColor(0.2, 1, 0.2)
  else
    ttlText:SetTextColor(1, 0.82, 0)
  end

  if valid and health <= EXECUTE then
    executeText:SetText("Execute now")
  elseif ttl then
    executeText:SetText("Execute in " .. FormatTime((health - EXECUTE) / perSecond))
  else
    executeText:SetText("Execute in --")
  end
end

local function OnUpdate()
  sinceSample = sinceSample + arg1
  if sinceSample < SAMPLE_EVERY then return end
  local valid = ValidTarget()
  if valid then
    Sample()
  else
    ClearSamples()
  end
  sinceSample = 0
  Refresh(valid)
end

local function Reset()
  for key in pairs(defaults) do db[key] = defaults[key] end
  db.x, db.y = nil, nil
  Place()
end

local function Slash(msg)
  local _, _, cmd, value = string.find(string.lower(msg or ""), "^%s*(%S*)%s*(.-)%s*$")
  local number = tonumber(value)
  if cmd == "on" or cmd == "off" then
    db.enabled = cmd == "on"
    Print(cmd)
  elseif cmd == "alert" and number and number >= 0 and number <= MAX_SHOWN then
    db.alert = number
    Print("turns green at " .. number .. " seconds or less.")
  elseif cmd == "reset" then
    Reset()
    Print("settings reset.")
  else
    Print("commands:")
    Print("/ttl on | off")
    Print("/ttl alert 0-600 (" .. db.alert .. ") - turn green at this many seconds")
    Print("/ttl reset - restore defaults")
    Print("/wt unlock, then drag to move")
  end
end

local driver = CreateFrame("Frame")
driver:RegisterEvent("VARIABLES_LOADED")
driver:SetScript("OnEvent", function()
  if event == "PLAYER_TARGET_CHANGED" then
    ClearSamples()
    return
  end

  if not KatzWarTools.CanLoad() then return end

  WarriorToolsTTLDB = WarriorToolsTTLDB or {}
  db = WarriorToolsTTLDB
  for key, value in pairs(defaults) do
    if db[key] == nil then db[key] = value end
  end

  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function() frame:StartMoving() end)
  frame:SetScript("OnDragStop", function()
    frame:StopMovingOrSizing()
    db.x, db.y = frame:GetLeft(), frame:GetTop()
    Place()
  end)
  Place()

  table.insert(KatzWarTools.sections, {
    title = "Time to live", db = db, reset = Reset,
    options = {
      { key = "enabled", label = "Enabled" },
      { key = "alert", label = "Green at (seconds)", min = 0, max = MAX_SHOWN, step = 5 },
    },
  })

  SLASH_KATZWARTOOLSTTL1 = "/ttl"
  SlashCmdList["KATZWARTOOLSTTL"] = Slash
  driver:RegisterEvent("PLAYER_TARGET_CHANGED")
  driver:SetScript("OnUpdate", OnUpdate)
end)
