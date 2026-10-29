# Optional automatic recovery

The selected simulation profile now supports automatic recovery, with the pilot
selection **OFF at every spawn/reset**. On an FCS page, bezel 6 toggles GCAS at
the native owner. `GCAS ARMED`, `GCAS ROLL`, `GCAS PULL`, and `GCAS RESET` are
native status readbacks. After completion, override, or loss of required evidence
or supplies, RESET requires an explicit OFF then ON. Power restoration cannot
re-engage it. This is an estimated mod controller within a restricted envelope,
not recovered production F-22 software or a guarantee of terrain clearance.

## One authority per responsibility

| Responsibility | Owner | Boundary |
| --- | --- | --- |
| Pilot bezel press/release | Existing MFD router → Pilot_Warning_System | One native 11760/value 1 toggle per press; releases and held repeats do not toggle. |
| Terrain sampling and trajectory evidence | Existing Terrain_Escape, called by Pilot_Warnings | Same terrain/segment provider and existing prediction; no second terrain sampler or Lua actuator controller. |
| Evidence transport | GCAS_Terrain → VehicleBus → GcasTerrainPacket | Schema 1, odd/even sequence, original prediction World time, physical generation, original N/U/E pose and velocity. Copying cached evidence never renews age. |
| Recovery state and requested axes | Native GcasController in the physics owner | Selects roll-to-level then flight-path/pitch-rate recovery; immediate pilot and failure precedence. |
| Autopilot/autothrottle | Existing native Autopilot | Disconnected and output cleared before effector allocation whenever GCAS is active; never resumes automatically. |
| Automatic trim | Existing native trim integration | Frozen during GCAS; retained equilibrium trim remains part of the existing physical control chain. |
| Limiters and actuators | FlightControl plus existing actuator owners | GCAS requests traverse the same AoA/load limits, slew rates, hydraulic supplies, aerodynamic surfaces and nozzles. |
| Display | FCS_Indications → existing FCS page | Read-only; physical coherence and independent World freshness. Legacy MFD FCS_MODE/FCS_STATE handles are unused storage, not another control service. |

The native packet reader accepts at most 250 ms of original evidence and a 50 m
pose-continuation discrepancy; it independently checks finite values, units,
schema, sequence, validity and generation. Torn, withdrawn, teleported, old or
malformed evidence releases authority. Predictor caches now refresh on physical
generation changes and retain the pose that produced their geometry. The
advisory terrain warning and audio behavior remain independent and unchanged.

## Explicit simulation policies

An armed controller reacts when the **current trajectory** intersects terrain
within ten seconds. It does not mistake the advisory director's later
both-recovery-paths-intersect condition for a suitable automatic engagement point,
and it does not treat the predictor's assumed six-G recovery as achieved aircraft
performance. It uses measured inertial flight-path angle and body rates; it does
not add a normal-G command loop around the unresolved native AY convention.

It rolls toward level while bank exceeds 10 degrees, then tracks a 12-degree
flight-path target with bounded pitch-rate demand (maximum 0.35 rad/s). Command
gains, trigger horizon, one-second clear-climb handoff and fifteen-second maximum
intervention are mod estimates. Existing control protections retain authority.
Pilot pitch, roll or pedal input above 0.18, manual trim, AP disconnect or override
release recovery. No throttle increase is commanded.

Eligibility requires airborne/gear-up state, healthy physical/air-data evidence,
essential power, both hydraulic supplies above 0.8 normalized authority, intact
wings/tail, CAS 100–400 m/s, bank within approximately 80 degrees and pitch within
approximately 60 degrees. Ground, gear extension/takeoff/approach configuration,
damaged controls and out-of-envelope operation inhibit it. These restrictions are
not claimed as real F-22 limits. Inverted flight, extreme dives, terrain outside
the finite corridor/horizon, unqualified scene obstacles and low-energy recovery
remain outside the demonstrated cases.

## Original sources reviewed

- [AFTC history of the 18 July 2013 F-22 test](https://www.aftc.af.mil/About-Us/History/On-This-Day-in-Test-History/Article-Display-Test-History/Article/2225358/july-18-2013-sky-automatic-ground-collision-avoidance-system/): establishes the historical F-22 test and the general navigation/terrain/performance/override concept. Its generic five-G example is not adopted as an authenticated F-22 control law.
- [USAF 16 November 2018 F-35 test report](https://www.af.mil/News/Article-Display/Article/1692584/f-35s-begin-auto-gcas-test-flights/): references preceding F-16/F-22 experience and emphasizes trajectory, pilot-input, compatibility and nuisance testing. It does not provide production gains or prove universal F-22 fleet fit.
- Collected TERRAIN_WARNING_HANDOFF, current Terrain_Escape source and terrain
  audit requirements were reread. The old handoff describes an earlier predictor;
  the runtime two-path predictor is the implementation used here.

The old collected AFTC/ACC URLs returned HTTP 403 on this pass; the current AFTC
history path and official AF.mil republication supplied the source passages.

## Verification and remaining host qualification

`tests/native/gcas.cpp` tests actual controller and packet admission, including
default OFF, both bank directions, roll/pull sequencing, positive handoff, timeout,
pilot cancellation, stale and torn data, source withdrawal, epoch/pose mismatch,
invalid numbers, restoration without replay and deliberate rearm. MSVC C++23
`/W4 /WX /analyze` passes. New native headers stay below CC15; no instrumented
branch-coverage percentage is claimed.

`tests/cases/test_gcas_terrain.py` loads the actual warning device, predictor,
publisher and MFD route. Five tests cover original cached source age/pose,
generation refresh, clock expiry, ground/gear/FCS/power invalidation, press edges
and actual primary-MFD menu → FCS → bezel 6 → warning owner → native toggle.
Six FCS indication tests cover the actual Engine invocation, mode/status page
declarations, all GCAS status readbacks, coherence and independent-clock expiry.

`tests/native/gcas_dynamics.py` loads the explicitly supplied actual aircraft DLL
with the existing CockpitBase/World ABI ports, then runs the actual warning Lua
against analytic terrain. Its explicit six-DOF rigid-body host integrates the
DLL's forces and moments. Nineteen scenarios pass: nine combinations of
120/200/350 m/s and -60/0/+60 degree bank from a 20-degree descent at 1000 m,
pilot pitch/pedal/trim/override pulses, stale/invalid terrain, electrical loss and
restoration, competing AP/AT requests, timestep refinement and the alternate
body-AY hypothesis. Active GCAS assertions require AP/AT outputs off and the
automatic trim integrator inactive. Nominal cases clear the protected flat
terrain and release without replay; the 200 m/s banked timestep comparison is
within one metre of minimum altitude.

The rigid-body port assumes fixed 25,000 kg mass, diagonal moments of inertia
100,000/150,000/200,000 kg m², constant sea-level atmosphere and no wind. It is
meaningful closed-loop software evidence, not DCS flight acceptance, coefficient
calibration, scene-obstacle coverage or proof of collision avoidance in arbitrary
terrain. Remaining host checks include steep/mountainous terrain, actual command
and terrain scheduling, damaged/low-energy conditions, mass/configuration
variation, nuisance rate, and native indication/override behavior.

The six-panel preview uses actual Lua/font/textures and synthetic states; it was
visually inspected. External evidence lives in `F22-Build/parity-20261029/flight`.
The root owner captures the final rebuilt DLL identity, reruns dynamics against
that DLL and records installation. The obsolete legacy terrain-owner script
cannot run because its test_display_startup dependency was previously removed;
it is not counted as a pass. The independent current-owner tests above run.
