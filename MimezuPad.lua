-- MimezuPad: the pad in a window, the same in each of Mimezu's addons. A focus
-- ring the d-pad moves, A to pick, B to go back, out of combat only. The model
-- is Gamepad Companion's own window (GamepadCompanion/Focus.lua); the contract
-- is PAD-NAV.md.
--
-- The same file ships in each addon; the newest copy loaded wins, as a library
-- would (as MimezuAddons.lua does). Never edit a copy: change the canonical
-- one and bump VERSION. What a newer copy must take over is kept on the
-- library table (the stack of windows, the ring, the events frame), and every
-- script dispatches through the table, so the newest code runs for windows an
-- older copy attached.
--
-- Our own ring, not Blizzard's SmartNavigation: its tables can't be written
-- without taint, and custom widgets derail its grid. So each attached window
-- has a catcher frame that takes the pad's buttons, one press at a time (each
-- handled press stops there for that press, every other one passes on to the
-- game), and lets go of the pad entirely when a fight starts. The catcher is
-- the only frame whose input the library changes: never the addon's frames
-- (no EnableMouse, SetMouseClickEnabled or SetPropagateKeyboardInput on them,
-- no OnEnter / OnLeave fired by hand; a focused control shows its tooltip
-- through its own padTip).
--
-- One window has the pad at a time: the most recently shown attached window
-- still open, across all addons (one stack). The others keep their focus and
-- wait; when the top one closes, the next one down takes the pad back.
--
-- Frames are made at load and at Attach, never while a window is open
-- (Blizzard's CreateFrame hook refreshes SmartNavigation in the caller's taint).
-- Attach may run in a lazy Build() before the window's first Show.
local VERSION = 5
local lib = _G.MimezuPad
if type(lib) == "table" and (tonumber(lib.VERSION) or 0) >= VERSION then return end
lib = type(lib) == "table" and lib or {}
_G.MimezuPad = lib
lib.VERSION = VERSION
-- (an older copy's windows stay in the stack; its handles get the new methods)
lib.stack = lib.stack or {}
lib.Handle = lib.Handle or {}
lib.HandleMeta = lib.HandleMeta or { __index = lib.Handle }

local H = lib.Handle

---------------------------------------------------------------------------
-- Small things
---------------------------------------------------------------------------
local function Fighting() return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false end
local function Now() return type(GetTime) == "function" and GetTime() or nil end
local function Call(f, method, ...)
    if f and type(f[method]) == "function" then return pcall(f[method], f, ...) end
end
-- (next frame, once the frames have their places)
local function After(fn)
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then C_Timer.After(0, fn) else fn() end
end
-- An addon's own function: its errors are reported, not swallowed, and the
-- press still finishes
local function Run(fn, ...)
    if type(fn) ~= "function" then return nil end
    local args, n = { ... }, select("#", ...)
    local handler = type(geterrorhandler) == "function" and geterrorhandler() or function(e) return e end
    local ok, a, b = xpcall(function() return fn(unpack(args, 1, n)) end, handler)
    if ok then return a, b end
    return nil
end
-- (an option given as a value, or as a function read each time)
local function Value(v) if type(v) == "function" then return Run(v) end return v end
local function Parent(f) return type(f) == "table" and type(f.GetParent) == "function" and f:GetParent() or nil end
local function Within(f, root)
    while f do
        if f == root then return true end
        f = Parent(f)
    end
    return false
end
lib.Within = Within

-- A hook on a control or any frame above it, up to the window (read with rawget:
-- never through a Blizzard frame's metatable). Second result: the frame it is on.
local function Hook(f, name, stop)
    while type(f) == "table" do
        local v = rawget(f, name)
        if v ~= nil then return v, f end
        if f == stop then return nil end
        f = Parent(f)
    end
    return nil
end
lib.Hook = Hook

---------------------------------------------------------------------------
-- What can take the focus: visible, enabled, clickable, not protected
---------------------------------------------------------------------------
local function Nudger(f) return type(rawget(f, "padNudge")) == "function" end
local function IsA(f, t) return type(f.IsObjectType) == "function" and f:IsObjectType(t) and true or false end

local SECURE_ATTRIBUTES = { "type", "type1", "*type1", "*type-1", "macrotext", "spell" }

local function Focusable(f)
    if type(f) ~= "table" or rawget(f, "padSkip") then return false end
    -- (an edit box is the keyboard's, never the ring's)
    if IsA(f, "EditBox") then return false end
    if type(f.IsVisible) == "function" and not f:IsVisible() then return false end
    if type(f.GetAlpha) == "function" and (f:GetAlpha() or 1) < 0.05 then return false end
    -- (a secure button, or one that runs an action (a type attribute), clicked
    -- from here would run tainted: never focused)
    if type(f.IsProtected) == "function" and f:IsProtected() then return false end
    if type(f.GetAttribute) == "function" then
        for _, a in ipairs(SECURE_ATTRIBUTES) do
            if f:GetAttribute(a) ~= nil then return false end
        end
    end
    if Nudger(f) then
        -- (a value row turned off, by its field or its own IsEnabled)
        if rawget(f, "enabled") == false then return false end
        return not (type(f.IsEnabled) == "function" and not f:IsEnabled())
    end
    if not (IsA(f, "Button") or IsA(f, "CheckButton")) then return false end
    if type(f.IsMouseEnabled) == "function" and not f:IsMouseEnabled() then return false end
    if type(f.IsEnabled) == "function" and not f:IsEnabled() then return false end
    return true
end
lib.Focusable = Focusable

-- (in a Blizzard menu only its elements: not its scroll bar's arrows)
local function MenuElement(f) return type(rawget(f, "GetElementDescription")) == "function" end

local function CollectAll(root, out, menu)
    if not (root and type(root.GetChildren) == "function") then return out end
    for _, child in ipairs({ root:GetChildren() }) do
        if type(child) == "table" and not rawget(child, "padSkip") and (type(child.IsShown) ~= "function" or child:IsShown()) then
            if Focusable(child) and (not menu or MenuElement(child)) then out[#out + 1] = child end
            -- (a value row is one stop: its - / + stay the mouse's)
            if not Nudger(child) then CollectAll(child, out, menu) end
        end
    end
    return out
end
-- The default scan, with the rules: root's controls added to out (a provider
-- may scan part of its page with it)
function lib.Collect(root, out) return CollectAll(root, out or {}) end

---------------------------------------------------------------------------
-- The top popup: a Blizzard menu opened from this window, a listed
-- StaticPopup, else the addon's own
---------------------------------------------------------------------------
-- (Menu.GetManager is the public proxy; GetOpenMenu gives the root menu frame.
-- Only a menu whose owner is in this window: never a Blizzard menu of the
-- game's own, clicked from here.)
local function MenuManager()
    if type(Menu) ~= "table" or type(Menu.GetManager) ~= "function" then return nil end
    local ok, manager = pcall(Menu.GetManager)
    return ok and type(manager) == "table" and manager or nil
end
-- (owned: opened from the window, or from its popup or listed StaticPopup,
-- which may sit outside it)
local function OwnedMenu(window, ...)
    local manager = MenuManager()
    if not (manager and type(manager.GetOpenMenu) == "function") then return nil end
    local ok, menu = pcall(manager.GetOpenMenu, manager)
    if not (ok and type(menu) == "table") then return nil end
    if type(menu.IsShown) == "function" and not menu:IsShown() then return nil end
    local okOwner, owner = Call(menu, "GetOwnerRegion")
    if not okOwner then return nil end
    if Within(owner, window) then return menu end
    for i = 1, select("#", ...) do
        local root = select(i, ...)
        if root and Within(owner, root) then return menu end
    end
    return nil
end
lib.OwnedMenu = OwnedMenu

local function CloseMenu(menu)
    local manager = MenuManager()
    if manager and type(manager.CloseMenus) == "function" then pcall(manager.CloseMenus, manager)
    else Call(menu, "Hide") end
end

-- (a shown StaticPopup whose which the addon listed: its own dialogs, never
-- the game's)
local function ListedStaticPopup(list)
    if type(list) ~= "table" or #list == 0 then return nil end
    local n = tonumber(_G.STATICPOPUP_NUMDIALOGS) or 4
    for i = 1, n do
        local dialog = _G["StaticPopup" .. i]
        if type(dialog) == "table" and type(dialog.IsShown) == "function" and dialog:IsShown() then
            local which = dialog.which
            for _, w in ipairs(list) do if w == which then return dialog end end
        end
    end
    return nil
end
lib.ListedStaticPopup = ListedStaticPopup

-- (a shown StaticPopup of the game's own: a party invite, a summon, a
-- resurrect, BoP, DEATH. Forever answers those through its own pad bindings,
-- so while one is up every press passes on.)
local function ForeignStaticPopup(list)
    local n = tonumber(_G.STATICPOPUP_NUMDIALOGS) or 4
    for i = 1, n do
        local dialog = _G["StaticPopup" .. i]
        if type(dialog) == "table" and type(dialog.IsShown) == "function" and dialog:IsShown() then
            local which, listed = dialog.which, false
            for _, w in ipairs(type(list) == "table" and list or {}) do if w == which then listed = true end end
            if not listed then return dialog end
        end
    end
    return nil
end
lib.ForeignStaticPopup = ForeignStaticPopup

local function DialogButton(dialog, i)
    if type(dialog.GetButton) == "function" then
        local ok, b = pcall(dialog.GetButton, dialog, i)
        if ok and b then return b end
    end
    local name = type(dialog.GetName) == "function" and dialog:GetName()
    return name and _G[name .. "Button" .. i] or nil
end
local function DialogButtons(dialog)
    local out = {}
    for i = 1, 4 do
        local b = DialogButton(dialog, i)
        if b and Focusable(b) then out[#out + 1] = b end
    end
    return out
end

-- root, kind: "menu", "static", "popup" or "page" (root nil)
function H:Scope()
    local static = ListedStaticPopup(self.opts.staticPopups)
    local popup = Run(self.opts.popup)
    if not (type(popup) == "table" and (type(popup.IsShown) ~= "function" or popup:IsShown())) then popup = nil end
    local menu = OwnedMenu(self.window, popup, static)
    if menu then return menu, "menu" end
    if static then return static, "static" end
    if popup then return popup, "popup" end
    return nil, "page"
end

-- The controls in reach now: the top popup's, else the region's (Enter), else
-- the page's
function H:Controls()
    local root, kind = self:Scope()
    if kind == "menu" then return CollectAll(root, {}, true), root end
    if kind == "static" then return DialogButtons(root), root end
    if kind == "popup" then return CollectAll(root, {}), root end
    if self.region then return CollectAll(self.region, {}), nil end
    if self.opts.controls then
        -- (the addon's own list, held to the same rules)
        local out = {}
        for _, c in ipairs(Run(self.opts.controls) or {}) do
            if Focusable(c) and not Hook(Parent(c), "padSkip", self.window) then out[#out + 1] = c end
        end
        return out, nil
    end
    return CollectAll(self.window, {}), nil
end

---------------------------------------------------------------------------
-- The next control that way: ahead of the focus, the straightest first
---------------------------------------------------------------------------
local DIRS = { up = { 0, 1 }, down = { 0, -1 }, left = { -1, 0 }, right = { 1, 0 } }
local function Center(f)
    if type(f.GetCenter) ~= "function" then return nil end
    local x, y = f:GetCenter()
    if not (x and y) then return nil end
    local s = type(f.GetEffectiveScale) == "function" and f:GetEffectiveScale() or 1
    return x * s, y * s
end
lib.Center = Center

-- points: { { x, y, item } }; from: a point; dir: up, down, left, right
function lib.Pick(points, from, dir)
    local d = DIRS[dir]
    if not (d and from) then return nil end
    local best, bestScore
    for _, p in ipairs(points) do
        if p ~= from then
            local dx, dy = p[1] - from[1], p[2] - from[2]
            local ahead = dx * d[1] + dy * d[2]
            if ahead > 2 then
                local side = math.abs(dx * d[2] - dy * d[1])
                local score = ahead + side * 2.5
                if not bestScore or score < bestScore then best, bestScore = p, score end
            end
        end
    end
    return best
end

-- The first control: the top left
function lib.First(points)
    local best
    for _, p in ipairs(points) do
        if not best or p[2] > best[2] + 4 or (math.abs(p[2] - best[2]) <= 4 and p[1] < best[1]) then best = p end
    end
    return best
end

function H:Points()
    local pts = {}
    for _, c in ipairs((self:Controls())) do
        local x, y = Center(c)
        if x then pts[#pts + 1] = { x, y, c } end
    end
    return pts
end

function H:Valid(c)
    if not c then return false end
    for _, x in ipairs((self:Controls())) do if x == c then return true end end
    return false
end

---------------------------------------------------------------------------
-- Lists: the focus scrolled into view
---------------------------------------------------------------------------
local function Edges(f)
    if not (type(f.GetTop) == "function" and type(f.GetBottom) == "function") then return nil end
    local top, bottom = f:GetTop(), f:GetBottom()
    if not (top and bottom) then return nil end
    local s = type(f.GetEffectiveScale) == "function" and f:GetEffectiveScale() or 1
    return top * s, bottom * s
end

-- (the ScrollBox's list rows are made only for the part in view: a row is the
-- scroll target's child the control sits in)
local function ScrollBoxRow(box, control)
    local target = type(box.GetScrollTarget) == "function" and box:GetScrollTarget() or nil
    local f = control
    while f and f ~= box do
        local p = Parent(f)
        if p == target then return f end
        f = p
    end
    return nil
end
local function IsScrollBox(f) return type(f.GetScrollTarget) == "function" and type(f.ScrollToOffset) == "function" end
local function IsList(f) return type(f.FindFrameElementDataIndex) == "function" and type(f.ScrollToElementDataIndex) == "function" end
local function IsScrollFrame(f) return IsA(f, "ScrollFrame") and type(f.SetVerticalScroll) == "function" end
local NEAREST = -1 -- (ScrollBoxConstants.AlignNearest)

-- The innermost scroll list above the control, inside this window only (a
-- Blizzard menu's own list is never scrolled from here)
local function ScrollAncestor(control, window)
    local found
    local f = Parent(control)
    while f do
        if not found and (IsScrollBox(f) or IsScrollFrame(f)) then found = f end
        if f == window then return found end
        f = Parent(f)
    end
    return nil
end
lib.ScrollAncestor = ScrollAncestor

-- Bring the control into view (true: something scrolled, or the addon's own
-- padScroll ran)
function lib.ScrollIntoView(control, window)
    if not control then return false end
    local own = Hook(control, "padScroll", window)
    if type(own) == "function" then Run(own, control); return true end
    local box = ScrollAncestor(control, window)
    if not box then return false end
    local top, bottom = Edges(control)
    local boxTop, boxBottom = Edges(box)
    if not (top and boxTop) then return false end
    if top <= boxTop + 0.5 and bottom >= boxBottom - 0.5 then return false end
    if IsScrollFrame(box) then
        local s = type(box.GetEffectiveScale) == "function" and box:GetEffectiveScale() or 1
        local cur = box:GetVerticalScroll() or 0
        local range = type(box.GetVerticalScrollRange) == "function" and box:GetVerticalScrollRange() or math.huge
        local new = top > boxTop and cur - (top - boxTop) / s or cur + (boxBottom - bottom) / s
        new = math.max(0, math.min(range or 0, new))
        box:SetVerticalScroll(new)
        return true
    end
    local row = ScrollBoxRow(box, control) or control
    if IsList(box) then
        local index = box:FindFrameElementDataIndex(row)
        if index then box:ScrollToElementDataIndex(index, NEAREST, 0, true); return true end
    end
    if type(box.ScrollToFrame) == "function" then
        box:ScrollToFrame(row, top > boxTop and 0 or 1, true)
        return true
    end
    return false
end

-- Nothing more that way in a list whose rows are made as they come into view:
-- the list steps one row, and the focus follows next frame
local STEP = { up = -1, down = 1 }
function lib.StepList(control, window, dir)
    if not (control and STEP[dir]) then return false end
    local box = ScrollAncestor(control, window)
    if not (box and IsScrollBox(box) and IsList(box)) then return false end
    local row = ScrollBoxRow(box, control)
    local index = row and box:FindFrameElementDataIndex(row)
    if not index then return false end
    local nextIndex = index + STEP[dir]
    if type(box.FindElementData) == "function" and box:FindElementData(nextIndex) == nil then return false end
    box:ScrollToElementDataIndex(nextIndex, NEAREST, 0, true)
    return true
end

---------------------------------------------------------------------------
-- Glyphs, the ring and the legend
---------------------------------------------------------------------------
function lib.GlyphAtlas(name, size) return ("Gamepad_%s_%d"):format(name, (size or 16) > 20 and 64 or 32) end
-- Inline glyph markup
function lib.Glyph(name, size)
    size = size or 16
    return ("|A:%s:%d:%d|a"):format(lib.GlyphAtlas(name, size), size, size)
end

local GLOW, GLOW_EDITING = 0.12, 0.32
local function BuildRing()
    local ring = CreateFrame("Frame", "MimezuPadRing", UIParent)
    ring:SetFrameStrata("TOOLTIP")
    if ring.EnableMouse then ring:EnableMouse(false) end
    ring.edges = {}
    for i, pts in ipairs({ { "TOPLEFT", "TOPRIGHT", nil, 2 }, { "BOTTOMLEFT", "BOTTOMRIGHT", nil, 2 },
        { "TOPLEFT", "BOTTOMLEFT", 2 }, { "TOPRIGHT", "BOTTOMRIGHT", 2 } }) do
        local t = ring:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(1, 0.82, 0.3, 0.95)
        t:SetPoint(pts[1]); t:SetPoint(pts[2])
        if pts[3] then t:SetWidth(pts[3]) else t:SetHeight(pts[4]) end
        ring.edges[i] = t
    end
    ring.glow = ring:CreateTexture(nil, "BACKGROUND")
    ring.glow:SetAllPoints()
    ring.glow:SetColorTexture(1, 0.8, 0.35, GLOW)
    ring:Hide()
    return ring
end
-- (an older copy's ring is rebuilt: its parts and scripts may differ)
if not (lib.ring and lib.ring.v == VERSION) then
    if lib.ring then
        Call(lib.ring, "Hide")
        Call(lib.ring, "SetScript", "OnUpdate", nil)
    end
    lib.ring = BuildRing()
    lib.ring.v = VERSION
end

-- The legend's buttons, in order. key: the words key; glyphs: atlases
lib.LEGEND = {
    { key = "PAD1", glyphs = { "Shp_Cross" }, word = "Pick" },
    { key = "PAD2", glyphs = { "Shp_Circle" }, word = "Back" },
    { key = "PAD3", glyphs = { "Shp_Square" }, word = "Try" },
    { key = "PAD4", glyphs = { "Shp_Triangle" }, word = "Default" },
    { key = "PADRSTICK", glyphs = { "Shp_RStickIn" }, word = "On/Off" },
    { key = "PADSHOULDERS", glyphs = { "Shp_LShoulder", "Shp_RShoulder" }, word = "Tabs" },
    { key = "PADTRIGGERS", glyphs = { "Shp_LTrigger", "Shp_RTrigger" }, word = "Groups" },
}

-- The items to show: inUse[key] true, each with its word (the addon's own first)
function lib.LegendItems(inUse, words)
    local out = {}
    for _, item in ipairs(lib.LEGEND) do
        if inUse[item.key] then
            out[#out + 1] = { key = item.key, glyphs = item.glyphs, word = (type(words) == "table" and words[item.key]) or item.word }
        end
    end
    return out
end

local function BuildLegend(parent)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetSize(400, 18)
    bar.parts = {}
    for _, item in ipairs(lib.LEGEND) do
        local part = { glyphs = {} }
        for j, name in ipairs(item.glyphs) do
            local t = bar:CreateTexture(nil, "ARTWORK")
            t:SetSize(16, 16)
            pcall(t.SetAtlas, t, lib.GlyphAtlas(name, 16))
            part.glyphs[j] = t
        end
        part.label = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        part.label:SetTextColor(0.72, 0.72, 0.72)
        Call(part.label, "SetWordWrap", false)
        bar.parts[item.key] = part
    end
    bar.v = VERSION
    bar:Hide()
    return bar
end
-- (an older copy's legend bars, rebuilt the same way: made at load, not while
-- a window is open)
for _, h in ipairs(lib.handles or {}) do
    if h.legend and h.legend.v ~= VERSION then
        Call(h.legend, "Hide")
        h.legend = BuildLegend(h.window)
    end
end

-- Where the legend sits now (footer: a table, or a function read each time);
-- false: nowhere
function H:PlaceLegend()
    local bar = self.legend
    local footer = Value(self.opts.footer)
    if not (bar and type(footer) == "table" and type(footer[1]) == "table") then return false end
    local frame, point = footer[1], footer[2] or "BOTTOMLEFT"
    -- (our own bar, moved to the frame it sits on)
    if Parent(bar) ~= frame then bar:SetParent(frame) end
    bar:ClearAllPoints()
    bar:SetPoint(point, frame, point, footer[3] or 0, footer[4] or 0)
    return true
end

-- What the buttons do on this page
function H:InUse()
    local inUse = { PAD1 = true, PAD2 = true }
    local opts = self.opts
    for _, c in ipairs((self:Controls())) do
        if Hook(c, "padX", self.window) then inUse.PAD3 = true end
        if Hook(c, "padY", self.window) then inUse.PAD4 = true end
        if Hook(c, "padSwitch", self.window) then inUse.PADRSTICK = true end
    end
    if opts.tabs then inUse.PADSHOULDERS = true end
    if self:HasGroups() then inUse.PADTRIGGERS = true end
    return inUse
end

-- L2 / R2 here (in a popup too: hasGroups / groups get the popup)
function H:HasGroups()
    local opts = self.opts
    if not opts.groups then return false end
    if not opts.hasGroups then return true end
    return Run(opts.hasGroups, (self:Scope())) and true or false
end

-- (left: the page is the addon's own, only a popup is the library's)
function H:Idle()
    if not self.left then return false end
    local _, kind = self:Scope()
    return kind == "page"
end

-- The legend, again: only the buttons in use, one after the other
function H:Legend()
    local bar = self.legend
    if not bar then return end
    if not self.awake or self.busyHidden or self:Idle() or not self:PlaceLegend() then bar:Hide(); return end
    for _, part in pairs(bar.parts) do
        for _, t in ipairs(part.glyphs) do t:Hide() end
        part.label:Hide()
    end
    -- (a part the bar lacks is left out, not an error)
    local shown = {}
    for _, item in ipairs(lib.LegendItems(self:InUse(), Value(self.opts.words))) do
        if bar.parts[item.key] then shown[#shown + 1] = item end
    end
    local previous, width = nil, 0
    for _, item in ipairs(shown) do
        local part = bar.parts[item.key]
        for j, t in ipairs(part.glyphs) do
            t:ClearAllPoints()
            if j > 1 then t:SetPoint("LEFT", part.glyphs[j - 1], "RIGHT", 1, 0); width = width + 17
            elseif previous then t:SetPoint("LEFT", previous, "RIGHT", 12, 0); width = width + 28
            else t:SetPoint("LEFT", bar, "LEFT", 0, 0); width = width + 16 end
            t:Show()
        end
        local label = part.label
        label:SetText(item.word)
        label:ClearAllPoints()
        label:SetPoint("LEFT", part.glyphs[#part.glyphs], "RIGHT", 4, 0)
        local ok, w = Call(label, "GetStringWidth")
        if ok and type(w) == "number" and w > 0 then label:SetWidth(math.ceil(w) + 2); width = width + math.ceil(w) + 6 end
        label:Show()
        previous = label
    end
    bar:SetWidth(math.max(width, 1))
    bar:Show()
end

-- The tooltip the mouse would show: the control's own padTip, on and off
function H:Tip(control)
    if self.tipped == control then return end
    local old = self.tipped
    self.tipped = nil
    if old then
        local fn = Hook(old, "padTip", self.window)
        if type(fn) == "function" then Run(fn, old, false) end
    end
    if control then
        local fn = Hook(control, "padTip", self.window)
        if type(fn) == "function" then self.tipped = control; Run(fn, control, true) end
    end
end

function H:Set(control)
    if control ~= self.focus then self.editing = nil end
    self.focus = control
    local ring = lib.ring
    if not (control and self.awake) or self.busyHidden then
        if lib.ringOwner == self then ring:Hide() end
        self:Tip(nil)
        if not control then self.told = nil end
        return
    end
    lib.ScrollIntoView(control, self.window)
    lib.ringOwner = self
    ring:ClearAllPoints()
    ring:SetPoint("TOPLEFT", control, "TOPLEFT", -3, 3)
    ring:SetPoint("BOTTOMRIGHT", control, "BOTTOMRIGHT", 3, -3)
    ring.glow:SetColorTexture(1, 0.8, 0.35, self.editing and GLOW_EDITING or GLOW)
    ring:Show()
    self:Tip(control)
    -- (onFocus: only when the control changes, not at each press)
    if self.told ~= control then
        self.told = control
        Run(self.opts.onFocus, control)
    end
end

-- While busy (the window's own ring, picker or capture), the ring and legend
-- step aside; after it, they come back where they were
function H:BusyHide(on)
    on = on and true or false
    if (self.busyHidden and true or false) == on then return end
    self.busyHidden = on
    if on then
        if lib.ringOwner == self then lib.ring:Hide() end
        self:Tip(nil)
        if self.legend then self.legend:Hide() end
    elseif self.awake then
        if self:Valid(self.focus) then self:Set(self.focus) end
        self:Legend()
    end
end

-- The pad in use (a press) or not (the mouse, the window gone, a fight)
function H:SetAwake(on)
    on = on and true or false
    local changed = self.awake ~= on
    self.awake = on
    if not on then self.editing = nil end
    self:Legend()
    if on then self:Set(self.focus)
    else
        if lib.ringOwner == self then lib.ring:Hide() end
        self:Tip(nil)
    end
    if changed then Run(self.opts.onActive, on) end
    if changed and lib.PollSync then lib.PollSync() end
end

---------------------------------------------------------------------------
-- The stack: one window has the pad, the most recently shown one still open
---------------------------------------------------------------------------
function lib.StackRemove(stack, h)
    for i = #stack, 1, -1 do if stack[i] == h then table.remove(stack, i) end end
end
function lib.StackPush(stack, h)
    lib.StackRemove(stack, h)
    stack[#stack + 1] = h
end
-- The top one that is open (open: a function of a handle)
function lib.StackTop(stack, open)
    for i = #stack, 1, -1 do
        if open(stack[i]) then return stack[i] end
    end
    return nil
end
local function Open(h) return type(h.window.IsVisible) ~= "function" or h.window:IsVisible() and true or false end
function lib.Top() return lib.StackTop(lib.stack, Open) end

-- The catcher takes the pad's buttons, or lets them go. Never in combat: a
-- fight starting has already let go of them all.
-- (catcher = false: the host's frame does it, told by onTake / onRelease,
-- which any window gets when it reaches or leaves the pad)
function H:Take(on)
    if Fighting() then return end
    on = on and true or false
    if self.catcher then
        if on then Call(self.catcher, "SetPropagateKeyboardInput", true) end
        Call(self.catcher, "EnableGamePadButton", on)
    end
    local changed = (self.taking and true or false) ~= on
    self.taking = on
    if changed then Run(on and self.opts.onTake or self.opts.onRelease) end
end

---------------------------------------------------------------------------
-- The presses
---------------------------------------------------------------------------
local function Cursor()
    if type(GetCursorPosition) ~= "function" then return nil end
    return GetCursorPosition()
end
-- (the mouse moved since the last press: the player is back on the mouse)
local function MouseMoved()
    local x, y = Cursor()
    if not (x and lib.cx) then return false end
    return math.abs(x - lib.cx) + math.abs(y - lib.cy) > 6
end
local function Mark() lib.cx, lib.cy = Cursor() end
-- (the game's own pad cursor is on: its A is a click where it points)
local function PadCursor()
    return type(IsGamePadCursorControlEnabled) == "function" and IsGamePadCursorControlEnabled() and true or false
end

-- The page changed: the focus on control (if in reach), else the addon's
-- first, else the top left
function H:Rescope(control)
    self.scope = (self:Scope())
    if not self.awake then
        if control then self.focus = control end
        self:Legend()
        return
    end
    if self:Idle() then self:Set(nil); self:Legend(); return end
    local start = control
    if not self:Valid(start) then
        start = nil
        if not self.scope and self.opts.first then
            local c = Run(self.opts.first)
            if self:Valid(c) then start = c end
        end
    end
    if not start then
        local first = lib.First(self:Points())
        start = first and first[3] or nil
    end
    self.focus = nil
    self:Set(start)
    self:Legend()
end

function H:Refresh() self:Legend() end

-- The ring kept to one region's controls (Enter), or the page handed to the
-- addon's own (Leave: no ring; presses go to own, or pass on)
function H:Enter(region)
    self.left, self.region = false, region
    self:Rescope()
end
function H:Leave()
    self.left, self.region = true, nil
    self.under = nil
    self:Set(nil)
    self:Legend()
end

-- A popup opened or closed: the focus starts again where the pad can reach
-- (back on the page, where it was before the popup, if still there)
function H:CheckScope()
    local root = (self:Scope())
    if root == self.scope then return end
    local was = self.scope
    if root and not was then self.under, self.levels = self.focus, nil end
    if not root then self.levels = nil end
    if not root and self.under and self.awake then
        local under = self.under
        self.under, self.scope = nil, nil
        if self:Valid(under) then self:Set(under); self:Legend(); return end
    end
    if not root then self.under = nil end
    self:Rescope()
end

-- At the start of a press: a popup that came or went since the last one (the
-- addon's own handling, the mouse, a delay, a capture) is noted now, so its
-- opener is the focus it came from
function H:NoteScope()
    local root = (self:Scope())
    if root == self.scope then return end
    if root and not self.scope then
        self.under, self.levels = self.focus, nil
    elseif not root then
        local under = self.under
        self.under, self.levels = nil, nil
        if under and self:Valid(under) then self.focus = under end
    end
    self.scope = root
end

-- (after an edge hook moved the list: the focus kept if still there)
function H:Settle()
    if not self.awake then return end
    if self:Valid(self.focus) then self:Set(self.focus) else self:Rescope() end
end

local NUDGE = { left = -1, right = 1 }
function H:Move(dir, stepped)
    local f = self.focus
    local valid = self:Valid(f)
    if NUDGE[dir] and valid then
        local nudge, row = Hook(f, "padNudge", self.window)
        -- (a row to engage moves like any control until A engages it)
        if type(nudge) == "function" and (not rawget(row, "padEngage") or self.editing == f) then
            Run(nudge, NUDGE[dir]); return
        end
    end
    -- (a list of fixed rows: its own edge first)
    if valid then
        local edge = Hook(f, "padEdge", self.window)
        if type(edge) == "function" and Run(edge, dir) then After(function() self:Settle() end); return end
    end
    local pts = self:Points()
    local from
    for _, p in ipairs(pts) do if p[3] == f then from = p end end
    local to = from and lib.Pick(pts, from, dir) or (not from and lib.First(pts)) or nil
    -- (in a ScrollBox list, a target outside it: the list's next row comes first)
    if to and from and not stepped then
        local box = ScrollAncestor(f, self.window)
        if box and IsScrollBox(box) and IsList(box) and not Within(to[3], box) and lib.StepList(f, self.window, dir) then
            After(function() if self.awake then self:Move(dir, true) end end)
            return
        end
    end
    if to then self:Set(to[3]); return end
    if not from or stepped then return end
    -- (the edge of a list: it steps a row, the focus follows; else the window's)
    if lib.StepList(f, self.window, dir) then
        After(function() if self.awake then self:Move(dir, true) end end)
    elseif Run(self.opts.edge, dir) then
        After(function() self:Settle() end)
    end
end

-- X, Y and R3: the focused row's own (look: only whether it has one)
function H:RowAction(name, look)
    if not self:Valid(self.focus) then return false end
    local fn = Hook(self.focus, name, self.window)
    if type(fn) ~= "function" then return false end
    if not look then Run(fn, self.focus) end
    return true
end

-- A: click the focused control (a Blizzard dropdown opens on the mouse's
-- press, not a click: its own SetMenuOpen). A row to engage: A starts and
-- ends its editing.
function H:Pick()
    local f = self.focus
    if not self:Valid(f) then self:Move("down"); return end
    local nudge, row = Hook(f, "padNudge", self.window)
    if type(nudge) == "function" and rawget(row, "padEngage") then
        self.editing = self.editing ~= f and f or nil
        self:Set(f)
        return
    end
    local root, kind = self:Scope()
    local before = kind == "popup" and self:Controls() or nil
    if f.intrinsic == "DropdownButton" and type(f.SetMenuOpen) == "function" and type(f.IsMenuOpen) == "function" then
        Run(f.SetMenuOpen, f, not f:IsMenuOpen())
    elseif type(f.Click) == "function" then
        Run(f.Click, f, "LeftButton")
    end
    if before then After(function() self:LevelCheck(root, before, f) end) end
end

-- (the same set of controls: two lists alike)
local function Same(a, b)
    if #a ~= #b then return false end
    local seen = {}
    for _, c in ipairs(a) do seen[c] = true end
    for _, c in ipairs(b) do if not seen[c] then return false end end
    return true
end
lib.Same = Same

-- A pick in a popup changed its controls (the popup went a level down): the
-- control picked is that level's opener, for B; the focus on the new level's first
function H:LevelCheck(root, before, opener)
    if lib.Top() ~= self or (self:Scope()) ~= root then return end
    if Same(before, (self:Controls())) then return end
    self.levels = self.levels or {}
    self.levels[#self.levels + 1] = opener
    self:Rescope()
end

-- (one of the window's edit boxes holding the keyboard)
function H:TypingBox()
    if type(GetCurrentKeyBoardFocus) ~= "function" then return nil end
    local box = GetCurrentKeyBoardFocus()
    if box and (Within(box, self.window) or (self.scope and Within(box, self.scope))) then return box end
    return nil
end

-- B: typing stops, else editing ends, else the top popup goes back or closes,
-- else up one level, else the window closes
function H:Back()
    local box = self:TypingBox()
    if box then Call(box, "ClearFocus"); return end
    if self.editing then self.editing = nil; self:Set(self.focus); return end
    local root, kind = self:Scope()
    if kind == "menu" then CloseMenu(root); return end
    if kind == "static" then
        -- (its second button, as the game's own pad B; none shown: nothing)
        local cancel = DialogButton(root, 2)
        if cancel and Focusable(cancel) then Run(cancel.Click, cancel, "LeftButton") end
        return
    end
    if kind == "popup" then
        -- (the popup's own level first: a submenu, a "< Back" row. It may give
        -- the control to focus; else that level's opener, else the top left.)
        local went = Run(rawget(root, "padBack"))
        if went then
            local opener = self.levels and table.remove(self.levels) or nil
            local target = type(went) == "table" and went or opener
            After(function() self:Rescope(target) end)
            return
        end
        Call(root, "Hide")
        return
    end
    if self:Idle() then return end
    if Run(self.opts.back) then
        self.under = nil
        self:Set(nil)
        After(function() self:Rescope() end)
        return
    end
    if self.opts.close then Run(self.opts.close) else Call(self.window, "Hide") end
end

-- L1 / R1 and L2 / R2: the tabs or the page's groups; the focus on the new
-- page's first control, once its frames have their places. (Tabs close a
-- popup first; groups in a popup page it, the focus staying in it.)
function H:Step(fn, dir, popup)
    if fn == self.opts.tabs then
        local root, kind = self:Scope()
        if kind == "menu" then CloseMenu(root) elseif kind ~= "page" then Call(root, "Hide") end
        popup = nil
    end
    -- (groups false: nothing stepped, the focus stays where it is)
    if Run(fn, dir, popup) == false and fn ~= self.opts.tabs then return end
    self:Restart(popup)
end
function H:Restart(popup)
    if not popup then self.under = nil end
    self:Set(nil)
    After(function() self:Rescope() end)
end

local DPAD = { PADDUP = "up", PADDDOWN = "down", PADDLEFT = "left", PADDRIGHT = "right" }
local WAKE_ONLY = { PAD1 = true, PAD3 = true, PAD4 = true }
local ROW = { PAD3 = "padX", PAD4 = "padY", PADRSTICK = "padSwitch" }
local STEPS = { PADLSHOULDER = -1, PADRSHOULDER = 1, PADLTRIGGER = -1, PADRTRIGGER = 1 }

-- What a press does here, or nil: it passes on to the game. (L2 / R2: only
-- with groups; R3: only on a row with a switch; L1 / R1: only with tabs. The
-- sticks, L3, Start, Select and the touchpad always pass.)
function H:Action(button)
    local opts = self.opts
    local popup, kind = self:Scope()
    -- (left: the page is the addon's; only a popup is ours)
    if self.left and kind == "page" then return nil end
    if DPAD[button] then return function() self:Move(DPAD[button]) end end
    if button == "PAD1" then return function() self:Pick() end end
    if button == "PAD2" then return function() self:Back() end end
    if button == "PAD3" or button == "PAD4" then return function() self:RowAction(ROW[button]) end end
    if button == "PADRSTICK" then
        if not (self.awake and self:RowAction("padSwitch", true)) then return nil end
        return function() self:RowAction("padSwitch") end
    end
    if button == "PADLSHOULDER" or button == "PADRSHOULDER" then
        if not opts.tabs then return nil end
        -- (a dialog of the addon's own waits for its answer: taken, no step)
        if kind == "static" then return function() end end
        return function() self:Step(opts.tabs, STEPS[button]) end
    end
    if button == "PADLTRIGGER" or button == "PADRTRIGGER" then
        if not opts.groups then return nil end
        local dir = STEPS[button]
        -- (hasGroups decides before the press runs; without it, the groups
        -- function's own answer does: false, none here)
        if opts.hasGroups then
            if not Run(opts.hasGroups, popup) then return nil end
            return function() self:Step(opts.groups, dir, popup) end
        end
        if Run(opts.groups, dir, popup) == false then return nil end
        return function() self:Restart(popup) end
    end
    return nil
end

-- (this press stops here; from the next frame on, presses pass again)
local function Stop(catcher)
    -- (no catcher: the addon's own frame decides what its press does)
    if not catcher then return end
    Call(catcher, "SetPropagateKeyboardInput", false)
    After(function() if not Fighting() then Call(catcher, "SetPropagateKeyboardInput", true) end end)
end

-- One press: handled here (it stops) or passed on to the game. True: handled.
-- (With catcher = false, the addon's own frame calls this and stops the press
-- itself on true.)
-- This window has the pad now: the top of the stack, out of a fight. (A host
-- with catcher = false passes the press on when it is false.)
function H:HasPad() return not Fighting() and lib.Top() == self end

function H:Press(button)
    if not self:HasPad() then return false end
    self:NoteScope()
    -- (the addon's own pad handling first: the library gets the rest)
    if self.opts.own and Run(self.opts.own, button) then
        Stop(self.catcher)
        return true
    end
    if Run(self.opts.busy, button) then
        -- (the window's own capture, ring or picker has it: ours steps aside)
        if self.awake then self:BusyHide(true) end
        return false
    end
    self:BusyHide(false)
    -- (a game dialog is up: Forever's own pad bindings answer it)
    if ForeignStaticPopup(self.opts.staticPopups) then
        if self.awake then self:SetAwake(false) end
        return false
    end
    if self.awake and MouseMoved() then self:SetAwake(false) end
    -- (the game's pad cursor: asleep, A is its click)
    if button == "PAD1" and not self.awake and PadCursor() then return false end
    local act = self:Action(button)
    if not act then return false end
    Stop(self.catcher)
    -- (asleep: A, X and Y only wake the ring, on the first control; they never
    -- click something unseen)
    if not self.awake then
        self:SetAwake(true)
        if WAKE_ONLY[button] then act = function() if not self:Valid(self.focus) then self:Rescope() end end end
    end
    Mark()
    act()
    if self.awake and self:Valid(self.focus) then self:Set(self.focus) end
    After(function() if lib.Top() == self then self:CheckScope(); self:Legend() end end)
    return true
end

-- (open with a pad there: the ring at once, unless a click just opened it)
local function PadPresent()
    if not (type(C_GamePad) == "table" and type(C_GamePad.GetActiveDeviceID) == "function") then return false end
    local ok, id = pcall(C_GamePad.GetActiveDeviceID)
    return ok and type(id) == "number" and id >= 0
end
lib.PadPresent = PadPresent

function H:Wake()
    if Fighting() or not PadPresent() then return end
    local now = Now()
    if now and lib.clickAt and now - lib.clickAt < 0.5 then return end
    Mark()
    self.focus, self.under = nil, nil
    self:SetAwake(true)
    After(function() if lib.Top() == self then self:Rescope() end end)
end

-- (the one below the top lets go and waits, its focus kept)
function H:Release()
    self:Take(false)
    if self.awake then
        self.awake = false; self.editing = nil; self:Legend(); Run(self.opts.onActive, false)
        if lib.PollSync then lib.PollSync() end
    end
    if lib.ringOwner == self then lib.ring:Hide() end
    self:Tip(nil)
end

function H:OnShow()
    for _, other in ipairs(lib.stack) do if other ~= self then other:Release() end end
    lib.StackPush(lib.stack, self)
    self.scope = nil
    self:Take(true)
    self:Wake()
end

function H:OnHide()
    local wasTop = lib.stack[#lib.stack] == self
    local wasAwake = self.awake
    lib.StackRemove(lib.stack, self)
    self:Take(false)
    self:SetAwake(false)
    self.focus, self.under, self.scope, self.left, self.region = nil, nil, nil, nil, nil
    self.busyHidden = nil
    if not wasTop then return end
    -- (the next one down takes the pad back, awake if the pad was in use)
    local top = lib.Top()
    if not top then return end
    top:Take(true)
    if wasAwake and not Fighting() then
        top:SetAwake(true)
        After(function() if lib.Top() == top and not top:Valid(top.focus) then top:Rescope() end end)
    end
end

---------------------------------------------------------------------------
-- Events: a fight lets go of the pad at once; the mouse sleeps the ring
---------------------------------------------------------------------------
function lib.OnEvent(event)
    if event == "PLAYER_REGEN_DISABLED" then
        -- (still out of lockdown here: the last moment the catchers may let go)
        for _, h in ipairs(lib.stack) do
            local was = h.taking
            Call(h.catcher, "EnableGamePadButton", false)
            h.taking = false
            if was then Run(h.opts.onRelease) end
            if h.awake then h:SetAwake(false) end
        end
        lib.ring:Hide()
    elseif event == "PLAYER_REGEN_ENABLED" then
        local top = lib.Top()
        if top then top:Take(true) end
    elseif event == "GLOBAL_MOUSE_DOWN" then
        lib.clickAt = Now()
        local top = lib.Top()
        if top and top.awake then top:SetAwake(false) end
    end
end

lib.events = lib.events or CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GLOBAL_MOUSE_DOWN" }) do
    pcall(lib.events.RegisterEvent, lib.events, e)
end
lib.events:SetScript("OnEvent", function(_, event, ...) lib.OnEvent(event, ...) end)

-- (the mouse moving sleeps the ring too, not only on the next press; a
-- control gone from view takes the ring and its tooltip with it. On the
-- events frame, always shown: the ring's own OnUpdate stops when it hides.)
-- The poll runs only while some window has the pad awake; otherwise this frame has no
-- OnUpdate at all, so an idle session pays nothing for it.
local elapsed = 0
local function PollStep(_, dt)
    elapsed = elapsed + (dt or 0)
    if elapsed < 0.1 then return end
    elapsed = 0
    lib.OnPoll()
end
function lib.PollSync()
    local any = false
    for _, h in ipairs(lib.handles or {}) do
        if h.awake then any = true; break end
    end
    if any then
        if not lib.polling then
            lib.polling = true
            elapsed = 0
            lib.events:SetScript("OnUpdate", PollStep)
        end
    elseif lib.polling then
        lib.polling = false
        lib.events:SetScript("OnUpdate", nil)
    end
end
-- An older copy loaded first left its always-on poll on the shared events frame:
-- take it off, then poll again only if a window is awake right now.
lib.events:SetScript("OnUpdate", nil)
lib.polling = false
function lib.OnPoll()
    local h = lib.Top()
    if not (h and h.awake) then return end
    -- (busy, asked without a button: the window's own ring or picker is up,
    -- ours hides until it is gone)
    h:BusyHide(Run(h.opts.busy) and true or false)
    if h.busyHidden then return end
    if MouseMoved() then h:SetAwake(false); return end
    local f = h.focus
    if f and type(f.IsVisible) == "function" and not f:IsVisible() then
        if lib.ringOwner == h then lib.ring:Hide() end
        h:Tip(nil)
    end
end

---------------------------------------------------------------------------
-- Attach: the window takes the pad's buttons while open, out of combat
---------------------------------------------------------------------------
function lib.Attach(window, opts)
    assert(type(window) == "table", "MimezuPad.Attach: a window frame")
    opts = opts or {}
    for _, h in ipairs(lib.handles or {}) do
        if h.window == window then h.opts = opts; return h end
    end
    local h = setmetatable({ window = window, opts = opts }, lib.HandleMeta)
    lib.handles = lib.handles or {}
    lib.handles[#lib.handles + 1] = h
    -- (its own frame takes the pad: the window's own scripts stay the addon's.
    -- catcher = false: the addon's own frame takes the pad and hands each
    -- press to pad:Press; the library then never enables buttons or
    -- propagation for this window)
    if opts.catcher ~= false then
        local catcher = CreateFrame("Frame", nil, window)
        catcher:SetAllPoints(window)
        if catcher.EnableMouse then catcher:EnableMouse(false) end
        catcher:SetScript("OnGamePadButtonDown", function(_, button) h:Press(button) end)
        h.catcher = catcher
    end
    -- (made now, placed at each Refresh: the footer may be a function)
    if opts.footer then h.legend = BuildLegend(window) end
    window:HookScript("OnShow", function() h:OnShow() end)
    window:HookScript("OnHide", function() h:OnHide() end)
    if Open(h) then h:OnShow() end
    return h
end

-- (at load: poll only if a window is awake right now)
lib.PollSync()
