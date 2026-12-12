// Actual NativeDatalink sender with independently controlled radio/codec ports.
// Does not execute DCS DLLs or establish RF/MP reception.
#include "weapon_parameter_port.h"
#include "../../EFM/source/NativeDatalink.cpp"
#include <iostream>
#include <stdexcept>

namespace {
unsigned checks{},failures{},submissions{},ppli_packs{};
Link16Message::Ppli own_report;
std::array<float,3> motion{0,5,-100};
bool bad_conversion{},bad_codec{},throw_codec{};
std::array<std::byte,640> own_object{},peer_object{};
std::array<unsigned char,4> aircraft_type{1,1,1,1};
unsigned parser_calls{};
double decoded_latitude=1,decoded_longitude=2;
void* peer(unsigned id) { return id==200?peer_object.data():nullptr; }
int coalition(const void*) { return 2; }
const unsigned char* type(const void*) { return aircraft_type.data(); }
void* group(void*) { return nullptr; }
unsigned scene_source = 200;
unsigned scene_identity(void*) { return scene_source; }
std::array<void*,2> scene_methods{};
double clock() { return 10; }
bool parse(const NativeDatalink::StringView& text) {
    ++parser_calls;
    const auto data=text.capacity>15?text.pointer:text.inline_text;
    return text.size==3 && std::memcmp(data,"J22",3)==0;
}
int kind(int) { return 16; }
int unpack(void* output) {
    Link16Message::Ppli value;
    value.motion={10000,decoded_latitude,decoded_longitude,90,100,200,0};
    std::memcpy(output,&value,sizeof(value));return 1;
}
void coordinates(double lat,double lon,NativeDatalink::Vec& point) { point={lat*1000,0,lon*1000}; }
void require(bool ok,const char* text) {
    ++checks;
    if(!ok){++failures;std::cerr<<text<<'\n';}
}
NativeDatalink::Vec* position(void*,NativeDatalink::Vec* value) {
    *value={1000,3048,2000};return value;
}
const float* velocity(const void*) { return motion.data(); }
void latlon(double north,double east,double& latitude,double& longitude) {
    if(bad_conversion)return;
    latitude=north/1000;longitude=east/1000;
}
void payload(NativeDatalink::StringView& text,const char* data) {
    std::memcpy(text.inline_text,data,4);text.size=3;text.capacity=15;
}
int pack_ppli(const Link16Message::Ppli& input,NativeDatalink::StringView& text) {
    ++ppli_packs;own_report=input;
    if(throw_codec)throw std::runtime_error("explicit codec port fault");
    payload(text,"J22");return bad_codec?0:1;
}
void send(void*,const void* message) {
    const auto bytes=static_cast<const std::byte*>(message);
    unsigned source{};std::memcpy(&source,bytes,4);
    NativeDatalink::StringView text{};std::memcpy(&text,bytes+120,sizeof(text));
    require(source==4000000000u && bytes[117]==std::byte{1},"native sender ID/text flag");
    require(text.size==3 && text.capacity==15,"native small-string payload retained");
    ++submissions;
}
void setup(EDPARAM& port) {
    using namespace NativeDatalink;
    WeaponParameterPort::bind(port);reset();
    api.point=position;api.velocity=velocity;api.latlon=latlon;
    api.pack_ppli=pack_ppli;api.send=send;
    api.link16_tx=api.ready=true;own_id=4000000000u;
    submissions=ppli_packs=0;
    bad_conversion=bad_codec=throw_codec=false;
}
void normal(EDPARAM& port) {
    using namespace NativeDatalink;
    setup(port);transmit_link16(10);
    require(submissions==1 && ppli_packs==1,"PPLI uses the native packer");
    require(own_report.motion.object_id==4000000000u && own_report.motion.altitude_ft==10000,
        "uint32 own ID and metre to feet conversion");
    require(own_report.motion.latitude_deg==1 && own_report.motion.longitude_deg==2
        && own_report.motion.course_deg==270,"native geographic conversion and wrapped course");
    require(std::abs(own_report.motion.speed_knots-194.3844492440605)<1e-9,"horizontal speed is knots");
    transmit_link16(10);transmit_link16(10.1);
    require(submissions==1,"no per-frame burst");
    transmit_link16(30);transmit_link16(30);
    require(submissions==2,"resume sends one PPLI without catch-up");
    publish_link16(port,30.2,true);
    require(WeaponParameterPort::cells["F22_LINK16_PPLI_SUBMITTED"].value==2,"submission telemetry");
}
void rejection(EDPARAM& port) {
    using namespace NativeDatalink;using namespace WeaponParameterPort;
    setup(port);bad_conversion=true;
    transmit_link16(10);require(submissions==0,"missing coordinate result is not zero latitude");
    setup(port);bad_codec=true;
    transmit_link16(10);require(submissions==0 && link16_failures==1,"failed native codec do not send");
    setup(port);throw_codec=true;
    transmit_link16(10);require(submissions==0 && link16_failures==1,"codec exception contained");
    setup(port);api.link16_tx=false;transmit_link16(10);
    require(submissions==0,"unsupported native TX profile sends nothing");
    setup(port);transmit_link16(10);reset();
    require(link16_ppli_sent==0 && last_link16_submit<0,"reset revokes pending schedule and counters");
}
void one_protocol(EDPARAM& port) {
    using namespace NativeDatalink;
    setup(port);constructed=true;owner=own_object.data();parser_calls=0;
    api.find=peer;api.coalition=coalition;api.type=type;api.group=group;
    api.clock=clock;api.parse=parse;api.kind=kind;api.ppli=unpack;api.coordinates=coordinates;
    alignas(8) std::array<std::byte,160> message{};
    const unsigned sender=200;
    std::memcpy(message.data(),&sender,4);message[117]=std::byte{1};
    const char legacy[]="F22IFDL1;200,10,1000,3000,500,0,0,0,1,1;";
    StringView text{};text.pointer=legacy;text.size=sizeof(legacy)-1;text.capacity=text.size;
    std::memcpy(message.data()+120,&text,sizeof(text));receive(nullptr,message.data());
    require(parser_calls==1 && reports.empty(),"obsolete peer format has no separate parser or receive path");
    text={};payload(text,"J22");
    std::memcpy(message.data()+120,&text,sizeof(text));receive(nullptr,message.data());
    require(parser_calls==2 && reports.size()==1 && reports.begin()->second.link==2,
        "native packet from F22 participant uses the same Link16 path");
    require(!reports.begin()->second.observation_known && reports.begin()->second.received==10,
        "native receipt never becomes known observation time");
    for(const auto geo:std::array<std::array<double,2>,4>{{{91,2},{-91,2},{1,181},{1,-181}}}) {
        reports.clear();decoded_latitude=geo[0];decoded_longitude=geo[1];
        receive(nullptr,message.data());
        require(reports.empty(),"malformed native latitude/longitude rejected before conversion");
    }
    decoded_latitude=1;decoded_longitude=2;
    constructed=false;owner=nullptr;
}
struct NativeList { void* head{};std::size_t count{}; };
std::array<void*,2> queue_head{};
NativeList queue{queue_head.data(),0};
std::array<void*,41> la_methods{};
void** la_table=la_methods.data();
void* aircraft() { return &la_table; }
void* own(void*) { return own_object.data(); }
void* messages(void*) { return &queue; }
void switch_radio(void*,bool) {}
void radio_update(void*) {}
void receive_backlog(EDPARAM& port) {
    using namespace NativeDatalink;
    setup(port);api.queue=messages;
    queue_head={queue_head.data(),queue_head.data()};queue.count=0;
    for(unsigned i=0;i<205;++i) {
        auto node=static_cast<std::byte*>(std::calloc(1,176));
        if(!node)throw std::bad_alloc();
        void* next=queue_head.data();void* previous_node=queue_head[1];
        std::memcpy(node,&next,8);std::memcpy(node+8,&previous_node,8);
        std::memcpy(previous_node,&node,8);queue_head[1]=node;++queue.count;
    }
    // No live owner: messages are discarded through the real bounded drain,
    // which must still release each native node and preserve the queue links.
    const auto before=raw_received;
    drain();require(queue.count==105 && raw_received-before==100,"backlog drains at most100 per update");
    drain();require(queue.count==5 && raw_received-before==200,"backlog continues on next update");
    drain();require(queue.count==0 && raw_received-before==205,"backlog eventually drains fully");
    require(queue_head[0]==queue_head.data() && queue_head[1]==queue_head.data(),"empty native queue sentinel preserved");
}
void metadata(EDPARAM& port) {
    using namespace NativeDatalink;
    setup(port); owner=own_object.data();
    api.find=peer;api.coalition=coalition;api.type=type;api.group=group;
    scene_methods[1]=reinterpret_cast<void*>(scene_identity);
    void* table=scene_methods.data();
    std::memcpy(peer_object.data()+120,&table,sizeof(table));
    StringView text{};std::memcpy(text.inline_text,"F-22A",6);text.size=5;
    std::memcpy(peer_object.data()+296,&text,sizeof(text));
    Report report;report.source=200;
    display_metadata(report);
    require(report.display_affiliation==1 && report.affiliation==-1,
        "display coalition is separate from Link16 identity");
    require(std::strcmp(report.type_name.data(),"F-22A")==0,
        "received object's bounded type text is retained");
    report={};report.source=200;scene_source=201;
    display_metadata(report);
    require(report.display_affiliation==-1 && report.type_name[0]==0,
        "mismatched scene identity cannot identify a received track");
    scene_source=200;report.source=201;
    display_metadata(report);
    require(report.type_name[0]==0,"unresolved reported ID remains unknown");
    peer_object.fill(std::byte{0});owner=nullptr;
}
unsigned status_writes{};
void coherent_write(void* pointer,double value) {
    using namespace WeaponParameterPort;
    for(const char* name:std::array{"F22_LINK16_TX_READY","F22_LINK16_TX_ENABLED","F22_LINK16_PPLI_SUBMITTED"}) {
        if(pointer==&cells[name]) {
            ++status_writes;
            require(cells["F22_DL_RX_SEQUENCE"].value==0,"pilot status is inside native report commit");
        }
    }
    write(pointer,value);
}
void actual_update(EDPARAM& port) {
    using namespace NativeDatalink;using namespace WeaponParameterPort;
    setup(port);constructed=true;owner=own_object.data();status_writes=0;
    la_methods[40]=reinterpret_cast<void*>(own);
    api.aircraft=aircraft;api.clock=clock;api.queue=messages;
    api.receiver=switch_radio;api.transmitter=switch_radio;api.radio_update=radio_update;
    published_rx=published_tx=1;
    cells["MAIN_POWER"]={1};cells["F22_DATALINK_ENABLE"]={1};
    port.ed_param_api.pfn_ed_cockpit_update_parameter_with_number=coherent_write;
    update(port);
    // 11-L6: one early TX_ENABLED withdrawal plus the three committed status writes.
    require(status_writes==4 && cells["F22_DL_RX_SEQUENCE"].value>0,
        "complete actual owner update commits reports and status together");
    require(cells["F22_LINK16_TX_ENABLED"].value==1 && submissions==1,
        "one native transmitter follows the sole terminal enable");
    constructed=false;owner=nullptr;
    WeaponParameterPort::bind(port);
}
}
int main() {
    EDPARAM port;normal(port);rejection(port);one_protocol(port);metadata(port);receive_backlog(port);actual_update(port);
    std::cout<<checks<<" Link16 sender checks, "<<failures<<" failures\n";
    return failures?1:0;
}
