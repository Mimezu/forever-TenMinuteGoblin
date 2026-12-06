-- The suite's Legacy look, copied small from Gamepad Companion's OptionsSkin
-- (itself from Forever Names / Companion Journal): the native NineSlice
-- window, leather from the Legacy-Challenge-BG atlas, plate buttons from the
-- common-button-list atlas, side tabs from common-sidetab, FRIZQT text in
-- gold, warm cards with hairline edges, short fade-ins. No dependency.
-- The Clean Forever look (CleanSkin.lua, /goblin look) covers what these
-- builders make while it is chosen; S.Clean is nil until that file loads.
local S = {}
TenMinuteGoblin.Skin = S

S.FONT = "Fonts\\FRIZQT__.TTF"
S.GOLD, S.YELLOW, S.GREY, S.DIM = { 0.94, 0.86, 0.69 }, { 1, 0.82, 0 }, { 0.78, 0.78, 0.78 }, { 0.62, 0.62, 0.62 }
S.GREEN, S.RED, S.WHITE = { 0.45, 0.9, 0.5 }, { 1, 0.45, 0.4 }, { 1, 1, 1 }
local MEDIA = "Interface\\AddOns\\TenMinuteGoblin\\Media\\"
-- Every text's palette colour (S.Text, S.Color): a look change re-inks them.
S.inks = setmetatable({}, { __mode = "k" })
local function Clean(frame, role, o)
  if S.Clean then return S.Clean:Add(frame, role, o) end
end
-- S.Role(frame, role, { textures = { the Legacy pieces it covers } }): a
-- surface the window made itself (a row, a card) joins Clean Forever.
S.Role = Clean

local function Texture(frame, atlas, layer, sub)
  local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, sub or 0)
  t:SetAtlas(atlas, true)
  return t
end

-- Nine pieces of a native atlas around a frame; the smooth middle texel is
-- repeated, never the ornamented edge (seams).
local function Plate(frame, atlas, borderOnly)
  local art = { pieces = {} }
  function art:Update()
    local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
    if not info then return end
    local w, h = frame:GetSize()
    if not w or not h or w <= 0 or h <= 0 then return end
    if self.w == w and self.h == h then return end
    self.w, self.h = w, h
    local x, y = math.min(5, w / 2, info.width / 2), math.min(5, h / 2, info.height / 2)
    local iw, ih = info.width, info.height
    local sections = {
      { 0, 0, x, y, 0, 0, x, y }, { w - x, 0, x, y, iw - x, 0, x, y },
      { 0, h - y, x, y, 0, ih - y, x, y }, { w - x, h - y, x, y, iw - x, ih - y, x, y },
      { x, 0, w - 2 * x, y, math.floor(iw / 2), 0, 1, y },
      { x, h - y, w - 2 * x, y, math.floor(iw / 2), ih - y, 1, y },
      { 0, y, x, h - 2 * y, 0, math.floor(ih / 2), x, 1 },
      { w - x, y, x, h - 2 * y, iw - x, math.floor(ih / 2), x, 1 },
      { x, y, w - 2 * x, h - 2 * y, x, y, iw - 2 * x, ih - 2 * y },
    }
    for i, p in ipairs(sections) do
      if borderOnly and i == 9 then break end
      local t = self.pieces[i] or frame:CreateTexture(nil, borderOnly and "BORDER" or "BACKGROUND", nil, borderOnly and 1 or -2)
      self.pieces[i] = t
      t:SetTexture(info.file or info.filename)
      local du, dv = info.rightTexCoord - info.leftTexCoord, info.bottomTexCoord - info.topTexCoord
      t:SetTexCoord(info.leftTexCoord + du * p[5] / iw, info.leftTexCoord + du * (p[5] + p[7]) / iw,
        info.topTexCoord + dv * p[6] / ih, info.topTexCoord + dv * (p[6] + p[8]) / ih)
      t:ClearAllPoints(); t:SetPoint("TOPLEFT", frame, "TOPLEFT", p[1], -p[2])
      t:SetSize(math.max(0.01, p[3]), math.max(0.01, p[4]))
      t:SetShown(self.visible ~= false)
    end
  end
  function art:SetShown(show)
    self.visible = show
    if show then self:Update() end
    for _, t in ipairs(self.pieces) do t:SetAlpha(1); t:SetShown(show) end
  end
  function art:Tint(color)
    for _, t in ipairs(self.pieces) do t:SetVertexColor(color[1], color[2], color[3], color[4] or 1) end
  end
  art:Update()
  return art
end
S.Plate = Plate

local function Leather(frame)
  local t = Texture(frame, "Legacy-Challenge-BG", "BACKGROUND", -4)
  t:ClearAllPoints(); t:SetPoint("TOPLEFT", 3, -3); t:SetPoint("BOTTOMRIGHT", -3, 3)
  local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Legacy-Challenge-BG")
  if info then
    local du, dv = info.rightTexCoord - info.leftTexCoord, info.bottomTexCoord - info.topTexCoord
    t:SetTexture(info.file or info.filename)
    t:SetTexCoord(info.leftTexCoord + 0.05 * du, info.rightTexCoord - 0.05 * du,
      info.topTexCoord + 0.20 * dv, info.bottomTexCoord - 0.02 * dv)
  end
  return t
end

-- The calm surface texture (Gamepad Companion's Media\surface) tiled on a
-- region; a flat wash when the file is missing.
function S.Surface(parent, layer, sub, shade)
  local tex = parent:CreateTexture(nil, layer or "BACKGROUND", nil, sub or -3)
  local ok, loaded = pcall(tex.SetTexture, tex, MEDIA .. "surface", "REPEAT", "REPEAT")
  if not ok or loaded == false then
    tex:SetColorTexture(0.12, 0.09, 0.05, 0.6)
  else
    if tex.SetHorizTile then tex:SetHorizTile(true) end
    if tex.SetVertTile then tex:SetVertTile(true) end
  end
  if shade then tex:SetVertexColor(shade, shade, shade, 1) end
  return tex
end

function S.Gradient(tex, orient, a, b)
  tex:SetColorTexture(1, 1, 1, 1)
  if tex.SetGradient and type(CreateColor) == "function" then
    local ok = pcall(tex.SetGradient, tex, orient, CreateColor(a[1], a[2], a[3], a[4] or 1), CreateColor(b[1], b[2], b[3], b[4] or 1))
    if ok then return end
  end
  tex:SetColorTexture(b[1], b[2], b[3], b[4] or 1)
end

-- A short fade-in: one AnimationGroup per region, made once.
function S.FadeIn(region, duration)
  if not (region and type(region.CreateAnimationGroup) == "function") then return end
  local ag = rawget(region, "tmgFade")
  if type(ag) ~= "table" then
    ag = region:CreateAnimationGroup()
    if type(ag) ~= "table" or type(ag.CreateAnimation) ~= "function" then return end
    local a = ag:CreateAnimation("Alpha")
    if type(a) ~= "table" or type(a.SetFromAlpha) ~= "function" then return end
    a:SetFromAlpha(0); a:SetToAlpha(1); a:SetDuration(duration or 0.12)
    if a.SetSmoothing then a:SetSmoothing("OUT") end
    region.tmgFade = ag
  end
  ag:Stop(); ag:Play()
end

---------------------------------------------------------------------------
-- Text
---------------------------------------------------------------------------

function S.Text(parent, value, x, y, width, size, color)
  local font = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  font:SetFont(S.FONT, size or 12, "")
  if x then font:SetPoint("TOPLEFT", x, y) end
  if width then font:SetWidth(width) end
  font:SetJustifyH("LEFT")
  color = color or S.GOLD
  font:SetTextColor(color[1], color[2], color[3])
  S.inks[font] = color
  font:SetText(value or "")
  return font
end

function S.Note(parent, x, y, width, lines, size, color)
  local font = S.Text(parent, "", x, y, width, size or 11, color or S.GREY)
  font:SetHeight(math.ceil((size or 11) * 1.25 * (lines or 2)))
  font:SetJustifyV("TOP")
  if font.SetMaxLines then font:SetMaxLines(lines or 2) end
  return font
end

function S.Color(font, color)
  font:SetTextColor(color[1], color[2], color[3])
  S.inks[font] = color
end

-- A yellow heading with a fading gold rule under it.
function S.Heading(parent, value, x, y, width)
  local label = S.Text(parent, value, x + 4, y, width, 11, S.YELLOW)
  label:SetWordWrap(false) -- a long title ends in an ellipsis, never on the rows
  local rule = parent:CreateTexture(nil, "ARTWORK")
  S.Gradient(rule, "HORIZONTAL", { 1, 0.82, 0, 0.45 }, { 1, 0.82, 0, 0 })
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", x, y - 16)
  rule:SetWidth(width)
  label.rule = rule
  return label
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------

local function ShowTooltip(self)
  if not GameTooltip then return end
  local full = self.label and self.label.IsTruncated and self.label:IsTruncated() and self.label:GetText() or nil
  if not self.tipTitle and not full then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(full or self.tipTitle, 1, 0.82, 0)
  if full and self.tipTitle and self.tipTitle ~= full then GameTooltip:AddLine(self.tipTitle, 1, 1, 1, true) end
  if self.tipBody then GameTooltip:AddLine(self.tipBody, 1, 1, 1, true) end
  GameTooltip:Show()
end
S.ShowTooltip = ShowTooltip

local function HideTooltip(self)
  if GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == self then GameTooltip:Hide() end
end
S.HideTooltip = HideTooltip

function S.Tooltip(frame, title, body)
  frame.tipTitle, frame.tipBody = title, body
end

local function LabelColor(button)
  local label = button.label
  if not label then return end
  if not button:IsEnabled() then S.Color(label, S.DIM)
  elseif (button.selected or button.tmgPrimary) and S.Clean and S.Clean:On() then S.Color(label, S.Clean.colors.goldInk)
  elseif button.selected then S.Color(label, S.YELLOW)
  else S.Color(label, S.GOLD) end
end
S.LabelColor = LabelColor

-- The plate on any button: atlas rim, surface fill, an amber hover wash.
function S.Button(button)
  local art = Plate(button, "common-button-list-collapseExpand")
  local fill = S.Surface(button, "BACKGROUND", -1, 0.85)
  fill:SetPoint("TOPLEFT", 4, -4); fill:SetPoint("BOTTOMRIGHT", -4, 4)
  local hover = button:CreateTexture(nil, "HIGHLIGHT")
  hover:SetPoint("TOPLEFT", 4, -4); hover:SetPoint("BOTTOMRIGHT", -4, 4)
  hover:SetColorTexture(1, 0.7, 0.2, 0.12)
  local pressed = false
  local function Update()
    local shade = not button:IsEnabled() and 0.45 or pressed and 0.7 or 1
    art:Tint({ shade, shade, shade, 1 })
  end
  button:HookScript("OnSizeChanged", function() art:Update() end)
  button:HookScript("OnMouseDown", function() pressed = true; Update() end)
  button:HookScript("OnMouseUp", function() pressed = false; Update() end)
  button:HookScript("OnHide", function() pressed = false; Update() end)
  button:HookScript("OnEnable", Update); button:HookScript("OnDisable", Update)
  Clean(button, "button", { plates = { art }, textures = { fill, hover } })
  return art
end

-- Plate button with a centred label.
function S.NewButton(parent, label, x, y, width, action, size, height)
  local button = CreateFrame("Button", nil, parent, "BackdropTemplate")
  if x then button:SetPoint("TOPLEFT", x, y) end
  button:SetSize(width, height or 26)
  button.label = button:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  button.label:SetFont(S.FONT, size or 12, "")
  button.label:SetPoint("LEFT", 5, 0)
  button.label:SetPoint("RIGHT", -5, 0)
  button.label:SetJustifyH("CENTER")
  button.label:SetWordWrap(false)
  button.label:SetText(label)
  S.Button(button)
  button.selection = button:CreateTexture(nil, "BACKGROUND", nil, -1)
  button.selection:SetPoint("TOPLEFT", 4, -4)
  button.selection:SetPoint("BOTTOMRIGHT", -4, 4)
  button.selection:SetColorTexture(1, 0.72, 0.2, 0.2)
  button.selection:Hide()
  Clean(button, "button", { textures = { button.selection }, selected = function() return button.selected end })
  button:SetScript("OnEnter", ShowTooltip)
  button:SetScript("OnLeave", HideTooltip)
  button:HookScript("OnEnable", LabelColor)
  button:HookScript("OnDisable", LabelColor)
  if action then button:SetScript("OnClick", action) end
  LabelColor(button)
  return button
end

function S.SetSelected(button, value)
  button.selected = value == true
  if button.selection then button.selection:SetShown(button.selected) end
  LabelColor(button)
  if S.Clean then S.Clean:Paint(button) end
end

-- The main press of a page (Next, Post, Buy, Scan): in Clean Forever bronze
-- with a gold rim and gold ink; in Legacy a plate like the rest.
function S.Primary(button)
  button.tmgPrimary = true
  LabelColor(button)
  if S.Clean then S.Clean:Paint(button) end
  return button
end

-- Joined choice: one row of plates, one selected (Today / Week / Month / All).
function S.Segments(parent, labels, x, y, width, height, onPick)
  local group = { buttons = {} }
  local each = math.floor(width / #labels)
  for i, label in ipairs(labels) do
    local b = S.NewButton(parent, label, x + (i - 1) * each, y, each, nil, 12, height)
    b:SetScript("OnClick", function()
      group:Select(i)
      if onPick then onPick(i) end
    end)
    group.buttons[i] = b
  end
  function group:Select(index)
    self.index = index
    for i, b in ipairs(self.buttons) do S.SetSelected(b, i == index) end
  end
  return group
end

---------------------------------------------------------------------------
-- Cards and side tabs
---------------------------------------------------------------------------

-- Warm card with hairline edges and, with a title, a title band.
function S.Card(parent, title, x, y, width, height)
  local card = CreateFrame("Frame", nil, parent)
  if x then card:SetPoint("TOPLEFT", x, y) end
  card:SetSize(width, height)
  local surface = S.Surface(card, "BACKGROUND", -3)
  surface:SetPoint("TOPLEFT", 1, -1); surface:SetPoint("BOTTOMRIGHT", -1, 1)
  local wash = card:CreateTexture(nil, "BACKGROUND", nil, -2)
  wash:SetAllPoints()
  S.Gradient(wash, "VERTICAL", { 0.16, 0.11, 0.05, 0.22 }, { 0.25, 0.17, 0.085, 0.14 })
  local function Edge(a1, a2, w, h, alpha)
    local line = card:CreateTexture(nil, "BORDER")
    line:SetPoint(a1); line:SetPoint(a2)
    if w then line:SetWidth(w) else line:SetHeight(h) end
    line:SetColorTexture(0.68, 0.50, 0.26, alpha)
    return line
  end
  local legacy = { surface, wash, -- (what Clean Forever covers)
    Edge("TOPLEFT", "TOPRIGHT", nil, 1, 0.55), Edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1, 0.3),
    Edge("TOPLEFT", "BOTTOMLEFT", 1, nil, 0.3), Edge("TOPRIGHT", "BOTTOMRIGHT", 1, nil, 0.3) }
  if title then
    local band = card:CreateTexture(nil, "BACKGROUND", nil, -1)
    band:SetPoint("TOPLEFT", 1, -1); band:SetPoint("TOPRIGHT", -1, -1); band:SetHeight(29)
    S.Gradient(band, "VERTICAL", { 0.35, 0.24, 0.1, 0 }, { 0.35, 0.24, 0.1, 0.35 })
    local shade = card:CreateTexture(nil, "BACKGROUND", nil, -1)
    shade:SetPoint("TOPLEFT", 1, -31); shade:SetPoint("TOPRIGHT", -1, -31); shade:SetHeight(6)
    S.Gradient(shade, "VERTICAL", { 0, 0, 0, 0 }, { 0, 0, 0, 0.25 })
    card.title = S.Text(card, title, 12, -10, width - 24, 12, S.YELLOW)
    card.right = S.Text(card, "", nil, nil, nil, 11, S.GREY)
    card.right:SetPoint("TOPRIGHT", -12, -10)
    card.right:SetJustifyH("RIGHT")
    table.insert(legacy, band); table.insert(legacy, shade)
    local line = card:CreateTexture(nil, "BORDER")
    line:SetPoint("TOPLEFT", 10, -30); line:SetSize(width - 20, 1)
    line:SetColorTexture(0.68, 0.50, 0.26, 0.25)
    local divider = card:CreateTexture(nil, "BORDER", nil, 1)
    local ok, loaded = pcall(divider.SetTexture, divider, MEDIA .. "divider")
    if ok and loaded ~= false then
      divider:SetPoint("TOPLEFT", 10, -29); divider:SetSize(width - 20, 3)
      line:Hide()
    else
      divider:Hide()
    end
    table.insert(legacy, line); table.insert(legacy, divider)
  end
  Clean(card, "card", { textures = legacy })
  return card
end

-- A side tab with a glyph (an icon file path), hanging off the window's right
-- edge, as Gamepad Companion's.
S.TAB_SCALE = 0.82
function S.SideTab(window, icon, name, onClick)
  local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("common-sidetab")
  local tab = CreateFrame("Button", nil, window)
  tab:SetSize(info and info.width or 43, info and (info.height - 5) or 55)
  tab:SetScale(S.TAB_SCALE)
  local background = tab:CreateTexture(nil, "BACKGROUND")
  background:SetAtlas("common-sidetab", true)
  background:SetPoint("CENTER")
  local glyph = tab:CreateTexture(nil, "ARTWORK")
  glyph:SetTexture(icon)
  glyph:SetPoint("CENTER", -4, 0)
  local mask = tab.CreateMaskTexture and glyph.AddMaskTexture and tab:CreateMaskTexture()
  if mask then
    glyph:SetSize(50, 50)
    mask:SetAtlas("common-sidetab-mask", true)
    mask:SetPoint("CENTER")
    glyph:AddMaskTexture(mask)
  else
    glyph:SetSize(34, 34)
    if glyph.SetTexCoord then glyph:SetTexCoord(0.07, 0.93, 0.07, 0.93) end
  end
  local shape = mask and { w = 50, h = 50, coords = { 0, 1, 0, 1 } } or { w = 34, h = 34, coords = { 0.07, 0.93, 0.07, 0.93 } }
  tab.icon = glyph
  tab.selected = tab:CreateTexture(nil, "OVERLAY")
  tab.selected:SetAtlas("common-sidetab-selected", true)
  tab.selected:SetPoint("CENTER")
  tab.selected:Hide()
  local hover = tab:CreateTexture(nil, "HIGHLIGHT")
  hover:SetAtlas("common-sidetab-hover", true)
  hover:SetPoint("CENTER")
  local function Paint()
    glyph:SetAlpha(tab.selected:IsShown() and 1 or tab.hovered and 0.95 or 0.8)
  end
  tab.Paint = Paint
  tab:SetScript("OnMouseDown", function() glyph:SetPoint("CENTER", -3, -1) end)
  tab:SetScript("OnMouseUp", function() glyph:SetPoint("CENTER", -4, 0) end)
  tab:SetScript("OnClick", function()
    if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
    onClick()
  end)
  tab:SetScript("OnEnter", function(self)
    tab.hovered = true; Paint()
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(name, 1, 0.82, 0)
    GameTooltip:Show()
  end)
  tab:SetScript("OnLeave", function()
    tab.hovered = false; Paint()
    if GameTooltip then GameTooltip:Hide() end
  end)
  function tab:SetOn(on)
    self.selected:SetShown(on)
    Paint()
    if S.Clean then S.Clean:Paint(self) end
  end
  Paint()
  Clean(tab, "sidetab", { textures = { background, tab.selected, hover }, inset = S.Clean and S.Clean.TAB_INSET,
    icon = glyph, mask = mask or nil, iconShape = shape, selected = function() return tab.selected:IsShown() end })
  return tab
end

---------------------------------------------------------------------------
-- Window chrome: the Forever Names window (native NineSlice border, leather,
-- centred title, close, drag). Content goes inside S.INSET.
---------------------------------------------------------------------------
S.INSET = { left = 26, top = 44, right = 22, bottom = 14 }

function S.Chrome(frame, title, onClose)
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:EnableMouse(true)
  local leather = Leather(frame)
  leather:ClearAllPoints()
  leather:SetPoint("TOPLEFT", 12, -13); leather:SetPoint("BOTTOMRIGHT", -6, 6)
  local legacy = CreateFrame("Frame", nil, frame)
  legacy:SetAllPoints(frame)
  legacy:SetFrameLevel((frame:GetFrameLevel() or 0) + 1)
  local border = CreateFrame("Frame", nil, legacy)
  border:SetPoint("TOPLEFT", 8, -16)
  border:SetPoint("BOTTOMRIGHT", -4, 3)
  border:EnableMouse(false)
  local hasBorder = NineSliceUtil and NineSliceUtil.ApplyLayoutByName
    and pcall(NineSliceUtil.ApplyLayoutByName, border, "ButtonFrameTemplateNoPortrait")
  if not hasBorder and frame.SetBackdrop then
    frame:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
      edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } })
  end
  local top = CreateFrame("Frame", nil, legacy)
  top:SetAllPoints(frame)
  top:SetFrameLevel((legacy:GetFrameLevel() or 0) + 2)
  top:EnableMouse(false)
  local titleArea = CreateFrame("Frame", nil, top)
  titleArea:SetPoint("TOPLEFT", border, "TOPLEFT", 30, -1)
  titleArea:SetPoint("TOPRIGHT", border, "TOPRIGHT", -24, -1)
  titleArea:SetHeight(20)
  titleArea:EnableMouse(false)
  local titleText = titleArea:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  titleText:SetPoint("CENTER")
  titleText:SetWordWrap(false)
  titleText:SetText(title)
  local close = CreateFrame("Button", nil, top, "UIPanelCloseButtonNoScripts")
  close:SetSize(28, 28)
  close:SetPoint("TOPRIGHT", border, "TOPRIGHT", 0, 3)
  local function Close()
    if onClose then onClose() else frame:Hide() end
  end
  close:SetScript("OnClick", Close)
  local drag = CreateFrame("Frame", nil, top)
  drag:SetPoint("TOPLEFT", border, "TOPLEFT", 0, -1)
  drag:SetPoint("TOPRIGHT", close, "TOPLEFT", -4, -2)
  drag:SetHeight(20)
  drag:EnableMouse(true)
  drag:RegisterForDrag("LeftButton")
  drag:SetScript("OnDragStart", function() frame:StartMoving() end)
  drag:SetScript("OnDragStop", function() frame:StopMovingOrSizing() end)
  -- Clean Forever: a smooth plate, its own close; the leather, the metal
  -- border and the Legacy close hidden (the close outright: never two X)
  Clean(frame, "window", { inset = S.Clean and S.Clean.WINDOW_INSET, textures = { leather }, frames = { border, close },
    heading = titleText, chrome = top, onClose = Close })
  return { title = titleText, close = close, border = border }
end

-- Fit a window on small screens without ever enlarging it.
function S.Fit(frame, scale)
  local width, height = frame:GetWidth(), frame:GetHeight()
  if not width or not height or width <= 0 or height <= 0 then return end
  frame:SetScale(math.max(0.5, math.min(scale or 0.9, (UIParent:GetWidth() - 30) / width, (UIParent:GetHeight() - 30) / height)))
end

-- Opt into Frame Gambit's cinematic suite windows, like the suite's others.
function S.RegisterWindow(frame)
  local api = rawget(_G, "FrameGambitAPI")
  if api and type(api.RegisterCinematicWindow) == "function" then pcall(api.RegisterCinematicWindow, frame) end
end

return S
