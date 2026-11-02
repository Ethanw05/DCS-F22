# HOTAS controls — 2 November 2026

Current adopted layout. These are aircraft analogues with explicit adaptations,
not an authenticated production F-22 switch matrix.
[Evidence and implementation decisions](resources/research/HOTAS-TASK-IMPLEMENTATION-2026-11-02.md).

| Control | Action |
| --- | --- |
| WMS forward | Select A/A, restoring the last missile family. Repeated selection does not toggle to NAV. |
| WMS left | Select A/G. Repeated selection retains delivery programming. |
| WMS aft | Select NAV. This direction is our adaptation. |
| NWS / Missile Step, on the ground | Toggle steering through the qualified physical steering owner. |
| NWS / Missile Step, airborne A/A | Short: next station in the current MRM/SRM family. Hold 0.5 s: switch MRM/SRM. Never rejects a target. |
| NWS / Missile Step, A/G | Short: cycle supported CCIP/AUTO delivery. Hold has no additional action. |
| TMS forward | Designate through focused TSD/radar; HUD ground designation in A/G. In an actual ACM context, select boresight. |
| TMS aft | Reject/clear designation; in ACM, select vertical acquisition. NAV also clears its shared designation. |
| TMS right | Short: step air targets. Hold 1 s: RWS/TWS. In ACM, wide acquisition. No ground-scan side effect. |
| TMS left | Short/held air interrogation. No MADDOG or ground-interleave side effect. |
| DMS up / left / right | Focus HUD / left / right display. No sensor execution on repeated focus selection. |
| DMS down | Focus primary; when already there, focus lower display. Another press returns to primary. |
| Select Lower MFD Focus | Direct focus access, replacing the generic SCS/DMS-depress execute action. |
| CMS forward / aft / right / left | Normal selected program / authorize or consent / revoke and stop / direct selected program. |
| Expand / FOV button | Cycle expansion on the focused supported format. |
| Zoom forward / aft | Magnify / reduce radar view, or change NAV map scale. Unassigned until bound. |
| Restore Radar Normal View | Remove radar expansion without designation or antenna reset. |
| Range increase / decrease | Change focused radar range or NAV scale. Separate from radar expansion. |
| Trigger / weapon release / paddle | Existing gun-trigger stages, missile/bomb release and autopilot disconnect retain their owners. |

Selecting Sidewinder or gun alone no longer turns TMS into ACM commands.
HUD focus or actual radar acquisition context determines that behavior.
Ground-designation holds survive updates until release. Changing mode, format,
focus or power cancels them; a canceled hold cannot commit later.

## Saved physical assignments

| Device | Button | Result |
| --- | --- | --- |
| STECS | 32, previously direct gun | WMS A/A |
| STECS | 30, previously direct AIM-9 | WMS NAV |
| STECS | 19, previously A/G–NAV toggle | WMS A/G |
| STECS | 31 | Auxiliary direct AMRAAM selection retained |
| STECS | 24 / 25 | Range increase / decrease retained |
| Warthog stick | 3 | Corrected NWS / station-step / family-change behavior |
| Warthog stick | 5 | Expand / FOV button retained |
| Warthog stick | Existing TMS, DMS, CMS, trigger, release and paddle buttons | Same assignments, corrected context rules above |

WMS forward and left follow the public F-35 demonstrator actions. NAV aft and
four-display DMS selection are adaptations. STECS A/G remains at its existing
physical button: its WMS-left label describes the logical action, not a claim
that button 19 lies on the other weapon hat. No new zoom assignment is guessed.
Direct gun, AIM-9 and AMRAAM selection remain as function-named rows.
The invented weapon-family hat and five-way radar-hat labels are removed;
useful radar commands remain individually bindable. The former CMS-depress
Bank 3 action remains a function-named auxiliary control.

## Input ownership and migration

HOTAS_Controls.lua supplies both profiles. Adopted hat roles have independent
function-named rows, using base ID + 4300. Both normalize through one held-input
router into the existing owners; these are alternative bindings for one action.

WMS commands: 10752 A/A, 10753 A/G, 10754 NAV. Direct selectors 10728/10729/10730
and NAV 10721 keep their functional identities and default keyboard combinations.
Only the three STECS assignments above migrate; affected display names refresh.
All other command/value/device tuples, axes, removals and reformers survive.

Unassigned aliases for retired hat labels are removed: 15012, 15013, 15021,
15028–15030, 15041 and 15043–15047. Saved profiles are checked for these hashes
before installation. No compatibility controller is added.

Offline checks and installation hashes do not establish in-DCS flight results.
