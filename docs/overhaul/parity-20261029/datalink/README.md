# Datalink transmission and ownership

`NativeDatalink` owns one native terminal, radio, receive queue and transmission
schedule. Lua requests terminal enable, consumes coherent reports and draws the
awareness picture. It neither constructs another radio nor transmits packets.

The current host adds standard native air PPLI transmission once per second,
with one terminal enable control. Native position and velocity come from ownship;
the shared map conversion supplies latitude/longitude. The exported wRadio
packer produces the payload, and the existing common terminal submits it.
This is a DCS interoperability implementation, not Link 16 RF/crypto emulation.

Existing native PPLI, air-track and fighter-extension reception remains. The
custom `F22IFDL1` protocol, its serializer/parser, five-Hz scheduler, enable
parameter, command10918, default bindings and IFDL labels are removed. There
is no parallel transport or fallback protocol. Native reports retain unknown
original observation time; receipt is never relabeled an observation.

## Current native evidence

The IDA MCP `wRadio-current.i64` supplies the following current implementation
addresses (image base `180000000`):

| Function | RVA | Verified contract |
| --- | --- | --- |
| `msgPacker::packAirPPLI` | `89A80` | 96-byte input; native string output; result1 on packed message |
| `msgPacker::unpackAirPPLI` | `8B7D0` | Inverse kinematic prefix and object-ID offsets |
| `wDatalinkCommunicator::send_msg` | `382C0` | Constructs an owned message before submitting it |
| `wMessageDatalink` sender/payload constructor | `40EE0` | Copies source ID, flag117 and native string at120 |

The installed wRadio SHA256 is
`8592f9482828de36e6b0db016b2ccd11f90d40dc4862e673dd62a1f87bda89fe`,
timestamp `6ad874c1`, image size `153000`. PPLI input assembly independently
confirms doubles at offsets0/8/16/24/32, uint32 object ID40, callsign56,
number64, field139 at72, field6 at80 and track number88. `Link16Message.h`
asserts these offsets. Native output uses the previously qualified common
UCRT allocator/string layout; the local RAII string frees its owned buffer
after the native sender has copied it. Ownship callsign `F22` is a mod label.

Transmit bindings are enabled only for the current qualified host. Existing
older receive support does not borrow the new transmit layout. The existing
native map inverse export has the same checked signature used by navigation.
Raw MCP captures are retained externally under
`F22-Build/parity-20261029/native-research`; no DCS DLL was executed for this
research. Restored WorldGeneral IDB identity is distinct from its protected
installed file; runtime profile/signature checks remain authoritative.

## Deliberate limits

Standard air-track transmission is **not implemented** in the installed
sender. The packer/unpacker reveal field169/49/50/51 offsets, but not recipient
identity/type semantics. Current protected FA18/Flight modules did not expose
those consumers through IDA. Zero-filled fields are not evidence of an unknown
classification. No inactive transmitter or guessed identity fields are kept
in runtime code. Until that contract is qualified, this terminal transmits ownship PPLI and
receives native PPLI/surveillance reports; it does not transmit radar tracks.

Native submission counters are not remote receipt acknowledgements. Actual
DCS/MP reception, electrical behavior and teardown must be checked in the
user's controlled simulator session. Public Link 16 waveform, crypto and
production F-22 parameters are not claimed.

## Controls and checks

The A/A TSD top row provides `DL` (terminal master).
The TSD shows `L16 OFF`, `N/A`, `RX` or `ON` from a fresh native publication.
`ON` means enabled and capable, not acknowledged by another aircraft. The
bounded existing fusion log includes PPLI submission/failure counts.

The actual sender tests use explicit native codec/radio ports and check unit
conversion, high uint32 IDs, one-second scheduling, no catch-up burst, failed
conversion/codec, exception containment and reset. The actual transport tests
cover PPLI membership, retention and bounded capacity.
Lua tests cover coherent headers, invalid clocks, high IDs and status expiry.
The native receive queue drains at most 100 messages per update. A 205-message
backlog regression verifies continued progress and final sentinel restoration;
the previous greater-than-100 rejection could leave reception permanently stuck.

Native codec/send allocations are a documented ABI exception to allocation at
initialization: payload size is capped at16KiB, work at one PPLI per second,
and ownership ends after the native copying send. Existing bounded maps retain their prior allocation behavior.
The existing version/profile resolver remains a localized complexity exception:
its export/signature branches select one adapter and do not create alternative
runtime services. Callback work is bounded by 100 queued messages, the existing
report capacity and one scheduled ownship transmission; no catch-up burst runs.
