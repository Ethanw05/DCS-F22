// GPL-3.0-or-later. Owned tactical snapshots: World metres/seconds, body radians.
#pragma once
#include <algorithm>
#include <array>
#include <bitset>
#include <cmath>
#include <cstdint>
#include <limits>
#include "NumericChecks.h"

namespace Tactical {
constexpr unsigned capacity = 176;
constexpr unsigned sensors = 5;
constexpr double pi = 3.14159265358979323846;
constexpr double absent = std::numeric_limits<double>::quiet_NaN();
enum Sensor : unsigned { Radar, RF, MWS, Datalink, IRST };
constexpr std::array<unsigned, sensors> limits_count{64, 16, 16, 64, 16};
constexpr std::array<double, sensors> lifetime{20, 12, 3, 26, 2.5};
constexpr std::array<double, sensors> lease{6, 12, .5, 13, 1};
// RF warning holds before a contact coasts; RWR_Computer.lua search_coast/warning_coast.
constexpr double rf_search_hold = 6, rf_warning_hold = 3.5;
// Stationary-emitter fix limits; EW_Geolocation.lua max_radius/max_relative_radius/max_range.
constexpr double fix_max_radius = 10000, fix_max_relative_radius = .5, fix_min_range = 500, fix_max_range = 300000;
// Owner of the RWR presentation math shared by the native DEF overview and the
// Lua EW page. NativeTactical publishes it once per parameter context as
// F22_RWR_PRESENTATION_*; RWR_Proximity.lua reads it for RWR_System and the
// DEF scope radius in Planned_Threat_System/Missile_Flyout.
namespace RwrPresentation {
constexpr double scope_radius = .84, proximity_floor = .14;
// Bearing-only fallback radius by native SIGNAL (1 search, 2 lock, 3 launch).
constexpr std::array<double, 4> signal_radius{0, .78, .53, .28};
// 1 Hz lock, 2 Hz launch/optical attention cue, lit for 60 % of each period.
constexpr double lock_period = 1, launch_period = .5, pulse_duty = .6;
inline double proximity_radius(double power) noexcept { return scope_radius * std::max(proximity_floor, 1 - power); }
inline double pulse(double now, int signal) noexcept {
    if (signal < 2)
        return 1;
    const double period = signal == 2 ? lock_period : launch_period;
    return std::fmod(now, period) < period * pulse_duty ? 1 : 0;
}
} // namespace RwrPresentation
inline bool finite(double x, double bound = 1e9) noexcept {
    return Numeric::finite(x, bound);
}
inline bool same(double a, double b) noexcept {
    return a == b || (std::isnan(a) && std::isnan(b));
}
inline double radians(double degrees) noexcept {
    return degrees * pi / 180;
}
struct Vec {
    double n = absent, u = absent, e = absent;
    bool valid() const noexcept {
        return finite(n) && finite(u) && finite(e);
    }
    Vec operator+(Vec b) const noexcept {
        return {n + b.n, u + b.u, e + b.e};
    }
    Vec operator-(Vec b) const noexcept {
        return {n - b.n, u - b.u, e - b.e};
    }
    Vec operator*(double s) const noexcept {
        return {n * s, u * s, e * s};
    }
    double dot(Vec b) const noexcept {
        return n * b.n + u * b.u + e * b.e;
    }
    double norm2() const noexcept {
        return dot(*this);
    }
};
struct Key {
    Sensor sensor = Radar;
    std::uint32_t source{}, epoch{}, reporter{}, link{};
    bool ppli{};
    bool operator==(const Key &) const = default;
};
inline bool stream(const Key &a, const Key &b) noexcept {
    return a.sensor == b.sensor &&
           (a.sensor != Datalink || (a.reporter == b.reporter && a.link == b.link && a.ppli == b.ppli));
}
struct Fix {
    bool valid{};
    Vec position{};
    double time{}, radius{}, samples{}, expiry{}, radius_time{}, growth{};
};
inline double fix_radius(const Fix &f, double now) noexcept {
    return f.radius + f.growth * std::max(0.0, now - f.radius_time);
}
inline bool fix_current(const Fix &f, double now) noexcept {
    return f.valid && now - f.time >= -.01 && now <= f.expiry && fix_radius(f, now) <= fix_max_radius;
}
struct Observation {
    Key key{};
    double time{}, az{}, el{}, received = absent;
    Vec position{}, velocity{}, world{}, origin{};
    double origin_time = absent;
    double position_sigma = absent, velocity_sigma = absent;
    double range = absent, measured_range = absent, uncertainty = absent;
    double identity_time = absent, hostile_time = absent, power = absent;
    int label = 100, signal{}, general{}, measurement{}, coalition = -1, display = -1, geo_status{};
    bool velocity_valid{}, association_valid{}, observation_known{}, identity_known{};
    bool friendly{}, hostile{}, flight{}, display_flight{}, coalition_known{};
    bool selected{}, estimated{};
    Fix fix{};
};
struct Batch {
    std::array<Observation, 64> contacts{};
    unsigned count{};
    double sequence = -1, time{};
    std::uint32_t epoch{};
    bool valid{};
};
struct Frame {
    std::array<Batch, sensors> batches{};
    double time{};
    bool powered{}, infrared_ready{};
};
struct Position {
    Vec value{};
    double age{}, receive_age = absent, motion_age{};
    bool coast{}, estimated{};
    int state{};
    bool valid{};
};
inline Position donor_position(const Observation &o, double now) noexcept {
    Position p;
    if (!finite(now) || !finite(o.time) || now - o.time < -.05 || now - o.time > lifetime[Datalink] || !o.position.valid() ||
        !o.velocity.valid())
        return p;
    const double stamp = o.observation_known ? o.time : o.received;
    if (!finite(stamp) || (!o.observation_known && now < stamp - .05))
        return p;
    const double elapsed = std::max(0.0, now - stamp);
    p.motion_age = std::min(elapsed, lease[Datalink]);
    p.age = std::max(0.0, now - o.time);
    p.receive_age = finite(o.received) ? std::max(0.0, now - o.received) : absent;
    p.coast = elapsed > lease[Datalink];
    p.estimated = !o.observation_known || p.motion_age > 0;
    p.state = p.coast ? 3 : (p.estimated ? 2 : 1);
    p.value = o.position + o.velocity * p.motion_age;
    p.valid = true;
    return p;
}
struct Track {
    std::uint32_t source{};
    unsigned mask{};
    std::array<int, sensors> observations{-1, -1, -1, -1, -1};
    double age = std::numeric_limits<double>::infinity();
    double az{}, el{}, uncertainty = absent, range = absent, measured_range = absent, range_time{};
    int affiliation = -1, label = 100, signal{}, direction = -1, direction_score{}, priority{};
    bool selected{}, estimated{}, friendly{}, hostile{}, conflict{}, flight{}, display_flight{};
    Fix fix{};
};
struct Result {
    std::array<Observation, capacity> observations{};
    std::array<Track, capacity> tracks{};
    unsigned observations_count{}, count{};
    std::uint32_t epoch = 1;
    double time{};
};
inline double age(const Observation *o, double now) noexcept {
    return o ? std::max(0.0, now - o->time) : 999;
}
inline bool coast(const Observation *o, Sensor sensor, int signal, double now) noexcept {
    const double hold = sensor == MWS     ? lease[MWS]
                        : sensor == IRST ? lifetime[IRST]
                        : signal > 1     ? rf_warning_hold
                                         : rf_search_hold;
    return !o || age(o, now) > hold;
}
inline const Observation *observation(const Result &r, const Track &t, Sensor s) noexcept {
    return t.observations[s] < 0 ? nullptr : &r.observations[static_cast<unsigned>(t.observations[s])];
}
} // namespace Tactical
