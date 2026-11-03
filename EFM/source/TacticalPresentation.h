// GPL-3.0-or-later. Existing cockpit symbology data; no indicator or binding changes.
#pragma once
#include "TacticalSnapshots.h"
namespace Tactical {
struct Point {
    double x{}, y{};
};
struct Offboard {
    unsigned track{};
    Point p{};
    Position position{};
    double rotation{}, vector_rotation{}, vector_length{};
    bool selected{}, offscale{}, vector_valid{};
};
struct Bearing {
    unsigned track{};
    Point p{};
    double angle{}, age{};
    bool optical{}, irst{}, contributor{}, coasting{};
    unsigned count = 1;
};
struct Estimate {
    Point p{};
    double radius{}, age{};
    unsigned track{};
};

class Presentation {
  public:
    bool bind(const Ports &);
    void reset() noexcept;
    void command(int) noexcept;
    bool publish(const Result &, const Snapshots &) noexcept;
    void unavailable() noexcept;

  private:
    using Visibility = std::bitset<capacity>;
    void offboard(const Result &, const Snapshots &, bool, const Visibility &, Visibility &) noexcept;
    void publish_offboard(const Result &, double, unsigned, Visibility &) noexcept;
    void geolocation(const Result &, const Snapshots &, bool, const Visibility &, const Visibility &,
                     Visibility &) noexcept;
    void bearings(const Result &, const Snapshots &, bool, const Visibility &, const Visibility &,
                  const Visibility &) noexcept;
    void publish_bearings(const Result &, unsigned) noexcept;
    std::array<Offboard, capacity> offboard_work_{};
    std::array<Estimate, capacity> estimates_{};
    std::array<Bearing, capacity> bearings_work_{}, clusters_{};
    Block<PictureHeader> header_{};
    std::array<Block<PictureOutput>, 64> picture_{};
    Block<DisplayOutput> display_{};
    std::array<Block<RouteOutput>, 32> routes_{};
    std::array<Block<OffboardOutput>, 24> offboard_{};
    std::array<Block<GeoOutput>, 8> geo_{};
    std::array<Block<BearingOutput>, 8> bearing_{};
    Block<DonorOutput> donor_{};
    Block<DonorRecord> record_{};
    double sequence_{};
    std::uint32_t selected_{}, donor_epoch_{};
    int step_{}, donor_status_{};
    bool accepted_{}, okay_{};
    template <class S> void put(Block<S> &block, unsigned field, double value, bool force = false) noexcept {
        if (!block.set(field, value, force))
            okay_ = false;
    }
    void selection(const Result &, const Snapshots &) noexcept;
    void packet(const Result &, double now) noexcept;
    void navigation(const Snapshots &, bool enabled) noexcept;
    void situation(const Result &, const Snapshots &, bool enabled) noexcept;
};
} // namespace Tactical
