// GPL-3.0-or-later. Current-host common clear-voice adapter. No aircraft-module
// dependency.
#include "NativeRadios.h"
#include "NativeDiagnostics.h"
#include "NativeHostFault.h"
#include "NativeRadiosHost.h"
#include "RadioPTTLease.h"
#include "RadioRequests.h"
#include <Cockpit/CockpitAPI_Declare.h>
#include <Windows.h>
#include <array>
#include <cstdio>
#include <cstring>
namespace NativeRadios {
namespace {
using namespace RadioRequests;
using NativeHostAccess::readable;
template <class T> bool load(const void *p, T &value) noexcept {
  return NativeHostAccess::read(p, value);
}
bool typed(void *p, void *expected, const char *name) noexcept {
  std::uintptr_t vt{}, col{};
  std::uint32_t sig{}, self{}, type{};
  if (!load(p, vt) || reinterpret_cast<void *>(vt) != expected ||
      !load(reinterpret_cast<void *>(vt - 8), col) ||
      !load(reinterpret_cast<void *>(col), sig) || sig != 1 ||
      !load(reinterpret_cast<void *>(col + 20), self) || col < self ||
      !load(reinterpret_cast<void *>(col + 12), type))
    return false;
  char text[128]{};
  auto address = col - self + type + 16;
  if (!readable(reinterpret_cast<void *>(address), sizeof text))
    return false;
  std::memcpy(text, reinterpret_cast<void *>(address), sizeof text - 1);
  return std::strcmp(text, name) == 0;
}
bool headers(HMODULE module, std::uint32_t stamp, std::uint32_t size) noexcept {
  return NativeHostAccess::image_profile(module, stamp, size);
}
const RaptorRadioHost::Profile* cockpit_profile(HMODULE cockpit) noexcept {
  for (std::size_t i = 0; i < NativeHostAccess::build_count; ++i) {
    const auto &build = NativeHostAccess::builds[i];
    if (headers(cockpit, build.cockpit_stamp, build.cockpit_size))
      return &RaptorRadioHost::profiles[i];
  }
  return nullptr;
}
bool select_menu_radio(unsigned device_id) {
  const auto* profile = cockpit_profile(GetModuleHandleW(L"CockpitBase.dll"));
  auto module = GetModuleHandleW(L"Inter.dll");
  if (!profile || !module || !headers(module, profile->inter_timestamp,
                                      profile->inter_image_size)) return false;
  auto slot = GetProcAddress(module, "?globalCommandDialogsPanel@@3PEAVICommandDialogsPanel@@EA");
  void *panel{}, *table{};
  using SelectMenu = void(__fastcall *)(void *, unsigned);
  SelectMenu select{};
  if (!load(slot, panel) || !panel || !load(panel, table) || !table ||
      !load(static_cast<char *>(table) + RaptorRadioHost::menu_radio_slot, select) || !select)
    return false;
  select(panel, device_id);
  return true;
}
struct Api {
  using Voip = bool(__cdecl *)(unsigned, bool);
  using Permission = void(__cdecl *)(unsigned, bool);
  using RadioId = int(__cdecl *)(unsigned);
  using CurrentRadio = int(__cdecl *)();
  using Transmitting = bool(__cdecl *)(std::size_t);
  using Context = void *(__cdecl *)();
  using Device = void *(__fastcall *)(void *, unsigned);
  using Clock = double(__cdecl *)();
  using Pointer = void *(__fastcall *)(void *);
  using Select = void(__fastcall *)(void *, void *);
  using Bool = bool(__fastcall *)(const void *);
  using Switch = void(__fastcall *)(void *, bool);
  using Tune = void(__fastcall *)(void *, double);
  using Int = int(__fastcall *)(const void *);
  using Modulation = void(__fastcall *)(void *, int);
  using Volume = void(__fastcall *)(void *, float);
  using Gain = float(__fastcall *)(const void *);
  using Void = void(__fastcall *)(void *);
  using Delete = void *(__fastcall *)(void *, unsigned);
  Voip voip{};
  Permission permission{};
  RadioId radio_id{};
  CurrentRadio current_radio{};
  Transmitting transmitting{};
  HMODULE host{}, radio_host{}, world_host{};
  Context context{};
  Device device{};
  Clock clock{};
  Pointer communicator{}, transmitter{};
  Select select{};
  Bool on{}, tx{}, electrical_state{};
  Switch electrical{}, menu{};
  bool (*menu_radio)(unsigned) = select_menu_radio;
  Tune tune{};
  Int tuned{}, commanded{};
  Volume volume{};
  Gain gain{};
  Modulation modulation{};
  Void current{}, clear{}, check_radio{};
  void *radio_table{}, *electrical_table{};
  void *intercom_table{};
  void *message_table{};
  void **message_slot{};
  Delete message_delete{};
  bool ready{}, voip_ready{};
  int reason = 1;
  void bind_exports(HMODULE m, HMODULE w) {
#define BIND(f, t, s) f = reinterpret_cast<t>(GetProcAddress(m, s))
    BIND(context, Context,
         "?binding_context@cockpit@@YAPEAVccCockpitContext@1@XZ");
    BIND(device, Device,
         "?get_wide_device@ccCockpitContext@cockpit@@QEAAPEAVavDevice@2@I@Z");
    clock = reinterpret_cast<Clock>(
        GetProcAddress(w, "?GetModelTime@wTime@@SANXZ"));
    BIND(communicator, Pointer,
         "?getCommunicator@avBaseRadio@cockpit@@QEAAAEAVavCommunicator@2@XZ");
    BIND(transmitter, Pointer,
         "?getTransmitter@avCommunicator@cockpit@@QEBAPEAVwRadioTransmitter@@"
         "XZ");
    BIND(commanded, Int,
         "?get_set_frequency@DynamicBaseRadio@cockpit@@UEBAHXZ");
    BIND(select, Select,
         "?setCommunicator@avIntercomV2@cockpit@@IEAAXPEAVavCommunicator@2@@Z");
    BIND(current, Void, "?setAsCurrent@avCommunicator@cockpit@@QEAAXXZ");
    BIND(menu, Switch, "?pushToTalk@avIntercomV2@cockpit@@IEAAX_N@Z");
    BIND(clear, Void, "?resetCommunicator@avIntercomV2@cockpit@@IEAAXXZ");
    BIND(on, Bool, "?isOn@avCommunicator@cockpit@@QEBA_NXZ");
    BIND(tx, Bool, "?isTransmitterOn@avCommunicator@cockpit@@QEBA_NXZ");
    BIND(electrical, Switch,
         "?setElecPower@DynamicBaseRadio@cockpit@@UEAAX_N@Z");
    BIND(electrical_state, Bool,
         "?getElecPower@DynamicBaseRadio@cockpit@@UEBA_NXZ");
    BIND(check_radio, Void, "?checkRadioDevices@avBaseRadio@cockpit@@MEAAXXZ");
    BIND(tune, Tune, "?set_frequency@DynamicBaseRadio@cockpit@@QEAAXN@Z");
    BIND(tuned, Int, "?get_tuned_frequency@avBaseRadio@cockpit@@QEBAHXZ");
    BIND(modulation, Modulation,
         "?setModulation@avCommunicator@cockpit@@QEAAXW4wModulation@@@Z");
    BIND(volume, Volume, "?set_volume@DynamicBaseRadio@cockpit@@UEAAXM@Z");
    BIND(gain, Gain, "?get_volume@DynamicBaseRadio@cockpit@@UEBAMXZ");
    BIND(voip, Voip, "ed_cockpit_voip_start_stop_transmission");
    BIND(permission, Permission, "ed_cockpit_voip_enable_for_transmission");
    BIND(radio_id, RadioId,
         "?getRadioIdBy_avDevice_id@HumanRadiosKeeper@cockpit@@CAHI@Z");
    BIND(current_radio, CurrentRadio,
         "?getCurrentTransmittingRadio@HumanRadiosKeeper@cockpit@@SAHXZ");
    BIND(transmitting, Transmitting,
         "?getIsTransmitting@HumanRadiosKeeper@cockpit@@SA_N_K@Z");

#undef BIND
    radio_table = GetProcAddress(
        m, "??_7avDefaultLuaRadio@cockpit@@6BccContextRelatedObject@1@@");
    intercom_table = GetProcAddress(
        m, "??_7avIntercomV2@cockpit@@6BccContextRelatedObject@1@@");
    electrical_table = GetProcAddress(
        m, "??_7avDefaultLuaRadio@cockpit@@6BavBasicElectric@1@@");
    ready = context && device && clock && communicator && transmitter &&
            commanded && select && current && menu && clear && on && tx &&
            electrical && electrical_state && check_radio && electrical_table &&
            tune && tuned && volume && gain && modulation && radio_table &&
            intercom_table;
  }
  bool resolve() {
    if (ready)
      return true;
    // Unqualified host (2) or missing export (3) cannot change in this session.
    if (reason > 1)
      return false;
    auto m = GetModuleHandleW(L"CockpitBase.dll"),
         w = GetModuleHandleW(L"World.dll");
    if (!m || !w)
      return false;
    const auto* profile = cockpit_profile(m);
    if (!profile) {
      reason = 2;
      return false;
    }
    bind_exports(m, w);
    host = m;
    world_host = w;
    radio_host = GetModuleHandleW(L"wRadio.dll");
    if (radio_host && headers(radio_host, profile->radio_timestamp,
                              RaptorRadioHost::radio_image_size)) {
      message_table = GetProcAddress(radio_host, "??_7wMessage@@6B@");
      message_slot = reinterpret_cast<void **>(
          GetProcAddress(m, "?VOIP_message@HumanRadiosKeeper@cockpit@@0V?$Ptr@"
                            "VwMessage@@UDefaultDeleter@ed@@@ed@@A"));
      if (!load(message_table, message_delete) ||
          reinterpret_cast<const char *>(message_delete) !=
              reinterpret_cast<const char *>(radio_host) +
                  profile->message_deleter_rva)
        message_delete = nullptr;
    }
    voip_ready = voip && permission && radio_id && current_radio &&
                 transmitting && message_slot && message_delete;
    reason = ready ? 0 : 3;
    return ready;
  }
} api;

enum Common {
  ReqSequence,
  ReqGeneration,
  ReqTime,
  ReqSelected,
  ReqMenu,
  ReqPtt,
  ReqPttSequence,
  ReqValid,
  MainPower,
  IntercomGeneration,
  ResultSequence,
  ResultGeneration,
  ResultTime,
  Ready,
  Reason,
  PttAvailable,
  LinkKnown,
  LinkId,
  TxIntent,
  CommonCount
};
constexpr std::array<const char *, CommonCount> common_names{
    {"F22_COM_REQUEST_SEQUENCE", "F22_COM_REQUEST_GENERATION",
     "F22_COM_REQUEST_TIME", "F22_COM_REQUEST_SELECTED",
     "F22_COM_MENU_SEQUENCE", "F22_COM_REQUEST_PTT", "F22_COM_PTT_SEQUENCE",
     "F22_COM_REQUEST_VALID", "MAIN_POWER", "F22_COM_INTERCOM_GENERATION",
     "F22_COM_RESULT_SEQUENCE", "F22_COM_RESULT_GENERATION",
     "F22_COM_RESULT_TIME", "F22_COM_NATIVE_READY", "F22_COM_NATIVE_REASON",
     "F22_COM_DIRECT_PTT_AVAILABLE", "F22_COM_INTERCOM_LINK_KNOWN",
     "F22_COM_INTERCOM_LINK_ID", "F22_COM_TX_INTENT"}};
enum Channel {
  Hz,
  On,
  Volume,
  Generation,
  Tuned,
  ActualOn,
  TxOn,
  Readback,
  Registry,
  NativeTransmitting,
  ActualVolume,
  Nominal,
  ChannelCount
};
constexpr std::array<const char *, ChannelCount> channel_names{
    {"REQUEST_HZ", "REQUEST_ON", "REQUEST_VOLUME", "GENERATION", "TUNED_HZ",
     "ACTUAL_ON", "TRANSMITTER_ON", "READBACK_VALID", "VOIP_ID",
     "NATIVE_TRANSMITTING_FLAG", "ACTUAL_VOLUME", "NOMINAL_HZ"}};
struct Parameters {
  std::array<void *, CommonCount> common{};
  std::array<std::array<void *, ChannelCount>, count> radio{};
  std::uint64_t epoch{};
  bool ready{};
  bool bind(EDPARAM &p) {
    ready = false;
    if (epoch != p.epoch()) {
      common = {};
      radio = {};
    }
    epoch = p.epoch();
    if (!p.numericReady() || !p.publicationReady())
      return false;
    bool complete = true;
    for (unsigned i = 0; i < CommonCount; ++i) {
      if (!common[i]) common[i] = p.getParamHandle(common_names[i]);
      complete = common[i] && complete;
    }
    char name[64]{};
    for (unsigned i = 0; i < count; ++i)
      for (unsigned j = 0; j < ChannelCount; ++j) {
        if (radio[i][j]) continue;
        const auto n = std::snprintf(name, sizeof name, "F22_COM%u_%s", i + 1,
                                     channel_names[j]);
        if (n < 0 || static_cast<std::size_t>(n) >= sizeof name)
          return false;
        radio[i][j] = p.getParamHandle(name);
        complete = radio[i][j] && complete;
      }
    ready = complete && epoch == p.epoch();
    return ready;
  }
} parameters;
RadioPTT::Lease lease;
double last_menu = -1, last_generation = 0, last_time = -1, result_sequence = 0;
double retired_generation = 0;
int last_selected = -1;
std::array<double, count> last_requested_hz{};
bool failed = false;
bool cleanup_pending = false;
ULONGLONG next_parameter_bind = 0;
RadioPTT::Identity last_identity{};

bool get(EDPARAM &p, Common field, double &value) noexcept {
  return p.getParamNumber(parameters.common[field], value);
}
bool put(EDPARAM &p, Common field, double value) noexcept {
  return p.setParamNumber(parameters.common[field], value);
}
bool read_request(EDPARAM &p, Request &r) {
  double end{}, generation_end{};
  if (!get(p, ReqSequence, r.sequence) ||
      !get(p, ReqGeneration, r.generation) || !get(p, ReqTime, r.time) ||
      !get(p, ReqSelected, r.selected) || !get(p, ReqMenu, r.menu) ||
      !get(p, ReqPtt, r.ptt) || !get(p, ReqPttSequence, r.ptt_sequence) ||
      !get(p, ReqValid, r.enabled) || !get(p, MainPower, r.powered) ||
      !get(p, IntercomGeneration, r.intercom_generation))
    return false;
  for (unsigned i = 0; i < count; ++i) {
    auto &ch = r.radio[i];
    const auto &h = parameters.radio[i];
    if (!p.getParamNumber(h[Hz], ch.hz) || !p.getParamNumber(h[On], ch.on) ||
        !p.getParamNumber(h[Volume], ch.volume) ||
        !p.getParamNumber(h[Generation], ch.generation))
      return false;
  }
  for (unsigned i = 0; i < count; ++i) {
    double generation{};
    if (!p.getParamNumber(parameters.radio[i][Generation], generation) ||
        generation != r.radio[i].generation)
      return false;
  }
  double intercom_generation{};
  return get(p, IntercomGeneration, intercom_generation) &&
         intercom_generation == r.intercom_generation &&
         get(p, ReqSequence, end) && end == r.sequence &&
         get(p, ReqGeneration, generation_end) &&
         generation_end == r.generation;
}
bool host_current() noexcept {
  return api.ready && GetModuleHandleW(L"World.dll") == api.world_host &&
         GetModuleHandleW(L"CockpitBase.dll") == api.host &&
         (!api.voip_ready || GetModuleHandleW(L"wRadio.dll") == api.radio_host);
}
bool native_owned(RadioPTT::Identity &d) {
  if (!host_current())
    return false;
  d.context = api.context();
  if (!d.context)
    return false;
  for (unsigned i = 0; i < count; ++i) {
    d.radio[i] = api.device(d.context, first_device + i);
    if (!typed(d.radio[i], api.radio_table, ".?AVavDefaultLuaRadio@cockpit@@"))
      return false;
    void *electrical{};
    if (!load(static_cast<char *>(d.radio[i]) +
                  RaptorRadioHost::electrical_offset,
              electrical) ||
        electrical != api.electrical_table)
      return false;
    d.communicator[i] = api.communicator(d.radio[i]);
    if (!d.communicator[i] || !api.transmitter(d.communicator[i]))
      return false;
    d.registry[i] = api.voip_ready ? api.radio_id(first_device + i) : -1;
  }
  d.intercom = api.device(d.context, intercom_device);
  return typed(d.intercom, api.intercom_table, ".?AVavIntercomV2@cockpit@@");
}
bool owned(EDPARAM &p, RadioPTT::Identity &d) {
  if (!native_owned(d) || !get(p, ReqGeneration, d.controller_generation) ||
      !get(p, IntercomGeneration, d.intercom_generation) ||
      !integer(d.controller_generation, 1, 4294967295.) ||
      !integer(d.intercom_generation, 1, 4294967295.))
    return false;
  for (unsigned i = 0; i < count; ++i) {
    if (!p.getParamNumber(parameters.radio[i][Generation], d.generation[i]) ||
        !integer(d.generation[i], 1, 4294967295.))
      return false;
  }
  return true;
}
bool current_message(void *&message) noexcept {
  message = nullptr;
  return api.voip_ready && load(api.message_slot, message);
}
bool retain_message(void *message) noexcept {
  void *table{};
  LONG refs{};
  if (!message || !load(message, table) || table != api.message_table ||
      !load(static_cast<char *>(message) +
                RaptorRadioHost::message_refcount_offset,
            refs) ||
      refs < 1 || refs >= 0x10000000)
    return false;
  InterlockedIncrement(reinterpret_cast<volatile LONG *>(
      static_cast<char *>(message) + RaptorRadioHost::message_refcount_offset));
  return true;
}
void drop_message(void *message) {
  if (!message)
    return;
  const auto remaining = InterlockedDecrement(reinterpret_cast<volatile LONG *>(
      static_cast<char *>(message) + RaptorRadioHost::message_refcount_offset));
  if (remaining == 0)
    api.message_delete(message, 1);
}
void release_ptt() {
  if (!lease.active()) {
    cleanup_pending = false;
    return;
  }
  // Generations govern new authority, not cleanup of an exactly retained native
  // message. Do not read EDPARAM here: its epoch may already have retired.
  cleanup_pending = true;
  if (!host_current())
    return;
  RadioPTT::Identity current{};
  void *message{};
  if (!current_message(message))
    return;
  const bool mapped = native_owned(current) && current.unique();
  // An unacknowledged faulting attempt with a nonempty global slot remains
  // quarantined. Never infer later that an unretained message belongs to us.
  if (message && !lease.message)
    return;
  if (message && message == lease.message) {
    if (!mapped)
      return;
    (void)api.voip(first_device + static_cast<unsigned>(lease.selected), false);
    if (!current_message(message) || message == lease.message)
      return;
  }
  if (mapped && current.same_native(lease.identity))
    api.permission(first_device + static_cast<unsigned>(lease.selected), false);
  auto retained = lease.message;
  lease.release();
  drop_message(retained);
  cleanup_pending = false;
}
void set_power(void *radio, bool powered) {
  // Both qualified electrical methods receive the avBasicElectric subobject.
  auto base = static_cast<char *>(radio) + RaptorRadioHost::electrical_offset;
  if (api.electrical_state(base) != powered)
    api.electrical(base, powered);
  else
    api.check_radio(radio); // Reconcile damage/native-dialog changes without
                            // bypassing the power gate.
}
void power_off() {
  release_ptt();
  lease.inhibit = true;
  last_selected = -1;
  if (!host_current())
    return;
  const auto context = api.context();
  if (!context)
    return;
  auto intercom = api.device(context, intercom_device);
  if (typed(intercom, api.intercom_table, ".?AVavIntercomV2@cockpit@@"))
    api.clear(intercom);
  for (unsigned i = 0; i < count; ++i) {
    auto radio = api.device(context, first_device + i);
    if (!typed(radio, api.radio_table, ".?AVavDefaultLuaRadio@cockpit@@"))
      continue;
    auto comm = api.communicator(radio);
    void *electrical{};
    if (comm && api.transmitter(comm) &&
        load(static_cast<char *>(radio) + RaptorRadioHost::electrical_offset,
             electrical) &&
        electrical == api.electrical_table)
      set_power(radio, false);
  }
}
void adopt_attempt() {
  if (!lease.attempting || lease.message)
    return;
  RadioPTT::Identity current{};
  void *message{};
  if (native_owned(current) && current.unique() &&
      lease.identity.same_native(current) &&
      api.current_radio() ==
          current.registry[static_cast<unsigned>(lease.selected)] &&
      current_message(message) && retain_message(message))
    lease.message = message;
  lease.attempting = false;
}
void start_ptt(const RadioPTT::Identity &d, int selected) {
  void *prior{};
  if (!current_message(prior) || prior) {
    lease.inhibit = true;
    return;
  }
  // The attempt precedes either side effect, allowing exception reconciliation.
  lease.attempt(d, selected);
  api.permission(first_device + static_cast<unsigned>(selected), true);
  (void)api.voip(first_device + static_cast<unsigned>(selected), true);
  adopt_attempt();
  if (!lease.message) {
    release_ptt();
    lease.inhibit = true;
  }
}
void apply(const Request &r, const RadioPTT::Identity &d) {
  for (unsigned i = 0; i < count; ++i) {
    api.modulation(d.communicator[i], 0);
    set_power(d.radio[i], r.radio[i].on == 1);
    api.volume(d.radio[i], static_cast<float>(r.radio[i].volume));
    // DCS easy communications may retune the selected native radio for ATC.
    // A steady cockpit request must not undo that host action every frame.
    if (last_requested_hz[i] != r.radio[i].hz) {
      if (api.commanded(d.radio[i]) != r.radio[i].hz)
        api.tune(d.radio[i], r.radio[i].hz);
      last_requested_hz[i] = r.radio[i].hz;
    } else {
      // Easy communications copies the recipient's simulated oscillator
      // frequency (observed 327000281 Hz at Nellis), not its channel centre.
      // Restore that same channel without reverting to the cockpit's old one.
      const double host_hz = api.commanded(d.radio[i]);
      const double channel = std::round(host_hz / 25000.) * 25000.;
      if (host_hz != channel && RadioRequests::tuned_channel(channel, host_hz))
        api.tune(d.radio[i], channel);
    }
  }
  const auto selected = static_cast<unsigned>(r.selected) - 1;
  const bool menu_event = last_menu >= 0 && r.menu != last_menu;
  if (r.radio[selected].on == 1) {
    if (last_selected != static_cast<int>(selected) || menu_event) {
      api.select(d.intercom, d.communicator[selected]);
      api.current(d.communicator[selected]);
    }
    if (menu_event) {
      // The intercom pointer and the F1-F12 menu selection are separate host
      // state. pushToTalk opens the panel without selecting a communicator.
      // A failed menu selection is a one-shot UI miss: last_menu below
      // consumes the edge, so it is never retried every frame and never
      // invalidates the radio adapter.
      if (api.menu_radio(first_device + selected)) api.menu(d.intercom, true);
    }
    last_selected = static_cast<int>(selected);
  } else {
    api.clear(d.intercom);
    last_selected = -1;
  }
  last_menu = r.menu;
}
bool publish_channel(EDPARAM &p, const RadioPTT::Identity &d, unsigned i,
                     bool diagnostics) {
  bool ok = true;
  const auto &h = parameters.radio[i];
  const auto nominal = api.commanded(d.radio[i]);
  const auto hz = api.tuned(d.radio[i]);
  ok &= p.setParamNumber(h[Tuned], hz);
  ok &= p.setParamNumber(h[Nominal], nominal);
  ok &= p.setParamNumber(h[ActualOn], api.on(d.communicator[i]) ? 1 : 0);
  const auto gain = api.gain(d.radio[i]);
  const bool gain_valid = std::isfinite(gain) && gain >= 0 && gain <= 1;
  ok &= p.setParamNumber(h[ActualVolume], gain_valid ? gain : 0);
  const bool achieved = RadioRequests::tuned_channel(nominal, hz);
  ok &= p.setParamNumber(h[Readback], achieved && gain_valid ? 1 : 0);
  // 11-L12: transmitter state, VoIP id and native transmit flag have no
  // cockpit or test reader; publish them only with diagnostics on.
  if (diagnostics) {
    ok &= p.setParamNumber(h[TxOn], api.tx(d.communicator[i]) ? 1 : 0);
    ok &= p.setParamNumber(h[Registry], d.registry[i]);
    ok &= p.setParamNumber(h[NativeTransmitting],
                          api.voip_ready && d.unique() &&
                                  api.transmitting(d.registry[i])
                              ? 1
                              : 0);
  }
  return ok;
}
void publish(EDPARAM &p, const RadioPTT::Identity &d, const Request &r,
             double now, bool ptt, int reason) {
  bool ok = put(p, ResultSequence, result_sequence + 1);
  ok &= put(p, Ready, 0);
  ok &= put(p, ResultGeneration, r.generation);
  ok &= put(p, ResultTime, now);
  ok &= put(p, Reason, reason);
  ok &= put(p, PttAvailable, ptt ? 1 : 0);
  const bool diagnostics = NativeDiagnostics::enabled(p);
  if (diagnostics) // 11-L12: no cockpit or test reader.
    ok &= put(p, TxIntent, lease.active() ? 1 : 0);
  void *linked{};
  const bool link_read = load(static_cast<char *>(d.intercom) +
                                  RaptorRadioHost::intercom_link_offset,
                              linked);
  int link = 0;
  for (unsigned i = 0; i < count; ++i)
    if (linked == d.communicator[i])
      link = static_cast<int>(i) + 1;
  ok &= put(p, LinkKnown, link_read && (link > 0 || linked == nullptr) ? 1 : 0);
  ok &= put(p, LinkId, link);
  for (unsigned i = 0; i < count; ++i)
    ok &= publish_channel(p, d, i, diagnostics);
  result_sequence += 2;
  if (result_sequence > 4294967294.) {
    failed = true;
    return;
  }
  ok &= put(p, ResultSequence, result_sequence);
  if (ok)
    (void)put(p, Ready, 1);
}
void invalidate(EDPARAM &p, int reason) noexcept {
  if (parameters.epoch != p.epoch())
    return;
  (void)put(p, Ready, 0);
  (void)put(p, PttAvailable, 0);
  (void)put(p, TxIntent, 0);
  (void)put(p, Reason, reason);
}
bool ready_to_update(EDPARAM &p) {
  if (parameters.epoch != p.epoch()) {
    power_off();
    parameters.ready = false;
    next_parameter_bind = 0;
    last_identity = {};
    last_requested_hz = {};
    last_generation = retired_generation = 0;
    last_menu = last_time = -1;
  }
  if (failed) {
    power_off();
    invalidate(p, cleanup_pending ? 9 : 7);
    return false;
  }
  if (!parameters.ready) {
    if (lease.active()) power_off();
    lease.inhibit = true;
    const auto tick = GetTickCount64();
    if (tick >= next_parameter_bind) {
      next_parameter_bind = tick + 250;
      parameters.bind(p);
    }
    if (!parameters.ready) {
      invalidate(p, 10);
      return false;
    }
  }
  if (!api.resolve()) {
    invalidate(p, api.reason);
    return false;
  }
  if (!host_current()) {
    power_off();
    invalidate(p, 2);
    return false;
  }
  if (cleanup_pending) {
    power_off();
    if (cleanup_pending) {
      invalidate(p, 9);
      return false;
    }
  }
  return true;
}
bool admit(EDPARAM &p, Request &r, RadioPTT::Identity &d, double now) {
  const bool device_ok = owned(p, d);
  const bool request_ok = read_request(p, r) && valid(r, now);
  const bool time_ok =
      std::isfinite(now) && now >= 0 && (last_time < 0 || now >= last_time);
  if (!time_ok)
    retired_generation = last_generation;
  if (std::isfinite(now))
    last_time = now;
  if (!device_ok || !request_ok || !time_ok || r.generation < last_generation ||
      r.generation <= retired_generation) {
    power_off();
    invalidate(p, !device_ok ? 4 : 5);
    return false;
  }
  bool coherent = d.controller_generation == r.generation &&
                  d.intercom_generation == r.intercom_generation;
  for (unsigned i = 0; i < count; ++i)
    coherent = coherent && d.generation[i] == r.radio[i].generation;
  if (!coherent) {
    power_off();
    invalidate(p, 5);
    return false;
  }
  return true;
}
bool accept_identity(EDPARAM &p, const Request &r,
                     const RadioPTT::Identity &d) {
  if (!last_identity.same(d)) {
    release_ptt();
    lease.inhibit = true;
    last_menu = -1;
    last_selected = -1;
    last_identity = d;
    last_requested_hz = {};
    if (cleanup_pending) {
      power_off();
      invalidate(p, 9);
      return false;
    }
  }
  last_generation = r.generation;
  return true;
}
bool channel_ready(void *radio, double requested) {
  const auto nominal = api.commanded(radio);
  return nominal == requested &&
         RadioRequests::tuned_channel(nominal, api.tuned(radio));
}
bool transmit_route(const Request &r, const RadioPTT::Identity &d,
                    unsigned index) {
  return r.powered == 1 && api.voip_ready && d.unique() &&
         r.radio[index].on == 1;
}
bool exclusive_message() {
  void *message{};
  return current_message(message) && (!message || message == lease.message);
}
void operate(EDPARAM &p, const Request &r, const RadioPTT::Identity &d,
             double now) {
  const auto selected = static_cast<int>(r.selected) - 1;
  const auto index = static_cast<unsigned>(selected);
  const bool route = transmit_route(r, d, index);
  const bool unchanged = channel_ready(d.radio[index], r.radio[index].hz) &&
                         api.on(d.communicator[index]);
  const bool exclusive = exclusive_message();
  if (lease.release_needed(route && unchanged && exclusive, r.ptt == 1,
                           selected, d)) {
    release_ptt();
    lease.inhibit = true;
    if (cleanup_pending) {
      power_off();
      invalidate(p, 9);
      return;
    }
  }
  if (r.powered != 1) {
    power_off();
    last_menu = r.menu;
  } else {
    apply(r, d);
  }
  const bool available = route && exclusive && api.on(d.communicator[index]) &&
                         channel_ready(d.radio[index], r.radio[index].hz);
  if (lease.start_needed(available, r.ptt == 1, r.ptt_sequence))
    start_ptt(d, selected);
  if (cleanup_pending) {
    power_off();
    invalidate(p, 9);
    return;
  }
  publish(p, d, r, now, available, 0);
}
// RadioRequests' AM channel table is constant: publish it once per parameter
// context for CNI_Preload.lua. SCHEMA is written last and only after all values.
const EDPARAM *limits_owner{};
std::uint64_t limits_epoch{};
void publish_limits(EDPARAM &p) noexcept {
  if (limits_owner == &p && limits_epoch == p.epoch())
    return;
  if (!p.numericReady() || !p.publicationReady())
    return;
  bool ok = true;
  const auto set = [&p, &ok](const char *name, double value) {
    ok = p.setParamNumber(p.getParamHandle(name), value) && ok;
  };
  char name[48]{};
  set("F22_COM_LIMIT_SCHEMA", 0);
  set("F22_COM_LIMIT_BAND_COUNT", static_cast<double>(RadioRequests::am_bands.size()));
  for (std::size_t i = 0; i < RadioRequests::am_bands.size(); ++i) {
    std::snprintf(name, sizeof name, "F22_COM_LIMIT_BAND_%u_MIN_HZ", static_cast<unsigned>(i + 1));
    set(name, RadioRequests::am_bands[i].minimum_hz);
    std::snprintf(name, sizeof name, "F22_COM_LIMIT_BAND_%u_MAX_HZ", static_cast<unsigned>(i + 1));
    set(name, RadioRequests::am_bands[i].maximum_hz);
  }
  set("F22_COM_LIMIT_SPACING_HZ", RadioRequests::channel_spacing_hz);
  set("F22_COM_LIMIT_ACCURACY_HZ", RadioRequests::receiver_accuracy_hz);
  if (!ok)
    return; // Retry next update; the Lua fallback stays in use meanwhile.
  set("F22_COM_LIMIT_SCHEMA", 1);
  if (ok) {
    limits_owner = &p;
    limits_epoch = p.epoch();
  }
}
void solve(EDPARAM &p) {
  if (!ready_to_update(p))
    return;
  Request r{};
  RadioPTT::Identity d{};
  const double now = api.clock();
  if (!admit(p, r, d, now) || !accept_identity(p, r, d))
    return;
  operate(p, r, d, now);
}
} // namespace
bool initialize(EDPARAM &p) noexcept {
  __try {
    const bool ready = parameters.bind(p);
    if (!ready) {
      next_parameter_bind = GetTickCount64() + 250;
      lease.inhibit = true;
      invalidate(p, 10);
    }
    return ready;
  } __except (NativeHostFault::filter(GetExceptionCode())) {
    parameters.ready = false;
    return false;
  }
}
void update(EDPARAM &p) noexcept {
  int reason = 7;
  publish_limits(p);
  __try {
    solve(p);
  } __except (NativeHostFault::filter(GetExceptionCode())) {
    failed = true;
    __try {
      adopt_attempt();
      power_off();
    } __except (NativeHostFault::filter(GetExceptionCode())) {
      reason = 8;
    }
    invalidate(p, reason);
  }
}
void reset(EDPARAM &p) noexcept {
  __try {
    invalidate(p, 1);
    power_off();
  } __except (NativeHostFault::filter(GetExceptionCode())) {
    cleanup_pending = lease.active();
    invalidate(p, 8);
  }
  // Quarantine retains its qualified API and native reference until the exact
  // global message can be closed, or is observed replaced/cleared by the host.
  if (!lease.active()) {
    lease = RadioPTT::Lease{};
    api = Api{};
    cleanup_pending = false;
  }
  parameters = Parameters{};
  limits_owner = nullptr;
  limits_epoch = 0;
  last_identity = {};
  last_requested_hz = {};
  last_menu = -1;
  last_selected = -1;
  last_time = -1;
  last_generation = 0;
  retired_generation = 0;
  result_sequence = 0;
  next_parameter_bind = 0;
  failed = false;
}
} // namespace NativeRadios
