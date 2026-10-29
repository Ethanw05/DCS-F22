# Systems integration, 29 October 2026

This change integrates the completed software chains from the flight, navigation,
radar and defensive-systems lanes into the primary checkout. The user's
single-service requirement is recorded in [OWNERSHIP.md](OWNERSHIP.md).

## Implemented behavior

- [Flight controls](flight/README.md): one native coordinated pitch/nozzle
  protection owner, UA/TO/PA/EM indications and optional [automatic terrain
  recovery](flight/GCAS.md). GCAS starts OFF; the FCS page provides its control.
- [Navigation](navigation/README.md): coherent own-motion admission, route and
  designation validation, alignment/guidance lifecycle fixes, and existing
  waypoint/radar/GPS-to-GBU-39 integration regressions.
- [Three common AM radios](navigation/COM-CONTINUATION.md): native tuning,
  power, volume, selection, menu and PTT with one owned transmission lease.
  Encryption and frequency hopping are not implemented.
- [Radar](radar/README.md): 210/260 nm scale choices, complete adopted SAM and
  [VSR](radar/VSR.md) workflows, and removal of competing Lua association and
  velocity estimation. Signal/detection calibration is unchanged.
- [IFF](radar/IFF.md): one guarded native query/responder service with actual
  reply admission, pilot controls and teardown handling. Synthetic replies
  are removed. Unsupported native lifecycle/signatures withdraw availability.
- [Datalink](datalink/README.md): one DCS-native protocol and terminal. Standard
  ownship PPLI transmits once per second; native PPLI/air-track reports receive
  through the same path. The custom F22IFDL1 transport and controls are deleted.
- [Countermeasures](countermeasures/README.md): ten editable programs and fresh,
  deduplicated native missile-warning events feeding the sole dispenser runner.
  Manual-program and automatic-consent lifecycles remain distinct.

## Verification and installation evidence

The combined MSVC C++23 Release DLL builds, and all 35 registered native CTest
targets pass. New native owner targets use /W4 /WX /analyze; the full legacy
target retains its recorded warnings. All 54 changed runtime Lua files compile
as Lua 5.1. The final root suite passes 93 datalink, fusion, missile-warning,
countermeasure, FCS and terrain-recovery cases. Navigation passes 60 cases and
COM passes 26; lane reports retain overlapping coverage rather than claiming
an inflated unique test total. Radar/IFF details are in their lane reports.

The final DLL passes 19 actual-Lua/actual-DLL closed-loop terrain-recovery
scenarios under an explicit offline dynamics host, including power/terrain
loss, stale data, manual override and integration-step refinement. This is not
a DCS flight run or validation of production F-22 control laws.

Build, test, source/DLL identity and targeted installation manifests are kept
outside the checkout in `../F22-Build/parity-20261029`. The DLL identity export
matches the final native source and CMake cache. Installation copies only this
change's runtime Lua/default inputs and matching DLL; saved controls, HUD,
sounds and hooks are protected by the recorded hash comparison. No DCS process
is started or operated by this work. See `INSTALLATION.json` for completed
installation evidence and `final-identity.json` for the build identity.

## Remaining gaps to the advertised comparison

Full parity is not established. Standard radar-track transmission still needs
recipient identity/type enum semantics from an unpacked native consumer. No
guessed fields or parallel custom transport are supplied. Native submission
counters do not prove remote reception.

Operational SAR still lacks a qualified scene/render/image-resource chain;
outgoing LPI and dynamic external-load/bay RCS lack a qualified host consumer
contract. Satellite/chart maps lack a qualified render/camera lifecycle tied
to the existing navigation solution. [Native feasibility](radar/NATIVE-FEASIBILITY.md)
and [moving-map feasibility](flight/MOVING_MAP_FEASIBILITY.md) preserve the
research and exact missing contracts. No placeholder switch is counted as an
implemented capability. HMD/NVG are excluded as requested.

Live DCS IFF registration/re-slot cleanup, native datalink reception, radio
audio/PTT, cockpit presentation and aircraft handling still require the user's
controlled simulator test. Public sources and tests do not authenticate
classified F-22 performance or the estimated mod control/display policies.
