// GPL-3.0-or-later. Read-only owned-radar association contract for native IFF.
#pragma once
#include <array>
#include <cstddef>
#include <cstdint>
namespace NativeAesaRadar {
struct IffCandidate {
    std::uint32_t track{}, host{};
    std::array<double, 3> position{};
    double observed{};
};
struct IffFrame {
    bool valid{};
    std::uint64_t generation{};
    double stamp{};
    std::size_t count{};
    std::array<IffCandidate, 64> candidates{};
};
bool iff_frame(double now, IffFrame& output) noexcept;
bool iff_binding(std::uint32_t track, std::uint32_t host,
                 std::uint64_t generation, double now) noexcept;
}
