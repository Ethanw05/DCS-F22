# Navigation and CNI parity work — 29 October 2026

The navigation changes implement bounded route editing, current navigation inputs,
and predictable failure/recovery behavior through the existing cockpit owners.
They do not authenticate an F-22 navigation model or establish complete CNI parity.

## Completed behavior

- `Navigation_Kinematics` takes one coherent, independently current physical
  velocity snapshot. INS coasting, ground speed and HUD course error use that
  same sample. Independent ADC failure no longer removes healthy world velocity;
  unavailable, torn, old-generation and nonfinite velocity withdraws its uses.
- Inertial position retires across generation changes, invalid time, loss of
  alignment/power and unbounded inputs. It cannot coast from a previous aircraft
  generation. Aiding return retains the existing bounded correction model.
- AUTO route sequencing consumes each original GINS timestamp at most once.
  Duplicate calls cannot cascade through colocated fixes. Missing clock or
  generation still permits geometric display, but cannot sequence the route.
- Invalid route commands and out-of-domain positions leave the route unchanged.
  Edit undo and successful reload cancel pending waypoint-designation requests.
  Failed terrain reads leave AGL-to-MSL conversion unavailable, not zero terrain.
- UFC coordinate entry validates retained values as well as entered digits,
  including coordinate extrema and missing/invalid initial data. Existing button
  workflow, saved command IDs and field formats are preserved.
- Current received TACAN bearing and a valid heading can supply NAV steering
  when inertial position alone has failed. Missing bearing, required magnetic
  conversion or heading still withdraws guidance. ILS remains manual/advisory.
- UTC timing detects clock rewind even when the rewound clock is later than the
  original clock-setting time. An old absolute arrival deadline is retired and
  requires a new clock setting.

The navigation portion changes no display geometry, HUD styling, saved binding or
sound. All seven Lua files named in `verify.py` are one installation unit; the new
kinematics file is a required loader dependency. The subsequently implemented COM
portion additionally requires the native DLL and its complete control/configuration
chain; see [native COM implementation](COM-CONTINUATION.md).

## Evidence and interpretation

`verify.py` replays the six original modules from commit `a9de889` in memory through
the same independent cases, without creating a backup source tree. Twelve of the
fifteen new cases expose original behavior that violates the new requirements
(five Python failures and seven Lua assertion/error results); three retained
controls pass. The direct new kinematics case has no original counterpart.

The current code passes all **60 tests** across navigation parity, received
navigation, GINS admission, UFC submission, current CNI page behavior and GBU-39
target delivery. Seven changed/new runtime Lua files compile with Lua 5.1.
Pinned Luacheck 1.2.0 reports zero new diagnostics against the same baseline.
Exact hashes and raw results are written to
`F22-Build/parity-20261029/navigation/RESULTS.json` and adjacent text logs by the
reproducible verifier. Root owns commit and installation.

The cases cover both admission and rejection for velocity validity/currentness,
source generation, route input, sequence timing, coordinate bounds, TACAN source
availability and clock rewind. This is not exhaustive branch coverage, native
receiver lifecycle evidence, observed DCS callback scheduling or flight/VR/MP
qualification. No DCS process was operated.

## Sources and remaining CNI work

Re-read the collected navigation/AFCS evidence, current navigation receiver and
reference contracts, audit/overhaul instructions, and original Brower chapter
§§32.3.3 and 32.3.6 (PDF pp8–10). The public chapter establishes GPS/TACAN/ILS,
the ring-laser-gyro IRS, historical JTIDS receive and IFDL, and UHF/VHF functions.
It does not establish production drift coefficients, modern radio count, current
Link 16 transmit capability, or this mod's control laws.
[Brower, *The Avionics Handbook*, chapter 32](https://www.helitavia.com/avionics/TheAvionicsHandbook_Cap_32.pdf).

The preserved `docs/resources/research/OVERHAUL_COMMS_HANDOFF.md` and recovered
independent-review snapshot informed the complete current-host COM implementation.
The older selected-off disposition is superseded by this parity implementation:
three native common clear AM channels, actual native tuning/power/volume readbacks,
intercom menu, presets, hold-to-talk and explicit native-message cleanup ownership.
See [COM continuation](COM-CONTINUATION.md) for the source chain, native qualification,
independent review, control flow and remaining real audio/PTT acceptance checks.
The original prototype and research remain unchanged. Crypto, hopping, guard/FM and
actual production radio-count claims remain unsupported.

Satellite/chart basemap work is owned by the flight reviewer following this lane;
no basemap change is included in the navigation files described here. A physically
detailed INS and exact production drift model are also not claimed.

## Coding-standard exceptions

The new bounded kinematics module creates its snapshot and field list only at
construction. Each update checks six fields and reuses its physical/currentness
owners; it allocates no new table or closure. Route admission is capped at 256
points and displayed geometry at 32 points; no new unbounded queue or loop exists.

Existing large Lua owners remain: `Nav_Computer.new/solution`, `Nav_Entry.new`'s
accept branch, the INS aiding/coasting update, `Nav_Guidance`'s publication function, and Navigation_System's
reference, command, diagnostics and update functions. Lizard's Lua lexical
function grouping includes nested methods and is not a control-flow proof.
These are bounded legacy exceptions, retained to avoid rewriting unrelated
cockpit behavior during this change; the new checks add no new mode families or
unbounded work. Original INS correction coefficients, route capture radii,
velocity limits and steering gains remain declared game policies/estimates.
