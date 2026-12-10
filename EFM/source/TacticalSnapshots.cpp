// GPL-3.0-or-later. Existing wire schemas and source admission limits, in native code.
#include "TacticalSnapshots.h"
#include "IRSTCore.h"
#include <cctype>
#include <cstdio>
#include <cstring>
namespace Tactical {
namespace {
bool integer(double v, double lo, double hi) noexcept {
    return finite(v, 1e12) && v >= lo && v <= hi && std::floor(v) == v;
}
bool flag(double v) noexcept {
    return v == 0 || v == 1;
}
std::uint32_t id(double v) noexcept {
    return integer(v, 1, 4294967295.0) ? static_cast<std::uint32_t>(v) : 0;
}
bool recent(double now, double stamp, double ahead, double life) noexcept {
    return finite(stamp, 1e12) && stamp >= 0 && now - stamp >= -ahead && now - stamp <= life;
}
Vec body(const Ownship &o, Vec world) noexcept {
    return {o.axes[0].dot(world), o.axes[1].dot(world), o.axes[2].dot(world)};
}
} // namespace
std::string slot_name(const char *prefix, unsigned slot) {
    char suffix[16]{};
    std::snprintf(suffix, sizeof(suffix), "%02u_", slot + 1);
    return std::string(prefix) + suffix;
}
int label_code(const char *name) noexcept {
    char compact[64]{};
    unsigned n = 0;
    for (unsigned i = 0; name[i] && i < 63; ++i) {
        const unsigned char c = static_cast<unsigned char>(name[i]);
        if (std::isalnum(c) && n < 63)
            compact[n++] = static_cast<char>(std::toupper(c));
    }
    if (std::strcmp(compact, "S") == 0 || std::strstr(compact, "EWR"))
        return 105;
    struct Label {
        const char *prefix;
        int code;
    };
    constexpr Label labels[] = {{"MIG29", 29},   {"MIG23", 23}, {"MIG31", 31}, {"MIG25", 25},    {"SU27", 29},
                                {"SU33", 29},    {"SU30", 30},  {"SU34", 34},  {"F15", 15},      {"F16", 16},
                                {"FA18", 18},    {"F18", 18},   {"F14", 14},   {"F22", 22},      {"M2000", 102},
                                {"MIRAGE", 102}, {"E3", 103},   {"A50", 50},   {"PATRIOT", 104}, {"S300", 10},
                                {"BUK", 11},     {"KUB", 6},    {"TOR9", 15},  {"OSA", 8}};
    // "TOR9" is the Tor 9A331; a bare "TOR" prefix also matched TORNADO (09-M2).
    if (std::strcmp(compact, "J11A") == 0)
        return 29;
    for (const auto &label : labels)
        if (std::strncmp(compact, label.prefix, std::strlen(label.prefix)) == 0)
            return label.code;
    if (n >= 1 && n <= 2 && std::isdigit(static_cast<unsigned char>(compact[0])) &&
        (n == 1 || std::isdigit(static_cast<unsigned char>(compact[1]))))
        return n == 1 ? compact[0] - '0' : (compact[0] - '0') * 10 + compact[1] - '0';
    return std::strcmp(compact, "M") == 0 ? 101 : 100;
}
bool Snapshots::bind(const Ports &p) {
    bool ok = input.bind(p, "F22_TACTICAL_INPUT_") && controls.bind(p, "");
    ok = radar_header_.bind(p, "F22_RADAR_TACTICAL_") && ok;
    ok = dl_header_.bind(p, "F22_DL_RX_") && ok;
    ok = mws_header_.bind(p, "F22_MWS_") && ok;
    ok = ir_header_.bind(p, "F22_IRST_") && ok;
    for (unsigned i = 0; i < 64; ++i) {
        ok = radar_[i].bind(p, slot_name("F22_RADAR_TACTICAL_", i)) && ok;
        ok = dl_[i].bind(p, slot_name("F22_DL_RX_", i)) && ok;
    }
    for (unsigned i = 0; i < 16; ++i) {
        ok = rf_[i].bind(p, slot_name("F22_TACTICAL_INPUT_RF_", i)) && ok;
        ok = mws_[i].bind(p, slot_name("F22_MWS_", i)) && ok;
        ok = ir_[i].bind(p, slot_name("F22_IRST_", i)) && ok;
    }
    for (unsigned i = 0; i < 32; ++i)
        ok = routes[i].bind(p, slot_name("F22_NAV_ROUTE_", i)) && ok;
    for (unsigned i = 0; i < 24; ++i)
        ok = scope[i].bind(p, slot_name("F22_SCOPE_", i)) && ok;
    reset();
    return ok;
}
void Snapshots::reset() noexcept {
    records_count_ = 0;
    dl_seen_ = dl_received_ = clock_ = absent;
    dl_epoch_ = 0;
}
void Snapshots::pose() noexcept {
    using I = Ingress;
    own.position = {input.get(I::N), input.get(I::U), input.get(I::E)};
    own.position_valid = input.get(I::POSITION_VALID) == 1 && own.position.valid();
    own.heading = input.get(I::HEADING);
    const double pitch = input.get(I::PITCH), roll = input.get(I::ROLL);
    own.pose_valid =
        input.get(I::POSE_VALID) == 1 && finite(own.heading, 1e12) && finite(pitch, 1e12) && finite(roll, 1e12);
    if (!own.pose_valid) {
        own.heading = 0;
        return;
    }
    const double ch = std::cos(own.heading), sh = std::sin(own.heading), cp = std::cos(pitch), sp = std::sin(pitch),
                 cr = std::cos(roll), sr = std::sin(roll);
    own.axes = {Vec{cp * ch, sp, cp * sh}, Vec{-sp * cr * ch - sr * sh, cp * cr, -sp * cr * sh + sr * ch},
                Vec{sp * sr * ch - cr * sh, -cp * sr, sp * sr * sh + cr * ch}};
}
bool Snapshots::rf(double now, unsigned count) noexcept {
    using I = RFInput;
    auto &b = frame.batches[RF];
    b.count = 0;
    b.valid = true;
    b.time = now;
    b.sequence = own.sequence;
    b.epoch = own.generation;
    for (unsigned i = 0; i < count; ++i) {
        const auto &p = rf_[i];
        Observation o;
        o.key = {RF, id(p.get(I::SOURCE)), own.generation};
        const double age = p.get(I::AGE);
        o.time = now - age;
        o.az = p.get(I::AZ);
        o.el = p.get(I::EL);
        const double signal = p.get(I::SIGNAL), general = p.get(I::GENERAL), label = p.get(I::LABEL);
        if (!integer(signal, 1, 3) || !integer(general, 0, 4) || !integer(label, 0, 107) || !finite(age, 1e12))
            continue;
        o.signal = int(signal);
        o.general = int(general);
        o.label = int(label);
        const double geo_status = p.get(I::GEO_STATUS);
        o.geo_status = integer(geo_status, 1, 4) ? int(geo_status) : 0;
        o.power = p.get(I::POWER_VALID) == 1 ? p.get(I::POWER) : absent;
        if (!finite(o.power, 1e12) || o.power < 0 || o.power > 1)
            o.power = absent;
        o.friendly = p.get(I::FRIENDLY) == 1;
        o.hostile = p.get(I::HOSTILE) == 1;
        o.identity_time = p.get(I::IDENTITY_KNOWN) == 1 ? p.get(I::IDENTITY_TIME) : absent;
        o.hostile_time = p.get(I::HOSTILE_KNOWN) == 1 ? p.get(I::HOSTILE_TIME) : absent;
        if (p.get(I::WORLD_VALID) == 1) {
            Vec w{p.get(I::WN), p.get(I::WU), p.get(I::WE)};
            if (w.valid() && std::abs(w.norm2() - 1) <= .005)
                o.world = w;
        }
        if (p.get(I::ORIGIN_VALID) == 1) {
            const Vec origin{p.get(I::ON), p.get(I::OU), p.get(I::OE)};
            const double stamp = p.get(I::OT);
            if (origin.valid() && finite(stamp, 1e12) && std::abs(stamp - o.time) <= .1) {
                o.origin = origin;
                o.origin_time = stamp;
            }
        }
        if (o.general == 2 && o.world.valid() && p.get(I::GEO_VALID) == 1) {
            auto &fix = o.fix;
            fix.position = {p.get(I::GEO_N), p.get(I::GEO_U), p.get(I::GEO_E)};
            fix.time = p.get(I::GEO_TIME);
            fix.radius = p.get(I::GEO_RADIUS);
            fix.samples = p.get(I::GEO_SAMPLES);
            fix.expiry = p.get(I::GEO_EXPIRY);
            fix.radius_time = now;
            fix.growth = p.get(I::GEO_GROWTH);
            fix.valid = fix.position.valid() && finite(fix.time) && now - fix.time >= -.01 && now <= fix.expiry &&
                        finite(fix.radius) && fix.radius > 0 && fix.radius <= 10000 && finite(fix.samples) &&
                        (fix.growth == 0 || fix.growth == 30);
        }
        b.contacts[b.count++] = o;
    }
    return true;
}
void Snapshots::radar(double now) noexcept {
    using H = RadarHeader;
    using I = RadarInput;
    auto &b = frame.batches[Radar];
    b.valid = false;
    b.count = 0;
    const double sequence = radar_header_.get(H::SEQUENCE), epoch = radar_header_.get(H::SOURCE_EPOCH),
                 stamp = radar_header_.get(H::TIME);
    if (!integer(sequence, 2, 16777214) || std::fmod(sequence, 2) != 0 || radar_header_.get(H::SCHEMA) != 1 ||
        !integer(epoch, 1, 16777215) || !recent(now, stamp, .05, .25))
        return;
    constexpr unsigned flags[] = {I::POSITION_VALID, I::VELOCITY_VALID, I::ASSOCIATION_VALID, I::SELECTED,
                                  I::IDENTITY_KNOWN, I::FRIENDLY,       I::HOSTILE,           I::COALITION_KNOWN};
    for (const auto &p : radar_) {
        const double valid = p.get(I::VALID);
        if (valid == 0)
            continue;
        if (valid != 1)
            return;
        std::array<double, I::TYPE_NAME> v{};
        for (unsigned j = 1; j < I::TYPE_NAME; ++j) {
            v[j] = p.get(j);
            if (!finite(v[j], 1e12))
                return;
        }
        for (auto f : flags)
            if (!flag(v[f]))
                return;
        if (!id(v[I::SOURCE]) || !integer(v[I::MEASUREMENT_SOURCE], 0, 2) || v[I::AGE] < 0 || v[I::AGE] > 20 ||
            stamp < v[I::AGE] || std::abs(v[I::AZ]) > 2 * pi + .001 || std::abs(v[I::EL]) > pi / 2 + .001 ||
            (v[I::POSITION_VALID] == 1 &&
             (std::abs(v[I::N]) > 3e7 || std::abs(v[I::U]) > 1e5 || std::abs(v[I::E]) > 3e7)) ||
            (v[I::VELOCITY_VALID] == 1 &&
             (v[I::ASSOCIATION_VALID] != 1 || Vec{v[I::VN], v[I::VU], v[I::VE]}.norm2() > 1500 * 1500)) ||
            (v[I::IDENTITY_KNOWN] == 1 && (v[I::IDENTITY_TIME] < 0 || v[I::IDENTITY_TIME] > stamp)))
            return;
        Observation o;
        o.key = {Radar, id(v[I::SOURCE]), id(epoch)};
        o.time = stamp - v[I::AGE];
        o.az = v[I::AZ];
        o.el = v[I::EL];
        o.position = {v[I::POSITION_VALID] == 1 ? v[I::N] : absent, v[I::U], v[I::E]};
        o.velocity = {v[I::VN], v[I::VU], v[I::VE]};
        o.range = v[I::RANGE] >= 40 ? v[I::RANGE] : absent;
        o.measured_range = v[I::MEASURED_RANGE] >= 40 ? v[I::MEASURED_RANGE] : absent;
        o.position_sigma = v[I::POSITION_SIGMA_M];
        o.velocity_sigma = v[I::VELOCITY_SIGMA_MPS];
        o.measurement = int(v[I::MEASUREMENT_SOURCE]);
        o.velocity_valid = v[I::VELOCITY_VALID] == 1;
        o.association_valid = v[I::ASSOCIATION_VALID] == 1;
        o.coalition_known = v[I::COALITION_KNOWN] == 1;
        o.coalition = int(v[I::COALITION_AFFILIATION]);
        o.selected = v[I::SELECTED] == 1;
        o.identity_known = v[I::IDENTITY_KNOWN] == 1;
        o.identity_time = o.identity_known ? v[I::IDENTITY_TIME] : absent;
        o.friendly = v[I::FRIENDLY] == 1;
        o.hostile = v[I::HOSTILE] == 1;
        char name[64]{};
        if (p.text(I::TYPE_NAME, name, sizeof(name)))
            o.label = label_code(name);
        b.contacts[b.count++] = o;
    }
    b.valid = sequence == radar_header_.get(H::SEQUENCE) && epoch == radar_header_.get(H::SOURCE_EPOCH);
    b.sequence = sequence;
    b.epoch = id(epoch);
    b.time = stamp;
}
bool Snapshots::donor(unsigned index, double stamp, std::uint32_t epoch, double own_id, Observation &o) noexcept {
    using I = DatalinkInput;
    const auto &p = dl_[index];
    std::array<double, I::TYPE_NAME> v{};
    for (unsigned j = 0; j <= I::OBSERVATION_KNOWN; ++j)
        v[j] = p.get(j);
    v[I::OBSERVATION_TIME] = v[I::OBSERVATION_KNOWN] == 1 ? p.get(I::OBSERVATION_TIME) : absent;
    v[I::RECEIVE_TIME] = p.get(I::RECEIVE_TIME);
    const double time = v[I::TIME], received = v[I::RECEIVE_TIME];
    if (!id(v[I::SOURCE]) || !id(v[I::REPORTER]) || v[I::SOURCE] == own_id || v[I::LINK] != 2 || !finite(time) ||
        !finite(received) || time < 0 || received < 0 || !flag(v[I::OBSERVATION_KNOWN]) || time > received + .05 ||
        received > stamp + .05 ||
        (v[I::OBSERVATION_KNOWN] == 1 &&
         (!finite(v[I::OBSERVATION_TIME]) || std::abs(time - v[I::OBSERVATION_TIME]) > .05)) ||
        stamp - time < -.05 || stamp - time > 26 ||
        (v[I::AFFILIATION] != -1 && v[I::AFFILIATION] != 0 && v[I::AFFILIATION] != 1) || !flag(v[I::FLIGHT]) ||
        !flag(v[I::PPLI]) || (v[I::FLIGHT] == 1 && (v[I::PPLI] != 1 || v[I::AFFILIATION] != 1)) ||
        (v[I::PPLI] == 1 && (v[I::SOURCE] != v[I::REPORTER] || v[I::AFFILIATION] != 1)))
        return false;
    o = {};
    o.key = {Datalink, id(v[I::SOURCE]), epoch, id(v[I::REPORTER]), 2, v[I::PPLI] == 1};
    o.position = {v[I::N], v[I::U], v[I::E]};
    o.velocity = {v[I::VN], v[I::VU], v[I::VE]};
    if (!o.position.valid() || !o.velocity.valid() || o.velocity.norm2() > 1500 * 1500)
        return false;
    o.velocity_valid = true; // Datalink schema requires validated motion.
    o.time = time;
    o.received = received;
    o.observation_known = v[I::OBSERVATION_KNOWN] == 1;
    o.friendly = v[I::AFFILIATION] == 1;
    o.hostile = v[I::AFFILIATION] == 0;
    o.flight = v[I::FLIGHT] == 1;
    if (p.get(I::DISPLAY_SCHEMA) == 1) {
        const double side = p.get(I::DISPLAY_AFFILIATION);
        o.display = (side == 0 || side == 1) ? int(side) : -1;
        o.display_flight = side == 1 && p.get(I::DISPLAY_FLIGHT) == 1;
        char name[64]{};
        if (p.text(I::TYPE_NAME, name, sizeof(name))) {
            bool valid = name[0] != 0;
            for (unsigned j = 0; name[j] && j < 63; ++j) {
                const auto c = static_cast<unsigned char>(name[j]);
                valid = valid && (std::isalnum(c) || c == ' ' || c == '-' || c == '_' || c == '.');
            }
            if (valid)
                o.label = label_code(name);
        }
    }
    return true;
}
void Snapshots::datalink(double now) noexcept {
    using H = DatalinkHeader;
    auto &b = frame.batches[Datalink];
    b.count = 0;
    b.valid = true;
    b.time = now;
    b.sequence = own.sequence;
    if (!frame.powered || (finite(clock_) && now < clock_)) {
        reset();
        return;
    }
    clock_ = now;
    const double seq = dl_header_.get(H::SEQUENCE), epoch = dl_header_.get(H::EPOCH),
                 schema = dl_header_.get(H::SCHEMA), own_id = dl_header_.get(H::OWN), stamp = dl_header_.get(H::TIME),
                 count = dl_header_.get(H::COUNT);
    if (id(epoch) != dl_epoch_) {
        records_count_ = 0;
        dl_seen_ = dl_received_ = absent;
        dl_epoch_ = id(epoch);
    }
    b.epoch = dl_epoch_;
    if (integer(seq, 1, 1e12 - 1) && id(epoch) && schema == 2 && seq != dl_seen_ && recent(now, stamp, .05, 1.5) &&
        (!finite(dl_received_) || stamp >= dl_received_) && id(own_id) && integer(count, 0, 64)) {
        bool valid = true;
        unsigned accepted = 0;
        for (unsigned i = 0; i < unsigned(count); ++i) {
            Observation o;
            if (!donor(i, stamp, dl_epoch_, own_id, o)) {
                valid = false;
                break;
            }
            unsigned j = 0;
            while (j < accepted && !(working_[j].key == o.key))
                ++j;
            if (j == accepted)
                working_[accepted++] = o;
            else if (working_[j].time < o.time)
                working_[j] = o;
        }
        if (valid && seq == dl_header_.get(H::SEQUENCE) && epoch == dl_header_.get(H::EPOCH) &&
            schema == dl_header_.get(H::SCHEMA) && own_id == dl_header_.get(H::OWN) &&
            stamp == dl_header_.get(H::TIME) && count == dl_header_.get(H::COUNT)) {
            records_ = working_;
            records_count_ = accepted;
            dl_seen_ = seq;
            dl_received_ = stamp;
        }
    }
    if (!own.pose_valid || !own.position_valid)
        return;
    unsigned kept = 0;
    for (unsigned i = 0; i < records_count_; ++i) {
        auto o = records_[i];
        const auto q = donor_position(o, now);
        if (!q.valid)
            continue;
        records_[kept++] = o;
        const auto relative = body(own, q.value - own.position);
        o.az = std::atan2(relative.e, relative.n);
        o.el = std::atan2(relative.u, std::hypot(relative.n, relative.e));
        b.contacts[b.count++] = o;
    }
    records_count_ = kept;
}
void Snapshots::warning(double now) noexcept {
    using H = MWSHeader;
    using I = MWSInput;
    auto &b = frame.batches[MWS];
    b.valid = false;
    b.count = 0;
    const double seq = mws_header_.get(H::PUBLISH_SEQUENCE), epoch = mws_header_.get(H::EPOCH),
                 stamp = mws_header_.get(H::PUBLISH_TIME);
    if (!integer(seq, 2, 16000000) || std::fmod(seq, 2) != 0 || !id(epoch) || mws_header_.get(H::PUBLISH_SCHEMA) != 1 ||
        !recent(now, stamp, .01, .25))
        return;
    for (const auto &p : mws_)
        if (p.get(I::VALID) == 1) {
            Observation o;
            o.key = {MWS, id(p.get(I::SOURCE)), id(epoch)};
            o.time = stamp - p.get(I::AGE);
            o.az = p.get(I::AZ);
            o.el = p.get(I::EL);
            b.contacts[b.count++] = o;
        }
    b.valid = seq == mws_header_.get(H::PUBLISH_SEQUENCE) && epoch == mws_header_.get(H::EPOCH) &&
              stamp == mws_header_.get(H::PUBLISH_TIME);
    b.sequence = seq;
    b.epoch = id(epoch);
    b.time = stamp;
}
void Snapshots::infrared(double now) noexcept {
    using H = IRSTHeader;
    using I = IRSTInput;
    auto &b = frame.batches[IRST];
    b.valid = false;
    b.count = 0;
    frame.infrared_ready = false;
    const double seq = ir_header_.get(H::SEQ), stamp = ir_header_.get(H::TIME), epoch = ir_header_.get(H::EPOCH);
    if (!integer(seq, 2, 16000000) || std::fmod(seq, 2) != 0 || !recent(now, stamp, .01, IRSTCore::header_age) || !id(epoch) ||
        ir_header_.get(H::READY) != 1 || !std::isfinite(ir_header_.get(H::SCAN_AZ)) ||
        !std::isfinite(ir_header_.get(H::SCAN_EL)))
        return;
    for (const auto &p : ir_) {
        const double source = p.get(I::ID), time = p.get(I::TIME), az = p.get(I::AZ), el = p.get(I::EL);
        if (p.get(I::VALID) != 1 || !id(source) || !recent(now, time, .01, IRSTCore::contact_lifetime) || time > stamp + .01 ||
            !std::isfinite(az) || std::abs(az) > IRSTCore::az_limit || !std::isfinite(el) || el < IRSTCore::el_min ||
            el > IRSTCore::el_max)
            continue;
        Observation o;
        o.key = {IRST, id(source), id(epoch)};
        o.time = time;
        o.az = az;
        o.el = el;
        b.contacts[b.count++] = o;
    }
    b.valid = seq == ir_header_.get(H::SEQ) && epoch == ir_header_.get(H::EPOCH) && stamp == ir_header_.get(H::TIME);
    b.sequence = seq;
    b.epoch = id(epoch);
    b.time = stamp;
    frame.infrared_ready = b.valid;
}
bool Snapshots::read(double host_time) noexcept {
    using I = Ingress;
    const double seq = input.get(I::SEQUENCE), stamp = input.get(I::TIME), generation = input.get(I::GENERATION),
                 count = input.get(I::RF_COUNT);
    if (input.get(I::SCHEMA) != 1 || !integer(seq, 2, 16000000) || std::fmod(seq, 2) != 0 || !id(generation) ||
        !recent(host_time, stamp, .05, .25) || !integer(count, 0, 16))
        return false;
    if (own.generation != id(generation))
        reset();
    own.sequence = seq;
    own.generation = id(generation);
    own.nav = input.get(I::NAV) == 1;
    own.passive = input.get(I::PASSIVE) == 1;
    own.critical = input.get(I::CRITICAL) == 1;
    frame.time = stamp;
    frame.powered = input.get(I::POWER) == 1;
    pose();
    rf(stamp, unsigned(count));
    radar(stamp);
    datalink(stamp);
    warning(stamp);
    infrared(stamp);
    return seq == input.get(I::SEQUENCE) && generation == input.get(I::GENERATION) && stamp == input.get(I::TIME);
}
} // namespace Tactical
