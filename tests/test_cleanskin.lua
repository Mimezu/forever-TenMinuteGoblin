-- lua5.1 tests\test_cleanskin.lua [addon folder]
-- Clean Forever (CleanSkin.lua) against Skin.lua's real builders on a mocked
-- frame API: the look is registered and chosen by /goblin look (Legacy the
-- default), every role paints without errors, every slice is pinned by two
-- anchors to its frame's edges, and Legacy comes back exactly as it was.
local folder = arg[1] or "."
local fails, passes = 0, 0
local function ok(cond, msg)
  if cond then passes = passes + 1 else fails = fails + 1; print("FAIL " .. msg) end
end
local function Read(path, binary)
  local f = io.open(folder .. "/" .. path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close()
  if binary then return s end
  return (s:gsub("\r\n", "\n"))
end

---------------------------------------------------------------------------
-- The mocked frame API
---------------------------------------------------------------------------
local M = {}; M.__index = M
local made = 0
local function Object(kind, parent)
  made = made + 1
  return setmetatable({ kind = kind, parent = parent, points = {}, hooks = {}, scripts = {}, regions = {},
    width = 0, height = 0, alpha = 1, shown = true, enabled = true, level = 1, ink = { 1, 1, 1 }, masks = {} }, M)
end
function CreateFrame(kind, _, parent)
  local f = Object(kind, parent)
  if parent and parent.level then f.level = parent.level + 1 end
  return f
end
function M:IsObjectType(kind) return self.kind == kind end
function M:CreateTexture(_, layer, _, sub)
  local t = Object("Texture", self); t.layer, t.sub = layer, sub
  table.insert(self.regions, t); return t
end
function M:CreateFontString() local t = Object("FontString", self); table.insert(self.regions, t); return t end
function M:CreateMaskTexture() return Object("MaskTexture", self) end
function M:Fire(event, ...)
  if self.scripts[event] then self.scripts[event](self, ...) end
  for _, fn in ipairs(self.hooks[event] or {}) do fn(self, ...) end
end
function M:SetSize(w, h)
  local changed = self.width ~= w or self.height ~= h
  self.width, self.height = w, h
  if changed then self:Fire("OnSizeChanged", w, h) end
end
function M:SetWidth(w) self:SetSize(w, self.height) end
function M:SetHeight(h) self:SetSize(self.width, h) end
function M:GetSize() return self.width, self.height end
function M:GetWidth() return self.width end
function M:GetHeight() return self.height end
function M:SetPoint(...) table.insert(self.points, { ... }) end
function M:ClearAllPoints() self.points = {} end
function M:SetAllPoints(owner) self.all = owner or true end
function M:SetFrameLevel(v) self.level = v end
function M:GetFrameLevel() return self.level end
function M:SetTexture(v) self.texture = v; return true end
function M:SetAtlas(v) self.atlas = v end
function M:SetColorTexture(...) self.color = { ... } end
function M:SetVertexColor(...) self.tint = { ... } end
function M:SetTexCoord(...) self.coords = { ... } end
function M:SetBlendMode(v) self.blend = v end
function M:SetAlpha(v) self.alpha = v end
function M:GetAlpha() return self.alpha end
function M:SetShown(v) self.shown = v and true or false end
function M:Show() self.shown = true end
function M:Hide() if self.shown then self.shown = false; self:Fire("OnHide") end end
function M:IsShown() return self.shown end
function M:HookScript(event, fn) self.hooks[event] = self.hooks[event] or {}; table.insert(self.hooks[event], fn) end
function M:SetScript(event, fn) self.scripts[event] = fn end
function M:GetScript(event) return self.scripts[event] end
function M:IsEnabled() return self.enabled end
function M:Enable() self.enabled = true; self:Fire("OnEnable") end
function M:Disable() self.enabled = false; self:Fire("OnDisable") end
function M:Click() self:Fire("OnClick") end
function M:SetFont(...) self.font = { ... } end
function M:SetText(v) self.text = v end
function M:GetText() return self.text end
function M:SetTextColor(r, g, b, a) self.ink = { r, g, b, a } end
function M:GetTextColor() return self.ink[1], self.ink[2], self.ink[3], self.ink[4] or 1 end
function M:AddMaskTexture(m) self.masks[m] = true end
function M:RemoveMaskTexture(m) self.masks[m] = nil end
local function Nop() end
for _, name in ipairs({ "SetJustifyH", "SetJustifyV", "SetWordWrap", "SetMaxLines", "SetHorizTile", "SetVertTile",
  "SetScale", "SetMovable", "SetClampedToScreen", "EnableMouse", "RegisterForDrag", "SetFrameStrata", "SetToplevel",
  "RegisterEvent", "StartMoving", "StopMovingOrSizing" }) do M[name] = Nop end
function M:IsTruncated() return false end
CreateColor = function(...) return { ... } end
UIParent = CreateFrame("Frame"); UIParent:SetSize(1920, 1080)
C_Texture = { GetAtlasInfo = function(atlas)
  return { file = "atlas:" .. atlas, width = 43, height = 60, leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 }
end }
function hooksecurefunc(object, key, hook)
  local original = object[key]
  object[key] = function(...) local r = { original(...) }; hook(...); return unpack(r) end
end

TenMinuteGoblin = {}
local G = TenMinuteGoblin
dofile(folder .. "/Skin.lua")
local S = G.Skin
local legacyGold = { S.GOLD[1], S.GOLD[2], S.GOLD[3] }
dofile(folder .. "/CleanSkin.lua")
local Clean = S.Clean
ok(Clean and Clean.ART and Clean.DIR and Clean.Add, "CleanSkin registers on the skin")

---------------------------------------------------------------------------
-- The look: registered, chosen by /goblin look, Legacy the default
---------------------------------------------------------------------------
ok(S.LOOKS[1][1] == "legacy" and S.LOOKS[1][2] == "Legacy", "Legacy is the first (default) look")
local found
for _, look in ipairs(S.LOOKS) do
  if look[1] == "clean" then found = look end
  local words = select(2, look[2]:gsub("%S+", ""))
  ok(words >= 1 and words <= 4, "look names are 1-4 words")
end
ok(found and found[2] == "Clean Forever", "Clean Forever is a look")
ok(G.SetLook("clean") == nil, "no look change before the saved data")
G.db = { settings = {} }
ok(G.Look() == "legacy" and not Clean:On(), "no settings.look: Legacy")
local core = Read("Core.lua")
ok(core and core:find('text == "look"', 1, true) and core:find("G.SetLook(", 1, true), "/goblin look calls G.SetLook")
ok(core and core:find("| look |", 1, true), "/goblin help names look")
local toc = Read("TenMinuteGoblin.toc")
ok(toc and toc:find("\nSkin.lua\nCleanSkin.lua\n", 1, true), "TOC loads CleanSkin.lua right after Skin.lua")
local ui, sell, craft = Read("UI.lua") or "", Read("Sell.lua") or "", Read("Craft.lua") or ""
for _, wire in ipairs({ 'S.Role(row, "row"', 'S.Role(b, "icon"', 'S.Role(content, "card"', 'S.Role(panel, "well"',
  'S.Role(page.thumb, "thumb"', 'S.Role(toast.body, "card"', "pages.today.next = S.Primary(", "page.action = S.Primary(",
  "buy = S.Primary(", "toast.open = S.Primary(" }) do
  ok(ui:find(wire, 1, true), "UI.lua wires " .. wire)
end
ok(sell:find('S.Role(toast, "card"', 1, true) and sell:find("S.Primary(S.NewButton(UIParent", 1, true), "Sell.lua: sale card, side buttons")
ok(craft:find('S.Role(line, "card"', 1, true), "Craft.lua: the profession line")

---------------------------------------------------------------------------
-- Art: every slice the skin names, a PNG of the size the generator makes
---------------------------------------------------------------------------
do
  local py = Read("tools/clean_art.py") or ""
  local spec = {}
  for name, size, margin, outset in (py:match("SPEC = (%b{})") or ""):gmatch('"([%w_]+)": %((%d+), (%d+), (%d+)%)') do
    spec[name] = { tonumber(size), tonumber(margin), tonumber(outset) }
  end
  local count = 0
  for name, art in pairs(Clean.ART) do
    count = count + 1
    local png = Read("Media/Clean/" .. name .. ".png", true)
    ok(png and png:sub(2, 4) == "PNG", name .. ".png present")
    if png then
      local function Int(at) local a, b, c, d = png:byte(at, at + 3); return ((a * 256 + b) * 256 + c) * 256 + d end
      ok(Int(17) == art.size and Int(21) == art.size, name .. " size matches ART")
      ok(png:byte(25) == 8 and png:byte(26) == 6, name .. " is 8-bit RGBA")
    end
    if art.margin then
      local s = spec[name]
      ok(s and s[1] == art.size and s[2] == art.margin and s[3] == (art.outset or 0), name .. " matches SPEC in clean_art.py")
      ok(art.margin * 2 < art.size and (art.outset or 0) < art.margin, name .. " slice fits")
    end
  end
  ok(count == 12, "12 skin images")
end

---------------------------------------------------------------------------
-- Inks: every Clean ink legible on the surfaces it is drawn on
---------------------------------------------------------------------------
local function Lum(c)
  local sum, weights = 0, { 0.2126, 0.7152, 0.0722 }
  for i = 1, 3 do
    local v = c[i]
    sum = sum + weights[i] * (v <= 0.03928 and v / 12.92 or ((v + 0.055) / 1.055) ^ 2.4)
  end
  return sum
end
local function Contrast(a, b)
  local la, lb = Lum(a), Lum(b)
  if la < lb then la, lb = lb, la end
  return (la + 0.05) / (lb + 0.05)
end
do
  local C = Clean.colors
  for key, hex in pairs(Clean.INKS) do
    for _, surface in ipairs({ "panel", "row", "raised" }) do
      ok(Contrast(Clean.Hex(hex), C[surface]) >= 4.5, ("%s ink on %s"):format(key, surface))
    end
  end
  ok(Contrast(C.goldInk, Clean.Hex("4A3415")) >= 7, "gold ink on bronze")
end

---------------------------------------------------------------------------
-- Every role, built by the real builders while Legacy is on
---------------------------------------------------------------------------
local window = CreateFrame("Frame", nil, UIParent); window:SetSize(748, 528)
local chrome = S.Chrome(window, "Ten Minute Goblin")
chrome.title:SetTextColor(1, 0.82, 0)
local card = S.Card(window, "Card", 10, -10, 300, 200)
local content = CreateFrame("Frame", nil, window); content:SetSize(700, 470)
local back = S.Surface(content, "BACKGROUND", -3, 0.95)
S.Role(content, "card", { textures = { back }, inset = { 0, 0, 0, 2 } })
local plain = S.NewButton(content, "Back", 10, -10, 90, nil, 12, 26)
local primary = S.Primary(S.NewButton(content, "Next", 10, -40, 680, nil, 14, 34))
local segments = S.Segments(content, { "Adventure", "Detours", "Goblin" }, 378, -2, 312, 24)
segments:Select(3)
local off = S.NewButton(content, "Off", 10, -80, 60, nil, 12, 26); off:Disable()
local tab = S.SideTab(window, "Interface\\Icons\\INV_Misc_Coin_01", "Today", function() end)
tab:SetOn(true)
local tab2 = S.SideTab(window, "Interface\\Icons\\INV_Misc_Bag_08", "Sell", function() end)
local row = CreateFrame("Button", nil, content); row:SetSize(680, 36)
local fill = S.Surface(row, "BACKGROUND", -2, 0.9); fill:SetAlpha(0.55)
local line = row:CreateTexture(nil, "BORDER"); local hover = row:CreateTexture(nil, "HIGHLIGHT")
S.Role(row, "row", { textures = { fill, line, hover } })
local small = CreateFrame("Button", nil, row); small:SetSize(26, 26)
local smallHover = small:CreateTexture(nil, "HIGHLIGHT")
S.Role(small, "icon", { textures = { smallHover } })
local thumb = CreateFrame("Button", nil, content); thumb:SetSize(7, 40)
local thumbTex = thumb:CreateTexture(nil, "OVERLAY")
S.Role(thumb, "thumb", { textures = { thumbTex } })
local well = CreateFrame("Frame", nil, content); well:SetSize(680, 146)
local wellFill = S.Surface(well, "BACKGROUND", -2, 0.9); wellFill:SetAlpha(0.45)
S.Role(well, "well", { textures = { wellFill } })
local saleCard = CreateFrame("Frame", nil, UIParent); saleCard:SetSize(320, 48)
local saleBack = S.Surface(saleCard, "BACKGROUND", -3, 0.95)
S.Role(saleCard, "card", { textures = { saleBack }, float = true })
local body = S.Text(content, "Mithril Bar", 10, -10, 200, 14, S.GOLD)
local sub = S.Text(content, "Fast", 10, -24, 200, 10, S.DIM)
local custom = S.Text(content, "+40s", 10, -40, 200, 12, S.GREEN)

local items = { window, card, content, plain, primary, segments.buttons[1], segments.buttons[3], off, tab, tab2, row, small,
  thumb, well, saleCard }
for _, frame in ipairs(items) do
  local item = Clean.items[frame]
  ok(item ~= nil, "registered")
  local shown = false
  for _, v in pairs(item and item.visuals or {}) do if v.visible then shown = true end end
  ok(not shown and not (item and item.covered), "nothing Clean is shown under Legacy")
end

-- the Legacy state, to compare after the way back
local function Snapshot()
  local snap = {}
  local function Walk(f)
    snap[f] = { alpha = f.alpha, shown = f.shown, ink = { f.ink[1], f.ink[2], f.ink[3] }, w = f.width, h = f.height,
      coords = f.coords and { unpack(f.coords) }, masks = 0 }
    for _ in pairs(f.masks) do snap[f].masks = snap[f].masks + 1 end
    for _, r in ipairs(f.regions) do Walk(r) end
  end
  Walk(window); Walk(saleCard); Walk(chrome.close); Walk(chrome.border); Walk(chrome.title)
  return snap
end
local before = Snapshot()
local plates = {}
for _, b in ipairs({ plain, primary, off }) do plates[b] = Clean.items[b].plates[1] end
ok(plates[plain] and plates[plain].visible ~= false, "Legacy plate shown")
local gold = { 0xF2 / 255, 0xCC / 255, 0x6B / 255 }
local function Near(a, b) return math.abs(a - b) < 0.01 end
local function SameColor(a, b) return Near(a[1], b[1]) and Near(a[2], b[2]) and Near(a[3], b[3]) end

---------------------------------------------------------------------------
-- Clean Forever on
---------------------------------------------------------------------------
local name = G.SetLook("clean")
ok(name == "Clean Forever" and G.db.settings.look == "clean" and G.Look() == "clean", "SetLook clean")
local function V(frame) return Clean.items[frame].visuals end
local function File(part) return part and part.pieces[1] and part.pieces[1].texture:match("([%w_]+)%.png$") end
local function Shown(part) return part and part.visible == true and part.pieces[1].shown and part.pieces[1].alpha == 1 end

-- every slice: pinned by two anchors to its frame's edges, inside its bounds,
-- neighbours sharing their edges (no seams), nine pieces tiling the surface
local function CheckSlice(label, part, anchor, inset, count)
  ok(#part.pieces == count, label .. ": " .. count .. " pieces")
  local spec = Clean.ART[part.name]
  local o = spec.outset or 0
  local w, h = anchor:GetSize()
  local l, t, r, b = inset[1], inset[2], inset[3], inset[4]
  local area, xEdges, yEdges = 0, {}, {}
  local function Resolve(point)
    local rel = point[3]
    return (rel:find("RIGHT") and w or 0) + point[4], (rel:find("BOTTOM") and h or 0) - point[5]
  end
  for _, piece in ipairs(part.pieces) do
    local p1, p2 = piece.points[1], piece.points[2]
    ok(#piece.points == 2 and p1[1] == "TOPLEFT" and p2[1] == "BOTTOMRIGHT" and p1[2] == anchor and p2[2] == anchor,
      label .. ": pinned by two anchors, never sized")
    local x0, y0 = Resolve(p1)
    local x1, y1 = Resolve(p2)
    ok(x0 >= l - o - 1e-6 and y0 >= t - o - 1e-6 and x1 <= w - r + o + 1e-6 and y1 <= h - b + o + 1e-6, label .. ": inside its bounds")
    ok(piece.coords[1] < piece.coords[2] and piece.coords[3] < piece.coords[4], label .. ": texcoords")
    area = area + (x1 - x0) * (y1 - y0)
    for _, e in ipairs({ { p1[3]:match("LEFT") or "RIGHT", p1[4] }, { p2[3]:match("RIGHT") or "LEFT", p2[4] } }) do
      xEdges[e[1] .. e[2]] = true
    end
    for _, e in ipairs({ { p1[3]:match("TOP") or "BOTTOM", p1[5] }, { p2[3]:match("BOTTOM") or "TOP", p2[5] } }) do
      yEdges[e[1] .. e[2]] = true
    end
  end
  if count == 9 then
    local function Count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end
    ok(Count(xEdges) == 4 and Count(yEdges) == 4, label .. ": neighbours share their edges")
    ok(math.abs(area - (w - l - r + 2 * o) * (h - t - b + 2 * o)) < 1, label .. ": nine pieces tile the surface")
  end
end

local expected = {
  { window, "window", "rim8", Clean.WINDOW_INSET }, { card, "panel", "rim6" }, { content, "panel", "rim6", { 0, 0, 0, 2 } },
  { plain, "button", "rim5" }, { primary, "tab_selected", "rim5" }, { segments.buttons[1], "button", "rim5" },
  { segments.buttons[3], "tab_selected", "rim5" }, { off, "button", "rim5" }, { tab, "tab_selected", "rim5", Clean.TAB_INSET },
  { tab2, "button", "rim5", Clean.TAB_INSET }, { row, "button", "rim5" }, { well, "well", "rim5" }, { saleCard, "panel", "rim6" },
}
for _, e in ipairs(expected) do
  local frame, fillName, rimName, inset = e[1], e[2], e[3], e[4] or { 0, 0, 0, 0 }
  local v = V(frame)
  ok(Shown(v.fill) and File(v.fill) == fillName, fillName .. " fill shown")
  ok(Shown(v.rim) and File(v.rim) == rimName, rimName .. " rim shown")
  CheckSlice(fillName, v.fill, frame, inset, 9); CheckSlice(rimName, v.rim, frame, inset, 8)
  ok(v.fill.pieces[1].layer == "BACKGROUND" and v.rim.pieces[1].layer == "BORDER", fillName .. " layers")
  local item = Clean.items[frame]
  for _, t in ipairs(item.textures) do ok(t.alpha == 0, fillName .. ": Legacy texture covered") end
  for _, p in ipairs(item.plates) do ok(p.visible == false, fillName .. ": Legacy plate hidden") end
end
-- the window: shadow, title ink, its own close; the Legacy close hidden outright
do
  local v, item = V(window), Clean.items[window]
  ok(Shown(v.shadow) and File(v.shadow) == "shadow", "window shadow")
  CheckSlice("shadow", v.shadow, window, Clean.WINDOW_INSET, 9)
  ok(not chrome.close:IsShown() and not chrome.border:IsShown(), "Legacy close and metal border hidden (not faded)")
  local close = item.closeButton
  ok(close and close:IsShown() and close.cross.texture:find("close.png", 1, true) and close.cross.layer == "OVERLAY", "smooth close")
  ok(close.hot.layer == "HIGHLIGHT" and close.plate.pieces[1].layer == "HIGHLIGHT", "close plate only under the mouse")
  local closed = false
  window.Hide = function(self) closed = true; M.Hide(self) end
  close:Click()
  ok(closed, "the Clean close closes the window")
  window.Hide = nil; window:Show()
  ok(SameColor(chrome.title.ink, Clean.colors.title), "title ink")
  ok(Shown(V(saleCard).shadow) and not V(card).shadow, "only floating cards cast the shadow")
end
-- buttons: inks, primary, selected, disabled, pressed, hover in the HIGHLIGHT layer
ok(SameColor(plain.label.ink, Clean.Hex(Clean.INKS.GOLD)), "plain button: text ink")
ok(SameColor(primary.label.ink, Clean.colors.goldInk) and SameColor(V(primary).rim.tint, gold), "primary: gold ink, gold rim")
ok(V(primary).hoverGlow and V(primary).hoverGlow.pieces[1].layer == "HIGHLIGHT", "primary: glow only under the mouse")
ok(SameColor(segments.buttons[3].label.ink, Clean.colors.goldInk) and Shown(V(segments.buttons[3]).glow), "selected segment: glow, gold ink")
ok(not Shown(V(segments.buttons[1]).glow) and V(segments.buttons[1]).hoverRim.pieces[1].layer == "HIGHLIGHT", "segment: hover rim")
ok(V(off).rim.tint[4] == 0.5 and not Shown(V(off).hoverRim), "disabled: faded rim, no hover")
ok(SameColor(off.label.ink, Clean.Hex(Clean.INKS.DIM)), "disabled: dim ink")
plain:Fire("OnMouseDown")
ok(File(V(plain).fill) == "button_down" and SameColor(V(plain).rim.tint, gold), "pressed: sunk, gold rim")
plain:Fire("OnMouseUp")
ok(File(V(plain).fill) == "button", "released")
segments:Select(1)
ok(File(V(segments.buttons[1]).fill) == "tab_selected" and File(V(segments.buttons[3]).fill) == "button", "selection follows Select")
segments:Select(3)
off:Enable()
ok(V(off).rim.tint[4] == 1 and SameColor(off.label.ink, Clean.Hex(Clean.INKS.GOLD)), "enabled again")
off:Disable()
-- side tabs: bronze when picked, the glyph unmasked
ok(Shown(V(tab).glow) and not Shown(V(tab2).glow), "picked tab glows")
ok(tab.icon.width == 26 and next(tab.icon.masks) == nil, "tab glyph unmasked, 26 px")
tab:SetOn(false); tab2:SetOn(true)
ok(File(V(tab).fill) == "button" and File(V(tab2).fill) == "tab_selected", "SetOn repaints the tabs")
tab:SetOn(true); tab2:SetOn(false)
-- rows, small buttons, the thumb
ok(V(row).hoverRim.pieces[1].layer == "HIGHLIGHT" and V(row).hoverLift.pieces[1].blend == "ADD", "row hover")
ok(V(small).hoverFill.pieces[1].layer == "HIGHLIGHT" and not V(small).fill, "small button: a plate only under the mouse")
ok(smallHover.alpha == 0, "small button: square wash covered")
ok(Shown(V(thumb).fill) and thumbTex.alpha == 0, "thumb: a capsule")
-- texts: palette inks swapped, others untouched
ok(SameColor(S.GOLD, Clean.Hex(Clean.INKS.GOLD)) and SameColor(body.ink, S.GOLD), "body text re-inked")
ok(SameColor(sub.ink, Clean.Hex(Clean.INKS.DIM)), "sub text re-inked")
ok(SameColor(custom.ink, S.GREEN) and Near(S.GREEN[1], 0.45), "green stays green")
-- a size change repaints and keeps the anchors
row:SetSize(400, 36)
CheckSlice("row resized", V(row).fill, row, { 0, 0, 0, 0 }, 9)
row:SetSize(680, 36)
-- a surface made while Clean is on paints at once
local late = S.NewButton(content, "Late", 10, -120, 80, nil, 12, 26)
ok(Shown(V(late).fill) and Clean.items[late].plates[1].visible == false, "a new button is Clean at once")
ok(made > 0, "mock frames made")

---------------------------------------------------------------------------
-- Back to Legacy: everything as it was
---------------------------------------------------------------------------
ok(G.SetLook() == "Legacy" and G.db.settings.look == nil and G.Look() == "legacy", "SetLook toggles back to Legacy")
for _, frame in ipairs(items) do
  local item = Clean.items[frame]
  for key, part in pairs(item.visuals) do
    ok(not part.visible, "Clean part hidden: " .. key)
    for _, piece in ipairs(part.pieces) do ok(not piece.shown and piece.alpha == 0, "Clean piece hidden: " .. key) end
  end
  for _, p in ipairs(item.plates) do ok(p.visible == true, "Legacy plate back") end
  ok(not item.covered, "uncovered")
end
ok(not Clean.items[window].closeButton:IsShown(), "Clean close hidden")
local after = Snapshot()
local same = true
for f, s in pairs(before) do
  local a = after[f]
  if not a or a.alpha ~= s.alpha or a.shown ~= s.shown or a.w ~= s.w or a.h ~= s.h or a.masks ~= s.masks
    or not SameColor(a.ink, s.ink) then
    same = false
    print("  differs: " .. tostring(f.kind) .. " " .. tostring(f.layer) .. " alpha " .. tostring(s.alpha) .. "->" .. tostring(a and a.alpha)
      .. " shown " .. tostring(s.shown) .. "->" .. tostring(a and a.shown))
  end
end
ok(same, "window and sale card: every Legacy region as before (alpha, shown, size, ink, masks)")
ok(chrome.close:IsShown() and chrome.border:IsShown(), "Legacy close and border back")
ok(tab.icon.width == 50 and next(tab.icon.masks) ~= nil and tab.icon.coords[1] == 0, "tab glyph masked again, 50 px")
ok(SameColor(S.GOLD, legacyGold) and SameColor(body.ink, legacyGold), "palette and texts back to Legacy")
ok(SameColor(plain.label.ink, legacyGold) and SameColor(primary.label.ink, legacyGold), "button labels back to Legacy gold")
ok(SameColor(segments.buttons[3].label.ink, { 1, 0.82, 0 }), "selected segment back to Legacy yellow")
ok(SameColor(chrome.title.ink, { 1, 0.82, 0 }), "title ink back")
ok(V(late) and not V(late).fill.visible and Clean.items[late].plates[1].visible == true, "late button back to its plate")
-- and on again: covered once more, nothing doubled
local pieces = #V(row).fill.pieces
G.SetLook("clean")
ok(Shown(V(row).fill) and #V(row).fill.pieces == pieces and not chrome.close:IsShown(), "Clean again, no doubled pieces")
ok(G.SetLook("legacy") == "Legacy" and G.SetLook("nonsense") == "Legacy", "unknown looks fall back to Legacy")

---------------------------------------------------------------------------
-- A surface made before the saved data (the sale card at load) paints after
---------------------------------------------------------------------------
do
  local db = G.db
  G.db = nil
  local early = CreateFrame("Frame", nil, UIParent); early:SetSize(320, 48)
  local t = early:CreateTexture(nil, "BACKGROUND")
  S.Role(early, "card", { textures = { t }, float = true })
  ok(not Clean.items[early].covered, "nothing painted before the saved data")
  G.db = db
  db.settings.look = "clean"
  Clean:Refresh()
  ok(Shown(V(early).fill) and t.alpha == 0, "painted on refresh once the look is known")
  Clean:Restore()
  ok(not V(early).fill.visible and t.alpha == 1, "Restore gives Legacy back without changing the choice")
  ok(db.settings.look == "clean", "the choice stays")
end

print(("test_cleanskin: %d passed, %d failed"):format(passes, fails))
if fails > 0 then os.exit(1) end
