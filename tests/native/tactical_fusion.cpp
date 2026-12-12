// GPL-3.0-or-later. Independent identity, timing, ambiguity and bounded-work requirements.
#include "../../EFM/source/TacticalFusion.h"
#include <cstdlib>
#include <iostream>
#include <limits>
#include <memory>
#include <new>
#include <stdexcept>

namespace {
std::size_t allocations{};
}
_Use_decl_annotations_ void *operator new(std::size_t bytes) {
    ++allocations;
    if (void *memory = std::malloc(bytes))
        return memory;
    throw std::bad_alloc();
}
void operator delete(void *memory) noexcept {
    std::free(memory);
}
void operator delete(void *memory, std::size_t) noexcept {
    std::free(memory);
}
namespace {
using namespace Tactical;
unsigned checks{};
void require(bool value, const char *message) {
    ++checks;
    if (!value)
        throw std::runtime_error(message);
}
Observation radar(unsigned source, double n, double e, double time = 100) {
    Observation o;
    o.key = {Radar, source, 1};
    o.position = {n, 0, e};
    o.velocity = {100, 0, 0};
    o.time = time;
    o.az = std::atan2(e, n);
    o.el = 0;
    o.velocity_valid = o.association_valid = true;
    o.position_sigma = 5;
    o.velocity_sigma = 2;
    o.range = o.measured_range = std::hypot(n, e);
    return o;
}
Observation donor(unsigned source, unsigned reporter, double n, double e, double time = 100) {
    auto o = radar(source, n, e, time);
    o.key = {Datalink, source, 1, reporter, 2, false};
    o.received = time;
    o.observation_known = false;
    return o;
}
Observation emitter(unsigned source, double az, double time = 100) {
    Observation o;
    o.key = {RF, source, 1};
    o.time = time;
    o.az = az;
    o.signal = 1;
    o.general = 1;
    o.world = {std::cos(az), 0, std::sin(az)};
    o.origin = {0, 0, 0};
    o.origin_time = time;
    o.power = .5;
    return o;
}
std::unique_ptr<Frame> frame(double now = 100) {
    auto storage = std::make_unique<Frame>();
    auto &f = *storage;
    f.time = now;
    f.powered = f.infrared_ready = true;
    for (auto &b : f.batches) {
        b.valid = true;
        b.sequence = now * 20;
        b.time = now;
        b.epoch = 1;
    }
    return storage;
}
void add(Frame &f, const Observation &o) {
    auto &b = f.batches[o.key.sensor];
    b.contacts[b.count++] = o;
}
void matching() {
    auto owner = std::make_unique<Fusion>();
    auto storage = frame();
    auto &f = *storage;
    add(f, radar(1, 20000, 0));
    add(f, emitter(99, 0));
    auto &r = owner->update(f);
    require(r.count == 1 && r.tracks[0].mask == 3, "Unique radar/RF evidence must join");
    require(r.tracks[0].range == 20000, "Own radar range changed");
    owner->reset();
    f.batches[RF].contacts[0].general = 3;
    require(owner->update(f).count == 2, "Missile emitter joined aircraft radar");
    owner->reset();
    f = *frame();
    add(f, radar(1, 20000, 0));
    add(f, radar(2, 20100, 0));
    add(f, emitter(99, 0));
    require(owner->update(f).count == 3, "Ambiguous bearing chose an aircraft");
    owner->reset();
    f = *frame();
    add(f, donor(1, 800, 20000, 0));
    add(f, donor(2, 800, 20010, 0));
    require(owner->update(f).count == 2, "Two reports from one stream merged");
    owner->reset();
    f.batches[Datalink].contacts[1].key.reporter = 801;
    require(owner->update(f).count == 1, "Independent agreeing donors failed to join");
    for (double velocity : {0., 600., std::numeric_limits<double>::quiet_NaN()}) {
        owner->reset();
        f = *frame();
        auto unqualified = radar(1, 20000, 0, 99.8);
        unqualified.velocity_valid = false;
        unqualified.velocity.n = velocity;
        add(f, unqualified);
        add(f, donor(2, 800, 20000, 0));
        require(owner->update(f).count == 1, "Invalid radar motion changed fresh position association");
    }
}
void identity() {
    auto owner = std::make_unique<Fusion>();
    auto storage = frame();
    auto &f = *storage;
    auto p = donor(900, 900, 20000, 0);
    p.key.ppli = true;
    p.friendly = true;
    p.flight = true;
    add(f, p);
    add(f, emitter(901, 0));
    require(owner->update(f).count == 2, "Different cooperative world identities merged");
    owner->reset();
    f.batches[RF].contacts[0].key.source = 900;
    require(owner->update(f).count == 1, "Qualified same-world PPLI/RF pair failed");
    owner->reset();
    f = *frame();
    auto r = radar(1, 20000, 0);
    r.hostile = true;
    add(f, r);
    auto rf = emitter(99, 0);
    rf.friendly = true;
    add(f, rf);
    require(owner->update(f).count == 2, "Opposing identities merged on a shared bearing");
    owner->reset();
    f = *frame();
    add(f, r);
    auto friendly = donor(99, 800, 20000, 0);
    friendly.friendly = true;
    add(f, friendly);
    const auto &result = owner->update(f);
    require(result.count == 1 && result.tracks[0].affiliation == 1 && result.tracks[0].conflict,
            "Friendly protection was overwritten by hostile evidence");
}
void delayed_and_reused() {
    auto owner = std::make_unique<Fusion>();
    for (unsigned i = 0; i < 3; ++i) {
        const double now = 100 + i * .25;
        auto storage = frame(now);
        auto &f = *storage;
        add(f, radar(1, 22000 + i * 25, 0, now));
        add(f, donor(2, 800, 20000, 0, 80));
        require(owner->update(f).count == (i == 2 ? 1U : 2U), "Delayed donor bypassed independent-sample confirmation");
    }
    const auto before = owner->result().tracks[0].source;
    auto storage = frame(101);
    auto &f = *storage;
    auto r = radar(1, 50000, 0, 101);
    r.key.epoch = 2;
    f.batches[Radar].epoch = 2;
    add(f, r);
    const auto &result = owner->update(f);
    require(result.count == 1 && result.tracks[0].source != before, "Reused source epoch inherited an old identity");
    const auto old_epoch = result.epoch;
    f = *frame(50);
    add(f, radar(1, 20000, 0, 50));
    require(owner->update(f).epoch > old_epoch, "Clock rewind failed to reset fusion generation");
    f.powered = false;
    require(owner->update(f).count == 0, "Power loss retained contacts");
}
void capacity_and_order() {
    auto a = std::make_unique<Fusion>(), b = std::make_unique<Fusion>();
    auto storage = frame();
    auto &f = *storage;
    for (unsigned sensor = 0; sensor < sensors; ++sensor)
        for (unsigned i = 0; i < limits_count[sensor]; ++i) {
            Observation o;
            if (sensor == Radar)
                o = radar(i + 1, 20000 + i * 2000, i * 2000);
            else if (sensor == Datalink)
                o = donor(i + 200, 800 + i % 3, 20000 + i * 2000, i * 2000);
            else if (sensor == RF)
                o = emitter(i + 100, i * .05);
            else {
                o.key = {static_cast<Sensor>(sensor), i + 300 + sensor * 100, 1};
                o.time = 100;
                o.az = i * .05;
            }
            add(f, o);
        }
    const auto &first = a->update(f);
    require(first.observations_count == 176, "Full sensor capacity was reduced");
    for (auto &batch : f.batches)
        std::reverse(batch.contacts.begin(), batch.contacts.begin() + batch.count);
    const auto &second = b->update(f);
    require(first.count == second.count, "Input order changed component count");
    for (unsigned i = 0; i < first.count; ++i) {
        require(first.tracks[i].source == second.tracks[i].source && first.tracks[i].mask == second.tracks[i].mask,
                "Input order changed deterministic identities");
    }
    const auto before = allocations;
    for (unsigned i = 1; i <= 200; ++i) {
        f.time = 100 + i * .05;
        for (auto &batch : f.batches) {
            batch.sequence += 1;
            batch.time = f.time;
            for (unsigned j = 0; j < batch.count; ++j) {
                auto &o = batch.contacts[j];
                o.time = f.time;
                if (o.key.sensor == RF)
                    o.origin_time = f.time;
                if (o.key.sensor == Datalink)
                    o.received = f.time;
            }
        }
        a->update(f);
    }
    require(allocations == before, "Steady fusion allocated heap memory");
    require(a->result().observations_count == 176, "Capacity stress lost admitted observations");
}
} // namespace
int main() {
    try {
        matching();
        identity();
        delayed_and_reused();
        capacity_and_order();
        std::cout << checks << " native fusion requirements passed; 200 capacity updates allocate no heap memory\n";
        return 0;
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
