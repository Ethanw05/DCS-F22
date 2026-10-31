// GPL-3.0-or-later. Checked INS publication decoder; no host ABI or estimator.
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>

namespace SarNavigationInput {
enum Field : std::size_t {
    schema, sequence, valid, clock_kind, channel, physical_generation, source_epoch,
    position_time, estimate_clock, velocity_time, physical_clock, capture_begin, capture_end,
    north, east, up, velocity_north, velocity_east, velocity_up, position_uncertainty,
    heading_uncertainty, time_uncertainty, velocity_valid, aiding, field_count
};
inline constexpr std::array<const char*, field_count> names{{
    "F22_NAV_ESTIMATE_SCHEMA", "F22_NAV_ESTIMATE_SEQUENCE", "F22_NAV_ESTIMATE_VALID",
    "F22_NAV_ESTIMATE_CLOCK_KIND", "F22_NAV_ESTIMATE_CHANNEL", "F22_NAV_ESTIMATE_PHYSICAL_GENERATION",
    "F22_NAV_ESTIMATE_SOURCE_EPOCH", "F22_NAV_ESTIMATE_POSITION_TIME", "F22_NAV_ESTIMATE_ESTIMATE_CLOCK",
    "F22_NAV_ESTIMATE_VELOCITY_TIME", "F22_NAV_ESTIMATE_PHYSICAL_CLOCK", "F22_NAV_ESTIMATE_CAPTURE_BEGIN",
    "F22_NAV_ESTIMATE_CAPTURE_END", "F22_NAV_ESTIMATE_N", "F22_NAV_ESTIMATE_E", "F22_NAV_ESTIMATE_U",
    "F22_NAV_ESTIMATE_VN", "F22_NAV_ESTIMATE_VE", "F22_NAV_ESTIMATE_VU",
    "F22_NAV_ESTIMATE_POSITION_UNCERTAINTY_M", "F22_NAV_ESTIMATE_HEADING_UNCERTAINTY_RAD",
    "F22_NAV_ESTIMATE_TIME_UNCERTAINTY_S", "F22_NAV_ESTIMATE_VELOCITY_VALID", "F22_NAV_ESTIMATE_AIDING"
}};
inline constexpr double maximum_age_s = .15, maximum_capture_s = .01, maximum_mapping_offset_s = .05;
inline constexpr std::uint32_t maximum_sequence = 16777214, maximum_epoch = 16777215;
enum class Reason { none, conversion, sequence, torn, schema, unavailable, generation, clock, bounds, retired };
struct Vector {
    double n{}, u{}, e{};
    bool operator==(const Vector&) const = default;
};
struct Sample {
    bool valid{}, aided{};
    std::uint32_t sequence{}, channel{}, physical_generation{}, epoch{};
    double time{}, estimate_clock{}, velocity_time{}, physical_clock{}, capture_begin{}, capture_end{};
    Vector position{}, velocity{};
    double position_uncertainty_m{}, heading_uncertainty_rad{}, time_uncertainty_s{};
    bool operator==(const Sample&) const = default;
};
using Values = std::array<double, field_count>;
inline bool integer(double value, double low, double high) noexcept {
    return std::isfinite(value) && value >= low && value <= high && value == std::floor(value);
}
inline bool marker(double value) noexcept {
    return integer(value, 2, maximum_sequence) && static_cast<std::uint32_t>(value) % 2 == 0;
}
inline bool clock_value(double value) noexcept { return std::isfinite(value) && value >= 0 && value < 1e9; }
inline bool fresh(double stamp, double now) noexcept {
    return clock_value(stamp) && stamp <= now && now - stamp <= maximum_age_s;
}
inline bool clocks(const Values& v, double now) noexcept {
    if (!clock_value(now) || v[clock_kind] != 2) return false;
    constexpr std::array stamps{position_time, velocity_time, capture_begin, capture_end};
    for (const auto field : stamps) if (!fresh(v[field], now)) return false;
    if (!clock_value(v[estimate_clock]) || !clock_value(v[physical_clock])) return false;
    const double interval = v[capture_end] - v[capture_begin];
    const double offset = v[estimate_clock] - v[physical_clock];
    return interval >= 0 && interval <= maximum_capture_s
        && std::abs(offset) <= maximum_mapping_offset_s
        && std::abs(v[position_time] - (v[velocity_time] + offset)) <= 1e-7
        && v[position_time] <= v[capture_end]
        && v[capture_end] - v[position_time] <= maximum_mapping_offset_s;
}
inline bool bounds(const Values& v) noexcept {
    constexpr std::array limits{
        std::array{north, east}, std::array{velocity_north, velocity_east}};
    for (const auto field : limits[0]) if (std::abs(v[field]) > 1e7) return false;
    for (const auto field : limits[1]) if (std::abs(v[field]) > 2000) return false;
    if (std::abs(v[up]) > 1e6 || std::abs(v[velocity_up]) > 2000) return false;
    if (v[position_uncertainty] < 0 || v[position_uncertainty] > 1e6) return false;
    if (v[heading_uncertainty] < 0 || v[heading_uncertainty] > 3.14159265358979323846) return false;
    const double uncertainty = std::max(std::abs(v[position_time] - v[capture_begin]),
        std::abs(v[position_time] - v[capture_end]));
    return v[time_uncertainty] >= 0 && v[time_uncertainty] >= uncertainty - 1e-7
        && v[time_uncertainty] <= maximum_mapping_offset_s;
}
inline Reason qualify(const Values& v, double now, std::uint32_t expected_generation) noexcept {
    if (v[schema] != 1) return Reason::schema;
    if (v[valid] != 1 || v[velocity_valid] != 1) return Reason::unavailable;
    if (!integer(v[physical_generation], 1, 4294967295.0)
        || v[physical_generation] != expected_generation) return Reason::generation;
    if (!integer(v[source_epoch], 1, maximum_epoch) || !integer(v[channel], 1, 2)) return Reason::generation;
    if (!integer(v[aiding], 0, 1)) return Reason::bounds;
    if (!clocks(v, now)) return Reason::clock;
    return bounds(v) ? Reason::none : Reason::bounds;
}
inline Sample unpack(const Values& v) noexcept {
    Sample result{};
    result.valid = true; result.aided = v[aiding] == 1;
    result.sequence = static_cast<std::uint32_t>(v[sequence]);
    result.channel = static_cast<std::uint32_t>(v[channel]);
    result.physical_generation = static_cast<std::uint32_t>(v[physical_generation]);
    result.epoch = static_cast<std::uint32_t>(v[source_epoch]);
    result.time = v[position_time]; result.estimate_clock = v[estimate_clock];
    result.velocity_time = v[velocity_time]; result.physical_clock = v[physical_clock];
    result.capture_begin = v[capture_begin]; result.capture_end = v[capture_end];
    result.position = {v[north], v[up], v[east]};
    result.velocity = {v[velocity_north], v[velocity_up], v[velocity_east]};
    result.position_uncertainty_m = v[position_uncertainty];
    result.heading_uncertainty_rad = v[heading_uncertainty];
    result.time_uncertainty_s = v[time_uncertainty];
    return result;
}
// Reader(index, double&) must preserve native conversion status. Read all fields
// between commit markers; no retry, cache renewal, allocation or host call here.
template<class Reader>
Reason decode(Reader& reader, double now, std::uint32_t expected_generation, Sample& output) noexcept {
    output = {};
    Values values{};
    double before = 0, after = 0;
    if (!reader(sequence, before)) return Reason::conversion;
    if (!marker(before)) return Reason::sequence;
    values[sequence] = before;
    for (std::size_t index = 0; index < values.size(); ++index) {
        if (index == sequence) continue;
        if (!reader(index, values[index]) || !std::isfinite(values[index])) return Reason::conversion;
    }
    if (!reader(sequence, after)) return Reason::conversion;
    if (before != after) return Reason::torn;
    const auto reason = qualify(values, now, expected_generation);
    if (reason == Reason::none) output = unpack(values);
    return reason;
}
class Decoder {
    Sample previous_{};
    double last_now_ = -1;
    std::uint32_t retired_epoch_{};
    bool same_observation(Sample next) const noexcept {
        next.sequence = previous_.sequence;
        return next == previous_;
    }
    bool coherent_successor(const Sample& next) const noexcept {
        if (!previous_.valid) return true;
        if (next.sequence < previous_.sequence || next.physical_generation < previous_.physical_generation
            || next.epoch < previous_.epoch) return false;
        if (next.sequence == previous_.sequence) return next == previous_;
        if (next.epoch != previous_.epoch) return true;
        if (next.channel != previous_.channel || next.physical_generation != previous_.physical_generation) return false;
        if (next.time < previous_.time || next.velocity_time < previous_.velocity_time) return false;
        return next.time != previous_.time || same_observation(next);
    }
public:
    void reset() noexcept { previous_ = {}; last_now_ = -1; retired_epoch_ = 0; }
    template<class Reader>
    Reason read(Reader& reader, double now, std::uint32_t expected_generation, Sample& output) noexcept {
        if (clock_value(now)) {
            if (last_now_ >= 0 && now < last_now_) retired_epoch_ = std::max(retired_epoch_, previous_.epoch);
            last_now_ = now;
        }
        const auto reason = decode(reader, now, expected_generation, output);
        if (reason != Reason::none) return reason;
        if (output.epoch <= retired_epoch_ || !coherent_successor(output)) {
            output = {}; return Reason::retired;
        }
        previous_ = output;
        return Reason::none;
    }
};
}
