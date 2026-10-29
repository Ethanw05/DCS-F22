# UFC numeric-entry routing

The pilot sequence was replayed through the actual clickable declarations,
ICP_System, UFC_Controller and Flight_Guidance: NAV, TACAN option, 5, 5, the
same option again. Press/release values use the existing cockpit-device encoding.
The caller did not specify a channel, so 55 is an explicit valid sample.

Lua guidance entries previously used command 11800, also handled by the EFM's
commitGuidanceEntry. That native endpoint accepts only AFCS target commands
11010..11015. With native-first delivery, the installed code produces
TCN 001 ! OWNER REJECTED, preserves the 55_ draft and never changes the channel.
With Lua-first delivery, it succeeds. The native boundary is a controlled port
using the current C++ admission contract; this does not establish actual DCS
callback ordering or prove that it caused the pilot's uncertain error text.

The GUIDANCE Lua mailbox now uses 11801. Its receiver explicitly forwards only
AFCS target entries to native command 11800. Other numeric owners retain their
existing routes, acknowledgement checks, validation and cancellation. TACAN,
ILS and course entries cannot be rejected by the native AFCS-target handler.
No controller/receiver/weapon implementation or native binary is changed.

The same pilot sequence now yields TCN 055 and ENTERED under both controlled
delivery orders. Four focused cases cover that sequence, other guidance fields,
an altitude entry, actual AFCS native forwarding and invalid TACAN rejection.
Lua 5.1/Luacheck 1.2.0 reports zero new findings and eight retained findings.
The update adds one fixed route selection, with no recurring allocation or new
queue. Existing bounded transaction functions remain otherwise unchanged.

RESULTS.json identifies exact external replay artifacts. INSTALLATION.json
records the two-file normal-mod deployment, protected files and the installed
sequence replay. Live DCS behavior remains a separate observation; no simulator
is launched, controlled or terminated here.
