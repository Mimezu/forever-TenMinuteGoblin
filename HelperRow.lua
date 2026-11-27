-- Ten Minute Goblin: the goblin row, a row of pixels WoW Helper reads (its docs/GOBLIN.md).
-- What happens in game now, for the helper's notice card: a vendor worth a visit seen, a
-- merchant opened, the AH, a live sell or flip, a call done, and combat / instance / dead so the
-- helper stays quiet. Five rows inward of Gamepad Companion's strip, the same cell size, a green
-- marker, then 23 data cells (69 bits), drawn only once WoW Helper says it reads it
-- (WowHelperData.goblinRow == 1) and the strip is on. Self-contained: nothing else in the addon
-- knows this file. Pure parts (Encode, Decode, Crc8, CallIndex) are tested with lua5.1.
--
-- One line, never two: Gamepad Companion's compact strip (its HelperLink.lua) can carry this
-- row's fields in its own line. It reads them with R.Fields(), sets R.Changed (called after every
-- change here, so it redraws) and R.Carried (true only while its compact line carries them and
-- WoW Helper reads them there). Only then is this row not drawn; without Gamepad Companion, or
-- with its rows stacked, everything here is as before.
--
-- | bits  | field                                                                   |
-- | 0-3   | seq: +1 per event                                                       |
-- | 4-7   | event: 1 vendor seen · 2 merchant open · 3 AH open · 4 sell now · 5 flip · 6 call done · 7 state |
-- | 8-9   | mode 1-3                                                                |
-- | 10-15 | flags: combat, instance, dead, at the AH, at a merchant, resting        |
-- | 16-23 | the call's index in TenMinuteGoblinData.advice (ADVICE_KEYS order), 0 none |
-- | 24-43 | id: the item (sell now, flip, call done) or the NPC (vendor seen, merchant open) |
-- | 44-59 | value: the gain in silver (capped), or the open calls (AH open)          |
-- | 60-67 | CRC-8 (poly 0x07, init 0) over bits 0-59 as 8 bytes (the last 4 bits zero) |
-- | 68    | spare                                                                   |

TenMinuteGoblin = TenMinuteGoblin or {}
local G = TenMinuteGoblin
local R = {}
G.HelperRow = R

R.CELLS = 24
R.MARKER = { 0, 1, 0 }
R.EVENT = { vendor = 1, merchant = 2, ah = 3, sellnow = 4, flip = 5, done = 6, state = 7 }
R.ADVICE_KEYS = { "sell", "hold", "buy", "vendor", "craft", "farm", "learn" }
R.CELL_DEFAULT = 4
-- a vendor seen is said once a session (the helper never repeats a notice)
R.VENDOR_AGAIN = 10 * 365 * 86400
-- a row event is a worth-it moment: a gain this big (rules.bigDeal), or his own tier-1 post
R.BIG_DEAL = 15000
R.SMALL = 5000              -- a craft or visit under this never wakes the helper
R.SCAN_GAP = 0.5            -- unit scans at most this often

local floor = math.floor

---------------------------------------------------------------------------
-- Bits and CRC (Lua 5.1: no bit library)
---------------------------------------------------------------------------
local function BXor(a, b)
  local out, bit = 0, 1
  while a > 0 or b > 0 do
    local x, y = a % 2, b % 2
    if x ~= y then out = out + bit end
    a, b, bit = (a - x) / 2, (b - y) / 2, bit * 2
  end
  return out
end

function R.Crc8(bytes)
  local crc = 0
  for _, byte in ipairs(bytes) do
    crc = BXor(crc, byte % 256)
    for _ = 1, 8 do
      if crc >= 128 then
        crc = BXor((crc * 2) % 256, 7)
      else
        crc = (crc * 2) % 256
      end
    end
  end
  return crc
end

local function Put(bits, pos, value, n)
  value = floor(tonumber(value) or 0)
  if value < 0 then value = 0 end
  for k = 0, n - 1 do
    bits[pos + k] = value % 2
    value = floor(value / 2)
  end
end

local function Get(bits, pos, n)
  local v, m = 0, 1
  for k = 0, n - 1 do
    v = v + (bits[pos + k] or 0) * m
    m = m * 2
  end
  return v
end

local function CrcOf(bits)
  local bytes = {}
  for k = 0, 7 do bytes[k + 1] = Get(bits, k * 8, k == 7 and 4 or 8) end
  return R.Crc8(bytes)
end

local FLAGS = { "combat", "instance", "dead", "ah", "merchant", "resting" }

-- state = { seq, event, mode, combat, instance, dead, ah, merchant, resting, index, id, value }
-- -> 24 cells { r, g, b } of 0/1
function R.Encode(s)
  local bits = {}
  for i = 0, 68 do bits[i] = 0 end
  Put(bits, 0, (s.seq or 0) % 16, 4)
  Put(bits, 4, (s.event or 0) % 16, 4)
  Put(bits, 8, math.min(math.max(tonumber(s.mode) or 1, 0), 3), 2)
  for k, name in ipairs(FLAGS) do bits[9 + k] = s[name] and 1 or 0 end
  Put(bits, 16, math.min(tonumber(s.index) or 0, 255), 8)
  Put(bits, 24, math.min(tonumber(s.id) or 0, 1048575), 20)
  Put(bits, 44, math.min(tonumber(s.value) or 0, 65535), 16)
  Put(bits, 60, CrcOf(bits), 8)
  local cells = { { R.MARKER[1], R.MARKER[2], R.MARKER[3] } }
  for c = 0, R.CELLS - 2 do cells[#cells + 1] = { bits[c * 3], bits[c * 3 + 1], bits[c * 3 + 2] } end
  return cells
end

-- cells -> state, or nil and why
function R.Decode(cells)
  if type(cells) ~= "table" or #cells < R.CELLS then return nil, "length" end
  local m = cells[1]
  if not (m and m[1] == R.MARKER[1] and m[2] == R.MARKER[2] and m[3] == R.MARKER[3]) then return nil, "marker" end
  local bits = {}
  for c = 0, R.CELLS - 2 do
    local cell = cells[c + 2]
    for k = 1, 3 do
      local v = cell and cell[k]
      if v ~= 0 and v ~= 1 then return nil, "value" end
      bits[c * 3 + k - 1] = v
    end
  end
  if bits[68] ~= 0 then return nil, "value" end
  if CrcOf(bits) ~= Get(bits, 60, 8) then return nil, "crc" end
  local s = { seq = Get(bits, 0, 4), event = Get(bits, 4, 4), mode = Get(bits, 8, 2), index = Get(bits, 16, 8), id = Get(bits, 24, 20), value = Get(bits, 44, 16) }
  for k, name in ipairs(FLAGS) do s[name] = bits[9 + k] == 1 end
  return s
end

-- The call's index in the data addon's advice: ADVICE_KEYS order, then list order, 1-based;
-- 0 when not there. The helper counts the same way.
function R.CallIndex(advice, callId)
  if type(advice) ~= "table" or type(callId) ~= "string" then return 0 end
  local n = 0
  for _, key in ipairs(R.ADVICE_KEYS) do
    local list = advice[key]
    if type(list) == "table" then
      for _, row in ipairs(list) do
        n = n + 1
        if type(row) == "table" and row.call == callId then return math.min(n, 255) end
      end
    end
  end
  return 0
end

-- WoW Helper reads the goblin row at all (its data addon's word).
function R.HelperReads(data)
  return type(data) == "table" and (data.goblinRow == 1 or data.goblinRow == true)
end

-- Copper -> silver for the row's value (capped).
function R.Silver(copper)
  copper = tonumber(copper) or 0
  if copper < 0 then copper = 0 end
  return math.min(floor(copper / 100), 65535)
end

-- "Creature-0-...-<npcID>-..." -> npcID. A secret GUID (this client hands
-- them out in combat and instances) is nothing to us: no string work on it.
function R.NpcID(guid)
  if issecretvalue and issecretvalue(guid) then return nil end
  if type(guid) ~= "string" then return nil end
  local ok, kind, _, _, _, _, id = pcall(string.match, guid, "^(%a+)%-(%d+)%-(%d+)%-(%d+)%-(%d+)%-(%d+)")
  if not ok or (kind ~= "Creature" and kind ~= "Vehicle") then return nil end
  return tonumber(id)
end

-- Is a call worth a card? gain >= bigDeal, or a tier-1 post of his own
-- goods; crafts and visits under R.SMALL never. rules may carry bigDeal.
function R.Worth(call, rules)
  if type(call) ~= "table" then return false end
  local big = (rules and tonumber(rules.bigDeal)) or R.BIG_DEAL
  local gain = tonumber(call.gain) or 0
  local act = call.act
  if (act == "craft" or act == "visit" or act == "learn") and gain < R.SMALL then return false end
  if gain >= big then return true end
  if act == "post" and (tonumber(call.tier) or 1) == 1 and not call.live then return true end
  return false
end

---------------------------------------------------------------------------
-- The game (nothing below runs under lua5.1)
---------------------------------------------------------------------------
if not CreateFrame then return end

local state = { seq = 0, event = 0, mode = 1, index = 0, id = 0, value = 0 }
local frame, textures, events
local seenVendor = {}      -- npcID -> GetTime() when last said
local liveSaid = {}        -- itemID .. act -> GetTime(), this AH visit
local clearAt

local function Now() return GetTime and GetTime() or 0 end

-- WoW Helper reads this row, the strip is on, and Gamepad Companion's compact line is not
-- carrying the fields itself (R.Carried, set by it; nil without it).
local function On()
  local link = GamepadCompanionHapticsDB and GamepadCompanionHapticsDB.link
  if not (R.HelperReads(WowHelperData) and type(link) == "table" and link.on == true) then return false end
  return not (type(R.Carried) == "function" and R.Carried())
end

-- The row's fields now, for Gamepad Companion's compact line (nil: WoW Helper does not read
-- the goblin row). The same table the row is drawn from; read, never kept or changed.
function R.Fields()
  if not R.HelperReads(WowHelperData) then return nil end
  state.mode = G.Mode and G.Mode() or 1
  return state
end

-- One physical pixel in the frame's units (as Gamepad Companion's strip: 768 / height).
local function PixelUnit()
  local h = GetPhysicalScreenSize and select(2, GetPhysicalScreenSize())
  if not h or h <= 0 then h = 768 end
  local scale = frame and frame.GetEffectiveScale and frame:GetEffectiveScale() or 1
  if not scale or scale <= 0 then scale = 1 end
  return (768 / h) / scale
end

-- Gamepad Companion's cell size (its saved setting), else the default.
local function CellSize()
  local link = GamepadCompanionHapticsDB and GamepadCompanionHapticsDB.link
  local s = type(link) == "table" and tonumber(link.cell) or nil
  if not s or s < 1 or s > 16 then s = R.CELL_DEFAULT end
  return floor(s)
end

local function Layout()
  if not frame then return end
  local unit = PixelUnit() * CellSize()
  frame:ClearAllPoints()
  -- five rows inward of the strip at the bottom-left corner
  frame:SetPoint("BOTTOMLEFT", nil, "BOTTOMLEFT", 0, 5 * unit)
  frame:SetSize(unit * R.CELLS, unit)
  for i, tex in ipairs(textures) do
    tex:ClearAllPoints()
    tex:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", (i - 1) * unit, 0)
    tex:SetSize(unit, unit)
  end
end

local function Draw()
  if not frame then return end
  -- (Gamepad Companion's word: the fields changed, its line redraws next frame)
  if type(R.Changed) == "function" then R.Changed() end
  if not On() then
    frame:Hide()
    return
  end
  state.mode = G.Mode and G.Mode() or 1
  local cells = R.Encode(state)
  for i, tex in ipairs(textures) do
    local c = cells[i]
    tex:SetColorTexture(c[1], c[2], c[3], 1)
  end
  frame:Show()
end

-- Gamepad Companion calls it when its line starts or stops carrying the fields: the row at once.
function R.Refresh() Draw() end

local function Build()
  if frame then return end
  frame = CreateFrame("Frame", "TenMinuteGoblinHelperRow", nil)
  frame:SetFrameStrata("TOOLTIP")
  if frame.SetFrameLevel then frame:SetFrameLevel(10000) end
  frame:SetScale(1)
  if frame.SetIgnoreParentScale then frame:SetIgnoreParentScale(true) end
  textures = {}
  for i = 1, R.CELLS do
    local tex = frame:CreateTexture(nil, "OVERLAY")
    if tex.SetSnapToPixelGrid then tex:SetSnapToPixelGrid(false) end
    if tex.SetTexelSnappingBias then tex:SetTexelSnappingBias(0) end
    textures[i] = tex
  end
  Layout()
end

-- An event: a new seq, drawn now; the event clears after 2 s (the helper takes it once).
local function Send(event, id, value, index)
  state.seq = (state.seq + 1) % 16
  state.event, state.id, state.value, state.index = event, id or 0, value or 0, index or 0
  Draw()
  clearAt = Now() + 2
end

local function Flags()
  local inInstance = IsInInstance and IsInInstance() or false
  state.instance = inInstance and true or false
  state.dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") or false
  state.resting = IsResting and IsResting() or false
  state.combat = (InCombatLockdown and InCombatLockdown()) or (UnitAffectingCombat and UnitAffectingCombat("player")) or false
end

-- A vendor worth a visit in sight (nameplate, target, mouseover): once a
-- session per NPC, never one he visited today, never in combat, scans at
-- most twice a second.
local lastScan = 0
local function VendorSeen(unit)
  if state.combat or (InCombatLockdown and InCombatLockdown()) then return end
  if Now() - lastScan < R.SCAN_GAP then return end
  lastScan = Now()
  if not (UnitExists and UnitExists(unit)) or not G.VendorMark then return end
  local guid = UnitGUID and UnitGUID(unit)
  local npc = R.NpcID(guid)
  if not npc then return end
  if seenVendor[npc] then return end
  local visited = G.db and G.db.visited and G.db.visited[npc]
  if visited and (time() - visited) < 86400 then return end
  local mark = G.VendorMark(npc)
  if not (mark and (mark.gain or 0) > 0) then return end
  local big = (G.Rules and G.Rules().bigDeal) or R.BIG_DEAL
  if (mark.gain or 0) < big then return end
  seenVendor[npc] = Now()
  Send(R.EVENT.vendor, npc, R.Silver(mark.gain))
end

local function MerchantOpened()
  if not state.merchant or not G.ComputeVendorMark then return end
  local npc = R.NpcID(UnitGUID and UnitGUID("npc"))
  if not npc then return end
  local mark = G.ComputeVendorMark(npc)
  if mark and (mark.gain or 0) > 0 then
    seenVendor[npc] = Now()
    Send(R.EVENT.merchant, npc, R.Silver(mark.gain))
  end
end

-- Open calls (not holds, not done): the count for the AH's card.
local function OpenCalls()
  if not G.Calls then return 0 end
  local n = 0
  local ok, calls = pcall(G.Calls)
  if not ok or type(calls) ~= "table" then return 0 end
  for _, c in ipairs(calls) do
    if c.act ~= "hold" and not c.done then n = n + 1 end
  end
  return n
end

local function AhOpened()
  if not state.ah then return end
  liveSaid = {}
  local n = OpenCalls()
  if n > 0 then Send(R.EVENT.ah, 0, n) end
end

-- Live calls while the AH is open: a sell now or a flip the scan found, each said once a visit.
local function LiveLook()
  if not state.ah or not G.LiveCalls then return end
  local ok, calls = pcall(G.LiveCalls)
  if not ok or type(calls) ~= "table" then return end
  local rules = G.Rules and G.Rules() or nil
  for _, c in ipairs(calls) do
    local key = tostring(c.id) .. ":" .. tostring(c.act)
    if c.id and not c.done and not liveSaid[key] then
      liveSaid[key] = Now()
      if R.Worth(c, rules) then
        Send(c.act == "post" and R.EVENT.sellnow or R.EVENT.flip, c.id, R.Silver(c.gain))
        return
      end
    end
  end
end

-- A call done: the item, its gain and its place in the data addon's advice.
local function CallDone(callId)
  local data = TenMinuteGoblinData
  local advice = type(data) == "table" and data.advice or nil
  local call = G.CurrentCalls and G.CurrentCalls()[callId] or nil
  if call and not R.Worth(call, G.Rules and G.Rules() or nil) then return end
  local id = call and tonumber(call.id) or 0
  local gain = call and tonumber(call.gain) or 0
  Send(R.EVENT.done, id, R.Silver(gain), R.CallIndex(advice, callId))
end

local function HookCalls()
  local orig = G.SetCallState
  if type(orig) ~= "function" or G.HelperRowHooked then return end
  G.HelperRowHooked = true
  G.SetCallState = function(callId, st, extra)
    orig(callId, st, extra)
    if st == "done" and On() then pcall(CallDone, callId) end
  end
end

local handlers = {}
function handlers.PLAYER_LOGIN()
  Build()
  HookCalls()
  Flags()
  Draw()
end
function handlers.PLAYER_ENTERING_WORLD() Flags(); Draw() end
function handlers.ZONE_CHANGED_NEW_AREA() Flags(); Draw() end
function handlers.PLAYER_REGEN_DISABLED() state.combat = true; Draw() end
function handlers.PLAYER_REGEN_ENABLED() state.combat = false; Draw() end
function handlers.PLAYER_DEAD() state.dead = true; Draw() end
function handlers.PLAYER_ALIVE() Flags(); Draw() end
function handlers.PLAYER_UNGHOST() Flags(); Draw() end
function handlers.PLAYER_UPDATE_RESTING() Flags(); Draw() end
function handlers.MERCHANT_SHOW()
  state.merchant = true
  Draw()
  C_Timer.After(0.8, MerchantOpened)   -- (the addon captures the merchant's goods at 0.3 s)
end
function handlers.MERCHANT_CLOSED() state.merchant = false; Draw() end
function handlers.AUCTION_HOUSE_SHOW()
  state.ah = true
  Draw()
  C_Timer.After(1.5, AhOpened)
end
function handlers.AUCTION_HOUSE_CLOSED() state.ah = false; Draw() end
function handlers.NAME_PLATE_UNIT_ADDED(unit) VendorSeen(unit) end
function handlers.PLAYER_TARGET_CHANGED() VendorSeen("target") end
function handlers.UPDATE_MOUSEOVER_UNIT() VendorSeen("mouseover") end
function handlers.UI_SCALE_CHANGED() Layout(); Draw() end
function handlers.DISPLAY_SIZE_CHANGED() Layout(); Draw() end

events = CreateFrame("Frame")
for name in pairs(handlers) do pcall(events.RegisterEvent, events, name) end
events:SetScript("OnEvent", function(_, name, ...)
  local h = handlers[name]
  if h then h(...) end
end)

-- Every 2 s: the event clears after its time; on/off follows the helper's word and the strip;
-- every 15 s while the AH is open, a look at the live calls.
local ticks = 0
C_Timer.NewTicker(2, function()
  ticks = ticks + 1
  if clearAt and Now() >= clearAt then
    clearAt = nil
    state.event, state.id, state.value, state.index = 0, 0, 0, 0
    Draw()
  elseif frame and (frame:IsShown() ~= On()) then
    Draw()
  end
  if state.ah and ticks % 7 == 0 then LiveLook() end
end)
