# Paired native radar scene metadata — 2026-10-30

Scope: static IDA MCP evidence for the installed DCS 2.9.31.29434 binaries and local shaders. This qualifies a candidate read-only metadata adapter. It does **not** prove GPU capture, fresh executed producers, coherent SAR history, or completed SAR. All addresses below are module-relative RVAs; object offsets are decimal bytes. No DCS calls or state mutations were used for this research.

## Pass ownership and layouts

The Inter.dll `visualizer` export points to smSceneManager; manager+1752 points to DCSSceneRenderer. Its embedded graph begins at renderer+2216. Graph+360/+368 delimit 384-byte nodes; node+8 is its pass. A pass has its index at+56 and graph pointer at+64. GraphicsCore render RVA 0x5DBB0 walks the ordered list at graph+1312/+1320, rather than assuming node-vector order.

| Pass | SceneRenderer vtable RVA | Owned data |
|---|---:|---|
| RadarOrthoPass | 0x52580 | Intensity handle+72; depth handle+88; RadarModule pointer+112; SceneRenderContext+120 |
| RadarShadowPass | 0x526E0 | Shadow texture handle+72; RadarModule pointer+136; contexts+144+1416×layer; active layer count int+4400 |
| RadarMainPass | 0x52790 | Intensity/depth/shadow/intermediate output handles+120/+136/+152/+168; RadarModule pointer+192; renderer radar world point double3+200 |

The depth-only alternative vtable is 0x52630; it is not an Ortho intensity producer. Reject ambiguous or missing producers for the initial adapter. Require all three passes to belong to one graph and their module pointers to agree. Ortho's closure starts at+112, **not** its context: the first closure word is the module pointer. Ortho draw wrapper 0x46DF0 calls 0x45200 with pass+112. Shadow wrapper 0x46E20 calls 0x45890 with pass+136. Shadow count must be 1..3; unused contexts need not contain valid data.

RadarModule owns intensity/depth/shadow handles at+16/+32/+48. Match these and the producing-pass handles to MainPass input descriptors. Each 16-byte handle stores its descriptor pointer in its second word. The side-effect-free portion of SceneRenderer 0x10B70 resolves descriptor+56 (signed int16 physical index); descriptor+80 bit 2 selects graph+864, otherwise graph+480. Physical entries have stride40 and texture owner at+8. Do not call 0x10B70 as a getter: it also clears resources on first use.

RadarModule initialization 0x46EA0 registers these three inputs as persistent (descriptor flags bit2), through descriptor pool graph+768 and physical pool graph+864. Each receives a separate physical entry. Require distinct owners and bounds-checked descriptor indices. Persistent allocation is not evidence that a texture was written this frame. MainPass output is an intermediate; establish the exact final native MFD owner through the copy chain below. A name lookup alone cannot establish input freshness.

### Corrected output identity: intermediate, overlay, final copy

The live read-only probe reached the expected camera/resource/order pairing but rejected the output name. MainPass output was `mfdLdrBuffer_1024x1024`, a 1024-square engine-format117 texture, rather than `mfd8`. The observed node sequence was MainPass11, MFDOverlayPass12, CopyPass13. This corrects the initial assumption that MainPass directly writes the indicator's named texture.

SceneRenderer MFD builder0x34260 registers the final output handle at0x344E3 using the MFD descriptor's original name (length a5+176, bytes a5+184). It separately registers `mfdLdrBuffer_%dx%d` at0x346CF, passes that intermediate to radar at0x347BE, overlays it at0x35146, then copies it into the final output at0x351FD. The intermediate name depends only on size and can be shared with later MFD rendering; its EndFrame contents must not be assumed to retain this radar's displayed pixels.

| Pass | Vtable module/RVA | Resource handles / other fields |
|---|---|---|
| MFDOverlayPass | SceneRenderer+0x51938 | Color+88 (descriptor+96); depth+72; copied SceneRenderContext starts+256 |
| CopyWithResolvePass | GraphicsCore+0xD8290 | Source+72 (descriptor+80); destination+88 (descriptor+96); CopyPass helper pointer+104; destination rectangle int4+112; source coordinates float4+128; integer option+144; float option+148 |

Both retain graph+64 and index+56. Overlay constructor0x34030 proves the color/depth mapping. GraphicsCore builder0x865C0 →0x84D70 →constructor0x84FB0 proves source/destination mapping. Slot19 is GraphicsCore0x86D90 for CopyPass, resolving those two handles and passing source then destination to `CopyPass::doCopy`. Overlay slot19 is SceneRenderer0x2DD30 →0x2AAF0.

Require one unambiguous ordered chain in the same graph: Main before its Overlay before its Copy; Main+176 == Overlay+96 == Copy+80 descriptor identity. Resolve Copy+96's destination descriptor, then verify the final backend owner is the intended `mfd8` texture. Keep intermediate and final owners separate. Do not simply accept any intermediate name; other MFDs and the main view also create CopyPass nodes. Establish that the selected copy consumes this producer's version of the shared intermediate, with no intervening overwrite, and retain the original radar input texture pairing independently.

## SceneRenderContext and reconstruction

SceneRenderer context builder 0x14FA0 establishes this 1416-byte layout:

| Offset | Type / meaning |
|---:|---|
| +132 | float4x4 view |
| +260 | float4x4 projection |
| +388 | float4x4 viewProjection = view × projection |
| +452 | float4x4 inverse viewProjection |
| +776 | double3 original renderer camera/radar world point |
| +800 | float3 camera point relative to render origin |
| +812 | float3 render origin |
| +920 | 496-byte FrameContext copy |
| +920 | uint32 renderer graph-build sequence |
| +928 | double original model time, GetModelTimeRaw domain |
| +1276 | float3 render origin copied from FrameContext+356 |

These CPU matrices use row-vector multiplication. For a paired depth pixel, multiply its D3D clip position `(x,y,depth,1)` by inverse viewProjection, divide xyz by w, then add the copied render origin. Validate finite values, inverse consistency and usable w. Texture-v/clip-y orientation must follow the native shader. Context+812 and+1276 should agree. MainPass+200 and Ortho context+776 originate from the same copied renderer input and should agree exactly.

The mod's NativeGroundVideo renderer camera includes a 30-metre forward clearance offset. Consequently this paired renderer point is **not** the physical aircraft antenna phase center. Preserve both meanings separately: use the renderer matrices/origin for scene reconstruction, and a time-aligned physical RF phase-center trajectory for any synthetic aperture phase model. Native range-dependent power and shadow geometry inherit the renderer point and require qualification if transferred to the physical RF model.

Shadow contexts contain each active layer's own viewProjection. Use the appropriate render origin when projecting a reconstructed world point; either prove origins equal or convert explicitly. The native shadow texture matrix is shadow viewProjection multiplied on the right by this row-major bias matrix:

```
 0.5  0    0  0
 0   -0.5  0  0
 0    0    1  0
 0.5  0.5  0  1
```

enlight update RVA 0x6530 applies this bias (constant at RVA0x9A000), retaining matrices at enlight+444+64×layer. Native shader submission transposes these into its GPU uniform storage. The pass contexts avoid dependence on mutable enlight state. Do not treat the transposed GPU inverse buffer at enlight+928 as an ordinary CPU row-major matrix.

## RF shadow sampling and raw scene values

Installed `Bazar/shaders/enlight/radar.fx` projects wpos with each shadow matrix, divides by w and samples the corresponding array layer with `SampleCmpLevelZero`, reference `saturate(smPos.z)`. It returns visibility1 for smPos.z<=0 and combines active cascades by minimum.

The comparison state is established by GraphicsVista `createSamplers` RVA0x2B8B0 → constructor0x2A290. Slot7 is created/bound at0x2A8AD..0x2A94D. Constant0x43E30 is `(2,4,4,4)` for filter/address modes; remaining description sets bias0, anisotropy1, comparison5, black border, minimum and maximum LOD0. dx11backend0x317E0 translates that description to:

- `D3D11_FILTER_COMPARISON_MIN_MAG_LINEAR_MIP_POINT` (0x94).
- U/V/W `BORDER` (4), border RGBA all0.
- `D3D11_COMPARISON_GREATER` (5), hence reversed-depth comparison.
- MipLODBias0, MaxAnisotropy1, MinLOD0, MaxLOD0.

The comparison returns lit when the reference depth is greater than sampled shadow depth, with bilinear filtering of comparison results. A scalar nearest-depth test is not equivalent. In particular, border depth0 generally compares lit for positive reference. Shader code adds no extra radar shadow comparison bias; preserve the native rasterized shadow image's existing behavior.

`model/functions/radar.hlsl` generates real-valued scene response using `enlight/radarFunc.hlsl::radarValue`, including projected area, estimated scattering/random power and range-dependent R^-4 weighting. Its output is not complex RF pulse history or a pure material coefficient. The later radar shader applies antenna/compensation/shadow operations. Do not apply range loss again without explicitly undoing and qualifying the native weighting; do not label this raw image an authenticated aircraft RF model.

## Original clock and bounded lifetime

Visualizer frame driver0x18FB50 calls `wTime::GetModelTimeRaw` at0x18FBE8 and stores the original double into DCSFrameDesc+8 at0x18FDD6. Preparse copies that descriptor through0x184640. SceneRenderer frame-context fill0x1F3F0 copies descriptor+8 into FrameContext+8; Ortho builder0x44450 copies the FrameContext into SceneRenderContext+920. Thus the original time is OrthoPass+1048 and ShadowPass+1072+1416×layer. The sequence is OrthoPass+1040 or ShadowPass+1064+1416×layer. FrameContext+0 is overwritten with renderer+1928's graph-build sequence, not a radar grant or aircraft image serial.

Require matching sequence and original raw time across Ortho and active shadow contexts. Keep that original time with later asynchronous copies. Receipt time is not observation time. Age should use the same raw clock domain; equality with ordinary GetModelTime or a custom NativeGroundVideo image serial is not established by this trace.

Visualizer render-thread loop0x185CA0 drains graphics commands through0x1A1A20 before calling render driver0x19C4F0. The drain locks manager+2552 and executes queued commands via0x19AD30. Preparse closure0x187AA0 can submit an asynchronous graph build at0x1881DD. Render driver waits that task counter through0x1A2540 at0x19C92B before rendering. SceneRenderer prepare0x29220 builds, collects and bakes the graph. Main render driver reaches renderBakedRenderGraph before calling0x194050, whose EndFrame call is at0x19418F. No next command drain or graph reset occurs between these steps in the traced path.

This supports copying bounded metadata in that EndFrame phase. It does not authorize retaining pass pointers afterward or reading them from an independent worker. GraphicsCore reset0x5E390 destroys graph nodes on every reset; default reset(mode0) retains persistent texture storage, while mode3 explicitly releases persistent pools. The next frame may rebuild after the hook returns. Keep GPU resource ownership and asynchronous completion separate from these temporary pass pointers.

The execution dispatch chain is also identified: the GraphicsCore command-list path0x4F570 calls0x58880 at0x4F780; the immediate path uses0x58880 directly. That function invokes pass vtable slot18 at0x58FD5. BaseRenderingPass::execute0x58850 constructs the graph/pass-index context and invokes slot19. Raw SceneRenderer vtable reads confirm slot19 targets0x46DF0 (Ortho),0x46E20 (Shadow), and0x46E00 (Main). Their draw bodies are0x45200,0x45890 and0x45460 respectively. IDA incorrectly names0x45460 `_setlocale_set_cat`; the wrapper's raw tail-jump displacement confirms its address. The dispatch calls are unconditional within those paths, but membership and ordering in the live graph's executed list still need validation. Draw bodies can encounter empty object collections; invocation does not prove nonempty scene returns.

## Remaining live qualification

1. Prove current ordered execution/culling state for the three producer passes, exact output owner and unchanged metadata during the hook. Structural pairing alone does not prove writes occurred.
2. Verify physical texture formats, dimensions, layer counts, backend types and SRV/resource identity; verify the output corresponds to the intended NativeGroundVideo request using its original time/pose, not its current receipt stamp.
3. Validate depth reconstruction and shadow visibility against native scene samples, including empty/background pixels, near-plane cases, origin shifts and borders. Confirm the captured resource uses the documented slot7 contract in the live radar path.
4. Submit GPU copies only in a qualified render phase, preserve paired resources and metadata until completion, and reject stale/ambiguous frames. Metadata observation is neither capture nor completed SAR.

Evidence JSON is outside the repo in `../F22-Build/sar-mcp-20261030/metadata-*.json`. Principal records: `scene-context`, `scene-context-asm`, `shadow-ctor`, `shadow-draw-wrapper`, `shadow-draw-correct`, `shadow-bias`, `framecontext-fill`, `frame-driver`, `sampler-defaults`, `shadow-sampler-constants`, `sampler-create-0x1800317e0`, `radar-resources`, `graph-resource-create`, `graph-reset-lifetimes`, `frame-lifetime-driver`, `driver-caller-0x180185ca0`, `lifetime-sync-0x1801a1a20`, `lifetime-sync-0x1801a2540`, and `graphics-command-drain`. All names in this list have the `metadata-` prefix.

Execution evidence adds `metadata-slot19-{ortho,shadow,main}`, `metadata-main-draw-wrapper`, `metadata-main-draw-tailjump`, and the parent research records `sar-graph-execute*` / `sar-basepass-execute*`.

Output-chain evidence adds `metadata-mfd-passes`, `metadata-overlay-builder`, `metadata-overlay-ctor`, `metadata-copy-resolve-builder`, `metadata-copy-pass-add`, `metadata-copy-pass-ctor`, `metadata-copy-pass-vtable`, `metadata-{copy,overlay}-slot19`, and `metadata-{copy,overlay}-draw-wrapper`. Parent live evidence is `../F22-Build/sar-phase-20261030/mfd-live-passes.json` and the paired observer log; those observations do not establish completed capture.

## Exact owned-camera provenance and self-shadow limit

Current Visualizer producer is RVA0xBC470 (the older research address0x8FCE0 does not identify this function in this build). It obtains a camera copy through0xBD5E0. Camera copy0xBB110 copies position float components at+608/+612/+616 bit-for-bit at0xBB3FE/0xBB40C/0xBB41A. Producer0xBC78A..0xBC7B3 converts those three float components to double and writes DCSMFDDesc RadarParams+280/+288/+296. The independent double point callback is stored at copied-camera+784 and desc+104..120; it is not the radar world point. Exact request correlation must therefore compare the native Main+200 double3 against the exact emitted camera float3 promoted to double, not against the original unquantized View double3 and not against an arbitrary epsilon. This quantization is rendering provenance, not physical SAR trajectory precision.

The present owned camera has a documented 30 m renderer-only forward clearance. Earlier live A/B evidence in `docs/resources/research/AG_NATIVE_REBUILD_2026-10-26.md` showed12 m collapsing the image and30 m restoring it. That test supports a self-shadow workaround; it does not establish an F-22 antenna position. Retain the physical phase-center trajectory separately. Shadow visibility from the displaced renderer point is not yet qualified as physical RF-origin visibility.

Read-only native predicate inspection has not established an ownship exclusion control through the owned indicator:

- Shadow collector0x46220 uses collection type14 with a captureless predicate, then type39 without that predicate. Predicate vtable0x528B0 invokes0x45EB0: it accepts when the sum of squared double OBB fields3..5 is at least25. It reads neither object identity nor relative camera position.
- Ortho predicate vtable0x52878 invokes0x45DE0. It requires the corresponding OBB sum to be at least4, then bounds the length of the supplied relative-position float3 by its captured float2 interval. Increasing this range minimum cannot remove the same object from the separate shadow collection.
- Radar context construction0x44450 passes zero for the argument stored at SceneRenderContext+868 in both Ortho and Shadow contexts. Ordinary viewport construction0x2F190 passes the first qword of its viewport input instead. The zero field is not an evidenced configurable ownship-exclusion flag.
- Visualizer imports `SceneBase::updateVisibilityGroup` and invokes it via0x16A960 / queued callback0x193E40. Those calls operate on native scene groups with viewport-tag lists. The traced radar producer does not forward an owned-indicator exclusion identity into that mechanism. Changing global groups or replacing all shadow occlusion would not establish a safe scoped seam.

No assertion about native FA-18 self-shadow treatment follows from these traces. A complete solution still needs an evidenced per-radar-view ownship exclusion (including collection/provider semantics and lifetime), or an independently qualified physical-origin visibility source. A relocated phase center or an unqualified relocated shadow field cannot silently satisfy that requirement.

Additional evidence: `metadata-provenance-current-mfd`, `metadata-provenance-camera-provider`, `metadata-ownship-0x1800bb110`, `metadata-exclusion-0x180045eb0`, `metadata-ortho-predicate-body`, `metadata-ownship-0x18016a960`, `metadata-ownship-0x180193e40`, `metadata-context-tag-viewport-init` in the external MCP evidence folder.

## Scene.dll visibility follow-up and clock proof

The current Scene.dll was opened read-only in IDA through its MCP on port13345; SHA256 `b254624ee6f436af8a5aaaeb34ed27114561c6bce24425f6ad02b7dbaa84ba0d`. The actual visibility key is **CollectionInfo+1680, a 4-byte ViewportTag**. Radar Ortho assigns700; Shadow assigns800. Earlier working descriptions of these constants as priorities were incorrect. They are hardcoded in radar collection construction, shared across radar modules, and do not inherit the owned indicator's final texture name or display identity.

Scene0x234B0 tests a visibility record's enabled byte+0, optional inherited group byte+88 (`0xff` means none), tag array at+40 with count+48, and allow/deny mode+92. Object collection0x10770 and0xC800 looks up each native object pointer in the scene's visibility map, checks that record against CollectionInfo+1680, then invokes any collection OBB predicate. `setVisibilityGroup`0x25100 stores the 4-byte tag list; `updateVisibilityGroup`0x26A50 adds/removes tags through0x120C0/0x121A0. Thus excluding ownship by tag800 would modify scene-owned visibility state for the shared radar-shadow tag, rather than selecting only our owned indicator. No safe own-camera/owned-viewport exclusion seam was found. SceneRenderContext+868 is not this visibility key; it is an independent qword copied from the viewport geometry input, adjacent to dimensions+860. Its complete semantic interpretation remains unqualified and must not be used as an exclusion flag.

Scene evidence: `metadata-scene-0x180025100`, `metadata-scene-0x180026a50`, `metadata-scene-visibility-test`, `metadata-scene-visibility-use-0x180010770`, `metadata-scene-visibility-use-0x18000c800`, and `metadata-shadowpass-builder`. All are external JSON in the established MCP evidence folder.

World.dll was opened read-only in IDA through port13346; SHA256 `80f5bb2f83db6c5023727ff5097ca98a4069ddc767a1881638fc81353b310793`. GetModelTime0/GetModelTime/GetModelTimeRaw at RVAs0x6DF0/0x6E00/0x6E10 directly read separate doubles at0x10790/0x10780/0x10788. SetModelTime0 is an absolute-time base; it is not an offset needed to convert raw elapsed model time into ordinary elapsed model time.

`wTime::SetModelTime`0x4ED0 implements exactly:

```text
s = t * 1000.0
f = floor(s)
modelTimeRaw = t
modelTime = (f + (s - f > 0.000001 ? 1.0 : 0.0)) / 1000.0
```

This is upward millisecond quantization with the native1e-6 tolerance in the multiplied domain. For example, raw17.0850717198 maps to regular17.086. `DoActionsUntil`0x4840 quantizes its target with the same expression, processes activities, then writes `modelTimeRaw = min(input, quantizedTarget)` at0x49DC. It raises ordinary modelTime to the quantized target only when that target is larger; activity dispatch can temporarily expose an activity's scheduled model time. The getters are separate loads, not an atomic paired snapshot. Do not treat the formula as proof that independently sampled clocks belong to one frame or use an arbitrary constant offset. Correlation should validate a bounded clock pair at the owned callback, preserve the original raw scene stamp, and separately prove the request/frame/grant relationship. Raw-to-regular quantization is many-to-one; a quantized timestamp alone is not unique ownership.

Clock evidence: `metadata-world-database`, `metadata-domain-13346-0x180006df0`, `metadata-domain-13346-0x180006e00`, `metadata-domain-13346-0x180006e10`, `metadata-world-clock-set-0x180004ed0`, and `metadata-world-clock-set-0x180004850`.

Fresh MCP checks during production joining reconfirm the exact export labels and
the formula: `metadata-join-model-get`, `metadata-join-raw-get`,
`metadata-join-set-current`, and `metadata-join-actions-current`. A fresh
Visualizer frame-driver decompilation (`metadata-join-frame-driver-current`)
contains GetModelTimeRaw and GetModelTime0 reads, but no ordinary GetModelTime
read paired with the scene frame. The complete SceneRenderer FrameContext
fill (`metadata-join-frame-context-current`) supplies its time only from
descriptor+8. Other copied doubles represent transforms, lighting and sun
data; no additional paired regular-model scene timestamp was identified.
`Snapshot.source_time` belongs to the owned camera pose and may be held; it is
not the native scene's observation time. A bounded clock pair collected at
scene observation must independently qualify the native raw stamp before
joining that frame to RF/NAV model times. EndFrame measurements are necessary
to establish whether that callback sees the original frame raw time inside
its current getter bracket. If the frame predates that bracket, rejecting it
is correct; neither camera time nor current callback time repairs the join.

The subsequent live test rejected all eight simultaneous brackets. Further
World tracing establishes a different usable contract, without historical
getter reconstruction. `metadata-join-activity-dispatch` shows activity node
time+32 loaded at0x4182, copied directly to ordinary modelTime at0x42DA, then
the activity called at0x4505. Raw is not rewritten there. All raw global
xrefs (`metadata-join-raw-writes`) identify only Clear, SetModelTime and
DoActionsUntil as in-module writers; the corresponding ordinary writes also
include activity dispatch. Clear writes raw zero at0x4007 and ordinary zero
at0x4040 (`metadata-join-clear-clock`). GetAbsoluteModelTime0x6DD0 returns
ordinary+modelTime0 (`metadata-join-absolute-clock`). These paths establish
one elapsed coordinate for raw scene time and scheduled activity time,
despite their different simultaneous values while processing activities.

The production planner therefore explicitly adopts the qualified current-host
common-elapsed policy. It retains original frame.raw and uses
`max(raw, q(raw))` only as a conservative causal upper bound (up to1 ms),
not as a claimed historical ordinary getter reading. Present clock pairs
check monotonic lifecycle/order; they are never labeled historical samples.
Image/clock/renderer/bridge epochs and monotonic original frame times remain
independent guards. Original raw time determines maximum source age; the
upper bound determines whether visibility could precede an RF pulse. See
[the collection input contract](COLLECTION-INPUT-20261030.md). The earlier
strict-bracket rejection is retained as evidence of why simultaneous
pairing at EndFrame is unsuitable, not as a second operational clock path.

## Exact depth and response conventions

For source pixel(x,y), use texel centers `u=(x+0.5)/width`, `v=(y+0.5)/height`, clip coordinates `(2u-1,1-2v,d,1)`, and the captured inverse viewProjection. Divide the resulting homogeneous vector by w, then add the captured render origin to obtain world coordinates. **Do not invert d or convert it to[-1,1]**: the captured matrix already contains native reversed depth. `radar.fx::PS_SOURCE` performs this same multiplication and homogeneous divide. Reject invalid/background observations according to qualified clear/depth rules rather than interpreting an uncovered texel as a surface.

Enlight0x6530 constructs the Ortho projection at+316 with z coefficients `P22 = float(-1/11000)` (bits0xb8bea672) and `P32 = float(1/11)` (bits0x3dba2e8c), with clip w=1. Its view-space z is `(d-P32)/P22`. The shadow perspective projection uses `P22=1/(1-F)`, `P32=-F*P22`, `P23=1`, `P33=0`; its view-space z is `P32/(d-P22)`, mapping near distance1 to depth1 and far distanceF to depth0. Use actual copied matrices in implementation; these expressions explain their convention and are not permission to reconstruct changing F from a guessed radar range.

A response normalization correction matters: `radarPhisicalValue` contains an explicit R^-4 factor, but both `radarValue` and `radarCornerReflector` pass the kilometre range R as the area-like argument S **as well as** the range argument. For nonnegative material m, their exact algebra is:

```text
Rkm = length(radarPos - wpos) * 0.001
c = max(dot(normalize(radarPos - wpos), normal), 0)
p = 17.5 * m * c * sqrt(-2*log(rnd)) / Rkm^3
```

The shader does not normalize the supplied normal here. Randomness is deterministic from world position and clamped to[0.001,0.999]. Model surfaces use `uipo[4][1] = 0.001`; the separate corner-reflector shader uses m=0.2*intensity with an upward normal. The later `radar.fx` source stage multiplies by a vertical pattern, then by `Rflat_km^3 / Vflat.y` for ideal flat-ground compensation, then by shadow visibility. Raw source intensity therefore already contains range/incidence/scattering choices; it is neither a clean material coefficient nor a complex RF voltage. A new processor must not blindly add another R^-4 loss or claim an authenticated physical normalization. Terrain/material-specific producers require their own qualification.

Projection evidence is `followup-enlight-update.json` (0x6F51..0x6FB9 and0x72E2..0x7324). Response evidence is the installed `D:\DCS\Bazar\shaders\enlight\radarFunc.hlsl`, `model\functions\radar.hlsl`, and `enlight\radar.fx`, read on2026-10-30.
