-- Clean Forever: the smooth warm look of BindCards' Clean Forever theme for
-- the goblin's windows (the main window, its side tabs, rows, buttons, cards,
-- the briefing, the sale card, the craft line, the tracker's header).
-- On only while settings.look == "clean" (/goblin look); Legacy is the
-- default, and switching back hides every piece and gives the Legacy art
-- (Skin.lua) back as it was.
--
-- Art: Media\Clean\*.png, made by tools\clean_art.py (tokens: docs\CLEAN-SKIN.md).
-- Each skinned surface registers here once (Skin.lua's builders and a few
-- lines in UI.lua), with its role and the Legacy pieces it covers.
-- Decorations only: no geometry, strata, scripts or click targets change.
local G = TenMinuteGoblin
local S = G.Skin
local Clean = { items = setmetatable({}, { __mode = "k" }), texts = setmetatable({}, { __mode = "k" }) }
S.Clean = Clean

local DIR = "Interface\\AddOns\\TenMinuteGoblin\\Media\\Clean\\"
-- size / margin / outset in texels: must match SPEC in tools\clean_art.py.
local ART = {
  window = { size = 64, margin = 12 }, panel = { size = 64, margin = 8 }, well = { size = 64, margin = 8 },
  button = { size = 64, margin = 6 }, button_down = { size = 64, margin = 6 },
  tab_selected = { size = 64, margin = 10 },
  rim8 = { size = 64, margin = 12 }, rim6 = { size = 64, margin = 8 }, rim5 = { size = 64, margin = 6 },
  glow = { size = 64, margin = 22, outset = 14 },
  shadow = { size = 128, margin = 48, outset = 24 },
  close = { size = 32 },
}
Clean.ART, Clean.DIR = ART, DIR
-- The window's smooth plate inside the frame {left, top, right, bottom}: the
-- content keeps 14 px on each side; the side tabs start 2 px right of it.
Clean.WINDOW_INSET = { 12, 8, 8, 0 }
-- A side tab's plate inside its frame: centred on the glyph (CENTER -4, 0).
Clean.TAB_INSET = { 0, 3, 8, 3 }

local function Hex(hex)
  return { tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255, 1 }
end
Clean.Hex = Hex
-- Tokens (docs\CLEAN-SKIN.md), the same values as BindCards.
local C = {
  gold = Hex("F2CC6B"), line = Hex("4A3620"), border = Hex("5A4326"), lineStrong = Hex("7A5C2E"),
  hoverRim = { 0.780, 0.620, 0.300, 1 }, cross = Hex("D9C7A3"),
  panel = Hex("1C130C"), raised = Hex("2A1D11"), row = Hex("1E140D"), wellRim = Hex("3A2A18"),
  title = Hex("FFF3D6"), text = Hex("F0E2C4"), muted = Hex("B8A584"), faint = Hex("8F7D60"),
  goldInk = Hex("FFE7A6"),
}
Clean.colors = C

-- The looks (settings.look): the first is the default.
S.LOOKS = { { "legacy", "Legacy" }, { "clean", "Clean Forever" } }

function Clean:On()
  local db = G.db
  return not self.suspended and type(db) == "table" and type(db.settings) == "table" and db.settings.look == "clean"
end

---------------------------------------------------------------------------
-- Inks: Skin.lua's palette tables, swapped in place while Clean is on, so
-- every S.Color call (and every S.Text it recorded) takes the Clean ink.
---------------------------------------------------------------------------
local INKS = { GOLD = "F0E2C4", YELLOW = "F2CC6B", GREY = "B8A584", DIM = "9C8A6B", WHITE = "FFF3D6" }
Clean.INKS = INKS
local legacyInks, palette = {}, {}
for key in pairs(INKS) do
  legacyInks[key] = { S[key][1], S[key][2], S[key][3] }
  palette[S[key]] = true
end
local function SetInks(clean)
  for key, hex in pairs(INKS) do
    local from, to = clean and Hex(hex) or legacyInks[key], S[key]
    to[1], to[2], to[3] = from[1], from[2], from[3]
  end
end

---------------------------------------------------------------------------
-- Nine-slice
---------------------------------------------------------------------------
-- Fixed corners, stretched edges and centre, cut with SetTexCoord. "hollow"
-- pieces (rims, glows) have no centre. Glow and shadow reach past the edges.
-- Every piece is pinned by two anchors to the edges of `anchor` (never placed
-- by size): neighbours share one anchor and round to the same physical pixel,
-- so no seam opens at odd UI scales (BindCards 0.6.3).
local function Slice(owner, anchor, inset, name, layer, sub, hollow)
  local art = { pieces = {}, name = name }
  local l, t, r, b = inset[1], inset[2], inset[3], inset[4]
  function art:Update()
    local w, h = anchor:GetSize()
    if type(w) ~= "number" or type(h) ~= "number" then return end
    w, h = w - l - r, h - t - b
    if w <= 0 or h <= 0 then return end
    if self.w == w and self.h == h and self.drawn == self.name then return end
    self.w, self.h, self.drawn = w, h, self.name
    local spec = ART[self.name]
    local o = spec.outset or 0
    local m = math.min(spec.margin, (w + 2 * o) / 2, (h + 2 * o) / 2)
    local u = spec.margin / spec.size
    local e = m - o
    local file = DIR .. self.name .. ".png"
    local xs = { { "LEFT", l - o, "LEFT", l + e, 0, u }, { "LEFT", l + e, "RIGHT", -r - e, u, 1 - u },
      { "RIGHT", -r - e, "RIGHT", -r + o, 1 - u, 1 } }
    local ys = { { "TOP", -t + o, "TOP", -t - e, 0, u }, { "TOP", -t - e, "BOTTOM", b + e, u, 1 - u },
      { "BOTTOM", b + e, "BOTTOM", b - o, 1 - u, 1 } }
    local index = 0
    for row = 1, 3 do
      for col = 1, 3 do
        if not (hollow and row == 2 and col == 2) then
          index = index + 1
          local piece = self.pieces[index]
          if not piece then
            piece = owner:CreateTexture(nil, layer, nil, sub)
            if self.blend and piece.SetBlendMode then piece:SetBlendMode(self.blend) end
            if self.tint then piece:SetVertexColor(unpack(self.tint)) end
            self.pieces[index] = piece
          end
          local x, y = xs[col], ys[row]
          piece:SetTexture(file)
          piece:SetTexCoord(x[5], x[6], y[5], y[6])
          piece:ClearAllPoints()
          piece:SetPoint("TOPLEFT", anchor, y[1] .. x[1], x[2], y[2])
          piece:SetPoint("BOTTOMRIGHT", anchor, y[3] .. x[3], x[4], y[4])
          piece:SetAlpha(self.visible and 1 or 0)
          piece:SetShown(self.visible == true)
        end
      end
    end
  end
  function art:SetArt(newName) self.name = newName end
  function art:SetShown(show)
    self.visible = show and true or false
    if show then self:Update() end
    for _, piece in ipairs(self.pieces) do piece:SetAlpha(self.visible and 1 or 0); piece:SetShown(self.visible) end
  end
  function art:Tint(r, g, b, a)
    a = a or 1
    local tint = self.tint
    if tint and tint[1] == r and tint[2] == g and tint[3] == b and tint[4] == a then return end
    self.tint = { r, g, b, a }
    for _, piece in ipairs(self.pieces) do piece:SetVertexColor(r, g, b, a) end
  end
  return art
end
Clean.Slice = Slice

-- Neutral ramps are darker than white: lift the tint so the middle of the
-- piece shows the colour asked for, without clipping bright ones.
local function Lift(color, k, shade)
  local top = math.max(color[1], color[2], color[3], 0.001)
  k = math.min(k, 1 / top) * (shade or 1)
  return color[1] * k, color[2] * k, color[3] * k, color[4] or 1
end

-- One visual of an item, made on first use; each has its own slices.
local function Part(item, key, name, layer, sub, hollow, blend)
  local v = item.visuals
  local part = v[key]
  if not part then
    part = Slice(item.frame, item.anchor, item.inset, name, layer, sub, hollow)
    part.blend = blend
    v[key] = part
  end
  part:SetArt(name)
  return part
end

---------------------------------------------------------------------------
-- Registration
---------------------------------------------------------------------------
-- role: window | card | well | row | icon | thumb | button | sidetab
-- o: textures / plates / frames (the Legacy pieces it covers), anchor, inset
-- {l, t, r, b}, heading (a title FontString), chrome (the close button's
-- parent), onClose, float (a card's soft shadow), icon / mask / iconShape
-- (a side tab's glyph), selected (function).
function Clean:Add(frame, role, o)
  if not frame or not frame.CreateTexture then return end
  o = o or {}
  local item = self.items[frame]
  if not item then
    item = { frame = frame, role = role, visuals = {}, saved = {}, textures = {}, plates = {}, frames = {} }
    self.items[frame] = item
    if frame.HookScript then
      frame:HookScript("OnSizeChanged", function() if Clean:On() then Clean:Paint(frame) end end)
      if role == "button" then
        frame:HookScript("OnMouseDown", function() item.pressed = true; Clean:Paint(frame) end)
        frame:HookScript("OnMouseUp", function() item.pressed = false; Clean:Paint(frame) end)
        frame:HookScript("OnHide", function() if item.pressed then item.pressed = false; Clean:Paint(frame) end end)
        frame:HookScript("OnEnable", function() Clean:Paint(frame) end)
        frame:HookScript("OnDisable", function() Clean:Paint(frame) end)
      end
    end
  end
  item.role = role
  item.anchor = o.anchor or item.anchor or frame
  item.inset = o.inset or item.inset or { 0, 0, 0, 0 }
  for _, key in ipairs({ "selected", "heading", "chrome", "onClose", "float", "icon", "mask", "iconShape" }) do
    if o[key] ~= nil then item[key] = o[key] end
  end
  for _, key in ipairs({ "textures", "plates", "frames" }) do
    for _, piece in ipairs(o[key] or {}) do item[key][#item[key] + 1] = piece end
  end
  self:Paint(frame)
  return item
end

---------------------------------------------------------------------------
-- Hide / give back the Legacy pieces
---------------------------------------------------------------------------
local function CoverLegacy(item)
  for _, texture in ipairs(item.textures) do
    if item.saved[texture] == nil then item.saved[texture] = texture:GetAlpha() end
    texture:SetAlpha(0)
  end
  for _, plate in ipairs(item.plates) do plate:SetShown(false) end
  for _, frame in ipairs(item.frames) do
    if item.saved[frame] == nil then item.saved[frame] = frame:IsShown() and true or false end
    frame:Hide()
  end
end

local function GiveBack(item)
  for _, visual in pairs(item.visuals) do visual:SetShown(false) end
  if item.closeButton then item.closeButton:Hide() end
  for _, plate in ipairs(item.plates) do plate:SetShown(true) end
  for object, saved in pairs(item.saved) do
    if type(saved) == "boolean" then
      if saved then object:Show() end
    else
      object:SetAlpha(saved)
    end
  end
  for k in pairs(item.saved) do item.saved[k] = nil end
  if item.headingInk then item.heading:SetTextColor(unpack(item.headingInk)); item.headingInk = nil end
  if item.iconCovered then
    local icon, shape = item.icon, item.iconShape
    icon:SetSize(shape.w, shape.h)
    if icon.SetTexCoord then icon:SetTexCoord(unpack(shape.coords)) end
    if item.mask and icon.AddMaskTexture then icon:AddMaskTexture(item.mask) end
    item.iconCovered = nil
  end
  if item.role == "button" and S.LabelColor then S.LabelColor(item.frame) end
end

---------------------------------------------------------------------------
-- Painting
---------------------------------------------------------------------------
local function Show(part, r, g, b, a)
  part:Tint(r, g, b, a)
  part:SetShown(true)
end
local function Off(v, ...)
  for _, key in ipairs({ ... }) do if v[key] then v[key]:SetShown(false) end end
end

-- The window's own close: the cross alone at rest; under the mouse a raised
-- plate and a gold cross (all in the HIGHLIGHT layer). The Legacy close is
-- hidden outright while Clean is on, never only faded (two crosses).
local function CloseButton(item)
  if item.closeButton then return item.closeButton end
  local parent = item.chrome or item.frame
  local close = CreateFrame("Button", nil, parent)
  close:SetSize(20, 20)
  close:SetPoint("TOPRIGHT", item.anchor, "TOPRIGHT", -item.inset[3] - 6, -item.inset[2] - 9)
  close:SetScript("OnClick", function() if item.onClose then item.onClose() end end)
  if close.SetFrameLevel and parent.GetFrameLevel then close:SetFrameLevel((parent:GetFrameLevel() or 1) + 2) end
  close.cross = close:CreateTexture(nil, "OVERLAY", nil, 7)
  close.cross:SetTexture(DIR .. "close.png")
  close.cross:SetPoint("CENTER"); close.cross:SetSize(13, 13)
  close.cross:SetVertexColor(unpack(C.cross))
  close.plate = Slice(close, close, { 0, 0, 0, 0 }, "button", "HIGHLIGHT", 0)
  close.plate:Tint(Lift(C.raised, 1 / 0.70))
  close.rim = Slice(close, close, { 0, 0, 0, 0 }, "rim5", "HIGHLIGHT", 1, true)
  close.rim:Tint(unpack(C.border))
  close.hot = close:CreateTexture(nil, "HIGHLIGHT", nil, 7)
  close.hot:SetTexture(DIR .. "close.png")
  close.hot:SetPoint("CENTER"); close.hot:SetSize(13, 13)
  close.hot:SetVertexColor(unpack(C.gold))
  close.plate:SetShown(true); close.rim:SetShown(true)
  item.closeButton = close
  return close
end

-- Hover: a warm rim and a soft lift in the HIGHLIGHT layer, so it follows the
-- mouse without touching the window's own OnEnter scripts (rows and buttons
-- get SetScript("OnEnter") for tooltips, which would wipe a HookScript).
local function Hover(item, rimColor, lift)
  local v = item.visuals
  Show(Part(item, "hoverRim", "rim5", "HIGHLIGHT", 1, true), unpack(rimColor or C.hoverRim))
  if lift then Show(Part(item, "hoverLift", "button", "HIGHLIGHT", 0, false, "ADD"), lift[1], lift[2], lift[3], 1)
  else Off(v, "hoverLift") end
end
local LIFT, SOFT_LIFT = { 0.16, 0.11, 0.05 }, { 0.09, 0.06, 0.03 }

function Clean:Paint(frame)
  local item = self.items[frame]
  if not item or item.painting then return end
  item.painting = true
  if not self:On() then
    if item.covered then GiveBack(item); item.covered = nil end
    item.painting = nil
    return
  end
  CoverLegacy(item)
  item.covered = true
  local v, role = item.visuals, item.role
  local disabled = frame.IsEnabled and not frame:IsEnabled() or false
  local pressed = item.pressed and not disabled or false
  local selected = item.selected and item.selected() and true or false

  if role == "window" then
    Show(Part(item, "shadow", "shadow", "BACKGROUND", -8), 1, 1, 1, 1)
    Show(Part(item, "fill", "window", "BACKGROUND", -3), 1, 1, 1, 1)
    Show(Part(item, "rim", "rim8", "BORDER", 1, true), unpack(C.lineStrong))
    if item.heading then
      if not item.headingInk then item.headingInk = { item.heading:GetTextColor() } end
      item.heading:SetTextColor(unpack(C.title))
    end
    CloseButton(item):Show()
  elseif role == "card" then
    if item.float then Show(Part(item, "shadow", "shadow", "BACKGROUND", -8), 1, 1, 1, 1) end
    Show(Part(item, "fill", "panel", "BACKGROUND", -3), Lift(C.panel, 1 / 0.84))
    Show(Part(item, "rim", "rim6", "BORDER", 1, true), unpack(item.float and C.lineStrong or C.line))
  elseif role == "well" then
    Show(Part(item, "fill", "well", "BACKGROUND", -3), 1, 1, 1, 1)
    Show(Part(item, "rim", "rim5", "BORDER", 1, true), unpack(C.wellRim))
  elseif role == "row" then
    -- one line of a list: a quiet raised strip, a warm rim under the mouse
    Show(Part(item, "fill", "button", "BACKGROUND", -3), Lift(C.row, 1 / 0.70))
    Show(Part(item, "rim", "rim5", "BORDER", 1, true), unpack(C.line))
    Hover(item, nil, SOFT_LIFT)
  elseif role == "thumb" then
    -- the list's slider thumb: a soft gold capsule
    Show(Part(item, "fill", "button", "ARTWORK", 1), Lift(C.hoverRim, 1 / 0.88, 0.85))
  elseif role == "icon" then
    -- a small call button (Done / Later / Pass / Keep): its glyph alone at
    -- rest, a raised plate under the mouse
    Show(Part(item, "hoverFill", "button", "HIGHLIGHT", -1), Lift(C.raised, 1 / 0.70))
    Hover(item, nil, nil)
  elseif role == "sidetab" then
    if selected then
      Show(Part(item, "glow", "glow", "BACKGROUND", -7, true), C.gold[1], C.gold[2], C.gold[3], 0.6)
      Show(Part(item, "fill", "tab_selected", "BACKGROUND", -3), 1, 1, 1, 1)
      Show(Part(item, "rim", "rim5", "BORDER", 1, true), unpack(C.gold))
      Off(v, "hoverRim", "hoverLift")
    else
      Off(v, "glow")
      Show(Part(item, "fill", "button", "BACKGROUND", -3), Lift(C.raised, 1 / 0.70))
      Show(Part(item, "rim", "rim5", "BORDER", 1, true), unpack(C.border))
      Hover(item, nil, LIFT)
    end
    local icon = item.icon
    if icon and item.iconShape and not item.iconCovered then
      if item.mask and icon.RemoveMaskTexture then icon:RemoveMaskTexture(item.mask) end
      icon:SetSize(26, 26)
      if icon.SetTexCoord then icon:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
      item.iconCovered = true
    end
  else -- button
    local primary = frame.tmgPrimary == true
    if primary then
      -- The main press: bronze with a gold rim and gold ink, like a picked
      -- tab. Never a bright gold fill (BindCards 0.6.2: "a mobile game").
      local shade = disabled and 0.55 or pressed and 0.80 or 1
      Off(v, "glow")
      Show(Part(item, "fill", "tab_selected", "BACKGROUND", -3), shade, shade, shade, 1)
      Show(Part(item, "rim", "rim5", "BORDER", 1, true), C.gold[1], C.gold[2], C.gold[3], disabled and 0.5 or 1)
      if not disabled then
        Show(Part(item, "hoverGlow", "glow", "HIGHLIGHT", -1, true), C.gold[1], C.gold[2], C.gold[3], 0.35)
        Hover(item, C.gold, LIFT)
      else
        Off(v, "hoverGlow", "hoverRim", "hoverLift")
      end
    elseif selected then
      Show(Part(item, "glow", "glow", "BACKGROUND", -7, true), C.gold[1], C.gold[2], C.gold[3], disabled and 0 or 0.6)
      Show(Part(item, "fill", "tab_selected", "BACKGROUND", -3), 1, 1, 1, 1)
      Show(Part(item, "rim", "rim5", "BORDER", 1, true), unpack(C.gold))
      Off(v, "hoverRim", "hoverLift", "hoverGlow")
    else
      Off(v, "glow", "hoverGlow")
      Show(Part(item, "fill", pressed and "button_down" or "button", "BACKGROUND", -3),
        Lift(C.raised, 1 / 0.70, disabled and 0.6 or 1))
      local rim = pressed and C.gold or C.border
      Show(Part(item, "rim", "rim5", "BORDER", 1, true), rim[1], rim[2], rim[3], disabled and 0.5 or 1)
      if not disabled then Hover(item, nil, LIFT) else Off(v, "hoverRim", "hoverLift") end
    end
    if S.LabelColor then S.LabelColor(frame) end
  end
  item.painting = nil
end

---------------------------------------------------------------------------
-- Refresh, restore, the look choice
---------------------------------------------------------------------------
function Clean:Refresh()
  local on = self:On()
  SetInks(on)
  -- texts first: a button's paint then sets its own label's ink
  for font, color in pairs(S.inks or {}) do
    if palette[color] and font.SetTextColor then font:SetTextColor(color[1], color[2], color[3]) end
  end
  for frame in pairs(self.items) do self:Paint(frame) end
end

-- Give every surface back to the Legacy art untouched.
function Clean:Restore()
  self.suspended = true
  self:Refresh()
  self.suspended = nil
end

-- The look now: "legacy" or "clean".
function G.Look()
  return Clean:On() and "clean" or "legacy"
end

-- /goblin look [legacy | clean]: the given look, else the other one.
-- Returns the look's name ("Clean Forever"), or nil before the saved data.
function G.SetLook(value)
  local db = G.db
  if type(db) ~= "table" or type(db.settings) ~= "table" then return nil end
  if value == nil or value == "" then value = G.Look() == "clean" and "legacy" or "clean" end
  if value ~= "clean" then value = "legacy" end
  if value == "clean" then db.settings.look = "clean" else db.settings.look = nil end
  Clean:Refresh()
  if G.UI and G.UI.Refresh then pcall(G.UI.Refresh) end
  for _, look in ipairs(S.LOOKS) do if look[1] == value then return look[2] end end
end

-- Surfaces made before the saved data (the sale card, the craft line) paint
-- once it is read (Core reads it at PLAYER_LOGIN, after this file's frame).
if CreateFrame then
  local f = CreateFrame("Frame")
  if f.RegisterEvent then
    f:RegisterEvent("PLAYER_LOGIN")
    f:SetScript("OnEvent", function()
      if C_Timer and C_Timer.After then C_Timer.After(0, function() Clean:Refresh() end) else Clean:Refresh() end
    end)
  end
end

return Clean
