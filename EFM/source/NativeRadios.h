// GPL-3.0-or-later. Factory-owned common DCS radios; current audited host only.
#pragma once
class EDPARAM;
namespace NativeRadios {
bool initialize(EDPARAM &) noexcept;
void update(EDPARAM &) noexcept;
void reset(EDPARAM &) noexcept;
} // namespace NativeRadios
