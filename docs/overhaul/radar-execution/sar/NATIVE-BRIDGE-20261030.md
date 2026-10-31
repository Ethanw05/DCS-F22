# Native optional SAR request and grant bridge

30 October 2026. Source integration, standalone native checks and a controlled
DCS test are complete. Pilot controls, renderer consumption and a completed
SAR image remain pending.

`NativeAesaRadar::update` calls `NativeSarBridge::read_controls` using its
existing `EDPARAM` and model clock. Only the two SAR control fields are filled;
ordinary radar requests are unchanged. Absent/invalid SAR input stays disabled.
The existing sensor callback calls `validate_for_sample` immediately before
the existing `Model::update`, then `complete` afterward. RF credit comes only
from the actual model completion FIFO. Reset, repair and radar-disabling nose
damage retire the bridge. Existing air, ground and emitter owners remain.

## Request contract

All fields use prefix `F22_SAR_REQUEST_`:

| Field | Contract |
| --- | --- |
| `SCHEMA` | 1 |
| `SEQUENCE` | Monotonic even commit, 2 through 16777214; odd while writing |
| `TIME` | Original control observation in model/world seconds, never future; age at most 250 ms |
| `ACTIVE` | Explicit 0/1; default missing/zero never enables SAR |
| `COLLECTION`, `REQUEST`, `GRID`, `WAVEFORM`, `ENVIRONMENT` | Nonzero uint32 identity |
| `N`, `U`, `E` | Fixed world reference target metres; finite bounded geometry |
| `RADIUS_M`, `DWELL_S` | Footprint radius 0.1–5000 m; requested integration 0.001–0.05 s, further bounded by actual scheduler policy |

Write an odd sequence before any payload, then the complete payload and even
sequence last. Same sequence cannot carry a different payload; changed
collection geometry or identity retires previous grants. Timestamp-only
renewal requires an actual new command packet and increasing sequence. Source
reset/model-clock rollback retires request history under a new bridge epoch;
the checked NAV source must independently qualify its new epoch.

The bridge reads the current EFM physical validity, generation, spawn stamp,
world stamp, clock kind and owner before and after the joined request/NAV read.
All six must remain identical, valid and current. Native parameter conversion
status is required for every used value. Parameter-owner/context epochs are
also checked. NAV comes exclusively through `SarNavigationInput::Decoder`;
the request cannot nominate a navigation generation. The resulting SAR
request uses the decoded monotonic NAV source epoch.

`SarNavigation` now retains original velocity time and position/heading/time
uncertainty at both endpoints. The sensor callback separately rejects RF use of
position or velocity older than 50 ms; the AESA owner retains its original
position-time and endpoint checks. Neither physical nor navigation position receives the radar renderer's
camera offset. Both remain the existing aircraft world reference point, with
no invented antenna lever arm or extrapolated INS estimate.

## Ownership, backpressure and consumer API

`NativeSarBridge.h` exposes:

- Parameter owner: `read_controls(p, now, controls, lease)` and `publish(p, now)`.
- Existing sensor owner: `validate_for_sample(now, lease, controls, model)` and
  `complete(now, lease, model)` around its actual model update.
- Future image consumer: `try_pop(now, CompletedGrant&)`, then
  `current(completed, now)` before accepting downstream work/results.
- Any lifecycle owner: `reset()` atomically retires current authority.

There is one fixed eight-entry bridge FIFO in addition to the model's bounded
completion FIFO. The bridge reserves capacity for queued model completions
and an in-flight dwell before allowing a new SAR start. The approved
`Controls::sar_start_allowed` flag inhibits starts only: it preserves in-flight
completion, unread grants and all other radar work. No queue overwrites old
grants. A busy try-lock inhibits new starts; an existing dwell may complete
into its reserved model slot and be drained on a later callback.

A separately qualified NAV source can remain healthy for 150 ms while its
20 Hz sample is temporarily too old for RF use. The explicit, default-true
`sar_rf_sample_available` flag handles this distinction: false cancels any
active SAR dwell and inhibits new SAR work while preserving completed model
and bridge FIFOs and their epochs. Frozen request/source identity still checks
first. A new original NAV sample resumes the same collection; there is no
extrapolation or RF age relaxation. Genuine decoder/source loss, changed
identity, power, SIL and context reset still retire all related history.

Each queue operation attempts one atomic-flag acquisition and never waits.
Drain/pop work is bounded by eight entries. No recurring allocation, file I/O
or render calls occur. Retirement publishes an atomic epoch immediately;
deferred storage cleanup under the next successful lock cannot restore old
authority. A new bridge epoch causes one SAR-disabled model update to retire
old in-flight/model-queued work, without resetting unrelated air history.

The consumer supplies the **current model clock**, not its earlier scene
capture timestamp. Delayed processing does not expire a grant merely because
its original RF end is seconds old. The current selected request/NAV source
must still be alive with the same identity, context and epoch. A stopped
producer expires current permission; source loss, SIL, power, changed request,
context or reset invalidates queued and borrowed grants. Consumers must retain
the grant identity and recheck it before committing work; a pop does not grant
permanent authority across later retirement. Original RF, NAV and capture
times must never be relabeled to make processing appear current.

## Read-only diagnostics

`F22_SAR_DIAG_*` uses its own schema 1 and odd/even commit sequence. `VALID`
qualifies the latest completion against current authority. `RF_COMPLETED`
reports the actual model SAR completion count; `ENQUEUED` and `CONSUMED` are
separate bridge-lifetime handoff counters, and `PENDING`/`MODEL_PENDING` expose
queue pressure. `TOKEN`, `BRIDGE_EPOCH`, `MODEL_GENERATION`, `SAR_EPOCH`, actual
`RF_START`/`RF_END`, separate `PLANNED_END`, `NAV_START`/`NAV_END`, pulse bounds,
and physical/navigation endpoint N/U/E positions retain original observations.
These counters/readouts never earn RF credit.

`REASON` follows `NativeSarBridge::Reason`: 0 healthy, 1 disabled, 2 context,
3 request, 4 navigation, 5 physical envelope, 6 source change, 7 stale,
8 backpressure, 9 contention, 10 model unavailable, 11 exhausted.
`MODEL_REASON` separately follows `AesaRadar::SarReason`, so a short SAR look
without a newer 20 Hz NAV endpoint remains visible as a model rejection.
`REJECTED` is the model's interrupted/rejected SAR dwell count. Diagnostics
may be skipped during lock contention and must be read as committed snapshots.

## Verification

The actual bridge, decoder and AESA model pass 9,794 checks with explicit native
parameter ports: all 44 required input conversion failures, torn request and
physical joins, default off, independent velocity timestamps, clock/physical
epoch recovery, full-queue reservations, continued air/ground work, seconds-old
RF consumption under healthy current sources, FIFO order, source/context/SIL
retirement, RF cadence holds that preserve completed history, fresh-sample
recovery, and a concurrent nonblocking consumer during source changes.
The scheduler fixture passes 30,127 checks including start inhibition that
preserves an existing dwell and unread completion, and a cadence hold that
preserves its FIFO/epoch while a genuine source change retires both.

MSVC C++20 `/W4 /WX /analyze` is clean for the bridge/model fixture and the
actual `NativeAesaRadar.cpp` hook compiled separately. New bridge/test helpers
have maximum complexity 14 and at most 60 statement lines. Microsoft native
instrumentation records block/line coverage: request packet 100%, sample
validation 94.59%, handoff 91.89%, pop 91.67%, control admission 88.64%, diagnostic
publication 82.19%. Untested alternatives include uint64/diagnostic counter
exhaustion, native binding/write failure and narrow concurrent timing paths.
This is not MC/DC, exhaustive race analysis or qualified DCS callback ordering.

Hashes and function measurements are in `NATIVE-BRIDGE-RESULTS-20261030.json`.
External reproduction: `../F22-Build/sar-bridge-20261030/verify.cmd`,
`native-hook.cmd`, and `coverage.xml`. The native hook has compile evidence;
actual source/loaded identity and live grant production are recorded below.

### Actual DCS verification

Normal-profile run `F22-All-Systems-20261030-212407`, PID 22832, passed all
three cases: paired scene metadata, asynchronous GPU copy/depth consistency,
and native SAR grants. The grant case checked observed RF occupancy and NAV
overlap, distinct physical endpoint positions, eight-entry FIFO saturation,
continued air discovery while saturated, and retirement with ordinary MAP
still ready. This is a native command-handler diagnostic, not pilot-button or
focused-image acceptance. Loaded DLL identity was read from the process and
matched the installed PE identity; [the live evidence](NATIVE-BRIDGE-LIVE-20261030.json)
records the exact source/cache identity, installation receipt and report hash.
