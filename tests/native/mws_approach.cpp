// Actual warning owner, with native-admitted optical measurements as the port.
#include "../../EFM/source/NativeMWS.cpp"
#include "weapon_parameter_port.h"
#include <iostream>
#include <chrono>

namespace {
NativeMWS::Polar bearing(double north, double up, double east) {
    return {std::atan2(east,north),std::atan2(up,std::hypot(north,east)),
        std::hypot(north,up,east)};
}
bool approaching(double north, double up, double east, double vn, double vu, double ve) {
    static NativeMWS::ApproachFilter filter;
    filter.reset();
    if (filter.observe(17,100,bearing(north,up,east))) return false;
    return filter.observe(17,100.15,bearing(north+vn*.15,up+vu*.15,east+ve*.15));
}
bool temporary_opening() {
    static MawsThreat::Core f;
    f.reset();
    f.observe(17,100,bearing(10000,0,0));
    if (!f.observe(17,100.15,bearing(9850,0,0))) return false;
    if (!f.observe(17,100.3,bearing(9900,0,0))) return false;
    if (f.diagnostic(17).decision != MawsThreat::Decision::ManeuverHold) return false;
    // Receipt/continued opening cannot renew the original approach evidence.
    for (unsigned i=1;i<=35;++i)
        f.observe(17,100.3+i*.15,bearing(9900+i*50,0,0));
    const auto t=f.diagnostic(17);
    return !t.threat && t.decision==MawsThreat::Decision::Uncertain && t.evidence_time==100.15;
}
bool passed_and_turnback() {
    static MawsThreat::Core f;
    f.reset();
    f.observe(17,100,bearing(1000,0,0));
    f.observe(17,100.15,bearing(850,0,0));
    if (!f.observe(17,100.3,bearing(-200,0,0))) return false;
    f.observe(17,100.45,bearing(-500,0,0));
    f.observe(17,100.6,bearing(-800,0,0));
    if (!f.observe(17,100.75,bearing(-1100,0,0))) return false;
    if (f.observe(17,100.95,bearing(-1500,0,0))) return false;
    if (f.diagnostic(17).decision!=MawsThreat::Decision::Passed) return false;
    if (f.observe(17,101.1,bearing(-1650,0,0))) return false;
    return f.observe(17,101.25,bearing(-1500,0,0));
}
bool sustained_divergence() {
    static MawsThreat::Core f;
    f.reset();
    f.observe(17,100,bearing(10000,0,0));
    f.observe(17,100.15,bearing(9850,0,0));
    for (unsigned i=1;i<=16;++i)
        f.observe(17,100.15+i*.15,{i*.06,0,9850+i*100.});
    return !f.diagnostic(17).threat && f.diagnostic(17).decision==MawsThreat::Decision::Diverging;
}
bool outgoing_and_identity() {
    static MawsThreat::Core f;
    f.reset();
    f.observe(17,100,bearing(1000,0,0),1);
    if (f.observe(17,100.15,bearing(1150,0,0),1)) return false;
    if (!f.observe(17,100.3,bearing(1000,0,0),1)) return false;
    f.observe(17,100.3,bearing(10,0,0),1); // Repeated stamp is not a new measurement.
    if (f.diagnostic(17).evidence_time!=100.3) return false;
    if (f.observe(17,100.45,bearing(850,0,0),2)) return false;
    if (f.diagnostic(17).decision!=MawsThreat::Decision::Measuring) return false;
    f.reset();
    for (unsigned id=1;id<=MawsThreat::capacity;++id) f.observe(id,100,bearing(1000,0,0));
    f.observe(10000,100,bearing(1000,0,0));
    if (!f.overflow || f.diagnostic(1).id!=1 || f.diagnostic(10000).id) return false;
    f.expire(102);
    return !f.overflow && !f.diagnostic(1).id;
}
bool publication_commit() {
    EDPARAM p;
    WeaponParameterPort::bind(p);
    NativeMWS::begin_publication(p);
    const auto pending=WeaponParameterPort::cells["F22_MWS_NATIVE_SEQUENCE"].value;
    if (static_cast<unsigned>(pending)%2!=1) return false;
    NativeMWS::finish_publication(p,true);
    if (WeaponParameterPort::cells["F22_MWS_NATIVE_SEQUENCE"].value!=pending+1) return false;
    if (WeaponParameterPort::cells["F22_MWS_NATIVE_READY"].value!=1) return false;
    NativeMWS::begin_publication(p);
    p.ed_param_api.pfn_ed_cockpit_update_parameter_with_number=nullptr;
    NativeMWS::put(p,"F22_MWS_NATIVE_TIME",100);
    NativeMWS::finish_publication(p,true);
    return static_cast<unsigned>(WeaponParameterPort::cells["F22_MWS_NATIVE_SEQUENCE"].value)%2==1;
}
bool contact_publication() {
    using namespace NativeMWS;
    reset();
    EDPARAM port;
    WeaponParameterPort::bind(port);
    std::vector<Contact> contacts;
    for (unsigned i = 1; i <= 16; ++i)
        contacts.push_back({i, 100., .01 * i, -.02 * i, {0, 0, 1000}, false, i, 0});
    begin_publication(port);
    publish_contacts(port, contacts);
    finish_publication(port, true);
    for (unsigned i = 1; i <= 16; ++i) {
        const auto prefix = std::string("F22_MWS_NATIVE_") + (i < 10 ? "0" : "") + std::to_string(i) + "_";
        const std::pair<const char*, double> expected[] = {
            {"VALID", 1}, {"SOURCE", double(i)}, {"TIME", 100}, {"AZ", .01 * i},
            {"EL", -.02 * i}, {"THREAT", 0}, {"DECISION", 0}, {"EVIDENCE_TIME", -100}};
        for (const auto& [field, value] : expected)
            if (WeaponParameterPort::cells.at(prefix + field).value != value) return false;
    }
    contacts.resize(1);
    approach.observe(1, 100, {0, 0, 1000}, 1);
    contacts[0].threat = approach.observe(1, 100.15, {0, 0, 850}, 1);
    contacts[0].time = 100.15;
    publish_contacts(port, contacts);
    if (!contacts[0].threat || WeaponParameterPort::cells.at("F22_MWS_NATIVE_01_THREAT").value != 1
        || WeaponParameterPort::cells.at("F22_MWS_NATIVE_01_EVIDENCE_TIME").value != 100.15
        || WeaponParameterPort::cells.at("F22_MWS_NATIVE_16_VALID").value != 0
        || WeaponParameterPort::cells.at("F22_MWS_NATIVE_16_SOURCE").value != 0) return false;
    contacts.clear();
    publish_contacts(port, contacts);
    return WeaponParameterPort::cells.at("F22_MWS_NATIVE_01_THREAT").value == 0
        && WeaponParameterPort::cells.at("F22_MWS_NATIVE_01_EVIDENCE_TIME").value == -100;
}
void publication_benchmark() {
    EDPARAM port;
    WeaponParameterPort::bind(port);
    NativeMWS::reset();
    std::vector<NativeMWS::Contact> contacts;
    for (const unsigned count : {0U, 16U}) {
        contacts.resize(count);
        for (unsigned i = 0; i < count; ++i) contacts[i].id = i + 1;
        NativeMWS::publish_contacts(port, contacts);
        std::array<double, 5> samples{};
        constexpr unsigned iterations = 10000;
        for (auto& sample : samples) {
            const auto start = std::chrono::steady_clock::now();
            for (unsigned i = 0; i < iterations; ++i)
                NativeMWS::publish_contacts(port, contacts);
            sample = std::chrono::duration<double, std::micro>(
                std::chrono::steady_clock::now() - start).count() / iterations;
        }
        std::sort(samples.begin(), samples.end());
        std::cout << "{\"contacts\":" << count << ",\"median_us\":" << samples[2] << "}\n";
    }
}
std::map<std::string, WeaponParameterPort::Cell> fresh_cells;
unsigned contact_lookups{};
bool missing_handle{};
void* fresh_handle(const char* name) {
    ++contact_lookups;
    return missing_handle ? nullptr : &fresh_cells[name];
}
bool publication_lifecycle() {
    using namespace NativeMWS;
    reset();
    EDPARAM port;
    WeaponParameterPort::bind(port);
    const std::vector<Contact> empty;
    publish_contacts(port, empty);
    port.invalidate();
    WeaponParameterPort::bind(port);
    port.ed_param_api.pfn_ed_cockpit_get_parameter_handle = fresh_handle;
    contact_lookups = 0;
    publish_contacts(port, empty);
    if (contact_lookups != 128 || fresh_cells.size() != 128) return false;
    contact_lookups = 0;
    publish_contacts(port, empty);
    if (contact_lookups != 0) return false;
    EDPARAM replacement;
    WeaponParameterPort::bind(replacement);
    replacement.ed_param_api.pfn_ed_cockpit_get_parameter_handle = fresh_handle;
    publish_contacts(replacement, empty);
    if (contact_lookups != 128) return false;
    reset();
    begin_publication(replacement);
    const double pending = fresh_cells.at("F22_MWS_NATIVE_SEQUENCE").value;
    missing_handle = true;
    publish_contacts(replacement, empty);
    finish_publication(replacement, true);
    if (fresh_cells.at("F22_MWS_NATIVE_SEQUENCE").value != pending || publication_ok) return false;
    missing_handle = false;
    begin_publication(replacement);
    contact_lookups = 0;
    publish_contacts(replacement, empty);
    finish_publication(replacement, true);
    if (contact_lookups != 128 || !publication_ok) return false;
    begin_publication(replacement);
    replacement.ed_param_api.pfn_ed_cockpit_update_parameter_with_number = nullptr;
    publish_contacts(replacement, empty);
    finish_publication(replacement, true);
    if (publication_ok) return false;
    reset();
    return true;
}
}
bool host_profiles_match() {
    using namespace NativeMWS;
    struct MockImage {
        IMAGE_DOS_HEADER dos{};
        IMAGE_NT_HEADERS64 pe{};
    } image;
    image.dos.e_magic = IMAGE_DOS_SIGNATURE;
    image.dos.e_lfanew = static_cast<LONG>(offsetof(MockImage,pe));
    image.pe.Signature = IMAGE_NT_SIGNATURE;
    image.pe.FileHeader.Machine = IMAGE_FILE_MACHINE_AMD64;
    image.pe.OptionalHeader.Magic = IMAGE_NT_OPTIONAL_HDR64_MAGIC;
    const auto base = reinterpret_cast<std::uintptr_t>(&image);
    image.pe.FileHeader.TimeDateStamp = 0x6ac12468;
    image.pe.OptionalHeader.SizeOfImage = 0x59a000;
    if (!host_profile(base)) return false;
    image.pe.FileHeader.TimeDateStamp = 0x6adbad09;
    image.pe.OptionalHeader.SizeOfImage = 0x68e000;
    if (!host_profile(base)) return false;
    image.pe.FileHeader.TimeDateStamp = 0x6afec04f;
    const auto* current = host_profile(base);
    if (!current || current->malloc_slot != 0x5384a0 || current->free_slot != 0x538490 ||
        current->contact_table != 0x556898 || current->contact_destructor != 0x423c20)
        return false;
    image.pe.OptionalHeader.SizeOfImage = 0x59a000;
    if (host_profile(base)) return false;
    image.pe.OptionalHeader.SizeOfImage = 0x68e000;
    image.pe.FileHeader.Machine = IMAGE_FILE_MACHINE_I386;
    return !host_profile(base) && !host_profile(0);
}
int main(int argc, char**) {
    if (!approaching(10000,0,0,-1000,0,0)) return 1;
    // A native-confirmed closing missile may still be climbing/turning.
    // Its current straight-line extrapolation need not intersect our aircraft.
    if (!approaching(20000,3000,0,-700,200,0)) {
        std::cerr<<"Confirmed approaching lofting missile suppressed by impact prediction\n";
        return 2;
    }
    if (approaching(1000,0,0,1000,0,0)) return 3; // Our outgoing missile.
    if (approaching(10000,0,0,0,0,0)) return 4;
    if (approaching(100000,0,0,-1000,0,0)) return 5; // Existing60s horizon.
    static NativeMWS::ApproachFilter filter;
    filter.observe(17,100,bearing(10000,0,0));
    filter.observe(17,100.15,bearing(9850,0,0));
    filter.expire(102);
    if (filter.observe(17,102,bearing(10000,0,0))) return 6;
    if (filter.observe(17,90,bearing(10000,0,0))) return 7;
    if (filter.observe(17,90.15,{0,0,-1})) return 8;
    if (filter.diagnostic(17).decision != NativeMWS::ApproachFilter::Decision::None) return 9;
    if (filter.observe(17,90.3,bearing(9000,0,0))) return 10;
    if (!temporary_opening()) return 11;
    if (!passed_and_turnback()) return 12;
    if (!sustained_divergence()) return 13;
    if (!outgoing_and_identity()) return 14;
    if (!publication_commit()) return 15;
    if (!contact_publication()) return 16;
    if (!publication_lifecycle()) return 17;
    if (!host_profiles_match()) return 18;
    if (argc > 1) publication_benchmark();
    std::cout<<"MAWS owner: approach, maneuver hold/expiry, pass/divergence/turnback, identity/reset/capacity and publication pass\n";
}
