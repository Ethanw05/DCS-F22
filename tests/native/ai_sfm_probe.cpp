// Read-only oracle: actual EFM engine owners, compiled outside the runtime DLL.
#include "EngineController.h"
#include "ThrustDeck.h"
#include "ai_sfm_data.h"
#include <iomanip>
#include <iostream>

template <typename Values>
double sample(const Values& values, double mach) {
    const auto& axis = FM_DATA::mach_table;
    if (mach <= axis.front()) return values[0];
    for (std::size_t i = 1; i < axis.size(); ++i) {
        if (mach <= axis[i]) {
            const double t = (mach - axis[i - 1]) / (axis[i] - axis[i - 1]);
            return values[i - 1] + t * (values[i] - values[i - 1]);
        }
    }
    return values[axis.size() - 1];
}

int main() {
    double mach = 0, ratio = 0, sound = 0, spool = 0;
    std::cout << std::setprecision(17);
    for (unsigned count = 0; count < 20000 && std::cin >> mach >> ratio >> sound >> spool; ++count) {
        if (!std::isfinite(mach) || mach < 0 || mach > 3.9 || ratio <= 0 || ratio > 1.1 ||
            sound < 250 || sound > 350 || spool < .67 || spool > 1.1) return 2;
        const double dry = RaptorVehicle::installed_thrust(112654,
            RaptorVehicle::continue_thrust(sample(FM_DATA::max_thrust, mach), mach, 1.8, 230000),
            mach * sound);
        const double ab = RaptorVehicle::installed_thrust(155688,
            RaptorVehicle::continue_thrust(sample(FM_DATA::ab_thrust, mach), mach, 2.2, 536500),
            mach * sound);
        RaptorVehicle::EngineController engine;
        engine.spool = spool;
        engine.burning = engine.augmentation_available = engine.start_state.fuel_valve = true;
        engine.augmentation = 1;
        std::cout << 2 * engine.thrust_n(sample(FM_DATA::idle_thrust, mach), dry, ab) * ratio
                  << ' ' << 2 * engine.fuel_flow_kg_s(ratio, mach) << '\n';
    }
    return 0;
}
