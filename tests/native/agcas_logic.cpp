// AGCAS ("line in the sky") trigger, recovery and inhibit logic against a
// reduced-order point mass. Not a DCS handling qualification.
#include "../../EFM/source/Agcas.h"
#include <iostream>
#include <stdexcept>

namespace {
using namespace RaptorAgcas;
void require(bool condition, const char* message) {
    if (!condition) throw std::runtime_error(message);
}
struct Plant {
    Frame f;
    double gamma = 0, minimum = 1e9, peak_g = 0;
    Controller c;
    unsigned active_steps = 0;
    bool returned = false;
    // Elevator to load and aileron to roll rate are arbitrary first-order
    // responses: enough to close the loop, not an aircraft model.
    void step(double dt, bool pilot_holds_dive = true) {
        const Output out = c.update(f, dt);
        if (out.active) {
            ++active_steps;
            f.nz += ((1.0 + 8.0 * out.elevator) - f.nz) * dt / 0.3;
            f.roll += out.aileron * 3.0 * dt;
        } else {
            if (active_steps) returned = true;
            if (!pilot_holds_dive || active_steps) f.nz += (std::cos(gamma) - f.nz) * dt / 0.3;
        }
        gamma += (f.nz * std::cos(f.roll) - std::cos(gamma)) * g0 / f.tas * dt;
        f.vs = f.tas * std::sin(gamma);
        f.height += f.vs * dt;
        f.time += dt;
        minimum = std::min(minimum, f.height);
        peak_g = std::max(peak_g, f.nz);
    }
};
Plant dive(double height, double dive_deg, double roll_deg, double tas, double cas) {
    Plant p;
    p.f.valid = true; p.f.ground = false; p.f.gear_down = false;
    p.f.floor_ft = 5000; p.f.height = height; p.f.tas = tas; p.f.cas = cas;
    p.f.roll = roll_deg * rad; p.gamma = -dive_deg * rad;
    p.f.vs = tas * std::sin(p.gamma);
    p.f.nz = std::cos(p.gamma);
    return p;
}
void run(Plant& p, double seconds) {
    for (double t = 0; t < seconds; t += 0.01) p.step(0.01);
}
void recovery() {
    // Wings-level 30 degree dive, and the documented inverted nose-low case.
    for (const double roll : {0.0, 135.0, -170.0}) {
        Plant p = dive(4000, 30, roll, 250, 200);
        bool warned_first = false;
        for (double t = 0; t < 60 && !p.returned; t += 0.01) {
            if (p.c.warn && !p.c.flyup && !p.active_steps) warned_first = true;
            p.step(0.01);
        }
        require(p.c.activations == 1, "Dive toward the floor did not produce exactly one fly-up");
        require(warned_first, "No pre-warning before the fly-up");
        require(p.minimum > 0, "Recovery penetrated the pilot floor");
        require(p.minimum < 400, "Fly-up was not at the last instant");
        require(p.peak_g > 4.0 && p.peak_g < 5.6, "Recovery did not hold about 5 g");
        require(p.returned && !p.c.flyup && p.f.vs > 0 && p.gamma >= exit_climb - 1e-6,
            "Control was not returned in a climb");
        require(std::abs(wrap(p.f.roll)) < 10 * rad, "Recovery did not roll wings level");
    }
}
void inhibits() {
    {   // Low altitude warning of 0 disables the function.
        Plant p = dive(1500, 30, 0, 250, 200); p.f.floor_ft = 0;
        run(p, 8);
        require(p.c.activations == 0 && !p.c.armed && !p.c.warn, "Floor 0 did not disable AGCAS");
    }
    {   // Gear up below 250 KCAS (pattern) does not fly up.
        Plant p = dive(300, 5, 0, 110, 110);
        run(p, 20);
        require(p.c.activations == 0 && !p.c.armed, "Fly-up below 250 KCAS");
    }
    {   // Gear down never arms, whatever the descent.
        Plant p = dive(300, 3, 0, 75, 75); p.f.gear_down = true;
        run(p, 30);
        require(p.c.activations == 0 && !p.c.armed, "Fly-up in the landing configuration");
        Plant fast = dive(1500, 30, 0, 250, 200); fast.f.gear_down = true;
        run(fast, 8);
        require(fast.c.activations == 0, "Fly-up with the gear down");
    }
    {   // Weight on wheels.
        Plant p = dive(1500, 30, 0, 250, 200); p.f.ground = true;
        run(p, 8);
        require(p.c.activations == 0 && !p.c.armed, "Fly-up on the ground");
    }
    {   // Invalid inputs.
        Plant p = dive(1500, 30, 0, 250, 200); p.f.valid = false;
        run(p, 8);
        require(p.c.activations == 0 && !p.c.available, "Fly-up on invalid data");
    }
    {   // Paddle held inhibits, and releasing it restores protection.
        Plant p = dive(3000, 30, 0, 250, 200); p.f.paddle = true;
        while (p.f.height > 150) p.step(0.01);
        require(p.c.activations == 0 && p.c.paddled && !p.c.armed, "Held paddle did not inhibit");
    }
    {   // Paddle interrupts a fly-up in progress.
        Plant p = dive(3000, 30, 0, 250, 200);
        while (!p.c.flyup && p.f.time < 60) p.step(0.01);
        require(p.c.flyup, "No fly-up to interrupt");
        run(p, 0.5);
        p.f.paddle = true;
        const Output out = p.c.update(p.f, 0.01);
        require(!out.active && !p.c.flyup && out.elevator == 0 && out.aileron == 0,
            "Held paddle did not interrupt the fly-up");
        p.f.paddle = false;
        Plant q = dive(3000, 30, 0, 250, 200);
        while (!q.c.flyup && q.f.time < 60) q.step(0.01);
        q.c.paddle_press(q.f.time);
        require(!q.c.update(q.f, 0.01).active && q.c.paddled, "Paddle press did not interrupt");
        q.f.time += paddle_inhibit_s + 0.1;
        q.c.update(q.f, 0.01);
        require(!q.c.paddled, "Momentary paddle inhibit never expired");
    }
    {   // Level or climbing below the floor (takeoff, low level) is not a threat.
        Plant level = dive(-500, 0, 0, 160, 160);
        for (double t = 0; t < 20; t += 0.01) level.step(0.01, false);
        require(level.c.armed && level.c.activations == 0, "Level flight below the floor flew up");
        Plant climb = dive(-800, -10, 0, 150, 150);
        for (double t = 0; t < 10; t += 0.01) climb.step(0.01, false);
        require(climb.c.activations == 0, "Climb-out below the floor flew up");
        Plant high = dive(3000, 0, 60, 250, 200);
        high.f.nz = 2.0;
        for (double t = 0; t < 5; t += 0.01) { high.f.height = 3000; high.c.update(high.f, 0.01); }
        require(high.c.activations == 0 && !high.c.warn, "Level turn well above the floor warned");
    }
    {   // A started fly-up continues when the speed falls below 250 KCAS.
        Plant p = dive(3000, 30, 0, 250, 200);
        while (!p.c.flyup && p.f.time < 60) p.step(0.01);
        p.f.cas = 120;
        require(p.c.update(p.f, 0.01).active, "Fly-up dropped when slowing below 250 KCAS");
    }
}
}
int main() {
    try {
        recovery();
        inhibits();
        std::cout << "AGCAS floor prediction, fly-up, return and inhibits passed\n";
        return 0;
    } catch (const std::exception& e) {
        std::cerr << e.what() << '\n';
        return 1;
    }
}
