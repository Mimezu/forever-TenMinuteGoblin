-- The Craft page's game side in the profession window: one line under it
-- for the selected recipe, "Make · +45s · buy below 9s" (L.CraftLine), the
-- reagents' buy-below on hover. The idea is KorwinEconomy's Pane (MIT,
-- Copyright (c) 2026 handmade0octopus), written our way: Korwin parents its
-- block into Blizzard's SchematicForm and hooks its Init; ours is a frame on
-- UIParent placed under the window in UIParent's coordinates (never inside
-- it, never anchored to it, no hooks on it: taint with the gamepad UI), and
-- it reads the selection with a getter while the window is open. Nothing is
-- crafted or bought from here. The decisions are pure: Logic.lua.
local G = TenMinuteGoblin
local L, S = G.Logic, G.Skin
local Craft = {}
G.Craft = Craft

local Safe = G.Safe

local line = CreateFrame("Frame", "TenMinuteGoblinCraftLine", UIParent)
line:SetSize(420, 22)
line:SetFrameStrata("HIGH")
line:EnableMouse(true)
line:Hide()
local back = S.Surface(line, "BACKGROUND", -2, 0.9)
back:SetAllPoints()
back:SetAlpha(0.85)
S.Role(line, "card", { textures = { back }, float = true })
line.text = S.Text(line, "", nil, nil, 400, 12, S.GOLD)
line.text:SetPoint("LEFT", 10, 0)
line.text:SetWordWrap(false)
Craft.line = line

-- The open profession window: the modern one, else the classic one.
local function Window()
  local modern = _G.ProfessionsFrame
  if modern and modern:IsShown() then return modern, "modern" end
  local classic = _G.TradeSkillFrame
  if classic and classic:IsShown() then return classic, "classic" end
  return nil
end

-- The selected recipe's key as the capture stores it (recipeID, or
-- "n:<name>" on the classic list), or nil.
local function SelectedKey(kind)
  if kind == "modern" then
    local page = ProfessionsFrame.CraftingPage
    local form = page and page.SchematicForm
    -- the field its getter returns (read, never called, when it is there)
    local info = form and form.currentRecipeInfo
    if type(info) ~= "table" and form and form.GetRecipeInfo then info = Safe(form.GetRecipeInfo, form) end
    local id = type(info) == "table" and G.Plain(info.recipeID) or nil
    return type(id) == "number" and tostring(id) or nil
  end
  local index = GetTradeSkillSelectionIndex and Safe(GetTradeSkillSelectionIndex)
  local name = type(index) == "number" and index > 0 and Safe(GetTradeSkillInfo, index) or nil
  return type(name) == "string" and ("n:" .. name) or nil
end

-- Under a Blizzard window, in UIParent's coordinates.
local function Place(frame)
  local left, bottom = frame:GetLeft(), frame:GetBottom()
  if not (left and bottom) then return false end
  local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
  line:ClearAllPoints()
  line:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * scale + 8, bottom * scale - 2)
  return true
end

local shownKey, dirty, result = nil, true, nil

function Craft.Update()
  local frame, kind = Window()
  if not (frame and G.db) then line:Hide() return end
  local profession = G.TradeSkillName and G.TradeSkillName()
  local key = profession and SelectedKey(kind)
  if not key then line:Hide() return end
  if key ~= shownKey or dirty then
    shownKey, dirty = key, false
    result = G.CraftRowFor(profession, key)
  end
  local text = L.CraftLine(result, result and result.cd)
  if not (text and Place(frame)) then line:Hide() return end
  local color = (result.signal == "Make" and S.GREEN) or (result.signal == "Skill-up" and { 0.6, 0.9, 0.7 }) or S.GREY
  line.text:SetText(text)
  S.Color(line.text, color)
  line:SetWidth(math.min(520, (line.text:GetStringWidth() or 300) + 22))
  line:Show()
end

line:SetScript("OnEnter", function(self)
  if not (result and result.mats) then return end
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
  GameTooltip:SetText(result.name or "", 1, 0.82, 0)
  GameTooltip:AddLine("Cost " .. L.Money(result.cost) .. ((result.crafts or 1) > 1 and (" \194\183 batch " .. result.crafts) or ""), 1, 1, 1)
  if result.net then GameTooltip:AddLine((result.via == "de" and "DE " or result.via == "vendor" and "Vendor " or "Sells ") .. L.Money(result.net), 1, 1, 1) end
  for _, m in ipairs(result.mats) do
    local right = m.source == "vendor" and "vendor" or (m.max and (m.max > 0 and ("below " .. L.Money(m.max)) or "never")) or "?"
    GameTooltip:AddDoubleLine((G.ItemName(m.id) or "?") .. " \195\151" .. m.q, right, 0.8, 0.8, 0.8, 1, 1, 1)
  end
  GameTooltip:Show()
end)
line:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- While a profession window is open: follow the selection and the window
-- four times a second (a getter, nothing hooked).
local watch = CreateFrame("Frame")
watch:Hide()
local since, waited, seen = 0, 0, false
watch:SetScript("OnUpdate", function(self, elapsed)
  since, waited = since + elapsed, waited + elapsed
  if since < 0.25 then return end
  since = 0
  if not Window() then
    line:Hide()
    -- (the window shows a moment after its event: wait for it, 3 s at most)
    if seen or waited > 3 then self:Hide() end
    return
  end
  seen = true
  Safe(Craft.Update)
end)
local function Watch() since, waited, seen = 0, 0, false; watch:Show() end

local events = CreateFrame("Frame")
local handlers = {}
function handlers.TRADE_SKILL_SHOW() dirty = true; Watch() end
function handlers.TRADE_SKILL_LIST_UPDATE() dirty = true; if not watch:IsShown() then Watch() end end
function handlers.TRADE_SKILL_CLOSE() line:Hide(); watch:Hide() end
events:SetScript("OnEvent", function(_, event, ...)
  local handler = handlers[event]
  if handler then Safe(handler, ...) end
end)
for event in pairs(handlers) do pcall(events.RegisterEvent, events, event) end
G.OnChange(function(what) if what.prices or what.inventory or what.recipes or what.all then dirty = true end end)
