# Independent COM integration review

Reviewed NativeRadios, RadioRequests, RadioPTTLease, COM_Controller,
COM_Radio_Config, COM_Intercom, COM_Lifecycle, COM_UFC, UFC routing, the device
registry and keyboard/joystick routes. Original independent COM review and
receive-path findings remain in `D:/Codex-F22-Overhaul-2026-10-25/` and were reread.

## Ownership and consequential paths

- The three factory-created native radios own reception and their audio paths.
  Their 20 ms native activity is not a second Lua receiver. The checked native
  adapter alone applies tuning, power, volume, intercom selection and PTT.
  COM_Controller owns pilot intent and coherent requests; UFC is a consumer and
  command router. There is no parallel Lua tuning or transmitter service.
- Current radio primary types and the avBasicElectric vtable at offset184 are
  checked before native power calls. Power methods receive that electrical
  subobject; checkRadioDevices reconciles native damage. Native readbacks, rather
  than requested settings, feed the displayed tuned frequency, power and volume.
- PTT attempts are staged before side effects. A retained exact wMessage token
  separates cleanup authority from new-command authority. Generation and
  parameter-epoch loss retire requests without discarding the exact retained
  message. Foreign replacement messages are not stopped. An unavailable host or
  ambiguous current mapping retains pending cleanup and prevents another start.
- Request age, torn publication, missing parameters, power loss, source changes
  and tuning changes withdraw PTT and require release before another press.
  These are source/mock-host conclusions; native microphone delivery is separate.

## Reproduced finding sent to navigation owner

Physical COM menu, next-radio and direct radio-selection bindings passed device35
encoded values to a controller that decoded only PTT. An actual-controller check
with menu35.375, next35.375 and selection35.5 left menu sequence0 and selection1;
the corresponding direct Lua arguments worked. The owner added bounded switch
decoding, press/release latches and dedicated radio-selection commands11469-11471,
preserving internal numeric command11460. Both default binding files now include
release edges; the UFC menu emits one complete press/release. Independent reruns
of all19 COM/controller/UFC tests and7 CNI routing tests pass after the fix,
including encoded device35 events, repeated holds, all three selections and
power restoration without replay.

After the owner froze runtime sources, independently rebuilt target
`f22_native_comms` in the combined parity build with MSVC `/W4 /WX /analyze`.
CTest `replacement_native_comms` passes. Final targeted whitespace checks pass.

## Review limits

Native test scenarios explicitly cover foreign-token replacement,
generation/parameter retirement, mapping quarantine, a side-effecting start
exception, damage/power, tuning while keyed and reset. None establish actual
audio delivery, focus-loss handling or pause behavior. In particular, a 200 ms
model-time lease does not expire while all model callbacks are paused; the
native host's full/active-pause behavior remains a live qualification item.
