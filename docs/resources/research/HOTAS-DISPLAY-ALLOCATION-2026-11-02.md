# HOTAS and display allocation — 2 November 2026

**Current controls:** [user-selected pilot layout](USER-PILOT-LAYOUT-2026-11-02.md)
supersedes physical allocations below. Source observations remain research.

**WMS correction:** the task-selector allocation below is superseded by the
[documented weapon selector](WMS-DOCUMENTED-SELECTOR-2026-11-02.md). Forward-A/A,
left-A/G and aft-NAV are removed. Other allocation evidence remains applicable.

Decision record for the user's single spare hat. This supplements the
[task-control implementation](HOTAS-TASK-IMPLEMENTATION-2026-11-02.md) and
supersedes its forward/aft zoom direction example. Production F-22 detents
remain unauthenticated; the following allocation is an explicit adaptation.

## Aircraft evidence

| Source | What it establishes for this decision |
| --- | --- |
| [F-16C/D T.O. GR1F-16CJ-1, throttle figure 1-9, printed 1-41](https://server.3rd-wing.net/public/Musis/F16/Flight%20F16%20HAF/HAF-F16.pdf) | Separate antenna-elevation and manual-range/uncage knobs, cursor control and a dogfight/missile-override slide. Elevation does not require another four-way hat. Public mirror of the aircraft manual, not a BMS publication. |
| [MCH 11-F16 Vol.5, 10 May 1996, §5.11.10.2, printed 155](https://www.f-16.net/downloads/F-16_Handbooks/11-f-16v5.pdf#page=155) | Ground-map elevation is automatically pointed, with pilot bias through a dedicated thumbwheel. This is an F-16 analogue, not evidence for changing our ground-radar steering laws. |
| [A1-F18AC-742-100, 1 November 2002, WP006; WP011 03 §§83–86; WP015](https://pdfcoffee.com/a1-f18ac-742-100-radar-system-f-a-18-pdf-free.html) | Separate proportional elevation control; azimuth and elevation-bar options are display selections, also accessible by TDC at the display border. DATA and several setup options remain pushbutton-only in the cited configuration. The manual distinguishes configurations; not every option is HOTAS-selectable. Only its unclassified control descriptions were consulted. |
| [2019 AFTC F-35 lab-HOTAS requirement, actual attachment text](https://govtribe.com/file/government-file/fa282319q0050-combo-f-35-hotas-a1-redacted-dot-pdf) | Operational-form/function requirement identifies S2 TMS, S4 DMS, S6 expand/zoom FOV and S8 CMS on the stick; T2 WMS, T3 cursor and T8 format-layer control on the throttle. It does not supply a directional software matrix or authenticate an antenna-control mapping. |
| [John Kent, Code One, “The New Front Office,” 15 June 2006](https://www.codeonemagazine.com/f35_article.html?item_id=35) | Attributed F-35 test-pilot descriptions separate display housekeeping from HOTAS mode engagement. Development-era context, not a current detent specification. |

The Hornet's elevation roller changes scan-center elevation; its bar setting
changes vertical extent. Our AZ/HT/EL labels describe those distinct quantities,
but our AESA's 10/20/40-degree HT choices are existing model parameters, not
authenticated Hornet bar patterns or F-22 values.

## Video transcripts checked directly

Fetched both public English caption tracks during this pass; kept raw research
outside distribution in `F22-Build/hotas-s6-research-20261102`. Captions have
errors; the observations below are paraphrases, not operational specifications.

- [Carlton “Puff” Wilson demonstrator, 88vCjQ8fCb0](https://www.youtube.com/watch?v=88vCjQ8fCb0):
  reviewed 318 segments. At 7:00–7:22 the pilot uses cursor-area zoom; at
  7:53–8:05 the target switch selects/steps targets; at 13:35–13:51 DMS changes
  which display receives the same HOTAS zoom input. The demonstrator is
  expressly simplified; it supplies neither S6 directions nor a depress rule.
- [Ryan “Cujo” Blake demonstration, kScCoPOUqxE](https://www.youtube.com/watch?v=kScCoPOUqxE):
  reviewed 1,751 segments for control references and surrounding passages.
  At 11:04–11:12 a switch changes the controlled display; at 13:47–13:55 and
  17:04–17:10 WMS selects task; at 16:50–17:00 TMS forward selects a target;
  at 20:06–20:12 WMS left selects A/S. Cross-checked the
  [publisher's transcript](https://militaeraktuell.podigee.io/23-inside-the-f-35-cockpit).
  No cited passage establishes AIM-9 selection automatically commanding ACM.

Public forum discussions were used as discovery leads, not as proof of aircraft
software behavior. Commercial replica/simulation switch matrices are not used
to fill gaps in the AFTC inventory.

## Military standards

[MIL-STD-1472F](https://www.denix.osd.mil/soh/denix-files/sites/21/2016/03/02_MIL-STD-1472F-Human-Engineering.pdf),
§§5.1.1.4, 5.1.3.1–.2, 5.4.1.1–.3 and 5.14.4.1.13 guide clear feedback,
predictable directions, accessible controls and functional grouping. This is a
historical edition, not a claim of current compliance. The
[FAA guidance citing MIL-STD-1472G](https://hfcc.dot.gov/publications/docs/GeneralGuidance/zz_FAA_GeneralGuidanceDoc_Chapter_06_Section_02.html)
also prioritizes frequent controls and consistent placement.

The official scopes of [MIL-STD-1787](https://quicksearch.dla.mil/qsDocDetails.aspx?ident_number=37143)
(display symbology) and [MIL-STD-1797](https://quicksearch.dla.mil/qaDocDetails.aspx?ident_number=70037)
(flying qualities) were checked. Neither scope supplies a universal TMS/DMS/WMS
direction matrix. No controlled-distribution document was obtained through
those records. Do not label an invented detent “MIL standard.”

## Allocation adopted in the mod

| Task | Primary interface | Current behavior / boundary |
| --- | --- | --- |
| Designate/reject, step targets, interrogate | TMS / cursor press | Existing context-dependent owner; not display-focus commands. |
| Choose display of interest | DMS | Focus only; four MFDs and HUD. |
| A/A weapon selection; station/family step | Documented weapon selector and weapon-step button | WMS selects gun/AIM-9/AIM-120. NAV/A/G use separate interfaces. See the correction above. |
| Range and expansion | S6 | Forward/aft: range increase/decrease. Right/left: expand in/out. Depress: radar normal view. Directions/reset are adaptations requested for the spare hat. |
| Move scan center vertically | Antenna-elevation up/down | Existing discrete throttle-function rows and MFD EL buttons. No spare hat required; no proportional axis added. |
| Change scan width / vertical extent | Radar MFD AZ / HT | Existing bezel actions. Individually bindable auxiliary functions remain; an extra radar hat is not prescribed. |
| Search-mode setup, gain, declutter, ground beam/scan options | Radar MFD | Context-qualified existing controls. No automatic claim of Hornet border selection. |
| Bomb profile, quantity, spacing, target coordinates | STORES / UFC | Existing program/target pages; release stays on HOTAS. |
| Route editing, TACAN/ILS tuning, INS configuration | NAV / UFC / system pages | Existing owners; not overloaded onto combat hats. |
| Countermeasure execution/consent; program editing | CMS; DEF/UFC | Immediate control stays hands-on; setup stays on the display. |
| Autopilot disconnect; autopilot setup | Paddle; flight-control interface | No mode-selection hat invented. |

S6 uses command IDs 10726/10727/10749/10750/10751 and existing owner routes.
The shared binding router also registers the function-named aliases; adding the
normal-view hat row adds alias 15051. These are alternative input paths to one
service, not duplicate scale controllers. S6 depress never performs CNTR/RSET,
target rejection or antenna recentering. On NAV it is inapplicable; directional
scale controls use NAV's owner. Unsupported/passive formats receive no radar
fallthrough. Ground expansion retains its existing mode/availability guards.

Both profiles group S6 rows for manual binding. Existing saved assignments,
including airbrake, remain intact. Function-only radar shortcuts move out of
the physical HOTAS categories. The legacy press-width/hold-height auxiliary
shortcut remains available as a documented mod convenience, not a military
control claim.

This allocation does not implement every option of three different aircraft.
In particular, Hornet cursor-to-border selection is documented research, not
an implemented capability. The mod's existing bezels provide the selected
configuration interface. No radar simulation, navigation service, SAR,
helmet or night-vision code is added by this change.

## Verification and installation

67 focused checks pass through the existing Lua 5.1 input, combat, radar and
weapon owners. Six additional checks exercised the actual MFD controller's
AZ, HT, elevation up/down and range up/down bezel paths into Radar_System;
repeated down events changed each setting once. Pinned Luacheck 1.2.0 reports
no new diagnostics versus f6b5bbe, and changed functions are below complexity
15. Test-only if/elseif instrumentation covers 13/34 outcomes in the profile
module; profile builders run in their own host and are not instrumented by
that wrapper. This is not full branch/MC/DC coverage or aircraft validation.

Only the shared HOTAS binding module is installed. Both installed default
profiles load it; saved input files, physical assignments, hooks, audio and
native DLL are preserved byte-for-byte. Installation identity and the checks
are recorded outside distribution in
`F22-Build/hotas-s6-research-20261102/INSTALLATION.json` and `validation.json`.
No in-DCS flight test or cockpit UI verification is claimed.

## User-supplied F-16 stick evidence, subsequent review

The supplied screenshots show T.O. GR1F-16CJ-1, figure 1-46 sheets 1–2,
printed 1-128–1-129. They directly establish stick-control identities, trim
directions, NWS/refueling-disconnect contexts, selected-display FOV cycling,
trigger/release functions and a paddle that interrupts AP while held. DMS,
TMS and CMS detail is explicitly referred to GR1F-16CJ-34-1-1; the screenshots
do not themselves authenticate a complete directional matrix.

The pasted table matches [xflight's Side Stick Controller page](https://www.xflight.de/pe_org_par_ssc.htm).
Its CMS paragraph explicitly gives an assumed SP3 setup. The
[Falcon 4.0 SuperPAK 3 manual](https://www.f-16.net/downloads/Falcon_4_Manuals/f4_manual_SP3.pdf)
also describes an assumed CMS mapping. Treat that portion as simulator
guidance, not a primary aircraft requirement. The pasted right-trim wording
also differs from the supplied manual: right input lowers the right wing.

Current mod differences remain explicit: DMS left/right focus the side MFDs,
whereas the F-16 format-stepping scheme changes their selected formats; the
mod paddle disconnects AP rather than providing the pictured held override.
The mod's simplified targeting/rejection paths are not a complete F-16
SAM/STT/TWS/ACM transition matrix. These findings do not authenticate the
same gestures for the F-22 or justify copying aircraft-specific sensor modes
that this mod does not implement. No runtime or saved-binding change is made
by this evidence annotation.
