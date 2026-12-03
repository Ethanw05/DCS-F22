// GPL-3.0-or-later. Standalone pressure altimeter driven by the public EFM atmosphere callback.
#include "NativeAltimetry.h"
#include <Cockpit/CockpitAPI_Declare.h>
#include <Windows.h>
#include <cmath>
#include <map>
#include <string>
namespace NativeAltimetry { namespace {
using Clock=double(__cdecl*)();
Clock clock_fn{};
std::map<std::string,void*> handles;
double stamp=-100,value=0,selected=760;bool valid=false;
double standby_stamp=-100,standby_value=0;
void* handle(EDPARAM&p,const char*n){auto&h=handles[n];if(!h)h=p.getParamHandle(n);return h;}
void put(EDPARAM&p,const char*n,double v){p.setParamNumber(handle(p,n),v);}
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
 if (!p.getParamNumber(handle(p, "F22_ALT_PRESSURE_REQUEST_VALID"), active)) return false;
 if (active == 0) return true;
 if (active != 1 || !p.getParamNumber(handle(p, "F22_ALT_PRESSURE_MMHG"), request)
     || !p.getParamNumber(handle(p, "F22_ALT_PRESSURE_REQUEST_TIME"), time)) return false;
 if (!std::isfinite(request) || request < 650 || request > 820 ||
     !std::isfinite(time) || now < time - .01 || now - time > .2) return false;
 selected = request;
 return true;
}
bool standby_healthy(EDPARAM& p) {
 double failure = NAN;
 const auto read = p.ed_param_api.pfn_ed_cockpit_parameter_value_to_number;
 const auto fault = handle(p, "F22_ALT_STANDBY_FAILURE");
 return fault && read && read(fault, failure, false) && failure == 0;
}
}
void reset(){handles.clear();valid=false;stamp=-100;value=0;selected=760;clock_fn=nullptr;
 standby_stamp=-100;standby_value=0;}
void update(EDPARAM&p,double static_pressure_pa,bool sample_valid){
 const auto unavailable=[&](int reason){valid=false;put(p,"F22_ALTIMETER_NATIVE_VALID",0);put(p,"F22_ALTIMETER_NATIVE_READY",0);put(p,"F22_ALTIMETER_NATIVE_REASON",reason);};
 // Preserve the last fresh healthy publication while solving the next sample.
 // Concurrent cockpit readers must not see a manufactured invalid pulse each frame.
 if(!clock_fn){auto world=GetModuleHandleW(L"World.dll");if(world)clock_fn=reinterpret_cast<Clock>(GetProcAddress(world,"?GetModelTime@wTime@@SANXZ"));}
 if(!clock_fn){unavailable(1);return;}
 const double now=clock_fn();
 if(!sample_valid||!std::isfinite(now)||!pressure_sample(static_pressure_pa)){unavailable(6);return;}
 if(!pressure_request(p,now)){unavailable(5);return;}
 value=pressure_height(static_pressure_pa)-pressure_height(selected*101325/760);
 if(!std::isfinite(value)||value< -3000||value>32000){unavailable(6);return;}
 stamp=now;valid=true;
 put(p,"F22_ALT_ACTUAL_PRESSURE_MMHG",selected);put(p,"F22_ALT_NATIVE_BARO_M",value);
 put(p,"F22_ALTIMETER_RESULT_TIME",now);put(p,"F22_ALTIMETER_NATIVE_REASON",0);
 put(p,"F22_ALTIMETER_NATIVE_READY",1);put(p,"F22_ALTIMETER_NATIVE_VALID",1);
}
void update_standby(EDPARAM& p, double static_pressure_pa, bool sample_valid) {
 const double now = clock_fn ? clock_fn() : NAN;
 int reason = 0;
 if (!clock_fn || !std::isfinite(now)) reason = 1;
 else if (!sample_valid || !standby_healthy(p) || !pressure_sample(static_pressure_pa)) reason = 6;
 else if (!pressure_request(p, now)) reason = 5;
 if (reason == 0) {
  const double computed = pressure_height(static_pressure_pa) - pressure_height(selected * 101325 / 760);
  if (!std::isfinite(computed) || computed < -3000 || computed > 32000) reason = 6;
  else { standby_value = computed; standby_stamp = now; }
 }
 put(p, "F22_ALT_STANDBY_NATIVE_REASON", reason);
 put(p, "F22_ALT_STANDBY_NATIVE_M", standby_value);
 put(p, "F22_ALT_STANDBY_NATIVE_STAMP", standby_stamp);
 put(p, "F22_ALT_STANDBY_NATIVE_VALID", reason == 0 ? 1 : 0);
}
bool altitude(double& metres){if(!valid||!clock_fn)return false;double now=clock_fn();
 if(!std::isfinite(now)||now<stamp||now-stamp>.2)return false;metres=value;return true;}
bool model_time(double& seconds) {
 if (!clock_fn) return false;
 seconds = clock_fn();
 return std::isfinite(seconds);
}

}
