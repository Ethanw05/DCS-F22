# Opt-in DCS convoy flight test

`tools/convoy_flight_test.py --install <Saved Games profile>` installs a dedicated
`Missions/F22-Convoy-AutoTest.miz` and the [systems test](SYSTEMS-AUTOMATION.md),
one shared hook and five scenario helpers. It derives the
mission from the corrected convoy mission and adds an independent DCS weapon
event observer. Existing cockpit/native code and existing hooks are untouched.
The hook is inert outside these two mission filenames and requires an F-22A player.
Restart DCS after installing the hook, then open the automation mission and Fly.

The test pilot sends the ordinary HOTAS, MFD, radar cursor, master-arm and
altitude-hold commands. It never sets cockpit parameters, invents contacts,
assigns world-object identities, forces a weapon launch or changes the flight
model. Cursor steering uses the displayed radar returns. Ground-truth convoy
diagnostics remain separate from the sensor and test pilot.

The bounded sequence is:

1. Warm up for five seconds; select A/G AUTO, primary radar/SOI, GMT, altitude
   hold and MASTER SAFE.
2. Require at least five associated observations younger than one second for
   two continuous seconds, within a 50-second search deadline.
3. Slew to a displayed return and designate through the normal radar command.
   Slewing is limited to 25 seconds and acquisition to five seconds.
4. Require 20 continuous seconds on the same native track/request/epoch, with
   valid association/designation and observation age at most 0.75 seconds;
   require at least 30 distinct observation updates. Loss fails the test rather
   than silently reacquiring another vehicle.
5. Hold release for one second with MASTER SAFE and verify no store decrement
   or player SDB shot event. Release the button, arm, then hold for up to 25 seconds.
6. PASS requires both decreased SDB-group inventory and a DCS `S_EVENT_SHOT`
   whose initiator is the player and whose weapon type identifies GBU-39.
   Native launch requests or acknowledgements alone cannot pass. Cleanup
   releases the inputs and safes the weapon system, then pauses the test mission.

These are regression acceptance limits, not claims of classified radar
performance. The test checks detection of at least one convoy, sustained
tracking and physical separation. It does not certify detection of all forty
vehicles, weapon impact accuracy, or every designation source.

Each run writes a unique `Logs/F22-Convoy-AutoTest-<time>-<index>.csv`, `.json`
and `.identity.json`. The CSV contains model/sample time, track identity and
validity, contact counts, speed and association rejects, cursor and target
coordinates, release inhibit reason, solution/LAR/cache/bay state, inventory
and mission-observed shot count. The identity receipt pins installed test
files, mission, DLL and affected cockpit files as measured at installation;
it is not proof that a DLL was loaded. DCS's existing native identity log is
still the loaded-build evidence. No original user recording is overwritten
when using the separate `F22_Convoy_Retest20261029` write profile.

Use `tools/convoy_flight_test.py --analyze <result.json>` to independently check
the CSV against the reported verdict. FAIL or ERROR returns a nonzero process
exit code. Missing/invalid telemetry, callback failure, time reversal, missing
shot events or an interrupted mission cannot become a PASS. A loading screen
or login prompt produces no flight verdict at all.

Hook work is limited to 10 samples/second, 64 contact/display rows per sample,
one bounded control sequence and at most five seconds of continuous bridge
errors. CSV writes occur in the test GUI hook, not aircraft physics callbacks.
All test Lua compiles under Lua 5.1. Focused driver, reader, hook, mission event
and verdict tests cover false passes, invalid snapshots, source loss and
unavailable bridges. This offline verification validates the runner; only a
completed DCS run supplies flight evidence.
