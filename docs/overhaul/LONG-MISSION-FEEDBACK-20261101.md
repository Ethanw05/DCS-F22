# Operation Sunbeam flight feedback, 31 October / 1 November 2026

Implemented on main and installed into the normal Saved Games F-22A installation.
This is a software regression and offline rendering result, not a new flight qualification.

## Evidence and interpretation

Reviewed the 53,923,359-byte `Saved Games/DCS/Logs/dcs.log`, debrief and
`Operation Sunbeam - F22 Solo.miz`. Log SHA-256:
`d4b696d893b2f79f37da78a910eb3ca8cb8ab37c6a3a35bfa0f617783182c126`.
The flight spans roughly 71 minutes. There are 21 ANTIFREEZE warnings, clustered
near the attack. These establish stalls, not the identity of the responsible
thread or a single causal subsystem. Detailed radar and fusion dumps account for
about 36.5 MB; MWS sampling adds about 6.9 MB. No frame-time capture exists for a
before/after FPS claim.

The debrief records the Buk search radar (mission unit 46) killed at t=3395.760.
Surviving Buk launchers still fire: COLT 1-3 (unit 9) is killed by launcher 47 at
t=3665.880, and COLT 1-4 (unit 10) by launcher 48 at t=3822.136. COLT 1-2 kills
three Su-30s. Deleting an entire battery's coverage when its search radar dies
would hide launchers that demonstrably remain dangerous. The two startup
“Corrupt damage model” errors remain unresolved: existing Damage dependencies
reference defined cells and declared breakup models exist. No arbitrary AI
durability, skill, mission-task or SFM changes were made based on these losses.

## Changes

- Normal flights disable the detailed radar/fusion diagnostic capture before
  formatting per-contact logs. MWS periodic samples change from 5 Hz to once per
  five seconds; warning transitions are still immediate.
- SAM rings use six bounded continuous strips per site, replacing 66 separate
  line objects. Width is fixed in screen space at .0035 times connector gain
  (previously .009). Curve subdivision adapts to projected radius, bounded at
  256 segments. Clipped runs cannot bridge invisible arcs. Maximum storage is
  six strips of 24 points per site/view; overflow is explicitly indicated.
- Live sites reject missing, destroyed-type, inactive, mismatched-name and
  explicitly dead exports. Other surviving members remain independently
  eligible. Export restrictions still prevent live liveness queries; mission
  planning data is not a measured radar detection or altitude-dependent SAM
  engagement solution. A dead flag is an optional additional rejection, not an
  assumed documented Export field. The existing documented destroyed type and
  missing-object checks remain. The hook now logs membership changes at most
  once per five seconds so subsequent deaths/activation can be traced.
- Own-radar display metadata now distinguishes the same live coalition/group
  from other friendlies, using the same optional named `getGroup` export already
  used by NativeDatalink. Missing group information falls back to ordinary
  friendly. The metadata follows source association, observation age and native
  generation; it does not manufacture an IFF reply. Fusion retains display
  wingman membership across multiple donors independently of the report chosen
  for geometry. Radar consumes that display classification without modifying
  authoritative identity or weapon consent.
- TWS/LTWS launch-envelope publication no longer depends on radar being SOI.
  It still requires a fresh selected radar target and a matching native missile
  solution. Switching focus cannot erase an otherwise valid envelope.
- Radar EXP, on the right edge above SETUP, cycles 2x, 4x, 8x, 16x, 32x, normal.
  It anchors the expanded view at the TDC's world position without shrinking the
  sensor search volume. TDC motion and picking use the expanded display scale.
  In-view cluster tracks take precedence over nearer offscreen tracks in the
  24-symbol display budget. CNTR restores normal view. VSR keeps its existing
  velocity expansion. The ownship-centered grid/cone is shown in normal view;
  expanded view is explicitly marked and omits misleading ownship geometry.
  Radar, donor, geolocation, route, SAM, flyout and launch-envelope geometry share
  the same translation. Unranged bearing-only cues are not placed as positions
  inside the expanded view.
- Navigation publishes up to 32 unclipped world route legs from its active route
  window. Radar projects and clips those legs at its own range/heading/expansion.
  NAV-page range and magnetic-reference choices no longer cut off radar route
  lines. Existing source and observation-age gates remain.

## Verification and costs

117 focused Lua tests pass in the checkout and again using the installed runtime
files and installed dependencies. This includes expansion through 32x, world
anchor under ownship turns/motion, crowded-track prioritization, independent NAV
scale, SOI-independent TWS cues, wingman display versus IFF, and individual SAM
removal. Two elapsed-cursor tests had obsolete 1.45-radius expectations; they now
use the existing 1.25-radius geometry, preserving their elapsed-time requirements.

Actual NativeAesaRadar/AesaRadar publication checks: 6,793 pass, compiled with
MSVC 19.51 C++23 /W4 /WX /analyze. The Release DLL and native interleave executable
build successfully. Luacheck 1.2.0 / Lua 5.1 reports zero new findings versus HEAD,
26 retained baseline findings. The expanded circle/sector stress probe checked
12,000 clipping cases with no strip overflow (peak five of six strips).

The actual Lua publisher benchmark uses identical synthetic scenes, 500 warmed
updates per case and the HEAD publisher as baseline:

| Sites | Baseline ms/update | Updated ms/update | Baseline writes | Updated writes |
|---|---:|---:|---:|---:|
| 14 | 2.535 | 1.962 | 7581 | 4389 |
| 32 | 5.841 | 4.507 | 17157 | 9861 |

These timings include the test port, not DCS rendering. They show about 23% less
publisher time and 42% fewer parameter writes. Per-page ring line-object capacity
falls from 2,112 to 192 (91%). Native GPU/CPU frame-time improvement remains to be
measured in the mission; the optimization does not establish that every stall
has been fixed.

Actual Lua/DDS previews were inspected for normal radar, 16x expansion and DEF.
The offline renderer was corrected to draw all continuous line-object vertices.
Scenes are explicitly synthetic, not screenshots of a new flight.

## Build and installation record

Evidence directory:
`C:/Users/Ethans Desktop 2.0/Desktop/DCS MODDING/F22-Build/mission-feedback-20261101`.
It contains flight/debrief hashes and selected kill events, source/build identity,
benchmark data and script, Lua/native results, renders, and an installation receipt.
The built DLL source/cache identity matches; the two DLL copies, 23 cockpit Lua
files and both hook destinations were hash-verified (27 copies total). Other
working changes, saved controls, HUD styling, audio and unrelated installed files
were preserved. Installed-runtime tests exercise the deployed dependencies,
including ones that differ from other owners' pending source edits.

Next flight verification: compare attack-site frame times, confirm own-flight
cyan symbols with real received/radar reports, expand a distant cluster and
select its members, switch SOI in TWS, change NAV-page range while watching radar,
and destroy an individual launcher while checking membership logs and surviving
rings. No DCS flight was run during this change.
