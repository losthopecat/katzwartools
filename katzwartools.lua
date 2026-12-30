-- KatzWarTools: main/off hand swing timer for the 1.12 client (Lua 5.0).
-- Requires SuperWoW, whose UNIT_CASTEVENT states which hand swung. Extra attacks
-- and parries are not in that event, so they come from the English combat log.

-- Shared with the other modules. Each adds a section for the options menu:
--   title, db, options, changed (optional), reset (optional); see options.lua.
KatzWarTools = { sections = {} }

function KatzWarTools.CanLoad()
  local _, class = UnitClass("player")
  return class == "WARRIOR" and SUPERWOW_VERSION
end

-- Rises and falls between 0 and 1; used to flash trackers about to expire.
function KatzWarTools.Pulse()
  local phase = GetTime() / 0.7
  return math.abs((phase - math.floor(phase)) * 2 - 1)
end

local defaults = {
  enabled = true,
  width = 220, height = 16,
  locked = false,
  extra = true,    -- extra attacks (Hand of Justice etc.) restart the main hand
  parry = true,    -- parrying speeds up your next main hand swing
}
local db

local SLAM = "Slam"
local NEXT_SWING = { ["Heroic Strike"] = true, ["Cleave"] = true }
local QUEUE_ICONS = {
  ["Interface\\Icons\\Ability_Rogue_Ambush"] = "Heroic Strike",
  ["Interface\\Icons\\Ability_Warrior_Cleave"] = "Cleave",
}

-- speed: current weapon speed (nil = no weapon); remain: seconds to next swing
local mh = { label = "Main", remain = 0, color = { 0.75, 0.15, 0.15 } }
local oh = { label = "Off", remain = 0, color = { 0.20, 0.45, 0.80 } }

local slamLeft            -- seconds left on the Slam cast; nil = not casting
local extraCount, extraExpires = 0, 0
local queueSlots = {}
local mhLink, ohLink
local weaponsKnown = false  -- the first check after login is not a weapon swap

local function Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cffc79c6eKatzWarTools:|r " .. msg)
end

----------------------------------------------------------------- swing logic

local function Restart(hand)
  hand.remain = hand.speed or 0
end

-- Haste changes rescale the swing already in progress.
local function UpdateSpeed(hand, speed)
  if speed and speed <= 0 then speed = nil end
  if speed and hand.speed and speed ~= hand.speed then
    hand.remain = hand.remain * speed / hand.speed
  elseif not speed then
    hand.remain = 0
  end
  hand.speed = speed
end

local function UpdateSpeeds()
  local main, off = UnitAttackSpeed("player")
  UpdateSpeed(mh, main)
  UpdateSpeed(oh, off)
end

local function MainHandSwing()
  if extraCount > 0 and GetTime() < extraExpires then
    extraCount = extraCount - 1
    if not db.extra then return end
  end
  Restart(mh)
end

local function Parried()
  if not db.parry or not mh.speed then return end
  local floor = mh.speed * 0.2
  if mh.remain > floor then
    mh.remain = math.max(floor, mh.remain - mh.speed * 0.4)
  end
end

local function CheckWeapons()
  local m = GetInventoryItemLink("player", 16)
  local o = GetInventoryItemLink("player", 17)
  local mChanged, oChanged = m ~= mhLink, o ~= ohLink
  mhLink, ohLink = m, o
  if not mChanged and not oChanged then return end
  UpdateSpeeds()
  if weaponsKnown and UnitAffectingCombat("player") then
    if mChanged then Restart(mh) end
    if oChanged then Restart(oh) end
  end
end

local function ScanActionBars()
  queueSlots = {}
  for slot = 1, 120 do
    local icon = GetActionTexture(slot)
    if icon and QUEUE_ICONS[icon] and not GetActionText(slot) then
      queueSlots[slot] = QUEUE_ICONS[icon]
    end
  end
end

local function QueuedAttack()
  for slot, name in pairs(queueSlots) do
    if IsCurrentAction(slot) then return name end
  end
end

---------------------------------------------------------------------- display

local anchor = CreateFrame("Frame", "KatzWarToolsFrame", UIParent)
anchor:Hide()

local function CreateBar(hand)
  local bar = CreateFrame("StatusBar", nil, anchor)
  bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  bar:SetMinMaxValues(0, 1)

  local bg = bar:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(bar)
  bg:SetTexture(0, 0, 0, 0.6)

  bar.spark = bar:CreateTexture(nil, "OVERLAY")
  bar.spark:SetTexture("Interface\\CastingBarFrame\\UI-CastingBar-Spark")
  bar.spark:SetBlendMode("ADD")
  bar.spark:SetWidth(16)

  bar.left = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  bar.left:SetPoint("LEFT", bar, "LEFT", 4, 0)
  bar.right = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  bar.right:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
  hand.bar = bar
end

local function Layout()
  anchor:SetWidth(db.width)
  anchor:SetHeight(db.height * 2 + 2)
  anchor:ClearAllPoints()
  if db.x and db.y then
    anchor:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.x, db.y)
  else
    anchor:SetPoint("CENTER", UIParent, "CENTER", 0, -150)
  end
  for i, hand in ipairs({ mh, oh }) do
    hand.bar:SetWidth(db.width)
    hand.bar:SetHeight(db.height)
    hand.bar.spark:SetHeight(db.height * 2)
    hand.bar:ClearAllPoints()
    hand.bar:SetPoint("TOPLEFT", anchor, "TOPLEFT", 0, -(i - 1) * (db.height + 2))
  end
  anchor:EnableMouse(not db.locked)
end

local function Draw(hand, label, r, g, b)
  local bar = hand.bar
  if not hand.speed then
    bar:Hide()
    return
  end
  bar:Show()
  local progress = 1 - hand.remain / hand.speed
  progress = math.max(0, math.min(1, progress))
  bar:SetValue(progress)
  bar:SetStatusBarColor(r, g, b)
  bar.left:SetText(label)
  if hand.remain > 0 then
    bar.right:SetText(string.format("%.1f / %.1f", hand.remain, hand.speed))
    bar.spark:SetPoint("CENTER", bar, "LEFT", progress * db.width, 0)
    bar.spark:Show()
  else
    bar.right:SetText("Ready")
    bar.spark:Hide()
  end
end

local function Refresh()
  if not db.enabled or (db.locked and not UnitAffectingCombat("player")) then
    anchor:Hide()
    return
  end
  anchor:Show()
  local queued = QueuedAttack()
  if slamLeft then
    Draw(mh, "Slam", 0.5, 0.5, 0.5)
  elseif queued then
    Draw(mh, queued, 0.95, 0.75, 0.1)
  else
    Draw(mh, mh.label, mh.color[1], mh.color[2], mh.color[3])
  end
  Draw(oh, oh.label, oh.color[1], oh.color[2], oh.color[3])
end

local function OnUpdate()
  local elapsed = arg1
  UpdateSpeeds()
  if slamLeft then
    -- Only labels the bar. The grace period covers a lost stop event.
    slamLeft = slamLeft - elapsed
    if slamLeft < -0.5 then slamLeft = nil end
  end
  -- Slam does not touch the timers: only a real swing restarts them. A swing
  -- that comes due during the cast shows as Ready until it lands.
  mh.remain = math.max(0, mh.remain - elapsed)
  oh.remain = math.max(0, oh.remain - elapsed)
  Refresh()
end

----------------------------------------------------------------------- events

local handlers = {}

function handlers.CHAT_MSG_SPELL_SELF_BUFF()
  local _, _, count = string.find(arg1, "^You gain (%d+) extra attack")
  if count then
    extraCount = tonumber(count)
    extraExpires = GetTime() + 0.5
  end
end

function handlers.CHAT_MSG_COMBAT_CREATURE_VS_SELF_MISSES()
  if string.find(arg1, "You parry") then Parried() end
end
handlers.CHAT_MSG_COMBAT_HOSTILEPLAYER_MISSES = handlers.CHAT_MSG_COMBAT_CREATURE_VS_SELF_MISSES

function handlers.UNIT_CASTEVENT() -- caster GUID, target GUID, type, spell id
  local _, guid = UnitExists("player")
  if not guid or arg1 ~= guid then return end
  if arg3 == "MAINHAND" then
    MainHandSwing()
  elseif arg3 == "OFFHAND" then
    Restart(oh)
  elseif arg3 == "CAST" then
    local name = SpellInfo(arg4)
    if name and NEXT_SWING[name] then MainHandSwing() end
  end
end

function handlers.SPELLCAST_START() -- name, duration in ms
  if arg1 == SLAM then slamLeft = arg2 / 1000 end
end

function handlers.SPELLCAST_DELAYED()
  if slamLeft then slamLeft = slamLeft + arg1 / 1000 end
end

function handlers.SPELLCAST_STOP()
  slamLeft = nil
end

function handlers.SPELLCAST_INTERRUPTED()
  slamLeft = nil
end

function handlers.UNIT_INVENTORY_CHANGED()
  if arg1 == "player" then CheckWeapons() end
end

function handlers.PLAYER_ENTERING_WORLD()
  slamLeft = nil
  CheckWeapons()
  weaponsKnown = true
  ScanActionBars()
end

handlers.ACTIONBAR_SLOT_CHANGED = ScanActionBars

--------------------------------------------------------------- slash commands

local function OnOff(value) return value and "on" or "off" end

local function Reset()
  for key in pairs(defaults) do db[key] = defaults[key] end
  db.x, db.y = nil, nil
  Layout()
end

local function Slash(msg)
  local _, _, cmd, value = string.find(string.lower(msg or ""), "^%s*(%S*)%s*(.-)%s*$")
  local number = tonumber(value)
  if cmd == "" then
    KatzWarTools.ToggleMenu()
  elseif cmd == "lock" or cmd == "unlock" then
    db.locked = cmd == "lock"
    Print(db.locked and "locked; bars show in combat." or "unlocked; drag the bars to move them.")
  elseif cmd == "width" and number and number >= 50 and number <= 800 then
    db.width = number
  elseif cmd == "height" and number and number >= 6 and number <= 60 then
    db.height = number
  elseif (cmd == "extra" or cmd == "parry") and (value == "on" or value == "off") then
    db[cmd] = value == "on"
    Print(cmd .. ": " .. value)
  elseif cmd == "reset" then
    Reset()
    Print("settings reset.")
  else
    Print("commands:")
    Print("/wt - open the options menu")
    Print("/wt lock | unlock")
    Print("/wt width 50-800 (" .. db.width .. "), /wt height 6-60 (" .. db.height .. ")")
    Print("/wt extra on | off (" .. OnOff(db.extra) .. ") - extra attacks restart main hand")
    Print("/wt parry on | off (" .. OnOff(db.parry) .. ") - parry haste")
    Print("/wt reset - restore defaults")
  end
  Layout()
end

---------------------------------------------------------------------- startup

local driver = CreateFrame("Frame")
driver:RegisterEvent("VARIABLES_LOADED")
driver:SetScript("OnEvent", function()
  if event ~= "VARIABLES_LOADED" then
    handlers[event]()
    return
  end

  if not KatzWarTools.CanLoad() then
    local _, class = UnitClass("player")
    if class == "WARRIOR" then Print("SuperWoW is required.") end
    return
  end

  WarriorToolsDB = WarriorToolsDB or {}
  db = WarriorToolsDB
  for key, value in pairs(defaults) do
    if db[key] == nil then db[key] = value end
  end

  CreateBar(mh)
  CreateBar(oh)
  anchor:SetMovable(true)
  anchor:SetClampedToScreen(true)
  anchor:RegisterForDrag("LeftButton")
  anchor:SetScript("OnDragStart", function() anchor:StartMoving() end)
  anchor:SetScript("OnDragStop", function()
    anchor:StopMovingOrSizing()
    db.x, db.y = anchor:GetLeft(), anchor:GetTop()
    Layout()
  end)
  Layout()

  table.insert(KatzWarTools.sections, {
    title = "General", db = db, changed = Layout,
    options = {
      { key = "locked", label = "Lock trackers", tip = "Unlock to drag the trackers. When locked, they hide while not needed." },
    },
  })
  table.insert(KatzWarTools.sections, {
    title = "Swing timer", db = db, changed = Layout, reset = Reset,
    options = {
      { key = "enabled", label = "Enabled" },
      { key = "extra", label = "Extra attacks reset swing", tip = "Hand of Justice and similar procs restart the main hand." },
      { key = "parry", label = "Parry haste", tip = "Parrying speeds up your next main hand swing." },
      { key = "width", label = "Bar width", min = 50, max = 800, step = 10 },
      { key = "height", label = "Bar height", min = 6, max = 60, step = 1 },
    },
  })

  SLASH_KATZWARTOOLS1 = "/wt"
  SLASH_KATZWARTOOLS2 = "/katzwartools"
  SlashCmdList["KATZWARTOOLS"] = Slash

  for name in pairs(handlers) do
    driver:RegisterEvent(name)
  end
  CheckWeapons()
  ScanActionBars()
  driver:SetScript("OnUpdate", OnUpdate)
  Print("loaded. Type /wt for options.")
end)
