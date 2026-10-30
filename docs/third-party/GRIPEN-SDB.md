# Community JAS-39-C SDB reference and assets

Source: [Community JAS-39-C](https://github.com/whisky-actual/Community-JAS-39-C),
commit `662166e106e82a0434445c41b7835ddbe092ca3d`.
Credit belongs to the Community JAS-39-C developers and original asset authors.
The upstream README contains the contributor list; individual asset authorship
was not inferred. No repository-wide license was found at this revision.
This local integration does not establish redistribution permission or relicense
upstream material under this project's GPL. Obtain the relevant permission before
publishing these imported assets or the adapted weapon definition.

Imported unchanged:

- `Shapes/jas39_bru_61.edm` and `Shapes/jas39_gbu-39.edm`, from upstream
  `Mods/aircraft/JAS39/Shapes/Weapons/`.
- `ImagesGUI/jas39_gbu39.png`, from the matching upstream ImagesGUI directory.
- Six BRU-61 / GBU-39 DDS textures in `Textures/F22_SDB/`, from upstream
  `Mods/aircraft/JAS39/Textures/JAS39_AG_Weapons/`.

`Weapons/GBU_39.lua` adapts
[jas39_sdb.lua](https://github.com/whisky-actual/Community-JAS-39-C/blob/662166e106e82a0434445c41b7835ddbe092ca3d/Mods/aircraft/JAS39/Weapons/Loadouts/jas39_sdb.lua):
unique F-22 weapon/loadout names, coordinate-guided type 6, GPS/INS labels,
consistent 129.1 kg mass, explicit empty-rack mass, and a 16.3 kg explosive-fill
approximation replacing the upstream 130 kg simple-warhead argument.
The rack category is corrected from missile container `4/4/32` to bomb
container `4/5/32`; the original category prevented native bomb release in DCS.
See the [30 October release verification](../overhaul/parity-20261029/weapons/SDB-RELEASE-20261030.md).
The flight coefficients, rack geometry and ejection settings remain upstream
community estimates. The original source is retained as research in
`F22-Build/gbu39-integration-20261029/jas39_sdb.lua`.

Every downloaded file was checked against its Git blob SHA and byte length.
[GRIPEN-SDB.json](GRIPEN-SDB.json) records the pinned origins and content hashes.
No Gripen avionics, aircraft DLL, core DCS file replacement or full-mod dependency
is used. The implementation uses the existing F-22 guided-bomb coordinate handoff.

Public evidence used for scope and estimates:

- [USAF SDB fact sheet](https://www.af.mil/News/Article/104573/gbu-39b-small-diameter-bomb-weapon-system/): GPS-aided guidance and standoff role.
- [USAF operational training report](https://www.lakenheath.af.mil/News/Article-Display/Article/300152/lakenheath-tests-small-diameter-bombs/): 36-pound explosive fill.
- [USAF F-22 SDB integration](https://www.edwards.af.mil/News/Article/396414/411th-fts-tests-f-22a-raptor-sdb-integration/): four-place carriages and F-22 integration.
