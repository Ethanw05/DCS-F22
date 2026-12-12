// GPL-3.0-or-later. Scene description for the stored ground-map picture (game
// art: a grayscale image drawn on a cockpit display). Pure logic: tile layout,
// the game's top-down depth -> height model, intensity compensation, surface
// classes and scene assembly. No Windows, renderer or game dependency.
#pragma once
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <string_view>
#include <vector>

namespace SarScene {
inline constexpr double pi = 3.14159265358979323846;
// The game's ground-radar renderer writes square 512 px tiles.
inline constexpr int tile_pixels = 512;
// Output grid cap 2048 x 2048: larger patches are sampled more coarsely.
inline constexpr int maximum_tiles = 4;
// The gathered footprint is larger than the displayed square (no empty corners).
inline constexpr double footprint_margin = 1.10;
inline constexpr double minimum_gsd_m = 0.25;
inline constexpr int image_pixels = 1024;
// Geometry limits of one request.
inline constexpr double minimum_size_m = 50, maximum_size_m = 40000;
inline constexpr double minimum_res_m = 0.05, maximum_res_m = 100;
inline constexpr double minimum_ground_range_m = 300, maximum_ground_range_m = 150000;
// Renderer camera placement. false: the camera stays at the (frozen) aircraft
// position; true: it is parked `park_slant_m` from each tile along the same
// line of sight (GroundVideoCapture sweep item "e").
inline constexpr bool park_camera = false;
inline constexpr double park_slant_m = 3000;
// Accepted intensity frames per tile (hash speckle is averaged out).
inline constexpr int frames_per_tile = 3;

// Surface classes shared with tools/sar_proto/sar_sim.py.
enum Class : std::uint8_t { water = 0, paved = 1, grass = 2, forest = 3, desert = 4, structure = 5, vehicle = 6 };
inline constexpr int class_count = 7;

// ---- the game's orthographic top-down depth (RadarOrthoDepth) --------------
// The DCS 2.9.33 texture encodes world height. The same ground pixel
// keeps its height as the camera moves. Depth endpoints are clear values.
inline constexpr double depth_span_m = 11000.0, depth_origin_m = -1000.0;
inline bool usable_depth(float d) noexcept { return d > 0.f && d < 1.f; }
inline double height_from_depth(double depth) noexcept {
    return depth_origin_m + depth * depth_span_m;
}
inline double depth_from_height(double height) noexcept {
    return (height - depth_origin_m) / depth_span_m;
}
// ---- RadarOrtho intensity ---------------------------------------------------
// The raw value carries an R^-3 falloff; flat-surface values are recovered with
// R_km^3 / sin(depression).
inline constexpr double minimum_sin_depression = 0.01;
inline double compensate(double raw, double slant_m, double sin_depression) noexcept {
    const double km = slant_m / 1000.0;
    return raw * km * km * km / std::max(sin_depression, minimum_sin_depression);
}
// Compensated flat-surface values measured on 2.9.33: water 0, paved 0.02,
// grass 0.55, desert 0.69, forest 0.87, reflector points > 2.
struct Bands {
    double water = 0.004, paved = 0.12, grass = 0.62, desert = 0.78, reflector = 2.0;
};
inline constexpr Bands bands{};
inline constexpr std::array<float, class_count> nominal_intensity{0.f, 0.02f, 0.55f, 0.87f, 0.69f, 3.f, 3.f};
inline Class classify(double compensated, const Bands& b = bands) noexcept {
    if (!(compensated >= b.water)) return water; // Also NaN.
    if (compensated < b.paved) return paved;
    if (compensated < b.grass) return grass;
    if (compensated < b.desert) return desert;
    if (compensated < b.reflector) return forest;
    return structure;
}

// The game draws one bright point per model corner. A single point must not
// lift the mean of its neighbourhood into another surface class: a sample at
// reflector level that is far above the rest is left out of the mean.
inline float spike_free_mean(float sum, float peak, int count) noexcept {
    if (count < 2) return count > 0 ? sum / static_cast<float>(count) : 0.f;
    const float rest = (sum - peak) / static_cast<float>(count - 1);
    return peak >= static_cast<float>(bands.reflector) && peak > 4.f * rest ? rest : sum / static_cast<float>(count);
}

// ---- request geometry -------------------------------------------------------
struct Plan {
    bool valid{};
    double center_n{}, center_e{}, size_m{}, res_m{};
    double radar_n{}, radar_e{}, radar_alt{};
    // Ground velocity of the aircraft at the request (m/s). Not an input of
    // plan(): the owner fills it in; 0, 0 when unknown.
    double radar_vn{}, radar_ve{};
    double look_az{};            // rad true, radar -> patch.
    double look_n{1}, look_e{};  // Unit range axis, away from the radar.
    double right_n{}, right_e{1}; // Unit cross-range axis, right of the look direction.
    double ground_range{};       // Radar -> patch centre, horizontal.
    int tiles{};                 // Per side.
    int grid{};                  // tiles * tile_pixels.
    double tile_side{}, footprint{}, gsd{};
    double achieved_res_m{};
};
// Grid sample (row, col): row 0 is nearest the radar, col 0 is leftmost.
struct Ground { double n{}, e{}; };
inline Ground offset(const Plan& p, double forward, double right) noexcept {
    return {p.center_n + p.look_n * forward + p.right_n * right, p.center_e + p.look_e * forward + p.right_e * right};
}
inline Ground sample_ground(const Plan& p, double row, double col) noexcept {
    return offset(p, (row + .5) * p.gsd - p.footprint / 2, (col + .5) * p.gsd - p.footprint / 2);
}
inline Plan plan(double center_n, double center_e, double size_m, double res_m, double radar_n, double radar_e,
                 double radar_alt) noexcept {
    Plan p;
    for (double x : {center_n, center_e, size_m, res_m, radar_n, radar_e, radar_alt})
        if (!std::isfinite(x)) return p;
    if (size_m < minimum_size_m || size_m > maximum_size_m || res_m < minimum_res_m || res_m > maximum_res_m) return p;
    const double dn = center_n - radar_n, de = center_e - radar_e, ground = std::hypot(dn, de);
    p.center_n = center_n; p.center_e = center_e; p.size_m = size_m; p.res_m = res_m;
    p.radar_n = radar_n; p.radar_e = radar_e; p.radar_alt = radar_alt; p.ground_range = ground;
    p.footprint = size_m * footprint_margin;
    // The nearest tile needs a positive renderer near plane.
    if (ground < minimum_ground_range_m || ground > maximum_ground_range_m || ground - p.footprint / 2 < 50) return p;
    p.look_n = dn / ground; p.look_e = de / ground; p.right_n = -p.look_e; p.right_e = p.look_n;
    p.look_az = std::atan2(de, dn);
    const double target = std::max(res_m / 2, minimum_gsd_m);
    p.tiles = std::clamp(static_cast<int>(std::ceil(p.footprint / (tile_pixels * target) - 1e-9)), 1, maximum_tiles);
    p.tile_side = p.footprint / p.tiles;
    p.gsd = p.tile_side / tile_pixels;
    p.grid = p.tiles * tile_pixels;
    p.achieved_res_m = std::max({res_m, 2 * p.gsd, size_m / image_pixels});
    p.valid = true;
    return p;
}
// One renderer tile: column `i` (0 = left), range row `j` (0 = near).
struct Tile {
    double forward{}, right{};     // Tile centre relative to the patch centre.
    double center_n{}, center_e{};
    double camera_n{}, camera_e{}, camera_alt{}; // Aircraft-position camera of this tile.
    double distance{};             // Camera -> tile centre, horizontal.
    double near_m{}, far_m{};
};
inline Tile tile(const Plan& p, int i, int j) noexcept {
    Tile t;
    t.forward = (j + .5) * p.tile_side - p.footprint / 2;
    t.right = (i + .5) * p.tile_side - p.footprint / 2;
    const auto c = offset(p, t.forward, t.right);
    t.center_n = c.n; t.center_e = c.e;
    // A parallel sideways shift keeps every tile aligned to one look direction.
    t.camera_n = p.radar_n + p.right_n * t.right; t.camera_e = p.radar_e + p.right_e * t.right;
    t.camera_alt = p.radar_alt;
    t.distance = p.ground_range + t.forward;
    t.near_m = t.distance - p.tile_side / 2; t.far_m = t.distance + p.tile_side / 2;
    return t;
}

// ---- stored texture layout --------------------------------------------------
// Canonical tile image: column = left..right, row 0 = far edge. The stored
// texture is one of 8 flips/rotations of it (same numbering as
// tools/view_radar_capture.py `orient`): canonical = rot90(stored, o % 4),
// then mirrored left-right when o >= 4.
inline constexpr int orientations = 8;
inline constexpr int default_orientation = 0;
inline std::size_t stored_index(int orientation, int row, int col, int n = tile_pixels) noexcept {
    if (orientation >= 4) col = n - 1 - col;
    int r = row, c = col;
    switch (orientation & 3) {
        case 1: r = col; c = n - 1 - row; break;
        case 2: r = n - 1 - row; c = n - 1 - col; break;
        case 3: r = n - 1 - col; c = row; break;
        default: break;
    }
    return static_cast<std::size_t>(r) * n + c;
}
// Raw copies of the two game render targets for one tile.
struct TileFrame {
    unsigned width{}, height{}, ortho_format{}, depth_format{};
    std::vector<unsigned char> ortho, depth;
    // Renderer view the image was built for.
    double camera_n{}, camera_e{}, camera_alt{}, near_m{}, far_m{};
};
// DXGI formats: RadarOrtho is R32G32_FLOAT (16; typeless 15), RadarOrthoDepth a
// 32-bit float (39 R32_TYPELESS, 40 D32_FLOAT, 41 R32_FLOAT).
inline bool frame_valid(const TileFrame& f) noexcept {
    const std::size_t pixels = static_cast<std::size_t>(tile_pixels) * tile_pixels;
    return f.width == tile_pixels && f.height == tile_pixels && (f.ortho_format == 16 || f.ortho_format == 15)
        && (f.depth_format == 39 || f.depth_format == 40 || f.depth_format == 41)
        && f.ortho.size() == pixels * 8 && f.depth.size() == pixels * 4 && std::isfinite(f.camera_alt)
        && std::isfinite(f.near_m) && std::isfinite(f.far_m) && f.far_m > f.near_m && f.near_m > 0;
}
inline float frame_depth(const TileFrame& f, std::size_t index) noexcept {
    float d; std::memcpy(&d, f.depth.data() + index * 4, 4); return d;
}
inline float frame_intensity(const TileFrame& f, std::size_t index) noexcept {
    float v; std::memcpy(&v, f.ortho.data() + index * 8, 4); return v;
}

// The copied image must have been rendered for the planned tile: same camera
// and the same near/far planes (single precision in the renderer).
inline bool frame_matches(const Plan& p, const Tile& t, const TileFrame& f) noexcept {
    if (park_camera) return true; // The parked camera has its own near/far.
    const double tolerance = std::max(2.0, p.tile_side * 0.01);
    return std::abs(f.near_m - t.near_m) <= tolerance && std::abs(f.far_m - t.far_m) <= tolerance
        && std::abs(f.camera_n - t.camera_n) <= tolerance && std::abs(f.camera_e - t.camera_e) <= tolerance
        && std::abs(f.camera_alt - t.camera_alt) <= 5.0;
}

// ---- terrain reference grid -------------------------------------------------
// Heights from the mod's terrain query on a coarse look-aligned lattice over
// the footprint: used to validate each tile and as its fallback height source.
inline constexpr int terrain_points = 33; // Per side; 8 intervals per tile at 4 tiles.
struct Terrain {
    std::vector<float> height;          // terrain_points^2, row = range (near first).
    std::vector<std::uint8_t> valid;
    bool complete() const noexcept {
        const std::size_t n = static_cast<std::size_t>(terrain_points) * terrain_points;
        return height.size() == n && valid.size() == n;
    }
};
inline Ground terrain_ground(const Plan& p, int row, int col) noexcept {
    const double step = p.footprint / (terrain_points - 1);
    return offset(p, row * step - p.footprint / 2, col * step - p.footprint / 2);
}
// Bilinear terrain height at a fractional grid sample; false outside valid data.
inline bool terrain_at(const Plan& p, const Terrain& t, double row, double col, float& out) noexcept {
    if (!t.complete() || p.grid <= 0) return false;
    const double scale = (terrain_points - 1) / static_cast<double>(p.grid);
    const double y = std::clamp((row + .5) * scale, 0.0, terrain_points - 1.0);
    const double x = std::clamp((col + .5) * scale, 0.0, terrain_points - 1.0);
    const int y0 = std::min(static_cast<int>(y), terrain_points - 2), x0 = std::min(static_cast<int>(x), terrain_points - 2);
    const double fy = y - y0, fx = x - x0;
    double sum = 0, weight = 0;
    for (int dy = 0; dy < 2; ++dy) for (int dx = 0; dx < 2; ++dx) {
        const std::size_t index = static_cast<std::size_t>(y0 + dy) * terrain_points + (x0 + dx);
        if (!t.valid[index]) continue;
        const double w = (dy ? fy : 1 - fy) * (dx ? fx : 1 - fx);
        sum += w * t.height[index]; weight += w;
    }
    if (weight < 1e-6) return false;
    out = static_cast<float>(sum / weight);
    return true;
}
// Height tolerance between the depth image and the terrain query.
inline constexpr double height_tolerance_m = 8;
inline constexpr int minimum_validation_points = 9;
// Median |depth height - terrain height| over the terrain points inside tile
// (i, j) for one stored orientation; negative when too few points are usable.
inline double tile_height_error(const Plan& p, const TileFrame& f, const Terrain& t, int i, int j, int orientation) {
    if (!t.complete() || !frame_valid(f)) return -1;
    if (p.tiles < 1 || i < 0 || j < 0 || i >= p.tiles || j >= p.tiles) return -1;
    std::array<float, terrain_points * terrain_points> errors{};
    int count = 0;
    const double scale = p.tiles / static_cast<double>(terrain_points - 1);
    for (int ty = 0; ty < terrain_points; ++ty) for (int tx = 0; tx < terrain_points; ++tx) {
        // Terrain point as a fraction of this tile, kept two pixels inside its edge.
        const double v = ty * scale - j, u = tx * scale - i;
        if (v < 0 || v > 1 || u < 0 || u > 1) continue;
        const std::size_t index = static_cast<std::size_t>(ty) * terrain_points + tx;
        if (!t.valid[index]) continue;
        const int local_row = std::clamp(static_cast<int>(v * tile_pixels), 2, tile_pixels - 3);
        const int col = std::clamp(static_cast<int>(u * tile_pixels), 2, tile_pixels - 3);
        const int row = tile_pixels - 1 - local_row; // Canonical row 0 is the far edge.
        std::array<float, 9> window{}; int n = 0;
        for (int dy = -1; dy <= 1; ++dy) for (int dx = -1; dx <= 1; ++dx) {
            const float d = frame_depth(f, stored_index(orientation, row + dy, col + dx));
            if (usable_depth(d)) window[static_cast<std::size_t>(n++)] = d;
        }
        if (n < 5) continue;
        std::nth_element(window.begin(), window.begin() + n / 2, window.begin() + n);
        const double height = height_from_depth(window[static_cast<std::size_t>(n / 2)]);
        errors[static_cast<std::size_t>(count++)] = static_cast<float>(std::abs(height - t.height[index]));
    }
    if (count < minimum_validation_points) return -1;
    std::nth_element(errors.begin(), errors.begin() + count / 2, errors.begin() + count);
    return errors[static_cast<std::size_t>(count / 2)];
}
struct Orientation {
    int best = -1;       // -1: no orientation is within tolerance.
    double error = -1;   // Of `best`.
    bool distinct{};     // The runner-up is clearly worse (terrain is not flat).
};
// `locked` >= 0 tests that orientation only.
inline Orientation choose_orientation(const Plan& p, const TileFrame& f, const Terrain& t, int i, int j, int locked) {
    Orientation result;
    if (locked >= 0) {
        const double e = tile_height_error(p, f, t, i, j, locked);
        if (e >= 0 && e <= height_tolerance_m) { result.best = locked; result.error = e; }
        return result;
    }
    double best = 1e30, second = 1e30; int index = -1;
    for (int o = 0; o < orientations; ++o) {
        const double e = tile_height_error(p, f, t, i, j, o);
        if (e < 0) return result;
        // Ties keep the default orientation.
        if (e < best - 1e-6 || (o == default_orientation && e <= best + 1e-6)) { second = std::min(second, best); best = e; index = o; }
        else second = std::min(second, e);
    }
    if (index < 0 || best > height_tolerance_m) return result;
    result.best = index; result.error = best;
    result.distinct = second > best * 2 + 2;
    return result;
}

// ---- objects and runways ----------------------------------------------------
struct Object {
    std::uint32_t id{};
    double n{}, e{}, alt{};
    float yaw{};                         // rad true of the object's forward axis.
    float length{}, width{}, height{};   // Local box extents (m).
    float vn{}, ve{};
    std::uint8_t kind = vehicle;         // Class painted into the box.
    // Game unit category: 1 aircraft (parked), 2 ground vehicle, 3 ship,
    // 5 static object; 0 unknown.
    std::uint8_t category{};
    bool moving{};
    // Extents and centre come from the model's own bounding box (map scenery):
    // the builder keeps them instead of a typical size for the type.
    bool measured{};
    std::array<char, 32> type{};
};
// One tree of the game's forest: trunk position, total height and the widest
// crown radius (m), from the instance's model box.
struct Tree { double n{}, e{}; float height{}, radius{}; };
struct Runway { double n{}, e{}, heading{}, length{}, width{}; };
inline constexpr std::size_t maximum_runways = 8;
// Units (aircraft, vehicles, ships, mission statics) and, separately, the map's
// own buildings and trees gathered for one picture.
inline constexpr std::size_t maximum_objects = 96, maximum_buildings = 6000, maximum_trees = 300000;
// Map scenery is gathered for footprints up to this side; single trees only
// where a crown still covers a sample or two.
inline constexpr double scenery_footprint_m = 13000, tree_footprint_m = 6600;
inline constexpr double minimum_tree_height_m = 1.5, maximum_tree_height_m = 70, minimum_tree_radius_m = 0.6, maximum_tree_radius_m = 20;
// "n,e,heading_deg,length_m,width_m;..." -> up to 8 rectangles (centre, true
// heading of the long axis). Malformed entries are skipped.
inline std::vector<Runway> parse_runways(std::string_view text) {
    std::vector<Runway> out;
    while (!text.empty() && out.size() < maximum_runways) {
        const auto end = text.find(';');
        std::string_view item = text.substr(0, end);
        text = end == std::string_view::npos ? std::string_view{} : text.substr(end + 1);
        std::array<double, 5> v{}; std::size_t count = 0; bool ok = true;
        while (ok && count < v.size()) {
            const auto comma = item.find(',');
            const std::string_view field = item.substr(0, comma);
            char buffer[40]{};
            // Plain decimal numbers only (no spaces, hex, inf or nan).
            if (field.empty() || field.size() >= sizeof(buffer)
                || field.find_first_not_of("+-.0123456789eE") != std::string_view::npos) { ok = false; break; }
            std::memcpy(buffer, field.data(), field.size());
            char* stop{};
            v[count] = std::strtod(buffer, &stop);
            ok = stop == buffer + field.size() && std::isfinite(v[count]);
            ++count;
            if (comma == std::string_view::npos) { item = {}; break; }
            item = item.substr(comma + 1);
            if (count == v.size()) ok = false; // A sixth field.
        }
        if (ok && count == 5 && v[3] >= 50 && v[3] <= 10000 && v[4] >= 5 && v[4] <= 200)
            out.push_back({v[0], v[1], v[2] * pi / 180, v[3], v[4]});
    }
    return out;
}

// ---- assembled scene (builder input) ----------------------------------------
struct SarSceneData {
    int grid{};          // Samples per side.
    double gsd{};        // Metres per sample.
    // Look-aligned frame: sample (row, col) centre = origin + range*row*gsd + cross*col*gsd.
    double origin_n{}, origin_e{};
    double range_n{1}, range_e{};   // Away from the radar.
    double cross_n{}, cross_e{1};   // Right of the look direction.
    double radar_n{}, radar_e{}, radar_alt{};
    double look_az{};               // rad true, radar -> patch centre (= atan2(range_e, range_n)).
    // Ground velocity of the radar platform (m/s; 0, 0 when unknown) and the
    // side of its track the patch lies on: +1 right, -1 left, 0 unknown or
    // within 5 degrees of the track.
    double platform_vn{}, platform_ve{};
    int look_side{};
    // Displayed square (centred in the grid).
    double center_n{}, center_e{}, size_m{};
    // Surface as captured, row-major [row * grid + col]. Unit boxes are NOT
    // drawn into these grids (burn_objects() does that on a copy); runway
    // rectangles are already class `paved` in `cls`.
    std::vector<float> height;          // m MSL: the game's top-down depth image (terrain, buildings, trees) or the terrain query.
    std::vector<float> intensity;       // Range-compensated game intensity (0 where unknown; nominal grass in unmeasured tiles).
    std::vector<std::uint8_t> cls;      // Class per sample (0..6).
    // Capture tiles per side (grid = tiles * tile_pixels) and, per tile
    // [j * tiles + i] (j: range, near first; i: left first): 1 = game texture
    // with validated depth or terrain heights, 0 = terrain heights and plain soil.
    int tiles{};
    std::vector<std::uint8_t> tile_measured;
    std::vector<Object> objects, movers; // Standing / moving (speed > 1 m/s) units and map buildings inside the footprint.
    // Single trees of the game's forest. `trees_known`: the list is the whole
    // forest of the footprint, so class `forest` grows no trees of its own.
    std::vector<Tree> trees;
    bool trees_known{};
    std::vector<Runway> runways;         // Rectangles handed over by the cockpit (world frame).
    bool consistent() const noexcept {
        const std::size_t n = static_cast<std::size_t>(grid) * static_cast<std::size_t>(grid);
        return grid > 0 && gsd > 0 && size_m > 0 && height.size() == n && intensity.size() == n && cls.size() == n;
    }
};

// An empty or cleared colour buffer must not replace the terrain fallback.
inline bool has_surface_texture(const TileFrame& f) noexcept {
    float low = 1e30f, high = 0;
    int valid = 0;
    constexpr int step = 16;
    for (int y = step / 2; y < tile_pixels; y += step) {
        for (int x = step / 2; x < tile_pixels; x += step) {
            const float value = frame_intensity(f, static_cast<std::size_t>(y) * tile_pixels + x);
            if (!std::isfinite(value) || value < 0) continue;
            low = std::min(low, value);
            high = std::max(high, value);
            ++valid;
        }
    }
    constexpr int samples = (tile_pixels / step) * (tile_pixels / step);
    return valid >= samples * 3 / 4 && high > low;
}

struct ImportStats {
    int invalid{}, wrong_view{}, bad_depth{}, empty_colour{}, surface_tiles{};
};

// Gathers tiles into a scene. Used from one worker thread.
class Assembler {
public:
    bool begin(const Plan& plan, Terrain terrain) {
        if (!plan.valid) return false;
        plan_ = plan; terrain_ = std::move(terrain);
        const std::size_t n = static_cast<std::size_t>(plan.grid) * plan.grid;
        height_.assign(n, 0.f); sum_.assign(n, 0.f);
        const std::size_t tiles = static_cast<std::size_t>(plan.tiles) * plan.tiles;
        frames_.assign(tiles, 0); orientation_.assign(tiles, -1); state_.assign(tiles, pending);
        depth_failures_.assign(tiles, 0);
        stats_ = {};
        locked_ = -1;
        return true;
    }
    const Plan& plan() const noexcept { return plan_; }
    // Orientation established by an earlier request (non-flat terrain), or -1.
    void lock_orientation(int orientation) noexcept { locked_ = orientation; }
    int locked_orientation() const noexcept { return locked_; }
    enum TileState : std::uint8_t { pending, accepted, rejected };
    TileState state(int i, int j) const noexcept { return state_[index(i, j)]; }
    int frames(int i, int j) const noexcept { return frames_[index(i, j)]; }
    int accepted_tiles() const noexcept { return static_cast<int>(std::count(state_.begin(), state_.end(), accepted)); }
    const ImportStats& stats() const noexcept { return stats_; }
    // Each queued frame gets its own chance. A stale first frame must not
    // discard the remaining copies of the same tile.
    bool add(int i, int j, const TileFrame& f) {
        if (i < 0 || j < 0 || i >= plan_.tiles || j >= plan_.tiles) return false;
        const std::size_t t = index(i, j);
        if (!frame_valid(f)) {
            ++stats_.invalid;
            if (state_[t] != accepted) state_[t] = rejected;
            return false;
        }
        if (!frame_matches(plan_, tile(plan_, i, j), f)) {
            ++stats_.wrong_view;
            return false;
        }
        const bool first = state_[t] != accepted;
        bool use_terrain = false;
        if (first) {
            auto chosen = choose_orientation(plan_, f, terrain_, i, j, locked_);
            // A cached layout can be stale after a graphics context change.
            if (chosen.best < 0 && locked_ >= 0)
                chosen = choose_orientation(plan_, f, terrain_, i, j, -1);
            if (chosen.best < 0) {
                ++stats_.bad_depth;
                state_[t] = rejected;
                if (++depth_failures_[t] < frames_per_tile || !terrain_.complete()) return false;
                // Only the colour layer is usable. Keep the game's real pixels
                // and source heights from the terrain grid, never invalid depth.
                if (!has_surface_texture(f)) { ++stats_.empty_colour; return false; }
                orientation_[t] = locked_ >= 0 ? locked_ : default_orientation;
                use_terrain = true;
                ++stats_.surface_tiles;
            } else {
                if (chosen.distinct) locked_ = chosen.best;
                orientation_[t] = chosen.best;
            }
            state_[t] = accepted;
        }
        write(i, j, f, first, use_terrain);
        ++frames_[t];
        return true;
    }
    // Averages, fills rejected tiles from the terrain grid, classifies and
    // paints runways and object boxes. False when no usable height exists.
    // `cancel` (optional) is polled every few lines; a cancelled finish returns false.
    bool finish(const std::vector<Runway>& runways, const std::vector<Object>& objects, SarSceneData& out,
                const std::atomic<bool>* cancel = nullptr) {
        const int grid = plan_.grid;
        const std::size_t n = static_cast<std::size_t>(grid) * grid;
        if (!grid || height_.size() != n) return false;
        out = {};
        out.grid = grid; out.gsd = plan_.gsd;
        const auto origin = sample_ground(plan_, 0, 0);
        out.origin_n = origin.n; out.origin_e = origin.e;
        out.range_n = plan_.look_n; out.range_e = plan_.look_e; out.cross_n = plan_.right_n; out.cross_e = plan_.right_e;
        out.radar_n = plan_.radar_n; out.radar_e = plan_.radar_e; out.radar_alt = plan_.radar_alt;
        out.center_n = plan_.center_n; out.center_e = plan_.center_e; out.size_m = plan_.size_m;
        out.look_az = plan_.look_az;
        out.platform_vn = plan_.radar_vn; out.platform_ve = plan_.radar_ve;
        {
            // Patch right of the track: look . right(velocity) > 0.
            const double speed = std::hypot(plan_.radar_vn, plan_.radar_ve);
            const double side = plan_.look_e * plan_.radar_vn - plan_.look_n * plan_.radar_ve;
            out.look_side = !std::isfinite(side) || !(speed > 1) || std::abs(side) < speed * 0.0872 ? 0 : side > 0 ? 1 : -1;
        }
        out.tiles = plan_.tiles;
        out.tile_measured.assign(static_cast<std::size_t>(plan_.tiles) * plan_.tiles, 0);
        out.cls.assign(n, grass);
        bool any = false;
        const auto stop = [cancel] { return cancel && cancel->load(std::memory_order_relaxed); };
        for (int j = 0; j < plan_.tiles; ++j) for (int i = 0; i < plan_.tiles; ++i) {
            if (stop()) return false;
            const std::size_t t = index(i, j);
            const int row0 = j * tile_pixels, col0 = i * tile_pixels;
            if (state_[t] == accepted && frames_[t] > 0) {
                out.tile_measured[t] = 1;
                const float scale = 1.f / static_cast<float>(frames_[t]);
                for (int r = 0; r < tile_pixels; ++r) {
                    float* s = sum_.data() + static_cast<std::size_t>(row0 + r) * grid + col0;
                    for (int c = 0; c < tile_pixels; ++c) s[c] *= scale;
                }
                any = true;
                continue;
            }
            // Fallback: terrain-query heights, no game intensity (plain soil).
            for (int r = 0; r < tile_pixels; ++r) for (int c = 0; c < tile_pixels; ++c) {
                const std::size_t g = static_cast<std::size_t>(row0 + r) * grid + (col0 + c);
                float h = 0;
                if (terrain_at(plan_, terrain_, row0 + r, col0 + c, h)) any = true;
                height_[g] = h; sum_[g] = nominal_intensity[grass];
            }
        }
        if (!any) return false;
        if (!classify_grid(out.cls, out.tile_measured, cancel)) return false;
        out.height = std::move(height_); out.intensity = std::move(sum_);
        height_.clear(); sum_.clear();
        out.runways = runways;
        for (const auto& runway : runways)
            paint_box(out, out.height.data(), out.cls.data(), runway.n, runway.e, runway.heading, runway.length, runway.width, 0, paved);
        for (const auto& object : objects) (object.moving ? out.movers : out.objects).push_back(object);
        return !stop();
    }
    // Paints an oriented rectangle into height/class grids laid out like `s`:
    // class always, plus `height` on top of the ground when positive. Runways
    // never overwrite structures or vehicles.
    static void paint_box(const SarSceneData& s, float* heights, std::uint8_t* classes, double n, double e, double yaw,
                          double length, double width, double height, std::uint8_t kind) {
        if (!(length > 0) || !(width > 0) || !std::isfinite(n + e + yaw)) return;
        const double dn = n - s.origin_n, de = e - s.origin_e;
        const double row = (dn * s.range_n + de * s.range_e) / s.gsd, col = (dn * s.cross_n + de * s.cross_e) / s.gsd;
        const double reach = std::hypot(length, width) / 2 / s.gsd + 1;
        const int r0 = std::max(0, static_cast<int>(std::floor(row - reach))), r1 = std::min(s.grid - 1, static_cast<int>(std::ceil(row + reach)));
        const int c0 = std::max(0, static_cast<int>(std::floor(col - reach))), c1 = std::min(s.grid - 1, static_cast<int>(std::ceil(col + reach)));
        const double fn = std::cos(yaw), fe = std::sin(yaw);
        // Object axes in grid units.
        const double ar = fn * s.range_n + fe * s.range_e, ac = fn * s.cross_n + fe * s.cross_e;
        const double half_l = std::max(length / 2, s.gsd * .5), half_w = std::max(width / 2, s.gsd * .5);
        float base = 0; bool have_base = false;
        for (int r = r0; r <= r1; ++r) for (int c = c0; c <= c1; ++c) {
            const double dr = (r - row) * s.gsd, dc = (c - col) * s.gsd;
            if (std::abs(dr * ar + dc * ac) > half_l || std::abs(-dr * ac + dc * ar) > half_w) continue;
            const std::size_t g = static_cast<std::size_t>(r) * s.grid + c;
            if (kind == paved) { if (classes[g] != structure && classes[g] != vehicle) classes[g] = paved; continue; }
            if (height > 0) {
                // A level top: the lowest ground under the box plus its height.
                if (!have_base) { base = box_base(s, heights, r0, r1, c0, c1, row, col, ar, ac, half_l, half_w); have_base = true; }
                heights[g] = std::max(heights[g], base + static_cast<float>(height));
            }
            classes[g] = kind;
        }
    }
private:
    std::size_t index(int i, int j) const noexcept { return static_cast<std::size_t>(j) * plan_.tiles + i; }
    static float box_base(const SarSceneData& s, const float* heights, int r0, int r1, int c0, int c1, double row, double col,
                          double ar, double ac, double half_l, double half_w) {
        float base = 1e30f;
        for (int r = r0; r <= r1; ++r) for (int c = c0; c <= c1; ++c) {
            const double dr = (r - row) * s.gsd, dc = (c - col) * s.gsd;
            if (std::abs(dr * ar + dc * ac) > half_l || std::abs(-dr * ac + dc * ar) > half_w) continue;
            base = std::min(base, heights[static_cast<std::size_t>(r) * s.grid + c]);
        }
        return base < 1e29f ? base : 0.f;
    }
    void write(int i, int j, const TileFrame& f, bool heights, bool use_terrain) {
        const int grid = plan_.grid, o = orientation_[index(i, j)];
        const int row0 = j * tile_pixels, col0 = i * tile_pixels;
        // Offsets of this tile's samples from the frame's own camera.
        const double side = f.far_m - f.near_m, step = side / tile_pixels;
        for (int r = 0; r < tile_pixels; ++r) {
            const double forward = f.near_m + (r + .5) * step;
            const int canonical_row = tile_pixels - 1 - r;
            for (int c = 0; c < tile_pixels; ++c) {
                const std::size_t source = stored_index(o, canonical_row, c);
                const std::size_t g = static_cast<std::size_t>(row0 + r) * grid + (col0 + c);
                float h = height_[g];
                if (heights) {
                    const float depth = frame_depth(f, source);
                    if (use_terrain || !usable_depth(depth)) {
                        if (!terrain_at(plan_, terrain_, row0 + r, col0 + c, h)) h = 0;
                    } else {
                        h = static_cast<float>(height_from_depth(depth));
                    }
                    height_[g] = h;
                }
                const float raw = frame_intensity(f, source);
                if (!std::isfinite(raw) || raw < 0) continue;
                const double right = (c + .5) * step - side / 2, drop = f.camera_alt - h;
                const double slant = std::sqrt(forward * forward + right * right + drop * drop);
                sum_[g] += static_cast<float>(compensate(raw, slant, drop / slant));
            }
        }
    }
    // Class from the 3x3 mean of the compensated intensity (residual speckle).
    // Unmeasured tiles keep class grass.
    bool classify_grid(std::vector<std::uint8_t>& cls, const std::vector<std::uint8_t>& measured,
                       const std::atomic<bool>* cancel) const {
        const int grid = plan_.grid;
        for (int r = 0; r < grid; ++r) {
            if ((r & 63) == 0 && cancel && cancel->load(std::memory_order_relaxed)) return false;
            const int ra = std::max(r - 1, 0), rb = std::min(r + 1, grid - 1);
            const std::size_t tile_row = static_cast<std::size_t>(r / tile_pixels) * plan_.tiles;
            for (int c = 0; c < grid; ++c) {
                if (!measured[tile_row + static_cast<std::size_t>(c / tile_pixels)]) continue;
                const int ca = std::max(c - 1, 0), cb = std::min(c + 1, grid - 1);
                float sum = 0, peak = 0; int count = 0;
                for (int y = ra; y <= rb; ++y) {
                    const float* line = sum_.data() + static_cast<std::size_t>(y) * grid;
                    for (int x = ca; x <= cb; ++x) { sum += line[x]; peak = std::max(peak, line[x]); ++count; }
                }
                cls[static_cast<std::size_t>(r) * grid + c] = classify(spike_free_mean(sum, peak, count));
            }
        }
        return true;
    }
    Plan plan_{};
    Terrain terrain_{};
    std::vector<float> height_, sum_;
    std::vector<int> frames_, orientation_, depth_failures_;
    ImportStats stats_{};
    std::vector<TileState> state_;
    int locked_ = -1;
};
// Draws every unit box (standing and moving) into copies of the scene's
// height and class grids: the first builder's way of showing them. The port
// of the prototype renders the boxes itself and does not need this.
inline void burn_objects(const SarSceneData& s, std::vector<float>& height, std::vector<std::uint8_t>& cls) {
    if (!s.consistent() || height.size() != s.height.size() || cls.size() != s.cls.size()) return;
    for (const auto* list : {&s.objects, &s.movers})
        for (const auto& o : *list)
            Assembler::paint_box(s, height.data(), cls.data(), o.n, o.e, o.yaw, o.length, o.width, o.height, o.kind);
}
}
