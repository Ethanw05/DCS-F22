# Paired scene metadata: live DCS, 30 October 2026

`F22-All-Systems-20261030-204437` passed the one-case `sar_scene` mission in
the normal Saved Games DCS profile. It read eight distinct immutable scene
records, their resource identities and inverse matrices, then disabled the
observer with the ordinary ground video still ready. This qualifies metadata
association only: no GPU texture copy, visibility reconstruction or SAR image
was tested by this run.

The adapter verifies the current-host graph, pass ownership and module profiles;
matching Ortho/Shadow/Main input descriptors; original frame sequence, raw model
time and render origin; inverse projection; and the final output chain through
Overlay/Copy to `mfd8`. It also requires the exact camera position from our owned
indicator transaction and cockpit epoch. These are separate guards: a named
texture alone does not establish ownership, completed GPU execution or freshness.

The first eight accepted frame sequences were 3119, 3124, 3128, 3135, 3138, 3146,
3149 and 3156. Original raw model times spanned 17.0850717198–17.3001609501 s;
the separately retained camera source times spanned 17.086–17.301 s, with image
serials 1–8 and cockpit epoch 5. One shadow cascade was active. The diagnostic
retained its fixed 64-record prefix; 431 frame callbacks were observed before
the disable acknowledgement. Those raw and regular clock values are observations,
not yet an authenticated clock-domain conversion for RF grants.

Two earlier failures exposed useful native contracts:

- Main writes the shared `mfdLdrBuffer_1024x1024`, not directly to `mfd8`.
  The adapter now follows the adjacent Main → Overlay → resolve Copy chain
  and rejects competing copies to the selected output descriptor.
- Visualizer `BC470` promotes camera float position at +608/+612/+616 into
  the radar parameter double3. The independent indicator double point belongs
  to a different descriptor field. Matching the original full-precision View
  position therefore failed. The tag now copies the exact emitted floats;
  no arbitrary position tolerance was added.

See [the IDA MCP evidence](PAIRED-SCENE-METADATA-20261030.md) for offsets,
execution order, lifetime, radiometry and unresolved physical-origin visibility.
The renderer's 30 m self-shadow workaround remains a renderer position, never
an actual or navigation phase centre.

## Exact loaded build and checks

Process 18924 loaded the normal installed `F-22A/bin/F22.dll`. Read-only
`ReadProcessMemory` of its exported identity at RVA 638384 matched:

```text
F22_NATIVE_V1|source=b752c81134ca4566161a01fafc29b24784a3e4ef524214dabbc52dd0a41ff3da|cache=37120fca9a945745028aaec404aeaea50eeb70bc8ccc5984aa33ec6a9c40b4d3|compiler=MSVC-19.51.36252.0|config=Release|cxx=23
```

MSVC `/W4 /WX /analyze` passed for the two graphics/scene adapters and actual
frame-observer fixture. The pure graph fixture passed 124 checks, including
malformed layouts, mismatched descriptors, ambiguous output chains, reordered
passes and inconsistent cameras. Modified functions remain within complexity 15.
Lua 5.1 / Luacheck 1.2.0 found no added diagnostic/host warnings against HEAD.
These checks do not establish driver completion, VR or device replacement.

Reports and original samples are in Saved Games DCS/Logs. Exact loaded identity,
installation receipt and build/analysis evidence are under the external
`F22-Build/sar-phase-20261030`; graph fixture evidence is under
`F22-Build/sar-scene-graph-20261030`. All 78 protected audio/control files matched
before and after installation. No backup or alternate profile was created.
