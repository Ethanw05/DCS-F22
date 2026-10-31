# SAR scene capture and render-thread dispatch

30 October 2026, follow-up to [the surface investigation](NATIVE-SURFACE-20261030.md).
Read-only IDA MCP analysis now connects the current radar scene resources to
their producer pass, consumer pass and native texture allocation. It also
identifies limits in the existing diagnostic's render-thread dispatch. These
are static contracts and candidate integration points, not a live SAR result.

## Current-host evidence

Fresh EDCore, SceneRenderer and enlight databases were opened through IDA's
automatic MCP server. Their input hashes match the installed binaries. The
older SceneRenderer/enlight research databases have different hashes; several
function RVAs happen to remain unchanged, but this note uses fresh analysis.
GraphicsCore, Visualizer and dx11backend are the matched databases from the
surface investigation. All addresses below are RVAs at preferred base
`0x180000000`, for DCS 2.9.31.29434 only.

The [evidence manifest](SCENE-AND-QUEUE-20261030.json) records the read-only
requests, binary identities, inspected source/shader hashes and raw evidence
locations. No native calls were executed in DCS and no runtime files changed.

## The host queue is useful, but not a frame or lifetime guarantee

`GroundVideoProbe::request` already submits work through
`ed::RenderingThread::callFunction`. Reuse the existing graphics owner; do not
introduce a second renderer or competing scene service.

| EDCore RVA | Observed behavior |
| --- | --- |
| `0x8F6F0` | `callFunction` calls immediately if render-thread availability is false or the caller has the registered thread ID. Otherwise it copies the callable into the render task queue. |
| `0x8F9A0` | `inRenderThread` is true when the caller matches **or the registered ID is zero**. It does not prove a live renderer exists. |
| `0x8F9E0` | `setAvailability` stores the thread ID; active requires both a true availability argument and a nonzero ID. |
| `0x24960` | Queued `std::function` submission copies the callable and forwards to `SyncTaskQueue::push_task`. |
| `0x37C40`, `0x377C0` | Submission increments pending work and allocates a task from a host block pool. Callback copying/pool behavior is not an allocation-free production contract. |
| `0x37B40` | `proceed` runs and destroys tasks, checking its elapsed-time budget after each task. A zero time budget is not an unconditional full drain. |
| `0x379D0` | Queue destruction logs pending tasks and destroys them without executing their bodies. |
| `0x37A90` | `barrier` actively runs queued tasks on its caller; it is not simply a passive wait. Do not call it from an arbitrary mod thread to drain graphics work. |
| `0x8F770` | `callFunctionWithSync` can wait on a shared barrier/condition variable. No bounded wait or safe mod teardown phase was established. |

Visualizer's render-thread loop at `0x185CA0` invokes a callable whose vtable
slot 2 is the `make_render_thread_tasks` thunk at `0x18C910`, before its scene
render call at `0x185E7F`. The alternate path at `0x19EFC0` drains at `0x19F80D`
before `0x19C4F0`. This is useful pre-render ordering, not an after-radar-pass
notification. Submission during parsing may execute immediately on the render
thread and therefore still precede the scene draw being requested.

Shutdown at Visualizer `0x185F70` clears availability and the registered ID
before destroying the scene manager. Its destructor calls the time-budgeted
queue processor at `0x182BF6`, after other scene cleanup. Therefore neither
successful submission, an `inRenderThread` result, nor that destructor call
proves all work completed before resources were retired.

For implementation, independently qualify renderer/device lifetime and the
active phase. Keep jobs bounded, tag them with the owner's epoch, and make
retirement acknowledge completion or disposal before freeing captured state.
Pinning the mod DLL only retains executable code; it does not retain a cockpit,
device or scene. A job body that clears a pending flag cannot handle the case
where the host destroys the callable without running it.

## Scene resources and actual producer

SceneRenderer `0x46EA0` registers these graph resources on its radar module:

| Module offset | Resource | Observed initial descriptor |
| --- | --- | --- |
| `+0x10` | `RadarOrtho` | 512×512, one layer, engine format 115 |
| `+0x20` | `RadarOrthoDepth` | 512×512, one layer, engine format 71 |
| `+0x30` | `RadarShadowmap` | 512×512, three layers, engine format 71 |
| `+0x40`, `+0x50`, `+0x60` | Three `RadarTemp` resources | 512×512, one layer, engine format 112 |

GraphicsCore `0x56CE0`, reached from `RenderGraph::bakeGraph` (`0x53F50`),
converts graph descriptions to the backend descriptor. It preserves the graph
name at external descriptor `+0x30` and calls texture-manager virtual slot 2.
The matched dx11backend slot is `0x3BA30`, which copies the name and reaches the
same 2D creator (`0x3A120`) and registry used by the surface investigation.
Thus the names are more than debug labels. This does not establish which live
graph owns a name returned by a global lookup.

The backend format converter at `0x43330` maps engine 115 to DXGI 16
(`R32G32_FLOAT`). Engine 112 maps to the RG16 family, including typed
`R16G16_FLOAT`; engine 71 maps to the D32/R32 typeless/SRV family depending on
the requested view. Inspect actual resource and view descriptions when
capturing; these are not RGBA8 display pixels. The Windows SDK enum values
were checked independently.

`SceneRenderer!0x44450` constructs a 512×512 scene context. Its ordinary
`RadarOrthoPass` constructor (`0x43B30`) declares both the intensity target and
depth target. The actual drawing body at `0x45200` resolves both from the same
graph/pass context, binds them together, clears color and depth, draws the
collected scene renderables and invokes `WaterModule::renderSeaRadar`.
This is a concrete producer for a paired scene capture.

There is also an alternate `RadarOrthoDepthPass` branch, constructor `0x43850`
and drawing body `0x44BD0`, which renders depth and optionally builds C-scope
lines. Do not treat an existing intensity texture as freshly rendered merely
because this branch refreshed depth. Likewise, the callback at the end of
`enlight::AGRadar::update` (`0x77F4`) requests graph construction; it does not
report GPU completion.

## Main-pass consumption and metadata

`SceneRenderer!0x45F40` updates AGRadar and appends `RadarMainPass`. Setup
`0x44FE0` maps these handles into the pass payload:

| Payload offset | Graph resource |
| --- | --- |
| `+0x00`, `+0x10`, `+0x20` | The three temporary images |
| `+0x30` | Scene intensity (`RadarOrtho`) |
| `+0x40` | Scene depth (`RadarOrthoDepth`) |
| `+0x50` | Radar shadow array |
| `+0x60` | Requested final output target |

The draw body at `0x45460` resolves all these handles using the graph and pass
index, binds the output, then calls `enlight::AGRadar::draw` at `0x4578A`.
The generic handle resolver (`0x10B70`) retains native references and can also
perform first-use clears. It is not a side-effect-free arbitrary-thread getter.

In enlight, `AGRadar::draw` (`0x3630`) feeds intensity, depth and shadow to
`renderScanned` (`0x5D40`), then uses separate blur/result/final stages. The
installed `radar.fx` confirms that `PS_SOURCE` reconstructs position from
depth and `viewProjInv`, applies range/scan clipping, antenna weighting,
compensation and shadow tests. `model/functions/radar.hlsl` outputs estimated
surface response in the first channel. These resources contain game scene
response and geometry, not measured complex radar phase history.

A SAR scene adapter must capture the matching inverse projection, render
origin, shadow transforms, collection identity and original times with the
images. `AGRadar::getData` is not a substitute for a qualified phase-history
source. Avoid reapplying host compensation/antenna weighting if using a later
processed image. Copying the raw producer pair is the cleaner candidate.

## Consequences for the next diagnostic

1. Extend the existing graphics owner with bounded lifecycle/phase observation.
   Do not merely update the stale timestamps in `GroundVideoProbe.h`: its
   optional GPU probe is currently disabled and rejects this newer backend.
2. Prove the separate calibration texture from the surface note. A bounded
   frame callback consuming preallocated published slots remains a candidate
   for recurring uploads; the general host task queue is useful for controlled
   handoff but is not an allocation-free, cancellable frame scheduler.
3. Capture the intensity/depth/shadow set with matching pass metadata after the
   owned producer finishes and before another view can overwrite it. Require
   graph/pass identity, successful production and same-generation copies;
   names and texture-reference lifetime alone cannot prove content freshness.
4. Use bounded asynchronous copies with explicit completion. Reject incomplete
   pairs, depth-only updates, stale epochs and device replacement. The existing
   one-target, 64×64 quantized statistics probe cannot supply this contract.
5. Qualify scene registration against known geometry and occlusion in DCS,
   including mode changes, another view, mission exit/re-entry and device
   lifetime. Only then feed scene tiles into the coherent processor.

The fixed 512×512 source also limits geometric detail across a large footprint.
Zooming the display or forming a larger output image cannot recover missing
scene samples. Smaller qualified footprints/tiles need their own measured
capture cost and consistent geometry. Operational SAR, live capture ordering,
calibration display and performance remain unverified.
