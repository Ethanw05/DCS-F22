# Native IFF integration — 29 October 2026

The former schema-1 unavailable provider has been replaced by a complete
control, native query/registration, result-admission and pilot-indication chain.
`NativeIFF` is the only native action owner. The existing AESA cockpit callback
invokes it; no second cockpit timer, scene enumeration, native radar, responder
service instance, renderer or global shutdown is created. `NativeIFFCore` is
the bounded state machine used by that same owner, not another runtime service.

Lua `IFF_Provider` only writes committed intent and reads native results.
`Radar_IFF` preserves AUTO, manual and LOS intent, applies only matched native
positive replies to uniquely associated owned AESA tracks, and publishes
active/pending/unavailable status. Unknown, absent, disabled and mismatched
native replies never imply hostile. Current radar source generation, request,
physical generation, native context and independent clocks are checked.
Identity source time stays explicitly unknown: native query receipt cannot
create an original observation timestamp. Existing independent coalition
metadata/friendly protection is kept distinct.

The transponder requests ON by default and registers only with valid native
ownship identity and current physical electrical power. The existing UFC IFF
page retains AUTO/SCAN/LOS and adds XPDR intent toggle and separate achieved
status. This routes the existing RWR-system command 11130, without binding-ID
changes. `Identification_State` now supplies intent and native status only;
the previous simulated reply counter is removed. Command 11132 cannot invent
an incoming interrogation, and emergency intent cannot claim an unsupported
native emergency-code effect. The shared service exposes neither event.

`NativeContactIdentity` remains the independent user-selected RWR coalition
metadata adapter. It writes `F22_RWR_META_*` for receiver-observed IDs and does
not query/register IFF or join its IDs to radar tracks. `NativeAesaRadar` still
owns the modeled AESA and its shared scene adapter; IFF receives only bounded,
uniquely associated measured candidates from that owner. Its IFF binding revalidation fails closed on old epochs, duplicate hosts and
stale consent. The unused generation-qualified Link 16 host lookup was removed
after the custom transport was retired.

## Native evidence and limits

The source derives from the collected standalone proposal in
`docs/overhaul/chat4-weapons-ew/iff-joined-source.patch`, with current-host
research in the accompanying implementation/requalification records. It uses
shared CockpitBase/WorldGeneral/World exports and version/signature-checked
private service methods; it never loads an aircraft module.

On 29 October, current IDA MCP WorldGeneral restored database SHA256
`2ecc3945e15e371bb20e9a52000652aac8d28e74f036865382361891f070556b`
returned query RVA 11DF80. Its 230 bytes have SHA256
`8a3500f7ffe26cd156bb39d82788ae8f751d46db338bfa2a3068a838b9f04c59`,
matching the prior researched leaf. New independent Unicorn 2.1.4 experiments
executed those exact bytes 34 times: missing entry 0, matching mask 1,
disabled/nonmatching 2, special bit4 path 3; target suffix is modulo 100;
the returned output pointer and eight-byte write boundary are checked. Only
status 1 is promoted to friendly. The own code mask is derived from ownship's
native configuration, never from the queried target's coalition.

The installed WorldGeneral file SHA256 is
`83d36b10205234da58b4a98dd06f75a84d6f3e13826d0a123e482eb53a7b8265`.
Its PE timestamp 6ADBACE0 and image size 127B000 match the guarded profile.
The query, registration, instance and service-table RVAs are in sections with
no file-backed bytes, so a disk-file plaintext comparison is impossible.
The restored research image is not the installed whole-file identity. Live
signature and service-table checks remain required; no DCS process was run
by this verification lane.

## Teardown and adversarial verification

Parameter-thread retirement calls `reset`, which atomically revokes consent;
only the existing cockpit owner callback/final-release path calls native
cleanup. A failed cleanup acknowledgement remains pending across initialization
and source-epoch changes. An unexpected new current aircraft cannot erase an
unresolved old registration or mutate a potentially reused object ID: IFF
becomes unavailable until the old owner can be safely retired or the shared
service is replaced. This is a deliberate safe boundary, not a claim that
all DCS re-slot destruction orders have been observed. Correct owner-thread
final release before current-aircraft replacement remains a live acceptance
requirement. No global service stop/destructor is used.

Native publication captures its lifecycle epoch and checks it again before
commit. An epoch change during writes leaves an odd, inadmissible packet;
old results cannot be relabeled with a new context. Queries also recheck
source binding and native ownership after the call before retaining a reply.

`tests/native/iff_owner.cpp` invokes the actual adapter/core with independent
native and parameter ports. It exercises calling convention/output guards,
positive/nonpositive replies, four-query cadence and round-robin progress,
LOS selection, lost binding, power loss, in-flight cancellation, cross-thread
reset with owner-thread cleanup, failed cleanup retries, changed-own-ID
quarantine, invalid pose/heartbeat/control and publication-epoch races.
`radar_packet_admission.cpp` exercises actual binding/frame exports including
high uint32 IDs, duplicate hosts, old generations and stale consent.

The replacement Lua provider/radar tests exercise actual source owners,
current/invalid/torn packets, separate spawn/World clocks, pending controls,
eight-second manual expiry, request/source matching, identity retirement,
independent fusion protection, PMFD labels and UFC transponder routing.
`verify_iff.py` builds both native targets with MSVC `/W4 /WX /analyze`, runs
these and adjacent identity/datalink/CM checks, compiles eight Lua 5.1 sources
and compares pinned Luacheck 1.2.0 findings against the existing baseline.
`iff_query_probe.py` reproduces current captured-leaf experiments. Logs,
source hashes, raw MCP results and compiler outputs are external under
`F22-Build/parity-20261029/radar`; the parent performs combined build and
installation. These checks establish software behavior and bounded native
call contracts, not installed-host, multiplayer or flight verification.
