// Search extent and sensitivity are independent. Scene is an explicit test port.
#include "../../EFM/source/AesaRadar.h"
#include <cstdlib>
#include <iostream>
#include <limits>
#include <memory>

namespace {
using namespace AesaRadar;
void require(bool condition, const char* message) {
    if (!condition) { std::cerr << "FAIL " << message << '\n'; std::exit(1); }
}
struct Scene final : Environment {
    double range = 250 * 1852.0, rcs = 100000;
    unsigned queries{};
    bool interference(double now, const Pose&, const Beam&, Interference& out, QueryStats&) noexcept override {
        out = {true, 0, now, 0}; return true;
    }
    bool query(const Pose& pose, const Beam&, std::span<Truth> out, std::size_t& count, QueryStats&) noexcept override {
        ++queries; count = 1;
        out[0] = {42, pose.position + Vector{range, 0, 0}, {}, rcs};
        return true;
    }
    bool visible(const Pose&, const Truth&, QueryStats&) noexcept override { return true; }
};
Controls command(double range) {
    Controls value; value.enabled = true; value.range_m = range;
    value.half_azimuth = value.half_elevation = .001 * degree;
    return value;
}
Policy transport_policy() {
    // Deliberately high test sensitivity isolates hard range gates from the
    // unchanged production 80km reference sensitivity. Not aircraft calibration.
    Policy value; value.reference_range_m = 300000;
    return value;
}
void advance(Model& model, Scene& scene, Controls& controls, unsigned begin, unsigned end) {
    const Pose pose{};
    for (unsigned tick = begin; tick < end; ++tick)
        require(model.update(tick * .005, controls, pose, scene), "valid range disabled array");
}
const Measurement* first(const Model& model) {
    for (const auto& track : model.measurements()) if (track.valid) return &track;
    return nullptr;
}
void extent_and_maintenance() {
    for (const double scale_nm : {210.0, 260.0}) {
        auto model = std::make_unique<Model>(transport_policy()); Scene scene;
        scene.range = (scale_nm - 10) * 1852;
        auto controls = command(scale_nm * 1852);
        advance(*model, scene, controls, 0, 200);
        const auto* track = first(*model);
        require(track && track->hits >= 2, "long-range measured track missing");
        const auto id = track ? track->id : 0;
        controls.selected_id = id; controls.priority_ids[0] = id;
        controls.fire_control_id = id;
        controls.range_m = 80 * 1852; // Selecting a smaller search scale does not erase STT.
        advance(*model, scene, controls, 200, 400);
        track = first(*model);
        require(track && track->id == id && track->time > 1.5,
                "maintenance still clipped a measured target at old 160nm cap");
        require(model->status().track_dwells > 0, "no actual priority sensing occurred");
    }
}
void range_and_signal_boundaries() {
    for (const double rcs : {0.000001, 100000.0}) {
        auto model = std::make_unique<Model>(transport_policy()); Scene scene; scene.rcs = rcs;
        auto controls = command(160 * 1852.0);
        advance(*model, scene, controls, 0, 200);
        require(!first(*model), "target beyond selected search volume was detected");
        controls.range_m = maximum_air_range_m;
        advance(*model, scene, controls, 200, 400);
        require((first(*model) != nullptr) == (rcs > 1),
                "long-range scale was confused with guaranteed detection");
    }
    for (const double range : {maximum_air_range_m + 1, -1.0,
                               std::numeric_limits<double>::infinity(),
                               std::numeric_limits<double>::quiet_NaN()}) {
        auto model = std::make_unique<Model>(); Scene scene; auto controls = command(range);
        require(!model->update(0, controls, {}, scene) && scene.queries == 0,
                "invalid range authorized environment query");
    }
}
void cue_and_silence() {
    auto model = std::make_unique<Model>(transport_policy()); Scene scene;
    auto controls = command(80 * 1852.0);
    controls.cue_valid = true; controls.cue_request = 9;
    controls.cue_half_azimuth = controls.cue_half_elevation = .001 * degree;
    controls.cue_range_m = maximum_air_range_m;
    advance(*model, scene, controls, 0, 400);
    require(first(*model) && model->status().cue_dwells > 0,
            "qualified long-range cue never received actual RF search");
    const auto queries = scene.queries;
    controls.emit = false;
    require(!model->update(2, controls, {}, scene), "SIL remained ready");
    require(!first(*model) && scene.queries == queries, "SIL retained measurement or sensed");
}
}
int main() {
    extent_and_maintenance(); range_and_signal_boundaries(); cue_and_silence();
    std::cout << "PASS 210/260nm search, maintained STT, signal/range boundaries, cue and SIL\n";
}
