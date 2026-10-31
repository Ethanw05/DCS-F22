# Native image coordinator

`NativeSarImage.h/.cpp` connects the existing typed AESA grant bridge, the
parent-owned native capture/converter, and the profile/focus engines. It adds
no callback, RF service, request decoder or second converter. The parameter
owner reads `NativeSarBridge::active_request`; the existing graphics owner
calls `prepare`, `tick`, image lease forwarding and retirement.

Acquisition and GPU processing are independent. Up to64 immutable GPU scene
records remain owned by the same converter, and up to512 modeled pulse plans
retain their actual completed RF grant, independent original NAV endpoints,
source clocks and referenced retained scene. New captures continue while old
profiles process. Copying or later processing never renews observation time.
Sources are retained at least20 ms apart, with the separate50 ms causal
visibility-age guard still applied to every pulse.64 retained128-square
buffers consume32 MiB. A real source gap is not filled by invented samples.

One collection covers at most one second of actual RF and512 modeled pulses.
Canonical collection IDs come from the converter's shared allocator, avoiding
diagnostic/runtime collisions. The pilot request collection, bridge epoch,
AESA epoch, renderer epoch and canonical GPU collection remain distinct.

The explicit game policy uses128 cells per side and the largest of2/1/0.5 m
pitches fitting the requested footprint. Carrier10 GHz,256 frequency samples
and125 kHz spacing give nominal range resolution about4.684 m. Sampling pitch
is not image resolution, and none of these estimates authenticate APG-77
parameters. Minimum transverse aperture is wavelength*range/(2*nominal
resolution), with at least64 accepted pulses. Insufficient aperture, unknown
or changed geometry, range/numeric failure and aliasing cannot publish an image.

Pulse scheduling uses a bounded scene-relative phase gradient. For canonical
origin O, scatterer offset q and platform P, the range derivative is
u(P-O-q)-u(P-O). The normalization Jacobian norm is1/r; integrating along the
segment bounds the derivative by |q|/r_min <= extent/r_min. Extent covers the
full local N/U/E scene AABB. The lower distance bound is the smaller original
seed physical/NAV distance to the canonical origin, minus extent and2000 m/s
times the collection horizon from the earlier original seed observation.
A nonpositive/nonfinite distance bound rejects waveform admission. Seed
physical and NAV endpoint speeds must be finite and between0 and2000 m/s.
Scheduling speed is1.1 times their maximum (minimum1 m/s); this10% margin is
an explicit planning estimate, not a future-motion guarantee. Spacing remains
0.8*wavelength/(4*gradient), PRI at most2 ms. The GPU checks every actual
scene-relative phase increment; this estimate never bypasses the alias gate.

The first scene converts and retains before RF completion. A separate bounded
8-grant by64-scene join starts processing only when original visibility and
actual RF overlap causally. Earlier RF receives no credit from a later scene.
The first canonical geometry clock remains unchanged through later visibility
revalidation. Initialization without a successful scene/RF join fails after
two seconds with source/clock/coverage/grant detail.

NAV receipt cadence and uncertainty are separate. Deferred coherent grants
retain their original RF observations while later original NAV qualifies a
bracket of at most150 ms. Endpoint receipt ages follow the producer's150 ms
coherent contract; legacy nondeferred endpoints remain50 ms. The coordinator
queries the existing bridge's chronological original NAV history for adjacent
knots around each phase midpoint. Full finite pulse support is validated
against the same piecewise history separately, so crossing a NAV knot does
not discard a pulse. The RF-end NAV qualification remains separate from the
phase bracket. Busy/missing history waits without consuming a pulse index;
stale history rejects. Original uncertainty is retained, with an adopted
Focus admission bound of5 ms. This is not a claim of aircraft navigation
accuracy.

The coherent F22_SAR_PROCESS_* schema1 packet uses odd/even SEQUENCE and
includes TIME, ACTIVE, READY, STAGE, REASON, PULSES, PENDING, COLLECTION,
FIRST_TIME, LAST_TIME, SCALE_M, APERTURE_M, PLANNED, ACQUIRED, CAPTURED,
QUALIFIED and CONVERTED. PULSES counts GPU-accepted work; PLANNED includes
retained queued work; ACQUIRED marks the end of source acquisition. Capability
readiness precedes the request so ordinary SAR selection can warm resources.
Pilot workflow and completed-image publication remain separate owners.

Focus diagnostics include FOCUS_SUBMIT/TICK/SEAL (Focus::Result codes, -1 before
a call), FOCUS_ADMISSION (Focus::Admission), FOCUS_ALIAS/GEOMETRY/RANGE/NUMERIC,
FOCUS_APERTURE/FOCUS_REQUIRED_APERTURE in metres, NAV_UNCERTAINTY/NAV_SPAN/
SAMPLE_GAP in seconds and NAV_SPEED in m/s. Persistent MAX_SAMPLE_GAP and
MAX_NAV_SPEED include MAX_GAP_PULSE/MAX_SPEED_PULSE indices. These observations
are captured before cancellation, survive rejection/retirement and reset on
a new collection. They are not RF credit.

The parent can hold an immutable focus image while its native output copy is
busy. Once that copy is queued, release retires the lease and marks the
canonical image delivered; obtaining another lease cannot republish it.
Collection failure retains the previous complete image. Context retirement
revokes it. `relinquish_scene` cancels active work and waits for converter,
profile, focus, retained-scene and held-image retirement before diagnostics
may acquire the shared converter. No diagnostic/production overlap is allowed.

## Verification and actual DCS evidence

The lifecycle helper extraction preserves guard order and bounded ownership.
The coordinator's maximum measured CCN is14. MSVC /W4 /WX /analyze compilation
passes. The reused capture/converter/profile/focus fixtures do not by themselves
establish live acquisition throughput; acceptance requires the installed DCS
chain.

Initial integrated runs remained WAIT_SCENE. End-frame counts did not prove
qualified radar passes, and CAPTURE_STATUS2 meant prepared rather than copied.
The separate camera-admission fix enabled run225001 to reach eight source
copies, seven qualified captures, three conversions and99 planned pulses.
It then revealed the legacy50 ms NAV age mismatch, corrected as described above.

Run225831 collection2 processed all512 pulses and had sufficient aperture
(61.06 m versus59.706 m required), but GPU validation rejected8899 alias cells.
Sampled diagnostics showed a1427.49 m/s interpolated NAV jump at pulse36;
later motion was about281.77 m/s. Collection1 separately showed a2.354 ms
sample gap. Canonical adjacent NAV interpolation replaced overlapping
per-grant chords, and20 ms retained-scene spacing added30 ms jitter margin
under the unchanged50 ms source-age limit. No alias limit was relaxed.

Actual run230930 passed the complete native scene/profile/focus/image
publication chain on collection2, with zero alias, numeric, range and geometry
rejections. It measured58.88 m transverse aperture against58.74 m required.
Collection1 correctly withheld an image after512 samples covered56.99 m
versus64.58 m required. This demonstrates a successful retry, not universal
first-attempt success or authenticated F-22 capability.

The final normalized-ray scheduling refinement above removes the unnecessary
factor2 in the old gradient bound, allowing more aperture before the512-pulse
cap without lowering resolution, aperture or uncertainty requirements. Its
formula and original-time horizon were independently reviewed by the GPU
owner. The final integrated build/live confirmation is still pending.
