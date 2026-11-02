# F-35 cockpit research applied to the F-22 mod

Follow-up: [2 November HOTAS/control research](F35-HOTAS-DEEP-RESEARCH-2026-11-02.md) adds the Air Force switch inventory, supplier evidence, cockpit-design paper, directional demonstrations and unresolved mappings.

Reviewed 1 November 2026. Comparison baseline: primary checkout `main`, HEAD
`3b5ce3b`, including existing working changes. This supplements the
[first demonstrator review](F35-DEMONSTRATOR-88vCjQ8fCb0-2026-11-01.md).

Twelve usable references were reviewed below: four transcript sources, one
engineering paper, and seven pilot/manufacturer/program references. Some
transcripts were reviewed only in the relevant cockpit sections, as identified.
Sources overlap in speakers and demonstrations; twelve references do not mean
twelve independent confirmations. These are public F-35 analogues, not recovered
F-22 operating instructions. Full copyrighted transcripts are not reproduced.

## Source register

### F35-01 — Carlton “Puff” Wilson cockpit demonstration

[The Most Advanced 5th Gen Cockpit?](https://www.youtube.com/watch?v=88vCjQ8fCb0).
Complete English caption track reviewed previously, 0:00–21:48. Public
demonstrator limitations are stated at 1:43. See the linked earlier note for
the detailed record; the most useful controls observation is at
[13:35](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=815s): display selection
determines where a shared zoom switch acts. This does not establish an exact
F-22 switch layout or radar performance.

### F35-02 — Lockheed cockpit demonstrator, Engadget visit

[Lockheed Martin F-35 Lightning II Stealth Fighter Cockpit Demonstrator Hands-On](https://www.youtube.com/watch?v=1oyCzT6sB_4).
Complete exported English auto-caption track reviewed. Reporter Zach visits
Lockheed's demonstration center; the presenter is introduced as Gary. Treat
the cockpit as an early public demonstration, not a current operational build.

| Time | Relevant observation |
| --- | --- |
| [0:13–1:17](https://www.youtube.com/watch?v=1oyCzT6sB_4&t=13s) | Common portal menus, format promotion and repositioning; stores can sit beside the tactical picture. |
| [1:43–2:24](https://www.youtube.com/watch?v=1oyCzT6sB_4&t=103s) | Air/surface information shares a tactical view; cursor inspection, designation and weapon selection are distinct. |
| [2:54](https://www.youtube.com/watch?v=1oyCzT6sB_4&t=174s) | Zoom exposes target detail. |
| [4:31](https://www.youtube.com/watch?v=1oyCzT6sB_4&t=271s) | Selecting an A/G task retains air situational information. |
| [7:06](https://www.youtube.com/watch?v=1oyCzT6sB_4&t=426s) | Weapon-zone indication precedes release and bay/ejection animation. |

The demonstration's numeric ranges, target symbols and animation delays are
not calibration data. SAR and helmet segments were encountered but are excluded
from the proposed work.

### F35-03 — Ryan “Cujo” Blake cockpit deep dive

[Inside the Lockheed Martin F-35 Cockpit (Deep Dive)](https://militaeraktuell.podigee.io/23-inside-the-f-35-cockpit),
2 July 2026. Published transcript; relevant cockpit passages through about
24 minutes reviewed, not the entire later interview. Auto-transcribed terms
need care.

| Time in published transcript | Relevant observation |
| --- | --- |
| 7:29–10:34 | Tactical display integrates several sources; it is not simply a radar scope. |
| 10:41–11:24 | Select the window before operating its cursor with HOTAS. |
| 16:25–17:08 | Display selection, cursor placement, target management and weapon management are separate steps. |
| 17:44–18:19 | Classification draws on programmed criteria and sensor evidence. |
| 20:25 onward | Surface interest/target selection and coordinate transfer are explained separately. |
| 22:51–23:07 | Range, zone, launch indication and impact timing are distinct cues. |

The presenter demonstrates switch directions, but these are not an F-22 HOTAS
mapping specification. No source here establishes that unanswered IFF means
hostile.

### F35-04 — Jason “Stunt” Craig demonstrator and test-pilot interviews

[Inside the F-35 Lightning jet assembly line: Weapons and Warfare](https://san.com/cc/inside-the-f-35-lightning-jet-assembly-line-weapons-and-warfare/),
31 July 2024. Reviewed the published transcript's mission-system and cockpit
passages, especially the speaker-labelled sections for Scott “Shark” McLaren,
Tony “Brick” Wilson and Jason “Stunt” Craig. The page does not supply timestamps.

Craig describes movable/resizable portals and stepping to another air target
using target management. McLaren explains automatic presentation of combined
sensor information. Wilson discusses cooperative sharing at a broad level.
The reporter explicitly qualifies the demonstrator as an incomplete depiction
of the operational aircraft. Door/missile animation is not separation-test
evidence, and cooperative-data remarks are not a protocol specification.

### F35-05 — Mission-system engineering paper

Greg Lemons, Karen Carrington, Thomas Frey and John Ledyard,
[F-35 Mission Systems Design, Development, and Verification](https://www.lockheedmartin.com/content/dam/lockheed-martin/eo/documents/webt/F-35_Mission_Systems_Design_Development_and_Verification.pdf),
AIAA 2018-3519, DOI `10.2514/6.2018-3519`. Marked approved for public release
5/1/18, JSF18-502. Relevant text reviewed across sensor, fusion, cockpit and
verification sections; Figures 7, 15 and 18 visually inspected on pages 6, 12
and 14. Describes the development-era baseline, not every later software block.

- Pages 1, 11–12: onboard/offboard association, state and identity estimates,
  confidence, track-information needs and sensor tasking form a feedback loop.
- Pages 5–7: the radar supports interleaved functions; EW contributes reports
  to fusion. Low probability of intercept is not a claim of impossibility.
- Page 10: navigation data supports sensor motion compensation.
- Page 14: portal-based displays accept touch and HOTAS input; verification
  uses representative mission scenarios.

This is the strongest architecture reference in this collection. It does not
supply an APG-77 implementation, production detection curves, exact HOTAS
detents, a DCS interface, or transferable F-22 scheduler constants.

### F35-06 — Manufacturer fusion overview

[Outsight In: F-35 Sensor Fusion in Focus](https://www.f35.com/f35/news-and-features/f35-sensor-fusion-in-focus.html),
Lockheed Martin, 14 March 2024. Article reviewed. Supports automatic combination
of sensor information and sharing with allied aircraft. Useful corroboration
for an integrated picture; not evidence for unlimited detection, perfect
identification, update rates or particular DCS capabilities.

### F35-07 — Scott McLaren's firsthand fusion account

[Scott “Shark” McLaren on F-35 Sensor Fusion](https://defense.info/interview-of-the-week/scott-shark-mclaren-on-f-35-sensor-fusion/),
3 December 2018. Reviewed the quoted pilot account and surrounding interview
context. McLaren contrasts manually assembling information across F-16 displays
and radio calls with the F-35's automatic picture. Use this to evaluate pilot
workload and unnecessary page switching. Illustrative engagement times are
not sensor timing requirements; editorial extrapolations are not pilot testimony.

### F35-08 — Art Tomassetti's operational cockpit account

[The Making of a Joint Strike Fighter Pilot](https://www.smithsonianmag.com/air-space-magazine/the-making-of-a-joint-strike-fighter-pilot-7943229/),
November 2013. Reviewed relevant cockpit/training passages by the F-35B pilot.
Describes configurable displays and HOTAS access to sensor/weapon selection,
communications and autopilot. Supports coherent access through controls and
displays. Early F-35B training, STOVL control laws and helmet details do not
define our F-22 implementation.

### F35-09 — Joint Program Office cockpit overview

[Cockpit Tour](https://www.jsf.mil/cockpit), undated public program page,
reviewed 1 November 2026. Confirms the large touchscreen and speech-recognition
concept at overview level. It provides no complete interaction table. A
touchscreen or speech-recognition addition to our F-22 is not justified by this
page alone.

### F35-10 — Radar/CNI manufacturer's overview

[F-35 Lightning II](https://www.northropgrumman.com/what-we-do/aircraft/f35-lightning),
Northrop Grumman, current page reviewed 1 November 2026. Reviewed radar and
integrated-avionics sections. Lists multifunction APG-81 radar and distinct CNI
functions including IFF, Link 16 and MADL. This establishes neither transport
interchangeability nor that our mod can exchange every displayed datum. Do not
import F-35 equipment into the F-22 merely because it appears here.

### F35-11 — Billie Flynn interview

[F-35: Capabilities, Missions, Kinematics… Interview With Billie Flynn](https://theaviationist.com/2022/04/07/f-35-interview-with-billie-flynn/),
7 April 2022. Reviewed the firsthand datalink/situational-awareness discussion.
Flynn distinguishes Link 16 from directional fifth-generation sharing. His
broad capability claims are contextual pilot statements, not wire formats,
cryptographic descriptions or guarantees of undetectability. Historical fleet
and interoperability statements must not be treated as current without checking.

### F35-12 — Early APG-81 integration announcement

[Northrop Grumman Begins Range-Testing Advanced Radar for F-35 Joint Strike Fighter](https://investor.northropgrumman.com/news-releases/news-release-details/northrop-grumman-begins-range-testing-advanced-radar-f-35-joint),
27 May 2004. Release reviewed. Describes electronic beam steering and
near-simultaneous radar functions during development. Supports the general
interleaving concept, not unlimited parallel operation or a modern operational
mode/performance table. Prefer F35-05 for the later engineering account.

## Retrieval limits and excluded material

These videos were found and opened, but the browser transcript exporter returned
no available caption track. Their unseen content was not counted as reviewed:

- [Lockheed: INTO THE COCKPIT](https://www.youtube.com/watch?v=YBR4E-bRcck).
- [The Flying Show, season 5 episode 12](https://www.youtube.com/watch?v=vGU3noa1PEU).
- [Lockheed: Inside the F-35 Cockpit Simulator](https://www.youtube.com/watch?v=LStxTANhVVM).
- [Billie Flynn: Test Pilot Tuesday 14, touchscreen](https://www.youtube.com/watch?v=KT0ICToNyWc).
- [F-35 From the Cockpit: 4th Gen vs 5th Gen](https://www.youtube.com/watch?v=tuz0ob4aGP8).

The last two were located through [Flynn's own video catalogue](https://billieflynn.com/videos/).
That catalogue's headings are discovery leads, not substitutes for testimony.
Linked Luke/388th Fighter Wing articles could not be fetched; the referring
manufacturer article remains the reviewed source. Commercial simulator-replica
videos, game manuals and anonymous control diagrams were not accepted as
aircraft authority. No restricted material was sought. This is a substantial
bounded sweep, not an assertion that every public F-35 recording was found.

## Application to our existing implementation

The following are **mod design decisions and code observations**, informed by
the references above. They are not further descriptions of the real F-35.
Existing behavior needs preservation as well as improvement. File names below
are relative to `Cockpit/Scripts/Systems/` unless specified otherwise.

| Priority / existing package | Finding and intended application | Existing owner and completion criterion |
| --- | --- | --- |
| 1 — P-NAV-008 / P-RAD-002 | Make focused-display zoom semantics explicit. Current `expand` is admitted only with radar focus; NAV uses SCS depress to request one range-in step. F35-01/03 motivate consistency, not a new F-35 switch layout. | `Sensor_Control.lua`, `Combat_Logic.lua`, `Combat_System.lua`; extend this route only. Retain the selected target and display placement; a held control must not replay against a newly focused format. Unsupported pages must not operate an unseen radar. |
| 1 — P-RAD-002 | Keep visual expansion distinct from range selection. `Radar_Computer.lua` cycles EXP through 1/2/4/8/16/32; range-up/down modify `range_index`. Its reset also resets cursor/elevation, so it is not automatically a safe “normal view” command. | Existing radar and `AG_Radar_System.lua` view owners. Any zoom-in/out/normal change needs explicit anchoring and inverse cursor projection. Magnification alone must not fabricate detections, finer accuracy or new radar reach. Keep dedicated range controls separate. |
| 1 — P-WPN-001 / P-WPN-002 | Present target assignment, reach estimate, launch eligibility, consent, bay clearance and confirmed departure distinctly. Existing release logic must be inspected before alleging a missing gate. F35-01/02/03 support the pilot-workflow distinction. | `AG_Stores.lua` and the current weapon/release owner, with `Store_Target_Display.lua` as a consumer. A blocked release should explain its current blocker; departure and inventory advancement require host evidence. No HUD/page-owned release timer. |
| 2 — P-WPN-004 / D-P-WPN-001 | Use the existing fused picture and preserve source/identity age. `Tactical_Track_Join.lua` already combines associated reports and retains sensor observations; do not build another fusion engine because the video calls its view a TSD. | `Tactical_Situation.lua`, association/join and identity modules. One correlated entity should remain one display track through sensor changes; freshness of geometry must not refresh stale identification. Unknown stays unknown without evidence. |
| 2 — P-RAD-008 / P-RAD-004 | Preserve resource ownership when adding sensor requests. `Radar_Sensor_Tasking.lua` already describes itself as mod RF-cue policy, with estimated dwell/hold values. The engineering reference does not validate those constants. | Existing tasking/native radar owner. Manual input and cue requests must arbitrate in that owner; show measured/estimated/unavailable capability accurately. A/A and A/G symbols together do not prove concurrent active radar work. |
| 2 — P-NAV-002 / P-NAV-008 | Keep format selection, SOI, target selection and weapon selection as separate state. Current `Combat_Logic.lua:set_mode` deliberately preserves the pilot's display arrangement. Preserve this useful behavior. | Existing common-format, combat and bezel routes. Moving a format must preserve its data; an MFD redraw must not create a target, repeat a button press or change master mode. |
| 3 — P-WPN-004 | Cooperative assignments, acknowledgements and impact times require actual received fields and source times. A shared contact is not proof that a wingman accepted an attack. | Existing datalink admission and tactical-picture chain. Add fields only when transport and receiver support are established end to end; no parallel convenience packet or invented wingman timer. |
| 3 — P-WPN-001 | Do not equate a station/rack program with per-bomb multi-target allocation. The demonstrations motivate a clearer assignment workflow, not automatic support for every depicted attack. | `AG_Stores.lua` target/consent/program owner. Document the actual allocation granularity; changing the active target must not silently rewrite an already consented station or replay a completed release. |

### Focused acceptance scenarios for the next implementation

These specify observable outcomes, not tests run in this research pass:

1. Put RADAR and NAV on different displays. Change SOI and operate the existing
   scale controls. Observe which format changes; verify the other format and
   target identity remain intact. Repeat after relocating RADAR. Include a
   focus change while a control is held and a passive systems-page selection.
2. Expand around a contact, slew, restore normal view, then designate it.
   Compare the displayed cursor location with the designation actually accepted
   by the owner. Repeat for an A/G cursor point without assuming a radar track.
3. Select a ground target, inspect its programmed coordinates and store
   assignment, then attempt release under a known blocker and after clearing it.
   Observe the reason, bay state, actual weapon departure and station count.
   A cosmetic transition from CONSENT to RELEASE is not acceptance.
4. Observe one entity through radar and a genuine supported offboard source.
   Withdraw each source separately, then restore it. Observe track continuity,
   source qualification and identity age without duplicate symbols or a silent
   promotion from offboard awareness to weapon authority.

Use the current audit's staged host qualification and evidence ownership.
These four scenarios do not replace its fault/lifecycle coverage or require a
second automated test service. Existing test success is not real-aircraft
authentication, and source-only inspection is not an in-DCS result.

## Status of this research change

Source register, timestamped findings, code comparison and implementation
criteria are complete for this sweep. This change updates research and links
it from the implementation plan; it does **not** implement the proposed runtime
changes, alter bindings, install a new build, or claim flight-test success.
The associated packages retain their existing completion status. Helmet and
night-vision features remain excluded. SAR remains retired at the user's request;
neither a source illustration nor a demonstrator capture sequence reinstates it.
