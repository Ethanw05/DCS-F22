// GPL-3.0-or-later. Parameter access stays on the caller's cockpit thread.
#pragma once
#include "TacticalTypes.h"
#include <string>

namespace Tactical {
struct Ports {
    void *owner{};
    void *(*resolve)(void *, const char *){};
    bool (*read)(void *, void *, double &){};
    bool (*write)(void *, void *, double){};
    bool (*text)(void *, void *, char *, unsigned){};
};
template <class Schema> class Block {
    std::array<void *, Schema::count> handles_{};
    std::array<double, Schema::count> previous_{};
    std::bitset<Schema::count> known_{};
    Ports ports_{};

  public:
    bool bind(const Ports &ports, const std::string &prefix) {
        ports_ = ports;
        known_.reset();
        bool complete = true;
        for (unsigned i = 0; i < Schema::count; ++i) {
            handles_[i] = ports.resolve(ports.owner, (prefix + Schema::names[i]).c_str());
            complete = complete && handles_[i] != nullptr;
        }
        return complete;
    }
    double get(unsigned field) const noexcept {
        double value{};
        return ports_.read && ports_.read(ports_.owner, handles_[field], value) && std::isfinite(value) ? value
                                                                                                        : absent;
    }
    bool text(unsigned field, char *buffer, unsigned size) const noexcept {
        double numeric{};
        // Lua's parameter getter returns numeric storage as a number. Do not
        // turn an unset numeric zero into a fabricated emitter type "0".
        if (ports_.read && ports_.read(ports_.owner, handles_[field], numeric))
            return false;
        return ports_.text && ports_.text(ports_.owner, handles_[field], buffer, size);
    }
    bool set(unsigned field, double value, bool force = false) noexcept {
        if (!std::isfinite(value))
            return false;
        if (!force && known_[field] && previous_[field] == value)
            return true;
        if (!ports_.write || !ports_.write(ports_.owner, handles_[field], value))
            return false;
        previous_[field] = value;
        known_.set(field);
        return true;
    }
    void invalidate() noexcept {
        known_.reset();
    }
};
int label_code(const char *) noexcept;
int display_affiliation(const Result &, const Track &, double now) noexcept;
} // namespace Tactical
