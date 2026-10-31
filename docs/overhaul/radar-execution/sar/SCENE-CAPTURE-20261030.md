# Bounded native scene GPU capture component

`EFM/source/SarSceneCapture.h/.cpp` owns three fixed GPU capture slots on the
existing render owner. It adds no callback, renderer, scene producer or RF
credit. This component copies the qualified renderer scene; its visibility is
the **renderer 30 m proxy**, not a physical aircraft RF origin. Live DCS
integration and broad depth/terrain consistency now have the live evidence below.
Physical-origin visibility, scene-to-scatterer conversion, full lifecycle
qualification and operational SAR remain separate gates.

## Input and ownership contract

`Snapshot` contains a copied `SarSceneGraph::Frame`, nonzero owner epoch,
nonzero camera image serial and original camera source time. Native
`scene.model_time_raw` remains a separate clock. The caller supplies a
version-qualified backend base, a bounded readable-memory callback and a
snapshot callback that repeats the graph/owned-camera checks in the same
EndFrame ownership phase. Neither readable pointers nor this adapter establish
that ownership phase by themselves.

Only native virtual slot 2 exactly equal to `dx11backend+0x47c00` is invoked.
The private getter has an isolated access-violation guard; the graph owners
must still be live for the entire call. A successful Texture2D QueryInterface
retains each source until commands are issued. All three resources must belong
to the prepared device, be distinct, single-sample, single-mip, default-usage
512 by 512 textures without CPU access/misc flags. Radiance is RG32F/one layer;
depth is one layer and shadow is three layers in the R32_TYPELESS/D32_FLOAT
copy family. R32_FLOAT source allocations are not admitted as native depth.

The full snapshot is compared before and after issuing copies. After copies,
the native resources are also reacquired and their COM texture identities
compared. A change retires the pending copy without publication. Stored lease
metadata clears graph/module/owner/descriptor addresses; numeric pass indices
are diagnostic only. No borrowed native object is retained past this phase.

Within an epoch, scene frame sequence strictly increases, while camera serial,
camera source time and native raw time cannot decrease. A held camera may have
the same serial/source time across distinct rendered frames. Frame-counter wrap
or clock rewind requires a new monotonic epoch. Neither capture completion nor
lease acquisition renews either source time. Source-age policy and RF grant
association remain the consumer's responsibility.

## Lifecycle and API use

All methods, including preparation, retirement and shutdown, are serialized by
the existing render owner. The class contains no cross-thread synchronization.
Preparation runs in an explicit lifecycle job, never the recurring EndFrame
callback. Device/context COM references are owned. Source device replacement
is rejected; the owner must stop users and explicitly prepare the replacement.

```cpp
// Explicit render-owner lifecycle preparation, outside recurring callbacks:
if (capture.prepare(device, immediate_context, enable_diagnostics) != Result::ok)
    return; // Capability remains unavailable.
if (capture.begin_epoch(owner_epoch) != Result::ok)
    return;

// Existing EndFrame owner, with qualified native graph lifetime:
const auto completion = capture.poll();
if (completion == Result::device_error)
    capture.cancel();
Lease lease;
if (capture.acquire(lease) == Result::ok) {
    // Consume owned textures/SRVs only while capture.current(lease).
    // Restore/unbind any consumer pipeline bindings before release.
    consume_scene(lease);
    const auto released = capture.release(lease); // Event follows consumer GPU reads.
    handle_release_status(released);
}
const auto submitted = capture.capture(expected_snapshot, native_access);
handle_capture_status(submitted); // full/stale/changed do not publish a new scene.

// Disable on this same owner, without waiting:
capture.cancel(); // Revokes leases. Consumers must still release them.
// Continue bounded poll calls in later owner frames until idle().
// After ALL callback producers and consumers have stopped:
capture.shutdown();
```

Each slot is free, pending, ready, leased, revoked, retiring or poisoned.
Three pending/leased slots cause immediate backpressure. Completion performs
at most three event-query GetData calls with DONOTFLUSH; no Flush, sleep or
retry loop occurs. Release records another event after consumer reads before
the slot can be reused. Cancel frees unused ready slots, retires pending work,
and revokes leased slots without prematurely reclaiming them. `idle()` is true
only when every slot is free. A failed query poisons the slot and withdraws
capability; it cannot falsely become idle. Shutdown never waits and requires
stopped producers/consumers, including before class destruction.

Preparation creates nine textures, nine SRVs and three event queries. Each
slot is 6 MiB (2 MiB radiance, 1 MiB depth, 3 MiB shadow), totaling 18 MiB GPU
storage, excluding driver overhead. Owned depth/shadow are always typeless with
R32_FLOAT SRVs. No project allocation, resource creation, file I/O or wait occurs
in capture/poll/acquire/release. Driver-internal allocation/latency is not a
bounded execution-time claim.

Optional diagnostics allocate another 18 MiB of staging at preparation, then
issue three additional copies per capture. Disabled diagnostics allocate and
copy none of those resources. `diagnostic_samples` accepts 1..64 pixel positions
for one plane/layer, maps once with DO_NOT_WAIT, copies bounded pixels using
the returned row pitch and unmaps once. The pixel convenience call uses the
same implementation. Failed/pending statuses are not pixel measurements.

## Verification

`tests/native/radar_sar_scene_capture.cpp` uses a standalone D3D11 WARP device
with the debug layer active and artificial native getter/graph-owner records.
It exercises the real production component and actual copies/event queries:
**177 checks, zero failures**, with no D3D debug warnings/errors. The final
extension issues a false occlusion predicate and leaves it bound, verifies actual
copied values, and checks restoration of both the predicate and comparison value.
Copies and event completion must bypass that borrowed host condition. The shared
`SarD3DState::Unpredicated` guard also protects owned image uploads and profile work.

Checks cover exact RG32F/depth/three-layer shadow values; actual D32 to typeless
copies; bounded readback grids; layout and snapshot rejection; getter mismatch,
partial reads, null resources and another device; before/after snapshot and
resource replacement; full queues, immutable leases, replay, held camera,
epoch/frame rewind, cancellation of pending/ready/leased work, deferred-context
rejection, shutdown and stale tokens. The harness may explicitly Flush and wait
on its own device to finish a test; those operations are absent in production.

Build/run script and outputs are external at
`../F22-Build/sar-scene-capture-20261030/{verify.cmd,build.log,results.txt}`.
MSVC x64 uses `/std:c++latest /O2 /Zi /EHsc /MD /W4 /WX /analyze /DNOMINMAX`
and `/DEBUG /PROFILE`; compiler and static analysis report no diagnostics.
Lizard reports no production or test function above complexity 15 or 60 lines.

Visual Studio native coverage (`coverage.xml`, `coverage.log`) is **partial
optimized block instrumentation**, not branch/decision/MC/DC coverage. The
collector skips numerous functions and reports one instrumentation failure;
notably capture/prepare/poll do not have usable per-function coverage records.
The records it does produce include full block coverage for release, current,
idle, begin_epoch and the public snapshot/layout gates. The meaningful execution
assertions still run through capture/prepare/poll, but must not be relabeled
as complete coverage. Device removal, allocation failure, Map/GetData failure,
native access violation and actual DCS shutdown races are not fault-injected.
The coverage XML predates the predication extension and is not coverage of those
new paths; they have the explicit debug-layer execution test instead.

## Live DCS capture and depth registration

Normal-profile run `F22-All-Systems-20261030-210221` passed both paired-metadata
and asynchronous-copy cases. The existing render callback owner dispatches a
separate resource-preparation job, then submits only bounded copies, polls and
optional readback work during EndFrame. It rechecks the graph, camera transaction
and native resource identities around each submission. No extra callback owner
or RF producer is added.

Eight completed leases retained strictly increasing frame sequences 3586, 3590,
3597, 3600, 3608, 3611, 3618 and 3621; raw times 19.7020074099–19.90026616 s;
camera serials 88–95. Each contained 64 finite, nonempty depth samples on an 8×8
test grid and positive sampled radiance. The selected radiance maximum in each
copy was reconstructed through that copy's inverse matrix and render origin.
DCS `land.getHeight` at the resulting world coordinates satisfied the declared
broad ground/object bound: reconstructed altitude minus terrain height in
[-30, 300) metres. This rejects gross projection/axis/registration mistakes; it
does not establish metre-level accuracy, full texture coverage or object identity.
Shadow values were copied and checked finite; physical shadow registration was
not qualified by reading the same texel coordinates in the different shadow view.

Process 35788's loaded DLL identity was read back from its exported data and
matched the normal installed binary at RVA 663216:

```text
F22_NATIVE_V1|source=a643471a6bd44491dabd8d0aac2da327a90b06c059e750426a600876483fbede|cache=37120fca9a945745028aaec404aeaea50eeb70bc8ccc5984aa33ec6a9c40b4d3|compiler=MSVC-19.51.36252.0|config=Release|cxx=23
```

The preceding `205947` run completed GPU copies but exposed a diagnostic error:
the mission RPC requires a string result; the height query returned a number.
The corrected query explicitly uses `tostring`; the binary was unchanged for
the passing repeat. Exact samples, loaded identity and installation receipt are
in Saved Games DCS/Logs and external `F22-Build/sar-phase-20261030`. The matching
installation preserved all 78 protected control/audio files.

The capture harness remains explicitly opt-in. Its eight-result and 64-metadata
prefixes are diagnostic storage, not an operational collection queue. The live
test does not yet exercise SAR illumination, coherent focusing, device loss,
VR or the pilot's capture/designation workflow.
