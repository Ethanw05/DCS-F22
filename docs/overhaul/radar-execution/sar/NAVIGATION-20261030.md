# Existing INS publication for SAR

30 October 2026. Source and standalone checks only; not installed or connected
to `NativeAesaRadar`. This adds no estimator and changes no INS prediction,
aiding, navigation reference selection or update rate.

`Navigation_System.lua` observes each existing `INS_Model` update and publishes
the selected `nav_reference.values.SOURCE` through
`Nav_Estimate_Publication.lua`. A small helper extraction keeps the modified
reference update below the complexity limit; its prior input, update and
quality operations retain their order. The producer reuses two bounded
records and prebinds its 24 `F22_NAV_ESTIMATE_*` numeric parameters.

The published world north/up/east position is the existing INS **aircraft
reference position**. There is no fabricated antenna lever arm, private truth
fallback, new noise generator or second inertial estimator. A native bridge
must explicitly use the same reference-point convention for physical and
navigation phase centres, or apply a separately qualified identical lever-arm
transform to both. Existing INS velocity remains the documented simulator
sensor approximation; position/heading uncertainty remains the existing
illustrative INS budget, not authenticated F-22 accuracy.

## Clock and source contract

Every original estimate clock is mapped to world/model seconds through one
already coherent physical snapshot:

`position_time = physical.world_stamp + estimate.clock - physical.stamp`.

The spawn-relative estimate/physical clock pair remains in the packet. The
velocity retains its original physical world stamp separately. Model-clock
reads bracket the actual `getSelfCoordinates` call; their capture bounds are
also retained. The capture interval must be at most 10 ms, the clock mapping
offset at most 50 ms, and the mapped position epoch no later than capture end
or more than 50 ms behind it. Time uncertainty records the maximum separation
between the mapped estimate epoch and capture bounds. These are explicit
adapter guards, not claims that a host observation has zero timestamp error.

The same estimate clock/generation reuses its entire original publication
record, including position, velocity and timestamps. If the existing aided
INS changes position or quality at that duplicate clock, this publication
becomes unavailable until a genuinely new estimate arrives; existing INS
behavior is preserved. Cached data can never acquire a fresh timestamp by
being read or copied. Invalid/failed position channels cannot substitute host
coordinates. Genuine inertial coasting remains the existing modeled estimate.

Selected channel, physical generation, model-clock rollback, estimate-clock
rollback and availability loss retire a monotonic navigation source epoch.
Epoch and commit marker exhaustion fail closed rather than wrapping. Reset
invalidates the records without restarting either counter. Currentness is
bounded to 150 ms at this publication boundary; a SAR consumer must also
enforce its stricter grant/navigation timing and uncertainty requirements.

An odd marker precedes every payload write; an even marker commits the full
packet. `SarNavigationInput.h` provides `names`, a pure `decode` function and
stateful `Decoder::read(reader, now, expected_physical_generation, output)`.
The reader takes `(field_index, double&)` and must preserve native conversion
status. The decoder checks the first marker before reading any payload and
rereads it afterward, with no retry or source-time renewal. It validates schema,
all finite fields, clock kind 2, original sample age, mapping/capture bounds,
generation, channel, uncertainty and units. Failed reads clear output. The
stateful decoder also rejects rewind/replay, same-time changed samples and
channel/physical transitions without a new source epoch. Explicit `reset`
belongs to consumer teardown/new producer lifetime.

The existing NAV owner remains at 20 Hz. Most short SAR looks may lack a new
navigation endpoint inside their RF span. The bridge must decline those looks;
this publication does not extrapolate or renew samples to increase throughput.

## Verification and limits

- Ten focused Lua cases pass using the actual producer, INS model and complete
  navigation device, including inertial coasting, duplicate-clock mutation,
  stopped physics, bad capture/mapping, channel/generation/clock retirement,
  every-write odd-marker protection and bounded counter exhaustion.
- Fifteen existing navigation parity cases and nine GINS admission cases pass.
- The actual native decoder passes 124 checks, including failed conversion
  and torn-publication injection at every field, stale/future data, numeric
  bounds, changed same-time samples and lifecycle replay.
- MSVC `/std:c++20 /W4 /WX /analyze /Zi /Od` reports no diagnostics. Luacheck
  1.2.0 with Lua 5.1 and the existing DCS allowlist has zero new findings and
  one retained navigation-file baseline finding. Measured new/modified
  helpers have maximum complexity 14 and no more than 60 statement lines.
- Microsoft instrumentation reports 100% basic-block coverage for decode,
  stateful read, validation and same-observation checks; successor coherence
  is 96.15% and unpack 96.30%. Uncovered alternatives include unchanged-source
  timestamp regression and the unaided unpack flag. Lua instrumentation
  observed 150 producer source lines. These are not MC/DC or exhaustive
  branch-combination claims, and do not qualify DCS thread ordering or flight
  sensor accuracy.

Hashes and measured coverage/complexity are in
`NAVIGATION-RESULTS-20261030.json`. Native reproduction is
`../F22-Build/sar-navigation-20261030/verify.cmd`; coverage XML and Lua executed
line evidence are in that external directory. No install, DCS session,
`NativeAesaRadar` edit or commit was performed by this task.
