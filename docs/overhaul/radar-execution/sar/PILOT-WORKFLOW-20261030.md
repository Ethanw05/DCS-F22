# Optional MAP/SAR pilot workflow — 30 October 2026

The existing AG radar owner constructs `SAR_Controls.lua`; this is the sole
pilot request/selection owner, not an RF scheduler or image processor. The
native AESA and native image pipeline retain those responsibilities. No new
command IDs or saved bindings are introduced.

From a ground mode, MODES → SAR selects the separate north-up frozen-image presentation.
The existing WIDE command (10622) is contextual; A/A WIDE remains unchanged.
GMT/SEA-to-SAR selection uses the existing mode transition and qualified cursor,
so a separate MAP selection is unnecessary. The DATA command still reaches the
existing multi-display DATA owner while SAR is selected.
Selection automatically acquires and refreshes the qualified spot. FRZ uses
the existing10623 command on bezel9, CNTR uses10617, and RSET uses10645. There
are no CAPTURE, CANCEL or AUTO controls. FRZ requires a completed image and
withdraws active collection; unfreeze starts a new collection. MAP/GMT/mode/EXP
selections leave SAR and revoke its request. Ordinary EXP never selects SAR.
Refresh follows completion after0.5 s or rejection after2 s. Designation sets
the next collection's centre; current request renewals retain a separate frozen
target so they cannot move a processing grid. This mod workflow is not claimed
to reproduce authenticated F-22 buttonology.

Selecting SAR warms both existing F22SAR materials through tiny visible corner
quads. This permits the existing foreign-material lazy binding without
displaying an unqualified full-screen surface. Calibration remains gated by
the explicit diagnostic parameter. Native PROCESS schema1 READY must be fresh
(at most 0.5 s) before capture; selection/warmup itself does not require READY.

REQUEST schema1 commits odd → payload → even, with finite model TIME renewed
only while ACTIVE. Collection/request/grid IDs advance per capture; waveform
and environment IDs remain fixed policy1. Sequence and collection exhaustion
stop admission without wrapping. Requested radius400 m and dwell20 ms are
estimated game allocations for the native fixed grid, not F-22 specifications.
No request copies a render timestamp into RF or NAV authority.

IMAGE schema1 is read before/after its commit marker. Checked identity, frozen
origin/width/pitch, original RF observation times, and resolution feed local
display parameters. A token cannot change metadata in place or move backward.
Clock rollback retires the accepted image epoch. Loss of request authority
stops collection; a still-qualified previous completed image retains its age.
COLLECT, PROCESS, FROZEN, UNAVAILABLE and INSUFFICIENT GEOMETRY are distinct.
PROCESS_PLANNED/ACQUIRED distinguish actual acquisition and GPU processing;
PULSES counts accepted GPU contributions. A35 s progress-stall watchdog and90 s
overall bound cancel an unfinished collection; neither invents completion.

MODES clears inherited main controls and presents mode choices plus RTN/MENU.
DATA clears the main row and presents available gain/processing/declutter
settings; SAR DATA shows image resolution, original age and processing progress.
The central renderer consumes each display's existing F22_<panel>_VIEW, hides
the ordinary image/overlays in these submenus, and provides distinct settings
and mode panels rather than duplicating the main presentation.

Canonical texture u=N and v=E are rotated to north-up. The cursor uses the
frozen lower corner and width×pitch footprint, clamped to cell centres, with
screen X→E and Y→N. Ground height is queried independently through the existing
terrain port. Missing height fails designation/capture; image brightness is
never treated as altitude or moving-target truth. Designation uses the existing
typed fixed-coordinate AG handoff (kind3), carrying IMAGE_OBS_LAST through the
actual AG mark owner. Weapons retain their existing target service.

Validation: the six revised real-handler tests pass for automatic acquisition,
FRZ/unfreeze/MAP return, independent EXP, capability/packet guards, geographic
designation and next-grid targeting, original AG_Mark_System observation time,
source/terrain loss, immutable metadata, exhaustion and distinct menu/north-up
declarations, including MAP/GMT/SEA DATA gain/declutter/interleave/return and
direct SAR selection. The40 surrounding ground workflow/packet/pilot, MFD ownership and
radar presentation tests also pass. Luacheck1.2.0 reports no new findings against
HEAD; the new helper itself is clean. The latest three-file UI check retains
eight legacy findings and introduces none.
Lizard1.17.31 reports maximum CC15 for the new helper. This is not a whole-file
complexity claim for existing MFD/AG owners or a branch-coverage claim.

These tests supply explicit native publications; they do not prove GPU image
formation, real RF aperture continuity, or DCS presentation. Live image aperture
qualification remains in the parent integration task. No install or commit is
performed by this component task.

Lifecycle addition: `SarGpuFocus::Engine::quiescent()` is a read-only bounded
check for idle/unavailable, no in-flight work, and neither held nor retiring
image slot. The hardware validator checks initial/idle, held, fenced-release
and shutdown states. RTX4070 rerun retains 144.622553/143.877880 dB CPU-oracle
agreement, zero D3D warnings/errors; `/W4 /WX /analyze` passes. It does not poll,
wait, release images or discard the previous complete image.
