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

## Follow-up airborne session: 20261030-041453

The earlier session and its overall FAIL remain preserved above. This new live session uses the same combined mission with the airborne slot first and tooling commit `b4676a1`. The new run is ongoing; no overall result is asserted. Artifacts use the prefix `Logs/F22-All-Systems-20261030-041453`.

`cockpit.ap.attitude_hold` was recorded PASS for the bounded undisturbed hold observation, started 28.231 and ended 105.650. The actual mouse AP/U1 action preceded BEGIN. Therefore the recorded interval verifies a continuing selected hold, not the command edge, exact capture response, or disturbance rejection. The operator's journal reason describes an earlier 62.223-second subset; the independently analyzed complete closed interval below contains 77.317 seconds.

The journal phase label says `ground`, although every case sample has weight-on-wheels 0 and geometric altitude between 7355.379 and 8605.262 m. The first slot was airborne. This is a phase metadata mismatch; the raw journal has not been rewritten or treated as ground-flight evidence.

| Check | Complete closed case samples |
| --- | --- |
| Sample interval/count | 28.333–105.650; 752 samples; 77.317 s |
| Largest adjacent sample gap | 0.117 s |
| Attitude availability/validity | Available 1, valid 1, reason OK throughout |
| Attitude observation age | 0 s in the exported observation clock |
| Native physical snapshot | Valid 1, generation 1 throughout |
| AP active/roll/pitch modes | 1/1/1 throughout |
| Pitch | First -2.639598 degrees; last -1.363608; full min/max -2.639598/-1.252147; span 1.387451 degrees |
| Bank | First -0.206958 degrees; last -0.227851; full span 0.020893 degrees |

After the first 20 seconds, the interval 48.380–105.650 had pitch from -1.363608 to -1.252231 degrees (span 0.111376), and bank from -0.227851 to -0.212219 degrees (span 0.015632). These are measured variations at this undisturbed flight condition, not errors against a recorded native attitude target. ATTH does not assert altitude hold; the geometric altitude change is not reclassified as a BALT result. No disturbance was applied and no disturbance recovery is claimed.

`cockpit.ap.baro_altitude_hold` ended PASS at 188.420 (BEGIN 116.401). Physical AP/U3 selected BALT while retaining roll mode 1; the first observed active sample was 116.503. All 697 samples through 188.420 retained active roll 1/pitch 2, with capture 23150.7069321 ft. The complete measured interval was 71.917 seconds, with initial undershoot 126.233419 ft. After 40 seconds, the interval 156.505–188.420 lasted 31.915 seconds: barometric error was -8.705131 to -3.260313 ft, geometric altitude span 1.689880 m, and bank span 0.014410 degrees. This extends the operator's earlier 14-second settled subset to the complete closed interval. Scope remains undisturbed capture and hold at this flight condition.

`cockpit.ap.heading_select` ended PASS at 391.145 (BEGIN 199.472). The operator used actual left NAV HDG bezel selection, UFC U1 entry 3/5/0 then U1 commit (ENTERED/350T), followed by AP/U2. Native roll mode 2 first appeared at 280.184; pitch remained 2. Over 1081 samples through 391.145 (110.961 seconds), exported yaw changed from 341.092528 to 349.703302 degrees against selected 350 degrees, with circular error improving from -8.907472 to -0.296698 degrees. In the final 19.909 seconds (371.236–391.145), circular error stayed between -0.458540 and -0.296698 degrees; final bank was 0.193647 degrees. Attitude, barometric altitude and physical snapshot validity remained 1; maximum sample gap was 0.118 seconds.

The native altitude target during HSEL was 23148.8019037 ft, distinct from the earlier BALT capture 23150.7069321 ft; final observed barometric altitude was 23147.5936029 ft. These targets are not silently equated. The HSEL case establishes one small right-turn acquisition with BALT active; it does not establish turn reversals, 360-degree wrap cases, disturbance rejection or the full envelope. Journal labels still say ground because the running observer predates the metadata correction.

A source-only observer fix now initializes phase as unknown and infers initial air/ground from qualified physical weight-on-wheels before a case starts. The case label remains stable during its interval; explicitly requested approach/air slot labels remain explicit. Three new regression tests cover first-airborne-slot chronology, missing/invalid/nonfinite source qualifications, ground observation and explicit approach-label preservation. Sixty-four focused tests pass; Lua 5.1 compilation and Luacheck pass with zero warnings and maximum CCN 10. The fix was not installed into this running flight and does not rewrite its evidence.

### Follow-up radar and defensive-system controls

The following terminal PASS entries are present in the `041453` journal; the CM END request was acknowledged and closed at 950.230. These add three scoped cases to the three AP cases above. The session remains ongoing; no overall acceptance result is claimed. Their journal phase labels retain the known initial-slot metadata error. The operator reports actual PMFD/RMFD cockpit bezel presses, also recorded by `F22_MFD_INPUT` in `dcs.log`; these results are not relabeled as successful keyboard input.

| Case | Journal interval | Observed sample interval/count | Verified scope |
| --- | --- | --- | --- |
| `cockpit.radar.air_search` | 475.923–583.904 | 476.026–583.904; 1053 samples | PMFD RWS/TWS and 80/40/80 range controls; native search tracks observed. |
| `cockpit.ew.ecm_switch` | 584.220–640.537 | 584.320–640.537; 551 samples | RMFD ECM on/off, independent native transmitter status and restoration off. |
| `cockpit.ew.cm_program` | 640.845–950.230 | 640.945–950.230; 3019 samples | RMFD bank-1 draft editing, REVERT, SAVE, reopen persistence and restoration. No dispensing. |

Radar mode/range observations were RWS/code 2 at 80 nm initially, TWS/code 3 at 494.853, 40 nm at 514.270, restored 80 nm at 542.098 and restored RWS/code 2 at 559.819. Input logs identify PMFD OSB7 RWS/TWS, OSB15 RNG-, OSB14 RNG+, and OSB7 restoration. Native AESA/display track counts were 2–3 over the case; source time advanced from 476.020 to 583.900 and sequence from 47606 to 58394, with maximum observation-minus-source age 0.020 seconds. Visible symbols were reported by the operator. This proves search and these particular control routes, not target designation, sustained STT, IFF, weapon guidance or every range endpoint.

ECM started off. Following RMFD DEF OSB6, requested state became 1 at 584.421 with pending 1 while active/transmitting remained 0. Native active/transmitting first became 1 at 585.545 and pending cleared. A second OSB6 press restored requested/active/transmitting 0 at 615.783, remaining off through the case end. Host and transmitter validity remained 1 and failed remained 0. Effect-source time advanced 584.280–640.480, with maximum age 0.069 seconds. The short pending transition is preserved rather than described as zero throughout. This verifies control receipt and native transmitter state, not degradation of an enemy receiver or jammer effectiveness.

CM bank 1 started with draft chaff 1, committed chaff 1 and dirty 0. The following source samples verify the editor transaction; observed UNSAVED/SAVE/REVERT appearance comes from the operator's visible UI record.

| Model time | Draft chaff | Committed bank-1 chaff | Dirty | Observed action/state |
| ---: | ---: | ---: | ---: | --- |
| 836.573 | 2 | 1 | 1 | OSB2 CHAFF edit; UNSAVED. |
| 845.690 | 1 | 1 | 0 | OSB9 REVERT restores draft without changing committed bank. |
| 856.788 | 2 | 1 | 1 | Second CHAFF edit. |
| 868.119 | 2 | 2 | 0 | OSB8 SAVE commits bank. |
| 878.021 | 2 | 2 | 0 | DEF view 0, editor closed. |
| 886.320 | 2 | 2 | 0 | OSB10 SETUP reopens view 1 with saved value retained. |
| 897.577 | 3 | 2 | 1 | CHAFF cycle. |
| 905.577 | 4 | 2 | 1 | CHAFF cycle. |
| 913.649 | 0 | 2 | 1 | CHAFF cycle wraps to zero. |
| 922.656 | 1 | 2 | 1 | CHAFF cycle returns draft to original value. |
| 934.136 | 1 | 1 | 0 | SAVE restores committed bank-1 value. |

The journal reason calls this committed value native. Source inspection qualifies that wording: `F22_CM_PROGRAM_1_CHAFF` is the committed Lua program-bank publication from `EW_Programs.lua:publish`; `F22_CM_PROGRAM_CHAFF` is the draft. It is not an independent native dispenser acknowledgement. Both exported chaff and flare inventory remained 120 throughout this case. The editor remained at DEF view 1 at the final sample. This is an in-session editor save/revert/persistence test, not dispensing, power-cycle persistence or mission-reload persistence.

### Follow-up TACAN reception and waypoint designation (`041453`)

Both cases below have terminal PASS records in `F22-All-Systems-20261030-041453.jsonl` (operator BEGIN/END requests 15/16 and 17/18). Samples were independently filtered by matching case ID and inclusive journal start/end times from `.samples.jsonl`; prospective/out-of-case samples were excluded. Physical-button and visible-rendering observations are the operator's UI evidence, not inferred from parameter values alone. The existing phase-label error remains: both journal entries say `ground`, but every scoped sample has weight-on-wheels 0. Exported altitude was 7189.475340–7189.476406 m in the TACAN case and 7189.475999–7189.476219 m in the designation case. These are airborne observations; the raw journal was not changed.

| Case | Journal interval | Scoped samples | Scope |
| --- | --- | --- | --- |
| `cockpit.nav.tacan_reception` | 1000.010–1206.420 | 2003; 1000.122–1206.420; maximum gap 0.116 s | Physical UFC47X T/R entry, real native bearing/range acquisition, incorrect-band withdrawal and correct-band reacquisition; LMFD TCN data presentation. |
| `cockpit.nav.waypoint_designation` | 1274.803–1389.699 | 1114; 1274.905–1389.699; maximum gap 0.117 s | Physical LMFD WPDSG/UNDESG, owner acknowledgement, matching waypoint/delivery/SMS target coordinates, HUD cue and RMFD STORES TARGET presentation/clear. No release. |

TACAN used the activated KC-135 fixture on47X with system4, bearing enabled, AA=false and1008MHz. These values agree with installed `MissionEditor/modules/me_action_db.lua` tanker `fill_TACAN` and frequency calculation. Requested/published channel changed1→47 at1041.284, while both signal-valid flags remained0. Both became1 at1042.419: observed acquisition latency1.135s, at approximately0.1-second sampling resolution. Actual navigation source switched to TCN/source1 at1077.376.

| Receiver observation | Sample interval/count | Independent evidence |
| --- | --- | --- |
| Initial47X reception | 1042.419–1118.327;738 samples;75.908s | Bearing/range valid1 continuously; range20635.203125→15829.128906m; receiver sequence104240→111832. |
| Incorrect bandY | 1118.429–1133.681;149 samples;15.252s | Both validity flags0 and range transport payload0 throughout. Y was first observed1118.429. Zero is unavailable payload here, not a measured zero range. |
| RestoredX, then reception | X first observed1133.782; valid reception1134.818–1206.420;695 samples;71.602s | Reacquisition latency1.036s; both flags1 continuously; range14792.921875→10318.206055m; receiver sequence113480→120640. |

Across both valid-reception windows, receiver and physical generations remained1, native packet validity remained1, and maximum receiver observation age was0.019s. No validity loss occurred inside either window. LMFD changed to NAV DATA/view1 at1172.571, then TCN DATA/view2 at1187.317 with selected/presented format7; the operator visually confirmed047X T/R with live BRG/DME. The case ended at47X T/R with sourceTCN, not restored to its initial channel1/sourceWYPT. The published `F22_RADIONAV_TCN_*` configuration fields originate from the adapter's requested-controls structure; they are not independent native tuning getters. Real receipt is supported by the native validity/range observations and incorrect-band response. No independent station-identity or ranging-accuracy assertion is made; receiver snapshot time is not original RF measurement time.

Waypoint2 was selected throughout the designation case. NAV target coordinates were north-350000m/east624000m. The following transitions preserve the request-to-consumer delay rather than describing them as instantaneous:

| Model time | Observed designation chain |
| ---: | --- |
| 1294.486 | WPDSG request valid1, request sequence1, acknowledgement still0, designation status1; HUD/delivery/SMS target validity still0. |
| 1294.591 | Acknowledgement sequence1, NAV designated1/status2, HUD target valid1, delivery target valid1/source1, SMS target valid1/geo-valid1/source1. |
| 1332.400 | RMFD selected/presented STORES format6. |
| 1349.725 | RMFD STORES TARGET/view3; operator saw target coordinates and HUD cue. |
| 1368.579 | UNDESG request valid0/status6; previous designated/HUD/delivery/SMS state persists for this one observation. |
| 1368.680 | NAV designated0; HUD/delivery/SMS/geo validity0; delivery/SMS source0 and target coordinates cleared to zero behind invalid flags. |

From1294.591 through1368.579, all718 samples (73.988s) had delivery and SMS target valid1 and exactly matched NAV's north-350000/east624000 coordinates. SMS target altitude was24.310945m at the inspected active sample. The request-to-acknowledged-consumer transition was0.105s; observed clear propagation was0.101s. After1368.680 the cleared target states persisted through1389.699; the operator reported the HUD cue removed and STORES **NO TARGET**. The latched NAV request/acknowledgement sequence remained1 after clear, while validity withdrew; a nonzero sequence alone is not target authority. `F22_SMS_AVAILABLE` remained8 throughout. This supports waypoint designation delivery and explicit clearance only, without a weapon-release or impact claim.

### Final weapon-mode/COM1 observations and closure (`041453`)

The final durable `F22-All-Systems-20261030-041453.json` reports **INCOMPLETE:10 PASS,1 SKIP,0 FAIL,0 ERROR,0 NOT_RUN**. `dcs.log` records publication of this report at2026-10-30 10:51:54.361 UTC. The last closed case ends at model time1960.267. This closes the observer run, not an all-systems acceptance result; the report counts scoped cases, not every aircraft function. The previously documented initial-phase bug remains in all recorded case labels. The observer phase fix was source-only during this flight and does not correct these records retroactively.

| Final case | Journal interval | Independently scoped samples | Qualified result |
| --- | --- | --- | --- |
| `cockpit.weapons.mode_selection` | 1412.665–1634.938 | 2160;1412.768–1634.938; maximum gap0.116s | Operator PASS for physical RMFD MODES/AUTO selection and return to STORES. Telemetry confirms retained AUTO, not a reconstructed CCIP-to-AUTO edge. |
| `cockpit.cni.com1_readback` | 1706.035–1833.555 | 1240;1706.140–1833.555; maximum gap0.112s | Physical UFC frequency transaction, native nominal/physical tuning qualification and actual power off/on. No RF speech test. |
| `cockpit.coverage.remaining_controls` | 1940.718–1960.267 | Terminal SKIP in journal/report | Explicit incomplete coverage disposition; not a pass for remaining systems. |

For the weapons case, the operator reports clicking physical RMFD MODES and AUTO and visually seeing CCIP replaced by AUTO. However, **every scoped telemetry sample already contains `F22_SMS_MODE_TEXT="AUTO"`**; `HUD_AG_SUBMODE` was not recorded. Therefore these samples cannot independently establish that delivery-mode transition. RMFD selected/presented STORES format6 throughout; view4/MODES returned to view0 at1590.520. `HUD_MODE=1` and `MASTER_ARM=0` remained unchanged, with eight stores available. The journal's use of `F22_AG_MODE=1` as delivery-mode evidence is incorrect: that parameter is published by `AG_Radar_System.lua` and describes the A/G radar mode. Its unchanged value1 is not an AUTO-delivery acknowledgement. The recorded operator PASS is retained with this narrower evidentiary scope; no master-mode activation, release consent, launch or impact is claimed.

COM1 began selected and powered on at nominal305000000Hz, physical305000582Hz. The physical U1/keypad transaction is corroborated by successive scratch states `2_`, `25_`, `251_`, `2510_`, `25102_`, `251025_`; at1776.801 the scratch became **ENTERED**, native nominal became251025000Hz and raw tuned frequency251025908Hz. The physical offset was+908Hz, within the explicitly configured±1000Hz receiver envelope. Both values are retained separately; no exact equality of nominal and physical frequency is asserted.

From1776.801 through1833.555, all553 samples (56.754s) retained those frequencies, native ready1 and COM1 readback valid1. Request/result generations both remained1; result sequence advanced177682→183356 and maximum result observation age was0.019s. This establishes a qualified native receiver tuning result rather than only a requested-frequency echo.

UFC U2 power cycling produced actual native power0 first at1790.882 and restored1 at1802.825;116 scoped samples recorded off. Tuning remained unchanged during the cycle and after restoration. Actual volume remained approximately0.800000012, with COM1 selected throughout. The operator visually observed PTT unavailable/ready alongside off/on; no PTT fields are present in this recording, so that UI observation is not independently rechecked as a transmission state. The final frequency was251.025MHz, not restored to initial305MHz. No RF audio reception, transmitted speech, other-radio tuning, presets, encryption or voice interoperability is established by this case.

The final SKIP records inaccessible/obscured controls, unassigned OSB/master-A/G/release bindings and keyboard actions without observed DCS response. It explicitly leaves GMT acquisition, physical weapon release, IFF, full datalink send/receive, remaining AP modes and all page paths unverified. It also records a DONOR/VSR routing conflict under separate repair; this ledger does not turn a proposed repair into a live pass. Normal mouse interaction and read-only telemetry produced useful bounded evidence, but **all-system acceptance remains incomplete**.
