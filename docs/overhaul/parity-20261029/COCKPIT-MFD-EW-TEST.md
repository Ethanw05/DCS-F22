# Cockpit control test: displays, defensive systems and flight indications

Status: source-qualified pilot workflow, **not an executed result**. Use the one
combined mission and a read-only telemetry observer. Perform every action below
with the visible cockpit mouse controls. The user also explicitly permits normal
MFD OSB keyboard bindings when camera access prevents reaching a bezel. Record
those separately as MFD-key tests; they do not validate mouse hitboxes. Verify
the actual DCS binding before using it. Command numbers in source references
identify ownership only; hidden device commands and parameter writes remain
forbidden. Record each actual screenshot, click/hold/release or bound key press,
model time, resulting telemetry and verdict. A screenshot proves appearance; current native readback
proves the corresponding state. Neither alone proves the other.

## Locate the actual controls

`Cockpit/Scripts/clickabledata.lua` sets `use_pointer_name=true`; clickable targets
are named EDM connectors. There are no screen pixel coordinates in this contract.
Camera, zoom, viewport and head position change screen locations. Locate each
button in a fresh cockpit screenshot, hover to verify its tooltip, then click its
physical bezel. Reacquire the screenshot after camera movement. Do not interpret
the text label's center as a guaranteed clickable hitbox.

| Display | Clickable connector family | Draw arguments | Format telemetry prefix |
| --- | --- | --- | --- |
| Left MFD | `L_MFD_1_PNT` through `L_MFD_20_PNT` | 801–820 | `F22_LMFD_` |
| Right MFD | `R_MFD_1_PNT` through `R_MFD_20_PNT` | 841–860 | `F22_RMFD_` |
| Lower/center MFD | `B_MFD_1_PNT` through `B_MFD_20_PNT` | 861–880 | `F22_CMFD_` |
| Primary MFD | `PMFD_1_PNT` through `PMFD_20_PNT` | 821–840 | `F22_PMFD_` |

The source geometry in `MFD_COMMON/display_layout.lua` places OSBs1–5 across
the top left-to-right, 6–10 down the right edge, 11–15 across the bottom
right-to-left, and 16–20 up the left edge. MENU is OSB13, bottom center; RTN is
OSB12, immediately to its right. This is a source orientation guide, not a
screen-coordinate calibration. All 80 main-display buttons enable release
messages. UFC pushbuttons also enable releases, including both AP mouse buttons.

The layout uses each display's CENTER/RIGHT/DOWN basis. Representative connector
coordinates below are dimensionless normalized layout coordinates, not pixels
or clickable polygon bounds:

| Display | MENU connector x | MENU y fraction | Half LCD width, metres |
| --- | ---: | ---: | ---: |
| LMFD | 0.00005478 | -1.14395992 | 0.0774774849 |
| RMFD | 0.00540497 | -1.14395994 | 0.0774774998 |
| CMFD | -0.00309690 | -1.14623359 | 0.0774774998 |
| PMFD | 0.00083712 | -1.16648633 | 0.0932006910 |

If a control is visually clipped or cannot be hovered, record that UI defect and
adjust the camera to expose it; do not manufacture a button success by writing
its parameter. The layout's recorded EDM SHA256 is
`da19b6bfa93081219eef0cc01610cf6fc8e506c9faf7f420b597427721e5d732`.

## All four display routing and appearance

Record all four initial `FORMAT`, `VIEW`, `PRESENTED_FORMAT`, and `F22_SOI` values.
With electrical and display supplies valid, run this independently on **each**
of LMFD, RMFD, CMFD and PMFD:

1. Click MENU. Require that display's visible menu and `FORMAT=0`,
   `PRESENTED_FORMAT=0`; the other three selected formats must stay unchanged.
2. Click each destination in the table, one at a time. Require its visible page,
   matching `FORMAT`/`PRESENTED_FORMAT`, and `VIEW=0`.
3. From that page click MENU, then RTN. Require return to that same page. Click
   MENU before selecting the next destination.
4. Restore the original page by its menu destination. Restore any original
   nested view through its visible controls, and restore original focus by
   clicking an appropriate visible control on the original display.

| MENU button | Destination | Format code | Useful healthy observation |
| --- | --- | ---: | --- |
| 1 | TSD | 1 | Radar/tactical page visible; this alone is not detection evidence |
| 2 | NAV | 7 | Selected steerpoint and navigation data visible |
| 3 | STORES | 6 | Native inventory labels/counts visible |
| 4 | DEF | 13 | EW/CM status and normal-bank label visible |
| 5 | ADI | 11 | Attitude presentation visible, no text clipping |
| 6 | ENG | 8 | Left/right engine readouts independently visible |
| 7 | FCS | 9 | Current FCS and GCAS indication visible |
| 8 | FUEL | 10 | Fuel quantities visible with valid source flags |
| 9 | CHECKS | 12 | Checklist controls and text visible |
| 10 | IRST | 14 | Installed-pod availability/status visible; no invented contacts |

Check visible label placement, text overlap, correct active-page highlight and
usable bezel hitboxes in every screenshot. Format telemetry cannot establish
those visual properties. Default new-cockpit pages are NAV/DEF/STORES/TSD for
LMFD/RMFD/CMFD/PMFD, but restore the **observed** initial state.

## DEF: normal controls, ECM and CM programming

Select MENU → DEF on a clearly visible display. Record initial CM mode, normal
bank, edit bank, direct bank, saved values, mute, range and ECM request/actual state.

| Visible action | Required observation | Restoration |
| --- | --- | --- |
| PROG, OSB1 | `F22_CM_NORMAL_BANK` advances 1…10 then wraps; edit/direct bank unchanged | Continue through 10 total clicks back to initial bank |
| MODE, OSB2 | `F22_CM_MODE` visits 1 MAN, 2 SEMI, 3 AUTO; distinguish unavailable auto source from ready state | Three total clicks restore original mode; revoke outstanding consent |
| RNG+, OSB14; RNG−, OSB15 | `F22_DEF_DISPLAY_RANGE_NM` follows 5, 10, 20, 40, 80, 160 with bounded endpoints; visible scale changes | Return to initial scale |
| MUTE, OSB18 | `F22_RWR_MUTE` toggles and selected label changes; threat records must not disappear solely because audio is muted | Click again |
| ECM, OSB6 | `F22_ECM_REQUESTED` changes; after native processing `HOST_VALID=1`, `ACTIVE` agrees, `PENDING=0`, `FAILED=0` | Click again if needed and verify original requested/actual state |

ECM evidence has three separate levels. The switch/request is pilot intent.
Native active readback is command acceptance. Actual common effect requires
`F22_ECM_TRANSMITTING_VALID=1`, `F22_ECM_TRANSMITTING=1` and a new
`F22_ECM_EFFECT_TIME`. Enemy receiver degradation needs an independently observed
receiver experiment; do **not** report ECM effectiveness from the first two.

For held-button behavior, press and hold visible PROG for 0.8 seconds, release,
and verify exactly one bank increment. Click again and verify exactly one more.
Restore the initial bank. Repeat on all four displays. A single mouse cannot
simultaneously hold one left-button control and independently left-click another
to force a page/focus change. Do not claim that cross-page held-owner experiment
from sequential clicks or substitute a direct command; record it as unperformed
unless the actual mouse interface supports the needed gesture.

For the visible CM draft workflow:

1. Click SETUP, OSB10. Require `VIEW=1`; record
   `F22_CM_PROGRAM_SELECTED`, normal/direct banks and all four saved fields for
   the selected bank. Choose a valid bank using BANK, OSB1, if needed.
2. Click CHAFF, OSB2, once. Require draft `F22_CM_PROGRAM_CHAFF` advance modulo5,
   `F22_CM_DRAFT_DIRTY=1`, and the saved `F22_CM_PROGRAM_<bank>_CHAFF` unchanged.
   Click REVERT, OSB9; require original draft, dirty 0, unchanged saved values.
3. Exercise FLARE, OSB3; INTVL, OSB4; CYCLES, OSB5 independently, reverting
   each edit. Expected bounds: chaff/flare0…4; interval 0.1/0.25/0.5/1/2 seconds;
   cycles1…8. These are game programs, not authenticated ALE-52 presets.
4. Change a valid field, click SAVE, OSB8; require saved selected-bank field
   changes, dirty 0, error 0. Reopen/reselect the bank to demonstrate persistence
   within this cockpit session. Restore the original saved field by the visible
   cycle control, SAVE again, and verify all original fields.
5. Optionally set both chaff and flare to 0 and SAVE: require
   `F22_CM_DRAFT_ERROR=1`, original saved program unchanged. REVERT must restore
   a valid draft. This edits configuration only and does not dispense anything.
6. Restore original edit bank, normal/direct selections and mode; RTN, OSB12,
   returns to the primary DEF page. Switching edit banks must not change the
   normal or direct dispense bank.

With a real missile/radar threat fixture, SEMI must show a genuine awaiting
consent state before CONSENT appears at OSB3. Click visible CONSENT only when
present; require a new native threat event, program-start sequence, actual
inventory/export decrement and matching completion. AUTO can expose CONSENT
before a threat as authorization; authorization alone is not dispensing. REVOKE
and STOP are conditional visible controls. Restore MAN/original mode and revoke
consent before leaving the threat experiment.

**Mouse-only coverage gap:** current `clickabledata.lua` and DEF controls expose
no dedicated CM system OFF/STBY/ON, self-test, direct-bank selector, manual
normal/direct dispense or individual chaff/flare cockpit button. They have
HOTAS/internal command routes, but those are not mouse cockpit tests. Report
these as unavailable through the current mouse UI; do not inject their commands
or count the prior scripted tests as cockpit clicks.

## FCS, GCAS and resource presentation

MENU → FCS. Require `EFM_FCS_VALID=1`, `F22_FCS_DISPLAY_VALID=1`, and
`F22_FCS_MODE_VALUE=EFM_FCS_MODE` with current physical generation/time. Press
and hold GCAS, OSB6, once. Require exactly one `EFM_GCAS_ENABLED` transition, matching
`F22_GCAS_STATE_VALUE=EFM_GCAS_STATE`, `F22_GCAS_DISPLAY_VALID=1`, and selected
label agreement. Continue holding for 0.8 seconds to check no repeat, release, then click once
to restore the initial selection. Enabling away from terrain may show an
unavailable/inhibited state; do not call selection a successful terrain recovery.

The pilot route is 11760 and the forwarded native route 11761. This source fact
helps diagnose a failed click; neither command is an allowed test input here.

MENU → ENG, FUEL and ADI on each display. Compare visible independent left/right
readouts with current native owner values and per-field valid flags. Record
unavailable markers rather than treating missing data as zero. Normal observations
cover electrical/engine/fuel/oxygen indications; they do not qualify generator
failure, engine shutdown, hydraulic failure, damage or emergency power recovery.
Do not disrupt the airborne platform to manufacture those conditions mid-suite.

MENU → CHECKS. Click START/TAXI/T/O/LAND/STOP at OSBs1–5 and require views0…4.
Click FAULTS, OSB6, then REF, OSB10, and RTN, OSB12: require views5→6→5.
NEXT/PREV scroll real fault records if present; ACK must acknowledge a current
occurrence, not create one. No active fault means no fault-acknowledgement proof.

## Actual UFC autopilot mouse workflow

Use the visible AP key (`ICP_AP_PNT`), not legacy `ICP_Flight_Pages` option order.
**Left click opens the current AP menu; right click explicitly disconnects AP
and autothrottle.** Option1…5 are the visible UFC line-select buttons
`ICP_OP1_PNT`…`ICP_OP5_PNT`.

1. Left-click AP. Require `F22_UFC_PAGE="AP"`; rows are ATTH, HSEL, BALT,
   RALT and NAV CPL in that order. A colon marks selected modes. Take a screenshot.
2. Right-click AP. Record initial `F22_AP_OFF_SEQUENCE` and require a new
   sequence plus `F22_AP_ACTIVE`, `F22_AP_AT`, `F22_AP_ROLL_MODE`,
   `F22_AP_PITCH_MODE`, `F22_AP_OVERRIDE`, `F22_AP_NAV_OVERRIDE` all 0. The UFC
   should progress from `AP / AT OFF REQUESTED` to `AP / AT OFF`; do not accept
   request text alone. `AP OFF NOT CONFIRMED` is a failure requiring investigation.
3. Immediately left-click AP if needed, select Option1 ATTH and verify native
   roll/pitch mode 1, then select Option3 BALT. Require retained roll mode 1,
   active 1/pitch mode 2 and the
   correct selected row. Record current barometric altitude and geometric export
   altitude at capture. Allow 5 seconds settling, then observe 20 seconds continuously.
4. Compare `F22_AP_ALT` feet against the capture's `F22_ALT_BARO_FT`, and compare
   physical `export_alt` metres against its own capture value. Use the existing
   60 metre drift threshold; do not compare barometric altitude directly with
   geometric MSL. Require current barometric valid/stamp and native hold mode
   throughout. This proves the measured hold, not merely engagement.
5. For repeated-click transport, open AP again after release and verify the same
   menu responds; do not accidentally select BALT twice and toggle it off.
   Leave verified roll hold plus BALT engaged for later EW/radar/weapon
   observations. BALT alone does not hold roll; do not leave roll mode 0 during
   prolonged page work. Require valid exported attitude and watch physical bank.

ATTH/HSEL/RALT/NAV CPL are existing implementation rows; their presence is not
documentation that the real F-22 has those autopilot modes. If tested separately,
record actual native mode, qualified sensor source and physical response; restore
BALT using visible AP controls. Do not claim unsupported modes from a lit label.

## Evidence and unresolved work

For each workflow retain before/after screenshot identifiers, actual mouse
gesture or verified normal MFD OSB key binding, model timestamps, scoped raw
observation rows, initial state, final
restoration and explicit PASS/FAIL/NOT_TESTED. Missing telemetry means
unverified, even when the page looks plausible. A successful direct-device run
from the earlier automated suite is separate evidence and cannot be relabeled
as a mouse interaction or a normal keyboard interaction. Unassigned MFD actions
remain untested until a normal binding exists; no hidden command substitute is
allowed. The installed CMFD OSB 1–20 defaults were all unassigned at the live
run checkpoint; no saved keyboard overrides or binding changes were present.

Source basis: `clickabledata.lua`, `MFD_COMMON/display_layout.lua`,
`Systems/Display_Routing.lua`, `MFD_Controls.lua`, `Defensive_Controls.lua`,
`EW_Programs.lua`, `EW_System.lua`, `MFD_Controller.lua`, `ICP_System.lua`,
`UFC_Controller.lua`, `Pilot_Warning_System.lua`, `Flight_Guidance.lua`, and
`EFM/source/RAPTOR.cpp`. No runtime or harness changes accompany this checklist.
