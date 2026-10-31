# Hornet missile display reference

Research for the requested F-22 outgoing-missile display, 31 October 2026.
This is an adopted Hornet display analogy, not authenticated F-22 behavior.

## Primary evidence

- Eagle Dynamics [F/A-18C guide](https://www.digitalcombatsimulator.com/upload/iblock/8d7/2s3e89jqknz7xmti8hrhe1bjt2uw1s3e/DCS%20FA-18C%20Early%20Access%20Guide%20EN.pdf),
  pp. 298–302: estimated AMRAAM activation/intercept timings, a triangular
  flyout indication on the target's azimuth steering line, activation countdown
  beneath the radar cue followed by A, and HUD time-to-go after activation.
  The AIM-7 section describes an estimated intercept countdown and flyout cue.
- Installed DCS 2.9.31.29434 guide at
  `D:/DCS/Mods/aircraft/FA-18C/Doc/DCS FA-18C Early Access Guide EN.pdf`,
  p. 297, contains the corresponding AMRAAM post-launch figure and explanation.
- Installed `Cockpit/Scripts/Multipurpose_Display_Group/Common/indicator/Pages/MPD/RDR/RDR_AA.lua`
  in that module, lines 131–151: declares eight separate missile symbols,
  `MPD_RDR_AA_MissilePos`, `TOF_TTG_Val`, and `AA_MSL_MODE`. The mode label table
  includes TTG, ACT, SL, LOST, A and TTA. Each cue has its own indexed position
  and timing controller. These declarations verify presentation slots and
  available labels, not the native controller's trajectory equations.
- Installed `Multipurpose_Display_Group/HUD_AVQ32/indicator/Pages/HUD_AA.lua`,
  lines 301–302: separate HUD timing and missile-mode controllers.

The public guide describes computed estimates. It does not establish a missile
position downlink. The installed Lua delegates movement and state decisions to
native controllers; its contents do not reveal the exact prediction integrator,
update policy, target-loss policy, or every condition for each label. Do not
present those details as verified from the Lua declarations.

## Consequence for this mod

Use the supplied missile emblem for an estimated outgoing flyout cue associated
with the target of the actual launch. The mod already records launch-time flight
and activation estimates in `Engagement_System.lua`; a lack of a missile-position
datalink does not prevent a predictive display. Switching the selected target
must not reassign an existing shot.

On our heading-up display, advance the cue along the associated target bearing
according to predicted remaining flight time. This is an engagement-progress
indication, not a measured geographic missile track. Qualify estimates, keep
predicted activation separate from confirmed seeker state, and never make a
countdown reaching zero prove acquisition or a hit. Do not enable
`diagnostic_weapon_truth` to implement the normal pilot display.

Incoming missile indications remain based on the existing missile-warning
source. A bearing-only warning must not acquire an invented range from the own
weapon flyout model. SAM mission rings remain a separate planned-threat layer.

## Implementation status, 31 October 2026

Integrated and installed: exact missile texture, launch-associated estimated
outgoing flyout on radar/DEF, and mission-known SAM rings with live site updates
when the host allows object export. Actual DCS testing observed a real AIM-120C
launch, both flyout publications, countdown/expiry, site movement, activation and
destruction. Incoming texture routing is tested offline; an actual incoming
missile was not observed in that flight. See [validation notes](SAM-DISPLAY-VALIDATION-20261031.md).
