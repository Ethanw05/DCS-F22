# Pilot controls — 2 November 2026

This is the user's selected layout, with the subsequent ACM/per-target
clarifications. It supersedes the earlier WMS/Hornet layout. It is not a claim
of an authenticated F-22 switch matrix.
[Implementation and evidence](resources/research/USER-PILOT-LAYOUT-2026-11-02.md).

| Button | Action |
| --- | --- |
| Weapon release / red button | A/A: launch selected missile. A/G: release selected weapon through the existing consent/program owner. Gun remains on the trigger. |
| Master Mode Control Button — tap | Cycle NAV → A/A → A/G → NAV. A/A restores the last selected A/A weapon mode. |
| Master Mode Control Button — hold 0.5 s | Select A/A once. Release does not also cycle a mode. |
| Pinky — ground | Toggle NWS through the qualified physical steering owner. |
| Pinky — airborne A/A | Undesignate only the selected/priority air target and break its acquisition/lock. Preserve other designations and radar returns. |
| Pinky — A/G | Clear the current ground designation/track. Stored PP weapon-target slots are separate. |
| Pinky — NAV | If no radar target is selected and a NAV designation exists, clear that NAV designation; otherwise reject the selected radar target. |
| Paddle | Disengage autopilot. |

| Hat | Forward / up | Aft / down | Left | Right |
| --- | --- | --- | --- | --- |
| Trim | Nose down | Nose up | Left wing down | Right wing down |
| TMS — normal radar search/tracking | Tap: designate/bug target under cursor. Hold 0.5 s: STT the selected target. | Cancel current acquisition/tracking and restore the saved search mode. | Tap: IFF SCAN. Hold 0.5 s: IFF LOS. | Tap: step priority target. Hold 1 s: RWS/TWS. |
| TMS — actual ACM context | Boresight acquisition | Vertical acquisition | IFF SCAN/LOS | Wide acquisition |
| DMS | HUD focus | Tactical/primary MFD focus; repeated presses stay there | Left MFD focus | Right MFD focus |
| CMS | Dispense selected normal program | Stop dispensing | Previous normal program | Next normal program |
| S6 | Increase range | Decrease range | Expand out | Expand in |

S6 depress restores the radar's normal view without recentering the antenna or
clearing the target. NAV directional scale actions use its existing scale owner;
normal-view depress is radar-only. The lower MFD remains reachable through its
explicit focus function and bezel clicks.

## TMS release and context rules

All TMS command actions execute on release. Holding emits no repeated command.
In normal radar modes, exactly one short or long action is selected. STT uses
the selected file and cannot fall back to a different target under the cursor.
Changes of power, master mode, display focus/format, selected file or ACM
context cancel applicable held actions; release cannot resurrect them.

In ACM, forward/aft/right select the acquisition patterns for short or long
presses. They do not also issue bug, STT, target-step or RWS/TWS commands.
ACM context is retained during its confirmed lock; weapon-family names or HUD
focus alone do not manufacture an ACM context. Pinky is the selected-target
reject control. Normal-search STT/RWS-TWS holds require radar focus.

A/G TMS forward and cursor press retain the real ground-preview lifecycle:
press establishes a temporary cursor preview; release commits once. A mode,
focus, format or power change cancels it. IFF uses its dedicated scan intent
and never invokes ground INTL. Ground radar has one live designation; it is
not an A/A multiple-designation controller.

## Rejecting one target

In normal search, put the cursor on that target and tap TMS forward, or step
priority with TMS right / MFD NEXT/PREV. Press pinky to remove that designation.
An existing secondary designation becomes priority; other returns remain on
the scope. The rejected file is excluded from automatic ACM reacquisition until
an explicit acquisition-pattern selection or manual designation rearms it.
This suppression does not delete the measured file or its independent support
obligations. In ACM, use the MFD target controls when you need an explicit
priority choice rather than changing an acquisition pattern.

## Binding rows and weapon selection

Bind **Master Mode Control Button** to the small index-finger side button and
**Pinky Button** to the pinky control. Actual button numbers are not guessed.
The existing red release, paddle, trim, TMS, DMS and CMS assignments retain their
command identities and take the behaviors above. S6 remains manually bindable.

The user's subsequent WMS selection adds these controls:

| WMS input | Action |
| --- | --- |
| Forward | Select A/A gun and gun acquisition. |
| Up | Select AIM-120 / medium-range missile mode. |
| Aft | Select AIM-9 / Sidewinder and request boresight ACM. A confirmed radar lock is retained. |
| Down | Enter A/G and restore the last selected A/G munition and its delivery profile, including when leaving ground gun. |
| Depress — short release | Step to the next station carrying the same munition; works for A/A missiles and A/G stores. |
| Depress — hold 0.5 s, then release | Cycle A/G munition types once. No action for A/A weapons, gun or NAV. |

Direction reselection does not step stations. Depress executes on release so a
long hold cannot also trigger the short action. Power/master-mode or selected
station/munition changes cancel a pending depress. A/A STORES retains its
existing selection and STEP controls. The auxiliary dogfight function remains
optional. These WMS directions are the user's chosen convention.

Radar SETUP provides BORE / VERT / WIDE acquisition entry and SEARCH return.
Gun selection requests gun acquisition. AIM-9 selection requests boresight ACM,
so TMS forward/aft/right immediately choose boresight/vertical/wide acquisition
with HUD or radar focus. An existing confirmed lock is retained; rejection or
track loss returns to the requested acquisition pattern. The mode button or an
external entry into AIM-9 restores its saved ACM pattern, defaulting to boresight
if it previously used normal search. Selecting AIM-120 restores the saved BVR
search. A silent radar stays silent. A nearby target does not switch modes.

Pinky uses 10714, mode button 10720; their alternate function-named bindings
15014/15020 feed the same held-input owner. Other hat/function pairs retain the
base-command + 4300 convention. Existing saved physical bindings are preserved;
buttons, axes, reformers and removals are unchanged. WMS uses 10728/10730/10729
for forward/up/aft and new commands 10755/10756 for down/depress; alternate
function names use the same +4300 convention, including restored 15028–15030.
Bind the new WMS entries manually; no hardware button numbers are guessed.

## IFF status

TMS left → Radar_IFF → IFF_Provider → NativeIFF → the shared DCS IFF service.
AESA_Control initializes measured contacts as unknown; radar detection itself
does not supply friend/foe truth. Automatic interrogation is already enabled by
default and uses the same provider. Manual SCAN/LOS selects a different intent,
not a second identity service. Only a matching positive native reply can add
friendly evidence; no reply remains unknown.

Request, provider and consumer checks pass offline. Native service registration,
actual in-flight replies and loaded-host qualification remain unverified in the
saved current-host evidence. The IFF binding is connected; that does not prove
the simulator answered an interrogation. The implementation retains its current
radar/electrical and owned-track availability gates.

Installation hashes and offline checks do not establish DCS flight results.
