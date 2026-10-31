# Bounded SAR scene tiles

The existing `Sar::Core` now accepts a scene larger than 256 scatterers as
ordered, bounded tiles under one completed RF grant. This completes the
standalone producer seam in implementation step 2. **Native DCS scene capture,
SAR scheduling, GPU throughput and cockpit integration remain pending.**
These tests do not establish aircraft parameters or operational SAR.

## Contract and use

The owner serializes all Core calls. Freeze `TiledScene` at pulse admission:
collection/source/navigation/clock/environment identity, RF grant token,
provider snapshot token, original geometry and visibility/provider lease
times, scene kind, declared tile count and explicit known coverage. Snapshot
tokens use the existing nonzero 24-bit identity bound. Receipt and processing
do not refresh any source time.

```cpp
Sar::TiledScene scene{grant.identity, grant.token, snapshot_token, tile_count,
    Sar::SceneKind::dynamic_snapshot, geometry_time, visibility_time, true};
if (!core.begin_pulse(grant, scene, current_context)) {
    // Inspect progress().reason; capacity does not consume this grant.
    return;
}
// Producer updates: each span is copied into a fixed owned queue slot.
Sar::SceneTile tile{scene, next_index, tile_available, scatterers};
if (!core.submit_tile(tile, current_context)) {
    // Capacity: keep this same tile and retry after bounded step() work.
    // Other failures: handle explicitly; do not skip its index.
}
core.step(current_context, work_budget); // At most Sar::max_work (4096).
// After all declared tiles have been accepted:
if (!core.finish_pulse(scene, current_context)) {
    // Capacity: process queued tiles and retry the identical finalization.
    // Incomplete: missing tiles cannot be treated as an empty scene.
}
```

`begin_pulse` consumes one RF token. Tiles and finalization consume no further
pulse credit. `tile_progress()` exposes the open token and next expected index.
Only one producer pulse is open at a time; earlier finalized pulses may still
be processing. Whole-scene `submit` retains its prior behavior and cannot bypass
an open tiled pulse.

Tiles may be supplied incrementally between bounded `step` calls. Each tile
continues the same frequency sums. Draining the queue before the next tile
simply waits; it cannot expose a completed pulse or compress a partial scene.
Finalization enqueues one ordered marker, so compression/focus starts only
after every accepted tile has been processed. A full queue is explicit
backpressure, including for this final marker. Advancing `step` frees space;
there is no blocking wait, worker thread or independent processing service.

Indices must be unique and contiguous. Duplicate, skipped and excess indices
are refused without advancing coverage. Metadata changes cancel the whole
collection and retire queued/partial work. Missing tiles prevent finalization
and sealing. `cancel`, invalid context, clock/epoch loss or a new `begin` retire
the open producer too; cancellation retains the previous completed image and
its original times. There is no partial-pulse abort that refunds RF credit.

Known coverage is a provider assertion, not something this numerical core can
infer from positions. Every tile must explicitly be available; a known-empty
region is an available tile with zero scatterers. An unavailable/unknown region
cannot substitute an empty tile. The native provider still must prove actual
spatial coverage, matching geometry/radiance and RF visibility.

## Bounds and evidence

At most 1,024 tiles of 256 scatterers describe one pulse (enough elements for
a 512 by 512 input). At most eight work items are queued. Each submit validates
and copies at most 256 scatterers; each work step retains the existing 4,096
unit ceiling. No recurring allocations, I/O, locks or waits were added. Core
storage is 12,753,112 bytes, 4,408 bytes above the previous reference. Large-scene
real-time throughput is **not** established by these capacity bounds.

`verify_core.cmd` passes with MSVC `/W4 /WX /analyze`: 11,021 core checks and
50 scene-input checks, with no compiler/analyzer diagnostics. The added
601-scatterer fixture compares frequency histories against an independent
long-double coherent sum, profiles against direct DFT, and pixels against
independent interpolation/backprojection. A 31-scatterer scene split into seven
element tiles remains bit-identical to the one-shot path. Cases also exercise
queue and final-marker backpressure, incremental work, duplicate/out-of-order
coverage, unknown versus known-empty input, the 1,024-tile limit, metadata
mutation, cancellation and retention of the previous completed image.

Native optimized block coverage was measured with Visual Studio's
`Microsoft.CodeCoverage.Console`. New queue/admission/finalization functions
reported 100% blocks except `begin_pulse` at 96.15% (25/26), with partial source
coverage at its readiness check and closing brace. The optimized report does
not identify a single precise inlined decision for that missing block. Not all
shared readiness/invalid-grant variants are directly exercised through this
new caller; the one-shot cases exercise those shared guards. Inlined helper
branches are not separately attributed. This is block coverage, **not** a condition/
decision or MC/DC claim. All new/changed production functions have complexity
10 or below; unchanged legacy validation functions retain their prior bounds.

Source hashes, exact results and function metrics are in
[TILED-CORE-RESULTS-20261030.json](TILED-CORE-RESULTS-20261030.json). The external
`F22-Build/sar-tiles-20261030` directory contains the coverage executable/build
script, raw coverage XML and collection log. No native package was installed
by this isolated numerical-core change.
