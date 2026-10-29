// Actual owned transport scheduling and membership storage, with explicit host ports.
#include "weapon_parameter_port.h"
#include "../../EFM/source/NativeDatalink.cpp"
#include <iostream>

namespace {
bool membership(EDPARAM& port) {
    using namespace NativeDatalink;
    reports.clear();
    Report ppli;ppli.link=2;ppli.reporter=ppli.source=200;ppli.time=10;
    ppli.ppli=ppli.flight=true;ppli.affiliation=1;ppli.position={10000,3000,0};
    accept(ppli,10);
    Report surveillance=ppli;surveillance.time=12;surveillance.ppli=surveillance.flight=false;
    surveillance.affiliation=-1;surveillance.position.n=10400;
    accept(surveillance,12);
    if(reports.size()!=2)return false;
    const auto& member=reports.at({2,200,200,true});
    const auto& target=reports.at({2,200,200,false});
    if(!member.flight || member.time!=10 || member.received!=10 || target.ppli || target.time!=12
        || target.affiliation!=-1)return false;
    publish_latency(port,14);
    return WeaponParameterPort::cells["F22_DATALINK_NEWEST_RECEIVE_AGE"].value==2
        && WeaponParameterPort::cells["F22_DATALINK_OLDEST_RECEIVE_AGE"].value==4;
}
bool capacity() {
    using namespace NativeDatalink;
    reports.clear();
    for(unsigned index=0;index<65;++index) {
        Report row;row.source=1000+index;row.reporter=200;row.time=10;accept(row,10);
    }
    return reports.size()==64;
}
bool dropout() {
    using namespace NativeDatalink;
    reports.clear();
    Report old;old.source=301;old.reporter=200;old.time=100;
    accept(old,100);
    Report live=old;live.source=302;live.time=124;
    accept(live,124);
    retire_reports(125);
    if(reports.size()!=2)return false; // One missed twelve-second update survives.
    retire_reports(126.01);
    if(reports.size()!=1 || reports.begin()->second.source!=302)return false;
    accept(old,126.01); // Late replay cannot revive the expired target.
    if(reports.size()!=1 || reports.begin()->second.received!=124)return false;
    retire_reports(150.01);
    return reports.empty();
}
bool pressure() {
    using namespace NativeDatalink;
    reports.clear();capacity_dropped=capacity_evicted=0;
    for(unsigned index=0;index<64;++index) {
        Report row;row.source=1000+index;row.reporter=200;row.time=10;
        if(index==0){row.ppli=true;row.reporter=row.source;}
        accept(row,10);
    }
    Report fresh;fresh.source=2000;fresh.reporter=200;fresh.time=12;
    accept(fresh,12);
    if(capacity_dropped!=1||reports.contains(report_key(fresh)))return false;
    fresh.time=24;accept(fresh,24);
    if(reports.size()!=64||capacity_evicted!=1||!reports.contains(report_key(fresh)))return false;
    if(!reports.contains({2,1000,1000,true})||reports.at({2,1000,1000,true}).time!=10)return false;
    Report newer=fresh;newer.source=2001;newer.time=37;
    accept(newer,37); // Expired rows must be cleared before accepting this arrival.
    return reports.size()==2&&reports.contains(report_key(newer))&&capacity_dropped==1;
}
bool identity_expiry() {
    using namespace NativeDatalink;
    reports.clear();
    Report ppli;ppli.source=ppli.reporter=200;ppli.time=10;
    ppli.ppli=ppli.flight=true;ppli.affiliation=1;
    accept(ppli,10);
    Report surveillance;surveillance.source=200;surveillance.reporter=300;surveillance.time=35;
    accept(surveillance,35);
    if(reports.size()!=2 || reports.at({2,300,200,false}).affiliation!=-1)return false;
    retire_reports(36.01);
    return reports.size()==1 && reports.contains({2,300,200,false}) &&
        reports.begin()->second.affiliation==-1 && !reports.begin()->second.flight;
}

}
int main() {
    EDPARAM port;WeaponParameterPort::bind(port);
    if(!membership(port) || !capacity() || !dropout() || !pressure() || !identity_expiry())return 1;
    std::cout<<"Datalink: independent PPLI clocks, receipt ages and capacity pass\n";
}
