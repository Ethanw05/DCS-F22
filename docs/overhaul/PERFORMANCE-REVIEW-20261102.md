# Combat-path performance review — 2 November 2026

Follow-up: [fusion matching optimization](FUSION-PERFORMANCE-20261102.md) cuts
the measured association cost by 56–62% and warmed transient allocation by over
99.9%, including a synthetic three-wingman report mix.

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

## Native publication follow-up

Baseline: `e7f6ba0`. `NativeDatalink` now retains 64 × 20 report handles;
`NativeMWS` retains 16 × 8 contact handles. Fixed names are formatted in bounded
stack buffers only when binding a missing handle. Warm publications avoid the
previous string concatenations and string-keyed map searches. All payload values
are still written each update, including changed observations, identity withdrawal,
text, retired MWS slots and original evidence timestamps. Data, scan timing,
warning decisions, native offsets and ABI qualification are unchanged.

The caches contain 11 KiB of pointers in total. They invalidate on EDPARAM owner
or epoch changes; the MWS cache also clears on its explicit reset. Missing handles
are retried, and a failed MWS field prevents the even sequence commit. The existing
datalink publication/admission behavior is preserved; this is not a new claim of
host acknowledgement or atomicity. No host-wide GC or scheduler setting changes.

The original publication loops were first extracted unchanged into named functions
and timed with the same actual-owner test executables used for the candidate.
Release/MSVC timings below are medians of five warmed 10,000-call runs, using
stable mock cockpit handles. Text assignment is included for datalink. These
measure publication only: they exclude native radio/optical work, rendering,
physics and host scheduling. They cannot be converted directly into FPS gains.

| Publication workload | Before µs/call | After µs/call | Reduction |
|---|---:|---:|---:|
| Datalink, 16 reports | 22.72 | 0.64 | 97% |
| Datalink, 64 reports | 104.99 | 2.25 | 98% |
| MWS, zero contacts (16 cleared slots) | 8.92 | 0.17 | 98% |
| MWS, 16 contacts | 10.91 | 2.05 | 81% |

Five native suites pass: datalink controls, retention/capacity, transmission,
publication and MWS. New tests check every report field through capacity, changing
values with warm handles, source versus receipt clocks, unavailable/partial ports,
owner/epoch replacement, recovery, retired warning slots, approach evidence and
failed commit markers. Both modified native owners compile inside the tests with
`/W4 /WX /analyze`; the rebuilt DLL and these targets report no warnings. The 73
focused Lua checks pass against both source and installed runtime scripts.

Evidence, benchmark logs and the scoped DLL installation receipt are under
`F22-Build/native-publication-20261102`. Installation verifies complete native
source/build identity and preserves saved bindings, input profiles, hooks and
audio. Earlier Lua optimizations remain installed. MWS traversal allocations and
UFC row construction remain candidates requiring their own behavior tests and
measurements; neither is established as the cause of the combat collapse.

## UFC and MFD follow-up

Baseline: `59d1e7b`. UFC presentation now polls the parameters used to build a
page and reuses its rows while those inputs are unchanged. The dependency list
is capped at 64; overflow rebuilds every update. COM pages still evaluate their
model-clock freshness every update. STPT draft/hemisphere editing and the
status-setting HUD/DVR pages also bypass the cache. Button actions always build
fresh descriptors, so a command cannot use an old displayed selection. Pending
acknowledgements, errors, cancellation, AP-off confirmation and timeouts retain
the original update cadence. All 15 UFC publications remain live.

MFD button selections now suppress identical writes, matching the existing label
cache. Selection inputs are still read every update. These outputs have one
owner; the cache is per panel and rebuilt with its controller. Format, power,
page and other publications keep their existing cadence.

`tools/benchmark_ufc.py --baseline 59d1e7b --output <outside-checkout>/benchmark.json`
uses the actual baseline/current UFC owner and the previous Lua 5.1 benchmark
ports. Stable NAV/AP/ALT/STORES updates measured 3.47/3.57/4.33/4.97 µs before
and 1.80/1.63/1.97/1.80 µs after. Their temporary allocation falls from roughly
2.2–2.9 KiB/update to the probe's 0.001–0.002 KiB/update floor. This is primarily
an allocation reduction, not evidence that menus caused the combat stall.
Changing the TACAN channel every update costs 4.41 µs versus 3.72 µs before:
dependency tracking has a rebuild cost. Uncached STPT/COM measurements were
5.21/4.70 µs versus 4.45/5.20 µs; their allocation is unchanged. No device rate
was reduced to improve these results.

The four-panel MFD workload drops from 172 to 92 native parameter writes/update
when stable, and from 174 to 94 with HT changing. Controller time measured
31.07 → 26.19 µs stable and 37.90 → 30.04 µs changing. These gains are additional
to the earlier MFD optimization, not comparisons against the original controller.

86 focused checks pass, covering every UFC page against freshly constructed rows
as read inputs change, immediate action selection, dependency overflow, entry
acknowledgement/timeout, waypoint modifiers, COM expiry, power transitions,
MFD selections, held-button ownership, page routing and existing navigation/stores
flows. Luacheck reports no added findings and four retained UFC baseline findings.
Broader exploratory checks found two unrelated failures, reproduced with baseline
owners: the SDB catalogue fixture looks for `port/FM/AI_SFM.lua`, and the flight
feedback identity test expects a display affiliation to expire at time 127.
Neither test nor its runtime owner was changed in this pass. Their transcripts
are recorded alongside the focused results.

Evidence and scoped three-file installation receipt:
`F22-Build/ufc-optimization-20261102`. Native DLLs, saved/default controls, audio
and hooks are preserved. Installation verifies the new helper and both modified
controllers; focused checks also run against the installed Lua tree.

### Combat load measurement

The current association owner was also exercised with filled radar histories and
synthetic current reports at the actual source capacities (64 radar, 16 RF,
16 MWS, 64 datalink, 16 IRST). This is not a replay of the reported flight.

| Total admitted observations | Association ms/update |
|---|---:|
| 0 | 0.0013 |
| 48 | 1.60 |
| 96 | 4.36 |
| 176 | 11.34 |

The all-pairs matcher permits 15,400 geometry comparisons at capacity. Its cost
grows with combat contact load and is more relevant to stalls than UFC row
construction. These timings exclude snapshot readers, downstream track/display
publication, native sensors, DCS AI/weapon simulation and rendering. The log's
42 fused tracks are not the same quantity as admitted sensor observations. A
5-FPS frame is roughly 200 ms; these isolated measurements cannot assign that
frame time to our mod or exonerate unmeasured paths. Combat CPU/GPU frame-time
capture remains necessary to locate the dominant cost.

The subsequent [tactical publication pass](TACTICAL-PUBLICATION-PERFORMANCE-20261102.md)
reduces redundant packet writes, with another 7.3% improvement in a busy moving
scene's full tactical-picture update. See its separate measurements and checks.
