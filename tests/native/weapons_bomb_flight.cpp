// I-FLT-001: actual BombSight owner; vacuum planes are an independent software oracle.
#include "weapon_parameter_port.h"
#include <array>
#include <cmath>
#include <chrono>
#include <iostream>
#include "../../EFM/source/NativeAGWeapons.cpp"

namespace {
using namespace WeaponParameterPort;
unsigned aim_calls=0;
bool invalidate_during_aim=false,cancel_during_aim=false;
unsigned last_class=0,last_type=0;
unsigned bad_envelope=0;
const char* failed_handle=nullptr;
EDPARAM* retiring_parameters=nullptr;
double now=20;
void* __fastcall construct(void* object,const void*) {return object;}
void __fastcall destruct(void*) {}
void* envelope_handle(const char* name) {
    return failed_handle&&std::string(name)==failed_handle?nullptr:WeaponParameterPort::handle(name);
}
void retiring_write(void* pointer,double value) {
    WeaponParameterPort::write(pointer,value);
    if(pointer==&cells["F22_AG_BOMB_LOW_E"]&&retiring_parameters)retiring_parameters->invalidate();
}
void __fastcall type(void*,const NativeAGWeapons::Type* value) {
    last_class=value->one*10000+value->two*100+value->three;
    last_type=value->four;
}
double __cdecl clock() {return now;}
bool __fastcall aim(void*,const NativeAGWeapons::FloatVec* position,
                    const NativeAGWeapons::FloatVec* velocity,double plane,
                    double* time,NativeAGWeapons::Vec* point) {
    ++aim_calls;
    if(invalidate_during_aim) {cells["EFM_HUD_VALID"].value=0;invalidate_during_aim=false;}
    if(cancel_during_aim) {cells["F22_AG_BOMB_REQUEST_SEQUENCE"].value=8;cancel_during_aim=false;}
    *time=std::sqrt(2*(position->u-plane)/9.81);
    *point={position->n+velocity->n*(*time),plane,position->e+velocity->e*(*time)};
    if(aim_calls==2) {
        if(bad_envelope==1)return false;
        if(bad_envelope==2)point->n=std::numeric_limits<double>::quiet_NaN();
        if(bad_envelope==3)*time=-1;
        if(bad_envelope==4)point->u+=1;
    }
    return true;
}
void input() {
    physical();aim_calls=bad_envelope=0;now=20;invalidate_during_aim=cancel_during_aim=false;
    cells["F22_AG_BOMB_REQUEST_VALID"].value=1;
    cells["F22_AG_BOMB_REQUEST_SEQUENCE"].value=7;
    cells["F22_AG_BOMB_REQUEST_TIME"].value=20;
    cells["F22_AG_BOMB_REQUEST_SCHEMA"].value=2;
    cells["F22_AG_BOMB_REQUEST_STATION"].value=2;
    cells["F22_AG_BOMB_REQUEST_TYPE3"].value=9;
    cells["F22_AG_BOMB_REQUEST_TYPE4"].value=777;
    cells["F22_AG_BOMB_REQUEST_U"].value=1000;
    cells["F22_AG_BOMB_REQUEST_VN"].value=100;
    cells["F22_AG_BOMB_REQUEST_TRAJECTORY"].value=1;
}
bool require(bool condition,const char* message) {
    if(!condition)std::cerr<<message<<'\n';
    return condition;
}
unsigned envelope_cases(EDPARAM& parameters) {
    unsigned failures=0;
    for(double height:{5.0,300.0,1000.0,18000.0}) {
        input();cells["F22_AG_BOMB_REQUEST_TRAJECTORY"].value=0;
        cells["F22_AG_BOMB_REQUEST_TYPE3"].value=36;
        cells["F22_AG_BOMB_REQUEST_U"].value=height;
        NativeAGWeapons::solve(parameters,7);
        const double low=cells["F22_AG_BOMB_LOW_U"].value,high=cells["F22_AG_BOMB_HIGH_U"].value;
        failures+=!require(cells["F22_AG_BOMB_HEIGHT_ENVELOPE_VALID"].value==1&&aim_calls<=3,
                           "Guided height envelope missing or unbounded native solve count");
        failures+=!require(low<=0&&high>=0&&low>=-50&&high<=50&&height-high>=5&&height-low<=18000,
                           "Height envelope exceeded native vertical domain");
        failures+=!require(std::abs(cells["F22_AG_BOMB_LOW_T"].value-std::sqrt(2*(height-low)/9.81))<1e-6,
                           "Envelope lost native plane oracle");
    }
    for(unsigned bad=1;bad<=4;++bad) {
        input();cells["F22_AG_BOMB_REQUEST_TRAJECTORY"].value=0;
        cells["F22_AG_BOMB_REQUEST_TYPE3"].value=36;bad_envelope=bad;
        NativeAGWeapons::solve(parameters,7);
        failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==1&&
            cells["F22_AG_BOMB_HEIGHT_ENVELOPE_VALID"].value==0,
            "Malformed auxiliary plane accepted or invalidated exact base solution");
    }
    return failures;
}
unsigned publication_cases(EDPARAM& parameters) {
    unsigned failures=0;
    const std::array<const char*,10> names{{"F22_AG_BOMB_LOW_N","F22_AG_BOMB_LOW_U","F22_AG_BOMB_LOW_E",
        "F22_AG_BOMB_LOW_T","F22_AG_BOMB_HIGH_N","F22_AG_BOMB_HIGH_U","F22_AG_BOMB_HIGH_E",
        "F22_AG_BOMB_HIGH_T","F22_AG_BOMB_HEIGHT_ENVELOPE_SEQUENCE","F22_AG_BOMB_HEIGHT_ENVELOPE_VALID"}};
    for(const char* name:names) {
        input();cells["F22_AG_BOMB_REQUEST_TRAJECTORY"].value=0;
        cells["F22_AG_BOMB_REQUEST_TYPE3"].value=36;
        cells["F22_AG_BOMB_HEIGHT_ENVELOPE_VALID"].value=1;
        cells["F22_AG_BOMB_HEIGHT_ENVELOPE_SEQUENCE"].value=6;
        failed_handle=name;NativeAGWeapons::handles.erase(name);
        parameters.ed_param_api.pfn_ed_cockpit_get_parameter_handle=&envelope_handle;
        NativeAGWeapons::update(parameters);
        failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==0,
                           "Failed envelope field publication retained native authority");
        failed_handle=nullptr;bind(parameters);
    }
    input();cells["F22_AG_BOMB_REQUEST_TRAJECTORY"].value=0;
    cells["F22_AG_BOMB_REQUEST_TYPE3"].value=36;
    retiring_parameters=&parameters;
    parameters.ed_param_api.pfn_ed_cockpit_update_parameter_with_number=&retiring_write;
    NativeAGWeapons::solve(parameters,7);
    failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==0&&
        cells["F22_AG_BOMB_HEIGHT_ENVELOPE_VALID"].value==0,"Publication crossed parameter epoch");
    retiring_parameters=nullptr;bind(parameters);
    return failures;
}
void benchmark_envelope(EDPARAM& parameters) {
    constexpr unsigned iterations=1000;
    for(unsigned third:{9u,36u}) {
        input();cells["F22_AG_BOMB_REQUEST_TRAJECTORY"].value=0;
        cells["F22_AG_BOMB_REQUEST_TYPE3"].value=third;
        const auto start=std::chrono::steady_clock::now();
        for(unsigned i=0;i<iterations;++i)NativeAGWeapons::solve(parameters,7);
        const auto elapsed=std::chrono::duration<double,std::micro>(std::chrono::steady_clock::now()-start).count();
        std::cout<<"fixture_only class="<<third<<" calls_per_request="<<aim_calls/iterations
                 <<" microseconds_per_request="<<elapsed/iterations<<'\n';
    }
}
}
int main() {
    IMAGE_NT_HEADERS64 cockpit{},solver{};
    cockpit.FileHeader.TimeDateStamp=0x6afec04f;
    cockpit.OptionalHeader.SizeOfImage=0x68e000;
    solver.FileHeader.TimeDateStamp=0x6af408e7;
    solver.OptionalHeader.SizeOfImage=0x10b000;
    if(!require(NativeAGWeapons::supported_bomb_sight(cockpit,&solver),"Current matched BombSight host rejected")
       || !require(!NativeAGWeapons::supported_bomb_sight(cockpit,nullptr),"Missing native solver accepted"))return 1;
    solver.FileHeader.TimeDateStamp=0x6ad65ebe;
    if(!require(!NativeAGWeapons::supported_bomb_sight(cockpit,&solver),"Mixed BombSight hosts accepted"))return 1;
    EDPARAM parameters;bind(parameters);
    NativeAGWeapons::api.ready=true;
    NativeAGWeapons::api.ctor=&construct;NativeAGWeapons::api.dtor=&destruct;
    NativeAGWeapons::api.type=&type;NativeAGWeapons::api.aim=&aim;NativeAGWeapons::api.clock=&clock;
    unsigned failures=0,cases=0;
    input();NativeAGWeapons::solve(parameters,7);++cases;
    failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==1 &&
        cells["F22_AG_BOMB_POINT_COUNT"].value==17 && aim_calls==16,"Normal native bomb port failed");
    failures+=!require(last_class==40509 && last_type==777,"Native store type was not preserved");
    input();cells["F22_AG_BOMB_REQUEST_TYPE3"].value=36;NativeAGWeapons::solve(parameters,7);++cases;
    failures+=!require(last_class==40536 && cells["F22_AG_BOMB_NATIVE_VALID"].value==1,"Guided native store class lost");
    failures+=!require(cells["F22_AG_BOMB_HEIGHT_ENVELOPE_VALID"].value==0&&aim_calls==16,
                       "CCIP trajectory acquired guided-only interpolation authority");
    failures+=envelope_cases(parameters);cases+=8;
    failures+=publication_cases(parameters);cases+=11;
    benchmark_envelope(parameters);
    input();cells["F22_AG_BOMB_REQUEST_TYPE3"].value=7;NativeAGWeapons::solve(parameters,7);++cases;
    failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==0 && aim_calls==0,"A/A class entered bomb solver");
    input();cells["F22_AG_BOMB_REQUEST_TYPE4"].value=0;NativeAGWeapons::solve(parameters,7);++cases;
    failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==0 && aim_calls==0,"Missing native store type entered bomb solver");
    struct Bad {const char* field;double value;bool success;};
    const std::array<Bad,6> invalid{{{"EFM_HUD_VALID",0,true},{"EFM_HUD_VALID",1,false},
        {"EFM_PHYSICAL_GENERATION",0,true},{"EFM_PHYSICAL_CLOCK_KIND",2,true},
        {"EFM_PHYSICAL_STAMP",9,true},{"EFM_HUD_WN",0,false}}};
    for(const auto& bad:invalid) {
        input();cells[bad.field]={bad.value,bad.success};NativeAGWeapons::solve(parameters,7);++cases;
        failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==0 &&
            cells["F22_AG_BOMB_POINT_COUNT"].value==0 && aim_calls==0,"Invalid full group reached bomb solver");
    }
    input();tear_motion=true;NativeAGWeapons::solve(parameters,7);++cases;
    failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==0 && aim_calls==0,"Torn motion admitted by bomb solver");
    input();invalidate_during_aim=true;NativeAGWeapons::solve(parameters,7);++cases;
    failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==0 &&
        cells["F22_AG_BOMB_TRAJECTORY_READY"].value==0,"Delayed bomb result survived source loss");
    input();cancel_during_aim=true;NativeAGWeapons::solve(parameters,7);++cases;
    failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==0,"Cancelled bomb request survived solve");
    input();NativeAGWeapons::solve(parameters,7);++cases;
    failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==1 &&
        std::abs(cells["F22_AG_BOMB_FALL_TIME"].value-std::sqrt(2000/9.81))<1e-6,"Fresh bomb recovery/oracle failed");
    for(const char* name:NativeAGWeapons::Request::names) {
        input();cells[name].success=false;NativeAGWeapons::solve(parameters,7);++cases;
        failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==0 && aim_calls==0,
                           "Failed request conversion reached native bomb solver");
    }
    input();cells["F22_AG_BOMB_REQUEST_SCHEMA"].value=0;NativeAGWeapons::solve(parameters,7);++cases;
    failures+=!require(aim_calls==0,"Unversioned request fell through to legacy live values");
    input();NativeAGWeapons::api.ready=false;NativeAGWeapons::solve(parameters,7);++cases;
    failures+=!require(cells["F22_AG_BOMB_NATIVE_VALID"].value==0 && aim_calls==0,
                       "Absent actual CockpitBase module was reported as a working bomb backend");
    std::cout<<"{\"bomb_flight_cases\":"<<cases<<",\"failures\":"<<failures<<",\"DCS_qualified\":false}\n";
    return failures?1:0;
}
