// GPL-3.0-or-later. Shared numeric validity check. Each caller keeps its own magnitude bound.
#pragma once
#include <cmath>
#include <limits>

namespace Numeric {
// True for a finite value whose magnitude is strictly below bound (default: any finite value).
inline bool finite(double x, double bound = std::numeric_limits<double>::infinity()) noexcept {
    return std::isfinite(x) && std::abs(x) < bound;
}
} // namespace Numeric
