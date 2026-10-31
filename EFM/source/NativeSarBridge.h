// GPL-3.0-or-later. Optional SAR admission/publication; existing AESA remains RF owner.
#pragma once
#include "AesaRadar.h"
#include <cstdint>
class EDPARAM;
namespace NativeSarBridge {
inline constexpr unsigned capacity = 8;
enum class Reason {
    none, disabled, context, request, navigation, physical, source_changed,
    stale, backpressure, contention, model, exhausted
};
struct Lease {
    std::uint64_t epoch{}, parameter_epoch{}, model_generation{};
    std::uint32_t physical_generation{};
    double request_time = -100;
    AesaRadar::SarRequest request{};
};
struct CompletedGrant {
    AesaRadar::SarGrant grant{};
    Lease lease{};
};
// Parameter-owner thread. Absent/invalid request only disables SAR fields.
void read_controls(EDPARAM&, double now, AesaRadar::Controls&, Lease&) noexcept;
void publish(EDPARAM&, double now) noexcept;
// Sensor-owner thread, immediately before/after the actual Model::update.
void validate_for_sample(double now, const Lease&, AesaRadar::Controls&, const AesaRadar::Model&) noexcept;
void complete(double now, const Lease&, AesaRadar::Model&) noexcept;
// Any thread. Retirement invalidates outstanding copies without waiting for a lock.
void reset() noexcept;
// Future renderer: nonblocking FIFO. Current source lease, not RF-end age, gates
// delayed processing. Check current() again before committing downstream output.
bool try_pop(double now, CompletedGrant&) noexcept;
bool current(const CompletedGrant&, double now) noexcept;
}
