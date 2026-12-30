-- KatzWarTools: shows the time left on Battle Shout, or a warning in combat
-- when it is missing. Counts any warrior's shout, since only one can be active.

local ICON = "Interface\\Icons\\Ability_Warrior_BattleShout"
local SOUND = "Interface\\AddOns\\katzwartools\\shout.mp3"
local UPDATE_EVERY = 0.1

local defaults = { enabled = true, warn = 15, flash = true, sound = true }
local db
local sinceUpdate = 0
local warned = false      -- the sound has played for this shout

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffc79c6eBattle Shout:|r " .. msg)
end

-- Seconds left, or nil if the buff is missing.
local function ShoutTimeLeft()
  for i = 0, 31 do
    local buff = GetPlayerBuff(i, "HELPFUL")
    if buff < 0 then return end
    if GetPlayerBuffTexture(buff) == ICON then
      return GetPlayerBuffTimeLeft(buff)
    end
  end
end

---------------------------------------------------------------------- display

local frame = CreateFrame("Frame", "KatzWarToolsShoutFrame", UIParent)
frame:Hide()
frame:SetWidth(36)
frame:SetHeight(36)
local icon = frame:CreateTexture(nil, "ARTWORK")
icon:SetAllPoints(frame)
icon:SetTexture(ICON)
local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
text:SetPoint("TOP", frame, "BOTTOM", 0, -2)

local glow = frame:CreateTexture(nil, "OVERLAY")
glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
glow:SetBlendMode("ADD")
glow:SetVertexColor(1, 0.3, 0.1)
glow:SetWidth(70)
glow:SetHeight(70)
glow:SetPoint("CENTER", frame, "CENTER", 0, 0)
glow:Hide()

local function Place()
  frame:ClearAllPoints()
  if db.x and db.y then
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.x, db.y)
  else
    frame:SetPoint("CENTER", UIParent, "CENTER", -140, -115)
  end
end

local function Refresh()
  local locked = WarriorToolsDB and WarriorToolsDB.locked -- set by /wt lock
  frame:EnableMouse(not locked)
  local left = ShoutTimeLeft()
  if not db.enabled or (locked and not left and not UnitAffectingCombat("player")) then
    frame:Hide()
    return
  end
  frame:Show()

  if left then
    icon:SetVertexColor(1, 1, 1)
    local seconds = math.floor(left)
    local minutes = math.floor(seconds / 60)
    text:SetText(string.format("%d:%02d", minutes, seconds - minutes * 60))
  else
    icon:SetVertexColor(1, 0.2, 0.2)
    text:SetText("SHOUT!")
  end
  if left and left > db.warn then
    text:SetTextColor(1, 1, 1)
  else
    text:SetTextColor(1, 0.2, 0.2)
  end
  local expiring = left and left <= db.warn
  if db.flash and expiring then glow:Show() else glow:Hide() end
  if db.sound and expiring and not warned then PlaySoundFile(SOUND) end
  warned = expiring
end

local function OnUpdate()
  if glow:IsShown() then glow:SetAlpha(KatzWarTools.Pulse()) end
  sinceUpdate = sinceUpdate + arg1
  if sinceUpdate < UPDATE_EVERY then return end
  sinceUpdate = 0
  Refresh()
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
  elseif cmd == "warn" and number and number >= 0 and number <= 120 then
    db.warn = number
    Print("turns red at " .. number .. " seconds or less.")
  elseif (cmd == "flash" or cmd == "sound") and (value == "on" or value == "off") then
    db[cmd] = value == "on"
    Print(cmd .. ": " .. value)
  elseif cmd == "reset" then
    Reset()
    Print("settings reset.")
  else
    Print("commands:")
    Print("/bshout on | off")
    Print("/bshout warn 0-120 (" .. db.warn .. ") - turn red at this many seconds")
    Print("/bshout flash on | off (" .. (db.flash and "on" or "off") .. ") - flash while red")
    Print("/bshout sound on | off (" .. (db.sound and "on" or "off") .. ") - play a sound when it turns red")
    Print("/bshout reset - restore defaults")
    Print("/wt unlock, then drag to move")
  end
end

local driver = CreateFrame("Frame")
driver:RegisterEvent("VARIABLES_LOADED")
driver:SetScript("OnEvent", function()
  if not KatzWarTools.CanLoad() then return end

  WarriorToolsShoutDB = WarriorToolsShoutDB or {}
  db = WarriorToolsShoutDB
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
    title = "Battle Shout", db = db, reset = Reset,
    options = {
      { key = "enabled", label = "Enabled" },
      { key = "flash", label = "Flash when about to expire", tip = "Flashes from the moment it turns red." },
      { key = "sound", label = "Sound when about to expire", tip = "Plays once when it turns red." },
      { key = "warn", label = "Red at (seconds)", min = 0, max = 120, step = 1 },
    },
  })

  SLASH_KATZWARTOOLSSHOUT1 = "/bshout"
  SlashCmdList["KATZWARTOOLSSHOUT"] = Slash
  driver:SetScript("OnUpdate", OnUpdate)
end)
