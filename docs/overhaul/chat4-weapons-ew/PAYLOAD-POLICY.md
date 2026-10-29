# Payload catalogue cleanup — 29 October 2026

P-WPN-007 follow-up: the user requested removal of payloads without documented
F-22 applicability, explicitly retaining IRST and historical/modern AIM weapons,
then requested removal of AIM-120B as well.

Removed from aircraft station options and cockpit capability declarations:

- Mako A/A: no public evidence identified for this air-to-air variant. Delete
  its weapon registration, exclusive model and five supplied presets.
- Mk-83 training: a development/training convenience, not a documented F-22
  payload. Delete its custom loadout registration and two station options.
- AIM-120B: F-22 carriage was not substantiated in the research. Remove all
  eight station options, its six-missile preset and native-type fallback support.
  This is a catalogue decision, not proof that it has never been carried.

Retain AIM-9M/X/Block II, AIM-120C/C-7/C-8/D-3, AIM-260, CATM-9M, GBU-32,
IRST, conventional/low-drag tanks, and Mako strike. Retention of modern options
does not authenticate every variant, rack combination, performance value or
operational fielding status. In particular C-8 remains a user-retained option;
Raytheon's public C-8 flight-test announcement describes an international
variant tested on an F-15C, not an F-22 qualification.

Mako strike remains experimental and unavailable for player release. Lockheed
Martin documents an internal F-22 fit-check, not operational fielding or our
specific anti-radiation implementation. The existing unavailable legacy GBU-32
alias is unaffected. GBU-39 integration is separate work.

The 18 surviving presets retain their names and are indexed contiguously.
Retired display label slots remain reserved, preserving other label IDs.
The Mako icon is shared with the retained strike weapon and stays installed.
Archived audits/research and quarantined historical test fixtures remain
historical evidence; the active release fixture now uses a synthetic bomb ID.

References used for the catalogue decision:

- [USAF F-22 fact sheet](https://www.af.mil/About-Us/Biographies/Display/Article/104506/f-22-raptor/)
- [Lockheed Martin Mako fit-check disclosure](https://www.lockheedmartin.com/en-us/news/features/2024/mako-a-hypersonic-missile-thats-more-than-ready.html)
- [Raytheon AIM-120C-8 flight test](https://raytheon.mediaroom.com/2023-09-01-US-Air-Force%2C-RTX-complete-first-flight-test-of-AIM-120C-8)

Validation: 17 existing store-profile, release and Lua-syntax checks pass with
Lupa 2.6 / Lua 5.1. Registration evaluation confirms all 11 station catalogues
equal their previous contents minus only the three removed stores. All 18
presets have unique, admitted stations and satisfy declared exclusions.
AIM-120B's native-type fallback no longer grants release support. Scoped
luacheck 1.2.0 reports no new diagnostics against the pre-change HEAD.

Deployment is a targeted four-file Lua update and three-file deletion to the
normal Saved Games F-22A installation, after checking DCS is closed and each
affected installed file matches the pre-change source. No native rebuild is
needed. Verification and the installation receipt live in
`F22-Build/payload-cleanup-20261029/`. No DCS flight qualification is claimed.
