# User-selected pilot layout — 2 November 2026

Authority: the user's explicit button/hat table and subsequent clarification
that ACM TMS controls acquisition patterns and pinky should reject one selected
target. This replaces the prior Hornet WMS layout. It is a chosen mod interface,
not an authenticated F-22 mapping or a claim that a single real aircraft uses
this complete combination. Current instructions:
[HOTAS-BINDING-NAMES.md](../../HOTAS-BINDING-NAMES.md).

## Behavior and ownership

- Combat_Logic interprets input; Combat_System forwards to existing owners.
  Command 10720 is the mode button: short release cycles NAV/A/A/A/G, and a
  0.5-second hold selects the saved A/A mode once. Releasing a consumed long
  hold does not also cycle. External master-mode changes cancel pending input.
- Command 10714 is pinky: qualified on-ground NWS toggle, airborne selected
  target rejection, or the current ground/NAV designation as applicable. It
  no longer steps missiles or toggles A/G delivery. Paddle and red release
  retain their actual autopilot/Weapon_System owners and paired release edges.
- DMS chooses HUD, primary/tactical, left or right focus. Down is absolute;
  it no longer toggles to the lower MFD. Explicit lower focus remains available.
- CMS forward dispenses the normal selected bank; aft stops the existing
  dispenser; left/right decrement/increment that same bank with 1–10 wrap.
  Editing bank and direct bank are separate. An active program retains its
  captured parameters; changing selection does not restart or mutate it.
  EW_System owns execution, supply qualification and observed effects. The
  new previous-bank command is 11117; no second dispenser or consent owner.
- A/A STORES exposes GUN/AIM9/MRM and STEP using existing Combat/Weapon routes.
  The subsequent user-selected WMS amendment below adds physical hat names.
  Radar SETUP exposes BORE/VERT/WIDE entry and SEARCH return. The 3 November
  AIM-9 amendment below adds automatic ACM entry on weapon selection;
  no range/proximity heuristic invents a transition.

## Release-based TMS

All TMS actions are classified and emitted on release. Normal-mode forward
hold threshold is 0.5 seconds, right is 1 second, and IFF left SCAN/LOS uses
0.5 seconds. These timing choices are explicit mod policy except where noted
in the reference below. A long forward/right press does not first issue the
short bug/step action. Mode, focus, format, power, selected-file and ACM-context
changes cancel applicable held input. Aliases share physical ownership, so
overlapping bindings and repeated downs cannot multiply an action.

Normal radar forward short uses a soft cursor designation even in RWS; it
does not request native acquisition. Long requests STT only for an existing,
fresh selected file and never falls back to a different cursor target. Right
short steps priority; right long toggles RWS/TWS. Aft cancels current tracking
and restores the saved search. The radar's native acquisition/confirmation
chain remains authoritative; a pilot request does not fabricate a lock.

In actual ACM context, forward/aft/right choose boresight/vertical/wide for
both short and long presses. Left remains SCAN/LOS IFF. ACM control context
survives the native STT indication hiding its acquisition box. Weapon name or
HUD focus alone does not infer ACM. The simplified direct vertical selection
is a mod adaptation; it is not the F-16 MLU's complete NO-RAD two-step behavior.

Ground TMS forward/TDC retain their preview-on-press, commit-on-release chain.
Return-to-search cancels track/preview while preserving the last coordinate;
pinky clears the current designation. The ground owner does not expose the
multiple air-target designation model, and these actions do not erase stored
PP bomb-target slots.

## Selected-target rejection

Radar_Pilot_Control is stateless intent handling over the existing
Radar_Computer files, not another radar/filter/tracker. New command identities
are 10661 return-search, 10662 soft-bug, 10663 STT-selected and 10664
reject-selected. NEXT/PREV use the same priority-step handling.

Rejecting the selected file cancels its pending/confirmed native acquisition,
removes only its designation and promotes an existing secondary. It does not
delete measured returns, other designated files or separately required missile
support. The rejected file is excluded from immediate automatic ACM
reacquisition until a deliberate acquisition-pattern selection or manual
designation rearms it. The flag lives on the bounded existing file and retires
with that file/source reset. No exclusion list or second track database exists.

## IFF evidence and actual path

Primary aircraft reference: [Lockheed Martin 16PR15269, F-16 MLU Tape M2
pilot's guide, 15 March 2000](https://pdfcoffee.com/f-16-mlu-manual-part-2-pdf-free.html),
printed p.34, RDP-1236, documents short-left SCAN and long-left LOS; its p.43
describes the separate ACM NO-RAD behavior. TMS left is not a documented fourth
ACM acquisition pattern in this reference. These are F-16 evidence, not F-22
authentication. The primary [2014 F-16AM weapons manual mirror](https://pdfcoffee.com/ci1f-16am-34-1-1-20141001-fach-3-20141007pdf-pdf-free.html)
also identifies AIFF interrogation in its ACM control material; configurations
and software tapes must not be silently combined.

Actual source trace: Combat_System → Radar_System → Radar_IFF → IFF_Provider
control mailbox → NativeIFF → shared DCS IwWorldIFF query → native result
mailbox → IFF_Native_State → Radar_IFF matching owned track/request/epoch.
AESA_Control initializes each own measurement's IFF to unknown. NativeIFF
queries only current uniquely bound owned-radar candidates; it does not obtain
target team truth from a scene enumeration. A positive matched reply can supply
friendly evidence; missing, invalid or negative replies remain unknown.

Automatic interrogation is enabled by default and uses the same owner/provider.
Manual SCAN/LOS is an alternate request mode, not a duplicate identity service.
Dedicated HOTAS scan command 10665 bypasses the saved A/G INTL overload on
10619, while keeping that surface control working. Existing radar/electrical,
native service/profile, context, clock and association gates remain in force.

The current NativeIFF.cpp includes a version/signature-qualified shared-service
adapter. The saved current-host qualification record still marks live service
registration and actual replies unqualified. Passing request/provider/consumer
checks cannot establish loaded DLL identity, successful in-flight queries or
real RF behavior. No new native DLL or IFF simulation is installed here.

## Verification and scope

102 focused checks pass. The prior NWS missile-step/family-toggle, WMS and
primary/lower DMS expectations were remade against the user's new contract;
the underlying station-step behavior is verified through function/MFD selection.

Focused actual-owner checks exercise mode taps/holds; physical NWS; release-only
TMS; state/focus/power cancellation; STT selection without cursor fallback;
per-target rejection and ACM reacquisition suppression; native acquisition
mailbox request/cancel; ground coordinate preservation; CMS bank selection and
actual dispensing/stop; MFD weapon choice; IFF request/provider/consumer state;
input row identity and Lua 5.1 compilation. New code passes pinned Luacheck
1.2.0 against f640510 without new diagnostics.

An additional pre-existing IFF indicator-layout test fails its old position
assertion (.6478 expected versus .7505 actual). The indicator source is unchanged
from f640510; its functional IFF consumer cases pass. That cosmetic test is
recorded separately, not reported as passed or used to establish host effects.
The removed legacy cockpit fixture also prevents the obsolete test_nws_hud.py
script from running; physical pinky/NWS behavior is covered by the current
actual-owner cases rather than reviving that fixture.

Validation, decision-outcome coverage, per-function baseline review and install
receipts are outside distribution in `F22-Build/pilot-layout-20261102/`.
Coverage is scoped if/elseif outcome evidence, not MC/DC or whole-module branch
completion. No DCS/VR/MP flight qualification is claimed.

### Focused coding-standard exceptions

The new intent helpers and refactored EW command handlers stay within complexity
15 and bounded work. Existing larger owner routines are not claimed compliant:
Radar_Computer.update adds only the rejected-file gate to its bounded existing
ACM scan; Radar_System's legacy SetCommand/update retain dispatch/publication
integration; AG_Radar_System.control_command adds guarded return-search; and
MFD_Controls.for_page calls the small weapon-choice helper. Their prior/new
complexity and lengths are recorded in changed-function-review.json. This is
an explicit scoped exception for integration into those pre-existing routines,
not a blanket waiver or a whole-owner refactor. Review covers bounded 64-file
selection, no added native acquisition owner, fixed command maps, target/request
cancellation, and the failure/cancellation cases listed above. Larger unrelated
sensor/geometry/label branches remain outside this change's qualification.

Installation copies only the validated Lua files to the normal mod. Saved
input structure, recorded audio, hooks, native DLL and unrelated source/runtime
files remain intact. Any retired assigned WMS functional alias is migrated to
its corresponding function command without moving the physical control; no
new physical button number is invented.


## Subsequent WMS amendment — user clarification, 2 November 2026

The user explicitly selected forward = gun, up = AIM-120, aft = Sidewinder,
down = the last selected A/G munition. Short depress steps stations carrying
the same munition, including A/A missiles. Long depress does not cycle A/A
weapons; it cycles A/G munition types only. This amendment supersedes the
initial removal of WMS labels above; it does not authenticate an F-22 layout.

Existing direction IDs 10728/10730/10729 now select absolutely, with no
reselection stepping. New 10755/10756 supply down/depress; all five have
physical WMS labels and function-name aliases (+4300). Retired task-select
commands 10752–10754 remain absent. Saved physical assignments are preserved;
new controls need manual assignment.

Combat_Logic classifies depress on release at 0.5 seconds, exactly once.
Held repeats and overlapping function/hat inputs share the existing latch.
Master-mode, power or station/type/group changes cancel the pending gesture;
focus changes alone do not cancel this nonsensor control. Power loss at the
release callback cancels even without an intervening update.

Combat_System routes short depress to private Weapon_System command 10816.
The existing choose_station owner refreshes native inventory and filters
by the selected store capability key (CLSID, or weapon-type tuple when absent).
It cannot select another missile variant merely because the family matches.
A/G selection stays within the existing selected group. Empty inventory and
failed native reads/selection withdraw authority through existing paths. The
existing MFD station STEP (10804) retains its behavior.

Long A/G depress uses the existing 10971 munition-group selection handler;
it does not cycle delivery modes. Down selects mode 7 without cycling the
stored group, and 10817 restores that group's saved delivery profile when
leaving ground gun. Repeated down while already carrying a bomb is idempotent.
All target slots, profiles, release consent, inventory and native selection
remain owned by Weapon_System/AG_Stores. No second stores/release service is
introduced.

Focused evidence: 112 offline checks pass in Lua 5.1, including mixed missile
variants, A/A long-hold inactivity, A/G same-rack stepping/type cycling, saved
A/G selection restoration, ground-gun exit, alias overlap, cancellation,
empty matching inventory and failed native reads/selection. New code adds no
Luacheck 1.2.0 diagnostics relative to ecfb887. Detailed source hashes,
if/elseif decision-outcome counts, function review and installation receipt
are outside distribution in F22-Build/weapon-selector-20261102/. These checks
do not establish physical HOTAS or DCS flight qualification.

Scoped coding-standard exceptions: choose_station remains the existing
bounded 11-station owner (complexity 84 → 85, 113 lines); handle_command
retains existing dispatch and release-cancellation branches (188 → 191,
351 lines). The new exact-munition predicate and ground-weapon restore helper
are each complexity 3. No native station/release owner is duplicated. Review
covers the added finite command branches, native failure withdrawal, retained
consent cancellation and the cases above. The pre-existing large unrelated
branches are not claimed compliant or newly flight qualified. Combat_Logic's
existing method factory remains a factory rather than per-update work; its
new/refactored individual methods remain at complexity 15 or below.


## AIM-9 ACM entry correction - 3 November 2026

The user reported that AIM-9 selection offered no practical HOTAS entry into
ACM. The prior mapping deliberately inherited normal search and required a
radar SETUP selection before TMS would control ACM patterns. That gate is now
removed from the Sidewinder workflow.

Explicit AIM-9 selection through the WMS or existing Combat/MFD route requests
boresight ACM. Radar_System also defaults its saved Sidewinder pattern to BORE,
covering external weapon-mode changes and restoration through the mode button.
Leaving AIM-9 in normal search cannot make a later restored AIM-9 entry inherit
SEARCH again; its fallback is boresight. A saved vertical/wide ACM pattern can
still be restored by a master-mode change. Explicit weapon selection requests
boresight. TMS forward/aft/right then select BORE/VACQ/WIDE with HUD or radar
focus. The existing native acquisition owner must still confirm a real lock.

Existing Radar_System mode/command paths preserve confirmed STT while updating
the return pattern. Pinky rejection or genuine track loss returns to the chosen
ACM pattern. AIM-120 selection restores the saved BVR search. Silent radar
intent is retained; selecting Sidewinder does not force transmission. No new
sensor, acquisition service, binding or native DLL is introduced.

This automatic missile-to-ACM mapping is an adopted mod workflow. The official
DCS Hornet guide documents Sensor Control forward as ACM boresight entry and
weapon selection separately; it does not establish automatic AIM-9 ACM entry
for an F-22:
[ED F/A-18C guide](https://www.digitalcombatsimulator.com/upload/iblock/8d7/2s3e89jqknz7xmti8hrhe1bjt2uw1s3e/DCS%20FA-18C%20Early%20Access%20Guide%20EN.pdf).

74 focused checks pass using the actual Lua 5.1 Combat/Radar owners, with
instrumented if/elseif outcomes and no new Luacheck 1.2.0 diagnostics against
f91965c. They cover WMS and external/mode-button entry, HUD TMS patterns,
reselection from normal search, BVR restoration, retained confirmed lock,
pinky return and silent radar. Backend packets in these checks are explicit
host fixtures; these are not DCS flight measurements. Source hashes, static
review and installation receipt: F22-Build/aim9-acm-20261103/ outside distribution.

Scoped coding-standard exception: sync_weapon_mode is a pre-existing 40-line
mode coordinator above complexity 15. Extracting its saved-pattern policy
reduces measured complexity from 25 to 23. The new helper and changed individual
Combat methods stay below 15; the factory declaration itself contains existing
method definitions. There are no new loops or per-frame allocations in this
change. Existing native lock/power ownership and the tested boundaries above
remain authoritative; unrelated large radar routines are not newly qualified.
