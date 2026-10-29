# DCS-F22 — standalone cockpit and systems

This fork builds on Grinnelli Designs' F-22A and BHOOP Studios' external flight
model. It replaces the inherited F-15C avionics with an independent cockpit,
using shared DCS services for radar, weapons and other native functions.
F-15C, Flaming Cliffs and Hornet modules are not required for this fork.

## Implemented features

- **Cockpit and displays:** custom HUD, primary and multifunction displays,
  stores management, navigation pages, engine/fuel indications and clickable
  controls, with shared sensor-focus and HOTAS routing.
- **Air-to-air radar:** RWS, TWS, ACM and STT; track management, scan scheduling,
  target designation and native missile support. Launch cues distinguish
  estimated flyout information from observed weapon state.
- **Ground radar and targeting:** terrain mapping, ground/surface observations,
  cursor designation and shared ground-target data for HUD, navigation and
  weapon delivery. Fixed coordinates remain distinct from live object tracks.
- **Weapons:** internal bay and release interlocks, Sidewinder/AMRAAM support,
  gun lead and ballistic cues, CCIP/AUTO delivery and coordinate-guided GBU-32.
  Custom GBU-39/B integration adds two four-bomb BRU-61 racks, waypoint/radar/
  entered-coordinate targeting, per-rack target memories and stores programming.
- **Sensors and defensive systems:** passive RWR, missile approach warning,
  optional IRST pod, sensor-track association, datalink processing, chaff/flare
  dispensing, ECM controls and prioritized warning audio.
- **Navigation and flight guidance:** mission routes, steerpoints, markpoints,
  coordinate entry, direct-to and route sequencing; TACAN/ILS indications;
  attitude, heading, altitude, radar-altitude, navigation and vertical-speed
  autopilot modes, plus CAS/Mach autothrottle.
- **Aircraft systems:** integrated electrical, hydraulic, fuel, engine, landing
  gear, refueling, air-data and warning logic tied to the external flight model.
  The upstream aircraft model, cockpit assets and thrust-vectoring EFM are retained.

## Build status

Development currently targets **DCS 2.9.31.29434 on Windows x64**. Native adapters
check host compatibility; DCS updates may require changes. Implemented features
are at different stages of flight validation. In particular, the new GBU-39
integration has offline coverage but still needs separation and guidance checks
in DCS. Sensor performance, weapon envelopes and some aircraft parameters use
simulation estimates rather than authenticated F-22 data.

## Credits

Original aircraft and cockpit: **Joseph Grinnelli / Grinnelli Designs**.
External flight model: **Branden Hooper / BHOOP Studios**. Original weapons work:
**Ash Blythe** and **David McMasters**. The fork retains the original copyright
notices and [GPL licence](LICENSE).

GBU-39/BRU-61 assets and the adapted weapon definition come from the
**Community JAS-39-C** project (commit `662166e106e82a0434445c41b7835ddbe092ca3d`).
Credit and rights remain with those authors; this fork does not relicense their
material or establish redistribution permission.

---

## Original upstream README

The original README is preserved below. Its F-15C dependency, preload workaround
and download link describe the upstream release, not this standalone fork.

# Grinnelli Designs F-22A Raptor
Welcome! This GitHub repository contains the source code and release versions of the F-22A Raptor community mod by Grinnelli Designs.
If you're here for the Raptor mod, please follow [this link](https://github.com/grinnellidesigns/f-22a/releases/latest) to download it. **Please note that the DCS: F-15C or DCS: Flaming Cliffs 3 expansions are required for this mod to work properly.**

### Important Note
Because the mod relies on the F-15C Avionics, you will need to add `load_immediately = true` inside of `Mods/aircraft/F-15C/entry.lua`. See [this message on Discord](https://discord.com/channels/778817642860904468/1010337321620623410/1375669978568593419) for details.

<ins>**NOTE:** This will cause integrity check to fail!</ins>

If you're here to help with development, please visit the [Contributing](CONTRIBUTING.md) README for relevant information.
![f-22 raptor image](https://i0.wp.com/grinnellidesigns.com/wp-content/uploads/2022/01/F22_wepon_2.jpg?fit=1920%2C1080&ssl=1)
## About the Raptor
The Lockheed Martin F-22 Raptor is an American single-seat, twin-engine, all-weather stealth tactical fighter aircraft developed for the United States Air Force. As the result of the USAF’s Advanced Tactical Fighter program, the aircraft was designed as an air superiority fighter, but also has ground attack, electronic warfare, and signals intelligence capabilities.

The prime contractor, Lockheed Martin, built most of the F-22’s airframe and weapons systems and conducted final assembly, while Boeing provided the wings, aft fuselage, avionics integration, and training systems. The aircraft first flew in 1997 and was variously designated F-22 and F/A-22 before it formally entered service in December 2005 as the F-22A.

## Features
* **NEW!** Full EFM, complete with thrust vectoring!
* Highly detailed, 6-dof cockpit
* Interactive (clickable) cockpit
* Detailed PBR textures
* Multiple MFD pages to explore
* Unique configuration MFD page
* Additional liveries
* Aerobatic smoke system
* Photoshop paint kit
