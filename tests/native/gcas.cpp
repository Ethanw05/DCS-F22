#include "GcasTerrainPacket.h"
#include "flight_assert.h"
#include <iostream>
#include <limits>

namespace {
using namespace RaptorGCAS;
void lifecycle() {
    Controller owner;
    Frame frame;
    frame.eligible = true;
    frame.gamma = -.35;
    Threat threat{true, true, 8.0};
    flight_require(!owner.update(frame, threat, .02).active, "Default GCAS took control");
    owner.select(true);
    auto output = owner.update(frame, threat, .02);
    flight_require(output.active && output.pitch > 0 && output.state == State::Pull,
        "Enabled imminent terrain did not request recovery");
    frame.bank = .7;
    output = owner.update(frame, threat, .02);
    flight_require(output.state == State::Roll && output.roll < 0 && output.pitch == 0,
        "Banked recovery did not level before pulling");
    frame.bank = -.7;
    flight_require(owner.update(frame, threat, .02).roll > 0, "Opposite bank did not mirror recovery");
    frame.pilot_override = true;
    output = owner.update(frame, threat, .02);
    flight_require(!output.active && output.pitch == 0 && output.roll == 0,
        "Pilot override retained automatic demands");
    frame.pilot_override = false;
    owner.select(true);
    flight_require(!owner.update(frame, threat, .02).active, "Repeated ON replayed an override");
    owner.select(false); owner.select(true);
    flight_require(owner.update(frame, threat, .02).active, "Deliberate rearm failed");
    owner.reset();
    flight_require(!owner.output.enabled, "Generation reset preserved consent");
}
void failures() {
    Frame frame; frame.eligible = true; frame.gamma = -.35;
    Threat threat{true, true, 4.0};
    for (int kind = 0; kind < 5; ++kind) {
        Controller owner; owner.select(true); owner.update(frame, threat, .02);
        auto bad = frame; auto bad_threat = threat; double dt = .02;
        if (kind == 0) bad.eligible = false;
        if (kind == 1) bad_threat.valid = false;
        if (kind == 2) bad.bank = std::numeric_limits<double>::quiet_NaN();
        if (kind == 3) dt = 0;
        if (kind == 4) owner.override();
        auto output = owner.update(bad, bad_threat, dt);
        flight_require(!output.active && output.state == State::Released,
            "Failed authority did not release and latch");
        flight_require(!owner.update(frame, threat, .02).active,
            "Restored inputs silently reengaged automatic control");
    }
    Controller owner; owner.select(true); frame.eligible = false;
    owner.update(frame, threat, .02); frame.eligible = true;
    flight_require(!owner.update(frame, threat, .02).active, "Power restoration armed a prior ON");
}
void handoff() {
    Frame frame; frame.eligible = true; frame.gamma = -.35;
    Threat threat{true, true, 5};
    Controller owner; owner.select(true); owner.update(frame, threat, .02);
    frame.gamma = .1; threat.impact = false;
    for (int i = 0; i < 60; ++i) owner.update(frame, threat, .02);
    flight_require(owner.output.state == State::Released && !owner.output.active,
        "Sustained clear climb did not return control");
    owner.select(false); owner.select(true); threat.impact = true; frame.gamma = -.35;
    for (int i = 0; i < 800; ++i) owner.update(frame, threat, .02);
    flight_require(!owner.output.active, "Recovery exceeded bounded control time");
}
void packet() {
    std::array<double, FieldCount> values{2,1,1,7,10,100,200,300,200,-50,0,1,8};
    const auto read = [&](unsigned index) { return values[index]; };
    auto result = read_terrain(read, 7, 10.2, 140,190,300);
    flight_require(result.valid && flight_close(result.impact_seconds, 7.8),
        "Fresh original prediction did not age its impact time");
    flight_require(!read_terrain(read, 7, 10.3, 160,185,300).valid, "Stopped publisher renewed itself");
    flight_require(!read_terrain(read, 8, 10.2, 140,190,300).valid, "Old generation retained authority");
    flight_require(!read_terrain(read, 7, 10.2, 500,190,300).valid, "Teleported pose reused terrain");
    for (unsigned index = 0; index < FieldCount; ++index) {
        const double original = values[index]; values[index] = std::numeric_limits<double>::quiet_NaN();
        flight_require(!read_terrain(read,7,10.2,140,190,300).valid, "Nonfinite packet accepted");
        values[index] = original;
    }
    unsigned markers = 0;
    auto torn = [&](unsigned index) {
        if (index == Sequence && ++markers == 2) return 4.0;
        return values[index];
    };
    flight_require(!read_terrain(torn,7,10.2,140,190,300).valid, "Torn packet accepted");
    unsigned validity_reads = 0;
    auto withdrawn = [&](unsigned index) {
        if (index == Valid && ++validity_reads == 2) return 0.0;
        return values[index];
    };
    flight_require(!read_terrain(withdrawn,7,10.2,140,190,300).valid, "Withdrawal during read accepted");
}
}
int main() {
    try {
        lifecycle(); failures(); handoff(); packet();
        std::cout << "GCAS lifecycle, bounded recovery and original terrain packet passed\n";
        return 0;
    } catch (const std::exception& error) { std::cerr << error.what() << '\n'; return 1; }
}
