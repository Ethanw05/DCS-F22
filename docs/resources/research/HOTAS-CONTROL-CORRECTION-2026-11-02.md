# HOTAS correction and pilot control map — 2 November 2026

Historical record, superseded later the same day by the
[task-control implementation](HOTAS-TASK-IMPLEMENTATION-2026-11-02.md) and
[current pilot map](../../HOTAS-BINDING-NAMES.md).

For the wider F-22 evidence review and cross-aircraft differences, see
[F-22 HOTAS source review](F22-HOTAS-CROSS-AIRCRAFT-2026-11-02.md).
The retained weapon-hat directions remain mod conventions; this implementation
does not establish an authenticated production F-22 switch layout.

Implemented in the existing combat input route; no second service. Physical
command IDs and saved button assignments remain unchanged. “Sensor Hat” is now
**DMS Hat** and “Weapon Hat” is **WMS Hat**. These describe roles, not proof of
the production F-22/F-35 grip layout. Saved control names are metadata; runtime
input identity remains the DCS command/device/value tuple.

## Adopted behavior

| Control | Behavior |
| --- | --- |
| DMS up / down / left / right | HUD / primary / left / right display focus. Down never designates a ground target. |
| TMS forward, radar focused | Designate in NAV and BVR; on ground radar, acquire through the existing press/release preview transaction. |
| TMS aft, radar focused | Reject designation / break lock. |
| TMS right short / one-second hold, BVR | Step target / toggle RWS–TWS. |
| TMS left short / hold, radar focused | IFF interrogation / line-of-sight interrogation. No MADDOG side effect. |
| TMS forward / aft / right, ACM | Boresight / vertical / wide acquisition. ACM is an actual acquisition context or HUD/SRM/gun context; AMRAAM selection alone is not ACM. |
| WMS | Existing explicit gun/AIM-9/AIM-120/NAV choices retained. Selection continues through the weapon owner. |
| Range increase/decrease | Existing STECS buttons 24/25: step radar range when radar focused; step map scale when NAV focused. |
| Zoom forward / aft (new rows) | Magnify / reduce the focused radar view, or change NAV map scale. No hardware assignment is invented. |
| Zoom depress (existing button) | Cycle expansion through the existing owner; NAV steps map scale inward. |
| Restore Radar Normal View (new row) | Remove radar magnification without resetting designation or antenna elevation. |
| Toggle AIM-120 Visual / MADDOG (new row) | Explicit access to the existing weapon function, separated from IFF. |

Commands 10748/10749/10750/10751 are the new visual-mode, zoom-in, zoom-out and
normal-view rows. New directional zoom rows have the same functional-alias
ownership as existing hat rows; simultaneous aliases cannot release one another.

The earlier failure came from treating every AMRAAM master-mode TMS action as
ACM: forward selected boresight instead of designating and right selected wide
scan instead of target-step/search control. The DMS-down ground-acquisition
overload is also removed. Delayed actions are canceled by mode, format, focus
or power changes and require a fresh physical press.

## Provenance and scope

- [F-16C developer manual, HOTAS table p.82](https://www.digitalcombatsimulator.com/upload/iblock/702/g3681i5nju34fotig6rjizhah94890qo/DCS%20F-16C%20Early%20Access%20Guide%20EN.pdf#page=82): BVR TMS designation/rejection, interrogation and short/long target/search actions inform the targeting route.
- [F/A-18C developer manual, p.172](https://www.digitalcombatsimulator.com/upload/iblock/8d7/2s3e89jqknz7xmti8hrhe1bjt2uw1s3e/DCS%20FA-18C%20Early%20Access%20Guide%20EN.pdf#page=172): spatial display control and separate ACM acquisition context inform the focus/ACM separation. Its A/G radar section documents cursor-accessible range selection; HOTAS range need not be a dedicated hat on every aircraft.
- [F-35 research](F35-HOTAS-DEEP-RESEARCH-2026-11-02.md): separate DMS/TMS/cursor/zoom roles and focus-directed zoom. Forward/aft zoom directions, retained weapon-choice layout and spatial DMS arrangement are adopted mod choices, not authenticated F-35 detents or an alleged universal MIL mapping.

Radar zoom factors and ground expansion limits remain the existing mod values.
Visual expansion does not increase sensor accuracy or detection reach. Native
ground expansion uses existing patch admission; normal view cancels pending
expansion without creating a new track. VSR retains its two-state expansion.
Unsupported pages do not fall through to an unseen radar. SAR remains retired.

## Verification

39 focused Lua-host checks passed across `test_hotas_workflows`,
`test_hotas_names`, `test_radar_hat`, and the retained `test_amraam_workflow`
cases. Three superseded AMRAAM tests that required the erroneous always-ACM /
TMS-left-MADDOG mapping were replaced by the independent workflow cases.
The native interleave test additionally attempted in `test_radar_sam` could not
run without its external executable; it is not counted as passed. The historical
`tests/test_combat_controls.py` runner cannot start because its referenced
`tests/test_display_startup.py` was already absent; the current host cases above
exercise the changed owners directly.

Luacheck 1.2.0 / Lua 5.1 reported no new findings and seven baseline findings.
Existing long routing/ground-control functions retain their previous structural
debt; the focused input changes do not claim whole-file complexity compliance.
No new sensor, release, identification or navigation simulation owner is added.
Installed file hashes and unchanged saved button assignments are checked by the
installation receipt outside the source tree. Actual in-DCS flight qualification
remains pending; no simulator session was launched or interrupted.
