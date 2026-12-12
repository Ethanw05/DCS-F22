// Actual adapter/core with independent parameter and native call ports; no DCS DLL load.
#include "weapon_parameter_port.h"
#include "../../EFM/source/NativeIFF.cpp"
#include <cstdlib>
#include <iostream>
#include <thread>
namespace {
using namespace NativeIFF;
using namespace WeaponParameterPort;
double now = 100;
std::array<void*, 41> aircraft_table{};
void** aircraft_pointer = aircraft_table.data();
std::array<std::byte, 64> own_object{}, native_service{};
std::array<void*, 3> service_table{};
void* shared_service = native_service.data();
std::array<float, 16> basis{1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1};
unsigned queries{}, registrations{}, status = 1;
unsigned frame_count = 1;
std::uint64_t registered_code{};
bool query_failure{}, lose_binding{}, cancelled_in_query{}, bad_suffix{};
bool reset_during_publication{};
void require(bool value, const char* message) {
    if (!value) { std::cerr << message << '\n'; std::exit(1); }
}
double __cdecl clock_port() { return now; }
void* __cdecl aircraft_port() { return &aircraft_pointer; }
void* __fastcall own_port(void*) { return own_object.data(); }
int __fastcall side_port(const void*) { return 2; }
const float* __fastcall position_port(void*) { return basis.data(); }
Vector* __fastcall point_port(void*, Vector* output) { *output = {}; return output; }
NativeReply* __fastcall query_port(void* instance, NativeReply* output,
                                  unsigned own, unsigned target, std::uint64_t code) {
    require(instance == shared_service && own == 42 && code == 2, "query ABI/ownship/code");
    ++queries;
    if (query_failure) return nullptr;
    if (cancelled_in_query) NativeIFF::reset();
    *output = {target == own ? (registered_code ? 1u : 2u) : status,
        bad_suffix ? 0u : target % 100};
    return output;
}
void* __fastcall register_port(void* instance, unsigned own, std::uint64_t code, int flags) {
    require(instance == shared_service && own == 42 && flags == 0, "register ABI/ownship/flags");
    ++registrations; registered_code = code; return native_service.data();
}
void write_port(void* pointer, double value) {
    WeaponParameterPort::write(pointer,value);
    if (reset_during_publication && pointer == &cells["F22_IFF_NATIVE_TIME"]) {
        reset_during_publication = false;
        NativeIFF::reset();
    }
}
void setup(EDPARAM& p) {
    bind(p); physical();
    cells["F22_ELECTRICAL_VALID"].value = cells["MAIN_POWER"].value = 1;
    cells["EFM_PHYSICAL_WORLD_STAMP"].value = now;
    cells["EFM_PHYSICAL_WORLD_CLOCK_KIND"].value = 2;
    api = {}; api.available = true; api.reason = 0; api.clock = &clock_port;
    api.aircraft = &aircraft_port; api.own_side = &side_port; api.point = &point_port;
    api.position = &position_port; api.query = &query_port; api.registration = &register_port;
    api.shared = &shared_service; api.expected_table = service_table.data();
    auto table = service_table.data(); std::memcpy(native_service.data(), &table, sizeof(table));
    const unsigned id = 42; std::memcpy(own_object.data() + 28, &id, sizeof(id));
    aircraft_table[40] = reinterpret_cast<void*>(&own_port);
    backend = {}; service.reset(); parameters = {}; input = {}; publication = {};
    callback_epoch = 0; callback_clock_known = false;
    queries = registrations = 0; registered_code = 0;
    query_failure = lose_binding = cancelled_in_query = bad_suffix = false; status = 1;
    frame_count = 1;
    reset_during_publication = false;
    NativeIFF::initialize();
    NativeIFF::update(p); // Publishes a coherent unavailable context for control bootstrap.
}
void control(EDPARAM& p, unsigned mode = 1, unsigned request_id = 1) {
    const std::array<double, 11> values{2,1,now,double(lifecycle.load()),double(request_id),
        double(mode),now,mode > 1 ? now + 8 : 0,0,0,1};
    for (std::size_t index = 0; index < values.size(); ++index)
        cells[Parameters::names[index]].value = values[index];
    cells["EFM_PHYSICAL_WORLD_STAMP"].value = now;
    NativeIFF::update(p);
}
double output(const char* name) { return cells[name].value; }
void query_and_publish(EDPARAM& p) { NativeIFF::sample(); NativeIFF::update(p); }
void positive_and_unknown(EDPARAM& p) {
    setup(p); control(p); query_and_publish(p);
    require(registered_code == 2 && registrations == 1, "responder positive registration");
    require(output("F22_IFF_NATIVE_ACTIVE") == 1 && output("F22_IFF_NATIVE_COUNT") == 1, "native result");
    require(output("F22_IFF_NATIVE_01_IDENTITY") == 1, "positive reply friendly");
    require(output("F22_IFF_NATIVE_01_IDENTITY_TIME_KNOWN") == 0
        && output("F22_IFF_NATIVE_01_IDENTITY_TIME") == -100, "receipt must not invent source age");
    const auto before = queries; query_and_publish(p);
    require(queries == before, "duplicate step must not query again");
    for (unsigned raw : {0u,2u,3u}) {
        now += .06; status = raw; control(p); query_and_publish(p);
        require(output("F22_IFF_NATIVE_01_IDENTITY") == -1, "nonpositive reply is unknown, never hostile");
    }
}
void invalidation(EDPARAM& p) {
    setup(p); control(p); query_and_publish(p);
    now += .06; lose_binding = true; control(p); query_and_publish(p);
    require(output("F22_IFF_NATIVE_COUNT") == 0, "lost source binding retires reply");
    lose_binding = false; control(p,1,2); query_and_publish(p);
    require(output("F22_IFF_NATIVE_REQUEST") == 2, "request replacement must be echoed");
    cells["MAIN_POWER"].value = 0; NativeIFF::update(p); query_and_publish(p);
    require(registered_code == 0 && output("F22_IFF_NATIVE_ACTIVE") == 0, "power loss unregisters");
    setup(p); control(p); cancelled_in_query = true; query_and_publish(p);
    require(output("F22_IFF_NATIVE_ACTIVE") == 0, "in-flight reset cannot publish late result");
    cancelled_in_query = false; NativeIFF::sample();
    require(registered_code == 0, "reset cleanup on callback");
}
void teardown(EDPARAM& p) {
    setup(p); control(p); query_and_publish(p);
    const auto before = registrations;
    std::thread parameters_thread([] { NativeIFF::reset(); }); parameters_thread.join();
    require(registrations == before && registered_code == 2, "parameter reset must not call thread-bound native API");
    NativeIFF::retire();
    require(registered_code == 0 && !backend.registration_pending, "owner final release cleans registration");
    NativeIFF::retire(); require(registrations == before + 1, "repeated teardown is idempotent");
    setup(p); control(p); query_and_publish(p);
    query_failure = true; NativeIFF::reset(); NativeIFF::sample();
    require(backend.registration_pending, "failed cleanup acknowledgement must remain pending");
    NativeIFF::initialize(); NativeIFF::sample();
    require(backend.registration_pending, "new epoch must not discard failed cleanup");
    query_failure = false; NativeIFF::sample();
    require(!backend.registration_pending, "next owner callback retries cleanup");
}
void guards(EDPARAM& p) {
    setup(p); control(p); cells["F22_IFF_CONTROL_SEQUENCE"].value = 3;
    NativeIFF::update(p); query_and_publish(p);
    require(registrations == 0 && queries == 0, "torn control cannot invoke native");
    setup(p); control(p); now += .6; query_and_publish(p);
    require(registered_code == 0 && output("F22_IFF_NATIVE_ACTIVE") == 0, "stale heartbeat fails closed");
    setup(p); control(p); bad_suffix = true; query_and_publish(p);
    // 11-L1: a malformed reply is skipped by the core; it no longer resets the service.
    require(output("F22_IFF_NATIVE_ACTIVE") == 1 && output("F22_IFF_NATIVE_COUNT") == 0
        && output("F22_IFF_NATIVE_RESPONDER_APPLIED") == 0, "malformed native reply is skipped, not retained");
    bad_suffix = false; NativeIFF::retire();
    setup(p); control(p); basis[0] = 0; query_and_publish(p); basis[0] = 1;
    require(queries == 0, "invalid ownship pose cannot interrogate");
}
void scheduling(EDPARAM& p) {
    setup(p); frame_count = 10; control(p); query_and_publish(p);
    require(queries == 5 && output("F22_IFF_NATIVE_COUNT") == 4, "four target queries per step plus own acknowledgement");
    now += .06; control(p); query_and_publish(p);
    require(queries == 9 && output("F22_IFF_NATIVE_COUNT") == 8, "round-robin progresses without repeated first targets");
    setup(p); frame_count = 10; control(p,3); query_and_publish(p);
    require(output("F22_IFF_NATIVE_COUNT") == 1, "LOS excludes candidates outside three-degree policy box");
    setup(p); control(p); query_and_publish(p);
    const unsigned replacement_id = 43;
    std::memcpy(own_object.data() + 28, &replacement_id, sizeof(replacement_id));
    now += .06; control(p); query_and_publish(p);
    require(backend.registration_pending && output("F22_IFF_NATIVE_ACTIVE") == 0,
        "changed current aircraft must not forget unresolved previous registration");
    const unsigned original_id = 42;
    std::memcpy(own_object.data() + 28, &original_id, sizeof(original_id));
    NativeIFF::retire(); require(!backend.registration_pending, "qualified old-owner cleanup completes");
}
void publication_race(EDPARAM& p) {
    setup(p); control(p); NativeIFF::sample();
    p.ed_param_api.pfn_ed_cockpit_update_parameter_with_number = &write_port;
    reset_during_publication = true;
    NativeIFF::update(p);
    require(std::fmod(output("F22_IFF_NATIVE_SEQUENCE"),2) == 1,
        "lifecycle transition during writes leaves native publication uncommitted");
    NativeIFF::sample();
    require(registered_code == 0, "publication race retains owner cleanup");
}
}
namespace NativeAesaRadar {
bool iff_frame(double stamp, IffFrame& result) noexcept {
    result = {}; result.valid = true; result.generation = 7; result.stamp = stamp; result.count = frame_count;
    for (unsigned index = 0; index < frame_count; ++index)
        result.candidates[index] = {4294967295u - index,99 + index,{10000,0,1000. * index},stamp};
    return true;
}
bool iff_binding(std::uint32_t track, std::uint32_t host, std::uint64_t generation, double) noexcept {
    return !lose_binding && host >= 99 && host < 99 + frame_count
        && track == 4294967295u - (host - 99) && generation == 7;
}
}
int main() {
    EDPARAM p; positive_and_unknown(p); invalidation(p); teardown(p); guards(p); scheduling(p); publication_race(p);
    std::cout << "IFF actual adapter/core ownership, ABI ports, admission and teardown passed\n";
}
