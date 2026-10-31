# Sunbeam flight-log review - 31 October 2026

Read-only diagnosis; no flight-model, datalink or navigation behavior changed.
The debrief explicitly identifies Operation Sunbeam - F22 Solo.miz. Mission
elapsed time is 1231.177 seconds (20 min 31 sec). Log wall-clock timestamps are
UTC; the reviewed flight began around 03:35:48 America/Denver.

## Automatic waypoint turns

The trim CSV confirms NAV lateral autopilot (roll mode 3) engaged at 57.885 s.
Nav AUTO was enabled at 54.486 s. This was not simply a failure to select AUTO.

The three recorded automatic waypoint changes all report cause=CAPTURE:

| Elapsed s | Waypoint change | Groundspeed m/s | dcs.log line |
| --- | --- | --- | --- |
| 60.882 | 2 to 3 | 310.454 | 5951 |
| 745.932 | 3 to 4 | 501.839 | 52664 |
| 1184.334 | 4 to 5 | 512.886 | 77663 |

Nav_Computer.solution sequences only within 0.3 NM (555.6 m), or after passing
within its cross-track/range bounds. Nav_Guidance follows the current inbound
course; its 25-second lookahead corrects cross-track error, not upcoming turns.
No next-leg turn anticipation is implemented. The observed late turns agree
with that implementation. At 502 m/s, the capture radius represents about
1.1 seconds of travel. At the end, cross-track error on the new leg exceeded
20 km. These are actual observations, not a proposed turn-radius calibration.

## Datalink and cyan flight membership

Every logged admitted datalink PPLI observation has flight=0. The current native
adapter marks flight membership only if a received PPLI sender has matching
aircraft type and the same non-null native group pointer. Cyan is explicitly
reserved for flight affiliation 3. The data reaching fusion therefore did not
qualify for cyan; this is not evidence of a palette-only defect.

The log does not identify every received sender by callsign. It does not prove
whether the F-22 wingmen sent no PPLI, their messages failed decoding, or group
membership lookup failed. That distinction requires sender/type/group evidence;
painting all friendly reports cyan would conceal it.

Reception continued during most of the sortie: rx 116 at 120 s, 677 at 600 s,
1068 at 1080 s. Diagnostics report zero rejected and capacity-dropped/evicted
reports, but those counters do not cover every early decoder return. Some
individual PPLI sources expired earlier while others continued. Earlier losses
cannot all be attributed to the end-of-flight crash.

## Separate launch-path crash and terminal freeze

At elapsed 1204.901 s, pickle-down is logged (line 78559). At 09:55:53 UTC,
DCS records C0000005 ACCESS_VIOLATION (78567), with an F22 frame at RVA 0x5e7a7
and CockpitBase avSimpleWeaponSystem::launch_station/l_launch_station
(78571-78573). The log later resumes after an antifreeze warning.

After 1206 s, PPLI submitted freezes at 1206 and received messages at 1153;
last-submit age also freezes at .300, despite advancing navigation/fusion clocks.
The remaining reports age out and fused track count reaches zero at 1230 s.
This supports a native callback/publication stall following the exception,
not a normal all-aircraft radio-range loss. Exact crashing instruction and
loaded binary identity still require symbol/dump correlation; no root-cause
claim about a specific native function is made here.

## Fuel evidence

All four aircraft started at 8200 kg with unlimited fuel disabled for COLT.
Debrief final quantities:

| Aircraft | Mission ID | Fuel kg | Approx. lb | Separation from player NM |
| --- | --- | --- | --- | --- |
| COLT 1-1, player | 7 | 6169 | 13600 | 0 |
| COLT 1-2 | 8 | 1639 | 3613 | 47.3 |
| COLT 1-4 | 9 | 1994 | 4396 | 46.2 |
| COLT 1-3 | 10 | 1773 | 3909 | 54.4 |

The player consumed 2031 kg, about 4478 lb (24.8% of starting fuel). The AI
consumed substantially more; the player's fuel was not actually full at mission
end. These logs do not record the numeric cockpit fuel display, so a display
mismatch remains unproven. AI and player consumption use different models;
no arbitrary burn-rate multiplier was applied. The player was also far ahead
of the wingmen by the final snapshot.

## Evidence identity

Source directory: Saved Games/DCS/Logs. Hashes preserve which files were reviewed:

- `dcs.log`: `01f64d9686caa5f0ab299ff0e089cc9c400b94d8f156987e8a1d5b5b8c8ab0eb`
- `debrief.log`: `93d53a29918b69c16bf5c57f8a249ac88e2fb037d698a4313a441887d7430ab1`
- `trim-20261031-033548-74.csv`: `f5ae9913de7ee931bb5809500fe3ac38448b8410a1f010544cb0cde67a4e84db`
