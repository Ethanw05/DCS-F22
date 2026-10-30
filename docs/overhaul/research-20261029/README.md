# Research-backed radar update — 29 October 2026

Installed for user flight testing. This update fixes two reproduced scheduler
defects using the existing native radar owner. It adds no parallel sensor,
transport, association service or actuator controller.

## Source and behavior

[John A. Malas, F-22 Radar Development (1997), printed pp. 833–834](https://www.mycity-military.com/uploads2/154453_575645487_IEEE%20MALAS%20F-22%20RADAR%20DEVELOPMENT.pdf)
describes separate search/track measurement functions and interleaved tasking.
That architectural evidence motivated the code review; the implementation below
is a simulation engineering choice, not recovered APG-77 scheduling software.

- Search-volume/range/role changes previously canceled every in-progress dwell.
  Continuous changes could prevent track measurements and their reserved
  discovery work from completing. The active measurement now finishes once,
  with its original beam, and the next dispatch uses the latest search request.
- An unreachable priority track previously won deadline selection, then was
  rejected after other candidates had already been skipped. It could prevent
  another reachable priority track or routine maintenance from receiving updates.
  Reachability is now checked before a candidate can win scheduling.

The sole array budget, processing delays, source timestamps, measured association,
receiver sensitivity and estimated radar parameters are retained. SIL, power
withdrawal and source-generation changes still cancel work immediately.
Existing native/Lua ownership and saved command IDs are unchanged.

The wider source sweep remains useful for future configuration and evidence
work. It does not justify assigning every planned IFF/IRST/navigation upgrade
to the current aircraft, treating forum range claims as calibration, or replacing
the explicitly estimated GCAS controller with an unverified production model.
Those evidence limits remain in the [research queue](../../resources/research/public-source-sweep-2026-10-29/FOLLOWUPS.md).

## Verification

Three new behavioral cases failed against the old implementation: continuous
search changes, unreachable first priority with a second priority, and unreachable
priority with routine maintenance. All pass after the fixes. Additional cases
verify immutable active measurement geometry, latest-request retargeting, and
SIL/power/generation cancellation.

The prior interleave test assumed that an A/G role command would immediately
abort the current dwell to create a scheduling opportunity. Its due-support
precedence assertion now runs at an actual dwell boundary. The precedence
requirement remains intact; the new boundary test independently rejects
mid-measurement retargeting.

- MSVC C++23 Release DLL build succeeded.
- All 40 registered native CTest cases passed.
- All 118 selected Lua/integration cases passed, with zero skips, including
  actual native/Lua radar round trips, SAM/VSR, ground designation and release.
- Changed scheduler code and its dedicated native test compile with
  /W4 /WX /analyze. The full target retains its existing warning policy.
- Added recurring work is bounded by ten priority slots, with no new allocation.
  The two changed production functions remain below the 60-line target.
  No instrumented branch-coverage percentage or DCS flight acceptance is claimed.

Logs and exact package identity are outside the checkout in
`../F22-Build/research-20261029`: `before.log`, `after.log`,
`build.log`, `interleave-build.log`, `ctest.log`,
`lua-regressions.json`, `lua-regressions.log`, `INSTALL-PLAN.json`
and `INSTALLATION.json`. The shared external build is
`../F22-Build/parity-20261029/build`.

## Installation

Replaced only `bin/F22.dll` in the normal installation:
`C:\Users\Ethans Desktop 2.0\Saved Games\DCS\Mods\aircraft\F-22A`.
The checkout's bin copy matches it. The build's exported source/configuration
identity matches the current native sources and CMake cache.

DLL SHA-256:
`d88ddd02f3449f4410129606d77d1fc25c519f9bb6f94591aa3d76aa5f62c70d`.

The prior installed package's other 54 runtime files matched their sources.
All 87 protected paths retained their pre-install hashes, covering saved
controls, HUD assets, sounds and hooks. Unrelated local deletions and pending
work were not deployed. No backup was created and DCS was not operated.

[Flight-test procedure](FLIGHT-TEST.md). File identity is verified; actual loaded
identity, cockpit behavior and flight observations remain for the user test.
