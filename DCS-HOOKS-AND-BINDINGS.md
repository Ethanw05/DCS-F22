# DCS hooks and bindings

This is the maintenance map for the F-22's interfaces with DCS. Start here after a DCS update: identify the affected owner, compare its DLL exports and private ABI, then test its lifecycle and aircraft behavior.

Inventory date: **2026-10-30T21:43:21-06:00**. DCS on disk: **2.9.31.29434, Windows x64**. Source baseline: `c709acafa8e91df0da92aefc3ee299487a3bd963` on `main`, **including working-tree changes**. SAR and ground-video files were being edited during this inventory; their entries describe the captured source, not a completed or installed build. File hashes below identify the snapshot.

The native export index contains **264 literal binding references (206 distinct names) across 20 files**. Repeated names are listed under every owner that binds them. It includes exported functions, exported data and vtable identities. A `GetProcAddress` binding is not necessarily a replacement hook.

This is a developer document. It does not change the aircraft installation, saved controls or diagnostic hooks. Export presence was checked against DLLs on disk; no DCS runtime qualification was performed for this inventory.

## DCS 2.9.33.31054 compatibility

The December update relinked all 16 DCS DLLs; `bin` and `bin-mt` are identical. All 194 decorated names the EFM binds are still exported. Each owner gained a 2.9.33 profile entry after these checks on the installed images:

| Area | Finding for 2.9.33.31054 |
|---|---|
| CockpitBase | Stamp `0x6b127d35`, size unchanged. malloc/free IAT `0x5384a0 / 0x538490`, MLWS contact table `0x556898` → `0x423c20`, avIRSensor constructor `0x41f000` (hash `0xe8ac4b123662cd1d`) and object lookup `0x2fe400` (hash `0x51418c51962d3af8`) are byte-identical to 2.9.32. The reviewed Lua-device and responder routines are unchanged. |
| WorldGeneral | Stamp `0x6b187974`, image shrank to `0x1266000`. ECM table `0x1f06c8`, slots 1/4 `0x80c70 / 0x80c60`, presence, velocity (slot 38) and own-object (slot 40) routines are unchanged. **IFF moved:** query `0x11e390` (same 16-byte prefix), registration `0x11e480`, service table `0x1fcc18`, singleton `0x293ae0` (from `getInstance`). [NativeIFF.cpp](EFM/source/NativeIFF.cpp) now keeps query and registration RVAs per build. |
| edObjects / World | Search/segment/visit routines unchanged; `viObjectManager_Implement` slots 19/20/24 are `0xc340 / 0xc170 / 0xcae0`. Model clock unchanged. |
| wRadio / EDCore | `wMessage` deleter still `0x3f4e0`. The game's own allocation sites still use 0x28 status, 0x340 terminal and 0x2b8 transceiver storage. |
| Inter | Stamp `0x6b127b25`, size `0xe5b000`. CockpitBase still calls the command-dialogs panel at table offset `0x48`. |
| Graphics | GraphicsVista `Camera` constructor writes up to `+0x308`, inside the 784-byte storage. dx11backend `0x6b127b27` / Renderer `0x6b127b19` added to the GPU probe. |
| Weapons | Weapons `0x6b127be7`, WeaponsBase `0x6b127bab`. `paired_weapon_build` makes 2.9.32 and later cockpits accept only their own Weapons/WeaponsBase images. |

A diagnostic build of the current owners ran every binding initializer against the installed DLLs in a separate process: air radar, ground sensor, ground video, contact identity, IFF, IRST, datalink, Sidewinder, MWS, radios, navigation, cannon sight and bomb sight all resolved. Release CTest passed 48/48. In-mission behaviour still needs a flight.

### Stored ground-map picture (SAR) on 2.9.33.31054

The stored-map path is qualified for **2.9.33.31054 only**; every entry below fails closed on another build with a status/reason code and never patches a game object. The facts were re-derived statically from the installed DLLs (PE parse + disassembly, no DLL loaded) on 2026-12-10. Nothing here has run in the simulator yet.

| Owner | Game interface | Check before use | Verified statically |
|---|---|---|---|
| [SarGraphics.cpp](EFM/source/SarGraphics.cpp) | Six-module profile: EDCore `0x6b127b0b/0xaad000`, GraphicsCore `0x6b127b49/0x12a000`, dx11backend `0x6b127b27/0x199000`, Renderer `0x6b127b19/0x1f000`, GraphicsVista `0x6b127b50/0x62000`, CockpitBase `0x6b127d35/0x68e000` | Stamp + image size of all six, else status 11 (10 while a module is not loaded yet); a missing export is status 12 | Stamps and sizes match the files in `D:\DCS\bin` |
| SarGraphics.cpp | GraphicsCore `Graphics::RendererCallback` table **0xdb1d8** (RTTI pointer at **0xdb1d0** = **0xe42f8**): slot 0 deleting destructor **0xbe490**, slots 1-9 the shared no-op **0x1a60** (`ret`). `registerRendererCallback(cb, event, priority)` export **0xbe7c0** | The 11 copied entries must equal exactly those values (status 13). Our observer owns a private copy with slots 2 and 5 replaced; registered for events 1 and 5 with priority -1. Registration only: no game table is written | Table contents, RTTI name and the `fireRendererCallbacks` (**0xbe520**) jump table: event 0-8 call slots 1,2,3,4,9,5,6,8,7, so event 1 -> slot 2 (renderer shutdown) and event 5 -> slot 5 (frame start). The event meanings come from the 2.9.31 flight tests |
| SarGraphics.cpp | dx11backend `DX11Renderer::createRenderTarget` export **0x14650** (forwards to **0x38ed0**: copies 44 descriptor bytes, name pointer at +0x30); `getRenderTargetInternal` export **0x162b0** | Render thread only (`isActive` && `inRenderThread`), `pRenderApi` object's vtable must be the exported `DX11Renderer` table (GroundVideoProbe::acquire) | Export RVAs, descriptor size 56 / name offset 48 |
| SarGraphics.cpp | Texture owner: `DX11RenderTarget` table **0xb2808** or `DX11Texture` table **0xb7140**; slot 2 = **0x47c00** (returns the `ID3D11Resource*` at +0x88), slot 15 = **0x477a0** (release at count zero); intrusive count at +8 | Table, slot 2 and slot 15 identity, readable +0x88, then `QueryInterface(ID3D11Texture2D)` and a description check (1024x1024 RGBA8, one mip, default usage, shader resource, same device), else status 16/17/20 | Both tables by RTTI name, both slots, the +0x88 read |
| SarGraphics.cpp | CockpitBase `ccDrawable::find_material` export **0x463300** (FNV-1a lookup of an `ed::string`; returns a counted `MaterialPtr`); GraphicsVista `MaterialPtr::release` export **0x1cad0** | Result must be readable; released in the same call, only the address is remembered | Export RVAs; string layout (16 inline bytes, size at +0x10, capacity at +0x18) from the disassembly |
| SarGraphics.cpp | GraphicsVista `ILSMaterial` (anonymous namespace): primary table **0x42298**, slot 3 = **0x1a400** (`this + 0x18`); custom interface table **0x422e0**, slot 10 = **0x164a0** `SetRenderTexture(int, const char*)` | Slot 3, custom table and slot 10 identity (binding failure 2/3). Not the exported `CustomMaterial_Impl::SetRenderTexture` (0x130e0) | Tables by RTTI name and slots. 0x164a0 stores the name for a not-yet-initialised material (flag at +0x78) and calls 0x165f0 for an initialised one, so a hidden material picks the texture up when it loads |
| [GroundVideoSar.h](EFM/source/GroundVideoSar.h) | Game render targets `RadarOrtho` (R32G32 float) and `RadarOrthoDepth` (32-bit float), 512x512, fetched by name through `getRenderTargetInternal` | GroundVideoProbe::acquire (dx11backend + Renderer stamps, renderer vtable identity), render thread or the engine's own D3D multithread lock, format/size/sample-count check, staging copy, non-blocking `Map`; refusal codes 1-8 | Export present; names and formats are from the 2.9.33 capture analysis |
| [SarSceneHost.h](EFM/source/SarSceneHost.h) | Terrain: `globalLand` (WorldGeneral **0x28ed10**) slot 13 vertical ray. Units: `viObjectManager::instance` (edObjects **0x3fe48**) slot 20 box search; scene slots 1/6, registered slot 7, unit slot 38 (velocity), type text at unit+296; `MovingObject` exports `GetPoint` **0x83840**, `Type` **0x83c20**, `IsDead` **0x83880**, `IsFlag` **0x838a0**, `Position` **0x4b210**; `cockpit::c_LA` **0x4f40c0** | Last (2.9.33) `GroundSensorHostProfile` only: CockpitBase, edObjects, World, WorldGeneral, GraphicsVista stamps, else reason 2; every virtual target must be committed executable memory; ray and box search run inside a fault handler (reason 4, latched); results range-checked | Export RVAs and module stamps. Slots are the ones NativeGroundSensor / NativeAesaRadar already use on this build |

Depth model (one place: `SarScene::height_from_depth`): `height = camera_y + 1000 - 11000 * depth`. Footprint of one tile: a square of side `far - near` starting `near` ahead of the camera along its horizontal look direction, 512 px. Intensity carries an R^-3 falloff: `SarScene::compensate` multiplies by `R_km^3 / sin(depression)`.

Threads: the simulation update (`SarNative::update`) owns the parameter protocol and never waits; the cockpit device clock answers at most 96 terrain rays per update and one unit search per request; the engine's render thread copies the two targets and uploads finished images (`UpdateSubresource`, 4 MB, once per map); one below-normal worker thread ([SarWorker.h](EFM/source/SarWorker.h)), created on first use and joined by `SarNative::reset`, does every pixel loop.

Cockpit parameters (SAR-CONTRACT): `F22_SAR_REQ_*`, `F22_SAR_CANCEL_SEQ`, `F22_SAR_RUNWAYS` (text, `n,e,heading_deg,length_m,width_m;...`, at most 8, read when a request is accepted) in; `F22_SAR_STATE/PROGRESS/DONE_SEQ/FAIL_REASON/NATIVE_READY`, `F22_SAR_MAP_<0..3>_*`, `F22_SAR_QRY_*` and `F22_SAR_DIAG_*` out. Materials `F22SAR0..3` are declared in [materials.lua](Cockpit/Scripts/materials.lua).

## DCS 2.9.32.30490 compatibility

The November update changed all 16 DCS DLLs in the October inventory. The 206 recorded module and export pairs are present, and 155 moved. The DLL snapshot below remains the October baseline.

| Area | Source status for 2.9.32.30490 |
|---|---|
| [TACAN and ILS](EFM/source/NativeNavigationHost.h) | The additional profile uses the current CRT import slots. The native object sizes, receiver subobjects and context pointer still match. The mapped PE is accepted and the allocator fixture checks both versions. |
| [COM and intercom](EFM/source/NativeRadiosHost.h) | The additional profile joins the inspected CockpitBase, wRadio and Inter builds. The electrical and communicator subobjects, menu call and voice-message lifetime checks were compared with the installed binaries. |
| [Missile warning](EFM/source/NativeMWS.cpp) | The new profile matches the cockpit contact type, native CRT imports and warning-slot layout. The contact and publication fixtures pass for the existing behavior. |
| [BombSight](EFM/source/NativeAGWeapons.cpp) and [CannonSight](EFM/source/NativeGunSight.cpp) | The existing game solver adapters accept the matched new DLLs. The native object storage, published bindings and inputs were checked against the installed binaries. The software tests reject mixed module versions. |
| [Ground-video renderer](EFM/source/GroundVideoHostProfile.h) | The standalone renderer adapter accepts the new five-DLL bundle. The indicator methods, render target and camera fields match. The optional API and profile tests pass. Live imagery still requires the radar scene feed. |
| [Air radar](EFM/source/AesaHostProfile.h) | The four-module bundle uses the WorldGeneral ECM table at `0x1f06c8`. Its constructor stores the owner at +8 and double strength at +16. Slots 1 and 4 still resolve to `0x80c70` and `0x80c60`. These were inspected after normal DLL initialization in a separate process. |
| Ground sensor | The scene checks now admit the matched GraphicsVista, CockpitBase, edObjects, World and WorldGeneral images. The clip-volume and segment queries retain their separate callback contracts. |
| IFF | The borrowed service moved to WorldGeneral global `0x293ac0` with table `0x1fcc40`. Query and registration remain at `0x11df80` and `0x11e070`. The adapter checks service identity before using either call. |
| IRST | The exported avIRSensor constructor moved to CockpitBase `0x41f000`. Its 64-byte FNV-1a signature is `0xe8ac4b123662cd1d`. The adapter checks that signature and the CockpitBase, WorldGeneral and World versions together. |
| Contact identity and stores | The shared lookup moved to CockpitBase `0x2fe400`. Its 49-byte signature is `0x51418c51962d3af8`. The payload call site still dispatches slot 50. The stores adapter pairs the current cockpit with the current Weapons image. The time-of-flight estimator checks the WeaponsBase version independently. |
| Datalink | The adapter matches CockpitBase, wRadio, WorldGeneral, edCore and World together and checks the shared lookup before use. The native terminal, transceiver and status allocations remain 0x340, 0x2b8 and 0x28 bytes. |
| Optional GPU readback | The diagnostic accepts the current dx11backend and Renderer pair and checks the concrete renderer table before reading a target. |

In 2.9.32.30490, the edObjects manager's slots 20 and 24 resolve to `0xc170` and `0xcae0`. Search takes a 24-byte float box, a mask and a by-value callable. Segment takes two three-double endpoints, a mask and the same callable type. Both invoke traversal synchronously and destroy the incoming callable before returning an integer. Keep scene references within the callback. The CockpitBase Lua device still uses slot 6 for update and slot 0 for FinalRelease. The host stores its borrowed responder pointer at cockpit context +256. World supplies the double model clock. The October comparison is recorded in commit `55224a2`.

Detect It Easy identified VMProtect on WorldGeneral and Inter among the 16 current DCS DLLs. The October record in `55224a2` describes an emulator-produced snapshot. For this build, normal Windows DLL initialization in a separate process exposed the interface code needed for comparison. CockpitBase, edObjects and World supplied file-backed code.

A diagnostic build ran the mod's own binding initializers against the installed DLLs in a separate process. Air radar, ground sensor, ground video, contact identity, IFF, IRST, datalink, stores, missile warning, COM/VOIP, radio navigation, cannon sight and bomb sight all resolved. This check exercises module admission, symbol lookup and the signature checks in those initializers. It ends before a mission creates the cockpit devices.

The Release build passed all 46 registered CTest cases. Simulator callback order, cockpit lifecycle, rendered output, received signals and COM audio require flight evidence. The subsystem and source-location inventories below describe the October checkout. Commit `0916e9d` subsequently removed the SAR implementation and its renderer-phase observer. Ground video and its optional GPU probe remain in the current aircraft.

## Contents

- [Update procedure](#update-procedure)
- [Subsystem map](#subsystem-map)
- [Replacement hooks and registered native callbacks](#replacement-hooks-and-registered-native-callbacks)
- [Private ABI review points](#private-abi-review-points)
- [Cockpit devices and Lua interfaces](#cockpit-devices-and-lua-interfaces)
- [EFM callbacks](#efm-callbacks)
- [Saved Games and mission hooks](#saved-games-and-mission-hooks)
- [DLL snapshot](#dll-snapshot)
- [Exact native export index](#exact-native-export-index)
- [Maintaining this inventory](#maintaining-this-inventory)

## Update procedure

1. Record the new DCS version, DLL timestamps, image sizes and SHA-256 hashes. Compare the [DLL snapshot](#dll-snapshot). An unchanged decorated export name does **not** establish an unchanged object layout or calling contract.
2. For each changed DLL, use the subsystem map and exact export index to find **all** consumers. Check the typedef/calling convention beside each lookup, not just whether the name resolves. Constructors, destructors, exported globals and vtable identities need checking too.
3. Revalidate raw RVAs, instruction signatures, object sizes, member offsets, virtual slots and allocator/deleter pairs in the affected owners. Update a version profile only after those facts have been checked. Do not make an unsupported build pass merely by changing its timestamp or size.
4. Check shared device IDs, render-target indices, native class names, command IDs and parameter schemas. Keep producer and consumer changes together. A present value with the wrong units, time or generation is still incompatible.
5. Run the relevant existing host-profile, ownership and subsystem checks. Then build the DLL and establish its build identity. [EFM/CMakeLists.txt](EFM/CMakeLists.txt) recursively includes source `.cpp` files, so newly added local SAR files can enter a build before they are committed.
6. In DCS, verify startup, normal operation, unavailable/invalid data, respawn or aircraft change, mission restart and shutdown. For renderer work include frame ownership, resource retirement and renderer shutdown; for radios include actual receive/transmit audio. Tests of mocks or export tables do not establish these behaviors.
7. Close DCS before installation. Use the normal [installer](tools/install_mod.py) and [installation verifier](tools/verify_mod_install.py), recording source, built DLL and installed identities separately. Preserve the user's bindings and audio. Verify the installation that will actually be distributed.

The existing [navigation host audit](tools/audit_navigation_host.py) reads PE exports and allocator information, with optional IDA comparisons. It is scoped to navigation and shared parameter APIs, **not** every owner in this document. Its required options are `--dcs-bin` and `--output`; raw analysis must go outside the checkout. See [native identity](tools/native_identity.py), [package identity](tools/package_identity.py) and [build identity generation](tools/build_identity.cmake) for recording the result.

## Subsystem map

| Owner | DCS dependency and purpose | First things to check after an update |
|---|---|---|
| [Parameter API](EFM/include/Cockpit/ccParametersAPI.h), [EDPARAM wrapper](EFM/include/Cockpit/CockpitAPI_Declare.h) | Six CockpitBase parameter exports; Lua/C++ exchange | Function signatures, handle lifetime, failed reads and epoch changes |
| [RAPTOR](EFM/source/RAPTOR.cpp) | EFM callbacks, model time, commands and native-owner lifecycle | SDK declarations, initialization/release, commands 10850/10851 and timing |
| [Sidewinder/payload](EFM/source/NativeSidewinder.cpp) | Common seeker, payload launch feedback, missile state, DLZ and TOF | Payload virtual slot 50; object lookup signature; seeker and missile layouts; Weapons/WeaponsBase profiles |
| [AESA](EFM/source/NativeAesaRadar.cpp) | Scene queries, Lua-device update replacement, shared responder | Device 13, virtual update/release slots, context+256, scene interfaces and ECM profile |
| [Ground sensor](EFM/source/NativeGroundSensor.cpp) | Scene volume/ray queries, terrain and object RCS | Scene virtual slots, camera/clip layouts and matching GraphicsVista profile |
| [Ground video](EFM/source/NativeGroundVideo.cpp) | ccIndicator camera/render behavior | Device 14; target index 8; indicator virtual table and lifecycle |
| [Render phase](EFM/source/GroundVideoPhaseProbe.cpp) | Renderer callback registration and render-thread dispatch | Callback table RVA/slots, event IDs, module pin and shutdown |
| [GPU diagnostic probe](EFM/source/GroundVideoProbe.h) | Render targets and device/context readback | Renderer identity; named targets; dispatch thread; diagnostic activation |
| [SAR graphics](EFM/source/SarGraphics.cpp) | Four owned 1024x1024 textures `F22_SAR_IMAGE_0..3`, material binding (`F22SAR0..3`), image upload from the frame-start renderer callback | 2.9.33 only. Callback table values and event slots, texture/material table identities, descriptor layout and reference-count ownership |
| [SAR scene](EFM/source/SarSceneHost.h), [tile copy](EFM/source/GroundVideoSar.h), [protocol and gather](EFM/source/SarNative.cpp) | Terrain rays and unit box search on the device clock; copies of the game's `RadarOrtho` / `RadarOrthoDepth` targets through the owned ground-video indicator; parameter protocol, worker thread | 2.9.33 only. Scene virtual slots, render-target names/formats, depth model, tile footprint. Pure logic lives in [SarScene.h](EFM/source/SarScene.h), [SarImageBuilder.h](EFM/source/SarImageBuilder.h), [SarProtocol.h](EFM/source/SarProtocol.h), [SarWorker.h](EFM/source/SarWorker.h). The October `SarSceneProbe` / `SarSceneGraph` / `NativeSarBridge` files no longer exist |
| [Contact identity](EFM/source/NativeContactIdentity.cpp) | Host object identity and state | Shared object lookup profile and WorldGeneral methods; coalition is not an IFF reply |
| [IFF](EFM/source/NativeIFF.cpp) | Shared native IFF service query/registration | Private query/register RVAs, signature, service vtable, thread and owner lifetime |
| [IRST](EFM/source/NativeIRST.cpp) | Common avIRSensor and platform methods | Constructor signature, sensor storage and platform layout, lifetime |
| [MWS](EFM/source/NativeMWS.cpp) | avMLWS contacts and threat objects | Device 21, contact map/record layout, allocator IAT, destruction |
| [Datalink](EFM/source/NativeDatalink.cpp) | Common terminal/transceiver and packet codecs | Five-DLL profile, terminal layout, serialization, receive/transmit qualification |
| [Navigation](EFM/source/NativeNavigation.cpp) | TACAN, ILS, native electrical buses and coordinates | Native object sizes, receiver offsets, allocator IAT, devices 24/26 |
| [Radios](EFM/source/NativeRadios.cpp) | Common radios, intercom, communicator/PTT and VOIP message | Devices 31–34, electrical/link offsets, message lifetime and wRadio deleter |
| [A/G weapons](EFM/source/NativeAGWeapons.cpp) | Common BombSight | BombSight storage and wind/type/aim interfaces; model-time validity |
| [Gun sight](EFM/source/NativeGunSight.cpp) | Native cannon/shell solver | Device 15, shell descriptor and CannonSight layout/signatures |
| [Altimetry](EFM/source/NativeAltimetry.cpp) | World model-time export | Clock plus EFM atmosphere/state inputs; no private native altimeter object |

Representative existing checks live in [tests/native](tests/native) and [tests/cases](tests/cases): `parameter_host`, `native_control_reads`, `radar_host_profile`, `radar_ground_host_profile`, `radar_video_host_profile`, `radar_ground_callbacks`, `iff_owner`, `irst_owner`, `mws_approach`, `datalink_transmit`, `navigation_inputs`, `navigation_publication`, `comms`, `weapons_bomb_flight` and `weapons_tof_flight`. Use the actual test targets in [tests/CMakeLists.txt](tests/CMakeLists.txt); the names here identify source fixtures, not a single runnable command.

## Replacement hooks and registered native callbacks

Native virtual slots below are **zero-based**. Several owned clones retain RTTI at clone index 0 and install `clone.data()+1`; their clone index is consequently one larger than the native method slot.

| Hook | Exact attachment | Replacement/registration | Ownership and update check |
|---|---|---|---|
| Payload launch observer | `NativeSidewinder.cpp`, payload object's vptr | Native slot **50**, clone index **51** → `record_payload_launch`; original slot 50 is forwarded | Clone has 193 entries including RTTI. Reset restores only if the current table is ours. Recheck launch signature, payload lifetime and slot 20 store-type read |
| Radar cadence | `NativeAesaRadar.cpp`, Lua device **13** | Native slot **6** → `driver_update`; slot **0** → `driver_final_release` | Clone has 65 entries including RTTI. Verify original update equals exported `avLuaDevice::update`. CAS installs the table. Update forwards original, then samples radar/IFF/IRST; release retires owners and forwards original |
| Shared radar responder | `NativeAesaRadar.cpp`, `ccCockpitContext + 256` | Borrowed interface: destructor, `tracking`, `target`, `range` | CAS attach/detach; host must not own or delete our storage. Revalidate interface layout and context lifetime |
| Ground-video indicator | `NativeGroundVideo.cpp`, render target **8**, controller device **14** | Native slots **1/4/21/22/23/24/25** → `destroy/release/camera/point/condition/parameters/always`; clone indices **2/5/22/23/24/25/26** | 41 methods plus RTTI. Validate context, controller and target before CAS install. Restore only our table and forward original destroy/release |
| Renderer phase observer | `GroundVideoPhaseProbe.cpp`, owned observer registered with GraphicsCore | Copy 11 entries from GraphicsCore RVA **0xdb1d0**; native slots **2/5/6** → `renderer_shutdown/begin_frame/end_frame`. Calls `register_callback(&observer, 1/5/6, -1)` | Registration, not a replacement of the renderer's object table. Expected RTTI/first method: **0xe42f8/0xbe4a0**; other original methods **0x1a60**. Mod module is pinned; callbacks can outlive a cockpit |
| SAR frame observer | `SarGraphics.cpp`, owned observer registered with GraphicsCore | Private copy of the 11 entries at GraphicsCore RVA **0xdb1d0** (2.9.33; destructor **0xbe490**, no-op **0x1a60**); native slots **2/5** -> `renderer_shutdown/begin_frame`. `registerRendererCallback(&observer, 1, -1)` and `(…, 5, -1)` from a render-thread job | Registration, not a replacement: no game table or object is written. The registry borrows the observer for the process lifetime, so the DLL is pinned first. Renderer shutdown releases the textures and latches status 19. Recheck the table values, the event-to-slot jump table and the module pin |
| Render-thread jobs | `GroundVideoPhaseProbe.cpp`, `GroundVideoProbe.h` | `ed::RenderingThread::callFunction`, with thread/activity checks | Queued callback captures, module pin, shutdown and frame ownership must remain valid |
| Native IFF registration | `NativeIFF.cpp`, borrowed `IwWorldIFF` service | Private registration routine and query routine, detailed below | Check current global service, native owner identity and owning thread before calls; service storage is borrowed |

Ordinary export calls, vtable **identity checks**, scene virtual calls and D3D11 COM calls are separate dependencies; they are not additional vptr replacement sites. No swap-chain replacement is implemented by `SarGraphics.cpp`.

## Private ABI review points

These are the main non-export dependencies. The linked owner contains the complete structures, function typedefs and member reads; preserve them together when updating a profile. Hex values are RVAs unless identified as sizes or signatures. Member offsets and virtual slots shown in decimal are not module RVAs.

| Owner | Private assumptions to revalidate |
|---|---|
| Sidewinder / contact identity / datalink | [NativeSidewinderHost.h](EFM/source/NativeSidewinderHost.h): 49-byte FNV-1a object-lookup signature. Legacy CockpitBase `0x6ac12468 / 0x59a000`: lookup `0x2165d0`, hash `0x452660c42fa89b4a`. Current `0x6adbad09 / 0x68e000`: lookup `0x2fe650`, hash `0xdbd7d715791c239f`. Both source profiles currently have `payload_qualified=true`. This flag is source policy, not fresh runtime evidence |
| Sidewinder | `eqSidewinderNew` storage `0x480`; TOF object storage 8 bytes; launcher transform virtual slot 64; payload launch/type slots 50/20. Inspect seeker/platform, payload and missile member reads in the owner too |
| AESA | [AesaHostProfile.h](EFM/source/AesaHostProfile.h): 2.9.32.30490 ECM table/active/strength RVAs `0x1f06c8 / 0x80c70 / 0x80c60`; 2.9.31.29434 `0x1ef6a8 / 0x80c70 / 0x80c60`; legacy `0x1d0778 / 0x65bd0 / 0x65bc0`. Scene/registered-object conversion slots 6/7, scene ID slot 1, manager scene query 20 and segment query 24, terrain ray 15, own-object 40, orientation basis 3, registry lookup 2, velocity 38, unit loads 73/74/75, ECM interface 57 then active/strength 1/4; scene type text member offset 296 |
| Ground sensor | [GroundSensorHostProfile.h](EFM/source/GroundSensorHostProfile.h) extends the scene bundle with GraphicsVista. Scene conversion/ID slots 6/7/1; velocity 38; terrain intersection 13; manager segment/volume queries 24/19; unit response 59 then RCS slot 6; own-object 40. Check camera and clip-volume storage |
| Ground video | [GroundVideoHostProfile.h](EFM/source/GroundVideoHostProfile.h) gates CockpitBase, Visualizer, SceneRenderer, enlight and GraphicsVista. World is also loaded for the clock but is not one of that five-image bundle. Indicator target member offset **1136**, context/controller checks, render-target vector layout and camera storage remain private dependencies |
| Navigation | [NativeNavigationHost.h](EFM/source/NativeNavigationHost.h): CockpitBase `0x6adbad09 / 0x68e000`; malloc/free IAT `0x538478 / 0x538468`; verify against ucrtbase exports. TACAN **2856**, ILS **3352**, electrical probe **5800** bytes; context offset **24**, TACAN receiver **2064**, ILS receiver **2048**. `StringView32` size/capacity offsets **16/24**. Match allocation and destruction ownership |
| Radios | [NativeRadiosHost.h](EFM/source/NativeRadiosHost.h): CockpitBase `0x6adbad09 / 0x68e000`; wRadio `0x6ad874c1 / 0x153000`; electrical offset **184**, intercom link **160**, message reference count **8**, wRadio message deleter RVA **0x41670** |
| Datalink | Inline five-module profiles in `NativeDatalink.cpp`; terminal storage **0x340**, transceiver **0x2b8**, status storage **40** bytes. Native packet construction/packing is an ABI dependency too. Current-only transmission support must not be inferred from an older receive profile |
| IFF | WorldGeneral query **0x11df80**, registration **0x11e070**, shared global **0x291ae0**, service vtable **0x1fbc20**. Query prefix **4c8bd1418bc1c1e80848b925232284e4** (16 bytes); expected vtable slots **0/1** query/registration. Revalidate reply struct and registration ownership |
| IRST | Current CockpitBase constructor RVA **0x41e8f0**, first **64** bytes FNV hash **0xe2450e42520e7477**. Exported constructor plus code signature are both checked. Review sensor/platform object storage and target/pose offsets in `NativeIRST.cpp` |
| MWS | Current malloc/free IAT **0x538478 / 0x538468**; legacy **0x449470 / 0x449460**. Threat buffer: **16** records of **72** bytes. Map traversal, threat construction/destruction, native device identity and contact fields require separate verification |
| Bomb and gun sights | Inline native storage/layout declarations in `NativeAGWeapons.cpp` and `NativeGunSight.cpp`; solver constructor/destructor signatures, wind/shell descriptors and output units. A resolving solver export does not validate the passed struct |
| SAR graphics | 2.9.33: GraphicsVista material slot 3 **0x1a400**, custom table **0x422e0**, setter slot 10 **0x164a0**; dx11backend texture tables **0xb2808 / 0xb7140**, resource getter slot 2 **0x47c00** (resource at owner+**0x88**), release slot 15 **0x477a0**, count at owner+**8**. Descriptor size **56**, name offset **48**, format 21 = RGBA8; small string size **32**. `resolve()` checks all six module stamps before any address is used |
| SAR scene | [SarSceneHost.h](EFM/source/SarSceneHost.h): land ray slot **13**, manager box slot **20** (by-value 64-byte `std::function` callback, passed as the address of a caller-built temporary the callee destroys), scene slots **1/6**, registered slot **7**, velocity slot **38**, type text at unit+**296**. [SarScene.h](EFM/source/SarScene.h): tile **512** px, depth `P22 = -1/11000`, `P32 = 1/11`; texture formats 16/15 (R32G32) and 39/40/41 (32-bit depth). The stored tile layout (one of 8 flips) is fitted against terrain rays, not assumed |

Additional layout reads are indexed below by owner and line, including numeric virtual calls, explicit pointer arithmetic and size assertions. This is a search aid, not a claim that every number is an ABI constant; algorithmic constants may appear. Named layouts and profile headers remain the authoritative definitions.
<details>
<summary>ABI source-location ledger</summary>

[EFM/source/AesaHostProfile.h](<EFM/source/AesaHostProfile.h>)

```cpp
18: {{{0x6ac12468, 0x59a000}, {0x6aae1e0e, 0x46000},
19: {0x6aae1d9b, 0x14000}, {0x6ac122f4, 0x125b000}},
20: 0x1d0778, 0x65bd0, 0x65bc0},
21: {{{0x6adbad09, 0x68e000}, {0x6ad87426, 0x46000},
22: {0x6acb804e, 0x14000}, {0x6adbace0, 0x127b000}},
23: 0x1ef6a8, 0x80c70, 0x80c60},
```

[EFM/source/GroundSensorHostProfile.h](<EFM/source/GroundSensorHostProfile.h>)

```cpp
12: {{AesaHostProfile::profiles[0].modules,{0x6aae1df2,0x62000}}},
13: {{AesaHostProfile::profiles[1].modules,{0x6acb8063,0x62000}}},
```

[EFM/source/GroundVideoHostProfile.h](<EFM/source/GroundVideoHostProfile.h>)

```cpp
16: {{{0x6ac12468, 0x59a000}, {0x6ac12454, 0x312000},
17: {0x6aae1e3e, 0x70000}, {0x6aae1e38, 0xa9000}, {0x6aae1df2, 0x62000}}, Build::prior},
18: {{{0x6adbad09, 0x68e000}, {0x6ad87745, 0x340000},
19: {0x6acb811a, 0x70000}, {0x6acb8107, 0xa9000}, {0x6acb8063, 0x62000}}, Build::current},
```

[EFM/source/GroundVideoPhaseProbe.cpp](<EFM/source/GroundVideoPhaseProbe.cpp>)

```cpp
88: read(sample.renderer + 0x28, sample.device);
89: read(sample.renderer + 0x30, sample.context);
98: && read(renderer + 0x28, device) && read(renderer + 0x30, context) && device && context;
164: if (!read(base + 0xdb1d0, callback_table.data(), sizeof(callback_table))) return false;
165: if (callback_table[0] != base + 0xe42f8 || callback_table[1] != base + 0xbe4a0) return false;
167: if (callback_table[slot] != base + 0x1a60) return false;
182: if (!matches(core, 0x6acb8049, 0xaad000) || !matches(graphics, 0x6acb805c, 0x12a000)
183: || !matches(backend, 0x6acb8051, 0x199000)
184: || !matches(renderer, 0x6acb804e, 0x1f000)
185: || !matches(GetModuleHandleW(L"Visualizer.dll"), 0x6ad87745, 0x340000)
186: || !matches(GetModuleHandleW(L"GraphicsVista.dll"), 0x6acb8063, 0x62000)) {
```

[EFM/source/GroundVideoProbe.h](<EFM/source/GroundVideoProbe.h>)

```cpp
48: const int sign=h&0x8000?-1:1, exponent=(h>>10)&31, fraction=h&1023;
76: if (!version(backend,0x6aae1d9d,0x199000) || !version(renderer,0x6aae1d95,0x1f000)) {status=2;return;}
130: const unsigned stride=fp16||rg32?8:4;
132: auto p=static_cast<const unsigned char *>(mapped.pData)+y*mapped.RowPitch+x*stride;
134: if(r32||rg32){float c[2]{};std::memcpy(c,p,stride);channels[0]=c[0];if(rg32)channels[1]=c[1];}
144: for(unsigned j=0;j<stride;++j){signature^=p[j];signature*=1099511628211ULL;}
160: struct TextureRef {std::uintptr_t p;~TextureRef(){auto n=reinterpret_cast<volatile LONG *>(p+8);if(InterlockedDecrement(n)==0){std::uintptr_t v{},f{};if(read(p,v)&&read(v+120,f))reinterpret_cast<void(__fastcall *)(void *)>(f)(reinterpret_cast<void *>(p));}}} reference{texture};
162: if(!read(texture+136,resource) || !resource){status=6;return;}
```

[EFM/source/NativeAGWeapons.cpp](<EFM/source/NativeAGWeapons.cpp>)

```cpp
66: const bool legacy=pe->FileHeader.TimeDateStamp==0x6ac12468 && pe->OptionalHeader.SizeOfImage==0x59a000;
67: const bool current=pe->FileHeader.TimeDateStamp==0x6adbad09 && pe->OptionalHeader.SizeOfImage==0x68e000;
```

[EFM/source/NativeAesaRadar.cpp](<EFM/source/NativeAesaRadar.cpp>)

```cpp
33: static_assert(sizeof(Query) == 64, "Inspected MSVC DCS query ABI");
34: static_assert(sizeof(Box) == 24 && sizeof(Vector) == 24);
154: static_assert(sizeof(EcmView) == 24 && offsetof(EcmView, strength) == 16);
160: const auto get = method<GetEcm>(unit, 57);
172: const auto registered = method<Convert>(&scene, 6);
174: const auto convert = method<Convert>(object, 7);
181: static_assert(sizeof(TypeTextView)==32);
187: constexpr std::size_t offset=296;
188: const auto address=static_cast<const std::byte*>(unit)+offset;
204: const auto get = method<Identity>(&scene, 1);
296: const auto search = method<SceneSearch>(manager, 20);
297: if (!search || !method<Terrain>(land, 15) || !method<SceneSegment>(manager, 24)) return false;
310: const auto get = method<Own>(aircraft, 40);
325: const auto search = method<SceneSearch>(manager, 20);
341: const auto terrain = method<Terrain>(land, 15);
352: const auto segment = method<SceneSegment>(manager, 24);
854: const auto basis_method = method<Basis>(orientation, 3);
855: const auto nx = method<Load>(unit, 73), ny = method<Load>(unit, 74), nz = method<Load>(unit, 75);
873: const auto lookup = method<Lookup>(registry, 2);
875: const auto convert = method<Convert>(registered, 7);
881: const auto get_velocity = method<Api::Velocity>(unit, 38);
951: for (; count < 64; ++count) if (!method<void(*)(void*)>(driver, count)) break;
968: auto slot = reinterpret_cast<void**>(context + 256);
```

[EFM/source/NativeContactIdentity.cpp](<EFM/source/NativeContactIdentity.cpp>)

```cpp
68: const bool legacy = profile(common, 0x6ac12468, 0x59a000) && profile(general, 0x6ac122f4, 0x125b000)
69: && profile(world, 0x6aae1d9b, 0x14000);
70: const bool current = profile(common, 0x6adbad09, 0x68e000) && profile(general, 0x6adbace0, 0x127b000)
71: && profile(world, 0x6acb804e, 0x14000);
92: const bool current = profile(common, 0x6adbad09, 0x68e000);
93: const auto host = NativeSidewinderHost::select(current ? 0x6adbad09 : 0x6ac12468,
94: current ? 0x68e000 : 0x59a000);
127: const auto identity = method<Identity>(scene, 1);
220: const auto own = method<Own>(la, 40);
```

[EFM/source/NativeDatalink.cpp](<EFM/source/NativeDatalink.cpp>)

```cpp
28: static_assert(sizeof(StringView)==32);
146: const bool legacy=profile(c,0x6ac12468,0x59a000)&&profile(r,0x6aae1f77,0x144000)
147: &&profile(g,0x6ac122f4,0x125b000)&&profile(e,0x6aae1d76,0xaad000)&&profile(w,0x6aae1d9b,0x14000);
148: const bool current=profile(c,0x6adbad09,0x68e000)&&profile(r,0x6ad874c1,0x153000)
149: &&profile(g,0x6adbace0,0x127b000)&&profile(e,0x6acb8049,0xaad000)&&profile(w,0x6acb804e,0x14000);
151: const auto host=NativeSidewinderHost::select(current?0x6adbad09:0x6ac12468,current?0x68e000:0x59a000);
207: alignas(16) std::array<std::byte,0x340> terminal{};
208: alignas(16) std::array<std::byte,0x2b8> transiver_storage{};
285: StringView text{};std::memcpy(&text,b+120,32);
297: std::memcpy(&q.source,d+40,4);
299: std::memcpy(&altitude,d,8);std::memcpy(&latitude,d+8,8);std::memcpy(&longitude,d+16,8);
300: std::memcpy(&course,d+24,8);std::memcpy(&speed,d+32,8);
327: receive(nullptr,bytes+16);
328: StringView text{};std::memcpy(&text,bytes+136,32);
340: auto reg=method<Register>(cockpit_interface,37);if(!reg)return false;
349: api.construct(terminal.data(),link.data(),0x400,0x400,radio,2,status_storage.data());
366: output={position.u/.3048,latitude,longitude,course<0?course+360:course,
432: if(registered)if(auto reg=method<Register>(registered_interface,37))reg(registered_interface,2,nullptr);
436: if(auto destroy_status=method<DestroyStatus>(status_storage.data(),0))destroy_status(status_storage.data(),0);
453: auto own_get=method<Own>(la,40);auto aircraft=own_get?own_get(la):nullptr;const double now=api.clock();
```

[EFM/source/NativeGroundSensor.cpp](<EFM/source/NativeGroundSensor.cpp>)

```cpp
23: static_assert(sizeof(Query)==64,"Qualified MSVC scene callback ABI");
193: using Registered=void*(__fastcall*)(void*);auto reg=method<Registered>(&s,6);
195: auto cast=method<Registered>(r,7);return cast?cast(r):nullptr;
197: unsigned id(Scene&s){using ID=unsigned(__fastcall*)(void*);auto f=method<ID>(&s,1);return f?f(&s):0;}
201: const auto get_velocity = method<Api::Velocity>(unit,38);
220: void *land=api.land?*api.land:nullptr;auto terrain=method<Ray>(land,13);
232: void *manager=*api.manager;auto query=method<Segment>(manager,24);if(!query)return false;
255: auto getter=method<Response>(unit,59);void *response=getter?getter(unit):nullptr;
256: auto value=method<RCS>(response,6);
279: for(unsigned row=0;row<4;++row)std::memcpy(c.data.data()+560+16*row,pose.data()+row*3,12);
497: void *la=api.aircraft();using Own=void*(__fastcall*)(void*);auto own_get=method<Own>(la,40);
512: void *land=api.land?*api.land:nullptr;auto ray=method<Ray>(land,13);
532: auto own_id_get=method<ID>(own_vi,1);const unsigned own_id=own_id_get?own_id_get(own_vi):0;
599: void *manager=*api.manager;auto query=method<VolumeQuery>(manager,19);
```

[EFM/source/NativeGroundVideo.cpp](<EFM/source/NativeGroundVideo.cpp>)

```cpp
226: std::memcpy(render.camera.data()+560+16*row,p.data()+3*row,3*sizeof(float));
297: if (!load(object+1136,target)) { api.reason=4;return false; }
```

[EFM/source/NativeGunSight.cpp](<EFM/source/NativeGunSight.cpp>)

```cpp
67: {0x6ac12468,0x59a000,0x6ac12438,0x21f000,0x6aae1d9b},
68: {0x6adbad09,0x68e000,0x6ad66192,0x277000,0x6acb804e}}};
71: && profile(world,p.world_stamp,0x14000)) return true;
136: auto context = *reinterpret_cast<void *const *>(b + 24);
```

[EFM/source/NativeIFF.cpp](<EFM/source/NativeIFF.cpp>)

```cpp
29: static_assert(std::is_trivially_copyable_v<T>);
103: return profile(common,0x6adbad09,0x68e000) && profile(general,0x6adbace0,0x127b000)
104: && profile(world,0x6acb804e,0x14000);
108: 0x4c,0x8b,0xd1,0x41,0x8b,0xc1,0xc1,0xe8,0x08,0x48,0xb9,0x25,0x23,0x22,0x84,0xe4};
130: query = reinterpret_cast<Query>(base + 0x11df80);
131: registration = reinterpret_cast<Register>(base + 0x11e070);
132: shared = reinterpret_cast<void**>(base + 0x291ae0);
133: expected_table = reinterpret_cast<void**>(base + 0x1fbc20);
219: && load(static_cast<std::byte*>(value)+0x18,count) && count <= 4096;
224: const auto get = method<Api::Own>(aircraft,40);
```

[EFM/source/NativeIRST.cpp](<EFM/source/NativeIRST.cpp>)

```cpp
21: const auto offset =
24: bytes <= info.RegionSize && offset <= info.RegionSize - bytes;
79: if (pe.FileHeader.TimeDateStamp != 0x6adbad09 || pe.OptionalHeader.SizeOfImage != 0x68e000)
83: if (!read(base + 0x41e8f0, code))
88: return hash == 0xe2450e42520e7477ULL;
97: if (!image_profile(general, 0x6adbace0, 0x127b000) || !image_profile(world, 0x6acb804e, 0x14000))
264: const auto launcher = method<Launcher>(aircraft, 64);
313: if (read(reinterpret_cast<void *>(begin + i * 24 + 16), link) && link >= 256)
321: const auto own = method<Own>(aircraft, 40);
```

[EFM/source/NativeMWS.cpp](<EFM/source/NativeMWS.cpp>)

```cpp
77: !((pe.FileHeader.TimeDateStamp == 0x6ac12468 && pe.OptionalHeader.SizeOfImage == 0x59a000)
78: || (pe.FileHeader.TimeDateStamp == 0x6adbad09 && pe.OptionalHeader.SizeOfImage == 0x68e000))) {
90: const bool current = pe.FileHeader.TimeDateStamp == 0x6adbad09;
91: load(base + (current ? 0x538478 : 0x449470), allocate);
92: load(base + (current ? 0x538468 : 0x449460), free);
104: const auto contact_rva = current ? 0x5567c8 : 0x465098;
105: const auto destructor_rva = current ? 0x423510 : 0x334c80;
174: constexpr std::size_t count = 16, stride = 72, bytes = count * stride;
178: if (!load(object + 352, begin) || !load(object + 360, end) || !load(object + 368, capacity))
184: readable(begin, bytes) && load(object + 376, active) && load(object + 384, limit) &&
194: a.threat_destroy(static_cast<std::byte *>(buffer) + (i - 1) * stride);
201: a.threat_construct(static_cast<std::byte *>(staging.buffer) + staging.constructed * stride);
209: std::memcpy(reinterpret_cast<void *>(object + 352), &begin, sizeof(begin));
210: std::memcpy(reinterpret_cast<void *>(object + 360), &end, sizeof(end));
211: std::memcpy(reinterpret_cast<void *>(object + 368), &end, sizeof(end));
212: std::memcpy(reinterpret_cast<void *>(object + 376), &active, sizeof(active));
213: std::memcpy(reinterpret_cast<void *>(object + 384), &limit, sizeof(limit));
228: if (map != object + 208)
233: if (!load(map, head) || !load(map + 8, count) || count > 512 || !load(head + 25, nil) || nil != 1 ||
244: !load(node + 25, nil) || nil)
250: if (!load(node, left) || !load(node + 16, right) || !load(node + 32, id) || !load(node + 40, table) ||
251: !load(node + 88, link) || !load(node + 96, time) || !load(node + 128, hits))
266: a.spike(reinterpret_cast<void *>(object), &direction, reinterpret_cast<void *>(node + 40));
271: a.world_spike(reinterpret_cast<void *>(object), &world, reinterpret_cast<void *>(node + 40));
327: if (load(object + 184, eyes_begin) && load(object + 192, eyes_end) && eyes_end >= eyes_begin &&
333: if (load(object + 1160, angular_limit))
336: if (!eye_count || !load(object + 225, single_search) || single_search) {
352: if (!collect(api, object, now, found, &max_hits) || !load(object + 216, raw_count)) {
```

[EFM/source/NativeNavigation.cpp](<EFM/source/NativeNavigation.cpp>)

```cpp
198: static_assert(sizeof(API::StringView) == 32);
199: static_assert(offsetof(API::StringView,size) == 16);
200: static_assert(offsetof(API::StringView,capacity) == 24);
```

[EFM/source/NativeNavigationHost.h](<EFM/source/NativeNavigationHost.h>)

```cpp
9: static_assert(sizeof(void*) == 8, "Navigation private ABI requires Windows x64");
10: inline constexpr std::uint32_t timestamp = 0x6adbad09;
11: inline constexpr std::uint32_t image_size = 0x68e000;
12: inline constexpr std::size_t malloc_iat_rva = 0x538478;
13: inline constexpr std::size_t free_iat_rva = 0x538468;
28: inline bool header_offset(LONG offset) noexcept {
29: return offset >= static_cast<LONG>(sizeof(IMAGE_DOS_HEADER))
30: && static_cast<std::size_t>(offset) <= image_size-sizeof(IMAGE_NT_HEADERS64);
```

[EFM/source/NativeRadios.cpp](<EFM/source/NativeRadios.cpp>)

```cpp
36: !load(reinterpret_cast<void *>(col + 20), self) || col < self ||
37: !load(reinterpret_cast<void *>(col + 12), type))
40: auto address = col - self + type + 16;
382: refs < 1 || refs >= 0x10000000)
```

[EFM/source/NativeRadiosHost.h](<EFM/source/NativeRadiosHost.h>)

```cpp
8: inline constexpr std::uint32_t cockpit_timestamp = 0x6adbad09;
9: inline constexpr std::uint32_t cockpit_image_size = 0x68e000;
10: inline constexpr std::uint32_t radio_timestamp = 0x6ad874c1;
11: inline constexpr std::uint32_t radio_image_size = 0x153000;
15: inline constexpr std::size_t message_deleter_rva = 0x41670;
```

[EFM/source/NativeSidewinder.cpp](<EFM/source/NativeSidewinder.cpp>)

```cpp
29: static_assert(sizeof(WeaponType)==8);
149: const bool legacy=pe->FileHeader.TimeDateStamp==0x6aae1e3b && pe->OptionalHeader.SizeOfImage==0xeb000;
150: const bool current=pe->FileHeader.TimeDateStamp==0x6ad65ebe && pe->OptionalHeader.SizeOfImage==0x10b000;
186: const bool legacy=wp->FileHeader.TimeDateStamp==0x6ac12438 && wp->OptionalHeader.SizeOfImage==0x21f000;
187: const bool current=wp->FileHeader.TimeDateStamp==0x6ad66192 && wp->OptionalHeader.SizeOfImage==0x277000;
234: alignas(16) std::array<std::byte,0x480> object{};
554: const bool legacy=readable(object,0x910) && *reinterpret_cast<const void**>(object)==api.missile_vtable;
564: active_range=legacy ? api.active_distance(reinterpret_cast<void*>(object)) : static_cast<float>(*reinterpret_cast<const double*>(object+1320));
565: active=*reinterpret_cast<const bool*>(object+(legacy ? 0x8f0 : 1314));
570: auto on=*reinterpret_cast<const std::uintptr_t*>(object+1512);
572: auto tracked=*reinterpret_cast<const std::uintptr_t*>(object+1296);
605: const auto descriptor=*reinterpret_cast<const std::uintptr_t*>(weapon+856);
607: const auto type=*reinterpret_cast<const unsigned*>(descriptor+168);
612: const double minimum=*reinterpret_cast<const double*>(weapon+832);
613: const double maximum=*reinterpret_cast<const double*>(weapon+840);
614: const double speed=*reinterpret_cast<const float*>(descriptor+292);
615: const double life=*reinterpret_cast<const float*>(descriptor+276);
626: if (api.dlz && readable(descriptor,632) && *reinterpret_cast<const float*>(descriptor+584)>1
711: readable(selected_missile_descriptor,324) && *reinterpret_cast<const unsigned*>(selected_missile_descriptor+168)==type;
790: auto get_mount=reinterpret_cast<Mount>(*reinterpret_cast<std::uintptr_t*>(table+560));
801: auto count=reinterpret_cast<Count>(*reinterpret_cast<std::uintptr_t*>(gun_table+88));
966: write(p,"F22_IR_SEARCH_ACTIVE",*reinterpret_cast<const unsigned char*>(sensor+648));
967: write(p,"F22_IR_SENSOR_MODE",*reinterpret_cast<const int*>(sensor+644));
968: write(p,"F22_IR_PARENT_VALID",*reinterpret_cast<const std::uintptr_t*>(sensor+32) ? 1 : 0);
969: write(p,"F22_IR_NATIVE_TARGET_ID",*reinterpret_cast<const unsigned*>(sensor+712));
970: write(p,"F22_IR_SUN",*reinterpret_cast<const unsigned char*>(sensor+649));
972: write(p,"F22_IR_SENSOR_POWER",*reinterpret_cast<const unsigned char*>(sensor+568));
973: write(p,"F22_IR_INITIALIZED",*reinterpret_cast<const unsigned char*>(sensor+624));
974: write(p,"F22_IR_APERTURE",*reinterpret_cast<const float*>(sensor+632));
975: write(p,"F22_IR_NATIVE_TYPE",static_cast<double>(*reinterpret_cast<const std::uint64_t*>(sensor+1008)));
976: write(p,"F22_IR_TIMER",*reinterpret_cast<const std::uintptr_t*>(sensor+616) ? 1 : 0);
977: auto hits_begin=*reinterpret_cast<const std::uintptr_t*>(sensor+984);
978: auto hits_end=*reinterpret_cast<const std::uintptr_t*>(sensor+992);
```

[EFM/source/NativeSidewinderHost.h](<EFM/source/NativeSidewinderHost.h>)

```cpp
26: {0x6ac12468, 0x59a000, 0x2165d0, 0x452660c42fa89b4aULL, true},
27: {0x6adbad09, 0x68e000, 0x2fe650, 0xdbd7d715791c239fULL, true}
```

[EFM/source/RAPTOR.cpp](<EFM/source/RAPTOR.cpp>)

```cpp
710: adverse_yaw_cmd = RAPTOR::aileron_command * adverse_yaw_gain * (q / (q + 10000.0));
844: double dynamic_pressure_term = 2.0 * q + 50000.0;
1971: {"F22_AP_MACH_HOLD",autopilot.mach_hold?1.:0.},{"F22_AP_HEADING",std::fmod(autopilot.selected_heading/RaptorAP::rad+360.,360.)},
```

[EFM/source/SarGraphics.cpp](<EFM/source/SarGraphics.cpp>)

```cpp
profile: {EDCore 0x6b127b0b, 0xaad000}, {GraphicsCore 0x6b127b49, 0x12a000}, {dx11backend 0x6b127b27, 0x199000},
         {Renderer 0x6b127b19, 0x1f000}, {GraphicsVista 0x6b127b50, 0x62000}, {CockpitBase 0x6b127d35, 0x68e000}
callback_table_rva = 0xdb1d0, callback_rtti_rva = 0xe42f8, callback_destructor_rva = 0xbe490, callback_noop_rva = 0x1a60
event_shutdown = 1, event_begin_frame = 5; slot_shutdown = 2, slot_begin_frame = 5
target_vtable_rva = 0xb2808, texture_vtable_rva = 0xb7140, target_resource_rva = 0x47c00, target_release_rva = 0x477a0
target_resource_offset = 0x88, target_count_offset = 8
material_interface_rva = 0x1a400, material_custom_table_rva = 0x422e0, material_setter_rva = 0x164a0, material_custom_offset = 0x18
static_assert(sizeof(Descriptor) == 56 && offsetof(Descriptor, name) == 48); static_assert(sizeof(SmallString) == 32);
```

[EFM/source/SarSceneHost.h](<EFM/source/SarSceneHost.h>)

```cpp
land_ray_slot = 13, manager_box_slot = 20, scene_registered_slot = 6, registered_moving_slot = 7, scene_id_slot = 1, velocity_slot = 38
type_text_offset = 296; static_assert(sizeof(Query) == 64 && sizeof(Box) == 24 && sizeof(VecD) == 24);
```

[EFM/source/SarScene.h](<EFM/source/SarScene.h>)

```cpp
tile_pixels = 512; depth_p22 = -1.0 / 11000.0, depth_p32 = 1.0 / 11.0; frames_per_tile = 3; maximum_tiles = 4
```

</details>

## Cockpit devices and Lua interfaces

Device numbers are allocated in order in [Cockpit/Scripts/devices.lua](<Cockpit/Scripts/devices.lua>). Do not insert a new device into the middle: C++, Lua, input mappings and diagnostic scripts can depend on these numbers. Native classes and scripts are registered in [Cockpit/Scripts/device_init.lua](<Cockpit/Scripts/device_init.lua>).

| ID | Device | DCS class | Script |
|---|---|---|---|
| 1 | `AVIONICS` | `avLuaDevice` | [Cockpit/Scripts/Systems/Avionics.lua](<Cockpit/Scripts/Systems/Avionics.lua>) |
| 2 | `ELECTRICAL_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/Electrical_System.lua](<Cockpit/Scripts/Systems/Electrical_System.lua>) |
| 3 | `ENGINE_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/Engine_System.lua](<Cockpit/Scripts/Systems/Engine_System.lua>) |
| 4 | `WEAPON_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/Weapon_System.lua](<Cockpit/Scripts/Systems/Weapon_System.lua>) |
| 5 | `MFD_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/MFD_System.lua](<Cockpit/Scripts/Systems/MFD_System.lua>) |
| 6 | `PMFD_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/PMFD_System.lua](<Cockpit/Scripts/Systems/PMFD_System.lua>) |
| 7 | `ICP_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/ICP_System.lua](<Cockpit/Scripts/Systems/ICP_System.lua>) |
| 8 | `NAV_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/Navigation_System.lua](<Cockpit/Scripts/Systems/Navigation_System.lua>) |
| 9 | `AG_MARK_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/AG_Mark_System.lua](<Cockpit/Scripts/Systems/AG_Mark_System.lua>) |
| 10 | `RADAR_DATA_BRIDGE` | `avLuaDevice` | [Cockpit/Scripts/Systems/Radar_Data_Bridge.lua](<Cockpit/Scripts/Systems/Radar_Data_Bridge.lua>) |
| 11 | `AG_BALLISTIC_COMPUTER` | `avLuaDevice` | [Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua](<Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua>) |
| 12 | `HUD_FLIGHT_DATA` | `avLuaDevice` | [Cockpit/Scripts/Systems/HUD_Flight_Data.lua](<Cockpit/Scripts/Systems/HUD_Flight_Data.lua>) |
| 13 | `RADAR_NATIVE` | `avLuaDevice` | [Cockpit/Scripts/Systems/Radar_Native.lua](<Cockpit/Scripts/Systems/Radar_Native.lua>) |
| 14 | `RADAR_COMPUTER` | `avLuaDevice` | [Cockpit/Scripts/Systems/Radar_System.lua](<Cockpit/Scripts/Systems/Radar_System.lua>) |
| 15 | `WEAPON_NATIVE` | `avSimpleWeaponSystem` | [Cockpit/Scripts/Systems/Weapon_Native.lua](<Cockpit/Scripts/Systems/Weapon_Native.lua>) |
| 16 | `COMBAT_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/Combat_System.lua](<Cockpit/Scripts/Systems/Combat_System.lua>) |
| 17 | `RWR_NATIVE` | `avSimpleRWR` | [Cockpit/Scripts/Systems/RWR_Native.lua](<Cockpit/Scripts/Systems/RWR_Native.lua>) |
| 18 | `RWR_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/RWR_System.lua](<Cockpit/Scripts/Systems/RWR_System.lua>) |
| 19 | `ENGAGEMENT_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/Engagement_System.lua](<Cockpit/Scripts/Systems/Engagement_System.lua>) |
| 20 | `EW_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/EW_System.lua](<Cockpit/Scripts/Systems/EW_System.lua>) |
| 21 | `MWS_NATIVE` | `avMLWS` | [Cockpit/Scripts/Systems/MWS_Native.lua](<Cockpit/Scripts/Systems/MWS_Native.lua>) |
| 22 | `MWS_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/MWS_System.lua](<Cockpit/Scripts/Systems/MWS_System.lua>) |
| 23 | `TACAN_NATIVE` | `No Lua creator` | NativeNavigation constructs the TACAN object; ID remains reserved |
| 24 | `ILS_NATIVE` | `avILS` | [Cockpit/Scripts/Systems/ILS_Native.lua](<Cockpit/Scripts/Systems/ILS_Native.lua>) |
| 25 | `FLIGHT_GUIDANCE` | `avLuaDevice` | [Cockpit/Scripts/Systems/Flight_Guidance.lua](<Cockpit/Scripts/Systems/Flight_Guidance.lua>) |
| 26 | `NAV_POWER_NATIVE` | `avSimpleElectricSystem` | [Cockpit/Scripts/Systems/Navigation_Power.lua](<Cockpit/Scripts/Systems/Navigation_Power.lua>) |
| 27 | `ALTITUDE_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/Altitude_System.lua](<Cockpit/Scripts/Systems/Altitude_System.lua>) |
| 28 | `PILOT_WARNING_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/Pilot_Warning_System.lua](<Cockpit/Scripts/Systems/Pilot_Warning_System.lua>) |
| 29 | `GUN_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/Gun_System.lua](<Cockpit/Scripts/Systems/Gun_System.lua>) |
| 30 | `IRST_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/IRST_System.lua](<Cockpit/Scripts/Systems/IRST_System.lua>) |
| 31 | `COM1_NATIVE` | `avDefaultLuaRadio` | [Cockpit/Scripts/Systems/COM1_Native.lua](<Cockpit/Scripts/Systems/COM1_Native.lua>) |
| 32 | `COM2_NATIVE` | `avDefaultLuaRadio` | [Cockpit/Scripts/Systems/COM2_Native.lua](<Cockpit/Scripts/Systems/COM2_Native.lua>) |
| 33 | `COM3_NATIVE` | `avDefaultLuaRadio` | [Cockpit/Scripts/Systems/COM3_Native.lua](<Cockpit/Scripts/Systems/COM3_Native.lua>) |
| 34 | `COM_INTERCOM` | `avIntercomV2` | [Cockpit/Scripts/Systems/COM_Intercom.lua](<Cockpit/Scripts/Systems/COM_Intercom.lua>) |
| 35 | `COM_SYSTEM` | `avLuaDevice` | [Cockpit/Scripts/Systems/COM_Controller.lua](<Cockpit/Scripts/Systems/COM_Controller.lua>) |

`ccMainPanel` and `ccIndicator` are also native DCS classes. The ground-video indicator is created before its consumers: native target **8** is the Lua material **render_target_9**. Check [AG_Radar_Video/init.lua](Cockpit/Scripts/Systems/AG_Radar_Video/init.lua), [device_init.lua](Cockpit/Scripts/device_init.lua) and [materials.lua](Cockpit/Scripts/materials.lua) together.

### Lua host API and callback contracts

The callback index below lists global cockpit lifecycle functions implemented in the shipped script tree. These are called by DCS, not C++ vtable patches. Native class methods such as weapon-station and electrical/radio controls also enter through the creators above.

| Interface | Contract and source to check |
|---|---|
| `post_initialize`, `update`, `SetCommand`, `CockpitEvent` | DCS callback names and argument shapes; implementation locations below |
| `GetSelf`, `GetDevice`, `get_base_data` | Device and sensor-data objects; use the registered device's actual class/methods |
| `make_default_activity`, `get_model_time` | Update cadence and simulation clock; active pause can differ from physics stepping |
| `listen_command`, `listen_event`, `dispatch_action`, `performClickableAction` | Host command/event registration and dispatch; check numeric IDs and routing, not just callback names |
| `get_param_handle`, handle `get/set` | Lua side of the six C++ parameter exports; names, units, validity, sequence/time and lifetime must match |
| `CreateElement`, `Add`, indicator controllers | Native display element/controller types, geometry, clipping and parameter indices; common scripts loaded via `LockOn_Options.common_script_path` belong to DCS |
| Native weapons, RWR, MWS, electrical and radio methods | Creator scripts and their consumers determine the method surface; native C++ owners add private methods/layout reads listed elsewhere |
| `declare_plugin`, `make_flyable`, `plugin_done` | [entry.lua](entry.lua) registers `F22.dll`, the cockpit and [comm.lua](comm.lua). Also verify aircraft/loadout/sensor declarations when DCS database APIs change |

### Command and parameter bridges

- [RAPTOR.cpp](EFM/source/RAPTOR.cpp) `ed_fm_set_command`: **10850** schedules combat/native-owner work; **10851** schedules gun work; **11800** commits guidance entry; **11761** toggles GCAS. AFCS uses **11600–11626**, with selected legacy **10500–10525** aliases excluding **10505–10512** light controls. Read the dispatcher for the exact accepted subset and semantics.
- [command_defs.lua](Cockpit/Scripts/command_defs.lua), [clickabledata.lua](Cockpit/Scripts/clickabledata.lua) and [Input/F-22A](Input/F-22A) form the input routing contract. Aircraft input bindings are distinct from private DLL function bindings; this document does not duplicate the user's saved HOTAS settings.
- Native/Lua packets include [AltitudeSnapshot.h](EFM/source/AltitudeSnapshot.h), [NavigationSnapshot.h](EFM/source/NavigationSnapshot.h), [GroundTargetPacket.h](EFM/source/GroundTargetPacket.h), [VehicleSignals.h](EFM/source/VehicleSignals.h), [RadioRequests.h](EFM/source/RadioRequests.h) and [SarProtocol.h](EFM/source/SarProtocol.h) with [SarNative.cpp](EFM/source/SarNative.cpp). Parameter names are state/protocol fields, not separate function hooks. Update readers and writers together and preserve failed-read behavior.
- [Radar_Native.lua](Cockpit/Scripts/Systems/Radar_Native.lua) supplies the Lua device used by the native cadence hook. Do not move all native work into `ed_fm_simulate` without checking active-pause behavior.

<details>
<summary>All cockpit lifecycle callback definitions found in Lua</summary>

| Script | Implemented callbacks |
|---|---|
| [Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua](<Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua#L139>), [`update`](<Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua#L154>) |
| [Cockpit/Scripts/Systems/AG_Mark_System.lua](<Cockpit/Scripts/Systems/AG_Mark_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/AG_Mark_System.lua#L194>), [`SetCommand`](<Cockpit/Scripts/Systems/AG_Mark_System.lua#L223>), [`update`](<Cockpit/Scripts/Systems/AG_Mark_System.lua#L367>) |
| [Cockpit/Scripts/Systems/Altitude_System.lua](<Cockpit/Scripts/Systems/Altitude_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Altitude_System.lua#L43>), [`SetCommand`](<Cockpit/Scripts/Systems/Altitude_System.lua#L77>), [`update`](<Cockpit/Scripts/Systems/Altitude_System.lua#L139>) |
| [Cockpit/Scripts/Systems/Avionics.lua](<Cockpit/Scripts/Systems/Avionics.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Avionics.lua#L147>), [`SetCommand`](<Cockpit/Scripts/Systems/Avionics.lua#L182>), [`update`](<Cockpit/Scripts/Systems/Avionics.lua#L204>) |
| [Cockpit/Scripts/Systems/COM_Controller.lua](<Cockpit/Scripts/Systems/COM_Controller.lua>) | [`SetCommand`](<Cockpit/Scripts/Systems/COM_Controller.lua#L69>), [`post_initialize`](<Cockpit/Scripts/Systems/COM_Controller.lua#L108>), [`update`](<Cockpit/Scripts/Systems/COM_Controller.lua#L130>) |
| [Cockpit/Scripts/Systems/Combat_System.lua](<Cockpit/Scripts/Systems/Combat_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Combat_System.lua#L138>), [`SetCommand`](<Cockpit/Scripts/Systems/Combat_System.lua#L142>), [`update`](<Cockpit/Scripts/Systems/Combat_System.lua#L170>) |
| [Cockpit/Scripts/Systems/Electrical_System.lua](<Cockpit/Scripts/Systems/Electrical_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Electrical_System.lua#L81>), [`SetCommand`](<Cockpit/Scripts/Systems/Electrical_System.lua#L97>), [`update`](<Cockpit/Scripts/Systems/Electrical_System.lua#L170>) |
| [Cockpit/Scripts/Systems/Engagement_System.lua](<Cockpit/Scripts/Systems/Engagement_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Engagement_System.lua#L126>), [`update`](<Cockpit/Scripts/Systems/Engagement_System.lua#L160>) |
| [Cockpit/Scripts/Systems/Engine_System.lua](<Cockpit/Scripts/Systems/Engine_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Engine_System.lua#L175>), [`CockpitEvent`](<Cockpit/Scripts/Systems/Engine_System.lua#L207>), [`SetCommand`](<Cockpit/Scripts/Systems/Engine_System.lua#L269>), [`update`](<Cockpit/Scripts/Systems/Engine_System.lua#L468>) |
| [Cockpit/Scripts/Systems/EW_System.lua](<Cockpit/Scripts/Systems/EW_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/EW_System.lua#L135>), [`SetCommand`](<Cockpit/Scripts/Systems/EW_System.lua#L210>), [`update`](<Cockpit/Scripts/Systems/EW_System.lua#L336>) |
| [Cockpit/Scripts/Systems/Flight_Guidance.lua](<Cockpit/Scripts/Systems/Flight_Guidance.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L156>), [`SetCommand`](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L303>), [`update`](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L338>) |
| [Cockpit/Scripts/Systems/Gun_System.lua](<Cockpit/Scripts/Systems/Gun_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Gun_System.lua#L39>), [`update`](<Cockpit/Scripts/Systems/Gun_System.lua#L45>) |
| [Cockpit/Scripts/Systems/HUD_Flight_Data.lua](<Cockpit/Scripts/Systems/HUD_Flight_Data.lua>) | [`SetCommand`](<Cockpit/Scripts/Systems/HUD_Flight_Data.lua#L198>), [`post_initialize`](<Cockpit/Scripts/Systems/HUD_Flight_Data.lua#L208>), [`update`](<Cockpit/Scripts/Systems/HUD_Flight_Data.lua#L295>) |
| [Cockpit/Scripts/Systems/ICP_System.lua](<Cockpit/Scripts/Systems/ICP_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/ICP_System.lua#L79>), [`SetCommand`](<Cockpit/Scripts/Systems/ICP_System.lua#L88>), [`update`](<Cockpit/Scripts/Systems/ICP_System.lua#L150>) |
| [Cockpit/Scripts/Systems/IRST_System.lua](<Cockpit/Scripts/Systems/IRST_System.lua>) | [`SetCommand`](<Cockpit/Scripts/Systems/IRST_System.lua#L189>), [`post_initialize`](<Cockpit/Scripts/Systems/IRST_System.lua#L211>), [`update`](<Cockpit/Scripts/Systems/IRST_System.lua#L220>) |
| [Cockpit/Scripts/Systems/MFD_System.lua](<Cockpit/Scripts/Systems/MFD_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/MFD_System.lua#L123>), [`SetCommand`](<Cockpit/Scripts/Systems/MFD_System.lua#L149>), [`update`](<Cockpit/Scripts/Systems/MFD_System.lua#L258>) |
| [Cockpit/Scripts/Systems/MWS_System.lua](<Cockpit/Scripts/Systems/MWS_System.lua>) | [`SetCommand`](<Cockpit/Scripts/Systems/MWS_System.lua#L93>), [`post_initialize`](<Cockpit/Scripts/Systems/MWS_System.lua#L107>), [`update`](<Cockpit/Scripts/Systems/MWS_System.lua#L141>) |
| [Cockpit/Scripts/Systems/Navigation_System.lua](<Cockpit/Scripts/Systems/Navigation_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Navigation_System.lua#L515>), [`SetCommand`](<Cockpit/Scripts/Systems/Navigation_System.lua#L838>), [`update`](<Cockpit/Scripts/Systems/Navigation_System.lua#L936>) |
| [Cockpit/Scripts/Systems/Pilot_Warning_System.lua](<Cockpit/Scripts/Systems/Pilot_Warning_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Pilot_Warning_System.lua#L168>), [`SetCommand`](<Cockpit/Scripts/Systems/Pilot_Warning_System.lua#L192>), [`update`](<Cockpit/Scripts/Systems/Pilot_Warning_System.lua#L424>) |
| [Cockpit/Scripts/Systems/PMFD_System.lua](<Cockpit/Scripts/Systems/PMFD_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/PMFD_System.lua#L146>), [`SetCommand`](<Cockpit/Scripts/Systems/PMFD_System.lua#L157>), [`update`](<Cockpit/Scripts/Systems/PMFD_System.lua#L370>) |
| [Cockpit/Scripts/Systems/Radar_Data_Bridge.lua](<Cockpit/Scripts/Systems/Radar_Data_Bridge.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Radar_Data_Bridge.lua#L51>), [`update`](<Cockpit/Scripts/Systems/Radar_Data_Bridge.lua#L55>) |
| [Cockpit/Scripts/Systems/Radar_Native.lua](<Cockpit/Scripts/Systems/Radar_Native.lua>) | [`update`](<Cockpit/Scripts/Systems/Radar_Native.lua#L5>) |
| [Cockpit/Scripts/Systems/Radar_System.lua](<Cockpit/Scripts/Systems/Radar_System.lua>) | [`SetCommand`](<Cockpit/Scripts/Systems/Radar_System.lua#L196>), [`post_initialize`](<Cockpit/Scripts/Systems/Radar_System.lua#L379>), [`update`](<Cockpit/Scripts/Systems/Radar_System.lua#L443>) |
| [Cockpit/Scripts/Systems/RWR_System.lua](<Cockpit/Scripts/Systems/RWR_System.lua>) | [`SetCommand`](<Cockpit/Scripts/Systems/RWR_System.lua#L67>), [`post_initialize`](<Cockpit/Scripts/Systems/RWR_System.lua#L112>), [`update`](<Cockpit/Scripts/Systems/RWR_System.lua#L135>) |
| [Cockpit/Scripts/Systems/Weapon_System.lua](<Cockpit/Scripts/Systems/Weapon_System.lua>) | [`post_initialize`](<Cockpit/Scripts/Systems/Weapon_System.lua#L785>), [`CockpitEvent`](<Cockpit/Scripts/Systems/Weapon_System.lua#L932>), [`SetCommand`](<Cockpit/Scripts/Systems/Weapon_System.lua#L1316>), [`update`](<Cockpit/Scripts/Systems/Weapon_System.lua#L1360>) |

</details>

<details>
<summary>Lua command/event registration sites</summary>

The linked lines are registrations and dispatch entry points. Loops and table-driven registrations must be read with their command tables; one line can register several commands.

- [Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua](<Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua>): [202](<Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua#L202>), [241](<Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua#L241>), [426](<Cockpit/Scripts/Systems/AG_Ballistic_Computer.lua#L426>)
- [Cockpit/Scripts/Systems/AG_Mark_System.lua](<Cockpit/Scripts/Systems/AG_Mark_System.lua>): [105](<Cockpit/Scripts/Systems/AG_Mark_System.lua#L105>)
- [Cockpit/Scripts/Systems/Altitude_System.lua](<Cockpit/Scripts/Systems/Altitude_System.lua>): [51](<Cockpit/Scripts/Systems/Altitude_System.lua#L51>), [52](<Cockpit/Scripts/Systems/Altitude_System.lua#L52>), [76](<Cockpit/Scripts/Systems/Altitude_System.lua#L76>)
- [Cockpit/Scripts/Systems/Avionics.lua](<Cockpit/Scripts/Systems/Avionics.lua>): [135](<Cockpit/Scripts/Systems/Avionics.lua#L135>), [136](<Cockpit/Scripts/Systems/Avionics.lua#L136>), [137](<Cockpit/Scripts/Systems/Avionics.lua#L137>), [138](<Cockpit/Scripts/Systems/Avionics.lua#L138>), [139](<Cockpit/Scripts/Systems/Avionics.lua#L139>), [140](<Cockpit/Scripts/Systems/Avionics.lua#L140>), [141](<Cockpit/Scripts/Systems/Avionics.lua#L141>), [143](<Cockpit/Scripts/Systems/Avionics.lua#L143>), [144](<Cockpit/Scripts/Systems/Avionics.lua#L144>), [146](<Cockpit/Scripts/Systems/Avionics.lua#L146>), [159](<Cockpit/Scripts/Systems/Avionics.lua#L159>), [160](<Cockpit/Scripts/Systems/Avionics.lua#L160>), [164](<Cockpit/Scripts/Systems/Avionics.lua#L164>), [165](<Cockpit/Scripts/Systems/Avionics.lua#L165>), [166](<Cockpit/Scripts/Systems/Avionics.lua#L166>), [167](<Cockpit/Scripts/Systems/Avionics.lua#L167>), [190](<Cockpit/Scripts/Systems/Avionics.lua#L190>)
- [Cockpit/Scripts/Systems/COM_Controller.lua](<Cockpit/Scripts/Systems/COM_Controller.lua>): [60](<Cockpit/Scripts/Systems/COM_Controller.lua#L60>)
- [Cockpit/Scripts/Systems/Combat_System.lua](<Cockpit/Scripts/Systems/Combat_System.lua>): [33](<Cockpit/Scripts/Systems/Combat_System.lua#L33>), [37](<Cockpit/Scripts/Systems/Combat_System.lua#L37>), [40](<Cockpit/Scripts/Systems/Combat_System.lua#L40>), [43](<Cockpit/Scripts/Systems/Combat_System.lua#L43>), [96](<Cockpit/Scripts/Systems/Combat_System.lua#L96>)
- [Cockpit/Scripts/Systems/Electrical_System.lua](<Cockpit/Scripts/Systems/Electrical_System.lua>): [55](<Cockpit/Scripts/Systems/Electrical_System.lua#L55>), [56](<Cockpit/Scripts/Systems/Electrical_System.lua#L56>), [57](<Cockpit/Scripts/Systems/Electrical_System.lua#L57>), [58](<Cockpit/Scripts/Systems/Electrical_System.lua#L58>), [59](<Cockpit/Scripts/Systems/Electrical_System.lua#L59>), [60](<Cockpit/Scripts/Systems/Electrical_System.lua#L60>), [61](<Cockpit/Scripts/Systems/Electrical_System.lua#L61>), [62](<Cockpit/Scripts/Systems/Electrical_System.lua#L62>), [63](<Cockpit/Scripts/Systems/Electrical_System.lua#L63>), [64](<Cockpit/Scripts/Systems/Electrical_System.lua#L64>), [65](<Cockpit/Scripts/Systems/Electrical_System.lua#L65>), [66](<Cockpit/Scripts/Systems/Electrical_System.lua#L66>), [67](<Cockpit/Scripts/Systems/Electrical_System.lua#L67>), [68](<Cockpit/Scripts/Systems/Electrical_System.lua#L68>), [78](<Cockpit/Scripts/Systems/Electrical_System.lua#L78>), [94](<Cockpit/Scripts/Systems/Electrical_System.lua#L94>), [95](<Cockpit/Scripts/Systems/Electrical_System.lua#L95>), [121](<Cockpit/Scripts/Systems/Electrical_System.lua#L121>), [140](<Cockpit/Scripts/Systems/Electrical_System.lua#L140>), [144](<Cockpit/Scripts/Systems/Electrical_System.lua#L144>), [148](<Cockpit/Scripts/Systems/Electrical_System.lua#L148>), [152](<Cockpit/Scripts/Systems/Electrical_System.lua#L152>), [156](<Cockpit/Scripts/Systems/Electrical_System.lua#L156>), [160](<Cockpit/Scripts/Systems/Electrical_System.lua#L160>)
- [Cockpit/Scripts/Systems/Engine_System.lua](<Cockpit/Scripts/Systems/Engine_System.lua>): [48](<Cockpit/Scripts/Systems/Engine_System.lua#L48>), [49](<Cockpit/Scripts/Systems/Engine_System.lua#L49>), [50](<Cockpit/Scripts/Systems/Engine_System.lua#L50>), [51](<Cockpit/Scripts/Systems/Engine_System.lua#L51>), [52](<Cockpit/Scripts/Systems/Engine_System.lua#L52>), [53](<Cockpit/Scripts/Systems/Engine_System.lua#L53>), [54](<Cockpit/Scripts/Systems/Engine_System.lua#L54>), [55](<Cockpit/Scripts/Systems/Engine_System.lua#L55>), [56](<Cockpit/Scripts/Systems/Engine_System.lua#L56>), [57](<Cockpit/Scripts/Systems/Engine_System.lua#L57>), [58](<Cockpit/Scripts/Systems/Engine_System.lua#L58>), [60](<Cockpit/Scripts/Systems/Engine_System.lua#L60>), [61](<Cockpit/Scripts/Systems/Engine_System.lua#L61>), [89](<Cockpit/Scripts/Systems/Engine_System.lua#L89>), [91](<Cockpit/Scripts/Systems/Engine_System.lua#L91>), [93](<Cockpit/Scripts/Systems/Engine_System.lua#L93>), [95](<Cockpit/Scripts/Systems/Engine_System.lua#L95>), [97](<Cockpit/Scripts/Systems/Engine_System.lua#L97>), [99](<Cockpit/Scripts/Systems/Engine_System.lua#L99>), [101](<Cockpit/Scripts/Systems/Engine_System.lua#L101>), [103](<Cockpit/Scripts/Systems/Engine_System.lua#L103>), [105](<Cockpit/Scripts/Systems/Engine_System.lua#L105>), [106](<Cockpit/Scripts/Systems/Engine_System.lua#L106>), [107](<Cockpit/Scripts/Systems/Engine_System.lua#L107>), [108](<Cockpit/Scripts/Systems/Engine_System.lua#L108>), [109](<Cockpit/Scripts/Systems/Engine_System.lua#L109>), [110](<Cockpit/Scripts/Systems/Engine_System.lua#L110>), [111](<Cockpit/Scripts/Systems/Engine_System.lua#L111>), [112](<Cockpit/Scripts/Systems/Engine_System.lua#L112>), [113](<Cockpit/Scripts/Systems/Engine_System.lua#L113>), [114](<Cockpit/Scripts/Systems/Engine_System.lua#L114>), [116](<Cockpit/Scripts/Systems/Engine_System.lua#L116>), [117](<Cockpit/Scripts/Systems/Engine_System.lua#L117>), [118](<Cockpit/Scripts/Systems/Engine_System.lua#L118>), [119](<Cockpit/Scripts/Systems/Engine_System.lua#L119>), [121](<Cockpit/Scripts/Systems/Engine_System.lua#L121>), [122](<Cockpit/Scripts/Systems/Engine_System.lua#L122>), [123](<Cockpit/Scripts/Systems/Engine_System.lua#L123>), [125](<Cockpit/Scripts/Systems/Engine_System.lua#L125>), [126](<Cockpit/Scripts/Systems/Engine_System.lua#L126>), [127](<Cockpit/Scripts/Systems/Engine_System.lua#L127>), [188](<Cockpit/Scripts/Systems/Engine_System.lua#L188>), [189](<Cockpit/Scripts/Systems/Engine_System.lua#L189>), [190](<Cockpit/Scripts/Systems/Engine_System.lua#L190>), [191](<Cockpit/Scripts/Systems/Engine_System.lua#L191>), [197](<Cockpit/Scripts/Systems/Engine_System.lua#L197>), [235](<Cockpit/Scripts/Systems/Engine_System.lua#L235>), [262](<Cockpit/Scripts/Systems/Engine_System.lua#L262>), [265](<Cockpit/Scripts/Systems/Engine_System.lua#L265>), [311](<Cockpit/Scripts/Systems/Engine_System.lua#L311>), [349](<Cockpit/Scripts/Systems/Engine_System.lua#L349>), [351](<Cockpit/Scripts/Systems/Engine_System.lua#L351>), [356](<Cockpit/Scripts/Systems/Engine_System.lua#L356>), [491](<Cockpit/Scripts/Systems/Engine_System.lua#L491>), [492](<Cockpit/Scripts/Systems/Engine_System.lua#L492>), [499](<Cockpit/Scripts/Systems/Engine_System.lua#L499>)
- [Cockpit/Scripts/Systems/EW_System.lua](<Cockpit/Scripts/Systems/EW_System.lua>): [362](<Cockpit/Scripts/Systems/EW_System.lua#L362>), [365](<Cockpit/Scripts/Systems/EW_System.lua#L365>)
- [Cockpit/Scripts/Systems/Flight_Guidance.lua](<Cockpit/Scripts/Systems/Flight_Guidance.lua>): [101](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L101>), [106](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L106>), [109](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L109>), [175](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L175>), [178](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L178>), [181](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L181>), [183](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L183>), [185](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L185>), [199](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L199>), [210](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L210>), [249](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L249>), [256](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L256>), [263](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L263>), [294](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L294>), [302](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L302>), [323](<Cockpit/Scripts/Systems/Flight_Guidance.lua#L323>)
- [Cockpit/Scripts/Systems/HUD_Flight_Data.lua](<Cockpit/Scripts/Systems/HUD_Flight_Data.lua>): [197](<Cockpit/Scripts/Systems/HUD_Flight_Data.lua#L197>)
- [Cockpit/Scripts/Systems/ICP_System.lua](<Cockpit/Scripts/Systems/ICP_System.lua>): [23](<Cockpit/Scripts/Systems/ICP_System.lua#L23>), [25](<Cockpit/Scripts/Systems/ICP_System.lua#L25>), [32](<Cockpit/Scripts/Systems/ICP_System.lua#L32>), [35](<Cockpit/Scripts/Systems/ICP_System.lua#L35>), [38](<Cockpit/Scripts/Systems/ICP_System.lua#L38>), [41](<Cockpit/Scripts/Systems/ICP_System.lua#L41>)
- [Cockpit/Scripts/Systems/IRST_System.lua](<Cockpit/Scripts/Systems/IRST_System.lua>): [202](<Cockpit/Scripts/Systems/IRST_System.lua#L202>), [209](<Cockpit/Scripts/Systems/IRST_System.lua#L209>)
- [Cockpit/Scripts/Systems/MFD_System.lua](<Cockpit/Scripts/Systems/MFD_System.lua>): [81](<Cockpit/Scripts/Systems/MFD_System.lua#L81>), [110](<Cockpit/Scripts/Systems/MFD_System.lua#L110>), [114](<Cockpit/Scripts/Systems/MFD_System.lua#L114>), [118](<Cockpit/Scripts/Systems/MFD_System.lua#L118>), [121](<Cockpit/Scripts/Systems/MFD_System.lua#L121>), [208](<Cockpit/Scripts/Systems/MFD_System.lua#L208>), [209](<Cockpit/Scripts/Systems/MFD_System.lua#L209>), [213](<Cockpit/Scripts/Systems/MFD_System.lua#L213>), [218](<Cockpit/Scripts/Systems/MFD_System.lua#L218>), [223](<Cockpit/Scripts/Systems/MFD_System.lua#L223>), [224](<Cockpit/Scripts/Systems/MFD_System.lua#L224>), [230](<Cockpit/Scripts/Systems/MFD_System.lua#L230>), [231](<Cockpit/Scripts/Systems/MFD_System.lua#L231>), [235](<Cockpit/Scripts/Systems/MFD_System.lua#L235>), [240](<Cockpit/Scripts/Systems/MFD_System.lua#L240>), [245](<Cockpit/Scripts/Systems/MFD_System.lua#L245>), [246](<Cockpit/Scripts/Systems/MFD_System.lua#L246>), [250](<Cockpit/Scripts/Systems/MFD_System.lua#L250>), [254](<Cockpit/Scripts/Systems/MFD_System.lua#L254>)
- [Cockpit/Scripts/Systems/MWS_System.lua](<Cockpit/Scripts/Systems/MWS_System.lua>): [91](<Cockpit/Scripts/Systems/MWS_System.lua#L91>)
- [Cockpit/Scripts/Systems/Navigation_System.lua](<Cockpit/Scripts/Systems/Navigation_System.lua>): [551](<Cockpit/Scripts/Systems/Navigation_System.lua#L551>), [553](<Cockpit/Scripts/Systems/Navigation_System.lua#L553>), [554](<Cockpit/Scripts/Systems/Navigation_System.lua#L554>), [585](<Cockpit/Scripts/Systems/Navigation_System.lua#L585>), [586](<Cockpit/Scripts/Systems/Navigation_System.lua#L586>), [596](<Cockpit/Scripts/Systems/Navigation_System.lua#L596>), [597](<Cockpit/Scripts/Systems/Navigation_System.lua#L597>), [714](<Cockpit/Scripts/Systems/Navigation_System.lua#L714>), [837](<Cockpit/Scripts/Systems/Navigation_System.lua#L837>)
- [Cockpit/Scripts/Systems/Pilot_Warning_System.lua](<Cockpit/Scripts/Systems/Pilot_Warning_System.lua>): [177](<Cockpit/Scripts/Systems/Pilot_Warning_System.lua#L177>), [180](<Cockpit/Scripts/Systems/Pilot_Warning_System.lua#L180>), [181](<Cockpit/Scripts/Systems/Pilot_Warning_System.lua#L181>), [209](<Cockpit/Scripts/Systems/Pilot_Warning_System.lua#L209>), [219](<Cockpit/Scripts/Systems/Pilot_Warning_System.lua#L219>)
- [Cockpit/Scripts/Systems/PMFD_System.lua](<Cockpit/Scripts/Systems/PMFD_System.lua>): [105](<Cockpit/Scripts/Systems/PMFD_System.lua#L105>), [114](<Cockpit/Scripts/Systems/PMFD_System.lua#L114>), [115](<Cockpit/Scripts/Systems/PMFD_System.lua#L115>), [116](<Cockpit/Scripts/Systems/PMFD_System.lua#L116>), [117](<Cockpit/Scripts/Systems/PMFD_System.lua#L117>), [118](<Cockpit/Scripts/Systems/PMFD_System.lua#L118>), [119](<Cockpit/Scripts/Systems/PMFD_System.lua#L119>), [120](<Cockpit/Scripts/Systems/PMFD_System.lua#L120>), [121](<Cockpit/Scripts/Systems/PMFD_System.lua#L121>), [123](<Cockpit/Scripts/Systems/PMFD_System.lua#L123>), [126](<Cockpit/Scripts/Systems/PMFD_System.lua#L126>), [127](<Cockpit/Scripts/Systems/PMFD_System.lua#L127>), [128](<Cockpit/Scripts/Systems/PMFD_System.lua#L128>), [129](<Cockpit/Scripts/Systems/PMFD_System.lua#L129>), [130](<Cockpit/Scripts/Systems/PMFD_System.lua#L130>), [131](<Cockpit/Scripts/Systems/PMFD_System.lua#L131>), [132](<Cockpit/Scripts/Systems/PMFD_System.lua#L132>), [133](<Cockpit/Scripts/Systems/PMFD_System.lua#L133>), [134](<Cockpit/Scripts/Systems/PMFD_System.lua#L134>), [135](<Cockpit/Scripts/Systems/PMFD_System.lua#L135>), [136](<Cockpit/Scripts/Systems/PMFD_System.lua#L136>), [137](<Cockpit/Scripts/Systems/PMFD_System.lua#L137>), [138](<Cockpit/Scripts/Systems/PMFD_System.lua#L138>), [139](<Cockpit/Scripts/Systems/PMFD_System.lua#L139>), [140](<Cockpit/Scripts/Systems/PMFD_System.lua#L140>), [141](<Cockpit/Scripts/Systems/PMFD_System.lua#L141>), [142](<Cockpit/Scripts/Systems/PMFD_System.lua#L142>), [143](<Cockpit/Scripts/Systems/PMFD_System.lua#L143>), [144](<Cockpit/Scripts/Systems/PMFD_System.lua#L144>), [145](<Cockpit/Scripts/Systems/PMFD_System.lua#L145>), [185](<Cockpit/Scripts/Systems/PMFD_System.lua#L185>), [187](<Cockpit/Scripts/Systems/PMFD_System.lua#L187>), [193](<Cockpit/Scripts/Systems/PMFD_System.lua#L193>)
- [Cockpit/Scripts/Systems/Radar_System.lua](<Cockpit/Scripts/Systems/Radar_System.lua>): [67](<Cockpit/Scripts/Systems/Radar_System.lua#L67>), [82](<Cockpit/Scripts/Systems/Radar_System.lua#L82>), [84](<Cockpit/Scripts/Systems/Radar_System.lua#L84>), [85](<Cockpit/Scripts/Systems/Radar_System.lua#L85>), [86](<Cockpit/Scripts/Systems/Radar_System.lua#L86>)
- [Cockpit/Scripts/Systems/RWR_System.lua](<Cockpit/Scripts/Systems/RWR_System.lua>): [59](<Cockpit/Scripts/Systems/RWR_System.lua#L59>), [62](<Cockpit/Scripts/Systems/RWR_System.lua#L62>), [65](<Cockpit/Scripts/Systems/RWR_System.lua#L65>)
- [Cockpit/Scripts/Systems/Weapon_System.lua](<Cockpit/Scripts/Systems/Weapon_System.lua>): [98](<Cockpit/Scripts/Systems/Weapon_System.lua#L98>), [99](<Cockpit/Scripts/Systems/Weapon_System.lua#L99>), [100](<Cockpit/Scripts/Systems/Weapon_System.lua#L100>), [101](<Cockpit/Scripts/Systems/Weapon_System.lua#L101>), [102](<Cockpit/Scripts/Systems/Weapon_System.lua#L102>), [103](<Cockpit/Scripts/Systems/Weapon_System.lua#L103>), [104](<Cockpit/Scripts/Systems/Weapon_System.lua#L104>), [105](<Cockpit/Scripts/Systems/Weapon_System.lua#L105>), [106](<Cockpit/Scripts/Systems/Weapon_System.lua#L106>), [107](<Cockpit/Scripts/Systems/Weapon_System.lua#L107>), [108](<Cockpit/Scripts/Systems/Weapon_System.lua#L108>), [109](<Cockpit/Scripts/Systems/Weapon_System.lua#L109>), [110](<Cockpit/Scripts/Systems/Weapon_System.lua#L110>), [111](<Cockpit/Scripts/Systems/Weapon_System.lua#L111>), [112](<Cockpit/Scripts/Systems/Weapon_System.lua#L112>), [113](<Cockpit/Scripts/Systems/Weapon_System.lua#L113>), [114](<Cockpit/Scripts/Systems/Weapon_System.lua#L114>), [115](<Cockpit/Scripts/Systems/Weapon_System.lua#L115>), [116](<Cockpit/Scripts/Systems/Weapon_System.lua#L116>), [117](<Cockpit/Scripts/Systems/Weapon_System.lua#L117>), [118](<Cockpit/Scripts/Systems/Weapon_System.lua#L118>), [119](<Cockpit/Scripts/Systems/Weapon_System.lua#L119>), [120](<Cockpit/Scripts/Systems/Weapon_System.lua#L120>), [123](<Cockpit/Scripts/Systems/Weapon_System.lua#L123>), [125](<Cockpit/Scripts/Systems/Weapon_System.lua#L125>), [275](<Cockpit/Scripts/Systems/Weapon_System.lua#L275>), [278](<Cockpit/Scripts/Systems/Weapon_System.lua#L278>), [300](<Cockpit/Scripts/Systems/Weapon_System.lua#L300>), [302](<Cockpit/Scripts/Systems/Weapon_System.lua#L302>), [304](<Cockpit/Scripts/Systems/Weapon_System.lua#L304>), [307](<Cockpit/Scripts/Systems/Weapon_System.lua#L307>), [1247](<Cockpit/Scripts/Systems/Weapon_System.lua#L1247>), [1824](<Cockpit/Scripts/Systems/Weapon_System.lua#L1824>)

</details>

## EFM callbacks

These are DLL entry points called by DCS through the EFM API, rather than dynamically resolved CockpitBase symbols. Match their declarations to [wHumanCustomPhysicsAPI.h](EFM/include/FM/wHumanCustomPhysicsAPI.h) and [wHumanCustomPhysicsAPI_ImplementationDeclare.h](EFM/include/FM/wHumanCustomPhysicsAPI_ImplementationDeclare.h). Implementations are in [RAPTOR.cpp](EFM/source/RAPTOR.cpp); [dllmain.cpp](EFM/source/dllmain.cpp) is the Windows DLL lifecycle entry.

- [`ed_fm_add_local_force`](<EFM/source/RAPTOR.cpp#L162>)
- [`ed_fm_add_local_moment`](<EFM/source/RAPTOR.cpp#L171>)
- [`ed_fm_simulate`](<EFM/source/RAPTOR.cpp#L872>)
- [`ed_fm_set_atmosphere`](<EFM/source/RAPTOR.cpp#L883>)
- [`ed_fm_suspension_feedback`](<EFM/source/RAPTOR.cpp#L905>)
- [`ed_fm_set_surface`](<EFM/source/RAPTOR.cpp#L925>)
- [`ed_fm_set_current_mass_state`](<EFM/source/RAPTOR.cpp#L934>)
- [`ed_fm_set_current_state`](<EFM/source/RAPTOR.cpp#L950>)
- [`ed_fm_set_current_state_body_axis`](<EFM/source/RAPTOR.cpp#L966>)
- [`ed_fm_set_command`](<EFM/source/RAPTOR.cpp#L1000>)
- [`ed_fm_change_mass`](<EFM/source/RAPTOR.cpp#L1132>)
- [`ed_fm_set_internal_fuel`](<EFM/source/RAPTOR.cpp#L1146>)
- [`ed_fm_get_internal_fuel`](<EFM/source/RAPTOR.cpp#L1153>)
- [`ed_fm_set_external_fuel`](<EFM/source/RAPTOR.cpp#L1157>)
- [`ed_fm_get_external_fuel`](<EFM/source/RAPTOR.cpp#L1180>)
- [`ed_fm_set_fc3_cockpit_draw_args_v2`](<EFM/source/RAPTOR.cpp#L1184>)
- [`ed_fm_set_draw_args_v2`](<EFM/source/RAPTOR.cpp#L1188>)
- [`ed_fm_configure`](<EFM/source/RAPTOR.cpp#L1295>)
- [`ed_fm_get_param`](<EFM/source/RAPTOR.cpp#L1323>)
- [`ed_fm_refueling_add_fuel`](<EFM/source/RAPTOR.cpp#L1401>)
- [`ed_fm_unlimited_fuel`](<EFM/source/RAPTOR.cpp#L1428>)
- [`ed_fm_set_easy_flight`](<EFM/source/RAPTOR.cpp#L1429>)
- [`ed_fm_set_immortal`](<EFM/source/RAPTOR.cpp#L1430>)
- [`ed_fm_on_damage`](<EFM/source/RAPTOR.cpp#L1432>)
- [`ed_fm_on_planned_failure`](<EFM/source/RAPTOR.cpp#L1472>)
- [`ed_fm_need_to_be_repaired`](<EFM/source/RAPTOR.cpp#L1482>)
- [`ed_fm_repair`](<EFM/source/RAPTOR.cpp#L1492>)
- [`ed_fm_pop_simulation_event`](<EFM/source/RAPTOR.cpp#L1505>)
- [`ed_fm_push_simulation_event`](<EFM/source/RAPTOR.cpp#L1519>)
- [`ed_fm_cold_start`](<EFM/source/RAPTOR.cpp#L1524>)
- [`ed_fm_hot_start`](<EFM/source/RAPTOR.cpp#L1551>)
- [`ed_fm_hot_start_in_air`](<EFM/source/RAPTOR.cpp#L1583>)
- [`ed_fm_release`](<EFM/source/RAPTOR.cpp#L1615>)
- [`ed_fm_get_shake_amplitude`](<EFM/source/RAPTOR.cpp#L1644>)
- [`ed_fm_add_local_force_component`](<EFM/source/RAPTOR.cpp#L1648>)
- [`ed_fm_add_global_force_component`](<EFM/source/RAPTOR.cpp#L1649>)
- [`ed_fm_add_local_moment_component`](<EFM/source/RAPTOR.cpp#L1650>)
- [`ed_fm_add_global_moment_component`](<EFM/source/RAPTOR.cpp#L1651>)
- [`ed_fm_enable_debug_info`](<EFM/source/RAPTOR.cpp#L1652>)
- [`ed_fm_LERX_vortex_update`](<EFM/source/RAPTOR.cpp#L1654>)

The component force/moment callbacks and `ed_fm_enable_debug_info` currently return false. Their presence is not a claim that those optional features are implemented. The build also exports `f22_build_identity`, generated by [build_identity.cmake](tools/build_identity.cmake); it is diagnostic metadata, not a DCS simulation callback.

## Saved Games and mission hooks

These are outside the aircraft directory. Installed folder at inventory time: `C:\Users\Ethans Desktop 2.0\Saved Games\DCS\Scripts\Hooks`. They register through `DCS.setUserCallbacks` and may use `net.dostring_in` to enter the export or mission Lua state. They are diagnostic automation, not requirements for normal aircraft operation.

| Hook | Installed at inventory time | Activation and effects |
|---|---|---|
| [F22ConvoyAutoTest.lua](tools/diagnostics/F22ConvoyAutoTest.lua) | Yes | Dedicated Convoy/Systems/All-Systems/GMT/SDB/SAR diagnostic mission names; command-driving, cross-state reads, reports and pause. Loads dependencies from `Scripts/F22ConvoyTest/` **before** mission gating |
| `F22DogfightValidation.lua` | Yes; no repository counterpart found | `F22-Dogfight-Validation.miz` or `F22-Sensor-Fusion-Validation.miz`; commands, reports and pause. Hardcoded external control file under `Documents/Codex/2026-10-24/o/work/f22-dogfight-control.txt`. Uses numeric device IDs |
| [F22EWTrialHook.lua](tools/diagnostics/F22EWTrialHook.lua) | Yes | `F22-EW-Duel.miz`; weapon/radar/EW commands, mission flag 5102 and reporting |
| `F22GroundRegressionHook.lua` | Yes; no repository counterpart found | `F22-Ground-Regression.miz`; device 4 command 111, device 14 command 10601, timed pause |
| [F22NativePreview.lua](tools/F22NativePreview.lua) | Yes | `F22-HUD-Native-Validation.miz`; camera/commands/screenshots/pause; control file `Logs/f22-native-control.txt` under Saved Games |
| [F22TrimTelemetry.lua](tools/diagnostics/F22TrimTelemetry.lua) | Yes | Aircraft/instrumentation gating, not a dedicated mission-name gate; telemetry to `Logs/F22-Trim`, up to 20 Hz and 3600 seconds |
| [F22RcsTelemetry.lua](tools/diagnostics/F22RcsTelemetry.lua) | No | Source-only at this snapshot; `F22-RCS-SAM-Qualification.miz`, passive one-second observations, at most 600 samples |

Mission-side `world.addEventHandler` registrations are in [AllSystemsFixture.lua](tools/diagnostics/AllSystemsFixture.lua), [ConvoyTestMission.lua](tools/diagnostics/ConvoyTestMission.lua) and [F22EWTrialMission.lua](tools/diagnostics/F22EWTrialMission.lua). Check mission event fields and cross-state return serialization if a diagnostic breaks after an update.

The installed hook hashes below distinguish local installation from repository source. “Same” only means byte-identical at inventory time, not runtime validation.

| Installed file | Source match | Installed SHA-256 |
|---|---|---|
| `F22ConvoyAutoTest.lua` | Same | `c4f4c8407a3ea30cbcac9bb57ccd11ac580f34db671b1c78caa7e884b9aaa55e` |
| `F22DogfightValidation.lua` | No repository counterpart | `72e4f90ef029c95227d2a20c3487e5a0d3727a21c51120ce0e270865b617af2e` |
| `F22EWTrialHook.lua` | DIFFERENT from repository source | `d14bb2fe7a8e76ad3e386e4381a27a907eaa54397f184838900e4acd276203b5` |
| `F22GroundRegressionHook.lua` | No repository counterpart | `d02d9fc4ce43ce93ade228255667c8f5214165ce71a9601b7f4960e64b356cea` |
| `F22NativePreview.lua` | DIFFERENT from repository source | `275da49485131451c5ffcbd0296f9d8d7cfdd075084b543fa4207321476686d6` |
| `F22TrimTelemetry.lua` | Same | `9af5efbdd7381a1543938d96a8f5870390b1c51b30f37568cf2e1d4ac6eae2ea` |

## DLL snapshot

Read from PE headers on disk for this inventory. Timestamps are raw PE values, not a release date; size is `SizeOfImage`, not file length. `ucrtbase.dll` is the Windows runtime from System32; other files are from `D:\DCS\bin`. These are comparison baselines, **not** a list of universally accepted profiles. Each owner has its own version gates, including legacy profiles in some owners.

| DLL | PE timestamp | Image size | SHA-256 |
|---|---|---|---|
| `CockpitBase.dll` | `0x6adbad09` | `0x68e000` | `fb0a09be70627c7790dea1527cedfee43082bb8b112484d5c85be1d99d33de95` |
| `dx11backend.dll` | `0x6acb8051` | `0x199000` | `d19d5125939b1d81ffabb042b4d08af93fc70525fe5aa10a7c7252dee6884976` |
| `EDCore.dll` | `0x6acb8049` | `0xaad000` | `43fe58da88a0f93ae012d7226d991ed4fbbbf8657f3cc32261b70e55a29e5391` |
| `edObjects.dll` | `0x6ad87426` | `0x46000` | `53921811f0b0ec487a7615dba8262dad622a94908c84d64528fa3fd62ea5102f` |
| `enlight.dll` | `0x6acb8107` | `0xa9000` | `54b2aeb87ea942bf520ed9d3055cbc0121cce7002f268b2a92790bec82d93c2c` |
| `GraphicsCore.dll` | `0x6acb805c` | `0x12a000` | `2991705183b9b91b93716e06791149eeb377aace1b8c5429be3136d53683e192` |
| `GraphicsVista.dll` | `0x6acb8063` | `0x62000` | `2c33440947bed14e3eadc1e3fbe9b686b9c6d522c88fe27e68d82965a5722591` |
| `Inter.dll` | `0x6acb804f` | `0xe38000` | `735ed4b4e0726467bf4abd4661af461b740050a010ece51e71e30cc63d290bc3` |
| `Renderer.dll` | `0x6acb804e` | `0x1f000` | `a1e857bcfee43f7bc7660ea7aba44d12ecf6c42e8a4f02b3d0240736e83d8ec9` |
| `SceneRenderer.dll` | `0x6acb811a` | `0x70000` | `f1c79790c8b6f6a23b4d2baf8c174bba2bff8a8af9852a34b1e55d9d52222272` |
| `ucrtbase.dll` | `0x3f426c5b` | `0x14c000` | `dedb7611e1abc1ff3852dcac3d4c93a048d729e25b061973b9969f22698f14ca` |
| `Visualizer.dll` | `0x6ad87745` | `0x340000` | `5d30a277d955ab1beceb61aaada61adb74737a52a9ad35346d6df22f1e2ea689` |
| `Weapons.dll` | `0x6ad66192` | `0x277000` | `1d5af83082eb37d12c3b8c66821081ca3c7f2563218467e94f80f2c87786d62c` |
| `WeaponsBase.dll` | `0x6ad65ebe` | `0x10b000` | `de2d4188e06767f5d728ab871d2c39c05f0c6702b63734e49124376984523e30` |
| `World.dll` | `0x6acb804e` | `0x14000` | `80f5bb2f83db6c5023727ff5097ca98a4069ddc767a1881638fc81353b310793` |
| `WorldGeneral.dll` | `0x6adbace0` | `0x127b000` | `83d36b10205234da58b4a98dd06f75a84d6f3e13826d0a123e482eb53a7b8265` |
| `wRadio.dll` | `0x6ad874c1` | `0x153000` | `8592f9482828de36e6b0db016b2ccd11f90d40dc4862e673dd62a1f87bda89fe` |

## Exact native export index

Each entry preserves the complete decorated name passed to `GetProcAddress` directly or through the owner's binding helper. Adjacent C++ string literals are joined. The DLL column reports where that export was found among modules named by that owner in the **disk snapshot** above; the linked call and its local module variable define the actual binding. If more than one module matches, review the call rather than choosing from the table. RVAs are observed export addresses, **not offsets to copy into code**.

This scan covers `EFM/source` and `EFM/include`, excluding tests and external research tools. Windows API imports, standard D3D11/COM interfaces and project-local calls are not counted as private DCS export bindings. The private function calls that have no exported name are covered separately by the ABI ledger.

### ccParametersAPI

[EFM/include/Cockpit/ccParametersAPI.h](<EFM/include/Cockpit/ccParametersAPI.h>) — 6 references. Source SHA-256: `cf8d79a785ec67e97c60f216c6bb25ef626c5fcd5c463b6ed07e7cfc24301419`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [41](<EFM/include/Cockpit/ccParametersAPI.h#L41>) | `CockpitBase.dll + 0x304c50` | `ed_cockpit_get_parameter_handle` |
| [42](<EFM/include/Cockpit/ccParametersAPI.h#L42>) | `CockpitBase.dll + 0x304c80` | `ed_cockpit_update_parameter_with_number` |
| [43](<EFM/include/Cockpit/ccParametersAPI.h#L43>) | `CockpitBase.dll + 0x304c90` | `ed_cockpit_update_parameter_with_string` |
| [44](<EFM/include/Cockpit/ccParametersAPI.h#L44>) | `CockpitBase.dll + 0x304c60` | `ed_cockpit_parameter_value_to_number` |
| [45](<EFM/include/Cockpit/ccParametersAPI.h#L45>) | `CockpitBase.dll + 0x304c70` | `ed_cockpit_parameter_value_to_string` |
| [46](<EFM/include/Cockpit/ccParametersAPI.h#L46>) | `CockpitBase.dll + 0x304c40` | `ed_cockpit_compare_parameters` |

</details>

### GroundVideoPhaseProbe

[EFM/source/GroundVideoPhaseProbe.cpp](<EFM/source/GroundVideoPhaseProbe.cpp>) — 6 references. Source SHA-256: `cdb7ee165c2cd6bba3a1e1d33480f2c87d2be21a73cce49a881f34047abe62fd`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [191](<EFM/source/GroundVideoPhaseProbe.cpp#L191>) | `EDCore.dll + 0x8f9d0` | `?isActive@RenderingThread@ed@@YA_NXZ` |
| [192](<EFM/source/GroundVideoPhaseProbe.cpp#L192>) | `EDCore.dll + 0x8f9a0` | `?inRenderThread@RenderingThread@ed@@YA_NXZ` |
| [194](<EFM/source/GroundVideoPhaseProbe.cpp#L194>) | `EDCore.dll + 0x8f6f0` | `?callFunction@RenderingThread@ed@@YAXAEBV?$function@$$A6AXXZ@std@@PEBD@Z` |
| [196](<EFM/source/GroundVideoPhaseProbe.cpp#L196>) | `GraphicsCore.dll + 0xbe7d0` | `?registerRendererCallback@Graphics@@YAXPEAVRendererCallback@1@W4RendererCallbackEvent@1@H@Z` |
| [197](<EFM/source/GroundVideoPhaseProbe.cpp#L197>) | `Renderer.dll + 0x1a6d8` | `?pRenderApi@RenderAPI@@3PEAUIRenderAPI@1@EA` |
| [198](<EFM/source/GroundVideoPhaseProbe.cpp#L198>) | `dx11backend.dll + 0xb2a60` | `??_7DX11Renderer@RenderAPI@@6B@` |

</details>

### GroundVideoProbe

[EFM/source/GroundVideoProbe.h](<EFM/source/GroundVideoProbe.h>) — 9 references. Source SHA-256: `ab86b5993e0ca569d15cf94c4e7d9d7f25a96810ae51e4b0a7ea0c4e7e99a2e1`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [77](<EFM/source/GroundVideoProbe.h#L77>) | `Renderer.dll + 0x1a6d8` | `?pRenderApi@RenderAPI@@3PEAUIRenderAPI@1@EA` |
| [80](<EFM/source/GroundVideoProbe.h#L80>) | `dx11backend.dll + 0xb2a60` | `??_7DX11Renderer@RenderAPI@@6B@` |
| [84](<EFM/source/GroundVideoProbe.h#L84>) | `dx11backend.dll + 0x162b0` | `?getRenderTargetInternal@DX11Renderer@RenderAPI@@AEAA?AV?$Ptr@UITexture@RenderAPI@@UDeleter@12@@ed@@PEBD@Z` |
| [85](<EFM/source/GroundVideoProbe.h#L85>) | `dx11backend.dll + 0x50e0` | `?getDevice@DX11Renderer@RenderAPI@@QEAAPEAUID3D11Device@@XZ` |
| [86](<EFM/source/GroundVideoProbe.h#L86>) | `dx11backend.dll + 0x50f0` | `?getDeviceContext@DX11Renderer@RenderAPI@@QEAAPEAUID3D11DeviceContext@@XZ` |
| [91](<EFM/source/GroundVideoProbe.h#L91>) | `EDCore.dll + 0x8f9a0` | `?inRenderThread@RenderingThread@ed@@YA_NXZ` |
| [103](<EFM/source/GroundVideoProbe.h#L103>) | `dx11backend.dll + 0x16470` | `?getResourcesList@DX11Renderer@RenderAPI@@UEAAPEBDXZ` |
| [104](<EFM/source/GroundVideoProbe.h#L104>) | `dx11backend.dll + 0x158f0` | `?freeStringMem@DX11Renderer@RenderAPI@@UEAAXPEBD@Z` |
| [185](<EFM/source/GroundVideoProbe.h#L185>) | `EDCore.dll + 0x8f6f0` | `?callFunction@RenderingThread@ed@@YAXAEBV?$function@$$A6AXXZ@std@@PEBD@Z` |

</details>

### NativeAGWeapons

[EFM/source/NativeAGWeapons.cpp](<EFM/source/NativeAGWeapons.cpp>) — 5 references. Source SHA-256: `00e7eea82de058594b7213b1e7973c1ad64035ecf13e119a17740e5437eebb61`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [69](<EFM/source/NativeAGWeapons.cpp#L69>) | `CockpitBase.dll + 0x4447b0` | `??0BombSight@cockpit@@QEAA@PEBV?$WindTableProxy_@M@weapon_base@@@Z` |
| [70](<EFM/source/NativeAGWeapons.cpp#L70>) | `CockpitBase.dll + 0x360130` | `??1BombSight@cockpit@@UEAA@XZ` |
| [71](<EFM/source/NativeAGWeapons.cpp#L71>) | `CockpitBase.dll + 0x447810` | `?setBombType@BombSight@cockpit@@QEAAXAEBVwsType@@@Z` |
| [72](<EFM/source/NativeAGWeapons.cpp#L72>) | `CockpitBase.dll + 0x445830` | `?calculate_aim_point@BombSight@cockpit@@UEAA_NAEBVVec3f@osg@@0NAEANAEAVVec3d@4@@Z` |
| [74](<EFM/source/NativeAGWeapons.cpp#L74>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |

</details>

### NativeAesaRadar

[EFM/source/NativeAesaRadar.cpp](<EFM/source/NativeAesaRadar.cpp>) — 18 references. Source SHA-256: `366c4a885e7b92224a149b5c378f678b9a20a0efe90d4b28ace66fae0db35b5e`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [106](<EFM/source/NativeAesaRadar.cpp#L106>) | `WorldGeneral.dll + 0x838a0` | `?IsFlag@MovingObject@@QEBA?B_NH@Z` |
| [126](<EFM/source/NativeAesaRadar.cpp#L126>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |
| [127](<EFM/source/NativeAesaRadar.cpp#L127>) | `CockpitBase.dll + 0x4f3830` | `?c_LA@cockpit@@YAPEAVIwoLA@@XZ` |
| [128](<EFM/source/NativeAesaRadar.cpp#L128>) | `CockpitBase.dll + 0x2dc900` | `?binding_context@cockpit@@YAPEAVccCockpitContext@1@XZ` |
| [130](<EFM/source/NativeAesaRadar.cpp#L130>) | `CockpitBase.dll + 0x2c9180` | `?get_wide_device@ccCockpitContext@cockpit@@QEAAPEAVavDevice@2@I@Z` |
| [131](<EFM/source/NativeAesaRadar.cpp#L131>) | `CockpitBase.dll + 0x4f3b30` | `?c_mark_radar_emitter_active@cockpit@@YAX_N@Z` |
| [132](<EFM/source/NativeAesaRadar.cpp#L132>) | `CockpitBase.dll + 0x546d38` | `??_7avLuaDevice@cockpit@@6BccContextRelatedObject@1@@` |
| [133](<EFM/source/NativeAesaRadar.cpp#L133>) | `CockpitBase.dll + 0x3452b0` | `?update@avLuaDevice@cockpit@@UEAAXXZ` |
| [134](<EFM/source/NativeAesaRadar.cpp#L134>) | `WorldGeneral.dll + 0x83840` | `?GetPoint@MovingObject@@UEAA?AVVec3d@osg@@XZ` |
| [135](<EFM/source/NativeAesaRadar.cpp#L135>) | `WorldGeneral.dll + 0x83cb0` | `?VectorVelocity@MovingObject@@UEBAAEBVVec3f@osg@@XZ` |
| [136](<EFM/source/NativeAesaRadar.cpp#L136>) | `WorldGeneral.dll + 0x83c20` | `?Type@MovingObject@@QEBAAEBVwsType@@XZ` |
| [137](<EFM/source/NativeAesaRadar.cpp#L137>) | `WorldGeneral.dll + 0x83880` | `?IsDead@MovingObject@@UEBA_NXZ` |
| [139](<EFM/source/NativeAesaRadar.cpp#L139>) | `WorldGeneral.dll + 0x83610` | `?Coalition@MovingObject@@QEBA?BW4wcCoalitionName@@XZ` |
| [140](<EFM/source/NativeAesaRadar.cpp#L140>) | `WorldGeneral.dll + 0x4b210` | `?Position@MovingObject@@UEAAAEBV?$wPosition3@M@@XZ` |
| [142](<EFM/source/NativeAesaRadar.cpp#L142>) | `edObjects.dll + 0x37c0` | `?intersectSegment@@YAPEBDAEBVISceneObject@@AEBVVec3d@osg@@1AEAV23@AEAN2@Z` |
| [143](<EFM/source/NativeAesaRadar.cpp#L143>) | `edObjects.dll + 0x3fae8` | `?instance@viObjectManager@@2PEAV1@EA` |
| [144](<EFM/source/NativeAesaRadar.cpp#L144>) | `edObjects.dll + 0x40060` | `?instance@RegisterManager@@2PEAV1@EA` |
| [145](<EFM/source/NativeAesaRadar.cpp#L145>) | `WorldGeneral.dll + 0x28cd10` | `?globalLand@@3PEAVwTerrain@@EA` |

</details>

### NativeAltimetry

[EFM/source/NativeAltimetry.cpp](<EFM/source/NativeAltimetry.cpp>) — 1 references. Source SHA-256: `e4701fd21b7140fef1754d95b370f0919326a5b2e3bf953736b0fbaecee4c003`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [50](<EFM/source/NativeAltimetry.cpp#L50>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |

</details>

### NativeContactIdentity

[EFM/source/NativeContactIdentity.cpp](<EFM/source/NativeContactIdentity.cpp>) — 5 references. Source SHA-256: `64e065fccde964245cf0baa4504c63f91b93807f9c8fb69d60cfb68ae6e0e951`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [85](<EFM/source/NativeContactIdentity.cpp#L85>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |
| [86](<EFM/source/NativeContactIdentity.cpp#L86>) | `CockpitBase.dll + 0x4f3830` | `?c_LA@cockpit@@YAPEAVIwoLA@@XZ` |
| [88](<EFM/source/NativeContactIdentity.cpp#L88>) | `WorldGeneral.dll + 0x83610` | `?Coalition@MovingObject@@QEBA?BW4wcCoalitionName@@XZ` |
| [89](<EFM/source/NativeContactIdentity.cpp#L89>) | `WorldGeneral.dll + 0x838a0` | `?IsFlag@MovingObject@@QEBA?B_NH@Z` |
| [90](<EFM/source/NativeContactIdentity.cpp#L90>) | `WorldGeneral.dll + 0x83880` | `?IsDead@MovingObject@@UEBA_NXZ` |

</details>

### NativeDatalink

[EFM/source/NativeDatalink.cpp](<EFM/source/NativeDatalink.cpp>) — 41 references. Source SHA-256: `8f643920f6903226fc7e69802dc639e3070fa439962bb10739e044a0c9783f6f`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [157](<EFM/source/NativeDatalink.cpp#L157>) | `wRadio.dll + 0x36770` | `??0wDatalinkCommunicator@@QEAA@V?$cPointerTemplate@VMovingObject@@@@IIPEAVIwTransiver@@W4DatalinkTypes@@PEAVNetSendTransiverStatus@0@@Z` |
| [158](<EFM/source/NativeDatalink.cpp#L158>) | `wRadio.dll + 0x36f40` | `??1wDatalinkCommunicator@@UEAA@XZ` |
| [159](<EFM/source/NativeDatalink.cpp#L159>) | `wRadio.dll + 0x302a0` | `??0wTransiverOwner@@QEAA@_N@Z` |
| [160](<EFM/source/NativeDatalink.cpp#L160>) | `wRadio.dll + 0x309d0` | `??1wTransiverOwner@@UEAA@XZ` |
| [161](<EFM/source/NativeDatalink.cpp#L161>) | `wRadio.dll + 0x2ba50` | `??0DlinkNetSendTransiverStatusCmn@@QEAA@W4DatalinkTypes@@V?$cPointerTemplate@VMovingObject@@@@@Z` |
| [162](<EFM/source/NativeDatalink.cpp#L162>) | `wRadio.dll + 0x374a0` | `?get_msgs_gueue@wDatalinkCommunicator@@UEAAAEAV?$list@Udatalink_msg@@V?$allocator@Udatalink_msg@@@ed@@@ed@@XZ` |
| [163](<EFM/source/NativeDatalink.cpp#L163>) | `wRadio.dll + 0x38550` | `?setEnabledReceiverBits@wDatalinkCommunicator@@UEAAXAEBV?$bitset@$0CA@@std@@@Z` |
| [164](<EFM/source/NativeDatalink.cpp#L164>) | `wRadio.dll + 0x2a980` | `?setDefaultTransceiversBits@wCommunicator@@UEAAXAEBV?$bitset@$0CA@@std@@@Z` |
| [165](<EFM/source/NativeDatalink.cpp#L165>) | `EDCore.dll + 0x1d400` | `??0LinkBase@@QEAA@XZ` |
| [165](<EFM/source/NativeDatalink.cpp#L165>) | `EDCore.dll + 0x1d420` | `??1LinkBase@@QEAA@XZ` |
| [166](<EFM/source/NativeDatalink.cpp#L166>) | `EDCore.dll + 0x1d4e0` | `?Set@LinkBase@@IEAAXPEAVLinkHost@@@Z` |
| [167](<EFM/source/NativeDatalink.cpp#L167>) | `CockpitBase.dll + 0x4f3830` | `?c_LA@cockpit@@YAPEAVIwoLA@@XZ` |
| [168](<EFM/source/NativeDatalink.cpp#L168>) | `wRadio.dll + 0x2d340` | `?getCommunicator@wDatalinkCommunicator@@UEAAAEAVwCommunicator@@XZ` |
| [169](<EFM/source/NativeDatalink.cpp#L169>) | `wRadio.dll + 0x29cd0` | `?getTransiver@wCommunicator@@QEBAPEAVIwTransiver@@H@Z` |
| [170](<EFM/source/NativeDatalink.cpp#L170>) | `wRadio.dll + 0x4ed60` | `?setDevices@wTransiver@@UEAAXNN@Z` |
| [171](<EFM/source/NativeDatalink.cpp#L171>) | `wRadio.dll + 0x4ecf0` | `?setBody@wTransiver@@UEAAXPEAVviObject@@@Z` |
| [172](<EFM/source/NativeDatalink.cpp#L172>) | `wRadio.dll + 0x4ed90` | `?setExactFrequency@wTransiver@@UEAAXN@Z` |
| [173](<EFM/source/NativeDatalink.cpp#L173>) | `wRadio.dll + 0x4ecb0` | `?setBandWidth@wTransiver@@UEAAXN@Z` |
| [174](<EFM/source/NativeDatalink.cpp#L174>) | `wRadio.dll + 0x4ee10` | `?setModulation@wTransiver@@UEAAXW4wModulation@@@Z` |
| [175](<EFM/source/NativeDatalink.cpp#L175>) | `wRadio.dll + 0x4f070` | `?setUseFrequencySelectivity@wTransiver@@UEAAX_N0@Z` |
| [176](<EFM/source/NativeDatalink.cpp#L176>) | `wRadio.dll + 0x4f000` | `?setReceiverOnOff@wTransiver@@UEAAX_N@Z` |
| [177](<EFM/source/NativeDatalink.cpp#L177>) | `wRadio.dll + 0x4f010` | `?setTransmitterOnOff@wTransiver@@UEAAX_N@Z` |
| [178](<EFM/source/NativeDatalink.cpp#L178>) | `wRadio.dll + 0x4f1c0` | `?update@wTransiver@@UEAAXXZ` |
| [179](<EFM/source/NativeDatalink.cpp#L179>) | `wRadio.dll + 0x382c0` | `?send_msg@wDatalinkCommunicator@@UEAAXAEBUdatalink_msg@@@Z` |
| [180](<EFM/source/NativeDatalink.cpp#L180>) | `WorldGeneral.dll + 0x83610` | `?Coalition@MovingObject@@QEBA?BW4wcCoalitionName@@XZ` |
| [181](<EFM/source/NativeDatalink.cpp#L181>) | `WorldGeneral.dll + 0x83c20` | `?Type@MovingObject@@QEBAAEBVwsType@@XZ` |
| [182](<EFM/source/NativeDatalink.cpp#L182>) | `WorldGeneral.dll + 0x84880` | `?getGroup@@YAPEAVwControl@@PEBVMovingObject@@@Z` |
| [183](<EFM/source/NativeDatalink.cpp#L183>) | `WorldGeneral.dll + 0x505b0` | `?GetCoords@MapCoords@MapCoordsSpace@@SAXNNAEAVVec3d@osg@@@Z` |
| [184](<EFM/source/NativeDatalink.cpp#L184>) | `WorldGeneral.dll + 0x83840` | `?GetPoint@MovingObject@@UEAA?AVVec3d@osg@@XZ` |
| [185](<EFM/source/NativeDatalink.cpp#L185>) | `WorldGeneral.dll + 0x83cb0` | `?VectorVelocity@MovingObject@@UEBAAEBVVec3f@osg@@XZ` |
| [186](<EFM/source/NativeDatalink.cpp#L186>) | `wRadio.dll + 0x8a7f0` | `?parse@msgParser@TADIL_J@@SA_NAEBV?$basic_string@D@ed@@@Z` |
| [187](<EFM/source/NativeDatalink.cpp#L187>) | `wRadio.dll + 0x86d90` | `?getInt@msgParser@TADIL_J@@SA?BHW4DataElement@2@@Z` |
| [188](<EFM/source/NativeDatalink.cpp#L188>) | `wRadio.dll + 0x8b7d0` | `?unpackAirPPLI@msgPacker@TADIL_J@@SAHAEAUDataAirPPLI@2@@Z` |
| [189](<EFM/source/NativeDatalink.cpp#L189>) | `wRadio.dll + 0x8bb10` | `?unpackAirTrack@msgPacker@TADIL_J@@SAHAEAUDataAirTrack@2@@Z` |
| [190](<EFM/source/NativeDatalink.cpp#L190>) | `wRadio.dll + 0x8bc50` | `?unpackFreeText@msgPacker@TADIL_J@@SAHAEAV?$basic_string@D@ed@@@Z` |
| [191](<EFM/source/NativeDatalink.cpp#L191>) | `wRadio.dll + 0x86870` | `?parseExtensionMessage@TADIL_J@@YA?AW4ExtensionMessage@1@AEBV?$basic_string@D@ed@@AEAV34@@Z` |
| [192](<EFM/source/NativeDatalink.cpp#L192>) | `wRadio.dll + 0x8c480` | `?extract_FighterToFighterAirTrack@TADIL_J@@YAXAEBV?$basic_string@D@ed@@AEAUDataAirTrack@1@@Z` |
| [193](<EFM/source/NativeDatalink.cpp#L193>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |
| [198](<EFM/source/NativeDatalink.cpp#L198>) | `WorldGeneral.dll + 0x50760` | `?LatLon@MapCoords@MapCoordsSpace@@SAXNNAEAN0@Z` |
| [199](<EFM/source/NativeDatalink.cpp#L199>) | `wRadio.dll + 0x89a80` | `?packAirPPLI@msgPacker@TADIL_J@@SAHAEBUDataAirPPLI@2@AEAV?$basic_string@D@ed@@@Z` |
| [202](<EFM/source/NativeDatalink.cpp#L202>) | `CockpitBase.dll + 0x648008` | `?contexts_ptr@ccCockpitContext@cockpit@@0PAPEAV12@A` |

</details>

### NativeGroundSensor

[EFM/source/NativeGroundSensor.cpp](<EFM/source/NativeGroundSensor.cpp>) — 12 references. Source SHA-256: `3bbc5277ba6d120be61d4f449a38201783b2ca279de3d074e5a10ca1cf77b48f`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [92](<EFM/source/NativeGroundSensor.cpp#L92>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |
| [93](<EFM/source/NativeGroundSensor.cpp#L93>) | `CockpitBase.dll + 0x4f3830` | `?c_LA@cockpit@@YAPEAVIwoLA@@XZ` |
| [94](<EFM/source/NativeGroundSensor.cpp#L94>) | `WorldGeneral.dll + 0x83840` | `?GetPoint@MovingObject@@UEAA?AVVec3d@osg@@XZ` |
| [95](<EFM/source/NativeGroundSensor.cpp#L95>) | `WorldGeneral.dll + 0x83c20` | `?Type@MovingObject@@QEBAAEBVwsType@@XZ` |
| [96](<EFM/source/NativeGroundSensor.cpp#L96>) | `WorldGeneral.dll + 0x83880` | `?IsDead@MovingObject@@UEBA_NXZ` |
| [97](<EFM/source/NativeGroundSensor.cpp#L97>) | `WorldGeneral.dll + 0x838a0` | `?IsFlag@MovingObject@@QEBA?B_NH@Z` |
| [98](<EFM/source/NativeGroundSensor.cpp#L98>) | `GraphicsVista.dll + 0x1e480` | `??0Camera@Graphics@@QEAA@W4Type@01@@Z` |
| [99](<EFM/source/NativeGroundSensor.cpp#L99>) | `GraphicsVista.dll + 0x1e620` | `?getClipVolume@Camera@Graphics@@QEBAPEBVClipVolume@@XZ` |
| [100](<EFM/source/NativeGroundSensor.cpp#L100>) | `WorldGeneral.dll + 0x4b210` | `?Position@MovingObject@@UEAAAEBV?$wPosition3@M@@XZ` |
| [101](<EFM/source/NativeGroundSensor.cpp#L101>) | `edObjects.dll + 0x3fae8` | `?instance@viObjectManager@@2PEAV1@EA` |
| [102](<EFM/source/NativeGroundSensor.cpp#L102>) | `WorldGeneral.dll + 0x28cd10` | `?globalLand@@3PEAVwTerrain@@EA` |
| [103](<EFM/source/NativeGroundSensor.cpp#L103>) | `edObjects.dll + 0x37c0` | `?intersectSegment@@YAPEBDAEBVISceneObject@@AEBVVec3d@osg@@1AEAV23@AEAN2@Z` |

</details>

### NativeGroundVideo

[EFM/source/NativeGroundVideo.cpp](<EFM/source/NativeGroundVideo.cpp>) — 8 references. Source SHA-256: `184a1758e92ab28892f41b54c9c4cc43a3f0381158662068e7dde6122222f552`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [83](<EFM/source/NativeGroundVideo.cpp#L83>) | `CockpitBase.dll + 0x2dc900` | `?binding_context@cockpit@@YAPEAVccCockpitContext@1@XZ` |
| [84](<EFM/source/NativeGroundVideo.cpp#L84>) | `CockpitBase.dll + 0x2c9180` | `?get_wide_device@ccCockpitContext@cockpit@@QEAAPEAVavDevice@2@I@Z` |
| [85](<EFM/source/NativeGroundVideo.cpp#L85>) | `CockpitBase.dll + 0x2c8fd0` | `?get_context@ccContextRelatedObject@cockpit@@QEBAPEAVccCockpitContext@2@XZ` |
| [86](<EFM/source/NativeGroundVideo.cpp#L86>) | `CockpitBase.dll + 0x2ce370` | `?get_controller@ccDrawable@cockpit@@QEAAPEAVavDevice@2@XZ` |
| [87](<EFM/source/NativeGroundVideo.cpp#L87>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |
| [88](<EFM/source/NativeGroundVideo.cpp#L88>) | `GraphicsVista.dll + 0x1e480` | `??0Camera@Graphics@@QEAA@W4Type@01@@Z` |
| [89](<EFM/source/NativeGroundVideo.cpp#L89>) | `CockpitBase.dll + 0x65db98` | `?render_targets@ccDrawable@cockpit@@2V?$vector@PEAVccDrawable@cockpit@@V?$allocator@PEAVccDrawable@cockpit@@@ed@@@ed@@A` |
| [90](<EFM/source/NativeGroundVideo.cpp#L90>) | `CockpitBase.dll + 0x5581e0` | `??_7ccIndicator@cockpit@@6BccContextRelatedObject@1@@` |

</details>

### NativeGunSight

[EFM/source/NativeGunSight.cpp](<EFM/source/NativeGunSight.cpp>) — 8 references. Source SHA-256: `e3feb53ce698565485c8ba01ca03d6bf8c1b03e717d15e4536c835f45fd283e0`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [114](<EFM/source/NativeGunSight.cpp#L114>) | `CockpitBase.dll + 0x2dc900` | `?binding_context@cockpit@@YAPEAVccCockpitContext@1@XZ` |
| [116](<EFM/source/NativeGunSight.cpp#L116>) | `CockpitBase.dll + 0x2c9180` | `?get_wide_device@ccCockpitContext@cockpit@@QEAAPEAVavDevice@2@I@Z` |
| [118](<EFM/source/NativeGunSight.cpp#L118>) | `CockpitBase.dll + 0x361bd0` | `?get_cannon_shell@avSimpleWeaponSystem@cockpit@@AEAAPEBVwShellDescriptor@@XZ` |
| [120](<EFM/source/NativeGunSight.cpp#L120>) | `CockpitBase.dll + 0x54b8d8` | `??_7avSimpleWeaponSystem@cockpit@@6BccContextRelatedObject@1@@` |
| [122](<EFM/source/NativeGunSight.cpp#L122>) | `Weapons.dll + 0x11af10` | `??0CannonSight@@QEAA@AEBVwShellDescriptor@@@Z` |
| [123](<EFM/source/NativeGunSight.cpp#L123>) | `Weapons.dll + 0x114500` | `??1CannonSight@@QEAA@XZ` |
| [126](<EFM/source/NativeGunSight.cpp#L126>) | `Weapons.dll + 0x11f100` | `?sightTime@CannonSight@@QEAAHNNAEBVVec3d@osg@@QEAV?$IWindTable@MV?$Vector@$02M@Math@@@weapon_base@@AEAV23@N@Z` |
| [127](<EFM/source/NativeGunSight.cpp#L127>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |

</details>

### NativeIFF

[EFM/source/NativeIFF.cpp](<EFM/source/NativeIFF.cpp>) — 6 references. Source SHA-256: `05700d9ff209b3311b8d2fd37ae2a0af50748302ce3925050ee56e0e812a0212`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [123](<EFM/source/NativeIFF.cpp#L123>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |
| [124](<EFM/source/NativeIFF.cpp#L124>) | `CockpitBase.dll + 0x4f3830` | `?c_LA@cockpit@@YAPEAVIwoLA@@XZ` |
| [125](<EFM/source/NativeIFF.cpp#L125>) | `WorldGeneral.dll + 0x83840` | `?GetPoint@MovingObject@@UEAA?AVVec3d@osg@@XZ` |
| [126](<EFM/source/NativeIFF.cpp#L126>) | `WorldGeneral.dll + 0x4b210` | `?Position@MovingObject@@UEAAAEBV?$wPosition3@M@@XZ` |
| [127](<EFM/source/NativeIFF.cpp#L127>) | `WorldGeneral.dll + 0x83610` | `?Coalition@MovingObject@@QEBA?BW4wcCoalitionName@@XZ` |
| [128](<EFM/source/NativeIFF.cpp#L128>) | `WorldGeneral.dll + 0x11def0` | `?getInstance@IwWorldIFF@@SAPEAV1@XZ` |

</details>

### NativeIRST

[EFM/source/NativeIRST.cpp](<EFM/source/NativeIRST.cpp>) — 13 references. Source SHA-256: `182bfbbd58f9b7edb343de3dd7ea8fd69fd0dda6478dc3199074c296cbb877fe`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [100](<EFM/source/NativeIRST.cpp#L100>) | `CockpitBase.dll + 0x41e8f0` | `??0avIRSensor@cockpit@@QEAA@XZ` |
| [101](<EFM/source/NativeIRST.cpp#L101>) | `CockpitBase.dll + 0x41eb20` | `??1avIRSensor@cockpit@@UEAA@XZ` |
| [102](<EFM/source/NativeIRST.cpp#L102>) | `CockpitBase.dll + 0x41f3d0` | `?initialize@avIRSensor@cockpit@@UEAAXXZ` |
| [103](<EFM/source/NativeIRST.cpp#L103>) | `CockpitBase.dll + 0x359010` | `?update_platform_position@avPlatform@cockpit@@QEAAXXZ` |
| [104](<EFM/source/NativeIRST.cpp#L104>) | `CockpitBase.dll + 0x41f460` | `?search@avIRSensor@cockpit@@MEAAXXZ` |
| [105](<EFM/source/NativeIRST.cpp#L105>) | `CockpitBase.dll + 0x41fb70` | `?setElecPower@avIRSensor@cockpit@@UEAAX_N@Z` |
| [106](<EFM/source/NativeIRST.cpp#L106>) | `CockpitBase.dll + 0x358f30` | `?set_carrier@avPlatform@cockpit@@UEAAXPEAVMovingObject@@@Z` |
| [108](<EFM/source/NativeIRST.cpp#L108>) | `CockpitBase.dll + 0x358ec0` | `?setPlatformInitialLocalPosition@avPlatform@cockpit@@UEAAXAEBV?$wPosition3@N@@@Z` |
| [109](<EFM/source/NativeIRST.cpp#L109>) | `CockpitBase.dll + 0x363160` | `?setHalfApertureSize@avIRSensor@cockpit@@QEAAXM@Z` |
| [110](<EFM/source/NativeIRST.cpp#L110>) | `CockpitBase.dll + 0x41fbd0` | `?setTarget@avIRSensor@cockpit@@MEAAXPEAVMovingObject@@@Z` |
| [111](<EFM/source/NativeIRST.cpp#L111>) | `CockpitBase.dll + 0x358240` | `?getPlatformInitialPosition@avPlatform@cockpit@@QEBAAEBV?$wPosition3@N@@XZ` |
| [112](<EFM/source/NativeIRST.cpp#L112>) | `CockpitBase.dll + 0x4f3830` | `?c_LA@cockpit@@YAPEAVIwoLA@@XZ` |
| [113](<EFM/source/NativeIRST.cpp#L113>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |

</details>

### NativeMWS

[EFM/source/NativeMWS.cpp](<EFM/source/NativeMWS.cpp>) — 11 references. Source SHA-256: `21a93d69621ac5c4b3e019dc91cc372d4d61270476dfb84fae04d8f44a8fd794`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [83](<EFM/source/NativeMWS.cpp#L83>) | `CockpitBase.dll + 0x2dc900` | `?binding_context@cockpit@@YAPEAVccCockpitContext@1@XZ` |
| [85](<EFM/source/NativeMWS.cpp#L85>) | `CockpitBase.dll + 0x2c9180` | `?get_wide_device@ccCockpitContext@cockpit@@QEAAPEAVavDevice@2@I@Z` |
| [86](<EFM/source/NativeMWS.cpp#L86>) | `CockpitBase.dll + 0x425330` | `?update@avMLWS@cockpit@@UEAAXXZ` |
| [87](<EFM/source/NativeMWS.cpp#L87>) | `CockpitBase.dll + 0x422900` | `??0MWS_Threat@cockpit@@QEAA@XZ` |
| [88](<EFM/source/NativeMWS.cpp#L88>) | `CockpitBase.dll + 0x423020` | `??1MWS_Threat@cockpit@@QEAA@XZ` |
| [93](<EFM/source/NativeMWS.cpp#L93>) | `CockpitBase.dll + 0x423560` | `?ClearThreats@avMLWS@cockpit@@IEAAXXZ` |
| [95](<EFM/source/NativeMWS.cpp#L95>) | `CockpitBase.dll + 0x424210` | `?get_contacts@avMLWS@cockpit@@QEBAAEBV?$map@IVMLWS_contact@cockpit@@U?$less@I@std@@V?$allocator@U?$pair@$$CBIVMLWS_contact@cockpit@@@std@@@ed@@@std@@XZ` |
| [98](<EFM/source/NativeMWS.cpp#L98>) | `CockpitBase.dll + 0x424330` | `?get_spike@avMLWS@cockpit@@IEAA?AVPolar@Math@@AEAVMLWS_contact@2@@Z` |
| [100](<EFM/source/NativeMWS.cpp#L100>) | `CockpitBase.dll + 0x424590` | `?get_spike_world@avMLWS@cockpit@@IEAA?AVPolar@Math@@AEAVMLWS_contact@2@@Z` |
| [101](<EFM/source/NativeMWS.cpp#L101>) | `CockpitBase.dll + 0x5567d8` | `??_7avMLWS@cockpit@@6BccContextRelatedObject@1@@` |
| [113](<EFM/source/NativeMWS.cpp#L113>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |

</details>

### NativeNavigation

[EFM/source/NativeNavigation.cpp](<EFM/source/NativeNavigation.cpp>) — 40 references. Source SHA-256: `a06c0170dcf3461d26e0dfa733b5ea6377e9f788df164ea4f4ec888e33bf4af6`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [51](<EFM/source/NativeNavigation.cpp#L51>) | `ucrtbase.dll + 0xada0` | `malloc` |
| [52](<EFM/source/NativeNavigation.cpp#L52>) | `ucrtbase.dll + 0xad80` | `free` |
| [127](<EFM/source/NativeNavigation.cpp#L127>) | `CockpitBase.dll + 0x3228a0` | `?start@avDevice@cockpit@@QEAAXI@Z` |
| [128](<EFM/source/NativeNavigation.cpp#L128>) | `CockpitBase.dll + 0x3d8730` | `?getElecPower@avTACAN@cockpit@@UEBA_NXZ` |
| [129](<EFM/source/NativeNavigation.cpp#L129>) | `CockpitBase.dll + 0x3cf050` | `?getElecPower@avILS@cockpit@@UEBA_NXZ` |
| [130](<EFM/source/NativeNavigation.cpp#L130>) | `CockpitBase.dll + 0x3d6f70` | `?setSquelchOnOff@avReceiver@cockpit@@QEAAX_N@Z` |
| [131](<EFM/source/NativeNavigation.cpp#L131>) | `CockpitBase.dll + 0x3b4680` | `?getSquelchIsOn@avReceiver@cockpit@@QEBA_NXZ` |
| [132](<EFM/source/NativeNavigation.cpp#L132>) | `CockpitBase.dll + 0x3d6470` | `?mute@avReceiver@cockpit@@QEAAX_N@Z` |
| [133](<EFM/source/NativeNavigation.cpp#L133>) | `CockpitBase.dll + 0x3d5160` | `?getMuteIsOn@avReceiver@cockpit@@QEBA_NXZ` |
| [135](<EFM/source/NativeNavigation.cpp#L135>) | `CockpitBase.dll + 0x546f28` | `??_7avSimpleElectricSystem@cockpit@@6BccContextRelatedObject@1@@` |
| [137](<EFM/source/NativeNavigation.cpp#L137>) | `CockpitBase.dll + 0x3d84c0` | `?connectElecPower@avTACAN@cockpit@@QEAAXAEAVItemBase@Elec@EagleFM@@0@Z` |
| [141](<EFM/source/NativeNavigation.cpp#L141>) | `CockpitBase.dll + 0x3cef10` | `?connectElecPower@avILS@cockpit@@UEAAXAEAVItemBase@Elec@EagleFM@@0@Z` |
| [143](<EFM/source/NativeNavigation.cpp#L143>) | `CockpitBase.dll + 0x35d3b0` | `?getACbus@avSimpleElectricSystem@cockpit@@QEAAAEAVWire@Elec@EagleFM@@H@Z` |
| [146](<EFM/source/NativeNavigation.cpp#L146>) | `CockpitBase.dll + 0x35d3d0` | `?getDCbus@avSimpleElectricSystem@cockpit@@QEAAAEAVWire@Elec@EagleFM@@H@Z` |
| [149](<EFM/source/NativeNavigation.cpp#L149>) | `CockpitBase.dll + 0x35dbd0` | `?switchGenerator@avSimpleElectricSystem@cockpit@@QEAAX_NH@Z` |
| [150](<EFM/source/NativeNavigation.cpp#L150>) | `CockpitBase.dll + 0x3d8180` | `??0avTACAN@cockpit@@QEAA@XZ` |
| [151](<EFM/source/NativeNavigation.cpp#L151>) | `CockpitBase.dll + 0x3d8340` | `??1avTACAN@cockpit@@UEAA@XZ` |
| [152](<EFM/source/NativeNavigation.cpp#L152>) | `CockpitBase.dll + 0x322770` | `?release@avDevice@cockpit@@UEAAXXZ` |
| [153](<EFM/source/NativeNavigation.cpp#L153>) | `CockpitBase.dll + 0x3d8ca0` | `?post_initialize@avTACAN@cockpit@@UEAAXXZ` |
| [155](<EFM/source/NativeNavigation.cpp#L155>) | `CockpitBase.dll + 0x3d8890` | `?initialize@avTACAN@cockpit@@UEAAXEAEBV?$basic_string@D@ed@@0@Z` |
| [160](<EFM/source/NativeNavigation.cpp#L160>) | `CockpitBase.dll + 0x2dc900` | `?binding_context@cockpit@@YAPEAVccCockpitContext@1@XZ` |
| [162](<EFM/source/NativeNavigation.cpp#L162>) | `CockpitBase.dll + 0x2c9180` | `?get_wide_device@ccCockpitContext@cockpit@@QEAAPEAVavDevice@2@I@Z` |
| [163](<EFM/source/NativeNavigation.cpp#L163>) | `CockpitBase.dll + 0x3d8f00` | `?setChannel@avTACAN@cockpit@@UEAAXH@Z` |
| [164](<EFM/source/NativeNavigation.cpp#L164>) | `CockpitBase.dll + 0x3d8f30` | `?setChannelXYMode@avTACAN@cockpit@@UEAAXH@Z` |
| [165](<EFM/source/NativeNavigation.cpp#L165>) | `CockpitBase.dll + 0x3d8f70` | `?setMode@avTACAN@cockpit@@UEAAXH@Z` |
| [166](<EFM/source/NativeNavigation.cpp#L166>) | `CockpitBase.dll + 0x3cff00` | `?setFrequencyMHz@avILS@cockpit@@QEAAXH@Z` |
| [167](<EFM/source/NativeNavigation.cpp#L167>) | `CockpitBase.dll + 0x3cfee0` | `?setFrequencyKHz@avILS@cockpit@@QEAAXH@Z` |
| [168](<EFM/source/NativeNavigation.cpp#L168>) | `CockpitBase.dll + 0x3cfea0` | `?setElecPower@avILS@cockpit@@QEAAX_N@Z` |
| [169](<EFM/source/NativeNavigation.cpp#L169>) | `CockpitBase.dll + 0x3d8780` | `?getMagneticBearing@avTACAN@cockpit@@UEAANXZ` |
| [170](<EFM/source/NativeNavigation.cpp#L170>) | `CockpitBase.dll + 0x3d87b0` | `?getRange@avTACAN@cockpit@@UEAANXZ` |
| [171](<EFM/source/NativeNavigation.cpp#L171>) | `CockpitBase.dll + 0x3cf0d0` | `?getLocalizerDeviation@avILS@cockpit@@QEBANXZ` |
| [172](<EFM/source/NativeNavigation.cpp#L172>) | `CockpitBase.dll + 0x3cf060` | `?getGlideslopeDeviation@avILS@cockpit@@QEBANXZ` |
| [173](<EFM/source/NativeNavigation.cpp#L173>) | `CockpitBase.dll + 0x3d8a70` | `?isBearingValid@avTACAN@cockpit@@UEAA_NXZ` |
| [174](<EFM/source/NativeNavigation.cpp#L174>) | `CockpitBase.dll + 0x3d8a90` | `?isRangeValid@avTACAN@cockpit@@UEAA_NXZ` |
| [175](<EFM/source/NativeNavigation.cpp#L175>) | `CockpitBase.dll + 0x3cf950` | `?isLocalizerValid@avILS@cockpit@@QEBA_NXZ` |
| [176](<EFM/source/NativeNavigation.cpp#L176>) | `CockpitBase.dll + 0x3cf930` | `?isGlideslopeValid@avILS@cockpit@@QEBA_NXZ` |
| [179](<EFM/source/NativeNavigation.cpp#L179>) | `WorldGeneral.dll + 0x14b930` | `?get_mag_decl@magvar@@YAMMM@Z` |
| [181](<EFM/source/NativeNavigation.cpp#L181>) | `WorldGeneral.dll + 0x50760` | `?LatLon@MapCoords@MapCoordsSpace@@SAXNNAEAN0@Z` |
| [184](<EFM/source/NativeNavigation.cpp#L184>) | `CockpitBase.dll + 0x5532a8` | `??_7avTACAN@cockpit@@6BccContextRelatedObject@1@@` |
| [186](<EFM/source/NativeNavigation.cpp#L186>) | `CockpitBase.dll + 0x551ed0` | `??_7avILS@cockpit@@6BccContextRelatedObject@1@@` |

</details>

### NativeRadios

[EFM/source/NativeRadios.cpp](<EFM/source/NativeRadios.cpp>) — 30 references. Source SHA-256: `fc8f79085786c3c93a2de1e7e8533a31b00c4aed623040675b0789425abd4f59`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [110](<EFM/source/NativeRadios.cpp#L110>) | `CockpitBase.dll + 0x2dc900` | `?binding_context@cockpit@@YAPEAVccCockpitContext@1@XZ` |
| [112](<EFM/source/NativeRadios.cpp#L112>) | `CockpitBase.dll + 0x2c9180` | `?get_wide_device@ccCockpitContext@cockpit@@QEAAPEAVavDevice@2@I@Z` |
| [114](<EFM/source/NativeRadios.cpp#L114>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |
| [116](<EFM/source/NativeRadios.cpp#L116>) | `CockpitBase.dll + 0x3464e0` | `?getCommunicator@avBaseRadio@cockpit@@QEAAAEAVavCommunicator@2@XZ` |
| [118](<EFM/source/NativeRadios.cpp#L118>) | `CockpitBase.dll + 0x3b46b0` | `?getTransmitter@avCommunicator@cockpit@@QEBAPEAVwRadioTransmitter@@XZ` |
| [121](<EFM/source/NativeRadios.cpp#L121>) | `CockpitBase.dll + 0x3b4850` | `?get_set_frequency@DynamicBaseRadio@cockpit@@UEBAHXZ` |
| [123](<EFM/source/NativeRadios.cpp#L123>) | `CockpitBase.dll + 0x3e3990` | `?setCommunicator@avIntercomV2@cockpit@@IEAAXPEAVavCommunicator@2@@Z` |
| [124](<EFM/source/NativeRadios.cpp#L124>) | `CockpitBase.dll + 0x3d6b20` | `?setAsCurrent@avCommunicator@cockpit@@QEAAXXZ` |
| [125](<EFM/source/NativeRadios.cpp#L125>) | `CockpitBase.dll + 0x3e3940` | `?pushToTalk@avIntercomV2@cockpit@@IEAAX_N@Z` |
| [126](<EFM/source/NativeRadios.cpp#L126>) | `CockpitBase.dll + 0x3e3980` | `?resetCommunicator@avIntercomV2@cockpit@@IEAAXXZ` |
| [127](<EFM/source/NativeRadios.cpp#L127>) | `CockpitBase.dll + 0x3d6070` | `?isOn@avCommunicator@cockpit@@QEBA_NXZ` |
| [128](<EFM/source/NativeRadios.cpp#L128>) | `CockpitBase.dll + 0x3d6100` | `?isTransmitterOn@avCommunicator@cockpit@@QEBA_NXZ` |
| [130](<EFM/source/NativeRadios.cpp#L130>) | `CockpitBase.dll + 0x3b5ed0` | `?setElecPower@DynamicBaseRadio@cockpit@@UEAAX_N@Z` |
| [132](<EFM/source/NativeRadios.cpp#L132>) | `CockpitBase.dll + 0x3b4600` | `?getElecPower@DynamicBaseRadio@cockpit@@UEBA_NXZ` |
| [133](<EFM/source/NativeRadios.cpp#L133>) | `CockpitBase.dll + 0x3c7b50` | `?checkRadioDevices@avBaseRadio@cockpit@@MEAAXXZ` |
| [134](<EFM/source/NativeRadios.cpp#L134>) | `CockpitBase.dll + 0x3b6110` | `?set_frequency@DynamicBaseRadio@cockpit@@QEAAXN@Z` |
| [135](<EFM/source/NativeRadios.cpp#L135>) | `CockpitBase.dll + 0x3c7ec0` | `?get_tuned_frequency@avBaseRadio@cockpit@@QEBAHXZ` |
| [137](<EFM/source/NativeRadios.cpp#L137>) | `CockpitBase.dll + 0x3d6c20` | `?setModulation@avCommunicator@cockpit@@QEAAXW4wModulation@@@Z` |
| [138](<EFM/source/NativeRadios.cpp#L138>) | `CockpitBase.dll + 0x3b6430` | `?set_volume@DynamicBaseRadio@cockpit@@UEAAXM@Z` |
| [139](<EFM/source/NativeRadios.cpp#L139>) | `CockpitBase.dll + 0x3b4870` | `?get_volume@DynamicBaseRadio@cockpit@@UEBAMXZ` |
| [140](<EFM/source/NativeRadios.cpp#L140>) | `CockpitBase.dll + 0x304ea0` | `ed_cockpit_voip_start_stop_transmission` |
| [141](<EFM/source/NativeRadios.cpp#L141>) | `CockpitBase.dll + 0x304cc0` | `ed_cockpit_voip_enable_for_transmission` |
| [143](<EFM/source/NativeRadios.cpp#L143>) | `CockpitBase.dll + 0x3be1e0` | `?getRadioIdBy_avDevice_id@HumanRadiosKeeper@cockpit@@CAHI@Z` |
| [145](<EFM/source/NativeRadios.cpp#L145>) | `CockpitBase.dll + 0x3bd840` | `?getCurrentTransmittingRadio@HumanRadiosKeeper@cockpit@@SAHXZ` |
| [147](<EFM/source/NativeRadios.cpp#L147>) | `CockpitBase.dll + 0x3bdf80` | `?getIsTransmitting@HumanRadiosKeeper@cockpit@@SA_N_K@Z` |
| [151](<EFM/source/NativeRadios.cpp#L151>) | `CockpitBase.dll + 0x551bc0` | `??_7avDefaultLuaRadio@cockpit@@6BccContextRelatedObject@1@@` |
| [153](<EFM/source/NativeRadios.cpp#L153>) | `CockpitBase.dll + 0x554778` | `??_7avIntercomV2@cockpit@@6BccContextRelatedObject@1@@` |
| [155](<EFM/source/NativeRadios.cpp#L155>) | `CockpitBase.dll + 0x551d20` | `??_7avDefaultLuaRadio@cockpit@@6BavBasicElectric@1@@` |
| [182](<EFM/source/NativeRadios.cpp#L182>) | `wRadio.dll + 0xc2830` | `??_7wMessage@@6B@` |
| [184](<EFM/source/NativeRadios.cpp#L184>) | `CockpitBase.dll + 0x65cfc0` | `?VOIP_message@HumanRadiosKeeper@cockpit@@0V?$Ptr@VwMessage@@UDefaultDeleter@ed@@@ed@@A` |

</details>

### NativeSidewinder

[EFM/source/NativeSidewinder.cpp](<EFM/source/NativeSidewinder.cpp>) — 37 references. Source SHA-256: `cd6fc3aee6df94a0d5a64aa7406ffc96a91956f47adb456c25f2601197087824`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [152](<EFM/source/NativeSidewinder.cpp#L152>) | `WeaponsBase.dll + 0x6c4e0` | `??0TOFEstimator@@QEAA@XZ` |
| [153](<EFM/source/NativeSidewinder.cpp#L153>) | `WeaponsBase.dll + 0x629c0` | `??1TOFEstimator@@QEAA@XZ` |
| [155](<EFM/source/NativeSidewinder.cpp#L155>) | `WeaponsBase.dll + 0x6c570` | `?getAAMTOF@TOFEstimator@@QEAANNNNNNNNNNPEANW4AAM@TOFE@@_N@Z` |
| [179](<EFM/source/NativeSidewinder.cpp#L179>) | `CockpitBase.dll + 0x54b8d8` | `??_7avSimpleWeaponSystem@cockpit@@6BccContextRelatedObject@1@@` |
| [189](<EFM/source/NativeSidewinder.cpp#L189>) | `Weapons.dll + 0x206520` | `??_7wAmmunitionSelfHoming@@6BviObject@@@` |
| [190](<EFM/source/NativeSidewinder.cpp#L190>) | `Weapons.dll + 0x205448` | `??_7wAmmunitionGuided@@6BviObject@@@` |
| [191](<EFM/source/NativeSidewinder.cpp#L191>) | `Weapons.dll + 0x1757e0` | `?DLZ@@YAXPEAURocket_Const@@MMMMAEBVVec3f@osg@@11AEAM22@Z` |
| [192](<EFM/source/NativeSidewinder.cpp#L192>) | `Weapons.dll + 0x176ec0` | `?getDFlight@Rocket_Const@@QEBAMMMMMAEAMAEAN@Z` |
| [193](<EFM/source/NativeSidewinder.cpp#L193>) | `Weapons.dll + 0x1ffda0` | `??_7woMissile@@6BviObject@@@` |
| [194](<EFM/source/NativeSidewinder.cpp#L194>) | `Weapons.dll + 0x136410` | `?getActiveLockDist@woMissile@@QEAAMXZ` |
| [198](<EFM/source/NativeSidewinder.cpp#L198>) | `CockpitBase.dll + 0x4f3c00` | `?c_payload@cockpit@@YAPEAVIwHumanPayload@@XZ` |
| [201](<EFM/source/NativeSidewinder.cpp#L201>) | `CockpitBase.dll + 0x4d7ea0` | `??0eqSidewinderNew@cockpit@@QEAA@AEBVwsType@@@Z` |
| [202](<EFM/source/NativeSidewinder.cpp#L202>) | `CockpitBase.dll + 0x4d7f30` | `??1eqSidewinderNew@cockpit@@UEAA@XZ` |
| [203](<EFM/source/NativeSidewinder.cpp#L203>) | `CockpitBase.dll + 0x4d82a0` | `?initialize@eqSidewinderNew@cockpit@@UEAAXXZ` |
| [204](<EFM/source/NativeSidewinder.cpp#L204>) | `CockpitBase.dll + 0x4d8510` | `?uncage@eqSidewinderNew@cockpit@@QEAAXXZ` |
| [205](<EFM/source/NativeSidewinder.cpp#L205>) | `CockpitBase.dll + 0x4d84e0` | `?toBoresight@eqSidewinderNew@cockpit@@QEAAXXZ` |
| [206](<EFM/source/NativeSidewinder.cpp#L206>) | `CockpitBase.dll + 0x4d7380` | `?setElecPower@eqSidewinder@cockpit@@UEAAX_N@Z` |
| [207](<EFM/source/NativeSidewinder.cpp#L207>) | `CockpitBase.dll + 0x4d8410` | `?setConsentToTrack@eqSidewinderNew@cockpit@@QEAAX_N@Z` |
| [208](<EFM/source/NativeSidewinder.cpp#L208>) | `CockpitBase.dll + 0x4d8450` | `?setStatus@eqSidewinder@cockpit@@QEAAXI@Z` |
| [209](<EFM/source/NativeSidewinder.cpp#L209>) | `CockpitBase.dll + 0x4d73c0` | `?set_station@eqSidewinder@cockpit@@QEAAXHH@Z` |
| [210](<EFM/source/NativeSidewinder.cpp#L210>) | `CockpitBase.dll + 0x4d8580` | `?update@eqSidewinderNew@cockpit@@UEAAXN@Z` |
| [211](<EFM/source/NativeSidewinder.cpp#L211>) | `CockpitBase.dll + 0x4d8460` | `?slaveToDirection@eqSidewinderNew@cockpit@@QEAAXAEBVVec3d@osg@@@Z` |
| [212](<EFM/source/NativeSidewinder.cpp#L212>) | `CockpitBase.dll + 0x4d83f0` | `?setBoresight@eqSidewinderNew@cockpit@@QEAAXV?$wPosition3@N@@@Z` |
| [213](<EFM/source/NativeSidewinder.cpp#L213>) | `CockpitBase.dll + 0x4d8310` | `?isInTrack@eqSidewinderNew@cockpit@@QEAA_NXZ` |
| [214](<EFM/source/NativeSidewinder.cpp#L214>) | `CockpitBase.dll + 0x4d8210` | `?getLockStrength@eqSidewinderNew@cockpit@@QEAAMXZ` |
| [215](<EFM/source/NativeSidewinder.cpp#L215>) | `CockpitBase.dll + 0x2ca2a0` | `?getSeeker@eqSidewinder@cockpit@@QEBAAEBVavSidewinderSeeker@2@XZ` |
| [216](<EFM/source/NativeSidewinder.cpp#L216>) | `CockpitBase.dll + 0x358380` | `?getPlatformLocalPosition@avPlatform@cockpit@@QEBA?AV?$wPosition3@N@@XZ` |
| [217](<EFM/source/NativeSidewinder.cpp#L217>) | `CockpitBase.dll + 0x3586c0` | `?getPlatformPosition@avPlatform@cockpit@@QEBAAEBV?$wPosition3@N@@XZ` |
| [218](<EFM/source/NativeSidewinder.cpp#L218>) | `CockpitBase.dll + 0x4d8330` | `?launch@eqSidewinder@cockpit@@QEAAIPEAVIwHumanPlane@@@Z` |
| [219](<EFM/source/NativeSidewinder.cpp#L219>) | `CockpitBase.dll + 0x4f3830` | `?c_LA@cockpit@@YAPEAVIwoLA@@XZ` |
| [220](<EFM/source/NativeSidewinder.cpp#L220>) | `CockpitBase.dll + 0x2dc900` | `?binding_context@cockpit@@YAPEAVccCockpitContext@1@XZ` |
| [221](<EFM/source/NativeSidewinder.cpp#L221>) | `CockpitBase.dll + 0x2c9180` | `?get_wide_device@ccCockpitContext@cockpit@@QEAAPEAVavDevice@2@I@Z` |
| [222](<EFM/source/NativeSidewinder.cpp#L222>) | `CockpitBase.dll + 0x363150` | `?setGimbalLimit@avSidewinderSeeker@cockpit@@QEAAXM@Z` |
| [223](<EFM/source/NativeSidewinder.cpp#L223>) | `CockpitBase.dll + 0x3631e0` | `?setSunFilter@avSidewinderSeeker@cockpit@@QEAAXM@Z` |
| [224](<EFM/source/NativeSidewinder.cpp#L224>) | `CockpitBase.dll + 0x34b980` | `?set_limits@avMotor@cockpit@@QEAAXNN@Z` |
| [225](<EFM/source/NativeSidewinder.cpp#L225>) | `CockpitBase.dll + 0x648008` | `?contexts_ptr@ccCockpitContext@cockpit@@0PAPEAV12@A` |
| [228](<EFM/source/NativeSidewinder.cpp#L228>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |

</details>

### RAPTOR

[EFM/source/RAPTOR.cpp](<EFM/source/RAPTOR.cpp>) — 1 references. Source SHA-256: `442ab2ecccc24a836c151e16dc5a8ccb540a2a13147ad601bd0fd5f87474b42b`.

<details>
<summary>Exact symbols and observed export locations</summary>

| Source | DLL / export RVA on disk | Exact symbol |
|---|---|---|
| [1747](<EFM/source/RAPTOR.cpp#L1747>) | `World.dll + 0x6e00` | `?GetModelTime@wTime@@SANXZ` |

</details>

### SarGraphics

[EFM/source/SarGraphics.cpp](<EFM/source/SarGraphics.cpp>) with the shared renderer access in [GroundVideoProbe.h](<EFM/source/GroundVideoProbe.h>). Export RVAs read from the 2.9.33.31054 files on disk.

<details>
<summary>Exact symbols and observed export locations</summary>

| DLL / export RVA on disk | Exact symbol |
|---|---|
| `EDCore.dll + 0x8f9d0` | `?isActive@RenderingThread@ed@@YA_NXZ` |
| `EDCore.dll + 0x8f9a0` | `?inRenderThread@RenderingThread@ed@@YA_NXZ` |
| `EDCore.dll + 0x8f6f0` | `?callFunction@RenderingThread@ed@@YAXAEBV?$function@$$A6AXXZ@std@@PEBD@Z` |
| `GraphicsCore.dll + 0xbe7c0` | `?registerRendererCallback@Graphics@@YAXPEAVRendererCallback@1@W4RendererCallbackEvent@1@H@Z` |
| `dx11backend.dll + 0x14650` | `?createRenderTarget@DX11Renderer@RenderAPI@@UEAA?AV?$Ptr@UITexture@RenderAPI@@UDeleter@12@@ed@@AEBUTextureDescBackend@2@PEBD@Z` |
| `dx11backend.dll + 0x162b0` | `?getRenderTargetInternal@DX11Renderer@RenderAPI@@AEAA?AV?$Ptr@UITexture@RenderAPI@@UDeleter@12@@ed@@PEBD@Z` |
| `dx11backend.dll + 0xb2a60` | `??_7DX11Renderer@RenderAPI@@6B@` |
| `dx11backend.dll + 0x50e0` | `?getDevice@DX11Renderer@RenderAPI@@QEAAPEAUID3D11Device@@XZ` |
| `dx11backend.dll + 0x50f0` | `?getDeviceContext@DX11Renderer@RenderAPI@@QEAAPEAUID3D11DeviceContext@@XZ` |
| `Renderer.dll + 0x1a6d8` | `?pRenderApi@RenderAPI@@3PEAUIRenderAPI@1@EA` |
| `CockpitBase.dll + 0x463300` | `?find_material@ccDrawable@cockpit@@SA?AVMaterialPtr@Graphics@@AEBV?$basic_string@D@ed@@@Z` |
| `GraphicsVista.dll + 0x1cad0` | `?release@MaterialPtr@Graphics@@AEAAXAEAPEAVMaterial@2@@Z` |

</details>

### SarSceneHost

[EFM/source/SarSceneHost.h](<EFM/source/SarSceneHost.h>). Export RVAs read from the 2.9.33.31054 files on disk.

<details>
<summary>Exact symbols and observed export locations</summary>

| DLL / export RVA on disk | Exact symbol |
|---|---|
| `CockpitBase.dll + 0x4f40c0` | `?c_LA@cockpit@@YAPEAVIwoLA@@XZ` |
| `WorldGeneral.dll + 0x83840` | `?GetPoint@MovingObject@@UEAA?AVVec3d@osg@@XZ` |
| `WorldGeneral.dll + 0x83c20` | `?Type@MovingObject@@QEBAAEBVwsType@@XZ` |
| `WorldGeneral.dll + 0x83880` | `?IsDead@MovingObject@@UEBA_NXZ` |
| `WorldGeneral.dll + 0x838a0` | `?IsFlag@MovingObject@@QEBA?B_NH@Z` |
| `WorldGeneral.dll + 0x4b210` | `?Position@MovingObject@@UEAAAEBV?$wPosition3@M@@XZ` |
| `WorldGeneral.dll + 0x28ed10` | `?globalLand@@3PEAVwTerrain@@EA` |
| `edObjects.dll + 0x3fe48` | `?instance@viObjectManager@@2PEAV1@EA` |

</details>

## Maintaining this inventory

When adding or changing an interface, update its owner row, attachment/lifetime notes, exact symbol entry and any private ABI facts here. Keep old and new host profiles distinct. Refresh hashes and line references after the source change is final; a line link can drift while the file path and exact symbol remain useful.

Useful searches from the repository root:

```powershell
rg -n 'GetProcAddress|GetModuleHandle|LoadLibrary' EFM/source EFM/include
rg -n 'InterlockedCompareExchangePointer|original\[|clone\[|callback_table|payload_table' EFM/source
rg -n '0x[0-9a-fA-F]+|static_assert|offsetof|method<' EFM/source
rg -n 'setUserCallbacks|addEventHandler' tools
rg -n 'listen_command|listen_event|dispatch_action|performClickableAction' Cockpit/Scripts
rg -n 'function (post_initialize|update|SetCommand|CockpitEvent)' Cockpit/Scripts
```

Also inspect native binding helpers (`BIND`, `B`, `bind`, `exported`) because a search for `GetProcAddress` alone only finds their implementation. Search the installed Saved Games hook folder separately: it contains local scripts that are not necessarily present in the repository. Research patches and historical reports are supporting evidence; current owner code decides what is actually bound.
