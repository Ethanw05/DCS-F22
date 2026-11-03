// GPL-3.0-or-later. Owned tactical snapshots: World metres/seconds, body radians.
#pragma once
#include <algorithm>
#include <array>
#include <bitset>
#include <cmath>
#include <cstdint>
#include <limits>

namespace Tactical {
constexpr unsigned capacity = 176;
constexpr unsigned sensors = 5;
constexpr double pi = 3.14159265358979323846;
constexpr double absent = std::numeric_limits<double>::quiet_NaN();
enum Sensor : unsigned { Radar, RF, MWS, Datalink, IRST };
constexpr std::array<unsigned, sensors> limits_count{64, 16, 16, 64, 16};
constexpr std::array<double, sensors> lifetime{20, 12, 3, 26, 2.5};
constexpr std::array<double, sensors> lease{6, 12, .5, 13, 1};
inline bool finite(double x, double bound = 1e9) noexcept {
    return std::isfinite(x) && std::abs(x) < bound;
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
    if (!finite(now) || !finite(o.time) || now - o.time < -.05 || now - o.time > 26 || !o.position.valid() ||
        !o.velocity.valid())
        return p;
    const double stamp = o.observation_known ? o.time : o.received;
    if (!finite(stamp) || (!o.observation_known && now < stamp - .05))
        return p;
    const double elapsed = std::max(0.0, now - stamp);
    p.motion_age = std::min(elapsed, 13.0);
    p.age = std::max(0.0, now - o.time);
    p.receive_age = finite(o.received) ? std::max(0.0, now - o.received) : absent;
    p.coast = elapsed > 13;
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
    const double hold = sensor == MWS ? .5 : sensor == IRST ? 2.5 : signal > 1 ? 3.5 : 6;
    return !o || age(o, now) > hold;
}
inline const Observation *observation(const Result &r, const Track &t, Sensor s) noexcept {
    return t.observations[s] < 0 ? nullptr : &r.observations[static_cast<unsigned>(t.observations[s])];
}
} // namespace Tactical
