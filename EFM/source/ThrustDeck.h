#pragma once

#include <algorithm>
#include <cmath>

namespace RaptorVehicle {
constexpr double dry_anchor_mach = 1.8;
constexpr double ab_anchor_mach = 2.2;
constexpr double dry_anchor_n = 230000.0;
constexpr double ab_anchor_n = 536500.0;
constexpr double static_dry_n = 112654.0;
constexpr double static_ab_n = 155688.0;

// Estimated continuation of the existing mod deck, not recovered F119 data.
// Declare 0..2.4 Mach as the table envelope; continue the last nonzero dry/AB
// anchor with bounded exponential decay rather than interpolating a sentinel
// zero into a complete loss of running-engine thrust. Above 2.4 hold the edge.
inline double continue_thrust(double interpolated_n, double mach,
                              double anchor_mach, double anchor_n) {
    if (!std::isfinite(mach) || !std::isfinite(interpolated_n)) return 0.0;
    if (mach <= anchor_mach) return std::max(0.0, interpolated_n);
    const double distance = std::clamp(mach, anchor_mach, 2.4) - anchor_mach;
    return anchor_n * std::exp(-distance);
}
} // namespace RaptorVehicle
