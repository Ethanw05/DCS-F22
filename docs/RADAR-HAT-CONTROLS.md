# Radar hat and direct NAV

Implemented 31 October 2026 at the user's request. These are mod control choices,
not a claimed reproduction of F-22 HOTAS assignments. Saved bindings are unchanged.

In DCS Controls, select **F-22 HOTAS - Throttle** and bind:

| Existing binding name | Separate function binding | Device 16 commands (hat / function) |
| --- | --- | --- |
| Radar Hat - UP | Cycle Radar Range | 10743 / 15043 |
| Radar Hat - RIGHT | Cycle Radar HT 10 / 20 / 40 (A/A Only) | 10744 / 15044 |
| Radar Hat - DOWN | Cycle Radar Azimuth | 10745 / 15045 |
| Radar Hat - LEFT | Toggle RWS / TWS (A/A), MAP / GMT (A/G) | 10746 / 15046 |
| Radar Hat - DEPRESS | Toggle A/A / A/G | 10747 / 15047 |
| Weapon Hat - DOWN | Return to NAV | 10721 / 15021 |

The existing binding IDs now display hat names. Separate function rows perform
the same actions and start unassigned. The same naming convention covers the
weapon, TMS, sensor and countermeasure hats, plus radar cursor depress. See
[HOTAS binding names](HOTAS-BINDING-NAMES.md) for the full mapping and ownership.

Each acts once on press regardless of display focus. Repeated down events and
release do not repeat the action. Power restoration requires release and a new
press. The new inputs have no default physical assignments; clear the old speed
brake assignments when binding that hat.

Range cycles upward through the active mode's existing scales, then wraps to the
smallest. A/A keeps 5/10/20/40/80/160/210/260 NM; MAP keeps 5/10/20/40/80/160 NM;
GMT keeps 5/10/20/40 NM. VSR cycles its existing velocity scale. Azimuth retains
the existing mode-specific widths. Existing range increase/decrease controls keep
their non-wrapping behavior. Ground range/azimuth remain inhibited during an
acquisition preview, image hold or expanded view.

HT controls the existing 10/20/40-degree A/A search volume. It has no A/G action.
The former ground `vertical_span` freeze toggle and its FRZ bezel buttons were
removed. Acquisition previews and silent-radar image retention still own their
required image holds.

The new search input selects only RWS/TWS or MAP/GMT. The older radar mode cycle
still exposes the other ground modes. Inward press enters A/G from A/A or NAV;
from A/G it restores the last A/A weapon mode (initially AIM-120). Direct NAV always
selects NAV. Gun/AIM-9/AIM-120 selectors enter their A/A weapon mode from A/G;
the separate A/G gun command remains available. TMS acquisition and MADDOG
controls, undesignate, launch envelopes and release interlocks are retained.

Implementation: Combat_Commands/Combat_Logic route public commands to existing
owners. Radar device 14 adds 10656 (range_cycle) and 10657 (search_toggle).
Radar_Computer and AG_Radar_System own scale/mode changes. No native hooks changed.

Validation: `tests/cases/test_radar_hat.py` executes real Lua owners and both input
profiles, including their control cleanup. The focused run passed 59 checks with
Lua 5.1 compilation and no new Luacheck 1.2.0 findings relative to the pre-change
commit. Two broader source-contract checks already fail on the old 1.45 versus
current 1.25 display scale; reproduced with pre-change Lua. The locally untracked
ground workflow test asserting manual freeze is superseded by the new no-op HT
and retained acquisition/silent-hold checks. In-game flight verification remains
pending. Validation/install records are outside distribution in
`F22-Build/radar-hat-20261031`.
