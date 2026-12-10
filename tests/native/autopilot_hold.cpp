// Altitude Hold accuracy and A/P FAIL policy against a reduced-order pitch
// plant. AFMAN 11-2F-22A Vol 3 para 4.8.1.2: hold within 130 ft, resettable.
// Not a DCS handling qualification.
#include "../../EFM/source/Autopilot.h"
#include <iostream>
#include <stdexcept>

namespace {
using namespace RaptorAP;
void require(bool condition, const char* message) {
    if (!condition) throw std::runtime_error(message);
}
Frame cruise() {
    Frame f{};
    f.powered = f.healthy = true; f.ground = f.gear = false;
    f.alt = 10668; f.agl = 3000; f.tas = f.gs = 240; f.ias = 150; f.mach = .8;
    f.pitch = f.aoa = .04; f.time = 10;
    return f;
}
// Pitch rate follows the elevator; climb follows pitch above the trim attitude.
double fly(Controller& c, Frame& f, double seconds, double gust_mps) {
    double worst = 0;
    const double dt = .02, trim = .04;
    for (double t = 0; t < seconds; t += dt) {
        const Output out = c.update(f, dt);
        f.pitch += out.elevator * .5 * dt;
        const double gust = t > 20 && t < 50 ? gust_mps : 0;
        f.vs = f.tas * std::sin(f.pitch - trim) + gust;
        f.alt += f.vs * dt;
        f.time += dt;
        if (t > 15) worst = std::max(worst, std::abs(c.selected_alt - f.alt));
    }
    return worst;
}
}
int main() {
    try {
        {
            Controller c; Frame f = cruise();
            f.vs = 2; f.pitch += 2 / f.tas;
            require(c.engage(Altitude, Manual, f), "ALT hold did not engage");
            const double worst = fly(c, f, 180, -3);
            require(c.vertical == Altitude && !c.fail, "Level cruise with a gust dropped ALT hold");
            require(worst * 3.280839895 < 130, "ALT hold exceeded 130 ft in level cruise");
            require(std::abs(c.selected_alt - f.alt) * 3.280839895 < 20, "ALT hold did not settle");
        }
        {   // Cannot hold: a sustained deviation beyond 130 ft raises A/P FAIL.
            Controller c; Frame f = cruise();
            require(c.engage(Altitude, Manual, f), "ALT hold did not engage");
            c.update(f, .02);
            f.alt += 60;
            for (int i = 0; i < 100; ++i) c.update(f, .02);
            require(c.vertical == Altitude && !c.fail, "A/P FAIL before the deviation persisted");
            for (int i = 0; i < 60; ++i) c.update(f, .02);
            require(c.vertical == Off && c.fail && c.reason == CannotHold, "Sustained deviation did not fail");
            // Reset, then re-engage at the present altitude.
            c.command(11626, f);
            require(!c.fail && c.reason == 0, "A/P FAIL did not reset");
            c.command(11600, f);
            require(c.vertical == Altitude && !c.fail && c.selected_alt == f.alt, "ALT hold did not re-engage");
            // A newly selected altitude far away is a capture, not a failure.
            c.command(11621, f, 20000);
            for (int i = 0; i < 400; ++i) c.update(f, .02);
            require(c.vertical == Altitude && !c.fail, "Altitude capture was reported as A/P FAIL");
        }
        {   // Load factor, air data and altitude source faults.
            Controller c; Frame f = cruise();
            require(c.engage(Altitude, Heading, f), "Engage failed");
            f.nz = 4.5; c.update(f, .02);
            require(c.vertical == Off && c.fail && c.reason == OverG, "Over-g did not fail the pitch axis");
            f.nz = 1;
            c.command(11600, f);
            require(c.vertical == Altitude && !c.fail, "Re-engage after over-g failed");
            f.baro_valid = false; c.update(f, .02);
            require(c.vertical == Off && c.fail && c.reason == 5, "Lost altitude source did not fail");
            f.baro_valid = true; c.command(11600, f);
            f.healthy = false; c.update(f, .02);
            require(!c.active() && c.fail && c.reason == 2, "Invalid air data did not fail the A/P");
            f.healthy = true; c.command(11626, f); c.command(11600, f);
            f.vs = 30; c.update(f, .02);
            require(c.vertical == Off && c.fail && c.reason == CannotHold, "Excessive rate did not fail");
        }
        {   // Not faults: pilot takeover, pilot disconnect, gear down.
            Controller c; Frame f = cruise();
            c.engage(Altitude, Manual, f);
            f.pilot_pitch = .3; c.update(f, .02);
            require(c.vertical == Off && !c.fail, "Pilot takeover raised A/P FAIL");
            f.pilot_pitch = 0; c.engage(Altitude, Manual, f);
            f.gear = true; c.update(f, .02);
            require(!c.active() && !c.fail, "Gear extension raised A/P FAIL");
            f.gear = false; c.engage(Altitude, Manual, f);
            f.baro_valid = false; c.update(f, .02);
            require(c.fail, "Fault missing");
            c.command(11603, f);
            require(!c.fail, "Pilot disconnect did not clear A/P FAIL");
        }
        std::cout << "ALT hold accuracy, A/P FAIL conditions and reset passed\n";
        return 0;
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
