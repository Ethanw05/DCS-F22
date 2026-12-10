// GPL-3.0-or-later. Coordination of the mod's aerodynamic and nozzle commands.
// Modes and coefficients below are simulation policies, not recovered F-22 laws.
#pragma once

#include <algorithm>
#include <cmath>

namespace RaptorFCS {
enum class Mode { UpAndAway = 0, Takeoff = 1, PowerApproach = 2, Emergency = 3 };
enum Limiter : unsigned { None = 0, Alpha = 1, Load = 2, Degraded = 4, Invalid = 8 };

struct Frame {
    double elevator = 0.0;
    double nozzle = 0.0;
    double roll_stick = 0.0;
    double alpha_deg = 0.0;
    double normal_g = 1.0;
    double positive_g = 9.0;
    double negative_g = -3.0;
    double gear = 0.0;
    bool ground = false;
    bool air_data_valid = false;
    bool motion_valid = false;
    bool powered = false;
    bool actuator_available = false;
};

struct Output {
    Mode mode = Mode::Emergency;
    double elevator = 0.0;
    double nozzle = 0.0;
    double roll_stick = 0.0;
    unsigned limiting = Invalid;
    bool valid = false;
};

inline bool bounded(double value, double low, double high) {
    return std::isfinite(value) && value >= low && value <= high;
}

inline double slew(double current, double target, double step) {
    return current + std::clamp(target - current, -step, step);
}

class Controller {
public:
    Output output;

    void reset() { *this = Controller{}; }

    // Gear-down configuration from this mode machine (gear hysteresis plus the
    // takeoff latch). Matches the Takeoff/PowerApproach modes and keeps
    // tracking the latches while Emergency is selected. Other owners (e.g.
    // speedbrake mixing) use this instead of their own gear threshold.
    bool landing_configuration() const { return initialized && (takeoff_pending || approach); }

    Output update(const Frame& frame, double dt) {
        if (!valid_commands(frame) || !bounded(dt, 0.000001, 0.1)) {
            reset();
            return output;
        }
        select_mode(frame);
        output = {};
        output.mode = selected;
        output.valid = frame.motion_valid;
        if (!frame.motion_valid || !frame.powered || !frame.actuator_available) {
            output.limiting = Invalid;
            return output;
        }
        output.elevator = std::clamp(frame.elevator, -1.0, 1.0);
        output.nozzle = std::clamp(frame.nozzle, -1.0, 1.0);
        output.roll_stick = std::clamp(frame.roll_stick, -1.0, 1.0);
        output.limiting = None;
        if (selected == Mode::Emergency) {
            // No stale AoA or air-data feedback in the reversion law.
            output.elevator *= 0.5;
            output.nozzle *= 0.5;
            output.roll_stick *= 0.5;
            output.limiting = Degraded;
            return output;
        }
        update_alpha_limits(dt);
        protect_pitch(frame);
        protect_roll(frame);
        return output;
    }

private:
    Mode selected = Mode::Emergency;
    bool initialized = false;
    bool takeoff_pending = false;
    bool approach = false;
    double positive_alpha = 70.0;
    double negative_alpha = -40.0;

    static bool valid_commands(const Frame& frame) {
        return bounded(frame.elevator, -100.0, 100.0) &&
            bounded(frame.nozzle, -100.0, 100.0) &&
            bounded(frame.roll_stick, -1.0, 1.0) &&
            bounded(frame.gear, 0.0, 1.0);
    }

    static bool valid_feedback(const Frame& frame) {
        return frame.air_data_valid && bounded(frame.alpha_deg, -180.0, 180.0) &&
            bounded(frame.normal_g, -100.0, 100.0) &&
            bounded(frame.positive_g, 1.0, 20.0) &&
            bounded(frame.negative_g, -20.0, 0.0);
    }

    void select_mode(const Frame& frame) {
        if (!initialized) {
            takeoff_pending = frame.ground;
            approach = frame.gear >= 0.5;
            positive_alpha = approach ? 15.0 : 70.0;
            negative_alpha = approach ? -15.0 : -40.0;
            initialized = true;
        }
        if (frame.ground) takeoff_pending = true;
        else if (frame.gear <= 0.05) takeoff_pending = false;
        if (frame.gear >= 0.55) approach = true;
        else if (frame.gear <= 0.45) approach = false;
        if (!valid_feedback(frame) || !frame.motion_valid ||
            !frame.powered || !frame.actuator_available) {
            selected = Mode::Emergency;
        } else if (takeoff_pending) {
            selected = Mode::Takeoff;
        } else {
            selected = approach ? Mode::PowerApproach : Mode::UpAndAway;
        }
    }

    void update_alpha_limits(double dt) {
        const bool landing = selected == Mode::PowerApproach || selected == Mode::Takeoff;
        // Slew the protection envelope across gear/mode changes; the achieved
        // actuator owner still supplies independent physical rate limits.
        positive_alpha = slew(positive_alpha, landing ? 15.0 : 70.0, 30.0 * dt);
        negative_alpha = slew(negative_alpha, landing ? -15.0 : -40.0, 30.0 * dt);
    }

    void protect_pitch(const Frame& frame) {
        double high = std::clamp((positive_alpha - frame.alpha_deg) / 10.0, -1.0, 1.0);
        double low = std::clamp((negative_alpha - frame.alpha_deg) / 10.0, -1.0, 1.0);
        const double before_elevator = output.elevator;
        const double before_nozzle = output.nozzle;
        output.elevator = std::clamp(output.elevator, low, high);
        output.nozzle = std::clamp(output.nozzle, low, high);
        if (output.elevator != before_elevator || output.nozzle != before_nozzle)
            output.limiting |= Alpha;
        // Preserve the inherited mod's load-feedback convention and reduction
        // gain, but apply the same protection to both pitch effectors.
        const double excess_up = std::max(0.0, frame.normal_g - frame.positive_g) * 0.1;
        const double excess_down = std::max(0.0, frame.negative_g - frame.normal_g) * 0.1;
        reduce_load(output.elevator, excess_up, excess_down);
        reduce_load(output.nozzle, excess_up, excess_down);
    }

    void reduce_load(double& command, double excess_up, double excess_down) {
        const double prior = command;
        if (command > 0.0) command = std::max(0.0, command - excess_up);
        else if (command < 0.0) command = std::min(0.0, command + excess_down);
        if (command != prior) output.limiting |= Load;
    }

    void protect_roll(const Frame& frame) {
        // Retain rate damping outside this owner; only pilot roll demand fades.
        // This avoids removing stabilizing feedback as AoA increases.
        const double start = selected == Mode::UpAndAway ? 30.0 : 12.0;
        const double span = selected == Mode::UpAndAway ? 40.0 : 18.0;
        const double scale = 1.0 - 0.8 * std::clamp((std::abs(frame.alpha_deg) - start) / span, 0.0, 1.0);
        if (scale < 1.0 && output.roll_stick != 0.0) output.limiting |= Alpha;
        output.roll_stick *= scale;
    }
};

// Elevon pitch/roll mixer: pitch keeps priority, roll uses the remaining travel.
inline void allocate_elevons(double pitch, double roll, double& left, double& right) {
    pitch = std::clamp(std::isfinite(pitch) ? pitch : 0.0, -1.0, 1.0);
    const double residual = 1.0 - std::abs(pitch);
    roll = std::clamp(std::isfinite(roll) ? roll : 0.0, -residual, residual);
    left = pitch - roll;
    right = pitch + roll;
}
} // namespace RaptorFCS
