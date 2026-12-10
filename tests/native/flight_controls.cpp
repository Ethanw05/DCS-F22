// Independent command/transition requirements for the actual FCS coordinator.
// These tests validate software; they are not an aircraft dynamics calibration.
#include "FlightControl.h"
#include <array>
#include <cmath>
#include <cstdlib>
#include <iostream>
#include <limits>

namespace {
unsigned checks = 0;
void require(bool value, const char* message) {
    ++checks;
    if (!value) {
        std::cerr << message << '\n';
        std::exit(1);
    }
}
RaptorFCS::Frame nominal() {
    RaptorFCS::Frame frame;
    frame.powered = frame.actuator_available = frame.motion_valid = frame.air_data_valid = true;
    return frame;
}
bool close(double a, double b) { return std::abs(a - b) < 1e-10; }

void mode_lifecycle() {
    using RaptorFCS::Mode;
    RaptorFCS::Controller owner;
    auto frame = nominal();
    frame.gear = 1.0;
    frame.ground = true;
    require(owner.update(frame, .01).mode == Mode::Takeoff, "Ground start did not select TO");
    frame.ground = false;
    require(owner.update(frame, .01).mode == Mode::Takeoff, "Liftoff erased takeoff configuration");
    frame.gear = 0.0;
    require(owner.update(frame, .01).mode == Mode::UpAndAway, "Retracted gear did not select UA");
    frame.gear = .6;
    require(owner.update(frame, .01).mode == Mode::PowerApproach, "Approach extension did not select PA");
    for (double gear : {.49, .51, .46, .54}) {
        frame.gear = gear;
        require(owner.update(frame, .01).mode == Mode::PowerApproach, "Gear noise caused mode chatter");
        require(owner.landing_configuration(), "Gear noise flickered landing configuration");
    }
    frame.gear = .4;
    require(owner.update(frame, .01).mode == Mode::UpAndAway, "Go-around retraction did not release PA");
    require(!owner.landing_configuration(), "Retraction kept landing configuration");
    frame.air_data_valid = false;
    frame.gear = .6;
    require(owner.update(frame, .01).mode == Mode::Emergency &&
        owner.landing_configuration(), "Emergency mode lost the gear configuration latch");
    frame.air_data_valid = true;
    frame.ground = true;
    frame.gear = 1.0;
    require(owner.update(frame, .01).mode == Mode::Takeoff, "Touch-and-go did not restore TO");
    owner.reset();
    frame.ground = false;
    require(owner.update(frame, .01).mode == Mode::PowerApproach, "Air start inherited takeoff history");
}

void shared_protection() {
    auto frame = nominal();
    frame.elevator = frame.nozzle = .8;
    RaptorFCS::Controller owner;
    auto normal = owner.update(frame, .01);
    require(close(normal.elevator, .8) && close(normal.nozzle, .8), "Nominal command changed");
    frame.normal_g = 12.0;
    auto limited = owner.update(frame, .01);
    require(limited.elevator < normal.elevator && close(limited.elevator, limited.nozzle),
        "Nozzle bypassed positive load protection");
    require((limited.limiting & RaptorFCS::Load) != 0, "Load limiting not reported");
    frame.elevator = frame.nozzle = -.8;
    auto relieving = owner.update(frame, .01);
    require(close(relieving.elevator, -.8) && close(relieving.nozzle, -.8), "Load relief was obstructed");
    frame.normal_g = -8.0;
    limited = owner.update(frame, .01);
    require(limited.elevator > -.8 && close(limited.elevator, limited.nozzle),
        "Nozzle bypassed negative load protection");
    frame.normal_g = 1.0;
    frame.elevator = frame.nozzle = 1.0;
    frame.alpha_deg = 80.0;
    limited = owner.update(frame, .01);
    require(limited.elevator < 0 && limited.nozzle < 0, "High-AoA commands did not request recovery");
    frame.elevator = frame.nozzle = -1.0;
    frame.alpha_deg = -50.0;
    limited = owner.update(frame, .01);
    require(limited.elevator > 0 && limited.nozzle > 0, "Negative-AoA recovery sign is wrong");
}

void approach_envelope() {
    auto frame = nominal();
    frame.elevator = frame.nozzle = 1.0;
    frame.alpha_deg = 20.0;
    RaptorFCS::Controller clean, approach;
    const auto up = clean.update(frame, .01);
    frame.gear = 1.0;
    const auto down = approach.update(frame, .01);
    require(up.elevator > 0 && down.elevator < 0 && down.nozzle < 0,
        "Approach did not use a distinct shared pitch envelope");
    frame.gear = 0.0;
    auto previous = approach.update(frame, .001);
    for (int i = 0; i < 2000; ++i) {
        const auto next = approach.update(frame, .001);
        require(std::abs(next.elevator - previous.elevator) <= .00300001,
            "Configuration transition stepped the protection envelope");
        previous = next;
    }
    require(close(previous.elevator, up.elevator), "Clean envelope did not recover after retraction");
}

void failure_and_reset() {
    auto frame = nominal();
    frame.elevator = frame.nozzle = 1.0;
    frame.roll_stick = 1.0;
    RaptorFCS::Controller owner;
    frame.air_data_valid = false;
    frame.alpha_deg = std::numeric_limits<double>::quiet_NaN();
    auto out = owner.update(frame, .01);
    require(out.mode == RaptorFCS::Mode::Emergency && out.valid && out.elevator > 0 &&
        out.elevator < 1 && out.nozzle == out.elevator, "Air-data loss did not retain bounded direct control");
    frame.motion_valid = false;
    out = owner.update(frame, .01);
    require(!out.valid && out.elevator == 0 && out.nozzle == 0 && out.roll_stick == 0,
        "Missing motion retained command authority");
    frame = nominal();
    frame.elevator = frame.nozzle = .5;
    frame.powered = false;
    out = owner.update(frame, .01);
    require(out.mode == RaptorFCS::Mode::Emergency && out.elevator == 0 && out.nozzle == 0,
        "Power loss retained command authority");
    frame.powered = true;
    frame.actuator_available = false;
    out = owner.update(frame, .01);
    require(out.elevator == 0 && out.nozzle == 0, "Hydraulic loss retained command authority");
    frame.actuator_available = true;
    out = owner.update(frame, .01);
    require(out.mode == RaptorFCS::Mode::UpAndAway && out.valid && out.elevator > 0,
        "Restored sources did not restore control");
    for (double bad : {0.0, -.01, .2, std::numeric_limits<double>::infinity()}) {
        out = owner.update(frame, bad);
        require(!out.valid && out.elevator == 0 && out.nozzle == 0, "Invalid time integrated old command");
    }
    frame.nozzle = std::numeric_limits<double>::quiet_NaN();
    out = owner.update(frame, .01);
    require(!out.valid && out.elevator == 0 && out.nozzle == 0, "Nonfinite command escaped");
}

void envelope_sweep() {
    auto frame = nominal();
    RaptorFCS::Controller owner;
    for (double gear : {0.0, 1.0}) {
        frame.gear = gear;
        owner.reset();
        for (int alpha = -180; alpha <= 180; ++alpha) {
            frame.alpha_deg = static_cast<double>(alpha);
            for (double input : {-1.0, -.4, 0.0, .4, 1.0}) {
                frame.elevator = frame.nozzle = input;
                frame.roll_stick = input;
                const auto out = owner.update(frame, .01);
                require(out.valid && std::isfinite(out.elevator) && std::abs(out.elevator) <= 1 &&
                    std::isfinite(out.nozzle) && std::abs(out.nozzle) <= 1 &&
                    std::isfinite(out.roll_stick) && std::abs(out.roll_stick) <= std::abs(input),
                    "Envelope sweep escaped finite command bounds");
                require(close(out.elevator, out.nozzle), "Pitch effectors received inconsistent protection");
            }
        }
    }
}
} // namespace

int main() {
    mode_lifecycle();
    shared_protection();
    approach_envelope();
    failure_and_reset();
    envelope_sweep();
    std::cout << "PASS FCS: " << checks << " command/transition assertions\n";
}
