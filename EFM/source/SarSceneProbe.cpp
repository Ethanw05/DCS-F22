// GPL-3.0-or-later. Current-host graph provenance observations on the existing owner.
#include "SarSceneProbe.h"
#include "SarSceneGraph.h"
#include "SarSceneCapture.h"
#include <Windows.h>
#include <array>
#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>

namespace SarSceneProbe {
namespace {
struct Reader {
    bool bytes(std::uintptr_t address, void* value, std::size_t size) const noexcept {
        MEMORY_BASIC_INFORMATION m{};
        if (!address || !VirtualQuery(reinterpret_cast<void*>(address), &m, sizeof(m))) return false;
        const auto base = reinterpret_cast<std::uintptr_t>(m.BaseAddress);
        if (m.State != MEM_COMMIT || (m.Protect & (PAGE_GUARD | PAGE_NOACCESS)) || address < base
            || size > m.RegionSize || address - base > m.RegionSize - size) return false;
        std::memcpy(value, reinterpret_cast<void*>(address), size);
        return true;
    }
    template<class T> bool operator()(std::uintptr_t address, T& value) const noexcept {
        return bytes(address, &value, sizeof(value));
    }
};
const Reader read;
struct Slot {
    SarSceneGraph::Frame frame{};
    std::uint64_t epoch{};
    std::uint64_t image_serial{};
    double source_time{};
    std::atomic<bool> ready{};
};
std::array<Slot, 64> records;
struct Parameters {
    std::uint64_t epoch{}, serial{};
    double source_time{};
    std::array<double, 3> point{};
    std::atomic<bool> ready{};
};
std::array<Parameters, 4096> parameters;
std::atomic<unsigned> parameter_count{};
std::atomic<unsigned> retained{}, frames{}, state{};
std::atomic<bool> wanted{};
std::atomic<std::uint64_t> epoch{};
std::uintptr_t visualizer_global{}, scene_base{}, backend_base{}, graphics_base{};
bool prepared{}; // Simulation owner only, published before wanted.
SarSceneCapture::Capture capture;
SarSceneCapture::Lease capture_lease;
std::atomic<bool> capture_wanted{}, capture_running{};
std::atomic<unsigned> capture_state{}, captured{};
std::uintptr_t capture_device{}, capture_context{}; // Render owner only.
std::uint64_t capture_epoch{};
struct Captured {
    std::uint64_t token{}, epoch{}, serial{};
    std::uint32_t frame{};
    double raw_time{}, source_time{}, radiance{}, depth{}, shadow{};
    std::array<double, 3> position{};
    unsigned populated{};
    std::atomic<bool> ready{};
};
std::array<Captured, 8> capture_records;

bool profile(HMODULE module, DWORD stamp, DWORD size) noexcept {
    const auto base = reinterpret_cast<std::uintptr_t>(module);
    IMAGE_DOS_HEADER dos{};
    IMAGE_NT_HEADERS64 pe{};
    if (!read(base, dos) || dos.e_magic != IMAGE_DOS_SIGNATURE
        || dos.e_lfanew <= 0 || dos.e_lfanew > 1048576) return false;
    return read(base + static_cast<unsigned>(dos.e_lfanew), pe) && pe.Signature == IMAGE_NT_SIGNATURE
        && pe.FileHeader.Machine == IMAGE_FILE_MACHINE_AMD64 && pe.OptionalHeader.Magic == IMAGE_NT_OPTIONAL_HDR64_MAGIC
        && pe.FileHeader.TimeDateStamp == stamp && pe.OptionalHeader.SizeOfImage == size;
}
bool initialize() noexcept {
    const auto inter = GetModuleHandleW(L"Inter.dll");
    const auto scene = GetModuleHandleW(L"SceneRenderer.dll");
    const auto backend = GetModuleHandleW(L"dx11backend.dll");
    const auto graphics = GetModuleHandleW(L"GraphicsCore.dll");
    if (!inter || !scene || !backend || !graphics) return false;
    if (!profile(inter, 0x6acb804f, 0xe38000) || !profile(scene, 0x6acb811a, 0x70000)
        || !profile(backend, 0x6acb8051, 0x199000) || !profile(graphics, 0x6acb805c, 0x12a000)) return false;
    visualizer_global = reinterpret_cast<std::uintptr_t>(GetProcAddress(inter, "?visualizer@@3PEAVsmSceneManager@@EA"));
    scene_base = reinterpret_cast<std::uintptr_t>(scene);
    backend_base = reinterpret_cast<std::uintptr_t>(backend);
    graphics_base = reinterpret_cast<std::uintptr_t>(graphics);
    return visualizer_global != 0;
}
bool graph(std::uintptr_t& result) noexcept {
    std::uintptr_t visualizer{}, scene{};
    if (!read(visualizer_global, visualizer) || !read(visualizer + 1752, scene) || !scene) return false;
    result = scene + 2216;
    return true;
}
bool correlate(Slot& slot, const SarSceneGraph::Frame& frame, std::uint64_t current_epoch) noexcept {
    const unsigned end = (std::min)(parameter_count.load(), static_cast<unsigned>(parameters.size()));
    const unsigned begin = end > 128 ? end - 128 : 0;
    for (unsigned i = end; i > begin; --i) {
        const auto& p = parameters[i - 1];
        if (!p.ready.load(std::memory_order_acquire)) continue;
        if (p.epoch != current_epoch || p.point != frame.scene.world_origin) continue;
        slot.image_serial = p.serial;
        slot.source_time = p.source_time;
        return true;
    }
    return false;
}
bool native_read(void*, std::uintptr_t address, void* value, std::size_t size) noexcept {
    return read.bytes(address, value, size);
}
bool native_snapshot(void*, SarSceneCapture::Snapshot& out) noexcept {
    if (!requested()) return false;
    const auto current_epoch = epoch.load();
    std::uintptr_t address{};
    SarSceneGraph::Frame frame;
    Slot tag;
    if (!graph(address) || SarSceneGraph::inspect(read, address, scene_base, backend_base,
        graphics_base, frame) != SarSceneGraph::Status::paired || !correlate(tag, frame, current_epoch)) return false;
    if (!requested() || current_epoch != epoch.load()) return false;
    out = {frame, current_epoch, tag.image_serial, tag.source_time};
    return true;
}
bool unproject(const SarSceneGraph::Camera& camera, unsigned x, unsigned y, double depth,
    std::array<double, 3>& position) noexcept {
    const std::array<double, 4> clip{2 * (x + .5) / 512 - 1, 1 - 2 * (y + .5) / 512, depth, 1};
    std::array<double, 4> world{};
    for (unsigned column = 0; column < 4; ++column)
        for (unsigned row = 0; row < 4; ++row) world[column] += clip[row] * camera.inverse[row * 4 + column];
    if (!std::isfinite(world[3]) || std::abs(world[3]) < 1e-12) return false;
    for (unsigned i = 0; i < 3; ++i) position[i] = world[i] / world[3] + camera.render_origin[i];
    return SarSceneGraph::finite(position);
}
using Samples = std::array<SarSceneCapture::Pixel, 64>;
using SamplePoints = std::array<SarSceneCapture::SamplePoint, 64>;
bool read_planes(const SamplePoints& points, Samples& radiance, Samples& depth, Samples& shadow) noexcept {
    using Plane = SarSceneCapture::Plane;
    using Result = SarSceneCapture::Result;
    for (const auto plane : {Plane::radiance, Plane::depth, Plane::shadow}) {
        auto& destination = plane == Plane::radiance ? radiance : plane == Plane::depth ? depth : shadow;
        const auto result = capture.diagnostic_samples(capture_lease, plane, 0, points, destination);
        if (result == Result::pending) return false;
        if (result != Result::ok) { capture_state.store(20 + static_cast<unsigned>(result)); return false; }
    }
    return true;
}
bool sampled_surface(Captured& out, const SamplePoints& points, const Samples& radiance,
    const Samples& depth, const Samples& shadow) noexcept {
    unsigned chosen = 0, populated = 0;
    for (unsigned i = 0; i < points.size(); ++i) {
        if (!std::isfinite(radiance[i].first) || !std::isfinite(depth[i].first) || !std::isfinite(shadow[i].first)) {
            capture_state.store(40); return false;
        }
        if (radiance[i].first >= 0 && depth[i].first > 0 && depth[i].first <= 1) {
            if (!populated || radiance[i].first > radiance[chosen].first) chosen = i;
            ++populated;
        }
    }
    if (chosen >= radiance.size()) { capture_state.store(40); return false; }
    out.populated = populated;
    out.radiance = radiance[chosen].first; out.depth = depth[chosen].first; out.shadow = shadow[chosen].first;
    if (populated && !unproject(capture_lease.source.frame.scene, points[chosen].x,
        points[chosen].y, out.depth, out.position)) { capture_state.store(41); return false; }
    return true;
}
bool read_capture(Captured& out) noexcept {
    SamplePoints points{};
    for (unsigned i = 0; i < points.size(); ++i) points[i] = {32 + i % 8 * 64, 32 + i / 8 * 64};
    Samples radiance{}, depth{}, shadow{};
    return read_planes(points, radiance, depth, shadow) && sampled_surface(out, points, radiance, depth, shadow);
}
void collect_capture() noexcept {
    using Result = SarSceneCapture::Result;
    if (!capture_lease.token && capture.acquire(capture_lease) != Result::ok) return;
    const auto index = captured.load();
    if (index < capture_records.size() && capture.current(capture_lease)) {
        auto& out = capture_records[index];
        if (!read_capture(out)) return;
        const auto& source = capture_lease.source;
        out.token = capture_lease.token; out.epoch = source.epoch; out.serial = source.image_serial;
        out.frame = source.frame.scene.frame_sequence;
        out.raw_time = source.frame.scene.model_time_raw; out.source_time = source.source_time;
        out.ready.store(true, std::memory_order_release);
        captured.store(index + 1, std::memory_order_release);
        capture_state.store(3);
    }
    const auto result = capture.release(capture_lease);
    if (result != Result::ok) capture_state.store(20 + static_cast<unsigned>(result));
    capture_lease = {};
}
void retire_capture() noexcept {
    capture.cancel();
    if (capture_lease.token) {
        const auto result = capture.release(capture_lease);
        if (result != SarSceneCapture::Result::ok) capture_state.store(20 + static_cast<unsigned>(result));
        capture_lease = {};
    }
    capture_running.store(!capture.idle());
    capture_epoch = 0;
}
bool capture_admitted(std::uintptr_t device, std::uintptr_t context) noexcept {
    using Result = SarSceneCapture::Result;
    if (!capture_device || capture_state.load() >= 10) return false;
    if (device != capture_device || context != capture_context) { capture_state.store(42); return false; }
    if (capture.poll() == Result::device_error) { capture_state.store(43); return false; }
    if (!capture_wanted.load() || !requested()) {
        retire_capture();
        return false;
    }
    if (capture_epoch != epoch.load()) {
        const auto result = capture.begin_epoch(epoch.load());
        if (result != Result::ok) { capture_state.store(20 + static_cast<unsigned>(result)); return false; }
        capture_epoch = epoch.load();
    }
    return true;
}
void capture_tick(std::uintptr_t device, std::uintptr_t context) noexcept {
    using Result = SarSceneCapture::Result;
    if (!capture_admitted(device, context)) return;
    collect_capture();
    if (captured.load() >= capture_records.size() || capture_state.load() >= 10) return;
    SarSceneCapture::Snapshot snapshot;
    if (!native_snapshot(nullptr, snapshot)) return;
    const SarSceneCapture::NativeAccess access{nullptr, &native_read, &native_snapshot, backend_base};
    const auto result = capture.capture(snapshot, access);
    if (result != Result::ok && result != Result::full && result != Result::stale && result != Result::changed)
        capture_state.store(20 + static_cast<unsigned>(result));
}
}
void request(bool enabled, std::uint64_t owner_epoch, bool copy_scene) noexcept {
    epoch.store(owner_epoch, std::memory_order_release);
    if (enabled && !prepared) {
        if (!initialize()) { state.store(10); return; }
        prepared = true;
    }
    capture_wanted.store(enabled && copy_scene, std::memory_order_release);
    wanted.store(enabled, std::memory_order_release);
}
bool requested() noexcept { return wanted.load(std::memory_order_acquire); }
bool needs_prepare() noexcept { return capture_wanted.load() && capture_state.load() == 0; }
bool render_pending() noexcept { return requested() || capture_running.load(); }
void prepare_capture(std::uintptr_t device, std::uintptr_t context) noexcept {
    if (!needs_prepare()) return;
    capture_state.store(1);
    const auto result = capture.prepare(reinterpret_cast<ID3D11Device*>(device),
        reinterpret_cast<ID3D11DeviceContext*>(context), true);
    if (result != SarSceneCapture::Result::ok) { capture_state.store(20 + static_cast<unsigned>(result)); return; }
    capture_device = device; capture_context = context;
    capture_state.store(2);
    capture_running.store(true);
}
void shutdown() noexcept {
    stop(); capture.cancel(); capture.shutdown(); capture_lease = {};
    capture_device = capture_context = 0; capture_epoch = 0;
    capture_running.store(false); capture_state.store(0);
}
void note_parameters(std::uint64_t owner_epoch, std::uint64_t serial, double source_time,
    const std::array<double, 3>& renderer_point) noexcept {
    if (!requested() || !serial || !std::isfinite(source_time) || !SarSceneGraph::finite(renderer_point)) return;
    if (parameter_count.load() >= parameters.size()) return;
    const unsigned index = parameter_count.fetch_add(1, std::memory_order_relaxed);
    if (index >= parameters.size()) return; // Fixed diagnostic prefix; never overwrite a reader.
    auto& slot = parameters[index];
    slot.epoch = owner_epoch;
    slot.serial = serial;
    slot.source_time = source_time;
    slot.point = renderer_point;
    slot.ready.store(true, std::memory_order_release);
}
void end_frame(std::uintptr_t device, std::uintptr_t context) noexcept {
    capture_tick(device, context);
    if (!requested()) return;
    const auto current_epoch = epoch.load(std::memory_order_acquire);
    frames.fetch_add(1, std::memory_order_relaxed);
    const unsigned index = retained.load();
    if (index >= records.size()) return;
    std::uintptr_t address{};
    if (!graph(address)) { state.store(0); return; }
    SarSceneGraph::Frame frame;
    const auto result = SarSceneGraph::inspect(read, address, scene_base, backend_base, graphics_base, frame);
    state.store(static_cast<unsigned>(result));
    if (result != SarSceneGraph::Status::paired || epoch.load() != current_epoch || !requested()) return;
    auto& slot = records[index];
    if (!correlate(slot, frame, current_epoch)) { state.store(11); return; }
    if (index && records[index - 1].epoch == current_epoch
        && records[index - 1].frame.scene.frame_sequence == frame.scene.frame_sequence) return;
    slot.frame = frame;
    slot.epoch = current_epoch;
    slot.ready.store(true, std::memory_order_release);
    retained.store(index + 1, std::memory_order_release);
}
void stop() noexcept { wanted.store(false, std::memory_order_release); capture_wanted.store(false); }
unsigned count() noexcept { return retained.load(std::memory_order_acquire); }
unsigned observed() noexcept { return frames.load(); }
unsigned status() noexcept { return state.load(); }
unsigned capture_status() noexcept { return capture_state.load(); }
unsigned capture_count() noexcept { return captured.load(); }
void capture_page(unsigned index, char* output, std::size_t capacity) noexcept {
    if (!output || !capacity) return;
    output[0] = '\0';
    if (index >= capture_records.size() || !capture_records[index].ready.load(std::memory_order_acquire)) return;
    const auto& r = capture_records[index];
    const int written = std::snprintf(output, capacity,
        "c,%u,%llu,%llu,%llu,%u,%.12g,%.12g,%u,%.8g,%.8g,%.8g,%.12g,%.12g,%.12g",
        index, static_cast<unsigned long long>(r.token), static_cast<unsigned long long>(r.epoch),
        static_cast<unsigned long long>(r.serial), r.frame, r.raw_time, r.source_time, r.populated,
        r.radiance, r.depth, r.shadow, r.position[0], r.position[1], r.position[2]);
    if (written < 0 || static_cast<std::size_t>(written) >= capacity) output[0] = '\0';
}
void page(unsigned index, unsigned part, char* output, std::size_t capacity) noexcept {
    if (!output || !capacity) return;
    output[0] = '\0';
    if (index >= records.size() || part > 2 || !records[index].ready.load(std::memory_order_acquire)) return;
    const auto& slot = records[index];
    const auto& f = slot.frame;
    int written{};
    if (part == 0) {
        written = std::snprintf(output, capacity, "g,%u,%llu,%u,%.12g,%.12g,%.12g,%.12g,%u,%u,%u,%u,%llu,%.12g",
            index, static_cast<unsigned long long>(slot.epoch), f.scene.frame_sequence, f.scene.model_time_raw,
            f.antenna[0], f.antenna[1], f.antenna[2], f.shadow_count,
            f.pass_indices[0], f.pass_indices[1], f.pass_indices[2],
            static_cast<unsigned long long>(slot.image_serial), slot.source_time);
    } else if (part == 1) {
        written = std::snprintf(output, capacity, "r,%u,%llx,%llx,%llx,%llx,%llx,%llx,%llx",
            index, static_cast<unsigned long long>(f.graph), static_cast<unsigned long long>(f.module),
            static_cast<unsigned long long>(f.owners[0]), static_cast<unsigned long long>(f.owners[1]),
            static_cast<unsigned long long>(f.owners[2]), static_cast<unsigned long long>(f.owners[3]),
            static_cast<unsigned long long>(f.owners[4]));
    } else {
        const auto& m = f.scene.inverse;
        written = std::snprintf(output, capacity,
            "m,%u,%.8g,%.8g,%.8g,%.8g,%.8g,%.8g,%.8g,%.8g,%.8g,%.8g,%.8g,%.8g,%.8g,%.8g,%.8g,%.8g",
            index,m[0],m[1],m[2],m[3],m[4],m[5],m[6],m[7],m[8],m[9],m[10],m[11],m[12],m[13],m[14],m[15]);
    }
    if (written < 0 || static_cast<std::size_t>(written) >= capacity) output[0] = '\0';
}
}
