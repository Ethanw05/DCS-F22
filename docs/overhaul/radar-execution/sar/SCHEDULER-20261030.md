# Typed SAR grants in the existing AESA owner

30 October 2026. This completes the standalone scheduler portion of build
step 3 in `IMPLEMENTATION.md`. It does not establish a native bridge, captured
scene, completed SAR image, installed identity or flight result.

`AesaRadar::Controls::sar_request` explicitly enables an earth-fixed spot with
collection/request/grid/waveform/navigation/environment identities, world
north/up/east target metres, footprint radius and requested integration time.
All IDs must be nonzero. The default is disabled; inactive fields do not affect
the existing job sequence or observations. Navigation samples are supplied
separately with their original observation time and generation.

`Model::pop_sar_grant` drains a fixed eight-entry FIFO on the same simulation
owner as `update`. Each successful completion has a lifetime-monotonic token,
model generation, separate SAR epoch, frozen request and beam, actual physical
endpoint poses and RF timestamps, original navigation endpoint samples, and a
pulse interval contained in both observation spans. `planned_end_time` remains
separate from the actual occupied endpoint. The consumer must drain at most
eight entries per update and qualify source generation, age and collection
before use. False clears the output. A full queue prevents starting another
SAR job; it never replaces unread credit or stalls unrelated array work.

The array remains occupied until its next actual update. A late observation
may extend the reported occupied interval only within 50 ms. Longer occupancy,
resource stretching beyond that lease, missing/stale/future navigation,
nonadvancing navigation endpoints, source position discontinuity, invalid
requests or unreachable endpoint geometry produce no grant. Pulse poses are
explicitly interpolated by the consumer inside the supplied spans, never
retroactively observed at a planned endpoint. Start and end footprints must
fit the beam and steering envelope. A request/grid/waveform/source change
retires the SAR queue and in-flight collection, preserving air tracks and
delayed reports. Power, SIL, global generation and clock resets retain the
existing whole-model retirement behavior. Retired tokens are not reused.

Scheduling choices are **game estimates**, not authenticated APG-77 timing:

- Existing due air fire-control, support and maintenance retain first claim
  and their bounded priority budget.
- One of three remaining discovery turns remains air search. With ground
  service enabled, one is ordinary surface work and one is available to SAR.
  Without ground service, SAR can use both remaining turns.
- A due requested ground point supersedes a SAR opportunity; the default
  point revisit target is 100 ms. This is a bounded scheduling target, not a
  guaranteed deadline under overload or delayed callbacks. SAR may starve.
- Requested SAR integration cannot exceed the existing search integration
  used for air deadline lookahead; resource-adjusted occupancy cannot exceed
  50 ms. Navigation age is at most 50 ms. The physical endpoint trapezoidal
  displacement residual guard is 2 m; it is not an INS accuracy model.

SAR has its own task class and completion count. It never increments surface
sequence/discovery counters or enters the air receiver environment. Ordinary
MAP/GMT service and rendering cannot create a SAR grant. Storage is fixed,
with no recurring allocation, I/O, waits or new physical owner. Model source
does not consume renderer calls or simulator object truth for SAR credit.

## Verification

`tests/native/radar_sar_scheduler.cpp` runs the actual `AesaRadar.cpp` owner:
29,703 checks pass, including ignored disabled fields and identical physical
job/report traces, normal RF accounting, unique FIFO delivery, capacity and
same-clock replay, all identity fields, power/SIL/global reset/rollback,
invalid navigation and geometry, actual late endpoints, low resources,
ground point obligations, fire control, support, unselected maintenance and
preserved delayed air reports. The fixed test scenario has zero air deadline
misses; this does not promise every overload scenario meets all deadlines.

MSVC C++20 `/W4 /WX /analyze /Zi /Od` reports no diagnostics. The fixture uses
an 8 MiB stack and a 2 MiB analysis stack threshold because independent Models
are deliberately local test objects. These are test executable settings.
Lizard reports no functions above complexity 15 or 80 lines in the changed
files. Runtime allocations and loops were reviewed: at most eight grant
entries, existing bounded model work, and one completion/start per update.

Microsoft native instrumentation measured basic-block and line coverage;
this is not MC/DC. SAR request/navigation/geometry validation, retirement,
preparation, FIFO consumption and continuity guards have 100% block coverage.
Start is 84.21%, completion 90.48%, endpoint geometry 94.12%, dispatch 96.88%.
Uncovered start/completion guards include uint64 identity exhaustion and
defensive checks already excluded by the same-owner preparation/dispatch
invariants; the endpoint off-held-beam branch is not separately exercised.
The suite does not claim complete decision combinations or overall radar
acceptance. Machine-readable source hashes, per-function coverage and
complexity are in `SCHEDULER-RESULTS-20261030.json`.

Reproduction and full native coverage XML are outside the checkout at
`../F22-Build/sar-scheduler-20261030/verify.cmd` and `coverage.xml`. The command
compiles only this fixture and the actual AESA owner. No installation or
commit was performed by this scheduler task.
