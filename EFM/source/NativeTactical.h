// GPL-3.0-or-later. Invoked only through the existing cockpit command boundary.
#pragma once
class EDPARAM;
namespace NativeTactical {
void update(EDPARAM &) noexcept;
void command(int) noexcept;
void reset() noexcept;
} // namespace NativeTactical
