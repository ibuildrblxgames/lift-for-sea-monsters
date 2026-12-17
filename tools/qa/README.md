# Ocean offline regression tests

Run from the repository root with Node 20 or newer. These checks never contact Roblox, load real profiles or grant purchases.

```sh
npm install --no-save --package-lock=false luau-web@1.5.1
node tools/qa/Ocean.mjs
node tools/qa/Ocean.mjs --expansion
```

The runner compiles every active-tree Luau file in ReplicatedStorage, ServerScriptService and StarterPlayer. It leaves ServerStorage backup copies alone. The live game modules are loaded directly from the source tree. No test patches are applied to them.

The normal run executes the existing Ocean tests, the Tidebound profile checks and the additional Rounds suite when present. Each run exits with an error if compilation or a test fails.

- The original tests exercise the game's economy, route selection, receipts, migrations, session locks and gym behavior against the game's own in-memory backends.
- Tidebound.spec checks all 198 species, six rarities, five evolution levels, exact BigCash payouts and duplicate UID handling. It checks restore, earnings, featured fish, pinning, snapshots and paid provenance at each of the 22 depths for all four upgrades. Both eight- and eleven-slot tanks are exercised.
- The expansion flag simulates the optional extra three species per original zone. The ten post-Cosmic zones are always available.

## Additional commands

| Command after `node tools/qa/Ocean.mjs` | Purpose |
| --- | --- |
| `--baseline` | Run only the original Ocean tests |
| `--source ../original/src --baseline` | Compare with a separate unmodified checkout |
| `--suite tools/qa/Tidebound.spec.luau --only` | Compile the active sources and run one supplied suite |
| `--suite path/to/suite.luau` | Run the original Ocean tests plus this suite. Repeat the flag to include more suites. |

## Scope

The test runtime supplies a Luau module tree, a JSON serializer for the plain-data formats used here, deterministic random numbers, synchronous coroutine dispatch and minimal typed stand-ins. It uses the original Store test backend. The Lua runtime cannot reproduce Roblox's rendering, mobile interaction, server timing, multiplayer replication, cloud saves, policy checks or purchases. Confirm those separately in an unpublished Studio test copy with production data access disabled.
