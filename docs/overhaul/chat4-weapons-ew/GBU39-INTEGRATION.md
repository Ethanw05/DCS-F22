# GBU-39/B integration — 29 October 2026

P-WPN-001 / P-WPN-007 follow-up. Two internal BRU-61/A racks at aircraft
stations 5 and 7 carry eight custom GBU-39/B bombs. Adjacent stations 4 and 8
are excluded; stations 3 and 9 retain the two AMRAAM positions. Two supplied
presets add eight SDBs, two AIM-120Cs and two AIM-9X Block IIs, with or without
the optional IRST pod. There are now 20 supplied presets.

## Employment

1. Load `BRU-61/A - 4 x GBU-39/B SDB GPS/INS` on each main-bay bomb station,
   or select an eight-SDB preset. Select A/G, then GB39 on STORES. AUTO is the
   supported SDB delivery mode.
2. Choose a target:
   - **Waypoint:** select the desired waypoint and designate it. STORES →
     TARGET → WPT DESG uses the selected waypoint through the navigation owner.
   - **A/G radar:** designate the ground point normally. The common target
     owner supplies it to the weapon; existing validity and source-age rules apply.
   - **Coordinates:** STORES → TARGET → LAT/LON opens the UFC STPT editor.
     Edit a route waypoint, or append the next consecutive waypoint number.
     Enter latitude as `DDMMmmm` and longitude as `DDDMMmmm`, without punctuation;
     use HEMI for N/S or E/W. Press the selected field again to submit it.
     For example, N40°30.000′ / W104°59.400′ uses `4030000` / `10459400`, with W selected.
     After STPT STORED, press WPT DESG. Ground target elevation is resolved from
     terrain; the waypoint's navigation altitude is not used as ground height.
3. Verify the geographic target readback. **TGT SET** assigns that coordinate
   to the selected rack and PP slot; **STN STEP** selects the other rack.
   **PP SLOT** selects one of four stored assignments per station. **TGT CLR**
   clears the assignment and returns to the current designation. PP slots are
   selectable memories, not an automatic sequence of four different targets.
4. EDIT the quantity, multiplier and interval. Quantities count individual bombs,
   up to eight across both racks. Arm, enter the AUTO release envelope and hold
   the weapon-release control. The owner waits for bay clearance, a current
   solution and matching native guidance cache before requesting release.

The STORES home page shows remaining bombs and loaded racks. TARGET shows the
selected rack's remaining load, latitude/longitude, elevation and target source.
SDB is a fixed-coordinate weapon: selecting a radar object supplies a coordinate;
this does not add moving-target homing or an in-flight target update link.

## Integration and limits

Follow-up: [bay clearance and release-blocker feedback](../parity-20261029/weapons/SDB-SEPARATION-20261030.md).
This changes bay timing and HUD feedback; wing animation remains pending live verification.

Follow-up: [30 October native release repair and live verification](../parity-20261029/weapons/SDB-RELEASE-20261030.md)
corrects the imported rack category and supersedes the release-only verification
status below. Target accuracy and the remaining workflows still need their own evidence.

The adapted community weapon uses unique IDs and DCS's `bomb_jdam` scheme/type 6.
The existing native payload-launch hook admits class `4/5/36`, checks the current
station/solution/target identity, and supplies the world coordinate at release.
No native offset, private ABI, DLL or core DCS file changes are needed. Rack
inventory must report a guided-bomb type and 1–4 remaining bombs to gain release
authority. STN STEP responds only to button DOWN, preventing a bezel release
from stepping a second time. Matching armed native launch events acknowledge each bomb; count-only
changes do not acknowledge releases. Rearm cancels held consent.

SDB AUTO has its own explicitly estimated glide envelope instead of the JDAM
15-mile correction ellipse. The 6:1 energy-height approximation, 40 NM cap and
forward-sector limits are conservative game cues, not authenticated launch tables
or proof of the imported flight model's reach. Native ballistics and the current
coordinate handoff remain required. Community flight coefficients, rack placement,
wing/ejection animation and actual target accuracy require DCS flight checks.

67 offline checks pass, with 12 changed/new Lua files compiled as Lua 5.1 and
no new scoped luacheck diagnostics. The checks exercise the actual
declaration/capability/mark/navigation/UFC/
weapon/ballistic owners, all preset exclusions, rack depletion and native-event
acknowledgement. Synthetic rendering uses the actual stores declarations and
shipped font; it is not a DCS screenshot. The test port models native replies
and does not establish that a bomb hit the target in DCS.

Evidence and installation receipt: `F22-Build/gbu39-integration-20261029/`.
Imported provenance: [Gripen SDB](../../third-party/GRIPEN-SDB.md).

Before claiming flight qualification, check separation and rack depletion at
stations 5/7, eight-bomb inventory, one strike from each of the three target
workflows, independent rack targets, and absence of stale-target release after
rearm/undesignation. The integration does not operate DCS automatically.
