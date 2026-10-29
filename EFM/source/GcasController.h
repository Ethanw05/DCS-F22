// GPL-3.0-or-later. Optional estimated simulation recovery, not production F-22 GCAS.
#pragma once
#include <algorithm>
#include <cmath>

namespace RaptorGCAS {
enum class State { Off = 0, Unavailable = 1, Armed = 2, Roll = 3, Pull = 4, Released = 5 };
struct Threat {
    bool valid = false;
    bool impact = false;
    double impact_seconds = 0.0;
};
struct Frame {
    bool eligible = false;
    bool pilot_override = false;
    double bank = 0.0;
    double roll_rate = 0.0;
    double pitch_rate = 0.0;
    double gamma = 0.0;
};
struct Output {
    State state = State::Off;
    bool enabled = false;
    bool active = false;
    double pitch = 0.0;
    double roll = 0.0;
};
class Controller {
public:
    Output output;
    void reset() { *this = Controller{}; }
    void select(bool enabled) {
        if (!enabled) reset();
        else if (!output.enabled) {
            output.enabled = true;
            output.state = State::Unavailable;
        }
    }
    void override() {
        if (output.enabled) release();
    }
    Output update(const Frame& frame, const Threat& threat, double dt) {
        if (!output.enabled || output.state == State::Released) return output;
        if (!valid(frame, dt) || !frame.eligible || !threat.valid) {
            // Lost inputs or supplies require a new deliberate OFF/ON action,
            // including when armed: power restoration cannot create a takeover.
            release();
            return output;
        }
        if (frame.pilot_override) { release(); return output; }
        if (!output.active) {
            output.state = State::Armed;
            // Early trigger is an explicit mod policy. Do not reuse the advisory
            // director's later condition that both modeled escapes already hit.
            if (!imminent(threat)) return output;
            output.active = true;
        }
        elapsed += dt;
        clear_time = !threat.impact && frame.gamma > 0.035 ? clear_time + dt : 0.0;
        if (clear_time >= 1.0 || elapsed >= 15.0) { release(); return output; }
        control(frame);
        return output;
    }
private:
    double elapsed = 0.0;
    double clear_time = 0.0;
    static bool imminent(const Threat& threat) {
        return threat.impact && std::isfinite(threat.impact_seconds) &&
            threat.impact_seconds >= 0.0 && threat.impact_seconds <= 10.0;
    }
    static bool valid(const Frame& frame, double dt) {
        return std::isfinite(dt) && dt > 0.0 && dt <= .1 &&
            std::isfinite(frame.bank) && std::abs(frame.bank) <= 3.142 &&
            std::isfinite(frame.roll_rate) && std::abs(frame.roll_rate) <= 10.0 &&
            std::isfinite(frame.pitch_rate) && std::abs(frame.pitch_rate) <= 10.0 &&
            std::isfinite(frame.gamma) && std::abs(frame.gamma) <= 1.571;
    }
    void release() {
        output.active = false;
        output.pitch = output.roll = 0.0;
        output.state = State::Released;
    }
    void control(const Frame& frame) {
        output.state = std::abs(frame.bank) > .175 ? State::Roll : State::Pull;
        output.roll = std::clamp(-frame.bank * 1.4 - frame.roll_rate * .45, -1.0, 1.0);
        // Flight-path/rate feedback avoids an unqualified normal-G convention.
        // Existing FBW, actuator rates and physical supply retain final authority.
        const double rate = output.state == State::Pull ?
            std::clamp((.20943951023931956 - frame.gamma) * 1.2, 0.0, .35) : 0.0;
        output.pitch = std::clamp((rate - frame.pitch_rate) * 3.0, -1.0, 1.0);
    }
};
} // namespace RaptorGCAS
