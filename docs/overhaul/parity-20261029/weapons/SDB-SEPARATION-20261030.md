# SDB separation and release feedback — 30 October 2026

The user's flight log showed bay closure immediately after acknowledged releases:
at model time 33.100 s a release was requested; by 33.220 s the bay argument
was 0.756, and by 33.480 s it was 0.125. Other held attempts reported OUTSIDE
LAR with the bay fully open and a valid solution. The old CONSENT label only
reported held release consent. SDB was excluded from the ballistic RELEASE cue.

## Changes

- Weapon_System remains the sole bay owner. A main-bay bomb launch request
  holds the bay open for 1.5 model seconds. A matching normal or late native
  acknowledgement extends that deadline. Button-up, completed programming,
  master-safe, and an uncertain launch call cannot immediately close the doors.
  A failed call never authorizes a retry. Hydraulics still govern door motion;
  initialization and backward clock changes retire the deadline.
- SDB HUD retains numeric target/minimum/maximum ranges. LAR READY reports
  the estimated launch envelope, independently of release authorization.
  LEVEL WINGS, CHECK ALT, CHECK SPEED / DIVE, TURN TO TARGET and OUT OF RANGE
  explain its limits. Holding release shows the weapon owner's actual blocker,
  including OPENING BAY and WAIT GUIDANCE, instead of generic CONSENT.
  RELEASE ENABLED means permission, not proof that a bomb departed.
- The custom bomb requests `fm.wingsDeplDelay=1.0` and
  `fm.wingsDeplProcTime=0.5`; autopilot engagement moves from 1.0 to 1.5 s.
  These are mod separation estimates. The deployment keys exist in the installed
  AircraftWeaponPack and WeaponBlocks guided-weapon FM. Their linkage to the
  Gripen EDM animation under `bomb_jdam` has **not** been verified in flight.
  No claim that the visible wings now deploy correctly is justified yet.

No range, heading, speed, bank, guidance-cache, target-age or native acknowledgement
checks were bypassed. Hold release while the doors open and the gates become valid;
a tap followed by button-up cancels the release program.

## Verification and installation

45 focused Lua 5.1 host-port tests pass: actual weapon owners, eight releases
across both racks, clearance through button-up/late acknowledgement, completed
single release, uncertain native outcome without retry, missing guidance,
convoy target handoff, and actual HUD declarations. These are offline checks.

Installed the four changed runtime Lua files into the normal Saved Games/DCS
F-22A mod; exact hashes are recorded in the adjacent installation receipt.
Native DLL, bindings, other weapon definitions and audio were not changed.

Launched the normal logged-in DCS executable with F22-SDB-Diagnostic.miz.
It reached slot selection and aircraft initialization, but its window became
unavailable and the simulation stopped progressing at model time zero. No
post-change bomb release or aircraft-survival result was obtained. The user
was asked to restore DCS so the existing eight-bomb diagnostic can proceed.
Live separation and visual wing timing remain unqualified.
