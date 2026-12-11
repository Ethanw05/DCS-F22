// GPL-3.0-or-later. Four owned 1024x1024 RGBA8 textures "F22_SAR_IMAGE_0..3"
// bound to the cockpit materials "F22SAR0..3" (Cockpit/Scripts/materials.lua).
// DCS 2.9.33.31054 only; every other build fails closed with a status code.
#pragma once
#include <cstdint>
#include <vector>

namespace SarGraphics {
inline constexpr unsigned surfaces = 4, side = 1024;
inline constexpr std::size_t image_bytes = static_cast<std::size_t>(side) * side * 4;
// Status: 0 not started, 1 installing, 2 installed (waiting for the first
// frame / the cockpit materials), 3 ready. Failures (latched until the process
// restarts unless noted): 10 module not loaded (retried), 11 unsupported game
// build, 12 export missing, 13 renderer callback table mismatch, 14 DLL pin
// failed, 15 render thread inactive, 16 texture creation failed, 17 texture
// identity mismatch, 19 renderer shut down, 20 device changed and textures
// could not be re-created, 21 native exception.
int status() noexcept;
// Game thread, every update: resolves and installs lazily. `cockpit_epoch`
// changes whenever the cockpit (and with it every material) was rebuilt.
void update(std::uint64_t cockpit_epoch) noexcept;
// Textures exist and all four materials of the current cockpit are bound.
bool ready() noexcept;
// Any thread: hand over one finished RGBA image (image_bytes long). It is
// uploaded once by the next frame callback and kept for re-upload after a
// device change. Returns false for a bad slot or size.
bool submit(unsigned slot, std::vector<std::uint8_t>&& rgba) noexcept;
// Diagnostics.
unsigned uploads() noexcept;
unsigned bindings() noexcept;
unsigned verified() noexcept;      // Materials whose texture list holds our texture.
unsigned binding_failure() noexcept; // Last material refusal: 1 not found, 2 unreadable, 3 unknown class.
}
