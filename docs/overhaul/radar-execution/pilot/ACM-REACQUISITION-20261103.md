# Reacquisition after gun ACM rejection

Target rejection stored a permanent `acm_rejected` flag on the radar file.
The file remained visible, but automatic BORE/VACQ/WIDE acquisition could never
select it again until the pilot explicitly selected an acquisition pattern.
Subsequent source updates and lost locks did not clear the exclusion.

`Radar_Pilot_Control` now records the rejection's World-clock time.
`Radar_Computer` clears it only when it accepts a newer observation taken after
that rejection. Copied packets, elapsed time and delayed pre-rejection
measurements cannot clear it. Automatic acquisition still applies the selected
pattern's geometry, range and friendly protection; the existing AESA owner must
receive another qualifying measurement before confirming STT.

The direct undesignate command uses the same rejection rule and clears its
pending acquisition ID and cursor following. Explicit pattern selection can
still retry a retained return. A lost lock or missing native file returns to
the selected pattern and can acquire again without a mode change. No acquisition
volume, weapon envelope, radar-model or input-binding change is included.

`test_radar_acm_reacquisition.py` covers gun VACQ, both cancellation paths,
BORE/WIDE, repeated reports, delayed measurements, pending cancellation,
missing files and explicit pattern reselection. Its compiled-model case uses
`f22_radar_interleave --acm-bridge`: one on-axis target, actual native sensing,
two successive releases and reacquisitions. The original bridge retains its
off-axis scene for existing interleave/SAM checks.

LuaCheck 1.2.0 / Lua 5.1 adds no diagnostics in either changed owner. The test
executable builds with /W4 /WX /analyze. The existing large `Radar_Computer`
command/update functions remain a length/complexity exception: this focused
change adds timestamp validation inside the already bounded 64-file update,
without adding another owner or update pass. Verification includes the
pre-fix failing sequence and actual Lua/native acquisition transitions.

Raw results and source/install preservation receipts are in
`../F22-Build/acm-reacquisition-20261103`. Four older geometry/control assertions
also fail with the unchanged owners (scale 1.45 versus current 1.25 and superseded
control expectations); they are recorded separately. This is offline software
validation; post-fix flight behavior remains to be checked in DCS.
