extends Node
## Global state for Deep Sea Drill Co.: data tables, money, upgrades, rigs, saving and offline earnings.

const VERSION := "1.2.0"
const TITLE := "Deep Sea Drill Co."
const SAVE_PATH := "user://deepdrill_save.json"
const BACKUP_PATH := "user://deepdrill_save.bak.json"
const TEST_SAVE := "user://TEST_ONLY_save.json"
const TEST_BACKUP := "user://TEST_ONLY_save.bak.json"
const SETTINGS_PATH := "user://settings.json"

const TS := 16
const W := 200
const H := 624
const SURFACE := 8          # row of the HQ platform / water line
const HQ_X := 100           # spawn column
const PLAT_X0 := 83
const PLAT_X1 := 121

# ---------------------------------------------------------------- tiles
const AIR := 0
const DIRT := 1
const BOULDER := 2
const BEDROCK := 3
const PLATFORM := 4
const LAVA := 5
const GAS := 6
const CHEST := 7
const ARTIFACT := 8
const WOOD := 9
const BRICK := 24
const CRYSTAL := 25
const FOSSIL := 26
const OUTPOST := 27
const HEART := 28

const LAYERS := [
	{"name": "Seabed Sands", "top": 0, "hard": 1, "heat": 0, "rig": 1.0, "amb": 0.62, "col": Color("c9a66b"), "back": Color("4a3a28")},
	{"name": "Clay Shelf", "top": 70, "hard": 2, "heat": 0, "rig": 3.0, "amb": 0.34, "col": Color("b06a45"), "back": Color("42261b")},
	{"name": "Crystal Caverns", "top": 150, "hard": 3, "heat": 0, "rig": 9.0, "amb": 0.2, "col": Color("5d6d93"), "back": Color("20263d")},
	{"name": "Fossil Deep", "top": 240, "hard": 4, "heat": 0, "rig": 25.0, "amb": 0.14, "col": Color("8f8570"), "back": Color("332e24")},
	{"name": "Magma Belt", "top": 330, "hard": 5, "heat": 3, "rig": 70.0, "amb": 0.2, "col": Color("7a3d2e"), "back": Color("2e110b")},
	{"name": "Lost City", "top": 420, "hard": 6, "heat": 2, "rig": 180.0, "amb": 0.12, "col": Color("6f6a55"), "back": Color("26241b")},
	{"name": "The Void", "top": 510, "hard": 7, "heat": 2, "rig": 450.0, "amb": 0.06, "col": Color("41346a"), "back": Color("0f0a1e")},
	{"name": "World Core", "top": 588, "hard": 8, "heat": 5, "rig": 1200.0, "amb": 0.3, "col": Color("b8892a"), "back": Color("3d2206")},
]

const ORES := {
	10: {"name": "Copper", "value": 10, "col": Color("e08a4f")},
	11: {"name": "Tin", "value": 18, "col": Color("b9c6d0")},
	12: {"name": "Iron", "value": 35, "col": Color("c0705a")},
	13: {"name": "Sea Pearl", "value": 60, "col": Color("fbf4ff")},
	14: {"name": "Silver", "value": 90, "col": Color("e8eef6")},
	15: {"name": "Gold", "value": 200, "col": Color("ffd23f")},
	16: {"name": "Emerald", "value": 450, "col": Color("2ee88a")},
	26: {"name": "Fossil", "value": 700, "col": Color("f2e6c4")},
	17: {"name": "Ruby", "value": 1000, "col": Color("ff3b5c")},
	18: {"name": "Sapphire", "value": 2200, "col": Color("3d7dff")},
	19: {"name": "Diamond", "value": 5000, "col": Color("b8f4ff")},
	20: {"name": "Magmite", "value": 9000, "col": Color("ff7a1a")},
	21: {"name": "Old Relic", "value": 20000, "col": Color("e8c860")},
	22: {"name": "Voidstone", "value": 45000, "col": Color("b56bff")},
	23: {"name": "Starcore", "value": 120000, "col": Color("fff27a")},
}
const ORE_ORDER := [10, 11, 12, 13, 14, 15, 16, 26, 17, 18, 19, 20, 21, 22, 23]

## per layer: [ore id, chance per dirt tile]  (each hit also grows a small vein)
const LAYER_ORES := [
	[[10, 0.03], [11, 0.015], [12, 0.004]],
	[[10, 0.01], [11, 0.016], [12, 0.02], [14, 0.008], [15, 0.002]],
	[[12, 0.01], [14, 0.016], [15, 0.012], [16, 0.005]],
	[[14, 0.005], [15, 0.01], [16, 0.008], [17, 0.006], [18, 0.002], [26, 0.004]],
	[[17, 0.009], [18, 0.007], [19, 0.003], [20, 0.006]],
	[[18, 0.007], [19, 0.006], [20, 0.003], [21, 0.005]],
	[[19, 0.006], [21, 0.004], [22, 0.007]],
	[[19, 0.005], [22, 0.006], [23, 0.009]],
]

const UPGRADES := {
	"drill": {"name": "Drill", "start": 1, "max": 10, "base": 400.0, "mult": 4.0, "desc": "Dig faster and cut harder rock. Each level opens up a deeper layer."},
	"engine": {"name": "Engine", "start": 1, "max": 10, "base": 250.0, "mult": 3.0, "desc": "Drive and fly faster."},
	"tank": {"name": "Fuel Tank", "start": 1, "max": 10, "base": 200.0, "mult": 3.0, "desc": "Carry more fuel, so you can stay down longer."},
	"hull": {"name": "Hull", "start": 1, "max": 10, "base": 300.0, "mult": 3.1, "desc": "More health, and you bump critters harder."},
	"cargo": {"name": "Cargo Bay", "start": 1, "max": 10, "base": 250.0, "mult": 3.0, "desc": "Hold more ore per trip."},
	"lights": {"name": "Headlights", "start": 1, "max": 8, "base": 300.0, "mult": 3.2, "desc": "See further in the dark."},
	"radiator": {"name": "Radiator", "start": 0, "max": 7, "base": 15000.0, "mult": 4.0, "desc": "Resist heat. You need it in the Magma Belt and deeper."},
	"scanner": {"name": "Ore Scanner", "start": 0, "max": 5, "base": 1200.0, "mult": 4.5, "desc": "Shows ore and treasure through solid rock."},
	"nightshift": {"name": "Night Shift", "start": 0, "max": 5, "base": 2000.0, "mult": 5.0, "desc": "+10% offline rig earnings per level."},
	"overtime": {"name": "Overtime", "start": 0, "max": 10, "base": 1000.0, "mult": 3.0, "desc": "Rigs keep earning 1 more hour while you're away."},
	"torpedo": {"name": "Torpedoes", "start": 1, "max": 10, "base": 400.0, "mult": 3.3, "desc": "Your pod's torpedoes (F / FIRE) hit harder. Great for bosses!"},
}
const GARAGE := ["drill", "engine", "tank", "hull", "cargo", "lights", "radiator", "scanner", "torpedo"]

## Pets follow your pod, zap critters and give bonuses. Every pet you own helps; they're yours forever.
const PETS := [
	{"name": "Bubbles", "kind": "puffer", "b": "fuel_eff", "v": 0.05, "base": 1500.0, "col": Color("ffd23f"), "desc": "Fuel lasts %d%% longer.", "how": "Hatch it from a Mystery Egg (Supply Shop)."},
	{"name": "Pinchy", "kind": "crab", "b": "drill_speed", "v": 0.04, "base": 1500.0, "col": Color("ff8a5c"), "desc": "Dig %d%% faster.", "how": "Hatch it from a Mystery Egg (Supply Shop)."},
	{"name": "Glowy", "kind": "jelly", "b": "light", "v": 0.3, "base": 1500.0, "col": Color("c38bff"), "desc": "Headlights reach +%.1f tiles.", "how": "Hatch it from a Mystery Egg (Supply Shop)."},
	{"name": "Goldie", "kind": "fish", "b": "sell", "v": 0.03, "base": 1500.0, "col": Color("ffb347"), "desc": "Ore sells for %d%% more.", "how": "Hatch it from a Mystery Egg (Supply Shop)."},
	{"name": "Snappy", "kind": "kingcrab", "b": "torpedo", "v": 0.08, "base": 20000.0, "col": Color("ff4d4d"), "desc": "Torpedoes hit %d%% harder.", "how": "Beat King Snapjaw (boss in the Clay Shelf)."},
	{"name": "Shardy", "kind": "golem", "b": "rig", "v": 0.05, "base": 200000.0, "col": Color("7fd8ff"), "desc": "Rigs earn %d%% more.", "how": "Beat the Crystal Golem (boss in the Crystal Caverns)."},
	{"name": "Ember", "kind": "wyrm", "b": "hull", "v": 0.06, "base": 3000000.0, "col": Color("ff6a1a"), "desc": "Hull is %d%% tougher.", "how": "Beat the Magma Wyrm (boss in the Magma Belt)."},
	{"name": "Levi", "kind": "levi", "b": "offline_cap", "v": 0.5, "base": 40000000.0, "col": Color("9b7bff"), "desc": "Rigs earn %.1f more hours while you're away.", "how": "Beat the Void Leviathan (boss in The Void)."},
	{"name": "Shelly", "kind": "turtle", "b": "regen", "v": 0.4, "base": 8000.0, "price": 25000.0, "col": Color("4fd86a"), "desc": "Fixes %.1f hull every second.", "how": "Buy it at the Pet Shop."},
	{"name": "Zippy", "kind": "seahorse", "b": "engine", "v": 0.04, "base": 80000.0, "price": 250000.0, "col": Color("3fd0ff"), "desc": "Drive and fly %d%% faster.", "how": "Buy it at the Pet Shop."},
	{"name": "Digger", "kind": "mole", "b": "ore_luck", "v": 0.03, "base": 800000.0, "price": 2500000.0, "col": Color("b08a6a"), "desc": "%d%% chance to dig up double ore.", "how": "Buy it at the Pet Shop."},
	{"name": "Lucky", "kind": "koi", "b": "loot", "v": 0.1, "base": 8000000.0, "price": 25000000.0, "col": Color("ff7a4d"), "desc": "Treasure and critter loot +%d%%.", "how": "Buy it at the Pet Shop."},
	{"name": "Inky", "kind": "squid", "b": "cargo", "v": 1.0, "base": 6000.0, "col": Color("ff6bd6"), "desc": "Carry %d more ore.", "how": "Beat the Kraken (boss under the Seabed Sands)."},
	{"name": "Bony", "kind": "bonedragon", "b": "fire_rate", "v": 0.05, "base": 1500000.0, "col": Color("e8e2d0"), "desc": "Torpedoes reload %d%% faster.", "how": "Beat the Bone Dragon (boss in the Fossil Deep)."},
	{"name": "Sphinx", "kind": "sphinx", "b": "offline_eff", "v": 0.03, "base": 15000000.0, "col": Color("e8d18a"), "desc": "+%d%% offline earnings.", "how": "Beat the Temple Guardian (boss in the Lost City)."},
	{"name": "Titan Jr.", "kind": "titan", "b": "all", "v": 0.03, "base": 400000000.0, "col": Color("ffb347"), "desc": "+%d%% money from everything.", "how": "Beat the Core Titan (final boss in the World Core)."},
]
const SHOP_PETS := [8, 9, 10, 11]

## Hats for the pet that follows you (bought at the Pet Shop, yours forever).
const HATS := [
	{"name": "Flower", "price": 2000.0},
	{"name": "Party Hat", "price": 8000.0},
	{"name": "Cool Shades", "price": 30000.0},
	{"name": "Top Hat", "price": 120000.0},
	{"name": "Pirate Hat", "price": 600000.0},
	{"name": "Viking Helmet", "price": 3000000.0},
	{"name": "Crown", "price": 20000000.0},
	{"name": "Halo", "price": 200000000.0},
]
const PET_MAX := 10
const EGG_PETS := [0, 1, 2, 3]

## Bosses live in lairs (big caves). Beat one for a pile of cash and its pet. They come back when you sell the company.
const BOSSES := [
	{"name": "King Snapjaw", "row": 136, "hp": 90.0, "dmg": 10.0, "kind": "crab", "col": Color("ff6a4a"), "cash": 12000.0, "pet": 4, "r": 15.0},
	{"name": "Crystal Golem", "row": 214, "hp": 600.0, "dmg": 22.0, "kind": "golem", "col": Color("7fd8ff"), "cash": 150000.0, "pet": 5, "r": 16.0},
	{"name": "Magma Wyrm", "row": 366, "hp": 3500.0, "dmg": 45.0, "kind": "wyrm", "col": Color("ff6a1a"), "cash": 3000000.0, "pet": 6, "r": 11.0},
	{"name": "Void Leviathan", "row": 562, "hp": 16000.0, "dmg": 90.0, "kind": "levi", "col": Color("9b7bff"), "cash": 60000000.0, "pet": 7, "r": 14.0},
	{"name": "The Kraken", "row": 52, "hp": 45.0, "dmg": 6.0, "kind": "kraken", "col": Color("ff6bd6"), "cash": 3000.0, "pet": 12, "r": 14.0},
	{"name": "Bone Dragon", "row": 305, "hp": 1500.0, "dmg": 32.0, "kind": "dragon", "col": Color("e8e2d0"), "cash": 700000.0, "pet": 13, "r": 12.0},
	{"name": "Temple Guardian", "row": 492, "hp": 7000.0, "dmg": 65.0, "kind": "guardian", "col": Color("e8d18a"), "cash": 12000000.0, "pet": 14, "r": 16.0},
	{"name": "Core Titan", "row": 600, "hp": 40000.0, "dmg": 130.0, "kind": "titan", "col": Color("ffb347"), "cash": 300000000.0, "pet": 15, "r": 20.0},
]
## The order bosses are listed in menus (top of the world to the bottom).
const BOSS_ORDER := [4, 0, 1, 5, 2, 6, 3, 7]
const TROPHY_BONUS := 0.03

const ITEMS := {
	"dynamite": {"name": "Dynamite", "price": 150.0, "key": "1", "col": Color("ff4d4d"), "desc": "Blasts a big hole, even through boulders. Ore inside goes in your cargo."},
	"repair": {"name": "Repair Kit", "price": 200.0, "key": "2", "col": Color("4fd86a"), "desc": "Fixes 50% of your hull, anywhere."},
	"fuelcan": {"name": "Fuel Can", "price": 120.0, "key": "3", "col": Color("ffc93c"), "desc": "Refills 50% of your tank. Used automatically if you run dry."},
	"beacon": {"name": "Recall Beacon", "price": 500.0, "key": "4", "col": Color("3fd0ff"), "desc": "Teleports you back to HQ with all your cargo."},
	"pulse": {"name": "Sonic Pulse", "price": 250.0, "key": "5", "col": Color("c38bff"), "desc": "A big boom of sound that knocks out every critter nearby."},
}
const ITEM_ORDER := ["dynamite", "repair", "fuelcan", "beacon", "pulse"]

const ARTIFACTS := [
	{"name": "Captain's Compass", "desc": "Fuel lasts 15% longer.", "b": "fuel_eff", "v": 0.15, "where": "a sunken ship (east)"},
	{"name": "Mermaid's Comb", "desc": "Ore sells for 5% more.", "b": "sell", "v": 0.05, "where": "the kelp caves (west)"},
	{"name": "Whispering Shell", "desc": "+10% offline earnings.", "b": "offline_eff", "v": 0.10, "where": "a cave under the seabed"},
	{"name": "Ancient Drill Bit", "desc": "Dig 10% faster.", "b": "drill_speed", "v": 0.10, "where": "an old mine in the Clay Shelf"},
	{"name": "Geode Heart", "desc": "Headlights reach 1.5 tiles further.", "b": "light", "v": 1.5, "where": "a crystal geode"},
	{"name": "Dino Egg", "desc": "Rigs earn 10% more.", "b": "rig", "v": 0.10, "where": "a nest in the Fossil Deep"},
	{"name": "Petrified Heart", "desc": "Hull 15% tougher.", "b": "hull", "v": 0.15, "where": "a bone cave in the Fossil Deep"},
	{"name": "Fire Opal Idol", "desc": "+1 heat resistance.", "b": "heat", "v": 1.0, "where": "a shrine in the Magma Belt"},
	{"name": "Sunken Crown", "desc": "Ore sells for 10% more.", "b": "sell", "v": 0.10, "where": "the Lost City temple"},
	{"name": "Clockwork Mole", "desc": "Rigs keep earning 3 more hours while you're away.", "b": "offline_cap", "v": 3.0, "where": "a house in the Lost City"},
	{"name": "Star Map", "desc": "Your ore scanner reaches further.", "b": "scanner", "v": 1.0, "where": "a floating island in the Void"},
	{"name": "Heart Fragment", "desc": "Rigs earn 25% more.", "b": "rig", "v": 0.25, "where": "the heart of the world"},
]

const PERKS := [
	{"at": 1, "name": "Seed Money", "desc": "Start every new company with $1,500."},
	{"at": 3, "name": "Head Start", "desc": "Start with Drill Lv 2 and 2 Rig Kits."},
	{"at": 8, "name": "Cargo Teleporter", "desc": "Sell cargo from anywhere (pause menu) for 80% of the price."},
	{"at": 15, "name": "Old Friends", "desc": "Restored outposts stay restored when you sell the company."},
	{"at": 30, "name": "Turbo Bits", "desc": "Dig 50% faster."},
	{"at": 50, "name": "Long Weekend", "desc": "Rigs keep earning 12 more hours while you're away."},
	{"at": 100, "name": "Mega Start", "desc": "Start with Drill 5, Tank 5, Hull 5 and Radiator 2."},
	{"at": 200, "name": "Golden Touch", "desc": "Rigs earn 50% more."},
]

const ACH := [
	["first_ore", "First Find", "Dig up your first ore."],
	["sell_1k", "Small Business", "Earn $1,000."],
	["earn_1m", "Millionaire", "Earn $1,000,000 in one company."],
	["earn_1b", "Billionaire", "Earn $1,000,000,000 in one company."],
	["layer1", "Clay Pigeon", "Reach the Clay Shelf."],
	["layer2", "Shiny!", "Reach the Crystal Caverns."],
	["layer3", "Bone Zone", "Reach the Fossil Deep."],
	["layer4", "Too Hot", "Reach the Magma Belt."],
	["layer5", "Lost and Found", "Reach the Lost City."],
	["layer6", "Into the Void", "Reach The Void."],
	["layer7", "Journey to the Center", "Reach the World Core."],
	["heart", "Heart of the World", "Touch the heart of the world."],
	["rig1", "Idle Hands", "Build your first rig."],
	["rig6", "Rig Boss", "Own 6 rigs at once."],
	["rig12", "Oil Baron", "Own 12 rigs at once."],
	["rate100", "Money Machine", "Rigs earn $100 a second."],
	["rate10k", "Money Volcano", "Rigs earn $10,000 a second."],
	["miner1", "Hero", "Rescue a stranded miner."],
	["miner8", "Search and Rescue", "Rescue all 8 miners in one company."],
	["art1", "Curator", "Find an artifact."],
	["art12", "Museum Complete", "Find all 12 artifacts."],
	["outpost1", "Back in Business", "Restore an outpost."],
	["outpost4", "Franchise", "Restore all 4 outposts."],
	["boom", "Kaboom", "Use dynamite."],
	["chest25", "Treasure Hunter", "Open 25 treasure chests."],
	["critter50", "Bumper Pod", "Bump away 50 critters."],
	["oops", "Oops", "Wreck your pod."],
	["away8", "Sleeping on the Job", "Come back after 8+ hours away."],
	["prestige1", "Fresh Start", "Sell your company."],
	["shares25", "Board Member", "Own 25 shares."],
	["daily7", "Regular", "Reach a 7 day daily bonus streak."],
	["maxdrill", "Drill Sergeant", "Max out your drill."],
	["boss1", "Boss Fight", "Beat a boss."],
	["boss4", "Monster Hunter", "Beat 4 bosses in one company."],
	["pet1", "Best Friend", "Get your first pet."],
	["pet8", "Zookeeper", "Collect 8 pets."],
	["petmax", "Super Pet", "Level a pet all the way to 10."],
	["boss8", "Legend of the Deep", "Beat all 8 bosses in one company."],
	["titan", "Titan Toppler", "Beat the Core Titan."],
	["pet16", "Pet Paradise", "Collect all 16 pets."],
	["hat1", "Fancy!", "Buy a hat for your pet."],
]

const PAINTS := [
	{"name": "Rescue Yellow", "a": Color("ffc93c"), "b": Color("e0752f"), "ach": ""},
	{"name": "Ocean Blue", "a": Color("3fa9f5"), "b": Color("1d5fa8"), "ach": ""},
	{"name": "Seafoam", "a": Color("6fe3c1"), "b": Color("2b9a85"), "ach": "miner1"},
	{"name": "Crystal", "a": Color("b4a7ff"), "b": Color("6b5ad6"), "ach": "layer2"},
	{"name": "Ruby Red", "a": Color("ff4d6a"), "b": Color("a8203a"), "ach": "layer3"},
	{"name": "Lava", "a": Color("ff8a2a"), "b": Color("3a1a12"), "ach": "layer4"},
	{"name": "Pharaoh", "a": Color("e8d18a"), "b": Color("2f6f73"), "ach": "layer5"},
	{"name": "Midnight", "a": Color("3b2f6a"), "b": Color("b06bff"), "ach": "layer6"},
	{"name": "Money Green", "a": Color("4fd86a"), "b": Color("1e7a3a"), "ach": "earn_1m"},
	{"name": "Fresh Mint", "a": Color("e8fff4"), "b": Color("4fd8a6"), "ach": "prestige1"},
	{"name": "Golden", "a": Color("ffe14d"), "b": Color("b8860b"), "ach": "shares25"},
	{"name": "Rainbow", "a": Color("ff5fa2"), "b": Color("3fd0ff"), "ach": "art12"},
	{"name": "Starcore", "a": Color("fff7c2"), "b": Color("ff9a1a"), "ach": "heart"},
	{"name": "Monster", "a": Color("9b7bff"), "b": Color("ff4d4d"), "ach": "boss4"},
	{"name": "Pet Pal", "a": Color("ffb3d9"), "b": Color("7fd8ff"), "ach": "pet8"},
	{"name": "Legend", "a": Color("1a1a24"), "b": Color("ffd23f"), "ach": "boss8"},
	{"name": "Titanium", "a": Color("c8d6e5"), "b": Color("ffb347"), "ach": "titan"},
]

const MINERS := [
	["Barnacle Bob", "I got stuck chasing a pearl! Thanks, kid. I'll help out at your rigs."],
	["Dusty Dee", "My drill broke ages ago. Hey, rigs earn even when you're asleep. Build lots!"],
	["Gemma", "Have you seen the geodes down here? Crack the crystal shell for big gems!"],
	["Prof. Bones", "There's a dinosaur egg somewhere in this layer. Find it for the museum!"],
	["Sizzle Sam", "Hot hot HOT! Upgrade your Radiator before you go any deeper. Trust me."],
	["Queen Vera", "The Lost City temple hides a crown. Watch out for the guard drones!"],
	["Echo", "The Void goes on forever... or at least down to the Core."],
	["Old Magnus", "The heart of the world is right below us. Go touch it. You've earned it."],
]
const MINER_REWARD := [300.0, 1500.0, 6000.0, 25000.0, 100000.0, 400000.0, 1500000.0, 5000000.0]

const OUTPOST_NAMES := ["Clay Camp", "Fossil Station", "Ember Post", "Void Gate"]
const OUTPOST_ROWS := [118, 258, 398, 538]
const OUTPOST_COST := [3000.0, 60000.0, 1200000.0, 25000000.0]

const FUEL_PRICE := 2.0
const REPAIR_PRICE := 3.0
const MAX_RIGS := 12

# ---------------------------------------------------------------- state
var test_mode := false
var main: Node
var world: Node
var play: Node
var ui: Node
var mode := "title"           # title, play
var loaded := false

# permanent (kept when you sell the company)
var shares := 0
var prestiges := 0
var lifetime := 0.0
var artifacts: Array = []
var achievements: Array = []
var paint := 0
var stats := {}
var last_daily := ""
var streak := 0
var heart_touches := 0
var pets := {}                # pet id (int) -> level
var pet_active := -1          # the pet that follows you around
var hats: Array = []          # hat ids you own
var pet_hat := -1             # hat your pet is wearing
var trophies: Array = []      # bosses you've ever beaten (forever: +3% money each)

# this company
var money := 0.0
var run_earned := 0.0
var up := {}
var items := {}
var rig_kits := 0
var rigs: Array = []          # [{x, y, layer, lvl, bonus, boost}]
var fuel := 20.0
var hp := 30.0
var cargo := {}               # ore id (int) -> count
var seed_num := 0
var outposts_done: Array = []
var miners_done: Array = []
var deepest := 0
var playtime := 0.0
var bosses_done: Array = []

var settings := {"master": 0.8, "music": 0.5, "sfx": 0.8, "fullscreen": false, "shake": true, "touch": 0, "mobile": 0}

# market (not saved)
var market := {}
var surge_ore := -1
var surge_until := 0.0
var market_t := 0.0
var next_surge := 150.0

var _last_tick := 0.0
var _autosave_t := 0.0
var _ach_t := 0.0
var income_carry := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_input()
	for id in ORES:
		market[id] = 1.0
	if OS.get_cmdline_user_args().has("--autotest"):
		test_mode = true


func save_path() -> String:
	return TEST_SAVE if test_mode else SAVE_PATH


func backup_path() -> String:
	return TEST_BACKUP if test_mode else BACKUP_PATH


func now() -> float:
	return Time.get_unix_time_from_system()


# ---------------------------------------------------------------- input
func _setup_input() -> void:
	var keys := {
		"left": [KEY_LEFT, KEY_A], "right": [KEY_RIGHT, KEY_D], "up": [KEY_UP, KEY_W, KEY_SPACE], "down": [KEY_DOWN, KEY_S],
		"use": [KEY_E, KEY_ENTER, KEY_KP_ENTER], "rig": [KEY_R], "menu": [KEY_ESCAPE, KEY_TAB, KEY_P], "map": [KEY_M],
		"item1": [KEY_1], "item2": [KEY_2], "item3": [KEY_3], "item4": [KEY_4], "item5": [KEY_5],
		"fullscreen": [KEY_F11], "fire": [KEY_F, KEY_X, KEY_J],
	}
	for a in keys:
		if not InputMap.has_action(a):
			InputMap.add_action(a, 0.3)
		for k in keys[a]:
			var ev := InputEventKey.new()
			ev.physical_keycode = k
			InputMap.action_add_event(a, ev)
	var pads := {"left": JOY_BUTTON_DPAD_LEFT, "right": JOY_BUTTON_DPAD_RIGHT, "up": JOY_BUTTON_A, "down": JOY_BUTTON_DPAD_DOWN,
		"use": JOY_BUTTON_X, "rig": JOY_BUTTON_Y, "menu": JOY_BUTTON_START, "map": JOY_BUTTON_BACK, "fire": JOY_BUTTON_B}
	for a in pads:
		var jb := InputEventJoypadButton.new()
		jb.button_index = pads[a]
		InputMap.action_add_event(a, jb)
	for pair in [["left", JOY_AXIS_LEFT_X, -1.0], ["right", JOY_AXIS_LEFT_X, 1.0], ["up", JOY_AXIS_LEFT_Y, -1.0], ["down", JOY_AXIS_LEFT_Y, 1.0]]:
		var jm := InputEventJoypadMotion.new()
		jm.axis = pair[1]
		jm.axis_value = pair[2]
		InputMap.action_add_event(pair[0], jm)


# ---------------------------------------------------------------- helpers
static func layer_of(row: int) -> int:
	for i in range(LAYERS.size() - 1, -1, -1):
		if row >= int(LAYERS[i].top):
			return i
	return 0


static func money_str(v: float) -> String:
	var neg := v < 0.0
	v = absf(v)
	var s := ""
	if v < 10000.0:
		s = "$" + _commas(int(floor(v)))
	else:
		var units := ["", "K", "M", "B", "T", "Qa", "Qi", "Sx"]
		var i := 0
		while v >= 1000.0 and i < units.size() - 1:
			v /= 1000.0
			i += 1
		s = "$%s%s" % [("%.2f" % v) if v < 100.0 else ("%.1f" % v), units[i]]
	return ("-" if neg else "") + s


static func _commas(n: int) -> String:
	var s := str(n)
	var out := ""
	var c := 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		c += 1
		if c % 3 == 0 and i > 0:
			out = "," + out
	return out


static func time_str(sec: float) -> String:
	var s := int(sec)
	if s >= 3600:
		return "%dh %dm" % [s / 3600, (s % 3600) / 60]
	if s >= 60:
		return "%dm %ds" % [s / 60, s % 60]
	return "%ds" % s


func stat(k: String) -> float:
	return float(stats.get(k, 0.0))


func add_stat(k: String, v: float = 1.0) -> void:
	stats[k] = stat(k) + v


# ---------------------------------------------------------------- stats of the pod
func lv(k: String) -> int:
	return int(up.get(k, UPGRADES[k].start))


func up_cost(k: String) -> float:
	var u: Dictionary = UPGRADES[k]
	return round(float(u.base) * pow(float(u.mult), lv(k) - int(u.start)))


func up_maxed(k: String) -> bool:
	return lv(k) >= int(UPGRADES[k].max)


func buy_upgrade(k: String) -> bool:
	if up_maxed(k) or money < up_cost(k):
		return false
	money -= up_cost(k)
	var old_fuel := max_fuel()
	var old_hp := max_hp()
	up[k] = lv(k) + 1
	if k == "tank":
		fuel += max_fuel() - old_fuel
	if k == "hull":
		hp += max_hp() - old_hp
	add_stat("upgrades")
	return true


func bonus(b: String) -> float:
	var t := 0.0
	for a in artifacts:
		if ARTIFACTS[int(a)].b == b:
			t += float(ARTIFACTS[int(a)].v)
	for p in pets:
		if PETS[int(p)].b == b:
			t += float(PETS[int(p)].v) * int(pets[p])
	return t


# ---------------------------------------------------------------- pets
func pet_level(i: int) -> int:
	return int(pets.get(i, 0))


func pet_bonus_str(i: int, lvl: int) -> String:
	var p: Dictionary = PETS[i]
	var v: float = float(p.v) * lvl
	var d := str(p.desc)
	if d.contains("%d%%"):
		return d % int(round(v * 100.0))
	if d.contains("%d"):
		return d % int(round(v))
	return d % v


func buy_shop_pet(i: int) -> bool:
	if pets.has(i) or not PETS[i].has("price") or not spend(float(PETS[i].price)):
		return false
	give_pet(i)
	return true


func buy_hat(h: int) -> bool:
	if hats.has(h) or not spend(float(HATS[h].price)):
		return false
	hats.append(h)
	pet_hat = h
	return true


func pet_cost(i: int) -> float:
	return round(float(PETS[i].base) * pow(3.0, pet_level(i) - 1))


func upgrade_pet(i: int) -> bool:
	if pet_level(i) <= 0 or pet_level(i) >= PET_MAX or not spend(pet_cost(i)):
		return false
	pets[i] = pet_level(i) + 1
	add_stat("pet_upgrades")
	return true


## Gives a pet. Returns false if you already had it.
func give_pet(i: int) -> bool:
	if pets.has(i):
		return false
	pets[i] = 1
	if pet_active < 0:
		pet_active = i
	return true


func egg_pool() -> Array:
	var pool := []
	for i in EGG_PETS:
		if not pets.has(i):
			pool.append(i)
	return pool


func egg_price() -> float:
	var owned := EGG_PETS.size() - egg_pool().size()
	return round(2500.0 * pow(6.0, owned))


## Hatches a random egg pet you don't have yet. Returns its id, or -1.
func hatch_egg() -> int:
	var pool := egg_pool()
	if pool.is_empty():
		return -1
	var i: int = pool[randi() % pool.size()]
	give_pet(i)
	return i


func torpedo_dmg() -> float:
	return 3.0 * pow(1.55, lv("torpedo") - 1) * (1.0 + bonus("torpedo")) * (1.25 if perk(4) else 1.0)


# ---------------------------------------------------------------- mobile mode
var _mobile_dev := -1


func is_mobile_device() -> bool:
	if _mobile_dev < 0:
		_mobile_dev = 0
		if OS.has_feature("mobile"):
			_mobile_dev = 1
		elif OS.has_feature("web"):
			var v = JavaScriptBridge.eval("(navigator.maxTouchPoints > 0 && window.matchMedia && matchMedia('(pointer: coarse)').matches) ? 1 : 0", true)
			_mobile_dev = 1 if str(v) == "1" else 0
	return _mobile_dev == 1


## Mobile mode: bigger buttons and menus, zoomed-in camera. Auto turns on for phones and tablets.
func mobile() -> bool:
	var s := int(settings.get("mobile", 0))
	return s == 1 or (s == 0 and is_mobile_device())


func zoom() -> float:
	return 1.3 if mobile() else 1.0


func perk(i: int) -> bool:
	return shares >= int(PERKS[i].at)


func max_fuel() -> float:
	return 20.0 + 14.0 * (lv("tank") - 1)


func max_hp() -> float:
	return (30.0 + 24.0 * (lv("hull") - 1)) * (1.0 + bonus("hull"))


func cargo_cap() -> int:
	return 10 + 6 * (lv("cargo") - 1) + int(bonus("cargo"))


func cargo_count() -> int:
	var n := 0
	for k in cargo:
		n += int(cargo[k])
	return n


func cargo_value(mult: float = 1.0) -> float:
	var v := 0.0
	for k in cargo:
		v += ore_price(int(k)) * int(cargo[k])
	return round(v * mult)


func light_radius() -> float:
	return 3.0 + 1.3 * lv("lights") + bonus("light")


func scanner_radius() -> float:
	var r: float = [0.0, 6.0, 9.0, 13.0, 17.0, 22.0][lv("scanner")]
	if r > 0.0:
		r += bonus("scanner") * 4.0
	return r


func heat_resist() -> float:
	return lv("radiator") + bonus("heat")


func speed() -> float:
	return (70.0 + 10.0 * lv("engine")) * (1.0 + bonus("engine"))


func thrust() -> float:
	return (840.0 + 60.0 * lv("engine")) * (1.0 + bonus("engine"))


func max_rise() -> float:
	return (80.0 + 12.0 * lv("engine")) * (1.0 + bonus("engine"))


func fuel_mult() -> float:
	return 1.0 / (1.0 + bonus("fuel_eff"))


func can_dig(hard: int) -> bool:
	return hard <= lv("drill") + 1


func dig_time(hard: int) -> float:
	var t := 0.16 + 0.30 * hard / (1.0 + 0.45 * (lv("drill") - 1))
	t /= 1.0 + bonus("drill_speed")
	if perk(4):
		t /= 1.5
	return t


func share_mult() -> float:
	return (1.0 + 0.05 * shares) * (1.0 + TROPHY_BONUS * trophies.size()) * (1.0 + bonus("all"))


func sell_mult() -> float:
	return share_mult() * (1.0 + bonus("sell"))


func ore_price(id: int) -> float:
	return float(ORES[id].value) * float(market.get(id, 1.0)) * sell_mult()


# ---------------------------------------------------------------- money
func add_money(v: float, counts_as_earned: bool = true) -> void:
	money += v
	if counts_as_earned and v > 0.0:
		run_earned += v
		lifetime += v


func spend(v: float) -> bool:
	if money < v:
		return false
	money -= v
	return true


func sell_cargo(mult: float = 1.0) -> float:
	var v := cargo_value(mult)
	if v <= 0.0:
		return 0.0
	for k in cargo:
		add_stat("sold_" + str(k), int(cargo[k]))
	cargo.clear()
	add_money(v)
	add_stat("sold_total", v)
	return v


# ---------------------------------------------------------------- rigs
func rig_lvl_mult(l: int) -> float:
	return l * pow(2.0, l / 10)


func rig_all_mult() -> float:
	var m := share_mult() * (1.0 + bonus("rig") + 0.05 * miners_done.size())
	if perk(7):
		m *= 1.5
	return m


func rig_rate(r: Dictionary, with_boost: bool = true) -> float:
	var v := float(LAYERS[int(r.layer)].rig) * rig_lvl_mult(int(r.lvl)) * (1.0 + float(r.bonus)) * rig_all_mult()
	if with_boost and float(r.get("boost", 0.0)) > now():
		v *= 2.0
	return v


func rig_rate_total(with_boost: bool = true) -> float:
	var t := 0.0
	for r in rigs:
		t += rig_rate(r, with_boost)
	return t


func rig_up_cost(r: Dictionary) -> float:
	return round(float(LAYERS[int(r.layer)].rig) * 60.0 * pow(1.18, int(r.lvl) - 1))


func rig_max_lvl() -> int:
	return 50


func upgrade_rig(i: int) -> bool:
	var r: Dictionary = rigs[i]
	if int(r.lvl) >= rig_max_lvl() or not spend(rig_up_cost(r)):
		return false
	r.lvl = int(r.lvl) + 1
	add_stat("rig_upgrades")
	return true


func rig_kit_price() -> float:
	return round(150.0 * pow(3.5, rigs.size() + rig_kits))


func max_rigs() -> int:
	return MAX_RIGS


func offline_eff() -> float:
	return minf(1.0, 0.5 + 0.1 * lv("nightshift") + bonus("offline_eff"))


func offline_cap_hours() -> float:
	return 2.0 + lv("overtime") + bonus("offline_cap") + (12.0 if perk(5) else 0.0)


## Money earned for being away `sec` seconds.
func offline_amount(sec: float) -> float:
	var t := minf(sec, offline_cap_hours() * 3600.0)
	return rig_rate_total(false) * t * offline_eff()


# ---------------------------------------------------------------- per-frame
func _process(delta: float) -> void:
	if not loaded:
		return
	var t := now()
	if _last_tick > 0.0 and t - _last_tick > 20.0 and not test_mode:
		# the game was suspended (phone locked, tab hidden, laptop asleep): pay offline earnings
		var away := t - _last_tick
		var amt := offline_amount(away)
		if amt > 0.0:
			add_money(amt)
			add_stat("offline_total", amt)
			if ui:
				ui.popup("Welcome back!", ["You were away for %s." % time_str(away), "Your rigs earned %s." % money_str(amt)], Color("8ef04a"))
		if away >= 8 * 3600:
			unlock("away8")
	_last_tick = t
	if mode != "play":
		return
	playtime += delta
	# rig income
	var inc := rig_rate_total() * delta
	if inc > 0.0:
		add_money(inc)
		add_stat("rig_total", inc)
	_market_tick(delta)
	_autosave_t += delta
	if _autosave_t > 20.0:
		_autosave_t = 0.0
		save_game()
	_ach_t += delta
	if _ach_t > 1.0:
		_ach_t = 0.0
		check_achievements()


func _market_tick(delta: float) -> void:
	market_t += delta
	if market_t >= 15.0:
		market_t = 0.0
		for id in market:
			if int(id) == surge_ore and now() < surge_until:
				continue
			var m: float = market[id]
			m += randf_range(-0.07, 0.07) + (1.0 - m) * 0.15
			market[id] = clampf(m, 0.75, 1.3)
	if surge_ore != -1 and now() >= surge_until:
		market[surge_ore] = 1.0
		surge_ore = -1
	next_surge -= delta
	if next_surge <= 0.0:
		next_surge = randf_range(200.0, 360.0)
		var pool := []
		for id in ORE_ORDER:
			var l := _ore_layer(id)
			if l <= deepest + 1:
				pool.append(id)
		if pool.size() > 0:
			surge_ore = pool[randi() % pool.size()]
			surge_until = now() + 150.0
			market[surge_ore] = 2.0
			if ui:
				ui.toast("ORE RUSH! %s sells for DOUBLE for 2:30!" % ORES[surge_ore].name, Color("ffd23f"))
				Sfx.play("ach")


func _ore_layer(id: int) -> int:
	for l in LAYER_ORES.size():
		for p in LAYER_ORES[l]:
			if int(p[0]) == id:
				return l
	return 0 if id == 13 else 3


# ---------------------------------------------------------------- achievements
func has_ach(id: String) -> bool:
	return achievements.has(id)


func unlock(id: String) -> void:
	if achievements.has(id):
		return
	achievements.append(id)
	var name := id
	for a in ACH:
		if a[0] == id:
			name = a[1]
	var reward := maxf(250.0, rig_rate_total(false) * 60.0)
	reward = minf(reward, maxf(250.0, run_earned * 0.05 + 250.0))
	add_money(reward, false)
	var extra := ""
	for i in PAINTS.size():
		if PAINTS[i].ach == id:
			extra = "  New paint: %s!" % PAINTS[i].name
	if ui:
		ui.toast("ACHIEVEMENT: %s  (+%s)%s" % [name, money_str(reward), extra], Color("ffe14d"))
	Sfx.play("ach")


func check_achievements() -> void:
	if cargo_count() > 0 or stat("sold_total") > 0:
		unlock("first_ore")
	if run_earned >= 1000:
		unlock("sell_1k")
	if run_earned >= 1e6:
		unlock("earn_1m")
	if run_earned >= 1e9:
		unlock("earn_1b")
	for i in range(1, 8):
		if deepest >= i:
			unlock("layer%d" % i)
	if rigs.size() >= 1:
		unlock("rig1")
	if rigs.size() >= 6:
		unlock("rig6")
	if rigs.size() >= 12:
		unlock("rig12")
	var rr := rig_rate_total(false)
	if rr >= 100:
		unlock("rate100")
	if rr >= 10000:
		unlock("rate10k")
	if miners_done.size() >= 1:
		unlock("miner1")
	if miners_done.size() >= 8:
		unlock("miner8")
	if artifacts.size() >= 1:
		unlock("art1")
	if artifacts.size() >= 12:
		unlock("art12")
	if outposts_done.size() >= 1:
		unlock("outpost1")
	if outposts_done.size() >= 4:
		unlock("outpost4")
	if stat("chests") >= 25:
		unlock("chest25")
	if stat("critters") >= 50:
		unlock("critter50")
	if prestiges >= 1:
		unlock("prestige1")
	if shares >= 25:
		unlock("shares25")
	if streak >= 7:
		unlock("daily7")
	if lv("drill") >= 10:
		unlock("maxdrill")
	if bosses_done.size() >= 1:
		unlock("boss1")
	if bosses_done.size() >= 4:
		unlock("boss4")
	if bosses_done.size() >= BOSSES.size():
		unlock("boss8")
	if trophies.has(7):
		unlock("titan")
	if pets.size() >= 8:
		unlock("pet8")
	if hats.size() >= 1:
		unlock("hat1")
	if pets.size() >= 1:
		unlock("pet1")
	if pets.size() >= PETS.size():
		unlock("pet16")
	for p in pets:
		if int(pets[p]) >= PET_MAX:
			unlock("petmax")


func paint_owned(i: int) -> bool:
	var a: String = PAINTS[i].ach
	return a == "" or achievements.has(a)


# ---------------------------------------------------------------- new company / prestige
func reset_run() -> void:
	money = 0.0
	run_earned = 0.0
	up = {}
	for k in UPGRADES:
		up[k] = int(UPGRADES[k].start)
	items = {"dynamite": 2, "repair": 1, "fuelcan": 1, "beacon": 0, "pulse": 0}
	rig_kits = 1
	rigs = []
	cargo = {}
	miners_done = []
	bosses_done = []
	if not perk(3):
		outposts_done = []
	deepest = 0
	playtime = 0.0
	seed_num = randi() % 1000000000
	if perk(0):
		money = 1500.0
	if perk(1):
		up["drill"] = 2
		rig_kits += 2
	if perk(6):
		up["drill"] = 5
		up["tank"] = 5
		up["hull"] = 5
		up["radiator"] = 2
	fuel = max_fuel()
	hp = max_hp()


func new_game() -> void:
	shares = 0
	prestiges = 0
	lifetime = 0.0
	artifacts = []
	achievements = []
	paint = 0
	stats = {}
	last_daily = ""
	streak = 0
	heart_touches = 0
	outposts_done = []
	pets = {}
	pet_active = -1
	hats = []
	pet_hat = -1
	trophies = []
	reset_run()
	loaded = true
	_last_tick = now()


func shares_for_run() -> int:
	return int(floor(sqrt(run_earned / 100000.0)))


func prestige() -> int:
	var n := shares_for_run()
	if n < 1:
		return 0
	shares += n
	prestiges += 1
	add_stat("shares_earned", n)
	reset_run()
	return n


# ---------------------------------------------------------------- daily bonus
func check_daily() -> Dictionary:
	var today := Time.get_date_string_from_system()
	if last_daily == today:
		return {}
	var yesterday := Time.get_date_string_from_unix_time(int(now()) - 86400)
	streak = streak + 1 if last_daily == yesterday else 1
	last_daily = today
	var day := mini(streak, 7)
	var cash := maxf(300.0, rig_rate_total(false) * 300.0) * day
	add_money(cash, false)
	var gifts := {"dynamite": 1 + day / 3, "fuelcan": 1}
	if day >= 3:
		gifts["repair"] = 1
	if day >= 5:
		gifts["beacon"] = 1
	for k in gifts:
		items[k] = int(items.get(k, 0)) + int(gifts[k])
	if day >= 7:
		rig_kits += 1
		gifts["rig kit"] = 1
	return {"day": streak, "cash": cash, "gifts": gifts}


# ---------------------------------------------------------------- saving
func has_save() -> bool:
	return FileAccess.file_exists(save_path()) or FileAccess.file_exists(backup_path())


func to_dict() -> Dictionary:
	var c := {}
	for k in cargo:
		c[str(k)] = int(cargo[k])
	var d := {
		"version": VERSION, "saved_at": now(),
		"shares": shares, "prestiges": prestiges, "lifetime": lifetime, "artifacts": artifacts,
		"achievements": achievements, "paint": paint, "stats": stats, "last_daily": last_daily,
		"streak": streak, "heart_touches": heart_touches,
		"money": money, "run_earned": run_earned, "up": up, "items": items, "rig_kits": rig_kits,
		"rigs": rigs, "fuel": fuel, "hp": hp, "cargo": c, "seed": seed_num, "outposts": outposts_done,
		"miners": miners_done, "deepest": deepest, "playtime": playtime,
		"pets": _pets_out(), "pet_active": pet_active, "bosses": bosses_done,
		"hats": hats, "pet_hat": pet_hat, "trophies": trophies,
	}
	if world:
		d["world"] = world.save_data()
	if play:
		d["pod"] = [play.pos.x, play.pos.y]
	return d


func _pets_out() -> Dictionary:
	var o := {}
	for k in pets:
		o[str(k)] = int(pets[k])
	return o


func save_game() -> bool:
	if not loaded:
		return false
	var txt := JSON.stringify(to_dict())
	# keep the previous good save as a backup first
	if FileAccess.file_exists(save_path()):
		var old := FileAccess.get_file_as_string(save_path())
		if old.length() > 0 and JSON.parse_string(old) != null:
			var b := FileAccess.open(backup_path(), FileAccess.WRITE)
			if b:
				b.store_string(old)
				b.close()
	var f := FileAccess.open(save_path(), FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(txt)
	f.close()
	return true


func read_save() -> Dictionary:
	for p in [save_path(), backup_path()]:
		if FileAccess.file_exists(p):
			var d = JSON.parse_string(FileAccess.get_file_as_string(p))
			if typeof(d) == TYPE_DICTIONARY and d.has("money"):
				return d
	return {}


## Loads the save into memory. Returns seconds since it was saved (for offline earnings), or -1.
func load_game() -> float:
	var d := read_save()
	if d.is_empty():
		return -1.0
	shares = int(d.get("shares", 0))
	prestiges = int(d.get("prestiges", 0))
	lifetime = float(d.get("lifetime", 0))
	artifacts = []
	for a in d.get("artifacts", []):
		artifacts.append(int(a))
	achievements = Array(d.get("achievements", []))
	paint = int(d.get("paint", 0))
	stats = d.get("stats", {})
	last_daily = str(d.get("last_daily", ""))
	streak = int(d.get("streak", 0))
	heart_touches = int(d.get("heart_touches", 0))
	money = float(d.get("money", 0))
	run_earned = float(d.get("run_earned", 0))
	up = {}
	for k in UPGRADES:
		up[k] = int(d.get("up", {}).get(k, UPGRADES[k].start))
	items = {}
	for k in ITEM_ORDER:
		items[k] = int(d.get("items", {}).get(k, 0))
	rig_kits = int(d.get("rig_kits", 0))
	rigs = []
	for r in d.get("rigs", []):
		rigs.append({"x": int(r.x), "y": int(r.y), "layer": int(r.layer), "lvl": int(r.lvl), "bonus": float(r.bonus), "boost": float(r.get("boost", 0.0))})
	cargo = {}
	for k in d.get("cargo", {}):
		cargo[int(k)] = int(d.cargo[k])
	seed_num = int(d.get("seed", 1))
	outposts_done = []
	for o in d.get("outposts", []):
		outposts_done.append(int(o))
	miners_done = []
	for m in d.get("miners", []):
		miners_done.append(int(m))
	deepest = int(d.get("deepest", 0))
	playtime = float(d.get("playtime", 0))
	pets = {}
	var pd = d.get("pets", {})
	if typeof(pd) == TYPE_DICTIONARY:
		for k in pd:
			if str(k).is_valid_int() and int(k) >= 0 and int(k) < PETS.size():
				pets[int(k)] = clampi(int(pd[k]), 1, PET_MAX)
	pet_active = int(d.get("pet_active", -1))
	if not pets.has(pet_active):
		pet_active = -1 if pets.is_empty() else int(pets.keys()[0])
	bosses_done = []
	for b in d.get("bosses", []):
		bosses_done.append(int(b))
	hats = []
	for h in d.get("hats", []):
		if int(h) >= 0 and int(h) < HATS.size():
			hats.append(int(h))
	pet_hat = int(d.get("pet_hat", -1))
	if not hats.has(pet_hat):
		pet_hat = -1
	trophies = []
	for b in d.get("trophies", bosses_done):
		if not trophies.has(int(b)):
			trophies.append(int(b))
	fuel = clampf(float(d.get("fuel", max_fuel())), 0.0, max_fuel())
	hp = clampf(float(d.get("hp", max_hp())), 1.0, max_hp())
	loaded = true
	_last_tick = now()
	main.loaded_world = d.get("world", {})
	main.loaded_pod = d.get("pod", [])
	return maxf(0.0, now() - float(d.get("saved_at", now())))


func load_settings() -> void:
	if FileAccess.file_exists(SETTINGS_PATH) and not test_mode:
		var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
		if typeof(d) == TYPE_DICTIONARY:
			for k in d:
				settings[k] = d[k]
	apply_settings()


func save_settings() -> void:
	if test_mode:
		return
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings))
		f.close()


func apply_settings() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, float(settings.master))))
	Sfx.set_volumes(float(settings.music), float(settings.sfx))
	if not OS.has_feature("web") and DisplayServer.get_name() != "headless":
		var fs: bool = settings.fullscreen
		var cur := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		if fs != cur:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fs else DisplayServer.WINDOW_MODE_WINDOWED)


## Deletes only the TEST_ONLY save. Real saves are never deleted by code.
func delete_test_save() -> void:
	if not test_mode:
		return
	for p in [TEST_SAVE, TEST_BACKUP]:
		if FileAccess.file_exists(p):
			DirAccess.remove_absolute(p)
