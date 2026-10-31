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
forward reference and its 40 mrad collimator compensation. Only stock type IDs
24 and 106 show this cone. Dashes crossing the speed/altitude instruments are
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
