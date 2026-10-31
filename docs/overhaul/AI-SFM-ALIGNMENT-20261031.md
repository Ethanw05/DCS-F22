# AI SFM alignment with the player EFM — 31 October 2026

Implemented in `F-22A.lua` and generated `FM/AI_SFM.lua`. The player EFM and its
DLL are unchanged. This addresses the separate AI performance data identified
in [the Sunbeam review](SUNBEAM-FLIGHT-REVIEW-20261031.md). It does not establish
real F-22 performance or prove that different AI/player maneuvers consume equal fuel.

## Runtime changes

- Replace the legacy AI engine curve with total thrust from both healthy EFM
  engines. Apply the current installed-thrust airspeed blend and nonzero
  supersonic continuation. Correct `thrust_sum_max/ab` from unrelated values to
  the EFM static totals, converted from newtons to kgf.
- Supply `engine.extended.thrust_max`, `thrust_afterburner`, `TSFC_max`, and
  `TSFC_afterburner` on a common Mach/altitude grid. Mach 0–2.4 covers the EFM
  deck, with edge continuation entries at 2.8/3.9; altitude 0–22 km includes
  Sunbeam's 10,668 m start. Density and sound speed use ISA. Fuel retains the
  EFM's density and Mach scaling, including its 1.5 kg/s dry and 6.5 kg/s full
  augmentation per-engine sea-level/static flow anchors.
- Convert total fuel flow into TSFC as `kg/s * 3600 * 9.80665 / total_thrust_N`.
  The TSFC unit is kg/(kgf·hour), equivalently lb/(lbf·hour). Do not pass kg/s
  directly as a TSFC value or double an already combined thrust table.
- Give SFM a normalized dry RPM response and fuel correction sampled from the
  EFM's nonlinear thrust/linear main-fuel behavior at Mach .8. SFM RPM 100 maps
  to EFM spool 1.025; SFM idle 67 maps to EFM spool .67. Retain native SFM MIL/AB
  throttle gates .85/.91, since its control scale is distinct from EFM spool.
- Align clean Cx0, Cya, base Cymax, roll-rate limits, zero-alpha lift, gear/flap
  drag and flap lift with EFM values. Fit nonnegative quadratic/quartic polar
  coefficients to the EFM's AoA drag over attached flight up to 20 degrees,
  limited by base Cymax. Retain SFM departure thresholds and moment/damping
  coefficients: the EFM's FCS/high-alpha laws cannot be transplanted as scalar
  SFM departure values. Include the EFM's 1.2 speedbrake multiplier.

All tables are created offline by `tools/generate_ai_sfm.py` and loaded once at
aircraft registration. No new per-frame Lua work, mission fuel rewriting,
unlimited-fuel behavior, or dependency on Python at runtime is introduced.

## Evidence and field contracts

- EFM owners: `EFM/source/RAPTOR.h`, `RAPTOR.cpp`, `VehicleIntegration.h`,
  `EngineController.h`, `VehicleSystems.h`, and `ThrustDeck.h`. Generated output
  records their SHA-256 hashes. These are the mod's existing estimated data.
- Local installed DCS 2.9.31.29434 example:
  `D:/DCS/CoreMods/aircraft/F-100D/Entry/F-100D.lua`, lines 1164–1240, uses all
  four extended thrust/TSFC tables, altitude rows in metres and Mach columns.
  SHA-256: `20a58885e26713315301d8a292478ea8eba9b149c1e75e101340b76650c6b96e`.
- The [A-29B authors' implementation](https://github.com/luizrenault/a-29b-community/blob/main/A-29B.lua)
  supplies the `thrust_rpm_responce`, `rpm_throttle_responce` and
  `TSFC_throttle_responce` field spellings and semantics. Preserve `responce`:
  it is the host API spelling. Its fuel/thrust examples support the TSFC unit
  conversion; this is not an official full engine specification.
- The [SFM guide author's experiments](https://forum.dcs.world/topic/92860-sfm-tuning/)
  show the legacy altitude coefficients affect thrust/fuel and need flight
  calibration. The extended tables avoid guessing a linear altitude fit.

Retain the original `average_fuel_consumption`, `cemax/cefor`, and `dpdh_m/f`
legacy/planning coefficients; their full current-host interactions are not
established here. The extended TSFC tables carry the fuel change. The legacy
thrust table is populated with the new sea-level totals for schema compatibility;
it is not evidence that an old host ignoring extended tables matches at altitude.

## Validation

`tools/verify_ai_sfm.py` compiles a standalone probe with MSVC 19.51, C++23,
`/W4 /WX /analyze`. It uses the actual EFM EngineController, installed-thrust
blend and continuation functions, with the actual FM_DATA namespace extracted
into a build-only header. It does not rebuild or replace the player DLL.

Seven checks pass:

1. Lua 5.1 loading and regeneration/source drift check.
2. Full aircraft registration with explicit host stubs, correct loader path,
   8,200 kg fuel capacity and static thrust unit conversion.
3. 1,100 MIL/full-AB grid points compared with compiled EFM thrust and fuel,
   relative discrepancy below 1e-8 after decimal serialization.
4. Eight partial-power RPM anchors at Mach .8/10,668 m compared with native EFM.
5. 64 points between table knots within 5% of compiled EFM thrust/fuel under
   the tested bilinear interpolation contract.
6. Finite positive coefficients and ordered axes, including post-anchor thrust.
7. Clean level 1-g flight at nominal 27,900 kg and 10,668 m has dry-thrust margin
   at Mach .8 and 1.6. Independently evaluating the EFM gives 32.1/129.8 kN drag
   versus 95.4/204.5 kN available dry thrust. EFM steady cruise fuel estimates
   are .740/1.347 kg/s total, respectively; these are modeled points, not flight logs.

Lua 5.1 / Luacheck 1.2.0: no new findings relative to the aircraft-file baseline,
and no warnings allowed for the generated table. `git diff --check` passes.

Reproduce from the repository root:

```powershell
python tools/generate_ai_sfm.py --check
python tools/verify_ai_sfm.py --build ../F22-Build/ai-sfm-20261031 --luacheck ../F22-Build/tools/luacheck-1.2.0/src
```

## Limits and mission confirmation

This is a steady-state SFM approximation. The EFM has Mach-dependent idle/dry
thrust ratios, engine start/damage/transient logic, altitude-dependent extra
wave drag, speed-dependent gear drag, slat/vortex lift and FCS behavior that
cannot all be represented by these SFM tables. The partial-RPM curve fits
Mach .8, not every condition. Nonstandard weather, DCS interpolation and AB
transition behavior remain host-controlled. AI formation/catch-up throttle
choices can still differ from the player's.

No DCS flight was performed for this change. Source loading and numerical
checks do not establish current-host consumption or loaded identity. Restart
DCS before testing. Repeat Sunbeam with equal starting fuel/loadouts, then
compare the debrief fuel at equivalent elapsed times and record whether the
wingmen can maintain formation in dry cruise. A clean straight-line comparison
at Mach .8/35,000 ft separates table behavior from combat/catch-up maneuvers.
Do not label the fuel discrepancy resolved in-flight until that evidence exists.

Only `FM/AI_SFM.lua` and `F-22A.lua` are installed for this change, with hashes
recorded in `../F22-Build/ai-sfm-20261031/install-receipt.json`. Saved controls,
cockpit pages, hooks and the native DLL are not part of this installation.
