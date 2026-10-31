# HOTAS binding names

31 October 2026: the pilot's existing command IDs now display physical hat names.
Each has a separate function-named row for keyboards, individual buttons or other
controllers. Saved bindings and default key combinations are preserved. Both rows
use the same contextual action, including holds and release handling.

| Existing binding name | Function-named counterpart |
| --- | --- |
| Weapon Hat - FORWARD | Select Gun |
| Weapon Hat - UP | Select AIM-120 |
| Weapon Hat - AFT | Select AIM-9 |
| Weapon Hat - DOWN | Return to NAV |
| Radar Hat - UP | Cycle Radar Range |
| Radar Hat - RIGHT | Cycle Radar HT 10 / 20 / 40 (A/A Only) |
| Radar Hat - DOWN | Cycle Radar Azimuth |
| Radar Hat - LEFT | Toggle RWS / TWS (A/A), MAP / GMT (A/G) |
| Radar Hat - DEPRESS | Toggle A/A / A/G |
| TMS Hat - FORWARD | Select Boresight / Designate Target |
| TMS Hat - AFT | Select Vertical Scan / Clear Target |
| TMS Hat - RIGHT | Select Wide Scan / Next Target; Hold: Search Mode |
| TMS Hat - LEFT | Toggle MADDOG / IFF Interrogate; Hold: IFF Line of Sight |
| Sensor Hat - UP | Select HUD Focus |
| Sensor Hat - RIGHT | Select Right MFD Focus |
| Sensor Hat - DOWN | Select Primary MFD Focus / Acquire Ground Target |
| Sensor Hat - LEFT | Select Left MFD Focus |
| Sensor Hat - DEPRESS | Execute Focused Display Function |
| Countermeasure Hat - UP | Countermeasures - Run Normal Selected Program |
| Countermeasure Hat - RIGHT | Countermeasures - Revoke Consent and Stop |
| Countermeasure Hat - DOWN | Countermeasures - Authorize / SEMI Consent |
| Countermeasure Hat - LEFT | Countermeasures - Run Direct Selected Program |
| Countermeasure Hat - DEPRESS | Countermeasures - Run Direct Bank 3 |
| Radar Cursor - DEPRESS | Designate Target / Enter STT |

Other actions remain available by function across the existing system categories:
weapons, ground delivery, navigation, autopilot, IRST, radar, communications, EW,
lighting, engines, displays and aircraft systems. Axes are unchanged. No extra
physical hat assignments are invented for controls without an existing hat role.

TMS retains existing weapon/master-mode and focus behavior. Its left action is
MADDOG in AIM-120 mode and IFF in other modes; this naming change does not add a
functional FLOOD weapon backend. Direct weapon and radar commands remain present.
The names are the user's mod layout, not authenticated F-22 hardware nomenclature.

`Cockpit/Scripts/Systems/HOTAS_Controls.lua` owns names for all 47 Combat_System
inputs and the 24 paired function aliases. Both keyboard and joystick profiles
apply it after control cleanup. Original device 16 command IDs retain their saved
hashes. Each paired function ID is original ID + 4300 (15000..15047); the gaps are
deliberate. DCS hashes command/value/device fields, not display names, so two rows
must have separate command IDs to remain independently bindable.

Combat_System listens to the aliases and normalizes them before existing routing.
The bounded router preallocates one state per paired input and counts the two
physical sources. Releasing one cannot release the other; repeated down events
still reach the existing power/held-input guards. Power recovery cannot replay
held consent. No weapon, radar or release behavior is reimplemented here.

`test_hotas_names.py` verifies actual profile generation, independent binding
hashes, 480 paired short/held contextual paths, actual weapon/radar owner dispatch,
overlap, malformed input, power recovery and ground acquisition release. The
focused regression run and installed DCS hash/default-binding comparison are
recorded outside distribution in `F22-Build/hotas-names-20261031`. In-game control
menu and flight confirmation remain separate from offline tests.

## Control cleanup, 31 October 2026

Reviewed both complete DCS profiles, including inherited keyboard/joystick
controls and axes. This cleanup preserves every existing native DCS row, default
combination, assigned mod binding, and the paired hat/function controls.

- Removed unbound AIR override command 10006, which toggled on both edges;
  use the existing AIR override toggle 10024.
- Removed unbound SMFD Page Swap 10027 and its obsolete listener;
  use UFD ADI / cautions swap 10910 or either cockpit swap button.
- Bay selectors 10000..10004 now select bays without changing radar or weapon mode.
- Battery and generator switch bindings 10009/10011/10013 now have explicit 1/0
  positions and follow the selected position. Their toggle alternatives remain.
  None of these three switch bindings had a saved assignment at the audit.
- Search-mode, azimuth and HT labels now state their actual context. The combined
  width/height and A/A/NAV and A/G/NAV controls remain, including saved assignments.

Refueling, parking brake, lighting, engine, navigation, display, communications,
EW, ground-delivery, emergency and maintenance controls remain available.
Validation: 65 focused checks, Lua 5.1 compilation and no additional Luacheck
findings. Complete profiles retain 259 keyboard and 220 joystick native-command
rows; all 33 matched saved mod combinations and all axes survive. Evidence is in
`F22-Build/controls-cleanup-20261031`. Actual DCS flight behavior is not verified
by these offline checks.
