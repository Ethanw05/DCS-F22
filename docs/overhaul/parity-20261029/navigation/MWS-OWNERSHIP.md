# Bounded MWS/EW ownership review

29 October 2026: no competing active sensor, warning classifier, or physical
countermeasure owner found in the inspected chain. No runtime changes made.

| Stage | Sole owner and boundary |
| --- | --- |
| Optical observations | `RAPTOR.cpp` calls `NativeMWS::update`; it invokes the single factory `avMLWS` detector. `MWS_Native.lua` configures eyes and has no scan activity. |
| Threat decision | `NativeMWS.cpp` feeds native-confirmed optical contacts into `MawsThreat::Core`. Native visibility/angular-stability confirmation precedes this approach/hold/pass decision; Lua does not repeat its kinematic calculation. |
| Packet admission | `MWS_Snapshot.lua` validates schema, sequence, epoch, timestamps and original evidence. It cannot manufacture a contact or renew its observation. |
| Warning presentation | `MWS_Computer.lua` retains bounded original-age warning memory. `MWS_System.lua` publishes display/bearing state and owns the optical approach sound. Coast does not assert a current alert. |
| Automatic CM admission | `CM_Threat_Events.lua` consumes the same packet and admits fresh decision4 episodes once. Decision5 hold, stale evidence and diagnostic command alone cannot create an event. It calls the existing runner, never a native dispenser. |
| Physical CM commands | One `EW_System.lua` owns its `EW_Dispenser.lua` instance. Programmed releases use that runner; direct singles first stop programmed work. Native inventory changes acknowledge effects. No C++ release path was found. |
| ECM | `EW_System.lua` owns `set_ECM_status`; `NativeAesaRadar.cpp` samples borrowed native ECM state and receiver propagation, without requesting emission or constructing another jammer. |

RF and optical warnings remain independent observations. The RWR cannot renew an
optical contact. `Pilot_Warning_System.lua` consumes missile-warning state to
arbitrate lower-priority warnings; it does not create another optical warning
sound or release countermeasures.

Fresh read-only IDA MCP evidence from current CockpitBase resolves the native
default-device concerns:

- `avSimpleWeaponSystem::initialize` at `0x180361d70` does not subscribe commands
  357, 358 or 136. Its `SetCommand` at `0x1803614c0` falls through to
  `avLuaDevice::SetCommand` for those IDs; `Weapon_Native.lua` defines no such
  callback. Thus this native device does not duplicate the EW listener effects.
- `avMLWS` constructor `0x180422cd0` and initializer `0x1804247f0` do not create a
  scan activity. The configured Lua file also creates none.
- `avMLWS::update` at `0x180425330` and `update_existing_contacts` at
  `0x180425420` preserve native visibility/confirmation before custom approach
  assessment. `NativeMWS` explicitly rejects the visibility-bypassing
  single-search flag.
- Native `notify` at `0x180424ee0` needs a message-device pointer at offset 1168.
  The constructor initializes it to zero and our device factory supplies no
  connector. The configured message table is also all zero. This dormant native
  notification support is not another active audio authority.

Raw MCP responses, metadata and test output are preserved externally under
`F22-Build/parity-20261029/navigation/mws-ownership/`. The existing actual-owner
Lua suites `test_mws_reaction`, `test_threat_warning_presentation`,
`test_cm_native_events` and `test_cm_lifecycle` pass all 34 tests. They exercise
audio arbitration, RF/optical separation, source expiry/torn reads, consent,
deduplication, manual-program preservation and native count acknowledgement.
Tests ran with repository Python and unittest; pytest is not installed.

This is a bounded ownership/source review, not live DCS acceptance or an
authentication of AN/AAR-56/ALE-52 parameters. Native visibility and observed
countermeasure/audio behavior still require the user's simulator run. Existing
NativeMWS allocation/complexity exceptions remain outside this review.
