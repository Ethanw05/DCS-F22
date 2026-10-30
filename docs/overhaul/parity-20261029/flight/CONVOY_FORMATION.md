# Convoy road formation and flight diagnostics

The installed `F-22A_Convoy_Stress_40.miz` contained an inline spawn script,
with no corresponding source mission or generator in the repository. Its unit
loop placed vehicle `j` at road arc distance `(j-1)*55` metres: the leader was
rearmost and every follower was ahead. On explicit straight-road ports, executing
that actual archived script gives leader-relative forward offsets
`0,+55,+110,+165,+220 m`. This establishes a mission formation defect, not proof
of the DCS AI's subsequent speed or a diagnosis of radar detection behavior.

`tools/missions/convoy_stress.lua` now owns the mission-only formation:

- Clean and validate the returned road polyline, normalize reversed endpoint
  ordering, remove duplicate points, and bound the route at 4096 vertices.
- Place the leader 220 m along the road and the four followers 55 m apart behind
  it. Interpolate along road arc length; each vehicle faces its local outgoing
  road segment, including exact corners.
- Start the group and route at the leader's actual position. Skip consumed road
  vertices, so reversing the formation does not introduce a turn-back waypoint.
- Reject a road shorter than 320 m or malformed/nonfinite coordinates; report
  failures instead of stacking vehicles at an exhausted endpoint.
- Preserve the original eight seeds, five vehicle types, commanded speeds,
  coalition, IDs and ROE. Spawn each group once.

Executing the generated mission's actual embedded action gives offsets
`0,-55,-110,-165,-220 m`. Nine Lua 5.1 cases exercise straight/cornered/reversed
roads, exact vertices and duplicate points, route-prefix removal, short and
invalid paths, failed host spawning, exact embedded-source identity, diagnostic
truth availability and timer expiry. This is offline Lua/host-port evidence;
actual DCS AI movement remains a fresh-flight check.

## Mission-only truth log

Every two seconds, for at most 30 minutes/900 callbacks, `F22_CONVOY` reads the
spawned units through `Unit.getByName`, `isExist`, `getPoint` and `getVelocity`.
It logs observed/missing counts, minimum/maximum measured speed in m/s, and the
nearest horizontal spacing in metres across the observed vehicles. Missing or
invalid samples are unavailable (`-1` for aggregate values with no observations),
not healthy zero speed. For the first 60 seconds it also logs eight compact group
lines containing each unit's X/Z position and measured speed. Names are retained
only for successfully spawned groups.

This instrumentation does not publish radar contacts or modify aircraft sensor
inputs. Its bounds are 40 unit reads and 780 pair distances per callback, plus
eight optional detail lines; temporary tables/strings are bounded mission-time
diagnostic allocations. All Lua functions remain below the 60-line target.
Luacheck 1.2.0 reports zero findings with explicit mission globals. Lizard's Lua
estimate peaks at CCN14 in diagnostics (finite/time/sample validity branches),
below the required review limit15; this exceeds the preferred10 and was reviewed
for bounded work and explicit unavailable states.

## Generation and preservation

`tools/build_convoy_stress.py` updates only the runtime trigger action and its
mission-editor script text. It round-trips the Lua mission, asserts every other
mission field is unchanged, and preserves all other ZIP members byte-for-byte.
The generated source is `Missions/QuickStart/F-22A_Convoy_Stress_40.miz`.

```powershell
& .\.venv\Scripts\python.exe .\tools\build_convoy_stress.py --source .\Missions\QuickStart\F-22A_Convoy_Stress_40.miz --output .\Missions\QuickStart\F-22A_Convoy_Stress_40.miz --report ..\F22-Build\parity-20261029\flight\convoy\build.json
$env:PYTHONPATH = '.\tests;.\tests\cases'
& .\.venv\Scripts\python.exe -m unittest test_convoy_formation -v
```

The external `F22-Build/parity-20261029/flight/convoy/` directory contains
`original-evidence.json`, `formation-reproduction.json`, `build.json` and
`verification.json`. The original track and log were only read; hashes remained:

- `LastMissionTrack.trk`: `798b0c09ba2b62fdfd2f3f6a5c06158c64b3309374f559f1d2b4ed155cbbceb1`
- `dcs.log`: `464a7251da259e8b85e67187118b4491245b6b8016beacf74955f628a64ac511`

The source mission SHA-256 is
`2efbadd246bf712ceefb5bc1877f06513fedefa2c7e673c3a646c7f4222f3aad`;
the embedded Lua source is
`df596657a54a182e94ac4cb582e419d53786470a3887bc7f5f9d4a3477d0a9d2`.

No installation, simulator launch or replay occurred in this lane. The parent
owns installation. A fresh mission run is required to evaluate the correction:
the existing track embeds the old mission and old ahead-of-leader placement.
Normal-profile replay can also replace log/last-track outputs, so this lane did
not attempt it while those files remain the user's original flight evidence.
