# Reusable D3D11 coherent profile component — 30 October 2026

`EFM/source/SarGpuProfiles.h/.cpp` implements the qualified method-2 algorithm
from `GPU-PROFILES-20261030.md` as a reusable component for the existing graphics
owner. `EFM/shaders/SarRangeProfiles.hlsl` contains only that rectangular-waveform
candidate. It creates no DCS callback, device, worker, renderer or radar service.
There is no runtime caller in this change. Native scene capture, RF scheduling,
GPU backprojection and final cockpit presentation remain separate integration
responsibilities; a passing standalone component does not complete those chains.

## Ownership and bounded execution

`initialize` accepts a borrowed D3D11 device and its same-device immediate
context plus four precompiled shader blobs. It checks immediate-context type,
device identity, RG32F render/blend/load/UAV format support and shader doubles.
It retains COM references until shutdown; ownership of the host and its context
does not transfer. All calls are serialized on the existing render owner's
thread. Initialization is explicitly outside recurring callbacks.

Initialization creates the fixed resources and **130 immutable command lists**:
one prepare, 128 row draws and one formation list. No command-list creation,
shader compilation, resource allocation, blocking Map, Flush, wait loop or
file I/O occurs in `begin`, `append`, `seal`, `tick`, acquisition or retirement.
Driver-internal allocation and scheduling are not under the component's control.

`begin` freezes the original physical phase centre, reference, waveform,
observation/geometry/visibility times, scene kind, identity, owner epoch, actual
RF token/interval, modeled pulse ID, scene token and scatterer count. It requires explicit completed illumination
and known coverage; those flags are assertions from the owning producer, not
measurements manufactured by the component. Epochs and modeled pulse IDs advance
monotonically; replay watermarks survive shutdown/reinitialization of the same
object. Multiple separately timed modeled pulses can retain one actual RF grant,
without rewriting its token or interval. The sample must fall within that interval.
Every append and seal must supply exactly the frozen metadata. Physical-origin
fixture visibility and the native displaced game proxy have distinct typed
evidence. Original camera/raw/frame observations remain separate from the
qualified model-domain geometry and visibility times; copying cannot remap clocks.

`append` admits ordered contiguous spans of at most 2,048 scatterers, validates
the whole span before uploading, and advances only on success. Source positions
are local N/U/E float metres and complex voltages are float real/imaginary pairs.
Finite values, reserved fields, amplitude/coordinate limits, minimum physical
distance, range-period membership and bounded carrier phase are checked. The
input buffer has fixed 262,144-element capacity. Missing coverage cannot be
represented by a known-empty pulse. A genuinely known-empty pulse accepts zero
scatterers and forms a zero profile.

The later retained-scene path adds an overload for `Converter::RetainedLease`.
GPU inputs of at most 128² scatterers submit prepare, at most eight row lists and
formation together after their owned input copy, ending one event. Waveform and
resource-ownership checks remain unchanged. CPU-tile input and larger GPU input
retain the staged policy below. See `GPU-HISTORY-20261030.md` for measured
512-profile cadence and the observed GPU timing tail.

`seal` requires all declared scatterers. Each `tick` performs at most one
`GetData(DONOTFLUSH)`, then issues at most **one prepare**, **eight row draws**,
or **one formation pass**. Prepare contains one bounded 262,144-thread dispatch
with count guards; formation sums at most 128 partial rows and performs two
fixed 1,024-point FFTs. The input may contain fewer than a full row: padded draw
instances return offscreen before reading unused prepared values. A full pulse
needs 18 issue stages, plus completion polling. Smaller scene counts need fewer
row stages. GPU work per stage remains nontrivial; the API limits work quantity,
not wall-clock execution time.

Only one stage is in flight. The event query prevents resource reuse until
completion. An application with no Present/other command submission must arrange
its own host progress; the engine intentionally does not flush to force progress.
The standalone validator flushes its isolated headless device between ticks.

## Host state and predication

All pipeline bindings are recorded on an owned deferred context and submitted
using `ExecuteCommandList(TRUE)`. Microsoft specifies that TRUE saves/restores
the target context state. Original dynamic physical/waveform constants are
updated on the owned buffer immediately before submission; the immutable lists
bind that buffer and do not contain stale constant-data updates.
[ExecuteCommandList contract](https://learn.microsoft.com/en-us/windows/win32/api/d3d11/nf-d3d11-id3d11devicecontext-executecommandlist).

**Predication needs an additional guard.** Direct3D11 predicates affect resource
updates/copies as well as draws, and query Begin/End is invalid while a predicate
is bound. In the validator, an issued FALSE occlusion predicate also suppressed
the command-list work despite its recorded ClearState. Disabling predication
only for uploads and query End was insufficient: the single-point profile had
approximately 0 dB SER. The shared `SarD3DState::Unpredicated` guard now wraps
uploads, the entire issue scope and event End, restoring both the original
predicate and its BOOL value. This yielded the correct profile and zero D3D11
debug-layer warnings/errors. No duplicate predication helper remains in the
component. [SetPredication contract](https://learn.microsoft.com/en-us/windows/win32/api/d3d11/nf-d3d11-id3d11devicecontext-setpredication).

The real-D3D11 test binds nondefault VS/PS/CS shaders, constant buffers, VS/PS
SRVs, CS UAV, rasterizer, viewport, scissor, blend state/factors/mask, depth state,
stencil reference, topology and predication. All are unchanged after processing
and cancellation. Other pipeline categories rely on the API's state-restoration
contract; the fixture does not individually populate every possible D3D11 slot,
shader class instance, stream-output counter or active host query configuration.

## Publication, cancellation and teardown

Once formation completes, `acquire` returns one immutable lease containing the
output RG32F texture/SRV and **the original frozen Pulse**. Completion and copies
do not update source times, position, identity or consent. No CPU readback occurs
in the component. The existing owner must retain separate navigation/error and
image-formation metadata as required by the collection model.

The consumer queues all GPU reads on the same immediate context, then calls
`release`. Release inserts an event after those reads; output storage cannot be
recycled until it completes. `cancel` withdraws publication immediately. Pending
work retires behind its existing event. Loading data that was already uploaded
gets a retirement event. A leased output is revoked but remains allocated until
the consumer releases it. `current` becomes false for revoked leases; `release`
still accepts the original revoked lease so it can retire safely.

The current epoch/identity supplied to `tick` cancels work on a mismatch. The
owner must also cancel on power, visibility, freshness, RF-service or other
authority changes that are not represented by that pair. The component does not
invent a freshness policy. Leases are checked by token, full frozen provenance
and resource identity. Lease tokens and replay watermarks persist through normal
reinitialization of the same object.

Normal `shutdown` is nonblocking: it returns busy for an outstanding consumer
lease and pending until issued GPU work retires. The owner must continue bounded
polling and stop its producers/consumers before destruction. Device/query errors
withdraw operation. `abandon_lost_device` bypasses retirement only if
`GetDeviceRemovedReason` confirms device loss; a healthy device is rejected.
Actual device removal and allocation failure were not induced in the validator.

## Measured validation

`tools/sar-research/ProfileEngine.cpp` drives the actual component and production
shader on an NVIDIA GeForce RTX 4070 with the D3D11 debug layer active. It compares
the output against the actual `SarCore` implementation, including its tiled
scene submission. World reference is translated horizontally by 9,000,000 metres.
Software fixture parameters are unchanged from the earlier algorithm evidence;
they are not claims about APG-77 parameters.

Initial optimized MSVC qualification (`engine-verified-results.jsonl`):

| Scatterers | Complex profile SER dB | Maximum absolute error | Maximum CPU tick microseconds | Maximum CPU input-tile microseconds |
| ---: | ---: | ---: | ---: | ---: |
| 0 | exact zero | 0 | 26.4 | 0 |
| 1 | 126.84 | 2.65e-7 | 21.4 | 18.4 |
| 2 | 125.52 | 2.97e-7 | 22.3 | 15.7 |
| 2,049 | 125.17 | 1.13e-7 | 18.4 | 44.6 |
| 65,536 | 124.77 | 1.13e-7 | 38.4 | 138.4 |
| 262,144 | 124.70 | 1.37e-7 | 283.1 | 166.5 |

A second physical phase centre, shifted 17.5 metres, produces 125.46 dB SER.
This checks that pre-recorded lists consume new physical constants rather than
a frozen initialization snapshot. Equal/opposite complex scatterers cancel to
exact zero. Numeric gates are >=100 dB SER and <1e-4 maximum complex error.

Measured CPU times include driver issue/validation overhead and may include host
scheduling delays; they are not GPU execution times or guaranteed budgets.
An earlier run measured 53.4 microseconds maximum full-scene tick. The GPU
algorithm evidence records approximately 11–21 milliseconds for whole-profile
work in concurrent-host runs. Splitting submission does not make the total work
disappear or establish a guaranteed frame budget.

The fixture rejects missing provenance, nonfinite timestamps/scatterers, invalid
waveform, out-of-order input, changed frozen timestamps, missing tiles, range
outside the unambiguous period and replay. Cancellation is exercised before
prepare, with prepare in flight, after row spreading, after formation issue, and
with an acquired lease. It verifies no early resource reuse, no cancelled
publication, revoked-lease release, forged lease rejection, source-generation
change, replay after reinitialization, and rejection of healthy-device abandon.

MSVC `/std:c++23preview /O2 /EHsc /MD /W4 /WX /analyze /DNOMINMAX` and all four
shader compilations with warnings-as-errors pass. Shader flags include IEEE
strictness and optimization level 3. D3D11 debug output reports **zero warnings
and zero errors**. Lizard 1.17.31 reports no functions above complexity 15 or
60 statement/declaration lines in the component/validator.

The initial Clang 22.1.7 instrumented run executed the same real-GPU tests:
38/38 component functions, 382/385 lines (99.22%), and 237/360 branch outcomes
(65.83%) covered. This is partial decision coverage. Remaining branches include
driver resource/shader/context creation failures, query failure/device loss,
counter exhaustion and combinations of admission/status failures. No MC/DC,
shader branch coverage, DCS hook/lifetime coverage or hardware-failure coverage
is claimed. Coverage data and exact source paths are retained for review. This
baseline predates the GPU scene adapter; its current combined coverage is recorded
in `GPU-PROFILES-SCENE-20261030.md`.

The expanded-provenance repeat (`engine-expanded-results.jsonl`) passes the same
numerical and lifecycle cases, including two modeled pulses retaining actual
grant 5000. Full-scene SER/error remain 124.701722 dB/1.36803012e-7. Maximum CPU
tick was 66 microseconds across that run; a 2,048-input tile reached 835.9
microseconds during concurrent host activity. These measured variations further
rule out treating earlier issue times as guaranteed budgets. Debug output remains
zero warnings/errors. The independent CPU oracle is shared in
`tools/sar-research/CoreProfileOracle.h` by both component validators.

## Build and integration handoff

The existing recursive `EFM/source/*.cpp` CMake glob includes the new component;
no new linker library is needed for its implementation, which calls borrowed
D3D11 COM interfaces and takes bytecode spans. The standalone validator links
d3d11, dxgi and d3dcompiler and deliberately performs readback outside runtime.

Compile `EFM/shaders/SarRangeProfiles.hlsl` into four artifacts:

- `prepare` / cs_5_0;
- `vs` / vs_5_0;
- `ps` / ps_5_0;
- `form` / cs_5_0 with `FORM_PROFILE=1` for this entry only.

Generate/package these outside recurring callbacks using a build custom command
or the owner's explicit initialization path. Pass bytecode from the matching
artifact set to `ShaderSet`; the component checks D3D shader creation, not whether
arbitrary valid shader bytes implement the intended equations. Record shader
source/blob hashes with the loaded artifact identity. The parent integration now
compiles these four entries with Windows SDK FXC `/WX /O3 /Gis` into generated
headers outside the checkout. `SarGpuProfiles::compiled_shaders` supplies
immutable spans from the linked DLL. Both independent
identity implementations include the HLSL source; the CMake cache records the
shader compiler path and SHA256. Five identity tests pass, including changing
only the shader and comparing CMake's digest with the independent package digest.
No runtime caller is enabled yet.

The production validator also ran with `F22_SAR_PACKAGED_SHADERS`, linking the
actual generated headers through `SarGpuShaders.cpp`. This bypasses its research
shader compiler and tests the bytes packaged by CMake. All lifecycle/state/data
checks passed, with zero D3D11 debug warnings/errors; the full 262,144-scatterer
case retained 124.701722 dB SER and maximum error 1.36803012e-7. That shared-GPU
run observed maximum CPU tick 67.3 microseconds and maximum input tile 176.3
microseconds for the full scene, not hard execution guarantees. External
`build-engine-packaged.cmd`, `engine-packaged-build.log` and
`engine-packaged-results.jsonl` record this repeat. The earlier coverage numbers
do not claim coverage of the added packaging selector or generated byte arrays.

The production constant buffer is **80 bytes**, not the earlier research
96-byte buffer: four uints, double4 reference ray, double4 waveform. Immutable
per-row b1 buffers hold first-scatterer index. Texture/structured resource slots
retain the research binding layout. Limits are fixed at 1,024 bins, 256
frequencies, six-bin Kaiser support, rectangular waveform, and 128 partial rows.
Do not change only constants to request another configuration.

`begin_gpu` now admits only a current immutable `SarGpuScene::Converter` lease,
on the same immediate context, with exact grid/reference, collection, identity,
epoch, original observations, proxy origin and fully known coverage. Certified
height bounds and fixed canonical x/z extent provide a conservative physical
range/phase gate without a CPU scan. The adapter copies the validated structured
scatterers into its owned input buffer before returning pending; the caller may
then release the source after all same-context consumers have queued their reads.
No scene readback occurs. Arbitrary same-device SRVs and raw capture textures are
not accepted as complex scatterers. See `GPU-PROFILES-SCENE-20261030.md` for the
producer's approximation, strict rejection cases and complete GPU-chain evidence.

External reproduction directory:
`C:\Users\Ethans Desktop 2.0\Desktop\DCS MODDING\F22-Build\sar-gpu-profiles-20261030`.
Use `build-engine-test.cmd`, then `profile-engine.exe` with the absolute shader
path. See `engine-verified-build.log`, `engine-verified-shader.log`,
`engine-verified-results.jsonl`, `engine-complexity.txt`, and `coverage/` for
instrumented executable, LLVM build, raw profile, merged profile, JSON and report.
