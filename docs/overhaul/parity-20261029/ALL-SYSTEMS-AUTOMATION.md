# One-mission DCS systems test

## Current acceptance workflow: actual cockpit controls

The user requires actual MFD/UFC interaction and explicitly permits normal MFD
OSB keyboard bindings where camera access prevents reaching a bezel. The combined mission now
loads `AllSystemsHost.new("cockpit")`: a read-only observer. It does not invoke
the direct-command case driver, capture AP, neutralize inputs, or change cockpit
parameters. Actual inputs come from the computer-use mouse interface or verified
normal MFD OSB keys. Record mouse and MFD-key tests separately; key operation
does not validate mouse hitboxes. At the latest live checkpoint all 20 CMFD keys
were unassigned, no saved keyboard override existed, and ordinary Escape key
presses had no visible response. No binding changes or successful key operation
are claimed; hidden device-command substitution remains forbidden.
The three `COCKPIT-*-TEST.md` cards describe the source-qualified visible paths.
Missing clickable routes without a working normal binding remain explicit gaps.
Read-only attitude export uses official `LoGetADIPitchBankYaw` radians, with
availability, validity, reason and observation time; absent/failed/nonfinite
attitude does not become a healthy zero or invalidate unrelated observations.

`AllCockpitObserver.lua` records named cases and their actual sample intervals.
Its bounded text request/ack protocol accepts BEGIN/END, whitelisted scene actors,
same-mission slot transitions and FINISH. It cannot execute supplied Lua or
issue cockpit commands. A recorded operator PASS requires observations; the
operator must also document the actual button sequence and checked result.
Previous direct-command results below are diagnostic evidence, not proof of
mouse hitboxes or the requested complete cockpit interaction.

The SSE bridge additionally qualifies `a_do_script` scalar return ordering.
The installed host dropped/shifted a single return; the harmless three-sentinel
probe selects the observed ordering before any mutating scene request. No scene
operation is retried to discover return conventions. See the [reported DCS API
defect](https://forum.dcs.world/topic/376809-a_do_script-return-value-pass-thru-mangled-since-dcs-291812722/).

## Earlier direct-command diagnostic harness

`tools/convoy_flight_test.py --install <existing Saved Games/DCS profile>` builds
`Missions/F22-All-Systems-AutoTest.miz` and installs the opt-in test modules.
The existing `F22ConvoyAutoTest.lua` remains the single callback registration for
these test scenarios. No new aircraft service or alternate avionics owner is
installed. Ordinary missions do not activate the runner.

Run DCS with the normal signed-in profile. The supported launch verified on this
host is `DCS.exe --no-launcher --mission "<absolute mission path>"` (separate
arguments; the earlier `--mission=<path>` invocation reached the main menu).
Choose **All Systems Ground**, then **Fly**. The suite operates normal device
commands, starts full stationary INS alignments, then changes to the ILS approach
and airborne player slots inside the same mission. Each slot is spawned and
unpaused by the hook. It does not automate takeoff. Airborne
altitude hold uses the existing flight-guidance command.

The case modules cover navigation/UFC/COM, radar/IFF/datalink/IRST, physical
resources/flight guidance/defensive avionics, all four display menus, and weapons. Each case has a bounded
deadline, observed predicates, and cleanup where it changes persistent controls.
Mission fixtures create ordinary AI aircraft, convoys, ships where water is
available, a TACAN tanker, and radar/SAM emitters. The missile-approach case runs
last because it can damage the aircraft. Scene truth never writes cockpit sensor
parameters. Deliberate GPS targets enter through the normal UFC/navigation path.

## Evidence and verdicts

`Saved Games/DCS/Logs/F22-All-Systems-<timestamp>` has these sidecars:

- `.jsonl`: durable case starts and results, including failures before completion.
- `.samples.jsonl`: typed read-only exported cockpit observations and independent
  ownship position/countermeasure inventories. Weapon cases also record mission
  shot/burst counters in current runner versions.
- `.json`: final per-case results and totals, verified by reading the written file.
- `.identity.json`: installed file hashes at run initialization. These are installed
  identities, not proof of every DLL's loaded memory identity.

PASS requires the case's observed criteria. A command acknowledgement is never
substituted for a release, received RF signal, sustained track, or physical hold.
SKIP remains incomplete; failures/errors/unattempted cases prevent an overall
PASS. Timeouts are checked before accepting a late success. Cleanup/report errors
are terminal and cannot create an endless callback retry loop.

The first live bring-up found two host contracts absent from the original offline
stubs: `net.dostring_in` returns a string and `true` on success, and DCS file
wrappers can return no values from a successful write. Regression cases now
exercise both. The aborted initial recording is evidence of a harness failure,
not an aircraft failure or successful systems run. The fixture environment is
qualified before the long alignment phase so an unavailable mission bridge fails
promptly instead of waiting until the first radar actor case.

The next completed bring-up recording, `F22-All-Systems-20261030-021701`, contains
94 cases: 61 PASS, 10 FAIL, 17 ERROR and 6 SKIP. Its 7,022 sample rows agree with
the journal and final report. All three full ground INS alignments passed in DCS.
The result is **FAIL**, not an all-systems acceptance:

- Mission fixture calls used the wrong Lua environment, producing 17 harness
  errors and the TACAN fixture failure. The runner now qualifies the environment.
- All six COM tuning/preset cases exposed native RF offsets being rejected as
  invalid channels. The adapter now separates nominal and physical frequency.
- The radar DATA option was overwritten every update by MFD publication. DATA
  changes now occur on explicit page transitions or pilot control inputs.
- The altitude-hold check compared barometric and geometric altitude; its first
  failure cannot establish an aircraft hold fault. Subsequent checks must compare
  each altitude against its own datum and retain an independent physical drift bound.

These are observations from that recorded version; later source changes need a
new installed run. The report's independent replay validators are intentionally
incomplete and label predicates they do not implement as UNVERIFIABLE.

## Coverage limits

`tools/all_systems_coverage.py` inventories actual Python test methods and merges
the domain crosswalks. `all-systems-coverage.json` retains every unresolved entry.
An offline fault-injection, format/layout, ABI, or memory-lifetime assertion is
not converted merely by running a healthy cockpit workflow. These checks remain
necessary separately. Partial mappings name only the exercised live behavior.

Unsupported SAR/LPI/standard airtrack transmission and unobserved remote peer
delivery or jammer receiver effects cannot be counted as operational passes.
Radio tuning and physical signal reception are separate cases. Visual/audio
fidelity, terminal weapon impact, additional store types, and damage/recovery
boundaries require their own evidence; successful parameter checks do not prove
those outcomes. Consult the generated coverage inventory and actual run report
instead of treating the mission name as a claim of complete coverage.
