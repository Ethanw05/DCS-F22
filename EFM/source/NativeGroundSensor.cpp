// GPL-3.0-or-later. Independent bounded GMT detector using shared DCS services.
// Game logic for a fictional flight-sim cockpit display: detection thresholds,
// ranges and track rules are estimates (see GroundMovingTargets.h).
// Scene access occurs on the owned avLuaDevice clock after the AESA scheduler.
// No mission/export truth, global enumeration, or FA18C runtime dependency.
#include "NativeGroundSensor.h"
#include "GroundMovingTargets.h"
#include "GroundSensorHostProfile.h"
#include <Cockpit/CockpitAPI_Declare.h>
#include <Windows.h>
#include <atomic>
#include <array>
#include <functional>
#include <map>
#include <mutex>
#include <string>
#include <cstring>
#include <limits>
#include <utility>
namespace NativeGroundSensor { namespace {
using namespace GroundMovingTargets;
struct VecF {float n,u,e;};
struct Scene {};
using Query=std::function<int(Scene&)>;
static_assert(sizeof(Query)==64,"Qualified MSVC scene callback ABI");
bool readable(std::uintptr_t a,std::size_t n) {
  MEMORY_BASIC_INFORMATION m{};
  return a&&VirtualQuery(reinterpret_cast<void*>(a),&m,sizeof(m))&&m.State==MEM_COMMIT&&
    !(m.Protect&(PAGE_GUARD|PAGE_NOACCESS))&&n<=m.RegionSize&&a>=reinterpret_cast<std::uintptr_t>(m.BaseAddress)&&
    a-reinterpret_cast<std::uintptr_t>(m.BaseAddress)<=m.RegionSize-n;
}
bool executable(std::uintptr_t address) {
  MEMORY_BASIC_INFORMATION region{};
  if (!address || !VirtualQuery(reinterpret_cast<void*>(address),&region,sizeof(region))
      || region.State != MEM_COMMIT || (region.Protect & (PAGE_GUARD | PAGE_NOACCESS))) return false;
  constexpr DWORD access=PAGE_EXECUTE | PAGE_EXECUTE_READ | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;
  return (region.Protect & access) != 0;
}
template<class F> F method(void *object,unsigned index) {
  const auto address=reinterpret_cast<std::uintptr_t>(object);
  if (!readable(address,sizeof(void*))) return nullptr;
  const auto table=*reinterpret_cast<const std::uintptr_t*>(address);
  if (index > 128 || table > std::numeric_limits<std::uintptr_t>::max() - index*sizeof(void*)) return nullptr;
  const auto slot=table + index*sizeof(void*);
  if (!readable(slot,sizeof(void*))) return nullptr;
  const auto function=*reinterpret_cast<const std::uintptr_t*>(slot);
  return executable(function) ? reinterpret_cast<F>(function) : nullptr;
}
bool module_profile(HMODULE module,AesaHostProfile::Image& image) {
  image={};
  const auto address=reinterpret_cast<std::uintptr_t>(module);
  if (!readable(address,sizeof(IMAGE_DOS_HEADER))) return false;
  const auto dos=reinterpret_cast<const IMAGE_DOS_HEADER*>(module);
  if (dos->e_magic != IMAGE_DOS_SIGNATURE || dos->e_lfanew < 0 || dos->e_lfanew > 1048576) return false;
  const auto header=address + static_cast<std::uintptr_t>(dos->e_lfanew);
  if (!readable(header,sizeof(IMAGE_NT_HEADERS64))) return false;
  const auto pe=reinterpret_cast<const IMAGE_NT_HEADERS64*>(header);
  if (pe->Signature != IMAGE_NT_SIGNATURE || pe->FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64
      || pe->OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC) return false;
  image={pe->FileHeader.TimeDateStamp,pe->OptionalHeader.SizeOfImage};
  return true;
}
const GroundSensorHostProfile::Profile* qualified_profile(HMODULE common,HMODULE objects,
                                                         HMODULE world,HMODULE general,HMODULE graphics) {
  GroundSensorHostProfile::Modules modules{};
  if (!module_profile(common,modules.scene.cockpit) || !module_profile(objects,modules.scene.objects)
      || !module_profile(world,modules.scene.world) || !module_profile(general,modules.scene.general)
      || !module_profile(graphics,modules.graphics)) return nullptr;
  return GroundSensorHostProfile::select(modules);
}
struct Api {
  using Clock=double(__cdecl*)();using Aircraft=void*(__cdecl*)();
  using Point=Vec*(__fastcall*)(void*,Vec*);
  using Velocity=const VecF*(__fastcall*)(const void*);
  using Type=const unsigned char*(__fastcall*)(const void*);
  using Dead=bool(__fastcall*)(const void*);
  using Flag=bool(__fastcall*)(const void*,int);
  using Position=const float*(__fastcall*)(void*);
  using Camera=void*(__fastcall*)(void*,int);
  using Clip=const void*(__fastcall*)(const void*);
  using Intersect=const char*(__fastcall*)(const Scene&,const Vec&,const Vec&,Vec&,double&,Vec&);
  Clock clock{};Aircraft aircraft{};Point point{};Type type{};Dead dead{};Flag flag{};Position position{};Intersect intersect{};Camera camera{};Clip clip{};
  void **manager{},**land{};
  std::atomic<bool> ready{};int reason=1;
  bool exports_ready() const {
    return clock&&aircraft&&point&&type&&dead&&flag&&position&&manager&&land&&intersect&&camera&&clip;
  }
  void initialize() {
    if(ready||reason==2)return;
    auto common=GetModuleHandleW(L"CockpitBase.dll"),objects=GetModuleHandleW(L"edObjects.dll"),
      world=GetModuleHandleW(L"World.dll"),general=GetModuleHandleW(L"WorldGeneral.dll"),graphics=GetModuleHandleW(L"GraphicsVista.dll");
    if(!common||!objects||!world||!general||!graphics)return;
    if (!qualified_profile(common,objects,world,general,graphics)) {reason=2;return;}
    clock=reinterpret_cast<Clock>(GetProcAddress(world,"?GetModelTime@wTime@@SANXZ"));
    aircraft=reinterpret_cast<Aircraft>(GetProcAddress(common,"?c_LA@cockpit@@YAPEAVIwoLA@@XZ"));
    point=reinterpret_cast<Point>(GetProcAddress(general,"?GetPoint@MovingObject@@UEAA?AVVec3d@osg@@XZ"));
    type=reinterpret_cast<Type>(GetProcAddress(general,"?Type@MovingObject@@QEBAAEBVwsType@@XZ"));
    dead=reinterpret_cast<Dead>(GetProcAddress(general,"?IsDead@MovingObject@@UEBA_NXZ"));
    flag=reinterpret_cast<Flag>(GetProcAddress(general,"?IsFlag@MovingObject@@QEBA?B_NH@Z"));
    camera=reinterpret_cast<Camera>(GetProcAddress(graphics,"??0Camera@Graphics@@QEAA@W4Type@01@@Z"));
    clip=reinterpret_cast<Clip>(GetProcAddress(graphics,"?getClipVolume@Camera@Graphics@@QEBAPEBVClipVolume@@XZ"));
    position=reinterpret_cast<Position>(GetProcAddress(general,"?Position@MovingObject@@UEAAAEBV?$wPosition3@M@@XZ"));
    manager=reinterpret_cast<void**>(GetProcAddress(objects,"?instance@viObjectManager@@2PEAV1@EA"));
    land=reinterpret_cast<void**>(GetProcAddress(general,"?globalLand@@3PEAVwTerrain@@EA"));
    intersect=reinterpret_cast<Intersect>(GetProcAddress(objects,"?intersectSegment@@YAPEBDAEBVISceneObject@@AEBVVec3d@osg@@1AEAV23@AEAN2@Z"));
    const bool ok=exports_ready();
    reason=ok?0:3;ready.store(ok,std::memory_order_release);
  }
} api;
struct Controls {
  bool active{},array_active{},search{},request{},fan{},illuminated{},map{};
  double resource{},elevation{},stamp=-100,range{},az{},request_sequence{};
  Vec request_point{};
  unsigned request_token{};
  // Multi-track requests: a new sequence value starts tracking track_request_id
  // and/or drops track_drop_id; both zero drops every requested track.
  double track_request_sequence=-1;
  unsigned track_request_id{},track_drop_id{};
  std::uint64_t source_epoch{};
};
struct Output {
  unsigned routine_after{}; // Last completed maintenance attempt, not an observation.
  bool ready{},map{};int reason=4;double stamp{};std::uint64_t generation{};unsigned queries{},candidates{},terrain_rejects{},object_rejects{},speed_rejects{},ground_candidates{},truncated{};
  unsigned motion_unavailable{},slow_rejects{},fast_rejects{},misses{};
  unsigned motion_samples{},association_rejects{};
  double minimum_speed_kt{},maximum_speed_kt{};
  Vec origin{};double heading{},az{},dt{};Contacts contacts;
  double mdv=Doppler::base_mdv_mps; // In force at the centre of the latest beam job.
  TargetTracks tracks;
  Contact selected{};bool acquiring{},memory{},fixed{};unsigned rcs_rejects{},selected_type{};double request_sequence=-1;
};
std::mutex state_mutex;
Controls controls;
Output output;
std::atomic<std::uint64_t> epoch{1};
Measurements measurements;
Contact selected;
// Up to eight tracks, fed only by new detections. The old single-track request
// ('selected') is mirrored into this table so both views agree.
TargetTracks target_tracks;
unsigned mirrored_track{};
double track_request_seen=-1; // Survives source retirement: a request runs once.
// Game publication policy, matching the existing .5-second ground packet lease.
// An interleaved air job is not itself evidence that this measurement was lost.
constexpr double current_track_seconds = .5;
// Shared surface-search limits: maximum beam/selected range, +/-60deg scan
// sector and the age after which a selected or measured track is dropped.
constexpr double maximum_range_m = 160*1852.;
constexpr double scan_limit_rad = pi/3;
constexpr double track_age_s = 5;
// A selected track coasts this long without a detection before it is dropped.
constexpr double selected_coast_s = track_coast_s;
bool track_memory(const Contact& contact, bool terrain_fixed, double now) noexcept {
  if (!contact.id && !terrain_fixed) return false;
  return !std::isfinite(now) || !std::isfinite(contact.stamp) || now < contact.stamp
    || now - contact.stamp > current_track_seconds
    || (!terrain_fixed && !contact.association_valid);
}
Vec acquisition_point{};
bool acquiring{},fixed{};
unsigned selected_type{};
double request_sequence=-1,acquisition_time{};
std::uint64_t sampled_epoch{};
double last_query=-1;
double last_job_started=-1,last_job_completed=-1;
bool source_faulted{},previous_active{};
unsigned publication_sequence{};
std::map<std::string,void*> handles;
EDPARAM* parameter_owner{};
std::uint64_t parameter_epoch{};
void bind_context(EDPARAM& p) {
  if(parameter_owner!=&p||parameter_epoch!=p.epoch()) {
    handles.clear();parameter_owner=&p;parameter_epoch=p.epoch();
  }
}
double get(EDPARAM& p, const std::string& name) {
  const double unavailable = std::numeric_limits<double>::quiet_NaN();
  bind_context(p);
  if (!p.numericReady()) return unavailable;
  auto& handle = handles[name];
  if (!handle) handle = p.getParamHandle(name.c_str());
  double value{};
  if (!p.getParamNumber(handle,value)) return unavailable;
  return value;
}
struct Publication {
  EDPARAM& parameters;
  std::uint64_t context_epoch{};
  bool healthy = true;
  void put(const std::string& name, double value) {
    if (parameters.epoch() != context_epoch) {
      healthy = false;
      return;
    }
    bind_context(parameters);
    if (!parameters.publicationReady()) {
      healthy = false;
      return;
    }
    auto& handle = handles[name];
    if (!handle) handle = parameters.getParamHandle(name.c_str());
    if (parameters.epoch() != context_epoch || !parameters.setParamNumber(handle, value)) healthy = false;
  }
  bool current() const noexcept {
    return healthy && parameters.epoch() == context_epoch;
  }
};
void *moving(Scene &s) {
  using Registered=void*(__fastcall*)(void*);auto reg=method<Registered>(&s,6);
  void *r=reg?reg(&s):nullptr;
  auto cast=method<Registered>(r,7);return cast?cast(r):nullptr;
}
unsigned id(Scene&s){using ID=unsigned(__fastcall*)(void*);auto f=method<ID>(&s,1);return f?f(&s):0;}
bool motion(void *unit, Vec& result) {
  // MovingObject's exported base getter does not dispatch derived vehicles.
  // The shared scene contract and Hornet GMT predicate call virtual slot38.
  const auto get_velocity = method<Api::Velocity>(unit,38);
  const auto value = get_velocity ? get_velocity(unit) : nullptr;
  if (!value || !readable(reinterpret_cast<std::uintptr_t>(value),sizeof(VecF))) return false;
  result = {value->n,value->u,value->e};
  return std::isfinite(length(result)) && length(result)<=1500;
}
void record_motion(Output& stats, const Vec& velocity) {
  const double speed=length(velocity)*knot;
  if(!stats.motion_samples)stats.minimum_speed_kt=stats.maximum_speed_kt=speed;
  else {
    stats.minimum_speed_kt=std::min(stats.minimum_speed_kt,speed);
    stats.maximum_speed_kt=std::max(stats.maximum_speed_kt,speed);
  }
  ++stats.motion_samples;
}
bool terrain_visible(const Vec&from,const Vec&to) {
  // FA18C 4A12B0 -> globalLand virtual+104: intersect a normalized ray,
  // then require the terrain hit within 500m on EACH axis of the target.
  using Ray=bool(__fastcall*)(void*,const VecF&,const VecF&,float,VecF*);
  void *land=api.land?*api.land:nullptr;auto terrain=method<Ray>(land,13);
  const Vec delta=to-from;const double distance=length(delta);
  if(!terrain||distance<=0)return false;
  const VecF a{static_cast<float>(from.n),static_cast<float>(from.u),static_cast<float>(from.e)},
      direction{static_cast<float>(delta.n/distance),static_cast<float>(delta.u/distance),static_cast<float>(delta.e/distance)};
  VecF hit{};
  return terrain(land,a,direction,185200.f,&hit)&&std::abs(hit.n-to.n)<=500&&
      std::abs(hit.u-to.u)<=500&&std::abs(hit.e-to.e)<=500;
}
bool visible(const Vec&from,const Vec&to,unsigned target,unsigned own,Output&stats) {
  if(!terrain_visible(from,to)){++stats.terrain_rejects;return false;}
  using Segment=int(__fastcall*)(void*,const Vec&,const Vec&,unsigned,Query);
  void *manager=*api.manager;auto query=method<Segment>(manager,24);if(!query)return false;
  struct SegmentState { const Vec* from;const Vec* to;Output* stats;unsigned own{},tested{},nearest_id{};
    double distance{},nearest{}; };
  SegmentState context{&from,&to,&stats,own,0,0,length(to-from),length(to-from)};
  Query each=[c=&context](Scene& object) {
    const unsigned object_id=id(object);
    if(object_id==c->own)return 0;
    if(++c->tested>32){++c->stats->truncated;return 1;}
    Vec point{},normal{};double fraction=2;
    if(api.intersect(object,*c->from,*c->to,point,fraction,normal)&&fraction>=0&&fraction<=1&&fraction*c->distance<c->nearest){
      c->nearest=fraction*c->distance;c->nearest_id=object_id;
    }
    return 0;
  };
  // Same separate scene-object obstruction query used by APG-73 AG visibility.
  (void)query(manager,from,to,35,std::move(each));
  const bool accepted=context.tested<=32&&(context.nearest_id==target||context.distance-context.nearest<10);
  if(!accepted&&context.tested<=32)++stats.object_rejects; // Cap overflow counts as truncated only.
  return accepted;
}
bool positive_response(void *unit) {
  using Response=void*(__fastcall*)(void*);
  using RCS=float(__fastcall*)(void*,float,const VecF&);
  auto getter=method<Response>(unit,59);void *response=getter?getter(unit):nullptr;
  auto value=method<RCS>(response,6);
  if(!value)return false;
  const float cross_section=value(response,0.f,VecF{1,0,0});
  return std::isfinite(cross_section)&&cross_section>0;
}
// Graphics::Camera::getClipVolume builds ClipVolumeCamera using the SAME
// shared constructor as the Hornet's 5DEBD0. Query manager+152, not an AABB.
const void *volume(Vec origin,double heading,double elevation,double half_az,double half_el,double range) {
  for(double value:{origin.n,origin.u,origin.e,heading,elevation,half_az,half_el,range})
    if(!std::isfinite(value))return nullptr;
  if(std::abs(origin.n)>3e7||std::abs(origin.e)>3e7||std::abs(origin.u)>1e5||
      half_az<=0||half_el<=0||half_az>scan_limit_rad||half_el>scan_limit_rad||range<40||range>maximum_range_m)return nullptr;
  struct CameraState {alignas(16) std::array<std::byte,784> data{};bool initialized{};};
  thread_local CameraState c;
  const float h=static_cast<float>(heading),el=static_cast<float>(elevation),ch=std::cos(h),sh=std::sin(h),ce=std::cos(el),se=std::sin(el);
  const std::array<float,12> pose{ch*ce,se,sh*ce,-ch*se,ce,-sh*se,-sh,0,ch,
    static_cast<float>(origin.n),static_cast<float>(origin.u),static_cast<float>(origin.e)};
  // Native ClipVolumeCamera aspect is half-angle ratio, not tangent ratio.
  const std::array<float,5> projection{static_cast<float>(2*half_az),static_cast<float>(2*half_el),
    static_cast<float>(half_az/half_el),0,static_cast<float>(range)};
  for(float value:pose)if(!std::isfinite(value))return nullptr;
  for(float value:projection)if(!std::isfinite(value))return nullptr;
  if(!c.initialized){api.camera(c.data.data(),0);c.initialized=true;}
  for(unsigned row=0;row<4;++row)std::memcpy(c.data.data()+560+16*row,pose.data()+row*3,12);
  std::memcpy(c.data.data()+688,projection.data(),sizeof(projection));c.data[776]=std::byte{1};
  return api.clip(c.data.data());
}
}
void reset(){epoch.fetch_add(1);std::lock_guard<std::mutex>lock(state_mutex);controls={};output={};handles.clear();}
namespace {
void retire_sampler(std::uint64_t generation) {
  measurements.reset(generation);
  selected={};selected_type=0;target_tracks.clear();mirrored_track=0;
  acquiring=false;fixed=false;request_sequence=-1;
  acquisition_point={};acquisition_time=0;last_query=-1;
  last_job_started=-1;last_job_completed=-1;
  previous_active=false;
  sampled_epoch=generation;
}
void retire_source(double now, int reason) {
  const auto generation=epoch.fetch_add(1)+1;
  retire_sampler(generation);
  Output unavailable;unavailable.stamp=std::isfinite(now)?now:0;unavailable.generation=generation;unavailable.reason=reason;
  std::lock_guard<std::mutex> lock(state_mutex);
  controls={};output=unavailable;
}
void refresh_selected(RequestIdentity request, double now) {
  const auto* measured=measurements.find(selected.id);
  if (measured && measurements.belongs_to(selected.id,request) &&
      now>=measured->stamp && now-measured->stamp<=track_age_s) {
    selected=*measured;
    if(selected.association_valid && selected.velocity_valid && length(selected.velocity)>3)selected_type=2;
  }
}
bool acquisition_report(const Controls& c, const Contact& measured, RequestIdentity request, double now) {
  if (c.request_token && measured.id != c.request_token) return false;
  if (!measured.association_valid || !measurements.belongs_to(measured.id,request) ||
      measured.stamp<acquisition_time || measured.stamp>now) return false;
  const auto delta=measured.point-acquisition_point;
  return std::abs(delta.n)<=500 && std::abs(delta.u)<=500 && std::abs(delta.e)<=500;
}
void accept_reports(const Controls& c, double now) {
  measurements.release(now);
  const RequestIdentity request{c.source_epoch,c.request_sequence};
  if (selected.id) { refresh_selected(request,now); return; }
  if (!acquiring || !c.request) return;
  const auto values=measurements.contacts(true);
  const Contact* candidate=nullptr;
  for (const auto& measured:values) {
    if (!acquisition_report(c,measured,request,now)) continue;
    if (candidate) return; // Competing measured candidates do not grant perfect identity.
    candidate=&measured;
  }
  if (!candidate) return;
  selected=*candidate;acquiring=false;fixed=false;
  selected_type=!c.map || (selected.velocity_valid&&length(selected.velocity)>3)?2:1;
}
void service_tracks(const Controls& c, double now) {
  target_tracks.advance(now);
  if (c.track_request_sequence>=0 && c.track_request_sequence!=track_request_seen) {
    track_request_seen=c.track_request_sequence;
    if (c.track_request_sequence>0) {
      if (!c.track_request_id && !c.track_drop_id) target_tracks.drop_requested();
      if (c.track_drop_id) (void)target_tracks.drop(c.track_drop_id);
      if (c.track_request_id)
        if (const auto* contact=measurements.find(c.track_request_id)) (void)target_tracks.request(*contact,now);
    }
  }
  if (mirrored_track && mirrored_track!=selected.id) { (void)target_tracks.drop(mirrored_track,true);mirrored_track=0; }
  if (selected.id && target_tracks.find(selected.id)==TargetTracks::none && target_tracks.request(selected,now,true))
    mirrored_track=selected.id;
  // Only a newer measured detection moves a track; otherwise it coasts.
  for (std::size_t i=0;i<target_tracks.size();++i) {
    const auto& track=target_tracks[i];
    if (!track.id) continue;
    const auto* contact=measurements.find(track.id);
    if (contact && contact->association_valid && contact->stamp>track.updated)
      (void)target_tracks.observe(track.id,contact->measured,contact->stamp);
  }
}
void synchronize_request(const Controls& c, double now) {
  if (c.request_sequence == request_sequence) return;
  measurements.retarget();
  request_sequence=c.request_sequence;
  selected={};selected_type=0;fixed=false;acquiring=c.request;
  acquisition_point=c.request_point;acquisition_time=now;
}
void service_request(const Controls& c, Output& stats, const ArrayService& service, double now) {
  if(c.request || c.illuminated || request_sequence>=0)synchronize_request(c,now);
  stats.request_sequence=request_sequence;
  if(c.illuminated&&!service.beam.surface_search&&service.beam.task_source)
    stats.routine_after=service.beam.task_source;
}
bool pointing_clock(const Controls& c,double now) {
  return api.ready&&c.array_active&&c.source_epoch==epoch.load()&&std::isfinite(now)&&now>=c.stamp&&now-c.stamp<=.5;
}
bool pointing_geometry(const Controls& c) {
  return std::isfinite(c.range)&&c.range>=40&&c.range<=maximum_range_m&&std::isfinite(c.elevation);
}
Vec predicted_point(const Contact& contact,double now) {
  Vec target=contact.point;
  const double age=now-contact.stamp;
  if(contact.velocity_valid&&age>=0&&age<=track_age_s){
    target.n+=contact.velocity.n*age;target.u+=contact.velocity.u*age;target.e+=contact.velocity.e*age;
  }
  return target;
}
Vec selected_point(const Controls& c,const Output& observed,double now) {
  const bool current=observed.ready&&now>=observed.stamp&&now-observed.stamp<=.5;
  if(current&&observed.request_sequence==c.request_sequence&&(observed.selected.id||observed.fixed))
    return predicted_point(observed.selected,now);
  if(current&&c.request_token)
    for(const auto& contact:observed.contacts)
      if(contact.id==c.request_token&&now>=contact.stamp&&now-contact.stamp<=track_age_s)
        return predicted_point(contact,now);
  return c.request_point;
}
bool aim_at(AesaRadar::SurfaceRequest& request,Vec target,const AesaRadar::Pose& pose) {
  const Vec delta{target.n-pose.position.n,target.u-pose.position.u,target.e-pose.position.e};
  const double distance=length(delta);
  if(!std::isfinite(distance)||distance<40||distance>maximum_range_m)return false;
  request.direction={delta.n/distance,delta.u/distance,delta.e/distance};request.point=true;
  request.range_m=std::min(maximum_range_m,std::max(request.range_m,distance*1.1));
  return true;
}
bool routine_candidate(AesaRadar::SurfaceRequest request,const Contact& contact,double now,const AesaRadar::Pose& pose) {
  if(!contact.id||now-contact.stamp<.75||now-contact.stamp>track_age_s)return false;
  if(!aim_at(request,predicted_point(contact,now),pose))return false;
  const auto ray=request.direction;
  const double forward=ray.n*pose.forward.n+ray.u*pose.forward.u+ray.e*pose.forward.e;
  const double right=ray.n*pose.right.n+ray.u*pose.right.u+ray.e*pose.right.e;
  const double up=ray.n*pose.up.n+ray.u*pose.up.u+ray.e*pose.up.e;
  return std::abs(std::atan2(right,forward))<=scan_limit_rad&&std::abs(std::atan2(up,std::hypot(forward,right)))<=scan_limit_rad;
}
void routine_request(AesaRadar::SurfaceRequest& request,const Output& observed,double now,const AesaRadar::Pose& pose) {
  const Contact* next=nullptr;
  const Contact* first=nullptr;
  for(const auto& contact:observed.contacts) {
    if(!routine_candidate(request,contact,now,pose))continue;
    if(!first||contact.id<first->id)first=&contact;
    if(contact.id>observed.routine_after&&(!next||contact.id<next->id))next=&contact;
  }
  if(!next)next=first;
  if(next&&aim_at(request,predicted_point(*next,now),pose)) {
    request.routine=true;request.routine_token=next->id;
  }
}
bool job_geometry(const AesaRadar::Beam& b) {
  const double norm=std::hypot(b.direction.n,b.direction.u,b.direction.e);
  return b.surface&&std::isfinite(norm)&&std::abs(norm-1)<.002
      &&std::isfinite(b.half_angle)&&b.half_angle>0&&b.half_angle<=10*pi/180
      &&std::isfinite(b.range_m)&&b.range_m>=40&&b.range_m<=maximum_range_m;
}
bool valid_job(const ArrayService& service,double now) {
  const auto& b=service.beam;
  return service.granted&&service.active&&job_geometry(b)
      &&std::isfinite(service.resource)&&service.resource>=.1&&service.resource<=1
      &&std::isfinite(b.started)&&std::isfinite(b.completes)&&b.completes>b.started
      &&now>=b.completes&&now-b.completes<=.25;
}
bool in_job(const Vec& origin,const Vec& point,const AesaRadar::Beam& beam) {
  const Vec delta=point-origin;
  const double distance=length(delta);
  return distance>=10&&distance<=beam.range_m
      &&delta.n*beam.direction.n+delta.u*beam.direction.u+delta.e*beam.direction.e>=distance*std::cos(beam.half_angle);
}
}
AesaRadar::SurfaceRequest pointing(double now,const AesaRadar::Pose& pose) noexcept {
  Controls c;Output observed;
  {std::lock_guard<std::mutex>lock(state_mutex);c=controls;observed=output;}
  AesaRadar::SurfaceRequest request;
  if(!pointing_clock(c,now)||!pointing_geometry(c))return request;
  request.valid=true;request.range_m=c.range;
  request.center_elevation=c.fan?-30*pi/180:-std::atan2(pose.position.u,c.range)+c.elevation;
  request.center_elevation=std::clamp(request.center_elevation,-60*pi/180,-pi/180);
  request.half_elevation=c.fan?29*pi/180:.001*pi/180;
  if(c.request){
    if(!aim_at(request,selected_point(c,observed,now),pose))return {};
  }else if(c.search)routine_request(request,observed,now,pose);
  return request;
}
void sample(void *owned_radar, const ArrayService& service) {
  if(!owned_radar||!api.ready.load(std::memory_order_acquire))return;
  auto generation=epoch.load();
  if(generation!=sampled_epoch)retire_sampler(generation);
  const double now=api.clock();
  const auto clock_state=measurements.advance(now);
  if(clock_state==ClockState::unavailable) {
    if(!source_faulted)retire_source(now,6);
    source_faulted=true;return;
  }
  if(clock_state==ClockState::discontinuity) {
    retire_source(now,7);source_faulted=false;previous_active=false;return;
  }
  source_faulted=false;
  Controls c;Output stats;
  {std::lock_guard<std::mutex>lock(state_mutex);c=controls;stats=output;}
  const bool command_current=std::isfinite(c.stamp)&&now>=c.stamp&&now-c.stamp<=.5;
  c.active=c.active&&c.source_epoch==generation&&command_current&&service.active;
  c.request=c.request&&c.active;
  if(previous_active&&!c.active) {
    retire_source(now,8);previous_active=false;return;
  }
  previous_active=c.active;
  c.illuminated=valid_job(service,now)&&
    (service.beam.started!=last_job_started||service.beam.completes!=last_job_completed);
  c.az=service.azimuth;c.resource=service.resource;
  stats.ready=true;stats.reason=0;stats.stamp=now;stats.generation=generation;
  if(stats.map!=c.map) {
    // Search returns belong to their detection mode. A MAP stationary hit
    // cannot become a GMT mover merely by changing the page. Keep acquired
    // track measurements and their filter across that same view change.
    measurements.discard_search();stats.contacts.clear();stats.routine_after=0;
    target_tracks.drop_requested();
  }
  stats.map=c.map;
  // FRZ holds pixels, not the transmitter. MAP uses the same beam-gated
  // surface returns without GMT's moving-speed rejection.
  // c.active already requires a finite clock and a current (<= .5 s) command.
  if(!c.active) {
    retire_sampler(generation);stats.selected_type=0;stats.acquiring=false;stats.memory=false;stats.contacts.clear();stats.selected={};stats.fixed=false;stats.tracks.clear();
    std::lock_guard<std::mutex>lock(state_mutex);if(epoch.load()==generation)output=stats;return;
  }
  // A completed array grant is an RF event, not an optional coast refresh.
  if(!c.illuminated&&now>=last_query&&now-last_query<.015)return;
  if(c.illuminated){last_job_started=service.beam.started;last_job_completed=service.beam.completes;}
  const double dt=last_query<0?.02:std::clamp(now-last_query,0.,.1);
  last_query=now;
  service_request(c,stats,service,now);
  accept_reports(c,now);
  stats.association_rejects=measurements.statistics().ambiguous;
  service_tracks(c,now);stats.tracks=target_tracks;
  if(!c.illuminated) {
    // Background air jobs own these intervals. Acquisition and tracking
    // cannot bypass the common array service budget.
    if((selected.id||fixed)&&now-selected.stamp>selected_coast_s){selected={};fixed=false;}
    stats.contacts=measurements.contacts();stats.selected=selected;stats.selected_type=selected_type;
    stats.fixed=fixed;stats.memory=track_memory(selected,fixed,now);stats.acquiring=acquiring;
    std::lock_guard<std::mutex>lock(state_mutex);if(epoch.load()==generation)output=std::move(stats);return;
  }
  void *la=api.aircraft();using Own=void*(__fastcall*)(void*);auto own_get=method<Own>(la,40);
  void *own=own_get?own_get(la):nullptr;
  const auto basis=own?api.position(own):nullptr;
  if(!own||!readable(reinterpret_cast<std::uintptr_t>(basis),64))return;
  Vec origin{};
  if(!api.point(own,&origin)||!std::isfinite(length(origin))||
    std::abs(origin.n)>3e7||std::abs(origin.e)>3e7||std::abs(origin.u)>1e5)return;
  Vec own_velocity{};
  if(!motion(own,own_velocity))return;
  const double heading=std::atan2(basis[2],basis[0]);
  if(!std::isfinite(heading)||std::hypot(basis[2],basis[0])<.001)return;
  using ID=unsigned(__fastcall*)(void*);void *own_vi=static_cast<std::byte*>(own)+120;
  auto own_id_get=method<ID>(own_vi,1);const unsigned own_id=own_id_get?own_id_get(own_vi):0;
  if(fixed){
    const auto relative=selected.point-origin;
    const bool measured=in_job(origin,selected.point,service.beam)&&
      std::atan2(relative.u,std::hypot(relative.n,relative.e))<-pi/180&&terrain_visible(origin,selected.point);
    if(measured)selected.stamp=now;
    else if(now-selected.stamp>=selected_coast_s+2*dt){fixed=false;selected={};}
    stats.contacts.clear();stats.selected=selected;stats.selected_type=selected_type;stats.fixed=fixed;
    stats.memory=track_memory(selected,fixed,now);stats.acquiring=false;stats.dt=dt;
    std::lock_guard<std::mutex>lock(state_mutex);if(epoch.load()==generation)output=std::move(stats);return;
  }
  if(selected.id&&now-selected.stamp>=selected_coast_s+2*dt)selected={};
  double az=c.az;
  const bool tracking=selected.id!=0;
  if(!c.search&&!acquiring&&!tracking){
    stats.contacts.clear();stats.selected={};stats.fixed=false;stats.acquiring=false;
    std::lock_guard<std::mutex>lock(state_mutex);if(epoch.load()==generation)output=std::move(stats);return;
  }
  const double beam_heading=std::atan2(service.beam.direction.e,service.beam.direction.n);
  az=difference(beam_heading,heading);
  const double elevation=std::atan2(service.beam.direction.u,std::hypot(service.beam.direction.n,service.beam.direction.e));
  const double half=service.beam.half_angle;
  const void *clip=volume(origin,beam_heading,elevation,half,half,service.beam.range_m);
  if(!clip)return;
  stats.mdv=Doppler::mdv(own_velocity,{service.beam.direction.n,service.beam.direction.u,service.beam.direction.e});
  stats.motion_samples=0;stats.minimum_speed_kt=0;stats.maximum_speed_kt=0;
  struct SearchState { Controls* controls;Output* stats;Vec origin,own_velocity;double heading{};unsigned own_id{},visited{},visibility{};double now{};bool tracking{};
    unsigned returns{};const AesaRadar::Beam* beam{};std::uint64_t dwell{}; };
  SearchState context{&c,&stats,origin,own_velocity,heading,own_id,0,0,now,tracking,0,&service.beam,
    Doppler::dwell_key(service.beam.completes)};
  Query each=[state=&context](Scene& object) {
    auto& c=*state->controls;auto& stats=*state->stats;
    const auto& origin=state->origin;const double heading=state->heading;
    const unsigned own_id=state->own_id;const double now=state->now;const bool tracking=state->tracking;
    constexpr unsigned maximum_scene_visits = 512;
    if(++state->visited>maximum_scene_visits||state->returns>=maximum_returns){++stats.truncated;return 1;}
    ++stats.candidates;const auto object_id=id(object);
    if(!object_id||object_id==own_id)return 0;
    void *unit=moving(object);if(!unit||api.dead(unit))return 0;
    const auto type=api.type(unit);if(!readable(reinterpret_cast<std::uintptr_t>(type),3))return 0;
    if(acquiring||tracking){if(type[0]<1||type[0]>3)return 0;}
    else if(type[0]<1||type[0]>2||!api.flag(unit,32))return 0;
    if(c.map&&!acquiring&&!tracking&&type[0]!=2)return 0;
    ++stats.ground_candidates;
    Vec velocity{};
    if(!motion(unit,velocity)){++stats.motion_unavailable;return 0;}
    record_motion(stats,velocity);
    Vec point{};if(!api.point(unit,&point))return 0;
    const auto relative=point-origin;
    if(!in_job(origin,point,*state->beam))return 0;
    if(!acquiring&&!tracking&&std::hypot(relative.n,relative.e)>c.range)return 0;
    // Grazing limit: contacts at/above -1deg are rejected even inside the frustum.
    const double depression=-std::atan2(relative.u,std::hypot(relative.n,relative.e));
    if(!(depression>Doppler::minimum_depression_rad))return 0;
    if(acquiring){const auto d=point-acquisition_point;if(std::abs(d.n)>500||std::abs(d.u)>500||std::abs(d.e)>500)return 0;}
    if(!c.map) {
      // Doppler detection (game estimate): search, acquisition and track
      // updates all need the vehicle's speed ALONG the line of sight to clear
      // the minimum detectable velocity for this look direction, then pass a
      // range/grazing-dependent probability decided once per (vehicle, dwell).
      // A stopped or crossing vehicle therefore gives no return here.
      if(!Doppler::plausible_speed(velocity)){++stats.speed_rejects;++stats.fast_rejects;return 0;}
      const double radial=Doppler::radial_speed(velocity,relative);
      const double threshold=Doppler::mdv(state->own_velocity,relative);
      if(!(std::abs(radial)>threshold-Doppler::rolloff_mps)){++stats.speed_rejects;++stats.slow_rejects;return 0;}
      const double chance=Doppler::probability(radial,threshold,length(relative),depression);
      if(!Doppler::detected(chance,object_id,state->dwell)){++stats.misses;return 0;}
    }
    if(state->visibility>=16){++stats.truncated;return 0;}
    ++state->visibility;
    if(!visible(origin,point,object_id,own_id,stats))return 0;
    if((acquiring||tracking)&&!positive_response(unit)){++stats.rcs_rejects;return 0;}
    const RawReturn hit{object_id,point,velocity,now,type[0]};
    const RequestIdentity request{c.source_epoch,c.request_sequence};
    if(measurements.queue(hit,origin,heading,c.resource,acquiring||tracking,state->own_velocity,request,c.request_token))++state->returns;
    return 0;
  };
  using VolumeQuery=int(__fastcall*)(void*,const void*,unsigned,Query);
  void *manager=*api.manager;auto query=method<VolumeQuery>(manager,19);
  if(!query){
    stats.ready=false;stats.reason=5;
    std::lock_guard<std::mutex>lock(state_mutex);if(epoch.load()==generation)output=std::move(stats);return;
  }
  ++stats.queries;(void)query(manager,clip,32,std::move(each));
  // 4A4B80 initializes the acquisition timer to 3 seconds; 4A02E0 falls
  // back to a fixed terrain designation only if the same terrain LOS passes.
  if(acquiring&&now-acquisition_time>=3){
    acquiring=false;fixed=!c.request_token&&in_job(origin,acquisition_point,service.beam)&&terrain_visible(origin,acquisition_point);
    if(fixed){selected={0,acquisition_point,{},now};selected_type=3;}
  }
  stats.origin=origin;stats.heading=heading;stats.az=az;stats.dt=dt;stats.contacts=measurements.contacts();
  stats.selected=selected;stats.selected_type=selected_type;stats.memory=track_memory(selected,fixed,now);stats.acquiring=acquiring;stats.fixed=fixed;
  std::lock_guard<std::mutex>lock(state_mutex);if(epoch.load()==generation)output=std::move(stats);
}
namespace {
bool committed(double value) {
  return std::isfinite(value)&&value>=2&&value<=16777214&&std::fmod(value,2)==0;
}
bool flag(EDPARAM& p,const char* name,bool& value) {
  const double raw=get(p,name);
  if(raw!=0&&raw!=1)return false;
  value=raw==1;return true;
}
bool request_token(EDPARAM& p,unsigned& value) {
  const double token=get(p,"F22_AG_TRACK_REQUEST_ID");
  if(!std::isfinite(token)||token<0||token>=maximum_token||std::floor(token)!=token)return false;
  value=static_cast<unsigned>(token);
  return true;
}
bool track_token(double value,double maximum) {
  return std::isfinite(value)&&value>=0&&value<=maximum&&std::floor(value)==value;
}
Controls read_controls(EDPARAM& p,double now) {
  Controls c;
  const auto context_epoch=p.epoch();
  const double before=get(p,"F22_AG_NATIVE_CONTROL_SEQUENCE");
  if(!committed(before)||get(p,"F22_AG_NATIVE_CONTROL_SCHEMA")!=1)return c;
  c.stamp=get(p,"F22_AG_NATIVE_CONTROL_TIME");
  const double source_epoch=get(p,"F22_AG_NATIVE_CONTROL_EPOCH");
  const double raw_mode=get(p,"F22_AG_MODE");
  // 1 = map, 2/3 = ground-mover search/track. The former sea, terrain and
  // ranging codes 4..7 are retired and are refused like any other bad value.
  if(!std::isfinite(raw_mode)||raw_mode<1||raw_mode>3||std::floor(raw_mode)!=raw_mode)return {};
  const int mode=static_cast<int>(raw_mode);
  c.map=mode==1;c.search=true;
  c.elevation=get(p,"F22_AG_VIDEO_ANTENNA_DEG")*pi/180;
  bool operating{},silent{},active{},power{},radar_power{};
  if(!flag(p,"F22_AG_VIDEO_FAN",c.fan)||!flag(p,"F22_AG_TRACK_REQUEST_ACTIVE",c.request)||
    !flag(p,"F22_AG_RADAR_OPERATING",operating)||!flag(p,"F22_AG_SILENT",silent)||
    !flag(p,"F22_AG_ACTIVE",active)||!flag(p,"MAIN_POWER",power)||!flag(p,"RADAR_PWR",radar_power))return {};
  c.array_active=get(p,"HUD_MODE")==7&&power&&radar_power&&operating&&(!silent||active);
  c.active=c.array_active&&(c.search||c.request);
  c.range=get(p,"F22_AG_RADAR_RANGE_NM")*1852;
  c.request_sequence=get(p,"F22_AG_TRACK_REQUEST_SEQUENCE");
  if(!request_token(p,c.request_token))return {};
  c.request_point={get(p,"F22_AG_TRACK_REQUEST_NORTH"),get(p,"F22_AG_TRACK_REQUEST_ALTITUDE"),get(p,"F22_AG_TRACK_REQUEST_EAST")};
  // Optional multi-track request. A cockpit that has not written these (or
  // writes nonsense) simply makes no request; it does not invalidate the packet.
  const double track_sequence=get(p,"F22_AG_GMT_TRK_REQ_SEQ");
  if(track_token(track_sequence,16777215)) {
    const double wanted=get(p,"F22_AG_GMT_TRK_REQ_ID"),unwanted=get(p,"F22_AG_GMT_TRK_DROP_ID");
    if(track_token(wanted,maximum_token-1)&&track_token(unwanted,maximum_token-1)) {
      c.track_request_sequence=track_sequence;
      c.track_request_id=static_cast<unsigned>(wanted);c.track_drop_id=static_cast<unsigned>(unwanted);
    }
  }
  const bool source_known=std::isfinite(source_epoch)&&source_epoch>=1&&source_epoch<=16777215&&std::floor(source_epoch)==source_epoch;
  const bool request_known=std::isfinite(c.request_sequence)&&c.request_sequence>=0&&c.request_sequence<=16777215&&std::floor(c.request_sequence)==c.request_sequence;
  const bool fresh=std::isfinite(now)&&std::isfinite(c.stamp)&&now>=c.stamp&&now-c.stamp<=.5;
  if(!source_known||!request_known||!fresh||!std::isfinite(c.elevation)||!std::isfinite(c.range)||
      c.range<40||c.range>maximum_range_m||
      (c.request&&!std::isfinite(length(c.request_point)))||
      before!=get(p,"F22_AG_NATIVE_CONTROL_SEQUENCE")||context_epoch!=p.epoch())return {};
  c.source_epoch=static_cast<std::uint64_t>(source_epoch);
  if(c.source_epoch!=epoch.load())return {};
  return c;
}
int publication_reason(bool fresh,const Output& result) {
  if (fresh) return 0;
  if (!api.ready.load(std::memory_order_acquire) && api.reason >= 1 && api.reason <= 3) return api.reason;
  return result.reason ? result.reason : 4;
}
}
void update(EDPARAM &p) {
  if(!p.publicationReady()) {
    std::lock_guard<std::mutex>lock(state_mutex);controls={};return;
  }
  api.initialize();const double now=api.ready?api.clock():-1;
  const Controls c=read_controls(p,now);
  Output result;{std::lock_guard<std::mutex>lock(state_mutex);controls=c;result=output;}
  const auto generation=epoch.load();
  const bool fresh=p.numericReady()&&api.ready&&result.ready&&result.generation==generation&&std::isfinite(now)&&
    std::isfinite(result.stamp)&&now>=result.stamp&&now-result.stamp<=.5;
  Publication publication{p,p.epoch()};
  publication_sequence=publication_sequence>=16777212?2:publication_sequence+2;
  publication.put("F22_AG_NATIVE_SEQUENCE",publication_sequence-1);
  if (!publication.current()) {
    std::lock_guard<std::mutex> lock(state_mutex);
    controls = {};
    return; // Without the odd marker, preserve the prior payload and its source lease.
  }
  publication.put("F22_AG_NATIVE_SCHEMA",1);publication.put("F22_AG_NATIVE_SOURCE_EPOCH",static_cast<double>(generation));
  publication.put("F22_AG_NATIVE_MAP",result.map?1:0);
  // Retired sea and ranging outputs: constant zeros, kept only because the
  // cockpit packet reader still copies and validates these names.
  publication.put("F22_AG_NATIVE_SEA",0);publication.put("F22_AG_AGR_VALID",0);
  publication.put("F22_AG_AGR_RANGE_FT",0);publication.put("F22_AG_AGR_VELOCITY_KT",0);
  publication.put("F22_AG_GMT_SCHEMA",2);publication.put("F22_AG_GMT_MDV",result.mdv);
  publication.put("F22_AG_GMT_READY",fresh?1:0);publication.put("F22_AG_GMT_REASON",publication_reason(fresh,result));
  const bool search_current=result.map==c.map;
  publication.put("F22_AG_GMT_LAST_TIME",result.stamp);publication.put("F22_AG_GMT_COUNT",fresh&&c.active&&search_current?static_cast<double>(result.contacts.size()):0);
  publication.put("F22_AG_GMT_QUERY_COUNT",result.queries);publication.put("F22_AG_GMT_CANDIDATES",result.candidates);
  publication.put("F22_AG_GMT_GROUND_CANDIDATES",result.ground_candidates);publication.put("F22_AG_GMT_TRUNCATED",result.truncated);
  publication.put("F22_AG_GMT_TERRAIN_REJECTS",result.terrain_rejects);publication.put("F22_AG_GMT_OBJECT_REJECTS",result.object_rejects);publication.put("F22_AG_GMT_SPEED_REJECTS",result.speed_rejects);
  publication.put("F22_AG_GMT_MOTION_UNAVAILABLE",result.motion_unavailable);
  publication.put("F22_AG_GMT_SLOW_REJECTS",result.slow_rejects);publication.put("F22_AG_GMT_FAST_REJECTS",result.fast_rejects);
  publication.put("F22_AG_GMT_MISSES",result.misses);
  publication.put("F22_AG_GMT_MOTION_SAMPLES",result.motion_samples);
  publication.put("F22_AG_GMT_MIN_SPEED_KT",result.minimum_speed_kt);
  publication.put("F22_AG_GMT_MAX_SPEED_KT",result.maximum_speed_kt);
  publication.put("F22_AG_GMT_ASSOCIATION_REJECTS",result.association_rejects);
  publication.put("F22_AG_GMT_RCS_REJECTS",result.rcs_rejects);publication.put("F22_AG_GMT_ACTIVITY_DT",result.dt);
  // Track file: positions are coasted to 'now' on the last filtered velocity.
  const bool tracks_current=fresh&&c.active;
  unsigned track_count=0;
  for(std::size_t i=0;i<result.tracks.size();++i) {
    const auto& track=result.tracks[i];const auto prefix="F22_AG_GMT_TRK_"+std::to_string(i+1)+"_";
    const double age=now-track.updated;
    const bool valid=tracks_current&&track.id&&std::isfinite(age)&&age>=0&&age<=track_coast_s;
    publication.put(prefix+"VALID",valid?1:0);publication.put(prefix+"ID",valid?track.id:0);
    if(!valid)continue;
    ++track_count;
    const Vec point=TargetTracks::predicted(track,now);
    const double speed=std::hypot(track.velocity.n,track.velocity.e);
    double heading=speed>.5?std::atan2(track.velocity.e,track.velocity.n):0; // rad true, 0..2pi
    if(heading<0)heading+=2*pi;
    publication.put(prefix+"N",point.n);publication.put(prefix+"E",point.e);publication.put(prefix+"U",point.u);
    publication.put(prefix+"VN",track.velocity.n);publication.put(prefix+"VE",track.velocity.e);
    publication.put(prefix+"SPEED",speed);publication.put(prefix+"HDG",heading);
    publication.put(prefix+"AGE",age);publication.put(prefix+"QUALITY",TargetTracks::quality(track,now));
  }
  publication.put("F22_AG_GMT_TRK_COUNT",track_count);
  const auto primary_slot=result.tracks.primary();
  publication.put("F22_AG_GMT_TRK_PRIMARY",tracks_current&&primary_slot!=TargetTracks::none?static_cast<double>(primary_slot+1):0);
  // Old single-track outputs: the selected (first/primary) track. With no old
  // request in force they follow the primary entry of the track file instead.
  auto t=result.selected;bool memory=result.memory,fixed_track=result.fixed;unsigned track_type=result.selected_type;
  if(!t.id&&!fixed_track&&!c.request&&!result.acquiring&&tracks_current&&primary_slot!=TargetTracks::none) {
    const auto& track=result.tracks[primary_slot];
    t={};t.id=track.id;t.point=TargetTracks::predicted(track,now);t.velocity=track.velocity;t.stamp=track.updated;
    t.velocity_valid=track.hits>=2;t.domain=2;
    memory=now-track.updated>track_fresh_s;t.association_valid=!memory;track_type=2;
  }
  const bool measured_age=std::isfinite(t.stamp)&&now>=t.stamp&&now-t.stamp<=selected_coast_s;
  const bool tracked=fresh&&c.active&&measured_age&&(t.id||fixed_track);
  publication.put("F22_AG_NATIVE_TRACK_VALID",tracked?1:0);publication.put("F22_AG_NATIVE_TRACK_ID",tracked?t.id:0);
  publication.put("F22_AG_NATIVE_TRACK_REQUEST_SEQUENCE",fresh?result.request_sequence:-1);
  publication.put("F22_AG_NATIVE_TRACK_ACQUIRING",fresh&&c.active&&result.acquiring?1:0);
  publication.put("F22_AG_NATIVE_TRACK_MEMORY",tracked&&memory?1:0);
  publication.put("F22_AG_NATIVE_TRACK_TYPE",tracked?track_type:0);
  publication.put("F22_AG_NATIVE_TRACK_DOMAIN",tracked?t.domain:0);
  publication.put("F22_AG_NATIVE_TRACK_TIME",t.stamp);
  publication.put("F22_AG_NATIVE_TRACK_VELOCITY_VALID",tracked&&t.velocity_valid?1:0);
  publication.put("F22_AG_NATIVE_TRACK_ASSOCIATION_VALID",tracked&&t.association_valid?1:0);
  publication.put("F22_AG_NATIVE_TRACK_POSITION_SIGMA_M",t.position_sigma_m);
  publication.put("F22_AG_NATIVE_TRACK_VELOCITY_SIGMA_MPS",t.velocity_sigma_mps);
  const double tv[]={t.point.n,t.point.u,t.point.e,t.velocity.n,t.velocity.u,t.velocity.e};
  const char*tn[]={"N","U","E","VN","VU","VE"};
  for(unsigned j=0;j<6;++j)publication.put(std::string("F22_AG_NATIVE_TRACK_")+tn[j],tv[j]);
  for(std::size_t i=0;i<result.contacts.size()&&fresh&&c.active;++i) {
    const auto&contact=result.contacts[i];const auto prefix="F22_AG_GMT_"+std::to_string(i+1)+"_";
    publication.put(prefix+"ID",contact.id);publication.put(prefix+"TIME",contact.stamp);
    publication.put(prefix+"ASSOCIATION_VALID",contact.association_valid?1:0);
    publication.put(prefix+"AZ",contact.observed_az);publication.put(prefix+"RANGE",contact.horizontal_range);
    publication.put(prefix+"VR",contact.radial_speed);
    const double values[]={contact.point.n,contact.point.u,contact.point.e,contact.velocity.n,contact.velocity.u,contact.velocity.e};
    const char*names[]={"N","U","E","VN","VU","VE"};
    for(unsigned j=0;j<6;++j)publication.put(prefix+names[j],values[j]);
  }
  if(!publication.current()||epoch.load()!=generation) {
    {std::lock_guard<std::mutex>lock(state_mutex);controls={};}
    publication.put("F22_AG_NATIVE_TRACK_VALID",0);publication.put("F22_AG_GMT_READY",0);
    publication.put("F22_AG_GMT_COUNT",0);publication.put("F22_AG_GMT_TRK_COUNT",0);
    return; // Keep the packet odd; consumers must withdraw this interrupted copy.
  }
  publication.put("F22_AG_NATIVE_SEQUENCE",publication_sequence);
}
}
