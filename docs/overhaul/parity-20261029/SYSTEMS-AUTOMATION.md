# Navigation, radio, countermeasure and flight-system tests

The existing opt-in flight-test hook now also recognizes
`Missions/F22-Systems-AutoTest.miz`. It selects a separate observation schema and
test-pilot sequence; no second hook registration, aircraft service or native/Lua
state owner was added. Normal missions remain inert. The test mission preserves
the air start and route from the convoy fixture but removes its convoy spawn
script. No weapon-release or radio-PTT command is sent by the systems driver.

Install both scenarios using `tools/convoy_flight_test.py --install <profile>`.
Restart DCS, open `F22-Systems-AutoTest.miz`, and enter the flight. The sequence
takes about one minute of unpaused simulation time, then pauses automatically.
Use the separate `F22_Convoy_Retest20261029` profile to preserve the user's original
normal-profile log and track. DCS authentication remains a manual startup step.

## Twelve checks and their evidence

- Navigation: valid ownship and waypoint solution, position within 100 m of DCS
  export, and displayed range within 0.1 NM of independent planar geometry.
- Waypoint next and restore: ordinary NAV commands must change the selected ID
  and return to the original target coordinates, retaining valid geometry.
- COM1, COM2 and COM3: tune to 306.000, 128.000 and 252.000 MHz. Each case requires
  fresh native readback at the requested frequency and unchanged other channels.
- Flare and chaff: request one of each through the EW owner. Both its inventory
  and independent `LoGetSnares` counts must decrease by one. An isolated cockpit
  counter change cannot pass; the flare case also checks unchanged chaff.
- FCS indication: fresh physical state and valid FCS mode must agree with the
  displayed mode. This checks indication ownership, not control-law accuracy.
- Altitude hold: use the ordinary altitude-hold command; allow five seconds to
  capture, then require 20 seconds engaged in altitude mode with DCS-export
  altitude within 60 m of the selected altitude.
- AP disconnect: the normal OFF command must produce a fresh inactive state.
- Radio restore: initial native frequencies are restored and checked again.

These tolerances are explicit regression limits, not real F-22 specifications.
Radio tuning is not a test of audio, RF propagation, encryption or remote PTT.
Countermeasure inventory acknowledgement does not measure decoy effectiveness.
IFF and datalink software tests do not prove remote in-game reception; those
still need a qualified peer scenario. No live IFF/Link 16 pass is claimed here.

An ordinary failed case is recorded and independent cases continue. Source
generation changes, time reversal, sampling gaps or an unusable bridge stop the
run with ERROR and release inputs. The reader brackets physical generation/stamp
and radio publication markers; invalid or torn observations are not accepted.
The hook samples at 10 Hz and the driver has fixed stage deadlines and bounded
channel loops. New Lua functions stay within 60 lines and CCN15, with zero lint
findings under the pinned Lua 5.1/Luacheck configuration.

## Reports and checks performed

Each run produces `Logs/F22-Systems-AutoTest-*.csv`, a result JSON with all twelve
case outcomes, and an installed-file identity receipt. Existing native loaded
identity logging is separate evidence. Missing cases remain NOT_RUN, never PASS.
The same `--analyze <result.json>` command independently verifies the CSV for
either scenario, including physical freshness, generation and clock continuity.

The initial broader software run passed 126 existing navigation/INS, altitude,
radio, CM/MWS, FCS/physical, GCAS, IFF and datalink cases, plus all 40 registered
native CTest targets. Nine new systems-runner cases test the full sequence and
reject request-only radio tuning, inventory-only CM changes, engaged-but-drifting
AP, wrong navigation geometry, stale physical data and generation changes.
Eleven existing convoy-runner cases protect the shared hook and old scenario.
No aircraft runtime source or DLL changed in this testing task.

Evidence is in `../F22-Build/convoy-retest-20261029/other-systems-*`.
Actual DCS execution is still pending login; offline checks authenticate the
test machinery and software behavior only, not a completed host flight.
