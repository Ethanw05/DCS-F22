// GPL-3.0-or-later. Actual AESA owner, deterministic modeled time; no DCS claim.
#include "../../EFM/source/AesaRadar.h"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <limits>

namespace {
using namespace AesaRadar;
unsigned checks{}, failures{};
void check(bool value, const char* why) {
    ++checks;
    if (!value) { ++failures; std::printf("FAIL %s\n", why); }
}
struct Scene final : Environment {
    unsigned air_queries{}, interference_queries{};
    bool target{};
    double last_air_time = -1, maximum_air_gap{};
    bool interference(double now, const Pose&, const Beam& beam, Interference& value, QueryStats&) noexcept override {
        check(beam.service == TaskClass::air, "only air RF reaches receiver environment");
        ++interference_queries; value = {true, 0, now, 0};
        if (!beam.priority) {
            if (last_air_time >= 0) maximum_air_gap = std::max(maximum_air_gap, now - last_air_time);
            last_air_time = now;
        }
        return true;
    }
    bool query(const Pose&, const Beam&, std::span<Truth> out, std::size_t& count, QueryStats&) noexcept override {
        ++air_queries; count = target ? 1 : 0;
        if (target) out[0] = {123, {10000, 9000, 0}, {}, 100};
        return true;
    }
    bool visible(const Pose&, const Truth&, QueryStats&) noexcept override { return true; }
};
Pose pose_at(double time) {
    Pose pose{}; pose.position = {200 * time, 9000, 0}; pose.velocity = {200, 0, 0};
    return pose;
}
Controls controls(bool sar = true) {
    Controls c{}; c.enabled = true; c.surface = true;
    c.half_azimuth = .001 * degree; c.half_elevation = .001 * degree;
    c.sar_request = {sar, 1, 2, 3, 4, 5, 6, {30000, 0, 10000}, 100, .01};
    return c;
}
void navigation(Controls& c, double time, double lag = 0) {
    const auto pose = pose_at(time - lag);
    c.sar_navigation = {true, c.sar_request.navigation_generation, time - lag,
        pose.position + Vector{.2, .1, -.3}, pose.velocity};
}
struct Rig {
    Model model{};
    Controls c = controls();
    Scene scene{};
    double now{};
    void tick(double time) {
        now = time; navigation(c, now);
        check(model.update(now, c, pose_at(now), scene), "valid modeled update");
    }
    bool seek_sar(double after = 0) {
        for (unsigned i = 0; i < 1000; ++i) {
            tick(after + i * .001);
            if (model.status().dwelling && model.status().beam.service == TaskClass::coherent_sar) return true;
        }
        return false;
    }
};
void default_off_parity() {
    Model a{}, b{}; Scene ea{}, eb{};
    auto ca = controls(false), cb = ca;
    cb.sar_request.target.n = std::numeric_limits<double>::quiet_NaN();
    cb.sar_request.dwell_s = -100;
    ea.target = true; eb.target = true;
    for (unsigned i = 0; i < 2000; ++i) {
        const double now = i * .001;
        check(a.update(now, ca, pose_at(now), ea) == b.update(now, cb, pose_at(now), eb), "disabled SAR preserves update result");
        const auto& x = a.status(); const auto& y = b.status();
        check(x.dwells == y.dwells && x.search_dwells == y.search_dwells && x.track_dwells == y.track_dwells
            && x.surface_sequence == y.surface_sequence && x.detections == y.detections
            && x.pending == y.pending && x.tracks == y.tracks, "disabled request preserves all service/report counts");
        check(x.beam.started == y.beam.started && x.beam.completes == y.beam.completes
            && x.beam.direction == y.beam.direction && x.beam.task_source == y.beam.task_source,
            "disabled request preserves physical job sequence");
        check(x.sar_dwells == 0 && x.sar_pending == 0, "MAP cannot create SAR grants");
    }
    check(ea.air_queries == eb.air_queries && ea.air_queries > 10, "default off keeps actual air receiver work");
}
void verify_grant(const Rig& r, const SarGrant& grant) {
    check(grant.model_generation == r.c.generation && grant.request == r.c.sar_request
        && grant.epoch == r.model.status().sar_epoch, "frozen grant identity");
    check(grant.start_time < grant.end_time && grant.end_time - grant.start_time <= .05
        && grant.end_time == r.now && grant.observed_time == r.now, "actual occupied RF interval");
    check(grant.start_pose.position == pose_at(grant.start_time).position
        && grant.end_pose.position == pose_at(grant.end_time).position, "physical endpoint observations");
    check(grant.start_navigation.time <= grant.pulse_start_time
        && grant.pulse_end_time <= grant.end_navigation.time
        && grant.pulse_start_time >= grant.start_time && grant.pulse_end_time <= grant.end_time,
        "modeled pulse interpolation bounded by both sample spans");
    check(grant.beam.service == TaskClass::coherent_sar && !grant.beam.surface
        && grant.beam.completes == grant.end_time, "SAR cannot masquerade as surface credit");
}
void normal_grants() {
    Rig r{}; SarGrant grant{}; std::uint64_t token = 0; unsigned received = 0;
    for (unsigned i = 0; i < 2000; ++i) {
        r.tick(i * .001);
        const auto before = r.model.status().surface_sequence;
        for (unsigned j = 0; j < maximum_sar_grants && r.model.pop_sar_grant(grant); ++j) {
            ++received;
            check(grant.token > token, "strict unique grant tokens"); token = grant.token;
            verify_grant(r, grant);
        }
        check(before == r.model.status().surface_sequence, "drain is not RF service");
    }
    const auto& status = r.model.status();
    check(received > 20 && received == status.sar_dwells, "every completed SAR look delivered once");
    check(status.dwells == status.search_dwells + status.track_dwells + status.surface_sequence + status.sar_dwells,
        "mutually exclusive physical RF accounting");
    check(status.surface_sequence > 20 && status.search_dwells > 20 && r.scene.maximum_air_gap < .055,
        "ordinary surface and bounded air discovery coexist with SAR");
    check(!r.model.pop_sar_grant(grant) && grant.token == 0, "empty drain clears stale output");
}
void capacity_and_replay() {
    Rig r{};
    for (unsigned i = 0; i < 1200; ++i) r.tick(i * .001);
    check(r.model.status().sar_pending == maximum_sar_grants && r.model.status().sar_dwells == maximum_sar_grants,
        "queue full prevents new SAR RF job instead of overwriting");
    const auto air = r.scene.air_queries;
    for (unsigned i = 1200; i < 1400; ++i) r.tick(i * .001);
    check(r.scene.air_queries > air, "backpressure does not stall other array jobs");
    SarGrant grant{}; std::uint64_t token = 0;
    for (unsigned i = 0; i < maximum_sar_grants; ++i) {
        check(r.model.pop_sar_grant(grant) && grant.token > token, "FIFO retains oldest unread unique grants");
        token = grant.token;
    }
    const auto dwells = r.model.status().dwells;
    for (unsigned i = 0; i < 20; ++i) r.tick(r.now);
    check(r.model.status().dwells == dwells && !r.model.pop_sar_grant(grant), "duplicate clock cannot earn or replay grants");
    for (unsigned i = 1400; i < 1500; ++i) r.tick(i * .001);
    check(r.model.pop_sar_grant(grant) && grant.token > token, "consumer drain permits new RF work");
}
void start_backpressure() {
    Rig r{}; check(r.seek_sar(), "backpressure starts with an actual in-flight SAR dwell");
    r.c.sar_start_allowed = false;
    r.tick(r.now + .012);
    const auto completed = r.model.status().sar_dwells;
    check(completed == 1 && r.model.status().sar_pending == 1, "start inhibition preserves in-flight completion");
    const auto search = r.model.status().search_dwells;
    for (unsigned i = 0; i < 200; ++i) r.tick(r.now + .001);
    check(r.model.status().sar_dwells == completed && r.model.status().sar_pending == 1
        && r.model.status().search_dwells > search, "inhibited starts preserve unread grants and other RF work");
    SarGrant grant{};
    check(r.model.pop_sar_grant(grant), "consumer can drain preserved completion under backpressure");
    r.c.sar_start_allowed = true;
    check(r.seek_sar(r.now + .001), "cleared backpressure resumes SAR without source retirement");
}
void cadence_hold() {
    Rig r{}; check(r.seek_sar(), "cadence hold starts an actual RF dwell");
    r.tick(r.now + .012);
    const auto epoch = r.model.status().sar_epoch;
    const auto completed = r.model.status().sar_dwells;
    check(r.model.status().sar_pending == 1, "cadence hold has an unread completion");
    r.c.sar_rf_sample_available = false;
    for (unsigned i = 0; i < 60; ++i) r.tick(r.now + .001);
    check(r.model.status().sar_pending == 1 && r.model.status().sar_epoch == epoch
        && r.model.status().sar_dwells == completed, "RF cadence hold preserves model FIFO and epoch without earning new credit");
    r.c.sar_rf_sample_available = true;
    check(r.seek_sar(r.now + .001), "fresh sample resumes same collection");
    check(r.model.status().sar_epoch == epoch, "fresh sample after hold does not change source epoch");
    ++r.c.sar_request.navigation_generation;
    r.tick(r.now + .001);
    check(r.model.status().sar_pending == 0 && r.model.status().sar_epoch > epoch,
        "real navigation source change retires held old completions");
}
void identity_retirement() {
    Rig r{}; check(r.seek_sar(), "SAR starts for retirement test");
    const auto epoch = r.model.status().sar_epoch;
    const auto air = r.model.status().search_dwells;
    ++r.c.sar_request.waveform;
    r.tick(r.now); // Source change must retire even without a new clock tick.
    check(!r.model.status().dwelling && r.model.status().sar_epoch > epoch
        && r.model.status().search_dwells == air, "waveform change retires SAR only at duplicate timestamp");
    check(r.seek_sar(r.now + .001), "new waveform reschedules");
    r.tick(r.now + .012);
    check(r.model.status().sar_pending == 1, "completed grant waiting for consumer");
    ++r.c.sar_request.grid; r.tick(r.now);
    check(r.model.status().sar_pending == 0, "grid change retires unread grants");
    check(r.seek_sar(r.now + .001), "changed grid reschedules");
    r.c.sar_request.enabled = false; r.tick(r.now + .001);
    check(r.model.status().sar_pending == 0 && r.model.status().sar_reason == SarReason::disabled,
        "disabled selection withdraws active and unread SAR");
}
void interruptions() {
    Rig r{}; check(r.seek_sar(), "SAR starts for power test");
    r.c.emit = false;
    check(!r.model.update(r.now + .001, r.c, pose_at(r.now + .001), r.scene), "SIL withdraws physical emission");
    check(r.model.status().sar_pending == 0 && !r.model.status().dwelling, "SIL retires SAR queue and dwell");
    r.c.emit = true; check(r.seek_sar(r.now + .002), "SIL recovery needs new job");
    const auto epoch = r.model.status().sar_epoch;
    ++r.c.generation; r.tick(r.now + .001);
    check(r.model.status().sar_epoch > epoch && r.model.status().sar_pending == 0, "model generation retires SAR");
    check(r.seek_sar(r.now + .002), "model generation reschedules");
    r.tick(0);
    check(r.model.status().sar_pending == 0 && r.model.status().beam.started == 0, "clock rollback retires active old-time job");
    r.c.enabled = false;
    check(!r.model.update(.001, r.c, pose_at(.001), r.scene), "power down retires physical scheduler");
}
void invalid_inputs() {
    Rig r{}; check(r.seek_sar(), "SAR starts for invalid input test");
    r.c.sar_navigation.time = r.now + .001;
    check(r.model.update(r.now, r.c, pose_at(r.now), r.scene), "invalid SAR nav preserves air owner");
    check(r.model.status().sar_reason == SarReason::navigation && !r.model.status().dwelling, "future navigation fails closed");
    check(r.seek_sar(r.now + .001), "navigation recovery starts new collection interval");
    r.c.sar_navigation.valid = false;
    check(r.model.update(r.now, r.c, pose_at(r.now), r.scene), "missing nav preserves other work");
    check(r.model.status().sar_reason == SarReason::navigation, "missing nav withdraws SAR");
    r.c.sar_request.target.n = std::numeric_limits<double>::quiet_NaN(); r.tick(r.now + .001);
    check(r.model.status().sar_reason == SarReason::invalid_request, "nonfinite target fails closed");
    r.c.sar_request.target = {-30000, 0, 0}; r.tick(r.now + .001);
    check(r.model.status().sar_reason == SarReason::geometry, "off-array spot fails closed");
    r.c.sar_request.target = {30000, 0, 10000}; r.c.sar_request.footprint_radius_m = 5000; r.tick(r.now + .001);
    check(r.model.status().sar_reason == SarReason::geometry, "footprint outside beam fails closed");
}
void endpoint_timing() {
    Rig late{}; check(late.seek_sar(), "SAR starts for late endpoint test");
    late.tick(late.now + .06);
    check(late.model.status().sar_dwells == 0 && late.model.status().sar_rejected == 1, "late callback cannot fabricate planned-end pose");
    Rig actual{}; check(actual.seek_sar(), "SAR starts for observed endpoint test");
    const auto planned = actual.model.status().beam.completes;
    actual.tick(actual.now + .015);
    SarGrant grant{};
    check(actual.model.pop_sar_grant(grant) && grant.end_time == actual.now && grant.planned_end_time == planned
        && grant.end_time > planned, "bounded overrun publishes actual occupied end separately from plan");
    Rig jump{}; check(jump.seek_sar(), "SAR starts for position jump test");
    const double end = jump.now + .012; navigation(jump.c, end);
    auto pose = pose_at(end); pose.position.n += 10;
    check(jump.model.update(end, jump.c, pose, jump.scene), "source jump preserves air scheduler");
    check(jump.model.status().sar_rejected == 1 && jump.model.status().sar_pending == 0, "discontinuous physical endpoints fail closed");
    Rig lag{}; check(lag.seek_sar(), "SAR starts for navigation lag test");
    const double lag_end = lag.now + .015; navigation(lag.c, lag_end, .005);
    check(lag.model.update(lag_end, lag.c, pose_at(lag_end), lag.scene), "bounded navigation lag accepted");
    check(lag.model.pop_sar_grant(grant) && grant.pulse_end_time == lag_end - .005
        && grant.end_time == lag_end, "navigation time is not restamped to RF end");
}
void input_boundaries() {
    Rig r{}; check(r.seek_sar(), "SAR starts for stalled navigation test");
    const double end = r.now + .012;
    check(r.model.update(end, r.c, pose_at(end), r.scene), "stalled nav preserves other scheduler work");
    check(r.model.status().sar_pending == 0 && r.model.status().sar_rejected == 1,
        "unchanged original nav timestamp cannot define pulse interpolation");
    const auto rejected = r.model.status().sar_rejected;
    check(r.seek_sar(end + .001), "navigation resumes after stalled sample");
    r.c.resource = .1; r.tick(r.now + .001);
    check(r.model.status().sar_rejected == rejected + 1,
        "resource reduction retires SAR lease that would exceed finite occupancy budget");
    Rig slow{}; slow.c.resource = .1;
    for (unsigned i = 0; i < 1000; ++i) slow.tick(i * .001);
    check(slow.model.status().sar_dwells == 0 && slow.model.status().search_dwells > 0,
        "insufficient resource rejects SAR while air discovery remains available");
    Rig wide{}; wide.c.sar_request.dwell_s = .03;
    for (unsigned i = 0; i < 200; ++i) wide.tick(i * .001);
    check(wide.model.status().sar_dwells == 0 && wide.model.status().search_dwells > 0,
        "SAR cannot exceed the existing priority scheduler's search lookahead budget");
}
void missing_sources_and_geometry() {
    Rig r{}; check(r.seek_sar(), "SAR starts for stale source test");
    r.c.sar_navigation.time = r.now - .051;
    check(r.model.update(r.now, r.c, pose_at(r.now), r.scene), "stale nav only withdraws SAR");
    check(r.model.status().sar_reason == SarReason::navigation, "original navigation age enforced");
    navigation(r.c, r.now); ++r.c.sar_navigation.generation;
    check(r.model.update(r.now, r.c, pose_at(r.now), r.scene), "nav generation mismatch preserves other work");
    check(r.model.status().sar_reason == SarReason::navigation, "wrong navigation generation fails closed");
    navigation(r.c, r.now); r.c.sar_navigation.position.e = std::numeric_limits<double>::infinity();
    check(r.model.update(r.now, r.c, pose_at(r.now), r.scene), "nonfinite nav preserves other work");
    check(r.model.status().sar_reason == SarReason::navigation, "nonfinite navigation rejected");
    r.c.sar_request.collection = 0; r.tick(r.now + .001);
    check(r.model.status().sar_reason == SarReason::invalid_request, "missing collection identity rejected");
    r.c.sar_request.collection = 1; r.c.sar_request.target = pose_at(r.now).position; r.tick(r.now + .001);
    check(r.model.status().sar_reason == SarReason::geometry, "spot overlapping antenna rejected");
    r.c.sar_request.target = {1000000, 0, 0}; r.tick(r.now + .001);
    check(r.model.status().sar_reason == SarReason::geometry, "out-of-range SAR rejected");
    r.c.sar_request.target = {30000, 0, 10000}; check(r.seek_sar(r.now + .001), "geometry recovery starts new dwell");
    const double end = r.now + .012; navigation(r.c, end);
    auto away = pose_at(end); away.forward = {-1, 0, 0}; away.right = {0, 0, -1};
    check(r.model.update(end, r.c, away, r.scene), "off-array endpoint preserves scheduler");
    check(r.model.status().sar_pending == 0 && r.model.status().sar_reason == SarReason::geometry,
        "spot must remain physically reachable at actual end");
}
void request_identity_fields() {
    Rig r{}; SarGrant grant{}; std::uint64_t last_token = 0;
    for (unsigned change = 0; change < 8; ++change) {
        check(r.seek_sar(r.now + .001), "identity scenario starts SAR");
        r.tick(r.now + .012);
        check(r.model.pop_sar_grant(grant) && grant.token > last_token, "tokens monotonic across SAR identities");
        last_token = grant.token;
        const auto epoch = r.model.status().sar_epoch;
        switch (change) {
        case 0: ++r.c.sar_request.collection; break;
        case 1: ++r.c.sar_request.request; break;
        case 2: ++r.c.sar_request.grid; break;
        case 3: ++r.c.sar_request.waveform; break;
        case 4: ++r.c.sar_request.navigation_generation; break;
        case 5: ++r.c.sar_request.environment_generation; break;
        case 6: r.c.sar_request.target.e += 1; break;
        default: r.c.sar_request.footprint_radius_m += 1; break;
        }
        r.tick(r.now);
        check(r.model.status().sar_epoch > epoch && r.model.status().sar_pending == 0,
            "every collection-affecting identity or geometry field retires prior SAR epoch");
    }
    r.model.reset(42); r.c.generation = 42;
    check(r.seek_sar(r.now + .001), "model reset starts fresh RF interval");
    r.tick(r.now + .012);
    check(r.model.pop_sar_grant(grant) && grant.token > last_token && grant.model_generation == 42,
        "model reset does not reuse old grant token");
}
void ground_obligations() {
    Rig r{}; auto& ground = r.c.surface_request;
    ground.valid = true; ground.point = true; ground.routine = true;
    ground.direction = {std::cos(20 * degree), -std::sin(20 * degree), 0};
    ground.range_m = 50000; ground.center_elevation = -20 * degree;
    ground.half_elevation = 10 * degree; ground.routine_token = 77;
    double last = -1, maximum_gap = 0; unsigned points = 0;
    SarGrant grant{};
    for (unsigned i = 0; i < 3000; ++i) {
        r.tick(i * .001);
        const auto& s = r.model.status();
        if (s.surface_service && s.surface_beam.task_source == 77) {
            if (last >= 0) maximum_gap = std::max(maximum_gap, r.now - last);
            last = r.now; ++points;
        }
        for (unsigned j = 0; j < maximum_sar_grants && r.model.pop_sar_grant(grant); ++j) {}
    }
    check(points > 20 && maximum_gap <= .122, "due pointed ground service survives SAR allocation");
    check(r.model.status().sar_dwells > 10 && r.model.status().surface_discovery_sequence > 10
        && r.model.status().search_dwells > 10, "point work, ground discovery, SAR and air all progress");
}
void air_obligations() {
    Rig r{}; r.scene.target = true;
    SarGrant grant{}; std::uint32_t acquired = 0;
    for (unsigned i = 0; i < 4000; ++i) {
        r.tick(i * .001);
        for (const auto& track : r.model.measurements()) if (track.valid) { acquired = track.id; break; }
        if (acquired) { r.c.priority_ids[0] = acquired; r.c.fire_control_id = acquired; }
        for (unsigned j = 0; j < maximum_sar_grants && r.model.pop_sar_grant(grant); ++j) {}
    }
    check(acquired != 0 && r.model.status().track_dwells > 50, "actual measured air target receives priority service");
    check(r.model.status().fire_control_last_look > 3.9 && r.model.status().deadline_misses == 0,
        "fire control deadlines remain satisfied during SAR");
    check(r.scene.maximum_air_gap <= .115 && r.model.status().sar_dwells > 20,
        "bounded air discovery and SAR continue alongside fire control");
    const auto tracks = r.model.status().tracks;
    ++r.c.sar_request.request; r.tick(r.now + .001);
    check(r.model.status().tracks == tracks && r.model.status().fire_control_last_look > 3.9,
        "SAR request generation cannot reset air tracks or fire-control history");
}
void air_support_and_maintenance(bool support) {
    Rig r{}; r.c.surface = false; r.scene.target = true;
    SarGrant grant{}; double last_track = -1, maximum_gap = 0;
    std::uint32_t completed = 0;
    bool pending_retired = false;
    for (unsigned i = 0; i < 3000; ++i) {
        r.tick(i * .001);
        for (const auto& track : r.model.measurements()) {
            if (!track.valid) continue;
            if (support) r.c.priority_ids[2] = track.id;
            else r.c.azimuth = 20 * degree; // Search no longer refreshes this file.
            break;
        }
        const auto& s = r.model.status();
        if (s.track_dwells != completed) {
            if (last_track >= 0) maximum_gap = std::max(maximum_gap, r.now - last_track);
            last_track = r.now; completed = s.track_dwells;
        }
        if (!pending_retired && s.pending) {
            const auto pending = s.pending; ++r.c.sar_request.grid;
            r.tick(r.now);
            check(r.model.status().pending == pending, "SAR identity change preserves delayed air reports");
            pending_retired = true;
        }
        for (unsigned j = 0; j < maximum_sar_grants && r.model.pop_sar_grant(grant); ++j) {}
    }
    check(pending_retired && completed > 5 && r.model.status().deadline_misses == 0,
        "air support or unselected maintenance keeps deadline authority");
    check(maximum_gap <= (support ? .051 : .501) && r.model.status().sar_dwells > 20,
        "support/maintenance revisits remain bounded alongside air-only SAR allocation");
}
}
int main() {
    default_off_parity(); normal_grants(); capacity_and_replay(); start_backpressure(); cadence_hold(); identity_retirement();
    interruptions(); invalid_inputs(); endpoint_timing(); input_boundaries(); missing_sources_and_geometry();
    request_identity_fields(); ground_obligations(); air_obligations();
    air_support_and_maintenance(false); air_support_and_maintenance(true);
    std::printf("SAR scheduler: %u checks, %u failures\n", checks, failures);
    return failures ? 1 : 0;
}
