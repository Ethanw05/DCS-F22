# Screenshot MFD artwork correction — 31 October 2026

## Radar setup cleanup

The user removed the acquisition screen and ACM bezel button. Radar key 10,
the lowest button on the right edge, opens SETUP at the user's requested
bottom-right position, containing DL, DONOR, NAV and SAM with their existing command
owners and selection indicators. Those four controls are absent from the main
radar page. SETUP RTN returns to radar; DONOR RTN returns to SETUP. The redundant
DONOR self-link is removed. RWS/TWS, VSR and scan controls remain on the main
page. This changes bezel navigation only; dedicated HOTAS acquisition commands
and ground-radar controls are retained.

The gallery replaces its acquisition preview with radar setup and refreshes
the affected air-radar views. Verification: 32 tests pass across the MFD,
radar geometry/controls and SAM suites. Three broader failures (two legacy
scope-scale expectations and a saved HOTAS acquisition expectation) also
reproduce with the unmodified HEAD controls. Lua 5.1 syntax and Luacheck 1.2.0
show no new findings. Only MFD_Controls.lua is installed for this change;
native in-flight navigation requires reloading DCS.

## Layout and readability correction

The user rejected the added screenshot-style option wrapper. The original
page routing and controls are restored: left NAV, right DEF, lower STORES,
center radar/TSD, with MENU on key 13. Radar and RWR controls are available
directly again. The duplicate view-9 options and center defensive-picture
substitute are removed; genuine programming and data subpages remain.

MFD text uses the original native scalable stroke font again. Backgrounds are
black. Ownship is rebuilt at 1024px from the existing FCS F-22 vector contour,
with full mipmaps, and displayed at .15 by .20. Other aircraft and SAM symbols
are reduced from .14 to .09; their supplied artwork is preserved. The aircraft
nose offset follows that scale, while the live 10-second vector retains its
physical length and direction. Ownship no longer enlarges a tiny screenshot crop.

The center radar page retains its actual powered/valid radar cone and TDC
cursor. Offline checks exercise those declarations and their gates. The live
test session was not final visual acceptance: a temporary test hook mistakenly
toggled the already-powered radar off. That hook is removed. A full DCS restart
is needed to unload it and load the final display files; the user's flight is
not interrupted. Mission SAM ring implementation remains paused and uninstalled.

## Live aircraft direction and 10-second nose vector

The user requested the nose stem become dynamic and the entire aircraft rotate
with its direction of travel. The horizon is **10 seconds**, replacing the
previous radar-only 30-second line. The runtime aircraft mask removes only the
center stem beyond the nose crossbar; the supplied original and comparison
texture remain intact. Both radar and circular tactical/defensive pages use one
rotation parent for the whole aircraft texture and its matching-color bar.

The bar length is horizontal groundspeed times 10 seconds, converted using the
current display range. It starts at the nose crossbar; the fixed symbol offset
is not additional travel. This indicates ground track, not independently
measured fuselage heading or airspeed. A stationary contact or unavailable
velocity has no bar and uses the neutral upright orientation. Radar motion must
be finite and within the existing six-second source lifetime. Donor motion must
have a known source clock and be within its non-coasting lifetime. Bearing-only
positions, invalid scale, offscale tactical contacts and stale/invalid motion
cannot produce a tactical velocity bar. VSR keeps its velocity-coordinate view
without overlaying a distance vector.

The native continuous line replaces the former 60-segment white vector. Its
width follows the supplied stem, and the whole symbol rotates about its contact
anchor. Focused tests cover speed/range scaling, cardinal directions, shared
parent rotation, source loss, stale/future/nonfinite donor data, and original
artwork preservation outside the removed stem. Offline preview:
`F22-Build/mfd-reference-20261031/contact-motion-10s.png`.

Update: the user supplied `Aircraft Symbol.png` after the first correction.
The aircraft texture now uses that clean artwork, retained byte-for-byte as
`tools/assets/mfd-reference/aircraft-symbol.png`. Its red coverage becomes the
texture alpha; square padding preserves proportions. The runtime version is
rotated 180 degrees from the supplied nose-down image to match the existing
heading controller. No outline is redrawn. Both aircraft textures are 512px
with full mip chains. The older screenshot crop remains provenance only.

The subsequently supplied `Minimalist White Missile Launcher Icon.png` replaces
the SAM screenshot crop as `tools/assets/mfd-reference/launcher-symbol.png`.
Aircraft and launcher DDS assets have white RGB and transparent backgrounds;
source coverage is stored only in alpha. Existing identity/alert materials tint
both at runtime using the shared linear palette. No red or yellow is baked into
either asset, and both retain their supplied proportions. The launcher is 512px
with full mip chains. The focused checks verify white RGB, transparency,
antialiased coverage and material selection for every palette color.

The supplied `Minimalist Modern Warship Silhouette.png` now replaces the ship
screenshot crop. The original is retained as `warship-symbol.png`; `ship.dds`
uses its white silhouette with transparent background, preserved aspect ratio,
512px resolution and full mip chain. The same palette checks cover this asset.

The user's October 30 cockpit screenshots are the visual reference. They are
not evidence of production F-22 avionics behavior. The previous generic aircraft
outline did not match the supplied contact symbol and has been replaced.

`tools/build_mfd_textures.py` extracts coverage from the supplied aircraft,
SAM launcher, ship and stores crops in `tools/assets/mfd-reference`.
Source hashes are recorded in the generated texture manifest. The red contact
contour is retained, with a canonical nose-up version for live orientation and
an unrotated comparison asset. Rebuilding no longer draws a substitute aircraft.
RGBA8 DDS files include full mip chains and white transparent gutters. Runtime
text uses the original scalable stroke resources. The offline renderer
rasterizes those glyphs for layout inspection only.

The background is a reconstructed neutral black surface. Blue compass/range
geometry is rasterized separately, so heading, range, contacts and selections
remain live. The stores frame comes from the screenshot while quantities,
selection and achieved thrust come from existing validated system owners.
Thrust converts the existing EFM newton publication to thousands of pounds
force; unavailable/stale fields withdraw the readout. Gauge sweep is an adopted
display convention, not an authenticated F119 instrument calibration.

## Verification and remaining differences

The corrective suite passes 16 MFD tests, 5 contact-motion tests and 9 VSR tests,
including the existing native interleave fixture. It covers restored routing,
direct controls, absence of the added option layer, cone/cursor gates, DATA
ownership, supply loss, source artwork, and contact-vector behavior. Changed
cockpit Lua parses with Lua 5.1; Luacheck 1.2.0 reports no new findings against
the HEAD baseline with an explicit indicator-global allowlist.

`tools/render_mfd_reference.py` renders actual Lua declarations, DDS assets and
font glyphs with synthetic data. Its outputs are layout evidence, not DCS/VR
screenshots. These checks do not establish final in-flight appearance.

This is not a complete pixel-for-pixel recreation: source crops have limited
resolution, the exact source font/background texture is unavailable, and the
yellow SAM engagement circles need a qualified range provider. No fixed circle
has been painted in as a live threat envelope. A/G retains actual native video;
the screenshot's ground imagery is not baked into a display. Post-load DCS
appearance, filtering and restored stroke text still require host observation.
Installation copies only this change's Lua/DDS files; a new DCS session is
needed to establish loaded identity. The running DCS process is not stopped.

## Complete offline gallery

`python tools/render_all_mfd_pages.py --output <folder>` creates 44 labeled
1200px previews: all 11 routed formats, their reachable subpages, and radar and
stores mode variants. It also writes eight contact sheets, a filterable HTML
gallery, a source-state manifest, and a ZIP. These are existing display states,
not new selectable pages. Labels and view gates come from MFD_Controller.
Synthetic data is explicit in the generator; native ground video is unavailable.
The renderer handles repeated legacy element names independently and honors
initial rotations. Native stencil clipping and font filtering remain approximate.
