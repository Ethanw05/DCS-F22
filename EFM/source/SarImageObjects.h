// GPL-3.0-or-later. Stored ground-map picture (game art for a cockpit
// display): the procedural look of unit boxes. Private to SarImageBuilder.cpp;
// port of the object part of tools/sar_proto/sar_sim.py (boxes_from_objects,
// _box_points, _tank_points, _aircraft_points, _vehicle_points and the height
// shapes). Pure standard C++.
#pragma once
#include "SarScene.h"
#include <cstdint>
#include <vector>

namespace SarImageDetail {
// Surface classes: 0..6 are the scene's, the rest are derived by the builder.
enum Surface : std::uint8_t {
    water = 0, paved = 1, grass = 2, forest = 3, desert = 4, roof = 5, metal = 6,
    concrete = 7, gravel = 8, wall = 9, airframe = 10, roof_rough = 11, surface_count = 12
};
inline constexpr double pi = 3.14159265358979323846;
inline constexpr double radians = pi / 180.0;
// Tuning shared by the object signatures and the grid passes (prototype DEFAULTS).
inline constexpr double dihedral_gain = 0.25, dihedral_lobe_deg = 12.0, dihedral_floor = 0.05;
inline constexpr double edge_rcs = 0.03, rib_rcs = 0.007;

// Small deterministic generator (splitmix64 stream).
class Rng {
public:
    explicit Rng(std::uint64_t seed) noexcept : state_(seed) {}
    std::uint64_t next() noexcept {
        std::uint64_t z = (state_ += 0x9e3779b97f4a7c15ull);
        z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ull;
        z = (z ^ (z >> 27)) * 0x94d049bb133111ebull;
        return z ^ (z >> 31);
    }
    double unit() noexcept { return static_cast<double>(next() >> 11) * (1.0 / 9007199254740992.0); } // [0, 1)
    double uniform(double lo, double hi) noexcept { return lo + (hi - lo) * unit(); }
    double normal(double mean, double sigma) noexcept;
    double lognormal(double sigma) noexcept; // Unit mean.
    double exponential(double scale) noexcept;
    int integer(int lo, int hi) noexcept { return lo + static_cast<int>(unit() * (hi - lo)); } // [lo, hi)
    int poisson(double mean) noexcept;
private:
    std::uint64_t state_;
};

enum class Kind : std::uint8_t { building, tower, shelter, tank, aircraft, vehicle, metal, mover };
enum class RoofShape : std::uint8_t { flat, gable, arch };
// One object as the grid passes use it (world north / east metres).
struct Box {
    double n{}, e{}, length{}, width{}, height{}, yaw_deg{};
    Kind kind = Kind::building;
    RoofShape roof = RoofShape::flat;
    double ridge{};
    int roof_material = -1;   // -1 picked from the geometry, 0 sheet metal, 1 rough.
    double base{};            // Ground height under the object (m MSL).
    double vn{}, ve{}, rcs{}; // Movers.
};
// Unit records -> signature kinds (type text first, then class and proportions).
void classify(const SarScene::SarSceneData& scene, std::vector<Box>& boxes, std::vector<Box>& movers);
// Generator seeded from the object's own geometry: the same object looks the
// same in every picture.
Rng object_rng(const Box& box, int salt) noexcept;

// One point return in the object frame: a along the length, c across, z above
// the base; `ground` marks a double bounce over the ground in front; `delay`
// is extra slant range (multi-bounce echoes).
struct Scatterer { double a{}, c{}, z{}, rcs{}, delay{}; bool ground{}; };
// (la, lc) = look direction (away from the radar) in the object frame.
void box_points(const Box& box, double la, double lc, double tan_depression, bool metal, std::vector<Scatterer>& out);
void tank_points(const Box& box, double la, double lc, std::vector<Scatterer>& out);
void aircraft_points(const Box& box, double la, double lc, double cell, std::vector<Scatterer>& out);
void vehicle_points(const Box& box, double la, double lc, std::vector<Scatterer>& out);

// Height shapes above the base.
double roof_height(const Box& box, double width, double across) noexcept;
bool roof_is_rough(const Box& box) noexcept;
double tank_roof(const Box& box) noexcept;
struct AircraftShape {
    double length{}, span{}, fin{};
    double fuselage_width{}, fuselage_height{}, wing_height{}, root_le{}, root_te{}, tip_le{}, tip_te{};
    double tail_a0{}, tail_a1{}, tail_span{}, tail_height{}, fin_c{}, fin_a0{}, fin_a1{};
    bool fighter{};
};
AircraftShape aircraft_shape(const Box& box) noexcept;
double aircraft_height(const AircraftShape& shape, double a, double c, double minimum_width) noexcept;
struct VehicleProfile { double cab{}, low{}; bool cab_high{}; };
VehicleProfile vehicle_profile(const Box& box) noexcept;
inline double vehicle_height(const Box& box, const VehicleProfile& p, double along) noexcept {
    const bool is_cab = along > (0.5 - p.cab) * box.length;
    return box.height * (is_cab ? (p.cab_high ? 1.0 : p.low) : (p.cab_high ? p.low : 1.0));
}
}
