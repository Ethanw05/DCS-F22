# Moving-target ballistic response continuity

The actual queued Lua owner discarded a valid native response every fourth
20 Hz update when a 5 Hz GMT designation refreshed its sequence/coordinates.
The pre-edit test fails at update 4; its source hash and output are preserved in
`F22-Build/parity-20261029/navigation/ballistic-live-target/pre-edit.*`.

`NativeAGWeapons.cpp` passes aircraft pose, velocity, wind, weapon type and a
horizontal ground-plane altitude to native BombSight. Target north/east are
not inputs to that physical solve. The Lua owner now permits new horizontal
geometry only for a continuing live radar designation with unchanged native
epoch, request, kind, origin, delivery source and target-publisher epoch.
Observation time cannot regress. Current target coordinates are published with
the consumed response, while physical request/native timestamps stay original.
Station/type/mode changes, source expiry, invalid packets, changed association,
missing native responses and clock rollback still withdraw authority.

Guided AUTO receives native solutions at the requested plane and up to 50 m
above/below it, clipped to the existing 5–18000 m vertical solver domain.
`AG_Ballistic_Height.lua` interpolates between these native solutions solely for
the already estimated guided LAR. It rejects extrapolation, malformed/reversed
planes, mismatched response sequences and failed publication. New native
envelope writes check API return status and original parameter epoch; validity
is published last, with its own matching request sequence. A failed clear or
field write cannot authorize a new native solution.

The 50 m half-width is an explicit numerical policy, not radar accuracy or an
aircraft launch table. An independent vacuum oracle at heights 300, 1000, 6000 and
13716 m and speed 300 m/s measures less than 2.9 m horizontal interpolation error
across each bracket. This does not bound native drag-model error. Changes
outside the envelope cause a fresh solve; old cues are not held to hide loss.
Unguided AUTO instead requires the native trajectory's actual terrain first
intersection. Target altitude refresh does not substitute for that terrain
check, and the interpolation helper is never used for unguided release.

The existing guided release backend still requires exact equality between the
current delivery target, published solution target and native cached target.
No target-cache or physical release gate was relaxed. The final delivery read
also checks that geometry/provenance did not change during solution assembly.

Verification: 51 actual Lua owner cases pass, including 11 new moving-target,
height-boundary, stale-source, malformed-response and provenance cases. The
native owner passes 53 cases, including all 10 new envelope publication fields
failing and parameter retirement during publication. `/W4`, warnings-as-errors
and MSVC analysis pass. Both Lua files compile; lint reports no new findings.
The reproducible command is:

```
.venv/Scripts/python.exe docs/overhaul/parity-20261029/navigation/verify_ballistic_live.py
```

The added guided work is bounded at two extra native aim calls (three total).
Unguided trajectory work remains 16 calls. A 1000-request software-port benchmark
records timings in `native-tests.txt`; approximately 4 microseconds/request is
adapter/fake-oracle overhead, not actual DCS BombSight execution cost. Native
host performance and flight behavior remain simulator acceptance work.

Files: `AG_Ballistic_Computer.lua`, new `AG_Ballistic_Height.lua`,
`NativeAGWeapons.cpp`, new `test_ballistic_live_target.py`, expanded
`weapons_bomb_flight.cpp`, this report and `verify_ballistic_live.py`.
Existing long ballistic update/solve functions and bounded Lua allocations
remain legacy exceptions; added helpers are bounded and below 60 source lines.
The unregistered legacy `tests/test_overhaul_ballistics.py` could not run because
its removed `test_display_startup.py` fixture is absent; it is not counted as
verification. No DCS operation, commit or installation was performed by this lane.
