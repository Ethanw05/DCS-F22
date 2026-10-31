// GPL-3.0-or-later. Current-host graph provenance observations on the existing owner.
#include "SarSceneProbe.h"
#include "SarSceneGraph.h"
#include <Windows.h>
#include <array>
#include <algorithm>
#include <atomic>
#include <cstdio>
#include <cstring>

namespace SarSceneProbe {
namespace {
struct Reader {
    template<class T> bool operator()(std::uintptr_t address, T& value) const noexcept {
        MEMORY_BASIC_INFORMATION m{};
        if (!address || !VirtualQuery(reinterpret_cast<void*>(address), &m, sizeof(m))) return false;
        const auto base = reinterpret_cast<std::uintptr_t>(m.BaseAddress);
        if (m.State != MEM_COMMIT || (m.Protect & (PAGE_GUARD | PAGE_NOACCESS)) || address < base
            || sizeof(T) > m.RegionSize || address - base > m.RegionSize - sizeof(T)) return false;
        std::memcpy(&value, reinterpret_cast<void*>(address), sizeof(T));
        return true;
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
}
void request(bool enabled, std::uint64_t owner_epoch) noexcept {
    epoch.store(owner_epoch, std::memory_order_release);
    if (enabled && !prepared) {
        if (!initialize()) { state.store(10); return; }
        prepared = true;
    }
    wanted.store(enabled, std::memory_order_release);
}
bool requested() noexcept { return wanted.load(std::memory_order_acquire); }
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
void end_frame() noexcept {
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
void stop() noexcept { wanted.store(false, std::memory_order_release); }
unsigned count() noexcept { return retained.load(std::memory_order_acquire); }
unsigned observed() noexcept { return frames.load(); }
unsigned status() noexcept { return state.load(); }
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
