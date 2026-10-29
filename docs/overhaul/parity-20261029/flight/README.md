# Flight-control coordination

The flight model now sends aerodynamic pitch and thrust-vector commands through
one bounded protection owner. Previously the elevator alone received load-factor
limiting and the nozzles alone received the high-angle-of-attack correction. A
limiter on one effector therefore did not govern the other.

`FlightControl.h` is called by the actual EFM before actuator integration. It
preserves the existing pilot axis response, automatic/manual trim ownership,
pitch/roll damping and actuator supplies. Its mode transitions are explicit:

- **TO:** ground start/touchdown through liftoff until the gear retracts.
- **UA:** airborne with retracted gear; the retained clean high-AoA envelope.
- **PA:** airborne gear extension; a lower shared pitch/AoA envelope, with gear
  hysteresis and a slewed protection boundary during transition.
- **EM:** missing air-data feedback or control resources. Valid motion with
  available actuators retains reduced direct commands without stale AoA feedback;
  absent motion, electrical power or actuator supply produces no new command.

AoA protection can request corrective pitch from both effectors beyond the
selected boundary. Pilot roll demand fades at high AoA while existing roll-rate
damping remains active. The inherited load-feedback reduction now reaches both
pitch effectors. All new control state resets with the EFM generation.

These are **mod simulation policies**, not recovered production F-22 control
laws. Clean/gear-down AoA references are inherited mod values. Transition rates,
soft-limit width, high-AoA roll attenuation and emergency gain are explicit
estimates. The existing normal-g conversion `ay/9.81 + 1` remains unresolved
against native gravity conventions; this change does not introduce a new G-command
feedback loop or claim neutral-stick 1-G regulation. Aircraft departure immunity,
post-stall recovery and handling calibration require actual dynamic validation.

## Indications and contract

The physical publisher supplies `EFM_FCS_MODE` (0 UA, 1 TO, 2 PA, 3 EM),
`EFM_FCS_LIMITER` (bit 1 AoA, 2 load, 4 degraded, 8 no control/invalid), and
`EFM_FCS_VALID`. `FCS_Indications.lua`, invoked by the existing Engine device,
reads these inside the physical envelope and checks independent World-clock
freshness through `Cockpit_Currentness`. Invalid, torn, stopped or old-generation
data withdraw the indication. The existing FCS page shows static mode/limiter
labels in its unused right-hand area; all existing surfaces and gauges remain.

## Sources read and limits

- [R125: Gordon, MIT F-22 Flight Controls slides, pp4–5](https://ocw.mit.edu/courses/16-687-private-pilot-ground-school-january-iap-2019/47ccc87f2f60e12f3ed22e7f0d176d6a_MIT16_687IAP19_LecF-22.pdf): landing/refueling modes, limiters and pilot-command concepts. The slides give no executable production laws, gains or envelope. Course record is IAP2019; slides carry 1/30/20.
- [R09: Brower, Avionics Handbook chapter32](https://www.helitavia.com/avionics/TheAvionicsHandbook_Cap_32.pdf): historical integrated architecture and fault/reconfiguration context, not flight-control coefficients.
- Collected `HIGH_ALPHA_CONTINUITY.md`, `physical-profile-decisions.md`, and
  the current physical/aerodynamic audit were reread. Their distinctions between
  numerical correctness, simulation estimates and aircraft evidence are retained.

## Verification

`tests/native/flight_controls.cpp` exercises the actual owner through 9,250
assertions: ground/air spawn, liftoff, approach, gear noise, go-around, reset,
positive/negative load relief, shared pitch/nozzle limiting, both high-AoA recovery
directions, transition continuity, invalid clocks/commands, resource loss and
restoration, and the finite command envelope. MSVC C++23 `/W4 /WX /analyze` passes.
Lizard reports no function above CC14 and a maximum 30-line function in the new
owner. No instrumented branch-coverage tool was available in this lane; the
explicit case matrix is not represented as an exhaustive coverage percentage.

Six Lua5.1 tests load the actual read-only adapter, Engine device and FCS page.
They cover valid zero, all modes, limiter priority, independent-clock expiry,
rollback/new generation, torn data, malformed fields and static indicator gates.
The actual Lua, shipped font and textures were rendered with synthetic data and
visually inspected; this is not a DCS screenshot. Evidence and the preview script
are under the external `F22-Build/parity-20261029/flight` directory.

The root integration owner records the combined DLL build, actual-DLL callback
tests, installation and remaining flight checks. This lane does not operate DCS,
modify saved controls, change HUD styling or replace recorded sounds.

The subsequent optional automatic recovery chain, source boundaries, ownership
table, pilot controls and actual-DLL closed-loop evidence are documented in
[GCAS.md](GCAS.md). It is OFF by default and uses the same native flight-control
and actuator owners; Lua provides terrain evidence and indications only.
