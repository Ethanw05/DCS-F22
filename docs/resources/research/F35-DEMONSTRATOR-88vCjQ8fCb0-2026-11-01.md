# F-35 demonstrator: controls and display workflow reference

Reviewed 1 November 2026. Source: [The Most Advanced 5th Gen Cockpit? | F-35 Lightning](https://www.youtube.com/watch?v=88vCjQ8fCb0).
Reviewed the complete exported English caption track (0:00–21:48; player duration 21:58).
This record paraphrases relevant observations; it does not reproduce the transcript.
Code comparison: primary main checkout at `c9d6c08`, with unrelated working changes preserved.

## What the source establishes

The introduction identifies Carlton “Puff” Wilson as the demonstrator pilot.
At [1:43](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=103s), he explicitly qualifies this as a cockpit demonstrator with public-release simplifications.
It is an F-35 workflow reference, not F-22 control documentation or production performance data.

| Timestamp | Demonstrated/explained behavior |
| --- | --- |
| [7:00](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=420s) | Cursor-area zoom separates contacts; wingman targeting is visible. |
| [7:53](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=473s) | A switch cycles selected targets; firing advances the engagement sequence. |
| [11:08](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=668s) | Threat identification and mission data support estimated lethal-area overlays. |
| [12:34](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=754s) | Weapon reach and a zone satisfying programmed parameters are distinct. |
| [13:35](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=815s) | The same zoom switch operates on the selected display; display management changes its destination. |
| [14:10](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=850s) | Digital tasking includes acknowledgement and imagery; transport capability varies. |
| [16:48](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=1008s) | Two assigned targets are attacked with one programmed release action. |
| [17:41](https://www.youtube.com/watch?v=88vCjQ8fCb0&t=1061s) | Own/wingman impact timing supports coordinated attack assessment. |

The transcript supports a shared HOTAS zoom switch, not a confirmed radar-only
button or its exact physical detent mapping. Tactical-display magnification
does not itself establish a change in radar search range, beamwidth, resolution,
or track accuracy. Captions contain transcription errors; do not treat spellings
of acronyms or the image-transfer discussion as a datalink protocol specification.

## Comparison with current mod source

- **Existing control:** keyboard and joystick defaults already expose
  `Sensor Display - Expand / Normal`, command 10713, combat device 16.
  `Combat_Logic.lua` admits it only with radar focus; `Combat_System.lua`
  forwards it to radar command 10624. `MFD_Controls.lua` exposes EXP at bezel 8.
  Do not add a second competing zoom service or duplicate binding.
- **Existing expansion:** `Radar_Computer.lua` cycles magnification through
  1/2/4/8/16/32 and back to 1. VSR has its own view behavior;
  `AG_Radar_System.lua` owns ground expansion geometry. These details come from
  our code and are not authenticated by the video. The control's Expand/Normal
  name currently understates the A/A multilevel cycle.
- **Potential improvement:** extend the existing focused-display routing with
  explicit zoom-in/out/normal semantics for supported formats. Preserve cursor
  anchoring and designation across scale changes. Treat the video as motivation
  to audit this behavior, not proof that every part is absent or broken.
- **Weapons:** preserve the distinction between estimated range, full launch
  envelope, consent, bay clearance and confirmed departure. Per-rack targets
  and quantity programming in `AG_Stores.lua` do not by themselves establish
  arbitrary multi-target allocation across individual bombs in one rack.
- **Cooperative displays:** any future wingman assignments or impact timers
  need received source data, timestamps and identity. Do not infer them from
  aircraft proximity, shared track presence or a local missile timer.

Suggested implementation priority: audit the existing expansion workflow first,
then improve focused-display zoom consistency and weapon-gate explanations.
Multi-target allocation and cooperative engagement status require separate
end-to-end data contracts and host verification.

No runtime code, controls, aircraft installation or tests changed in this review.
No helmet/night-vision feature is proposed. SAR remains retired; the video's
ground-mapping discussion neither restores it nor establishes a DCS implementation.
