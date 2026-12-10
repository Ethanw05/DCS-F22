// R-FLT-004/006/007, D-R-FLT-002/003. Independent conservation and refusal oracle.
#include "flight_assert.h"
#include "FuelSystem.h"
#include "VehiclePower.h"
#include "VehicleEnvironment.h"
#include "VehicleConfiguration.h"
#include "BrakeEnergy.h"
#include "GroundContact.h"
#include <array>
#include <iostream>
#include <limits>

namespace {
using namespace RaptorVehicle;
using Totals = std::array<double, 4>;
Totals inventory(const FuelSystem& fuel, double external) {
    Totals result{external, 4 * external, 0, 2 * external};
    for (const auto& cell : fuel.cells) {
        result[0] += cell.quantity_kg;
        for (std::size_t axis = 0; axis < 3; ++axis)
            result[axis + 1] += cell.quantity_kg * cell.position_m[axis];
        flight_require(cell.quantity_kg >= 0 && cell.quantity_kg <= cell.capacity_kg,
            "Fuel cell escaped its finite capacity");
    }
    return result;
}
Totals drain(MassLedger& ledger) {
    Totals result{};
    MassTransaction transaction;
    unsigned count = 0;
    while (ledger.pop(transaction)) {
        flight_require(++count <= 64, "Mass ledger exceeded its declared capacity");
        result[0] += transaction.kg;
        result[1] += transaction.kg * transaction.x_m;
        result[2] += transaction.kg * transaction.y_m;
        result[3] += transaction.kg * transaction.z_m;
    }
    return result;
}
void conservation_campaign() {
    FuelSystem fuel;
    fuel.set_internal(4100);
    MassLedger ledger;
    double external = 600, expected_mass = 4700;
    unsigned random = 1729;
    double maximum_error = 0;
    for (unsigned event = 0; event < 20000; ++event) {
        const auto before = inventory(fuel, external);
        random = 1664525u * random + 1013904223u;
        const double request = static_cast<double>((random >> 8) % 1000) / 127.0;
        switch (event % 4) {
        case 0: expected_mass -= fuel.burn(event % 3, request, false, ledger); break;
        case 1: expected_mass += fuel.accept_internal(request, ledger); break;
        case 2: fuel.transfer_internal(request, ledger); break;
        default: external -= fuel.transfer_external(external, {4, 0, 2}, request, ledger); break;
        }
        const auto after = inventory(fuel, external);
        const auto removed = drain(ledger);
        for (std::size_t field = 0; field < 4; ++field) {
            const double error = std::abs(before[field] - after[field] - removed[field]);
            maximum_error = std::max(maximum_error, error);
            flight_require(error < 1e-8, "Fuel mass/first moment disagrees with host ledger");
        }
        flight_require(flight_close(after[0], expected_mass), "Independent running fuel ledger failed");
    }
    std::cout << "Fuel:20000events, max mass/moment identity error=" << maximum_error << '\n';
}
void capacity_refusal() {
    FuelSystem fuel;
    fuel.set_internal(4100);
    const auto before = inventory(fuel, 0);
    MassLedger ledger;
    for (unsigned i = 0; i < 64; ++i)
        flight_require(ledger.add(1, 100 + i, 0, 0), "Cannot fill ledger to declared bound");
    flight_require(fuel.burn(1, 10, false, ledger) == 0, "Full ledger removed unreported fuel");
    fuel.transfer_internal(40, ledger);
    flight_require(inventory(fuel, 0) == before, "Refused transfer changed half its resource state");
    flight_require(!ledger.transfer(1, {1000, 0, 0}, {1001, 0, 0}), "Full ledger accepted paired transfer");
    const auto unchanged = drain(ledger);
    flight_require(unchanged[0] == 64 && unchanged[1] == 64 * 100 + 63 * 64 / 2,
        "Refused paired transaction partially changed ledger");
    flight_require(fuel.burn(1, 10, false, ledger) == 10, "Freed capacity did not admit a fresh burn");
    flight_require(drain(ledger)[0] == 10, "Recovered burn was not charged once");
}
void shared_feed_endurance() {
    FuelSystem fuel;
    MassLedger ledger;
    fuel.set_internal(FuelSystem::capacity_kg);
    fuel.boost = 1;
    for (unsigned step = 0; step < 2400 && fuel.feed_available(true, false); ++step) {
        const auto before = inventory(fuel, 0);
        fuel.transfer_internal(25, ledger);
        const auto delivered = fuel.burn_engines({2, 2}, false, ledger);
        const auto after = inventory(fuel, 0);
        const auto removed = drain(ledger);
        flight_require(delivered[0] > 0 && flight_close(delivered[0], delivered[1]),
            "An engine starved prematurely or common feed was allocated asymmetrically");
        for (std::size_t field = 0; field < 4; ++field)
            flight_require(flight_close(before[field] - after[field], removed[field]),
                "Common feed burn bypassed the mass/first-moment ledger");
    }
    flight_require(flight_close(fuel.internal_kg(), 3 * FuelSystem::unusable_feed_kg),
        "Common feed left usable fuel stranded");
    fuel.set_internal(0);
    flight_require(fuel.accept_internal(20, ledger) == 20 && fuel.feed_available(false, false) &&
        !fuel.feed_available(false, true), "Low-quantity refill or isolation did not qualify common feed");
    const auto partial = fuel.burn_engines({4, 2}, false, ledger);
    flight_require(partial[0] == 4 && partial[1] == 2, "Incremental refuel was not usable by both engines");
}
void staggered_ground_contact() {
    GroundContact contact;
    const std::array<double, 3> down{1, 1, 1};
    contact.sample(0, 0, 0, 0, 0, 1);
    contact.update(down, 1, true, 1);
    flight_require(!contact.valid, "A single unloaded wheel proved airborne with stale main gear");
    contact.sample(1, .1, 0, 1000, 0, 1);
    contact.update(down, 1, true, 1);
    flight_require(contact.valid && contact.loaded, "Qualified single-wheel loading did not prove WOW");
    // DCS reports ~15.4 kN on fully extended legs in flight: no compression, no contact.
    for (std::size_t wheel = 0; wheel < down.size(); ++wheel) contact.sample(wheel, 0, 0, 15375, 0, 1.5);
    contact.update(down, 5, true, 1.5);
    flight_require(contact.valid && !contact.loaded, "Extended-leg force without compression proved WOW");
    for (std::size_t wheel = 0; wheel < down.size(); ++wheel) contact.sample(wheel, 0, 0, 0, 0, 2);
    contact.update(down, 1, true, 2);
    flight_require(contact.valid && !contact.loaded, "Fresh unloaded legs did not establish airborne");
}
void stored_energy() {
    const double nan = std::numeric_limits<double>::quiet_NaN();
    for (double bad : {nan, std::numeric_limits<double>::infinity(), -1.0, 1.1}) {
        for (bool air_request : {false, true}) {
            StoredEnergy ses;
            flight_require(!ses.consume(air_request ? bad : 0, air_request ? 0 : bad),
                "Invalid stored-energy request accepted");
            flight_require(ses.air == 1 && ses.start_fuel == 1, "Rejected request changed a reserve");
        }
    }
    StoredEnergy ses;
    flight_require(ses.consume(1, 1), "Exact finite reserve exhaustion refused");
    flight_require(ses.air == 0 && ses.start_fuel == 0 && !ses.consume(.01, 0),
        "Exhausted reserve created another action");
    ses.recharge(1, false, false);
    flight_require(ses.air == 0 && ses.start_fuel == 0, "Absent source recharged SES");
    ses.recharge(1, true, true);
    flight_require(ses.air > 0 && ses.start_fuel > 0, "Qualified source could not recharge SES");
}
void source_loss_and_zero_time() {
    Power power;
    StoredEnergy ses;
    PowerFaults faults;
    power.requests.battery = power.requests.apu = true;
    for (unsigned i = 0; i < 600; ++i) power.update(.02, 0, 0, true, true, faults, ses);
    flight_require(power.apu_running && power.main && power.apu_hydraulics,
        "Finite ground APU did not supply its declared services");
    faults.apu = true;
    power.update(.02, 0, 0, true, true, faults, ses);
    faults.apu = false;
    for (unsigned i = 0; i < 600; ++i) power.update(.02, 0, 0, true, true, faults, ses);
    flight_require(!power.apu_running && power.apu_inhibit, "Source restoration replayed old APU consent");
    const auto before = power;
    for (double dt : {0.0, -1.0, std::numeric_limits<double>::quiet_NaN()}) {
        power.update(dt, .7, .7, true, true, faults, ses);
        flight_require(power.soc == before.soc && power.apu_spool == before.apu_spool &&
            power.apu_inhibit == before.apu_inhibit, "Invalid/zero dt advanced source state");
    }
    power.requests.apu = false; power.update(.02, 0, 0, true, true, faults, ses);
    power.requests.apu = true;
    for (unsigned i = 0; i < 600; ++i) power.update(.02, 0, 0, true, true, faults, ses);
    flight_require(power.apu_running, "Fresh APU consent did not recover qualified service");
}
void oxygen_endpoint() {
    Environment environment;
    environment.reset(true);
    EnvironmentInputs input;
    input.atmosphere_valid = input.kinematics_valid = true;
    input.oxygen_failed = true;
    environment.backup_reserve = .02 / 600;
    environment.update(input, .02);
    flight_require(environment.backup_reserve == 0 && !environment.backup,
        "Exhaustion endpoint retained backup authority");
    // Residual plenum gas lasts oxygen_flow_stop_s after OBOGS stops, no longer.
    for (unsigned i = 0; i < 1000; ++i) environment.update(input, .02);
    flight_require(!environment.oxygen_flow && environment.oxygen_delivery_pa == 0,
        "Exhaustion endpoint retained oxygen authority");
    environment.service_oxygen();
    input.atmosphere_valid = false;
    environment.update(input, .02);
    flight_require(!environment.valid && environment.backup && environment.backup_reserve < 1,
        "Independent backup oxygen failed with environment provenance");
    const double reserve = environment.backup_reserve;
    environment.update(input, 0);
    flight_require(environment.backup_reserve == reserve, "Zero time consumed oxygen");
}
void abos_bottles_and_switch() {
    EnvironmentInputs input;
    input.atmosphere_valid = input.kinematics_valid = true;
    input.powered = input.on_ground = true;
    Environment cold;
    cold.reset(false);
    flight_require(cold.abos_switch == AbosSwitch::Off, "Cold aircraft did not spawn with ABOS OFF");
    flight_require(cold.abos_left_psi() >= 1400 && cold.abos_left_psi() <= 1800 &&
        cold.abos_right_psi() >= 1400 && cold.abos_right_psi() <= 1800 && !cold.abos_low(),
        "Serviced ABOS bottles are outside the published full range");
    for (unsigned i = 0; i < 3000; ++i) cold.update(input, .02);
    flight_require(cold.backup_reserve == 1 && !cold.backup, "ABOS OFF depleted on ground power");
    // AFMAN 3.4.3: switch out of OFF with electrical power before start.
    cold.abos_switch = AbosSwitch::Auto;
    for (unsigned i = 0; i < 3000; ++i) cold.update(input, .02);
    flight_require(cold.backup && cold.abos_left_psi() < 1650 && cold.abos_right_psi() < 1650,
        "ABOS left in AUTO with ground power did not deplete");
    input.powered = false;
    const double held = cold.backup_reserve;
    cold.update(input, .02);
    flight_require(cold.backup_reserve == held, "Unpowered cold ABOS AUTO consumed the bottles");
    input.powered = true;
    for (unsigned i = 0; i < 30000 && !cold.abos_low(); ++i) cold.update(input, .02);
    flight_require(cold.abos_low() && cold.abos_left_psi() < abos_minimum_psi,
        "Low ABOS pressure was not reported below 900 PSI");
    cold.abos_switch = AbosSwitch::Off;
    const double off = cold.backup_reserve;
    cold.update(input, .02);
    flight_require(cold.backup_reserve == off && !cold.backup, "ABOS OFF kept flowing");
    cold.abos_switch = AbosSwitch::On;
    cold.update(input, .02);
    flight_require(cold.backup && cold.backup_reserve < off, "ABOS ON did not flow");
}
void bleed_leak_cascade() {
    EnvironmentInputs input;
    input.atmosphere_valid = input.kinematics_valid = input.canopy_valid = true;
    input.ambient_pa = 30000; input.ambient_k = 230; input.tas_mps = 250;
    input.internal_fuel_kg = 3000; input.canopy_position = 0;
    input.powered = input.left_bleed = input.right_bleed = true;
    Environment environment;
    environment.reset(true);
    environment.abos_switch = AbosSwitch::Off; // isolate the OBOGS timeline
    for (unsigned i = 0; i < 500; ++i) environment.update(input, .02);
    flight_require(environment.obogs && environment.oxygen_flow && !environment.bleed_isolated &&
        !environment.caution_bleed_hot && !environment.caution_obogs_fail, "Healthy bleed baseline failed");
    input.bleed_leak = true;
    double t = 0;
    const auto advance = [&](double until) {
        while (t < until - 1e-9) { environment.update(input, .02); t += .02; }
    };
    advance(1);
    flight_require(environment.caution_bleed_hot && environment.bleed_isolated &&
        !environment.conditioned_air && !environment.obogs, "Leak did not close the bleed valves");
    flight_require(!environment.caution_obogs_fail && environment.oxygen_flow, "OBOGS FAIL or flow loss too early");
    input.bleed_leak = false; // the leak indication clears; the valves stay closed
    advance(4);
    flight_require(!environment.caution_bleed_hot && environment.bleed_isolated &&
        !environment.conditioned_air, "C BLEED HOT did not clear at 3 s or the valves reopened");
    advance(6);
    flight_require(environment.caution_obogs_fail && environment.oxygen_flow, "OBOGS FAIL missing at +5 s");
    advance(20);
    flight_require(!environment.oxygen_flow && environment.oxygen_delivery_pa == 0,
        "Mask flow continued past +19 s without backup oxygen");
    advance(54);
    flight_require(!environment.caution_cabin_pressure && !environment.caution_air_cooling,
        "Cabin or cooling caution too early");
    advance(56);
    flight_require(environment.caution_cabin_pressure && !environment.caution_air_cooling,
        "CABIN PRESSURE missing at +55 s");
    advance(61);
    flight_require(environment.caution_air_cooling, "AIR COOLING missing at +60 s");
    flight_require(environment.cabin_overpressure_pa < 1000, "Cabin stayed pressurized without bleed air");
    // Remedy: backup oxygen restores mask flow; the bleed loss is permanent.
    environment.abos_switch = AbosSwitch::Auto;
    environment.update(input, .02);
    flight_require(environment.backup && environment.oxygen_flow && environment.bleed_isolated,
        "ABOS did not restore oxygen after the bleed loss");
}
void transfer_clock_and_brakes() {
    Configuration config;
    config.last_transfer_s = 5;
    config.update(.02, false, true, true, 1, 4);
    flight_require(!config.refuel_transfer, "Future transfer survived clock rollback");
    config.update(.02, false, true, true, 1, 5.2);
    flight_require(config.refuel_transfer, "Recent actual transfer was lost");
    config.update(.02, false, true, true, 1, 5.5);
    flight_require(!config.refuel_transfer, "Expired transfer remained active");
    BrakeEnergy brake;
    brake.normal_force_n = 100000;
    brake.update(1, 50, 15, true, .02);
    const double work = brake.energy_j;
    brake.update(1, 50, 15, false, .02);
    brake.update(1, 0, 15, true, .02);
    flight_require(brake.energy_j == work && work > 0, "Stale/unloaded/resting wheel invented brake work");
    brake.tire_failed = true;
    const double heat = brake.temperature_c;
    brake.repair_tire();
    flight_require(!brake.tire_failed && brake.temperature_c == heat, "Repair cooled brake disc");
}
}
int main() {
    try {
        conservation_campaign(); capacity_refusal(); shared_feed_endurance();
        stored_energy(); staggered_ground_contact();
        source_loss_and_zero_time(); oxygen_endpoint(); abos_bottles_and_switch(); bleed_leak_cascade(); transfer_clock_and_brakes();
        std::cout << "Finite resource normal/limit/refusal/failure/recovery cases passed\n";
        return 0;
    } catch (const std::exception& error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
