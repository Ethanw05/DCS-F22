# Combat-path performance review — 2 November 2026

Baseline: `9fd89b1`. This pass follows the Sunbeam combat-lag investigation and
the already-installed SAM-ring/diagnostic reductions in `c9d6c08`. It examines
Lua device cadence, MFD control publication, tactical association/history,
radar/weapon/defensive update paths and native publication/allocation sites.
It is not an exhaustive whole-program profile or an in-game FPS measurement.

## Implemented optimizations

**Radar history lookup.** Every radar/RWR pairing could walk all 128 chronological
samples. Histories fill during normal flight, making recent-epoch lookups more
expensive even at a fixed contact count. The same ring is now searched with at
most eight binary-search iterations and two interpolation endpoint reads.
Exact observations, the half-second interpolation gap limit, uncertainty,
retention, sensor epochs and association policies are preserved.

**RF association allocations.** Each match created short-lived projected-position
and displacement tables. A private scratch position now serves the synchronous
boolean calculation; displacement uses scalars. The scratch never escapes the
RF matcher. Exact historical samples remain read-only, and other history callers
still receive independently allocated interpolation results by default.

**MFD controls.** The shared four-panel controller reacquired hundreds of native
parameter handles, rebuilt action tables and rewrote identical labels on every
update (requested cadence: 0.006 seconds). It now retains handles for its module
lifetime, precomputes button output names and caches descriptors independently
per panel. Each descriptor cache polls the inputs read during its construction;
page/view/input changes rebuild it immediately. Referenced label, condition and
selection parameters are still read live. Labels and their widths are written
only when changed. Power/format/selection publication and all device update rates
are unchanged. Held-button descriptors retain their original release owner.

## Measured results

`tools/benchmark_hotpaths.py --baseline 9fd89b1 --output <outside-checkout>/benchmark.json`
loads the actual current and baseline Lua owners with the same explicit Lua 5.1
host ports. Timings are medians of five warmed runs, with ordinary garbage
collection enabled. A separate 100-update allocation probe temporarily stops GC
only in its isolated test runtime. The parameter port reuses stable handles, so
the baseline is not charged for allocating a synthetic handle on every lookup.

| Workload | Before ms/update | After ms/update | Reduction |
|---|---:|---:|---:|
| Four-panel MFD, stable state | 0.1007 | 0.0301 | 70% |
| Four-panel MFD, radar HT changing each update | 0.1004 | 0.0351 | 65% |
| 64 recent-epoch history queries | 0.3646 | 0.0666 | 82% |
| Full association, 48 observations and filled histories | 3.2643 | 1.5881 | 51% |

The association workload has 16 radar, 16 RF and 16 datalink observations; it
advances source times and exercises history interpolation. It is a synthetic
scene, not an exact replay of the 42-track peak from the flight log. History
query timings are part of association work and must not be added to it again.

Association transient allocation falls from 221.85 to 14.65 KiB/update (93%).
Stable MFD publication falls from 332 to 172 writes/update; repeated handle
acquisition falls from 355 to zero after warmup. Stable MFD transient allocation
falls from 8.48 to 0.14 KiB/update. The native API, renderer, physics, host thread
scheduling and actual frame rate are not modeled by these ports.

## Other reviewed candidates

| Path | Finding and disposition |
|---|---|
| Native MWS | `NativeMWS.cpp::collect/update` creates contact/traversal vectors and a visited set on the 20 Hz scan path. A fixed-capacity scratch implementation could reduce heap traffic; retain cycle detection, malformed-map rejection and host lifetime validation. Native scan cost needs measurement before identifying it as a combat bottleneck. |
| Native publication | Datalink, missile and ground providers repeatedly format fixed slot names. Prebound slot handles are a possible next optimization, but must retain context invalidation and checked conversion/publication semantics. No private hooks or ABI changes were introduced here. |
| UFC/menu refresh | `ICP_System` requests 0.006-second updates and builds UFC rows each time. It also owns entry acknowledgements/timeouts; this pass does not lower its rate or cache transaction-dependent actions. |
| Radar service | `Radar_Native` requests 240 Hz for the native scene provider. Actual source timestamps govern work; reducing this cadence would change sensor scheduling and needs separate timing/behavior evidence. |
| Gun path | 120 Hz aiming/reprojection is deliberate. Weapon physics, predictor cadence, launch envelopes and currentness checks are preserved. |
| SAM rings and diagnostics | Already optimized in `c9d6c08`; no duplicate rewrite. These improvements still need combat-frame-time validation. |
| Trim hook | The installed passive recorder remains an additional export/formatting workload. It is separate from runtime cockpit Lua and was not modified. |

## Verification and installation

93 focused checks pass: history wrap/empty/exact/interpolated/gapped/invalid
queries and retirement; history-read bounds; RF scratch isolation; live and
conditional MFD dependencies; power/page transitions; held-button release;
descriptor equivalence across 1,232 page/view/mode/state combinations; existing
fusion, datalink, supply, presentation and long-mission regressions. One existing
radar-cone test failed on the baseline because it omitted normal zoom after the
earlier expansion change. Its fixture now explicitly supplies `F22_RADAR_ZOOM=1`;
no runtime cone behavior was changed to satisfy it.

Luacheck 1.2.0 / Lua 5.1 reports zero added findings and one retained baseline
finding. Changed update buffers remain bounded: one descriptor cache per panel,
20 button outputs per panel, existing 128 samples per radar history, and one
private RF scratch position. No new loops scale with flight duration. Parameter
handle and descriptor lifetimes end with the owning Lua device/module.

Only four runtime Lua files are changed. Installation is scoped to those files,
with pre-install drift checks and post-copy hashes; the DLL, input profiles,
saved bindings, hooks and audio are preserved. Evidence and the installation
receipt belong in `F22-Build/hotpath-optimization-20261102` outside distribution.
The next flight must establish actual CPU/GPU frame-time improvement; these
microbenchmarks do not prove the earlier 5-FPS combat drop is fully resolved.
