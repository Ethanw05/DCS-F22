// GPL-3.0-or-later. Actual bridge/decoder/model with explicit parameter ports.
#include "../../EFM/source/NativeSarBridge.h"
#include "../../EFM/source/SarNavigationInput.h"
#include <Cockpit/CockpitAPI_Declare.h>
#include <array>
#include <atomic>
#include <cstdio>
#include <map>
#include <string>
#include <thread>

namespace {
using namespace AesaRadar;
unsigned checks{}, failures{};
void check(bool value, const char* why) {
    ++checks;
    if (!value) { ++failures; std::printf("FAIL %s\n", why); }
}
struct Parameter { double value{}; bool convertible = true; std::string name; };
std::map<std::string, Parameter> parameters;
std::string mutate_on;
bool mutate_physical{}, mutate_request{};
void* handle(const char* name) {
    auto& p = parameters[name]; p.name = name; return &p;
}
void write(void* slot, double value) { static_cast<Parameter*>(slot)->value = value; }
bool read(const void* slot, double& value, bool) {
    const auto& p = *static_cast<const Parameter*>(slot);
    if (!p.convertible) return false;
    value = p.value;
    if (p.name == mutate_on) {
        if (mutate_request) parameters["F22_SAR_REQUEST_SEQUENCE"].value += 2;
        if (mutate_physical) parameters["EFM_PHYSICAL_WORLD_STAMP"].value += .001;
        mutate_on.clear();
    }
    return true;
}
void set(const char* name, double value) { write(handle(name), value); }
double get(const char* name) { return parameters[name].value; }
void connect(EDPARAM& api) {
    api.ed_param_api.pfn_ed_cockpit_get_parameter_handle = handle;
    api.ed_param_api.pfn_ed_cockpit_update_parameter_with_number = write;
    api.ed_param_api.pfn_ed_cockpit_parameter_value_to_number = read;
}
Pose pose(double now) {
    Pose p{}; p.position = {(now - 100) * 200, 9000, 0}; p.velocity = {200, 0, 0}; return p;
}
void source(double now, unsigned sequence, unsigned grid = 3) {
    set("EFM_PHYSICAL_VALID", 1); set("EFM_PHYSICAL_GENERATION", 3);
    set("EFM_PHYSICAL_STAMP", now - 100); set("EFM_PHYSICAL_WORLD_STAMP", now);
    set("EFM_PHYSICAL_WORLD_CLOCK_KIND", 2); set("EFM_POWER_OWNER", 1);
    set("F22_SAR_REQUEST_SCHEMA", 1); set("F22_SAR_REQUEST_SEQUENCE", sequence);
    set("F22_SAR_REQUEST_TIME", now); set("F22_SAR_REQUEST_ACTIVE", 1);
    set("F22_SAR_REQUEST_COLLECTION", 1); set("F22_SAR_REQUEST_REQUEST", 2); set("F22_SAR_REQUEST_GRID", grid);
    set("F22_SAR_REQUEST_WAVEFORM", 4); set("F22_SAR_REQUEST_ENVIRONMENT", 5);
    set("F22_SAR_REQUEST_N", 30000); set("F22_SAR_REQUEST_U", 0); set("F22_SAR_REQUEST_E", 10000);
    set("F22_SAR_REQUEST_RADIUS_M", 100); set("F22_SAR_REQUEST_DWELL_S", .01);
    const auto p = pose(now);
    set("F22_NAV_ESTIMATE_SCHEMA", 1); set("F22_NAV_ESTIMATE_SEQUENCE", sequence);
    set("F22_NAV_ESTIMATE_VALID", 1); set("F22_NAV_ESTIMATE_CLOCK_KIND", 2); set("F22_NAV_ESTIMATE_CHANNEL", 1);
    set("F22_NAV_ESTIMATE_PHYSICAL_GENERATION", 3); set("F22_NAV_ESTIMATE_SOURCE_EPOCH", 7);
    set("F22_NAV_ESTIMATE_POSITION_TIME", now); set("F22_NAV_ESTIMATE_ESTIMATE_CLOCK", now - 100);
    set("F22_NAV_ESTIMATE_VELOCITY_TIME", now); set("F22_NAV_ESTIMATE_PHYSICAL_CLOCK", now - 100);
    set("F22_NAV_ESTIMATE_CAPTURE_BEGIN", now); set("F22_NAV_ESTIMATE_CAPTURE_END", now);
    set("F22_NAV_ESTIMATE_N", p.position.n + .2); set("F22_NAV_ESTIMATE_U", p.position.u + .1);
    set("F22_NAV_ESTIMATE_E", p.position.e - .3); set("F22_NAV_ESTIMATE_VN", 200);
    set("F22_NAV_ESTIMATE_VU", 0); set("F22_NAV_ESTIMATE_VE", 0);
    set("F22_NAV_ESTIMATE_POSITION_UNCERTAINTY_M", 15); set("F22_NAV_ESTIMATE_HEADING_UNCERTAINTY_RAD", .001);
    set("F22_NAV_ESTIMATE_TIME_UNCERTAINTY_S", 0); set("F22_NAV_ESTIMATE_VELOCITY_VALID", 1);
    set("F22_NAV_ESTIMATE_AIDING", 1);
}
struct Scene final : Environment {
    bool interference(double now, const Pose&, const Beam&, Interference& out, QueryStats&) noexcept override {
        out = {true, 0, now, 0}; return true;
    }
    bool query(const Pose&, const Beam&, std::span<Truth>, std::size_t& count, QueryStats&) noexcept override { count = 0; return true; }
    bool visible(const Pose&, const Truth&, QueryStats&) noexcept override { return true; }
};
struct Rig {
    EDPARAM api;
    Model model;
    Scene scene;
    Controls controls;
    NativeSarBridge::Lease lease;
    double now = 100;
    unsigned sequence = 2, grid = 3;
    Rig() {
        NativeSarBridge::reset(); parameters.clear(); mutate_on.clear(); mutate_physical = false; mutate_request = false;
        connect(api); controls.enabled = true; controls.surface = true; controls.generation = 10;
    }
    void inputs() {
        source(now, sequence, grid); sequence += 2;
        NativeSarBridge::read_controls(api, now, controls, lease);
    }
    void tick(double time) {
        now = time; inputs();
        NativeSarBridge::validate_for_sample(now, lease, controls, model);
        check(model.update(now, controls, pose(now), scene), "actual AESA model remains ready");
        NativeSarBridge::complete(now, lease, model);
    }
};
void default_off_and_torn() {
    Rig r{};
    NativeSarBridge::read_controls(r.api, r.now, r.controls, r.lease);
    check(!r.controls.sar_request.enabled && r.controls.enabled && r.controls.surface, "absent SAR leaves ordinary controls intact");
    r.inputs();
    check(r.controls.sar_request.enabled && r.controls.sar_request.navigation_generation == 7,
        "navigation generation comes from actual decoded INS source");
    check(r.controls.sar_navigation.velocity_time == r.now && r.controls.sar_navigation.position_uncertainty_m == 15,
        "independent original velocity time and uncertainty retained");
    source(r.now, r.sequence);
    mutate_on = "F22_SAR_REQUEST_N"; mutate_request = true;
    NativeSarBridge::read_controls(r.api, r.now, r.controls, r.lease);
    check(!r.controls.sar_request.enabled, "torn request fails closed");
    source(r.now, r.sequence + 2); mutate_request = false; mutate_physical = true;
    mutate_on = "F22_NAV_ESTIMATE_N";
    NativeSarBridge::read_controls(r.api, r.now, r.controls, r.lease);
    check(!r.controls.sar_request.enabled, "physical generation/stamp envelope must remain coherent across reads");
}
void missing_conversion() {
    Rig r{}; r.inputs();
    std::array<std::string, 64> keys{}; unsigned count = 0;
    for (const auto& [key, value] : parameters) {
        (void)value;
        if (key.find("F22_SAR_DIAG_") != 0) keys[count++] = key;
    }
    for (unsigned i = 0; i < count; ++i) {
        NativeSarBridge::reset(); source(r.now, 2); parameters[keys[i]].convertible = false;
        NativeSarBridge::read_controls(r.api, r.now, r.controls, r.lease);
        check(!r.controls.sar_request.enabled && r.controls.enabled, "failed native field conversion withdraws SAR alone");
        parameters[keys[i]].convertible = true;
    }
    check(count == 44, "every request, navigation and physical field tested");
}
void bounded_handoff() {
    Rig r{};
    for (unsigned i = 0; i < 3000; ++i) r.tick(100 + i * .001);
    NativeSarBridge::publish(r.api, r.now);
    check(get("F22_SAR_DIAG_PENDING") == NativeSarBridge::capacity, "fixed bridge queue fills exactly once");
    check(r.model.status().sar_dwells == NativeSarBridge::capacity && r.model.status().sar_pending == 0,
        "backpressure stops new SAR jobs without dropping model grants");
    check(r.model.status().search_dwells > 20 && r.model.status().surface_sequence > 20,
        "full SAR bridge cannot block air or ground discovery");
    NativeSarBridge::CompletedGrant completed{};
    check(NativeSarBridge::try_pop(r.now, completed), "old RF completion remains consumable under currently healthy source lease");
    check(r.now - completed.grant.end_time > 2 && NativeSarBridge::current(completed, r.now),
        "processing delay does not relabel old grant as fresh RF or expire it solely by RF age");
    check(completed.grant.start_navigation.position.n != completed.grant.start_pose.position.n,
        "physical and navigation estimates remain distinct");
    const auto token = completed.grant.token;
    for (unsigned i = 3000; i < 3100; ++i) r.tick(100 + i * .001);
    check(r.model.status().sar_dwells == NativeSarBridge::capacity + 1, "one drained slot permits exactly one reserved replacement job");
    NativeSarBridge::publish(r.api, r.now);
    check(get("F22_SAR_DIAG_CONSUMED") >= 1 && get("F22_SAR_DIAG_RF_COMPLETED") == 9,
        "RF completion and consumer handoff counters are separate");
    auto previous = token;
    for (unsigned i = 0; i < NativeSarBridge::capacity; ++i) {
        check(NativeSarBridge::try_pop(r.now, completed) && completed.grant.token > previous, "FIFO tokens never overwritten or replayed");
        previous = completed.grant.token;
    }
    check(!NativeSarBridge::try_pop(r.now, completed) && completed.grant.token == 0, "empty consumer clears stale output");
}
void retirement() {
    Rig r{};
    for (unsigned i = 0; i < 400; ++i) r.tick(100 + i * .001);
    NativeSarBridge::CompletedGrant borrowed{};
    check(NativeSarBridge::try_pop(r.now, borrowed), "retirement begins with a real completed grant");
    const auto air = r.model.status().search_dwells;
    ++r.grid; r.inputs();
    check(!NativeSarBridge::current(borrowed, r.now), "request identity change atomically retires borrowed result");
    NativeSarBridge::CompletedGrant next{};
    check(!NativeSarBridge::try_pop(r.now, next), "request identity change retires unread queue");
    r.tick(r.now + .001);
    check(r.model.status().search_dwells >= air, "SAR retirement does not reset air scheduler history");
    for (unsigned i = 0; i < 200; ++i) r.tick(r.now + .001);
    check(NativeSarBridge::try_pop(r.now, borrowed), "new source epoch produces new actual grant");
    r.controls.emit = false; r.inputs();
    check(!NativeSarBridge::current(borrowed, r.now), "SIL retires borrowed grant immediately at control read");
    r.controls.emit = true;
    for (unsigned i = 0; i < 200; ++i) r.tick(r.now + .001);
    check(NativeSarBridge::try_pop(r.now, borrowed), "restored emission requires fresh physical jobs");
    r.api.invalidate(); connect(r.api); r.inputs();
    check(!NativeSarBridge::current(borrowed, r.now), "parameter context change retires old grants");
    for (unsigned i = 0; i < 200; ++i) r.tick(r.now + .001);
    check(NativeSarBridge::try_pop(r.now, borrowed), "new context can collect again");
    NativeSarBridge::reset();
    check(!NativeSarBridge::current(borrowed, r.now), "native teardown retires copies without waiting for renderer");
}
void stopped_sources() {
    Rig r{};
    for (unsigned i = 0; i < 300; ++i) r.tick(100 + i * .001);
    NativeSarBridge::CompletedGrant old{};
    check(NativeSarBridge::try_pop(r.now, old), "staleness case uses real grant");
    check(!NativeSarBridge::current(old, r.now + .151), "stopped current NAV source invalidates processing permission");
    const double stamp = get("F22_NAV_ESTIMATE_POSITION_TIME");
    NativeSarBridge::read_controls(r.api, r.now + .151, r.controls, r.lease);
    check(!r.controls.sar_request.enabled && get("F22_NAV_ESTIMATE_POSITION_TIME") == stamp,
        "native read never renews stopped source timestamps");
}
void clock_and_velocity_provenance() {
    Rig r{}; r.inputs();
    const auto old = r.lease.epoch;
    source(99, 4);
    set("EFM_PHYSICAL_GENERATION", 4); set("EFM_PHYSICAL_STAMP", 1);
    set("F22_NAV_ESTIMATE_PHYSICAL_GENERATION", 4); set("F22_NAV_ESTIMATE_SOURCE_EPOCH", 8);
    set("F22_NAV_ESTIMATE_ESTIMATE_CLOCK", 1); set("F22_NAV_ESTIMATE_PHYSICAL_CLOCK", 1);
    NativeSarBridge::read_controls(r.api, 99, r.controls, r.lease);
    check(r.controls.sar_request.enabled && r.lease.epoch > old && r.lease.physical_generation == 4,
        "new physical/nav epochs recover after model-clock rollback without old request history");
    NativeSarBridge::reset(); source(100, 2);
    set("F22_NAV_ESTIMATE_ESTIMATE_CLOCK", 2); set("F22_NAV_ESTIMATE_PHYSICAL_CLOCK", 1.96);
    set("F22_NAV_ESTIMATE_VELOCITY_TIME", 99.96);
    NativeSarBridge::read_controls(r.api, 100, r.controls, r.lease);
    check(r.controls.sar_request.enabled && r.controls.sar_navigation.time == 100
        && r.controls.sar_navigation.velocity_time == 99.96, "distinct original velocity timestamp survives native admission");
    NativeSarBridge::validate_for_sample(100, r.lease, r.controls, r.model);
    NativeSarBridge::read_controls(r.api, 100, r.controls, r.lease);
    NativeSarBridge::validate_for_sample(100.011, r.lease, r.controls, r.model);
    check(r.controls.sar_request.enabled && !r.controls.sar_rf_sample_available,
        "RF callback holds independently aged velocity without inventing source loss");
}
void cadence_gap_preserves_history() {
    Rig r{};
    for (unsigned i = 0; i < 300; ++i) r.tick(100 + i * .001);
    NativeSarBridge::CompletedGrant completed{};
    check(NativeSarBridge::try_pop(r.now, completed), "cadence gap starts with a real prior RF completion");
    const auto epoch = completed.lease.epoch;
    r.now += .06;
    set("EFM_PHYSICAL_STAMP", r.now - 100); set("EFM_PHYSICAL_WORLD_STAMP", r.now);
    set("F22_SAR_REQUEST_SEQUENCE", r.sequence + 2); set("F22_SAR_REQUEST_TIME", r.now);
    r.sequence += 4;
    NativeSarBridge::read_controls(r.api, r.now, r.controls, r.lease);
    NativeSarBridge::validate_for_sample(r.now, r.lease, r.controls, r.model);
    check(r.controls.sar_request.enabled && !r.controls.sar_rf_sample_available && r.lease.epoch == epoch,
        "healthy source with old RF sample holds collection without source retirement");
    check(r.model.update(r.now, r.controls, pose(r.now), r.scene), "cadence hold preserves ordinary model update");
    NativeSarBridge::complete(r.now, r.lease, r.model);
    check(NativeSarBridge::current(completed, r.now), "cadence gap preserves already-consumed RF history");
    check(NativeSarBridge::try_pop(r.now, completed), "cadence gap preserves queued RF history");
    r.tick(r.now + .001);
    check(r.lease.epoch == epoch && r.controls.sar_rf_sample_available, "fresh original NAV sample resumes same bridge epoch");
    set("F22_NAV_ESTIMATE_VALID", 0);
    NativeSarBridge::read_controls(r.api, r.now, r.controls, r.lease);
    check(!NativeSarBridge::current(completed, r.now), "actual NAV source loss still retires completed history");
}
void concurrent_consumer() {
    Rig r{};
    std::atomic<double> observed_time{100};
    std::atomic<bool> done{};
    std::atomic<unsigned> consumed{}, replay{};
    std::thread consumer([&] {
        std::uint64_t previous = 0;
        for (unsigned attempt = 0; attempt < 1000000 && !done.load(std::memory_order_acquire); ++attempt) {
            NativeSarBridge::CompletedGrant next{};
            if (!NativeSarBridge::try_pop(observed_time.load(std::memory_order_acquire), next)) continue;
            if (next.grant.token <= previous) replay.fetch_add(1, std::memory_order_relaxed);
            previous = next.grant.token; consumed.fetch_add(1, std::memory_order_relaxed);
            // Qualification can change immediately after a pop; no downstream
            // commit is authorized without this separate identity recheck.
            (void)NativeSarBridge::current(next, observed_time.load(std::memory_order_acquire));
        }
    });
    for (unsigned i = 0; i < 5000; ++i) {
        if (i % 500 == 499) ++r.grid;
        r.tick(100 + i * .001);
        observed_time.store(r.now, std::memory_order_release);
    }
    done.store(true, std::memory_order_release); consumer.join();
    check(consumed.load() > 0 && replay.load() == 0, "concurrent nonblocking consumer sees no overwritten or replayed tokens");
    check(r.model.status().search_dwells > 10, "consumer contention never stalls ordinary air discovery");
}
}
int main() {
    default_off_and_torn(); missing_conversion(); bounded_handoff(); retirement(); stopped_sources();
    clock_and_velocity_provenance(); cadence_gap_preserves_history(); concurrent_consumer();
    std::printf("Native SAR bridge: %u checks, %u failures\n", checks, failures);
    return failures ? 1 : 0;
}
