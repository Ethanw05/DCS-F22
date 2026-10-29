# Runtime ownership

The parity work follows the user's explicit requirement that C++ and Lua must
not run competing services. Language alone does not establish authority:
commands, measured snapshots, controllers and displays have different roles.

| System | Sole state/action authority | Other layers |
| --- | --- | --- |
| Flight controls/effectors | Native physical update and `FlightControl` | Lua reads physical publication for FCS indications |
| Automatic terrain recovery | Native `GcasController` arbitrates AP/manual inputs before physical actuators | Lua `Terrain_Escape` predicts terrain once; `GCAS_Terrain` publishes the original evidence, never actuator commands |
| Navigation | Lua navigation computer owns routes, designations, alignment/solution and guidance requests | Native navigation adapters supply host measurements/conversions; native AP executes accepted guidance |
| Radar | Owned native AESA/ground models and their scene adapters produce measurements, associations and filtered velocity | Lua maps native IDs to pilot files and owns modes/displays; the legacy anonymous association and velocity-estimation fallback is removed |
| IFF | `NativeIFF` alone calls the shared registration/query service | Lua publishes intent and consumes native outcomes; synthetic replies are removed |
| Passive identity metadata | `NativeContactIdentity` maps already-received RWR IDs to explicitly simulated coalition metadata | It never calls IFF or supplies native query acknowledgements; fusion retains separate provenance |
| Datalink | `NativeDatalink` owns one terminal, receive queue and native DCS protocol | Lua requests enable and consumes reports; the custom protocol and its controls are removed |
| Countermeasures | One `EW_Dispenser` runner and existing direct-single cancellation path in `EW_System` | Native MWS supplies evidence; `CM_Threat_Events` admits/deduplicates episodes but cannot dispense; native inventory acknowledges effects |
| Optical missile warning | Native MWS owns scan cadence and approach classification | Lua retains original-age warning memory, presentation and audio; the native factory device has no second scan timer or connected notification output |
| Voice radios | `NativeRadios` applies intent to factory-owned common DCS devices | Lua owns UI/requests; DCS owns actual signal/audio/VoIP; one checked message lease controls PTT |

The distinction between a physical measurement and a controller matters:
native ownship coordinates are not a second navigation computer, and terrain
prediction is not a second recovery controller. Sensor fusion has one joining
owner and keeps the provenance of independent observations.

Verification includes stale-generation/reset tests, single-protocol tests,
automatic/manual countermeasure cancellation boundaries, actual Lua-to-DLL
terrain recovery with AP-command competition, and native IFF/radio lifecycle
ports. These exercise software ownership; they do not establish scheduling or
RF/audio outcomes in an unobserved DCS session.
