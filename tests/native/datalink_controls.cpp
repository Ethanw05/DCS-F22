// Actual datalink setting admission; no private host calls or RF authority.
#include "weapon_parameter_port.h"
#include "../../EFM/source/NativeDatalink.cpp"
#include <iostream>

int main() {
    using namespace WeaponParameterPort;
    EDPARAM parameters;bind(parameters);
    constexpr std::array<const char*,2> names{{"MAIN_POWER","F22_DATALINK_ENABLE"}};
    NativeDatalink::Controls controls;
    for(const char* name:names)cells[name]={1,true};
    controls.load(parameters);
    if(!controls.power || !controls.complete)return 1;
    for(std::size_t i=0;i<names.size();++i) {
        cells[names[i]].success=false;controls.load(parameters);
        if(controls.complete)return 2;
        if(controls.power)return 3;
        cells[names[i]].success=true;
    }
    cells[names[1]].value=0;controls.load(parameters);
    if(!controls.complete || controls.power)return 5;
    cells[names[0]].value=7;controls.load(parameters);
    if(controls.complete || controls.power)return 6;
    cells[names[0]].value=1;cells[names[1]].value=1;controls.load(parameters);
    if(!controls.complete || !controls.power)return 7;
    // CNI backup mode removes terminal power and restores it on recovery.
    cells["F22_CNI_BACKUP"]={1,true};controls.load(parameters);
    if(!controls.complete || controls.power)return 8;
    cells["F22_CNI_BACKUP"].value=0;controls.load(parameters);
    if(!controls.complete || !controls.power)return 9;
    std::cout<<"Datalink controls: failed conversions, exact flags, single terminal power and recovery pass\n";
}
