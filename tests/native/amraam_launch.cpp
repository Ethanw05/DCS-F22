// Exercise the production payload callback with a recorded native launch port.
#include "weapon_parameter_port.h"
#include "../../EFM/source/NativeSidewinder.cpp"
#include <iostream>

namespace NativeAesaRadar {
unsigned track_for_host(unsigned id) noexcept { return id == 42 ? 101 : 0; }
void reset() noexcept {}
void update(EDPARAM&) noexcept {}
}
namespace {
double now = 20;
unsigned calls = 0, received_target = 999;
const float* received_point = nullptr;
std::array<float, 3> received_coordinates{};
NativeSidewinder::WeaponType store{4, 4, 7, 0, 106};
double __cdecl clock() { return now; }
const NativeSidewinder::WeaponType* __fastcall type(void*, unsigned) { return &store; }
unsigned __fastcall launch(void*, unsigned, unsigned, unsigned target, const float* point, bool) {
    ++calls;
    received_target = target;
    received_point = point;
    // DCS 2.9.31 copies three floats unconditionally, even with target ID zero.
    // Reject the invalid pointer here so the regression reports a failed check.
    if (!point) return 0;
    received_coordinates = {point[0], point[1], point[2]};
    return 1000 + calls;
}
bool check(bool condition, const char* message) {
    if (!condition) std::cerr << message << '\n';
    return condition;
}
void* __cdecl payload() {
    static void** table = NativeSidewinder::payload_table.data() + 1;
    return &table;
}
void* incomplete_launch_frame(const char* name) {
    if (std::strcmp(name, "F22_SHOT_01_ID") == 0) return nullptr;
    return WeaponParameterPort::handle(name);
}
}
int main() {
    using namespace NativeSidewinder;
    std::array<void*, 51> table{};
    table[20] = reinterpret_cast<void*>(&type);
    table[50] = reinterpret_cast<void*>(&launch);
    payload_original = table.data();
    api.clock = &clock;
    launch_master_mode = 2;
    float point[3]{1, 2, 3};
    unsigned failures = 0;
    amraam_selection = AmraamLaunch::selection(1, 2, now, now, store.level4, 3, 1);
    const auto first = record_payload_launch(nullptr, 3, 0, 42, point, true);
    failures += !check(first && calls == 1 && received_target == 0 && received_point
        && received_coordinates == std::array<float, 3>{},
        "VISUAL must supply a readable neutral point without the previous radar target");
    failures += !check(launched[0].visual && launched[0].target == 0 && !launched[0].estimate.valid,
        "VISUAL acquired target-specific bookkeeping");
    amraam_selection = AmraamLaunch::selection(0, 4, now, now, store.level4, 3, 1);
    const auto second = record_payload_launch(nullptr, 3, 0, 42, point, true);
    failures += !check(second && received_target == 42 && received_point == point
        && launched[1].target == 101 && !launched[1].visual && launched[0].visual,
        "TARGET handoff or immutable previous launch was changed");
    for (double age : {.16, -1.0}) {
        amraam_selection = AmraamLaunch::selection(1, 6, now - age, now, store.level4, 3, 1);
        failures += !check(!record_payload_launch(nullptr, 3, 0, 42, point, true) && calls == 2,
            "Stale/future selection reached the native launch port");
    }
    amraam_selection = AmraamLaunch::selection(1, 8, now, now, store.level4, 3, 1);
    now += .2;
    failures += !check(!record_payload_launch(nullptr, 3, 0, 42, point, true) && calls == 2,
        "Lease expired between selection and callback but still launched");
    amraam_selection = AmraamLaunch::selection(1, 10, now, now, store.level4, 3, 1);
    store.level4 = 478;
    failures += !check(!record_payload_launch(nullptr, 3, 0, 42, point, true) && calls == 2,
        "Unreviewed store inherited AIM-120 VISUAL launch");
    launch_master_mode = 3;
    failures += !check(record_payload_launch(nullptr, 3, 0, 42, point, true)
        && received_target == 42 && received_point == point, "VISUAL selection redirected an IR missile");
    launch_master_mode = 2;
    for (unsigned supported : {24u, 106u, 475u, 476u, 477u, 910u}) {
        store.level4 = supported;
        amraam_selection = AmraamLaunch::selection(1, 12, now, now, store.level4, 3, 1);
        failures += !check(record_payload_launch(nullptr, 3, 0, 0, nullptr, true)
            && received_target == 0 && received_point
            && received_coordinates == std::array<float, 3>{},
            "Targetless AIM-120 launch requires readable neutral coordinate storage");
    }
    // Exercise the production parameter reader, not just manually seeded state.
    EDPARAM parameters;
    WeaponParameterPort::bind(parameters);
    auto& cells = WeaponParameterPort::cells;
    cells["HUD_MODE"].value = 2;
    cells["F22_IR_EXPOSURE_TIME"].success = false;
    IrControls controls;
    launch_master_mode = read_launch_mode(parameters);
    failures += !check(!controls.load(parameters) && launch_master_mode == 2,
        "Unrelated IR read discarded a valid release mode");
    cells["HUD_MODE"].success = false;
    launch_master_mode = read_launch_mode(parameters);
    const auto calls_before_invalid_mode = calls;
    failures += !check(!record_payload_launch(nullptr, 3, 0, 42, point, true)
        && calls == calls_before_invalid_mode && payload_attempt.reason == 8,
        "Unavailable release mode reached the native launcher");
    cells["HUD_MODE"].success = true;
    launch_master_mode = read_launch_mode(parameters);
    api.profile_valid = true;
    api.payload = &payload;
    tick_sequence = 1;
    parameters.ed_param_api.pfn_ed_cockpit_get_parameter_handle = &incomplete_launch_frame;
    publish_launch_events(parameters);
    failures += !check(cells["F22_LAUNCH_EVENTS_READY"].value == 0
        && cells["F22_LAUNCH_FRAME_SEQUENCE"].value == 1, "Incomplete shot row was committed");
    WeaponParameterPort::bind(parameters);
    ++tick_sequence;
    publish_launch_events(parameters);
    failures += !check(cells["F22_LAUNCH_EVENTS_READY"].value == 1
        && cells["F22_LAUNCH_FRAME_SEQUENCE"].value == 4, "Complete shot publication did not recover");
    cells["F22_MRM_MODE_SEQUENCE"].value = 20;
    cells["F22_MRM_VISUAL"].value = 1;
    cells["F22_MRM_MODE_TIME"].value = now;
    cells["F22_MRM_SELECTED_TYPE"].value = store.level4;
    cells["F22_MRM_SELECTED_STATION"].value = 3;
    cells["F22_MRM_VISUAL_PROFILE"].value = 2;
    update_amraam_selection(parameters);
    failures += !check(cells["F22_MRM_VISUAL_READY"].value == 1
        && record_payload_launch(nullptr, 3, 0, 42, point, true)
        && received_target == 0, "D3 packet failed targetless handoff");
    failures += !check(!record_payload_launch(nullptr, 4, 0, 42, point, true),
        "Acknowledgement followed a different station");
    ++store.level4;
    failures += !check(!record_payload_launch(nullptr, 3, 0, 42, point, true),
        "Acknowledgement followed a replacement store");
    --store.level4;
    store.level3 = 8;
    failures += !check(!record_payload_launch(nullptr, 3, 0, 42, point, true),
        "Incorrect weapon hierarchy accepted");
    store.level3 = 7;
    cells["F22_MRM_VISUAL_PROFILE"].success = false;
    update_amraam_selection(parameters);
    failures += !check(cells["F22_MRM_VISUAL_READY"].value == 0
        && !record_payload_launch(nullptr, 3, 0, 42, point, true), "Missing profile retained consent");
    for (double profile : {0., 3., 1.5}) {
        failures += !check(!AmraamLaunch::selection(1, 2, now, now, store.level4, 3, profile).valid,
            "Unknown profile accepted");
    }
    for (double sequence : {0., 1., 2.5, 16777216.}) {
        failures += !check(!AmraamLaunch::selection(1, sequence, now, now, store.level4, 3, 1).valid,
            "Malformed selection sequence accepted");
    }
    failures += !check(!AmraamLaunch::selection(2, 2, now, now, store.level4, 3, 1).valid,
        "Non-boolean mode accepted");
    std::cout << "AMRAAM production callback: " << failures << " failures; DCS flight pending\n";
    return failures ? 1 : 0;
}
