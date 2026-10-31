// GPL-3.0-or-later. GPU resources used only by the existing ground-video frame owner.
#pragma once
#include <cstdint>
namespace SarGraphics {
void request_calibration(bool enabled, std::uint64_t epoch) noexcept;
bool requested() noexcept;
void begin_frame(std::uintptr_t renderer, std::uintptr_t device, std::uintptr_t context) noexcept;
void shutdown() noexcept;
int status() noexcept;
unsigned uploads() noexcept;
unsigned bindings() noexcept;
unsigned binding_failure() noexcept;
std::uintptr_t binding_function() noexcept;
}
