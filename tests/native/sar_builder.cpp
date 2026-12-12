// Stored ground-map picture, image builder invariants on synthetic scenes
// (game art for a cockpit display): radar shadow on the far side of a box and
// in the shadow mask, paved darker than grass at all three display levels, no
// empty corners, soft forest shadows, displaced mover streaks, "radar at
// bottom" orientation, determinism per seed, cancellation and refusal or clean
// handling of unusable scenes. Pure logic.
#include "SarImageBuilder.h"
#include "SarImageObjects.h"
#include <algorithm>
#include <chrono>
#include <cmath>
#include <iostream>
#include <limits>
#include <thread>

namespace {
using namespace SarImageBuilder;
unsigned checks{}, failures{};
void require(bool condition, const char* description) {
    ++checks;
    if (!condition) { ++failures; std::cout << "FAIL " << description << '\n'; }
}
constexpr double size_m = 400, ground_range = 8000, radar_alt = 2100, ground_alt = 100;

// Flat field seen from the south (look north, right = east): west half grass,
// east half paved.
SarSceneData field(int grid = 512) {
    SarSceneData s;
    s.grid = grid; s.gsd = size_m * 1.1 / grid;
    s.range_n = 1; s.range_e = 0; s.cross_n = 0; s.cross_e = 1;
    s.center_n = 0; s.center_e = 0; s.size_m = size_m;
    s.origin_n = -(grid - 1) / 2.0 * s.gsd; s.origin_e = -(grid - 1) / 2.0 * s.gsd;
    s.radar_n = -ground_range; s.radar_e = 0; s.radar_alt = radar_alt;
    const std::size_t n = static_cast<std::size_t>(grid) * grid;
    s.height.assign(n, static_cast<float>(ground_alt)); s.intensity.assign(n, 0.f); s.cls.assign(n, SarScene::grass);
    for (int r = 0; r < grid; ++r) for (int c = 0; c < grid; ++c) {
        const std::size_t g = static_cast<std::size_t>(r) * grid + c;
        const bool east = c >= grid / 2;
        s.cls[g] = east ? SarScene::paved : SarScene::grass;
        s.intensity[g] = SarScene::nominal_intensity[s.cls[g]];
    }
    return s;
}
// Raises a level box (north/east centre, metres) straight into the height grid.
void raise(SarSceneData& s, double n, double e, double half, float height, std::uint8_t cls) {
    for (int r = 0; r < s.grid; ++r) for (int c = 0; c < s.grid; ++c) {
        const double pn = s.origin_n + r * s.gsd, pe = s.origin_e + c * s.gsd;
        if (std::abs(pn - n) > half || std::abs(pe - e) > half) continue;
        const std::size_t g = static_cast<std::size_t>(r) * s.grid + c;
        s.height[g] = static_cast<float>(ground_alt) + height; s.cls[g] = cls;
    }
}
struct Built { bool ok{}; SarImage image; float progress{}; };
Built run(const SarSceneData& s, const SarBuildOptions& options = {}) {
    Built b;
    std::atomic<bool> cancel{}; std::atomic<float> progress{};
    b.ok = build(s, options, b.image, cancel, progress);
    b.progress = progress.load();
    return b;
}
// Image pixel of a ground point: +u east (right of the look), +v south (toward the radar).
int column(double e) { return static_cast<int>((e + size_m / 2) / size_m * SarScene::image_pixels); }
int row(double n) { return static_cast<int>((size_m / 2 - n) / size_m * SarScene::image_pixels); }
struct Stats { double mean{}, shadow{}; };
Stats region(const SarImage& image, double n0, double n1, double e0, double e1) {
    Stats s; int count = 0;
    for (int v = row(n1); v <= row(n0); ++v) for (int u = column(e0); u <= column(e1); ++u) {
        const std::size_t i = static_cast<std::size_t>(v) * image.size + u;
        s.mean += image.pixels[i]; s.shadow += image.shadow[i]; ++count;
    }
    s.mean /= count; s.shadow /= count;
    return s;
}

double peak(const SarImage& image, double n0, double n1, double e0, double e1) {
    int most = 0;
    for (int v = row(n1); v <= row(n0); ++v) for (int u = column(e0); u <= column(e1); ++u)
        most = std::max<int>(most, image.pixels[static_cast<std::size_t>(v) * image.size + u]);
    return most;
}

void invariants() {
    auto scene = field();
    // 30 m box, 15 m tall, in the grass half: its shadow is 60 m long (depression about 14 degrees).
    raise(scene, 0, -100, 15, 15, SarScene::structure);
    const auto built = run(scene, {0.5, 4, 11});
    require(built.ok && built.progress == 1.f, "builder succeeds and reports full progress");
    const auto& image = built.image;
    const std::size_t pixels = static_cast<std::size_t>(SarScene::image_pixels) * SarScene::image_pixels;
    require(image.size == SarScene::image_pixels && image.pixels.size() == pixels && image.shadow.size() == pixels && image.height.size() == pixels
        && std::abs(image.pixel_m - size_m / SarScene::image_pixels) < 1e-12, "image is 1024 x 1024 with shadow mask and heights");
    const auto grass = region(image, -150, 150, -190, -150), paved = region(image, -150, 150, 30, 190);
    require(grass.mean > paved.mean + 40, "paved ground is much darker than grass");
    require(grass.shadow == 0 && paved.shadow == 0, "open flat ground is not in shadow");
    const auto behind = region(image, 22, 60, -110, -90), front = region(image, -60, -22, -110, -90), beyond = region(image, 95, 150, -110, -90);
    require(behind.shadow > 0.98 && behind.mean < grass.mean * 0.35, "the far side of the box is in radar shadow and dark");
    require(front.shadow == 0 && std::abs(front.mean - grass.mean) < 25, "the near side of the box is lit");
    require(beyond.shadow == 0, "the shadow ends where the line of sight clears the box");
    const auto beside = region(image, 22, 60, -160, -130);
    require(beside.shadow == 0, "the shadow does not spread sideways");
    const auto roof = region(image, -8, 8, -108, -92);
    require(roof.shadow == 0, "the lit roof is not flagged as shadow");
    // Heights for pixel queries.
    const std::size_t on_box = static_cast<std::size_t>(row(0)) * image.size + column(-100), open = static_cast<std::size_t>(row(100)) * image.size + column(100);
    require(std::abs(image.height[on_box] - (ground_alt + 15)) < 0.5 && std::abs(image.height[open] - ground_alt) < 1e-3, "query heights follow the scene surface");
    // The near edge faces the radar: a bright wall return on the radar side of the box.
    const auto wall = region(image, -16.2, -14.6, -110, -90);
    require(wall.mean > grass.mean + 10, "the radar-facing wall is brighter than the ground");

    // Determinism.
    const auto again = run(scene, {0.5, 4, 11});
    require(again.ok && again.image.pixels == image.pixels && again.image.shadow == image.shadow && again.image.height == image.height, "same scene, options and seed give the identical image");
    const auto other = run(scene, {0.5, 4, 12});
    require(other.ok && other.image.pixels != image.pixels && other.image.shadow == image.shadow, "another seed changes the speckle only");
    // More looks -> smoother grass.
    const auto variance = [](const SarImage& im) {
        double sum = 0, squares = 0; int count = 0;
        for (int v = row(150); v <= row(-150); ++v) for (int u = column(-190); u <= column(-150); ++u) {
            const double x = im.pixels[static_cast<std::size_t>(v) * im.size + u]; sum += x; squares += x * x; ++count;
        }
        return squares / count - (sum / count) * (sum / count);
    };
    SarBuildOptions one{0.5, 1, 11}, sixteen{0.5, 16, 11};
    one.level_looks = sixteen.level_looks = false; // Explicit looks instead of the level table.
    const auto single = run(scene, one), many = run(scene, sixteen);
    require(single.ok && many.ok && variance(many.image) < variance(single.image) * 0.5, "more looks reduce the speckle");
    // Ground-fixed detail follows ground_seed, not the speckle seed.
    SarBuildOptions ground{0.5, 4, 11};
    ground.ground_seed = 5;
    const auto textured = run(scene, ground);
    require(textured.ok && textured.image.pixels != image.pixels && textured.image.shadow == image.shadow, "ground_seed changes the ground texture only");
}

void orientation() {
    // One tall reflector toward the far right corner: it must appear top right.
    auto scene = field();
    raise(scene, 150, 150, 6, 12, SarScene::vehicle);
    const auto built = run(scene, {0.5, 4, 3});
    require(built.ok, "orientation scene builds");
    double best = -1; int best_u = 0, best_v = 0;
    for (int v = 0; v < 1024; v += 2) for (int u = 0; u < 1024; u += 2) {
        double sum = 0;
        for (int dv = 0; dv < 8 && v + dv < 1024; ++dv) for (int du = 0; du < 8 && u + du < 1024; ++du) sum += built.image.pixels[static_cast<std::size_t>(v + dv) * 1024 + u + du];
        if (sum > best) { best = sum; best_u = u; best_v = v; }
    }
    require(std::abs(best_u - column(150)) < 40 && std::abs(best_v - row(150)) < 60, "far-right ground appears top right: radar at the bottom, +u right of the look");
    // The same scene looked at from the north (radar north of the patch): the image turns by 180 degrees.
    SarSceneData turned = scene;
    turned.range_n = -1; turned.cross_e = -1; turned.radar_n = ground_range;
    turned.origin_n = -scene.origin_n; turned.origin_e = -scene.origin_e;
    const std::size_t n = scene.height.size();
    for (std::size_t i = 0; i < n; ++i) { turned.height[i] = scene.height[n - 1 - i]; turned.cls[i] = scene.cls[n - 1 - i]; turned.intensity[i] = scene.intensity[n - 1 - i]; }
    const auto back = run(turned, {0.5, 4, 3});
    require(back.ok, "turned scene builds");
    const auto dark = [&](const SarImage& im, int u0, int u1) { double sum = 0; for (int v = 400; v < 600; ++v) for (int u = u0; u < u1; ++u) sum += im.pixels[static_cast<std::size_t>(v) * 1024 + u]; return sum; };
    require(dark(built.image, 100, 400) > dark(built.image, 620, 920) * 2, "looking north, the grass (west) half is on the left");
    require(dark(back.image, 620, 920) > dark(back.image, 100, 400) * 2, "looking south, the grass (west) half is on the right");
}

void units() {
    // A parked truck from the object list: drawn by the builder, not by the scene.
    auto scene = field();
    SarScene::Object truck; truck.n = 0; truck.e = -100; truck.length = 8; truck.width = 3; truck.height = 2.6f; truck.kind = SarScene::vehicle;
    const auto empty = run(scene, {0.5, 4, 5});
    scene.objects.push_back(truck);
    const auto with = run(scene, {0.5, 4, 5});
    require(empty.ok && with.ok && empty.image.pixels != with.image.pixels, "a unit box changes the picture");
    // 2.6 m tall at a depression of 14 degrees: about 10 m of shadow behind the body (at least 5.7 m behind a low deck).
    const auto behind = region(with.image, 4.6, 8.4, -100.8, -99.2);
    require(behind.shadow > 0.9 && region(empty.image, 4.6, 8.4, -100.8, -99.2).shadow == 0, "a unit box casts a shadow on its far side");
    require(region(with.image, -14, -6, -101, -99).shadow == 0, "no shadow in front of the unit");
    const std::size_t on = static_cast<std::size_t>(row(0)) * 1024 + column(-100);
    require(std::abs(with.image.height[on] - ground_alt) < 1e-3, "query heights stay on the ground under a drawn unit");
    require(peak(with.image, -6, 6, -104, -96) > peak(empty.image, -6, 6, -104, -96) + 60, "the unit shows bright point returns");
    // The same truck with a type text of a known aircraft becomes an airframe-sized signature.
    auto parked = field();
    SarScene::Object jet = truck; jet.length = 16; jet.width = 12; jet.height = 4.5f;
    const char name[] = "F-16C_50";
    std::copy(std::begin(name), std::end(name), jet.type.begin());
    parked.objects.push_back(jet);
    const auto aircraft = run(parked, {0.5, 4, 5});
    require(aircraft.ok && peak(aircraft.image, -12, 12, -110, -90) > 200, "a parked aircraft shows strong point returns");
}

void movers() {
    // A truck driving away from the radar at 3 m/s on the paved half: the return is
    // displaced in cross-range by -R * v_radial / v_platform (about -96 m with the
    // default 250 m/s platform and an unknown look side), its shadow stays.
    auto scene = field();
    SarScene::Object truck; truck.n = 50; truck.e = 150; truck.length = 7; truck.width = 3; truck.height = 2.6f; truck.kind = SarScene::vehicle;
    const auto parked_scene = [&] { auto s = scene; s.objects.push_back(truck); return s; }();
    truck.moving = true; truck.vn = 3;
    scene.movers.push_back(truck);
    const auto moving = run(scene, {0.5, 4, 5}), parked = run(parked_scene, {0.5, 4, 5}), empty = run(field(), {0.5, 4, 5});
    require(moving.ok && parked.ok && empty.ok, "mover scenes build");
    const double slant = std::hypot(ground_range + 50, radar_alt - ground_alt - 1.3);
    const double shift = -slant * (3 * (ground_range + 50) / slant) / 250;
    require(shift < -90 && shift > -100, "expected displacement is about -96 m");
    const double background = peak(empty.image, 44, 56, 150 + shift - 12, 150 + shift + 12);
    const double streak = peak(moving.image, 44, 56, 150 + shift - 12, 150 + shift + 12);
    require(streak > background + 80 && streak > 200, "the mover's return is a bright streak displaced in cross-range");
    require(peak(parked.image, 44, 56, 150 + shift - 12, 150 + shift + 12) < background + 40, "a standing unit is not displaced");
    require(peak(moving.image, 46, 54, 147, 153) < peak(parked.image, 46, 54, 147, 153) - 60, "no return where the mover really is");
    require(region(moving.image, 54.5, 59, 149.3, 150.7).shadow > 0.9, "the mover's shadow stays at its true position");
    require(region(moving.image, 44, 56, 150 + shift - 12, 150 + shift + 12).shadow == 0, "no shadow under the displaced streak");
    // The streak is long in cross-range and narrow in range.
    int wide = 0, tall = 0;
    for (int u = column(150 + shift - 12); u <= column(150 + shift + 12); ++u) {
        int most = 0;
        for (int v = row(56); v <= row(44); ++v) most = std::max<int>(most, moving.image.pixels[static_cast<std::size_t>(v) * 1024 + u]);
        wide += most > background + 50;
    }
    for (int v = row(56); v <= row(44); ++v) {
        int most = 0;
        for (int u = column(150 + shift - 12); u <= column(150 + shift + 12); ++u) most = std::max<int>(most, moving.image.pixels[static_cast<std::size_t>(v) * 1024 + u]);
        tall += most > background + 50;
    }
    require(wide >= 8 && wide > tall, "the streak is smeared along cross-range");
    // The patch left of the track mirrors the displacement.
    auto left = scene; left.look_side = -1; left.platform_vn = 0; left.platform_ve = -250;
    const auto mirrored = run(left, {0.5, 4, 5});
    require(mirrored.ok && peak(mirrored.image, 44, 56, 150 + shift - 12, 150 + shift + 12) < background + 40, "the look side sets the direction of the displacement");
}

// Flat grass seen along `look_deg` with a paved strip (a runway across the look
// direction) through the middle, sized like the game's three stored-map levels.
SarSceneData level_scene(double size, int grid, double look_deg, bool strip) {
    SarSceneData s;
    const double az = look_deg * 3.14159265358979323846 / 180, footprint = size * 1.1;
    s.grid = grid; s.gsd = footprint / grid;
    s.range_n = std::cos(az); s.range_e = std::sin(az); s.cross_n = -s.range_e; s.cross_e = s.range_n;
    s.center_n = 1200; s.center_e = -700; s.size_m = size;
    const double half = (grid - 1) / 2.0 * s.gsd;
    s.origin_n = s.center_n - half * (s.range_n + s.cross_n); s.origin_e = s.center_e - half * (s.range_e + s.cross_e);
    s.radar_n = s.center_n - 40000 * s.range_n; s.radar_e = s.center_e - 40000 * s.range_e; s.radar_alt = 9100;
    s.look_az = az;
    const std::size_t n = static_cast<std::size_t>(grid) * grid;
    s.height.assign(n, 100.f); s.intensity.assign(n, 0.55f); s.cls.assign(n, SarScene::grass);
    if (strip) for (int r = grid / 2 - grid / 20; r < grid / 2 + grid / 20; ++r) for (int c = 0; c < grid; ++c) {
        const std::size_t g = static_cast<std::size_t>(r) * grid + c;
        s.cls[g] = SarScene::paved; s.intensity[g] = 0.02f;
    }
    return s;
}
Stats block(const SarImage& image, int v0, int v1, int u0, int u1) {
    Stats s; int count = 0;
    for (int v = v0; v < v1; ++v) for (int u = u0; u < u1; ++u) {
        const std::size_t i = static_cast<std::size_t>(v) * image.size + u;
        s.mean += image.pixels[i]; s.shadow += image.shadow[i]; ++count;
    }
    s.mean /= count; s.shadow /= count;
    return s;
}
void levels() {
    struct Level { const char* name; double size, res; };
    for (const Level& level : {Level{"WIDE", 4000, 3.0}, Level{"MED", 1200, 1.0}, Level{"FINE", 400, 0.3}}) {
        const auto scene = level_scene(level.size, 1024, 340, true);
        const double rho = std::max({level.res, 2 * scene.gsd, level.size / 1024});
        const auto built = run(scene, {rho, 1, 5});
        require(built.ok, "level scene builds");
        const auto runway = block(built.image, 480, 544, 40, 984);
        const auto far_grass = block(built.image, 60, 400, 40, 984), near_grass = block(built.image, 624, 964, 40, 984);
        const double grass = 0.5 * (far_grass.mean + near_grass.mean);
        std::cout << level.name << ": runway " << runway.mean << ", grass " << grass << '\n';
        require(runway.mean + 30 < grass && runway.mean < 0.55 * grass, "the runway is clearly darker than grass at this level");
        require(grass > 60 && grass < 130 && std::abs(far_grass.mean - near_grass.mean) < 20, "grass is an even mid grey");
        require(runway.shadow == 0 && far_grass.shadow == 0, "flat ground is not flagged as shadow at this level");
        // No empty corners: the gathered footprint covers the displayed square at any look direction.
        for (const int v : {0, 1000}) for (const int u : {0, 1000}) {
            const auto corner = block(built.image, v, v + 24, u, u + 24);
            require(corner.mean > 0.6 * grass && corner.mean < 1.5 * grass, "picture corners are filled with ground");
        }
        int black = 0;
        for (const auto p : built.image.pixels) black += p == 0;
        require(black < 1024 * 1024 / 200, "no empty areas in the picture");
    }
    // The same for a diagonal look.
    const auto diagonal = run(level_scene(1200, 512, 35, false), {1.29, 1, 5});
    require(diagonal.ok, "diagonal look builds");
    const double middle = block(diagonal.image, 400, 624, 400, 624).mean;
    for (const int v : {0, 1000}) for (const int u : {0, 1000})
        require(std::abs(block(diagonal.image, v, v + 24, u, u + 24).mean - middle) < 0.3 * middle, "a diagonal look leaves no empty corners");
}

void scenery() {
    // A map building carries its model's own box: a type word names the shape only.
    auto scene = field();
    SarScene::Object hall; hall.n = -50; hall.e = -100; hall.length = 40; hall.width = 20; hall.height = 12; hall.kind = SarScene::structure;
    hall.category = 5; hall.measured = true;
    const char name[] = "hangar_small";
    std::copy(std::begin(name), std::end(name), hall.type.begin());
    scene.objects.push_back(hall);
    std::vector<SarImageDetail::Box> boxes, movers;
    SarImageDetail::classify(scene, boxes, movers);
    require(boxes.size() == 1 && boxes[0].length == 40 && boxes[0].width == 20 && std::abs(boxes[0].height + boxes[0].ridge - 12) < 1e-9, "a measured building keeps its own size");
    auto typical = scene; typical.objects[0].measured = false;
    boxes.clear();
    SarImageDetail::classify(typical, boxes, movers);
    require(boxes.size() == 1 && boxes[0].length == 46 && std::abs(boxes[0].height + boxes[0].ridge - 14) < 1e-9, "an unmeasured one takes the typical size of its type");
    const auto built = run(scene, {0.5, 4, 21});
    // 12 m tall at 14 degrees: 48 m of shadow north of the far wall (n = -30).
    require(built.ok && region(built.image, -24, 6, -106, -94).shadow > 0.9 && region(built.image, -110, -80, -106, -94).shadow == 0,
        "a map building throws its full shadow");

    // Single trees from the game's forest stand on any ground class.
    auto bare = field();
    const auto empty = run(bare, {0.5, 4, 22});
    for (int k = 0; k < 6; ++k) bare.trees.push_back({-40.0, -170.0 + 12 * k, 16.f, 4.5f});
    const auto planted = run(bare, {0.5, 4, 22});
    const auto behind = region(planted.image, -30, -10, -172, -108);
    std::cout << "trees: shadow behind the row " << behind.shadow << ", crowns " << region(planted.image, -43, -37, -172, -108).mean
              << " against " << region(empty.image, -43, -37, -172, -108).mean << '\n';
    require(empty.ok && planted.ok && region(empty.image, -30, -10, -172, -108).shadow == 0 && behind.shadow > 0.25,
        "a row of real trees throws shadows on grass");
    require(region(planted.image, -80, -52, -172, -108).shadow == 0, "no shadow on the radar side of the row");
    require(peak(planted.image, -45, -35, -172, -108) > peak(empty.image, -45, -35, -172, -108), "real crowns return more than the grass under them");

    // A complete tree list replaces the generated forest; an incomplete one adds to it.
    auto wood = field();
    for (int r = 0; r < wood.grid; ++r) for (int c = 0; c < wood.grid; ++c) {
        const double pn = wood.origin_n + r * wood.gsd, pe = wood.origin_e + c * wood.gsd;
        if (std::abs(pn) > 8 || pe < -180 || pe > -110) continue;
        const std::size_t g = static_cast<std::size_t>(r) * wood.grid + c;
        wood.cls[g] = SarScene::forest; wood.intensity[g] = 0.87f;
    }
    wood.trees.push_back({-120.0, -40.0, 14.f, 4.f}); // One real tree, far from the belt.
    const auto generated = run(wood, {0.5, 4, 23});
    wood.trees_known = true;
    const auto known = run(wood, {0.5, 4, 23});
    require(generated.ok && known.ok && region(generated.image, 14, 30, -175, -115).shadow > 0.9, "an incomplete tree list leaves the generated forest standing");
    require(region(known.image, 14, 30, -175, -115).shadow == 0, "a complete tree list grows no generated trees");

    // Unusable trees are skipped, not drawn and not fatal.
    auto bad = field();
    bad.trees = {{std::nan(""), 0, 10, 3}, {0, 0, 0, 3}, {0, 0, 10, -1}, {1e9, 1e9, 10, 3}, {0, 0, std::nanf(""), 3}, {-190, -190, 1e6f, 1e6f}};
    require(run(bad, {0.5, 4, 22}).ok, "unusable trees do not stop the build");
}

void forest() {
    // A belt of trees (class 3 on bare ground) beside a solid 12 m box: both throw a
    // shadow away from the radar, the foliage one is ragged and lets ground through.
    auto scene = field();
    for (int r = 0; r < scene.grid; ++r) for (int c = 0; c < scene.grid; ++c) {
        const double pn = scene.origin_n + r * scene.gsd, pe = scene.origin_e + c * scene.gsd;
        if (std::abs(pn) > 8 || pe < -180 || pe > -110) continue;
        const std::size_t g = static_cast<std::size_t>(r) * scene.grid + c;
        scene.cls[g] = SarScene::forest; scene.intensity[g] = 0.87f;
    }
    raise(scene, 0, -60, 8, 12, SarScene::structure);
    const auto built = run(scene, {0.5, 4, 11});
    require(built.ok, "forest scene builds");
    const auto grass = region(built.image, -150, -60, -190, -30);
    // Shadows start at the far edge (n = 8); the 12 m box reaches 48 m behind it, the crowns (8 .. 15 m) 30 .. 60 m.
    const auto crown = region(built.image, -10, 6, -175, -115);
    const auto leaf_deep = region(built.image, 14, 30, -175, -115), box_deep = region(built.image, 14, 30, -66, -54);
    const auto leaf_tip = region(built.image, 30, 52, -175, -115), box_tip = region(built.image, 30, 52, -66, -54);
    std::cout << "forest: grass " << grass.mean << ", crowns " << crown.mean << ", foliage shadow " << leaf_deep.mean << " / " << leaf_tip.mean
              << " (mask " << leaf_deep.shadow << " / " << leaf_tip.shadow << "), box shadow " << box_deep.mean << " / " << box_tip.mean
              << " (mask " << box_deep.shadow << " / " << box_tip.shadow << ")\n";
    require(crown.mean > grass.mean + 15, "tree crowns are brighter than grass");
    require(leaf_deep.mean < grass.mean * 0.5 && leaf_deep.shadow > 0.9, "trees throw a shadow on their far side, marked in the mask");
    require(box_deep.shadow > 0.98 && box_tip.shadow > 0.9 && box_deep.mean < grass.mean * 0.35, "the solid box shadow is black and fully masked");
    require(leaf_deep.mean > box_deep.mean + 3 && leaf_tip.mean > box_tip.mean + 12, "a forest shadow is lighter than a solid box shadow");
    require(leaf_tip.shadow > 0.3 && leaf_tip.shadow < 0.97, "a forest shadow is ragged in the shadow mask");
    require(region(built.image, -60, -20, -175, -115).shadow == 0, "no shadow on the radar side of the trees");
    // The trees stand where the ground says, whatever the speckle seed.
    const auto again = run(scene, {0.5, 4, 12});
    require(again.ok && again.image.shadow == built.image.shadow, "trees are ground-fixed");
}

void refusals() {
    auto scene = field(128);
    SarImage image; std::atomic<bool> cancel{}; std::atomic<float> progress{};
    cancel = true;
    require(!build(scene, {}, image, cancel, progress), "a cancelled build returns false");
    cancel = false;
    auto broken = scene; broken.cls.pop_back();
    require(!build(broken, {}, image, cancel, progress), "inconsistent grids are refused");
    broken = scene; broken.gsd = 0;
    require(!build(broken, {}, image, cancel, progress), "a zero sample spacing is refused");
    broken = scene; broken.radar_alt = std::nan("");
    require(!build(broken, {}, image, cancel, progress), "a non-finite radar position is refused");
    broken = scene; broken.radar_n = 0;
    require(!build(broken, {}, image, cancel, progress), "a radar above the patch is refused");
    SarBuildOptions options; options.rho = std::nan("");
    require(!build(scene, options, image, cancel, progress), "a non-finite resolution is refused");
    options = {}; options.looks = 0; options.rho = 0;
    require(build(scene, options, image, cancel, progress), "out-of-range looks and resolution are clamped");
    options.looks = 1000; options.rho = 1000;
    require(build(scene, options, image, cancel, progress), "huge looks and resolution are clamped");
    auto odd = scene; odd.cls[77] = 7;
    require(!build(odd, {}, image, cancel, progress), "classes above 6 are rejected");
    odd.cls[77] = 6;
    require(build(odd, {}, image, cancel, progress), "class 6 in the grid is accepted");
    // Class reflectivity ordering at a moderate incidence angle.
    const float c = std::cos(70 * 3.14159265f / 180);
    require(backscatter(SarScene::water, c) < backscatter(SarScene::paved, c) && backscatter(SarScene::paved, c) < backscatter(SarScene::desert, c)
        && backscatter(SarScene::desert, c) < backscatter(SarScene::grass, c) && backscatter(SarScene::grass, c) < backscatter(SarScene::forest, c),
        "water < paved < desert < grass < forest away from the mirror direction");
    require(backscatter(SarScene::paved, 1.f) > backscatter(SarScene::grass, 1.f), "smooth surfaces flash at normal incidence");
}

void degenerate() {
    SarImage image; std::atomic<bool> cancel{}; std::atomic<float> progress{};
    const std::size_t pixels = static_cast<std::size_t>(SarScene::image_pixels) * SarScene::image_pixels;
    // All water: a dark but complete picture.
    auto sea = field(256);
    for (auto& c : sea.cls) c = SarScene::water;
    for (auto& v : sea.intensity) v = 0;
    require(build(sea, {0.5, 4, 1}, image, cancel, progress) && image.pixels.size() == pixels, "an all-water scene builds");
    double mean = 0; int masked = 0;
    for (const auto p : image.pixels) mean += p;
    for (const auto m : image.shadow) masked += m;
    require(mean / static_cast<double>(pixels) < 40 && masked == 0, "water is dark and not flagged as shadow");
    // No objects at all is the normal case of field(); every class at once, too.
    auto mixed = field(256);
    for (std::size_t i = 0; i < mixed.cls.size(); ++i) { mixed.cls[i] = static_cast<std::uint8_t>((i / 37) % 7); mixed.intensity[i] = SarScene::nominal_intensity[mixed.cls[i]]; }
    require(build(mixed, {0.5, 4, 1}, image, cancel, progress), "a scene of all seven classes builds");
    // Unusable heights: a few are replaced, none usable is refused.
    auto holes = field(256);
    for (std::size_t i = 0; i < holes.height.size(); i += 5) holes.height[i] = std::nanf("");
    holes.height[1000] = std::numeric_limits<float>::infinity(); holes.height[2001] = -1.0e30f;
    require(build(holes, {0.5, 4, 1}, image, cancel, progress), "non-finite heights are replaced");
    bool finite = true;
    for (const float h : image.height) finite = finite && std::isfinite(h) && std::abs(h - ground_alt) < 1e-3;
    require(finite, "query heights stay finite where the scene had none");
    for (auto& h : holes.height) h = std::nanf("");
    require(!build(holes, {0.5, 4, 1}, image, cancel, progress), "a scene without any usable height is refused");
    auto wild = field(256);
    for (std::size_t i = 0; i < wild.intensity.size(); i += 3) wild.intensity[i] = (i % 2) != 0 ? std::nanf("") : -5.f;
    wild.intensity[9] = std::numeric_limits<float>::infinity();
    require(build(wild, {0.5, 4, 1}, image, cancel, progress), "unusable intensities are ignored");
    // Terrain as high as the radar cannot be imaged.
    auto wall = field(256);
    for (auto& h : wall.height) h = static_cast<float>(radar_alt + 10);
    require(!build(wall, {0.5, 4, 1}, image, cancel, progress), "terrain above the radar is refused");
    auto cliff = field(256);
    for (std::size_t i = 0; i < cliff.height.size(); i += 2) cliff.height[i] = 90000.f;
    (void)build(cliff, {0.5, 4, 1}, image, cancel, progress); // Either answer; must return.
    // Tiny grids.
    for (const int grid : {1, 2, 3}) require(!build(field(grid), {0.5, 4, 1}, image, cancel, progress), "a grid under 4 samples is refused");
    for (const int grid : {4, 5, 9, 33}) {
        const bool ok = build(field(grid), {0.5, 4, 1}, image, cancel, progress);
        require(ok && image.pixels.size() == pixels && image.shadow.size() == pixels && image.height.size() == pixels, "a tiny grid builds a full-size picture");
    }
    // Odd unit records are skipped or clamped.
    auto units = field(256);
    SarScene::Object o; o.n = 0; o.e = 0; o.length = 7; o.width = 3; o.height = 2.6f;
    auto bad = o; bad.length = 0; units.objects.push_back(bad);
    bad = o; bad.n = std::nan(""); units.objects.push_back(bad);
    bad = o; bad.height = std::nanf(""); units.objects.push_back(bad);
    bad = o; bad.n = 1.0e7; units.objects.push_back(bad);              // Far outside the grid.
    bad = o; bad.length = 1.0e6f; bad.width = 1.0e6f; units.objects.push_back(bad);
    bad = o; bad.moving = true; bad.vn = std::nanf(""); units.movers.push_back(bad);
    bad = o; bad.moving = true; bad.vn = 3.0e4f; units.movers.push_back(bad);
    bad = o; bad.category = 3; bad.length = 120; bad.width = 18; bad.height = 20; units.objects.push_back(bad); // A ship.
    for (int k = 0; k < static_cast<int>(SarScene::maximum_objects); ++k) { auto more = o; more.n = k * 4 - 190; more.e = (k % 9) * 40 - 160; more.yaw = k * 0.37f; units.objects.push_back(more); }
    require(build(units, {0.5, 4, 1}, image, cancel, progress), "odd unit records do not stop the build");
    // A displayed square that is not centred in the grid, or larger than it.
    auto shifted = field(256);
    shifted.center_n = 60; shifted.center_e = -45; shifted.size_m = 250;
    require(build(shifted, {0.5, 4, 1}, image, cancel, progress), "an off-centre displayed square builds");
    shifted.size_m = 5000;
    require(build(shifted, {0.5, 4, 1}, image, cancel, progress), "a displayed square larger than the grid builds");
}

void cancellation() {
    // A full-size scene with trees, pavement and units; cancel from another thread
    // at several points of the build.
    auto scene = field(2048);
    for (int r = 0; r < scene.grid; ++r) for (int c = 0; c < scene.grid / 4; ++c) scene.cls[static_cast<std::size_t>(r) * scene.grid + c] = SarScene::forest;
    for (int k = 0; k < 40; ++k) {
        SarScene::Object o; o.n = k * 8 - 160; o.e = (k % 7) * 20 - 20; o.length = 7; o.width = 3; o.height = 2.6f; o.yaw = k * 0.4f;
        o.moving = k % 8 == 0; o.vn = 2;
        (o.moving ? scene.movers : scene.objects).push_back(o);
    }
    SarImage image;
    double worst = 0;
    for (const float at : {0.02f, 0.08f, 0.15f, 0.3f, 0.5f, 0.7f, 0.9f, 0.93f, 0.97f}) {
        std::atomic<bool> cancel{}; std::atomic<float> progress{};
        std::chrono::steady_clock::time_point pressed;
        std::thread canceller([&] {
            while (progress.load() < at) std::this_thread::yield();
            pressed = std::chrono::steady_clock::now();
            cancel = true;
        });
        const bool ok = build(scene, {1.0, 4, 1}, image, cancel, progress);
        const auto returned = std::chrono::steady_clock::now();
        canceller.join();
        require(!ok, "a build cancelled halfway returns false");
        worst = std::max(worst, std::chrono::duration<double, std::milli>(returned - pressed).count());
    }
    require(worst < 50, "cancel is honoured within 50 ms at 2048 x 2048");
    std::cout << "cancel latency (worst of 9 points) " << worst << " ms\n";
    // Progress never runs backwards.
    std::atomic<bool> cancel{}; std::atomic<float> progress{}; std::atomic<bool> done{}, monotonic{true};
    std::thread watcher([&] {
        float last = 0;
        while (!done.load()) { const float now = progress.load(); if (now < last) monotonic = false; last = now; std::this_thread::yield(); }
    });
    const bool ok = build(scene, {1.0, 4, 1}, image, cancel, progress);
    done = true; watcher.join();
    require(ok && monotonic.load() && progress.load() == 1.f, "progress rises monotonically to 1");
}
}

int main() {
    invariants();
    orientation();
    units();
    movers();
    levels();
    forest();
    scenery();
    refusals();
    degenerate();
    cancellation();
    std::cout << checks << " checks, " << failures << " failures\n";
    return failures ? 1 : 0;
}
