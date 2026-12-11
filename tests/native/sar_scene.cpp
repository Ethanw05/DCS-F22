// Stored ground-map picture, scene side (game art for a cockpit display):
// tile layout and footprint maths, the depth -> height model, intensity
// compensation, class mapping, tile assembly from synthetic renderer frames
// (orientation fit, rejection, terrain fallback), runway and unit painting and
// the runway text hand-off. Pure logic: no DLL, renderer or game.
#include "SarScene.h"
#include "SarSceneHost.h" // Pure scenery maths only; nothing here calls the game.
#undef small
#undef near
#undef far
#include <iostream>
#include <string>

namespace {
using namespace SarScene;
unsigned checks{}, failures{};
void require(bool condition, const char* description) {
    ++checks;
    if (!condition) { ++failures; std::cout << "FAIL " << description << '\n'; }
}
bool close_to(double a, double b, double tolerance = 1e-6) { return std::abs(a - b) <= tolerance; }

// ---- layout -------------------------------------------------------------------
void layout() {
    // Radar due south of the patch: look north, right = east.
    const auto wide = plan(30000, 0, 4000, 3.0, 0, 0, 6000);
    require(wide.valid && wide.tiles == 4 && wide.grid == 2048, "4 km / 3 m patch is capped at 4 x 4 tiles");
    require(close_to(wide.footprint, 4400) && close_to(wide.tile_side, 1100), "footprint is 10 percent larger than the displayed square");
    require(close_to(wide.gsd, 1100.0 / 512) && close_to(wide.achieved_res_m, 2 * wide.gsd), "capped patch reports the coarser achieved resolution");
    require(close_to(wide.look_n, 1) && close_to(wide.look_e, 0) && close_to(wide.right_n, 0) && close_to(wide.right_e, 1)
        && close_to(wide.look_az, 0), "look axis points from the radar to the patch, right axis is east when looking north");
    const auto medium = plan(30000, 0, 1200, 1.0, 0, 0, 6000);
    require(medium.valid && medium.tiles == 4 && close_to(medium.achieved_res_m, 2 * medium.gsd), "1.2 km / 1 m patch uses 4 x 4 tiles");
    const auto fine = plan(30000, 0, 400, 0.3, 0, 0, 6000);
    require(fine.valid && fine.tiles == 4 && fine.gsd <= 0.25 && close_to(fine.achieved_res_m, 2 * fine.gsd), "0.4 km / 0.3 m patch reaches the 0.25 m sampling floor");
    const auto small = plan(30000, 0, 100, 1.0, 0, 0, 6000);
    require(small.valid && small.tiles == 1 && small.grid == 512 && small.gsd <= 0.5 && close_to(small.achieved_res_m, 1.0),
        "a small patch needs one tile and achieves the requested resolution");
    for (const auto& p : {wide, medium, fine, small}) {
        require(p.grid <= 2048 && p.tiles * tile_pixels == p.grid && close_to(p.tile_side * p.tiles, p.footprint, 1e-9), "tiles cover the footprint exactly");
        const double target = std::max(p.res_m / 2, minimum_gsd_m);
        require(p.tiles == maximum_tiles || p.gsd <= target + 1e-9, "tile sampling meets the target unless capped");
    }
    // Tiles: contiguous in range, shifted sideways in parallel.
    bool contiguous = true, aligned = true;
    for (int i = 0; i < wide.tiles; ++i) for (int j = 0; j < wide.tiles; ++j) {
        const auto t = tile(wide, i, j);
        if (j + 1 < wide.tiles) contiguous = contiguous && close_to(t.far_m, tile(wide, i, j + 1).near_m, 1e-6);
        aligned = aligned && close_to(t.camera_n, wide.radar_n + wide.right_n * t.right) && close_to(t.camera_e, wide.radar_e + wide.right_e * t.right)
            && close_to(t.center_n - t.camera_n, wide.look_n * t.distance, 1e-6) && close_to(t.center_e - t.camera_e, wide.look_e * t.distance, 1e-6)
            && close_to(t.far_m - t.near_m, wide.tile_side) && close_to((t.near_m + t.far_m) / 2, t.distance);
    }
    require(contiguous, "neighbouring tiles share their range edge");
    require(aligned, "every tile camera looks along the one look direction at its own tile");
    const auto first = tile(wide, 0, 0), last = tile(wide, 3, 3);
    require(close_to(first.near_m, 30000 - 2200) && close_to(last.far_m, 30000 + 2200) && close_to(first.right, -1650) && close_to(last.right, 1650),
        "tile (0,0) is the near-left corner, tile (3,3) the far-right corner");
    // Grid samples: row 0 nearest the radar, col 0 leftmost, symmetric about the centre.
    const auto a = sample_ground(wide, 0, 0), b = sample_ground(wide, wide.grid - 1, wide.grid - 1);
    require(close_to((a.n + b.n) / 2, 30000, 1e-6) && close_to((a.e + b.e) / 2, 0, 1e-6) && a.n < b.n && a.e < b.e,
        "grid row 0 is the near edge and column 0 the left edge");
    // An oblique look.
    const auto oblique = plan(10000, 10000, 1000, 1, 0, 0, 5000);
    require(oblique.valid && close_to(oblique.look_az, pi / 4) && close_to(oblique.right_n, -std::sqrt(.5)) && close_to(oblique.right_e, std::sqrt(.5)),
        "north-east look has its right axis to the south-east");
    const auto ahead = offset(oblique, 100, 0), right = offset(oblique, 0, 100);
    require(close_to(ahead.n - 10000, 100 * std::sqrt(.5)) && close_to(right.n - 10000, -100 * std::sqrt(.5)) && close_to(right.e - 10000, 100 * std::sqrt(.5)),
        "offsets follow the look-aligned axes");
    // Refusals.
    require(!plan(std::nan(""), 0, 1000, 1, 0, 0, 5000).valid && !plan(30000, 0, 10, 1, 0, 0, 5000).valid
        && !plan(30000, 0, 50000, 1, 0, 0, 5000).valid && !plan(30000, 0, 1000, 0.01, 0, 0, 5000).valid, "non-finite or out-of-range requests are refused");
    require(!plan(200, 0, 100, 1, 0, 0, 5000).valid && !plan(1200, 0, 4000, 3, 0, 0, 5000).valid && !plan(200000, 0, 1000, 1, 0, 0, 5000).valid,
        "a patch under, around or far beyond the radar is refused");
}

// ---- map scenery: placement, model boxes, search cells ----
void scenery() {
    // One bright model corner must not turn its grass neighbourhood into another class.
    require(classify(spike_free_mean(8 * 0.5f + 6.f, 6.f, 9)) == grass && classify((8 * 0.5f + 6.f) / 9) != grass, "a lone reflector point is left out of the class mean");
    require(close_to(spike_free_mean(9 * 3.f, 3.f, 9), 3) && close_to(spike_free_mean(8 * 2.5f + 6.f, 6.f, 9), (8 * 2.5 + 6) / 9, 1e-5),
        "a bright neighbourhood keeps its mean");
    require(spike_free_mean(0, 0, 0) == 0 && close_to(spike_free_mean(5, 5, 1), 5), "empty and single samples");
    using namespace SarSceneHost;
    // Model matrix rows: forward, up, right, position (x north, y up, z east).
    // A 40 x 20 x 12 m hall heading east, scaled 1.5, model box off-centre forward.
    const double k = 1.5;
    const Api::Matrix east{0, 0, k, 0,  0, k, 0, 0,  -k, 0, 0, 0,  1000, 50, 2000, 1};
    const Placement at = placement(east);
    require(at.valid && close_to(at.n, 1000) && close_to(at.e, 2000) && close_to(at.fn, 0) && close_to(at.fe, 1) && close_to(at.scale_up, k), "placement reads position, heading and scale");
    ModelBox box; box.valid = true; box.minimum = {-10, 0, -10}; box.maximum = {30, 12, 10};
    Object hall;
    require(building_from(at, box, hall) && hall.measured && hall.kind == structure && close_to(hall.length, 60) && close_to(hall.width, 30) && close_to(hall.height, 18),
        "a building takes its extents from the scaled model box");
    require(close_to(hall.n, 1000) && close_to(hall.e, 2000 + 10 * k) && close_to(hall.yaw, pi / 2, 1e-6), "the box centre is offset along the model's heading");
    ModelBox flat = box; flat.maximum[1] = 0.3f;
    ModelBox huge = box; huge.maximum[0] = 2000;
    require(!building_from(at, flat, hall) && !building_from(at, huge, hall) && !building_from(at, ModelBox{}, hall) && !building_from(Placement{}, box, hall),
        "flat, oversized and unread models are not buildings");
    Api::Matrix broken = east; broken[13] = std::nan("");
    Api::Matrix squashed = east; squashed[2] = 0.001;
    require(!placement(broken).valid && !placement(squashed).valid && !placement(Api::Matrix{}).valid, "unusable matrices are refused");
    Tree tree;
    ModelBox crown; crown.valid = true; crown.minimum = {-3, 0, -4}; crown.maximum = {3, 14, 4};
    require(tree_from(at, crown, tree) && close_to(tree.height, 21) && close_to(tree.radius, 6) && close_to(tree.n, 1000) && close_to(tree.e, 2000), "a tree takes height and crown radius from its model box");
    ModelBox bush = crown; bush.maximum[1] = 0.5f;
    ModelBox giant = crown; giant.maximum[1] = 400; giant.maximum[0] = 300;
    require(!tree_from(at, bush, tree) && tree_from(at, giant, tree) && tree.height <= maximum_tree_height_m && tree.radius <= maximum_tree_radius_m, "bushes are skipped, giants are clamped");
    // Search cells cover the whole footprint of an oblique patch, each point once.
    const auto p = plan(10000, 10000, 1200, 1, 0, 0, 5000);
    const Cells c = cells(p);
    bool covered = c.per_side >= 1 && c.per_side <= maximum_cells_per_side && cell_count(p) == c.per_side * c.per_side;
    for (const double a : {-1.0, 1.0}) for (const double b : {-1.0, 1.0}) {
        const auto corner = offset(p, a * p.footprint / 2, b * p.footprint / 2);
        covered = covered && corner.n >= c.n0 - 1e-6 && corner.n <= c.n0 + c.per_side * c.side_n + 1e-6 && corner.e >= c.e0 - 1e-6 && corner.e <= c.e0 + c.per_side * c.side_e + 1e-6;
    }
    require(covered, "search cells cover the footprint");
    require(wants_trees(p) && cell_count(Plan{}) == 0 && !wants_trees(Plan{}), "trees are gathered for a close patch; nothing for an invalid plan");
    const auto wide = plan(60000, 0, 4000, 3, 0, 0, 8000);
    require(wide.valid && cell_count(wide) > 0 && cell_count(wide) <= maximum_cells_per_side * maximum_cells_per_side, "a wide patch stays within the cell cap");
}

// ---- pixel models ----------------------------------------------------------------
void models() {
    require(close_to(height_from_depth(1.0 / 11.0), 0, 1e-9), "sea level is independent of camera altitude");
    // Centre of a live DCS 2.9.33 tile, independently sampled terrain 837.78 m.
    require(close_to(height_from_depth(0.16696467), 837.78, 2), "captured texture agrees with game terrain");
    bool round_trip = true;
    for (double h : {-200.0, 0.0, 431.5, 2999.0, 8000.0}) round_trip = round_trip && close_to(height_from_depth(depth_from_height(h)), h, 1e-8);
    require(round_trip, "depth and height models are inverse");
    // R^-3 falloff with the depression factor removed.
    const double slant = 20000, sine = 0.2, flat = 0.55;
    const double raw = flat * sine / std::pow(slant / 1000, 3);
    require(close_to(compensate(raw, slant, sine), flat, 1e-12), "compensation restores the flat-surface value");
    require(close_to(compensate(raw, 2 * slant, sine), 8 * flat, 1e-9), "compensation grows with range cubed");
    require(close_to(compensate(1, 1000, 0), 1 / minimum_sin_depression) && close_to(compensate(1, 1000, -0.5), 1 / minimum_sin_depression),
        "grazing and negative depression are clamped");
    require(classify(0) == water && classify(0.02) == paved && classify(0.55) == grass && classify(0.69) == desert
        && classify(0.87) == forest && classify(3.0) == structure, "measured flat-surface values map to their classes");
    require(classify(std::nan("")) == water && classify(-1) == water && classify(0.0039) == water && classify(0.004) == paved
        && classify(1.99) == forest && classify(2.0) == structure, "class band edges");
    require(nominal_intensity.size() == class_count && classify(nominal_intensity[grass]) == grass && classify(nominal_intensity[paved]) == paved
        && classify(nominal_intensity[forest]) == forest && classify(nominal_intensity[desert]) == desert, "nominal intensities classify as themselves");
}

// ---- synthetic renderer frames -----------------------------------------------------
double ground_height(double n, double e) { return 300 + 0.2 * (n - 5000) + 0.5 * e; }
// Flat-surface value painted into the tile: left half paved, far strip forest, rest grass.
double surface(int row, int col) { return row >= 462 ? 0.87 : col < 256 ? 0.02 : 0.55; }
Terrain terrain_for(const Plan& p, double bias = 0) {
    Terrain t;
    for (int r = 0; r < terrain_points; ++r) for (int c = 0; c < terrain_points; ++c) {
        const auto g = terrain_ground(p, r, c);
        t.height.push_back(static_cast<float>(ground_height(g.n, g.e) + bias));
        t.valid.push_back(1);
    }
    return t;
}
// What the renderer would hand back for tile (i, j), stored in `orientation`.
TileFrame frame_for(const Plan& p, int i, int j, int orientation, double height_bias = 0) {
    const auto t = tile(p, i, j);
    TileFrame f;
    f.width = f.height = tile_pixels; f.ortho_format = 16; f.depth_format = 41;
    f.camera_n = t.camera_n; f.camera_e = t.camera_e; f.camera_alt = t.camera_alt; f.near_m = t.near_m; f.far_m = t.far_m;
    const std::size_t pixels = static_cast<std::size_t>(tile_pixels) * tile_pixels;
    f.ortho.assign(pixels * 8, 0); f.depth.assign(pixels * 4, 0);
    const double step = p.tile_side / tile_pixels;
    for (int r = 0; r < tile_pixels; ++r) for (int c = 0; c < tile_pixels; ++c) {
        const auto g = sample_ground(p, j * tile_pixels + r, i * tile_pixels + c);
        const double h = ground_height(g.n, g.e) + height_bias;
        const double forward = t.near_m + (r + .5) * step, right = (c + .5) * step - p.tile_side / 2, drop = t.camera_alt - h;
        const double slant = std::sqrt(forward * forward + right * right + drop * drop);
        const float depth = static_cast<float>(depth_from_height(h));
        const float raw = static_cast<float>(surface(j * tile_pixels + r, i * tile_pixels + c) * (drop / slant) / std::pow(slant / 1000, 3));
        const std::size_t index = stored_index(orientation, tile_pixels - 1 - r, c);
        std::memcpy(f.depth.data() + index * 4, &depth, 4);
        std::memcpy(f.ortho.data() + index * 8, &raw, 4);
    }
    return f;
}
Plan small_plan() { return plan(5000, 0, 100, 1.0, 0, 0, 3000); }

void stored_layouts() {
    // Each of the 8 layouts is a permutation of the tile.
    bool permutation = true;
    for (int o = 0; o < orientations; ++o) {
        std::vector<std::uint8_t> seen(16, 0);
        for (int r = 0; r < 4; ++r) for (int c = 0; c < 4; ++c) ++seen[stored_index(o, r, c, 4)];
        for (const auto count : seen) permutation = permutation && count == 1;
    }
    require(permutation, "every stored layout is a permutation of the tile");
    require(stored_index(0, 3, 1, 4) == 13 && stored_index(4, 3, 1, 4) == 14 && stored_index(2, 0, 0, 4) == 15, "identity, mirror and half-turn layouts");
}

void assembly() {
    auto p = small_plan();
    p.radar_vn = 0; p.radar_ve = 200; // Flying east, looking north: the patch is left of the track.
    require(p.valid && p.tiles == 1, "test plan is one tile");
    for (const int stored : {0, 3, 5}) {
        Assembler a;
        require(a.begin(p, terrain_for(p)), "assembler accepts a valid plan");
        const auto f = frame_for(p, 0, 0, stored);
        require(frame_valid(f) && frame_matches(p, tile(p, 0, 0), f), "synthetic frame is well formed");
        bool added = true;
        for (int k = 0; k < frames_per_tile; ++k) added = added && a.add(0, 0, f);
        require(added && a.state(0, 0) == Assembler::accepted && a.frames(0, 0) == frames_per_tile && a.accepted_tiles() == 1, "three frames of a matching tile are accepted");
        require(a.locked_orientation() == stored, "the stored layout is recovered from sloping terrain");
        SarSceneData s;
        require(a.finish({}, {}, s) && s.consistent(), "scene is assembled");
        require(s.grid == 512 && close_to(s.gsd, p.gsd) && s.tiles == 1 && s.tile_measured.size() == 1 && s.tile_measured[0] == 1, "scene carries the grid, sampling and tile source");
        require(close_to(s.range_n, 1) && close_to(s.cross_e, 1) && close_to(s.look_az, 0) && close_to(s.radar_alt, 3000)
            && close_to(s.center_n, 5000) && close_to(s.size_m, 100), "scene carries the look-aligned frame, radar and displayed square");
        require(close_to(s.platform_ve, 200) && s.look_side == -1, "scene carries the platform velocity and the look side");
        bool heights = true, values = true;
        for (const auto& at : {std::pair{10, 100}, {10, 400}, {250, 30}, {300, 480}, {500, 256}}) {
            const auto g = sample_ground(p, at.first, at.second);
            const std::size_t index = static_cast<std::size_t>(at.first) * s.grid + at.second;
            heights = heights && close_to(s.height[index], ground_height(g.n, g.e), 0.05)
                && close_to(s.origin_n + s.range_n * at.first * s.gsd + s.cross_n * at.second * s.gsd, g.n, 1e-6)
                && close_to(s.origin_e + s.range_e * at.first * s.gsd + s.cross_e * at.second * s.gsd, g.e, 1e-6);
            values = values && close_to(s.intensity[index], surface(at.first, at.second), 0.01);
        }
        require(heights, "heights are un-projected from depth at the right ground positions");
        require(values, "intensity is range compensated and averaged");
        require(s.cls[static_cast<std::size_t>(100) * 512 + 100] == paved && s.cls[static_cast<std::size_t>(100) * 512 + 400] == grass
            && s.cls[static_cast<std::size_t>(490) * 512 + 100] == forest, "classes follow the compensated intensity bands in the look-aligned frame");
    }
    {   // A frame rendered for another view is dropped without deciding the tile.
        Assembler a; (void)a.begin(p, terrain_for(p));
        auto f = frame_for(p, 0, 0, 0);
        f.near_m += 50; f.far_m += 50;
        require(!a.add(0, 0, f) && a.state(0, 0) == Assembler::pending, "a frame of another range window is not used");
        f = frame_for(p, 0, 0, 0); f.camera_e += 40;
        require(!a.add(0, 0, f) && a.state(0, 0) == Assembler::pending, "a frame from another camera is not used");
        require(a.add(0, 0, frame_for(p, 0, 0, 0)) && a.state(0, 0) == Assembler::accepted, "the right frame is still accepted afterwards");
        require(!a.add(1, 0, frame_for(p, 0, 0, 0)) && !a.add(0, -1, frame_for(p, 0, 0, 0)), "tile indices outside the plan are refused");
    }
    {   // Wrong sizes / formats.
        Assembler a; (void)a.begin(p, terrain_for(p));
        auto f = frame_for(p, 0, 0, 0);
        f.ortho_format = 28;
        require(!frame_valid(f) && !a.add(0, 0, f) && a.state(0, 0) == Assembler::rejected, "an unexpected texture format rejects the tile");
        auto g = frame_for(p, 0, 0, 0); g.depth.resize(100);
        auto h = frame_for(p, 0, 0, 0); h.width = 256;
        auto k = frame_for(p, 0, 0, 0); k.far_m = k.near_m;
        require(!frame_valid(g) && !frame_valid(h) && !frame_valid(k), "short buffers, other sizes and empty range windows are invalid");
    }
    {   // Depth that disagrees with the terrain query: tile rejected, terrain heights used.
        Assembler a; (void)a.begin(p, terrain_for(p));
        require(!a.add(0, 0, frame_for(p, 0, 0, 0, 100)) && a.state(0, 0) == Assembler::rejected && a.accepted_tiles() == 0, "heights 100 m off the terrain query reject the tile");
        require(a.add(0, 0, frame_for(p, 0, 0, 0)) && a.frames(0, 0) == 1,
            "a later valid frame recovers a rejected first frame");
        require(a.stats().bad_depth == 1 && a.stats().surface_tiles == 0, "retry uses the good depth image");
    }
    {   // A matching colour image can survive repeated unusable depth images.
        Assembler a; (void)a.begin(p, terrain_for(p));
        const auto f = frame_for(p, 0, 0, 0, 100);
        for (int k = 1; k < frames_per_tile; ++k) require(!a.add(0, 0, f), "allow a full-depth retry first");
        require(a.add(0, 0, f) && a.stats().surface_tiles == 1, "retain the independent colour image");
        SarSceneData s;
        require(a.finish({}, {}, s) && s.tile_measured[0] == 1, "texture survives the assembly pass");
        const auto g = sample_ground(p, 200, 300);
        require(close_to(s.height[200 * 512 + 300], ground_height(g.n, g.e), .2)
            && s.cls[100 * 512 + 100] == paved && s.cls[490 * 512 + 100] == forest,
            "surface colours are preserved while heights come from the terrain grid");
    }
    {   // A clear colour buffer cannot recover a bad depth image.
        Assembler a; (void)a.begin(p, terrain_for(p));
        auto f = frame_for(p, 0, 0, 0, 100);
        std::fill(f.ortho.begin(), f.ortho.end(), std::uint8_t{0});
        for (int k = 0; k < frames_per_tile; ++k) require(!a.add(0, 0, f), "empty colour stays unavailable");
        require(a.stats().empty_colour == 1 && a.accepted_tiles() == 0, "empty texture reports the fallback");
        SarSceneData s;
        require(a.finish({}, {}, s) && s.consistent() && s.tile_measured[0] == 0, "the scene falls back to terrain-query heights");
        const auto g = sample_ground(p, 200, 300);
        const std::size_t index = static_cast<std::size_t>(200) * 512 + 300;
        require(close_to(s.height[index], ground_height(g.n, g.e), 0.2) && close_to(s.intensity[index], nominal_intensity[grass]) && s.cls[index] == grass,
            "fallback tile has terrain heights, nominal intensity and class grass");
    }
    {   // Flat terrain cannot tell the layouts apart: the default is kept, nothing is locked.
        const auto flat = plan(5000, 0, 100, 1.0, 0, 0, 3000);
        Terrain t; t.height.assign(static_cast<std::size_t>(terrain_points) * terrain_points, 300.f); t.valid.assign(t.height.size(), 1);
        TileFrame f = frame_for(flat, 0, 0, 0);
        const float depth = static_cast<float>(depth_from_height(300));
        for (std::size_t k = 0; k < f.depth.size() / 4; ++k) std::memcpy(f.depth.data() + k * 4, &depth, 4);
        Assembler a; (void)a.begin(flat, t);
        require(a.add(0, 0, f) && a.locked_orientation() == -1, "flat terrain accepts the tile without fixing the layout");
        Assembler b; (void)b.begin(flat, t); b.lock_orientation(3);
        require(b.add(0, 0, f) && b.locked_orientation() == 3, "an earlier established layout is reused");
    }
    {   // No frames and no terrain: nothing to build from.
        Terrain none; none.height.assign(static_cast<std::size_t>(terrain_points) * terrain_points, 0.f); none.valid.assign(none.height.size(), 0);
        Assembler a; (void)a.begin(p, none);
        SarSceneData s;
        require(!a.finish({}, {}, s), "a scene without any height source fails");
        Assembler b;
        require(!b.begin(Plan{}, {}), "an invalid plan is refused");
    }
    {   // Cancel.
        Assembler a; (void)a.begin(p, terrain_for(p)); (void)a.add(0, 0, frame_for(p, 0, 0, 0));
        std::atomic<bool> cancel{true};
        SarSceneData s;
        require(!a.finish({}, {}, s, &cancel), "a cancelled assembly returns false");
    }
    {   // 4 x 4 tiles: one accepted tile lands in its own cell, the rest fall back.
        const auto wide = plan(30000, 0, 4000, 3.0, 0, 0, 6000);
        Assembler a; (void)a.begin(wide, terrain_for(wide));
        require(a.add(2, 1, frame_for(wide, 2, 1, 0)) && a.accepted_tiles() == 1, "one tile of a 4 x 4 plan is accepted");
        SarSceneData s;
        require(a.finish({}, {}, s) && s.grid == 2048 && s.tiles == 4 && s.tile_measured.size() == 16 && s.tile_measured[1 * 4 + 2] == 1
            && s.tile_measured[0] == 0, "tile source flags are indexed [range * tiles + column]");
        const int row = 1 * 512 + 200, col = 2 * 512 + 300;
        const auto g = sample_ground(wide, row, col);
        require(close_to(s.height[static_cast<std::size_t>(row) * 2048 + col], ground_height(g.n, g.e), 0.05)
            && close_to(s.intensity[static_cast<std::size_t>(row) * 2048 + col], surface(row, col), 0.01), "the tile is written into its own grid cell");
        const auto other = sample_ground(wide, 1800, 100);
        require(close_to(s.height[static_cast<std::size_t>(1800) * 2048 + 100], ground_height(other.n, other.e), 2.0), "other cells use the terrain lattice");
    }
}

void painting() {
    const auto p = small_plan();
    Assembler a; (void)a.begin(p, terrain_for(p));
    (void)a.add(0, 0, frame_for(p, 0, 0, 0));
    // A runway along the look direction through the grass half, a parked box and a mover.
    const std::vector<Runway> runways{{5000, 25, 0, 60, 20}};
    Object building; building.id = 7; building.n = 5020; building.e = 30; building.length = 12; building.width = 10; building.height = 6;
    building.kind = structure; building.category = 5;
    Object truck; truck.id = 9; truck.n = 4980; truck.e = 40; truck.length = 7; truck.width = 3; truck.height = 2.6f; truck.vn = 8; truck.moving = true;
    truck.category = 2;
    SarSceneData s;
    require(a.finish(runways, {building, truck}, s), "scene with a runway and units is assembled");
    const auto at = [&](double n, double e) {
        const double dn = n - s.origin_n, de = e - s.origin_e;
        const int row = static_cast<int>(std::lround((dn * s.range_n + de * s.range_e) / s.gsd)), col = static_cast<int>(std::lround((dn * s.cross_n + de * s.cross_e) / s.gsd));
        return static_cast<std::size_t>(row) * s.grid + col;
    };
    require(s.runways.size() == 1 && s.objects.size() == 1 && s.movers.size() == 1 && s.objects[0].id == 7 && s.movers[0].id == 9
        && s.objects[0].category == 5 && s.movers[0].category == 2, "runways, standing units and movers are carried separately");
    require(s.cls[at(5000, 25)] == paved && s.cls[at(5025, 30)] == paved && s.cls[at(5000, 40)] == grass && s.cls[at(5040, 25)] == grass,
        "the runway rectangle is paved, its surroundings are not");
    require(s.cls[at(5020, 44)] == grass && close_to(s.height[at(5020, 44)], ground_height(5020, 44), 0.1), "unit boxes are not drawn into the scene grids");
    auto height = s.height; auto cls = s.cls;
    burn_objects(s, height, cls);
    require(cls[at(5020, 30)] == structure && cls[at(4980, 40)] == vehicle && cls[at(5000, 45)] == grass, "burned boxes carry their class");
    const float roof = height[at(5020, 30)];
    require(roof > ground_height(5014, 25) + 5.9 - 3.5 && roof < ground_height(5026, 35) + 6.1 && close_to(roof, height[at(5024, 33)], 1e-3),
        "a burned box has a level top one box height above its lowest ground");
    require(close_to(height[at(5040, 30)], s.height[at(5040, 30)], 1e-6), "ground outside the boxes is untouched");
    // A runway does not overwrite a structure.
    cls = s.cls; height = s.height;
    cls[at(5000, 25)] = structure;
    Assembler::paint_box(s, height.data(), cls.data(), 5000, 25, 0, 60, 20, 0, paved);
    require(cls[at(5000, 25)] == structure && cls[at(5010, 25)] == paved, "runway paint keeps structures");
    // Degenerate boxes are ignored.
    auto before = cls;
    Assembler::paint_box(s, height.data(), cls.data(), 5000, 0, 0, 0, 10, 5, structure);
    Assembler::paint_box(s, height.data(), cls.data(), std::nan(""), 0, 0, 10, 10, 5, structure);
    Assembler::paint_box(s, height.data(), cls.data(), 90000, 0, 0, 10, 10, 5, structure);
    require(before == cls, "empty, non-finite and far-away boxes change nothing");
}

void runway_text() {
    const auto two = parse_runways("-398412,-17650,30.4,3658,61;-399120.5,-18410,210,3048,46");
    require(two.size() == 2 && close_to(two[0].n, -398412) && close_to(two[0].e, -17650) && close_to(two[0].heading, 30.4 * pi / 180)
        && close_to(two[0].length, 3658) && close_to(two[0].width, 61) && close_to(two[1].n, -399120.5) && close_to(two[1].heading, 210 * pi / 180),
        "two runway rectangles are parsed (degrees to radians)");
    require(parse_runways("").empty() && parse_runways(";").empty() && parse_runways(";;;").empty(), "empty text has no runways");
    require(parse_runways("1,2,3,400,30;").size() == 1, "a trailing separator is accepted");
    require(parse_runways("1,2,3;100,200,90,3000,45").size() == 1 && parse_runways("1,2,3,400,30,9;100,200,90,3000,45").size() == 1,
        "entries with too few or too many fields are skipped");
    require(parse_runways("1,2,x,400,30;1, 2,3,400,30;1,2,3,400,30m;,2,3,400,30").empty(), "text, spaces and empty fields are refused");
    require(parse_runways("1,2,3,49,30;1,2,3,10001,30;1,2,3,400,4;1,2,3,400,201;1,2,nan,400,30;1,2,3,inf,30").empty(), "implausible sizes and non-finite numbers are refused");
    require(parse_runways("1,2,3,400,30;bad;4,5,6,500,40").size() == 2, "a malformed entry does not hide the others");
    std::string many;
    for (int k = 0; k < 12; ++k) many += std::to_string(k) + ",0,90,1000,30;";
    const auto capped = parse_runways(many);
    require(capped.size() == maximum_runways && close_to(capped.back().n, 7), "at most eight runways are used, first come first");
    require(parse_runways("1,2,3,400,0000000000000000000000000000000000000000030").empty(), "an over-long field is refused");
    // A realistic full hand-off fits the 512-character parameter buffer.
    std::string full;
    for (int k = 0; k < 8; ++k) full += "-1234567,-1234567,359.9,10000,200;";
    require(full.size() <= 500 && parse_runways(full).size() == 8, "eight worst-case entries fit the 512-character buffer");
}
}

int main() {
    layout();
    models();
    stored_layouts();
    assembly();
    painting();
    scenery();
    runway_text();
    std::cout << checks << " checks, " << failures << " failures\n";
    return failures ? 1 : 0;
}
