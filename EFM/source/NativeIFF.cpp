// GPL-3.0-or-later. Shared DCS IFF service; no aircraft-module dependency.
#include "NativeIFF.h"
#include "NativeIFFCore.h"
#include "NativeIFFCandidates.h"
#include <Cockpit/CockpitAPI_Declare.h>
#include <Windows.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <type_traits>

namespace NativeIFF { namespace {
using namespace NativeIFFCore;
int native_fault(unsigned code) noexcept;
bool readable(const void* pointer, std::size_t bytes) noexcept {
    MEMORY_BASIC_INFORMATION info{};
    if (!pointer || !VirtualQuery(pointer, &info, sizeof(info))) return false;
    if (info.State != MEM_COMMIT || (info.Protect & (PAGE_GUARD | PAGE_NOACCESS))) return false;
    const auto address = reinterpret_cast<std::uintptr_t>(pointer);
    const auto base = reinterpret_cast<std::uintptr_t>(info.BaseAddress);
    return bytes <= info.RegionSize && address >= base && address - base <= info.RegionSize - bytes;
}
template<class T> bool load(const void* pointer, T& value) noexcept {
    static_assert(std::is_trivially_copyable_v<T>);
    if (!readable(pointer, sizeof(value))) return false;
    __try { std::memcpy(&value, pointer, sizeof(value)); return true; }
    __except(native_fault(GetExceptionCode())) { return false; }
}
template<class F> F method(void* object, std::size_t slot) noexcept {
    void** table{};
    void* address{};
    if (!load(object, table) || !table) return nullptr;
    if (!load(table + slot, address)) return nullptr;
    return reinterpret_cast<F>(address);
}
bool profile(HMODULE module, DWORD stamp, DWORD size) noexcept {
    IMAGE_DOS_HEADER dos{};
    if (!load(module, dos) || dos.e_magic != IMAGE_DOS_SIGNATURE) return false;
    if (dos.e_lfanew < 0 || dos.e_lfanew > 1048576) return false;
    IMAGE_NT_HEADERS64 pe{};
    const auto header = reinterpret_cast<const std::byte*>(module) + dos.e_lfanew;
    return load(header, pe) && pe.Signature == IMAGE_NT_SIGNATURE
        && pe.FileHeader.Machine == IMAGE_FILE_MACHINE_AMD64
        && pe.FileHeader.TimeDateStamp == stamp && pe.OptionalHeader.SizeOfImage == size;
}
template<class F> F exported(HMODULE module, const char* name) noexcept {
    return module ? reinterpret_cast<F>(GetProcAddress(module,name)) : nullptr;
}
int native_fault(unsigned code) noexcept {
    return code == EXCEPTION_ACCESS_VIOLATION || code == EXCEPTION_IN_PAGE_ERROR
        || code == EXCEPTION_ILLEGAL_INSTRUCTION ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH;
}
struct Vector { double n{}, u{}, e{}; };
struct Pose { Vector position{}, forward{}, up{}, right{}; };
double dot(const Vector& a, const Vector& b) noexcept { return a.n*b.n + a.u*b.u + a.e*b.e; }
bool finite_vector(const Vector& v) noexcept { return finite(v.n) && finite(v.u) && finite(v.e); }
bool unit_axis(const Vector& v) noexcept {
    return finite_vector(v) && std::abs(dot(v,v)-1) <= .02;
}
bool right_handed(const Pose& p) noexcept {
    const Vector right{p.forward.u*p.up.e-p.forward.e*p.up.u,
        p.forward.e*p.up.n-p.forward.n*p.up.e,p.forward.n*p.up.u-p.forward.u*p.up.n};
    return dot(right,p.right) > .98;
}
bool rigid_pose(const Pose& p) noexcept {
    if (!finite_vector(p.position) || !unit_axis(p.forward) || !unit_axis(p.up) || !unit_axis(p.right)) return false;
    return std::abs(dot(p.forward,p.up)) <= .01 && std::abs(dot(p.forward,p.right)) <= .01
        && std::abs(dot(p.up,p.right)) <= .01 && right_handed(p);
}
struct Api {
    using Clock = double(__cdecl*)();
    using Aircraft = void*(__cdecl*)();
    using Own = void*(__fastcall*)(void*);
    using Point = Vector*(__fastcall*)(void*, Vector*);
    using Position = const float*(__fastcall*)(void*);
    using Side = int(__fastcall*)(const void*);
    using Instance = void*(__cdecl*)();
    using Query = NativeReply*(__fastcall*)(void*, NativeReply*, unsigned, unsigned, std::uint64_t);
    using Register = void*(__fastcall*)(void*, unsigned, std::uint64_t, int);
    HMODULE common{}, general{}, world{};
    Clock clock{};
    Aircraft aircraft{};
    Point point{};
    Position position{};
    Side own_side{};
    Instance instance{};
    Query query{};
    Register registration{};
    void** shared{};
    void** expected_table{};
    bool available{};
    unsigned reason = 1;
    bool exports() const noexcept {
        return clock && aircraft && point && position && own_side && instance && shared;
    }
    bool modules() const noexcept { return common && general && world; }
    bool qualified() const noexcept {
        return profile(common,0x6adbad09,0x68e000) && profile(general,0x6adbace0,0x127b000)
            && profile(world,0x6acb804e,0x14000);
    }
    bool signatures() const noexcept {
        constexpr std::array<unsigned char, 16> query_start{
            0x4c,0x8b,0xd1,0x41,0x8b,0xc1,0xc1,0xe8,0x08,0x48,0xb9,0x25,0x23,0x22,0x84,0xe4};
        const auto code = reinterpret_cast<const void*>(query);
        return readable(code, query_start.size())
            && std::memcmp(code, query_start.data(), query_start.size()) == 0
            && readable(expected_table, 3*sizeof(void*))
            && expected_table[0] == reinterpret_cast<void*>(query)
            && expected_table[1] == reinterpret_cast<void*>(registration);
    }
    void resolve() noexcept {
        if (available || reason > 1) return;
        common = GetModuleHandleW(L"CockpitBase.dll");
        general = GetModuleHandleW(L"WorldGeneral.dll");
        world = GetModuleHandleW(L"World.dll");
        if (!modules()) return;
        if (!qualified()) { reason = 2; return; }
        clock = exported<Clock>(world,"?GetModelTime@wTime@@SANXZ");
        aircraft = exported<Aircraft>(common,"?c_LA@cockpit@@YAPEAVIwoLA@@XZ");
        point = exported<Point>(general,"?GetPoint@MovingObject@@UEAA?AVVec3d@osg@@XZ");
        position = exported<Position>(general,"?Position@MovingObject@@UEAAAEBV?$wPosition3@M@@XZ");
        own_side = exported<Side>(general,"?Coalition@MovingObject@@QEBA?BW4wcCoalitionName@@XZ");
        instance = exported<Instance>(general,"?getInstance@IwWorldIFF@@SAPEAV1@XZ");
        const auto base = reinterpret_cast<std::byte*>(general);
        query = reinterpret_cast<Query>(base + 0x11df80);
        registration = reinterpret_cast<Register>(base + 0x11e070);
        shared = reinterpret_cast<void**>(base + 0x291ae0);
        expected_table = reinterpret_cast<void**>(base + 0x1fbc20);
        available = exports() && signatures();
        reason = available ? 0u : 3u;
    }
} api;
// This class has no ownership of the engine's global service or native object.
struct NativeBackend final : Backend {
    void* service{}, *owner{};
    unsigned own{}, thread{};
    std::uint64_t mask{};
    double now{};
    Pose pose{};
    bool healthy{}, registered{}, registration_pending{}, replaced{};
    bool ready() const noexcept override { return healthy; }
    bool service_current() const noexcept {
        void* value{};
        return thread == GetCurrentThreadId() && load(api.shared,value)
            && value == service && service_valid(value);
    }
    bool current() const noexcept override { return healthy && service_current() && identity_current(true); }
    bool own_code(int side) const noexcept { return side == 1 ? mask == 1 : side == 2 && mask == 2; }
    bool identity_current(bool require_code) const noexcept {
        void* value{}; unsigned id{}; int side{};
        if (!invoke_owner(value,id,side) || value != owner || id != own) return false;
        return !require_code || own_code(side);
    }
    bool binding(const Candidate& c, std::uint64_t generation) const noexcept override {
        return NativeAesaRadar::iff_binding(c.track,c.host,generation,now);
    }
    static bool invoke_query(Api::Query query, void* instance, unsigned own, unsigned target,
                             std::uint64_t mask, NativeReply& output) noexcept {
        __try {
            NativeReply value{};
            if (query(instance,&value,own,target,mask) != &value) return false;
            output = value;
            return value.status <= 3 && value.suffix == target % 100;
        } __except(native_fault(GetExceptionCode())) { return false; }
    }
    bool query(std::uint32_t target, NativeReply& output) noexcept override {
        if (!current() || !target) return false;
        if (!invoke_query(api.query,service,own,target,mask,output)) { healthy = false; return false; }
        return current();
    }
    static bool invoke_registration(Api::Register function, void* instance,
                                    unsigned id, std::uint64_t code) noexcept {
        __try { function(instance,id,code,0); return true; }
        __except(native_fault(GetExceptionCode())) { return false; }
    }
    bool responder(bool enabled) noexcept override {
        if (!current()) return false;
        if (enabled) registration_pending = true; // Attempted effect still needs cleanup if acknowledgement fails.
        if (!invoke_registration(api.registration,service,own,enabled ? mask : 0)) {
            healthy = false;
            return false;
        }
        NativeReply reply{};
        if (!query(own,reply)) return false;
        const bool acknowledged = enabled ? reply.status == 1 : reply.status == 0 || reply.status == 2;
        if (!acknowledged) return false;
        registered = enabled;
        registration_pending = enabled;
        return true;
    }
    bool withdraw() noexcept {
        if (!registered && !registration_pending) return true;
        void* current_service{};
        if (load(api.shared,current_service) && current_service != service) {
            // The host has retired/replaced its singleton. Never touch its
            // former instance or apply old registration state to the new one.
            registered = registration_pending = false;
            return true;
        }
        // Cleanup does not require a measurement clock/pose, but still requires
        // the same live service, thread and current ownship identity.
        if (!service_current() || !identity_current(false)) return false;
        if (!invoke_registration(api.registration,service,own,0)) return false;
        NativeReply reply{};
        if (!invoke_query(api.query,service,own,own,mask,reply)) return false;
        if (reply.status != 0 && reply.status != 2) return false;
        registered = registration_pending = false;
        return true;
    }
    bool service_valid(void* value) const noexcept {
        void** table{};
        std::uint64_t count{};
        return load(value,table) && table == api.expected_table
            && load(static_cast<std::byte*>(value)+0x18,count) && count <= 4096;
    }
    static bool invoke_owner(void*& value, unsigned& id, int& side) noexcept {
        __try {
            void* aircraft = api.aircraft();
            const auto get = method<Api::Own>(aircraft,40);
            value = get ? get(aircraft) : nullptr;
            if (!value || !load(static_cast<std::byte*>(value)+28,id) || !id) return false;
            side = api.own_side(value);
            return true;
        } __except(native_fault(GetExceptionCode())) { return false; }
    }
    bool own_context() noexcept {
        void* value{};
        unsigned id{};
        int side{};
        if (!invoke_owner(value,id,side)) return false;
        // Own configured native code only, never target identity.
        if (side != 1 && side != 2) return false;
        const auto code = side == 1 ? std::uint64_t{1} : std::uint64_t{2};
        if (owner && (owner != value || own != id || mask != code)) {
            // A changed current aircraft does not grant authority to mutate a
            // potentially reused old ID. Keep unresolved cleanup rather than
            // forgetting it and registering another aircraft on that service.
            if (!withdraw()) return false;
            replaced = true;
        }
        owner = value; own = id; mask = code;
        return true;
    }
    static bool invoke_pose(void* value, Pose& output) noexcept {
        __try {
            const float* basis = api.position(value);
            if (!readable(basis,16*sizeof(float))) return false;
            output.forward = {basis[0],basis[1],basis[2]};
            output.up = {basis[4],basis[5],basis[6]};
            output.right = {basis[8],basis[9],basis[10]};
            return api.point(value,&output.position) == &output.position;
        } __except(native_fault(GetExceptionCode())) { return false; }
    }
    bool read_pose() noexcept {
        Pose value{};
        if (!invoke_pose(owner,value) || !rigid_pose(value)) return false;
        pose = value;
        return true;
    }
    static void* invoke_instance() noexcept {
        __try { return api.instance(); }
        __except(native_fault(GetExceptionCode())) { return nullptr; }
    }
    static double read_clock() noexcept {
        __try {
            const double value = api.clock ? api.clock() : -100;
            return finite(value) && value >= 0 ? value : -100;
        }
        __except(native_fault(GetExceptionCode())) { return -100; }
    }
    bool service_pointer(bool wanted, void*& current_service) noexcept {
        if (!load(api.shared,current_service)) return false;
        // Activation may lazily initialize the engine-owned service exactly as
        // native cockpit IFF does. No global stop/destructor is ever called here.
        if (!current_service && wanted) current_service = invoke_instance();
        return service_valid(current_service);
    }
    bool prepare(double clock, bool wanted) noexcept {
        now = clock;
        if (!api.available || !finite(clock) || clock < 0) return false;
        if (thread && thread != GetCurrentThreadId()) { healthy = false; return false; }
        thread = GetCurrentThreadId();
        void* current_service{};
        if (!service_pointer(wanted,current_service)) { healthy = false; return false; }
        if (service && service != current_service) { registered = registration_pending = false; replaced = true; }
        if (!own_context()) { healthy = false; return false; }
        service = current_service;
        healthy = read_pose();
        return healthy;
    }
} backend;
struct Input { Control control{}; std::uint64_t revision{}; };
SRWLOCK state_lock = SRWLOCK_INIT;
SRWLOCK callback_lock = SRWLOCK_INIT;
class CallbackGuard {
    bool held_{};
public:
    explicit CallbackGuard(bool retire) noexcept {
        if (retire) { AcquireSRWLockExclusive(&callback_lock); held_ = true; }
        else held_ = TryAcquireSRWLockExclusive(&callback_lock) != 0;
    }
    ~CallbackGuard() { if (held_) ReleaseSRWLockExclusive(&callback_lock); }
    CallbackGuard(const CallbackGuard&) = delete;
    CallbackGuard& operator=(const CallbackGuard&) = delete;
    explicit operator bool() const noexcept { return held_; }
};
Input input;
Result publication;
std::atomic<std::uint32_t> lifecycle{1};
std::atomic<bool> accepting{};
std::atomic<unsigned> api_reason{1};
Service service;
NativeAesaRadar::IffFrame radar_frame;
Frame query_frame;
std::uint32_t callback_epoch{};
std::uint64_t callback_revision{};
double callback_clock = -1;
bool callback_clock_known{};

void project_frame(double now) noexcept {
    query_frame = {};
    if (!NativeAesaRadar::iff_frame(now,radar_frame)) return;
    if (radar_frame.count > capacity) return;
    query_frame.valid = radar_frame.valid;
    query_frame.generation = radar_frame.generation;
    query_frame.stamp = radar_frame.stamp;
    query_frame.count = radar_frame.count;
    for (std::size_t i = 0; i < radar_frame.count; ++i) {
        const auto& source = radar_frame.candidates[i];
        const Vector delta{source.position[0]-backend.pose.position.n,
            source.position[1]-backend.pose.position.u,source.position[2]-backend.pose.position.e};
        const double forward = dot(delta,backend.pose.forward), right = dot(delta,backend.pose.right);
        query_frame.candidates[i] = {source.track,source.host,std::atan2(right,forward),
            std::atan2(dot(delta,backend.pose.up),std::hypot(forward,right)),source.observed};
    }
}
bool same_context(const Control& a, const Control& b) noexcept {
    if (a.valid != b.valid || a.power != b.power || a.responder != b.responder) return false;
    if (a.context != b.context || a.physical_generation != b.physical_generation || a.request != b.request) return false;
    return true;
}
bool same_intent(const Control& a, const Control& b) noexcept {
    return same_context(a,b) && a.mode == b.mode && a.started == b.started && a.expires == b.expires
        && a.azimuth == b.azimuth && a.elevation == b.elevation;
}
struct Parameters {
    static constexpr std::array names{"F22_IFF_CONTROL_SEQUENCE","F22_IFF_CONTROL_SCHEMA",
        "F22_IFF_CONTROL_TIME","F22_IFF_CONTROL_EPOCH","F22_IFF_CONTROL_REQUEST",
        "F22_IFF_CONTROL_MODE","F22_IFF_CONTROL_STARTED","F22_IFF_CONTROL_EXPIRES",
        "F22_IFF_CONTROL_AZ","F22_IFF_CONTROL_EL","F22_IFF_CONTROL_RESPONDER"};
    static constexpr std::array physical_names{"EFM_POWER_OWNER","EFM_PHYSICAL_VALID",
        "EFM_PHYSICAL_GENERATION","EFM_PHYSICAL_STAMP","EFM_PHYSICAL_CLOCK_KIND","F22_AP_CLOCK",
        "F22_ELECTRICAL_VALID","MAIN_POWER","EFM_PHYSICAL_WORLD_STAMP","EFM_PHYSICAL_WORLD_CLOCK_KIND"};
    static constexpr std::array output_names{"F22_IFF_NATIVE_SEQUENCE","F22_IFF_NATIVE_SCHEMA",
        "F22_IFF_NATIVE_EPOCH","F22_IFF_NATIVE_TIME","F22_IFF_NATIVE_AVAILABLE","F22_IFF_NATIVE_ACTIVE",
        "F22_IFF_NATIVE_REASON","F22_IFF_NATIVE_REQUEST","F22_IFF_NATIVE_RADAR_GENERATION",
        "F22_IFF_NATIVE_COUNT","F22_IFF_NATIVE_RESPONDER_APPLIED","F22_IFF_NATIVE_API_REASON",
        "F22_IFF_NATIVE_PHYSICAL_GENERATION"};
    static constexpr std::array row_names{"TRACK","REQUEST","RADAR_GENERATION","RECEIVED_TIME",
        "RAW_STATUS","IDENTITY","IDENTITY_TIME_KNOWN","IDENTITY_TIME"};
    std::array<void*,names.size()> controls{};
    std::array<void*,physical_names.size()> physical{};
    std::array<void*,output_names.size()> outputs{};
    std::array<std::array<void*,row_names.size()>,capacity> rows{};
    const EDPARAM* owner{};
    std::uint64_t epoch{};
    std::uint32_t sequence{};
    bool bound{};
    bool bind_rows(EDPARAM& p) noexcept {
        char name[96]{};
        for (std::size_t i = 0; i < rows.size(); ++i) for (std::size_t j = 0; j < row_names.size(); ++j) {
            const int size = std::snprintf(name,sizeof(name),"F22_IFF_NATIVE_%02u_%s",
                static_cast<unsigned>(i+1),row_names[j]);
            if (size < 0 || static_cast<std::size_t>(size) >= sizeof(name)) return false;
            if (!(rows[i][j] = p.getParamHandle(name))) return false;
        }
        return true;
    }
    template<std::size_t N> static bool bind_group(EDPARAM& p, const std::array<const char*,N>& names,
                                                  std::array<void*,N>& handles) noexcept {
        for (std::size_t i = 0; i < N; ++i) if (!(handles[i] = p.getParamHandle(names[i]))) return false;
        return true;
    }
    bool bind_groups(EDPARAM& p) noexcept {
        if (!bind_group(p,names,controls) || !bind_group(p,physical_names,physical)
            || !bind_group(p,output_names,outputs)) return false;
        return bind_rows(p);
    }
    bool bind(EDPARAM& p) noexcept {
        if (bound && owner == &p && epoch == p.epoch()) return true;
        bound = false;
        if (!p.numericReady() || !p.publicationReady()) return false;
        const auto context = p.epoch();
        if (!bind_groups(p)) return false;
        if (context != p.epoch()) return false;
        owner = &p; epoch = context; bound = true;
        return true;
    }
    template<std::size_t N> static bool read(EDPARAM& p, const std::array<void*,N>& handles,
                                            std::array<double,N>& values) noexcept {
        for (std::size_t i = 0; i < N; ++i) if (!p.getParamNumber(handles[i],values[i])) return false;
        return true;
    }
    static bool integer(double value, double maximum) noexcept {
        return finite(value) && value >= 0 && value <= maximum && value == std::floor(value);
    }
    static bool control_header(const std::array<double,names.size()>& v) noexcept {
        if (!integer(v[0],16777214) || v[0] < 2 || std::fmod(v[0],2) != 0 || v[1] != 1) return false;
        return integer(v[3],4294967295.0) && v[3] == lifecycle.load(std::memory_order_acquire);
    }
    static bool control_payload(const std::array<double,names.size()>& v) noexcept {
        return integer(v[4],16777215) && integer(v[5],3) && (v[10] == 0 || v[10] == 1);
    }
    static bool physical_header(const std::array<double,physical_names.size()>& f) noexcept {
        return f[0] == 1 && f[1] == 1 && f[4] == 1
            && integer(f[2],4294967295.0) && f[2] >= 1;
    }
    static bool physical_payload(const std::array<double,physical_names.size()>& f) noexcept {
        return fresh(f[5],f[3],.25) && (f[6] == 0 || f[6] == 1) && (f[7] == 0 || f[7] == 1);
    }
    static bool physical_world(const std::array<double,physical_names.size()>& f, double now) noexcept {
        return f[9] == 2 && fresh(now,f[8],.25);
    }
    bool control_unchanged(EDPARAM& p, const std::array<double,names.size()>& v) const noexcept {
        double sequence_after{}, epoch_after{};
        return p.getParamNumber(controls[0],sequence_after) && sequence_after == v[0]
            && p.getParamNumber(controls[3],epoch_after) && epoch_after == v[3];
    }
    bool capture_frame(EDPARAM& p, std::array<double,names.size()>& v,
                       std::array<double,physical_names.size()>& f) const noexcept {
        std::array<double,physical_names.size()> after{};
        const auto context = p.epoch();
        if (!read(p,physical,f) || !read(p,controls,v) || !read(p,physical,after)) return false;
        return control_unchanged(p,v) && context == p.epoch() && f == after;
    }
    bool capture(EDPARAM& p, Control& c) noexcept {
        std::array<double,names.size()> v{};
        std::array<double,physical_names.size()> f{};
        if (!capture_frame(p,v,f)) return false;
        if (!control_header(v) || !control_payload(v)) return false;
        if (!physical_header(f) || !physical_payload(f)) return false;
        if (!physical_world(f,v[2])) return false;
        c = {true,f[6] == 1 && f[7] == 1,v[10] == 1,static_cast<Mode>(static_cast<unsigned>(v[5])),
            static_cast<unsigned>(v[4]),static_cast<unsigned>(v[3]),static_cast<unsigned>(f[2]),
            v[2],v[6],v[7],v[8],v[9],f[8]};
        return true;
    }
    template<std::size_t N> static bool write(EDPARAM& p, const std::array<void*,N>& handles,
                                             const std::array<double,N>& values) noexcept {
        for (std::size_t i = 0; i < N; ++i) if (!p.setParamNumber(handles[i],values[i])) return false;
        return true;
    }
    bool publish_rows(EDPARAM& p, const Result& result, unsigned& count) const noexcept {
        for (const auto& row : result.rows) if (row.valid) {
            const std::array<double,row_names.size()> values{double(row.track),double(row.request),
                double(row.radar_generation),row.received,double(row.raw.status),row.friendly ? 1. : -1.,0,-100};
            if (!write(p,rows[count],values)) return false;
            ++count;
        }
        return true;
    }
    bool publish(EDPARAM& p, const Result& result, unsigned reason) noexcept {
        const auto native_epoch = lifecycle.load(std::memory_order_acquire);
        sequence = sequence >= 16777212 ? 2 : sequence + 2;
        if (!p.setParamNumber(outputs[0],sequence-1)) return false;
        if (result.available && result.context != native_epoch) return false;
        unsigned count = 0;
        if (!publish_rows(p,result,count)) return false;
        const std::array<double,output_names.size()-1> values{2,double(native_epoch),
            result.stamp,result.available ? 1. : 0.,result.active ? 1. : 0.,double(result.reason),double(result.request),
            double(result.radar_generation),double(count),result.responder_applied ? 1. : 0.,double(reason),
            double(result.physical_generation)};
        for (std::size_t i = 0; i < values.size(); ++i)
            if (!p.setParamNumber(outputs[i+1],values[i])) return false;
        if (epoch != p.epoch() || native_epoch != lifecycle.load(std::memory_order_acquire)) return false;
        return p.setParamNumber(outputs[0],sequence);
    }
} parameters;
bool synchronize_callback(std::uint32_t epoch) noexcept {
    if (callback_epoch != epoch) {
        // A parameter-thread reset only revokes consent. Do not erase pending
        // native cleanup until the owning cockpit callback has completed it.
        if (!backend.withdraw()) return false;
        backend = {}; service.reset(); callback_epoch = epoch;
        callback_clock = -1; callback_clock_known = false;
    }
    return true;
}
void clock_transition(Input& current, double now) noexcept {
    const bool known = finite(now) && now >= 0;
    if (callback_clock_known && (!known || now < callback_clock)) {
        lifecycle.fetch_add(1,std::memory_order_acq_rel);
        current.control = {}; backend.withdraw(); service.reset();
    }
    callback_clock_known = known;
    callback_clock = known ? now : -1;
}
bool lost_control_source(const Control& previous, const Control& current) noexcept {
    if (!previous.valid || previous.context != lifecycle.load(std::memory_order_acquire)) return false;
    if (!current.valid || (previous.power && !current.power)) return true;
    return previous.physical_generation != current.physical_generation;
}
void prepare_backend(Input& current, double now) noexcept {
    const bool wanted = current.control.valid && current.control.power
        && (current.control.mode != Mode::off || current.control.responder);
    const bool ready = backend.prepare(now,wanted);
    if (!ready) backend.healthy = false;
    if (!ready || !wanted) backend.withdraw();
    if (backend.replaced) {
        backend.replaced = false;
        lifecycle.fetch_add(1,std::memory_order_acq_rel);
        current.control = {};
        service.reset();
    }
}
} // namespace
void initialize() noexcept {
    reset();
    accepting.store(true,std::memory_order_release);
}
void reset() noexcept {
    accepting.store(false,std::memory_order_release);
    lifecycle.fetch_add(1,std::memory_order_acq_rel);
    AcquireSRWLockExclusive(&state_lock);
    input.control = {}; ++input.revision; publication = {};
    ReleaseSRWLockExclusive(&state_lock);
}
void update(EDPARAM& p) noexcept {
    Control control{};
    const bool bound = parameters.bind(p);
    if (bound && accepting.load(std::memory_order_acquire)) {
        const bool captured = parameters.capture(p,control);
        if (!captured) control = {};
    }
    AcquireSRWLockExclusive(&state_lock);
    if (lost_control_source(input.control,control)) {
        lifecycle.fetch_add(1,std::memory_order_acq_rel);
        control = {};
    }
    if (!same_intent(input.control,control)) ++input.revision;
    input.control = control;
    Result result = publication;
    ReleaseSRWLockExclusive(&state_lock);
    if (!bound) return; // Input was retired even if no safe publication port remains.
    if (!control.valid || !control.power || result.context != control.context) result = {};
    if (result.request != control.request || result.physical_generation != control.physical_generation) result = {};
    const bool published = parameters.publish(p,result,api_reason.load(std::memory_order_acquire));
    (void)published; // A failed write leaves the publication odd/unavailable.
}
void sample() noexcept {
    const CallbackGuard use(false);
    if (!use) return;
    if (!accepting.load(std::memory_order_acquire)) { backend.withdraw(); service.reset(); return; }
    api.resolve();
    api_reason.store(api.reason,std::memory_order_release);
    const double now = NativeBackend::read_clock();
    Input current;
    AcquireSRWLockShared(&state_lock); current = input; ReleaseSRWLockShared(&state_lock);
    const auto epoch = lifecycle.load(std::memory_order_acquire);
    if (!synchronize_callback(epoch)) return;
    clock_transition(current,now);
    callback_revision = current.revision;
    prepare_backend(current,now);
    project_frame(now);
    service.advance(now,current.control,query_frame,backend);
    AcquireSRWLockExclusive(&state_lock);
    if (epoch == lifecycle.load(std::memory_order_acquire) && callback_revision == input.revision) {
        publication = service.result(); publication.stamp = now;
    } else publication = {};
    ReleaseSRWLockExclusive(&state_lock);
}
void retire() noexcept {
    reset();
    const CallbackGuard use(true); // Teardown drains a bounded in-flight native callback.
    backend.withdraw(); service.reset();
}
} // namespace NativeIFF
