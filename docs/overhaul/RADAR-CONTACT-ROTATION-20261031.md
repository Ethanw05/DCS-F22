# Radar contact rotation correction

The user reported uniformly oriented aircraft on the radar page. A confirmed
STT defect discarded motion: Radar_System creates a display-only lock record
with current line-of-sight geometry, but without vn/ve/velocity_valid. Passing
that record to Contact_Motion returned zero rotation and no nose vector even
when the matching sensor track had valid velocity. An actual-owner fixture
reproduced native mode 3, visible contact 1, radar velocity valid 1 / east
200 m/s, but scope VECTOR_VALID 0 / VECTOR_ROT 0.

The display now obtains STT motion from its matching locked sensor track (or
the current STT observation), retaining the original source timestamp and
velocity validity. Position rendering still uses the existing current LOS
record. Search, artwork, dimensions, identity colors and ten-second vector
length policy are unchanged. Rotation represents measured ground track,
relative to own heading, rather than independently measured fuselage attitude.

Verification: 8 contact-motion tests pass, including four simultaneous search
courses, STT target turns, own heading changes, invalid motion, defensive/donor
freshness and whole-texture parent declarations. The new STT regression fails
on the previous production source for every tested direction and passes with
the fix. The broader four-module run passes 31 of 33 tests; the two existing
cursor tests expect the retired radius 1.45 instead of current 1.25, and fail
identically against HEAD. LuaCheck 1.2.0 / Lua 5.1: zero new findings, four
retained baseline findings.

The existing one-second F22_RADAR_SCOPE log now includes first-contact source,
motion validity, rotation radians and own heading radians. This will distinguish
a missing motion input from a native indicator-rendering problem on the next
flight. The reported all-contact symptom is not independently reproduced in
DCS; this correction proves and fixes the STT path, not a blanket native GPU
qualification. No flight or user controls were operated.

Install only Cockpit/Scripts/Systems/Radar_System.lua into the normal Saved
Games F-22A mod; no DLL rebuild is needed. Hash receipt:
`../F22-Build/contact-rotation-20261031/install-receipt.json`.
