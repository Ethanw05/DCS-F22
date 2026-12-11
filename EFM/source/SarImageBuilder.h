// GPL-3.0-or-later. Scene -> stored ground-map picture (game art for a cockpit
// display). Pure C++: no game, renderer or Windows dependency; unit-testable.
//
// Port of tools/sar_proto/sar_sim.py render_game_view(): the stages of the
// prototype run as a few row-streaming passes over the scene grid and the
// slant-range image (SarImageBuilder.cpp; unit signatures in SarImageObjects).
#pragma once
#include "SarScene.h"
#include <atomic>
#include <cstdint>
#include <vector>

namespace SarImageBuilder {
using SarScene::SarSceneData;

// Wall-clock time per pass of one build (ms), for the benchmark.
struct SarBuildTimings {
    enum Stage { frame, objects, canopy, texture, facets, movers, speckle, points, picture, count };
    static constexpr const char* names[count] = {
        "1 frame+tone", "2 pavement+objects", "3 canopy", "5 ground texture", "4-7 shadow/facets/layover/points",
        "8 movers", "9 speckle looks", "9 point response+flare+haze", "10-11 projection+picture"};
    double ms[count]{};
};
struct SarBuildOptions {
    double rho = 1.0;        // Resolution cell (m): impulse-response width (never finer than 2 samples).
    int looks = 1;           // Speckle looks averaged (1..16); used when level_looks is false.
    std::uint32_t seed = 0;  // Same scene + options + seed -> identical image. Drives the speckle only.
    // true: the number of looks comes from the prototype's level table by rho
    // (>= 2 m: 6, >= 0.7 m: 4, finer: 3) and `looks` is ignored. The display
    // knee and the noise floor always come from that table.
    bool level_looks = true;
    // Ground-fixed detail (clutter texture, tree crowns, glints): the same value
    // gives the same ground in every picture of a place.
    std::uint32_t ground_seed = 0;
    SarBuildTimings* timings = nullptr; // Optional; written on success.
};

// Orientation "radar at bottom": row 0 is the far edge, +v (down) points to
// the radar, +u (right) is right of the look direction. The image covers the
// scene's displayed square (size_m, centred on center_n/center_e).
struct SarImage {
    int size = SarScene::image_pixels;
    double pixel_m{};                    // size_m / size.
    std::vector<std::uint8_t> pixels;    // size*size grayscale.
    std::vector<std::uint8_t> shadow;    // size*size, 1 = radar shadow / no return.
    std::vector<float> height;           // size*size ground height (m MSL) for pixel queries.
};

// Returns false when the scene is unusable or `cancel` was observed (checked
// every few rows of every pass: well under 20 ms); `out` is then unspecified. `progress` runs
// 0..1. Safe to call from any one thread; touches nothing but its arguments.
bool build(const SarSceneData& scene, const SarBuildOptions& options, SarImage& out,
           std::atomic<bool>& cancel, std::atomic<float>& progress);

// Per-class backscatter: sigma0(theta) = a*cos(theta)^p + s*exp(-(theta/w)^2),
// theta = local incidence angle (classes 0..6 and the builder's derived ones).
struct Sigma { float a, p, s, w_deg; };
const Sigma& sigma(std::uint8_t cls) noexcept;
float backscatter(std::uint8_t cls, float cos_incidence) noexcept;
}
