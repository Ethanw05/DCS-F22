// GPL-3.0-or-later. Bounded measurement-space mutual-neighbour association.
#pragma once
#include <array>
#include <cmath>
#include <cstddef>
#include <limits>
#include "AesaTrackFilter.h"
namespace AesaAssociation {
inline constexpr double gate = AesaTrackFilter::innovation_gate; // Normalized innovation squared.
inline constexpr double separation = 9; // Game policy: coast uncertain assignments.
// Capacity of one assignment. Owners static_assert their batch/table sizes fit.
inline constexpr std::size_t maximum_reports = 8;
inline constexpr std::size_t maximum_tracks = 64;
inline constexpr std::size_t none = std::numeric_limits<std::size_t>::max();
struct Choice {
    std::size_t index = none;
    double best = std::numeric_limits<double>::infinity();
    double second = std::numeric_limits<double>::infinity();
    void offer(std::size_t candidate, double score) noexcept {
        offer(candidate,score,score);
    }
    void offer(std::size_t candidate, double innovation, double score) noexcept {
        if (!std::isfinite(innovation) || innovation > gate || !std::isfinite(score)) return;
        if (score < best) { second = best; best = score; index = candidate; }
        else if (score < second) second = score;
    }
    bool clear() const noexcept { return index != none && second-best >= separation; }
};
struct Assignment {
    std::array<Choice,maximum_reports> reports{};
    std::array<Choice,maximum_tracks> tracks{};
    void offer(std::size_t report, std::size_t track, double score) noexcept {
        reports[report].offer(track,score);
        tracks[track].offer(report,score);
    }
    void offer(std::size_t report, std::size_t track, double innovation, double likelihood) noexcept {
        reports[report].offer(track,innovation,likelihood);
        tracks[track].offer(report,innovation,likelihood);
    }
    std::size_t selected(std::size_t report) const noexcept {
        const auto& row = reports[report];
        if (!row.clear()) return none;
        const auto& column = tracks[row.index];
        return column.clear() && column.index == report ? row.index : none;
    }
};
}
