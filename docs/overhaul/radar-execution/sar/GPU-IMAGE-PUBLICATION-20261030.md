# Completed GPU image publication — 30 October 2026

`SarGraphics.h/.cpp` remains the single native texture/material adapter called by
the existing ground-video frame owner. It retains the qualified two 256×256
RGBA8 native surfaces (`F22_SAR_IMAGE_0/1`) and cockpit materials (`F22SAR0/1`).
It creates no callback, device, worker or alternate display service.

## Explicit lifecycle and image ownership

The simulation owner supplies `request(enabled, owner_epoch, calibration=false)`.
The epoch is the GroundVideo/capture lifecycle, **not a collection number**.
`needs_prepare()` requests an explicit render-owner warm job; only `prepare`
resolves the native adapter, creates surfaces/two event queries and binds native
materials. Lazy material availability can return pending and request another
warm job without recreating resources or rebinding an already-bound bank.
Successful binding clears an earlier binding error. `begin_frame` allocates no
resources and performs no material lookup, file I/O, readback, waits or Flush.

The existing owner validates a completed Focus lease immediately before calling
`queue_image(context, texture, epoch, token)`. The adapter checks the exact owned
immediate context, source device, 256² single-mip/single-layer RGBA8 UNORM default
texture, no MSAA, source epoch and a strictly increasing nonzero token. Feedback
from either publication surface is rejected. This API cannot establish a caller's
Focus provenance by itself; producer-current validation remains mandatory.

Only one copy is outstanding. A valid call copies into the nondisplayed bank,
ends that bank's preallocated event, and returns pending. The owner can release
the source lease **after** pending confirms that the same-context GPU read was
queued. D3D command order and resource lifetime retain the source through the
copy. A busy/error return does not authorize releasing a lease that the caller
still intends to publish. Both resource copy and event End use the shared
`SarD3DState::Unpredicated` guard; no pipeline bindings are changed.

Each BeginFrame polls at most two event queries with DONOTFLUSH. Only a completed,
still-qualified copy updates `Publication{epoch,token,bank}`. Publication uses
atomic fields and a sequence marker; `read_publication` attempts one bounded
coherent read and returns false during a concurrent update. It never spins or
renews image metadata. Original image metadata beyond these IDs remains with
the owning collection/image record.

## Bank selection, cancellation and retirement

After applying the published bank to cockpit parameters, the parameter owner
calls `acknowledge(epoch,token)`. Incorrect/stale acknowledgements are ignored.
The graphics owner must observe the acknowledgement on **two successive
BeginFrame calls** before another queue can reuse the former displayed bank.
Previously queued same-context native reads precede the subsequent copy. This
handshake is an integration contract, not proof that DCS's native indicator
actually consumed the parameter; a live rapid-publication test remains required.

The old completed image remains published while a new copy is pending, when a
collection fails/cancels, and after `request(false, same_epoch)`. Disabling also
increments a cancellation generation: disabling and reenabling between frames
cannot resurrect a pending publication. The already queued copy retires normally.
New owner epochs immediately make old publications unreadable and require warm
preparation. Device/context mismatches and query errors withdraw publication;
a changed device requires explicit shutdown and preparation on its new context.

`shutdown` is a stopped-owner lifecycle call, never an ordinary collection cancel.
Stop producers and native users first. It withdraws publication and releases COM
references and native owners without waiting; Direct3D retains GPU references
needed by already queued commands. It does not recycle pending resources into a
different operation. Replay token/epoch watermarks survive reinitialization of
the same owner. Actual native renderer teardown ordering remains a host check.

Calibration is opt-in only. Its pattern uploads occur in explicit preparation,
and calibration **never returns an operational Publication**. Leaving diagnostic
mode requires preparation and a new completed producer image; a rainbow cannot
silently become an operational SAR image.

## Isolated D3D11 evidence

`tools/sar-research/GraphicsPublication.cpp` executes the production adapter on
an isolated real D3D11 debug device. It supplies fake native owner/material
objects solely to exercise the already qualified ABI path; it does not claim
that those fixture objects authenticate an installed DCS build. No DCS process
or installation is touched by this validator.

The fixture verifies lazy bank availability and allocation counters, exact copied
pixels, delayed publication, previous-image retention, rapid replacement refusal,
incorrect acknowledgements, the frame acknowledgement barrier, source release
immediately after queueing, cancellation between frames, source-epoch retirement,
token replay across reinitialization, format/dimension/device/context rejection,
diagnostic separation, and shutdown with a copy in flight. Host FALSE predication,
viewport and topology remain unchanged. Other state is untouched by the D3D copy
and query APIs. The fixture alone uses blocking readback and Flush to verify the
result on its headless device; production does neither.

MSVC `/std:c++23preview /O2 /EHsc /MD /W4 /WX /analyze /DNOMINMAX` passes. Both
optimized and Clang 22.1.7 instrumented runs report **zero D3D11 warnings/errors**.
Lizard 1.17.31 finds no functions over complexity 15 or 60 statement/declaration
lines in the adapter/validator. Coverage includes 36/38 functions (94.74%),
321/355 lines (90.42%) and 276/422 branch outcomes (65.40%). Native module
resolution/PE profile checks are
deliberately bypassed by the isolated fixture. Driver allocation/query failures,
device removal, concurrent request interleavings and actual cockpit parameter
consumption are not fully covered; no MC/DC or live-display acceptance is claimed.

Exact current source hashes, compiler logs, output, coverage data and executable
are recorded externally under
`F22-Build/sar-gpu-profiles-20261030/publication/`. Parent-owned callsites wire the
warm job, parameter acknowledgement and completed Focus output into this adapter.
