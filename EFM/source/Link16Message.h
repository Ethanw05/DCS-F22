// GPL-3.0-or-later. Current wRadio exported TADIL-J packer input layouts.
// See docs/overhaul/parity-20261029/datalink/README.md for ABI evidence.
#pragma once
#include <cstddef>
#include <cstdint>

namespace Link16Message {
struct Kinematics {
    double altitude_ft{}, latitude_deg{}, longitude_deg{}, course_deg{}, speed_knots{};
    std::uint32_t object_id{}, padding{};
};
struct Ppli {
    Kinematics motion{};
    std::uint64_t callsign_length{3};
    char callsign[8]{'F','2','2',0};
    char callsign_number{};
    char padding[7]{};
    std::uint64_t field139{};
    bool field6{};
    char padding2[7]{};
    std::uint64_t track_number{};
};
static_assert(sizeof(Kinematics)==48 && offsetof(Kinematics,object_id)==40);
static_assert(sizeof(Ppli)==96 && offsetof(Ppli,callsign)==56);
static_assert(offsetof(Ppli,callsign_number)==64 && offsetof(Ppli,field139)==72);
static_assert(offsetof(Ppli,field6)==80 && offsetof(Ppli,track_number)==88);
}
