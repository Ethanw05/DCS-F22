# Sunbeam radio and TACAN startup selections

The user's `Saved Games/DCS/Missions/Operation Sunbeam - F22 Solo.miz` now
sets per-aircraft mission properties for all four COLT F-22s:

| Selection | Initial setting |
| --- | --- |
| COM1 | 127.500 MHz AM — COLT flight |
| COM2 | 251.500 MHz AM — ARCO tanker |
| COM3 | 251.000 MHz AM — DARKSTAR AWACS |
| TACAN | 10Y, T/R — ARCO |

`CNI_Preload.lua` reads the standard `get_aircraft_property` API at
post-initialization. COM_Controller applies frequencies as tuning requests and
saves each initial frequency in that radio's preset 1. Flight_Guidance applies
the TACAN channel, band and mode. There is no recurring override of pilot input,
automatic transmission, or claim of reception. Waypoint navigation remains
selected; preloading TACAN does not redirect the autopilot to ARCO.

The aircraft's mission-editor properties expose three startup frequencies in
kHz (0 preserves the existing default) and TACAN channel/band/mode. This is
usable in other missions without hard-coding Sunbeam in the cockpit modules.
The defaults for existing missions remain COM1 305.000, COM2 127.500, COM3
251.000 MHz AM and TACAN 1X T/R. Frequency entries must use an allowed AM band
and 25 kHz step. Missing, failed, nonfinite, malformed or incomplete selections
fall back to defaults; they never establish valid RF observations.

Validation: 29 focused Lua 5.1 tests pass across startup selection, invalid input,
manual retuning, preset recall, COM request/readback and UFC numeric entry.
Luacheck 1.2.0 reports no new findings against the changed-file baseline with
explicit DCS host globals. The updated mission's complete decoded data was
compared with the original plus only the intended six properties per COLT unit;
all other ZIP members are byte-identical and ZIP integrity passes.

Installed four runtime files: the aircraft registration, CNI_Preload,
COM_Controller and Flight_Guidance. Loading the saved mission properties through
the installed Lua controllers produces the requested three frequencies and
10Y/T/R. DLL, hooks and saved input hashes are unchanged. Source/installed and
mission hashes are recorded in
`../F22-Build/sunbeam-cni-preload-20261031/install-receipt.json`.

Restart DCS and load the updated mission from disk to apply the new selections.
Native tuning readback, live ARCO acquisition and tanker contact remain separate
in-game checks; offline startup validation does not prove them.
