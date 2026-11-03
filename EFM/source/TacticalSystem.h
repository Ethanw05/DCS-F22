// GPL-3.0-or-later. Single native owner; host access is outside the pure fusion core.
#pragma once
#include "TacticalDefense.h"
#include "TacticalFusion.h"
#include "TacticalPresentation.h"
namespace Tactical {
class System {
  public:
    bool bind(const Ports &ports) {
        ready_ = snapshots_.bind(ports);
        ready_ = presentation_.bind(ports) && ready_;
        ready_ = defense_.bind(ports) && ready_;
        reset();
        return ready_;
    }
    void reset() noexcept {
        snapshots_.reset();
        fusion_.reset();
        presentation_.reset();
        defense_.reset();
        sequence_ = -1;
        generation_ = 0;
        clock_ = absent;
    }
    void retire() noexcept {
        ready_ = false;
        reset();
    }
    void unavailable() noexcept {
        presentation_.unavailable();
        defense_.unavailable();
    }
    bool update(double now) noexcept {
        if (!ready_)
            return false;
        if (!finite(now) || !snapshots_.read(now)) {
            presentation_.unavailable();
            defense_.unavailable();
            return false;
        }
        const auto generation = snapshots_.own.generation;
        const bool replaced = generation_ && generation_ != generation;
        if (replaced || (finite(clock_) && snapshots_.frame.time < clock_)) {
            fusion_.reset();
            presentation_.reset();
            defense_.reset();
            sequence_ = -1;
        }
        generation_ = generation;
        if (sequence_ == snapshots_.own.sequence)
            return true;
        clock_ = snapshots_.frame.time;
        const auto &result = fusion_.update(snapshots_.frame);
        if (!presentation_.publish(result, snapshots_) || !defense_.publish(result, snapshots_)) {
            unavailable();
            return false;
        }
        sequence_ = snapshots_.own.sequence;
        return true;
    }
    void command(int value) noexcept {
        if (ready_) {
            presentation_.command(value);
            defense_.command(value);
        }
    }
    const Result &result() const noexcept {
        return fusion_.result();
    }
    double sequence() const noexcept {
        return sequence_;
    }
    std::uint32_t generation() const noexcept {
        return generation_;
    }

  private:
    Snapshots snapshots_{};
    Fusion fusion_{};
    Presentation presentation_{};
    Defense defense_{};
    bool ready_{};
    double sequence_ = -1, clock_ = absent;
    std::uint32_t generation_{};
};
} // namespace Tactical
