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

## DONOR/VSR routing and local datalink follow-up (`045542`)

Session `F22-All-Systems-20261030-045542` closed **INCOMPLETE:2 PASS,1 SKIP,0 FAIL,0 ERROR,0 NOT_RUN** in its durable report. The final remaining-controls SKIP spans466.602–486.699 and expressly excludes full IFF, remote datalink receipt, GMT lock, weapon release and remaining AP acceptance. This session correctly labels the inspected cases `air`; every sampled case row has weight-on-wheels0. This does not repair the earlier `041453` phase labels. All times below are model seconds, filtered by matching case ID and the closed journal interval. Actual mouse interactions and visible symbology are operator observations; no screenshots are implied by telemetry alone.

| Closed case | Journal interval | Scoped sample interval/count | Largest gap |
| --- | --- | --- | ---: |
| `cockpit.radar.donor_menu` | 69.341–321.119 | 69.446–321.119;2436 samples | 0.117s |
| `cockpit.datalink.enable` | 354.527–453.298 | 354.632–453.298;957 samples | 0.117s |

The operator clicked LMFD MENU13, TSD1, DONOR2, RTN12, VSR11 and RWS/TWS7. The selected/presented format changed from MENU0 to TSD1 at83.525; DONOR/view6 appeared99.561 and RTN restored view0 at116.602. Radar stayed RWS/mode2 during this menu visit. VSR was selected separately at282.772: mode11, VSR active1/ready1 and range260nm. RWS/TWS restored TWS/mode3, VSR active0/ready0 and range80nm at293.354. The operator saw the VSR grid. Final TWS differs from initial RWS; this is not complete initial-mode restoration. This case verifies that the two physical routes reach distinct menu/radar functions; it does not demonstrate donor network performance, target acquisition or VSR detection accuracy.

For the datalink case, the air fixture had been activated separately. Physical TSD DL/OSB1 changed the enable state, with the following independently observed native counters:

| Observation | Model time/window | Evidence |
| --- | --- | --- |
| Initial enabled | 354.632 | Enable1, native TX enabled1/ready1; PPLI submitted355; RX messages0, accepted reports0. |
| First local received report | 358.566 | RX messages1, accepted reports1 and current received-report count1. |
| DL off | 363.509–386.235;221 samples;22.726s | Enable0/TX enabled0 throughout; PPLI count remains exactly364. Last-submit age grows0.500→23.221s; current received-report count withdraws to0. Native TX capability ready remains1, not actual transmission activity. |
| DL restored | 386.340 | Enable1/TX enabled1; PPLI count resumes365 and last-submit age0.041s. |
| Enabled after restoration | 386.340–453.298;650 samples;66.958s | PPLI submitted365→431; RX messages1→18 and accepted reports1→12. Final current received-report count2. |
| DONOR page | 414.765 | LMFD view6; operator then used NEXT and saw a selected donor cue. No selected-donor identity or handoff-result field is recorded in this sample schema. |

Across the complete datalink case, native datalink ready and TX capability ready remained1, TX failures remained0, RX schema remained2 and epoch3, RX sequence advanced17732→22665, and maximum native RX snapshot observation age was0.019s. Received/accepted counters were monotonic. Source inspection distinguishes their meanings: `NativeDatalink.cpp` increments PPLI submissions after the local native `send_msg` call; it is not remote acknowledgement. `RX_MESSAGES` counts qualifying decoded incoming messages, while `ACCEPTED_REPORTS` increments only when a report passes identity/clock/kinematic/storage admission. Their increase supplies evidence of local native receive processing and acceptance, without authenticating each report's donor identity, geometry, original observation time, tactical fusion or display fidelity. The snapshot schema in this run lacks individual report payloads needed for those further checks.

Native IFF count was3 at the first datalink sample and1 at the last; intermediate changes are not counted as an IFF acceptance test. The case neither performs a controlled friend/foe challenge nor qualifies responder/transponder behavior. The observed donor cue is likewise not a completed donor-to-radar handoff. The run ended with DL enabled, matching its initial enable state. A separate restart to improve cockpit access is planned; its future interactions are not part of these closed results.

## CMFD stores-programming access (`050603`, ongoing session)

The durable journal for `F22-All-Systems-20261030-050603` acknowledges `cockpit.stores.cmfd_programming` **PASS**, BEGIN73.542/END475.334 (operator END request2). The session is not closed: `cockpit.mfd.system_pages` subsequently began495.998. The inspected case has3889 matching samples from73.647 through475.334, maximum adjacent gap0.118s; all are airborne with weight-on-wheels0, matching the `air` label.

For cockpit access, the operator reports a temporary installed-only startup camera entry `SnapViews[1][13]` with FOV110degrees/vertical angle-28degrees, which exposed all MFDs. Source `Views.lua` was not edited; the installed original was restored byte-for-byte after the view loaded. Independent SHA-256 comparison at this checkpoint confirms installed and repository `Views.lua` are identical. This was a camera setup change, not an avionics parameter write or hidden command. Mouse hit-testing and visible labels remain the operator's UI observations.

The physical path was CMFD MENU13 → STORES3 → EDIT8 → QTY14, physical UFC digit4, CMFD ENTER18, DONE12; reopen EDIT8/QTY14, digit9/ENTER18, CLEAR19, digit1/ENTER18, DONE12. The recorded owner/display transitions independently support the programming transaction:

| Model time | Observed state |
| ---: | --- |
| 87.546 | CMFD selected/presented STORES format6; initial quantity1. |
| 104.784 | EDIT/view1 and UFC STORES page. |
| 117.857 | Quantity entry field1; empty draft. |
| 133.187 | Draft4 / scratch `4_`; committed quantity still1. |
| 149.370 | Committed quantity4, field0/error0, scratch **ENTERED**. |
| 171.288 | DONE/view0 closes UFC entry while preserving quantity4. |
| 191.732 | EDIT/view1 reopens, quantity4 retained. |
| 236.784 | Draft9 / scratch `9_`; committed quantity still4. |
| 255.952 | ENTER rejects9: error1, **QTY 1-8**, committed quantity4 unchanged. |
| 275.040 | CLEAR removes draft/error, quantity4 remains committed. |
| 427.187 | Replacement draft1 / scratch `1_`; committed quantity still4. |
| 435.733 | ENTER commits original quantity1 with error0 and **ENTERED**. |
| 462.269 | DONE returns view0 and closes UFC; quantity1 remains through case end. |

Quantity4 persisted across2771 samples from149.370–435.630 (286.260s), including the rejection and correction workflow. All185 samples from255.952–274.937 retained error1/**QTY 1-8** and committed quantity4. All385 samples from435.733–475.334 retained restored quantity1/error0. Throughout the complete case, committed quantity was only1 or4, available stores remained8, master arm remained0 and HUD master mode remained1/NAV. This demonstrates actual CMFD/UFC entry, commit, in-session reopen persistence, invalid-value rejection and recovery/restoration. It does not establish weapon release, firing quantity, inventory decrement or persistence across aircraft reload/power cycle.

### CMFD system pages and GCAS enable (`050603`)

`cockpit.mfd.system_pages` has a closed PASS record, BEGIN495.998/END805.630. Independently scoped3015 samples cover496.102–805.630 with maximum gap0.118s. Selected and presented CMFD format matched at every observed page transition. The operator used physical CMFD MENU and page bezels; reported rendering is a UI observation, while the following page/owner states are independently recorded:

| Model time | Physical path / observed state |
| ---: | --- |
| 509.417 | ENG selected/presented format8. |
| 522.477 | MENU format0. |
| 534.090 | FCS format9. |
| 582.687 | FCS GCAS6 enables native `EFM_GCAS_ENABLED=1`, state2/Armed; displayed state remains0 for this observation. |
| 582.787 | Displayed GCAS state becomes2 with display valid1. |
| 597.666 | Second GCAS6 press restores native enable0/state0; display remains2 for this observation. |
| 597.770 | Displayed state returns0, validity1. |
| 610.068 / 621.642 | MENU, then FUEL format10. |
| 635.008 / 647.689 | MENU, then CHECKS format12/view0. |
| 688.337 | FAULTS6 selects CHECKS view5. |
| 701.275 | REF10 selects view6. |
| 714.633 | RTN12 returns view5. |
| 728.497 / 746.548 | MENU, then ADI5 selects/presents format11, retained through case end. |

The GCAS native and display transitions are separated by observed0.100s on/0.104s off propagation. Display validity remained1, and the enable/state returned to original0/0. This verifies the physical enable request reaching the native GCAS state and its displayed acknowledgement at this airborne condition. It does not demonstrate automatic roll/pull recovery, pilot override, terrain-clearance performance, injected damage, correct generation of system faults or accuracy of every ENG/FUEL/ADI readout. CHECKS navigation proves these view routes; the contents are not independently validated as fault diagnoses. The case ended on ADI rather than the initial MENU. This is a bounded closed case within the continuing `050603` session, not session or all-system completion.

### NAV coupling convergence and final closure (`050603`)

The durable journal closes `cockpit.ap.navigation_coupling` PASS at1210.404 (BEGIN823.570; operator END request6). Its3760 scoped samples span823.675–1210.404, maximum gap0.119s. The final durable session report is **INCOMPLETE:3 PASS,1 SKIP,0 FAIL,0 ERROR,0 NOT_RUN**. Remaining-controls SKIP spans1225.748–1245.771 and preserves the exclusions for full AP/RALT/AT/VS, complete navigation, GMT tracking, release/impact, IFF and peer datalink receipt. This closes the observer run; it does not establish all-system acceptance or acceptance of a subsequent IFF-menu repair/restart.

Physical UFC AP NAV CPL first appears as active roll3/pitch2 at840.983. The complete continuous NAV-coupled segment ends1168.021:3182 samples over327.038s, with WP2/sourceWYPT0 unchanged and target coordinates north-350000m/east624000m. Export attitude, barometric altitude and physical validity remained1; physical and altitude snapshot generations both remained1. The independently calculated direct bearing uses `atan2(targetEast-ownEast,targetNorth-ownNorth)` and exported true yaw. It is a geometric comparison, not a claim that route-intercept steering always commands the direct bearing.

| Observation | First NAV-coupled sample840.983 | Last NAV-coupled sample1168.021 |
| --- | ---: | ---: |
| Exported true heading | 332.880110degrees | 145.821697degrees |
| Direct bearing to selected WP2 | 157.483909degrees | 144.615442degrees |
| Signed circular bearing-minus-heading error | -175.396201degrees | -1.206255degrees |
| Exported bank | -1.156468degrees | -1.755087degrees |
| Horizontal waypoint distance | 315222.034191m | 281858.014844m |

The waypoint began almost behind the aircraft. The native controller turned left, bank reached approximately-30.320degrees, and heading error decreased. Range initially increased to348794.217451m at965.652 while the aircraft turned away from its initial heading; this is not itself a divergence. In the last19.980s of NAV coupling (1148.041–1168.021), the absolute direct-bearing error improved2.178236→1.206255degrees and distance fell290601.053638→281858.014844m. These observations support turn direction and convergence at this flight condition, not waypoint passage, leg sequencing, a full route or disturbed-envelope performance.

BALT remained pitch2 throughout the NAV-coupled segment, with target27043.860539ft. Its observed barometric error ranged-144.947635 to+38.377071ft during the long turn; exported geometric altitude ranged8356.828205–8413.903687m. The scoped NAV PASS does not imply zero altitude transient or a separate tight-altitude-hold tolerance pass.

At1168.122, physical ATTH selected roll1/pitch1 and ended the NAV-coupled segment. During1168.122–1187.393, barometric altitude fell27044.989543→26856.338900ft. ATTH is attitude hold, so the retained old altitude-target scalar does not indicate continued BALT control. Physical BALT at1187.497 restored roll1/pitch2 but captured a **new26855.978297ft target**, not the earlier27043.860539ft NAV-segment target or the initial-case27044.030514ft value. Across222 samples through1210.404, the new target stayed fixed; final barometric altitude was26825.624035ft (30.354262ft below the new capture), with geometric altitude8334.038265m. This last22.907-second interval records mode reselection/new capture and its transient, not completed settling or restoration of the original altitude. The operator's earlier error estimate1.33degrees at1164.730 is consistent with, and bounded by, the final coupled sample above.

## Physical UFC IFF and airborne INS controls (`053021`)

Two cases are closed PASS in `F22-All-Systems-20261030-053021.jsonl`: `cockpit.iff.ufc_controls` (39.995–164.020) and `cockpit.navigation.ins_controls` (215.938–649.243). Independent checks used matching case IDs and inclusive journal bounds. IFF contains1201 samples from40.099–164.020, maximum gap0.117s; INS contains4208 from216.039–649.243, maximum gap0.118s. Both cases are labelled `air`, with weight-on-wheels0 throughout. These are closed case results, not a session-wide completion claim. Physical controls and visible labels are the operator's UI observations.

### IFF controls: local owner/native state only

Physical OTHR→IFF opened the actual UFC IFF page at50.853. The following samples corroborate AUTO, timed SCAN/LOS and responder control behavior:

| Model time | Observed transition |
| ---: | --- |
| 63.767 | AUTO1→0; interrogation ON and native ACTIVE become0; native result count becomes0. |
| 75.653 | SCAN request1, native request token2, ON/ACTIVE1; remaining7.941s, native count3. |
| 83.699 | SCAN expires: request0, ON/ACTIVE0, count0. Last active sample83.595 had0.002s remaining. |
| 91.239 | LOS request2, native token3, ON/ACTIVE1; remaining7.898s; count0. |
| 99.196 | LOS expires: request0, ON/ACTIVE0. Last active sample99.092 had0.061s remaining. |
| 103.444 | Responder requested/ready/status change1→0. |
| 116.373 | Responder requested/ready/status restored1. |
| 131.391 | AUTO restored1, ON/ACTIVE1, native token4 and count2; remains enabled through case end. |

SCAN has78 active-request samples over75.653–83.595; LOS has77 over91.239–99.092. These sampled countdowns and expiry edges agree with the implemented approximately8-second timed requests. Native IFF availability remained1, schema2/epoch3; sequence advanced4010→16402 and maximum native observation age was0.020s. Responder host-ready, supply-valid and physical-owner flags remained1 even while the pilot disabled the responder, distinguishing explicit selection from loss of its prerequisites. AUTO and responder selection were restored to their initial enabled state.

This verifies the physical UFC route and local request/native-status lifecycle. A nonzero native result count does not establish correct target classification, successful identification of a controlled friendly/hostile peer, remote interrogation receipt or reception of this aircraft's reply. LOS returned no results in its observed window; it is a successful timed control request, not a positive identification. No peer IFF response/classification acceptance is claimed.

### INS/GINS selections, airborne alignment rejection and GPS aiding

The operator used physical NAV, rockerUp and U3 **GINS REFERENCES**, followed by the three reference rows. Sampled NAV/HUD/SFG selections changed in this order:

| Model time | NAV / HUD / SFG selected sources |
| ---: | --- |
| 216.039 | 1 / 1 / 2, initial |
| 248.311 | 2 / 1 / 2 |
| 266.376 | 2 / 2 / 2 |
| 282.538 | 2 / 2 / 1 |
| 298.841 | 1 / 2 / 1 |
| 314.305 | 1 / 1 / 1 |
| 332.632 | 1 / 1 / 2, restored |

GINS ALIGN opened351.686. The attempted airborne alignment was rejected at371.577 with command result2 and **ALIGN NEEDS STATIONARY GROUND**. Across every one of the4208 case samples, both channels retained kind0, total/progress480 and position-ready1; INS readiness and estimate-valid remained1. Thus this request did not reset either healthy aligned reference. GINS valid stayed1 with schema2, generation1 matching physical generation1, and maximum world-observation age0.009s.

Back on NAV SETUP, GPS aiding switched off at425.452: `F22_GPS_AID=0`, `F22_INS_COASTING=1`, with INS estimate-valid/readiness retained. All587 off-aiding samples through485.729 (60.277s) had that consistent state. NAV QUALITY opened446.843 and returned to NAV SETUP465.265; its page visit does not independently authenticate displayed uncertainty accuracy. At485.829 GPS aiding restored1 and coasting0, retained through case end. Throughout the case, coasting exactly matched1-minus-GPS-aid.

This demonstrates independent healthy reference selection and restoration, rejection of an inappropriate airborne alignment request, and aiding/coasting control. The two modeled references share healthy host observations; switching them does not prove independent sensor-failure isolation. No ground alignment, in-flight alignment recovery, power-failure recovery, injected faults, long-duration inertial accuracy or authenticated F-22 alignment timing was tested in this case.

### Remaining stores program fields and final closure (`053021`)

`cockpit.stores.program_fields` closed PASS, BEGIN696.249/END955.834. Its2533 independently scoped samples span696.350–955.834 with maximum gap0.118s. The operator used physical CMFD MENU→STORES→EDIT, MULT/INTVL/ENTER/CLEAR/UNITS/DONE bezels and the physical UFC digits; the following owner states corroborate the transaction:

| Model time | Independently recorded result |
| ---: | --- |
| 718.870 | STORES EDIT/view1; initial QTY1, MULT1, interval200ms, spacing200ft, MS mode0. |
| 736.886 | MULT draft2 while committed multiplier remains1. |
| 747.152 | ENTER rejects2: error6/**MULT 1 FOR ODD QTY**; quantity and multiplier remain1. |
| 769.000 | CLEAR removes draft/error without changing the committed program. |
| 778.328 / 802.035 | INTVL field2 selected, then draft50. |
| 814.289 | ENTER commits50ms, field/error0, scratch **ENTERED**. |
| 825.558 | UNITS switches to FT/mode1; stored spacing remains200ft and stored time remains50ms. |
| 840.088 | UNITS restores MS/mode0; both stored values preserved. |
| 852.926 / 867.287 | DONE closes view1→0; EDIT reopens view1 with50ms retained. |
| 917.439 / 935.340 | Draft200, then ENTER restores committed200ms with error0/**ENTERED**. |
| 955.118 | DONE returns view0; original QTY1/MULT1/MS200ms/FT200ft retained through955.834. |

Every scoped sample retained committed QTY1/MULT1, spacing200ft, eight available stores, master-arm0 and HUD mode1/NAV. MULT2 was never committed. The MS/FT switch selects independently stored interval representations; this test does not establish physical distance/time conversion, paired-release performance, actual release timing or impact spacing. Persistence is in-session across editor close/reopen, not a power-cycle or reload guarantee.

The durable final report confirms **INCOMPLETE:3 PASS,1 SKIP,0 FAIL,0 ERROR,0 NOT_RUN**. The operator confirms FINISH request10 acknowledged at model time1017.800; the terminal remaining-acceptance SKIP is976.332–1001.285. That disposition preserves unverified GMT tracking/release/impact, remaining AP envelope and navigation cases, full ECM effects, peer IFF and remote datalink receipt. It records keyboard actions without observed DCS response and inaccessible HOTAS-only master-mode/cursor/pickle actions; no hidden-device substitute was counted as pilot acceptance. The three scoped passes in this session are IFF controls, INS controls and these stores program fields. Session closure is not an all-systems pass.

### Host log findings and installation (`053021`)

The captured `../F22-Build/convoy-retest-20261029/cockpit-053021-dcs.log` still contains the F22_BRU61_4X_GBU39 negative-payload-drag diagnostic, missing damage property/segment records, and the F-22A corrupt-damage-model diagnostic. The same diagnostics exist in the captured050603 log, before this IFF-menu change. Their effect is not qualified by the scoped cockpit cases; this is not a clean whole-aircraft health result.

The installed UFC and read-only observer hashes match the source identities in `../F22-Build/parity-20261029/cockpit-iff-install.json`. The temporary installed camera configuration was restored from the source `Views.lua`; both SHA256 hashes are `1FDB4391C2685A6B43A003CA81849489B4EA227F763C4EAF8B01ED4766C574CD`. The already-loaded wide view remains visible for this mission. No saved keyboard bindings were changed.
