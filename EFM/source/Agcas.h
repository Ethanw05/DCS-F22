// GPL-3.0-or-later. Automatic ground collision avoidance for the game model.
// Public sources: AFMAN 11-2F-22A Vol 3 (automatic fly-up, paddle-off, disabled
// by a low altitude warning of 0, 250 KCAS gear-up envelope) and the public
// "line in the sky" description: the pilot-set minimum altitude is an
// artificial MSL floor, not terrain; the recovery is roll to wings level and a
// +5 g pull at the last instant. Every numeric threshold below is a GAME
// ESTIMATE, not F-22 data.
#pragma once
#include <algorithm>
#include <cmath>

namespace RaptorAgcas {
constexpr double pi = 3.14159265358979323846, rad = pi / 180.0;
constexpr double g0 = 9.80665, metres_per_foot = 0.3048, mps_per_knot = 0.514444;

// --- Game estimates -------------------------------------------------------
constexpr double envelope_speed_mps = 250.0 * mps_per_knot; // AFMAN 3.10.2.4 figure
constexpr double recovery_g = 5.0;          // estimate: commanded fly-up load
constexpr double one_g_speed_mps = 80.0;    // estimate: CAS giving 1 g of lift
constexpr double roll_rate = 120.0 * rad;   // estimate: predicted roll-to-level rate
constexpr double g_onset = 4.0;             // estimate: g per second
constexpr double system_delay_s = 0.25;     // estimate: detection-to-command latency
constexpr double clearance_m = 15.24;       // estimate: 50 ft pad above the floor
constexpr double descent_margin_m = 3.0;    // stable low flight is not a threat
constexpr double warn_lead_s = 2.0;         // estimate: pre-warning before fly-up
constexpr double exit_climb = 5.0 * rad;    // estimate: "safely climbing" flight path
constexpr double hold_climb = 20.0 * rad;   // estimate: stop pulling above this path
constexpr double minimum_flyup_s = 1.0;     // estimate
constexpr double maximum_flyup_s = 20.0;    // estimate: authority timeout
constexpr double paddle_inhibit_s = 5.0;    // estimate: after a momentary paddle press
constexpr double horizon_s = 20.0, step_s = 0.05, minimum_tas_mps = 50.0;

inline double wrap(double a) { return std::remainder(a, 2.0 * pi); }
// Fraction of the pull allowed at a bank angle: none beyond 60 deg, all inside
// 30 deg. Shared by the prediction and the fly-up command so they agree.
inline double pull_fraction(double bank) {
    return std::clamp((60.0 * rad - std::abs(bank)) / (30.0 * rad), 0.0, 1.0);
}
inline double available_g(double cas) {
    const double lift = cas / one_g_speed_mps;
    return std::clamp(lift * lift, 1.0, recovery_g);
}

struct Frame {
    double time = 0.0;
    double height = 0.0;         // m above the pilot-set floor (negative below it)
    double vs = 0.0;             // m/s, positive up
    double tas = 0.0, cas = 0.0; // m/s
    double roll = 0.0;           // rad
    double nz = 1.0;             // g
    double floor_ft = 0.0;       // pilot low altitude warning (MSL floor); 0 disables
    bool valid = false;          // air data, altitude, power and controls usable
    bool ground = true;
    bool gear_down = true;
    bool paddle = false;         // paddle switch held
    bool finite() const {
        return std::isfinite(time) && std::isfinite(height) && std::isfinite(vs) &&
            std::isfinite(tas) && std::isfinite(cas) && std::isfinite(roll) &&
            std::isfinite(nz) && std::isfinite(floor_ft);
    }
};

struct Prediction {
    double minimum = 0.0; // lowest height above the floor during the recovery
    bool valid = false;
    bool breach = false;  // recovery started after the delay would not keep the buffer
};

// Point-mass recovery: continue the present path for the delay, then roll to
// wings level and pull. The floor is a fixed altitude, so only the altitude
// lost in the recovery matters (time needed against time available).
inline Prediction predict(const Frame& f, double extra_delay_s) {
    Prediction p;
    if (!f.finite() || f.tas < minimum_tas_mps) return p;
    p.valid = true;
    const double speed = f.tas;
    const double target = available_g(f.cas);
    double gamma = std::asin(std::clamp(f.vs / speed, -1.0, 1.0));
    double bank = std::abs(wrap(f.roll));
    double load = std::clamp(f.nz, -1.0, 9.0);
    double height = f.height;
    p.minimum = height;
    const double delay = system_delay_s + std::max(0.0, extra_delay_s);
    for (double t = 0.0; t < horizon_s; t += step_s) {
        if (t >= delay) {
            bank = std::max(0.0, bank - roll_rate * step_s);
            const double wanted = 1.0 + (target - 1.0) * pull_fraction(bank);
            load += std::clamp(wanted - load, -g_onset * step_s, g_onset * step_s);
        }
        gamma += (load * std::cos(bank) - std::cos(gamma)) * g0 / speed * step_s;
        gamma = std::clamp(gamma, -pi / 2.0, pi / 2.0);
        height += speed * std::sin(gamma) * step_s;
        p.minimum = std::min(p.minimum, height);
        if (t >= delay && gamma >= exit_climb && bank <= 0.0) break;
    }
    // Level or climbing flight below the floor (takeoff, low level) is not a
    // predicted penetration: the path must still be descending through it.
    p.breach = p.minimum < clearance_m && p.minimum < f.height - descent_margin_m;
    return p;
}

struct Output {
    double elevator = 0.0; // normalized, positive nose up (same sense as the AFCS)
    double aileron = 0.0;  // normalized, positive right roll
    bool active = false;   // fly-up owns pitch and roll; pilot stick is ignored
};

class Controller {
public:
    bool available = false; // inputs usable
    bool armed = false;     // will fly up on a threat
    bool flyup = false;     // recovery in progress
    bool warn = false;      // pre-warning: fly-up within warn_lead_s
    bool paddled = false;   // paddle held or its momentary inhibit running
    unsigned activations = 0;
    double inhibit_until = -1.0, started = 0.0;
    double g_reference = 1.0, integral = 0.0;

    void reset() { *this = Controller{}; }
    // Momentary paddle (press event only): interrupt and inhibit briefly.
    void paddle_press(double now) {
        if (!std::isfinite(now)) return;
        inhibit_until = now + paddle_inhibit_s;
        end();
    }
    // AFMAN 3.10.2.4: gear-up fly-ups occur above 250 KCAS "within the warning
    // envelope"; staying below 250 KCAS in the pattern avoids them. Gear down
    // (landing configuration) never arms.
    static bool envelope(const Frame& f) {
        return !f.gear_down && f.cas >= envelope_speed_mps;
    }
    Output update(const Frame& f, double dt) {
        Output out;
        available = f.valid && f.finite() && std::isfinite(dt) && dt > 0.0 && dt <= 0.1 &&
            f.tas >= minimum_tas_mps;
        if (inhibit_until >= 0.0 && std::isfinite(f.time) &&
            (f.time < inhibit_until - paddle_inhibit_s || f.time >= inhibit_until))
            inhibit_until = -1.0; // elapsed, or the clock restarted
        paddled = f.paddle || inhibit_until >= 0.0;
        const bool enabled = available && f.floor_ft > 0.0 && !f.ground && !paddled;
        if (!enabled) {
            end();
            armed = warn = false;
            return out;
        }
        const Prediction now = predict(f, 0.0);
        const double gamma = std::asin(std::clamp(f.vs / f.tas, -1.0, 1.0));
        if (!flyup) {
            armed = envelope(f);
            warn = armed && predict(f, warn_lead_s).breach;
            if (!armed || !now.breach) return out;
            flyup = true;
            started = f.time;
            ++activations;
            g_reference = std::clamp(f.nz, 1.0, recovery_g);
            integral = 0.0;
        }
        // A fly-up, once started, is ended only by completion, the paddle, the
        // ground, invalid data or the timeout: never by slowing below 250 KCAS.
        armed = true;
        warn = false;
        const double elapsed = f.time - started;
        const bool clear = !now.breach && gamma >= exit_climb && f.vs > 0.0;
        if (elapsed < 0.0 || elapsed > maximum_flyup_s || (clear && elapsed >= minimum_flyup_s)) {
            end();
            return out;
        }
        const double roll = wrap(f.roll);
        double target = 1.0 + (available_g(f.cas) - 1.0) * pull_fraction(roll);
        if (gamma >= hold_climb) target = std::cos(gamma); // hold the climb, stop pulling
        g_reference += std::clamp(target - g_reference, -g_onset * dt, g_onset * dt);
        // Estimated proportional-integral load command into the normalized
        // elevator path; the flight control limiters remain downstream.
        const double error = g_reference - f.nz;
        integral = std::clamp(integral + 0.35 * error * dt, -0.2, 1.0);
        out.elevator = std::clamp(0.12 * error + integral, -0.3, 1.0);
        out.aileron = std::clamp(-roll * 2.5, -1.0, 1.0);
        out.active = true;
        return out;
    }

private:
    void end() {
        flyup = false;
        integral = 0.0;
        g_reference = 1.0;
    }
};
} // namespace RaptorAgcas
