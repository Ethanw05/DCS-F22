# Convoy flight retest correction

The 29 October user flight disproved the previous offline-only acceptance.
Its original DCS log and track are preserved. This correction is installed;
successful physical release and sustained radar tracking in DCS remain unverified.

The opt-in [automated flight test](CONVOY-AUTOMATION.md) now drives ordinary
cockpit inputs and records an independent physical-release verdict in DCS.

## Reproduced defects and corrections

- [Release consent](navigation/CONVOY-RELEASE.md): updates to one moving radar
  target cancelled the held release before the bay opened. Consent now follows
  that same measured association; guidance still must match its current target.
  Changed targets, stale observations and unavailable native guidance still block.
  The legacy release command enters the same weapon-program owner.
- [Ground association](radar/GMT-RETEST.md): uncertainty from a merged pair could
  make its stale tracks compete with increasingly distant vehicles, spreading
  ambiguity and freezing distinct neighbors. Ground assignment now includes
  innovation covariance volume in candidate ranking, with the original admission
  gate and ambiguity handling retained. No scene ID drives association.
- [Convoy formation](flight/CONVOY_FORMATION.md): the mission spawned four
  followers ahead of each leader. They now start behind it and follow a route
  beginning at the leader. The log's early slow-speed rejects are real; formation
  regrouping is a plausible contributor, not a proven explanation of every miss.
  The adopted GMT speed limits are unchanged.

Existing STORES text reports the release hold reason. Passive diagnostics log
release gates and inventory acknowledgements, native motion-sample speed range,
association rejects and selected-track uncertainty. Mission-only vehicle truth
is recorded separately and never feeds aircraft radar or weapon logic.

## Verification and installed identity

The Release DLL built successfully. All 40 registered native tests and 182 Lua
integration cases passed, including the failing pre-fix release reproduction,
compressed-convoy association, source retirement and corrected mission geometry.
Focused Lua 5.1/Luacheck 1.2.0 checks introduced no findings (seven retained in
the aircraft files); mission lint has zero findings. New native helpers compile
with the strict owner targets. No new owner or competing sensor service was added.

Lizard measurements are recorded in the external `complexity.json`. New helpers
remain within 60 lines and CCN15. Modified legacy `NativeGroundSensor::sample`
and `update`, and Weapon_System's `publish_stores`, `acknowledge_release`,
`SetCommand` and `update` retain reviewed exceptions: these existing host adapters
are larger than the project limits. This patch adds bounded diagnostic fields,
one input normalization and one association-consent path; it does not claim
whole-file compliance. Existing 128-callback/64-track bounds and bounded release
programs remain. Diagnostic logs run at bounded cadence; filter ranking uses
stack copies without persistent allocation. Full owner regression checks cover
these changed paths; no new decision-coverage percentage is claimed.

Installation copied the four changed/new cockpit Lua files, convoy mission and
DLL into the normal Saved Games/DCS F-22A mod. All 64 inventoried runtime files
match the build/source, and 87 protected settings/input/HUD/audio/hook paths are
unchanged. DLL SHA-256:
`3a76d0c59c9674b7ebfbfc071be78c12d460f8aba7bf5aeba7c461a4730f32f3`.
The mission hash and source derivation are in the formation report.

Build, test, source and installation receipts are outside the checkout in
`../F22-Build/convoy-retest-20261029/`. A separate DCS write profile was launched
for replay to protect the user's original log, track and VR settings. It reached
the DCS login prompt; no authenticated replay or physical release has yet been
observed. The old track embeds the old convoy formation; a fresh corrected
mission is needed to validate AI movement even after replay is available.
