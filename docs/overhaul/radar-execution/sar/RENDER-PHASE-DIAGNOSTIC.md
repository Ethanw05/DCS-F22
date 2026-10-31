# Native render-phase diagnostic

This opt-in diagnostic qualifies frame callbacks before attempting the owned
texture and paired scene capture work in [IMPLEMENTATION.md](IMPLEMENTATION.md).
It adds observations to `NativeGroundVideo`, the existing ground-video owner;
it does not add another radar renderer or enable SAR.

## Contract and ownership

`GroundVideoPhaseProbe` registers one process-lifetime observer for GraphicsCore
events 5 and 6, using the matched EDCore render queue. Both `isActive()` and
`inRenderThread()` must be true in the registration job. Six PE timestamp/image
size profiles gate the private ABI to DCS 2.9.31.29434. Missing or incompatible
interfaces withdraw the diagnostic. This profile is compatibility gating, not
cryptographic binary authentication.

Fresh read-only IDA MCP evidence confirms GraphicsCore registration at RVA
`0xBE7D0`, dispatch at `0xBE530`, and callback destruction at `0xBE340`. The
registry borrows pointers; the base destructor removes them from nine lists.
The non-exported base table is at RVA `0xDB1D8`: RTTI `0xE42F8`, deleting
destructor `0xBE4A0`, and nine no-op methods at `0x1A60`. All entries are checked
before copying the table and replacing only event slots 5 and 6. Host objects
and tables are not patched. Registration
occurs on the active render thread, before the next frame dispatch in the
inspected queue path. Actual thread observations remain a separate test.

GraphicsVista `BeginFrame` (`0x2B350`) fires event 5 after backend begin;
`EndFrame` (`0x2B4C0`) fires event 6 before backend end. A shared guard suppresses
duplicate begin/end dispatch. This ordering does not establish GPU completion.

The fixed 4,096-record array never wraps or reuses a slot. An atomic ticket gives
each producer exclusive storage; a release/acquire ready flag publishes each
complete record. Saturation counts drops. Each record contains its ordinal,
event, Windows thread ID, raw QPC ticks, the current ground-video owner epoch,
renderer/device/context addresses, and render-thread active/membership flags.
Event 100 marks registration; 5/6 are frame begin/end; 10 follows successful
submission of the existing owned ground-map parameters. Addresses are observed
only: no COM, texture, device-context or GPU operations are issued.

The epoch identifies the mod owner, not a scene capture. QPC ticks are an
observation clock, not simulation time or texture completion time. A ticket can
precede another producer's timestamp. These records do not establish paired
color/depth freshness, radar pass ownership, or a safe GPU fence.

## Coding-standard exceptions and bounds

- Initialization submits at most one native `std::function` per process. The
  inspected host queue may allocate from its block pool. This bounded, opt-in
  diagnostic exception does not permit recurring production allocations.
- The borrowed callback and code remain valid until process exit: the module
  is pinned before submission. Disable/reset stops observations instead of
  mutating the unsynchronized registry from another thread. An in-flight
  observation can finish safely in retained static storage. No cockpit, scene
  or GPU resource is retained. Native jobs discarded without execution remain
  harmless; a timeout reports failure rather than retrying or waiting forever.
- Native casts and copied virtual methods are isolated in this version-checked
  adapter. The host's borrowed registry and standard-library callable ABI are
  private interfaces; success on this profile does not qualify future versions.
- Complexity exception: Lizard reports 18 for `resolve` (31 code lines), above
  the project limit of 15. The independent module-presence, six binary-profile
  and required-export predicates account for that count. Keeping these checks
  together makes the admitted ABI explicit; work remains bounded with early
  failure and no nested retry. MSVC `/W4 /WX /analyze` and the live matched-host
  run check this adapter. Missing-table resolution was observed during bring-up;
  deliberate incompatible-binary execution and full branch coverage are not
  claimed. Other observer functions measure complexity 10 or lower.
- Callback work is bounded: one ticket, one record, at most four guarded memory
  reads, QPC/thread queries and two native predicates. No callback file I/O,
  formatting, logging, waits or dynamic containers. The simulation owner
  formats at most two immutable records into a 256-byte parameter page.

## Running and interpreting the test

Use the existing `F22ConvoyAutoTest.lua` hook and `AllSystemsHost.lua`; install
`SarPhaseDiagnostic.lua` alongside the other case modules. Give a copy of the
existing all-systems fixture mission the exact filename
`F22-SAR-Phase-Diagnostic.miz`. The normal DCS profile then selects only this
case, switches to its airborne fixture and sends the ordinary A/G commands.
Only this scenario can request the two bounded diagnostic parameters through
the host context. Ordinary flights leave the observer disabled.

The case requires 512 consecutive observations, at least 20 frame starts,
20 frame ends and five owned radar-parameter submissions. It rejects invalid
threads/addresses, malformed or missing records, and incompatible profiles.
Before passing it requires the native enabled flag to clear and observation/drop
counters to remain stable across two samples, then pauses DCS. Issuing disable
and pausing immediately is insufficient: the simulation must first process the
request. A fresh DCS process is
required for a fresh trace; the process-lifetime array deliberately is not reset.

Analyze the resulting `F22-All-Systems-*.json` with
`python tools/sar_phase_report.py <report> --output <external-result.json>`.
The analyzer independently checks immutable pages, frame alternation, stable
frame thread/renderer and owner epoch. A pass qualifies only these observations.
Texture publication, paired scene capture, device recreation and 2D/VR resource
lifetime tests remain required before production SAR can be enabled.

## Observed integration corrections

Initial attempts exposed two harness launch preconditions: a file-launched
mission may start paused, and spawning without first selecting the airborne
client slot leaves the F-22 export unavailable. The diagnostic now calls the
existing air-slot transition before its first cockpit-dependent read. That
selects unit 500, spawns/unpauses once, and waits for normal initialization.
Other scenarios retain their existing startup behavior.

The first native attempt also demonstrated that the base callback table is
not exported by name. The version-gated, entry-checked RVA above replaces that
failed lookup; unresolved required bindings now fail explicitly instead of
remaining in a waiting state.

The first successful trace (`20261030-192554`) contained 173 frame starts,
173 frame ends, 165 owned parameter submissions and one registration. Both
frame callbacks ran on thread 16340; parameter callbacks ran on worker 12196,
where `isActive` was true and `inRenderThread` false. This is direct evidence
against doing immediate-context GPU work inside the current parameter callback.
The recorded frame renderer addresses and owner epoch stayed constant. The
subsequent run adds the disable acknowledgment described above; see the
accompanying results manifest for the installed and loaded build identity.

Final run `20261030-192951` passed both the live case and independent analyzer:
514 exported observations (the required 512 plus a final page during disable),
173 frame starts, 173 frame ends and 167 parameter submissions. The frame
thread was 36708; the parameter worker was 40728. Read-only inspection of the
loaded identity export matched the installed DLL, current native source and
build cache. Native disable was acknowledged on two samples with unchanged
counters. DCS remains paused at the completed test.

The fixed array filled while the slower export reader consumed its immutable
prefix: 4,096 retained records and 9,531 subsequent drops. Those drops do not
replace retained records. This qualifies the exported prefix, not uninterrupted
coverage of every frame throughout the flight. See
[RENDER-PHASE-RESULTS-20261030.json](RENDER-PHASE-RESULTS-20261030.json) for hashes,
raw evidence locations, build identity, checks and remaining qualification gaps.
