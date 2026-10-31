// GPL-3.0-or-later. Bounded, opt-in observations; no GPU calls or scene mutation.
#pragma once
#include <cstddef>
#include <cstdint>
#include <array>
namespace SarSceneProbe {
void request(bool enabled, std::uint64_t epoch) noexcept;
bool requested() noexcept;
void note_parameters(std::uint64_t epoch, std::uint64_t image_serial, double source_time,
    const std::array<double, 3>& renderer_point) noexcept;
void end_frame() noexcept;
void stop() noexcept;
unsigned count() noexcept;
unsigned observed() noexcept;
unsigned status() noexcept;
void page(unsigned index, unsigned part, char* output, std::size_t capacity) noexcept;
}
