# Bounded scene history and submission cadence

`SarGpuScene::Converter` retains up to **64 independent 128² GPU scenes** in
the same owner. Fixed structured buffers consume 32 MiB plus bounded metadata,
views and events, allocated only during initialization. Direct 256² conversion
remains supported for diagnostics; retaining that width explicitly returns
invalid. There is no second converter or capture callback.

The live integration increases the original 32-slot capacity to support a
20 ms source-retention interval over a one-second aperture and its initial
qualification delay. This leaves more scheduling margin inside the unchanged
50 ms visibility-age limit. The validation results below describe the earlier
32-slot build; they are not a claim that the enlarged live path has passed.

`retain(current, RetainedLease&)` copies the qualified output into a free slot
and returns ok once the copy is queued. Its immutable slot/token and original
scene metadata identify the retained SRV. Same-context consumers may queue
ordered reads immediately. Normal current-scene release and later conversions
preserve history. Full history returns busy and never steals a leased slot.
`current(retained)` validates exact metadata/resource identity. Collection/epoch
changes, geometry failure and cancellation revoke historical authority.
`release(retained)` still accepts revoked leases and fences queued reads before
reuse. `quiescent()` includes held and retiring history. Shutdown refuses
outstanding retained consumers.

Profiles and Focus accept retained leases through their existing owners and copy
into owned input/geometry. Retention does not renew any timestamp, physical or
navigation provenance, or visibility evidence. The runtime separately admits
pulses against historical scenes and actual completed dwell grants before delayed
GPU processing. `allocate_collection(epoch,out)` supplies one monotonic canonical
namespace for diagnostic and production callers, advancing beyond admitted and
reserved IDs and rejecting old epochs/exhaustion. Its watermark survives
reinitialization, preventing diagnostic/runtime collection-number collisions.

Converter begin now queues input copies, all 64 bounded raster lists and finalize
in one submission, ending one event. Tick polls nonblocking and validates the
existing 32-byte status after completion. Small GPU-input profiles (at most
128² scatterers) similarly queue input copy, prepare, at most eight row lists
and formation together, then one event. CPU-tile profiles and larger GPU profiles
retain staged submission. No runtime allocation, wait, Flush, shader compilation
or full-scene readback was added.

The D3D11 validator filled all 32 slots with distinct scenes, preserved old
radiometry/times as current output changed, refused overflow, rejected forged
metadata and released history after a queued profile input copy. Changed geometry
revoked the retained collection; storage remained releasable until fences retired.
The retained profile matched CPU SarCore at **123.950419 dB SER**, maximum error
3.9689354e-5 for the unscaled dense scene. D3D11 reported zero warnings/errors.

Observed RTX 4070 timings under concurrent host activity:

| Work | Mean GPU time | Maximum observed GPU time | Maximum CPU submission |
| --- | ---: | ---: | ---: |
| Converter, first 33-scene run | 0.777 ms | 1.342 ms | 163.1 µs |
| Converter, later 33-scene run | 0.559 ms | 1.151 ms | 219.4 µs |
| Batched 128² profiles, 512-pulse run | 0.957 ms | **12.301 ms** | 221.5 µs |

The 512-profile run paced one owner update at 60 Hz and completed in 17.0945 s,
1026 frames, including producer/consumer retirement queries. This measures
profile processing; live acquisition and Focus accumulation are additional.
The timing fixture reuses retained modeled input and does not establish live
RF/visibility availability for all 512 pulses. Timestamp intervals can include
contention/preemption; the 12.301 ms tail precludes a universal 2 ms budget or
guaranteed DCS frame-cost claim.

Evidence resides in `F22-Build/sar-gpu-profiles-20261030/scene/`:
`history-batched-results.jsonl`, `history-batched-validation.log`, source-only
`history-native-build.log`, and the current source manifest. The user requested
priority on integrated DCS behavior, so coverage expansion stopped. Actual
runtime/display collection remains subject to the parent's live test.
