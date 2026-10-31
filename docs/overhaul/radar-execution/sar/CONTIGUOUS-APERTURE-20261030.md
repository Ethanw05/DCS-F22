# Bounded coherent RF and delayed original NAV — 30 October 2026

The former fair interleave deliberately offered SAR only occasional ground
slots. That remains the default for `SarRequest.aperture_s == 0`, but cannot
produce a continuously sampled image when the spatial Nyquist guard rejects
inter-slot gaps. The native bridge now opts an explicit active SAR request into
an estimated1 s contiguous allocation. No pilot selection means no SAR work.

One ordinary airborne discovery must complete before each new requested burst.
Known fire-control/support/maintenance latest-start times and pointed ground
obligations retain priority. Every physical SAR lease still has actual observed
start/end poses, duration<=50 ms, and a bounded reservation. Each next lease
starts at the preceding physical endpoint only if its reservation fits. A due
priority task, invalid lease, or backpressure ends this request's aperture;
draining the queue later cannot resume it across a gap. Routine MAP work occurs
outside the coherent interval. Air discovery resumes after at most the bounded
burst; these allocations are game policy, not APG-77 specifications.

The physical array no longer waits for delivery of a20 Hz INS estimate during
this optional burst. Physical completion stores immutable RF evidence in a
bounded waiting ring. A later *original* INS endpoint must bracket RFend, retain
the same navigation/source/request epoch, and qualify within150 ms of RFend;
the original NAV span must also be<=150 ms. A genuine invalid/stale source
retires waiting and completed records together. Qualification never changes RF
start/end/observed_time, physical poses, or original NAV position/velocity times.
No extrapolation or new navigation estimator is introduced.

`SarGrant.deferred_navigation` and `navigation_qualified_time` distinguish this
later observed qualification from RF observation. The pulse support remains
inside both RF and original NAV spans. `SarGpuFocus::Navigation` carries the
same deferred flag/qualified_time into immutable output pulse records and
checks original bracketing again. The per-cell carrier-phase alias guard is
unchanged; NAV uncertainty is retained, never clamped or restamped.

Waiting RF and published model records share total capacity8; the bridge adds
its own queued and in-flight reservations before permitting a new lease. No
ring overwrites unread work. Existing model retirement and bridge epochs remain
the ownership boundary. Appended diagnostics are NAV_QUALIFIED, NAV_DEFERRED,
MODEL_WAITING and RF_OBSERVED under F22_SAR_DIAG_.

The actual Model validator passes849,238 checks with MSVC/W4/WX/analyze. Its
150 combinations of NAV publication phase0–49 ms and observation lag0/2/8 ms
produce at least0.9 s adjacent RF with original bracketing NAV and stable epoch.
Every lease is<=50 ms; no RF interpolation crosses an unobserved gap. Hard
fire-control/support tests record zero deadline misses; coherent interruptions
return the array to discovery. Full queues stop at8 and source loss retires
both waiting and completed histories. The bridge validator passes9799 checks;
its former replacement-after-overflow expectation now correctly requires a new
request for a new aperture. Default-off/interleaved regression behavior remains
covered. These are modeled scheduler/host tests, not live image proof.

Focus also accepts a validated retained GPU SceneLease through a new overload.
It verifies the owning converter and immediate context, then queues the same
owned immutable geometry copy. It does not read geometry back to CPU or bypass
the retained lease's authority. This supports independently bounded acquisition
and later processing under the existing native image coordinator.
