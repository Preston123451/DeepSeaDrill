# Deep Sea Drill Co.

An open-world idle digging game. Dive under the ocean, drill through 8 layers
(Seabed Sands -> Clay Shelf -> Crystal Caverns -> Fossil Deep -> Magma Belt ->
Lost City -> The Void -> World Core), and build rigs that earn money even while
the game is closed.

**Play in your browser (phones too):** https://preston123451.github.io/DeepSeaDrill/

**Download:** [latest release](https://github.com/Preston123451/DeepSeaDrill/releases/latest) for Windows, Linux and Mac.

## Features
- A huge world (200 x 624 tiles) that is different every time you start a company
- Sunken ships, kelp caves, crystal geodes, dinosaur skeletons, a lava shrine,
  a lost city with a temple, floating islands in the Void, and the heart of the world
- 12 artifacts with permanent bonuses, 8 stranded miners to rescue, 4 outposts to restore
- Rigs earn money offline (with upgrades for how long and how much)
- Upgrades, items, critters, heat, lava, gas pockets, ore rushes, daily bonuses
- 8 boss fights in hidden lairs (one per layer), with torpedoes you can upgrade; boss trophies
- 16 pets (eggs, Pet Shop, bosses) that follow you, zap critters, give bonuses, level up and wear hats
- Sell the company for shares (prestige), board perks, 41 achievements, 17 paint jobs
- Keyboard, mouse, controller and touch controls; Mobile mode (big buttons/menus, zoomed camera)
- Auto-updates on Windows/Linux

Everything (art, sound and music) is generated in code. Made with Godot 4.7.

## Development
- Run tests: `godot --headless --path . -- --autotest`
- Screenshots (headless Chrome): `sh tools/shots.sh`
- Publish the web version: `sh tools/deploy_pages.sh`
- Make a release: `sh tools/release.sh v1.0.0`
