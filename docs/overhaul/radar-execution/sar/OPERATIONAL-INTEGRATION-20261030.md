> RETIRED: SAR code was removed at the user's request on 30 October 2026. See [implementation and removal record](SAR-RETIREMENT-20261030.md). The text below is historical, not current capability.

# SAR integration — 30 October 2026

Status: implementation and qualification in progress. The rainbow with the
green upper-left patch is the deliberate native-surface calibration. It proves
the tested texture path and orientation; it is not a focused SAR image.

## Ownership

The existing ground-video renderer callback drives one `SarSceneCapture` and
one `SarGpuScene::Converter`. `SarSceneProbe` diagnostics and `NativeSarImage`
take turns using those same instances. Diagnostic conversion must finish
retirement before production claims them; production must relinquish its work
and leases before diagnostic conversion resumes. No second native sensor,
callback, render thread or Lua image generator is introduced.

The pilot helper owns selection and coherent requests. The native shared-array
scheduler owns RF occupancy. The existing navigation owner supplies original
INS samples. The native image coordinator joins those sources, processes the
image and hands a completed immutable lease to `NativeSarDisplay`.
`SarGraphics` copies it into the qualified native texture bank; metadata becomes
available only after that copy completes. Lua presents the published bank and
maps its cursor through the frozen geographic grid.

## Camera and normal radar behavior

An active SAR request uses the existing native MAP camera with an explicit
world footprint around the chosen ground point. The horizontal and range spans
include the corners of a north-up square plus a two-cell margin. The camera
source may refresh when its physical pose changes; this supplies geometry only
and does not grant RF credit. Ordinary MAP and EXP keep their completed-RF and
three/six-submission image admission rules.

The actual camera header passed 121 new cases across three pitches, three ranges
and three bearings, plus malformed footprint, array limits, renderer pipeline,
unchanged-pose and MAP-return cases. The existing image-cycle fixture passed.
The actual `NativeGroundVideo.cpp` parameter/camera fixture passed 650 checks,
including context/source changes, malformed values and late callbacks. These
are host-independent camera checks, not live GPU image proof.

## Live acceptance

`SarImageDiagnostic.lua` is the single active case in the SAR mission.
It uses the normal MFD handlers for MODES → SAR (automatic acquisition), then checks a
native completed image with original observation times, geographic cursor
designation steering the next acquisition, FRZ retaining the previous image,
and return to MAP with
air discovery continuing. It never injects image pixels or completion, RF, INS
or designation feedback. Coherent image/process markers protect telemetry.

SAR can be selected directly from the ground-mode submenu, including after
GMT or SEA. It uses the existing mode transition and qualified terrain cursor;
it does not convert a moving-target track into scene truth. There is no separate
CAPTURE, CANCEL or AUTO interface. MODES presents only mode choices and return;
DATA presents the currently available gain, declutter, beam and processing or
interleave settings. SAR DATA shows qualified image age/resolution and progress,
or IMAGE UNAVAILABLE. Main radar overlays are hidden in these distinct panels.
An existing-material service quad keeps the same native scene producer visited
while a submenu hides the large video image; it is not a second sensor.

The previously recorded ED Hornet MAP/EXP and GMT/GMTT workflow is an adopted
simulation reference (guide pp186–198), not an authenticated F-22 cockpit layout.
The optional SAR flow and its bounded acquisition policies are mod choices.

This case has not yet passed in DCS. The separately recorded native scene,
converter and grant tests must not be substituted for that full-chain result.
The current integration work also addresses live capture/processing throughput
and phase sampling across shared-array grants; the guards must not be weakened
to conceal a missing aperture.

## Model limits

The coherent waveform, scene reflectivity model and quality thresholds are
explicit game estimates, not recovered APG-77 specifications. Native visibility
uses the previously qualified 30 m displaced renderer proxy. Scene geometry is
a revalidated stationary heightfield. A completed image retains original
acquisition time; a coordinate designation does not become a moving-target
track. GPU correctness, current DCS behavior and real aircraft fidelity remain
separate claims.
