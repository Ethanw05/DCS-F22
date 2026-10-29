# Independent datalink ownership review

Reviewed the native common-terminal owner, PPLI input layout, Lua admission,
terminal status, tactical fusion and diagnostics after removal of the custom
F22IFDL1 protocol. NativeDatalink owns the radio, queue, native packing and
transmission. Lua consumes bounded snapshots and routes pilot selection; it has
no independent transmitter or radio service. Runtime source search found no
remaining F22IFDL or IFDL service. Native PPLI submissions are not delivery
acknowledgements, and receiver observation clocks remain explicitly unknown.

## Corrected findings

- Lua still required custom LINK=1 for flight-member PPLI, invalidating an entire
  common-terminal snapshot containing a wingman. Admission now requires LINK=2
  for every report and retains the friendly, self-reported PPLI requirements for
  flight membership. Retired custom-link rows and own-aircraft rows are rejected.
- A redundant native participants map copied PPLI friendliness into a newer
  surveillance report. This extended identity beyond the original PPLI lifetime.
  The map and copying are removed: canonical reports already distinguish PPLI
  from surveillance and retain their separate clocks. Fusion alone combines
  current identity evidence with independently received kinematics.

## Verification

- Four new `test_datalink_common_protocol.py` cases load the actual Lua receiver
  and tactical fusion. They cover a wingman plus independent surveillance,
  identity expiry despite newer surveillance, retired custom-link rejection,
  and invalid flight-membership claims.
- All 14 datalink and 34 fusion Lua tests pass.
- Native latency/capacity tests compile under MSVC `/W4 /WX /analyze` and pass
  CTest. The new independent-clock case uses PPLI receipt at t10, surveillance
  receipt at t35, then expires only PPLI at t36.01; surveillance stays unknown.
- The motion fixture now matches native LINK=2. Targeted diff whitespace checks
  pass. Luacheck 1.2.0 reports zero warnings for the actual Lua admission module
  with the repository DCS allowlist. No live DCS reception, delivery or native
  concurrent-callback test is claimed by these offline checks.

## Additional findings sent to integration owner

The reviewed RX bounds permit latitude +/-180 and longitude +/-360 despite
degree-valued fields and TX's +/-90 and +/-180 validation. Tightening malformed
RX input bounds is recommended. Terminal TX indication is published outside the
RX commit marker and briefly reset at callback entry, so the Lua status can read
a transient RX state during a healthy update. Integration should publish status
coherently while retaining explicit invalidation on early exits. The
Tactical_Identity header's statement that no native producer establishes flight
membership is stale. These observations describe the reviewed source; the
integration owner may subsequently resolve them.


## Integration resolution

The integration owner tightened native RX bounds to latitude +/-90 and longitude
+/-180, moved all terminal status fields inside the same receive commit, and
corrected the flight-membership comment. The actual native receive/update test
now rejects out-of-bounds coordinates and observes every status write inside
the in-progress commit before the final sequence.
