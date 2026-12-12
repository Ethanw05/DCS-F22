// GPL-3.0-or-later. Independent terminal over the audited shared DCS radio ABI.
// No aircraft-module dependency, mission scripts, export truth or world scans.
#include "NativeDatalink.h"
#include "NativeDiagnostics.h"
#include "NativeHostFault.h"
#include "NativeHostAccess.h"
#include "NativeRadiosHost.h"
#include "NativeSidewinderHost.h"
#include "Link16Message.h"
#include "NumericChecks.h"
#include <Cockpit/CockpitAPI_Declare.h>
#include <Windows.h>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <optional>
#include <sstream>
#include <string>
#include <vector>
#include <algorithm>
#include <tuple>
#include <limits>

namespace NativeDatalink { namespace {
struct Vec { double n{},u{},e{}; };
struct StringView {
  union { const char *pointer; char inline_text[16]; };
  std::size_t size{},capacity{15};
};
static_assert(sizeof(StringView)==32);
struct NativeText : StringView {
  ~NativeText() { if(capacity>15)std::free(const_cast<char*>(pointer)); }
};
using NativeHostAccess::readable;
using NativeHostAccess::method;
template<class T> bool load(const void *p,T &v) {return NativeHostAccess::read(p,v);}
// wRadio.dll and edCore.dll images per host; CockpitBase/WorldGeneral/World
// come from NativeHostAccess (legacy_build, then builds[] in the same order).
struct DatalinkImages {DWORD radio_stamp,radio_size,core_stamp,core_size;};
constexpr DatalinkImages legacy_images{0x6aae1f77,0x144000,0x6aae1d76,0xaad000};
constexpr DatalinkImages build_images[]{
  {RaptorRadioHost::profiles[0].radio_timestamp,RaptorRadioHost::radio_image_size,0x6acb8049,0xaad000},
  {RaptorRadioHost::profiles[1].radio_timestamp,RaptorRadioHost::radio_image_size,0x6ae72047,0xaad000},
  {RaptorRadioHost::profiles[2].radio_timestamp,RaptorRadioHost::radio_image_size,0x6b127b0b,0xaad000}};
static_assert(std::size(build_images)==NativeHostAccess::build_count);
bool host_images(const NativeHostAccess::Build& build,const DatalinkImages& images,
                 HMODULE c,HMODULE r,HMODULE g,HMODULE e,HMODULE w) {
  return build.matches(c,g,w)&&NativeHostAccess::image_profile(r,images.radio_stamp,images.radio_size)
    &&NativeHostAccess::image_profile(e,images.core_stamp,images.core_size);
}
bool finite(double x) {return Numeric::finite(x,1e9);}
bool valid(const Vec &v) {return finite(v.n)&&finite(v.u)&&finite(v.e);}
struct Report {
  unsigned source{},reporter{};int link{2};double time{};Vec position{},velocity{};
  int affiliation{-1};bool flight{},ppli{};
  double received{};bool observation_known{};
  // Simulator-assisted display metadata, separate from message/IFF authority.
  std::array<char,64> type_name{};
  int display_affiliation{-1};
  bool display_flight{};
};
// Flight log2026-10-29: PPLI/target reports arrived every12/12.02seconds.
// Mod policy permits one missed cycle plus margin. Report::time is the local
// receive clock (equal to received); it is never renewed for a stored report.
constexpr double report_lifetime_s=26.;
// PPLI membership has its own lifetime; surveillance must not replace or renew it.
// Every report uses the one common DCS datalink (link 2), so link is not keyed.
using ReportKey = std::tuple<unsigned,unsigned,bool>;
ReportKey report_key(const Report& report) {
  return {report.reporter,report.source,report.ppli};
}
std::map<ReportKey,Report> reports;
std::map<std::string,void*,std::less<>> handles;
constexpr std::array<const char*, 20> report_fields{{
  "SOURCE", "REPORTER", "LINK", "TIME", "N", "U", "E", "VN", "VU", "VE",
  "AFFILIATION", "FLIGHT", "PPLI", "DISPLAY_SCHEMA", "DISPLAY_AFFILIATION",
  "DISPLAY_FLIGHT", "RECEIVE_TIME", "OBSERVATION_KNOWN", "OBSERVATION_TIME", "TYPE_NAME"}};
using ReportHandles = std::array<void*, report_fields.size()>;
std::array<ReportHandles, 64> report_handles{};
const EDPARAM* handle_owner{};
std::uint64_t handle_epoch{};
void refresh_handles(EDPARAM& p) {
  if(handle_owner!=&p || handle_epoch!=p.epoch()) {
    handles.clear();
    for (auto& row : report_handles) row.fill(nullptr);
    handle_owner=&p;handle_epoch=p.epoch();
  }
}
void* parameter_handle(EDPARAM& p,const char* name) {
  refresh_handles(p);
  if(!p.numericReady())return nullptr;
  auto found=handles.find(name); // Heterogeneous lookup; no temporary string per access.
  if(found==handles.end())found=handles.emplace(name,nullptr).first;
  if(!found->second)found->second=p.getParamHandle(name);
  return found->second;
}
bool get(EDPARAM &p,const char* n,double& value) {
  return p.getParamNumber(parameter_handle(p,n),value);
}
bool read_flag(EDPARAM& p,const char* name,bool& value) {
  double candidate=0;
  if(!get(p,name,candidate) || (candidate!=0 && candidate!=1))return false;
  value=candidate==1;return true;
}
struct Controls {
  bool power=false,complete=false;
  void load(EDPARAM& p) {
    bool main=false,enabled=false;
    const bool main_valid=read_flag(p,"MAIN_POWER",main);
    const bool enabled_valid=read_flag(p,"F22_DATALINK_ENABLE",enabled);
    // CNI backup mode (Cockpit/Scripts/Systems/CNI_Functions.lua): after loss
    // of main avionics only UHF voice, TACAN, ILS and the IFF transponder
    // remain, so the terminal is unpowered. Absent/unreadable = not in backup.
    double backup=0;
    const bool backup_mode=get(p,"F22_CNI_BACKUP",backup) && backup==1;
    power=main_valid && enabled_valid && main && enabled && !backup_mode;
    complete=main_valid && enabled_valid;
  }
};
bool put(EDPARAM &p,const char* n,double v) {return p.setParamNumber(parameter_handle(p,n),v);}

struct API {
  using Construct=void*(__fastcall*)(void*,void*,unsigned,unsigned,void*,unsigned,void*);
  using RadioConstruct=void*(__fastcall*)(void*,bool);
  using StatusConstruct=void*(__fastcall*)(void*,unsigned,void*);
  using Method=void(__fastcall*)(void*);
  using LinkSet=void(__fastcall*)(void*,void*);
  using Object=void*(__cdecl*)();
  using Find=void*(__fastcall*)(unsigned);
  using Ptr=void*(__fastcall*)(void*);
  using Transiver=void*(__fastcall*)(void*,int);
  using Devices=void(__fastcall*)(void*,double,double);
  using Scalar=void(__fastcall*)(void*,double);
  using Set=void(__fastcall*)(void*,bool);
  using SetBits=void(__fastcall*)(void*,const unsigned&);
  using Modulation=void(__fastcall*)(void*,int);
  using Selectivity=void(__fastcall*)(void*,bool,bool);
  using Coalition=int(__fastcall*)(const void*);
  using Type=const unsigned char*(__fastcall*)(const void*);
  using Coordinates=void(__cdecl*)(double,double,Vec&);
  using LatLon=void(__cdecl*)(double,double,double&,double&);
  using PackPpli=int(__cdecl*)(const Link16Message::Ppli&,StringView&);
  using Parse=bool(__cdecl*)(const StringView&);
  using Unpack=int(__cdecl*)(void*);
  using Extension=int(__cdecl*)(const StringView&,StringView&);
  using FighterTrack=void(__cdecl*)(const StringView&,void*);
  using Kind=int(__cdecl*)(int);
  using Clock=double(__cdecl*)();
  using Point=Vec*(__fastcall*)(void*,Vec*);
  using Velocity=const float*(__fastcall*)(const void*);
  using Send=void(__fastcall*)(void*,const void*);
  Construct construct{};RadioConstruct radio_construct{};StatusConstruct status_construct{};
  Method destroy{},link_construct{},link_destroy{},radio_update{},radio_destroy{};
  Ptr queue{};
  LinkSet link_set{},body{};Object aircraft{};Find find{};Ptr communicator{},group{};
  Transiver transiver{};Devices devices{};Scalar frequency{},bandwidth{};Set receiver{},transmitter{};
  Modulation modulation{};Selectivity selectivity{};Coalition coalition{};Type type{};
  Coordinates coordinates{};Parse parse{};Unpack ppli{},track{};Kind kind{};Clock clock{};
  LatLon latlon{};PackPpli pack_ppli{};bool link16_tx{};
  Unpack free_text{};Extension extension{};FighterTrack fighter_track{};
  SetBits receivers{},defaults{};
  Point point{};Velocity velocity{};Send send{};void ***contexts{};
  bool ready{};int reason{1};
  template<class F> bool bind(HMODULE m,F &f,const char *n) {f=reinterpret_cast<F>(GetProcAddress(m,n));return f!=nullptr;}
  void resolve() {
    if(ready||reason>1)return;
    auto c=GetModuleHandleW(L"CockpitBase.dll"),r=GetModuleHandleW(L"wRadio.dll"),
      g=GetModuleHandleW(L"WorldGeneral.dll"),e=GetModuleHandleW(L"edCore.dll"),w=GetModuleHandleW(L"World.dll");
    if(!c||!r||!g||!e||!w)return;
    const NativeHostAccess::Build* build{};
    if(host_images(NativeHostAccess::legacy_build,legacy_images,c,r,g,e,w))build=&NativeHostAccess::legacy_build;
    for(std::size_t i=0;i<NativeHostAccess::build_count;++i)
      if(host_images(NativeHostAccess::builds[i],build_images[i],c,r,g,e,w))build=&NativeHostAccess::builds[i];
    const bool legacy=build==&NativeHostAccess::legacy_build;
    const NativeSidewinderHost::Profile* host=build?NativeSidewinderHost::select(build->cockpit_stamp,build->cockpit_size):nullptr;
    if(!host){reason=2;return;}
    const auto lookup=reinterpret_cast<const std::byte*>(c)+host->object_lookup_rva;
    const auto code=std::span(lookup,NativeSidewinderHost::object_lookup_size);
    if(!readable(lookup,code.size())||!NativeSidewinderHost::matches(*host,code)){reason=2;return;}
    bool ok=true;
#define B(M,F,N) ok=bind(M,F,N)&&ok
    B(r,construct,"??0wDatalinkCommunicator@@QEAA@V?$cPointerTemplate@VMovingObject@@@@IIPEAVIwTransiver@@W4DatalinkTypes@@PEAVNetSendTransiverStatus@0@@Z");
    B(r,destroy,"??1wDatalinkCommunicator@@UEAA@XZ");
    B(r,radio_construct,"??0wTransiverOwner@@QEAA@_N@Z");
    B(r,radio_destroy,"??1wTransiverOwner@@UEAA@XZ");
    B(r,status_construct,"??0DlinkNetSendTransiverStatusCmn@@QEAA@W4DatalinkTypes@@V?$cPointerTemplate@VMovingObject@@@@@Z");
    B(r,queue,"?get_msgs_gueue@wDatalinkCommunicator@@UEAAAEAV?$list@Udatalink_msg@@V?$allocator@Udatalink_msg@@@ed@@@ed@@XZ");
    B(r,receivers,"?setEnabledReceiverBits@wDatalinkCommunicator@@UEAAXAEBV?$bitset@$0CA@@std@@@Z");
    B(r,defaults,"?setDefaultTransceiversBits@wCommunicator@@UEAAXAEBV?$bitset@$0CA@@std@@@Z");
    B(e,link_construct,"??0LinkBase@@QEAA@XZ");B(e,link_destroy,"??1LinkBase@@QEAA@XZ");
    B(e,link_set,"?Set@LinkBase@@IEAAXPEAVLinkHost@@@Z");
    B(c,aircraft,"?c_LA@cockpit@@YAPEAVIwoLA@@XZ");
    B(r,communicator,"?getCommunicator@wDatalinkCommunicator@@UEAAAEAVwCommunicator@@XZ");
    B(r,transiver,"?getTransiver@wCommunicator@@QEBAPEAVIwTransiver@@H@Z");
    B(r,devices,"?setDevices@wTransiver@@UEAAXNN@Z");
    B(r,body,"?setBody@wTransiver@@UEAAXPEAVviObject@@@Z");
    B(r,frequency,"?setExactFrequency@wTransiver@@UEAAXN@Z");
    B(r,bandwidth,"?setBandWidth@wTransiver@@UEAAXN@Z");
    B(r,modulation,"?setModulation@wTransiver@@UEAAXW4wModulation@@@Z");
    B(r,selectivity,"?setUseFrequencySelectivity@wTransiver@@UEAAX_N0@Z");
    B(r,receiver,"?setReceiverOnOff@wTransiver@@UEAAX_N@Z");
    B(r,transmitter,"?setTransmitterOnOff@wTransiver@@UEAAX_N@Z");
    B(r,radio_update,"?update@wTransiver@@UEAAXXZ");
    B(r,send,"?send_msg@wDatalinkCommunicator@@UEAAXAEBUdatalink_msg@@@Z");
    B(g,coalition,"?Coalition@MovingObject@@QEBA?BW4wcCoalitionName@@XZ");
    B(g,type,"?Type@MovingObject@@QEBAAEBVwsType@@XZ");
    B(g,group,"?getGroup@@YAPEAVwControl@@PEBVMovingObject@@@Z");
    B(g,coordinates,"?GetCoords@MapCoords@MapCoordsSpace@@SAXNNAEAVVec3d@osg@@@Z");
    B(g,point,"?GetPoint@MovingObject@@UEAA?AVVec3d@osg@@XZ");
    B(g,velocity,"?VectorVelocity@MovingObject@@UEBAAEBVVec3f@osg@@XZ");
    B(r,parse,"?parse@msgParser@TADIL_J@@SA_NAEBV?$basic_string@D@ed@@@Z");
    B(r,kind,"?getInt@msgParser@TADIL_J@@SA?BHW4DataElement@2@@Z");
    B(r,ppli,"?unpackAirPPLI@msgPacker@TADIL_J@@SAHAEAUDataAirPPLI@2@@Z");
    B(r,track,"?unpackAirTrack@msgPacker@TADIL_J@@SAHAEAUDataAirTrack@2@@Z");
    B(r,free_text,"?unpackFreeText@msgPacker@TADIL_J@@SAHAEAV?$basic_string@D@ed@@@Z");
    B(r,extension,"?parseExtensionMessage@TADIL_J@@YA?AW4ExtensionMessage@1@AEBV?$basic_string@D@ed@@AEAV34@@Z");
    B(r,fighter_track,"?extract_FighterToFighterAirTrack@TADIL_J@@YAXAEBV?$basic_string@D@ed@@AEAUDataAirTrack@1@@Z");
    B(w,clock,"?GetModelTime@wTime@@SANXZ");
#undef B
    // New transmit layouts are qualified only for the current host. Older
    // receive profiles retain RX without borrowing the current private ABI.
    if(!legacy) {
      const bool geo=bind(g,latlon,"?LatLon@MapCoords@MapCoordsSpace@@SAXNNAEAN0@Z");
      const bool own=bind(r,pack_ppli,"?packAirPPLI@msgPacker@TADIL_J@@SAHAEBUDataAirPPLI@2@AEAV?$basic_string@D@ed@@@Z");
      link16_tx=geo&&own;
    }
    contexts=reinterpret_cast<void***>(GetProcAddress(c,"?contexts_ptr@ccCockpitContext@cockpit@@0PAPEAV12@A"));
    find=reinterpret_cast<Find>(const_cast<std::byte*>(lookup));
    ready=ok&&contexts;reason=ready?0:3;
  }
} api;
alignas(16) std::array<std::byte,0x340> terminal{};
alignas(16) std::array<std::byte,0x2b8> transiver_storage{};
alignas(16) std::array<std::byte,40> status_storage{};
void *radio{},*owner{},*registered_interface{};unsigned own_id{};bool constructed{},registered{};
double previous=-1;
unsigned long long sequence{},epoch{1},received{},rejected{},raw_received{};
unsigned long long capacity_dropped{},capacity_evicted{},accepted_reports{};
constexpr std::size_t maximum_payload_bytes=16384;
unsigned last_sender{};int last_kind{-1};
int published_rx=-1,published_tx=-1;
// Mod traffic budgets, not authentic Link 16 time-slot allocations. Every due
// callback submits at most one PPLI; no catch-up bursts. Standard air-track TX
// is absent until native recipient identity/type enumerations are qualified.
constexpr double link16_ppli_interval=1.;
double last_link16_ppli=-1,last_link16_submit=-1;
unsigned long long link16_ppli_sent{},link16_failures{};

bool report_clock(const Report& q,double now) {
  return finite(now)&&finite(q.time)&&q.time>=0&&now-q.time>=-.05&&now-q.time<=report_lifetime_s;
}
bool report_identity(const Report& q) {
  // Every report is on the common link, so our own ID is always excluded.
  return q.source&&q.reporter&&q.source!=own_id;
}
bool report_kinematics(const Report& q) {
  return valid(q.position)&&valid(q.velocity)&&std::hypot(q.velocity.n,q.velocity.u,q.velocity.e)<=1500;
}
void retire_reports(double now);
bool storage_available(const Report& q,double now) {
  if(reports.contains(report_key(q))||reports.size()<64)return true;
  // Drain can deliver a new contact before the regular end-of-update expiry.
  retire_reports(now);
  if(reports.size()<64)return true;
  auto victim=reports.end();
  for(auto i=reports.begin();i!=reports.end();++i) {
    const auto& old=i->second;
    if(old.ppli||now-old.time<=13.||old.time>=q.time)continue;
    if(victim==reports.end()||old.time<victim->second.time)victim=i;
  }
  if(victim==reports.end()){++capacity_dropped;return false;}
  reports.erase(victim);++capacity_evicted;return true;
}
void accept(Report q,double now) {
  if(!report_identity(q)||!report_clock(q,now)||!report_kinematics(q))return;
  auto i=reports.find(report_key(q));
  if(i!=reports.end()&&i->second.time>q.time)return;
  if(!storage_available(q,now))return;
  q.received=now;
  reports[report_key(q)]=q;
  ++accepted_reports;
}
bool unpack_fighter_track(void *decoded) {
  // Native packFighterToFighterAirTrack uses free text (kind 91),
  // extension 0. The native extractor itself does not report parse failures.
  // Validate the inspected eleven-number CSV envelope before invoking it.
  NativeText free{},body{};
  if(!api.free_text(&free)||api.extension(free,body)!=0||body.size==0||body.size>1024||body.capacity<body.size)return false;
  auto data=body.capacity>15?body.pointer:body.inline_text;
  if(!readable(data,body.size))return false;
  std::istringstream input(std::string(data,body.size));
  for(int i=0;i<11;++i) {
    double value{};char separator{};
    if(!(input>>value)||!finite(value)||(i>=5&&std::floor(value)!=value))return false;
    if(i<10&&(!(input>>separator)||separator!=','))return false;
  }
  input>>std::ws;if(!input.eof())return false;
  api.fighter_track(body,decoded);return true;
}
void display_metadata(Report& report) {
  // Match the radar's simulator identification policy, only for a received ID.
  // Never query target position/velocity or discover unreported objects here.
  void* target = api.find(report.source);
  if (!readable(target, 640) || target == owner) return;
  using Identity = unsigned(__fastcall*)(void*);
  void* scene = static_cast<std::byte*>(target) + 120;
  const auto identity = method<Identity>(scene, 1);
  if (!identity || identity(scene) != report.source) return;
  const auto type = api.type(target);
  if (!readable(type, 2) || type[0] != 1 || (type[1] != 1 && type[1] != 2)) return;
  const int own_side = api.coalition(owner), other_side = api.coalition(target);
  if ((own_side == 1 || own_side == 2) && (other_side == 1 || other_side == 2)) {
    report.display_affiliation = own_side == other_side ? 1 : 0;
    const auto own_group = api.group(owner);
    report.display_flight = own_side == other_side && own_group && api.group(target) == own_group;
  }
  // Shared, version-qualified scene type text, also used by NativeAesaRadar.
  StringView text{};
  if (!load(static_cast<std::byte*>(target) + 296, text) || text.size == 0 ||
      text.size >= report.type_name.size() || text.capacity < text.size || text.capacity > 1048576) return;
  const auto source = text.capacity > 15 ? text.pointer : text.inline_text;
  if (!readable(source, text.size + 1) || source[text.size] != 0) return;
  for (std::size_t i = 0; i < text.size; ++i) {
    const auto value = static_cast<unsigned char>(source[i]);
    if (value < 32 || value > 126) return;
  }
  std::memcpy(report.type_name.data(), source, text.size);
}

void receive(void*,const void *message) {

  ++raw_received;
  if(!constructed||!owner||!readable(message,160))return;
  auto b=static_cast<const char*>(message);unsigned sender{};std::memcpy(&sender,b,4);
  last_sender=sender;
  if(!sender||sender==own_id)return;
  // Resolve this received sender for network membership. The optional display
  // metadata lookup below is restricted to the target ID in this message.
  // Target position/velocity always come from the message, never its world object.
  void *peer=api.find(sender);
  if(!readable(peer,640)||api.coalition(peer)!=api.coalition(owner)){++rejected;return;}
  StringView text{};std::memcpy(&text,b+120,32);
  if(text.size==0||text.size>16384||text.capacity<text.size)return;
  auto data=text.capacity>15?text.pointer:text.inline_text;
  if(!readable(data,text.size)||b[117]==0)return;
  const double now=api.clock();
  // Native TADIL-J decoder state is used serially in the cockpit callback.
  if(!api.parse(text))return;
  const int kind=api.kind(1);last_kind=kind;alignas(16) std::array<std::byte,96> decoded{};
  const bool ppli=kind==16;
  if(kind==91) {if(!unpack_fighter_track(decoded.data()))return;}
  else if((!ppli&&kind!=23)||!(ppli?api.ppli(decoded.data()):api.track(decoded.data())))return;
  auto d=decoded.data();Report q;q.reporter=sender;q.time=now;q.ppli=ppli;
  std::memcpy(&q.source,d+40,4);
  double altitude{},latitude{},longitude{},course{},speed{};
  std::memcpy(&altitude,d,8);std::memcpy(&latitude,d+8,8);std::memcpy(&longitude,d+16,8);
  std::memcpy(&course,d+24,8);std::memcpy(&speed,d+32,8);
  if(!finite(altitude)||!finite(latitude)||!finite(longitude)||!finite(course)||!finite(speed)||
     std::abs(latitude)>90||std::abs(longitude)>180||speed<0||speed>3000)return;
  api.coordinates(latitude,longitude,q.position);q.position.u=altitude*.3048;
  const double angle=course*.017453292519943295;q.velocity={std::cos(angle)*speed*.5144444444444444,0,std::sin(angle)*speed*.5144444444444444};
  const auto own_type=api.type(owner),peer_type=api.type(peer);
  const bool raptor=readable(own_type,4)&&readable(peer_type,4)&&std::memcmp(own_type,peer_type,4)==0;
  q.link=2; // One common DCS datalink protocol for every participant.
  if(ppli) {q.source=sender;q.affiliation=1;q.flight=raptor&&api.group(peer)==api.group(owner)&&api.group(owner)!=nullptr;}
  // J3.2 identity is retained conservatively until its enumeration is qualified.
  display_metadata(q);
  accept(q,now);++received;
}
// Only our terminal's bounded native queue is consumed. Both sides use the
// qualified /MD UCRT malloc/free ABI (wRadio's heap import was checked).
void drain() {
  struct List {void *head;std::size_t count;};
  auto list=static_cast<List*>(api.queue(terminal.data()));
  if(!readable(list,sizeof(List))||!readable(list->head,16))return;
  // A backlog must not permanently disable reception. Consume bounded work
  // now and leave remaining native-owned nodes for the next update.
  const auto budget=std::min(list->count,std::size_t{100});
  for(std::size_t processed=0;processed<budget&&list->count;++processed) {
    void *node{};std::memcpy(&node,list->head,8);
    if(node==list->head||!readable(node,176))return;
    auto bytes=static_cast<char*>(node);void *next{},*prev{};
    std::memcpy(&next,bytes,8);std::memcpy(&prev,bytes+8,8);
    if(!readable(next,16)||!readable(prev,16))return;
    receive(nullptr,bytes+16);
    StringView text{};std::memcpy(&text,bytes+136,32);
    if(text.capacity>15&&!readable(text.pointer,text.size+1))return;
    std::memcpy(prev,&next,8);std::memcpy(static_cast<char*>(next)+8,&prev,8);--list->count;
    if(text.capacity>15)std::free(const_cast<char*>(text.pointer));
    std::free(node);
  }
}

bool start(void *aircraft) {
  void **contexts{};if(!load(api.contexts,contexts)||!readable(contexts,6*sizeof(void*)))return false;
  auto cockpit_interface=contexts[2];
  using Register=void(__fastcall*)(void*,unsigned char,void*);
  auto reg=method<Register>(cockpit_interface,37);if(!reg)return false;
  alignas(8) std::array<std::byte,24> link{};api.link_construct(link.data());
  api.link_set(link.data(),static_cast<char*>(aircraft)+256);
  api.status_construct(status_storage.data(),2,link.data());
  radio=api.radio_construct(transiver_storage.data(),false);
  api.body(radio,aircraft);api.devices(radio,.0000025,100.);
  api.frequency(radio,1092500000.);api.bandwidth(radio,3000000.);
  api.modulation(radio,0);api.selectivity(radio,false,false);
  api.link_construct(link.data());api.link_set(link.data(),static_cast<char*>(aircraft)+256);
  api.construct(terminal.data(),link.data(),0x400,0x400,radio,2,status_storage.data());
  // The by-value cPointerTemplate is consumed by the native constructor.
  constructed=true;owner=aircraft;registered_interface=cockpit_interface;
  std::memcpy(&own_id,static_cast<char*>(aircraft)+28,4);
  reg(cockpit_interface,2,terminal.data());
  registered=true;
  return true;
}
bool link16_motion(const Vec& position,const Vec& velocity,unsigned source,
                   Link16Message::Kinematics& output) {
  if(!source || !valid(position) || !valid(velocity) || position.u < -500
      || position.u > 100000 || std::hypot(velocity.n,velocity.u,velocity.e)>1500)return false;
  double latitude=std::numeric_limits<double>::quiet_NaN(),longitude=latitude;
  api.latlon(position.n,position.e,latitude,longitude);
  if(!std::isfinite(latitude) || !std::isfinite(longitude)
      || std::abs(latitude)>90 || std::abs(longitude)>180)return false;
  const double course=std::atan2(velocity.e,velocity.n)*57.29577951308232;
  output={position.u/.3048,latitude,longitude,course<0?course+360:course,
      std::hypot(velocity.n,velocity.e)/.5144444444444444,source,0};
  return true;
}
bool send_link16(const StringView& text,double now) {
  const char* data=text.capacity>15?text.pointer:text.inline_text;
  if(!text.size || text.size>maximum_payload_bytes || text.size>text.capacity
      || !readable(data,text.size))return false;
  alignas(8) std::array<std::byte,160> message{};
  std::memcpy(message.data(),&own_id,4);message[117]=std::byte{1};
  std::memcpy(message.data()+120,&text,sizeof(text));
  // send_msg constructs an owning wMessageDatalink copy before returning.
  // This is a submission, not an acknowledgement from a receiving aircraft.
  api.send(terminal.data(),message.data());
  last_link16_submit=now;
  return true;
}
bool send_link16_ppli(double now) {
  Vec position{};
  api.point(owner,&position);
  const float* velocity=api.velocity(owner);
  if(!readable(velocity,3*sizeof(float)))return false;
  Link16Message::Ppli report;
  if(!link16_motion(position,{velocity[0],velocity[1],velocity[2]},own_id,report.motion))return false;
  report.track_number=own_id;
  NativeText text{};
  if(api.pack_ppli(report,text)!=1 || !send_link16(text,now))return false;
  ++link16_ppli_sent;
  return true;
}
// Era: the aircraft's Link 16 was receive-only until the Increment 3.2B /
// RACR upgrades added transmit. This mod models that late-upgrade jet, so the
// own-position (PPLI) transmit below is kept.
void transmit_link16(double now) {
  if(!api.link16_tx || !finite(now) || now<0)return;
  try {
    if(last_link16_ppli<0 || now-last_link16_ppli>=link16_ppli_interval-1e-9) {
      last_link16_ppli=now;
      if(!send_link16_ppli(now))++link16_failures;
    }
  } catch(...) { ++link16_failures; }
}
bool publish_link16(EDPARAM& p,double now,bool powered) {
  bool complete = put(p,"F22_LINK16_TX_READY",api.ready&&api.link16_tx?1:0);
  complete &= put(p,"F22_LINK16_TX_ENABLED",powered&&api.ready&&api.link16_tx?1:0);
  complete &= put(p,"F22_LINK16_PPLI_SUBMITTED",double(link16_ppli_sent));
  complete &= put(p,"F22_LINK16_TX_FAILURES",double(link16_failures));
  complete &= put(p,"F22_LINK16_LAST_SUBMIT_AGE",last_link16_submit<0?999:std::max(0.,now-last_link16_submit));
  return complete;
}
void retire_reports(double now) {
  for(auto i=reports.begin();i!=reports.end();) {
    if(now-i->second.time>report_lifetime_s||now<i->second.time-.05)i=reports.erase(i);
    else ++i;
  }
}
bool publish_latency(EDPARAM& p,double now) {
  double newest=999,oldest=0;
  for(const auto& [key,report]:reports) {
    const double age=std::max(0.,now-report.received);
    newest=std::min(newest,age);oldest=std::max(oldest,age);
  }
  const bool newest_written = put(p,"F22_DATALINK_NEWEST_RECEIVE_AGE",newest);
  return put(p,"F22_DATALINK_OLDEST_RECEIVE_AGE",reports.empty()?999:oldest) && newest_written;
}
std::optional<unsigned> publish_reports(EDPARAM& p) {
  refresh_handles(p);
  if (!p.numericReady() || !p.publicationReady()) return std::nullopt;
  const auto context = p.epoch();
  unsigned index = 0;
  for (const auto& [id, q] : reports) {
    if (index >= report_handles.size()) break;
    auto& row = report_handles[index++];
    for (std::size_t field = 0; field < row.size(); ++field) {
      if (row[field]) continue;
      char name[64]{};
      const int length = std::snprintf(name, sizeof name, "F22_DL_RX_%02u_%s", index, report_fields[field]);
      if (length > 0 && static_cast<std::size_t>(length) < sizeof name)
        row[field] = p.getParamHandle(name);
    }
    // Same payload on every update; only name construction and lookup are cached.
    const std::array<double, report_fields.size() - 1> values{{
      double(q.source), double(q.reporter), double(q.link), q.time,
      q.position.n, q.position.u, q.position.e, q.velocity.n, q.velocity.u, q.velocity.e,
      double(q.affiliation), q.flight ? 1. : 0., q.ppli ? 1. : 0., 1.,
      double(q.display_affiliation), q.display_flight ? 1. : 0., q.received,
      q.observation_known ? 1. : 0., q.observation_known ? q.time : 0.}};
    for (std::size_t field = 0; field < values.size(); ++field)
      if (p.epoch() != context || !p.setParamNumber(row[field], values[field])) return std::nullopt;
    if (p.epoch() != context || !p.setParamString(row.back(), q.type_name.data())) return std::nullopt;
  }
  return index;
}
bool host_faulted{}, teardown_faulted{};
void destroy_terminal() {
  if(constructed) {
    if(radio)api.receiver(radio,false);
    using Register=void(__fastcall*)(void*,unsigned char,void*);
    if(registered)if(auto reg=method<Register>(registered_interface,37))reg(registered_interface,2,nullptr);
    api.destroy(terminal.data());
    api.radio_destroy(transiver_storage.data());
    using DestroyStatus=void(__fastcall*)(void*,unsigned);
    if(auto destroy_status=method<DestroyStatus>(status_storage.data(),0))destroy_status(status_storage.data(),0);
  }
}
void clear_terminal() {
  constructed=registered=false;radio=owner=registered_interface=nullptr;own_id=0;
  reports.clear();previous=-1;received=rejected=0;++epoch;
  published_rx=published_tx=-1;raw_received=0;last_sender=0;last_kind=-1;
  capacity_dropped=capacity_evicted=accepted_reports=0;
  last_link16_ppli=last_link16_submit=-1;
  link16_ppli_sent=link16_failures=0;
}
void publish_offline(EDPARAM &p, int reason) {
  put(p,"F22_DL_RX_SEQUENCE",0);
  put(p,"F22_DL_RX_SCHEMA",0);
  put(p,"F22_DL_RX_COUNT",0);
  put(p,"F22_DATALINK_NATIVE_READY",0);
  put(p,"F22_DATALINK_NATIVE_REASON",reason);
  put(p,"F22_LINK16_TX_READY",0);
  put(p,"F22_LINK16_TX_ENABLED",0);
}
void solve(EDPARAM &p) {
  // Reports and pilot status share one commit. Early failures leave the
  // publication unavailable; no healthy RX frame can contain half-updated TX.
  const auto context = p.epoch();
  if (!put(p,"F22_DL_RX_SEQUENCE",0)) return;
  api.resolve();put(p,"F22_DATALINK_NATIVE_READY",api.ready?1:0);put(p,"F22_DATALINK_NATIVE_REASON",api.reason);
  // Withdraw the pilot TX enable until the commit below; the full Link 16
  // status (including submit age, which needs the model clock) is written there.
  put(p,"F22_LINK16_TX_ENABLED",0);
  if(!api.ready)return;
  auto la=api.aircraft();using Own=void*(__fastcall*)(void*);
  auto own_get=method<Own>(la,40);auto aircraft=own_get?own_get(la):nullptr;const double now=api.clock();
  if(!finite(now)||!readable(aircraft,640))return;
  if ((previous>=0&&now<previous)||(owner&&owner!=aircraft)) {
    reset();
    if (host_faulted) { publish_offline(p,7); return; }
  }
  previous=now;
  Controls controls;controls.load(p);
  const bool power=controls.power; // Incomplete controls publish reason 5 below.
  if(power&&!constructed&&!start(aircraft)){put(p,"F22_DATALINK_NATIVE_REASON",4);return;}
  if(constructed) {
    api.receiver(radio,power);api.radio_update(radio);drain();
    const bool tx=power&&api.link16_tx;
    api.transmitter(radio,tx);
    if(published_rx!=int(power)) {const unsigned bits=power?1:0;api.receivers(terminal.data(),bits);published_rx=int(power);}
    if(published_tx!=int(tx)) {
      const unsigned value=tx?1:0;api.defaults(api.communicator(terminal.data()),value);
      published_tx=int(tx);
    }
    if(power)transmit_link16(now);
  }
  if(!power)reports.clear();
  if(!controls.complete){publish_offline(p,5);return;}
  retire_reports(now);
  const auto index=publish_reports(p);
  bool complete = index.has_value() && p.epoch() == context;
  if (!complete) {
    if (p.epoch() == context) publish_offline(p,6);
    return;
  }
  complete &= put(p,"F22_DL_RX_SCHEMA",2);
  complete &= put(p,"F22_DL_RX_COUNT",*index);
  complete &= put(p,"F22_DL_RX_TIME",now);
  complete &= put(p,"F22_DL_RX_OWN",own_id);
  complete &= put(p,"F22_DL_RX_EPOCH",double(epoch));
  // RX_MESSAGES/ACCEPTED_REPORTS are pass criteria in tools/diagnostics/AllRadarCases.lua.
  put(p,"F22_DATALINK_RX_MESSAGES",double(received));
  put(p,"F22_DATALINK_ACCEPTED_REPORTS",double(accepted_reports));
  if (NativeDiagnostics::enabled(p)) { // 11-L12: no cockpit, test or suite reader.
    put(p,"F22_DATALINK_REJECTED",double(rejected));
    put(p,"F22_DATALINK_CAPACITY_DROPPED",double(capacity_dropped));
    put(p,"F22_DATALINK_CAPACITY_EVICTED",double(capacity_evicted));
    put(p,"F22_DATALINK_RAW_MESSAGES",double(raw_received));
    put(p,"F22_DATALINK_LAST_SENDER",last_sender);put(p,"F22_DATALINK_LAST_KIND",last_kind);
  }
  complete &= publish_latency(p,now);
  complete &= publish_link16(p,now,power);
  if (p.epoch()!=context) return;
  if (!complete || !put(p,"F22_DL_RX_SEQUENCE",double(sequence+1))) publish_offline(p,6);
  else ++sequence;
}
} // namespace
void reset() {
  __try {
    destroy_terminal();
    host_faulted = teardown_faulted;
  } __except (NativeHostFault::filter(GetExceptionCode())) {
    host_faulted = teardown_faulted = true;
  }
  clear_terminal();
}
void update(EDPARAM &p) {
  __try {
    if (host_faulted) publish_offline(p,7);
    else solve(p);
  } __except (NativeHostFault::filter(GetExceptionCode())) {
    host_faulted = true;
    __try {
      publish_offline(p,7);
    } __except (NativeHostFault::filter(GetExceptionCode())) {
      handle_owner = nullptr;
    }
  }
}
} // namespace NativeDatalink
