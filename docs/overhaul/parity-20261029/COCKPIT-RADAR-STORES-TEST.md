# Cockpit radar and stores acceptance sequence

Source review: 2026-10-30. This is a pilot workflow, not evidence that these tests have passed in DCS. Perform actions by clicking the visible cockpit controls. The observer may read parameters and mission events; it must not write cockpit parameters, call device commands, inject keys, or manufacture sensor contacts. Mission actors and deliberate target coordinates are test fixtures, not sensor inputs.

## Physical control map and prerequisites

On each main MFD, OSBs 1–5 run left to right across the top, 6–10 down the right, 11–15 right to left across the bottom, and 16–20 bottom to top up the left. OSB13 is MENU. MENU destinations are 1 TSD, 2 NAV, 3 STORES, 4 DEF, and 10 IRST. Click the button beside the **currently displayed label**; absent or disabled labels are not permission to invoke the underlying command.

Use one mission with suitable airborne and moving ground actors, terrain clearance, and loaded supported stores. Record initial pages, master mode, arm state, selected store/station, profile, target slot, and program. Keep Master Arm SAFE during programming. Run physical releases only against the mission's designated test targets. Confirm electrical power and navigation readiness before diagnosing radar/stores failures.

The current cockpit has these route gaps:

| Required action | Actual route/status |
| --- | --- |
| Select A/A, A/G, SRM, MRM, or A/A gun master mode | Normal HOTAS/input actions exist, but no clickable master-mode selector was found. A/G STORES GUN changes the submode only when already in A/G. A mouse-only run cannot silently supply the missing mode transition. |
| Slew radar cursor; designate/acquire/STT; radar undesignate | Normal HOTAS actions; no corresponding common MFD/UFC click route. Track arrows select a track and do not themselves establish STT. |
| Pickle, gun trigger, missile cage/uncage | Normal HOTAS actions; no clickable cockpit equivalent found. Emergency Jettison is not a substitute. |
| IFF page | OTHR → option5 IFF opens the existing page. This route is implemented; see the live-results ledger for installation and host qualification. |
| TSD DONOR page | A/A TSD OSB2 opens DONOR; OSB11 remains VSR. Both routes were exercised in session045542. |

Mark the affected end-to-end test **BLOCKED: missing cockpit route** under strict mouse-only operation. Do not mark it passed because its preparation or an offline test passed. If the user operates the actual HOTAS, record that separately from the mouse test. The physical ICP MRK tooltip says “MARK / A-G Designate”, but its handler captures an **ownship navigation mark**; it cannot replace radar designation.

## Radar buttons and observations

Run the following in an already qualified A/A or A/G master mode; the mode prerequisite itself is subject to the gap above. A displayed mode/scale change proves control routing only. Detection and tracking require fresh returns from actual mission actors.

| Workflow | Visible mouse sequence | Acceptance and restoration |
| --- | --- | --- |
| A/A search | MENU → TSD; EMIT (6), RWS/TWS (7); RNG+ (14)/RNG− (15), AZ (20), HT (19), EL UP/DN (18/17), CNTR (16) | Verify mode, scale, scan geometry and return freshness. Exercise available scales through both endpoints. Restore range, width/height, elevation and emission state. |
| A/A tracking modes | SAM (10), VSR (11); ACM (8) → BORE (1), VACQ (2), WIDE (3), RWS (4), TWS (5); RTN (12) when present | Verify selected mode/pattern, then actual contact/lock evidence where acquisition is automatic. Track arrows (4/5) and SWAP (3) test selection only. Manual STT/TWS designation remains blocked without actual HOTAS. Require continuing native updates, not a retained symbol, for lock persistence. |
| Datalink | A/A TSD DL (1), off then on; DONOR (2), RTN (12) | Verify enable indication and fresh externally sourced reports. A local ownship submission acknowledgement does not prove another peer received it. Restore initial enable state. Qualify donor selection and handoff separately from opening its page. |
| Ground modes | A/G TSD MAP (1), GMT (2); MODES (12) → SEA (8), TA (9), AGR (10); return with RTN (12) where shown | Verify mode/allowed ranges and native observations. SEA needs water/ships; GMT needs genuinely moving land vehicles. Empty fixture coverage is not an avionics failure or a sensor pass. Restore MAP. |
| Ground options | RNG±, AZ, EL UP/DN, CNTR; DATA (11) → GAIN± (18/17), DCLTR (16), RTN (12); FRZ (9), SIL (7), ACTIVE (8 when offered), FAN/PEN (8 when offered), INTL/FAST (19 when offered), RSET (10) | Verify state persists across page refresh; DATA must not fight another display's selection. FRZ freezes video, not the world. ACTIVE requires an actual completed scan and return to silence; elapsed time alone is insufficient. Restore with RSET and original emission intent. |
| Expansion and GMT tracking | Select GMT and a real moving vehicle; EXP1/2/3 (3/4/5) when available | Expansion selection may remain pending until a valid designated point exists. Manual point selection/designation is blocked without HOTAS. With actual designation, require stable identity, fresh association and live target updates over the tracking interval. Expansion labels alone do not prove SAR imagery. |
| IRST | MENU → IRST; POWER (1), SCAN (2), NEXT (3), TRACK (4), DROP (5), AZ R/L (14/15), EL UP/DN (18/17), CNTR (16), RAD CUE (6 when available) | Require fresh native bearing observations. Do not infer range from a bearing-only sensor. RAD CUE passes only as a cue request until radar produces its own return. Drop track and restore power/scan/angles. |

IFF workflow: OTHR → option5 IFF; U1 AUTO, U2 SCAN, U3 LOS, U4 XPDR. Verify each result against controlled mission actors and native state; native service availability or a page label alone is not an interrogation/responder pass. Outgoing LPI effects on enemy RWR and operational SAR imagery require separate qualified evidence.

## Stores programming by mouse

1. MENU → STORES. Click the populated weapon label on top OSBs1–5 in non-A/A mode. Verify the selected station/type and remaining inventory. In A/A, use STEP (18) for the currently selected missile family; this does not replace master-mode selection.
2. For a supported bomb, MODES (6) → AUTO (1), or CCIP (2) **only if displayed**. GB39 is AUTO-only. Verify the actual selected submode. PROFILE (7) cycles the profile; record and restore the original.
3. EDIT (8) opens the stores program and UFC editor. Select QTY (14), MULT (15), INTVL (16), or UNITS (17), or the corresponding UFC OP1–OP4. Click keypad digits. Commit with the same numeric OP button or visible ENTER (18). Wait for accepted owner readback/ENTERED before the next field. DONE (12) returns.
4. Verify entered quantity, multiplier, interval and units survive page changes and apply only to the selected store/profile. Exercise CLR/UNDO while editing and an invalid numeric entry; rejection must preserve the previous accepted program. Do not count an editing buffer as a committed value.
5. DOORS (10) shows door state. GND OVR (10 on that subpage) is available only on the ground. Airborne release must use the normal automatic bay/clearance sequence. Inspect the loaded GBU-39 rack and closed-bay aircraft externally for protrusion; a cockpit door indicator cannot establish geometric fit.

Supported catalog: GB39 (`{F22_BRU61_4X_GBU39}`), GB32 (`{GBU_32_V_2B}`), AIM-9M/X and the listed AIM-120 variants. AIM-260 is optional community equipment, not evidence of a production F-22 fit. The legacy `{GBU32_JDAM}` alias and MAKO A/G have no qualified bomb/missile release adapter and must remain unsupported. Fuel tanks, IRST pods and CATM are equipment/training stores, not bomb-program candidates. Test only items actually loaded; absent stores require an explicit NOT EXERCISED record.

## Three GBU-39 target paths

For all three paths, select GB39, AUTO and a deliberate single-store program. Open TARGET (11) to inspect target source, coordinates, station and PP slot. Record each state before and after clicks. Physical release needs Master Arm ARM plus the actual release control; the latter currently has no mouse route.

**Live waypoint:** MENU → NAV → WYPT (6); PREV/NEXT (19/20) selects the known mission waypoint. Click WPDSG (9), then return to STORES → TARGET. Verify the designation acknowledgement and coordinates match that waypoint. This path must remain a live navigation target: `F22_SMS_TARGET_SOURCE=1` and delivery source 1, not a leftover stored assignment. Clear an old station assignment with TGT CLR (17) first if necessary. Release testing is blocked at the missing physical pickle route under mouse-only operation.

**Entered GPS, stored station target:** STORES → TARGET → LAT/LON (6) opens UFC STPT; if the button toggles an already open page closed, reopen it visibly. OP1 selects the waypoint index. OP2 edits latitude as seven digits DDMMmmm; OP3 edits longitude as eight digits DDDMMmmm, preserving the leading zero. OP5 toggles N/S or E/W during the corresponding edit. OP4 edits elevation in integer feet; OP5 changes its sign during elevation entry. Use the mission's deliberate target coordinates, not sensor-derived injected data. Click the same OP to commit each field and wait for ENTERED. Reopen/read the coordinates to verify persistence.

On STORES TARGET, click WPT DESG (7), choose PP SLOT (14) and STN STEP (15), then TGT SET (16). Require station assignment and `F22_SMS_TARGET_SOURCE=2`. Go to NAV and click UNDESG (10); return to STORES and verify the stored target survives with exactly the entered coordinates and delivery source 2. This distinguishes stored GPS from a still-live waypoint. TGT CLR (17) must clear only the selected station assignment. Physical release remains blocked without actual pickle input.

**Live GMT:** A/G TSD → GMT, establish a real moving-vehicle designation through the actual radar cursor/TDC control, then select GB39/AUTO. The designation step currently lacks a mouse route. Once legitimately established, observe fresh native track identity/epoch/association and `F22_AG_DESIGNATION_VALID`/`F22_AG_DESIGNATION_LIVE`, with no rapid delivery-solution oscillation. Retained target validity without live track updates is not a tracking pass. A moving-target designation can test the delivery chain; it does not establish that an SDB I homes on a moving vehicle or guarantee impact.

For any completed release, require **both** a real player `S_EVENT_SHOT` for `F22_GBU39` and an inventory decrement, with the native release sequence advancing. Master-arm, release-request, solution and door indicators alone cannot pass release. Observe the released store separately if assessing flight/impact.

## Other releases and cleanup

GB32 uses the same qualified targeting/programming workflow with the modes actually offered for its loaded native store. AIM-120 needs a real supported target plus actual launch, inventory decrement and mission shot evidence; a launch does not prove terminal guidance or hit. AIM-9 additionally needs native seeker/acquisition evidence; missing cage/uncage and trigger routes cannot be bypassed. Gun testing needs native ammunition decrement and a real shooting event, not only trigger request. These physical firing cases remain blocked wherever the mouse route is absent.

After each case, click Master Arm SAFE, clear the selected test assignment with TGT CLR, clear live NAV designation with UNDESG, restore the original station/profile/program and return subpages with RTN/DONE. Restore radar mode, geometry, emission and DL/IRST state. If actual HOTAS was used, release every held control and record that provenance. A failed case must not leave an armed or held-release state for the next case.

## Source contract

- `Cockpit/Scripts/clickabledata.lua`: physical clickable elements and master-arm switch.
- `Cockpit/Scripts/Systems/MFD_Controls.lua`, `Display_Routing.lua`, `Nav_Display_Controls.lua`: current common bezel labels and actions; older independent display tables are not the routing authority.
- `Cockpit/Scripts/Systems/ICP_System.lua`, `UFC_Controller.lua`, `Nav_Entry.lua`: physical UFC routing, field validation/commit and MRK behavior.
- `Cockpit/Scripts/Systems/Store_Capabilities.lua`: supported store identities and AUTO-only/unsupported restrictions.
- `tools/diagnostics/AllRadarCases.lua`, `AllWeaponsCases.lua`: observation expectations only; their direct command actions are **not** allowed substitutes in this mouse workflow.
