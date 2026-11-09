# F-22A multiplayer test build

Install the same test ZIP on the host and every participating client.

The compact test package includes the default Alaska exterior paint and default
cockpit livery. Extra paint schemes and the unused alternate default roughness
texture are omitted to reduce the download. Aircraft, cockpit and weapon
textures required for the default configuration are included.

1. Close DCS. Extract the ZIP, then place its `F-22A` folder in
   `%USERPROFILE%\Saved Games\DCS\Mods\aircraft\`. Use your actual Saved Games
   profile name, such as `DCS.openbeta`, if different. The resulting file must
   be `Mods\aircraft\F-22A\entry.lua`, without a second nested `F-22A` folder.
2. For an existing installation, replace that aircraft folder with the packaged
   folder. Controls saved separately in `DCS\Config\Input\F-22A` remain yours.
3. Restart DCS. Bind the F-22 controls; `F-22A\HOTAS-BINDING-NAMES.md` describes
   the current switch functions. Personal joystick assignments are not bundled.
4. Host a multiplayer mission and add
   `F-22A\Missions\Multiplayer\F-22A_1v1_Test.miz`. Select the BLUE or RED client
   slot. The mission uses the free Caucasus map, identical aircraft/loadouts,
   airborne starts at 20,000 ft and approximately 21.6 nm initial separation.
   Both players receive six AIM-120D3, two AIM-9X and equal fuel. Restart the
   mission for another round; it contains no automatic duel/reset scripts.

For your own missions, the aircraft is available under **USA**, **USAF
Aggressors**, **Russia**, **Combined Joint Task Forces Blue**, and **Combined
Joint Task Forces Red**. Put USA/CJTF Blue on BLUE and Russia/CJTF Red on RED,
then make both F-22 aircraft **Client** slots. A mission's coalition/country
assignments still determine which side a slot belongs to. Editing core DCS
country files is unnecessary. Disable the Mission Editor historical filter if
an old mission date hides the aircraft.

This fork uses its own cockpit and flight model. F-15C, Flaming Cliffs, Hornet,
and a separate Gripen installation are not dependencies. The supplied native
DLL targets DCS **2.9.31.29434**, Windows x64. Both sides should use the same
DCS version and this exact package. Server integrity-check/mod policies must
permit this community aircraft.

Registration and mission-data checks are offline checks. This package is for
flight and multiplayer testing; a successful two-computer session has not been
verified as part of packaging. Report the build ID, DCS version, mission/slot,
reproduction steps, and the session's `Saved Games\DCS\Logs\dcs.log` when
reporting a fault. Review logs before sharing them.

The ZIP includes a file-hash manifest, GPL licence, original project credits,
third-party GBU-39 provenance, and the matching native source/build scripts in
`SOURCE`. Source Lua is included directly in the aircraft folder. The
development checkout, local research/IDA databases, diagnostic hooks and saved
personal controls are excluded.
