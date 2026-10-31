# Screenshot MFD artwork correction — 31 October 2026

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
SAM launcher, ship, ownship and stores crops in `tools/assets/mfd-reference`.
Source hashes are recorded in the generated texture manifest. The red contact
contour is retained, with a canonical nose-up version for live orientation and
an unrotated comparison asset. Rebuilding no longer draws a substitute aircraft.
RGBA8 DDS files include full mip chains and white transparent gutters. Font
glyphs come from the existing project font, rasterized with supersampling;
HUD and UFC stroke resources remain independent.

The background is a reconstructed neutral black surface. Blue compass/range
geometry is rasterized separately, so heading, range, contacts and selections
remain live. The stores frame comes from the screenshot while quantities,
selection and achieved thrust come from existing validated system owners.
Thrust converts the existing EFM newton publication to thousands of pounds
force; unavailable/stale fields withdraw the readout. Gauge sweep is an adopted
display convention, not an authenticated F119 instrument calibration.

## Controls and content

- MENU uses top key 1 on every format. Existing physical button connectors stay
  unchanged; labels and actions move together.
- A/A uses the reference bottom controls and left NCTR position. NCTR reports
  unavailable because there is no NCTR provider. A/A or A/G opens the remaining
  radar options. Numeric-looking bezel values include the degree glyph code so
  native parameter coercion cannot send a number to a `%s` text controller.
- Center TSD uses the circular tactical picture with DCLTR. DATA opens its
  options; ground DATA/MODES and selected VSR display their actual radar pages.
- Stores has WPN, DESG, GUN, PRE, DOOR, EXCM ARM and EXCM PROG in the pictured
  positions. WPN exposes existing store selection/programming. EXCM PROG opens
  the actual defensive programming page; neither labels nor screenshots create
  new weapon or ECM capabilities.
- DEF uses circular reference symbology and lower-right expendable counts.
  Its ECM label reports the implemented manual state instead of claiming AUTO.

## Verification and remaining differences

The focused suite passes 18 MFD tests and 9 VSR tests, including the existing
native interleave fixture. It covers input press/release, DATA ownership, supply
loss, source-icon coverage, texture/font registration, complete DDS mip chains,
thrust unit conversion and stale/nonfinite withdrawal. Changed cockpit Lua parses
with Lua 5.1. Luacheck 1.2.0 compares changed files with their HEAD baseline using
an explicit indicator-global allowlist. Existing legacy warnings remain.

`tools/render_mfd_reference.py` renders actual Lua declarations, DDS assets and
font glyphs with synthetic data. Its outputs are layout evidence, not DCS/VR
screenshots. Some older standalone typography/native-text tests cannot run in
this checkout because their `test_display_startup`/`cockpit_fixture` dependencies
are absent; their obsolete stroke-only expectations are not acceptance gates.

This is not a complete pixel-for-pixel recreation: source crops have limited
resolution, the exact source font/background texture is unavailable, and the
yellow SAM engagement circles need a qualified range provider. No fixed circle
has been painted in as a live threat envelope. A/G retains actual native video;
the screenshot's ground imagery is not baked into a display. Post-load DCS
appearance, filtering and bitmap-font behavior still require host observation.
Installation copies only this change's Lua/DDS files; a new DCS session is
needed to establish loaded identity. The running DCS process is not stopped.
