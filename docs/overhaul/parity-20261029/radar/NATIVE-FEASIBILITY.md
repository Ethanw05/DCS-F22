# Native parity boundaries — 29 October 2026

This records actual current IDA MCP findings, not working runtime features.
Raw JSON is retained outside the checkout in
`F22-Build/parity-20261029/radar`. No DCS process was launched for these checks.

## Standard native Link 16 air-track transmission

Current wRadio `packAirTrack` at RVA 89EB0 and `unpackAirTrack` at RVA 8BB10
establish the DataAirTrack layout. In addition to actual kinematics/object ID,
they copy four signed numeric fields at offsets 56/60/64/68 to parser indices
169/49/50/51. `initIndexes_J3_2` at RVA 88DA0 establishes their wire order; it
contains no value dictionary or recipient interpretation. The existing local
receiver does not consume those identity/classification fields. Its successful
round trip therefore cannot prove that zero means unknown to another aircraft.

Current wRadio local types expose no enum definition for these values. The
exported `getAirPlatform(wsType)` and `getAirSpecificType(MovingObject*)` expose
type conversion tables but do not identify the four fields. Current protected
FA18C/Flight disk images have no available receiving function body in their
new databases. The prior collected Hornet body at RVA 5B61C0 used an unpacked
image whose original path is absent on this machine. The exact missing proof
is the recipient conversion/branch or a native sender initialization showing
safe unknown/unspecified values for all four fields. No coalition/world-truth
substitution or guessed enum values are introduced by this radar lane.

Evidence: `airtrack-indexes.json`, `air-platform.json`, `air-specific.json`,
`local-types-13338.json`, `hornet-airtrack-import-xrefs.json`,
`flight-metadata.json` and the collected native datalink research.
The parent owns the single standard native transport implementation.

## Dynamic radar cross-section

WorldGeneral's current restored database exposes `get_bay_RCS` at RVA 56ED0
and `get_pylon_RCS` at RVA 56EF0: scalar fields at extension offsets 72 and 76.
`Aircraft_Descriptor::read` loads optional aircraft Lua keys `bay_RCS` and
`pylon_RCS` into these same fields. The extension constructor at RVA C0720
initializes bay to 0.5 and pylon to 0.0. Installed F-16C and FA-18A definitions
set `pylon_RCS` to 0.04 and 0.05 respectively. These are DCS data examples,
not F-22 measurements or proof of how Flight applies them.

The F-22 descriptor currently has static `RCS=0.0001`. No qualified runtime
caller was recovered that proves whether bay/pylon values add, multiply or
replace that value, or how door state, occupied station, jettison and external
pylon visibility enter the calculation. The protected current Flight image
cannot supply that caller from its disk bytes. Adding an unqualified number
would not establish dynamic behavior. A native setter or another simulated
RCS owner is neither needed nor added before that consumer is established.

Evidence: `bayrcs.json`, `pylonrcs.json`, `descriptor-extension-defaults.json`,
`aircraft-descriptor-read.json`, `bayrcs-xrefs.json` and `flight-rcs-imports.json`.

## Outgoing LPI behavior

CockpitBase `c_mark_radar_emitter_active` at RVA 4F3B30 reads current ownship
and sets/resets MovingObject flag 2. Its ABI takes one boolean; it supplies
no waveform, power, directional gain or enemy RWR detection-probability input.
This is the existing native emitter owner used by the AESA callback.

Declaring that a transmitting radar is inactive would hide its actual emission
state rather than implement an LPI model. Receiver-side signal/noise changes
cannot establish another aircraft's RWR behavior. An outgoing emission model
and its native receiver interpretation remain required before a functional
LPI mode can be claimed. Evidence: `emitter-active.json`.

## Coherent SAR image resource

Current dx11backend DLL SHA256
`d19d5125939b1d81ffabb042b4d08af93fc70525fe5aa10a7c7252dee6884976`
is available through a new external IDA database. `createRenderTarget` at RVA
14650 delegates to the texture manager at renderer offset 88. Its internal
creator at RVA 38ED0 copies at least 44 descriptor bytes plus the string
pointer at offset 48, branches on the descriptor word at offset 32, and
returns a native intrusive texture reference. `getRenderTargetInternal` at
RVA 162B0 searches named current resources then the texture manager. Reference
ownership uses atomic count at texture offset 8 and native release vtable
slot 15, so the result cannot be treated as a raw ID3D11Texture2D pointer or
freed with an unrelated allocator.

This narrows the resource ABI but does not yet qualify descriptor field
semantics, actual cockpit material registration, a render-thread publication
callback, device replacement, VR lifetime, or paired raw scene radiance/depth
capture. The previous SAR implementation route remains the dependency order:
owned named image surface first, same-pass scene/depth/visibility second,
then typed coherent pulse grants from the existing AESA and immutable image
publication/designation. Existing MAP/DBS pixels are not coherent pulse data.
No partial SAR toggle, competing renderer or unsafe resource adapter is added.

Evidence: `dx11-metadata.json`, `dx11-create-target.json`,
`dx11-create-target-owner.json`, `dx11-get-target.json`, and
[the SAR implementation route](../../radar-execution/sar/IMPLEMENTATION.md).
