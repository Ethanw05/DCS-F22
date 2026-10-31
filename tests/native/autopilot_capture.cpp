// Actual controller command transitions; not a DCS dynamics/handling qualification.
#include "../../EFM/source/Autopilot.h"
#include <iostream>
#include <stdexcept>

void require(bool condition, const char* message) {
    if (!condition) throw std::runtime_error(message);
}
int main() {
    try {
        using namespace RaptorAP;
        Frame f{};
        f.powered = f.healthy = true; f.ground = f.gear = false;
        f.alt = 9750; f.agl = 1000; f.tas = f.gs = 300; f.ias = 180;
        f.pitch = f.aoa = .05;
        for (double climb : {-12., 0., 12.}) {
            Controller c;
            f.vs = climb;
            require(c.engage(Altitude, Manual, f), "ALT engagement rejected");
            auto out = c.update(f, .02);
            require(std::abs(out.elevator) < .001, "ALT engagement introduced a step");
            c.command(11621, f, 45000);
            for (int i = 0; i < 1500; ++i) {
                const double before = c.commanded_vs;
                out = c.update(f, .02);
                require(std::abs(c.commanded_vs - before) <= .735 * .02 + 1e-9,
                        "Selected altitude bypassed vertical acceleration limit");
                require(std::isfinite(out.elevator) && std::abs(out.elevator) <= .4,
                        "Pitch output exceeded authority");
            }
            const double correction = c.integral, vs = c.commanded_vs;
            c.command(11604, f);
            require(c.integral == correction && c.commanded_vs == vs,
                    "Lateral selection reset ongoing pitch capture");
            c.command(11621, f, 10000);
            c.update(f, .02);
            require(c.commanded_vs >= vs - .735 * .02 - 1e-9,
                    "Target reversal jumped commanded descent");
            f.pilot_pitch = .3;
            require(c.update(f,.02).elevator == 0 && c.vertical == Off,
                    "Pilot takeover retained pitch authority");
            f.pilot_pitch = 0;
            require(c.engage(Altitude, Manual, f), "Reengagement rejected");
            require(c.commanded_vs == f.vs, "Reengagement reused an old vertical command");
            c.update(f, NAN);
            require(!c.active(), "Invalid timestep retained AFCS authority");
        }
        std::cout << "ALT capture, slew, reversal, lateral preservation and takeover passed\n";
        return 0;
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
