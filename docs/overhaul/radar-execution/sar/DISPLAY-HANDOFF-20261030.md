# Completed image metadata handoff — 30 October 2026

`NativeSarDisplay.h/.cpp` joins the existing `NativeSarImage` producer and
`SarGraphics` publication adapter. It owns no callback, renderer, sensor, device,
worker or second image service. Parent-owned callsites invoke `frame` on the
serialized render owner after image processing, and `update` on the cockpit
parameter owner. Shader buffers and pixels remain GPU-resident.

## Lifetime and coherence

The render path acquires one immutable completed Focus lease per canonical
collection. It validates `current_image` immediately before requesting the native
surface copy. Busy, temporarily disabled or unprepared publication retains the
lease without reacquiring it or renewing metadata. A queued copy authorizes
release; failed source release is retried without duplicating the copy. Revoked,
malformed or incompatible input is rejected and its lease relinquished. Local
rejection is not a successful image publication.

Two fixed metadata records retain the current and queued images. A nonblocking
atomic-flag guard protects only these bounded records. There is no lock retry,
allocation, full-pulse scan, GPU readback or wait. An unavailable lock defers work;
it does not turn a missing record into valid metadata. A third producer image
can remain leased while the copy adapter waits for its acknowledgement barrier.

Metadata is installed only after the copy is successfully queued. Parameter
publication requires exact matching `SarGraphics::Publication` epoch/token and
a retained record. The old image keeps its original fields across source cancel,
new collection and busy replacement. A context/capture-epoch change immediately
withdraws metadata, retains any unsuccessfully released source lease for retry,
and clears both records when retirement succeeds. `stop` requests release on the
render owner while preserving the previous completed record. Render-owner
`shutdown` must succeed **before** `NativeSarImage::shutdown`; otherwise the
producer can still have a leased image.

## Parameter contract

Every packet uses `F22_SAR_IMAGE_` followed by these fields:

| Field | Meaning |
| --- | --- |
| SCHEMA | 1 |
| SEQUENCE | Odd while writing; even only after all payload writes succeed |
| READY | 1 only for a matched completed image and valid metadata |
| EPOCH, TOKEN, BANK | Original graphics owner epoch/image token and published bank |
| WIDTH, PITCH_M | Canonical cell count per side (128/256) and sampling pitch |
| N, U, E | Frozen grid lower-corner world origin in metres, N/U/E convention |
| OBS_FIRST, OBS_LAST | Original first/last admitted pulse model-domain sample times |
| RESOLUTION_M | Explicit achieved model estimate, defined below |
| COLLECTION | Original pilot request `grid.identity.collection` |
| CANONICAL | Internal frozen grid `grid.collection`, distinct from pilot request |

The native display texture is always 256². WIDTH/PITCH describe its canonical
geographic footprint; they do not claim that upscaling creates additional spatial
resolution. Achieved resolution is the larger of `c/(2*256*frequency_step)` and
`(c/first_frequency)*reference_range/(2*transverse_aperture)`, calculated from the
immutable Focus lease. This matches the collection's declared waveform/aperture
estimate; it is not an authenticated APG-77 performance value. Missing/nonfinite
aperture, waveform, georeference or observation data cannot produce READY=1.

Epoch/token/collection counters are restricted to 1…16,777,215 for exact transport
through float-capable cockpit consumers. Sequence stops before exceeding its
even exact bound. The parameter owner binds a fixed set of handles per EDPARAM
epoch and checks that context during binding and every write. Partial writes
leave an odd sequence and never acknowledge a bank. The adapter acknowledges
only after a complete even commit and a fresh matching graphics publication.
EDPARAM success proves that the native update function was invoked, not that
the indicator rendered it; the live bank-consumption test remains necessary.

## Validation

`tools/sar-research/DisplayHandoff.cpp` exercises the actual glue and actual
EDPARAM implementation with explicit producer/copy fixtures. It verifies busy
lease retention, queued-copy release ordering, release failure/retry without
duplicate copies, two-record replacement, original georeference/time retention,
request versus canonical identity, resolution calculation, revoked images,
temporary display disable, malformed/unrepresentable metadata, failed parameter
dispatch, EDPARAM epoch changes, lock contention, unknown publication tokens,
stop, source/context reset and shutdown. The separate real-D3D11 publication
validator qualifies GPU copy/state behavior; this handoff test makes no new
claim about actual DCS indicator consumption.

MSVC `/std:c++23preview /O2 /EHsc /MD /W4 /WX /analyze /DNOMINMAX` passes. Clang
22.1.7 instrumented execution covers 19/19 functions and 158/158 lines (100%),
with 151/206 branch outcomes (73.30%). This is partial decision coverage: remaining
cases include combinations of numeric rejection, sequence exhaustion, repeated
native port failures and concurrent interleavings. No MC/DC or live end-to-end
display acceptance is claimed. Lizard 1.17.31 reports no functions above complexity
15 or 60 statement/declaration lines.

Exact hashes, build scripts, logs, executables and raw/merged coverage are under
`F22-Build/sar-gpu-profiles-20261030/display/`. No installation or DCS action was
performed by this focused handoff work.
