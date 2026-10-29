// Lua terrain evidence -> native recovery, schema 1; World seconds, N/U/E metres.
#pragma once
#include "GcasController.h"
#include <array>

namespace RaptorGCAS {
enum PacketField : unsigned { Sequence, Schema, Valid, Generation, Stamp, North, Up,
    East, VNorth, VUp, VEast, Impact, ImpactSeconds, FieldCount };
using Packet = std::array<double, FieldCount>;
inline bool committed_sequence(double sequence) {
    return std::isfinite(sequence) && sequence >= 2.0 && sequence <= 999999998.0 &&
        std::fmod(sequence, 2.0) == 0.0;
}
inline bool qualified(const Packet& value, double generation) {
    for (double number : value) if (!std::isfinite(number)) return false;
    for (unsigned index = North; index <= VEast; ++index) {
        const double bound = index >= VNorth ? 5000.0 : 10000000.0;
        if (std::abs(value[index]) > bound) return false;
    }
    return value[Schema] == 1.0 && value[Valid] == 1.0 && value[Generation] == generation &&
        (value[Impact] == 0.0 || value[Impact] == 1.0);
}
inline bool recent(const Packet& value, double age) {
    return std::isfinite(age) && value[Stamp] >= 0.0 && age >= -.01 && age <= .25 &&
        value[ImpactSeconds] >= 0.0 && value[ImpactSeconds] <= 30.0;
}
inline bool same_trajectory(const Packet& value, double age, double north, double up, double east) {
    const double dn = north - value[North] - value[VNorth] * age;
    const double du = up - value[Up] - value[VUp] * age;
    const double de = east - value[East] - value[VEast] * age;
    const double distance2 = dn * dn + du * du + de * de;
    return std::isfinite(distance2) && distance2 <= 2500.0;
}

template<class Reader>
Threat read_terrain(Reader read, double generation, double now,
    double north, double up, double east) {
    Threat result;
    Packet value{};
    value[Sequence] = read(Sequence);
    if (!committed_sequence(value[Sequence])) return result;
    for (unsigned index = Schema; index < FieldCount; ++index) value[index] = read(index);
    if (value[Sequence] != read(Sequence) || value[Valid] != read(Valid) ||
        value[Generation] != read(Generation)) return result;
    if (!qualified(value, generation)) return result;
    const double age = now - value[Stamp];
    if (!recent(value, age) || !same_trajectory(value, age, north, up, east)) return result;
    result.valid = true;
    result.impact = value[Impact] == 1.0;
    result.impact_seconds = std::max(0.0, value[ImpactSeconds] - age);
    return result;
}
} // namespace RaptorGCAS
