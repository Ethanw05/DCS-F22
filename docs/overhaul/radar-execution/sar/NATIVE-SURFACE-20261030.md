# SAR cockpit surface: current-host MCP findings

30 October 2026. Read-only IDA MCP analysis of the installed DCS
2.9.31.29434 binaries establishes a concrete candidate for the first SAR
integration step. It does **not** qualify an operational image surface or SAR.
No simulator binary, installed mod, native callback or GPU resource was changed.

The route is: native named render target → existing cockpit material texture
binding → bounded publication at the renderer's frame callback. The current
MAP/DBS output remains independent. No second renderer is required by this route.

## 1. Texture creation and registration

`dx11backend!DX11Renderer::createRenderTarget`, RVA `0x14650`, delegates to its
texture manager at renderer offset `0x58`. The wrapper uses a hidden return
buffer for the native intrusive pointer: RCX is renderer, RDX is return storage,
R8 is the descriptor, R9 is the owner/debug string. It is not a C function that
returns an `ID3D11Texture2D*` directly.

The descriptor adapter at RVA `0x38ED0` copies the first 44 bytes and converts
the name pointer at `+0x30` into an owned native string. Its 2D creator is RVA
`0x3A120`. That creator constructs the D3D11 texture description, then calls
RVA `0x44920` to dispatch creation to the native device or device wrapper.

| Descriptor offset | Meaning supported by this trace |
| --- | --- |
| `0x00`, `0x04` | Width and height |
| `0x08` | Depth/array size; the 2D path asserts a maximum of 2048 |
| `0x0C` | Mip levels |
| `0x10` | Engine format; value 21 converts to DXGI value 28, RGBA8 UNORM |
| `0x14`, `0x18` | Semantics not established; both zero in the inspected screen-buffer construction |
| `0x1C` | Engine usage; 0 selects D3D11 DEFAULT in the inspected 2D creator |
| `0x20` | Type; 0 dispatches 1D, 1 dispatches 2D, 2 dispatches 3D; type 4 is handled as a cube by the 2D creator |
| `0x24` | Flags: bit 0 adds D3D render-target binding; shader-resource binding is added when bit 1 is clear and the resource is not staging |
| `0x28` | MSAA enum; zero is the off case |
| `0x30` | Texture name pointer at the external creation boundary |

These are observed implementation fields, not a recovered public SDK header.
Zero-initialize the whole candidate 56-byte external structure, and validate the
returned native description before use. SDK 10.0.26100.0 `dxgiformat.h` and
`d3d11.h` independently confirm the DXGI/D3D numeric interpretations above.
The engine's format enum is different from DXGI: passing 28 as the engine format
would select a different format.

Successful creation reaches RVA `0x409B0`, which inserts the texture into one
of the manager's name maps according to its render-target flags. The normal
texture loader, RVA `0x3F980`, searches both of these maps before starting disk
loading. `getRenderTargetInternal` at RVA `0x162B0` also reaches the manager's
name lookup at RVA `0x3DCB0`.

**Ordering matters:** create/register the uniquely named resource before asking
the material loader for it. A premature name lookup can enter the file-loading
path. Reusing an existing unrelated name can return its cached resource rather
than the requested new descriptor. Initial registration, cockpit material
creation and device-reset rebinding therefore need a live ordering test.

The returned object retains native reference counting at object `+8`. Its
release virtual is slot 15; for a render target it reaches RVA `0x477A0` and
manager removal/destruction at RVA `0x3BC70`. It must not be deleted with the mod's
allocator or treated as a COM object. Slot 1 returns the native descriptor;
slot 2 reaches the underlying graphics resource getter at RVA `0x47C00`.
That getter contains lazy/resource-specific paths, so arbitrary objects and
unqualified threads must not call it. Hold the native owner for the entire
borrowed-resource lifetime.

## 2. Cockpit material path

`CockpitBase!ccDrawable::initMaterials` at RVA `0x462CE0` consumes the Lua
`textures` table and calls `ConstructNamelessTexMaterial` at RVA `0x4EA8C0`.
`ConstructMaterialEx` at RVA `0x4EA600` obtains the material interface and selects
its texture binding operation.

`GraphicsVista!CustomMaterial_Impl::SetRenderTexture(int, const char*)` at RVA
`0x130E0` loads through `RenderAPI::pTexMan` virtual slot 3. The actual backend
slot is `DX11TextureManager::loadTexture`, RVA `0x3F980`, whose existing-name
lookup is described above. `GraphicsVista::Renderer::initialize` assigns
`pTexMan` from the active renderer's texture-manager interface.

This connects the native name registry and material API in the inspected
implementation. The exact indicator material instance, visible calibration
pixels, orientation, alpha, filtering, VR eyes and rebinding remain untested.
A native call graph is not a screenshot or a live material-binding result.

## 3. Existing renderer callbacks

`GraphicsCore` exports registration, unregistration and firing functions at
RVAs `0xBE7D0`, `0xBE920`, `0xBE530`. This is an existing host facility.
`CockpitBase::ccArcadeRadar` registers its `commonOverlayData` at event 4,
priority -1, and unregisters it in destruction. That is an ownership example;
event 4 is a parse callback, not evidence that GPU writes belong there.

The dispatcher and `GraphicsVista::Renderer` callers establish:

| Event value | Callback vtable slot | Observed caller/position |
| --- | --- | --- |
| 0 | 1 | Renderer initialization completion; call site `0x2C97A` |
| 1 | 2 | Uninitialization before graphics-plugin unload; call site `0x2D39E` |
| 2 | 3 | Dispatcher branch exists; caller meaning not recovered in this slice |
| 3 | 4 | `Renderer::Update`, RVA `0x2B6C0` |
| 4 | 9 | `Renderer::OnParseCallback`, RVA `0x2B670` |
| 5 | 5 | `Renderer::BeginFrame`, RVA `0x2B350`, after backend begin-frame |
| 6 | 6 | `Renderer::EndFrame`, RVA `0x2B4C0`, before backend end-frame |
| 7 | 8 | `Renderer::EndParse`, RVA `0x2B520` |
| 8 | 7 | `Renderer::BeginParse`, RVA `0x2B3A0` |

Event 9 is a registration selector for all event lists, not a fired event.
Registration deduplicates an object within a list. Inspection did not establish
a synchronization barrier around registration, firing and unregistration;
unregistration alone must not be assumed to wait for an in-flight callback.

In the inspected Visualizer path at RVA `0x19C4F0`, BeginParse and EndParse
precede BeginFrame; BeginFrame at call site `0x19CE34` precedes calls to
`renderBakedRenderGraph`. Thus event 5 is the strongest current candidate for
publishing a completed separate texture before draw. The active in-flight path,
actual thread, immediate-context ownership, once-per-frame behavior and VR
ordering still require measurement. Do not infer those from function names.

## Next complete experiment

1. Add an explicitly enabled diagnostic to the existing graphics owner that
   records bounded callback counts, thread IDs, device/context identity and
   lifecycle transitions. Do no GPU work during this observation stage.
2. After confirming the active phase and teardown order, create two uniquely
   named 256×256 RGBA8 surfaces through the native API. Validate descriptors,
   shader-resource availability and distinct identity. Register before material
   binding; resolve reset/re-slot ordering explicitly.
3. Publish a recognizable asymmetric calibration pattern, bind it through a
   diagnostic cockpit material, and verify orientation, both images, switching,
   mission exit/re-entry and device replacement. Avoid callback allocation,
   blocking readback, a second renderer or modifying `mfd8`.
4. Only after this surface test passes, connect the SAR processor and separately
   qualify matching scene radiance/depth/visibility inputs and radar collection.

The native image surface is now specified enough to design that diagnostic;
it is not yet cleared for ordinary gameplay. Paired scene capture, coherent
radar grants, full-footprint performance and actual SAR imagery remain open.

## Evidence

[Manifest](NATIVE-SURFACE-20261030.json) pins all five installed binaries,
read-only MCP requests/responses and the local SDK reference hashes. Raw
decompilations and databases are in `F22-Build/sar-mcp-20261030/`; existing
dx11backend and CockpitBase databases were reused. Every request used the local
IDA MCP `/mcp` endpoint. There were no debugger writes, binary patches or
runtime calls into the simulator. No new flight test is claimed by this note.
