# F-35 HOTAS and cockpit workflow: deeper evidence review

Reviewed 2 November 2026. Supplements [the broader source review](F35-COCKPIT-WORKFLOWS-2026-11-01.md).
Purpose: identify physical controls, supported actions and missing context before
adopting an F-35 analogue in the F-22 mod. No runtime changes accompany this record.

## 1. Stronger evidence for the physical switch inventory

**A — Air Force Test Center, FA2823-19-Q-0050, amended 6 August 2019.**
[SAM notice](https://sam.gov/opp/4de4d8db8505442ecca413f0ff3bdb63/view);
[republished government notice text](https://govtribe.com/opportunity/federal-contract-opportunity/f-35-hotas-throttle-and-side-stick-fa282319q0050);
[amended attachment text](https://govtribe.com/file/government-file/fa282319q0050-combo-f-35-hotas-a1-redacted-dot-pdf).
SAM exposed no readable body; this inventory uses mirrored government text.
The ground-test purchase requires matching operational switches. It supplies
dated hardware evidence, not a full pilot manual.

| Stick ID | Function identified by procurement |
| --- | --- |
| S1 | Weapon-release button |
| S2 | TMS: target designation |
| S3 | Trim |
| S4 | DMS: display management |
| S5 | Active markpoint |
| S6 | Expand/zoom field of view |
| S7 | Gun/laser trigger |
| S8 | CMS: countermeasures |
| S9 | Autopilot-disconnect paddle |
| S10 | NWS/BLOB pinkie |

| Throttle ID | Function identified by procurement |
| --- | --- |
| T1 | Cage/uncage |
| T2 | Weapon master-mode selection |
| T3 | Cursor slew |
| T4 | Virtual speedbrake |
| T5 | Countermeasures |
| T6 | Afterburner detent |
| T7 | Communications/VR |
| T8 | FLC format-layer control, R2D2 |
| T9 | APC |
| T10 | Polarity |
| T11 | Master lighting |

Unresolved abbreviations are retained without inventing their expansion or
detent behavior. An inventory entry does not establish every directional action.

**B — Actual grip supplier, Essex Industries.**
[Sidestick, 9021490300-7](https://essexindustries.com/products/f-35-joint-strike-fighter-sidestick-grip/)
and [throttle, 9021490400-1](https://essexindustries.com/products/f-35-joint-strike-fighter-throttle-grip/).
The manufacturer independently confirms display management, trim, weapon
selection/release, steering and autopilot override on the stick, and cursor,
menu, speedbrake, countermeasure, communications and weapon functions on the
throttle. Supplier part-number suffixes differ from the 2019 purchase; do not
assume an identical revision from the shared platform name.

## 2. Cockpit design evidence beyond demonstration videos

**C — Michael Skaff, Lockheed Martin, *F-35 Lightning II Cockpit Vision*.**
SAE 2010-01-2330, 19 October 2010,
[publisher record](https://saemobilus.sae.org/articles/f-35-lightning-ii-cockpit-vision-2010-01-2330),
[author paper, public-release reprint and extracted text](https://device.report/m/e3ad1081c9942ce72165fe9f206eb56634fd4e5b8f6ddabb9e97908ef271af47).
Publication identity checked against the publisher. The reprint states public
release JSF10-122, 23 February 2010. Relevant cockpit/control/display-loop text
reviewed, including its qualifications; this describes a development baseline.

The paper describes ten stick switches and twelve throttle switches, active
inceptors, time-critical HOTAS access, and alternative cursor/touch/voice input.
It treats cockpit interaction as both tactical and aircraft-system work.
Its design principle is that software presents and prioritizes information while
the pilot controls display changes. The pilot can inspect underlying data when
fusion is inadequate. System faults lead to prioritized messages and checklists.

The twelve-throttle-switch statement and A's eleven named throttle entries are
not reconciled by these sources. Do not manufacture a missing T12 assignment.
The paper's design principles do not prove a current per-format switch table,
universal voice access, or every modern software block's behavior.

**D — BAE Systems, active-inceptor supplier.**
[2013 cockpit demonstration / supplied systems](https://www.baesystems.com/en-us/article/take-it-for-a-spin)
and [2020 active-inceptor explanation](https://www.baesystems.com/en/story/stick-to-surface-control).
These explain tactile feedback through the stick/throttle and distinguish
input hardware from vehicle-management computation. Variable feel can cue the
pilot; this is not a published F-35 force-gradient schedule. A consumer spring
stick cannot reproduce active feel merely by applying an input curve.

## 3. Actions actually described by pilots

**E — Ryan “Cujo” Blake, public Lockheed demonstrator.**
[Published timestamped transcript, 2 July 2026](https://militaeraktuell.podigee.io/23-inside-the-f-35-cockpit).
Relevant passages re-read directly; public demonstration, not an operational
checklist. Directions below belong to the shown interaction.

| Time | Action and feedback |
| --- | --- |
| 10:41–11:32 | Select a window, then slew its cursor to inspect a contact. |
| 13:42–13:55 | Forward weapon-mode switch action selects A/A. |
| 16:25–17:08 | Select tactical window; cursor to air contact; TMS forward; weapon management forward. |
| 20:05–20:14 | Weapon selection left enters A/S and selects a bomb. |
| 20:25–20:50 | Cursor to ground entity; first forward selection expresses interest; second assigns the target coordinates to the bomb. |
| 22:51–23:07 | Distinct range/zone indications, then launch and timing feedback. |

The two-press surface example does not prove every format requires two presses,
nor a complete NAV/A/A/A/S detent table. The transcript sometimes misnames
controls; names are stronger when corroborated by A/B. Selection is not itself
a valid classification or release authorization.

**F — Carlton “Puff” Wilson, public cockpit demonstrator.**
[Video](https://www.youtube.com/watch?v=88vCjQ8fCb0);
[earlier complete-caption review](F35-DEMONSTRATOR-88vCjQ8fCb0-2026-11-01.md).
Control passages re-read from the exported captions.

| Time | Action and feedback |
| --- | --- |
| [7:00–7:27](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=420s) | Cursor near a contact cluster, then zoom to separate symbols. |
| [7:53–8:19](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=473s) | Rightward target-switch action steps air targets; release can advance the sequence. |
| [13:35–13:50](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=815s) | Display management changes the green-framed destination of the same zoom control. |
| [15:27–16:06](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=927s) | Tactical-picture zoom and target selection, then move focus to TFLIR and zoom imagery. |
| [16:48–17:35](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=1008s) | Program two targets, one release action; leftward action later steps surface targets for assessment. |

This supports context-dependent actions, not a universal left/right target rule.
Display enlargement does not demonstrate increased radar measurement resolution.
Exact zoom directions, step factors and return-to-normal gesture remain unknown.

## 4. Historical corroboration and source traps

**G — Robert Rubino's attributed program account**, in Robert K. Ackerman,
[AFCEA SIGNAL, 1 October 2006](https://www.afcea.org/signal-media/strike-fighter-partners-pilot).
Reviewed the cockpit-interaction passages. They describe throttle-cursor
inspection of sensor contributors/confidence, zoom around contacts, TMS
designation, cooperative assignments, and top-bar system information with
detail access. This is historical program testimony embedded in reporting.
The article also contains broad performance claims and outdated forecasts;
those are not calibration evidence. Mission preparation and programmed fence
actions are described, but this does not supply the complete fence checklist
or justify automatically arming our aircraft.

**H — A caution from a newer government purchase.**
[FA930226Q0080_V2 Q&A, 27 August 2026, extracted government text](https://govtribe.com/file/government-file/qanda-hotas-v2r1-dot-pdf).
Reviewed questions and government answers, not just the page's AI summary.
The answers identify tabletop VATS use and remove cutoff-latch and STOVL
requirements. Aircraft-control descriptions embedded in vendor questions are
not automatically government-confirmed facts. This is why an “F-35 HOTAS”
procurement title alone cannot authenticate its delivered hardware or software.

**Commercial replicas/game manuals:** Wraith and IndiaFoxtEcho references were
encountered during discovery. Their S5 release-submode nomenclature conflicts
with A's markpoint label. They document their own products; no full operational
F-35 mapping is adopted from them. Physical switch-way counts also remain
unverified here. The official flight-operations PDF search result could not be
fetched; its snippet is not treated as a reviewed flight manual.

## 5. Workflow model to carry into mod design

The following is our engineering interpretation of A–G, not an additional
claim about undisclosed aircraft logic:

1. **Choose the interaction destination.** Keep display/format focus explicit.
   Indicate it before cursor or zoom input is routed. Moving focus must neither
   re-designate a contact nor change a station's programmed target.
2. **Inspect before committing.** Cursor proximity can reveal details while
   leaving the engagement target unchanged. Contributor, identity confidence
   and observation age should remain inspectable in the existing picture owner.
3. **Promote interest to a targeting task.** A target action should have visible
   feedback distinct from cursor hover. Coordinate capture, a moving-track
   association and weapon assignment need separate lifetimes in our implementation.
4. **Select the weapon task independently.** Master mode and the selected store
   determine applicable controls. Changing mode must not silently overwrite the
   pilot's display arrangement or imply that a highlighted entity is hostile.
5. **Give zoom a defined format contract.** A tactical plot scales geometry;
   sensor imagery changes its own viewing state. Neither is automatically a
   new radar acquisition mode. Preserve a stable world anchor and inverse cursor
   projection, with explicit limits and a safe normal-view action.
6. **Make commitment and outcome visible.** The release owner checks eligibility,
   handles consent and physical/native release, and publishes status. The
   display consumes that result. Target stepping after release must depend on
   the completed transaction, not a page animation or repeated held input.
7. **Keep system management available.** An alert can announce and prioritize a
   problem while preserving the pilot's selected view; detail/checklist access
   should be deliberate. Tactical and system controls need one routing policy.

Implementation belongs in the existing `Sensor_Control.lua` / `Combat_Logic.lua`
route, format owners, `AG_Stores.lua` and tactical-picture chain already mapped
in the earlier note. The inventory does not justify adding another HOTAS router,
fusion service or datalink packet. Existing F-22 bindings are not changed by
research into another aircraft.

## 6. What remains unknown

- Complete DMS direction/press/hold matrix for every format and layout.
- Complete TMS hook, unhook, step, priority and override actions by mode.
- S6 direction mapping, magnification levels, anchoring and reset behavior.
- All T2 weapon-mode detents, repetitions and interaction with store selection.
- S5 revision/context differences; S10 BLOB semantics; unexplained throttle acronyms.
- Trigger detent behavior by weapon/sensor, CMS program/consent gestures,
  cage/uncage conditions, FLC layers and communications/voice operation.
- Exact trim/autopilot reference changes and active-inceptor force laws.
- Changes across variants, software blocks and national configurations.

No accessible source reviewed here supplies the whole operational matrix.
The inventory is materially firmer than a simulator control diagram; precise
directions remain qualified by the demonstration and its current context.
Any F-22 adoption remains an explicitly selected analogue. Helmet/night vision
are outside the implementation scope, and SAR remains retired.
