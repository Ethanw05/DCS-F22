// GPL-3.0-or-later. Native defensive projection and inspection over fused observations.
#pragma once
#include "TacticalSnapshots.h"
namespace Tactical {
struct Geo {
    bool valid{};
    Vec delta{};
    double range{}, radius{}, age{};
};
struct Projection {
    unsigned track{};
    double right{}, forward{}, horizontal{}, dl_range = absent;
    Geo geo{};
    int priority{};
    bool coast{};
};

class Defense {
  public:
    bool bind(const Ports &);
    void reset() noexcept;
    void command(int) noexcept;
    bool publish(const Result &, const Snapshots &) noexcept;
    void unavailable() noexcept;

  private:
    std::array<Projection, capacity> rows_{};
    Block<DefenseOutput> detail_{};
    std::array<Block<IdentityOutput>, 3> identity_{};
    std::array<Block<OverviewOutput>, 16> overview_{};
    Block<OverviewHeader> header_{};
    std::uint32_t selected_{};
    int step_{};
    bool detail_visible_{}, okay_{};
    template <class S> void put(Block<S> &p, unsigned key, double value, bool force = false) noexcept {
        if (!p.set(key, value, force))
            okay_ = false;
    }
    void inspection(const Result &, const Snapshots &) noexcept;
    void evidence(const Result &, const Track *, double) noexcept;
    void overview(const Result &, const Snapshots &) noexcept;
};
} // namespace Tactical
