// GPL-3.0-or-later. Standalone F-22 IFF over shared DCS engine services.
#pragma once
class EDPARAM;
namespace NativeIFF {
void initialize() noexcept;
void reset() noexcept;
void update(EDPARAM& parameters) noexcept;
// Called only by the existing native cockpit-device update/destruction owner.
void sample() noexcept;
void retire() noexcept;
}
