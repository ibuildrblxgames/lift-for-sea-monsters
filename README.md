# Lift For Sea Monsters (Roblox)

## Tidebound development build

The game in [place/LiftForSeaMonsters.rbxl](place/LiftForSeaMonsters.rbxl) now includes Bait Run and Fusion Lab. [Implementation notes and playtest checklist](kits/Tidebound/README.md) cover controls, saved data, art, audio, build commands and feature switches. The active Lua sources and indexes below correspond to this place. The original export is preserved in the parent commit.

Every script and the whole instance tree of the Roblox experience **Lift For Sea Monsters**,
exported from Roblox Studio on 2026-12-17, plus a guide to finding your way around it.

| | |
|---|---|
| Experience (universe) id | `10785672295` |
| Start place id | `90117010101599` |
| Owner | group **Bold Pixel Studios** (`469759771`) |
| Language | Luau (Roblox) |

The game: players do pull-ups at a gym bar to gain **Strength**, then **slam** a lifting bar on
their pier to dive into the ocean. Strength decides how deep the dive goes (2 m per Strength).
Each dive lands in one of 22 ocean zones and catches a sea creature. Creatures go into an
aquarium on the player's pier and earn cash every second. Cash buys better gym bars, bait,
Cosmic ranks and more. Robux buys 100x Luck Slams, cash packs, passes and the Royal Feast bait.

---

## What is in this repo

```
src/                  every script, laid out exactly like Studio's Explorer
  ReplicatedStorage/  shared modules (data tables, math, visuals used by client and server)
  ServerScriptService/  the server: game loop, saving, shops, world builders, tests
  StarterPlayer/StarterPlayerScripts/  the client: HUD, dive and reveal shows, shops, tank UI
  ServerStorage/      BACKUPS ONLY - old copies kept before each big change (not run by the game)
TREE.txt              the full instance tree of the place (all 60k objects, scripts marked)
scripts.json          index of every script: Studio path, class, file, line count
place/LiftForSeaMonsters.rbxl   the complete place file (open it in Roblox Studio)
kits/Frontier-Gym/    the art/balance kit used for gym bars 16-20 (models, icons, CSVs)
tools/rbxl_export.py  the script that produced src/, TREE.txt and scripts.json from the .rbxl
```

File naming (Rojo style):
* `Name.server.luau` = `Script` (runs on the server)
* `Name.client.luau` = `LocalScript` (runs on each player)
* `Name.luau` = `ModuleScript`
* A script that has children is a folder with `init.*.luau` inside, next to its children.
  Example: `src/ServerScriptService/Ocean/PierBuilder/init.luau` is `PierBuilder`, and
  `PierBuilder/GlassAquarium.luau` is its child module.

**Only edit the live code** (`ReplicatedStorage`, `ServerScriptService`, `StarterPlayer`).
`ServerStorage/*Backup*`, `*Verify*` and `*Staging*` folders are frozen copies (about 56 MB of
the 63 MB); search them only when you need to see how something used to work.

Most of the world (hub, piers, decorations) is **built by scripts at runtime**
(`HubBuilder`, `PierBuilder`), so `Workspace` is nearly empty in the place file.
Prebuilt models live in `ReplicatedStorage.OceanAssets` (see TREE.txt).

---

## Start here

| If you want to... | Read |
|---|---|
| See how the server starts | `src/ServerScriptService/Ocean/Bootstrap.server.luau` |
| Understand the whole game loop | `src/ServerScriptService/Ocean/LiftService.luau` (top comment explains every phase) |
| Understand a player's saved data | `src/ServerScriptService/Ocean/Profile.luau` and `Store.luau` |
| See all tuning numbers | `src/ReplicatedStorage/Ocean/Config.luau`, `Catalog.luau`, `Strength.luau` |
| See the client entry point | `src/StarterPlayer/StarterPlayerScripts/Ocean/Controller.client.luau` |
| See the on-screen UI | `src/StarterPlayer/StarterPlayerScripts/Ocean/HUD.luau` |
| See client/server messages | `src/ReplicatedStorage/Ocean/Remotes.luau` |

Every big module starts with a long comment block explaining what it does and its API.
Read those first.

---

## Architecture

### Server (`ServerScriptService`)

| Script | Job |
|---|---|
| `Ocean/Bootstrap` | Starts everything in order: requires the modules, builds the world, registers the one `ProcessReceipt`, binds the shutdown save, runs self-tests in Studio. |
| `Ocean/LiftService` | **The authoritative game loop.** One lift per player: Idle → Charging → Pending → Decision → Idle. Rolls catches, pays income, handles every remote, the gym, shops, receipts (Robux), snapshots sent to the client, the $/s sign over each aquarium. |
| `Ocean/Profile` | Pure functions over a player's profile table: create, restore, migrate, snapshot, income, catches, gym, bait, Cosmic ranks, reconcile. |
| `Ocean/Store` | DataStore layer (`OceanProfiles_v1`, key `u_<UserId>`): session lock, autosave every 60 s, atomic writes for purchases, version backups, lost-acknowledgement reconcile. |
| `Ocean/GymServer`, `Ocean/GymSession` | Pull-up training: reps, XP, levels, bar purchases (`GymAction` remote). |
| `Ocean/BaitService`, `BaitCatalog`, `MarketRoute`, `RoyalFeast` | The Bait Shop (permanent baits, the Royal Feast pass = x2 luck). |
| `Ocean/LuckyShopServer`, `LuckyProducts` | Robux shop: 100x Luck Slams and Cosmic Pearls (developer products). |
| `Ocean/PierBuilder` (+ `GlassAquarium`) | Builds each player's pier/plot: slam bar, gym rig (bar models `OceanAssets.Pull.pull_NN`), aquarium. |
| `Ocean/HubBuilder` | Builds the shared hub island (plaza, stalls, beach, props). |
| `Ocean/Tests` (+ `Phase*`) | 150 self-tests; run automatically in Studio on start. |
| `Leaderboards` | Two boards by the hub's east flag: TOP EARNERS ($/s) and DEEPEST DIVES. OrderedDataStores `LB_IncomePerSec_v1`, `LB_DeepestDive_v1`; one-time backfill of every saved player (`LB_Meta_v1`). |
| `GroupReward` | 15 s after joining: pop-up; joining group 469759771 grants one free 100x slam (once per account). |
| `UpdateAnnouncement` | "New Update" banner shown once per player per update (`UpdateAnnouncements_v1`). |

### Shared (`ReplicatedStorage`)

| Module | Job |
|---|---|
| `Ocean/Config` | Tuning: zones (`tuning.zones`, 22 rows), meter timings, prices, product/pass ids. |
| `Ocean/Catalog`, `MonsterCatalog` | Creatures (72 species, 6 per zone in the first 12 zones, more in the new biomes), levels. |
| `Ocean/Strength` | Gym bars 1-20 (`Strength.bars`), depth table, reach = 2 x Strength. |
| `Ocean/CatchMath`, `LuckyOdds`, `DepthPools`, `Income` | Odds, rarities, luck, sizes/mutations, earnings rolls. |
| `Ocean/Cash`, `BigCash` | Cash is stored as **digit strings** (it can reach ~120 digits); never use Lua numbers for money. `Cash.short` formats it. |
| `Ocean/Remotes` | Creates and finds every RemoteEvent/RemoteFunction (`ReplicatedStorage.Ocean.Net`). |
| `Ocean/AssetIds` | Image/mesh ids. |
| `OceanDive` | The underwater dive view (22 zones with colours, `Dive.Play`). |
| `OceanReveal` | The catch reveal show (stage, dressing, cues, odds caption). |
| `FishFactory`, `CreatureMotion`, `CreatureSizing`, `CubeFactory`, `BaitModel`, `BaitCage`, `FirstBite`, `TidefitFX` | Building and animating creatures, bait and effects. |
| `OceanAssets` (models) | Prebuilt models, e.g. `Pull/pull_01..pull_20` gym bars. |

### Client (`StarterPlayer/StarterPlayerScripts`)

| Script | Job |
|---|---|
| `Ocean/Controller` | Client entry point. Receives Snapshots, drives the lift/dive/reveal flow (`runShow`), wires every UI module. |
| `Ocean/HUD` | All main on-screen UI (stats, LIFT/AUTO, slam meter, luck pill, ribbon, odds, panels). |
| `Ocean/DepthGauge` | Depth meter on the right edge, only while the dive is moving (surface → The Worldheart at 10M m). |
| `Ocean/DiveShow`, `DockShow`, `TrainShow`, `ReelUp`, `CarryView`, `CameraRig` | The 3D shows: dive, dock/slam, gym reps, reeling up, carrying the catch. |
| `Ocean/TankPanel`, `TankLife`, `TankSwim`, `TankBubbles` | The aquarium UI and fish in the tank. |
| `Ocean/LuckyShop`, `BaitShop`, `RecordsUI`, `Pads`, `MyLot`, `MiniBuddy`, `EquipView`, `SpeciesView` | Shops, records/index, plot pads, pets. |
| `BaitMarket` | The bait shop screen (shows the green "x2 LUCK" tag on Royal Feast). |
| `OceanGymUI` | Gym panel (buy/equip bars). |
| `OceanGuide` | New-player guide arrows. |
| `OceanMirror`, `OceanMusic`, `OceanTankBubbles` | Misc. client effects. |
| `GroupReward`, `UpdateAnnouncement` | Client halves of the server scripts with the same names. |

### How a lift works (short)

1. Client presses LIFT → `Begin`; server moves the session to **Charging**.
2. Release → server decides Perfect from the hold time, rolls depth (2 x Strength, or a chosen
   earlier zone), luck, species, rarity, size, mutation, earnings ticket. **All rolls are server-side.**
3. Client plays the shows (dock slam → `OceanDive` dive → reveal) from the result.
4. Player docks the creature in the aquarium, releases it for cash, or swaps.
5. Every state change ends with a **Snapshot** to the client (`Net.Snapshot`), which redraws the HUD.

### Saving

* One document per player in DataStore `OceanProfiles_v1`, key `u_<UserId>`:
  `{ version, rev, lock, savedAt, data, backup, backups }`. `data` is the profile.
* Schema version 6. Migrations live in `Profile.migrations`.
* A server owns a profile while `lock.job` is its JobId (refreshed every write; stale after 180 s).
  **Never write a save while its player is online**: the live server overwrites it, except for the
  LuckyShop bucket and cash receipts, which `Profile.reconcile` folds in.
* Purchases go through `Store.atomic` (isolated draft, committed only after the DataStore confirms).

### Studio testing

* `ReplicatedStorage.Ocean.Net.Preview` exists **only in Studio**: verbs `strength`, `station`,
  `coins`, `fill`, `pass`, `charges`, `landed`, `aurora`, `species`, ... (see `LiftService` `onPreview`).
* Set attribute `StudioMaxStats = true` on `ReplicatedStorage.Ocean` to start playtests maxed.
* With "Studio access to API services" ON, Studio playtests use the **real** saves. Keep it off
  unless you mean to.
* The Leaderboards script never writes to the real boards from Studio.

---

## Recent changes (December 2026)

* **10 new biomes** (zones 13-22, Lanternwake → The Worldheart at 10,000,000 m) with new fish and bait.
* **Frontier gym bars 16-20** (Lantern Orchard, Thunder Hive, Jade Carousel, Aurora Clockwork,
  Worldheart Bloom) from `kits/Frontier-Gym`, upgraded with neon rings, glow, sparkles and thicker pillars.
* **Depth meter** during dives (`Ocean/DepthGauge`).
* **Leaderboards** (TOP EARNERS, DEEPEST DIVES) with avatars, all-time, every player ever.
* Green **$/s sign** over every owned aquarium; aquarium glass glow toned down.
* **Group reward** pop-up (free 100x slam) and **"New Update - 10 NEW BIOMES"** banner.
* **Royal Feast** "x2 LUCK" tag in the bait shop.
* Phone fix: the dive view fills the whole screen (`OceanDive` ScreenInsets = None).

## Live operations

* Publish from Studio, then restart servers with Open Cloud
  `POST /cloud/v2/universes/10785672295:restartServers` (players are moved to new servers, not kicked).
* Game passes / products / ids: `ReplicatedStorage/Ocean/Config.luau`.

## Regenerating this export

Download a copy of the place from Studio (File → Download a Copy, `.rbxl`), then:

```
pip install lz4 zstandard
python3 tools/rbxl_export.py LiftForSeaMonsters.rbxl out/
```
