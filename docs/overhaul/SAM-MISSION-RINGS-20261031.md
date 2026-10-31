# Mission-supplied SAM ring investigation

Verified against installed DCS 2.9.31.29434 in `D:/DCS` on 31 October 2026.
Result: DCS has the required preplanned threat data. The F-22 does not currently
import or render that mission layer. No SAM-ring runtime changes were installed
as part of this investigation.

## Primary evidence

- `D:/DCS/MissionEditor/modules/me_mission.lua:5314`, `createUnitZones`: looks up
  `me_db.unit_by_type[unit.type]`. It builds separate circles from `DetectionRange`,
  `ThreatRange`, and `ThreatRangeMin`, centered at `unit.x, unit.y`. It also supports
  `AuthoritySector`, so some database entries are sectors rather than full circles.
- The same file, `unload_nonair_groups` at line 4251, serializes group
  `hiddenOnMFD`, `hiddenOnPlanner`, `hidden`, `lateActivation`, units and route.
  Visibility settings are distinct; the F10 map setting is not a substitute for
  the MFD setting.
- `D:/DCS/MissionEditor/modules/me_db_api.lua:300` builds the vehicle type lookup
  from `db.Units.Cars.Car`. Ships have their own corresponding lookup.
- `D:/DCS/MissionEditor/data/MissionGenerator/GeneratorData/db_loader.lua:125`,
  `getArdDistanceMax`: reads `unitTypeDesc.ThreatRange` directly.
- [ED's release notes](https://www.digitalcombatsimulator.com/en/news/changelog/release/?PAGEN_2=8)
  describe AH-64D planned threat rings from hostile mission-editor air defenses
  that are not Hidden on MFD, with distinct detection and engagement estimates.
  This confirms the feature exists in DCS; it does not grant that module's native
  interface to this community mod.

The normal editor circles are generated from mission unit placement plus the
installed unit database. They are not necessarily standalone circle objects
serialized in the mission. User-authored drawing circles and trigger zones are
different sources and should not be silently treated as weapon envelopes.

## Current mod path and required integration

`Systems/Mission_Data.lua` already validates a bounded `planned_zones` partition
with north/east position, radius in metres and label. Only the route partition is
loaded by `Navigation_System.lua` through `get_mission_route`. The planned-zone
partition has no current import or renderer. The circular defensive overview
plots qualified sensor/fused contacts and has no threat-radius publication.

Implementation should import hostile, mission-visible SAM placements and join
their type to the installed database's nominal engagement range. Respect
`hiddenOnMFD`, keep detection range separate, and preserve sector geometry where
present. Match reference yellow engagement rings and launcher icons to the
heading-up MFD projection and current range scale. Retain mission/group/unit IDs
for duplicate suppression and association with detected contacts. Mark these as
preplanned threats: a planned ring does not imply current emission, live missile
availability, or an RWR detection.

The mission/database-to-cockpit provider still needs an actual-host probe. Source
search did not establish a public cockpit-Lua API returning this table. Do not
claim `get_mission_route` supplies threats, or load the Mission Editor UI modules
inside the cockpit. A bounded mission/host bridge or explicit mission-data import
must be verified, including restart, coalition, hidden groups, moving/dead sites,
late activation and multiplayer behavior. Dynamic site movement/removal must not
be claimed from static mission placement alone.

## Acceptance scenario for the implementation

Place known SAM sites of different types in a mission; include one Hidden on MFD,
one friendly site and one late-activated site. Compare the intended visible
engagement radii against the installed database/editor. Turn and change MFD range
to verify world anchoring and radius scaling. Confirm passive/radar contacts do
not create duplicate symbols or renew planned intelligence as live sensor data.
