# Tactical packet publication

`Tactical_Picture.lua` now caches the last published value of each of its
64 × 54 slot fields. Changed values still publish in the same update; packet
sequence, epoch, time and count headers remain unconditional. Reset invalidates
the cache, and retired tracks still publish empty fields. Cached values advance
only after the write returns. An interrupted write leaves an odd sequence so
readers reject the incomplete snapshot.

This owner is the sole writer of these fields. The fixed cache retains at most
3,456 field names and values. Sensor cadence, capacity, association rules,
identity handling and weapon authority are unchanged.

## Measurements

Compared with `17338df`, using Lua 5.1 and the actual tactical-picture pipeline
with mock parameter handles. Median of five warmed 100-update runs with normal
garbage collection. These timings include snapshots, fusion and publication;
they are not directly comparable to the earlier association-only benchmark.

| Scene | Before ms/update | After ms/update | Slot writes before → after |
|---|---:|---:|---:|
| Empty | 0.822 | 0.292 | 3,456 → 0 |
| 48 sensor reports, 30 fused contacts | 2.284 | 1.754 | 3,456 → 16 |
| 144 reports, 78 fused contacts | 6.703 | 6.204 | 3,456 → 50 |
| Same busy scene with moving contacts | 6.662 | 6.175 | 3,456 → 246 |

The moving case cuts slot writes by 92.9% and full update time by 7.3%.
Transient allocation is essentially unchanged. Native parameter-call cost,
DCS AI, weapons, rendering and flight FPS are outside this benchmark.

## Validation

101 focused checks pass, including immediate changed-field delivery, power loss
and recovery, reset, interrupted publication, and rejection of stale or torn
packets by the existing consumer. All 3,462 packet fields matched baseline over
300 changing snapshots. Equivalence runs control garbage collection to avoid
the existing fusion merger's hash-order ties; timed runs use normal collection.
Luacheck 1.2.0 adds no findings (one retained baseline finding).

Reproduce with `tools/benchmark_tactical_publication.py` and
`tools/verify_tactical_publication.py`, passing `--baseline 17338df --output PATH`.
Local evidence and the scoped installation receipt are in
`F22-Build/tactical-publication-20261102`. Only `Tactical_Picture.lua` is deployed;
installation verifies bindings, input profiles, audio, hooks and native DLLs.
Installed-tree checks are recorded separately. A combat flight is still needed
to measure the effect on the reported frame-rate collapse.
