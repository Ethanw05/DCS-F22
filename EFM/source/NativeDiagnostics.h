// GPL-3.0-or-later. The one diagnostics switch read by native publishers.
#pragma once
#include <Cockpit/CockpitAPI_Declare.h>
namespace NativeDiagnostics {
// Reuses the shared cockpit debug flag that already gates the periodic weapon
// diagnostics (Weapon_System.lua, Engagement_System.lua, AG_Ballistic_Computer.lua).
// It defaults to 0. Outputs that only diagnostics read (reasons, counters,
// ages, link ids with no cockpit, test or in-game suite reader) are published
// only while it is above .5.
inline constexpr const char *switch_param = "F22_WEAPON_DEBUG_LOG";
inline bool enabled(EDPARAM &p) noexcept {
  double value = 0;
  return p.getParamNumber(p.getParamHandle(switch_param), value) && value > .5;
}
} // namespace NativeDiagnostics
