-- KatzWarTools: options menu, opened with /wt. Built the first time it opens
-- from the sections the other modules add to KatzWarTools.sections.
--
-- An option with min/max is a slider, anything else a checkbox. Checkboxes store
-- true/false unless the option gives its own "on" and "off" values.

local COLUMN = 210
local TOP = 44            -- space for the window title
local BOTTOM = 50         -- space for the reset button
local SYNC_EVERY = 0.2

local menu
local controls = {}
local syncing = false     -- true while the menu itself is setting controls
local sinceSync = 0

-- Controls follow the settings, which slash commands can change too.
local function Sync()
  syncing = true
  for _, control in ipairs(controls) do control.sync() end
  syncing = false
end

local function SetOption(section, option, value)
  section.db[option.key] = value
  if section.changed then section.changed() end
end

local function AddTooltip(control, option)
  if not option.tip then return end
  control:SetScript("OnEnter", function()
    GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
    GameTooltip:SetText(option.tip, nil, nil, nil, nil, 1)
    GameTooltip:Show()
  end)
  control:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Both return the height used.
local function AddCheckbox(name, section, option, x, y)
  local on, off = option.on or true, option.off or false
  local check = CreateFrame("CheckButton", name, menu, "UICheckButtonTemplate")
  check:SetWidth(24)
  check:SetHeight(24)
  check:SetPoint("TOPLEFT", menu, "TOPLEFT", x, -y)
  getglobal(name .. "Text"):SetText(option.label)
  check:SetScript("OnClick", function()
    SetOption(section, option, check:GetChecked() and on or off)
  end)
  check.sync = function() check:SetChecked(section.db[option.key] == on) end
  AddTooltip(check, option)
  table.insert(controls, check)
  return 24
end

local function AddSlider(name, section, option, x, y)
  local slider = CreateFrame("Slider", name, menu, "OptionsSliderTemplate")
  slider:SetWidth(COLUMN - 40)
  slider:SetPoint("TOPLEFT", menu, "TOPLEFT", x + 6, -(y + 18))
  slider:SetMinMaxValues(option.min, option.max)
  slider:SetValueStep(option.step)
  getglobal(name .. "Low"):SetText(option.min)
  getglobal(name .. "High"):SetText(option.max)
  local label = getglobal(name .. "Text")
  local shown
  local function Label(value)
    shown = value
    label:SetText(option.label .. ": " .. value)
  end
  slider:SetScript("OnValueChanged", function()
    if syncing then return end
    local value = math.floor(slider:GetValue() / option.step + 0.5) * option.step
    value = math.max(option.min, math.min(option.max, value))
    if value == section.db[option.key] then return end
    Label(value)
    SetOption(section, option, value)
  end)
  slider.sync = function()
    local value = section.db[option.key]
    if value == shown then return end -- leave a slider being dragged alone
    slider:SetValue(value)
    Label(value)
  end
  AddTooltip(slider, option)
  table.insert(controls, slider)
  return 50
end

local function AddSection(index, section, x, y)
  local top = y
  local title = menu:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  title:SetPoint("TOPLEFT", menu, "TOPLEFT", x, -y)
  title:SetText(section.title)
  y = y + 18
  for i, option in ipairs(section.options) do
    local name = "KatzWarToolsOption" .. index .. "_" .. i
    local add = option.min and AddSlider or AddCheckbox
    y = y + add(name, section, option, x, y)
  end
  return y - top + 12
end

local function ResetAll()
  for _, section in ipairs(KatzWarTools.sections) do
    if section.reset then section.reset() end
  end
  Sync()
end

local function CreateMenu()
  menu = CreateFrame("Frame", "KatzWarToolsMenu", UIParent)
  menu:Hide()
  menu:SetFrameStrata("DIALOG")
  menu:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  menu:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 32,
    insets = { left = 11, right = 12, top = 12, bottom = 11 },
  })
  menu:EnableMouse(true)
  menu:SetMovable(true)
  menu:SetClampedToScreen(true)
  menu:RegisterForDrag("LeftButton")
  menu:SetScript("OnDragStart", function() menu:StartMoving() end)
  menu:SetScript("OnDragStop", function() menu:StopMovingOrSizing() end)
  table.insert(UISpecialFrames, "KatzWarToolsMenu") -- Escape closes it

  local title = menu:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  title:SetPoint("TOP", menu, "TOP", 0, -18)
  title:SetText("KatzWarTools")
  local close = CreateFrame("Button", nil, menu, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -6, -6)
  close:SetScript("OnClick", function() menu:Hide() end)

  -- Each section goes in whichever column is shorter.
  local left, right = TOP, TOP
  for i, section in ipairs(KatzWarTools.sections) do
    if left <= right then
      left = left + AddSection(i, section, 22, left)
    else
      right = right + AddSection(i, section, 22 + COLUMN, right)
    end
  end
  menu:SetWidth(COLUMN * 2 + 34)
  menu:SetHeight(math.max(left, right) + BOTTOM)

  StaticPopupDialogs["KATZWARTOOLS_RESET"] = {
    text = "Reset all KatzWarTools settings and positions?",
    button1 = YES,
    button2 = NO,
    OnAccept = ResetAll,
    timeout = 0,
    whileDead = 1,
    hideOnEscape = 1,
  }
  local reset = CreateFrame("Button", "KatzWarToolsMenuReset", menu, "UIPanelButtonTemplate")
  reset:SetWidth(110)
  reset:SetHeight(22)
  reset:SetPoint("BOTTOM", menu, "BOTTOM", 0, 20)
  reset:SetText("Reset all")
  reset:SetScript("OnClick", function() StaticPopup_Show("KATZWARTOOLS_RESET") end)

  menu:SetScript("OnUpdate", function()
    sinceSync = sinceSync + arg1
    if sinceSync < SYNC_EVERY then return end
    sinceSync = 0
    Sync()
  end)
end

function KatzWarTools.ToggleMenu()
  if not menu then CreateMenu() end
  if menu:IsShown() then
    menu:Hide()
  else
    Sync()
    menu:Show()
  end
end
