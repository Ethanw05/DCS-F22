# Cockpit navigation test card — 30 October 2026

This is a source-qualified **mouse interaction script**, not a record of completed flight tests. Use one mission with a powered stationary ground aircraft, a qualified ILS approach position, and an airborne route/TACAN position. Observe screenshots and read-only telemetry. Do not call cockpit device commands, write parameters, or use keybind substitutes. Missing physical routes are recorded below.

## Click conventions and evidence

- `U1`–`U5` mean the five physical ICP **Option 1**–**Option 5** buttons beside the displayed rows, top to bottom. Click the named physical page key (`NAV`, `STPT`, `ALT`, `COM1`, `COM2`, `AP`). These are not screen touch targets.
- Numeric entry is **click the option, click each keypad digit, click the same option again**. Wait for `ENTERED` and the achieved owner/native readback. There is no separate active ENTR button. `CLR` erases the whole draft; `UNDO` erases one draft character. Neither reverses a committed waypoint edit. A different page cancels a draft. Rocker Up/Down changes pages only on NAV and ALT, when no entry is pending.
- MFD bezel numbering: top left-to-right 1–5; right top-to-bottom 6–10; bottom right-to-left 11–15; left bottom-to-top 16–20. Prefer the actual visible label. Any common MFD: **MENU** (bottom centre,13) → **NAV** (top second,2). Leave one MFD on NAV while using the ICP.
- Record the original values before edits and restore through the same buttons. An accepted request or displayed selected channel alone does not establish native tuning, RF reception, or flight-control response. Record any `NO RESPONSE`, invalid source, or unavailable readout as a failure/fixture limitation; do not replace it with a hidden action.

## Ground: INS/GINS, reference and GPS

| Mouse sequence | Required observation / restoration |
| --- | --- |
| ICP **NAV** → rocker Up → U3 **GINS REFERENCES** | Title/rows change to NAV/HUD/SFG GINS assignments. Record all three original selections. |
| Click U1 **NAV GINS n**, then U2 **HUD GINS n**, then U3 **SFG GINS n**, observing each separately | Corresponding `F22_GINS_{NAV,HUD,SFG}_SOURCE` changes 1↔2 with a current valid GINS packet and accepted owner result. Repeat each once to restore. Roles are independent. |
| U4 **ALIGN SELECTED NAV GINS** → U1 **NORMAL EST 480 SEC** | Selected NAV GINS readiness withdraws; progress starts near zero, increases with model time and reaches 480 before readiness returns. Keep wheels on ground, speed below1m/s and power on for the full duration. Row4 shows current status; record source, generation, total, progress and readiness continuously. |
| Same alignment page: U2 **RETAINED EST 90 SEC**, then after completion U3 **TRAINING EST 30 SEC** | Independently observe reset, full90/30 seconds and completion. These durations are project estimates, not authenticated F-22 timings. Finish with the original NAV GINS selected and ready. |
| U5 **RTN** → U5 **RTN** returns NAV SETUP. U1 **REF TRUE/MAG**, twice | Visible reference and heading/course representation change coherently; restore original reference. A missing magnetic solution must remain unavailable. |
| NAV SETUP U2 **GPS AID ON/OFF**, observe off, then restore | GPS-aid flag changes; INS remains a valid coasting solution when qualified. This is aiding control, not instantaneous position erasure. |
| NAV SETUP U4 current INS status | **NAV QUALITY** shows position validity, estimated uncertainty and last-fix age. U5 returns. |

Repeat the alignment request airborne once through the same buttons: expect **ALIGN NEEDS STATIONARY GROUND**, no reset of an already aligned source. Do not perform a full ground alignment during the approach segment.

## TACAN, ILS and course: both UFC entry and MFD presentation

1. Open ICP **NAV** (title **NAV 1/2**). U1 TCN: enter `111`; require accepted channel and native applied channel111. Enter `127`: expect range rejection and unchanged channel; clear/cancel the draft. Restore the original channel.
2. U4 cycles **BAND X/Y**; observe native applied band after each click and restore. U5 cycles **OFF → REC → T/R → A/A REC → A/A T/R → OFF**; observe every applied mode and return to the initial mode. Mode changes alone do not prove receipt.
3. U2 ILS: enter `111100` (111.10MHz). Native applied frequency must become111100kHz. Enter `110200`: expect **ILS FORMAT**, unchanged frequency. Clear draft and restore the original valid frequency.
4. U3 **CRS**: enter `270`, observe the selected course in the current TRUE/MAG reference, then restore. MFD **DATA** (11) → **WYPT** (2) or **TCN** (3) → **OBS** (8) toggles the course-deviation presentation; repeat to restore. **UFC** (6) on these data pages opens the matching entry page; it must work by clicking the MFD bezel too.
5. TACAN RF fixture: with an actually operating, in-range beacon47X, use ICP NAV U1=`47`, U4 until **X**, U5 until **T/R**. MFD NAV steering **TCN** (7) selects the navigation source (a second click deselects it); **DATA** (11) → **TCN** (3). Require finite BRG and DME replacing **BRG INVALID/DME INVALID**, native BRG/RANGE valid, fresh receiver generation/stamp and positive range sustained at least2s. Verify bearing/range against fixture geometry. **REC** may yield bearing without DME; do not require range there. Restore channel/band/mode and source after the reception check.
6. ILS approach fixture: on a qualified Kobuleti approach, enter ICP NAV U2=`111500`; MFD NAV steering **ILS** (8), **DATA** → **ILS** (4). Require green **LOC** and **GS**, both native validity flags, and live localizer/glideslope presentation on NAV/HUD. Observe continuous deviations, not just tuning. Restore when clear of the approach test. Correct frequency far from the approach is not a valid RF fixture. There is **no autoland**.

## Route, waypoint, mark and timing workflows

| Mouse sequence | Required observation / restoration |
| --- | --- |
| MFD NAV **WYPT** (6), **NEXT** (20), **PREV** (19) | Selected waypoint and displayed coordinates/bearing/range change and return. Mission must contain at least two usable route points. Check range/bearing against ownship export geometry. |
| **SEQ1** (1); **RNG+** (14), **RNG−** (15); **AUTO/MAN** (18) | Sequence overlay, map scale and sequencing mode respond; restore each. Actual automatic leg change requires flying through the route transition, not merely seeing AUTO. |
| **D-TO** (17) | Direct guidance targets the selected route point. To return from mark navigation select **WYPT** until it is active; first click may deselect an already active source, second reselects route. Verify `F22_NAV_MARK_ACTIVE=0`. |
| **WPDSG** (9), then visible **UNDESG** (10) | Designation status and actual A/G target coordinates match the selected waypoint; clear withdraws designation. A changing label without target authority is insufficient. |
| **DATA** (11) → **WYPT** (2) → **UFC** (6), or physical ICP **STPT** | Same selected-point edit page. Record original elevation, U4 enter `1234`, verify committed point elevation and MFD data, then re-enter original magnitude/sign. |
| STPT U2 latitude/U3 longitude | Fixed formats `DDMMmmm` (7digits), `DDDMMmmm` (8digits); U5 during entry toggles hemisphere. Example `4200000`=N42°00.000′, `04200000`=E042°00.000′. Enter invalid `4260000`: **MIN 00-59.999**, no committed change. Cancel by another page. |
| STPT U1 unused waypointID, then U2 latitude, then U3 longitude | NewID alone must not create/select a committed point: **NEED LAT/LON** until both coordinates are present. Full coordinates commit/select it. This is a disposable-mission test: no mouse route was found for deleting that newly created point or undoing the commit. U1 is an edit-ID operation, not a simple existing-point selection control. |
| MFD NAV **MARK/TIME** (5) → **MARK OWN** (7), **PREV/NEXT**, **M-TO** (9) | Capture ownship coordinates, select mark slots, navigate to a populated mark. **MARK TGT** (8) needs a valid real target; it must not invent one if absent. ICP physical **MARK** also captures ownship, despite its older tooltip. |
| Mark data **UFC** (6) → U2 **MARK n**, enter1–9; U3 **DIRECT SELECTED MARK** | Selected slot and mark-direct behavior agree with MFD. Return to route via main NAV **WYPT** as above. |
| Mark UFC U4 **ARRIVAL / UTC** | U1 UTC `120000`; U2 arrival `123000`; U3 an existing route destinationID; U4 **DAY +0/+1**. Require accepted HHMMSS and appropriate timing readouts. Invalid `126060` must be rejected. Restore entered original values/day/destination where they existed. No active mouse clear-manual-clock/clear-arrival route found; use disposable mission state. U5 returns. |

## ALT, minima and recovery intent

ICP **ALT** opens settings. U1 enters pressure: INHG uses four digits (`2992`=29.92inHg); U4 selects HPA (`1013`). Require changed pressure and physically consistent barometric altitude/native readback. U5 toggles **QNH/STD**, with standard pressure reference when STD; restore original mode, pressure and units. Invalid `0000` must leave the original pressure intact.

U2 **MSL FLOOR** accepts0–25000ft (test1200); U3 **AGL FLOOR** accepts0–5000ft (test300). Restore both. Rocker Up opens **ALT DISPLAY**: U1 cycles **HUD BARO/RDR/STBY**; observe HUD source/value and validity (RDR can be unavailable at high altitude), then restore. U2 **MINIMA** test500ft; U3 **MINIMA BARO/RDR** toggle and restore. Actual low/minima alerts require crossing their thresholds in the matching valid source; editing a number does not prove the alert.

ALT DISPLAY U4 **DISABLE CURRENT RDR LOW** is meaningful only with an active radar-low condition; confirm suppression of that condition and proper rearm after leaving it. U5 **RECOVERY** → U1 cycles **NONE/ILS/VISUAL**; observe achieved recovery state and explicit **MANUAL FLIGHT / NO AUTOLAND**. Restore initial intent; U5 returns.

## COM1/2/3: actual tuning, menu and presets

For each radio, record original frequency, power, volume, selected radio. Physical **COM1/COM2** opens and selects that radio. COM3 route: **COM2 → U5 MENU / PRESETS → U2 SELECT COM2 → U5 RETURN**; title becomes COM3. U2 on setup cycles1→2→3→1.

On each main COM page: U1 frequency entry in kHz (`306000`, `128000`, `252000` for COM1/2/3 respectively). Require displayed nominal MHz/AM and **ENTERED**, with fresh native `NOMINAL_HZ` exactly requested and physical `TUNED_HZ` within±1000Hz, `READBACK_VALID/UI_VALID=1`. The raw physical receiver value need not equal nominal. U3 volume enter`37`, confirm native gain0.37; U2 radio power off/on, confirm achieved native power. Restore initial gain/power/frequency.

Preset workflow: tuned test frequency → U5 → U4 **STORE PRESET 1-20**, enter`20`; U5 return → change frequency by25kHz → U5 → U3 **RECALL PRESET 1-20**, enter`20` → U5 return. Require achieved native tuning back to stored frequency, then restore original frequency. Preset20 is deliberately overwritten in this disposable mission. Invalid170000kHz must report **AM 25 KHZ STEP** and preserve tuning. U5 setup → U1 **COMn MENU** must open the DCS communication menu for the selected radio. Clear the actual DCS menu with its visible close control if available; do not assert success from a requested flag alone.

PTT row is read-only. No cockpit mouse PTT/VOIP/crypto control was found; transmit/audio cannot be credited by this button-only script. Receiving/tuning and displaying a menu are separate from actual audible speech exchange.

## Airborne autopilot: all current visible modes

Use an eligible powered airborne aircraft, usable control authority and qualified sensors. First right-click physical **AP** to disconnect; confirm all AP/A/T modes zero. Left-click **AP** opens the active five-row page. A colon marks selected modes; confirm native achieved mode and actual aircraft response over time, then right-click AP between cases to return all axes/A/T off.

| Button | Mode and required observation |
| --- | --- |
| U1 **ATTH** | Captures attitude; active roll/pitch attitude modes1. Observe stable attitude after release. Second click deselects. |
| U2 **HSEL** | Heading mode2. Set target through MFD NAV **HDG** (left bottom,16) → UFC U1 heading digits → same U1; use a small10° change and observe turn/convergence. Restore original heading target, then disconnect. |
| U3 **BALT** | Pitch altitude mode2; captures current altitude absent a prior preset. Observe actual barometric altitude hold; no mouse altitude-target entry exists. |
| U4 **RALT** | Pitch radar-altitude mode3 only with qualified radar altitude. Test at a suitable low-level height, observe capture/hold, then disconnect. At30000ft, refusal is expected if radar altitude invalid, not proof of successful hold. |
| U5 **NAV CPL** | Roll navigation mode3 with qualified selected guidance. Use MFD NAV **WYPT** and usable route, observe steering toward the route; invalid guidance must not produce a claimed valid coupling. Disconnect afterward. |

Current backend functions without an active visible mouse route: **VS HOLD; autothrottle CAS and MACH; numeric ALT/VS/CAS/MACH/RALT targets; AP override paddle and pilot-stick NAV override**. These are binding/native or pilot-axis behaviors but cannot be tested under this button-only requirement without adding a real cockpit route. `ICP_Flight_Pages.lua` contains older AP1/3–AP3/3 menus but is not loaded by current `ICP_System.lua`; those pages must not be used as instructions. All implemented AP modes here are mod capabilities, not a claim that the real F-22 supports them.

## Source trace and stopping rule

Qualified against `Cockpit/Scripts/clickabledata.lua` ICP definitions and AP dual mouse actions; active `Systems/ICP_System.lua`; `UFC_Controller.lua` rows/option/page_step; `COM_UFC.lua`; `Nav_Display_Controls.lua`; `Nav_Entry.lua`; `Flight_Guidance.lua`; `MFD_COMMON/nav_page.lua`; `EFM/source/Autopilot.h`. No runtime changes accompany this card.

If the displayed page/label differs, stop that sequence and inspect the current screen. Record the discrepancy. No hidden command, synthetic sensor, or parameter write may fill a missing physical interaction.
