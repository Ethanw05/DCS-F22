# Three-channel native COM implementation

The retained inactive prototype at
`D:/Codex-F22-Overhaul-2026-10-25/comms-independent-review/snapshot` was used as a
research resource. Its old host guard, unchecked parameters, two-channel layout,
menu-only UI and unsafe PTT lease were not copied into the active path unchanged.
The original snapshot and independent review remain untouched.

The active implementation now provides three common DCS clear AM radios, native
receiver/audio paths, tuning and achieved-frequency readback, independent power
and achieved-volume readback, twenty local presets per radio, native intercom
selection, communications menu and hold-to-talk. Crypto, hopping, guard receiver,
FM and authenticated real-aircraft radio-count claims are not provided. Three
channels and the selected AM ranges are the requested mod configuration.

## Single ownership chain

| Work | Sole owner | Other participants |
| --- | --- | --- |
| Pilot intent, selected channel and presets | `COM_Controller.lua` | UFC and input bindings send commands |
| Coherent request publication | `COM_Controller.lua` | C++ checks status, commit, generation and age |
| Tuning, power, volume, selection and native PTT invocation | `NativeRadios.cpp` | Lua never calls runtime radio effectors |
| Received signals, transmitter and headset audio | Three factory-owned DCS `avDefaultLuaRadio` instances | Native activity advances the native receiver; no Lua RF model |
| Native intercom connection | Factory-owned DCS `avIntercomV2`, driven by the adapter | Generic Lua selection stub is not used |
| Display | `COM_UFC.lua` through the existing UFC | Consumes native achieved results; does not renew source age |

The old COM1 host-command179 route is removed from the UFC. Each menu press now
has one COM request and one native menu invocation. No private/custom radio
transport, synthetic received audio, duplicate Lua receiver or alternate PTT
service is installed. Native radio-navigation receivers remain separate
measurement owners: `NativeNavigation` supplies received TACAN/ILS; Lua NAV owns
route geometry, inertial estimates and guidance. Those are complementary stages.

Device IDs31/32/33 are COM1/2/3,34 intercom,35 controller. Existing IDs are unchanged.
The abandoned prototype's11200-series commands overlap existing MFD controls;
active COM commands instead use11460–11471. Internal numeric selection11460 is
separate from physical Select COM1/2/3 switches11469/11470/11471. Physical switches
use bounded device35 decoding and explicit press/release latches. SavedGames
bindings are unchanged. The obsolete IFDL10918 row was removed from both default
input profiles at root's request;10917 is labeled Link16 - On / Off.

## Native qualification

All current disassembly was read through IDA MCP; raw responses and metadata are
in `F22-Build/parity-20261029/navigation/ida`. No original database was changed.

| Module | Current image guard | SHA-256 |
| --- | --- | --- |
| CockpitBase | timestamp6adbad09, size68e000 | fb0a09be70627c7790dea1527cedfee43082bb8b112484d5c85be1d99d33de95 |
| wRadio | timestamp6ad874c1, size153000 | 8592f9482828de36e6b0db016b2ccd11f90d40dc4862e673dd62a1f87bda89fe |

`NativeRadiosHost.h` owns these COM-specific facts. Updating a navigation profile
cannot silently admit a new radio private ABI. Bindings use exact exported names;
primary radio type/RTTI, electrical-subobject vtable, current context and initialized
communicator/transmitter are required before class-specific effects. Live module
identity is checked before native calls. Missing optional VoIP support leaves
native tuning/receive available and PTT unavailable.

Important current-source facts:

- The common radio factory registration and0x4c0 allocation are present.
  `DynamicBaseRadio::post_initialize` connects received audio to its own regulator
  and HEADPHONES. Its volume getter reads that regulator, not a request parameter.
- `avBaseRadio::update` requires the native electrical and damage gates. The old
  candidate only toggled its communicator and omitted this receiver-power gate.
  The active adapter uses qualified `set/getElecPower` on the avBasicElectric
  subobject at radio+184 and `checkRadioDevices` to respect damage. The constructor
  config schedules native activity every20ms; there is no Lua receiver update.
- Generic intercom Lua `set_communicator` dispatches to a no-op; its setup method
  returns true without selecting. The active exported setter writes the connection
  through implementation+152/+8. Readback at intercom+160 is a native connection,
  not proof of on-air audio.
- Native `pushToTalk` opens the DCS communications menu. Microphone intent uses
  the separate native VoIP API. Its start wrapper returns mapping-found, even if
  internal transmission fails. Stop is global and ignores the requested index.
  None of these returns is displayed as confirmed microphone delivery.

## PTT lifetime and failure behavior

An accepted edge requires a current complete request, unique bounded mapping for
all three owned native radios, an on/tuned selected radio and an empty global
VoIP slot. A held input cannot start on initialization, power restoration, retune,
selection change or recovery without release. The adapter stages its attempt
before permission/start side effects, including exception cleanup.

The adapter retains one native reference to the exact created `wMessage` using
the current native reference-count contract. The matching wRadio scalar deleting
destructor is qualified before this capability is admitted. Keeping the reference
prevents address reuse from masquerading as the same message. Global stop requires
that exact retained token still be global and a current qualified unique native
mapping. A foreign replacement token is never stopped.

Cleanup authority is deliberately independent of new-command authority: a
controller generation change, parameter epoch loss or reset must still close the
exact old owned global message. Cleanup never reads stale parameter handles.
If mapping/host availability prevents safe closure, the retained lease is
quarantined, current owned radios are powered down, and further starts are
inhibited. Recovery first reconciles that retained message. Reset does not forget
unresolved native ownership. Unknown side effects from a faulting start with an
unretained nonempty global slot remain quarantined rather than guessed away.

Requests/results use even commit sequences, controller/native constructor
generations and original model timestamps. Missing/failed/nonfinite conversions,
odd or torn commits, clock rewind, old generations and exhausted counters retire
authority. Repeated callbacks do not create another start or menu event. Numeric
entry displays wait for a newer achieved native frequency; power/volume captions
also use readbacks. Source loss and invalid numeric values produce unavailable
labels rather than stale data or unsafe native formatting.

## Pilot flow

Use existing ICP COM1 or COM2. Option1 enters frequency in kHz (for example305000),
using the existing digits and same-option submission. Option2 toggles power;
option3 enters volume0–100. Option5 opens menu/presets. On that page option1 opens
the selected radio's DCS menu, option2 cycles through all three radios, options3/4
recall/save preset1–20, and option5 returns. There are default binding entries for
selected-radio menu, next radio, each radio selection and COM Push-to-Talk (hold).
Bindings are unassigned; existing user key assignments are preserved.

## Verification and limitations

`verify_com.py` runs26 actual Lua-owner cases, compiles14 changed/new Lua runtime
files, compares pinned Luacheck1.2.0 with baselinea9de889, verifies24 callable
CockpitBase exports used by the adapter and records exact source hashes.
`COM-RESULTS.json`, `COM-LUA-TESTS.txt`, `COM-LINT.txt` and
`COM-NATIVE-BINDINGS.json` live outside the repository under the lane evidence path.
The native adapter test compiles with MSVC `/W4 /WX /analyze` and passes as
`replacement_native_comms`. [Independent review](../flight/COM_REVIEW.md) confirmed
the physical routing fix and rebuilt the current native target independently.

Reproduce Lua/lint/profile checks with `.venv/Scripts/python.exe
 docs/overhaul/parity-20261029/navigation/verify_com.py`.
Add `--native-build <combined-build-directory>` to rebuild and run only the native
COM target. Root owns the combined DLL build, integration, commit and installation.

These tests exercise the actual adapter under a fake native host: three-channel
tuning/volume, native electrical/damage gates, once-only action, foreign-message
replacement, lifecycle/parameter/host changes, mapping quarantine recovery,
side-effecting start exceptions, retune while keyed, missing/torn parameters and
teardown. They do not establish real native object construction, audible reception,
independent volume in the headset, microphone delivery, or observed callback
concurrency. Actual DCS acceptance still needs those checks plus focus/controller
loss and full/active pause. A model-time lease cannot expire while every model
callback is stopped; no unsafe cross-thread watchdog was added. No DCS process was
operated by this lane.

## Coding-standard exceptions

All recurring loops are bounded by three channels; preset storage is bounded by
20 entries per channel. Parameter handles are prebound at explicit initialization,
not allocated/looked up on recurring updates. Native dynamic allocation is limited
to host-owned factory initialization and the native one-message PTT action.
Project-owned callback state uses fixed arrays. Retained native-message ownership
uses the matched native destructor; no project allocator frees native storage.

After splitting initialization, admission and operation, every new native function
is below60 statement/declaration lines. Lizard1.17.31 still reports complexity over15
for fixed binding/admission/publication predicates and bounded dispatchers:
`bind_exports`23, `resolve`17, `read_request`24, `publish`37, `admit`17,
`operate`18, `RadioRequests::valid`24; Lua `fresh`18, `SetCommand`35,
`update`45 and `COM_UFC.snapshot`26. These are explicit exceptions for conjunctions
of independently checked fields/statuses and a fixed twelve-command dispatcher,
not unbounded state machines. Splitting each validity conjunction into wrappers
would obscure the complete snapshot contract. The independent review and tests
cover the consequential accepted/rejected paths; no exhaustive branch-coverage or
native scheduling proof is claimed. Uncovered real host qualification is listed
above, rather than hidden behind the mock suite.

## 30 October live frequency qualification correction

The 021701 all-systems flight exposed an incorrect exact-grid assumption in the
adapter: native `get_tuned_frequency` returned 305000461, 127500831 and 251000690
Hz at default nominal settings; tuning COM1 to 306 MHz returned 306000011 Hz.
Fresh native packets consequently set READBACK_VALID=0, the UFC showed FREQ --- /
NO RESPONSE, and the same exact equality prevented PTT eligibility. This was an
aircraft runtime defect; the live diagnostic correctly failed.

COM_Radio_Config now explicitly declares `frequency_accuracy=1000.0` Hz. This
DCS receiver policy uses the installed primary example
`D:/DCS/Mods/aircraft/TF-51D/Cockpit/Scripts/HomingAdapter_AN_ARA8/AN_ARA8_params.lua`.
The installed FA-18C ARC_210_UHF1.lua also declares this common receiver setting
(40 Hz). The chosen1000 Hz retains the observed default accuracy envelope; it is
not an authenticated F-22 oscillator parameter. It is4% of the25 kHz channel
spacing and cannot admit a neighboring channel.

`F22_COMn_TUNED_HZ` remains unmodified raw physical frequency.
`F22_COMn_NOMINAL_HZ` is independently read from the already-qualified native
`get_set_frequency` export, not copied from Lua intent. READBACK_VALID requires a
valid nominal channel, finite physical frequency within1000 Hz, stable native
nominal readback and valid volume. The UI validates both observations and shows
the nominal pilot channel only with that qualification. PTT uses the same
nominal/physical predicate, plus the existing requested-channel identity,
power, unique ownership and exact-message lease gates. Changed nominal settings
with an old receiver frequency remain unavailable until native tuning completes.

Native adapter tests cover recorded offsets, both tolerance boundaries, adjacent
channels, malformed nominal values, delayed tuning and actual PTT lease acquisition
with detuned RF. Lua/controller/UFC and persisted-evidence report tests keep
nominal and raw observations separate. The old failed flight is not reclassified;
a rebuilt DLL and the changed Lua files require a new live acceptance run.
