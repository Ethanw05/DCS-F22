# SAM rings, missile cues and display readability - 31 October 2026

## Installed behavior

Mission-known hostile SAM sites use database nominal threat radii and declared
sectors, with hidden-on-MFD and friendly sites excluded. The production mission
hook refreshes eligible live positions once per model second when object export
is allowed; activation, movement and destruction change the displayed sites.
Restricted export uses mission planning data. At most 32 sites are transported;
updates are committed atomically and expire after five seconds without refresh.
Nominal range is not an exact altitude-dependent missile engagement envelope.
Signal strength alone does not establish that envelope or a reliable distance.

Outgoing missile emblems use actual launch records and coherent native launch
frames. Position depicts predicted progress toward the associated target, not
missile telemetry. ACT E / A E countdowns are estimates; zero is not proof of a
hit or seeker acquisition. Target loss is qualified and eventually hidden.
Incoming emblems retain the existing missile-warning source and its range limits.

Heavier strokes apply to HUD geometry and font, MFD/ICP stroke fonts, common
lines, radar/DEF overlays, navigation vectors and bezel marks. At the user's follow-up request, upper-left and upper-right text uses its original
bitmap fonts, sizes and spacing. HUD and MFD stroke changes remain installed. Page routing is retained. ECM is inset within DEF;
the flyout label is offset from ownship. SAM circles use independent two-point
native lines to avoid unintended joined segments.

DEF receives radar coalition-known metadata inside the coherent radar snapshot,
retaining observation time and association validity. Display-only classification
uses the radar policy when fused identity is unknown; this does not create an
IFF reply, fused hostile evidence or weapon authority.

## Evidence and limits

- MSVC 19.51 Release native build passed. DLL SHA-256:
  `c961adc07467146ee2421e9fc0740c53cf1fe9228d355ace1938af518351584c`.
- Actual DCS 2.9.31.29434 test mission: site count 2 -> 3 after late activation
  -> 2 after destruction. Live Tor coordinates changed independently of ownship
  motion. A float32 heading wrap defect found in flight was corrected.
- Mission event confirmed an AIM-120C launch. Radar and DEF flyout-valid fields
  were both 1; estimated remaining time decreased and the cue expired.
- 85 focused unit/host-contract tests passed, including the complete radar
  publisher -> snapshot -> tactical observation -> DEF classification chain,
  unknown/stale metadata, torn launch frames, clipping and source expiry.
- Lua 5.1 syntax and Luacheck 1.2.0 comparison: no new findings.
- Latest font/line/UFD/DEF identity changes await the user's in-game visual test.
  Offline HUD/MFD images use synthetic data and approximate font filtering,
  clipping and optics. They are not flight screenshots.
- Actual incoming missiles were not observed in that test; exact asset routing
  was checked offline only.
- Legacy `test_native_text_formats.py` could not run because its removed
  `cockpit_fixture` dependency is unavailable; it is not counted as passed.
- Temporary flight hooks and their external action probe were removed. The
  production mission-threat hook remains installed.

Artifacts and SHA-256 installation receipt are in
`../F22-Build/mfd-reference-20261031/`; `all-pages/` contains the MFD gallery and
`hud-heavy/` the HUD previews. Restart DCS to reload the font resources.
