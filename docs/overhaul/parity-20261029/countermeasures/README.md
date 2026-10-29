# Native missile-warning events and countermeasures

The existing sole EW runner now accepts fresh coherent native optical threat
events. Its source must have current power/readiness, a valid native MWS epoch,
decision4 with evidence no older than0.5s, and a fresh independent physical
World-clock envelope. Held decision5 rows cannot trigger new programs.

MAN programs remain independent of the automatic sensor. SEMI needs a current
event and separate consent for that event; expired consent cannot release.
AUTO needs explicit pilot authorization. Sensor/epoch/clock loss revokes only
automatic intent. A manually started program survives sensor loss in any mode.

Thirty-two bounded episode slots permit one admission per threat episode,
retiring after five seconds without current threat evidence. Full capacity
drops new admissions rather than evicting a live episode and firing twice.
At most one program is admitted in an update. The old diagnostic threat
command can request processing of real evidence but cannot synthesize one.

Ten editable programs use declared game presets. The first three and existing
CMS-push/direct-bank mapping are preserved; these are not authenticated ALE-52
program values. Native chaff/flare count changes remain the only completion
acknowledgement. Dispatch success alone is never completion.

`test_cm_native_events.py` runs the actual EW device, native snapshot adapter,
runner and inventory ports; `test_cm_lifecycle.py` retains the manual and
failure boundaries. They cover authorization, deduplication, vanished/held/old
evidence, torn publications, physical-source expiry, clock/epoch changes,
manual-program preservation and no-effect dispatch. No second dispenser or
warning-derived world-target sensor is introduced.
