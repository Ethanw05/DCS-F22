// GPL-3.0-or-later. Fixed storage, original timestamps, no RF service from reads.
#include "NativeSarBridge.h"
#include "SarNavigationInput.h"
#include <Cockpit/CockpitAPI_Declare.h>
#include <array>
#include <atomic>
#include <cmath>
#include <limits>

namespace NativeSarBridge { namespace {
enum RequestField : unsigned {
    schema, sequence, stamp, active, collection, request_id, grid, waveform,
    environment, north, up, east, radius, dwell, request_count
};
constexpr std::array<const char*, request_count> request_names{{
    "F22_SAR_REQUEST_SCHEMA", "F22_SAR_REQUEST_SEQUENCE", "F22_SAR_REQUEST_TIME", "F22_SAR_REQUEST_ACTIVE",
    "F22_SAR_REQUEST_COLLECTION", "F22_SAR_REQUEST_REQUEST", "F22_SAR_REQUEST_GRID", "F22_SAR_REQUEST_WAVEFORM",
    "F22_SAR_REQUEST_ENVIRONMENT", "F22_SAR_REQUEST_N", "F22_SAR_REQUEST_U", "F22_SAR_REQUEST_E",
    "F22_SAR_REQUEST_RADIUS_M", "F22_SAR_REQUEST_DWELL_S"
}};
constexpr std::array physical_names{"EFM_PHYSICAL_VALID", "EFM_PHYSICAL_GENERATION", "EFM_PHYSICAL_STAMP",
    "EFM_PHYSICAL_WORLD_STAMP", "EFM_PHYSICAL_WORLD_CLOCK_KIND", "EFM_POWER_OWNER"};
enum Diagnostic : unsigned {
    d_schema, d_sequence, d_valid, d_ready, d_reason, d_rf_completed, d_enqueued, d_consumed, d_pending,
    d_token, d_bridge_epoch, d_model_generation, d_sar_epoch, d_start, d_end, d_planned_end,
    d_nav_start, d_nav_end, d_pulse_start, d_pulse_end,
    d_phys_start_n, d_phys_start_u, d_phys_start_e, d_phys_end_n, d_phys_end_u, d_phys_end_e,
    d_nav_start_n, d_nav_start_u, d_nav_start_e, d_nav_end_n, d_nav_end_u, d_nav_end_e,
    d_rejected, d_model_pending, d_model_reason, diagnostic_count
};
constexpr std::array<const char*, diagnostic_count> diagnostic_names{{
    "F22_SAR_DIAG_SCHEMA", "F22_SAR_DIAG_SEQUENCE", "F22_SAR_DIAG_VALID", "F22_SAR_DIAG_READY",
    "F22_SAR_DIAG_REASON", "F22_SAR_DIAG_RF_COMPLETED", "F22_SAR_DIAG_ENQUEUED", "F22_SAR_DIAG_CONSUMED",
    "F22_SAR_DIAG_PENDING", "F22_SAR_DIAG_TOKEN", "F22_SAR_DIAG_BRIDGE_EPOCH", "F22_SAR_DIAG_MODEL_GENERATION",
    "F22_SAR_DIAG_SAR_EPOCH", "F22_SAR_DIAG_RF_START", "F22_SAR_DIAG_RF_END", "F22_SAR_DIAG_PLANNED_END",
    "F22_SAR_DIAG_NAV_START", "F22_SAR_DIAG_NAV_END", "F22_SAR_DIAG_PULSE_START", "F22_SAR_DIAG_PULSE_END",
    "F22_SAR_DIAG_PHYS_START_N", "F22_SAR_DIAG_PHYS_START_U", "F22_SAR_DIAG_PHYS_START_E",
    "F22_SAR_DIAG_PHYS_END_N", "F22_SAR_DIAG_PHYS_END_U", "F22_SAR_DIAG_PHYS_END_E",
    "F22_SAR_DIAG_NAV_START_N", "F22_SAR_DIAG_NAV_START_U", "F22_SAR_DIAG_NAV_START_E",
    "F22_SAR_DIAG_NAV_END_N", "F22_SAR_DIAG_NAV_END_U", "F22_SAR_DIAG_NAV_END_E",
    "F22_SAR_DIAG_REJECTED", "F22_SAR_DIAG_MODEL_PENDING", "F22_SAR_DIAG_MODEL_REASON"
}};
using RequestValues = std::array<double, request_count>;
struct Shared {
    std::atomic_flag lock = ATOMIC_FLAG_INIT;
    std::atomic<std::uint64_t> epoch{1}, active_epoch{}, lifecycle{1};
    std::atomic<double> request_time{-100}, navigation_time{-100};
    std::atomic<Reason> reason{Reason::disabled};
    std::atomic<bool> exhausted{};
    std::array<CompletedGrant, capacity> queue{};
    CompletedGrant latest{};
    std::uint64_t queue_epoch{}, enqueued{}, consumed{};
    std::uint32_t rf_completed{}, rejected{}, model_pending{};
    AesaRadar::SarReason model_reason = AesaRadar::SarReason::disabled;
    unsigned head{}, count{};
} shared;
class TryGuard {
    bool held_ = !shared.lock.test_and_set(std::memory_order_acquire);
public:
    ~TryGuard() { if (held_) shared.lock.clear(std::memory_order_release); }
    bool held() const noexcept { return held_; }
};
void synchronize_queue() noexcept {
    const auto epoch = shared.epoch.load(std::memory_order_acquire);
    if (shared.queue_epoch == epoch) return;
    shared.queue_epoch = epoch; shared.head = 0; shared.count = 0; shared.latest = {};
    shared.queue.fill({});
    shared.rf_completed = 0; shared.rejected = 0; shared.model_pending = 0;
    shared.model_reason = AesaRadar::SarReason::disabled;
}
bool advance(std::atomic<std::uint64_t>& value) noexcept {
    auto old = value.load(std::memory_order_acquire);
    for (unsigned attempt = 0; attempt < 4; ++attempt) {
        if (old == std::numeric_limits<std::uint64_t>::max()) return false;
        if (value.compare_exchange_weak(old, old + 1, std::memory_order_acq_rel)) return true;
    }
    return false;
}
void retire(Reason reason, bool force = false) noexcept {
    const auto was_active = shared.active_epoch.exchange(0, std::memory_order_acq_rel);
    if (force || was_active) {
        if (!advance(shared.epoch)) reason = Reason::exhausted;
    }
    shared.reason.store(reason, std::memory_order_release);
    if (reason == Reason::exhausted) shared.exhausted.store(true, std::memory_order_release);
    TryGuard guard;
    if (guard.held()) synchronize_queue();
}
bool fresh(double time, double now, double age) noexcept {
    return std::isfinite(now) && now >= 0 && std::isfinite(time) && time >= 0 && time <= now && now - time <= age;
}
bool lease_current(const Lease& lease, double now) noexcept {
    const auto epoch = shared.epoch.load(std::memory_order_acquire);
    return !shared.exhausted.load(std::memory_order_acquire) && lease.epoch != 0 && lease.epoch == epoch
        && shared.active_epoch.load(std::memory_order_acquire) == epoch
        && fresh(shared.request_time.load(std::memory_order_acquire), now, .25)
        && fresh(shared.navigation_time.load(std::memory_order_acquire), now, SarNavigationInput::maximum_age_s)
        && shared.epoch.load(std::memory_order_acquire) == epoch;
}
struct Adapter {
    std::array<void*, request_count> requests{};
    std::array<void*, SarNavigationInput::field_count> navigation{};
    std::array<void*, physical_names.size()> physical{};
    std::array<void*, diagnostic_count> diagnostics{};
    EDPARAM* owner{};
    std::uint64_t parameter_epoch{}, lifecycle{}, model_generation{};
    std::uint32_t diagnostic_sequence{}, physical_generation{};
    double last_now = -1;
    RequestValues previous{};
    AesaRadar::SarRequest previous_identity{};
    SarNavigationInput::Decoder decoder{};
    bool bound{}, have_request{};
    bool current(EDPARAM& p) const noexcept {
        return bound && owner == &p && parameter_epoch == p.epoch() && p.numericReady() && p.publicationReady()
            && lifecycle == shared.lifecycle.load(std::memory_order_acquire);
    }
    template<std::size_t N>
    bool handles(EDPARAM& p, const std::array<const char*, N>& names, std::array<void*, N>& out) noexcept {
        for (std::size_t i = 0; i < N; ++i) if (!(out[i] = p.getParamHandle(names[i]))) return false;
        return true;
    }
    bool bind(EDPARAM& p) noexcept {
        const auto life = shared.lifecycle.load(std::memory_order_acquire);
        if (current(p) && lifecycle == life) return true;
        retire(Reason::context, true); bound = false; decoder.reset(); have_request = false;
        previous_identity = {}; model_generation = 0; physical_generation = 0; last_now = -1;
        if (!p.numericReady() || !p.publicationReady()) return false;
        const auto context = p.epoch();
        if (!handles(p, request_names, requests) || !handles(p, SarNavigationInput::names, navigation)
            || !handles(p, physical_names, physical) || !handles(p, diagnostic_names, diagnostics)) return false;
        if (context != p.epoch() || life != shared.lifecycle.load(std::memory_order_acquire)) return false;
        owner = &p; parameter_epoch = context; lifecycle = life; bound = true;
        return true;
    }
    bool physical_sample(EDPARAM& p, double now, std::array<double, 6>& values) noexcept {
        for (std::size_t i = 0; i < values.size(); ++i) if (!p.getParamNumber(physical[i], values[i])) return false;
        return values[0] == 1 && values[4] == 2 && values[5] == 1
            && SarNavigationInput::integer(values[1], 1, 4294967295.0)
            && SarNavigationInput::clock_value(values[2]) && fresh(values[3], now, .15);
    }
    bool request_identity(const RequestValues& values, double now) noexcept {
        if (values[schema] != 1 || (values[active] != 0 && values[active] != 1) || !fresh(values[stamp], now, .25)) return false;
        if (have_request && (values[sequence] < previous[sequence] || values[stamp] < previous[stamp])) return false;
        if (have_request && values[sequence] == previous[sequence] && values != previous) return false;
        previous = values; have_request = true;
        return true;
    }
    bool request_packet(EDPARAM& p, double now, RequestValues& values) noexcept {
        double first = 0, last = 0;
        if (!p.getParamNumber(requests[sequence], first) || !SarNavigationInput::marker(first)) return false;
        values[sequence] = first;
        for (unsigned i = 0; i < request_count; ++i) {
            if (i != sequence && !p.getParamNumber(requests[i], values[i])) return false;
        }
        if (!p.getParamNumber(requests[sequence], last) || first != last || !current(p)) return false;
        return request_identity(values, now);
    }
} adapter;
bool request_geometry(const RequestValues& v) noexcept {
    for (const auto field : {collection, request_id, grid, waveform, environment})
        if (!SarNavigationInput::integer(v[field], 1, 4294967295.0)) return false;
    return std::abs(v[north]) <= 1e7 && std::abs(v[east]) <= 1e7 && std::abs(v[up]) <= 1e6
        && v[radius] >= .1 && v[radius] <= 5000 && v[dwell] >= .001 && v[dwell] <= .05;
}
bool joined_inputs(EDPARAM& p, double now, RequestValues& request, SarNavigationInput::Sample& nav,
                   std::uint32_t& generation) noexcept {
    std::array<double, 6> before{}, after{};
    if (!adapter.physical_sample(p, now, before)) { retire(Reason::physical); return false; }
    auto reader = [&p](std::size_t index, double& value) noexcept { return p.getParamNumber(adapter.navigation[index], value); };
    generation = static_cast<std::uint32_t>(before[1]);
    if (adapter.physical_generation && generation != adapter.physical_generation) {
        retire(Reason::source_changed, true); adapter.have_request = false;
    }
    if (adapter.decoder.read(reader, now, generation, nav) != SarNavigationInput::Reason::none) {
        retire(Reason::navigation); return false;
    }
    if (!adapter.request_packet(p, now, request)) { retire(Reason::request); return false; }
    if (request[active] != 1) { retire(Reason::disabled); return false; }
    if (!request_geometry(request)) { retire(Reason::request); return false; }
    if (!adapter.physical_sample(p, now, after) || before != after || !adapter.current(p)) {
        retire(Reason::physical); return false;
    }
    return true;
}
void put_vector(std::array<double, diagnostic_count>& out, unsigned start, AesaRadar::Vector v) noexcept {
    out[start] = v.n; out[start + 1] = v.u; out[start + 2] = v.e;
}
void diagnostic_grant(std::array<double, diagnostic_count>& v, const CompletedGrant& completed) noexcept {
    const auto& g = completed.grant;
    v[d_token] = static_cast<double>(g.token); v[d_bridge_epoch] = static_cast<double>(completed.lease.epoch);
    v[d_model_generation] = static_cast<double>(g.model_generation); v[d_sar_epoch] = static_cast<double>(g.epoch);
    v[d_start] = g.start_time; v[d_end] = g.end_time; v[d_planned_end] = g.planned_end_time;
    v[d_nav_start] = g.start_navigation.time; v[d_nav_end] = g.end_navigation.time;
    v[d_pulse_start] = g.pulse_start_time; v[d_pulse_end] = g.pulse_end_time;
    put_vector(v, d_phys_start_n, g.start_pose.position); put_vector(v, d_phys_end_n, g.end_pose.position);
    put_vector(v, d_nav_start_n, g.start_navigation.position); put_vector(v, d_nav_end_n, g.end_navigation.position);
}
std::uint64_t sampled_bridge_epoch{}; // Only the existing sensor callback writes this.
bool admit_context(EDPARAM& p, double now, const AesaRadar::Controls& controls) noexcept {
    if (!adapter.bind(p)) { retire(Reason::context); return false; }
    if (shared.exhausted.load(std::memory_order_acquire)) return false;
    if (!controls.enabled || !controls.emit) { retire(Reason::disabled); return false; }
    if (std::isfinite(now) && adapter.last_now >= 0 && now < adapter.last_now) {
        retire(Reason::source_changed, true); adapter.have_request = false;
    }
    if (std::isfinite(now)) adapter.last_now = now;
    return true;
}
}
void read_controls(EDPARAM& p, double now, AesaRadar::Controls& controls, Lease& lease) noexcept {
    controls.sar_request = {}; controls.sar_navigation = {}; lease = {};
    if (!admit_context(p, now, controls)) return;
    RequestValues v{}; SarNavigationInput::Sample navigation{}; std::uint32_t physical = 0;
    if (!joined_inputs(p, now, v, navigation, physical)) return;
    AesaRadar::SarRequest request{true, static_cast<std::uint32_t>(v[collection]), static_cast<std::uint32_t>(v[request_id]),
        static_cast<std::uint32_t>(v[grid]), static_cast<std::uint32_t>(v[waveform]), navigation.epoch,
        static_cast<std::uint32_t>(v[environment]), {v[north], v[up], v[east]}, v[radius], v[dwell]};
    if (request != adapter.previous_identity || physical != adapter.physical_generation
        || controls.generation != adapter.model_generation) retire(Reason::source_changed, true);
    adapter.previous_identity = request; adapter.physical_generation = physical; adapter.model_generation = controls.generation;
    const auto epoch = shared.epoch.load(std::memory_order_acquire);
    if (epoch == std::numeric_limits<std::uint64_t>::max()) { retire(Reason::exhausted); return; }
    if (!adapter.current(p)) { retire(Reason::context); return; }
    shared.request_time.store(v[stamp], std::memory_order_release);
    shared.navigation_time.store(navigation.time, std::memory_order_release);
    shared.active_epoch.store(epoch, std::memory_order_release);
    shared.reason.store(Reason::none, std::memory_order_release);
    controls.sar_request = request;
    controls.sar_navigation = {true, navigation.epoch, navigation.time,
        {navigation.position.n, navigation.position.u, navigation.position.e},
        {navigation.velocity.n, navigation.velocity.u, navigation.velocity.e}, navigation.velocity_time,
        navigation.position_uncertainty_m, navigation.heading_uncertainty_rad, navigation.time_uncertainty_s};
    lease = {epoch, p.epoch(), controls.generation, physical, v[stamp], request};
    if (!lease_current(lease, now)) { controls.sar_request = {}; controls.sar_navigation = {}; lease = {}; }
}
void validate_for_sample(double now, const Lease& lease, AesaRadar::Controls& controls, const AesaRadar::Model& model) noexcept {
    controls.sar_start_allowed = false;
    controls.sar_rf_sample_available = true;
    if (!controls.enabled || !controls.emit || !lease_current(lease, now)) {
        controls.sar_request = {}; controls.sar_navigation = {}; retire(Reason::stale); return;
    }
    if (sampled_bridge_epoch != lease.epoch) {
        sampled_bridge_epoch = lease.epoch;
        controls.sar_request = {}; controls.sar_navigation = {}; return;
    }
    if (!fresh(controls.sar_navigation.time, now, .05) || !fresh(controls.sar_navigation.velocity_time, now, .05)) {
        controls.sar_rf_sample_available = false;
        shared.reason.store(Reason::navigation, std::memory_order_release);
        return;
    }
    TryGuard guard;
    if (!guard.held()) { shared.reason.store(Reason::contention, std::memory_order_release); return; }
    synchronize_queue();
    const auto& status = model.status();
    const unsigned in_flight = status.dwelling && status.beam.service == AesaRadar::TaskClass::coherent_sar ? 1u : 0u;
    const auto reserved = shared.count + status.sar_pending + in_flight;
    controls.sar_start_allowed = reserved < capacity;
    shared.reason.store(controls.sar_start_allowed ? Reason::none : Reason::backpressure, std::memory_order_release);
}
void complete(double now, const Lease& lease, AesaRadar::Model& model) noexcept {
    if (!lease_current(lease, now) || !model.status().ready) { retire(Reason::model); return; }
    TryGuard guard;
    if (!guard.held()) { shared.reason.store(Reason::contention, std::memory_order_release); return; }
    synchronize_queue();
    shared.rf_completed = model.status().sar_dwells; shared.rejected = model.status().sar_rejected;
    shared.model_reason = model.status().sar_reason;
    for (unsigned i = 0; i < capacity && shared.count < capacity; ++i) {
        AesaRadar::SarGrant grant{};
        if (!model.pop_sar_grant(grant)) break;
        if (grant.request != lease.request || grant.model_generation != lease.model_generation) continue;
        const unsigned tail = (shared.head + shared.count) % capacity;
        shared.queue[tail] = {grant, lease}; shared.latest = shared.queue[tail];
        ++shared.count; ++shared.enqueued;
    }
    shared.model_pending = model.status().sar_pending;
    synchronize_queue(); // A concurrent retirement cannot leave a usable old entry.
}
void reset() noexcept {
    const bool advanced = advance(shared.lifecycle);
    retire(advanced ? Reason::context : Reason::exhausted, true);
}
bool current(const CompletedGrant& grant, double now) noexcept { return grant.grant.token != 0 && lease_current(grant.lease, now); }
bool try_pop(double now, CompletedGrant& output) noexcept {
    output = {};
    TryGuard guard;
    if (!guard.held()) return false;
    synchronize_queue();
    if (!shared.count) return false;
    auto next = shared.queue[shared.head];
    if (!current(next, now)) return false;
    shared.queue[shared.head] = {}; shared.head = (shared.head + 1) % capacity; --shared.count;
    if (!current(next, now)) return false;
    output = next; ++shared.consumed;
    return true;
}
void publish(EDPARAM& p, double now) noexcept {
    if (!adapter.current(p)) return;
    std::array<double, diagnostic_count> values{};
    std::uint64_t source_epoch = 0;
    {
        TryGuard guard;
        if (!guard.held()) return;
        synchronize_queue();
        source_epoch = shared.queue_epoch;
        values[d_valid] = current(shared.latest, now) ? 1 : 0;
        values[d_ready] = shared.active_epoch.load(std::memory_order_acquire) == shared.epoch.load(std::memory_order_acquire) ? 1 : 0;
        values[d_reason] = static_cast<double>(shared.reason.load(std::memory_order_acquire));
        values[d_rf_completed] = shared.rf_completed; values[d_enqueued] = static_cast<double>(shared.enqueued);
        values[d_consumed] = static_cast<double>(shared.consumed); values[d_pending] = shared.count;
        values[d_rejected] = shared.rejected; values[d_model_pending] = shared.model_pending;
        values[d_model_reason] = static_cast<double>(shared.model_reason);
        diagnostic_grant(values, shared.latest);
    }
    if (adapter.diagnostic_sequence >= 16777214) {
        p.setParamNumber(adapter.diagnostics[d_sequence], 16777215); return;
    }
    const auto epoch = p.epoch();
    const auto next = adapter.diagnostic_sequence + 2;
    if (!p.setParamNumber(adapter.diagnostics[d_sequence], next - 1)) return;
    values[d_schema] = 1;
    for (unsigned i = 0; i < diagnostic_count; ++i) {
        if (i == d_sequence) continue;
        if (!adapter.current(p) || !p.setParamNumber(adapter.diagnostics[i], values[i])) return;
    }
    if (epoch != p.epoch() || !adapter.current(p) || source_epoch != shared.epoch.load(std::memory_order_acquire)) return;
    adapter.diagnostic_sequence = next;
    p.setParamNumber(adapter.diagnostics[d_sequence], next);
}
}
