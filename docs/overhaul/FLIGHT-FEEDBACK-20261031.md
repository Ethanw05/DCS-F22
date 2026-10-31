# Flight feedback fixes — 31 October 2026

The 04:34 flight's trim CSV confirms that ALT engagement erased the established
automatic trim at 0.1 command units/second. At model time 431.467 the correction
was 0.189; at 433.471 it was zero and normal acceleration was 0.478 G. The new
callback regression fails against the previously installed DLL with
`ALT engagement erased equilibrium trim` and passes against the rebuilt DLL.

## Implemented behavior

- AFCS retains the established trim while adding pitch corrections. Altitude
  capture begins at measured vertical speed and limits commanded vertical
  acceleration to 0.735 m/s²; the altitude-to-VS gain is 0.06/s and pitch
  integration 0.05/s. Selecting a lateral mode preserves ongoing pitch control.
  These gains are estimated mod policies, not authenticated F-22 laws.
- AUTO starts ordinary route turns before the fix using ground speed,
  25-degree-bank radius and two seconds of roll-in lead. Lead is bounded by
  45% of each adjacent leg. DIRECT, MAN, OBS, explicitly fly-over/landing fixes,
  sharp reversals, off-course approaches, stale samples and final fixes retain
  their capture/failure behavior. Tight/high-speed routes can still exceed the
  available turn geometry; this is not a guaranteed obstacle-cleared path.
- COM1/2 → MENU / PRESETS → COM MENU opens the native menu and exposes NEXT,
  PREVIOUS, SELECT and BACK/CLOSE through cockpit option buttons. No F-key
  emulation or saved-binding changes. Input.dll's named table maps native
  previous/next/select/return to 1918/1919/1920/1921 on DCS 2.9.31.29434.
- Aircraft icons grow from 0.09 to 0.145 page units; the original texture and
  rotating ten-second motion vector remain. Radar SAM site icons grow from
  0.065 to 0.13. Ownship artwork is unchanged.
- Offboard contacts use ordinary aircraft symbols, with **no DL/type text
  added beside them**, per the user's correction. The defensive page retains
  its existing compact contact labels. Labels are moved below larger artwork.
- Accepted datalink IDs receive the same simulator-assisted display metadata
  policy already used by radar. Type/coalition/group lookup occurs only when
  a real report arrives, validates the returned object's ID, and expires with
  that report. Target position and velocity remain decoded message data.
  Unresolved metadata remains unknown. Flight display color is cyan; other
  friends green, enemies red, unknowns yellow. Display metadata is independent
  of Link16/IFF identity and cannot establish weapon authority. Native J3.2
  identity enumeration remains unqualified; this does not pretend to decode it.

## Verification and installation

- 93 focused Lua 5.1 tests pass, covering navigation, radio controls, datalink
  admission/fusion, contact geometry and warning presentation.
- Three native suites pass: DLL flight callbacks including the new trim
  handoff regression, actual datalink owner/metadata checks, and AFCS command
  transitions. Controller and datalink probes use MSVC /W4 /WX /analyze.
- LuaCheck 1.2.0 reports no new findings against HEAD; 18 legacy findings remain.
  The DLL retains its recorded legacy warnings; RAPTOR.cpp uses /analyze.
- The warning test fixture now supplies the HUD API's existing scale/boresight
  fields. Production HUD behavior and upper-screen fonts are unchanged.
- Offline MFD renders are under `../F22-Build/flight-feedback-20261031/screens`.
  Radar/defensive previews were regenerated after removing the unwanted labels
  and enlarging radar SAMs. These are synthetic layout checks, not flight tests.
- Source-matched DLL and changed runtime files are installed into the normal
  Saved Games F-22A mod. Hashes and protected-file checks are recorded in
  `../F22-Build/flight-feedback-20261031/install-receipt.json`.

The pre-fix user flight is the runtime evidence. No new flight or live radio
interaction was performed; the user will check handling/menu response in DCS.
