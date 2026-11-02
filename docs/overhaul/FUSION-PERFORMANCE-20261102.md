# Fusion matching optimization — 2 November 2026

Baseline: `59a5bdc`. Four runtime Lua files change. The all-pairs policy, 176
observation capacity, 20 Hz cockpit scheduling, source-age limits, ambiguity
thresholds, identity vetoes, stale-donor confirmation and warning/weapon authority
are retained. This pass removes repeated calculations rather than dropping tracks
or reducing update frequency.

## Changes

`Tactical_Association_Geometry.prepare` calculates observation class, age/currentness,
cooperative participant identity and position validity once per association pass.
Pair scoring reads these values instead of recomputing them for every partner.
Continuity, identity and delayed-donor routines are called only when their
unchanged preconditions can apply. Position residuals use scalar arithmetic;
distant pairs retain their veto while avoiding an unnecessary velocity residual.

Each entry owns one reusable projected-position table and one RF estimate table.
The latter caches only the most recent reception timestamp, and is invalidated
on every prepare, including another update at the same clock. Different timestamps
recompute the estimate. Only position and uncertainty are cached: RF origins,
bearings and identity cones are evaluated per pair. Exact radar-history samples
remain read-only. Buffers are bounded by the existing 176-entry pool and do not
grow with flight duration.

`Datalink_Tracks.position` accepts an optional output table for this private
association buffer. Existing callers still receive independent snapshots.
Optional metadata fields are explicitly overwritten/cleared; invalid inputs
return no position. The association never promotes receive-time estimates into
qualified source-clock or identification evidence.

## Measurements

`python tools/benchmark_fusion.py --baseline 59a5bdc --output <outside-checkout>/benchmark.json`

Same-run comparison, medians of five warmed 100-update runs with normal Lua 5.1
garbage collection. The benchmark executes the actual association owner with
filled radar histories and admitted synthetic observations. Its source limits
are 64 radar, 16 RF, 16 MWS, 64 datalink and 16 IRST observations.

| Observations | Before ms/update | After ms/update | Reduction |
|---|---:|---:|---:|
| 48 | 1.65 | 0.73 | 56% |
| 96 | 4.61 | 1.85 | 60% |
| 176 | 12.15 | 4.73 | 61% |
| 176, three friendly participants and multiple report streams | 13.53 | 5.13 | 62% |

The same cases previously measured around 1.6/4.4/11.3 ms; the repeated baseline
above captures timing variation on the same machine. At 176 observations, the
separate allocation probe falls from 58.05 to 0.053 KiB/update, over 99.9% less
temporary allocation in this warmed scenario. The probe stops collection only
inside its isolated Lua VM; simulator GC settings are untouched.

These timings exclude DCS simulation, native sensors, snapshot readers, track
joining, display publication and rendering. They are not an in-game FPS result
or evidence that the original 5-FPS stall is solved.

## Three AI wingmen

`F-22A.lua` assigns `FM/AI_SFM.lua` through `SFM_Data`; `entry.lua` registers the
player cockpit/EFM. This fusion owner is loaded by `RWR_System.lua` inside that
cockpit. The extra case models three distinct friendly PPLI participants and
surveillance reports from multiple reporters. It does not simulate three AI
flight models or multiply the player Lua workload by four. Actual AI, weapon,
network and rendering costs still require a four-ship DCS flight measurement.

## Verification

95 focused Lua checks pass, including the existing formation, ambiguity,
identity-conflict, source-clock, stale-donor, handover/reset, sensor-epoch and
presentation regressions. New cases verify shared reception-time reuse, changed
observations at the same clock, differing RF origins/directions, distinct RF
epochs, cooperative versus ordinary cones and independent/default position outputs.
Luacheck 1.2.0 / Lua 5.1 reports zero findings in all four changed owners.

`tools/verify_fusion_optimization.py` compares 2,400 full synthetic updates at
48/96/176 observations. Source-to-fused-ID mappings, next IDs, direct pair evidence
and stale-confirmation records match the baseline under controlled collection.
An additional 364,224 pair decisions match exactly with normal GC enabled,
including numeric score, ranking, veto and confirmation results.

**Existing ordering limitation:** the merger uses `pairs()` over candidate hash
tables. Collection of cleared keys can change iteration order and the winner
among competing permissible unions. Two unchanged baseline VMs with different
collection schedules already diverge at frame 126 of the synthetic scene.
Consequently the full-state comparison stops GC in both comparison VMs; the
independent pair-score check and timing benchmarks keep normal collection.
This pass does not change merge ordering or claim deterministic host tie outcomes.

Retained complexity exception: `Tactical_Association_Geometry.score` remains an
ordered gate dispatcher with more than 15 boolean decisions. Identity veto,
established-pair continuity and stale-donor confirmation must precede ordinary
geometry. Its bounded alternative is the existing maximum of 15,400 pair calls
per update, with per-observation work moved into `prepare`; helper policies and
their ordering remain visible. Focused tests and the exact decision comparison
cover this change; these do not authenticate aircraft parameters or host timing.

Build/test/benchmark evidence and the installation receipt are stored outside
distribution in `F22-Build/fusion-optimization-20261102`. Installation is scoped
to the four changed Lua owners, checks source/installed drift and requires DCS
closed. Saved/default bindings, native DLLs, hooks and audio are preserved.
