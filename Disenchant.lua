-- Disenchanting, pure (no WoW API): what a green, blue or purple weapon or
-- armour piece breaks into on average, and what that is worth. Tested in
-- tests\test_craft.lua.
--
-- The tables are adapted from KorwinEconomy (github.com/handmade0octopus/KorwinEconomy),
-- Disenchant.lua (GREEN / BLUE / PURPLE, Band, Outcomes), under its MIT License:
--
--   Copyright (c) 2026 handmade0octopus
--
--   Permission is hereby granted, free of charge, to any person obtaining a copy
--   of this software and associated documentation files (the "Software"), to deal
--   in the Software without restriction, including without limitation the rights
--   to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
--   copies of the Software, and to permit persons to whom the Software is
--   furnished to do so, subject to the following conditions:
--
--   The above copyright notice and this permission notice shall be included in all
--   copies or substantial portions of the Software.
--
--   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
--   IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
--   FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
--   AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
--   LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
--   OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
--   SOFTWARE.
--
-- Korwin's table encodes the published Classic rates, with one Forever
-- difference "as seen in game by others": green weapons of item level 21-30
-- give Greater Magic Essence, not an astral one (second-hand; one disenchant
-- in game would confirm it). Ours adds the Enchanting skill an item needs.
TenMinuteGoblin = TenMinuteGoblin or {}
local D = {}
TenMinuteGoblin.Disenchant = D

local STRANGE_DUST, SOUL_DUST, VISION_DUST, DREAM_DUST, ILLUSION_DUST = 10940, 11083, 11137, 11176, 16204
local LESSER_MAGIC, GREATER_MAGIC = 10938, 10939
local LESSER_ASTRAL, GREATER_ASTRAL = 10998, 11082
local LESSER_MYSTIC, GREATER_MYSTIC = 11134, 11135
local LESSER_NETHER, GREATER_NETHER = 11174, 11175
local LESSER_ETERNAL, GREATER_ETERNAL = 16202, 16203
local SMALL_GLIMMERING, LARGE_GLIMMERING = 10978, 11084
local SMALL_GLOWING, LARGE_GLOWING = 11138, 11139
local SMALL_RADIANT, LARGE_RADIANT = 11177, 11178
local SMALL_BRILLIANT, LARGE_BRILLIANT = 14343, 14344
local NEXUS_CRYSTAL = 20725

D.WEAPON, D.ARMOUR = 2, 4
local UNCOMMON, RARE, EPIC = 2, 3, 4
local TOP = 99 -- the last band holds above it too: Forever has no later materials

-- Green: { upTo, dust, essence, weaponEssence, shard = { item, fewest, most }, armour / weapon chances }
local GREEN = {
  { upTo = 15, dust = { STRANGE_DUST, 1, 2 }, essence = { LESSER_MAGIC, 1, 2 }, armour = { 0.80, 0.20 }, weapon = { 0.20, 0.80 } },
  { upTo = 20, dust = { STRANGE_DUST, 2, 3 }, essence = { GREATER_MAGIC, 1, 2 }, shard = { SMALL_GLIMMERING, 1, 1 },
    armour = { 0.75, 0.20, 0.05 }, weapon = { 0.20, 0.75, 0.05 } },
  { upTo = 25, dust = { STRANGE_DUST, 4, 6 }, essence = { LESSER_ASTRAL, 1, 2 }, weaponEssence = { GREATER_MAGIC, 1, 2 },
    shard = { SMALL_GLIMMERING, 1, 1 }, armour = { 0.75, 0.15, 0.10 }, weapon = { 0.15, 0.75, 0.10 } },
  { upTo = 30, dust = { SOUL_DUST, 1, 2 }, essence = { GREATER_ASTRAL, 1, 2 }, weaponEssence = { GREATER_MAGIC, 1, 2 },
    shard = { LARGE_GLIMMERING, 1, 1 }, armour = { 0.75, 0.20, 0.05 }, weapon = { 0.20, 0.75, 0.05 } },
  { upTo = 35, dust = { SOUL_DUST, 2, 5 }, essence = { LESSER_MYSTIC, 1, 2 }, shard = { SMALL_GLOWING, 1, 1 },
    armour = { 0.75, 0.20, 0.05 }, weapon = { 0.20, 0.75, 0.05 } },
  { upTo = 40, dust = { VISION_DUST, 1, 2 }, essence = { GREATER_MYSTIC, 1, 2 }, shard = { LARGE_GLOWING, 1, 1 },
    armour = { 0.75, 0.20, 0.05 }, weapon = { 0.20, 0.75, 0.05 } },
  { upTo = 45, dust = { VISION_DUST, 2, 5 }, essence = { LESSER_NETHER, 1, 2 }, shard = { SMALL_RADIANT, 1, 1 },
    armour = { 0.75, 0.20, 0.05 }, weapon = { 0.20, 0.75, 0.05 } },
  { upTo = 50, dust = { DREAM_DUST, 1, 2 }, essence = { GREATER_NETHER, 1, 2 }, shard = { LARGE_RADIANT, 1, 1 },
    armour = { 0.75, 0.20, 0.05 }, weapon = { 0.20, 0.75, 0.05 } },
  { upTo = 55, dust = { DREAM_DUST, 2, 5 }, essence = { LESSER_ETERNAL, 1, 2 }, shard = { SMALL_BRILLIANT, 1, 1 },
    armour = { 0.75, 0.20, 0.05 }, weapon = { 0.22, 0.75, 0.03 } },
  { upTo = 60, dust = { ILLUSION_DUST, 1, 2 }, essence = { GREATER_ETERNAL, 1, 2 }, shard = { LARGE_BRILLIANT, 1, 1 },
    armour = { 0.75, 0.20, 0.05 }, weapon = { 0.22, 0.75, 0.03 } },
  { upTo = TOP, dust = { ILLUSION_DUST, 2, 5 }, essence = { GREATER_ETERNAL, 2, 3 }, shard = { LARGE_BRILLIANT, 1, 1 },
    armour = { 0.75, 0.20, 0.05 }, weapon = { 0.22, 0.75, 0.03 } },
}

-- Blue: one shard, now and then a Nexus Crystal instead. { upTo, { item, chance }... }
local BLUE = {
  { upTo = 25, { SMALL_GLIMMERING, 1 } },
  { upTo = 30, { LARGE_GLIMMERING, 1 } },
  { upTo = 35, { SMALL_GLOWING, 1 } },
  { upTo = 40, { LARGE_GLOWING, 1 } },
  { upTo = 45, { SMALL_RADIANT, 1 } },
  { upTo = 50, { LARGE_RADIANT, 1 } },
  { upTo = 55, { SMALL_BRILLIANT, 1 } },
  { upTo = TOP, { LARGE_BRILLIANT, 0.995 }, { NEXUS_CRYSTAL, 0.005 } },
}

-- Purple: one material by item level. { from, upTo, item, fewest, most }
local PURPLE = {
  { 40, 45, SMALL_RADIANT, 2, 4 },
  { 46, 50, LARGE_RADIANT, 2, 4 },
  { 51, 55, SMALL_BRILLIANT, 2, 4 },
  { 56, 60, NEXUS_CRYSTAL, 1, 1 },
  { 61, TOP, NEXUS_CRYSTAL, 1, 2 },
}

local function Band(bands, itemLevel)
  for _, band in ipairs(bands) do
    if itemLevel <= band.upTo then return band end
  end
end

-- { { id, chance, count (the mean) }... } or nil when it does not disenchant.
function D.Outcomes(classID, quality, itemLevel)
  if (classID ~= D.WEAPON and classID ~= D.ARMOUR) or type(quality) ~= "number" or type(itemLevel) ~= "number" then
    return nil
  end
  local out = {}
  local function add(material, chance)
    if material and chance and chance > 0 then
      out[#out + 1] = { id = material[1], chance = chance, count = (material[2] + material[3]) / 2 }
    end
  end
  if quality == UNCOMMON and itemLevel >= 5 then
    local band = Band(GREEN, itemLevel)
    local weapon = classID == D.WEAPON
    local chances = weapon and band.weapon or band.armour
    add(band.dust, chances[1])
    add(weapon and band.weaponEssence or band.essence, chances[2])
    add(band.shard, chances[3])
  elseif quality == RARE and itemLevel >= 1 then
    for _, result in ipairs(Band(BLUE, itemLevel)) do add({ result[1], 1, 1 }, result[2]) end
  elseif quality == EPIC then
    for _, row in ipairs(PURPLE) do
      if itemLevel >= row[1] and itemLevel <= row[2] then add({ row[3], row[4], row[5] }, 1) end
    end
  end
  return #out > 0 and out or nil
end

-- The Enchanting skill an item needs (Classic: 1 up to item level 20, then 25
-- more per 5 levels; ours, not Korwin's).
function D.SkillNeeded(itemLevel)
  if type(itemLevel) ~= "number" then return nil end
  if itemLevel <= 20 then return 1 end
  return math.min(300, 25 * math.ceil((itemLevel - 20) / 5))
end

-- One item disenchanted, on average, sold at the house: sum of chance x
-- count x price x cut. price(id) -> unit or nil (TMG's usual, never the
-- lowest). Returns value, unpriced (materials without a price, counted 0);
-- nil when nothing is priced.
function D.Value(outcomes, price, cut)
  if type(outcomes) ~= "table" then return nil end
  local total, unpriced, any = 0, 0, false
  for _, o in ipairs(outcomes) do
    local unit = price and price(o.id)
    if type(unit) == "number" and unit > 0 then
      total, any = total + o.chance * o.count * unit * (cut or 0.95), true
    else
      unpriced = unpriced + 1
    end
  end
  if not any then return nil, unpriced end
  return math.floor(total + 0.5), unpriced
end

return D
