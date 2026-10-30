# GBU-39 release repair — 30 October 2026

Installed and verified in the normal Saved Games/DCS profile on DCS
2.9.31.29434. The imported BRU-61 loadout declared a missile container
(`4/4/32`) although its contents were guided bombs (`4/5/36`). DCS selects
its native launcher from the rack category. Correcting the rack to the
bomb-container constants (`4/5/32`) restores release.

## Evidence

Before correction, a controlled flight reached a valid release window and
passed the existing guidance/cache checks, but the native launcher returned
weapon ID zero; inventory stayed at eight and no mission shot event occurred.
Read-only inspection confirmed the actual loaded rack category was `4/4/32`.
The native `launch_station(station)` contract correctly uses sub-index -1;
changing the Lua call signature was not necessary. Installed DCS JDAM rack
definitions independently use bomb-container attributes.

After correction:

| Run | Observed result |
| --- | --- |
| `20261030-170053` | One real SDB shot, native launch acknowledgement, inventory 8 → 7. |
| `20261030-170410` | Eight real SDB shots, eight distinct nonzero native weapon IDs, inventory 8 → 0. Four bombs launched from each of native stations 4/6 (aircraft stations 5/7). |
| SAFE portion of the eight-bomb run | Release requests rejected with MASTER SAFE, zero shots, eight bombs retained. |

The full program launched between model times 57.000 and 58.620 seconds.
Seven Lua acknowledgements were logged before the test paused immediately on
the eighth physical shot/inventory change; the eighth native successful ID and
mission event were observed, but its following Lua acknowledgement tick was
not sampled. This is release verification, not target-hit accuracy or complete
weapon qualification. Waypoint/GPS-entry releases, independent rack targets,
rearm behavior, and impact accuracy retain their separate test requirements.

The diagnostic uses normal aircraft command handlers, real convoy detections,
master arm, bay operation and the existing weapon release owner. Configuration
inputs are spaced so A/G mode is applied before GMT selection. The SDB case
requires five seconds and at least 30 fresh track observations before the SAFE
check; the ordinary convoy case retains its 20-second requirement. Quantity is
programmed through the STORES command, with pass requiring both the exact
mission shot count and inventory decrement. Partial release and over-release
cannot pass. The shared hook activates this case only for the explicitly named
`F22-SDB-Diagnostic.miz` mission.

Native telemetry adds one bounded last-attempt record under the existing launch
lock. It reports rejection versus successful native weapon creation and resets
with the existing launch state. No new native offsets, release owner, weakened
guidance gates, callback file I/O or callback allocations were introduced.

## Validation and installation

- 61 focused tests passed: SDB integration, convoy automation, all-systems
  automation and host-context handling. Verdict challenges include incomplete
  eight-bomb programs and excess releases.
- Five modified/new Lua files compile with Lua 5.1 and have zero findings with
  Luacheck 1.2.0 and an explicit DCS-global allowlist.
- Release `f22` build completed using the existing parity CMake build. Three
  existing NativeSidewinder warnings remain: C4459 (`object`), C4456 (`maximum`)
  and C4244 (uintptr_t to double); no new warning was introduced. A separate
  C++ static-analysis/decision-coverage run was not performed for this repair.
- Build output, repository DLL and normal installed DLL hashes match. The
  running DCS process loaded that normal-profile DLL. Source and installed
  GBU-39 definitions also match. User bindings and HUD presentation were not
  modified.

[Machine-readable evidence and hashes](SDB-RELEASE-20261030.json) identifies the
three controlled runs and installed files. Raw logs, sample streams, original
user failure log and read-only native investigation are retained in
`F22-Build/sdb-20261030/`. The final run's startup identity predates an added
diagnostic quantity-range assertion; that assertion was installed before the
driver was loaded for the case. The receipt records final source hashes
separately rather than rewriting the original run identity.

To reproduce in the existing normal profile, run `tools/sdb_diagnostic.py
--install <Saved Games/DCS>`, open `F22-SDB-Diagnostic.miz`, select the airborne
slot and Fly. The shared hook pauses the mission after the result. This test
does not verify the physical HOTAS/keyboard input path.
