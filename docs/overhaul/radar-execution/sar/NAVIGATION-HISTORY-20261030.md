# Canonical original INS history — 30 October 2026

The live225831 investigation identified a phase-trajectory discontinuity:
different RF grants interpolated overlapping, differently bounded NAV chords.
The resulting pulse-to-pulse apparent speed reached1427 m/s while the aircraft
was near281 m/s. Changing the alias threshold would conceal that discontinuity.

`NativeSarBridge` now retains the original validated navigation knots from its
existing parameter-owner read path. There is no second estimator, physical-truth
substitution, callback or transport. The same checked decoder establishes
position/velocity times, source/physical generation, selected-source epoch and
uncertainty. Each distinct original position sample is stored once with its
first successful validation time. Reading or copying it later never renews
either observation time or that receipt time.

The shared history has256 fixed slots. A parameter-owner backlog of8 slots
preserves new knots if a nonblocking consumer briefly holds the bridge lock.
The existing read path flushes that backlog in order; overflow withdraws the
source rather than dropping an interior knot unnoticed. At full history
capacity, the oldest entries are evicted explicitly. Request/source/context
epoch retirement clears both histories. Output plans copy their bracket, so
later retention/eviction cannot mutate a previously admitted phase sample.

`navigation_bracket(CompletedGrant, begin, end, now, output)` returns adjacent
original knots surrounding the pulse midpoint. It separately verifies complete
support across the same chronological piecewise history, including a pulse
whose finite support crosses an interior knot. It never skips that pulse or
replaces the adjacent midpoint pair with a larger per-grant chord. Each covered
history interval remains<=150 ms. RF start/end/observed poses and the grant's
original delayed NAV qualification remain independent evidence.

Output `qualified_time` is the maximum of original retained receipt times used
for support and the original RF NAV qualification; it is never query-now. It
must not exceed RFend+150 ms or the actual current model time. The output keeps
the source lease, original endpoint velocity times and original uncertainties.
The GPU/planner owners preserve that canonical pair separately from original
RF qualification. No phase guard or source uncertainty is relaxed here.

The API clears output on failure: `busy` means try-lock contention, `missing`
means the required later knot is not retained yet, and `stale` means invalid,
evicted or retired authority. Its scan is bounded to255 adjacent pairs. It has
no allocation, I/O, host call, wait or clock renewal. The existing bridge owns
the lock and reset boundary; successful reads grant no RF or imagery credit.

Focused verification executes the actual decoder/bridge history and passes
10,071 checks with MSVC `/W4 /WX /analyze`. Added cases reproduce adjacent RF
boundaries with unequal overlapping coarse chords: the canonical query gives
one continuous196 m/s synthetic trajectory, preserves first receipts on later
queries, covers a knot-crossing pulse, rejects a mutated duplicate, separates
not-yet-retained from evicted history, handles full capacity, and clears on
native epoch retirement. Existing nonblocking bridge/model regressions remain
in the same executable. Lizard reports CC15 for the bounded history scan and
CC4 for its extracted final qualification predicate.

The parent reported full-chain DCS acceptance for run230930 after integrating
this history with the planner/focus owners. The parent owns the exact live
receipt and subsequent matched-build evidence. The source fixture values above
remain software evidence; neither those values nor the live image authenticate
F-22 radar parameters.
