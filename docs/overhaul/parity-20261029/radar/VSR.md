# Adopted VSR workflow — 29 October 2026

VSR is a complete velocity/azimuth presentation and acquisition workflow over
the existing owned AESA measurements. It introduces no second radar, scene
enumerator, association algorithm, velocity estimator or native lock owner.
The shared array still schedules real modeled detection and revisit jobs;
VSR does not manufacture detections or claim an unimplemented high-PRF range
advantage.

## Pilot behavior

A/A bezel 11 selects VSR from the main or mode page. Left/right cursor motion
selects body azimuth; up/down selects closing velocity in knots. Positive
closure is closing, negative is opening. Range controls select total velocity
spans of 600, 1200, 2400 or 4800 knots, and EXP toggles a half-span view without
changing the saved range/expand configuration for ordinary search. Default
bounds are -600 to +1800 knots. These are explicitly estimated mod policies.

NEXT/PREV visits only current eligible velocity returns. TMS-up/TDC designate
or explicit STT selects by azimuth and closure, then requests the existing
native acquisition owner. It needs a new qualified measurement before STT.
No search target can become a TWS weapon target. On achieved STT the ordinary
range display returns; reject/track loss returns to VSR. Secondary designation
and swap are unavailable in this one-target acquisition workflow.

The search physics uses a fixed 260 nm maximum extent, with existing signal,
geometry, estimated RCS and interference limitations. This is not a guaranteed
detection range. Range remains internal to detection and native acquisition;
the VSR scope and cursor use velocity. Polar range rings, map overlays,
waypoints, missile positions and range-envelope graphics are hidden in VSR.
The selected velocity readout remains available. A velocity-data failure
shows VELOCITY UNAV rather than zero-valued targets.

## Data authority

`Navigation_Kinematics` is an existing read-only coherent physical snapshot
consumer, reused for VSR and all radar closure readouts. Its independent
World-time lease, physical generation, spawn-relative envelope and exact
kinematics validity are required. A valid HUD scalar alone cannot renew
velocity. Pose must also be current within 0.25 seconds. Own-generation changes
retire pending VSR selection/acquisition.

Target closure is the relative measured world velocity projected onto current
line of sight. It requires source 2, native association/filter/velocity validity
and a measurement no older than one second. That age is an adopted display
policy. Invalid, missing or stale velocity cannot enter the scope or hit test.
Filter/velocity withdrawal is honored even when the original measurement time
has not advanced; restoring it requires a newer measurement. The native AESA
source epoch independently retires old tracks and requests.

The dormant source-1/anonymous geometric association and range-rate estimator
were removed from `Radar_Computer`. Lua maps native IDs to pilot file IDs and
retains selection/presentation history only. Native ID matching, native
Kalman velocity and native measurement time remain the only measurement-track
authority. The existing diagnostic prediction error does not feed estimation.

## Evidence and limits

The collected [Forecast International October 2012 report, pages 2-3](https://www.forecastinternational.com/archive/disp_pdf.cfm?DACH_RECNO=941)
was reread directly. It names VSR and SAM but is a secondary forecast report,
not an authenticated F-22 control/display or waveform specification. Its
performance claims are not calibration inputs to this change.

The installed Eagle Dynamics *DCS FA-18C Early Access Guide EN*, page 185,
discusses a velocity-search context for radar scan-volume altitude indication.
It provides no F-22 velocity scale or operating contract. The official
[Eagle Dynamics radar announcement](https://www.digitalcombatsimulator.com/en/news/2023-10-06/)
describes high-PRF velocity-search processing; that waveform-specific detection
benefit is not implemented or asserted here. The supplied public references
cannot establish classified APG-77 processing. This mod implements an explicit
velocity-based workflow using its existing estimated receiver and measured
kinematics.

## Verification

`test_radar_vsr.py` exercises actual owners: closure invariance to range,
opening/closing targets, velocity hit-test separation, controls/EXP, unavailable
or stale motion, same-time target validity withdrawal, physical-generation
change, anonymous-producer rejection, native indicator gating, actual native
collection followed by fresh STT, cancellation and radar epoch retirement.
The broader radar suite also checks preserved SAM, RWS/TWS, ACM, source and
weapon handoff behavior. Native/Lua round-trip inputs are explicit test ports,
not DCS flight observations.

The updated actual-indicator renderer produces VSR alongside existing radar
modes using shipped fonts. Its external `vsr-preview/VSR.png` was visually
reviewed for signed velocity axes, separated returns, cursor and hidden polar
layers. This is an offline declaration render, not host/VR acceptance.

The renderer already contained an unrelated uncommitted rewrite at lane start.
Only the VSR additions are preserved in `render-preview-lane-only.patch`;
that patch applies to the retained working renderer, not the old HEAD version.
Its earlier changes are deliberately not included in this systems commit.
