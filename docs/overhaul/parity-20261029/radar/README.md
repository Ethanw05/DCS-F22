# Radar parity work — 29 October 2026

Subsequent [GMT live convoy fix and evidence](GMT-LIVE-20261030.md): slow-road
search admission corrected and original/slow convoy designation holds tested
inside DCS on 30 October.

Subsequent installed [research-backed scheduler update](../../research-20261029/README.md):
search changes apply at dwell boundaries, and unreachable priority tracks no
longer block reachable priority/maintenance work. Its evidence and flight-test
procedure supplement the original integration record below.

The completed change extends selectable A/A search to 210 and 260 nautical
miles. The saved range controls, Lua search admission, native control/cue
validation, priority track revisit, donor search cue, STT contract and HUD
target readback now accept the same extent. Existing 5–160 nm choices and ACM
volumes remain available. Ground ranges and weapon flight-time limits are
unchanged.

This is a search/display extent, not an assertion that an APG-77 detects a
particular target at 260 nm. The existing estimated receiver, inverse-fourth
power detection law, signal threshold, RCS clamp, dwell scheduling, visibility
checks and weapon envelopes are unchanged. The long-range native transport
fixture deliberately increases its own reference sensitivity to isolate range
gates; that fixture policy is never installed into the aircraft.

## SAM workflow

The SAM control on A/A bezel 10 now selects an explicitly adopted mod policy:
first designate retains one selected measured target for priority revisits
while search continues, and a second designation requests STT. The explicit
STT command still requests STT directly. Changing the selected target removes
the previous designation, secondary selection is unavailable in SAM, and
undesignate returns to the selected SAM search. Source-generation changes,
power loss and SIL retire measurement authority through the existing owners.
Saved TMS/TDC designation and TMS undesignate reach this same workflow. A
new regression also closes an acquisition-cancel race: cancellation now
clears the actual acquisition owner even before its next ACQ publication.

SAM uses the existing shared-array native scheduling and measured target
bindings. A soft SAM designation cannot publish the TWS weapon target or a
native flight-control lock. The owner round-trip test requires both an actual
priority revisit and discovery of a new background target before requesting
STT, then checks cancellation, epoch replacement and power withdrawal. This
is an implemented simulation workflow, not a claim about an authenticated
F-22 production mode contract or waveform.

## Verification

`tests/native/radar_range.cpp` checks 210/260 nm control admission, measured
target maintenance after the pilot selects a shorter search scale, independent
signal and search-volume boundaries, invalid ranges, donor-cued RF collection
and SIL withdrawal. `test_radar_range_parity.py` exercises the actual saved
controls, native control publication, TWS-to-HUD target display, STT age/range
admission and donor-to-search path without granting donor weapon authority.
Donor source IDs now preserve the full native unsigned 32-bit domain through
the search-cue consumer; malformed/fractional/zero IDs still withdraw the cue.

The existing interleave round trip exercises actual Lua controls, native
control admission/model/publication, and Lua tactical consumption. It confirms
new A/A targets can enter after switching to A/G while the A/A page stays
closed, and checks power/SIL and source-generation retirement. The environment
and parameter storage are explicit test ports, not DCS flight observations.

The reproducible `verify.py` stores source identities, compiler/lint output and
test logs in `F22-Build/parity-20261029/radar`. The parent integrates the CMake
fragment and installs a matching DLL/Lua closure. This lane does not operate
DCS or claim installation/loaded identity independently.

## Remaining parity distinctions

| Capability | Current source evidence and remaining work |
| --- | --- |
| RWS/TWS/STT and ACM | Existing implemented workflows. New range choices are available through the same controls. |
| At least ten track files | Native bounded storage is 64 tracks; ten priority slots share one array with routine maintenance and discovery. This does not guarantee ten high-quality tracks for arbitrary signal/load conditions. |
| SAM | Complete adopted search-plus-single-priority workflow described above; first/second designation and return-to-search use the actual owning chain. |
| VSR | Adopted closure-versus-azimuth scope, velocity cursor/scales and fresh native acquisition are implemented; see [VSR.md](VSR.md) for evidence and model limits. |
| Ground mapping/GMT/SEA/DBS | Existing source and target-transfer tests retained. Range scales are mode-specific. Ground imagery still needs actual DCS presentation checks. |
| Coherent SAR | Standalone coherent core and scene-input algorithms exist, but there is no operational scene-to-owned-image-to-cockpit chain. See the existing implementation route below. |
| LPI / invisible to enemy RWR | No qualified outgoing emission/signature interface establishes this behavior. Receiver-side noise/signal calculations cannot establish how another aircraft's RWR sees our radar. |
| IFF / datalink | Native IFF owner/consumer implementation is described in [IFF.md](IFF.md). The parent owns datalink; IFF candidates and revalidation require the current radar source generation. |

## Sources and limits

- The collected [SAR implementation route](../../radar-execution/sar/IMPLEMENTATION.md)
  identifies the missing paired depth/radiance/visibility capture and named
  cockpit image surface, native ownership, render-phase synchronization and
  device-reset/VR requirements. A tested CPU core or existing MAP/DBS pixels
  cannot close these native contracts.
- The collected [interleave record](../../radar-execution/interleave/README.md)
  and current owning sources establish the existing shared-array software path;
  its native/Lua round trip is rerun against the changed code.
- The collected [tactical radar evidence](../../../resources/research/TACTICAL_HUD_RADAR_EVIDENCE.md)
  distinguishes public mode names from authenticated F-22 implementations.
- Northrop Grumman's [14 February 2008 demonstration announcement](https://investor.northropgrumman.com/news-releases/news-release-details/northrop-grumman-completes-successful-demonstration-new),
  reread on 29 October 2026, establishes high-resolution in-flight SAR test-bed
  demonstration and identifies SAR among APG-77(V)1 A/G additions. It supplies
  no mod texture API, production waveform, 260 nm detection calibration, or
  implementation of the other mod's advertised operating modes.

No HMD/NVG work, cockpit styling change, input-ID migration, or native weapon
flight-time domain extension is included.
