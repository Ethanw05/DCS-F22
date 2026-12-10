#pragma once

#include "VehicleSystems.h"
#include "FuelSystem.h"

namespace RaptorVehicle {
// The SDK unit is known, but its physiology response is not qualified. Keep
// the prior host baseline and publish effect qualification separately.
inline constexpr double oxygen_sdk_baseline_pa = 101000.0;
inline constexpr bool oxygen_effect_qualified = false;
inline constexpr bool canopy_effect_qualified = false;
// ABOS bottle figures: AFMAN 11-2F-22A Vol 3 para 3.4 gives 1400-1800 PSI as
// the full range and 900 PSI as the training minimum. The serviced pressure
// inside that range is a game estimate; both bottles are drawn evenly.
inline constexpr double abos_full_psi = 1650.0;
inline constexpr double abos_minimum_psi = 900.0;
enum class AbosSwitch { Off = 0, Auto = 1, On = 2 };
// Centre bleed duct leak sequence, timings from the public 2010 Alaska
// accident report (seconds after the C BLEED HOT caution).
inline constexpr double bleed_hot_caution_s = 3.0;
inline constexpr double obogs_fail_caution_s = 5.0;
inline constexpr double oxygen_flow_stop_s = 19.0;
inline constexpr double cabin_pressure_caution_s = 55.0;
inline constexpr double air_cooling_caution_s = 60.0;
struct EnvironmentInputs {
    double ambient_pa = 101325.0;
    double ambient_k = 288.15;
    double tas_mps = 0.0;
    double internal_fuel_kg = 0.0;
    double canopy_position = 0.0; // native host position, not another actuator
    bool canopy_locked = true;
    bool canopy_valid = false;
    bool atmosphere_valid = false; // original host provenance, not fallback range
    bool kinematics_valid = false;
    bool powered = false;
    bool left_bleed = false;
    bool right_bleed = false;
    bool apu_air = false;
    bool ecs_failed = false;
    bool cooling_failed = false;
    bool oxygen_failed = false;
    bool bleed_selected = true;
    bool defog_selected = false;
    bool backup_manual = false;
    bool modern_abos = true;
    bool on_ground = false;
    bool bleed_leak = false; // test/failure request: centre bleed duct leak
};

// Reduced-order estimate. VS03/05 establish coupled cooling/bleed/cabin paths;
// VS06 establishes automatic backup function, not reserve size or thresholds.
struct Environment {
    double cabin_overpressure_pa = 0.0;
    double cabin_absolute_pa = 101325.0;
    double equipment_c = 25.0;
    double coolant_c = 20.0;
    double fuel_sink_c = 15.0;
    double backup_reserve = 1.0;
    double oxygen_delivery_pa = 0.0;
    double fog = 0.0;
    bool conditioned_air = false;
    bool obogs = false;
    bool backup = false;
    bool thermal_fault = false;
    bool valid = false;
    bool cabin_valid = false;
    bool primary_seen = false;
    // Cockpit ABOS switch. Cold aircraft spawn OFF (AFMAN 3.4.3), running
    // aircraft spawn in AUTO.
    AbosSwitch abos_switch = AbosSwitch::Off;
    // Bleed leak: the valves close and stay closed until the aircraft is
    // respawned, although the caution itself clears after three seconds.
    bool bleed_isolated = false;
    double bleed_leak_s = 0.0;   // time since the leak was detected
    double obogs_lost_s = 0.0;   // time since OBOGS stopped producing
    bool oxygen_flow = false;    // breathing gas reaches the mask
    bool caution_bleed_hot = false;
    bool caution_obogs_fail = false;
    bool caution_cabin_pressure = false;
    bool caution_air_cooling = false;

    void reset(bool hot) {
        *this = {};
        obogs = hot;
        primary_seen = hot;
        abos_switch = hot ? AbosSwitch::Auto : AbosSwitch::Off;
        oxygen_flow = hot;
        oxygen_delivery_pa = hot ? 101000.0 : 0.0;
    }
    double abos_left_psi() const { return abos_full_psi * backup_reserve; }
    double abos_right_psi() const { return abos_full_psi * backup_reserve; }
    bool abos_low() const {
        return abos_left_psi() < abos_minimum_psi || abos_right_psi() < abos_minimum_psi;
    }
    void update_cooling(const EnvironmentInputs& input, double dt) {
        const double ambient_c = input.ambient_k - 273.15;
        const double ram = unit(input.tas_mps / 150.0);
        const double refrigeration = conditioned_air && !input.cooling_failed ? 1.0 : 0.0;
        const double sink = unit(input.internal_fuel_kg / FuelSystem::capacity_kg);
        // Estimated kJ/K capacities and kW conductances, explicit energy balance.
        const double equipment_heat_kw = input.powered ? 12.0 : 0.0;
        const double transfer_kw = 0.8 * (equipment_c - coolant_c);
        const double fuel_kw = 0.15 * sink * (coolant_c - fuel_sink_c);
        const double air_kw = (0.05 + 0.3 * ram + refrigeration) * (coolant_c - ambient_c);
        equipment_c += (equipment_heat_kw - transfer_kw) * dt / 150.0;
        coolant_c += (transfer_kw - fuel_kw - air_kw) * dt / 250.0;
        fuel_sink_c += fuel_kw * dt / (50.0 + 2.0 * input.internal_fuel_kg);
        if (equipment_c >= 85.0) thermal_fault = true;
        else if (equipment_c < 75.0) thermal_fault = false;
    }
    static bool valid_air_inputs(const EnvironmentInputs& input) {
        return input.atmosphere_valid && within(input.ambient_pa, 1.0, 2000000.0) &&
            within(input.ambient_k, 100.0, 1000.0);
    }
    static bool valid_inputs(const EnvironmentInputs& input) {
        return valid_air_inputs(input) && input.kinematics_valid &&
            within(input.canopy_position, 0.0, 1.0) &&
            within(input.tas_mps, 0.0, 5000.0) &&
            within(input.internal_fuel_kg, 0.0, FuelSystem::capacity_kg);
    }
    static bool source_available(const EnvironmentInputs& input) {
        return input.powered && input.bleed_selected && !input.ecs_failed &&
            (input.left_bleed || input.right_bleed || input.apu_air);
    }
    void update_bleed_leak(const EnvironmentInputs& input, double dt) {
        if (input.bleed_leak && !bleed_isolated) {
            bleed_isolated = true;
            bleed_leak_s = 0.0;
        } else if (bleed_isolated) {
            bleed_leak_s = std::min(bleed_leak_s + dt, 1.0e6);
        }
        caution_bleed_hot = bleed_isolated && bleed_leak_s < bleed_hot_caution_s;
        // Cabin and cooling cautions follow the report's timeline and need the
        // loss to persist: they report the consequence, not the leak itself.
        caution_cabin_pressure = bleed_isolated && bleed_leak_s >= cabin_pressure_caution_s;
        caution_air_cooling = bleed_isolated && input.powered &&
            bleed_leak_s >= air_cooling_caution_s;
    }
    void update_cabin(const EnvironmentInputs& input, double dt) {
        const bool sealed = input.canopy_locked && input.canopy_position < 0.01;
        // Estimated regulation target: at most 35 kPa differential, with an
        // approximately 75 kPa cabin target. Never interpret SAB inlet psi as cabin.
        const double target_pa = conditioned_air && sealed ?
            std::clamp(75000.0 - input.ambient_pa, 0.0, 35000.0) : 0.0;
        cabin_overpressure_pa = lag(cabin_overpressure_pa, target_pa, sealed ? 8.0 : 1.0, dt);
        cabin_absolute_pa = input.ambient_pa + cabin_overpressure_pa;
    }
    bool backup_requested(const EnvironmentInputs& input) const {
        if (input.backup_manual || abos_switch == AbosSwitch::On) return true;
        if (abos_switch != AbosSwitch::Auto || obogs || !input.modern_abos) return false;
        // AFMAN 3.4.3: with the switch out of OFF and electrical power applied
        // before start, ABOS may activate and deplete the bottles.
        return primary_seen || (input.powered && input.on_ground);
    }
    void update_oxygen(const EnvironmentInputs& input, double dt) {
        obogs = conditioned_air && !input.oxygen_failed;
        primary_seen = primary_seen || obogs;
        // A manual backup selection overrides primary delivery. Availability of
        // OBOGS remains a separate state; exhausted backup can revert to it.
        const bool use_backup = backup_reserve > 0.0 && backup_requested(input);
        if (use_backup) backup_reserve = std::max(0.0, backup_reserve - dt / 600.0);
        // Publications describe the instantaneous endpoint, not the preceding
        // interval. An exhausted reserve cannot remain active for another step.
        backup = use_backup && backup_reserve > 0.0;
        // Preserve the healthy SDK pressure baseline pending an actual host test.
        // The reserve duration is an estimate, not an ABOS hardware capacity.
        // Residual plenum gas keeps the mask supplied for a short time after
        // OBOGS stops (report: flow ended about 19 s after the first caution;
        // OBOGS FAIL, below 10 psi, at 5 s). The same times are used for any
        // OBOGS loss as an estimate.
        obogs_lost_s = obogs || !primary_seen ? 0.0 : std::min(obogs_lost_s + dt, 1.0e6);
        caution_obogs_fail = input.powered && primary_seen && !obogs &&
            obogs_lost_s >= obogs_fail_caution_s;
        oxygen_flow = obogs || backup || (primary_seen && obogs_lost_s < oxygen_flow_stop_s);
        oxygen_delivery_pa = oxygen_flow ? 101000.0 : 0.0;
    }
    void update_fog(const EnvironmentInputs& input, double dt) {
        const bool sealed = input.canopy_locked && input.canopy_position < 0.01;
        const double fog_target = input.ambient_k < 283.15 && sealed &&
            !(conditioned_air && input.defog_selected) ? 1.0 : 0.0;
        fog = lag(fog, fog_target, fog_target > fog ? 180.0 : 30.0, dt);
    }
    void update(const EnvironmentInputs& input, double dt) {
        if (!within(dt, 0.0, 1.0) || dt == 0.0) return;
        valid = valid_inputs(input);
        cabin_valid = valid && input.canopy_valid;
        update_bleed_leak(input, dt);
        conditioned_air = valid_air_inputs(input) && source_available(input) && !bleed_isolated;
        // Independent stored oxygen must survive invalid cabin/thermal inputs.
        update_oxygen(input, dt);
        if (!valid) return;
        update_cabin(input, dt);
        update_cooling(input, dt);
        update_fog(input, dt);
    }
    void service_oxygen() { backup_reserve = 1.0; }
};
} // namespace RaptorVehicle
