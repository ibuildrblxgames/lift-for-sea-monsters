# Bait Run and Fusion Lab

This branch includes the integrated place at `place/LiftForSeaMonsters.rbxl`, live scripts in `src`, updated Explorer indexes, source art and WAVs. The file contains the full game. It has the original save and purchase services. Keep Studio API access disabled for ordinary local testing. For a full, repeatable visual test use the separate **LiftForSeaMonsters-Playtest.rbxl** local file with the gold no-saves label. Never publish the playtest variant.

## Player experience

- The first tutorial catch, automatic lifts, 100× slams and Royal Feast are excluded. Every fifth ordinary manual catch, including a permanent cash bait catch, can offer a Bait Run. The original catch is already committed. Skipping and missing preserve its normal reveal and dock or release decision.
- The invitation lasts seven seconds on screen. The player can use the lane buttons, tap the lane itself, use 1–3, A/D, arrows or the D-pad. Clear three of four waves and reel in the green interval using the button, Space or controller A. The award is exactly 30 seconds at that copy's base rate, including its own traits and the applicable Cosmic rank. No multiplier from the Rich pass applies to this one-time award.
- The physical Fusion Lab is between Snacks and Surf Shop in the plaza. Approach the console at roughly (−48, 2.55, 60.15) and press F, controller X or the touch prompt. Select three distinct unpinned, unfeatured specimens with the same species, rarity and evolution. The highest base earner keeps its UID and traits. An exact tie keeps the first selection. Both other specimens are permanently consumed after confirmation.
- The resulting Shiny, Radiant, Ascended and Divine specimens earn 2×, 4×, 8× and 16× the survivor's original rate. A three-to-one fusion can lower the total rate of a previously full tank. Check the individual and combined rates in the preview. The original Rich pass doubles the tank total once.
- The eight-slot free tank reaches 80 Normal equivalents with two copies of each pre-Divine rank. Carry a matching 81st fish to the station and fuse it with two matching tank fish. This does not add a slot. Pinned or featured fish remain protected. If the carried fish wins, it takes the lower of the two vacated slots. The 11-slot pass remains unchanged.

## Integration

| Source | Responsibility |
| --- | --- |
| ServerScriptService/Ocean/LiftService | Accepted catches, automatic decision deadline, station lifecycle, original Store and snapshot hooks |
| ServerScriptService/Ocean/TideboundRules | Server clock, lane validation, frozen rewards, quote snapshots, exact three-UID verification, bounded receipts |
| ServerScriptService/Ocean/TideboundRuntime and TideboundService | One Action RemoteFunction, input budget, access checks, fast non-economic actions, Store.atomic on wins and confirmations |
| ServerScriptService/Ocean/Profile and ReplicatedStorage/Ocean/Cash | Rank-aware payouts, migration-free restore, carried specimen placement, paid provenance and lost-ack recovery |
| ServerScriptService/Ocean/FusionStation and ReplicatedStorage/Tidebound/Shared/Art | Station housing, prompt, glints, halo, feathers, crown and orbiting stars |
| ReplicatedStorage/Tidebound/Client | Modal routing, three-dimensional hazard and fish previews, timing, confirmation, animation, sound pool |
| StarterPlayer/StarterPlayerScripts/Ocean | Existing controller timeline, FishFactory and BaitModel adapters, tank cards, display effects, carry hints and cancellation |
| ServerScriptService/Ocean/PierBuilder | Public evolution and specimen identity on each display |

The game retains its existing Store and schema. Missing evolution means Normal. Quotes are session-local and are dropped when a save is restored because the game remaps tank UIDs. Bait Run tokens derive from a separate monotonic counter. Repeated confirmations return a receipt. Slot identities and fish decisions are guarded while an uncertain write reconciles. Animation arrival times are visual predictions. The server evaluates inputs using its own clock. A player can automate visible inputs, so the optional reward is capped and independent of odds.

## Art, sound and settings

The new visuals are native geometry and programmatic animation. The station reference in Art is for inspection. It must not be inserted alongside the runtime copy. The rendered PNG is a design reference. The key art has no runtime dependencies and no existing icon or thumbnail was replaced.

Existing game cues are used for action sounds until approved Roblox audio asset IDs are supplied in `src/ReplicatedStorage/Tidebound/Shared/AudioIds.luau`. The matching original clips, timings and synthesis source are in Sound. Ambient audio is optional. No external publishing or asset account operation is part of this commit.

To disable either feature, set the boolean attribute `BaitRunEnabled` or `FusionLabEnabled` to false on **ReplicatedStorage.Ocean**. Missing attributes default to enabled. Keep the new profile and income code running to preserve earned evolutions. Rolling a live economy back to older scripts that discard rank data is unsafe.

## Verification

1. Run the commands in `tools/qa/README.md`. The normal suite compiles all 158 active scripts and exercises 150 original game tests, 14,594 profile checks and the server-side Rounds suite. Repeat with the expansion flag.
2. Build a development copy with `python tools/build_place.py --out build/LiftForSeaMonsters-Tidebound.rbxl`. With Python 3.10+ install lz4 and zstandard if needed. The rebuild leaves the source place in place. Use `--metadata-dir build/index` to regenerate indexes. Lune users can run `lune run tools/verify_place.luau place/LiftForSeaMonsters.rbxl build/LiftForSeaMonsters-Tidebound.rbxl src`.
3. In Studio Play, check one ordinary catch, skip, hit and miss, early/late reels, no duplicate reveal and no changed charge count. Verify the normal and carried fusion paths, two clients, mobile rotate, reduced motion, station range, respawn, stale quote and income after rejoin. Test saves only against a separate development environment.
4. The offline tests and binary verification do not prove rendering, live network latency, controller navigation or production persistence. The Studio playtest remains a separate release check.
