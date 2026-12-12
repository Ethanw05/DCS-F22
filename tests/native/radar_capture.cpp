// Opt-in ground-radar texture capture: sweep plan, view override, sequencing,
// file names, JSON report, and the actual owner callbacks driving one live
// capture and one sweep with no renderer present (GPU copies are refused).
#include "../../EFM/source/NativeGroundVideo.cpp"
#include <filesystem>
#include <fstream>
#include <iostream>
#include <sstream>

namespace {
namespace C=GroundVideoCapture;
using GroundVideoView::View;
struct Field { double value{};std::string text; };
std::map<std::string,Field> bus;
unsigned checks{},failures{};
double clock_value=10.2;
void require(bool condition,const char* description) {
  ++checks;
  if (!condition) {++failures;std::cout<<"FAIL "<<description<<'\n';}
}
bool close_to(double a,double b,double tolerance=1e-6) { return std::abs(a-b)<=tolerance; }
double world_clock() { return clock_value; }
void* resolve(const char* name) { return &bus[name]; }
void store(void* handle,double value) { static_cast<Field*>(handle)->value=value; }
void store_text(void* handle,const char* value) { static_cast<Field*>(handle)->text=value; }
bool number(const void* handle,double& value,bool) { value=static_cast<const Field*>(handle)->value;return true; }
bool text(const void* handle,char* buffer,unsigned size) {
  const auto& value=static_cast<const Field*>(handle)->text;
  if (!size || value.size()+1>size) return false;
  std::memcpy(buffer,value.c_str(),value.size()+1);
  return true;
}
void* camera_constructor(void* out,int) { std::memset(out,0,784);return out; }
std::string slurp(const std::filesystem::path& path) {
  std::ifstream in(path,std::ios::binary);std::ostringstream out;out<<in.rdbuf();return out.str();
}
bool balanced(const std::string& json) {
  int depth=0;bool quoted=false;
  for (std::size_t i=0;i<json.size();++i) {
    const char c=json[i];
    if (quoted) {if (c=='\\') ++i;else if (c=='"') quoted=false;continue;}
    if (c=='"') quoted=true;
    else if (c=='{' || c=='[') ++depth;
    else if ((c=='}' || c==']') && --depth<0) return false;
  }
  return depth==0 && !quoted;
}
View exp3_view() {
  View v;v.enabled=true;v.stamp=clock_value;v.north=1000;v.altitude=5000;v.east=2000;
  v.range_nm=20;v.width_deg=6.6;v.collection=1;v.scan_fraction=.5;v.gain=.4;v.mode=1;v.expansion=3;
  v.center_m=20000;v.span_m=2315;v.view_epoch=1;v.stabilized=true;v.patch_n=21000;v.patch_u=300;v.patch_e=2500;
  return v;
}
GroundVideoView::Aircraft aircraft_at(double stamp) {
  GroundVideoView::Aircraft a;a.valid=true;a.stamp=stamp;a.north=1000;a.altitude=5000;a.east=2000;
  return a;
}

void names_and_formats() {
  require(C::file_name(7,"RadarOrtho","bin")=="cap_007_RadarOrtho.bin","texture file name");
  require(C::file_name(42,{},"json")=="cap_042.json","report file name");
  require(C::file_name(-5,{},"json")=="cap_000.json" && C::file_name(5000,"mfd8","bin")=="cap_999_mfd8.bin",
      "index is bounded to three digits");
  require(C::sweep_name(12)=="sweep_012.json","sweep index file name");
  require(C::bytes_per_pixel(16)==8 && C::bytes_per_pixel(39)==4 && C::bytes_per_pixel(40)==4
      && C::bytes_per_pixel(41)==4 && C::bytes_per_pixel(28)==4 && C::bytes_per_pixel(87)==4
      && C::bytes_per_pixel(10)==8 && C::bytes_per_pixel(71)==0,"DXGI pixel sizes");
  require(!C::refusal(512,512,16,1) && !C::refusal(2048,2048,28,1),"expected radar targets are accepted");
  require(std::string_view(C::refusal(512,512,16,4))=="multisampled"
      && std::string_view(C::refusal(0,512,16,1))=="bad_size"
      && std::string_view(C::refusal(8192,512,16,1))=="bad_size"
      && std::string_view(C::refusal(512,512,71,1))=="unsupported_format"
      && std::string_view(C::refusal(4096,4096,2,1))=="too_large","unsafe textures are refused, never dumped");
}
void sweep_plan() {
  const auto& s=C::sweep;
  require(s.size()==13,"thirteen sweep captures");
  const double spans[]={2315,1024,256,128,256,256,2315,2315,2315,2315,2315,2315,256};
  bool ok=true;
  for (std::size_t i=0;i<13;++i) ok=ok && s[i].span_m==spans[i];
  require(ok,"sweep patch sizes in the requested order");
  require(s[4].park_m==400 && s[5].shift_tiles==1 && s[0].park_m==0 && s[0].shift_tiles==0,"parked and shifted steps");
  require(s[6].detail==1 && s[7].detail==8 && s[8].detail==24 && s[0].detail<0,"resolution multiplier steps");
  require(s[9].gain==.3f && s[10].gain==.5f && s[0].gain<0,"gain steps");
  require(std::string_view(s[11].preset)=="EXP3" && s[11].detail==1 && s[11].gain==.5f
      && std::string_view(s[12].preset)=="F18_TA" && s[12].span_m==256
      && std::string_view(s[0].preset)=="DBS2_F16","preset steps");
}
void view_override() {
  const double now=clock_value;
  const auto live=GroundVideoView::antenna(exp3_view(),aircraft_at(now),now);
  require(GroundVideoView::prepare(live,now).accepted,"live EXP3 view is accepted");
  const auto latch=C::latch(live);
  require(latch.valid && close_to(latch.patch_n,21000) && close_to(latch.patch_e,2500) && close_to(latch.patch_u,300)
      && close_to(latch.camera_n,live.north) && close_to(latch.camera_e,live.east),"latch keeps camera and designated point");
  auto map=live;map.expansion=0;
  require(!C::latch(map).valid,"sector map has no patch to latch");
  auto tight=live;tight.patch_n=tight.north+500;tight.patch_e=tight.east;
  require(!C::latch(tight).valid,"a patch too close for the widest step is refused");
  const double ground=std::hypot(latch.patch_n-latch.camera_n,latch.patch_e-latch.camera_e);
  std::array<View,C::sweep.size()> views;
  bool accepted=true,spans=true,centred=true;
  for (std::size_t i=0;i<C::sweep.size();++i) {
    const auto& s=C::sweep[i];
    views[i]=C::apply(live,s,latch,now,i+1,true);
    const auto frame=GroundVideoView::prepare(views[i],now);
    accepted=accepted && frame.accepted;
    const auto p=GroundVideoView::projection(frame);
    spans=spans && close_to(double(p.far_clip)-p.near_clip,s.span_m,.01);
    if (s.shift_tiles==0) {
      const auto centre=C::ground(views[i],p.near_clip,p.far_clip,.5,.5);
      centred=centred && close_to(centre.north,latch.patch_n,.05) && close_to(centre.east,latch.patch_e,.05);
    }
  }
  require(accepted,"every sweep view passes the normal camera admission");
  require(spans,"far-near equals the requested patch size");
  require(centred,"unshifted patches are centred on the designated point");
  const auto& base=views[0];
  require(close_to(base.north,latch.camera_n) && close_to(base.altitude,latch.camera_u) && close_to(base.center_m,ground)
      && base.expansion==3 && !base.fast && !base.frozen,"baseline keeps the latched camera");
  require(base.collection!=views[1].collection && base.erase_sequence!=views[1].erase_sequence
      && base.collection>=C::collection_base,"each step forces a fresh erased image");
  const auto& parked=views[4];
  require(close_to(std::hypot(parked.north-latch.patch_n,parked.altitude-latch.patch_u,parked.east-latch.patch_e),400,1e-6)
      && close_to(parked.heading,base.heading,1e-12) && close_to(parked.antenna_elevation,base.antenna_elevation,1e-9),
      "parked camera is 400 m from the patch on the same line of sight");
  const auto& tile=views[2];const auto& shifted=views[5];
  const double right_n=-std::sin(tile.heading),right_e=std::cos(tile.heading);
  require(close_to(shifted.north-tile.north,256*right_n,1e-6) && close_to(shifted.east-tile.east,256*right_e,1e-6)
      && shifted.heading==tile.heading && shifted.center_m==tile.center_m,"shifted tile is a parallel 256 m translation");
  const auto pt=GroundVideoView::projection({tile,true});
  bool abut=true;
  for (const double v : {0.,.5,1.}) {
    const auto a=C::ground(tile,pt.near_clip,pt.far_clip,1,v),b=C::ground(shifted,pt.near_clip,pt.far_clip,0,v);
    abut=abut && close_to(a.north,b.north,1e-6) && close_to(a.east,b.east,1e-6);
  }
  require(abut,"right edge of the tile is the left edge of the shifted tile");
  require(views[9].gain==.3f && views[10].gain==.5f && views[0].gain==live.gain,"gain override only where requested");
  require(std::string_view(C::grid_name(2,2))=="centre" && std::string_view(C::grid_name(0,0))=="near_left"
      && std::string_view(C::grid_name(4,4))=="far_right" && std::string_view(C::grid_name(1,3))=="grid","validation grid names");
}
void image_cycle() {
  GroundVideoView::ImageCycle cycle;
  require(!cycle.complete(),"no image is not complete");
  auto v=exp3_view();
  require(cycle.capture(v),"first image");
  for (int i=0;i<5;++i) cycle.submitted();
  require(!cycle.complete(),"EXP image needs six submissions");
  cycle.submitted();
  require(cycle.complete(),"EXP image complete after six submissions");
}
void sequencing() {
  C::Sequencer s;
  require(!s.active() && s.text(0).empty(),"idle sequencer shows nothing");
  require(!s.start(false,std::numeric_limits<double>::quiet_NaN()),"start needs a model clock");
  require(s.start(false,100) && s.active() && !s.sweeping() && s.total()==1 && s.text(100)=="CAPTURE 1/1","live capture starts");
  require(!s.start(true,100),"one capture per request: busy sequencer refuses another");
  for (unsigned i=0;i+1<C::Sequencer::settle_submissions;++i) require(!s.submitted(0,true),"settling");
  require(!s.submitted(0,false),"an incomplete image restarts settling");
  for (unsigned i=0;i+1<C::Sequencer::settle_submissions;++i) require(!s.submitted(0,true),"settling again");
  require(!s.submitted(5,true),"a sweep image never satisfies a live capture");
  for (unsigned i=0;i+1<C::Sequencer::settle_submissions;++i) s.submitted(0,true);
  require(s.submitted(0,true) && s.phase()==C::Phase::Gpu && s.hold(),"settled image triggers exactly one copy");
  require(!s.submitted(0,true),"no second copy for the same step");
  s.gpu_done(101);require(s.phase()==C::Phase::Heights && !s.hold(),"copy done, heights requested");
  s.heights_done(101);require(s.phase()==C::Phase::Write,"heights answered");
  require(s.written(102) && !s.active() && s.outcome()==C::Outcome::Done && s.text(103)=="CAPTURE DONE","live capture done");
  require(s.text(102+C::Sequencer::notice_s+1).empty(),"done notice expires");

  require(s.start(true,200) && s.sweeping() && s.total()==13,"sweep starts");
  std::uint64_t previous=0;bool unique=true,labels=true;
  for (int step=1;step<=13;++step) {
    unique=unique && s.serial()>previous;previous=s.serial();
    labels=labels && s.step()==step && &s.setting()==&C::sweep[static_cast<std::size_t>(step-1)];
    char expected[32];std::snprintf(expected,sizeof(expected),"CAPTURE %d/13",step);
    labels=labels && s.text(200)==expected;
    require(!s.submitted(0,true) && !s.submitted(previous-1,true),"other images do not count for this step");
    bool fired=false;
    for (unsigned i=0;i<C::Sequencer::settle_submissions;++i) fired=s.submitted(previous,true);
    require(fired,"step image settles");
    s.gpu_done(200);s.heights_done(200);
    require(s.written(200)==(step==13),"sweep ends after the last step only");
  }
  require(unique && labels,"steps are numbered, labelled and uniquely serialized");
  require(s.outcome()==C::Outcome::Done && s.text(201)=="CAPTURE DONE","sweep done");

  require(s.start(true,300),"second sweep");
  s.expire(300+C::Sequencer::settle_timeout_s-1);
  require(s.phase()==C::Phase::Settle,"still waiting inside the settle limit");
  s.expire(300+C::Sequencer::settle_timeout_s+1);
  require(s.phase()==C::Phase::Write && std::string_view(s.status())=="settle_timeout","settle limit reports a timeout");
  require(s.written(320) && s.outcome()==C::Outcome::Aborted && s.text(321)=="CAPTURE ABORTED 1/13","timed-out sweep stops");

  require(s.start(false,400),"third capture");
  for (unsigned i=0;i<C::Sequencer::settle_submissions;++i) s.submitted(0,true);
  s.expire(400+C::Sequencer::gpu_timeout_s+1);
  require(s.phase()==C::Phase::Heights && std::string_view(s.status())=="gpu_timeout","copy limit still writes a report");
  s.expire(400+C::Sequencer::gpu_timeout_s+C::Sequencer::heights_timeout_s+2);
  require(s.phase()==C::Phase::Write,"height query limit");
  s.expire(1);
  require(!s.active(),"a restarted model clock clears the capture");
  s.reset();
}
void report_text() {
  C::Record r;
  r.index=3;r.model_time=123.5;r.sweep=true;r.step=5;r.total=13;r.setting=C::sweep[4];r.frame_valid=true;
  r.view=exp3_view();r.view.north=std::numeric_limits<double>::quiet_NaN();
  r.projection={.1f,1.5f,.06f,19872.f,20128.f};
  r.params[2].number=2;r.params[4].number=.5f;r.preset_in_force="DBS2_F16";
  r.aircraft=aircraft_at(123.4);
  C::TerrainPoint p;p.name="centre";p.u=.5;p.v=.5;p.north=21000;p.east=2500;p.height=312.25;p.height_valid=true;
  r.terrain.push_back(p);p.name="grid";p.height_valid=false;r.terrain.push_back(p);
  C::TextureInfo t;t.name="RadarOrtho";t.target="RadarOrtho";t.status="ok";t.file="cap_003_RadarOrtho.bin";
  t.width=512;t.height=512;t.format=16;t.bytes_per_pixel=8;t.array_size=1;t.mip_levels=1;t.bytes=512*512*8;
  r.textures.push_back(t);t={};t.name="mfd8";t.target="mfd8";t.status="missing";r.textures.push_back(t);
  const auto json=C::json(r);
  require(balanced(json),"report brackets balance");
  for (const char* expected : {"\"schema\": 1","\"index\": 3","\"model_time\": 123.5","\"id\": \"e\"","\"park_m\": 400",
      "\"preset_override\": \"DBS2_F16\"","\"near\": 19872","\"far\": 20128","\"format_name\": \"R32G32_FLOAT\"",
      "\"bytes\": 2097152","\"status\": \"missing\"","\"file\": null","\"height\": 312.25","\"height\": null",
      "\"preset_sent\": null","\"preset_in_force\": \"DBS2_F16\"","\"expansion\": 3","\"range_nm\": 20",
      "\"side_m\": 256","\"resources_file\": null","\"x\": null","\"heading_deg\": 0"})
    if (json.find(expected)==std::string::npos) {require(false,expected);}
  require(json.find("nan")==std::string::npos && json.find("inf")==std::string::npos,"non-finite numbers become null");
  C::Json escape;escape.object().string("k","a\"b\\c\n").close();
  require(escape.text().find("\"a\\\"b\\\\c\\u000a\"")!=std::string::npos,"strings are escaped");
  std::vector<C::SweepEntry> entries{{1,4,C::sweep[0],"ok"},{2,5,C::sweep[1],"settle_timeout"}};
  const auto listing=C::sweep_json(entries,false,10,20);
  require(balanced(listing) && listing.find("\"json\": \"cap_005.json\"")!=std::string::npos
      && listing.find("\"complete\": false")!=std::string::npos && listing.find("\"planned\": 13")!=std::string::npos,
      "sweep index lists each capture");
}

// Actual owner callbacks, parameter bus and file output.
struct Rig {
  EDPARAM p;
  std::array<std::uintptr_t,2> object{};
  std::array<GroundVideoView::Param,18> params{};
  struct Buffer {std::uintptr_t data;int count,capacity;} buffer{};
  std::filesystem::path folder;
  View control=exp3_view();
  Rig() {
    bus.clear();NativeGroundVideo::handles.clear();
    p.ed_param_api.pfn_ed_cockpit_get_parameter_handle=resolve;
    p.ed_param_api.pfn_ed_cockpit_parameter_value_to_number=number;
    p.ed_param_api.pfn_ed_cockpit_update_parameter_with_number=store;
    p.ed_param_api.pfn_ed_cockpit_update_parameter_with_string=store_text;
    p.ed_param_api.pfn_ed_cockpit_parameter_value_to_string=text;
    NativeGroundVideo::reset();
    NativeGroundVideo::api.clock=world_clock;NativeGroundVideo::api.camera=camera_constructor;
    NativeGroundVideo::owned=object.data();NativeGroundVideo::guard.verify(true);
    buffer={reinterpret_cast<std::uintptr_t>(params.data()),18,18};
    folder=std::filesystem::temp_directory_path()/("f22_radar_capture_test_"+std::to_string(GetCurrentProcessId()));
    std::error_code ignored;std::filesystem::remove_all(folder,ignored);
    bus["F22_AG_CAPTURE_DIR"].text=folder.string();
    frame();
  }
  ~Rig() { NativeGroundVideo::reset();std::error_code ignored;std::filesystem::remove_all(folder,ignored); }
  // One rendered frame: fresh control and motion, camera then parameters.
  void frame() {
    control.stamp=clock_value;
    {std::lock_guard<std::mutex> lock(NativeGroundVideo::view_mutex);NativeGroundVideo::view=control;
     NativeGroundVideo::aircraft=aircraft_at(clock_value);}
    params={};
    camera=static_cast<const std::byte*>(NativeGroundVideo::camera(object.data()));
    NativeGroundVideo::parameters(object.data(),&buffer);
  }
  void update() { NativeGroundVideo::capture_update(p,control,true,clock_value); }
  GroundVideoView::Projection projection() const {
    GroundVideoView::Projection value{};std::memcpy(&value,camera+688,sizeof(value));return value;
  }
  std::array<float,3> position() const {
    std::array<float,3> value{};std::memcpy(value.data(),camera+560+48,sizeof(value));return value;
  }
  // The cockpit terrain service: height = 100 + north/1000.
  void answer() {
    const int count=static_cast<int>(bus["F22_AG_CAPTURE_QUERY_COUNT"].value);
    for (int i=1;i<=count;++i) {
      char name[64];
      std::snprintf(name,sizeof(name),"F22_AG_CAPTURE_QUERY_%02d_N",i);const double north=bus[name].value;
      std::snprintf(name,sizeof(name),"F22_AG_CAPTURE_REPLY_%02d_U",i);bus[name].value=100+north/1000;
      std::snprintf(name,sizeof(name),"F22_AG_CAPTURE_REPLY_%02d_VALID",i);bus[name].value=1;
      std::snprintf(name,sizeof(name),"F22_AG_CAPTURE_REPLY_%02d_LAT",i);bus[name].value=36.2;
      std::snprintf(name,sizeof(name),"F22_AG_CAPTURE_REPLY_%02d_LON",i);bus[name].value=-115.0;
      std::snprintf(name,sizeof(name),"F22_AG_CAPTURE_REPLY_%02d_LL_VALID",i);bus[name].value=1;
    }
    bus["F22_AG_CAPTURE_REPLY_SEQUENCE"].value=bus["F22_AG_CAPTURE_QUERY_SEQUENCE"].value;
  }
  const std::byte* camera{};
};
void live_capture() {
  Rig rig;
  rig.update();
  require(!NativeGroundVideo::capture_active.load() && bus["F22_AG_CAPTURE_SHOW"].value==0,"inert without a request");
  for (int i=0;i<10;++i) rig.frame();
  require(rig.params[2].number==2 && rig.params[4].number==.4f,"normal EXP3 parameters are untouched");
  const auto serial=NativeGroundVideo::image_state.serial;
  for (const auto& [name,value] : {std::pair{"F22_AG_CAPTURE_CURSOR_VALID",1.},{"F22_AG_CAPTURE_CURSOR_NORTH",21000.},
      {"F22_AG_CAPTURE_CURSOR_ALTITUDE",300.},{"F22_AG_CAPTURE_CURSOR_EAST",2500.}}) bus[name].value=value;
  bus["F22_AG_CAPTURE_REQUEST"].value=1;rig.update();
  require(NativeGroundVideo::capture_active.load() && bus["F22_AG_CAPTURE_TEXT"].text=="CAPTURE 1/1"
      && bus["F22_AG_CAPTURE_SHOW"].value==1,"request starts a capture and shows progress");
  bus["F22_AG_CAPTURE_SWEEP_REQUEST"].value=1;rig.update();
  require(bus["F22_AG_CAPTURE_TOTAL"].value==1,"a second request during a capture is ignored");
  for (int i=0;i<60 && !NativeGroundVideo::capture_frame.valid;++i) rig.frame();
  require(NativeGroundVideo::capture_frame.valid && NativeGroundVideo::image_state.serial==serial,
      "live capture records the retained cockpit image without a new one");
  require(C::finished(),"without a renderer the copy is refused, not attempted");
  rig.update();rig.update();
  require(bus["F22_AG_CAPTURE_QUERY_COUNT"].value==26 && bus["F22_AG_CAPTURE_QUERY_SEQUENCE"].value>0,
      "terrain grid and ownship are queried from the cockpit");
  rig.update();
  require(!std::filesystem::exists(rig.folder/"cap_000.json"),"report waits for terrain heights");
  rig.answer();rig.update();rig.update();
  const auto json=slurp(rig.folder/"cap_000.json");
  require(!json.empty() && balanced(json),"live report written");
  require(json.find("queue_refused_15")!=std::string::npos && json.find("\"file\": null")!=std::string::npos
      && !std::filesystem::exists(rig.folder/"cap_000_RadarOrtho.bin"),"missing renderer is recorded, no texture file");
  require(json.find("\"active\": false")!=std::string::npos && json.find("\"name\": \"centre\"")!=std::string::npos
      && json.find("\"name\": \"far_right\"")!=std::string::npos && json.find("\"latitude\": 36.2")!=std::string::npos
      && json.find("\"expansion\": 3")!=std::string::npos && json.find("\"preset_in_force\": \"DBS2_F16\"")!=std::string::npos
      && json.find("\"cursor\": {\n  \"valid\": true,\n  \"x\": 21000")!=std::string::npos
      && json.find("\"designation\": {\n  \"valid\": false")!=std::string::npos,
      "report carries view, preset, grid heights and lat/long");
  require(!NativeGroundVideo::capture_active.load() && bus["F22_AG_CAPTURE_TEXT"].text=="CAPTURE DONE","capture done");
  require(!std::filesystem::exists(rig.folder/"sweep_000.json"),"no sweep index for a live capture");
  clock_value+=C::Sequencer::notice_s+1;rig.update();
  require(bus["F22_AG_CAPTURE_SHOW"].value==0,"notice clears");
  clock_value=10.2;
}
void sweep_capture() {
  Rig rig;
  rig.update();
  for (int i=0;i<10;++i) rig.frame();
  auto map=rig.control;map.expansion=0;
  bus["F22_AG_CAPTURE_SWEEP_REQUEST"].value=1;
  NativeGroundVideo::capture_update(rig.p,map,true,clock_value);
  require(!NativeGroundVideo::capture_active.load() && bus["F22_AG_CAPTURE_TEXT"].text=="CAPTURE NEEDS EXP PATCH",
      "sweep needs an EXP patch");
  bus["F22_AG_CAPTURE_SWEEP_REQUEST"].value=2;rig.update();
  require(NativeGroundVideo::capture_active.load() && bus["F22_AG_CAPTURE_TEXT"].text=="CAPTURE 1/13","sweep starts");
  std::array<std::array<float,3>,C::sweep.size()> cameras{};
  bool spans=true,details=true,presets=true,gains=true,progress=true;
  for (std::size_t step=0;step<C::sweep.size();++step) {
    const auto& setting=C::sweep[step];
    std::string preset;
    for (int i=0;i<60 && !NativeGroundVideo::capture_frame.valid;++i) {
      rig.frame();
      if (NativeGroundVideo::render.capture_step && rig.params[7].text) preset=rig.params[7].text;
    }
    require(NativeGroundVideo::capture_frame.valid,"sweep step settles");
    const auto projection=rig.projection();
    spans=spans && close_to(double(projection.far_clip)-projection.near_clip,setting.span_m,.01);
    details=details && rig.params[2].number==(setting.detail>=0?setting.detail:2.f);
    gains=gains && rig.params[4].number==(setting.gain>=0?setting.gain:.4f);
    presets=presets && preset==setting.preset;
    cameras[step]=rig.position();
    char expected[32];std::snprintf(expected,sizeof(expected),"CAPTURE %d/13",static_cast<int>(step)+1);
    progress=progress && bus["F22_AG_CAPTURE_TEXT"].text==expected;
    rig.update();rig.update();rig.answer();rig.update();rig.update();rig.update();
  }
  require(spans,"each step renders its own far-near");
  require(details,"each step submits its own resolution multiplier");
  require(gains,"each step submits its own gain");
  require(presets,"each step sends its own preset string");
  require(progress,"progress text follows the step");
  require(cameras[0]==cameras[2] && cameras[0]==cameras[12],"sweep camera stays latched");
  require(close_to(std::hypot(double(cameras[5][0])-cameras[2][0],double(cameras[5][2])-cameras[2][2]),256,.01),
      "shifted step moves the camera one tile width");
  require(cameras[4]!=cameras[0],"parked step moves the camera");
  require(!NativeGroundVideo::capture_active.load() && bus["F22_AG_CAPTURE_TEXT"].text=="CAPTURE DONE","sweep done");
  unsigned reports=0;
  for (int index=0;index<13;++index) reports+=std::filesystem::exists(rig.folder/C::file_name(index,{},"json"));
  const auto listing=slurp(rig.folder/"sweep_000.json");
  require(reports==13 && balanced(listing) && listing.find("\"complete\": true")!=std::string::npos
      && listing.find("\"json\": \"cap_012.json\"")!=std::string::npos && listing.find("\"id\": \"j\"")!=std::string::npos,
      "thirteen reports and a complete sweep index");
  const auto shifted=slurp(rig.folder/"cap_005.json");
  require(shifted.find("\"shift_tiles\": 1")!=std::string::npos && shifted.find("\"side_m\": 256")!=std::string::npos
      && shifted.find("\"step\": 6")!=std::string::npos,"step report names its setting");
  std::string preset;
  for (int i=0;i<20;++i) {rig.frame();if (rig.params[7].text) preset=rig.params[7].text;}
  const auto projection=rig.projection();
  require(NativeGroundVideo::render.capture_step==0 && rig.params[2].number==2 && rig.params[4].number==.4f
      && preset=="DBS2_F16" && close_to(double(projection.far_clip)-projection.near_clip,2315,10.),
      "normal operation is restored after the sweep");
  // A press with no radar video rendering: one report, sweep stopped.
  bus["F22_AG_CAPTURE_SWEEP_REQUEST"].value=3;rig.update();
  require(NativeGroundVideo::capture_active.load(),"second sweep starts at the next free index");
  clock_value+=C::Sequencer::settle_timeout_s+1;rig.update();rig.update();
  const auto timeout=slurp(rig.folder/"cap_013.json");
  require(timeout.find("settle_timeout")!=std::string::npos && timeout.find("not_captured")!=std::string::npos
      && !NativeGroundVideo::capture_active.load() && bus["F22_AG_CAPTURE_TEXT"].text=="CAPTURE ABORTED 1/13"
      && slurp(rig.folder/"sweep_013.json").find("\"complete\": false")!=std::string::npos,
      "unrendered sweep reports a timeout and stops");
  clock_value=10.2;
}
void missing_folder() {
  Rig rig;
  bus["F22_AG_CAPTURE_DIR"].text="relative/path";
  rig.update();bus["F22_AG_CAPTURE_REQUEST"].value=1;rig.update();
  require(!NativeGroundVideo::capture_active.load() && bus["F22_AG_CAPTURE_TEXT"].text=="CAPTURE NO FOLDER",
      "a capture never writes outside an absolute cockpit-supplied folder");
}
}
int main() {
  names_and_formats();
  sweep_plan();
  view_override();
  image_cycle();
  sequencing();
  report_text();
  live_capture();
  sweep_capture();
  missing_folder();
  std::cout<<checks<<" checks, "<<failures<<" failures\n";
  return failures?1:0;
}
