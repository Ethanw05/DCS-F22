// GPL-3.0-or-later. Opt-in ground-radar texture capture for the game's own
// render targets: sweep plan, view override, sequencing, file names and the
// JSON report. Pure logic, no Windows or renderer dependency (the GPU copy is
// GroundVideoCaptureGpu.h). Inert until a DIAG keybind requests a capture.
#pragma once
#include "GroundVideoView.h"
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <string>
#include <string_view>
#include <vector>
namespace GroundVideoCapture {
using GroundVideoView::View;
using GroundVideoView::pi;

// One capture setting. A sweep overrides only the renderer view and three
// dynamic parameters of the owned indicator; cockpit state is never changed.
struct Setting {
  const char *id;       // Sweep item letter.
  const char *label;
  double span_m;        // far-near of the renderer patch; 0 keeps the live view.
  double park_m;        // >0: slant distance of the camera from the patch centre.
  double shift_tiles;   // Camera and patch moved right by this many patch widths.
  float detail;         // DynamicParam2 resolution multiplier; <0 keeps the mod's.
  float gain;           // DynamicParam4; <0 keeps the cockpit gain.
  const char *preset;   // DynamicParam7; null keeps the mod's preset.
};
inline constexpr Setting live{"live","live view, no override",0,0,0,-1,-1,nullptr};
inline constexpr std::array<Setting,13> sweep{{
  {"a","baseline EXP3 2315 m",2315,0,0,-1,-1,"DBS2_F16"},
  {"b","1024 m patch",1024,0,0,-1,-1,"DBS2_F16"},
  {"c","256 m patch",256,0,0,-1,-1,"DBS2_F16"},
  {"d","128 m patch",128,0,0,-1,-1,"DBS2_F16"},
  {"e","256 m patch, camera parked 400 m from patch",256,400,0,-1,-1,"DBS2_F16"},
  {"f","256 m patch shifted right one tile width",256,0,1,-1,-1,"DBS2_F16"},
  {"g1","2315 m, p2=1",2315,0,0,1,-1,"DBS2_F16"},
  {"g2","2315 m, p2=8",2315,0,0,8,-1,"DBS2_F16"},
  {"g3","2315 m, p2=24",2315,0,0,24,-1,"DBS2_F16"},
  {"h1","2315 m, gain 0.3",2315,0,0,-1,.3f,"DBS2_F16"},
  {"h2","2315 m, gain 0.5",2315,0,0,-1,.5f,"DBS2_F16"},
  {"i","preset EXP3, p2=1, gain 0.5",2315,0,0,1,.5f,"EXP3"},
  {"j","preset F18_TA 256 m (depth-only path)",256,0,0,-1,-1,"F18_TA"},
}};
// Override values that can never equal a cockpit collection/erase sequence.
inline constexpr double collection_base = 1e9, erase_base = 5e8;
// The widest sweep patch must keep a positive near plane.
inline constexpr double minimum_distance_m = 1300, maximum_distance_m = 150000;

// World geometry frozen at sweep start, so that every sweep image shares one
// camera and look direction regardless of ownship motion between steps.
struct Latch {
  bool valid{};
  double camera_n{},camera_u{},camera_e{},patch_n{},patch_u{},patch_e{},antenna_offset{};
};
// `v` is GroundVideoView::antenna() output for an accepted EXP view.
inline Latch latch(const View &v) {
  Latch l;
  if (v.expansion<=0) return l;
  const double bearing=v.heading+v.scan_center;
  l.camera_n=v.north;l.camera_u=v.altitude;l.camera_e=v.east;
  l.patch_n=v.stabilized?v.patch_n:v.north+v.center_m*std::cos(bearing);
  l.patch_e=v.stabilized?v.patch_e:v.east+v.center_m*std::sin(bearing);
  l.patch_u=v.patch_u;l.antenna_offset=v.antenna_offset;
  const double d=std::hypot(l.patch_n-l.camera_n,l.patch_e-l.camera_e);
  l.valid=true;
  for (const double x : {l.camera_n,l.camera_u,l.camera_e,l.patch_n,l.patch_u,l.patch_e,l.antenna_offset,d})
    if (!std::isfinite(x)) l.valid=false;
  l.valid=l.valid && d>=minimum_distance_m && d<=maximum_distance_m;
  return l;
}
// Renderer view for one sweep step. The camera looks along the latched bearing;
// the patch is the square [d-span/2, d+span/2] ahead of it, `span` wide.
inline View apply(View v,const Setting &s,const Latch &l,double now,std::uint64_t serial,bool enabled) {
  const double n=l.patch_n-l.camera_n,e=l.patch_e-l.camera_e,u=l.patch_u-l.camera_u;
  const double ground=std::hypot(n,e),bearing=std::atan2(e,n);
  double cn=l.camera_n,cu=l.camera_u,ce=l.camera_e,d=ground;
  if (s.park_m>0) {
    // Same line of sight, moved along it until `park_m` from the patch centre.
    const double k=s.park_m/std::hypot(ground,u);
    cn=l.patch_n-n*k;cu=l.patch_u-u*k;ce=l.patch_e-e*k;d=ground*k;
  }
  // Right of the look direction is (-sin, cos) in (north, east), as in
  // GroundVideoView::position. A parallel shift keeps tile edges collinear.
  const double shift=s.shift_tiles*s.span_m;
  cn-=std::sin(bearing)*shift;ce+=std::cos(bearing)*shift;
  v.enabled=enabled;v.frozen=false;v.stamp=now;
  v.north=cn;v.altitude=cu;v.east=ce;v.heading=bearing;v.scan_center=0;
  v.expansion=3;v.fast=false;v.qualified=true;v.gmt=false;v.interleave=false;
  v.center_m=d;v.span_m=s.span_m;v.width_deg=2*std::atan(s.span_m/(2*d))*180/pi;
  v.stabilized=true;v.patch_n=cn+d*std::cos(bearing);v.patch_e=ce+d*std::sin(bearing);v.patch_u=l.patch_u;
  v.antenna_offset=l.antenna_offset;
  v.antenna_elevation=std::atan2(l.patch_u-cu,d)+l.antenna_offset;
  if (s.gain>=0) v.gain=s.gain;
  v.scan_direction=1;
  v.collection=collection_base+static_cast<double>(serial);
  v.erase_sequence=erase_base+static_cast<double>(serial);
  return v;
}

// Renderer ground footprint assumed by this diagnostic (to be validated by the
// captures): a square of side far-near that starts `near` ahead of the camera
// along its horizontal look direction. u: 0 left..1 right, v: 0 near..1 far.
struct Ground { double north{},east{}; };
inline Ground ground(const View &v,double near_m,double far_m,double u,double v_forward) {
  const double bearing=v.heading+v.scan_center,side=far_m-near_m;
  const double forward=near_m+v_forward*side,right=(u-.5)*side;
  return {v.north+forward*std::cos(bearing)-right*std::sin(bearing),
          v.east+forward*std::sin(bearing)+right*std::cos(bearing)};
}
inline constexpr int grid = 5; // Terrain validation grid, grid*grid points.
inline const char *grid_name(int row,int column) {
  const int last=grid-1;
  if (row==last/2 && column==last/2) return "centre";
  if (row==0 && column==0) return "near_left";
  if (row==0 && column==last) return "near_right";
  if (row==last && column==0) return "far_left";
  if (row==last && column==last) return "far_right";
  return "grid";
}

// DXGI_FORMAT values this diagnostic can dump; 0 means unsupported.
inline unsigned bytes_per_pixel(unsigned format) {
  switch (format) {
    case 2: return 16;                                  // R32G32B32A32_FLOAT
    case 9: case 10: case 11: return 8;                 // R16G16B16A16 typeless/float/unorm
    case 15: case 16: return 8;                         // R32G32 typeless/float
    case 19: case 20: case 21: case 22: return 8;       // R32G8X24 family
    case 23: case 24: case 26: return 4;                // R10G10B10A2, R11G11B10_FLOAT
    case 27: case 28: case 29: return 4;                // R8G8B8A8 typeless/unorm/srgb
    case 33: case 34: case 35: return 4;                // R16G16 typeless/float/unorm
    case 39: case 40: case 41: return 4;                // R32 typeless, D32_FLOAT, R32_FLOAT
    case 44: case 45: case 46: return 4;                // R24G8 family
    case 53: case 54: case 55: case 56: return 2;       // R16 typeless/float, D16, R16_UNORM
    case 60: case 61: return 1;                         // R8 typeless/unorm
    case 87: case 88: case 90: case 91: case 92: case 93: return 4; // B8G8R8A8/X8 family
    default: return 0;
  }
}
inline const char *format_name(unsigned format) {
  switch (format) {
    case 2: return "R32G32B32A32_FLOAT"; case 10: return "R16G16B16A16_FLOAT";
    case 15: return "R32G32_TYPELESS"; case 16: return "R32G32_FLOAT";
    case 19: return "R32G8X24_TYPELESS"; case 20: return "D32_FLOAT_S8X24_UINT";
    case 24: return "R10G10B10A2_UNORM"; case 26: return "R11G11B10_FLOAT";
    case 27: return "R8G8B8A8_TYPELESS"; case 28: return "R8G8B8A8_UNORM"; case 29: return "R8G8B8A8_UNORM_SRGB";
    case 33: return "R16G16_TYPELESS"; case 34: return "R16G16_FLOAT";
    case 39: return "R32_TYPELESS"; case 40: return "D32_FLOAT"; case 41: return "R32_FLOAT";
    case 44: return "R24G8_TYPELESS"; case 45: return "D24_UNORM_S8_UINT";
    case 53: return "R16_TYPELESS"; case 54: return "R16_FLOAT"; case 55: return "D16_UNORM"; case 56: return "R16_UNORM";
    case 61: return "R8_UNORM";
    case 87: return "B8G8R8A8_UNORM"; case 88: return "B8G8R8X8_UNORM"; case 91: return "B8G8R8A8_UNORM_SRGB";
    default: return "OTHER";
  }
}
// Hard bounds for one dumped texture.
inline constexpr unsigned maximum_dimension = 4096;
inline constexpr std::uint64_t maximum_bytes = 32ull*1024*1024;
inline constexpr int maximum_index = 999;
// Returns null when the texture may be dumped, else the refusal recorded for it.
inline const char *refusal(unsigned width,unsigned height,unsigned format,unsigned samples) {
  if (samples!=1) return "multisampled";
  if (!width || !height || width>maximum_dimension || height>maximum_dimension) return "bad_size";
  const unsigned bpp=bytes_per_pixel(format);
  if (!bpp) return "unsupported_format";
  if (static_cast<std::uint64_t>(width)*height*bpp>maximum_bytes) return "too_large";
  return nullptr;
}

// cap_<NNN>_<name>.<ext>, or cap_<NNN>.<ext> without a name.
inline std::string file_name(int index,std::string_view name,std::string_view extension) {
  char number[16];
  std::snprintf(number,sizeof(number),"%03d",index<0?0:index>maximum_index?maximum_index:index);
  std::string out="cap_";out+=number;
  if (!name.empty()) {out+='_';out+=name;}
  out+='.';out+=extension;
  return out;
}
inline std::string sweep_name(int first_index) {
  auto name=file_name(first_index,{},"json");
  return "sweep_"+name.substr(4);
}

enum class Phase { Idle, Settle, Gpu, Heights, Write };
enum class Outcome { None, Done, Aborted };
// One request runs one capture (live) or the 13-step sweep. Callers serialize
// access; every transition is driven by an explicit event or the model clock.
class Sequencer {
public:
  // Accepted submissions of the finished image before its textures are copied.
  static constexpr unsigned settle_submissions = 30;
  static constexpr double settle_timeout_s = 15, gpu_timeout_s = 10, heights_timeout_s = 2, notice_s = 6;
  bool start(bool sweep_mode,double now) {
    if (phase_!=Phase::Idle || !std::isfinite(now)) return false;
    sweep_=sweep_mode;step_=0;abort_=false;outcome_=Outcome::None;++session_;
    enter(Phase::Settle,now);begin_step();
    return true;
  }
  // Clears a running session; step serials stay unique for the process.
  void reset() { phase_=Phase::Idle;outcome_=Outcome::None;sweep_=false;step_=0;abort_=false;settled_=0;status_="ok"; }
  Phase phase() const { return phase_; }
  bool active() const { return phase_!=Phase::Idle; }
  bool sweeping() const { return active() && sweep_; }
  // No new radar image may replace the one being copied.
  bool hold() const { return phase_==Phase::Gpu; }
  int step() const { return step_+1; }
  int total() const { return sweep_?static_cast<int>(sweep.size()):1; }
  std::uint64_t serial() const { return serial_; }
  std::uint64_t session() const { return session_; }
  const Setting &setting() const { return sweep_?sweep[static_cast<std::size_t>(step_)]:live; }
  const char *status() const { return status_; }
  Outcome outcome() const { return outcome_; }
  // One accepted parameter submission. `image_step` is the step serial the
  // rendered image was built for (0: normal cockpit image). True exactly once
  // per step: copy the textures now.
  bool submitted(std::uint64_t image_step,bool complete) {
    if (phase_!=Phase::Settle) return false;
    if (image_step!=(sweep_?serial_:0) || !complete) {settled_=0;return false;}
    if (++settled_<settle_submissions) return false;
    phase_=Phase::Gpu;
    return true;
  }
  void gpu_done(double now) { if (phase_==Phase::Gpu) enter(Phase::Heights,now); }
  void heights_done(double now) { if (phase_==Phase::Heights) enter(Phase::Write,now); }
  // The step's files are on disk. True when the whole session has ended.
  bool written(double now) {
    if (phase_!=Phase::Write) return false;
    if (sweep_ && !abort_ && step_+1<static_cast<int>(sweep.size())) {
      ++step_;enter(Phase::Settle,now);begin_step();
      return false;
    }
    outcome_=abort_?Outcome::Aborted:Outcome::Done;finished_=now;phase_=Phase::Idle;
    return true;
  }
  // Model-clock limits; call once per simulation update.
  void expire(double now) {
    if (phase_==Phase::Idle) return;
    if (!std::isfinite(now) || now<entered_) {reset();return;}
    const double waited=now-entered_;
    if (phase_==Phase::Settle && waited>settle_timeout_s) {
      // No settled radar image: report it, and stop a sweep instead of
      // spending the same wait on every remaining step.
      status_="settle_timeout";abort_=sweep_;enter(Phase::Write,now);
    } else if (phase_==Phase::Gpu && waited>gpu_timeout_s) {
      status_="gpu_timeout";enter(Phase::Heights,now);
    } else if (phase_==Phase::Heights && waited>heights_timeout_s) enter(Phase::Write,now);
  }
  void abort(const char *reason) {
    if (phase_==Phase::Idle) return;
    status_=reason;abort_=true;
  }
  // MFD notice: progress while running, the outcome for a few seconds after.
  std::string text(double now) const {
    char line[48]{};
    if (active()) std::snprintf(line,sizeof(line),"CAPTURE %d/%d",step(),total());
    else if (outcome_!=Outcome::None && std::isfinite(now) && now>=finished_ && now-finished_<=notice_s) {
      if (outcome_==Outcome::Done) std::snprintf(line,sizeof(line),"CAPTURE DONE");
      else std::snprintf(line,sizeof(line),"CAPTURE ABORTED %d/%d",step(),total());
    }
    return line;
  }
private:
  void enter(Phase next,double now) { phase_=next;entered_=now; }
  void begin_step() { serial_=++counter_;settled_=0;status_="ok"; }
  Phase phase_=Phase::Idle;
  Outcome outcome_=Outcome::None;
  bool sweep_{},abort_{};
  int step_{};
  unsigned settled_{};
  std::uint64_t serial_{},counter_{},session_{};
  double entered_{},finished_{};
  const char *status_="ok";
};

// Minimal JSON text writer; non-finite numbers become null.
class Json {
public:
  Json &object(std::string_view key={}) { open(key,'{');return *this; }
  Json &array(std::string_view key={}) { open(key,'[');return *this; }
  Json &close() {
    text_+=closers_.back();closers_.pop_back();first_.pop_back();
    return *this;
  }
  Json &number(std::string_view key,double value) { prefix(key);number_text(value,"%.12g");return *this; }
  Json &single(std::string_view key,double value) { prefix(key);number_text(value,"%.9g");return *this; }
  Json &integer(std::string_view key,long long value) { prefix(key);text_+=std::to_string(value);return *this; }
  Json &boolean(std::string_view key,bool value) { prefix(key);text_+=value?"true":"false";return *this; }
  Json &string(std::string_view key,std::string_view value) { prefix(key);quote(value);return *this; }
  Json &null(std::string_view key) { prefix(key);text_+="null";return *this; }
  const std::string &text() const { return text_; }
private:
  void open(std::string_view key,char bracket) {
    prefix(key);text_+=bracket;closers_.push_back(bracket=='{'?'}':']');first_.push_back(true);
  }
  void prefix(std::string_view key) {
    if (!first_.empty()) {
      if (!first_.back()) text_+=',';
      first_.back()=false;
      text_+='\n';text_.append(first_.size(),' ');
    }
    if (!key.empty()) {quote(key);text_+=": ";}
  }
  void number_text(double value,const char *format) {
    if (!std::isfinite(value)) {text_+="null";return;}
    char buffer[40];
    std::snprintf(buffer,sizeof(buffer),format,value);
    text_+=buffer;
  }
  void quote(std::string_view value) {
    text_+='"';
    for (const char c : value) {
      const auto byte=static_cast<unsigned char>(c);
      if (c=='"' || c=='\\') {text_+='\\';text_+=c;}
      else if (byte<0x20) {
        char escape[8];
        std::snprintf(escape,sizeof(escape),"\\u%04x",static_cast<unsigned>(byte));
        text_+=escape;
      }
      else text_+=c;
    }
    text_+='"';
  }
  std::string text_;
  std::string closers_;
  std::vector<bool> first_;
};

struct TextureInfo {
  std::string name,target,status="not_captured",file;
  unsigned width{},height{},format{},bytes_per_pixel{},array_size{},mip_levels{},layer{};
  std::uint64_t bytes{};
};
struct WorldPoint { bool valid{};double north{},altitude{},east{}; };
struct TerrainPoint {
  std::string name;
  double u{},v{},north{},east{},height{},latitude{},longitude{};
  bool height_valid{},position_valid{};
};
// Everything written to cap_<NNN>.json. Game axes: x north, y up, z east.
struct Record {
  int index{};
  std::string status="ok";
  double model_time{};
  bool sweep{};
  int step{1},total{1};
  Setting setting=live;
  bool frame_valid{};
  double frame_time{};
  std::array<float,12> camera{};       // forward, up, right, position (N,U,E each).
  std::array<double,3> point{};
  GroundVideoView::Projection projection{};
  std::array<GroundVideoView::Param,18> params{};
  std::string preset_sent,preset_in_force;
  View view{};
  int image_direction{1};
  GroundVideoView::Aircraft aircraft{};
  WorldPoint cursor,designation;        // Cockpit cursor at the key press; A/G designation.
  TerrainPoint ownship;
  std::vector<TerrainPoint> terrain;
  std::vector<TextureInfo> textures;
  std::string resources_file;
};
inline void terrain_json(Json &j,const TerrainPoint &p,bool grid_point) {
  if (grid_point) j.string("name",p.name).number("u",p.u).number("v",p.v).number("north",p.north).number("east",p.east);
  j.boolean("height_valid",p.height_valid);
  if (p.height_valid) j.number("height",p.height); else j.null("height");
  if (p.position_valid) j.number("latitude",p.latitude).number("longitude",p.longitude);
  else j.null("latitude").null("longitude");
}
inline std::string json(const Record &r) {
  Json j;
  j.object();
  j.integer("schema",1).integer("index",r.index).string("status",r.status).number("model_time",r.model_time);
  j.string("axes","game x=north, y=up, z=east; angles in radians unless named _deg");
  const auto &s=r.setting;
  j.object("sweep").boolean("active",r.sweep).integer("step",r.step).integer("total",r.total)
    .string("id",s.id).string("label",s.label).number("span_m",s.span_m).number("park_m",s.park_m)
    .number("shift_tiles",s.shift_tiles).single("detail_override",s.detail).single("gain_override",s.gain);
  if (s.preset) j.string("preset_override",s.preset); else j.null("preset_override");
  j.close();
  const auto &v=r.view;const auto &c=r.camera;const auto &p=r.projection;
  j.object("camera").boolean("valid",r.frame_valid).number("frame_time",r.frame_time);
  j.object("position").single("x",c[9]).single("y",c[10]).single("z",c[11]).close();
  j.object("position_exact").number("x",v.north).number("y",v.altitude).number("z",v.east).close();
  const char *axes[]={"forward","up","right"};
  for (std::size_t row=0;row<3;++row)
    j.object(axes[row]).single("x",c[3*row]).single("y",c[3*row+1]).single("z",c[3*row+2]).close();
  j.object("point").number("x",r.point[0]).number("y",r.point[1]).number("z",r.point[2]).close();
  j.single("fov_x",p.fov_x).single("fov_y",p.fov_y).single("aspect",p.aspect)
    .single("near",p.near_clip).single("far",p.far_clip);
  j.number("heading",v.heading+v.scan_center).number("depression",GroundVideoView::renderer_depression(v));
  j.close();
  j.object("params");
  j.array("numbers");
  for (const auto &value : r.params) j.single({},value.number);
  j.close().array("bits");
  for (const auto &value : r.params) {
    char hex[24];
    std::snprintf(hex,sizeof(hex),"0x%016llx",static_cast<unsigned long long>(value.bits));
    j.string({},hex);
  }
  j.close();
  j.string("names","0 scan direction, 1 scan fraction, 2 resolution multiplier, 3 unused, 4 gain, 5 build DBS, "
    "6 erase, 7 preset string (pointer; see preset_*), 8 footprint intensity, 9/10 GMT limits");
  if (r.preset_sent.empty()) j.null("preset_sent"); else j.string("preset_sent",r.preset_sent);
  j.string("preset_in_force",r.preset_in_force);
  j.close();
  j.object("view").integer("mode",v.mode).integer("expansion",v.expansion).number("range_nm",v.range_nm)
    .number("width_deg",v.width_deg).number("center_m",v.center_m).number("span_m",v.span_m).number("gain",v.gain)
    .boolean("fast",v.fast).boolean("fan",v.fan).boolean("frozen",v.frozen).boolean("stabilized",v.stabilized)
    .boolean("gmt",v.gmt).number("heading",v.heading).number("scan_center",v.scan_center)
    .number("antenna_elevation",v.antenna_elevation).number("antenna_offset",v.antenna_offset)
    .number("collection",v.collection).number("erase_sequence",v.erase_sequence)
    .integer("image_direction",r.image_direction).number("stamp",v.stamp).close();
  j.object("patch").boolean("valid",v.expansion>0).number("x",v.patch_n).number("y",v.patch_u).number("z",v.patch_e)
    .boolean("stabilized",v.stabilized).close();
  j.object("cursor").boolean("valid",r.cursor.valid).number("x",r.cursor.north).number("y",r.cursor.altitude)
    .number("z",r.cursor.east).string("note","cockpit cursor world point when the key was pressed").close();
  j.object("designation").boolean("valid",r.designation.valid).number("x",r.designation.north)
    .number("y",r.designation.altitude).number("z",r.designation.east).close();
  const auto &a=r.aircraft;
  const double heading=std::atan2(a.fe,a.fn);
  j.object("ownship").boolean("valid",a.valid).number("stamp",a.stamp).number("x",a.north).number("y",a.altitude)
    .number("z",a.east).number("altitude_m",a.altitude).number("heading",heading)
    .number("heading_deg",std::fmod(heading*180/pi+360,360.));
  j.object("velocity").number("x",a.vn).number("y",a.vu).number("z",a.ve).close();
  j.object("forward").number("x",a.fn).number("y",a.fu).number("z",a.fe).close();
  j.boolean("terrain_height_valid",r.ownship.height_valid);
  if (r.ownship.height_valid) j.number("terrain_height",r.ownship.height); else j.null("terrain_height");
  if (r.ownship.position_valid) j.number("latitude",r.ownship.latitude).number("longitude",r.ownship.longitude);
  else j.null("latitude").null("longitude");
  j.close();
  j.object("footprint").string("model","square of side far-near, starting `near` ahead of the camera along its "
      "horizontal heading; u 0 left..1 right, v 0 near..1 far")
    .single("near_m",p.near_clip).single("far_m",p.far_clip).number("side_m",static_cast<double>(p.far_clip)-p.near_clip)
    .close();
  j.array("terrain");
  for (const auto &point : r.terrain) {j.object();terrain_json(j,point,true);j.close();}
  j.close();
  j.array("textures");
  for (const auto &t : r.textures) {
    j.object().string("name",t.name).string("target",t.target).string("status",t.status);
    if (t.file.empty()) j.null("file"); else j.string("file",t.file);
    j.integer("width",t.width).integer("height",t.height).integer("format",t.format)
      .string("format_name",format_name(t.format)).integer("bytes_per_pixel",t.bytes_per_pixel)
      .integer("array_size",t.array_size).integer("mip_levels",t.mip_levels).integer("layer",t.layer)
      .integer("bytes",static_cast<long long>(t.bytes)).close();
  }
  j.close();
  if (r.resources_file.empty()) j.null("resources_file"); else j.string("resources_file",r.resources_file);
  j.close();
  return j.text()+"\n";
}
// sweep_<NNN>.json: which capture index holds which sweep item.
struct SweepEntry { int step{},index{};Setting setting=live;std::string status; };
inline std::string sweep_json(const std::vector<SweepEntry> &entries,bool complete,double started,double finished) {
  Json j;
  j.object().integer("schema",1).boolean("complete",complete).number("started",started).number("finished",finished)
    .integer("planned",static_cast<long long>(sweep.size()));
  j.array("captures");
  for (const auto &entry : entries) {
    const auto &s=entry.setting;
    j.object().integer("step",entry.step).integer("index",entry.index).string("json",file_name(entry.index,{},"json"))
      .string("status",entry.status).string("id",s.id).string("label",s.label).number("span_m",s.span_m)
      .number("park_m",s.park_m).number("shift_tiles",s.shift_tiles).single("detail_override",s.detail)
      .single("gain_override",s.gain);
    if (s.preset) j.string("preset_override",s.preset); else j.null("preset_override");
    j.close();
  }
  j.close().close();
  return j.text()+"\n";
}
}
