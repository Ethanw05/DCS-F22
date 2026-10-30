# Internal GBU-39 carriage correction — 29 October 2026

The custom BRU-61 loadout used a single-bomb station offset and approximate
carriage mounts. The imported bomb's folded `AttachPoint` is not its model
origin: it is `(0.001100123, 0.22940309, -0.0006794)` metres. Applying that
mount transform to the old layout puts bombs through the closed main doors.
The original raw-origin preview concealed this fault and is not fit evidence.

The correction is confined to the custom loadout on stations 5/7:

- Name `Pylon5` / `Pylon7` explicitly on these loadout options.
- Use explicit model translation `(-0.012, 0.060, +/-0.100)` metres.
- Declare the inverse folded bomb attachment translation on every element.
- Keep argument 2 at 1: this is the folded geometry, verified from the EDM.
- Lower the forward pair's mount by 30 mm relative to the aft pair to clear
  the forward bay structure. Preserve count, weight, weapon ID, guidance,
  release order, other loadouts and both original EDM assets.

This is an adaptation of the imported external carrier to the modeled bay,
not a claim to reproduce the real F-22's internal carrier dimensions. The
upper carrier structure meets/penetrates the modeled support roof. The eight
bomb meshes remain visible with doors open and clear the static bay structure.

## Primary evidence and assumptions

Read-only inputs are the actual repository `Shapes/F-22A.EDM`,
`Shapes/jas39_bru_61.edm`, and `Shapes/jas39_gbu-39.edm`.
The latter two match the installed mod exactly. The user's last mission's
debrief identified `{F22_BRU61_4X_GBU39}` on stations 5 and 7.

Installed primary configuration establishes the attachment declaration used:

- `D:/DCS/CoreMods/WWII Units/FW-190A-8/FW-190A-8.lua:355–379`: named
  aircraft connector with `use_full_connector_position`; its comment explains
  explicit `attach_point_position` as inverse original attachment coordinates
  plus desired displacement.
- `D:/DCS/CoreMods/aircraft/MB-339/Weapons/AirToAirMissiles.lua`: element-level
  `attach_point_position` on a child payload attached to an adapter.

The offline transform uses aircraft connector matrix, explicit aircraft
translation, element mount position, and explicit inverse bomb attachment.
The EDM connector matrices and inverse bomb offsets are measured, not guessed.
This source-supported composition still requires confirmation in DCS.

The parser is the read-only project `tools/rcs/edm_geometry.py` using upstream
commit `13cc40b32cd4a39d4337d7beb6e79365a8149770`. The old project's dependency
manifest did not match the current files served at that commit. It was left
untouched. The external fetch script checked each downloaded file against its
Git tree blob SHA; `F22-Build/tools/edm-reader-13cc40b32cd4a39d4337d7beb6e79365a8149770/verified.json`
records the actual four parser file SHA-256 values and repository provenance.
All three EDMs parsed through EOF without recovery/warnings.

## Checks and results

`tools/rcs/sdb_carriage_declarations.py` executes the actual Lua 5.1 registration
files and captures the loadout, element transforms, arguments and source hashes.
`tools/rcs/check_sdb_carriage.py` rejects stale source captures, re-reads the
actual EDMs and verifies the folded inverse attachment against their connectors.
Blender 5.1.2 performs triangle intersection and vertical clearance queries.

- Eight folded bombs; zero bomb-to-bomb intersections across all 28 pairs.
- Zero intersections with static main-bay structure or open/closed main doors.
- Minimum vertical door clearance **14.738 mm**; other bombs have 14.963–32.318 mm.
- Carrier bottom clears closed doors by at least 229 mm. Upper carrier mounting
  intersections are the intentional internal adaptation described above.
- Initial downward translations at 50, 150 and 300 mm clear the static bay and
  fully open main doors. These are geometry samples, not release dynamics.
- The narrow closed-door seam at `Z=+/-0.345 m` has missing skin polygons;
  affected vertical rays use both adjacent surfaces at `Z+/-8 mm`, taking the
  smaller clearance. Other missing rays fail the check.
- Restoring the old station and forward-element positions in a negative-control
  capture fails the closed-door intersection check.
- The existing 13 SDB integration cases pass, including rack inventory,
  waypoint/GPS/radar target paths, release events and rearming.

The extractor's known side-bay animation limitation remains: owners 63/64
(`F-22A_WeaponsBay_B_MissileRail` and its arm, argument 601) appear incorrectly
inside the main bay and through closed skin even without payload. These
unqualified animated poses are excluded from the static body clearance claim.
Main-door owners 39/40/43/44 and static body owner 0 are the checked surfaces.
No source EDM or aircraft animation was changed to conceal that discrepancy.

Final meshes, source/model hashes and results are in the external directory
`F22-Build/parity-20261029/flight/sdb-geometry/verified/`:
`result.json`, `closed.png`, `open.png`. The images were inspected after rendering.
The earlier `mounted-current-closed.png` records the reproduced protrusion.

From the repository root, reproduce with PowerShell:

```powershell
& .\.venv\Scripts\python.exe .\tools\rcs\sdb_carriage_declarations.py --output ..\F22-Build\parity-20261029\flight\sdb-geometry\declarations.json
& 'C:\Program Files\Blender Foundation\Blender 5.1\blender.exe' --background --factory-startup --python-exit-code 1 --python .\tools\rcs\check_sdb_carriage.py -- --reader ..\F22-Build\tools\edm-reader-13cc40b32cd4a39d4337d7beb6e79365a8149770 --manifest ..\F22-Build\tools\edm-reader-13cc40b32cd4a39d4337d7beb6e79365a8149770\verified.json --declarations ..\F22-Build\parity-20261029\flight\sdb-geometry\declarations.json --output ..\F22-Build\parity-20261029\flight\sdb-geometry\verified
```

Remaining host check: inspect loaded aircraft from below with the main bay closed
and open, then release all eight bombs. Confirm folded carriage, clean separation,
wing deployment and empty-rack appearance. This lane did not run DCS or install;
the parent owns installation and verification of installed identities.
