// GPL-3.0-or-later. Offline parameter-port harness; never linked into the aircraft DLL.
#include "../EFM/source/TacticalSystem.h"
#include <chrono>
#include <memory>
#include <string>
#include <unordered_map>
#include <vector>

namespace {
struct Parameter {
    std::string name, text;
    double value{};
    bool numeric = true;
};
struct Context {
    Tactical::System system;
    std::unordered_map<std::string, std::unique_ptr<Parameter>> parameters;
    std::vector<Parameter *> ordered;
    std::string failed_read, failed_write, torn_at, torn_marker;
    std::uint64_t reads{}, writes{}, resolves{};
    static void *resolve(void *data, const char *name) {
        auto &c = *static_cast<Context *>(data);
        ++c.resolves;
        auto &p = c.parameters[name];
        if (!p) {
            p = std::make_unique<Parameter>();
            p->name = name;
            c.ordered.push_back(p.get());
        }
        return p.get();
    }
    static bool read(void *data, void *handle, double &value) {
        auto &c = *static_cast<Context *>(data);
        const auto &p = *static_cast<Parameter *>(handle);
        ++c.reads;
        if (p.name == c.failed_read || !p.numeric)
            return false;
        value = p.value;
        if (p.name == c.torn_at) {
            auto *marker = static_cast<Parameter *>(resolve(data, c.torn_marker.c_str()));
            marker->value += 2;
            c.torn_at.clear();
        }
        return true;
    }
    static bool write(void *data, void *handle, double value) {
        auto &c = *static_cast<Context *>(data);
        auto &p = *static_cast<Parameter *>(handle);
        if (p.name == c.failed_write)
            return false;
        ++c.writes;
        p.value = value;
        p.numeric = true;
        return true;
    }
    static bool text(void *, void *handle, char *output, unsigned size) {
        const auto &p = *static_cast<Parameter *>(handle);
        if (p.numeric || !size)
            return false;
        const auto count = std::min(std::size_t(size - 1), p.text.size());
        std::copy_n(p.text.data(), count, output);
        output[count] = 0;
        return true;
    }
    Context() {
        system.bind({this, resolve, read, write, text});
    }
};
} // namespace
#define TEST_EXPORT extern "C" __declspec(dllexport)
TEST_EXPORT void *tactical_create() {
    return new Context;
}
TEST_EXPORT void tactical_destroy(void *p) {
    delete static_cast<Context *>(p);
}
TEST_EXPORT void tactical_set(void *p, const char *name, double value) {
    auto *v = static_cast<Parameter *>(Context::resolve(p, name));
    v->value = value;
    v->numeric = true;
}
TEST_EXPORT void tactical_text(void *p, const char *name, const char *value) {
    auto *v = static_cast<Parameter *>(Context::resolve(p, name));
    v->text = value;
    v->numeric = false;
}
TEST_EXPORT double tactical_get(void *p, const char *name) {
    return static_cast<Parameter *>(Context::resolve(p, name))->value;
}
TEST_EXPORT int tactical_update(void *p, double now) {
    return static_cast<Context *>(p)->system.update(now) ? 1 : 0;
}
TEST_EXPORT void tactical_command(void *p, int command) {
    static_cast<Context *>(p)->system.command(command);
}
TEST_EXPORT void tactical_fault(void *p, const char *read, const char *write) {
    auto &c = *static_cast<Context *>(p);
    c.failed_read = read;
    c.failed_write = write;
}
TEST_EXPORT void tactical_torn(void *p, const char *field, const char *marker) {
    auto &c = *static_cast<Context *>(p);
    c.torn_at = field;
    c.torn_marker = marker;
}
TEST_EXPORT unsigned tactical_count(void *p) {
    return static_cast<unsigned>(static_cast<Context *>(p)->ordered.size());
}
TEST_EXPORT const char *tactical_name(void *p, unsigned index) {
    return static_cast<Context *>(p)->ordered.at(index)->name.c_str();
}
TEST_EXPORT unsigned tactical_tracks(void *p) {
    return static_cast<Context *>(p)->system.result().count;
}
TEST_EXPORT unsigned tactical_source(void *p, unsigned track, unsigned sensor) {
    const auto &r = static_cast<Context *>(p)->system.result();
    const auto *o = Tactical::observation(r, r.tracks.at(track), static_cast<Tactical::Sensor>(sensor));
    return o ? o->key.source : 0;
}
TEST_EXPORT double tactical_measure(void *p, unsigned iterations) {
    auto &c = *static_cast<Context *>(p);
    const auto parameter = [p](const std::string &name) {
        return static_cast<Parameter *>(Context::resolve(p, name.c_str()));
    };
    auto *sequence = parameter("F22_TACTICAL_INPUT_SEQUENCE");
    auto *time = parameter("F22_TACTICAL_INPUT_TIME");
    auto *radar_seq = parameter("F22_RADAR_TACTICAL_SEQUENCE");
    auto *radar_time = parameter("F22_RADAR_TACTICAL_TIME");
    auto *dl_seq = parameter("F22_DL_RX_SEQUENCE");
    auto *dl_time = parameter("F22_DL_RX_TIME");
    const unsigned count = static_cast<unsigned>(parameter("F22_DL_RX_COUNT")->value);
    struct Sample {
        Parameter *n{}, *e{}, *az{}, *range{}, *measured{}, *dn{}, *de{}, *dt{}, *received{}, *raz{}, *wn{}, *we{},
            *ot{};
    };
    std::array<Sample, 64> slots{};
    for (unsigned j = 0; j < count; ++j) {
        const auto r = Tactical::slot_name("F22_RADAR_TACTICAL_", j), d = Tactical::slot_name("F22_DL_RX_", j),
                   f = Tactical::slot_name("F22_TACTICAL_INPUT_RF_", j);
        auto &s = slots[j];
        s.n = parameter(r + "N");
        s.e = parameter(r + "E");
        s.az = parameter(r + "AZ");
        s.range = parameter(r + "RANGE");
        s.measured = parameter(r + "MEASURED_RANGE");
        s.dn = parameter(d + "N");
        s.de = parameter(d + "E");
        s.dt = parameter(d + "TIME");
        s.received = parameter(d + "RECEIVE_TIME");
        if (j < 16) {
            s.raz = parameter(f + "AZ");
            s.wn = parameter(f + "WN");
            s.we = parameter(f + "WE");
            s.ot = parameter(f + "OT");
        }
    }
    struct Optical {
        Parameter *sequence{}, *time{};
        std::array<Parameter *, 16> sample_time{};
    };
    std::array<Optical, 2> optical{};
    optical[0].sequence = parameter("F22_MWS_PUBLISH_SEQUENCE");
    optical[0].time = parameter("F22_MWS_PUBLISH_TIME");
    optical[1].sequence = parameter("F22_IRST_SEQ");
    optical[1].time = parameter("F22_IRST_TIME");
    for (unsigned j = 0; j < 16; ++j)
        optical[1].sample_time[j] = parameter(Tactical::slot_name("F22_IRST_", j) + "TIME");
    const double stamp = time->value;
    c.reads = c.writes = c.resolves = 0;
    const auto start = std::chrono::steady_clock::now();
    for (unsigned i = 0; i < iterations; ++i) {
        sequence->value = std::fmod(sequence->value, 15999998) + 2;
        time->value = stamp + (i + 1) * .05;
        radar_seq->value += 2;
        dl_seq->value += 2;
        radar_time->value = dl_time->value = time->value;
        for (auto &sensor : optical) {
            sensor.sequence->value += 2;
            sensor.time->value = time->value;
            for (auto *sample : sensor.sample_time)
                if (sample)
                    sample->value = time->value;
        }
        for (unsigned j = 0; j < count; ++j) {
            auto &s = slots[j];
            const double n = 20000 + (j + 1) * 2000 + (i + 1) * 5,
                         e = (j + 1) * 2000 + std::sin((i + 1) * .05 + j + 1) * 100, az = std::atan2(e, n);
            s.n->value = s.dn->value = n;
            s.e->value = s.de->value = e;
            s.az->value = az;
            s.range->value = s.measured->value = std::hypot(n, e);
            s.dt->value = s.received->value = time->value;
            if (j < 16) {
                s.raz->value = az;
                s.wn->value = std::cos(az);
                s.we->value = std::sin(az);
                s.ot->value = time->value;
            }
        }
        c.system.update(time->value);
    }
    return std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count() / iterations;
}
TEST_EXPORT std::uint64_t tactical_counter(void *p, unsigned kind) {
    auto &c = *static_cast<Context *>(p);
    return kind == 0 ? c.reads : kind == 1 ? c.writes : c.resolves;
}
TEST_EXPORT void tactical_score(const double *left, const double *right, double *output) {
    using namespace Tactical;
    // Per-call independent state; differential scores cannot inherit a prior pair.
    auto fusion = std::make_unique<Fusion>();
    auto storage = std::make_unique<Frame>();
    auto &f = *storage;
    f.powered = f.infrared_ready = true;
    f.time = 100;
    for (auto &b : f.batches) {
        b.valid = true;
        b.sequence = 2;
        b.time = 100;
        b.epoch = 1;
    }
    for (const auto *input : {left, right}) {
        Observation o;
        o.key = {static_cast<Sensor>(unsigned(input[0])),
                 unsigned(input[1]),
                 unsigned(input[2]),
                 unsigned(input[3]),
                 unsigned(input[4]),
                 input[5] == 1};
        o.time = input[6];
        o.received = input[7];
        o.position = {input[8], input[9], input[10]};
        o.velocity = {input[11], input[12], input[13]};
        o.az = input[14];
        o.el = input[15];
        o.velocity_valid = input[16] == 1;
        o.position_sigma = input[17];
        o.velocity_sigma = input[18];
        o.observation_known = input[19] == 1;
        o.friendly = input[20] == 1;
        o.general = int(input[21]);
        o.world = {input[22], input[23], input[24]};
        o.origin = {input[25], input[26], input[27]};
        o.origin_time = input[28];
        o.signal = 1;
        auto &b = f.batches[o.key.sensor];
        b.contacts[b.count++] = o;
    }
    const auto &result = fusion->update(f);
    output[5] = result.observations_count;
    if (result.observations_count != 2)
        return;
    const auto score = fusion->score(0, 1, 100);
    output[0] = score.present;
    output[1] = score.ranked;
    output[2] = score.veto;
    output[3] = score.confirm;
    output[4] = score.value;
}
