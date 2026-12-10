// GPL-3.0-or-later. Actual adapter under an adversarial native/parameter host.
#include "../../EFM/source/NativeRadios.cpp"
#include <iostream>
#include <map>
#include <stdexcept>
#include <string>
#define CHECK(x)                                                               \
  do {                                                                         \
    if (!(x))                                                                  \
      throw std::runtime_error(#x);                                            \
  } while (0)
using namespace NativeRadios;
namespace {
std::map<std::string, double> values;
std::array<char, 8192> image{};
std::array<void *, 3> objects{};
std::array<int, 3> ids{{7, 12, 19}},
    commanded{{305000000, 127500000, 251000000}}, actual = commanded;
std::array<bool, 3> on_state{}, permissions{}, electrical_on{}, damaged{};
std::array<float, 3> volumes{};
std::array<int, 3> tunes{};
void *intercom{};
int context_token{}, native_current = -1, starts{}, stops{}, menus{},
                     selections{}, deleted{}, reads{};
double now = 100;
void *native_message{};
std::array<char, 512> message_a{}, message_b{};
void *bad_read{};
bool tear{}, fail_start{};
bool missing_volume{};
void *handle(const char *name) {
  if (missing_volume && std::strcmp(name,"F22_COM2_REQUEST_VOLUME")==0) return nullptr;
  return &values[name];
}
void write(void *p, double v) { *static_cast<double *>(p) = v; }
bool read(const void *p, double &v, bool) {
  ++reads;
  if (p == bad_read)
    return false;
  v = *static_cast<const double *>(p);
  if (tear && p == &values["F22_COM2_REQUEST_VOLUME"]) {
    ++values["F22_COM_REQUEST_SEQUENCE"];
    tear = false;
  }
  return true;
}
void *context() { return &context_token; }
void *device(void *, unsigned id) {
  if (id == 34)
    return intercom;
  return id >= 31 && id <= 33 ? objects[id - 31] : nullptr;
}
double model_clock() { return now; }
unsigned index(const void *p) {
  for (unsigned i = 0; i < 3; ++i)
    if (objects[i] == p)
      return i;
  throw std::runtime_error("foreign object");
}
void *communicator(void *p) {
  index(p);
  return p;
}
void *transmitter(void *p) {
  index(p);
  return p;
}
bool is_on(const void *p) { return on_state[index(p)]; }
bool is_tx(const void *p) { return on_state[index(p)]; }
void check_radio(void *p) {
  const auto i = index(p);
  on_state[i] = electrical_on[i] && !damaged[i];
}
bool electrical_state(const void *p) {
  return electrical_on[index(static_cast<const char *>(p) - 184)];
}
void electrical(void *p, bool v) {
  auto radio = static_cast<char *>(p) - 184;
  electrical_on[index(radio)] = v;
  check_radio(radio);
}
void tune(void *p, double v) {
  const auto i = index(p);
  ++tunes[i];
  commanded[i] = static_cast<int>(v);
}
int get_tuned(const void *p) { return actual[index(p)]; }
int get_commanded(const void *p) { return commanded[index(p)]; }
void volume(void *p, float v) { volumes[index(p)] = v; }
float gain(const void *p) { return volumes[index(p)]; }
void modulation(void *p, int v) {
  index(p);
  CHECK(v == 0);
}
void select_radio(void *p, void *q) {
  CHECK(p == intercom);
  index(q);
  ++selections;
  std::memcpy(static_cast<char *>(p) + 160, &q, sizeof q);
}
void set_current(void *p) { native_current = ids[index(p)]; }
unsigned menu_device = 0;
bool menu_radio(unsigned id) { menu_device = id; return id >= 31 && id <= 33; }
void menu(void *p, bool down) {
  CHECK(p == intercom && down);
  CHECK(menu_device == static_cast<unsigned>(values["F22_COM_REQUEST_SELECTED"]) + 30);
  ++menus;
}
void clear(void *p) {
  CHECK(p == intercom);
  void *empty = nullptr;
  std::memcpy(static_cast<char *>(p) + 160, &empty, sizeof empty);
}
int radio_id(unsigned id) {
  CHECK(id >= 31 && id <= 33);
  return ids[id - 31];
}
int current_radio() { return native_current; }
bool transmitting(std::size_t id) {
  return native_message && static_cast<std::size_t>(native_current) == id;
}
void permission(unsigned id, bool value) {
  CHECK(id >= 31 && id <= 33);
  permissions[id - 31] = value;
}
void *delete_message(void *, unsigned flags) {
  CHECK(flags == 1);
  ++deleted;
  return nullptr;
}
template <class T> void store(char *p, T v) { std::memcpy(p, &v, sizeof v); }
void prepare_message(std::array<char, 512> &m) {
  store(m.data(), api.message_table);
  store(m.data() + 8, LONG(1));
}
bool voip(unsigned id, bool down) {
  if (down) {
    ++starts;
    CHECK(!native_message);
    CHECK(permissions[id - 31]);
    native_current = ids[id - 31];
    prepare_message(message_a);
    native_message = message_a.data();
    if (fail_start)
      RaiseException(0xe0030042, 0, 0, nullptr);
  } else {
    ++stops;
    CHECK(native_message);
    InterlockedDecrement(reinterpret_cast<volatile LONG *>(
        static_cast<char *>(native_message) + 8));
    native_message = nullptr;
  }
  return true; // Native wrapper result must never stand in for delivered
               // microphone audio.
}
void bind_api() {
  api.ready = true;
  api.voip_ready = true;
  api.context = context;
  api.device = device;
  api.clock = model_clock;
  api.communicator = communicator;
  api.transmitter = transmitter;
  api.on = is_on;
  api.tx = is_tx;
  api.electrical = electrical;
  api.electrical_state = electrical_state;
  api.check_radio = check_radio;
  api.tune = tune;
  api.tuned = get_tuned;
  api.commanded = get_commanded;
  api.volume = volume;
  api.gain = gain;
  api.modulation = modulation;
  api.select = select_radio;
  api.current = set_current;
  api.menu = menu;
  api.menu_radio = menu_radio;
  api.clear = clear;
  api.radio_id = radio_id;
  api.current_radio = current_radio;
  api.transmitting = transmitting;
  api.permission = permission;
  api.voip = voip;
  api.message_slot = &native_message;
  api.message_table = image.data() + 7500;
  api.message_delete = delete_message;
}
void type(char *object, char *table, char *col, std::uint32_t type_offset,
          const char *name) {
  auto base = image.data();
  store(object, static_cast<void *>(table));
  store(table - 8, reinterpret_cast<std::uintptr_t>(col));
  store(col, std::uint32_t(1));
  store(col + 12, type_offset);
  store(col + 20, static_cast<std::uint32_t>(col - base));
  CHECK(std::strlen(name) < 128);
  std::memcpy(base + type_offset + 16, name, std::strlen(name) + 1);
}
void setup(EDPARAM &p) {
  bind_api();
  auto base = image.data();
  api.radio_table = base + 512;
  api.electrical_table = base + 7200;
  api.intercom_table = base + 1024;
  for (unsigned i = 0; i < 3; ++i) {
    objects[i] = base + 2048 + 1024 * i;
    store(static_cast<char *>(objects[i]) + 184, api.electrical_table);
    type(static_cast<char *>(objects[i]), base + 512, base + 128, 256,
         ".?AVavDefaultLuaRadio@cockpit@@");
  }
  intercom = base + 6144;
  type(static_cast<char *>(intercom), base + 1024, base + 640, 768,
       ".?AVavIntercomV2@cockpit@@");
  p.ed_param_api.pfn_ed_cockpit_get_parameter_handle = handle;
  p.ed_param_api.pfn_ed_cockpit_update_parameter_with_number = write;
  p.ed_param_api.pfn_ed_cockpit_parameter_value_to_number = read;
  CHECK(initialize(p));
  values["MAIN_POWER"] = 1;
  values["F22_COM_REQUEST_SEQUENCE"] = 2;
  values["F22_COM_REQUEST_GENERATION"] = 1;
  values["F22_COM_REQUEST_TIME"] = 100;
  values["F22_COM_REQUEST_SELECTED"] = 1;
  values["F22_COM_REQUEST_VALID"] = 1;
  values["F22_COM_INTERCOM_GENERATION"] = 1;
  for (unsigned i = 0; i < 3; ++i) {
    const auto prefix = "F22_COM" + std::to_string(i + 1) + "_";
    values[prefix + "REQUEST_HZ"] = actual[i];
    values[prefix + "REQUEST_ON"] = 1;
    values[prefix + "REQUEST_VOLUME"] = .8;
    values[prefix + "GENERATION"] = 1;
  }
}
void up(EDPARAM &p) {
  values["F22_COM_REQUEST_PTT"] = 0;
  update(p);
}
void down(EDPARAM &p) {
  values["F22_COM_REQUEST_PTT"] = 1;
  ++values["F22_COM_PTT_SEQUENCE"];
  update(p);
}
void verify_detuned_channels(EDPARAM &p) {
  CHECK(RadioRequests::tuned_channel(306000000, 306000011));
  CHECK(RadioRequests::tuned_channel(128000000, 128000387));
  CHECK(RadioRequests::tuned_channel(252000000, 252000310));
  CHECK(!RadioRequests::tuned_channel(305001000, 305001000));
  CHECK(!RadioRequests::tuned_channel(305000000, NAN));
  CHECK(!RadioRequests::tuned_channel(INFINITY, 305000000));
  for (const int offset : {-1001, -1000, 0, 461, 1000, 1001, 25000}) {
    actual[0] = commanded[0] + offset;
    update(p);
    const bool expected = std::abs(offset) <= 1000;
    CHECK(values["F22_COM1_NOMINAL_HZ"] == commanded[0]);
    CHECK(values["F22_COM1_TUNED_HZ"] == actual[0]);
    CHECK(values["F22_COM1_READBACK_VALID"] == (expected ? 1 : 0));
    CHECK(values["F22_COM_DIRECT_PTT_AVAILABLE"] == (expected ? 1 : 0));
  }
  actual[0] = commanded[0];
  update(p);
}
} // namespace
void check_cockpit_profiles() {
  struct HeaderImage {
    IMAGE_DOS_HEADER dos{};
    IMAGE_NT_HEADERS64 pe{};
  } header_image;
  header_image.dos.e_magic = IMAGE_DOS_SIGNATURE;
  header_image.dos.e_lfanew = static_cast<LONG>(offsetof(HeaderImage, pe));
  header_image.pe.Signature = IMAGE_NT_SIGNATURE;
  header_image.pe.FileHeader.Machine = IMAGE_FILE_MACHINE_AMD64;
  header_image.pe.OptionalHeader.Magic = IMAGE_NT_OPTIONAL_HDR64_MAGIC;
  header_image.pe.OptionalHeader.SizeOfImage = 0x68e000;
  auto module = reinterpret_cast<HMODULE>(&header_image);
  header_image.pe.FileHeader.TimeDateStamp = 0x6adbad09;
  const auto* older = cockpit_profile(module);
  CHECK(older && older->message_deleter_rva == 0x41670);
  header_image.pe.FileHeader.TimeDateStamp = 0x6afec04f;
  const auto* newer = cockpit_profile(module);
  CHECK(newer && newer->radio_timestamp == 0x6b044d33 &&
        newer->inter_timestamp == 0x6ae7204e && newer->inter_image_size == 0xe44000 &&
        newer->message_deleter_rva == 0x3f4e0);
  header_image.pe.OptionalHeader.SizeOfImage = 0x68f000;
  CHECK(!cockpit_profile(module));
  CHECK(!cockpit_profile(nullptr));
}
int main() {
  check_cockpit_profiles();
  try {
    EDPARAM p;
    setup(p);
    update(p);
    CHECK(values["F22_COM_NATIVE_READY"] == 1 && on_state[0] && on_state[1] &&
          on_state[2]);
    CHECK(menus == 0 && selections == 1 && volumes[2] == .8f);
    CHECK(electrical_on[0] && electrical_on[1] && electrical_on[2]);
    verify_detuned_channels(p);
    const double original_channel = commanded[0];
    commanded[0] = actual[0] = 132550000; // Native ATC easy-communication tune.
    update(p); update(p);
    CHECK(commanded[0] == 132550000 && actual[0] == 132550000);
    CHECK(values["F22_COM1_NOMINAL_HZ"] == 132550000);
    commanded[0] = 327000281; // ATC oscillator copied by native easy comms.
    actual[0] = 327001242;
    update(p);
    CHECK(commanded[0] == 327000000);
    actual[0] = 327000961; // Our own oscillator offset after retuning.
    update(p);
    CHECK(values["F22_COM1_READBACK_VALID"] == 1);
    CHECK(values["F22_COM1_NOMINAL_HZ"] == 327000000);
    commanded[0] = actual[0] = 327012000; // Ambiguous/off-channel: don't invent a tune.
    update(p);
    CHECK(commanded[0] == 327012000);
    CHECK(values["F22_COM1_READBACK_VALID"] == 0);
    values["F22_COM1_REQUEST_HZ"] = 327000000;
    update(p);
    CHECK(commanded[0] == 327000000);
    values["F22_COM1_REQUEST_HZ"] = original_channel;
    update(p);
    damaged[1] = true;
    update(p);
    CHECK(!on_state[1] && values["F22_COM2_ACTUAL_ON"] == 0);
    damaged[1] = false;
    update(p);
    CHECK(on_state[1]);
    values["F22_COM3_REQUEST_HZ"] = 260000000;
    update(p);
    update(p);
    CHECK(tunes[2] == 1 && values["F22_COM3_TUNED_HZ"] == 251000000);
    actual[2] = 260000000;
    values["F22_COM_MENU_SEQUENCE"] = 1;
    update(p);
    update(p);
    CHECK(menus == 1);
    // A physically detuned but qualified native channel can actually acquire
    // a PTT lease; requested-only or merely nominal readiness is insufficient.
    actual[0] = commanded[0] + 461;
    // Same pilot edge causes exactly one native start; retained identity
    // survives repeated callbacks.
    up(p);
    down(p);
    update(p);
    CHECK(starts == 1 && native_message && lease.message == native_message);
    LONG refs{};
    std::memcpy(&refs, message_a.data() + 8, 4);
    CHECK(refs == 2);
    up(p);
    CHECK(stops == 1 && deleted == 1 && !permissions[0]);
    actual[0] = commanded[0];
    // Current same-channel global message replacement must never be stopped by
    // the old lease.
    down(p);
    InterlockedDecrement(
        reinterpret_cast<volatile LONG *>(message_a.data() + 8));
    prepare_message(message_b);
    native_message = message_b.data();
    up(p);
    CHECK(stops == 1 && native_message == message_b.data() && deleted == 2);
    native_message = nullptr;
    // Replaced native slot with our retained message still global: close our
    // message, not the new instance's unrelated state. A foreign token was
    // tested above.
    up(p);
    down(p);
    auto stop_before = stops;
    auto replacement = image.data() + 5120;
    type(replacement, image.data() + 512, image.data() + 128, 256,
         ".?AVavDefaultLuaRadio@cockpit@@");
    store(replacement + 184, api.electrical_table);
    objects[0] = replacement;
    ++values["F22_COM1_GENERATION"];
    up(p);
    CHECK(stops == stop_before + 1 && !native_message);
    up(p);
    down(p);
    stop_before = stops;
    ++values["F22_COM1_GENERATION"];
    up(p);
    CHECK(stops == stop_before + 1 && !native_message);
    // Controller/source generation withdraws new authority but does not erase
    // authority to close this exact retained native message.
    up(p);
    down(p);
    stop_before = stops;
    ++values["F22_COM_REQUEST_GENERATION"];
    update(p);
    CHECK(stops == stop_before + 1 && !native_message && !lease.active());
    // Ambiguous mapping quarantines the exact reference until safe closure.
    up(p);
    down(p);
    stop_before = stops;
    ids[1] = ids[0];
    up(p);
    CHECK(stops == stop_before && native_message && cleanup_pending &&
          lease.active());
    CHECK(!on_state[0] && !on_state[1] && !on_state[2]);
    ids[1] = 12;
    update(p);
    CHECK(stops == stop_before + 1 && !native_message && !lease.active() &&
          !cleanup_pending);
    // Side-effecting start fault reconciles the staged native attempt.
    up(p);
    fail_start = true;
    stop_before = stops;
    down(p);
    CHECK(stops == stop_before + 1 && !native_message && !permissions[0]);
    CHECK(values["F22_COM_NATIVE_READY"] == 0 &&
          values["F22_COM_NATIVE_REASON"] == 7);
    fail_start = false;
    failed = false;
    lease.inhibit = true;
    // Missing parameter conversion and torn commit both withdraw radio power.
    up(p);
    bad_read = &values["F22_COM2_REQUEST_VOLUME"];
    update(p);
    CHECK(!on_state[0] && !on_state[1] && !on_state[2]);
    bad_read = nullptr;
    update(p);
    CHECK(on_state[2]);
    tear = true;
    update(p);
    CHECK(values["F22_COM_NATIVE_READY"] == 0);
    values["F22_COM_REQUEST_SEQUENCE"] = 4;
    update(p);
    // Tuning under PTT releases before changing the channel and requires a
    // fresh edge.
    up(p);
    down(p);
    const auto tuning_stops = stops;
    values["F22_COM1_REQUEST_HZ"] = 306000000;
    update(p);
    CHECK(stops == tuning_stops + 1 && !lease.active());
    actual[0] = 306000000;
    update(p);
    CHECK(!lease.active());
    up(p);
    down(p);
    CHECK(lease.active());
    values["MAIN_POWER"] = 0;
    update(p);
    CHECK(!lease.active() && !on_state[0]);
    values["MAIN_POWER"] = 1;
    update(p);
    CHECK(!lease.active());
    up(p);
    down(p);
    CHECK(lease.active());
    // Parameter epoch loss does not read stale handles and still closes our
    // message.
    const auto parameter_api = p.ed_param_api;
    const auto reads_before = reads;
    p.invalidate();
    update(p);
    CHECK(!native_message && !lease.active() && reads == reads_before);
    p.ed_param_api = parameter_api;
    CHECK(initialize(p));
    ++values["F22_COM_REQUEST_GENERATION"];
    up(p);
    down(p);
    CHECK(lease.active());
    // Full teardown with mismatched parameter epoch likewise uses native
    // ownership only.
    p.invalidate();
    reset(p);
    CHECK(!native_message && !permissions[0] && !lease.active());
    now = 100;
    setup(p);
    parameters = Parameters{};
    missing_volume = true;
    CHECK(!initialize(p));
    down(p);
    CHECK(values["F22_COM_NATIVE_READY"] == 0 && !lease.active());
    missing_volume = false;
    next_parameter_bind = 0; // The bounded retry interval has elapsed.
    update(p);
    CHECK(values["F22_COM_NATIVE_READY"] == 1 && !lease.active());
    up(p);
    down(p);
    CHECK(lease.active());
    const auto rebound = p.ed_param_api;
    p.invalidate();
    p.ed_param_api = rebound;
    update(p);
    CHECK(values["F22_COM_NATIVE_READY"] == 1 && !lease.active());
    up(p);
    down(p);
    CHECK(lease.active());
    reset(p);
    p.ed_param_api = parameter_api;
    setup(p);
    up(p);
    down(p);
    CHECK(lease.active());
    // Teardown during a duplicate native mapping preserves pending cleanup.
    ids[1] = ids[0];
    reset(p);
    CHECK(native_message && lease.active() && cleanup_pending);
    CHECK(initialize(p));
    ids[1] = 12;
    ++values["F22_COM_REQUEST_GENERATION"];
    up(p);
    CHECK(!native_message && !lease.active() && !cleanup_pending);
    down(p);
    CHECK(lease.active());
    // A temporarily unqualified native host cannot erase its retained
    // reference.
    api.host = reinterpret_cast<HMODULE>(std::uintptr_t(0x7777));
    reset(p);
    CHECK(native_message && lease.active() && cleanup_pending);
    api.host = nullptr;
    CHECK(initialize(p));
    ++values["F22_COM_REQUEST_GENERATION"];
    up(p);
    CHECK(!native_message && !lease.active());
    down(p);
    reset(p);
    CHECK(!native_message && !permissions[0] && !lease.active());
    std::cout
        << "PASS: three-channel tuning/menu; single action; exact-message "
           "cleanup across generation/parameter/host changes; quarantine "
           "recovery; failed start; coherent controls\n";
    return 0;
  } catch (const std::exception &error) {
    std::cerr << error.what() << '\n';
    return 1;
  }
}
