# Documented weapon selector — 2 November 2026

**Superseded implementation:** the user subsequently specified a mode button,
pinky and revised hat layout. [Current implementation](USER-PILOT-LAYOUT-2026-11-02.md)
replaces the WMS directional bindings below. The NATOPS reference remains valid
aircraft evidence; it no longer defines the mod's physical controls.

Supersedes the earlier forward-A/A / left-A/G / aft-NAV mapping. The user
requires a documented directional selector from an actual aircraft. The F-35
public demonstrator is insufficient evidence for that invented three-task map.
No production F-22 mapping is claimed.

## Primary source

[A1-F18EA-NFM-000, NATOPS F/A-18E/F, 15 September 2008](https://studylib.net/doc/28205344/f18-ef-000),
§2.12.1.1, printed I-2-88–89. Read the actual reproduced manual text,
not a simulator guide or a host-site summary.

| Actual switch position | Documented action |
| --- | --- |
| Forward | AIM-7 selection and associated radar format |
| Down | AIM-9 selection and associated radar format |
| Aft | A/A gun selection and gun acquisition |
| Inward | AIM-120 selection and associated radar format |
| Center | Neutral |

From NAV/A/G, selection enters A/A; releasing does not select NAV. Repeated
missile selection steps to the next available missile. This gives a documented
close-combat entry via weapon selection rather than requiring an extra
dogfight-toggle button.

## Implemented contract and deliberate limits

- WMS aft/down/inward use those three weapon-selection functions. Forward has
  no binding/function because this mod carries no AIM-7; no unrelated action
  fills it. The user's throttle-hat placement adapts a real stick switch.
- Gun selection explicitly requests the existing wide gun-acquisition pattern,
  including when gun is already selected. The radar owner retains an existing
  confirmed lock and respects its existing emission/availability rules.
- Repeating AIM-9/AIM-120 selection steps a station through Weapon_System.
  It does not release a weapon, reject a target, or toggle NAV. A held input
  steps once; release permits the next selection. Missing missiles remain
  unavailable through the stores owner.
- Radar geometry, presets, display arrangement and missile families remain
  this mod's implementation, not copied Hornet performance. The selector
  change does not copy the Hornet trigger/pickle division or rewrite DMS.
- Remove the unsupported 10752–10754 task selectors, their 15052–15054 aliases,
  and the state used solely by them. Expose the supported WMS actions using
  10728–10730 and their functional aliases. No duplicate control service.
- Clear only the three STECS assignments automatically installed for the old
  unsupported map: button 32/10752, 19/10753 and 30/10754. No old assignment is
  restored and no physical replacement direction is guessed. The user can
  bind the explicitly named WMS rows. Other saved controls remain unchanged.

The previous research records retain their source observations as history;
they no longer define the WMS mapping. Current pilot instructions are in
[HOTAS-BINDING-NAMES.md](../../HOTAS-BINDING-NAMES.md).

Focused verification uses actual Lua input, combat, weapon and radar owners;
it is not aircraft authentication or DCS flight qualification. Validation and
installation receipts are outside distribution in
`F22-Build/wms-documented-selector-20261102/`.

69 focused checks pass, including weapon selection from NAV/A/G, neutral
release, actual station stepping, overlapping/held bindings, gun acquisition
and existing ground-designation cancellation. Lua 5.1 compilation and pinned
Luacheck 1.2.0 pass without new diagnostics versus ecdc716. Changed functions
remain within complexity 15. Test-only if/elseif outcome coverage is 141/148
for Combat_Logic and 13/34 for the profile module; profile construction runs
in a separate host and is not instrumented by that wrapper. No MC/DC or
in-DCS qualification is claimed.
