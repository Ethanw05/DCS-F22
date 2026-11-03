// GPL-3.0-or-later. Copies committed sensor packets; failed conversion is not zero.
#pragma once
#include "TacticalPorts.h"
#include "TacticalSchemas.h"
namespace Tactical {
struct Ownship {
    Vec position{};
    std::array<Vec, 3> axes{};
    double heading{};
    bool pose_valid{}, position_valid{}, nav{}, passive{}, critical{};
    std::uint32_t generation{};
    double sequence{};
};
class Snapshots {
  public:
    bool bind(const Ports &);
    bool read(double host_time) noexcept;
    void reset() noexcept;
    Frame frame{};
    Ownship own{};
    Block<Ingress> input{};
    Block<Controls> controls{};
    std::array<Block<RouteInput>, 32> routes{};
    std::array<Block<ScopeInput>, 24> scope{};
    std::uint32_t datalink_epoch() const noexcept {
        return dl_epoch_;
    }

  private:
    std::array<Block<RFInput>, 16> rf_{};
    Block<RadarHeader> radar_header_{};
    std::array<Block<RadarInput>, 64> radar_{};
    Block<DatalinkHeader> dl_header_{};
    std::array<Block<DatalinkInput>, 64> dl_{};
    Block<MWSHeader> mws_header_{};
    std::array<Block<MWSInput>, 16> mws_{};
    Block<IRSTHeader> ir_header_{};
    std::array<Block<IRSTInput>, 16> ir_{};
    std::array<Observation, 64> records_{}, working_{};
    unsigned records_count_{};
    double dl_seen_ = absent, dl_received_ = absent, clock_ = absent;
    std::uint32_t dl_epoch_{};
    void pose() noexcept;
    void radar(double) noexcept;
    void datalink(double) noexcept;
    bool donor(unsigned, double, std::uint32_t, double, Observation &) noexcept;
    void warning(double) noexcept;
    void infrared(double) noexcept;
    bool rf(double, unsigned) noexcept;
};
std::string slot_name(const char *prefix, unsigned slot);
} // namespace Tactical
