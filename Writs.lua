-- Craftsman's Writs, pure (no WoW API): every writ, the item its quest asks
-- for, its reputation and coin pouch, and the ranking by cost per reputation
-- (the writ + the item, less the pouch, over the reputation). Tested in tests\.
-- From wowhead (1.60.1, 2026-11-29): the writs guide's table (writ, hand-in,
-- tier, profession), each quest's tooltip (the item, x 200 for Crafted Solid
-- Shot, else one) and its reputation (Journeyman 75, Expert 125, Artisan
-- 200, the guide's table too). A writ's quest is its item - 169800, a daily
-- (one exception, W.QUEST_FIX). 2026-11-29: checked against the WaylaidCost
-- addon's data (Shakam): the same items, counts and reputation; hand-ins it
-- knew filled in (4 still unknown). The coin pouch is the lowest players
-- reported (WaylaidCost's reports; wowhead's looter averages were lower than
-- any report), so a writ's cost is an upper bound; the tooltip has the range.
TenMinuteGoblin = TenMinuteGoblin or {}
local W = {}
TenMinuteGoblin.Writs = W

W.REP = { J = 75, E = 125, A = 200 }
W.POUCH = { J = 2196, E = 5000, A = 14480 }
W.POUCH_MAX = { J = 4903, E = 9984, A = 18800 }
W.QUEST_FIX = { [264011] = 94004 } -- Elixir of Ogre's Strength
W.TIER = { J = "Journeyman", E = "Expert", A = "Artisan" }
W.PROF = { AL = "Alchemy", BS = "Blacksmithing", EN = "Engineering", LW = "Leatherworking", TA = "Tailoring" }
W.QUEST_OFFSET = 169800
-- Forged Delivery Receipt (Friendly): 15 favor + an empty Waylaid Crate -> 50 reputation
W.RECEIPT_FAVOR, W.RECEIPT_REP = 15, 50

-- writ | tier | profession | item | count | item name | hand-in NPC | zone ("-": not known yet)
W.RAW = [[
264019|J|AL|5996|1|Draught of Water Breathing|Kixxle|Wetlands
264018|J|AL|8951|1|Elixir of Defense|Rizzle Brassbolts|Thousand Needles
264016|J|AL|3390|1|Elixir of Lesser Agility|Ziz Fizziks|Stonetalon Mountains
264011|J|AL|3391|1|Elixir of Ogre's Strength|Sos'mol|Alterac Mountains
264012|J|AL|3383|1|Elixir of Wisdom|Muggol Breezebeard|Arathi Highlands
264015|J|AL|5634|1|Free Action Potion|Webbed Mudsnout Gnoll|Hillsbrad Foothills
264013|J|AL|3385|1|Lesser Mana Potion|Ash'alari|Ashenvale
264017|J|AL|3388|1|Lesser Troll's Blood Elixir|Short John Mithril|Stranglethorn Vale
264014|J|AL|6048|1|Shadow Protection Potion|Kzixx|Duskwood
264060|E|AL|10592|1|Catseye Draught|Scout Raroul|Feralas
264066|E|AL|8949|1|Elixir of Agility|Juo|The Hinterlands
264063|E|AL|6049|1|Fire Protection Potion|Durganon|Searing Gorge
264056|E|AL|6050|1|Frost Protection Potion|Lotwil Veriatus|Badlands
264061|E|AL|5633|1|Great Rage Potion|Dendrite Starblaze|Moonglade
264057|E|AL|3823|1|Lesser Invisibility Potion|Centaur Pariah|Desolace
264058|E|AL|4623|1|Lesser Stoneshield Potion|Mudcrush Durtfeet|Dustwallow Marsh
264062|E|AL|3827|1|Mana Potion|Spek|Riverglades
264059|E|AL|6052|1|Nature Protection Potion|Greta Mosshoof|Felwood
264064|E|AL|3824|1|Shadow Oil|Mukomonji|Swamp of Sorrows
264067|E|AL|9144|1|Wildvine Potion|Spark Nilminer|Un'Goro Crater
264065|E|AL|9061|1|Goblin Rocket Fuel|Alchemist Pestlezugg|Tanaris
264124|A|AL|246948|1|Distilled Firewater|Bor'dorc|Winterspring
264119|A|AL|9233|1|Draught of Detect Demon|Hastings <The Caretaker>|Deadwind Pass
264117|A|AL|12190|1|Dreamless Sleep Potion|Kum'isha the Collector|Blasted Lands
264121|A|AL|13513|1|Flask of Chromatic Resistance|Earthcaller Franzahl|Winterspring
264120|A|AL|9088|1|Gift of Arthas|Adon|Eastern Plaguelands
264118|A|AL|13457|1|Greater Fire Protection Potion|Gorzeeki Wildeyes|Burning Steppes
264122|A|AL|3387|1|Limited Invulnerability Potion|Jarund Stoutstrider|Silithus
264123|A|AL|18253|1|Major Rejuvenation Potion|Kirala Fairgrass|Western Plaguelands
264116|A|AL|9224|1|Potion of Demonslaying|Archmage Xylem|Azshara
264027|J|BS|3848|1|Big Bronze Knife|"Plucky" Johnson|Thousand Needles
264021|J|BS|11128|1|Golden Rod|Muggol Breezebeard|Arathi Highlands
264028|J|BS|3484|1|Green Iron Boots|Kixxle|Wetlands
264026|J|BS|3485|1|Green Iron Gauntlets|"Sea Wolf" MacKinley|Stranglethorn Vale
264024|J|BS|3491|1|Heavy Bronze Mace|Gorgrash|Hillsbrad Foothills
264022|J|BS|5541|1|Iridescent Hammer|Cowardly Peon|Ashenvale
264020|J|BS|5540|1|Pearl-Handled Dagger|Alan Sneeks|Alterac Mountains
264025|J|BS|2865|1|Rough Bronze Leggings|Ziz Fizziks|Stonetalon Mountains
264023|J|BS|15869|1|Silver Skeleton Key|Battered Trunk|Duskwood
264072|E|BS|7942|1|Blue Glittering Axe|Scout Raroul|Feralas
264074|E|BS|3837|1|Golden Scale Coif|Spek|Riverglades
264078|E|BS|9366|1|Golden Scale Gauntlets|Gilveradin Sunchaser|The Hinterlands
264079|E|BS|7941|1|Heavy Mithril Axe|Torwa Pathfinder|Un'Goro Crater
264073|E|BS|3853|1|Moonsteel Broadsword|Meliri|Moonglade
264071|E|BS|7928|1|Ornate Mithril Shoulders|Taronn Redfeather|Felwood
264075|E|BS|7964|1|Solid Sharpening Stone|Master Smith Burninate|Searing Gorge
264068|E|BS|7922|1|Steel Plate Helm|Furious Shadowforge Digger|Badlands
264070|E|BS|6041|1|Steel Weapon Chain|Ugbert|Dustwallow Marsh
264077|E|BS|11144|1|Truesilver Rod|Spigot Operator Luglunket|Tanaris
264076|E|BS|7943|1|Wicked Mithril Blade|Mukomonji|Swamp of Sorrows
264132|A|BS|15872|1|Arcanite Skeleton Key|Suspicious Adventurer|Western Plaguelands
264130|A|BS|20549|1|Darkrune Gauntlets|-|-
264133|A|BS|7947|1|Ebon Shiv|Xizzer Fizzbolt|Winterspring
264131|A|BS|12775|1|Huge Thorium Battleaxe|Cenarion Hold Berserker|Silithus
264129|A|BS|12422|1|Imperial Plate Chest|Injured Soldier|Eastern Plaguelands
264128|A|BS|7969|1|Mithril Spurs|Calliard|Deadwind Pass
264127|A|BS|7929|1|Orcish War Leggings|Ugkragg|Burning Steppes
264126|A|BS|12416|1|Radiant Belt|Kum'isha the Collector|Blasted Lands
264125|A|BS|12417|1|Radiant Circlet|Rayan Dawnrisen|Azshara
264036|J|EN|4380|1|Big Bronze Bomb|Razzeric|Thousand Needles
264037|J|EN|8069|200|Crafted Solid Shot|Kixxle|Wetlands
264030|J|EN|4384|1|Explosive Sheep|Alyce|Arathi Highlands
264035|J|EN|7506|1|Gnomish Universal Remote|Scooty|Stranglethorn Vale
264032|J|EN|4381|1|Minor Recombobulator|Kzixx|Duskwood
264031|J|EN|4383|1|Moonsight Rifle|Grembly|Ashenvale
264029|J|EN|5507|1|Ornate Spyglass|Alan Sneeks|Alterac Mountains
264033|J|EN|6712|1|Practice Lock|Gorgrash|Hillsbrad Foothills
264034|J|EN|4373|1|Shadow Goggles|Ziz Fizziks|Stonetalon Mountains
264081|E|EN|4392|1|Advanced Target Dummy|Bibbly F'utzbuckle|Desolace
264084|E|EN|10501|1|Catseye Ultra Goggles|Scout Raroul|Feralas
264082|E|EN|4393|1|Craftsman's Monocle|The Ravenous|Dustwallow Marsh
264091|E|EN|16005|1|Dark Iron Bomb|Gibbert|Un'Goro Crater
264087|E|EN|10500|1|Fire Goggles|Durganon|Searing Gorge
264086|E|EN|4852|1|Flash Bomb|Spek|Riverglades
264083|E|EN|4395|1|Goblin Land Mine|Jessir Moonbow|Felwood
264089|E|EN|10498|1|Gyromatic Micro-Adjuster|Jhordy Lapforge|Tanaris
264069|E|EN|9060|1|Inlaid Mithril Cylinder|Bibbly F'utzbuckle|Desolace
264080|E|EN|4396|1|Mechanical Dragonling|Garyanne Fleezlebop|Badlands
264090|E|EN|11590|1|Mechanical Repair Kit|Rhapsody Shindigger|The Hinterlands
264088|E|EN|10514|1|Mithril Frag Bomb|Bullets Bigblast|Swamp of Sorrows
264085|E|EN|10560|1|Unstable Trigger|Narianna|Moonglade
264139|A|EN|18232|1|Field Repair Bot 74A|Kaylaena Springwhisper|Mount Hyjal
264137|A|EN|18645|1|Gnomish Alarm-O-Bot|Hastings <The Caretaker>|Deadwind Pass
264138|A|EN|18587|1|Goblin Jumper Cables XL|Caretaker Alen|Eastern Plaguelands
264135|A|EN|10504|1|Green Lens|Kum'isha the Collector|Blasted Lands
264136|A|EN|15996|1|Lifelike Mechanical Toad|Ugkragg|Burning Steppes
264134|A|EN|16023|1|Masterwork Target Dummy|Rayan Dawnrisen|Azshara
264141|A|EN|10548|1|Sniper Scope|Suspicious Adventurer|Western Plaguelands
264142|A|EN|21277|1|Tranquil Mechanical Yeti|-|-
264140|A|EN|18631|1|Truesilver Transformer|Khur Hornstriker|Silithus
264045|J|LW|4254|1|Barbaric Gloves|Goblin Pit Boss|Thousand Needles
264044|J|LW|4252|1|Dark Leather Shoulders|Narkk|Stranglethorn Vale
264041|J|LW|2317|1|Dark Leather Tunic|Kzixx|Duskwood
264039|J|LW|5958|1|Fine Leather Pants|Alyce|Arathi Highlands
264038|J|LW|18662|1|Heavy Leather Ball|Sos'mol|Alterac Mountains
264043|J|LW|7371|1|Heavy Quiver|Ziz Fizziks|Stonetalon Mountains
264040|J|LW|7349|1|Herbalist's Gloves|Murache|Ashenvale
264042|J|LW|7358|1|Pilferer's Gloves|Kris Legace|Hillsbrad Foothills
264046|J|LW|7284|1|Red Whelp Gloves|Kixxle|Wetlands
264100|E|LW|8201|1|Big Voodoo Mask|Mukomonji|Swamp of Sorrows
264101|E|LW|8200|1|Big Voodoo Robe|Yeh'kinya|Tanaris
264092|E|LW|8174|1|Comfortable Leather Hat|Garek|Badlands
264094|E|LW|7378|1|Dusky Bracers|The Ravenous|Dustwallow Marsh
264093|E|LW|5965|1|Guardian Cloak|Azore Aldamort|Desolace
264099|E|LW|8192|1|Nightscape Shoulders|Evonice Sootsmoker|Searing Gorge
264097|E|LW|8217|1|Quickdraw Quiver|Narianna <Bowyer>|Moonglade
264098|E|LW|7391|1|Swift Boots|Spek|Riverglades
264103|E|LW|8218|1|Thick Leather Ammo Pouch|Nergal|Un'Goro Crater
264102|E|LW|8189|1|Turtle Scale Breastplate|Juo|The Hinterlands
264095|E|LW|8214|1|Wild Leather Helmet|Ivy Leafrunner|Felwood
264096|E|LW|8210|1|Wild Leather Shoulders|Scout Raroul|Feralas
264148|A|LW|15075|1|Chimeric Vest|Earthcaller Franzahl|Winterspring
264151|A|LW|15071|1|Frostsaber Boots|Blixxrak|Winterspring
264149|A|LW|15080|1|Heavy Scorpid Helm|-|Silithus
264150|A|LW|15092|1|Runic Leather Bracers|Fallen Adventurer|Western Plaguelands
264146|A|LW|15094|1|Runic Leather Headband|Hastings <The Caretaker>|Deadwind Pass
264145|A|LW|15053|1|Volcanic Breastplate|-|Burning Steppes
264147|A|LW|15084|1|Wicked Leather Bracers|Quartermaster Miranda Breechlock|Eastern Plaguelands
264143|A|LW|15087|1|Wicked Leather Pants|-|-
264144|A|LW|18258|1|Gordok Ogre Suit|-|Blasted Lands
264049|J|TA|7048|1|Azure Silk Hood|Cowardly Peon|Ashenvale
264048|J|TA|6263|1|Blue Overalls|Alyce|Arathi Highlands
264053|J|TA|10048|1|Colorful Kilt|Hekshi|Stranglethorn Vale
264054|J|TA|6264|1|Greater Adept's Robe|Magus Tirth|Thousand Needles
264047|J|TA|5766|1|Lesser Wizard's Robe|Alan Sneeks|Alterac Mountains
264051|J|TA|4317|1|Phoenix Pants|Bath'rah the Windwatcher|Alterac Mountains
264052|J|TA|4313|1|Red Woolen Boots|Ziz Fizziks|Stonetalon Mountains
264050|J|TA|4245|1|Small Silk Pack|Kzixx|Duskwood
264055|J|TA|4321|1|Spider Silk Slippers|Kixxle|Wetlands
264110|E|TA|9998|1|Black Mageweave Vest|Spek|Riverglades
264114|E|TA|10042|1|Cindercloth Robe|Atal'ai Exile|The Hinterlands
264106|E|TA|7063|1|Crimson Silk Robe|Tabetha|Dustwallow Marsh
264115|E|TA|7061|1|Earthen Silk Belt|Petra Grossen|Un'Goro Crater
264108|E|TA|22246|1|Enchanted Mageweave Pouch|Impsy|Felwood
264104|E|TA|10050|1|Mageweave Bag|Rigglefuzz|Badlands
264112|E|TA|10052|1|Orange Martial Shirt|Bullets Bigblast|Swamp of Sorrows
264111|E|TA|10009|1|Red Mageweave Pants|Lookout Captain Lolo Longstriker|Searing Gorge
264105|E|TA|10023|1|Shadoweave Gloves|Willow|Desolace
264107|E|TA|10004|1|Shadoweave Robe|Eridan Bluewind|Felwood
264109|E|TA|4329|1|Star Belt|Mylentha Riverbend|Moonglade
264113|E|TA|10008|1|White Bandit Mask|Vizzklick|Tanaris
264157|A|TA|22251|1|Cenarion Herb Bag|-|-
264156|A|TA|14108|1|Felcloth Boots|Egan|Eastern Plaguelands
264159|A|TA|14141|1|Ghostweave Vest|An Old Tombstone|Western Plaguelands
264153|A|TA|14046|1|Runecloth Bag|Kum'isha the Collector|Blasted Lands
264154|A|TA|13864|1|Runecloth Boots|Gorzeeki Wildeyes|Burning Steppes
264158|A|TA|10025|1|Shadoweave Mask|Hermit Ortell|Silithus
264160|A|TA|21340|1|Soul Pouch|Zelizax|Winterspring
264155|A|TA|10036|1|Tuxedo Jacket|Hastings <The Caretaker>|Deadwind Pass
264152|A|TA|14130|1|Wizardweave Turban|Joy Ar'nareth|Azshara
]]

W.LIST = {}
for line in W.RAW:gmatch("[^\r\n]+") do
  local writ, tier, prof, item, qty, name, npc, zone = line:match("^(%d+)|(%a)|(%a+)|(%d+)|(%d+)|([^|]+)|([^|]+)|([^|]+)$")
  if writ then
    table.insert(W.LIST, { writ = tonumber(writ), tier = tier, prof = prof, item = tonumber(item), qty = tonumber(qty),
      name = name, npc = npc ~= "-" and npc or nil, zone = zone ~= "-" and zone or nil })
  end
end

function W.Quest(writ) return W.QUEST_FIX[writ] or (writ - W.QUEST_OFFSET) end

-- One writ on today's prices. price(item) -> copper per unit (nil: none),
-- and whether it is today's (false: only the usual). Returns { writ fields,
-- rep, pouch, writPrice, unit, itemCost, net, per, old } - net / per nil
-- when the writ or the item has no price. net = writ + item x count - pouch.
function W.Price(w, price)
  local row = {}
  for k, v in pairs(w) do row[k] = v end
  row.rep, row.pouch = W.REP[w.tier], W.POUCH[w.tier] or 0
  local wp, wfresh = price(w.writ)
  local unit, ifresh = price(w.item)
  row.writPrice, row.unit = wp, unit
  row.itemCost = unit and unit * w.qty or nil
  row.old = (wp ~= nil and wfresh == false) or (unit ~= nil and ifresh == false)
  if wp and unit and row.rep then
    row.net = wp + row.itemCost - row.pouch
    row.per = row.net / row.rep
  end
  return row
end

-- Every writ, cheapest per reputation first; then the ones with no price;
-- the writs done today (done(writ) -> true) last.
function W.Rank(price, done)
  local rows = {}
  for _, w in ipairs(W.LIST) do
    local row = W.Price(w, price)
    row.done = done and done(w.writ) or false
    table.insert(rows, row)
  end
  local function band(r) return r.done and 3 or (r.per and 1 or 2) end
  table.sort(rows, function(a, b)
    if band(a) ~= band(b) then return band(a) < band(b) end
    if a.per and b.per and a.per ~= b.per then return a.per < b.per end
    return a.name < b.name
  end)
  return rows
end

-- Reputation through a Forged Delivery Receipt (Friendly): 15 favor at the
-- crates' best cost per favor, plus the cheapest empty crate, for 50.
function W.ReceiptPer(perFavor, cheapestCrate)
  if not (perFavor and cheapestCrate) then return nil end
  return (W.RECEIPT_FAVOR * perFavor + cheapestCrate) / W.RECEIPT_REP
end
