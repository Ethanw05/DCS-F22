# Proposed GPU collection pipeline and throughput budget

Proposal only; no changes to the qualified profile engine or runtime caller are
implemented here. The one-query-per-stage validator is a conservative ownership
baseline, not an operational collection scheduler. At one tick per 60 Hz frame,
18 stages for each of 512 full-scene pulses already require about 154 seconds,
before missed polls, scene conversion or image formation.

## Proposed data path

1. The existing owner joins the frozen request, native observation and separately
   completed RF grant. Native RG32F color, R32 depth, three shadow layers,
   inverse projection and world origin remain GPU-resident in a capture lease.
   A render-frame arrival does not itself create RF credit or a new observation
   time. Preserve the native visibility origin, including its known displaced
   clearance, as an explicitly modeled **game visibility proxy**. It must not be
   relabeled physical-origin visibility. Phase history uses the separately frozen
   actual aircraft phase centre; navigation compensation uses its own estimate.
2. Reconstruct world samples and project them into a fixed canonical world grid
   selected once for the collection. A 256x256 grid bounds scene candidates at
   65,536; 128x128 and 64x64 are useful separate quality modes to measure. Grid
   pitch, footprint, orientation and seed are frozen. Camera-dependent texels
   must not become persistent scatterer identities.
3. Rasterize power, weighted height, and coverage into canonical cells using
   additive accumulation and a finalize pass. Preserve native estimated
   radiometry rather than adding a second arbitrary range-loss law. **Normalize
   sampling density:** simply summing texel values changes voltage when camera
   magnification or overlap changes. If native values are modeled power density,
   accumulate power times projected footprint area and area, then derive fixed
   canonical-cell power; if they are integrated pixel powers, define the matching
   conservative transfer explicitly. Unknown coverage remains unknown, not zero.
   The choice of units/calibration is a model assumption to record and test.
4. Form one complex voltage per accepted canonical cell using sqrt of its modeled
   nonnegative power and a deterministic phase keyed by canonical world-cell
   identity, environment and persistent configured phase seed. Freeze that seed
   during collection; do not derive it from a collection ID, render texel or frame
   number. Collapsing
   multiple heights/scatterers into one weighted-height point is an explicit
   subcell approximation. Sharp edges, layered geometry and phase-sensitive
   unresolved surfaces need quality checks; aggregation is not exact coherent
   summation of unknown subcell phases.
5. Apply independent per-pulse illumination/visibility admission, preserving the
   original geometry observation time and current proxy-visibility provenance.
   Static geometry reuse does not refresh its age or automatically validate
   visibility from a new phase centre. A physical RF grant and visibility proxy
   are distinct fields. Compact only known-valid cells with exactly zero modeled
   voltage or explicitly zero illumination out of the processing set initially.
   A power threshold or footprint crop is a further approximation: sidelobes and
   out-of-image returns may still affect the focused patch, so image bounds alone
   do not justify discarding scatterers.
6. Synthesize profiles into a fixed GPU profile atlas (1024x512 RG32F, 4 MiB).
   Each atlas row has immutable pulse identity, actual physical phase centre,
   waveform, scene/visibility records, grant token and navigation metadata.
   Compute numerical profiles from actual admitted scatterers; never substitute
   a filtered camera image. A finite bounded queue refuses excess work explicitly
   rather than silently losing pulse history or renewing timestamps.
7. Backproject admitted atlas rows into a separate complex working image in
   bounded pixel/pulse tiles, with stable local phase reduction. Normalize once
   after the declared aperture is complete. A small double-buffered final texture
   changes publication only when the complete image's fence and identity pass.
   The owner controls cancellation, status and cockpit publication.

## Scheduling change required

GPU command order already enforces prepare -> scatter -> FFT dependencies on the
same immediate context. CPU completion queries between every dependent stage are
unnecessary for correctness when its resources/constant data remain immutable.
The next scheduler should record/queue bounded command groups without waiting for
each preceding group's event. Fence only resource-reuse/publication boundaries,
with a small fixed ring of active jobs, atlas rows and retained producer leases.
Keep per-job constants so interleaved pulses cannot overwrite physical metadata
still referenced by queued work. Consumer release still fences final GPU reads.

Submit multiple bounded groups per frame up to a **measured GPU-work budget** and
a separate CPU issue budget. A count of eight draws is not a universal time
budget. Use timestamp queries from earlier completed batches to estimate cost;
poll them without flushing and do not spin when unavailable. Queue depth and
outstanding work need fixed caps to prevent several frames of hidden GPU backlog.
The owner should withdraw or lower the modeled quality setting when the pipeline
cannot sustain its declared collection duration. It must not claim completed
illumination for unserved grants.

Prepare currently dispatches all 262,144 possible points in one stage. If that
stage exceeds the selected frame budget, split preparation into fixed source
tiles too; the count guard alone does not bound its GPU wall time tightly. The
FFT is a small fixed 1,024-bin operation. Changing scheduling/recorded lists
requires repeating cancellation, physical-constant and host-state tests.

Batching multiple pulses against an immutable canonical scene can amortize
conversion and input loads. It does not make range/phase generation free: each
pulse still needs its actual physical phase centre and visibility/provenance
admission. A four-pulse job with shared geometry and independent prepared values
is a bounded candidate to benchmark; do not fabricate interpolated observations
or a 512-pulse aperture from repeated render frames.

## Measured lower-level budget anchors

These are standalone observations on the RTX 4070 with concurrent host activity,
not predictions of complete DCS frame cost. The 256² and 64² rows refer to the
number of input scatterers, not yet a qualified scene aggregation model.

| Active scatterers | Measured median profile GPU ms | 512 profiles, aggregate GPU seconds | Ideal processing seconds at 2 GPU ms/frame, 60 Hz |
| ---: | ---: | ---: | ---: |
| 262,144 | 11.04–14.42 | 5.65–7.38 | 47.1–61.5 |
| 65,536 | 1.49 | 0.763 | 6.36 |
| 4,096 | 0.0818 | 0.0419 | 0.349 |

The last two columns are arithmetic extrapolations, not measured collection runs.
Conversion, per-pulse admission, capture, backprojection, publication and the
simulator's own work are additional. At 4 GPU ms/frame the ideal processing time
halves but the frame impact doubles. Peak full-scene profile observations reached
20.77 ms in another run, so budgeting from a single minimum is inappropriate.
The production component's full-scene CPU tick maximum varied from 53.4 to
283.1 microseconds, and its largest 2,048-input validation/upload tile was
166.5 microseconds in the final run. None are hard upper bounds.

Canonical 256² aggregation is therefore a promising first operational target;
full 512² scatterer work with 512 pulses has not demonstrated a suitably small
frame cost. Reducing pulse count is a separate quality choice requiring aperture,
aliasing and point-response validation; it cannot be justified merely by keeping
the same output image dimensions.

## Focused optimization candidates, in order

1. Measure converter occupancy and exact-zero/known-invisible compaction before
   assuming every native pixel becomes an active scatterer. Preserve canonical
   cell identity and freeze per-collection input. Test a stationary scene under
   camera translation/scale to quantify phase and power stability.
2. Replace the current twelve-vertex quad pair per scatterer with six one-pixel
   POINTLIST contributions, one per supported Kaiser bin, wrapping the bin index.
   The current second quad is degenerate for nearly every nonedge scatterer but
   still invokes vertices. Point contributions could halve vertex work without
   changing the waveform or adding floating atomics. This is unmeasured and must
   pass fractional-bin, boundary, cancellation and Core comparisons before use.
3. Benchmark two/four-pulse batches and event-at-retirement scheduling. Measure
   total GPU throughput as well as per-group latency, CPU issue time, queue depth
   and worst observed simultaneous simulator frame-time impact.
4. If rasterization remains dominant, investigate bounded integer bin counting,
   prefix sum and index scatter followed by per-bin parallel reduction. Fixed
   integer InterlockedAdd operations avoid floating-point retry loops, but dense
   same-range scenes can contend. Bound reduction tiles and test the worst-case
   all-points-in-one-bin input. This is a research alternative, not a proposed
   second runtime implementation to keep permanently alongside the selected one.

Acceptance must include full measured collections, actual physical timestamps,
independent coherent point/extended-scene comparisons, camera-motion invariance,
source-generation cancellation, leased-resource retirement, and normal-flight
2D/VR CPU/GPU frame time and memory. The canonical model and native displaced
visibility proxy must remain visible in evidence and capability wording.
