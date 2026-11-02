# Adopted HOTAS task controls — 2 November 2026

**Current controls:** [user-selected pilot layout](USER-PILOT-LAYOUT-2026-11-02.md)
supersedes the earlier task/WMS and NWS/missile-step allocations below.

**WMS correction:** the three-task WMS mapping described below is historical
and removed. The [documented weapon selector](WMS-DOCUMENTED-SELECTOR-2026-11-02.md)
supersedes it. Its source observations remain research evidence, not current
binding instructions.

Implemented after the [F-22 evidence review](F22-HOTAS-CROSS-AIRCRAFT-2026-11-02.md)
and [F-35 research](F35-HOTAS-DEEP-RESEARCH-2026-11-02.md).
The [pilot control map](../../HOTAS-BINDING-NAMES.md) supersedes the earlier
[control-correction record](HOTAS-CONTROL-CORRECTION-2026-11-02.md).

## Evidence considered before implementation

The additional pass re-read the public F-35 pilot walkthrough's weapon-mode
and target-management passages, the AFTC hardware inventory, the grip supplier's
description, and the Viper HOTAS tables. It also traced every Combat_System
command, both profiles, saved physical assignments, display focus, ground
preview, station selection and trigger/release forwarding.

| Decision | Evidence and limits |
| --- | --- |
| Separate WMS task from missile family/station | [Ryan Blake F-35 demonstration](https://militaeraktuell.podigee.io/23-inside-the-f-35-cockpit), 13:42–13:55, 17:03–17:08 and 20:05–20:14: forward A/A, left A/S. Demonstrator actions, not a complete production matrix. |
| Separate DMS, TMS, cursor and expand/zoom | [2019 AFTC requirement, mirrored government text](https://govtribe.com/opportunity/federal-contract-opportunity/f-35-hotas-throttle-and-side-stick-fa282319q0050): distinct named controls. [Essex grip](https://essexindustries.com/products/f-35-joint-strike-fighter-sidestick-grip/) independently supports broad interface roles. |
| Separate station step from rejection; duration selects family change | [ED F-16C guide, pp.81–82](https://www.digitalcombatsimulator.com/upload/iblock/702/g3681i5nju34fotig6rjizhah94890qo/DCS%20F-16C%20Early%20Access%20Guide%20EN.pdf#page=81). Simulation analogue. Our MRM/SRM families and two supported A/G delivery modes are narrower than the full Viper matrix. |
| Preserve targeting during weapon selection | [ED Hornet guide](https://www.digitalcombatsimulator.com/upload/iblock/8d7/2s3e89jqknz7xmti8hrhe1bjt2uw1s3e/DCS%20FA-18C%20Early%20Access%20Guide%20EN.pdf), weapon-select/L&S discussion; installed edition pp.72–73. Our spatial display selection also adapts its priority-control concept. |
| Focus determines zoom destination | [Carlton Wilson F-35 demonstration, 13:35](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=815s). Exact zoom directions, factors and reset gesture remain unverified. |

The research does not justify copying the Hornet's selector and missile trigger
while retaining Viper release behavior under the same names. Existing gun
trigger and missile/bomb release stay intact. WMS NAV aft, DMS primary/lower
toggle and forward/aft zoom directions are explicit mod adaptations. No fourth
WMS direction is invented from a photo. No F-22-exact label is claimed.

## Implemented behavior and ownership

- **WMS:** absolute A/A, A/G and NAV commands. A/A remembers the last MRM/SRM
  choice. Reselecting the active task emits no reset transaction, preserving
  selected station and stores programming. Display arrangement is retained.
  Weapon_System remains the mode owner.
- **Weapon step:** airborne short press advances a station in the MRM/SRM
  class; a 0.5-second hold switches classes once. No radar reject. A/G short
  press invokes the existing delivery cycle; long press has no extra action.
  NAV and gun have no airborne step action. On-ground steering uses the EFM's
  qualified physical state and existing command. Unlike a full Viper type
  rotary, this does not separately cycle every AMRAAM variant or AIM-260 type.
- **TMS:** all A/A weapon selections retain designation/rejection outside an
  actual ACM/HUD context. IFF no longer invokes the ground backend's overloaded
  interleave action. Ground stepping is not fabricated from A/A next-track.
  Ground scan controls retain their existing bezel/direct routes.
- **DMS:** focus only, reaching four displays and HUD. The generic depress
  action that variously zoomed NAV, selected EW priority or acquired targets
  is removed. Its unassigned input becomes explicit lower-display focus.
  Target actions remain with TMS/cursor; page actions remain with bezels.
- **Lifecycle:** external mode changes are observed before the next input,
  not only during update. Held/repeated inputs, paired bindings, power loss
  and mode/focus/format cancellation retain their ownership. Power recovery
  cannot replay a held action.

Combat_Logic and Combat_System remain the sole HOTAS route. Forwarding uses
fixed owner commands and small dynamic translations. Retired SCS helpers,
obsolete private dispatches and unassigned aliases are removed. Radar,
navigation, stores, release, steering and countermeasure owners are not
duplicated. No DLL, gain law, SAR, helmet or night-vision feature is added.

## Ground-designation defect

The special ground-press record previously omitted `sensor_page`. General
update compared that missing value with the current page and marked the hold
done. Release then withheld the acquire/end command. Immediate press/release
tests missed the defect.

Ground input now records its display context. Normal holds survive updates
and commit once on release. A page change before release, including before
the next update, cancels through the preview owner. Focus, mode and power
changes cancel too. This verifies an input-path fix; it does not establish
convoy detection range or a flight-tested GMT lock.

## Validation and fidelity boundary

67 focused checks pass against actual Lua owners: Weapon_System station/family
selection, physical NWS dispatch, absolute WMS reselection, auxiliary inputs,
trigger edges, held ground designation and cancellation, alias overlap, power
recovery, profile identity, zoom/range separation and Lua 5.1 compilation.
The retired SCS test is replaced with focus-only requirements. The toggle test
now explicitly starts in NAV instead of depending on its A/G fixture's stale
cached mode.

Pinned Luacheck 1.2.0 reports no new diagnostics in the five changed system
modules relative to preceding research commit 59d1e7b. Changed/refactored
functions stay within complexity 15 with logical operators counted.
Per-function figures and source hashes are outside distribution at
`F22-Build/hotas-task-controls-20261102/validation.json`.

Test-only wrappers measure actual if/elseif true/false outcomes. This is
decision coverage, not MC/DC, loop-edge coverage or aircraft authentication.
The report explicitly lists uncovered outcomes. Unsupported direct calls,
logging and stale-context rechecks are not all reached through public inputs.
Profile construction is also exercised by real profile tests; instrumentation
does not establish DCS input-UI behavior.

Installation copies only seven validated Lua/profile files to the normal
Saved Games DCS F-22A mod and performs the three documented STECS migrations.
The receipt records hashes and preservation of all other saved input structure,
audio, hooks and the native DLL. No DCS session is started or interrupted.
Actual cockpit/flight qualification remains pending.

Relevant work: P-NAV-008 cockpit workflows, P-RAD-004 ground designation,
P-WPN-002 stores interaction. These changes do not upgrade whole-package
completion or native-host qualification status.
