# Canonical GPU scene and coherent-profile adapter — 30 October 2026

`SarGpuScene.h/.cpp` and `EFM/shaders/SarScene.hlsl` convert a qualified immutable
native capture into a GPU-resident estimated scene. The existing owner supplies
the capture lease, collection identity and an explicit
`native_displaced_game_proxy` visibility policy. The converter creates no host
callback, worker, device or RF credit. Its output is a modeled connected
heightfield, including stationary objects; it is not authenticated physical
terrain or measured coherent RF data.

`SarGpuProfiles::Engine::begin_gpu` now consumes a current converter lease without
reading the scene on the CPU. It copies admitted scatterers into the profile
engine's owned input buffer before the caller releases the producer lease. A
focus consumer can similarly copy the validated positions into its own immutable
geometry buffer; the owner releases the shared scene lease only after all
consumer copies are queued on the same immediate context.

## Reconstruction and normalization

The converter copies the captured RG32F color, R32 typeless depth and three-layer
shadow texture into preallocated owned textures. It checks capture.current before
and after queuing copies, exact device/context compatibility, resource layouts,
epoch and retained source metadata. Input release can follow those copies on
the same immediate context; it need not wait for subsequent conversion work.

Depth reconstruction follows the qualified native convention: source texel
centres, clip `(2u-1,1-2v,d,1)`, row-vector multiplication by the captured inverse,
homogeneous divide, then captured render origin. Reversed depth is already in
the matrix; there is no extra `1-d` or OpenGL depth conversion. Zero/background,
nonfinite depth/response and unusable homogeneous coordinates do not become
surface measurements.

Adjacent native pixel centres form triangles of a connected heightfield. Those
triangles rasterize into a fixed N/E world grid with **4x4 equal-world-area
subsamples per canonical cell**. The grid is 128² or 256² cells, frozen in origin,
pitch, environment and seed for the collection. A 1024² RGBA32F accumulation
target records estimated native power density times proxy visibility, local
height, contribution count and blocked weight.

Finalization requires exactly one valid surface contribution at every discrete
subsample. Missing samples and overlapping projected surfaces remain unknown;
merely summing footprint areas cannot conceal holes. This certifies the declared
16-point cell sampling model, not continuous coverage of every point between
samples. Triangle interpolation across unresolved surface structure is an
explicit approximation. Cells whose sampled height spread exceeds the configured
model limit are unknown. There is no arbitrary amplitude threshold or compaction.

Cell power is mean sampled power density multiplied by fixed cell area. This
normalizes camera sampling density: changing camera magnification must not
multiply voltage merely because more source texels overlap a cell. Treating the
native response as a modeled power-density field is an explicit game radiometry
choice. Native intensity already includes range/incidence/material/random terms
(effective R^-3 for the qualified model producer); no additional R^-4 loss is
applied. This neither recovers an absolute scattering coefficient nor eliminates
view-dependent error in native random/material sampling.

The returned complex voltage is sqrt(cell power) times a deterministic unit phase
keyed by canonical N/E world-cell indices, environment identity and an explicit
nonzero phase seed. The seed is not derived from collection, frame, camera or
render texel. Different collections with the same grid/environment/seed therefore
retain the same modeled scatterers. Height quantization, when requested, changes
the estimated position, not that deterministic phase key.

## Visibility remains a displaced game proxy

Each canonical world sample is transformed into each active shadow camera's
render-relative frame, multiplied by its copied projection, divided by w, and
mapped with native x/y bias. Sampling uses comparison MIN_MAG_LINEAR_MIP_POINT,
GREATER, black borders, reference saturate(z), native z<=0 visibility-one bypass,
and minimum over active cascades. No extra comparison bias is invented.

The native renderer's documented 30-metre clearance origin and original shadow
metadata remain in the visibility snapshot. They are not substituted for the
physical aircraft phase centre. The caller must explicitly select this proxy
policy; unspecified visibility is rejected. `Pulse.visibility_evidence` and
`visibility_origin` preserve that distinction after a producer lease retires.
Moving-target phase fidelity is not claimed; GMT remains the separate owner of
moving-target tracking.

## Frozen geometry and revalidation

The first fully known scene freezes **unquantized** mean height per canonical
cell. Its original geometry snapshot/time is retained. Later scene observations
can update power/proxy visibility only after comparing each new unquantized mean
height with the frozen value. A change beyond the declared registration tolerance
invalidates the collection. Source-generation changes, cancellation and unknown
coverage also invalidate it. The owner keeps any older completed SAR image with
its original age, and must begin a new collection to recover.

Position quantization is optional (off, or a declared estimated 0.25 m quantum).
If enabled, it is applied to the frozen height, never independently to every
new frame. Crossing a quantization boundary by a tiny render-depth change
therefore cannot jump the coherent geometry by 0.25 m. Such a quantum is not
physical RF position accuracy: even a fraction of it can represent a substantial
8 GHz phase error. The immutable modeled geometry supplies internal coherence;
it does not establish real aircraft/terrain fidelity.

Registration admission uses an explicit tolerance from 0.001 to 0.05 m and a
matrix-span/offset float-rounding estimate. The component rejects a tolerance
below that estimate instead of silently increasing it. The parent observed real
native inverse Y coefficients `{0,0,10999.999,-9895.999}`, giving 0.0209279766 m
before offset rounding; the original 0.02 m diagnostic setting was correctly
rejected. A declared 0.03 m diagnostic tolerance accommodates that observed
11 km span. This is a registration-consistency allowance, not a physical carrier
phase accuracy claim. Final real-flight qualification is recorded by the owner.

Heightfield changes include moved/destroyed objects. The strict initial behavior
rejects the whole affected collection, including changes from moving objects in
the footprint. Geometry is not quietly reused as current truth. Between active
jobs, `cancel` still invalidates persistent frozen geometry; an idle converter
does not make the old collection reusable.

## Bounds, lifetime and small status readback

The output buffer uses `SarGpuProfiles::Scatterer` (32 bytes): local N/U/E metres
relative to `lease.grid.origin`, then complex float voltage. N/E positions are
cell centres. The count is always width²; known-zero and fully blocked cells
remain valid zero-voltage entries. Unknown cells never produce an admitted lease.

The GPU status buffer is **32 bytes**, containing coverage/change/blocked/valid
counts and ordered-float min/max keys for the actual published local heights.
Fixed integer InterlockedAdd/Min/Max operations have no compare/exchange retry
loop. After an event proves completion, one `Map(DO_NOT_WAIT)` reads that small
status. WAS_STILL_DRAWING returns pending; no wait or full-scene CPU readback
occurs. Public `Summary` exposes the decoded height bounds. For a valid lease,
the AABB is:

```text
N,E: 0.5*pitch .. (width-0.5)*pitch
U:   coverage.minimum_height .. coverage.maximum_height
world reference: lease.grid.origin
```

All graphics resources and 65 command lists are initialized explicitly outside
recurring callbacks. The later throughput revision queues all 64 bounded
4,096-quad draws and finalization after input copies in begin, with one final
event. Tick polls completion and validates status without intermediate frame
waits. CPU submission has fixed work counts, not hard GPU-time bounds.
Commands execute with host state restoration,
and the shared `SarD3DState::Unpredicated` guard protects copies, clears, updates,
query End and the command-list issue scope.

Cancellation revokes a leased output but cannot recycle its storage until the
consumer releases it and the final read fence completes. Pending resources retire
behind their event. Normal shutdown is nonblocking and waits through repeated
owner-driven polls; it refuses an unreleased consumer. Only a confirmed removed
device permits abandonment. `uses_context` lets downstream components verify the
same immediate-context ownership contract.

GPU storage is bounded: copied native inputs 6 MiB, accumulation 16 MiB, output
scatterers 2 MiB, frozen heights 256 KiB, plus small constants/status and driver
command-list storage. The later 32-slot 128² retained history adds 16 MiB; direct
256² output cannot be retained in that mode. See `GPU-HISTORY-20261030.md` for
lifetime and measured cadence. Conversion resources serve either grid width. Native capture,
profile atlas, focus image and consumer copies are additional owner budgets.

## Strict GPU profile admission

`Engine::begin_gpu` admits only a current validated `Converter::Lease`, not an
arbitrary caller-provided SRV. It checks producer/context/device, exact grid
identity/epoch/origin/count/collection, coverage, original geometry and visibility
observations, typed geometry/visibility evidence and native visibility origin.
Its conservative AABB sphere bounds every cell's physical range and carrier
phase before GPU use. A range-period overflow is rejected; it is not wrapped or
silently cropped. A 512 m footprint can exceed the existing software fixture's
unambiguous range, so the owner must select a compatible waveform/footprint and
reference range.

Pulse metadata now separates a monotonically increasing **modeled pulse_id**
from the original uint64 **grant_token** and original grant_start/grant_end. Many
explicitly timed modeled pulses can belong to one observed dwell without
fabricating grant identities. Replays are checked by pulse_id within epoch.
The numerical component does not create those pulses or attest actual RF service;
the existing scheduler/planner must validate the original dwell and trajectory.

Original `Observation` records retain image serial, frame sequence, camera pose
time and native raw render time independently. Mapped geometry_time and
visibility_time remain separate model-domain fields. Camera pose time is not
silently substituted for scene render time. The owner supplies the independently
qualified clock mapping; the adapter compares original observation records to the
producer lease and does not invent a conversion. Geometry evidence is explicitly
`stationary_revalidated_heightfield`; it does not relabel mixed scene objects as
physical static terrain.

## Standalone evidence

`tools/sar-research/SceneConverter.cpp` uses the actual `SarSceneCapture`, converter
and profile engine on an RTX 4070 debug device. Fake native-owner objects are
confined to that isolated fixture; no installed DCS object is called by it.

- 65,536 planar canonical cells are bitwise invariant in position and complex
  voltage under source camera translation, magnification change 640→700 m, and
  a shifted large-world render origin.
- The original frozen geometry timestamp remains unchanged while the current
  visibility snapshot advances.
- Heights 0.12498→0.12502 m straddle a 0.25 m rounding boundary without changing
  frozen output. An additional 0.1 m change invalidates the collection.
- A single blocked shadow cascade produces known zero voltage. Black shadow
  borders with GREATER and the z<=0 bypass match the qualified native convention.
- Depth holes and a sampled 20 m height discontinuity remain unknown. Zero power
  with valid coverage is a valid known-zero scene.
- An independently specified sloped plane reconstructs to maximum height error
  1.35803223e-5 m in the fixture. Published GPU min/max bounds contain every
  canonical height checked by validator-only readback.
- Forged capture/coverage metadata, missing proxy opt-in, grid misalignment,
  precision tolerance below the matrix bound, retired leases, idle cancellation
  reuse and early resource reuse are rejected.
- GPU scene→profile conversion for 16,384 unscaled cells is compared with the
  actual CPU `SarCore` through shared `CoreProfileOracle.h`. Three physical phase
  centres with distinct pulse IDs retain the same actual grant 9000000001.
  SER is 123.95–125.06 dB; maximum complex error is 3.85–4.05e-5 for this voltage
  scale. Producer retirement after the last queued copy does not alter the
  consumer's owned profile input. The fixture is a numerical/lifetime proof,
  not evidence of a real RF grant or live clock mapping.

The measured hardware runs report zero D3D11 debug warnings/errors. The final
combined validator builds with MSVC `/std:c++23preview /O2 /EHsc /MD /W4 /WX
/analyze /DNOMINMAX`; its log contains no diagnostics. Scene and profile shaders
compile with warnings as errors. Lizard 1.17.31 reports no functions above 60
statement/declaration lines or complexity 15 in the two components, two focused
validators and shared CPU oracle.

Clang 22.1.7 instrumented both the scene/profile chain and the CPU-tile profile
validator. The merged real-GPU runs cover:

| Component | Functions executed | Lines executed | Branch outcomes executed |
| --- | ---: | ---: | ---: |
| SarGpuProfiles.cpp | 44/44 (100%) | 453/456 (99.34%) | 301/472 (63.77%) |
| SarGpuScene.cpp | 35/36 (97.22%) | 332/339 (97.94%) | 233/362 (64.36%) |

This is partial decision coverage, not MC/DC. The unexecuted scene function is
device-loss abandonment; hardware loss was not induced. Driver allocation,
shader/context creation, query/Map failures, counter exhaustion and combinations
of validation failures account for remaining branches. Shader branch coverage,
actual DCS owner teardown, VR frame cost, realistic mixed-surface radiometry,
continuous coverage and moving-object coherent imaging remain outside this
standalone qualification. Raw profiles, merged profile, JSON and text reports
are retained under `scene/coverage/`; the profiled builds use `/Od` and their
timings are not production performance measurements.

## Build handoff

The later native-frame replay regression distinguishes held camera identity from
native scene observation. Within one owner epoch, camera serial and pose time
must not decrease, while native frame sequence and raw observation time must
strictly advance. A held camera can therefore feed multiple new native scenes.
Exact repeats, same-frame changes to other fields, raw-time repeats/regression,
camera regression and old epochs remain rejected. Replay watermarks survive
converter reinitialization. `scene/replay-build.log`, `replay-results.jsonl` and
`replay-validation.log` record the full GPU suite after this correction: MSVC
warnings/static analysis pass and D3D11 reports zero warnings/errors. The coverage
table above describes the earlier adapter baseline, before these replay guards.

Scene shader entries are `vs`/vs_5_0, `ps`/ps_5_0 and `finalize`/cs_5_0, with no
macros. Compile outside recurring callbacks with O3, IEEE strictness and warnings
as errors. Parent-owned `SarGpuShaders`/CMake packaging handles production blobs
and identity; this component takes bytecode spans and has no compiler dependency.

External evidence is under
`F22-Build/sar-gpu-profiles-20261030/scene`: the three scene blobs, four profile
blobs, build scripts, `verified-*`, `gpu-adapter-*`, `adapter-verified-*`, and
the instrumented `coverage/` run. Full-scene staging readback in this validator
is deliberately isolated from production; the converter itself reads only the
32-byte status after completion.
