// R101 architectural requirement: search tasking must coexist with measured
// track updates. Geometry and timing below are deterministic simulation fixtures.
#include "../../EFM/source/AesaRadar.h"
#include <cmath>
#include <cstdlib>
#include <iostream>
#include <memory>
#include <string_view>

namespace {
using namespace AesaRadar;
void require(bool condition, const char* message) {
    if (!condition) { std::cerr << "FAIL " << message << '\n'; std::exit(1); }
}
struct Scene final : Environment {
    std::array<Truth, 2> targets{};
    std::size_t count = 1;
    unsigned queries = 0;
    bool interference(double now, const Pose&, const Beam&, Interference& out,
                      QueryStats&) noexcept override {
        out = {true, 0, now, 0};
        return true;
    }
    bool query(const Pose&, const Beam&, std::span<Truth> out, std::size_t& size,
               QueryStats&) noexcept override {
        ++queries;
        size = count;
        for (std::size_t i = 0; i < size; ++i) out[i] = targets[i];
        return true;
    }
    bool visible(const Pose&, const Truth&, QueryStats&) noexcept override { return true; }
    void place(std::size_t index, double azimuth) {
        targets[index] = {static_cast<std::uint32_t>(index + 100),
            {10000 * std::cos(azimuth), 0, 10000 * std::sin(azimuth)}, {}, 10};
    }
};
struct Fixture {
    Model radar{};
    Scene scene{};
    Controls controls{};
    Pose pose{};
    unsigned tick = 0;
    Fixture() {
        controls.enabled = true;
        controls.range_m = 40000;
        controls.half_azimuth = controls.half_elevation = .001 * degree;
        scene.place(0, 0);
    }
    void advance(unsigned count) {
        for (unsigned i = 0; i < count; ++i) {
            require(radar.update(tick * .001, controls, pose, scene), "healthy array unavailable");
            ++tick;
        }
    }
    const Measurement* track(std::uint32_t id) const {
        for (const auto& item : radar.measurements())
            if (item.valid && item.id == id) return &item;
        return nullptr;
    }
    std::uint32_t id_at(double azimuth) const {
        for (const auto& item : radar.measurements())
            if (item.valid && item.hits >= 3 &&
                std::abs(std::atan2(item.position.e, item.position.n) - azimuth) < degree)
                return item.id;
        require(false, "fixture failed to acquire measured track");
        return 0;
    }
};
void moving_search() {
    auto f = std::make_unique<Fixture>();
    f->advance(1000);
    const auto id = f->id_at(0);
    f->controls.priority_ids[0] = f->controls.fire_control_id = id;
    const auto before = f->radar.status().track_dwells;
    for (unsigned i = 0; i < 1500; ++i) {
        // Keep the search beam off the target and change its volume each tick.
        // A fresh target report can only come from a completed track task.
        const bool alternate = i % 2 != 0;
        f->controls.azimuth = (alternate ? 20 : 30) * degree;
        f->controls.elevation = (alternate ? 3 : 4) * degree;
        f->controls.range_m = alternate ? 30000 : 40000;
        f->controls.surface = alternate;
        f->advance(1);
    }
    const auto* track = f->track(id);
    require(track && track->time > 2.2, "search changes starved fresh track measurements");
    require(f->radar.status().track_dwells > before + 10,
            "search changes repeatedly canceled measured-track RF work");
    require(f->radar.status().fire_control_last_look > 2.2,
            "search changes starved achieved fire-control service");
    std::cout << "PASS moving search/range/A-G selection preserves independent track updates\n";
}
void unreachable_priority(bool explicit_second) {
    auto f = std::make_unique<Fixture>();
    f->scene.count = 2;
    f->scene.place(0, -40 * degree);
    f->scene.place(1, 40 * degree);
    f->controls.azimuth = -40 * degree;
    f->advance(500);
    const auto left = f->id_at(-40 * degree);
    f->controls.azimuth = 40 * degree;
    f->advance(500);
    const auto right = f->id_at(40 * degree);
    f->controls.priority_ids[0] = f->controls.fire_control_id = left;
    if (explicit_second) f->controls.priority_ids[1] = right;
    const double heading = 50 * degree;
    f->pose.forward = {std::cos(heading), 0, std::sin(heading)};
    f->pose.right = {-std::sin(heading), 0, std::cos(heading)};
    f->controls.azimuth = -50 * degree; // Search world boresight, away from both.
    f->advance(1200);
    const auto* track = f->track(right);
    require(track && track->time > 1.7,
            "unreachable priority target starved another reachable track");
    require(f->radar.status().fire_control_last_look < 1.0,
            "unreachable target acquired fictitious fire-control service");
    std::cout << "PASS unreachable priority cannot block "
              << (explicit_second ? "another priority" : "routine maintenance") << '\n';
}
void cancellation() {
    for (unsigned scenario = 0; scenario < 3; ++scenario) {
        auto f = std::make_unique<Fixture>();
        f->advance(500);
        f->controls.priority_ids[0] = f->controls.fire_control_id = f->id_at(0);
        for (unsigned i = 0; i < 200 && !f->radar.status().beam.priority; ++i) f->advance(1);
        require(f->radar.status().beam.priority, "no in-flight priority dwell to cancel");
        if (scenario == 0) f->controls.emit = false;
        if (scenario == 1) f->controls.enabled = false;
        if (scenario == 2) ++f->controls.generation;
        const auto queries = f->scene.queries;
        const bool ready = f->radar.update(f->tick * .001, f->controls, f->pose, f->scene);
        require(ready == (scenario == 2), "withdrawal returned wrong readiness");
        require(f->scene.queries == queries && f->radar.status().pending == 0,
                "withdrawal completed or retained old RF work");
        for (const auto& item : f->radar.measurements())
            require(!item.valid, "withdrawal preserved old measured authority");
    }
    std::cout << "PASS SIL/power/generation still cancel independent tasks\n";
}
void search_boundary() {
    auto f = std::make_unique<Fixture>();
    f->scene.count = 0;
    f->advance(1);
    const auto original = f->radar.status().beam;
    f->controls.azimuth = 20 * degree;
    f->controls.range_m = 20000;
    f->advance(5);
    const auto active = f->radar.status().beam;
    require(active.started == original.started && active.completes == original.completes &&
            active.range_m == original.range_m && active.direction.e == original.direction.e,
            "search command changed an in-flight measurement");
    require(f->scene.queries == 0, "search command fabricated completed RF work");
    f->advance(15); // Includes the original 20 ms completion, then dispatches the latest request.
    const auto next = f->radar.status().beam;
    require(f->scene.queries == 1 && f->radar.status().search_dwells == 1,
            "search measurement did not complete exactly once");
    require(next.started == original.completes && next.range_m == 20000 &&
            std::abs(next.azimuth - 20 * degree) < 1e-10,
            "latest search command was not applied at the dwell boundary");
    std::cout << "PASS immutable active dwell and latest-request boundary retargeting\n";
}
}
int main(int argc, char** argv) {
    const std::string_view mode = argc > 1 ? argv[1] : "";
    if (mode == "search") moving_search();
    else if (mode == "priority") unreachable_priority(true);
    else if (mode == "maintenance") unreachable_priority(false);
    else if (mode == "cancel") cancellation();
    else if (mode == "boundary") search_boundary();
    else return 2;
}
