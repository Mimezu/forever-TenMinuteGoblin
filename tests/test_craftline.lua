-- lua5.1 tests\test_craftline.lua [addon folder]: Craft.lua's line under the
-- profession window against a stand-in window: it follows the selection,
-- reads the recipe without calling Blizzard's code, sits on UIParent, and
-- hides with the window.
local folder = arg[1] or "."
dofile(folder .. "/Logic.lua")
local G = TenMinuteGoblin
local L = G.Logic
local fails = 0
local function eq(a, b, msg)
  if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
end

-- the world --------------------------------------------------------------------
local frames = {}
local function Region()
  local r = { shown = false, points = {}, scripts = {}, events = {} }
  function r:Show() self.shown = true end
  function r:Hide() self.shown = false end
  function r:IsShown() return self.shown end
  function r:SetSize() end
  function r:SetWidth() end
  function r:SetFrameStrata() end
  function r:EnableMouse() end
  function r:ClearAllPoints() self.points = {} end
  function r:SetPoint(...) table.insert(self.points, { ... }) end
  function r:SetScript(k, fn) self.scripts[k] = fn end
  function r:RegisterEvent(e) self.events[e] = true end
  return r
end
function CreateFrame(_, _, parent)
  local f = Region()
  f.parent = parent
  table.insert(frames, f)
  return f
end
UIParent = Region()
function UIParent:GetEffectiveScale() return 1 end
GameTooltip = { SetOwner = function() end, SetText = function() end, AddLine = function() end, AddDoubleLine = function() end, Show = function() end, Hide = function() end }
local function Fire(event, ...)
  for _, f in ipairs(frames) do if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end end
end
local function Tick()
  for _, f in ipairs(frames) do if f.scripts.OnUpdate and f.shown then f.scripts.OnUpdate(f, 0.3) end end
end

-- the profession window: the selection is a field (its getter must not run)
local getterCalls = 0
local form = { currentRecipeInfo = { recipeID = 101 } }
function form.GetRecipeInfo() getterCalls = getterCalls + 1; return form.currentRecipeInfo end
ProfessionsFrame = Region()
ProfessionsFrame.CraftingPage = { SchematicForm = form }
function ProfessionsFrame:GetLeft() return 100 end
function ProfessionsFrame:GetBottom() return 200 end
function ProfessionsFrame:GetEffectiveScale() return 1 end

-- the addon around Craft.lua
local S = { GOLD = { 1, 1, 1 }, GREEN = { 0, 1, 0 }, GREY = { 0.5, 0.5, 0.5 } }
function S.Surface(parent) return { SetAllPoints = function() end, SetAlpha = function() end } end
function S.Text(parent)
  local t = { text = "" }
  function t:SetPoint() end
  function t:SetWordWrap() end
  function t:SetText(v) self.text = v end
  function t:GetStringWidth() return 200 end
  return t
end
function S.Color(font, color) font.color = color end
function S.Role() end -- (Clean Forever: CleanSkin.lua)
G.Skin = S
G.Safe = function(fn, ...) if type(fn) ~= "function" then return nil end; local r = { pcall(fn, ...) }; if r[1] then return unpack(r, 2) end end
G.Plain = function(v) return v end
G.db = {}
local listeners = {}
G.OnChange = function(fn) table.insert(listeners, fn) end
G.ItemName = function(id) return "Item " .. id end
G.TradeSkillName = function() return "Blacksmithing" end
local prices = { [1] = { ah = 100 }, [3] = { vendor = 300 }, [54] = { anchor = 3000, sells = "fast" }, [55] = { anchor = 150, sells = "fast" } }
local recipes = {
  ["101"] = { name = "Good", out = 54, n = 1, r = { { id = 1, q = 2 }, { id = 3, q = 1 } } },
  ["102"] = { name = "Mooncloth", out = 55, n = 1, r = { { id = 1, q = 2 } } },
}
local asked = 0
G.CraftRowFor = function(profession, key)
  asked = asked + 1
  local recipe = recipes[key]
  if not recipe then return nil end
  local r = L.RecipeProfit(recipe, function(id) return prices[id] end)
  r.name, r.cd = recipe.name, L.CooldownTag(recipe, 0)
  return r
end
dofile(folder .. "/Craft.lua")
local line = G.Craft.line

-- the window opens: the line shows the selected recipe ------------------------------
ProfessionsFrame:Show()
Fire("TRADE_SKILL_SHOW")
Tick()
eq(line.shown, true, "the line shows with the window")
eq(line.text.text, "Make \194\183 +24s \194\183 buy below 7s 75c", "Make, the profit, the reagent's buy-below")
eq(line.parent, UIParent, "our own frame on UIParent")
eq(line.points[1] and line.points[1][2], UIParent, "placed in UIParent's coordinates, never anchored to the window")
eq(line.points[1] and line.points[1][4], 108, "under the window's left edge"); eq(line.points[1] and line.points[1][5], 198, "just below it")
eq(getterCalls, 0, "the selection read from the field, Blizzard's getter never run")
Tick()
eq(asked, 1, "the same recipe is not priced again")

-- another recipe: a cooldown one at a loss
form.currentRecipeInfo = { recipeID = 102 }
Tick()
eq(line.text.text, "Skip \194\183 Loss \194\183 -58c \194\183 buy: never \194\183 CD", "a loss, never worth buying for, its cooldown")
eq(line.text.color, S.GREY, "grey when it does not make")

-- prices move: priced again
for _, fn in ipairs(listeners) do fn({ prices = true }) end
Tick()
eq(asked, 3, "a price change prices it again")

-- an unknown recipe hides the line; the window shut hides it and stops watching
form.currentRecipeInfo = { recipeID = 999 }
Tick()
eq(line.shown, false, "no line for a recipe he does not have")
form.currentRecipeInfo = { recipeID = 101 }
Tick()
eq(line.shown, true, "back")
ProfessionsFrame:Hide()
Tick()
eq(line.shown, false, "hidden with the window")
Fire("TRADE_SKILL_CLOSE")
eq(line.shown, false, "and on close")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
