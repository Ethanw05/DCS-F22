// GPL-3.0-or-later. No DCS pointers or parameter calls enter a worker thread.
#include "NativeTactical.h"
#include "Cockpit/CockpitAPI_Declare.h"
#include "NativeAltimetry.h"
#include "TacticalSystem.h"
#include <chrono>
namespace NativeTactical {
namespace {
Tactical::System system;
Tactical::Block<Tactical::NativeStatus> status;
EDPARAM *owner{};
std::uint64_t epoch{};
bool bound{};
double peak{};
void *resolve(void *p, const char *name) {
    return static_cast<EDPARAM *>(p)->getParamHandle(name);
}
bool read(void *p, void *handle, double &value) {
    return static_cast<EDPARAM *>(p)->getParamNumber(handle, value);
}
bool write(void *p, void *handle, double value) {
    return static_cast<EDPARAM *>(p)->setParamNumber(handle, value);
}
bool text(void *p, void *handle, char *value, unsigned size) {
    return static_cast<EDPARAM *>(p)->getParamString(handle, value, size);
}
} // namespace
void reset() noexcept {
    system.retire();
    bound = false;
    owner = nullptr;
    epoch = 0;
    peak = 0;
}
void command(int value) noexcept {
    if (bound)
        system.command(value);
}
void update(EDPARAM &p) noexcept {
    using S = Tactical::NativeStatus;
    if (!p.numericReady() || !p.publicationReady()) {
        reset();
        return;
    }
    try {
        if (!bound || owner != &p || epoch != p.epoch()) {
            const Tactical::Ports ports{&p, resolve, read, write, text};
            const bool status_bound = status.bind(ports, "F22_TACTICAL_NATIVE_");
            bound = system.bind(ports) && status_bound;
            owner = &p;
            epoch = p.epoch();
            peak = 0;
        }
        double now{};
        if (!bound || !NativeAltimetry::model_time(now)) {
            if (bound)
                system.unavailable();
            status.set(S::READY, 0, true);
            status.set(S::FAILURE, 1, true);
            return;
        }
        const auto start = std::chrono::steady_clock::now();
        const bool okay = system.update(now);
        const double microseconds =
            std::chrono::duration<double, std::micro>(std::chrono::steady_clock::now() - start).count();
        peak = std::max(peak, microseconds);
        status.set(S::SCHEMA, 1);
        status.set(S::INPUT_SEQUENCE, system.sequence());
        status.set(S::GENERATION, system.generation());
        status.set(S::TIME, now);
        status.set(S::UPDATE_US, microseconds);
        status.set(S::PEAK_US, peak);
        status.set(S::FAILURE, okay ? 0 : 2);
        status.set(S::READY, okay ? 1 : 0, true);
    } catch (...) {
        // Initialization may allocate parameter names. Fail closed across the host ABI.
        system.retire();
        bound = false;
        status.set(S::READY, 0, true);
        status.set(S::FAILURE, 3, true);
    }
}
} // namespace NativeTactical
