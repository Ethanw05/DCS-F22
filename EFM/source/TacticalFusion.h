// GPL-3.0-or-later. Fixed-capacity awareness fusion; no host calls or weapon authority.
#pragma once
#include "TacticalTypes.h"

namespace Tactical {
struct HistorySample {
    Vec position{};
    double time{}, sigma{};
};
struct History {
    std::array<HistorySample, 128> samples{};
    std::uint32_t source{};
    unsigned count{}, head{};
    double time = -1;
};
struct Choice {
    int index = -1;
    double score = std::numeric_limits<double>::infinity();
    double second = std::numeric_limits<double>::infinity();
    unsigned count{};
    bool ranked{}, confirm{};
};
struct Entry {
    Observation value{};
    std::uint32_t identity{};
    unsigned parent{}, group{};
    int previous = -1, history = -1, object_class{};
    bool unchanged{}, current{}, delayed{};
    double age{};
    Vec position{};
    std::uint32_t participant{};
    std::array<Choice, 68> candidates{};
    std::bitset<68> groups{};
    std::bitset<capacity> members{}, conflicts{}, links{};
};
struct Evidence {
    Observation value{};
    std::uint32_t identity{};
    std::bitset<capacity> links{};
};
struct StaleRecord {
    Key radar{}, donor{};
    double first{}, last{};
    unsigned count{};
    bool active{}, used{};
};
struct Score {
    bool present{}, ranked{}, veto{}, confirm{};
    double value{};
};
class Fusion {
  public:
    void reset() noexcept;
    const Result &update(const Frame &) noexcept;
    // Pure geometry seam used by the differential contract tests.
    Score score(unsigned a, unsigned b, double now) noexcept;
    unsigned prepare(const Frame &) noexcept;
    const Result &result() const noexcept {
        return result_;
    }

  private:
    std::array<Batch, sensors> batches_{};
    std::array<Entry, capacity> entries_{};
    std::array<Evidence, capacity> previous_{};
    std::array<History, 64> histories_{};
    std::array<StaleRecord, 128> stale_{};
    std::array<Key, 68> groups_{};
    unsigned count_{}, previous_count_{}, group_count_{}, stale_count_{};
    std::uint32_t next_id_ = 1, radar_epoch_{};
    double clock_ = absent;
    Result result_{};
    std::uint32_t allocate() noexcept;
    void history(double now) noexcept;
    void prepare_entry(unsigned, const Observation &, double now) noexcept;
    void match(double now) noexcept;
    void merge(unsigned, unsigned, unsigned &budget) noexcept;
    unsigned root(unsigned) const noexcept;
    void join() noexcept;
    bool confirm(const Entry &, const Entry &) noexcept;
    void publish(double now) noexcept;
    void build(double now) noexcept;
    bool continuity(const Entry &, const Entry &) const noexcept;
    int rf_match(const Entry &, const Entry &, double now, double cone = 0) const noexcept;
    bool estimate(const Entry &, double stamp, Vec &, double &) const noexcept;
};
} // namespace Tactical
