// GPL-3.0-or-later. Optional observation only; owned by NativeGroundVideo.
#pragma once
#include <cstddef>
#include <cstdint>

namespace GroundVideoPhaseProbe {
// Registration is attempted once per process. Observer storage and code remain
// alive for that process; disabling/resetting only stops observations.
void update(bool enabled, std::uint64_t owner_epoch) noexcept;
void stop() noexcept;
void note_parameters() noexcept;
int status() noexcept;
bool active() noexcept;
std::uint64_t count() noexcept;
std::uint64_t dropped() noexcept;
// Immutable, numbered records; caller requests the next page explicitly.
void page(unsigned first, char* output, std::size_t capacity) noexcept;
}
