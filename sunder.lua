-- KatzWarTools: Sunder Armor stacks and time left, for the current target and
-- for other mobs that you or your group have sundered. Requires SuperWoW: mobs
-- are tracked by GUID, which also works as a unit id for mobs not targeted.

local SUNDER = "Sunder Armor"
local ICON = "Interface\\Icons\\Ability_Warrior_Sunder"
local SOUND = "Interface\\AddOns\\katzwartools\\sunder.mp3"
local SOUND_GAP = 2       -- mobs expiring together share one sound
local DURATION = 30
local MAX_STACKS = 5
local MAX_ROWS = 8
local WIDTH, HEIGHT = 180, 16
local UPDATE_EVERY = 0.1
local MISS_WAIT = 0.3     -- wait this long for a miss message before refreshing
local CAST_WAIT = 1       -- time for the debuff to appear after a cast

local defaults = { enabled = true, warn = 8, group = true, target = false, flash = true, sound = true }
local db

-- Each mob: name, guid, mark, stacks,
--   expires: when Sunder falls off; nil = unknown
--   visible: in range on the last scan
--   lost:    when it stopped being visible
--   castAt:  when a sunder was last cast on it
--   warned:  the sound has played for this expiry
local mobs = {}
local current             -- the mob that is targeted
local casts = {}          -- sunders waiting to see whether they missed
local misses = {}         -- caster name -> time of their last missed sunder
local sinceUpdate = 0
local lastSound = 0

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffc79c6eSunder:|r " .. msg)
end

--------------------------------------------------------------------- tracking

local function ReadStacks(unit)
  for i = 1, 40 do
    local texture, stacks = UnitDebuff(unit, i)
    if not texture then break end
    if texture == ICON then return math.max(1, stacks or 1) end
  end
  -- Debuffs past the 16th can overflow into the buff slots on some servers.
  for i = 1, 40 do
    local texture, stacks = UnitBuff(unit, i)
    if not texture then break end
    if texture == ICON then return math.max(1, stacks or 1) end
  end
  return 0
end

local function AddMob(name, guid)
  local mob = { name = name or "Unknown", guid = guid, stacks = 0 }
  table.insert(mobs, mob)
  return mob
end

local function FindGuid(guid)
  for _, mob in ipairs(mobs) do
    if mob.guid == guid then return mob end
  end
end

local function TargetChanged()
  current = nil
  if not UnitExists("target") or not UnitCanAttack("player", "target")
    or UnitIsDead("target") then return end
  local _, guid = UnitExists("target")
  current = FindGuid(guid) or AddMob(UnitName("target"), guid)
end

local function ScanMob(mob, now)
  local unit = mob.guid
  if not UnitExists(unit) then
    if mob.visible then mob.lost = now end
    mob.visible = false
    return
  end
  mob.dead = UnitIsDead(unit)
  mob.mark = GetRaidTargetIndex(unit)
  local stacks = ReadStacks(unit)
  if stacks ~= mob.stacks then
    -- If we did not see it change, we cannot know when it was applied.
    mob.expires = mob.visible and stacks > 0 and now + DURATION or nil
    mob.stacks = stacks
  end
  mob.visible = true
  mob.lost = nil
end

local function ShouldForget(mob, now)
  if mob.dead then return true end
  if mob == current then return false end
  if mob.stacks == 0 then
    return not mob.castAt or now - mob.castAt > CAST_WAIT
  end
  if mob.visible then return false end
  return now >= (mob.expires or (mob.lost or now) + DURATION)
end

local function Scan()
  local now = GetTime()

  for i = table.getn(casts), 1, -1 do
    local cast = casts[i]
    if now - cast.at >= MISS_WAIT then
      local miss = misses[cast.caster]
      if not miss or math.abs(miss - cast.at) > MISS_WAIT then
        cast.mob.expires = cast.at + DURATION
      end
      table.remove(casts, i)
    end
  end

  for i = table.getn(mobs), 1, -1 do
    local mob = mobs[i]
    ScanMob(mob, now)
    -- Still there after it should have faded: someone else refreshed it.
    if mob.visible and mob.expires and now > mob.expires + 1 then
      mob.expires = nil
    end
    if ShouldForget(mob, now) then
      table.remove(mobs, i)
      if mob == current then current = nil end
    end
  end
end

-- A sunder that missed still counts as a cast, so confirm it in Scan.
local function QueueCast(mob, caster)
  mob.castAt = GetTime()
  table.insert(casts, { mob = mob, caster = caster or "", at = mob.castAt })
end

---------------------------------------------------------------------- display

local anchor = CreateFrame("Frame", "KatzWarToolsSunderFrame", UIParent)
anchor:Hide()
anchor:SetWidth(WIDTH)
anchor:SetHeight(HEIGHT)
local title = anchor:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
title:SetPoint("BOTTOM", anchor, "TOP", 0, 2)
title:SetText(SUNDER)
local anchorBg = anchor:CreateTexture(nil, "BACKGROUND")
anchorBg:SetAllPoints(anchor)
anchorBg:SetTexture(0, 0, 0, 0.6)

local rows = {}

local function CreateRow(i)
  local row = CreateFrame("StatusBar", nil, anchor)
  row:SetWidth(WIDTH)
  row:SetHeight(HEIGHT)
  row:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -(i - 1) * (HEIGHT + 2))
  row:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  row:SetMinMaxValues(0, DURATION)
  local bg = row:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(row)
  bg:SetTexture(0, 0, 0, 0.6)
  row.glow = row:CreateTexture(nil, "OVERLAY")
  row.glow:SetAllPoints(row)
  row.glow:SetTexture(1, 0.6, 0.4)
  row.glow:SetBlendMode("ADD")
  row.glow:Hide()
  row.mark = row:CreateTexture(nil, "OVERLAY")
  row.mark:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
  row.mark:SetWidth(HEIGHT)
  row.mark:SetHeight(HEIGHT)
  row.mark:SetPoint("RIGHT", row, "LEFT", -2, 0)
  row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.name:SetPoint("LEFT", row, "LEFT", 4, 0)
  row.name:SetWidth(WIDTH - 60)
  row.name:SetHeight(HEIGHT)
  row.name:SetJustifyH("LEFT")
  row.info = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.info:SetPoint("RIGHT", row, "RIGHT", -4, 0)
  return row
end

local function DrawRow(row, mob, now)
  local left = mob.expires and math.max(0, mob.expires - now)
  row:Show()
  row:SetValue(mob.stacks > 0 and (left or DURATION) or 0)
  if left and left <= db.warn then
    row:SetStatusBarColor(0.85, 0.15, 0.15)
  elseif mob.stacks >= MAX_STACKS then
    row:SetStatusBarColor(0.15, 0.6, 0.15)
  else
    row:SetStatusBarColor(0.8, 0.55, 0.1)
  end

  local expiring = left and left <= db.warn
  if db.flash and expiring then row.glow:Show() else row.glow:Hide() end
  if db.sound and expiring and not mob.warned and now - lastSound >= SOUND_GAP then
    PlaySoundFile(SOUND)
    lastSound = now
  end
  mob.warned = expiring

  row.name:SetText(mob.name)
  if mob == current then
    row.name:SetTextColor(1, 0.82, 0)
  else
    row.name:SetTextColor(1, 1, 1)
  end
  if mob.stacks == 0 then
    row.info:SetText("0")
  else
    row.info:SetText(mob.stacks .. "  -  " .. (left and math.ceil(left) .. "s" or "?"))
  end

  if mob.mark then
    local line = math.floor((mob.mark - 1) / 4)
    local column = mob.mark - 1 - line * 4
    row.mark:SetTexCoord(column / 4, (column + 1) / 4, line / 4, (line + 1) / 4)
    row.mark:Show()
  else
    row.mark:Hide()
  end
end

-- Target first, then whichever falls off soonest; unknown times go last.
local function RowOrder(a, b)
  if a == b then return false end
  if a == current then return true end
  if b == current then return false end
  return (a.expires or 1e9) < (b.expires or 1e9)
end

local function Place()
  anchor:ClearAllPoints()
  if db.x and db.y then
    anchor:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.x, db.y)
  else
    anchor:SetPoint("CENTER", UIParent, "CENTER", 230, -105)
  end
end

local function Refresh()
  local locked = WarriorToolsDB and WarriorToolsDB.locked -- set by /wt lock
  anchor:EnableMouse(not locked)

  local shown = {}
  for _, mob in ipairs(mobs) do
    if (mob.stacks > 0 and not db.target) or (mob == current
      and (mob.stacks > 0 or UnitAffectingCombat("player"))) then
      table.insert(shown, mob)
    end
  end
  local count = table.getn(shown)
  if not db.enabled or (locked and count == 0) then
    anchor:Hide()
    return
  end
  anchor:Show()
  if locked then title:Hide() else title:Show() end

  table.sort(shown, RowOrder)
  local now = GetTime()
  for i = 1, MAX_ROWS do
    if shown[i] then
      DrawRow(rows[i], shown[i], now)
    else
      rows[i]:Hide()
    end
  end
end

local function OnUpdate()
  for _, row in ipairs(rows) do
    if row.glow:IsShown() then row.glow:SetAlpha(KatzWarTools.Pulse() * 0.6) end
  end
  sinceUpdate = sinceUpdate + arg1
  if sinceUpdate < UPDATE_EVERY then return end
  sinceUpdate = 0
  Scan()
  Refresh()
end

----------------------------------------------------------------------- events

-- Sunder does no damage, so a "Your Sunder Armor ..." line means it failed.
-- Hits are ignored in case a server adds damage to it.
local function CheckMiss()
  local _, _, rest = string.find(arg1, "^Your " .. SUNDER .. " (.*)")
  local caster = UnitName("player")
  if not rest then
    _, _, caster, rest = string.find(arg1, "^(.+)'s " .. SUNDER .. " (.*)")
  end
  if not rest or string.find(rest, "^hits ") or string.find(rest, "^crits ") then return end
  misses[caster] = GetTime()
end

local handlers = {
  PLAYER_TARGET_CHANGED = TargetChanged,
  CHAT_MSG_SPELL_SELF_DAMAGE = CheckMiss,
  CHAT_MSG_SPELL_PARTY_DAMAGE = CheckMiss,
  CHAT_MSG_SPELL_FRIENDLYPLAYER_DAMAGE = CheckMiss,
}

local function InGroup(guid)
  local kind, count = "raid", GetNumRaidMembers()
  if count == 0 then kind, count = "party", GetNumPartyMembers() end
  for i = 1, count do
    local _, member = UnitExists(kind .. i)
    if member == guid then return true end
  end
end

function handlers.UNIT_CASTEVENT() -- caster GUID, target GUID, type, spell id
  if arg3 ~= "CAST" or not arg2 or SpellInfo(arg4) ~= SUNDER then return end
  local _, player = UnitExists("player")
  local mob = FindGuid(arg2)
  -- Strangers refresh mobs we track, but do not add new ones.
  if not mob and (arg1 == player or (db.group and InGroup(arg1))) then
    mob = AddMob(UnitName(arg2), arg2)
  end
  if mob then QueueCast(mob, UnitName(arg1)) end
end

local driver = CreateFrame("Frame")

-- Runs on every loading screen. Battlegrounds switch the tracker off entirely.
local function EnteringWorld()
  mobs, casts, misses = {}, {}, {}
  current = nil
  local _, instance = IsInInstance()
  if instance == "pvp" then
    for name in pairs(handlers) do driver:UnregisterEvent(name) end
    driver:SetScript("OnUpdate", nil)
    anchor:Hide()
  else
    for name in pairs(handlers) do driver:RegisterEvent(name) end
    driver:SetScript("OnUpdate", OnUpdate)
    TargetChanged()
  end
end

--------------------------------------------------------------- slash commands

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
  elseif cmd == "warn" and number and number >= 0 and number <= DURATION then
    db.warn = number
    Print("turns red at " .. number .. " seconds or less.")
  elseif cmd == "group" and (value == "on" or value == "off") then
    db.group = value == "on"
    Print("group: " .. value)
  elseif cmd == "target" and (value == "on" or value == "off") then
    db.target = value == "on"
    Print("current target only: " .. value)
  elseif (cmd == "flash" or cmd == "sound") and (value == "on" or value == "off") then
    db[cmd] = value == "on"
    Print(cmd .. ": " .. value)
  elseif cmd == "reset" then
    Reset()
    Print("settings reset.")
  else
    Print("commands:")
    Print("/sunder on | off")
    Print("/sunder warn 0-30 (" .. db.warn .. ") - turn red at this many seconds")
    Print("/sunder group on | off (" .. (db.group and "on" or "off") .. ") - add mobs your group sunders")
    Print("/sunder target on | off (" .. (db.target and "on" or "off") .. ") - only show your current target")
    Print("/sunder flash on | off (" .. (db.flash and "on" or "off") .. ") - flash while red")
    Print("/sunder sound on | off (" .. (db.sound and "on" or "off") .. ") - play a sound when it turns red")
    Print("/sunder reset - restore defaults")
    Print("/wt unlock, then drag to move")
  end
end

---------------------------------------------------------------------- startup

driver:RegisterEvent("VARIABLES_LOADED")
driver:SetScript("OnEvent", function()
  if event == "PLAYER_ENTERING_WORLD" then
    EnteringWorld()
    return
  elseif event ~= "VARIABLES_LOADED" then
    handlers[event]()
    return
  end

  if not KatzWarTools.CanLoad() then return end

  WarriorToolsSunderDB = WarriorToolsSunderDB or {}
  db = WarriorToolsSunderDB
  for key, value in pairs(defaults) do
    if db[key] == nil then db[key] = value end
  end

  for i = 1, MAX_ROWS do rows[i] = CreateRow(i) end
  anchor:SetMovable(true)
  anchor:SetClampedToScreen(true)
  anchor:RegisterForDrag("LeftButton")
  anchor:SetScript("OnDragStart", function() anchor:StartMoving() end)
  anchor:SetScript("OnDragStop", function()
    anchor:StopMovingOrSizing()
    db.x, db.y = anchor:GetLeft(), anchor:GetTop()
    Place()
  end)
  Place()

  table.insert(KatzWarTools.sections, {
    title = "Sunder Armor", db = db, reset = Reset,
    options = {
      { key = "enabled", label = "Enabled" },
      { key = "group", label = "Show group's sunders", tip = "Add mobs sundered by your party or raid, even if you never targeted them." },
      { key = "target", label = "Current target only", tip = "Hide other mobs. Their sunders are still tracked, but do not flash or play a sound." },
      { key = "flash", label = "Flash when about to expire", tip = "Flashes from the moment it turns red." },
      { key = "sound", label = "Sound when about to expire", tip = "Plays once when it turns red." },
      { key = "warn", label = "Red at (seconds)", min = 0, max = DURATION, step = 1 },
    },
  })

  SLASH_KATZWARTOOLSSUNDER1 = "/sunder"
  SlashCmdList["KATZWARTOOLSSUNDER"] = Slash

  driver:RegisterEvent("PLAYER_ENTERING_WORLD")
  EnteringWorld()
end)
