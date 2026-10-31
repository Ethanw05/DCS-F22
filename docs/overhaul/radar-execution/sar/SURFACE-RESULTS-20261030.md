# Separate SAR image surface: current-host evidence

The optional calibration diagnostic displays two distinct owned 256×256 RGBA8
textures in the center radar page on DCS 2.9.31.29434. This qualifies a 2D image
publication seam, **not operational SAR**. The diagnostic is off by default.

`F22-All-Systems-20261030-200410` passed initial native binding and a change to
the approach aircraft in the same mission. Two uploads created the two native
resources; the new cockpit caused exactly two additional material bindings
without another upload. Disabling the diagnostic acknowledged the graphics
observer off and ordinary MAP ready. The screenshots at 20:04:34, 20:04:36 and
20:04:59 show both distinct gradients and the upper-left green orientation
marker, including after the cockpit change. The role-selection overlay remains
open in these captures but does not cover the radar display. The user also
independently reported the initial rainbow and upper-left rectangle.

Loaded DLL identity was read from process 46032 and matched the installed
export: source `647749865318bd334c5f45c4618edfe8694822b399cc7e654964cf0ec09b53c8`,
cache `37120fca9a945745028aaec404aeaea50eeb70bc8ccc5984aa33ec6a9c40b4d3`,
MSVC 19.51.36252.0 Release C++23. Subsequent source changes require their own
build/installation and live qualification; this identity describes this run.
Full reports/screenshots remain in the normal Saved Games DCS Logs/ScreenShots.
Installation receipts and analysis outputs are under the external
`F22-Build/sar-phase-20261030` directory. All 78 protected audio/control files
matched before and after installation.

## Binding details established by IDA MCP and the live test

- `CockpitBase!find_material` returns a temporary counted material reference.
  The adapter releases it in the same call and retains no cockpit pointer.
- The cockpit material's custom-interface slot 10 is GraphicsVista RVA
  `0x164A0`, not the generic exported setter at `0x130E0`. The wrapper uses
  `0x165F0` and `MaterialBase::SetRenderTexture` (`0x1A4B0`) to notify the
  renderer of an initialized material's texture change. Calling the verified
  virtual method preserves that behavior.
- A hidden material initializes lazily. The first diagnostic timed out while
  waiting for both materials before ever displaying bank 1. The corrected
  diagnostic shows both banks, then requires each material's texture vector
  to contain its corresponding native texture owner. Displaying the first
  calibration pattern alone was not enough to pass this check.
- Engine-native texture references and acquired D3D11 interfaces have separate
  ownership. Graphics shutdown releases the D3D interfaces followed by the
  native references using the matched backend destructor. The callback registry
  remains borrowed process-lifetime storage with the DLL pinned.
- Renderer shutdown disables further use until process restart. Device identity
  changes also fail closed. Neither device replacement nor VR is qualified.

## Coding-standard scope

`SarGraphics` is isolated behind exact current-host profile checks and the
existing frame callback owner. The shader pipeline and ordinary `mfd8` resource
are not changed. No recurring allocation, disk I/O, waits, or log calls occur in
steady display work. CPU calibration storage is fixed at 524,288 bytes; two
native GPU images require 524,288 bytes of pixel storage plus driver metadata.

Controlled initialization exception to the callback allocation rule:
`initialize_surfaces` creates exactly two resources and uploads each exactly
once on the qualified active render thread; binding initializes two host
materials per cockpit generation. Host graphics creation cannot safely run on
the simulation worker. These operations are gated to the opt-in diagnostic,
bounded, and covered by initial/reslot native identity and screenshot evidence.
Production resource warm-up, device reset, graceful renderer teardown and VR
remain separate acceptance work.

MSVC `/W4 /WX /analyze` checks the adapter and actual observer fixture; Lua 5.1
with Luacheck 1.2.0 checks the diagnostic/host changes against the recorded
baseline. Offline observer tests exercise inactive/wrong-thread dispatch,
concurrent bounded publication, truncation, disable, and shutdown rejection.
Those software tests do not simulate a D3D driver or prove GPU resource lifetime.
