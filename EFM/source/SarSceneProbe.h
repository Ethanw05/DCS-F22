// GPL-3.0-or-later. Bounded, opt-in observations; no GPU calls or scene mutation.
#pragma once
#include <cstddef>
#include <cstdint>
#include <array>
namespace SarSceneProbe {
void request(bool enabled, std::uint64_t epoch, bool capture = false) noexcept;
bool requested() noexcept;
bool needs_prepare() noexcept;
bool render_pending() noexcept;
void prepare_capture(std::uintptr_t device, std::uintptr_t context) noexcept;
void shutdown() noexcept;
void note_parameters(std::uint64_t epoch, std::uint64_t image_serial, double source_time,
    const std::array<double, 3>& renderer_point) noexcept;
void end_frame(std::uintptr_t device = 0, std::uintptr_t context = 0) noexcept;
void stop() noexcept;
unsigned count() noexcept;
unsigned observed() noexcept;
unsigned status() noexcept;
unsigned capture_status() noexcept;
unsigned capture_count() noexcept;
void capture_page(unsigned index, char* output, std::size_t capacity) noexcept;
void page(unsigned index, unsigned part, char* output, std::size_t capacity) noexcept;
}
