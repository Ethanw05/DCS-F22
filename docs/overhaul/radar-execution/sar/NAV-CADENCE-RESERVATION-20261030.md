# SAR RF reservation across INS cadence, 30 October 2026

The live 21:51:54 diagnostic identified the failure: with the request/bridge
epoch stable, modeled SAR NAV rejections rose from 5 to 336. Seven completed
looks accumulated by approximately 32 s, then the requested fixed spot left
the steering envelope before the eighth. The bridge FIFO was not deadlocked.
The old 20 ms completion check often preceded the next 20 Hz original INS
sample, retiring the SAR collection epoch on each unqualified look.

The existing AESA owner now reserves an explicit RF interval at start. Its
upper bound is the earliest of start+50 ms, known reachable air-track latest
start, and due pointed-ground latest start. Nominal integration must fit that
reservation. New obligations can shorten it. The grant records
`reserved_end_time` independently of nominal and actual observed end times.

After nominal integration, the same physical array can remain occupied until
a newer original INS endpoint arrives. A bridge-qualified healthy 50–150 ms
sample-cadence gap blocks new SAR starts but does not immediately abort an
already reserved look. Completion still requires a freshly admitted endpoint,
an original NAV time after RF start, valid physical motion/steering, and actual
occupancy no longer than 50 ms. No positions are extrapolated or backdated.
Expiration/preemption aborts just the unqualified look; earlier completed RF
and the collection epoch survive. Real source loss, identity change, clock
rollback and power/SIL retain full retirement behavior.

`NativeSarBridge::active_request(now, Lease&)` gives the graphics coordinator
the existing validated request before the first completion. It uses the same
bounded try-lock and source epoch checks, clears output on failure, creates no
RF grant and never renews source timestamps. There is no additional decoder or
sensor service.

Offline validation runs the actual model and bridge:

- 150 publication cases: 0–49 ms phase offsets at 20 Hz, each with 0/2/8 ms
  original-observation lag and 2 ms model steps. Every case fills eight unique
  grants, preserves one SAR epoch and keeps bounded air discovery.
- Original physical end poses, NAV sample times and RF reservation boundaries
  are checked on every delivered grant. A full FIFO stops new SAR work.
- Fire-control and support runs with sampled NAV have zero deadline misses;
  default-off behavior and existing ground/maintenance regressions still pass.
- Model: 496,697 checks, zero failures. Bridge: 9,800 checks, zero failures.
  MSVC `/W4 /WX /analyze` clean. Native coverage collection reruns the same
  actual model executable, not a replacement scheduler.

Measured native block coverage is 100% for `sar_reservation_end`,
`abort_sar_dwell`, `prepare_sar` and `complete_sar`; 90% for
`prepare_sar_navigation`, and 84% for `start_sar`. The complete `AesaRadar.cpp`
is 89.61% in this focused executable; unrelated cue/search/birth paths are not
fully exercised by this SAR fixture. Counter exhaustion and all driver/source
failures are not claimed covered. The instrumented bridge rerun also passes
all 9,800 checks; its output is `active-request-coverage.xml`.

Outputs: `F22-Build/sar-scheduler-20261030/cadence-results.txt`,
`cadence-coverage.xml`, and
`F22-Build/sar-bridge-20261030/active-request-results.txt`.
The normal-profile DCS repeat `F22-All-Systems-20261030-220044` passed all three
cases: paired scene metadata, GPU copy/depth/canonical coverage, and native SAR
grants. The eight-entry queue saturation, continued air discovery and clean
retirement case took 2.577 model seconds; the previous candidate stalled at
seven entries. [Loaded identity and report](NAV-CADENCE-LIVE-20261030.json)
record the actual process, matched DLL token and installation receipt. This
does not claim pilot controls or a completed focused SAR image.
