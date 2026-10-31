# Production scene and RF input contract

`EFM/source/SarCollectionInput.h` is a pure, bounded planner. It creates no
callback, sensor, RF allocation, texture or service. The existing renderer
coordinator remains responsible for `NativeSarBridge::current`, converter
lease ownership, GPU submission and cancellation. This helper does not by
itself establish a working or installed SAR feature.

`freeze` stores the exact image grid/waveform, canonical converter grid,
request, bridge/parameter/model/physical generations, independent AESA and renderer epochs,
and first qualified geometry observation. The caller retains that value for
the collection. New visibility leases must carry the exact original geometry
and grid. All cells must be known and revalidated; changed or unknown height
invalidates the input. This is an explicitly adopted stationary, revalidated
mixed heightfield, not an assertion that object geometry is static terrain.

`prepare` accepts a completed real AESA dwell and an explicit modeled pulse
index. A pulse begins at `grant.pulse_start_time + index * pulse_period_s`; its
entire configured width must fit the original RF and NAV intersection. Its
sample is the width's midpoint. Period and width are frozen modeling inputs,
not recovered APG-77 specifications. At most 512 indices per dwell and the
frozen collection pulse capacity are admitted. Pulse identity is uint64 and
separate from the original uint64 grant token. Scheduler gaps remain gaps;
the frozen maximum gap can reject an inadequate aperture.

Physical position interpolates actual RF endpoint positions using RF start
and end times. Navigation position independently interpolates original INS
endpoint positions using their original observation times. Neither position
is extrapolated. The original velocity times and conservative maxima of
reported position, heading and time uncertainty remain in the plan. The
physical samples currently represent the DCS aircraft world reference; that
is an explicit trajectory proxy, not an authenticated F-22 antenna offset.

The profile's local reference is exactly the canonical grid corner. AABB
height limits come from the converter's GPU reduction. The planner checks
the complete scene against the range window and actual beam. The downstream
profile/focus stages also apply their own, potentially more conservative
range and numerical guards. Passing this planner does not bypass those gates.

## Three independent times

`Snapshot.source_time` is the original camera-pose sample time. It can be held
across native frames and must never be substituted for scene-observation
time. Native `frame.scene.model_time_raw` is the actual original frame clock;
the RF/NAV samples use ordinary model time.

`ClockEvidence` accompanies each captured scene and explicitly selects the
version-qualified `dcs_2_9_31_common_elapsed` policy. Raw before/model
before/raw after/model after are **present lifecycle/order witnesses**, not
historical getter samples. All must be finite and monotonic; ordinary time
cannot lag the corresponding native quantized raw value. The original
frame raw time must precede the present witness. Original geometry evidence
and each visibility observation remain separate.

Fresh World.dll tracing proves that raw and scheduled model time use the
same elapsed coordinate: Clear resets both to zero, SetModelTime(t) stores
raw=t and ordinary=q(t), and DoActionsUntil(t) dispatches scheduled model
times through q(t), then writes raw=min(t,q(t)). Activity dispatch writes
the scheduled time directly to ordinary time before invoking the activity;
it does not rewrite raw. GetAbsoluteModelTime adds the separate modelTime0
base to ordinary time. This is current game-host clock behavior, not an
aircraft timing claim.

The original raw value remains untouched in the observation record. The
planner uses `max(raw, q(raw))` as its conservative causal upper bound; this
is at most one millisecond later, subject to double arithmetic. It is not
represented as a historically sampled GetModelTime. Plan retains the
upper-minus-raw uncertainty. Source age uses the earlier original raw time;
causal admission uses the later upper bound. Camera pose time is checked
independently. The committed watermark rejects raw/serial/frame rollback and
any same-frame change of raw time or camera serial. The camera transaction
serial may remain unchanged across later native frames; the native frame
sequence and original raw time independently identify those observations.

All eight live EndFrame observations failed an earlier experimental
simultaneous-bracket requirement: for example, frame raw17.0826337799 was
already older than rawBefore17.0878630599 and rawAfter17.0931505001, while
both ordinary witnesses were17.094. The helper retains a regression showing
why that bracket cannot be claimed. The established common elapsed coordinate
allows this frame to retain its original time and causal upper17.083 without
inventing a historical pair or backdating the current witnesses. The caller
must qualify the exact native module profile, source epochs and original
image/request ownership; quantization alone does not establish ownership.

Visibility's conservative causal upper bound must precede the modeled pulse,
and its age
at pulse end must fit the explicitly bounded policy (at most 50 ms). Camera
age is checked separately (also at most 50 ms). Delayed GPU processing is
allowed because no receipt time changes any original source time. A later
visibility capture cannot be backdated to qualify an earlier dwell. Older
frozen geometry is allowed only under the converter's current stationary
revalidation contract and unchanged source identity.

Native visibility is explicitly labeled `native_displaced_game_proxy` and
retains its original renderer origin and observation metadata. The existing
30 m rendering clearance is never added to the physical or NAV trajectory.
It remains a game visibility approximation, not physical antenna visibility.

## Caller sequence and checks

1. Freeze the validated grid/source/first geometry once; retain the original
   geometry clock evidence with the source snapshot.
2. Acquire current converter and completed-grant leases through their owners.
   Supply their current authority checks and original visibility clock evidence.
3. Prepare a modeled pulse with the current committed watermark. Failure
   clears the proposed output and consumes nothing.
4. Queue the scene/profile/focus work through the existing renderer owner,
   preserving the borrowed scene lease while GPU reads are outstanding.
5. Recheck both source authorities before accepting downstream work. Commit
   `Plan.next` only after acceptance. Revoke/cancel on identity or lease loss;
   never use the helper's copied boolean as a lasting lease.

The standalone fixture `tests/native/radar_sar_collection_input.cpp` exercises
independent RF/NAV interpolation, multiple pulses in one actual dwell, original
clock/camera separation, epoch/geometry/grid changes, invalid NAV brackets,
future visibility, camera staleness, partial coverage, beam/range rejection,
replay, bounded capacity and real RF gaps. These are software contract checks,
not live host validation or aircraft-performance measurements.

Verification: 69 fixture checks pass with MSVC `/std:c++latest /O2 /W4 /WX
/analyze`, without diagnostics. Lizard reports 37 helper functions, maximum
cyclomatic complexity13 and maximum29 non-comment source lines. Outputs and
the build command are outside the checkout in
`../F22-Build/sar-collection-20261030/`. Branch coverage is not measured: the
installed legacy CodeCoverage launcher reports deprecation, and no LLVM
coverage tools are available on PATH or in the installed VS LLVM location.
No numerical branch-coverage claim is made. In particular, the fixture does
not prove a live native lease/current check, race-free host observation, or
GPU acceptance; those remain the coordinator and in-DCS tests' obligations.

## Canonical navigation correction after live alias rejection

The 22:58:31 host run processed all 512 pulses but rejected the image with
8,899 GPU alias reports; geometry, range and numeric rejection counts were
zero. Transverse aperture was 61.0618 m against 59.7064 m required. Sampled
telemetry also exposed an implied NAV speed of 1,427.49 m/s around pulse 36,
while subsequent samples were near 281.77 m/s. This identifies an input
trajectory problem to investigate; it does not authenticate the source INS.

The helper previously interpolated each RF grant's own NAV endpoints. Two
overlapping grants could select different chords through the same original
NAV history and create a discontinuity when the grant changed. `prepare`
now requires an explicit `NativeSarBridge::NavigationBracket` from the one
existing source owner. It interpolates the pulse midpoint between adjacent
original knots. The bridge separately qualifies the complete pulse support,
including pulses crossing a knot; no synthetic RF gaps or NAV samples are
introduced. The original grant NAV endpoints still qualify the RF interval.
Focus retains the original RF navigation-end timestamp independently of the
adjacent phase endpoint, which can legitimately fall inside the dwell.

The focused helper fixture now passes 88 checks with `/W4 /WX /analyze`,
including the independent canonical bracket, changed grant chord with stable
phase position, crossing-knot support, exact support mismatch, stale epoch,
and a 150 ms source span followed by a separate 2 ms receipt delay.
Focus also compiles clean with the same diagnostics. Commands and logs:
`../F22-Build/sar-gpu-profiles-20261030/scene/canonical-nav.cmd` and
`canonical-nav.log`. No alias, clock uncertainty or aperture threshold was
relaxed. Live acceptance of the integrated source-history correction remains
separate from these software checks.
