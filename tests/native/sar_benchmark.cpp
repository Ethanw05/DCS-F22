// Stored ground-map picture: timings of the background work at 1024 x 1024 and
// 2048 x 2048 scene input (tile assembly, scene finish, image build with the
// time of every builder pass, cancel latency). Prints the numbers; fails only
// on a wrong result or a cancel that takes longer than the 50 ms budget.
// Targets on one core: build <= 350 ms at 1024 x 1024, <= 1000 ms at 2048 x 2048.
#include "SarImageBuilder.h"
#include <array>
#include <chrono>
#include <iostream>
#include <thread>

namespace {
using namespace SarScene;
using Clock = std::chrono::steady_clock;
double ms(Clock::time_point from) { return std::chrono::duration<double, std::milli>(Clock::now() - from).count(); }
unsigned failures{};
void require(bool condition, const char* description) {
    if (!condition) { ++failures; std::cout << "FAIL " << description << '\n'; }
}
double ground_height(double n, double e) { return 400 + 60 * std::sin(n / 310) * std::cos(e / 270) + 8 * std::sin(n / 23 + e / 31); }

Terrain terrain_for(const Plan& p) {
    Terrain t;
    for (int r = 0; r < terrain_points; ++r) for (int c = 0; c < terrain_points; ++c) {
        const auto g = terrain_ground(p, r, c);
        t.height.push_back(static_cast<float>(ground_height(g.n, g.e))); t.valid.push_back(1);
    }
    return t;
}
TileFrame frame_for(const Plan& p, int i, int j) {
    const auto t = tile(p, i, j);
    TileFrame f;
    f.width = f.height = tile_pixels; f.ortho_format = 16; f.depth_format = 41;
    f.camera_n = t.camera_n; f.camera_e = t.camera_e; f.camera_alt = t.camera_alt; f.near_m = t.near_m; f.far_m = t.far_m;
    const std::size_t pixels = static_cast<std::size_t>(tile_pixels) * tile_pixels;
    f.ortho.assign(pixels * 8, 0); f.depth.assign(pixels * 4, 0);
    for (int r = 0; r < tile_pixels; ++r) for (int c = 0; c < tile_pixels; ++c) {
        const int row = j * tile_pixels + r, col = i * tile_pixels + c;
        const auto g = sample_ground(p, row, col);
        const float depth = static_cast<float>(depth_from_height(ground_height(g.n, g.e)));
        // Blocks of pavement (0.02), grass (0.55) and forest (0.80 -> about 0.87 compensated).
        const int patch = (row / 97 + col / 131) % 6;
        const float raw = static_cast<float>((patch == 0 || patch == 3 ? 0.02 : patch == 4 ? 0.80 : 0.55) * 0.2 / std::pow((t.near_m + r * p.gsd) / 1000, 3));
        const std::size_t index = stored_index(0, tile_pixels - 1 - r, c);
        std::memcpy(f.depth.data() + index * 4, &depth, 4);
        std::memcpy(f.ortho.data() + index * 8, &raw, 4);
    }
    return f;
}
void run(double size_m, double res_m, int expected_grid, double target_ms) {
    auto plan = SarScene::plan(30000, 4000, size_m, res_m, 0, 0, 6000);
    require(plan.valid && plan.grid == expected_grid, "plan grid");
    Assembler assembler;
    (void)assembler.begin(plan, terrain_for(plan));
    double add_ms = 0; int frames = 0;
    for (int j = 0; j < plan.tiles; ++j) for (int i = 0; i < plan.tiles; ++i) {
        const auto frame = frame_for(plan, i, j); // Synthesis is not timed.
        for (int k = 0; k < frames_per_tile; ++k) {
            const auto t0 = Clock::now();
            require(assembler.add(i, j, frame), "tile frame accepted");
            add_ms += ms(t0); ++frames;
        }
    }
    std::vector<Object> objects;
    for (int k = 0; k < 40; ++k) {
        Object o; const auto g = offset(plan, -size_m / 3 + k * size_m / 60, std::sin(k * 1.7) * size_m / 3);
        o.n = g.n; o.e = g.e; o.yaw = static_cast<float>(k * 0.4); o.length = 7; o.width = 3; o.height = 2.6f; o.moving = k % 5 == 0;
        o.vn = o.moving ? 4.f : 0.f;
        if (k % 4 == 1) { o.length = 16; o.width = 12; o.height = 4.5f; }                                  // Parked aircraft.
        if (k % 8 == 2) { o.kind = SarScene::structure; o.length = 12; o.width = 10; o.height = 6; }       // Static object.
        objects.push_back(o);
    }
    SarSceneData scene;
    auto t0 = Clock::now();
    require(assembler.finish(parse_runways("30000,4000,45,2500,45"), objects, scene), "scene finished");
    const double finish_ms = ms(t0);
    SarImageBuilder::SarImage image;
    std::atomic<bool> cancel{}; std::atomic<float> progress{};
    double best = 1e30;
    SarImageBuilder::SarBuildTimings timings, best_timings;
    SarImageBuilder::SarBuildOptions options{plan.achieved_res_m, 4, 42};
    options.timings = &timings;
    for (int repeat = 0; repeat < 5; ++repeat) {
        t0 = Clock::now();
        require(SarImageBuilder::build(scene, options, image, cancel, progress), "image built");
        const double elapsed = ms(t0);
        if (elapsed < best) { best = elapsed; best_timings = timings; }
    }
    std::array<std::size_t, class_count> classes{};
    for (const auto c : scene.cls) ++classes[std::min<std::size_t>(c, class_count - 1)];
    // Cancel latency, measured from the moment the flag is set.
    double latency = 0;
    for (const float at : {0.02f, 0.12f, 0.3f, 0.6f, 0.92f, 0.97f}) {
        cancel = false; progress = 0;
        Clock::time_point pressed;
        std::thread canceller([&] { while (progress.load() < at) std::this_thread::yield(); pressed = Clock::now(); cancel = true; });
        const bool ok = SarImageBuilder::build(scene, {plan.achieved_res_m, 4, 42}, image, cancel, progress);
        const auto returned = Clock::now();
        canceller.join();
        require(!ok, "cancelled build returns false");
        latency = std::max(latency, std::chrono::duration<double, std::milli>(returned - pressed).count());
    }
    require(latency < 50, "cancel latency under 50 ms");
    // Finish is the other long step of the worker: cancel must cut it short too.
    Assembler again; (void)again.begin(plan, terrain_for(plan));
    std::atomic<bool> stop{true}; SarSceneData unused;
    t0 = Clock::now();
    require(!again.finish({}, {}, unused, &stop), "cancelled finish returns false");
    const double cancelled_finish_ms = ms(t0);
    std::cout << "scene " << plan.grid << "x" << plan.grid << " (" << plan.tiles << "x" << plan.tiles << " tiles, gsd " << plan.gsd << " m): "
        << "tile frame add " << add_ms / frames << " ms each (" << frames << " frames), scene finish " << finish_ms << " ms, image build "
        << best << " ms (best of 5; target " << target_ms << " ms" << (best <= target_ms ? ", met" : ", MISSED") << "), cancel latency max " << latency
        << " ms, cancelled finish " << cancelled_finish_ms << " ms\n";
    std::cout << "  scene: " << scene.objects.size() << " standing units, " << scene.movers.size() << " movers; class share water/paved/grass/forest/desert/structure/vehicle";
    for (const auto count : classes) std::cout << ' ' << 100 * count / scene.cls.size() << '%';
    std::cout << "\n";
    for (int stage = 0; stage < SarImageBuilder::SarBuildTimings::count; ++stage)
        std::cout << "  " << SarImageBuilder::SarBuildTimings::names[stage] << ": " << best_timings.ms[stage] << " ms\n";
}
}

int main() {
    run(900, 2.0, 1024, 350);
    run(4000, 3.0, 2048, 1000);
    return failures ? 1 : 0;
}
