// GPL-3.0-or-later. Owned common avMLWS optical observations, never shot events.
#include "NativeMWS.h"
#include "MawsThreat.h"
#include <Cockpit/CockpitAPI_Declare.h>
#include <Windows.h>
#include <cmath>
#include <array>
#include <cstdio>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <map>
#include <set>
#include <string>
#include <string_view>
#include <vector>
#include <algorithm>
namespace NativeMWS {
namespace {
bool readable(std::uintptr_t address, std::size_t size) {
    MEMORY_BASIC_INFORMATION m{};
    if (!address || !VirtualQuery(reinterpret_cast<void *>(address), &m, sizeof(m)))
        return false;
    return m.State == MEM_COMMIT && !(m.Protect & (PAGE_GUARD | PAGE_NOACCESS)) && size <= m.RegionSize &&
           address >= reinterpret_cast<std::uintptr_t>(m.BaseAddress) &&
           address - reinterpret_cast<std::uintptr_t>(m.BaseAddress) <= m.RegionSize - size;
}
template <class T> bool load(std::uintptr_t address, T &out) {
    if (!readable(address, sizeof(T)))
        return false;
    std::memcpy(&out, reinterpret_cast<void *>(address), sizeof(T));
    return true;
}
using Polar = MawsThreat::Polar;
struct Contact {
    unsigned id{};
    double time{}, az{}, el{};
    Polar world{};
    bool threat{};
    std::uintptr_t incarnation{};
    unsigned priority{};
};
// A low bearing rate alone also accepts a friendly missile flying away.
// Classify only native optical observations, using measured relative motion.
// These are mod warning-policy limits, not claimed aircraft specifications.
using ApproachFilter = MawsThreat::Core;
ApproachFilter approach;
struct HostProfile {
    std::uint32_t timestamp;
    std::uint32_t image_size;
    std::uintptr_t malloc_slot;
    std::uintptr_t free_slot;
    std::uintptr_t contact_table;
    std::uintptr_t contact_destructor;
};
constexpr HostProfile host_profiles[]{
    {0x6ac12468,0x59a000,0x449470,0x449460,0x465098,0x334c80},
    {0x6adbad09,0x68e000,0x538478,0x538468,0x5567c8,0x423510},
    {0x6afec04f,0x68e000,0x5384a0,0x538490,0x556898,0x423c20},
    {0x6b127d35,0x68e000,0x5384a0,0x538490,0x556898,0x423c20},
};
const HostProfile* host_profile(std::uintptr_t base) {
    IMAGE_DOS_HEADER dos{};
    IMAGE_NT_HEADERS64 pe{};
    if (!load(base, dos) || dos.e_magic != IMAGE_DOS_SIGNATURE ||
        dos.e_lfanew < static_cast<LONG>(sizeof dos) || dos.e_lfanew > 0x100000 ||
        !load(base + dos.e_lfanew, pe) || pe.Signature != IMAGE_NT_SIGNATURE ||
        pe.FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64 ||
        pe.OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC)
        return nullptr;
    for (const auto& profile : host_profiles) {
        if (pe.FileHeader.TimeDateStamp == profile.timestamp && pe.OptionalHeader.SizeOfImage == profile.image_size)
            return &profile;
    }
    return nullptr;
}
struct Api {
    using Context = void *(__cdecl *)();
    using Device = void *(__fastcall *)(void *, unsigned);
    using Method = void(__fastcall *)(void *);
    using Contacts = const void *(__fastcall *)(const void *);
    using Spike = Polar *(__fastcall *)(void *, Polar *, void *);
    using Clock = double(__cdecl *)();
    using Allocate = void *(__cdecl *)(std::size_t);
    using Free = void(__cdecl *)(void *);
    Context context{};
    Device device{};
    Method scan{}, clear{}, threat_construct{}, threat_destroy{};
    Allocate allocate{};
    Free free{};
    Contacts contacts{};
    Spike spike{},world_spike{};
    Clock clock{};
    const void *device_table{};
    const void *contact_table{};
    bool ready{};
    int reason = 1;
    void initialize() {
        if (ready || reason == 2)
            return;
        auto m = GetModuleHandleW(L"CockpitBase.dll"), w = GetModuleHandleW(L"World.dll");
        if (!m || !w)
            return;
        auto base = reinterpret_cast<std::uintptr_t>(m);
        const auto* profile = host_profile(base);
        if (!profile) {
            reason = 2;
            return;
        }
        context = reinterpret_cast<Context>(
            GetProcAddress(m, "?binding_context@cockpit@@YAPEAVccCockpitContext@1@XZ"));
        device = reinterpret_cast<Device>(
            GetProcAddress(m, "?get_wide_device@ccCockpitContext@cockpit@@QEAAPEAVavDevice@2@I@Z"));
        scan = reinterpret_cast<Method>(GetProcAddress(m, "?update@avMLWS@cockpit@@UEAAXXZ"));
        threat_construct = reinterpret_cast<Method>(GetProcAddress(m, "??0MWS_Threat@cockpit@@QEAA@XZ"));
        threat_destroy = reinterpret_cast<Method>(GetProcAddress(m, "??1MWS_Threat@cockpit@@QEAA@XZ"));
        // Pair the threat pool with the CRT that the native object will use to release it.
        const auto crt = GetModuleHandleW(L"ucrtbase.dll");
        if (!crt || !load(base + profile->malloc_slot, allocate) || !load(base + profile->free_slot, free) ||
            !allocate || !free || allocate != reinterpret_cast<Allocate>(GetProcAddress(crt,"malloc")) ||
            free != reinterpret_cast<Free>(GetProcAddress(crt,"free"))) {
            reason = 2;
            return;
        }
        clear = reinterpret_cast<Method>(GetProcAddress(m, "?ClearThreats@avMLWS@cockpit@@IEAAXXZ"));
        contacts = reinterpret_cast<Contacts>(
            GetProcAddress(m, "?get_contacts@avMLWS@cockpit@@QEBAAEBV?$map@IVMLWS_contact@cockpit@@U?$less@I@"
                              "std@@V?$allocator@U?$pair@$$CBIVMLWS_contact@cockpit@@@std@@@ed@@@std@@XZ"));
        spike = reinterpret_cast<Spike>(
            GetProcAddress(m, "?get_spike@avMLWS@cockpit@@IEAA?AVPolar@Math@@AEAVMLWS_contact@2@@Z"));
        world_spike = reinterpret_cast<Spike>(
            GetProcAddress(m, "?get_spike_world@avMLWS@cockpit@@IEAA?AVPolar@Math@@AEAVMLWS_contact@2@@Z"));
        device_table = GetProcAddress(m, "??_7avMLWS@cockpit@@6BccContextRelatedObject@1@@");
        // Read-only identity check on the contact's complete-object type.
        contact_table = reinterpret_cast<const void *>(base + profile->contact_table);
        const void *destructor{};
        if (!load(base + profile->contact_table, destructor) ||
            destructor != reinterpret_cast<const void *>(base + profile->contact_destructor)) {
            reason = 2;
            return;
        }
        clock = reinterpret_cast<Clock>(GetProcAddress(w, "?GetModelTime@wTime@@SANXZ"));
        ready = context && device && scan && clear && contacts && spike && world_spike && clock && device_table &&
                contact_table && threat_construct && threat_destroy && allocate && free;
        reason = ready ? 0 : 3;
    }
};
Api api;
// Header names are string literals; a view key avoids a std::string allocation per write.
std::map<std::string_view, void *> handles;
constexpr std::array<const char*, 8> contact_fields{{
    "VALID", "SOURCE", "TIME", "AZ", "EL", "THREAT", "DECISION", "EVIDENCE_TIME"}};
std::array<std::array<void*, contact_fields.size()>, 16> contact_handles{};
const EDPARAM* handle_owner{};
std::uint64_t handle_epoch{};
unsigned publication_sequence{}, source_epoch{1};
bool publication_ok{};
double last = -100;
bool was_powered = false;
void refresh_handles(EDPARAM& p) {
    if (handle_owner == &p && handle_epoch == p.epoch()) return;
    handles.clear();
    for (auto& row : contact_handles) row.fill(nullptr);
    handle_owner = &p;
    handle_epoch = p.epoch();
}
void *handle(EDPARAM &p, const char *n) {
    refresh_handles(p);
    auto &h = handles[n];
    if (!h)
        h = p.getParamHandle(n);
    return h;
}
void put(EDPARAM &p, const char *n, double value) {
    const bool written = p.setParamNumber(handle(p, n), value);
    publication_ok = written && publication_ok;
}
void begin_publication(EDPARAM& p) {
    publication_ok = true;
    publication_sequence = publication_sequence%15999998+2;
    put(p,"F22_MWS_NATIVE_SEQUENCE",publication_sequence-1);
    put(p,"F22_MWS_NATIVE_READY",0);
    put(p,"F22_MWS_NATIVE_SCHEMA",1);
    put(p,"F22_MWS_NATIVE_EPOCH",source_epoch);
}
void finish_publication(EDPARAM& p, bool ready) {
    if (!publication_ok) return;
    put(p,"F22_MWS_NATIVE_EPOCH",source_epoch);
    put(p,"F22_MWS_NATIVE_READY",ready ? 1 : 0);
    if (publication_ok) put(p,"F22_MWS_NATIVE_SEQUENCE",publication_sequence);
}
bool get(EDPARAM &p, const char *n, double& value) {
    return p.getParamNumber(handle(p, n), value);
}
bool read_inputs(EDPARAM& p, double& id, bool& powered) {
    double device = 0, supply = 0;
    if (!get(p,"F22_MWS_DEVICE_ID",device) || !get(p,"F22_MWS_SUPPLY",supply)) return false;
    if (device < 1 || device > 255 || device != std::floor(device)
        || (supply != 0 && supply != 1)) return false;
    id = device;
    powered = supply == 1;
    return true;
}
double count_value(std::size_t count) {
    constexpr std::size_t maximum_exact = 9007199254740991ULL;
    return count <= maximum_exact ? static_cast<double>(count) : -1.0;
}
bool owned(const Api &a, std::uintptr_t object) {
    const void *table{};
    return readable(object, 1176) && load(object, table) && table == a.device_table;
}
// The shared base constructor leaves its warning-slot vector empty and its
// count/limit unset. Derived aircraft normally initialize that hardware pool.
// Construct empty slots using the native allocator/constructors. After commit,
// the native device destructor owns their LinkBase cleanup and deallocation.
bool initialize_pool(const Api &a, std::uintptr_t object) {
    constexpr std::size_t count = 16, stride = 72, bytes = count * stride;
    if (!owned(a, object) || !a.allocate || !a.free || !a.threat_construct || !a.threat_destroy)
        return false;
    std::uintptr_t begin{}, end{}, capacity{};
    if (!load(object + 352, begin) || !load(object + 360, end) || !load(object + 368, capacity))
        return false;
    if (begin || end || capacity) {
        unsigned active{};
        unsigned short limit{};
        return begin && end >= begin && end - begin == bytes && capacity == end &&
               readable(begin, bytes) && load(object + 376, active) && load(object + 384, limit) &&
               limit == count && active <= count;
    }
    struct Staging {
        const Api &a;
        void *buffer;
        std::size_t constructed{};
        ~Staging() {
            if (!buffer) return;
            for (std::size_t i = constructed; i > 0; --i)
                a.threat_destroy(static_cast<std::byte *>(buffer) + (i - 1) * stride);
            a.free(buffer);
        }
    } staging{a, a.allocate(bytes)};
    if (!staging.buffer) return false;
    try {
        for (; staging.constructed < count; ++staging.constructed)
            a.threat_construct(static_cast<std::byte *>(staging.buffer) + staging.constructed * stride);
    } catch (...) {
        return false;
    }
    begin = reinterpret_cast<std::uintptr_t>(staging.buffer);
    end = begin + bytes;
    const unsigned active = 0;
    const unsigned short limit = count;
    std::memcpy(reinterpret_cast<void *>(object + 352), &begin, sizeof(begin));
    std::memcpy(reinterpret_cast<void *>(object + 360), &end, sizeof(end));
    std::memcpy(reinterpret_cast<void *>(object + 368), &end, sizeof(end));
    std::memcpy(reinterpret_cast<void *>(object + 376), &active, sizeof(active));
    std::memcpy(reinterpret_cast<void *>(object + 384), &limit, sizeof(limit));
    staging.buffer = nullptr;
    return true;
}
// Audited native MSVC map: head/size; node L/P/R0/8/16, nil25,key32,
// MLWS_contact40, linked object88, observation time96, confirmation hits128.
// No allocations or iterator ABI cross the DLL boundary; nodes are read only.
bool collect(const Api &a, std::uintptr_t object, double now, std::vector<Contact> &result,
             unsigned *max_hits = nullptr) {
    result.clear();
    if (max_hits)
        *max_hits = 0;
    if (!owned(a, object) || !a.contacts || !a.spike || !a.world_spike || !std::isfinite(now))
        return false;
    auto map = reinterpret_cast<std::uintptr_t>(a.contacts(reinterpret_cast<void *>(object)));
    if (map != object + 208)
        return false;
    std::uintptr_t head{}, root{};
    std::size_t count{};
    unsigned char nil{};
    if (!load(map, head) || !load(map + 8, count) || count > 512 || !load(head + 25, nil) || nil != 1 ||
        !load(head + 8, root))
        return false;
    std::vector<std::uintptr_t> pending{root};
    std::set<std::uintptr_t> seen;
    while (!pending.empty()) {
        auto node = pending.back();
        pending.pop_back();
        if (node == head)
            continue;
        if (seen.size() >= count || !seen.insert(node).second || !readable(node, 136) ||
            !load(node + 25, nil) || nil)
            return false;
        std::uintptr_t left{}, right{}, link{};
        const void *table{};
        unsigned id{}, hits{};
        double time{};
        if (!load(node, left) || !load(node + 16, right) || !load(node + 32, id) || !load(node + 40, table) ||
            !load(node + 88, link) || !load(node + 96, time) || !load(node + 128, hits))
            return false;
        pending.push_back(left);
        pending.push_back(right);
        if (table != a.contact_table)
            return false;
        if (max_hits && hits > *max_hits)
            *max_hits = hits;
        // Preserve the original native >3-observation warning confirmation.
        if (!id || !link || hits <= 3 || !std::isfinite(time) || time > now + .05 || now - time > .5)
            continue;
        // Native get_spike dereferences the LinkTarget as MovingObject at -256.
        if (link < 256 || !readable(link - 256, sizeof(void *)))
            return false;
        Polar direction{};
        a.spike(reinterpret_cast<void *>(object), &direction, reinterpret_cast<void *>(node + 40));
        if (!std::isfinite(direction.az) || !std::isfinite(direction.el) || std::abs(direction.az) > 3.142 ||
            std::abs(direction.el) > 1.572)
            return false;
        Polar world{};
        a.world_spike(reinterpret_cast<void *>(object), &world, reinterpret_cast<void *>(node + 40));
        if(!std::isfinite(world.az)||!std::isfinite(world.el)||!std::isfinite(world.range)||world.range<1)return false;
        result.push_back({id, time, direction.az, direction.el, world, false, link, 0});
    }
    return seen.size() == count;
}
void bind_contact_handles(EDPARAM& p, std::size_t index) {
    auto& row = contact_handles[index];
    for (std::size_t field = 0; field < row.size(); ++field) {
        if (row[field]) continue;
        char name[64]{};
        const int length = std::snprintf(name, sizeof name, "F22_MWS_NATIVE_%02u_%s",
            static_cast<unsigned>(index + 1), contact_fields[field]);
        if (length > 0 && static_cast<std::size_t>(length) < sizeof name)
            row[field] = p.getParamHandle(name);
    }
}
void publish_contacts(EDPARAM& p, const std::vector<Contact>& found) {
    refresh_handles(p);
    for (std::size_t i = 0; i < contact_handles.size(); ++i) {
        bind_contact_handles(p, i);
        const auto& row = contact_handles[i];
        const auto *c = i < found.size() ? &found[i] : nullptr;
        const auto track = c ? approach.diagnostic(c->id) : ApproachFilter::Track{};
        const std::array<double, contact_fields.size()> values{{
            c ? 1. : 0., c ? double(c->id) : 0., c ? c->time : 0.,
            c ? c->az : 0., c ? c->el : 0., c && c->threat ? 1. : 0.,
            double(track.decision), track.evidence_time}};
        for (std::size_t field = 0; field < values.size(); ++field) {
            const bool written = p.setParamNumber(row[field], values[field]);
            publication_ok = written && publication_ok;
        }
    }
}
} // namespace
void reset() {
    handles.clear();
    for (auto& row : contact_handles) row.fill(nullptr);
    handle_owner = nullptr;
    handle_epoch = 0;
    api = {};
    last = -100;
    was_powered = false;
    approach.reset();
    source_epoch = source_epoch%15999999+1;
}
void update(EDPARAM &p) {
    api.initialize();
    if (!api.ready) {
        begin_publication(p);
        put(p, "F22_MWS_NATIVE_REASON", api.reason);
        finish_publication(p,false);
        return;
    }
    const double now = api.clock();
    if (!std::isfinite(now))
        return;
    if (now < last) {
        last = -100;
        was_powered = false;
        approach.reset();
        source_epoch = source_epoch%15999999+1;
    }
    if (now - last < .05)
        return;
    last = now;
    begin_publication(p);
    double id = 0;
    bool powered = false;
    if (!read_inputs(p,id,powered)) {
        approach.reset(); was_powered = false;
        put(p,"F22_MWS_NATIVE_REASON",8);
        return;
    }
    auto context = api.context();
    if (!context) {
        put(p,"F22_MWS_NATIVE_REASON",4);
        return;
    }
    auto object = reinterpret_cast<std::uintptr_t>(api.device(context, static_cast<unsigned>(id)));
    if (!owned(api, object)) {
        put(p, "F22_MWS_NATIVE_REASON", 4);
        return;
    }
    std::uintptr_t eyes_begin{}, eyes_end{};
    double angular_limit{};
    std::size_t eye_count{};
    if (load(object + 184, eyes_begin) && load(object + 192, eyes_end) && eyes_end >= eyes_begin &&
        (eyes_end - eyes_begin) % 144 == 0 && eyes_end - eyes_begin <= 144 * 64) {
        eye_count = (eyes_end - eyes_begin) / 144;
        put(p, "F22_MWS_NATIVE_EYE_COUNT", count_value(eye_count));
    } else
        put(p, "F22_MWS_NATIVE_EYE_COUNT", -1);
    if (load(object + 1160, angular_limit))
        put(p, "F22_MWS_NATIVE_ANGULAR_LIMIT", angular_limit);
    unsigned char single_search{};
    if (!eye_count || !load(object + 225, single_search) || single_search) {
        // This flag bypasses native optical-eye visibility. Never enable it.
        put(p, "F22_MWS_NATIVE_REASON", 6);
        return;
    }
    if (!initialize_pool(api, object)) {
        put(p, "F22_MWS_NATIVE_REASON", 7);
        return;
    }
    // The common optical computation has no electrical gate. Our powered bus
    // owns scheduling; no native voltage or detection flags are fabricated.
    std::vector<Contact> found;
    unsigned max_hits{};
    std::size_t raw_count{};
    if (powered) {
        api.scan(reinterpret_cast<void *>(object));
        if (!collect(api, object, now, found, &max_hits) || !load(object + 216, raw_count)) {
            put(p, "F22_MWS_NATIVE_REASON", 5);
            return;
        }
    } else if (was_powered) {
        api.clear(reinterpret_cast<void *>(object));approach.reset();
        source_epoch = source_epoch%15999999+1;
    }
    approach.expire(now);unsigned threat_count{};
    for (auto& c : found) {
        c.threat = approach.observe(c.id,c.time,c.world,c.incarnation);
        const auto t = approach.diagnostic(c.id);
        c.priority = !c.threat ? 0 : t.decision == MawsThreat::Decision::Incoming ? 2 : 1;
        if (c.threat) ++threat_count;
    }
    std::sort(found.begin(),found.end(),[](const Contact& a,const Contact& b) {
        return a.priority != b.priority ? a.priority > b.priority : a.id < b.id;
    });
    was_powered = powered;
    put(p, "F22_MWS_NATIVE_REASON", 0);
    put(p, "F22_MWS_NATIVE_TIME", now);
    put(p, "F22_MWS_NATIVE_COUNT", count_value(found.size()));
    put(p, "F22_MWS_NATIVE_RAW_COUNT", count_value(raw_count));
    put(p, "F22_MWS_NATIVE_MAX_HITS", max_hits);
    put(p, "F22_MWS_NATIVE_THREAT_COUNT", threat_count);
    const auto diagnostic = found.empty() ? ApproachFilter::Track{} : approach.diagnostic(found.front().id);
    put(p, "F22_MWS_NATIVE_CANDIDATE", found.empty() ? 0 : found.front().id);
    put(p, "F22_MWS_NATIVE_DECISION", static_cast<unsigned>(diagnostic.decision));
    put(p, "F22_MWS_NATIVE_CLOSING_MPS", diagnostic.closing);
    put(p, "F22_MWS_NATIVE_CLOSEST_SECONDS", diagnostic.closest_time);
    put(p, "F22_MWS_NATIVE_MISS_M", diagnostic.miss);
    put(p, "F22_MWS_NATIVE_EVIDENCE_TIME", diagnostic.evidence_time);
    put(p, "F22_MWS_NATIVE_OVERFLOW", approach.overflow ? 1 : 0);
    publish_contacts(p, found);
    finish_publication(p,true);
}
} // namespace NativeMWS
