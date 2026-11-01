# MADDOG initial search cone

31 October 2026, DCS 2.9.31.29434. The installed stock AIM-120B and AIM-120C
definitions in `D:/DCS/CoreMods/aircraft/AircraftWeaponPack/aim120_family.lua`
both specify `sensor.FOV = math.rad(15)`. ED describes visual-launch search as
a 15-degree-wide cone directly ahead of the missile in its
[AMRAAM changelog](https://www.digitalcombatsimulator.com/fr/news/changelog/release/).
The separate 60-degree gimbal limits are not the initial search-cone width.

`HUD/amraam.lua` now projects the 7.5-degree half-angle as
`tan(7.5 degrees) / layout_scale`. This preserves the physical angle through
the HUD's focal-plane slope convention. The center uses the existing aircraft
forward reference and its 40 mrad collimator compensation. Stock B/C and the
mod C7/C8 show this cone. Dashes crossing the speed/altitude instruments are
omitted; the remaining arcs keep their exact radius. Targeted steering, launch
envelopes and release logic are unchanged.

The aircraft declares full connector positioning for internal pylons. Source
positions alone do not establish the missile attitude after ejection. No guessed
bay-angle correction is applied. This is the documented initial cone referenced
to aircraft forward, not a live seeker scan, acquisition guarantee or permanent
limit on where the missile can subsequently turn.

## Verification

45 focused Lua checks pass. The new cases recover the actual HUD mesh centerlines
and verify their 7.5-degree half-angle, forward reference, flight-instrument
clearance, stock-variant selection and power/mode visibility. Five HUD states
were rendered and the VISUAL layout inspected. No additional Luacheck findings.

Four missions are installed under Saved Games/DCS/Missions/F22 MADDOG Tests:
Center, Inside-6deg, Outside-9deg and Empty. Each starts airborne with six stock
AIM-120Cs. Select AIM-120 and VISUAL/MADDOG, arm, remain straight and level, and
fire without designating a target. Restart for comparisons. Initial placement
angles change with flight; the observer records the actual angle at release.

The passive mission observer logs `F22_MADDOG_TRIAL` entries for launch geometry,
missile-axis deviation, target association and hits. It never assigns a weapon
target. An association report alone is not proof of seeker activation; correlate
it with missile flight/hits and available native seeker telemetry. Synthetic
observer checks cover geometry, association, hits, expiry and bounded shutdown.
These missions have not yet been flown, so autonomous acquisition and internal-bay
alignment remain awaiting DCS confirmation.

Source identities, validation, previews and reproducible mission-generation files
are outside distribution in `F22-Build/maddog-boundary-20261031`.

## Custom AMRAAM correction, 31 October 2026

The reported HOLD BACKEND and missing circle came from the stock-only gates.
The session log selected AIM-120D3, registered as type 477. Store capabilities
now identify B/C/C7/C8/D3, including paired racks, without hardcoding custom
registration IDs. The existing selection packet carries the selected type,
station and visual profile. A changed selection retires its acknowledgement;
the native callback checks the actual store hierarchy, type and station before
passing a targetless launch with readable neutral coordinates. No new hook.

C7/C8 definitions specify 15-degree sensor FOV. D3 currently specifies 140 degrees,
which cannot fit on the HUD. D3 therefore displays the 15-degree dashed **aiming
reference** with VISUAL WIDE; its circle is not the D3 acquisition boundary.
The weapon definitions, targeted launch envelope and existing range/velocity
symbols are unchanged. The D3 field is a mod configuration, not authenticated
real-aircraft performance.

48 focused Lua tests and the production native launch callback test pass. Tests
include custom registration IDs, paired racks, stale acknowledgements, changed
stores/stations, missing profiles and incorrect weapon hierarchy. Luacheck adds
no findings; the build retains three existing warning locations. The D3 preview
was rendered from actual HUD declarations and inspected. Build/install evidence
is in `F22-Build/maddog-custom-20261031`. DCS launch/acquisition remains unverified.
