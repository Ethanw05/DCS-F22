// GPL-3.0-or-later. Standalone pressure altimeter driven by the public EFM atmosphere callback.
#include "NativeAltimetry.h"
#include "NativeDiagnostics.h"
#include "NativeHostAccess.h"
#include <Cockpit/CockpitAPI_Declare.h>
#include <Windows.h>
#include <cmath>
namespace NativeAltimetry { namespace {
// Shared model clock; false when World.dll or its clock is unavailable.
bool clock_now(double& now){return NativeHostAccess::model_time(now);}
// The main altimeter's request result for this model time, reused by the standby.
double request_checked_at=NAN;bool request_accepted=false;
// Datum height for the last selected setting (same for main and standby).
double datum_selected=NAN,datum_height=0;
// Transport ages in model seconds; mirror Altitude_Snapshot.lua maximum_age/future_tolerance.
constexpr double result_max_age = .2;
constexpr double future_tolerance = .01;
// Cockpit parameter handles, resolved once per spawn (no per-access string key).
struct Param { const char* name; void* handle; };
Param request_valid{"F22_ALT_PRESSURE_REQUEST_VALID", nullptr};
Param request_mmhg{"F22_ALT_PRESSURE_MMHG", nullptr};
Param request_time{"F22_ALT_PRESSURE_REQUEST_TIME", nullptr};
Param standby_failure{"F22_ALT_STANDBY_FAILURE", nullptr};
Param native_valid{"F22_ALTIMETER_NATIVE_VALID", nullptr};
Param native_ready{"F22_ALTIMETER_NATIVE_READY", nullptr};
Param native_reason{"F22_ALTIMETER_NATIVE_REASON", nullptr};
Param actual_mmhg{"F22_ALT_ACTUAL_PRESSURE_MMHG", nullptr};
Param native_baro{"F22_ALT_NATIVE_BARO_M", nullptr};
Param result_time{"F22_ALTIMETER_RESULT_TIME", nullptr};
Param standby_reason{"F22_ALT_STANDBY_NATIVE_REASON", nullptr};
Param standby_metres{"F22_ALT_STANDBY_NATIVE_M", nullptr};
Param standby_stamp_param{"F22_ALT_STANDBY_NATIVE_STAMP", nullptr};
Param standby_valid{"F22_ALT_STANDBY_NATIVE_VALID", nullptr};
Param diagnostics_switch{NativeDiagnostics::switch_param, nullptr};
Param* const all_params[] = {&request_valid, &request_mmhg, &request_time, &standby_failure,
    &native_valid, &native_ready, &native_reason, &actual_mmhg, &native_baro, &result_time,
    &standby_reason, &standby_metres, &standby_stamp_param, &standby_valid, &diagnostics_switch};
double stamp=-100,value=0,selected=760;bool valid=false;
double standby_stamp=-100,standby_value=0;
void* handle(EDPARAM&p,Param&param){if(!param.handle)param.handle=p.getParamHandle(param.name);return param.handle;}
void put(EDPARAM&p,Param&param,double v){p.setParamNumber(handle(p,param),v);}
// 11-L12: the reason codes have no cockpit or test reader; publish them only
// while the shared diagnostics switch (NativeDiagnostics.h) is on.
void put_reason(EDPARAM&p,Param&param,double v){
 double on=0;
 if(p.getParamNumber(handle(p,diagnostics_switch),on)&&on>.5)put(p,param,v);
}
// U.S. Standard Atmosphere 1976, Part 1. The admitted pressure range stays below 32 km.
// Altimeter setting shifts the datum independently of the standard atmosphere.
double pressure_height(double pa) {
 constexpr double gravity = 9.80665;
 constexpr double gas_constant = 287.05287;
 constexpr double sea_temperature = 288.15;
 constexpr double layer_temperature = 216.65;
 constexpr double tropospheric_lapse = 0.0065;
 constexpr double upper_lapse = 0.001;
 static const double pressure_at_11km = 101325.0 *
     std::pow(layer_temperature / sea_temperature, gravity / (gas_constant * tropospheric_lapse));
 static const double pressure_at_20km = pressure_at_11km *
     std::exp(-9000.0 * gravity / (gas_constant * layer_temperature));
 if (pa >= pressure_at_11km) {
  return sea_temperature / tropospheric_lapse *
      (1.0 - std::pow(pa / 101325.0, gas_constant * tropospheric_lapse / gravity));
 }
 if (pa >= pressure_at_20km) {
  return 11000.0 - gas_constant * layer_temperature / gravity * std::log(pa / pressure_at_11km);
 }
 return 20000.0 + layer_temperature / upper_lapse *
     std::expm1(-gas_constant * upper_lapse / gravity * std::log(pa / pressure_at_20km));
}
bool pressure_sample(double pa) {
 return std::isfinite(pa) && pa >= 1000 && pa <= 120000;
}
bool pressure_request(EDPARAM& p, double now) {
 double active = 0, request = 0, time = 0;
 if (!p.getParamNumber(handle(p, request_valid), active)) return false;
 if (active == 0) return true;
 if (active != 1 || !p.getParamNumber(handle(p, request_mmhg), request)
     || !p.getParamNumber(handle(p, request_time), time)) return false;
 if (!std::isfinite(request) || request < 650 || request > 820 ||
     !std::isfinite(time) || now < time - future_tolerance || now - time > result_max_age) return false;
 selected = request;
 return true;
}
bool standby_healthy(EDPARAM& p) {
 double failure = NAN;
 return p.getParamNumber(handle(p, standby_failure), failure) && failure == 0;
}
double datum() {
 if (selected != datum_selected) { datum_selected = selected; datum_height = pressure_height(selected * 101325 / 760); }
 return datum_height;
}
}
void reset(){for(auto* param:all_params)param->handle=nullptr;valid=false;stamp=-100;value=0;selected=760;
 standby_stamp=-100;standby_value=0;request_checked_at=NAN;request_accepted=false;datum_selected=NAN;datum_height=0;}
void update(EDPARAM&p,double static_pressure_pa,bool sample_valid){
 const auto unavailable=[&](int reason){valid=false;put(p,native_valid,0);put(p,native_ready,0);put_reason(p,native_reason,reason);};
 // Preserve the last fresh healthy publication while solving the next sample.
 // Concurrent cockpit readers must not see a manufactured invalid pulse each frame.
 double now=NAN;
 if(!clock_now(now)){unavailable(1);return;}
 if(!sample_valid||!pressure_sample(static_pressure_pa)){unavailable(6);return;}
 request_checked_at=now;request_accepted=pressure_request(p,now);
 if(!request_accepted){unavailable(5);return;}
 value=pressure_height(static_pressure_pa)-datum();
 if(!std::isfinite(value)||value< -3000||value>32000){unavailable(6);return;}
 stamp=now;valid=true;
 put(p,actual_mmhg,selected);put(p,native_baro,value);
 put(p,result_time,now);put_reason(p,native_reason,0);
 put(p,native_ready,1);put(p,native_valid,1);
}
void update_standby(EDPARAM& p, double static_pressure_pa, bool sample_valid) {
 double now = NAN;
 int reason = 0;
 if (!clock_now(now)) reason = 1;
 else if (!sample_valid || !standby_healthy(p) || !pressure_sample(static_pressure_pa)) reason = 6;
 // Same model time as the main altimeter: reuse its parse of the shared request.
 else if (!(now == request_checked_at ? request_accepted : pressure_request(p, now))) reason = 5;
 if (reason == 0) {
  const double computed = pressure_height(static_pressure_pa) - datum();
  if (!std::isfinite(computed) || computed < -3000 || computed > 32000) reason = 6;
  else { standby_value = computed; standby_stamp = now; }
 }
 put_reason(p, standby_reason, reason);
 put(p, standby_metres, standby_value);
 put(p, standby_stamp_param, standby_stamp);
 put(p, standby_valid, reason == 0 ? 1 : 0);
}
bool altitude(double& metres){double now=NAN;if(!valid||!clock_now(now))return false;
 if(now<stamp||now-stamp>result_max_age)return false;metres=value;return true;}
bool model_time(double& seconds) { return clock_now(seconds); }

}
