# Convoy retest: GBU-39 release consent

The closed user log from 29 October local / 30 October UTC contains 18 decoded
release presses. The Warthog JOY_BTN2 mapping sends command 10718/device 16, with
16.375 decoded to DOWN and 16.25 to UP. The first four attempts were MASTER SAFE;
later armed attempts include fresh target request 16, low bank and nearby
LAR-ready solutions. GBU-39/B is recognized as native type 547 with eight stores.
There are no `F22_AG_RELEASE` attempts or acknowledgements. The prior log did not
capture every release/cache/bay gate, so nearby telemetry is not claimed as an
exact instantaneous gate snapshot.

At 01:20:27.180 UTC the pilot holds release for 0.660 seconds. Native radar
designation sequence 234 advances to 238 while the same track request 16 remains
active. `AG_Stores:consent_current` previously required the original designation
sequence to remain equal. Every geometry refresh therefore cancelled consent.
The actual Combat/Weapon/Mark owner reproduction reaches only 0.50 bay travel
before cancellation; it cannot reach the 0.98 release gate. The pre-edit output
records all four initial regression cases failing.

Consent now follows the continuing live radar association: original native
epoch, request, kind, source and publisher epoch remain equal, and observation
time cannot regress. New observations update the program's delivery geometry
and retain their original observation timestamps. Publication happens before
the native guidance-cache check, so a cache for previous coordinates cannot
release the new point. New requests, source loss, epoch changes, fixed-target
changes and inventory generation changes still cancel. Recovery requires UP
and a fresh press. Assigned preplanned targets retain their existing rules.

The legacy 10026 release control now enters the same 10803 program path; it no
longer operates a separate release state that never starts an A/G program.
Saved input files and defaults were not edited.

The existing STORES status text now explains held-release conditions such as
MASTER SAFE, OPENING BAY, OUTSIDE LAR and WAIT GUIDANCE. These are alphabetic
labels in the existing text field; the new reason parameter is numeric and
separate. `AG_Release_Status.lua` reports gates only and has no release authority.
`F22_RELEASE_INPUT` records owner-side button processing;
`F22_AG_RELEASE_GATE` logs at most four samples/s while held, including actual
cache-match, backend, bay, solution-age and target provenance. Existing
`F22_AG_RELEASE_ACK` now includes requested and observed station counts. A native
event without an inventory decrement remains distinguishable from a completed
physical inventory change.

Verification: 58 actual Lua cases pass, including seven new retest-derived
release cases, existing SDB/weapon/handoff cases and ballistic continuity.
All three runtime files compile under Lua 5.1; lint has zero new findings and
five retained baseline findings. The new tests exercise encoded HOTAS routing,
bay delay, 5 Hz source updates, legacy release, source/request/epoch retirement,
missing native cache, reason text/log cadence and native-event plus 4-to-3 store
decrement acknowledgement. New code remains bounded; the long existing weapon
update function remains a legacy exception. Its Lua 5.1 upvalue limit was checked
by actual owner loading, not only lexical parsing.

Runtime files: `Cockpit/Scripts/Systems/AG_Stores.lua`,
`Cockpit/Scripts/Systems/Weapon_System.lua`, and new
`Cockpit/Scripts/Systems/AG_Release_Status.lua`. Test:
`tests/cases/test_convoy_release.py`. No native or ballistic code changed in this
lane. Original log identity, extracted attempts, pre-edit failure and final
checks/hashes are under `F22-Build/convoy-retest-20261029/`, with
`release-results.json` identifying the frozen runtime. No DCS operation,
installation or commit was performed by this lane; simulator replay is owned
by the parent integration task.
