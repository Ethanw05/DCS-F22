# Cockpit live execution ledger

Session: `F22-All-Systems-20261030-031006`. Evidence checkpoint: final journal/report through model time 3407.174; independently analyzed BALT telemetry through 3236.914. The flight ended and the observer finalized overall FAIL: nine scoped PASS cases and one ERROR. This is not an all-systems acceptance result.

## Recorded cases

The operator used actual mouse cockpit controls for these nine cases. Journal verdicts are operator-scoped; independently inspected telemetry is listed below. No normal MFD-key case was recorded. The heading-selection case ended ERROR as listed below.

| Case | Model-time interval | Recorded outcome and scope |
| --- | --- | --- |
| `cockpit.nav.ufc_tacan` | 335.690–595.941 | PASS: physical NAV, option 1, keypad 111, option 1 commit; ENTERED and fresh native applied channel 111. Tuning only; RF reception not tested. |
| `cockpit.mfd.left_pages` | 610.646–1508.612 | PASS: left MENU/STORES/EDIT/QTY 2/ENTER, MS/FT/MS units, DONE persistence, MENU/NAV and TACAN/ILS source selection. Other pages and weapon release excluded. |
| `cockpit.nav.normal_alignment` | 1530.186–2118.253 | PASS: physical UFC NORMAL, full 480-second progression, readiness revoked and recovered with matching native generation. |
| `cockpit.nav.retained_alignment` | 2129.350–2269.600 | PASS: physical UFC RETAINED, full 90-second progression, readiness loss and recovery. |
| `cockpit.nav.training_alignment` | 2285.675–2366.148 | PASS: physical UFC TRAINING, full 30-second progression; operator saw ADI ATT DATA then restored attitude/heading. |
| `cockpit.nav.gins_references` | 2389.499–2554.858 | PASS: mouse UFC NAV/HUD/SFG source changes and restoration to NAV 1, HUD 1, SFG 2. |
| `cockpit.nav.mfd_route_controls` | 2581.914–2922.447 | PASS: mouse NAV WYPT, NEXT WP2 to WP3 with coordinate-consistent range, PREV to WP2, AUTO then restored MAN. Selection only; airborne sequencing and designation excluded. |
| `cockpit.ap.attitude_hold` | 3015.641–3150.416 | PASS scoped to mode selection only: physical AP/U1 engaged roll/pitch 1, second U1 returned both to 0. Quantitative attitude hold accuracy was not verified. |
| `cockpit.ap.baro_hold` | 3164.456–3269.107 | PASS: physical AP/U3 capture; 72-second continuous active pitch mode 2 observation, initial undershoot followed by barometric/geometric settling. BALT left engaged for subsequent independent roll-mode test. |

| `cockpit.ap.heading_select` | 3290.121–3407.174 | ERROR: `export_unavailable` after the flight ended. A pending operator END/SKIP request was not acknowledged and is not the verdict. |

Air reslot occurred within the same mission and reset transient cockpit state (quantity 1, TACAN 1, GCAS 0); those resets are not pilot restoration actions.

## Independent sample checks

TACAN requested/applied channel changed from 1 to 111. At 556.122 the UFC scratch text was ENTERED, native radionav valid was 1, source stamp was 556.121, sequence 55612, and radionav/physical generations both 1. Ending sample 595.941 still reported 111 with current native sequence 59594. This verifies tuning receipt, not beacon reception.

Left STORES selected/presented format was 6 at 620.760; EDIT view 1 at 660.863. QTY entry field 1 was active at 690.773, scratch text was `2_` at 713.710, and the first observed committed quantity 2 was at 762.966 with ENTERED, entry field 0 and error 0. Interval mode changed 0 to 1 at 1116.217 then back to 0 at 1131.963. DONE at 1152.738 retained quantity 2. MENU was observed at 1177.704, NAV format 7 at 1202.567, navigation source 1 at 1242.762 and source 2 at 1270.336. Initial quantity 1 and navigation source 0 were not restored within that case.

| Alignment | First reset sample | First position/INS ready sample | Elapsed from inferred alignment start | Samples reset through ready | Largest sample gap |
| --- | ---: | ---: | ---: | ---: | ---: |
| NORMAL, kind 0 / total 480 | 1578.805, progress 0.054 | 2058.770, progress 480 | 480.019 s | 4637 | 0.110 s |
| RETAINED, kind 1 / total 90 | 2140.974, progress 0.024 | 2230.971, progress 90 | 90.021 s | 870 | 0.107 s |
| TRAINING, kind 2 / total 30 | 2285.776, progress 0.048 | 2315.739, progress 30 | 30.011 s | 290 | 0.107 s |

In each alignment window, GINS valid remained 1; GINS and physical generations both remained 1; weight-on-wheels and main power remained 1. Maximum GINS world-source age was 0.009 seconds. Position/INS readiness was zero at each reset and one at the listed completion. TRAINING navigation valid recovered at 2315.844, one sample after position/INS ready; these are separate observations. NORMAL horizontal displacement was at most 0.001086 m and RETAINED at most 0.000200 m over their windows. These checks demonstrate the implemented stationary simulated alignment workflow. Durations are project estimates, not authenticated F-22 parameters.

GINS references were NAV/HUD/SFG 2/1/2 at first case sample 2389.599, 2/2/2 at 2407.925, 2/2/1 at 2465.720, 1/2/1 at 2487.623, 1/1/1 at 2509.196, and restored 1/1/2 at 2531.254. GINS valid was 1 at every listed transition. The first NAV-to-2 edge preceded the first sampled row of the case, so that edge relies on operator observation; subsequent accepted states are directly logged.

Route controls changed NAV source 2 to WYPT/source 0 at 2604.740. NEXT changed waypoint 2 to 3 at 2628.106, with displayed 21.5975104494 nm and independently calculated horizontal coordinate distance 39998.589352 m (conversion agrees within 0.001 m). PREV restored waypoint 2 at 2658.385. AUTO first sampled 1 at 2900.550 and restored 0/MAN at 2909.553. This verifies selection and the displayed range computation, not automatic airborne waypoint sequencing or target designation.

## Airborne AP observations

ATTITUDE HOLD mode selection was accepted through normal mouse AP/U1 controls and returned to off through U1. Two fast right-clicks on AP did not produce a disconnect sequence increment or a changed selected mode; no received-input evidence was present, so this is not a confirmed code defect. The read-only observer lacks quantitative pitch/roll fields. The current trim CSV `Logs/F22-Trim/trim-20261030-031151-142.csv` was zero bytes when inspected; it supplies no additional attitude evidence.

BALT first appeared active with pitch mode 2 at 3164.666, capturing 20341.9459082 ft; roll mode remained 0. Through 3236.914 the target did not change, barometric altitude was valid, and ALT snapshot/physical generations both remained 2. Maximum adjacent sample gap was 0.118 seconds. Compare the capture against barometric feet, and analyze exported geometric metres separately.

| Time since first engagement | Observed model interval | Barometric error versus capture | Exported geometric altitude range |
| --- | --- | --- | --- |
| 0–10 s | 3164.666–3174.597 | -119.02 to -5.53 ft, ending -73.93 ft | 34.743 m |
| 10–20 s | 3174.702–3184.616 | -72.96 to -27.59 ft | 13.935 m |
| 20–40 s | 3184.719–3204.656 | -27.45 to -12.83 ft | 4.530 m |
| 40–60 s | 3204.759–3224.594 | -12.80 to -10.69 ft; RMS 11.24 ft | 0.653 m |
| 60–72.248 s | 3224.698–3236.914 | -12.46 to -10.82 ft | 0.514 m |

These samples establish initial undershoot followed by physical settling for this BALT engagement, rather than only a selected-mode indication. They do not validate every autopilot mode, wind condition or capture maneuver. The operator subsequently closed this BALT case PASS at 3269.107 with the stated scope and retained engagement. Later flight loss does not extend this bounded hold result to the rest of the flight.

The operator reported that ATTH had been toggled off before BALT, leaving roll mode 0 while pitch mode 2 held altitude. Roll was therefore uncontrolled during later page work; the flight subsequently left the AP operating envelope and ended. The old observer did not record pitch/bank, so the reported progressive bank cannot be reconstructed quantitatively from these snapshots. This fixture setup must be corrected on the next flight: engage ATTH, verify roll/pitch 1, then select BALT and verify retained roll 1/pitch 2 before prolonged page work. Preserve controller behavior. Next-run read-only telemetry now includes official `LoGetADIPitchBankYaw()` radians with explicit availability/validity/reason and observation time; this source change was offline-tested and is not retroactive evidence for this flight.

## Additional observed page interactions

These occurred while NORMAL alignment was the active journal case. They are additional observations, not separate complete system passes.

| Model time | Observation |
| ---: | --- |
| 1631.064 | Left selected/presented format 8: ENG. |
| 1678.854 | Left format 9: FCS; GCAS enabled 0 and state 0. |
| 1704.197 | GCAS enabled 1, native state 5, displayed state 5, display valid 1. |
| 1731.350 | Left MENU format 0. |
| 1958.239 | Left FUEL format 10; GCAS still enabled 1, state 5. |
| 1975.173 | CHECKS format 12, view 0: START. |
| 1991.529 | CHECKS view 1: TAXI. |
| 2002.497 | CHECKS view 2: T/O. |
| 2011.509 | CHECKS view 3: LAND. |
| 2020.618 | CHECKS view 4: STOP. |
| 2032.199 | CHECKS view 5: FAULTS. |
| 2090.356 | IRST format 14. |

The operator visually confirmed these pages in the parent UI session. No screenshot artifact paths are claimed here. GCAS state 5 means Released (`EFM/source/GcasController.h`), not Armed or a terrain recovery. Toggle/native/display agreement is observed; actual collision avoidance and restoration to disabled remain untested in this mouse run.

## Keyboard access checkpoint

The user subsequently authorized normal keyboard bindings for MFD buttons. Future cases must distinguish normal MFD-key operation from mouse hit testing. Neither method authorizes hidden device injection.

The installed profile `Saved Games/DCS/Mods/aircraft/F-22A/Input/F-22A/keyboard/default.lua` lines 295–314 exposes MFD Center OSB 1–20 with command IDs 10111–10130, but assigns no `combos`. Installed `control_cleanup.lua` does not alias or assign these commands. The normal-profile `Saved Games/DCS/Config/Input/F-22A/keyboard` directory was empty when inspected. Thus all 20 center OSBs were unassigned at this checkpoint; there is no verified default key to press. Any later DCS Controls UI assignments must be recorded separately.

Read-only keyboard investigation found no disable/lock call in the installed hooks or normal profile configuration inspected. `dcs.log` records `INPUT created [Keyboard]` at 09:09:56.989; installed `Config/Input/UiLayer/keyboard/default.lua:19` binds Esc to End mission, and the saved profile has no UiLayer override directory. The observer frame path returns before automated input dispatch. Other installed control hooks are gated to different mission filenames; the trim hook is passive. The operator reported Escape twice produced no visible response, preventing entry to Controls. These source checks do not establish why physical keyboard automation was not accepted; no Windows focus or injection diagnosis is asserted. No binding changes were performed.

## Remaining test cards

- All four MFDs: menu, page selection, focus and page-local functions; record mouse versus normal MFD-key input separately. Current left-page subset does not cover every page or center/right/primary hitboxes.
- Navigation: remaining waypoint/markpoint/edit/designation/route/arrival/course/GPS workflows; native COM tuning and actual RF reception, TACAN/ILS reception require their own observations.
- Flight/FCS/AP: normal cockpit selection and physical hold/disconnect evidence, with barometric versus geometric altitude kept separate. Ground page readbacks alone do not validate flight control laws.
- CM/ECM: programs, inventory effects, native receipt and observed emission/effect as separate assertions. ECM toggle or acknowledgement alone does not establish jamming effectiveness.
- RWR/MWS: actual fixture stimuli and received warnings; ready flags alone do not establish detection.
- Radar/IFF/Link 16: actual target detection, sustained tracking, identification and independent transmit/receive evidence; display state alone is insufficient.
- Weapons: valid designation, delivery solution, actual physical release/event and inventory change; STORES quantity editing is not a release test.
- Explicitly account for unperformed terrain maneuvers, receiver-observed signature, faults and unsafe workflows. Do not replace them with generic healthy-state passes.

## Evidence and boundaries

Durable artifacts are under `C:/Users/Ethans Desktop 2.0/Saved Games/DCS/Logs/`:

- `F22-All-Systems-20261030-031006.jsonl`: case journal.
- `F22-All-Systems-20261030-031006.samples.jsonl`: typed raw snapshots with case IDs and model times.
- `F22-All-Systems-20261030-031006.identity.json`: artifact identity record; filesystem hashes alone do not prove what native code was loaded.

`Saved Games/DCS/Scripts/F22ConvoyTest/cockpit-latest.json` and `cockpit-status.txt` are transient current-state pointers, not replacements for the durable journal. The finalized `F22-All-Systems-20261030-031006.json` reports FAIL with PASS=9, ERROR=1, SKIP=0, FAIL=0, NOT_RUN=0. Unattempted test cards are not present in this operator-driven report; NOT_RUN=0 does not mean complete system coverage. Prior runs, including `20261030-021701`, used direct command automation and are separate diagnostics; their results are not mouse-click evidence for this run.
