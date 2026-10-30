# Radar flight test

Launch DCS normally after this update. The test build is installed in the
existing F-22A mod; no separate aircraft selection or bindings are required.

Use a daytime airborne mission with two readily detectable aircraft ahead,
separated in azimuth and within ordinary radar range. Keep terrain masking and
extreme target maneuvers out of the first test so they do not obscure scheduling
behavior. This is a simulator functional check, not radar-range calibration.

1. Acquire and designate a target using the existing TWS or SAM workflow.
   Repeatedly adjust search azimuth/elevation and range for several seconds.
   Expected: the designated target continues receiving updates while within
   array coverage and detectable; search adjustments alone should not freeze it.
2. With two tracked aircraft, make one the primary priority target and turn so
   it leaves the array's modeled forward coverage while the other remains ahead.
   Expected: loss of the unreachable target does not stall updates on the
   reachable target. The unreachable target itself is not promised continued
   measurements.
3. Switch between A/A and A/G while tracks exist. Expected: available background
   A/A updates continue through the same array; no duplicate tracks or fabricated
   fresh measurements appear merely from changing pages.
4. Select SIL, then restore emission. Expected: SIL stops new radar observations;
   restoration requires new sensing rather than replaying a canceled dwell.
   Retained display history must not be confused with fresh weapon authority.
5. Re-slot once and reacquire. Expected: old-generation track/measurement
   authority does not carry into the new aircraft.

If something fails, retain the normal DCS log and note mission time, radar mode,
selected range, target bearing, and the exact control sequence. A short recording
of the radar display is useful for distinguishing normal signal/coverage loss
from an update that stopped during search manipulation.

The other previously installed systems remain available, including coordinate,
waypoint and A/G-radar designation paths. This update specifically changes radar
scheduling; it does not establish full advertised-mod parity or complete live
qualification of native IFF, datalink, SAR or terrain recovery.
