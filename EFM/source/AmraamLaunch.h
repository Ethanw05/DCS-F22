#pragma once
#include <cmath>

// Selection lease on the existing payload callback. No additional DCS hook.
namespace AmraamLaunch {
// DCS copies this three-float argument even when target ID is zero. Keep
// neutral storage alive for the native call; nullptr crashes the payload owner.
inline constexpr float no_target_point[3]{};

struct Selection {
    bool visual = false;
    bool valid = false;
    double sequence = 0;
    double time = -100;
    unsigned type = 0;
    unsigned station = 0;
    unsigned profile = 0;
};

inline Selection selection(double visual, double sequence, double stamp, double now,
    double type, double station, double profile) noexcept {
    const bool valid = (visual == 0 || visual == 1) && std::isfinite(sequence)
        && sequence >= 2 && sequence <= 16777214 && std::fmod(sequence, 2) == 0
        && std::isfinite(stamp) && std::isfinite(now) && now >= stamp && now - stamp <= .15;
    const bool store_valid = std::isfinite(type) && type > 0 && type <= 4294967295.
        && std::floor(type) == type && std::isfinite(station) && station >= 0 && station <= 10
        && std::floor(station) == station && (profile == 1 || profile == 2);
    Selection result{visual == 1, valid && (visual == 0 || store_valid), sequence, stamp};
    if (store_valid) {
        result.type = static_cast<unsigned>(type);
        result.station = static_cast<unsigned>(station);
        result.profile = static_cast<unsigned>(profile);
    }
    return result;
}

inline bool current(const Selection& value, double now) noexcept {
    return value.valid && std::isfinite(now) && now >= value.time && now - value.time <= .15;
}

inline bool prepare(const Selection& value, double now, unsigned& target, const float*& point) noexcept {
    if (!current(value, now)) return false;
    if (value.visual) {
        target = 0;
        point = no_target_point;
    }
    return true;
}
}
