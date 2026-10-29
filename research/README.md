# Local research and evidence

These folders were moved from `out` on 29 October 2026 to separate original research from generated build files. They are local research material, not aircraft runtime dependencies.

- `hud-native-analysis/`: HUD analysis databases, extracted functions and analysis scripts.
- `sar-analysis/`: terrain/rendering analysis databases, experiment sources, inputs and results.
- `mission-experiments/ew-gauntlet/`: unpacked experimental mission and verification scripts.
- `validation-records/`: historical installation, interface and test records.
- `display-previews/`: captured avionics previews.

Historical evidence retains the paths recorded when it was created. Executable research scripts now use the new locations. Large evidence folders remain ignored by Git, as they were under `out`; preserve them independently when moving the development project.

The pinned Lua checker now lives at `tools/vendor/luacheck`. Regenerable CMake builds continue to use `out/build` and may recreate that folder. Do not delete the research directories as a build cleanup.
