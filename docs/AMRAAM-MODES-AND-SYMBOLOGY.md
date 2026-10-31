# AIM-120 modes and symbology review

Researched 31 October 2026. Source checkout baseline: `776e5146aba4076411d6dc74fc1ff5256e33fae8`, with concurrent local changes. This is a source review and public-documentation comparison, not an in-game test or an implementation change.

## Finding

The mod has a target-cued AIM-120 workflow, launch-zone presentation and post-launch bookkeeping. It does not have an explicit visual/MADDOG launch workflow. Its normal MRM release path requires a radar weapon target and guidance backend, so adding a HUD label alone would not enable the mode.

Public sources establish broad AMRAAM capabilities and useful simulator cockpit analogues. They do not establish the F-22's exact mode names, selector behavior, reticle dimensions, seeker schedules or annunciations. Proposed F-22 UI below is a mod design recommendation, not an authenticated Raptor cockpit reproduction.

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
