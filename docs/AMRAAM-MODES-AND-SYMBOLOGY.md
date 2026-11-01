# AIM-120 modes and symbology review

Researched 31 October 2026. Source checkout baseline: `776e5146aba4076411d6dc74fc1ff5256e33fae8`, with concurrent local changes. This is a source review and public-documentation comparison, not an in-game test or an implementation change.

## Implemented scope, 31 October 2026

The user's final direction is to keep the existing launch envelope, range and velocity symbology and add the new modes/associated symbols. The broader research proposals below are not implementation claims.

Dedicated radar-hat controls and direct NAV binding are documented in
[Radar hat and direct NAV](RADAR-HAT-CONTROLS.md). TMS remains the weapon acquisition
hat; RWS/TWS selection is on the separate radar hat.

- Restored the original vertical MIN/MAX/TURN scale, range pointer, scaling and RNG/VC readouts after checking GitHub `main`. The reviewed HUD blobs are `e232018e68461a3c6163ef525a73854b3f1b485d` (`engagement.lua`) and `ed66fc020bee8e4800424f12981e7db0c8175e2e` (`readouts.lua`). The GitHub engagement computer was also reviewed; its range/closure and launch-zone computations are retained. No circular range display, new aerodynamic range scale or altered SHOOT eligibility is installed.
- Added deliberate TARGET/VISUAL selection through **AIM-120 - Toggle Target / VISUAL (MADDOG)**, command 10814 on weapon device 4. The new action is unassigned by default; saved bindings are unchanged. Changing selection cancels held release consent; leaving A/A resets VISUAL. This deliberate selector is a mod choice, not an exact Hornet control reproduction.
- VISUAL uses the existing native payload callback with target zero and a readable, zero-initialized three-float point, retains arm/power/ground/bay interlocks, and records an immutable visual-shot flag. It requires a fresh acknowledged selection lease and supports stock AIM-120B/C types 24/106. No additional private DCS hook or missile-flight/seeker model was introduced.
- AIM-120 HOTAS/HUD: selection announces BVR; TMS up/down/right select BORE/VACQ/WIDE with the same acquisition outlines as gun mode. TMS left toggles VISUAL/MADDOG once per press, including a held press. Up/down/right explicitly restore targeted launch before selecting the radar pattern. RWS/TWS uses the existing radar controls; TMS-left IFF behavior in other weapon/master modes is unchanged. FLOOD has no implemented compatible missile/illumination backend and is not advertised. Selecting AIM-120 again returns to BVR search, retaining a confirmed radar lock; TDC remains target designate and missile-step remains reject. VISUAL/MADDOG retains its separate deliberate binding. SAM/VSR mode labels are now included in the existing radar-status row. Saved physical bindings and launch-envelope logic are unchanged. Internal Lua command 10815 restores TARGET without toggling it; existing 10814 remains the public VISUAL toggle. No native hook was added.
- Added visual boresight reference, estimated lead dot/reference circle, target aspect, breakaway X and turn-zone SHOOT flashing. The lead display uses current matched native TOF plus constant target velocity; it cannot alter the existing launch envelope, launch permission or SHOOT computation. Circle sizes and steering display gain are mod presentation choices; the visual circle does not establish an authenticated seeker FOV.
- One right-hand slot shows pre-launch ACT or the newest airborne AIM-120: TTA counts down the existing launch-time activation estimate, then TTG counts down estimated intercept time. This follows the Hornet manual's calculated activation/intercept workflow (installed guide, pp. 293 and 296); TTA is our requested post-launch label. A separate acquisition-delay phase was erroneous and has been removed. The display's estimated transition does not declare actual seeker lock, release radar support or change launch permission. Older airborne shots appear left in launch order as `M1: TTG 8`, `M2: TTA 5`; selecting another target does not select another HUD missile. Completed shots disappear without renumbering surviving missiles. Missing estimates still show `--`; visual shots never inherit target timing. The launch envelope, RNG/VC and native seeker behavior are unchanged.
- Validation: 58 focused Lua cases, including original HUD geometry, release interlocks, stale prediction rejection, support ownership and 192 fixed-text state combinations; three native test executables passed, including the actual payload callback with a recording launch port. Lua 5.1 compilation and scoped baseline-relative luacheck passed with zero new diagnostics. Five actual-Lua/stroke-font previews inspected. DCS acquisition, internal-bay launch geometry and in-cockpit optical appearance still require flight verification.

Latest timer-layout validation: 37 focused Lua tests passed, including three-shot phase transitions, target changes, shot retirement/reset, ring reuse, estimated activation crossing without fabricated seeker state, original envelope/release tests and full-capacity text clearance. All five changed runtime Lua files compile under Lua 5.1; baseline-relative Luacheck reports no new findings. Five geometry previews rendered and the three-shot view inspected. This remains offline verification, not a DCS flight test.

HOTAS mode-display follow-up: 41 focused checks passed, including encoded saved HOTAS commands through Combat_System and Radar_System into actual HUD declarations at all five focus positions, repeat AIM-120 selection, left MADDOG selection, held-left debounce, return to targeted launch, cancellation of held release and held-right WIDE retention, target-free labels, acquisition/lock visibility, original weapon release checks and text clearance. The broader radar-geometry suite still has unrelated MFD bezel and scope-scale expectation failures in concurrently changed display code. The retired standalone combat test cannot run because its old startup fixture is absent; the new owner-based cases cover the changed controls.

Build, preview and installation evidence: `../F22-Build/amraam-20261031` beside the checkout. Sources below retain the original research snapshot for provenance.

## Finding

The mod has a target-cued AIM-120 workflow, launch-zone presentation and post-launch bookkeeping. It does not have an explicit visual/MADDOG launch workflow. Its normal MRM release path requires a radar weapon target and guidance backend, so adding a HUD label alone would not enable the mode.

Public sources establish broad AMRAAM capabilities and useful simulator cockpit analogues. They do not establish the F-22's exact mode names, selector behavior, reticle dimensions, seeker schedules or annunciations. Proposed F-22 UI below is a mod design recommendation, not an authenticated Raptor cockpit reproduction.

## F-22-specific follow-up research

Expanded on 31 October 2026 to distinguish actual F-22 evidence from other aircraft's display implementations.

| Public primary source | What is documented | Consequence for the mod |
|---|---|---|
| [FAAC: ZAP / Common Weapon Engagement Zone](https://www.faac.com/military/air/zap-missile-launch-envelope/) | The supplier lists the F-22 among integrated platforms. Its software provides dynamic launch zones, launch acceptability regions, steering-error/shoot information and updated post-launch time-to-impact/shot assessment. | A richer engagement computer has a direct F-22 capability basis. This does not authenticate a particular Raptor circle, acronym, range definition or our estimates as equivalent to ZAP. |
| [Lockheed Martin: F-22 Block 3.0, 5 January 2001](https://news.lockheedmartin.com/2001-01-05-F-22-Raptor-Achieves-Key-Program-Criteria-First-Flight-of-Raptor-4005-Armed-With-Block-3-0-Avionics) | Integrated sensor fusion supports acquisition, tracking, identification and engagement of multiple targets. | Develop a coherent target/weapon picture across HUD and head-down displays. The release does not supply detailed shoot-list mechanics. |
| [Chief test pilot Paul Metz interview, September 1998](https://www.ausairpower.net/API-Metz-Interview.html) | Firsthand account of automatic sensor tasking and presentation of a consolidated tactical picture. Metz gives an identified hostile displayed as a red triangle as an example. | Useful evidence for presentation philosophy and one head-down identity example. It is a developmental-era interview, not a complete current symbol specification. The monochrome HUD cannot convey identity by color alone. |
| [Lockheed Martin F-22 Fast Facts, December 2019](https://www.lockheedmartin.com/content/dam/lockheed-martin/aero/documents/F-22/F-22FastFacts_12-19.pdf) | Increment 3.2B integrates AIM-120D/AIM-9X and expands IFDL functionality. | Name the aircraft configuration being approximated. A C-model stock missile and its estimator must not be renamed D or assigned invented D performance. |
| [USAF missile-test account, May 2017](https://www.afmc.af.mil/News/Article-Display/Article/1218782/raptors-take-out-aerial-targets-in-milestone-missile-tests/) | F-22 developmental missile tests against multiple aerial targets during 3.2B testing. | Corroborates weapon-integration work; does not reveal launch-mode controls or cue geometry. |

No F-22-specific MADDOG selector or complete AMRAAM HUD page was authenticated in this search. Visual launch remains a supported AMRAAM/DCS analogue to adopt explicitly. This is a distinction about provenance, not a reason to omit the feature from the mod.

The existing [historical HUD ledger](resources/research/HUD_SYMBOL_LEDGER.md) remains useful for the flight instrument styling. Its USAF flight-display illustration does not establish missile symbology. Manuals for *iF-22*, *F-22 Lightning 3*, and *Total Air War* surfaced in searches but were excluded as evidence for real F-22 behavior. The ANG's 2017 HMD document describes a requirement; it is not proof that an HMD was operational in that configuration.

## Comparison with DCS aircraft

| DCS aircraft | Documented A/A display/workflow examples | What is worth adopting |
|---|---|---|
| F-15C | VISUAL launch; ASE circle/steering dot; aspect; RMIN/RTR/RPI; pre/post-launch timers; TWS target ordering; bearing-only HOJ. [Official manual](https://www.digitalcombatsimulator.com/upload/iblock/1ad/F-15C%20DCS%20Flaming%20Cliffs%20Flight%20Manual%20EN.pdf), pp. 58–61, 69–71. | A clear visual-launch state, readable linear range presentation and identifiable missile assignments. Do not transfer its numeric seeker/ACM limits to the F-22. |
| F-16C | SLAVE/BORE, ASEC/attack steering cue, DLZ and activation/impact timing. [Official Steam-distributed guide](https://shared.akamai.steamstatic.com/store_item_assets/steam/apps/1090850/manuals/DCS_F-16C_Early_Access_Guide_EN.pdf?t=1766159706), pp. 182–185. | Separate weapon mode from radar mode; distinguish line-of-sight designation from missile steering. The downloaded 232-page guide is an early edition, not evidence of every current feature. |
| F-16C, later update | Eagle Dynamics explicitly added AIM-120 M/F-pole HUD indications in [DCS 2.7.18.30765](https://www.digitalcombatsimulator.com/en/news/changelog/release/2.7.18.30765/). | A possible later estimated separation-at-event display. Not part of the first pass; a validated event/trajectory prediction must precede it. |
| F/A-18C | VISUAL reticle; NIRD/ASE, aspect/steering, launch limits, ACT/TTG, stores programming and flyout indications. [Official guide](https://www.digitalcombatsimulator.com/upload/iblock/8d7/2s3e89jqknz7xmti8hrhe1bjt2uw1s3e/DCS%20FA-18C%20Early%20Access%20Guide%20EN.pdf). | A complete sequence from selection through post-launch. Retain our HUD layout rather than adding a second redundant circular range display. |
| F/A-18C, MSI updates | ED added designation of AWACS SURV tracks as L&S/DT2 in [2.9.19.13478](https://www.digitalcombatsimulator.com/en/news/changelog/release/2.9.19.13478/), and subsequently described source-dependent memory/ranking in its [MSI progress notes](https://www.digitalcombatsimulator.com/en/news/changelog/release/?PAGEN_2=2). | Show track source, age and memory state consistently. Display designation does not automatically establish weapon-quality targeting through our adapter. |

F-15C pages 59–60 and F-16C page 184 were also rendered and visually inspected. Their steering cues are separate from the target designator; their range information has distinct limits, not a single in-range flag. BMS remains a separate simulation reference and is not used as proof that DCS currently implements its detailed loft or seeker-phase presentation.

## Proposed fuller AIM-120 A/A mode

This is the recommended feature set, not an assertion that these exact labels or shapes are in an operational F-22. Preserve the existing flight dials, typography and optical alignment. Give detailed weapon setup and engagement history to the head-down display; reserve the HUD for immediate launch/steering/support information.

| Feature | Pilot-visible result | Existing implementation to use / work required |
|---|---|---|
| 1. TARGET and VISUAL weapon selection | A clear selected mode on the weapon page and HUD; VISUAL gets its own launcher-aligned aiming reference. | New AMRAAM state, command routing and qualified uncued launch path. Keep aircraft-radar BORE independent. MADDOG can be the explanatory/control name; the final legend is a mod UI choice. |
| 2. Attack steering | Distinct target box and steering marker, with an allowable-steering reference where the solver supports one. | Existing target/ownship geometry is available. A fixed target-angle threshold is not an ASE solution. Requires a validated native or explicitly estimated steering calculation; no hardcoded circle masquerading as shot quality. |
| 3. More useful range scale | Actual target range plus visually distinct minimum, turn-away, maximum and aerodynamic limits where valid. | MIN/MAX/TURN already exist; `F22_DLZ_RAERO` is published but unused by the reviewed cockpit. Review semantics and validity before exposing the fourth limit. Keep current nautical-mile readouts and avoid replacing them with binary IN/OUT text. |
| 4. Pre-launch timing | Estimated activation and intercept times for the currently selected target/weapon, distinguished from a missile already airborne. | `NativeSidewinder.cpp` already publishes `F22_TOF_NATIVE_VALID`, `F22_TOF_TARGET_ID`, `F22_TOF_TYPE`, `F22_TOF_TIME`, `F22_TOF_SECONDS`, `F22_TOF_SOURCE`, `F22_TOF_ACT_VALID` and `F22_TOF_ACT_SECONDS`. Check identity, freshness and source before display; these estimates are not seeker telemetry. |
| 5. Target aspect | A small, readable aspect indication alongside existing range/closure information. | Derive from the owned track velocity and relative geometry, not world truth; blank when velocity is invalid. Exact cue shape remains an analogue/design choice. |
| 6. Shot association | Identify which target has a missile assigned, how many actual launches occurred against it, and which shot's timer is displayed. | Reuse `F22_MSL_nn_TARGET`, sequence/validity/support records and existing primary/secondary designation/target swapping. Add presentation without claiming the currently existing DT2 behavior is missing. |
| 7. Clear support state | Per-shot support/coast/lost presentation and an estimated activation transition with understandable provenance. | Extend the current state model to distinguish target-cued from visual launches. Keep emission, predicted activation and confirmed simulated acquisition distinct. Neither a countdown nor a disappearing missile is proof of a kill. |
| 8. Release readiness | Concise explanation when a pilot's release request is held by arm, power, bay, store or target requirements. | Reuse actual release gates. Keep launch permission separate from recommended shot geometry: an absent SHOOT cue must not silently imply the trigger is mechanically inhibited. |
| Later: HOJ, loft, poles, donor-only employment | Additional functions with actual supporting behavior rather than labels alone. | Require validated native handoff or prediction support. Reuse existing bindings where possible; document every new private dependency in the hooks inventory. |

The first implementation should deliver 1, 3, 4, 6, 7 and 8 together as an intelligible weapon workflow, with 2 and 5 added as their calculations are validated. Detailed loft/pole and HOJ work should follow separately. The existing native pre-launch estimates mean timing is not a new solver project, although publishing them on the HUD still requires matching and freshness checks.

Proposed display states:

- **TARGET, no valid designated track:** show selected weapon and the missing-target condition; suppress target-specific predictions. Do not silently switch to VISUAL because a track dropped.
- **TARGET, valid solution:** show the designation, steering when available, range scale, aspect and pre-launch estimates. Keep previous missiles' support status available when selecting another target.
- **VISUAL:** show a distinct acquisition reference and mode legend, retain actual weapon/arm/bay status, and suppress target-derived launch-range or impact claims.
- **After launch:** retain immutable shot type and target association. Estimated progress can be shown, but a visual shot with no known target cannot acquire a fabricated target-specific impact time.

These recommendations build on the documented F-22 emphasis on integrated information. They do not call for copying every teen-series sensor switch into the Raptor or replacing the stock DCS missile simulation.

## Launch modes, search modes and guidance phases

| Item | What the sources support | Relevance to this mod |
|---|---|---|
| Target-cued launch | Inertial midcourse guidance, launch-aircraft updates and onboard active terminal guidance are documented by [NAVAIR](https://www.navair.navy.mil/product/AMRAAM) and [Raytheon](https://www.rtx.com/raytheon/what-we-do/air/amraam-missile). | Our existing target-linked path is the starting point. STT and TWS are aircraft radar modes, not different onboard seeker modes. |
| Visual / boresight / MADDOG | The [DCS Hornet guide](https://www.digitalcombatsimulator.com/upload/iblock/8d7/2s3e89jqknz7xmti8hrhe1bjt2uw1s3e/DCS%20FA-18C%20Early%20Access%20Guide%20EN.pdf) documents an uncued VISUAL launch with a seeker field-of-view circle. | Missing explicit mode selection, launch path and HUD indication. Validate the stock missile's uncued launch behavior through our common native weapon device. |
| Home-on-jam (HOJ) | [NAVAIR](https://www.navair.navy.mil/product/AMRAAM) confirms the capability. The [DCS F-15C manual](https://www.digitalcombatsimulator.com/upload/iblock/1ad/F-15C%20DCS%20Flaming%20Cliffs%20Flight%20Manual%20EN.pdf) describes jammer-strobe targeting and HOJ indications without radar range. | No dedicated HOJ weapon selection/indication found in the reviewed owners. This does not prove DCS's stock missile lacks autonomous HOJ behavior. A jammer detection alone does not establish a valid HOJ shot. |
| Inertial-active / launch without subsequent updates | The [BMS acquisition article](https://www.falcon-bms.com/blog/aim-120-bms-acquisition-model) describes this separately from command-inertial and visual launch. It explicitly distinguishes its own modeled and unmodeled capabilities. | Do not equate a lost update link with a targetless MADDOG launch. Evidence here is insufficient to add a claimed F-22-selectable inertial-active mode. |
| HPRF/MPRF search and terminal acquisition | The [BMS developers](https://www.falcon-bms.com/blog/aim-120-bms-acquisition-model) describe seeker search followed by acquisition, with HPRF/MPRF stages in their model. They explicitly acknowledge estimates and simplifications. | These are seeker phases, not evidence for pilot-selectable search buttons in our aircraft. Do not infer exact DCS phase behavior or F-22 cockpit telemetry from BMS. |
| Loft | The [BMS 4.38 manual](https://cdn.falcon-bms.com/docs/4.38/TO%201F-16CMAM-34-1-1%20BMS.pdf), section 4.3.2.5.1.4–5, documents pilot loft steering cues. | A loft cue needs an actual trajectory/steering solution. It is not justification for a generic AIM-120 LOFT toggle or a fixed pitch command. |

The existing radar `BORE`, `VACQ` and `WIDE` modes acquire targets with the aircraft sensor. An AMRAAM visual launch must remain a separate weapon state. Similarly, the AIM-9's caging and seeker controls are not AMRAAM controls. FLOOD is the Sparrow workflow in the Hornet manual, not the name for AMRAAM visual launch.

## What already exists

| Source | Implemented behavior observed in code |
|---|---|
| [Weapon_System.lua](../Cockpit/Scripts/Systems/Weapon_System.lua), `mrm_supported` | MRM launch requires radar power, radar backend, positive weapon target ID and TWS guidance backend, in addition to arm/power/bay/store checks. `F22_MRM_RELEASE_INHIBIT` reports this dependency. |
| [tactical_page.lua](../Cockpit/Scripts/HUD/tactical_page.lua), `MRM_NO_TRACK`, `HUD_RADAR_TD` | Weapon name/count, NO TRACK, target designation, friendly indication, off-screen target locator and SHOOT. Radar mode labels are separate. |
| [Engagement_System.lua](../Cockpit/Scripts/Systems/Engagement_System.lua), `native_dlz`, `launch_zone.project` | Target range and closure; target-specific native minimum, maximum and turn-away range; nominal fallback; radar launch-zone geometry and SHOOT eligibility. |
| [HUD/engagement.lua](../Cockpit/Scripts/HUD/engagement.lua) | Vertical MIN/MAX/TURN scale, range pointer, entry countdown, MIN RNG, estimated ACT/TTG, missile sequence and support coast/lost warnings. |
| [NativeSidewinder.cpp](../EFM/source/NativeSidewinder.cpp), `record_payload_launch`, `publish_launch_events` | Real launch acknowledgements, missile IDs, target association and native flyout state; shared missile data/DLZ functions despite the file name. |
| [Engagement_System.lua](../Cockpit/Scripts/Systems/Engagement_System.lua), missile event loop | Up to eight missile slots; per-shot support state, emission/acquisition distinction and timer selection. This is not a single-missile-only implementation. |
| [radar_format.lua](../Cockpit/Scripts/PMFD_CENTER/radar_format.lua) | Radar launch-zone, timer and missile symbols. Flyout positions depend on `PLOT_VALID`, which the engagement producer clears outside its diagnostic-truth branch. |

These observations establish source behavior, not successful execution in the current installed DLL/Lua combination.

## Missing or incomplete presentation

The installed official Hornet guide was inspected directly, including the diagrams on pages 290 and 292 and supporting text on pages 293–297. It documents a visual-launch circle/legend, an ASE steering dot, range limits, aspect information, minimum-range breakaway, differentiated SHOOT and post-launch cues. Those are comparison references; the mod can retain its own HUD layout instead of duplicating the Hornet's circular range display.

| Priority | Gap | Evidence and recommended treatment |
|---|---|---|
| First | Explicit visual/MADDOG selection and status | No corresponding AMRAAM state was found in the weapon/HUD owners. Propose clearly distinct TARGET and VISUAL weapon states with deliberate pilot selection; exact names and controls are design choices. |
| First | Visual-launch reticle | Current MRM no-track presentation is NO TRACK. Add a launcher-aligned acquisition reference only after validating the stock missile's angular convention and launch direction. Do not reuse the aircraft radar ACM box or the AIM-9 seeker marker. |
| First | Targetless launch bookkeeping | Current records distinguish master mode 2/3 but not target-cued versus visual MRM launch. Preserve launch type per missile. A visual shot must not inherit a previous radar target, claim target-specific range/impact predictions, or produce a false support-lost warning. |
| Next | Lead/allowable-steering cue | No AMRAAM ASE/lead-steering solution and associated HUD cue found. Current SHOOT alignment is an angular eligibility gate, not a lead command. Add only a solution-backed cue; a target box indicates line of sight, not where to point for the best launch geometry. |
| Next | Aerodynamic maximum range | Native code writes `F22_DLZ_RAERO`, but the reviewed cockpit consumers do not use it. Review native output meaning and validity, then expose it distinctly from the existing maximum and turn-away limits. Do not simply relabel one range as another. |
| Next | Turn-away-zone emphasis | `F22_FC_TURN_WINDOW` is produced but no consumer was found. A distinct cue could use this existing state after confirming its semantics. It is not a guaranteed kill indication. |
| Next | Minimum-range breakaway | MIN RNG text already exists; a dedicated A/A breakaway symbol does not. This is a presentation enhancement, not missing minimum-range computation. |
| Next | Pilot-facing post-launch state | Current ACT/TTG and support warnings exist. Their semantics need review for visual launch and uncertain acquisition. `F22_FC_TIMER_ACTIVE` currently means confirmed self-guiding, while `TIMER_EMITTING` tracks emission separately. Avoid equating an estimated timer expiry, radar emission and verified seeker acquisition. |
| Later | Normal-operation flyout indication | Missile drawing code exists but ordinary operation does not publish its diagnostic truth positions. A pilot-facing estimated indication needs a defined source and uncertainty, rather than enabling omniscient world-position plotting. |
| Later | HOJ targeting and status | Requires a supported sensor-to-weapon handoff and evidence of what the native backend accepts. No fabricated range/closure from a bearing-only jammer. Review stock missile behavior before adding another private hook. |
| Optional | Target-size/RCS settings | The Hornet SMS reference distinguishes target size/fuzing and radar cross section. Their presence there does not establish supported native programming through our adapter. Do not add cosmetic selectors without effect. |
| Optional | Loft steering and advanced range metrics | No validated loft command or separate optimal-launch/DMC solution found. Keep these as research items, not labels derived from the existing three range values. |

## Suggested implementation order

1. Implement and verify the visual launch state end to end: pilot control, bay/arm checks, genuinely uncued native launch, immutable launch-type record and matching HUD reticle/status. Keep the existing target-cued path intact.
2. Correct post-launch ownership and annunciations for both launch types. Current `supported = alive and m.mode == 2 and not m.guiding` would otherwise treat a targetless visual shot as requiring aircraft support. Switching the selected weapon or target must not reclassify a missile already airborne.
3. Improve target-cued steering and range presentation using validated available outputs. Retain the current HUD styling; prioritize an intelligible lead cue and clearly differentiated limits over adding more text.
4. Investigate HOJ and any additional native programming through a focused compatibility test. Leave DCS in charge of the stock missile's seeker/flight model. Separate what the pilot can reasonably know from diagnostic access to simulator state.

This order is a recommendation. No new controls, private bindings, missile behavior or HUD elements were installed by this research task.

## MADDOG crash correction, 31 October 2026

The subsequent [15-degree boundary correction](MADDOG-BOUNDARY.md) replaces the
temporary enlarged reference circle with the stock B/C angular search cone and
provides passive in-game qualification missions.

The user's `dcs.log-20261031-095553.zip` records a launch-time access violation
on DCS 2.9.31.29434. The exception context has RAX=0 at DCS RVA `0xa85ca6`
(`movsd xmm0, [rax]`); RAX came from the fifth payload-launch argument.
The F22 return at RVA `0x5e7a7` follows the original payload slot-50 call.
The installed DLL's source identity matched the checkout before this correction.

`AmraamLaunch::prepare` had replaced the point with `nullptr` for VISUAL.
DCS copies all three floats even with target ID zero. VISUAL now supplies static,
zero-initialized coordinate storage and still clears the target ID. TARGET and
non-MRM launches retain their original target and point. No new hook is added.

The earlier recording port incorrectly accepted a null point. Its replacement
requires readable coordinates and copies all three floats, covering both stock
AIM-120B/C and a targetless caller. It fails on the old code and passes with the
correction; stale selections, unsupported stores, TARGET and IR pass-through
remain covered. Forty-two focused Lua checks pass. The DLL builds with the same
three existing warning locations and no new warnings. The MADDOG reference radius
increases from 0.17 to 0.50; five HUD states were rendered and the larger dashed
ring inspected for readout clearance. Targeted symbology and envelope are unchanged.

Crash context, regression output, build identity and previews are retained in
`F22-Build/maddog-crash-20261031`. The null-read failure is reproduced at the native
boundary; a successful DCS launch and subsequent seeker behavior still need flight
confirmation.

## Verification needed before calling MADDOG complete

- Armed visual launch with no designated track, including radar standby/off where the native host supports it; unchanged power, ground and bay interlocks.
- Switching from a tracked target to visual does not pass the previous target to the missile. Eagle Dynamics has previously fixed exactly this class of [visual-launch stale-target bug](https://www.digitalcombatsimulator.com/en/news/changelog/openbeta/?PAGEN_2=3).
- The stock missile performs its own acquisition; the mod does not inject a convenient enemy ID to simulate an uncued shot. Include more than one potential contact and an empty acquisition region in the simulator fixture.
- No invented target-specific DLZ/TTG for a shot that had no target solution; no false support-loss warning; no premature claim of confirmed acquisition.
- Consecutive target-cued and visual launches retain separate identities and states. Mission reset, weapon selection and target changes do not mutate earlier launch records.
- HUD and weapon page agree on selected mode. Reticle direction and angular size are verified in DCS, including the F-22's internal launch geometry.

## Source notes

- Real capability sources: [NAVAIR AMRAAM](https://www.navair.navy.mil/product/AMRAAM), [Raytheon AMRAAM](https://www.rtx.com/raytheon/what-we-do/air/amraam-missile). These do not disclose the F-22 cockpit implementation.
- Primary simulator sources: Eagle Dynamics' Hornet and F-15C guides linked above; BMS's own acquisition article and 4.38 manual describe BMS behavior and assumptions, not verified DCS or F-22 implementation.
- Local Hornet manual inspected: `D:\DCS\Mods\aircraft\FA-18C\Doc\DCS FA-18C Early Access Guide EN.pdf`, pages 289–297. Online editions have different pagination. Web PDF fetch returned HTTP 403, so the installed official copy supplied the full text and diagrams.
- Source searches covered weapon, engagement, combat, radar, HUD and PMFD Lua plus native launch/DLZ/state owners. Absence findings are scoped to this review. No flight test, private-ABI qualification or weapons simulation was run.

## Custom AMRAAM release fix, 31 October 2026

B/C/C7/C8/D3 now share the reviewed visual launch path. Custom store identity,
live type and station replace the stock numeric-type whitelist; stale selection
acknowledgements cannot authorize replacement stores. See [boundary notes](MADDOG-BOUNDARY.md)
for the D3 aiming-reference distinction and current verification limits.
