# Native tactical processing

The combat contact pipeline now runs in the aircraft DLL. This replaces the Lua
association, radar history, delayed-donor confirmation, track joining, donor
selection, TSD projection/decluttering and defensive-display calculations.
The 15 retired Lua owners are offline references under `tests/reference/tactical`;
they are excluded from the aircraft installation.

`RWR_System.lua` still owns DCS receiver access, bearing compensation, terrain
queries/geolocation and audio. `Tactical_Picture.lua` is the bounded ingress and
pilot-control bridge. Indicator declarations, input bindings, sensor physics,
missile launch envelopes and weapon authority are unchanged by this migration.
This is the measured tactical hot path, not a conversion of every Lua system.

## Execution and update boundaries

| Boundary | Owner and contract |
| --- | --- |
| `10852` | Cockpit device requests one update through existing `ed_fm_set_command`; `CockpitManager` checks its live parameter context. |
| `10853` | Forwards validated donor commands 11140–11146 and inspection commands 10906–10908. No new joystick command IDs. |
| `F22_TACTICAL_INPUT_*` | Schema 1, even commit sequence, generation, World seconds, ownship N/U/E metres, heading/pitch/roll radians and up to 16 RF observations. Reject stale/torn/missing input. |
| Radar / datalink / MWS / IRST | Existing committed parameter packets are read natively; their epochs, observation clocks, known flags and source leases remain independent. Copying does not refresh an observation. |
| `F22_TACTICAL_*` | Existing schema 2, 64 published tracks plus overflow. Odd during writes; complete even commit last. Cached unchanged fields, bounded output arrays. |
| `F22_TACTICAL_DONOR_*` | Selected raw donor snapshot returned to the existing Lua handoff controller; selection grants awareness only. |
| `F22_TACTICAL_NATIVE_*` | Ready/schema/generation/input sequence/time, failure code, update and peak microseconds. Lua withdraws stale displays after 0.25 s. |
| Retirement | Existing parameter-context retirement calls `NativeTactical::reset`. Generation changes and clock rewind retire history, selection and delayed confirmation. |

`TacticalSchemas.h` names every field. `TacticalSnapshots` validates acquisition,
`TacticalFusion` owns the pure computation, and `TacticalPresentation` /
`TacticalDefense` publish the existing display contracts. Cached host handles
belong to the current parameter epoch. Rebinding happens only on initialization
or context replacement. Updates use fixed arrays: 64 radar, 64 donor, 16 RF,
16 MWS and 16 IRST observations; 176 total. Radar history is 64 × 128 samples.

No worker thread was added. All host reads and writes stay on the DCS calling
thread. The installed SDK callback declarations do not promise that cockpit
parameter calls are safe from arbitrary workers. The pure core accepts owned
snapshots and can be isolated later, but the measured computation is already
well below 1 ms; asynchronous work would add queueing and one-frame-old results.
DLL teardown also needs explicit worker lifetime control, consistent with
[Microsoft's DLL guidance](https://learn.microsoft.com/en-us/windows/win32/dlls/dynamic-link-library-best-practices).
DCS multithreading by itself is not permission to invoke its private APIs from
mod-created threads.

## Behavior and validation

Canonical observation ordering replaces Lua hash-table iteration. Opaque fused
IDs, equal-priority display order and the representative/count of an ambiguous
bearing cluster can consequently differ. The same 10-degree clustering gate,
source eligibility and overflow rules remain. Differential checks normalize
track IDs and explicitly exclude tied bearing-cluster layout; they still compare
bearing totals. Independent full-device cases check bearing position/count,
ground-estimate scaling and inspection controls.

Verification includes:

- 10,000 independently generated geometry score/rank/veto/confirmation comparisons.
- 500 old/new update comparisons, including moving radar, RF and donor reports.
- Actual built DLL commands, failed conversion, unavailable clock, release and
  reinitialization against independent CockpitBase/World ABI fixtures.
- Full 176-report admission, including three cooperative wingman identities;
  ambiguity, same-stream separation, friendly protection and clock/generation resets.
- 200 full-capacity fusion updates with a zero-heap-allocation assertion.
- Lua device, defensive-display and historical reference regression suites;
  reference-only tests are not counted as native acceptance.
- MSVC 19.51 /W4 /WX /analyze on the native tactical core and test port;
  LuaCheck 1.2.0 with Lua 5.1 and explicit DCS globals. The bridge has no warnings;
  the modified RWR owner adds none. The aircraft DLL retains its existing warning policy.

Function-complexity exceptions and reviewed bounds are in `coding-exceptions.json`.
No measured branch-coverage percentage, real-host thread schedule, flight FPS or
hard real-time guarantee is claimed. The DLL fixtures reproduce API contracts,
not DCS rendering or AI simulation. Three wingman input identities are not three
simultaneously simulated aircraft in this benchmark.

## Reproduce

Build `f22`, `f22_tactical_fusion`, `f22_tactical_test`, `f22_flight_cockpit` and
`f22_flight_world` in the existing Release configuration. Set
`F22_TACTICAL_TEST_DLL` to `build/tests/Release/f22_tactical_test.dll` and
`PYTHONPATH` to `tests;tests/cases`.

Run `tools/verify_native_tactical.py`, `tools/verify_native_tactical_scores.py`
and `tools/benchmark_native_tactical.py`, each with `--library` and `--output`.
Run `tools/verify_native_tactical_dll.py` with `--build`, `--test-library` and
`--output`; optional `--aircraft` and `--scripts` select installed artifacts.
The benchmark reports five trials per component; their median sum is not an
integrated DCS timing. Native timing includes moving-input generation; Lua timing
includes its explicit input-port workload and normal GC.

The source/build/install receipts and raw logs are outside the distribution in
`../F22-Build/native-tactical-20261102`. `RESULTS.json` records the checked results.
Install the matched DLL and two Lua owners together, remove the 15 retired runtime
files only after hash checks, and preserve saved controls, audio and hooks.
