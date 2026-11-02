# F-22 HOTAS: source review and aircraft comparison

Research date: 2 November 2026. This supplements the
[F-35 research](F35-HOTAS-DEEP-RESEARCH-2026-11-02.md) and audits the claims behind
our [current control map](HOTAS-CONTROL-CORRECTION-2026-11-02.md).
Research only: no runtime, saved binding or installation changes.

Subsequent implementation: [adopted task controls](HOTAS-TASK-IMPLEMENTATION-2026-11-02.md).
The current-mod table below records the pre-change research baseline; use
the linked implementation and pilot map for installed behavior.

## Finding

Public manufacturer material establishes that the F-22 grip manages displays,
stores, steering and refueling as well as flight. A historical firsthand
Lockheed demonstrator account establishes additional control locations in that
demonstrator. Neither supplies a production F-22 direction/press/hold table.
The present gun/Sidewinder/AMRAAM/NAV hat directions therefore remain mod
choices. They cannot be advertised as an authenticated F-22 layout.

The comparison aircraft do not have interchangeable controls. A common HOTAS
design philosophy does not establish identical switch names or actions. No
reviewed source establishes a universal military table for the user's hats.

## Evidence rules

- **Aircraft hardware:** a manufacturer describes its aircraft component.
  This supports the stated functions, not missing software assignments.
- **Historical demonstrator:** firsthand actions, restricted to the described
  demonstrator and date; not automatically production behavior.
- **Government simulator requirement:** primary requirement text, even when
  mirrored; not automatically the aircraft's operational manual.
- **Simulation manual:** authoritative for that developer's simulation.
  Useful comparison, with aircraft authentication kept separate.
- **Forum lead:** identify the underlying source before adopting a technical
  claim. Reposts and crossposts do not create independent corroboration.

Search results alone, page titles and AI summaries are not reviewed manuals.
Only openly accessible material was used. Missing evidence is recorded as
unknown; it is not automatically evidence of classification or nonexistence.

## F-22 sources and their limits

### F22-01 — Essex aircraft stick grip

[Manufacturer product page](https://essexindustries.com/products/f-22-raptor-stick-grip/),
P/N **1495HC13122-107**. Relevant product text reviewed directly.

Essex identifies flight control, nosewheel steering, aerial refueling, display
management and stores management functions using single/multifunction switch
assemblies. This supports those roles on the grip. It does not name every
switch, assign directions, or identify short/long timing. Its MIL-STD-810
environmental statement is not a standard HOTAS assignment table.

### F22-02 — Essex aircraft throttle grip

[Manufacturer product page](https://essexindustries.com/products/f-22-raptor-throttle-grip/),
P/N **1495HC13123-105 & 109**. Product description reviewed.

Confirms the platform-specific throttle hardware and interface role. No
switch-to-action matrix is published in the reviewed text. Similar-looking
hardware in another fighter does not supply the missing F-22 software mapping.

### F22-03 — Stephen Coonts in Lockheed's cockpit concept demonstrator

[AOPA, *The Last Manned Fighter*, 5 August 1997](https://www.aopa.org/news-and-media/all-news/1997/august/pilot/the-last-manned-fighter).
Relevant article passages reviewed directly; firsthand simulator account.

| Reported observation | What it supports |
| --- | --- |
| Cursor control on the right throttle, operated with the forefinger | Cursor location in this demonstrator |
| Throttle button used to designate air contacts | A designation action on the throttle in this scenario |
| Stick/throttle inputs select formats, targets and weapons | Functional HOTAS access |
| Red stick button launches AMRAAM | Missile release from a stick button in this scenario |
| Computer advances to the next target after firing | Demonstrated sequencing, without its complete rules |

The article explicitly describes a non-motion concept demonstrator. It also
describes a stick button toggling simulated stealth, demonstrating why its
controls cannot all be transferred into the aircraft. Do not derive a
production weapon-selector direction, trigger-detent rule, radar range,
release delay or performance calibration from this account. The use of a
stick launch button is consistent with retaining a separate missile-release
input in our mod, but does not prove the production button assignment.

### F22-04 — USAF throttle placement and human factors

[Maj Bruce “FM” Edwards, *Old Habits Die Hard*, Flying Safety, June 2002, printed pp.14–15](https://www.safety.af.mil/Portals/71/documents/Magazines/FSM/fsmjun02.pdf?ver=2017-03-28-101049-403).
Relevant indexed full-text passages reviewed. Direct PDF retrieval and visual
inspection returned HTTP 403; no independent visual verification claimed.

The author explicitly includes the F-22 among twin-engine types with the
microphone and speedbrake controls on the right throttle. The article concerns
single-engine handling and habit interference, not weapon selection.
The extracted illustration credit identifies an **A-10/OA-10A flight manual**.
Its chaff/flare and missile-control callouts must not become F-22 assignments.
Treat the prose as a dated USAF statement, not a complete current grip diagram.

### F22-05 — Bugeye simulated stick

[Manufacturer product page](https://www.bugeyetech.com/product/f-22-stick-grip/),
P/N **20B120108-1001**, FC2000 fidelity. Product text reviewed directly.

Bugeye claims flight-grip shape and switch form/function replication, with a
37-pin interface and a reconfigurable joint. The page supplies no operational
function table. It establishes a credible hardware lead, not the directions
of weapon selection. Do not equate this part number with F22-06.

### F22-06 — Air Force VACS purchase

[FA282326Q0017 notice](https://govtribe.com/opportunity/federal-contract-opportunity/hands-on-throttle-and-stick-hotas-assembly-hardware-for-f-22-virtual-combat-simulator-vacs-fa282326q0017);
[9 February 2026 Statement of Need, government text mirrored by GovTribe](https://govtribe.com/file/government-file/son-dot-pdf-26).
The actual extracted memorandum was read, separately from the site's AI summary.

The 36 EWS describes representative on-screen F-22 controls in VACS and seeks
physical hardware for precision and simultaneous inputs: desktop stick
**20B120889-1001**, desktop throttle **20B120890-1001**. This supports the
existence of a training/test interface and specific hardware identifiers.
It does not disclose the switch inventory or software action matrix.
The redacted justification's readable extraction does not independently
establish the site's summarized technical detail.

### Other F-22 leads

[ZedaSoft F-22 product page](https://www.zedasoft.com/product/f-22-raptor/)
was discovered as a simulator-interface lead; repeated page retrieval failed
with HTTP 502. Search snippets are not promoted to reviewed specifications.

[Rob Polumbo's tribute to Dillon McFarland](https://www.f-16.net/inmemoriam_tribute124.html)
describes 1994–1998 F-22/JSF cockpit-development participation and changes to
missile-selection switchology during simulator work. This is attributed
recollection, not an engineering assignment table. It provides a useful
historical lead; it proves neither exact directions nor contemporary
operational AIM-9X availability. No control assignment is adopted from it.

## Comparison: documented actions in other aircraft

These are bounded examples, not full cockpit manuals. The F-16, Hornet and
A-10 sources below are developer manuals for their simulations. Their
differences are sufficient reason to reject an invented universal layout.

| Aircraft / source | Weapon selection and release | Display, targeting and zoom implications |
| --- | --- | --- |
| **F-16C**, ED manual pp.81–85 / HOTAS tables | Three-position dogfight/center/missile-override throttle control; separate missile-step button. In applicable A/A modes, short press advances a station within a family, long press changes missile family. Weapon-release button launches missiles; gun uses trigger. | Separate DMS, TMS and expand/FOV input. TMS depends on selected sensor and master mode. A BVR targeting input must not always invoke ACM. |
| **F/A-18C**, installed ED manual pp.71–73 | Weapon switch: forward AIM-7, center push AIM-9, aft gun, right AIM-120. The trigger fires A/A missiles and gun; separate release button employs A/G weapons. | SCS assigns TDC priority and then performs context-specific sensor actions. It is not simply another name for the Viper DMS. |
| **A-10C**, ED manual pp.86–93, 101, 399 | This review does not derive an F-22 weapon selector from A-10 stores/profile controls. | Coolie controls SOI; down-short swaps display contents while preserving SOI. Its DMS means **Data Management**, with sensor-dependent actions, unlike the F-16's Display Management label. |
| **F-35**, 2019 AFTC hardware requirement and public pilot demos | Requirement identifies a throttle weapon-master-mode control and separate stick weapon-release and gun/laser-trigger controls. The reviewed public demo shows forward selecting A/A and left selecting A/S in that interaction. | Requirement separately identifies DMS, TMS, cursor and expand/zoom. Pilot demos show focus-dependent zoom; the complete direction/hold matrix remains unverified. |

Sources:

- [ED F-16C guide](https://www.digitalcombatsimulator.com/upload/iblock/702/g3681i5nju34fotig6rjizhah94890qo/DCS%20F-16C%20Early%20Access%20Guide%20EN.pdf).
  Relevant indexed manual text read; direct download failed. Missile-step
  threshold is 0.5 s in this source; RWS/TWS change requires 1 s. Those are
  different gestures, not one generic long-press value for every action.
- [ED F/A-18C guide](https://www.digitalcombatsimulator.com/upload/iblock/8d7/2s3e89jqknz7xmti8hrhe1bjt2uw1s3e/DCS%20FA-18C%20Early%20Access%20Guide%20EN.pdf).
  Also checked against installed `D:/DCS/Mods/aircraft/FA-18C/Doc/DCS FA-18C Early Access Guide EN.pdf`.
  Page numbers vary by edition: the installed version has controls at 71–73.
  The indexed weapon discussion was previously at p.172. When L&S is retained,
  the manual says weapon selection should not reconfigure radar operation.
- [ED A-10C manual](https://www.digitalcombatsimulator.com/upload/iblock/7aa/DCS%20A-10C%20Flight%20Manual%20EN.pdf).
  Relevant indexed control/SOI passages read. Separating display content,
  interaction focus and designation matters even when a particular hat action
  changes two of them in one context.
- [F-35 2019 AFTC notice and mirrored government text](https://govtribe.com/opportunity/federal-contract-opportunity/f-35-hotas-throttle-and-side-stick-fa282319q0050),
  [amended requirement](https://govtribe.com/file/government-file/fa282319q0050-combo-f-35-hotas-a1-redacted-dot-pdf),
  [Ryan Blake public-demo transcript, 13:42–13:55 and 20:05–20:14](https://militaeraktuell.podigee.io/23-inside-the-f-35-cockpit),
  [Carlton Wilson demo, 13:35 onward](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=815s).
  Detailed extraction and revision limits remain in the existing F-35 note.

The **F-15E** was also pursued through its developer manual and specialist
forum. The official manual download returned HTTP 403, including a direct
download attempt. No F-15E direction table is claimed as verified in this pass.

## Niche forum review and disposition

Forum content was used to find leads and identify confusion; the technical
assignments above rest on primary sources. These rows report what the posts
say, not independent aircraft validation.

| Thread reviewed | Result |
| --- | --- |
| [F-16.net: F-22 speedbrakes](https://www.f-16.net/forum/viewtopic.php?t=57228), first page | A reply explicitly sets the F-22 aside before explaining general fighter practice. Not F-22 operating evidence. The USAF article supplies a better, qualified placement source. |
| [r/flightsim: F-22 radar cursor](https://www.reddit.com/r/flightsim/comments/1f3jxol/) | Commenter infers a control from appearance and other US aircraft. The AOPA account independently supports a right-throttle cursor in a historical demonstrator, not this precise modern photographed switch. |
| [r/FighterJets crosspost](https://www.reddit.com/r/FighterJets/comments/1f3kwkr/) | Same question/photo; not a second independent confirmation. |
| [CombatACE: CH F-22/F-35 profile](https://combatace.com/forums/topic/35627-ch-fighter-stick-config-for-auto-door-operations-on-the-f-22-and-f-35/) | Explicit Strike Fighters game/controller configuration. Its hat directions are consumer bindings. |
| [Falcon BMS: F-22 model thread](https://forum.falcon-bms.com/topic/473/f-22-for-falcon-bms-creator-fabrizio-fraccaroli-myself/268) | Model/animation discussion and general cockpit description; no independent production HOTAS matrix in the reviewed posts. |
| [Falcon BMS: missile-step discussion](https://forum.falcon-bms.com/topic/10142/hot-key-for-switching-between-aa-missiles-instead-of-pressing-mfd-button) | Useful lead for short/long station/family distinction, subsequently checked against ED's Viper manual. Other simulator timing/bug comments are not aircraft limits. |
| [ED: Real F-15E HOTAS Controls](https://forum.dcs.world/topic/337069-real-f15e-hotas-controls/) | Replies point to the developer manual and distinguish grips. That is a reference trail, not a verified assignment table; manual retrieval failed. |

Searches also targeted Secret Projects and Key Aero for F-22 control details;
no useful source was returned in the inspected results. Those forums were not
comprehensively read. SimHQ's old Thrustmaster F-22 Pro discussions appeared
in discovery, but were not reviewed as aircraft evidence.

## Rejected source traps

- [iF-22 nonnuclear weapon manual](https://oldgamesdownload.com/manual/if-22-windows-nonnuclear-weapon-delivery-manual-english/)
  uses technical-order-style numbering but belongs to a commercial game.
  Keyboard commands, bay timing and hat directions there are not USAF data.
- Thrustmaster **F-22 Pro** is a consumer controller. Its switch counts,
  programming and manuals do not authenticate the aircraft grip.
- Community F-22 add-ons document their own behavior. A convincing cockpit
  diagram or modern page date does not make the underlying material primary.
- The USAF magazine's A-10 diagram must not be relabeled F-22; a genuine
  publication can still contain a figure for a different aircraft.
- A procurement mirror's AI synopsis is not the underlying government text.
  A page that only exposes a synopsis has not yielded the missing specification.

## Application to this mod

Current route inspected: `Cockpit/Scripts/Systems/HOTAS_Controls.lua` and
`Input/F-22A/joystick/default.lua`. This is a provenance review, not a claim
that every system behind each input has been flight-qualified.

| Current feature | Evidence status / disposition |
| --- | --- |
| DMS display focus | F-22 grip's display-management role supported by Essex. Our spatial direction arrangement remains an adopted mod convention. |
| TMS designation/reject/step/IFF | Existing detailed BVR matrix is primarily a Viper analogue. Historical F-22 demonstrator designation does not authenticate all our TMS names or actions. |
| WMS forward gun / aft AIM-9 / up AIM-120 / down NAV | Mod convention, commands 10728 / 10729 / 10730 / 10721. Neither a verified F-22 map nor the Hornet map nor the Viper's override/step model. Do not call it military exact. |
| Separate zoom | F-35 hardware and demo evidence supports the analogue. Our forward/aft directions and reset gesture are mod choices; no F-22 assignment was verified. |
| Range increase/decrease | Keep distinct from zoom and acquisition mode. Dedicated mod inputs are not proof of a dedicated F-22 range hat. |
| Separate missile release / gun trigger | Historical F-22 demonstrator supports a stick missile-launch button. Exact production allocation remains unknown. Avoid changing the whole release model to Hornet behavior merely to copy its selector. |

Implementation constraints for subsequent control changes:

1. Route each physical command to one existing owner. Do not add parallel
   selection, designation or sensor services for an analogue.
2. Express applicability with master mode, focus, sensor format and press
   duration. Unsupported contexts should not actuate an unseen system.
3. Keep weapon family, station, master mode and target selection distinct.
   A station step should not silently become a master-mode change.
4. Preserve target data across display focus/zoom changes. Reconfiguring a
   weapon must not automatically discard a valid designation.
5. Keep hardware assignments and saved bindings intact unless the requested
   functional correction requires an explicit migration. Renaming a switch
   does not authenticate its behavior.

These are engineering conclusions from the comparison, not additional claims
about F-22 operational software. No unsupported F-22 direction was invented,
and no existing function was removed solely because the table remains unknown.

## Remaining evidence needed for exact F-22 controls

A dated, attributable production/control-training source needs to establish:
weapon-selector directions and repetition behavior; the actual TMS/DMS names
and locations; each relevant press/hold/depress action; radar scale versus
expansion controls; trigger/release allocation; and context changes across
master modes and formats. An unlabeled photo cannot settle these points.

The review improves the source base and identifies practical analogue choices.
It does **not** close the request for authenticated production F-22 switch
directions. Future claims should cite the specific aircraft revision and
source passage rather than repeat this note as independent corroboration.
