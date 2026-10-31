// GPL-3.0-or-later. DCS 2.9.31.29434 opt-in render-phase observer.
#include "GroundVideoPhaseProbe.h"
#include "SarGraphics.h"
#include "SarSceneProbe.h"
#include <Windows.h>
#include <algorithm>
#include <array>
#include <atomic>
#include <cstdio>
#include <cstring>
#include <functional>

namespace GroundVideoPhaseProbe {
namespace {
constexpr unsigned record_capacity = 4096;
constexpr unsigned page_capacity = 2; // Fits the existing 256-byte export text contract.
struct Record {
    unsigned event{};
    DWORD thread{};
    long long tick{};
    std::uint64_t epoch{};
    std::uintptr_t renderer{}, device{}, context{};
    bool active{}, render_thread{};
};
struct Slot {
    Record value{};
    std::atomic<bool> ready{};
};
std::array<Slot, record_capacity> records;
std::atomic<std::uint64_t> issued{}, overflow{}, epoch{};
std::atomic<bool> enabled{};
std::atomic<int> result{};
using Predicate = bool(__cdecl*)();
using Dispatch = void(__cdecl*)(const std::function<void()>&, const char*);
using Register = void(__cdecl*)(void*, int, int);
Predicate is_active{}, in_render{};
Dispatch dispatch{};
Register register_callback{};
std::uintptr_t renderer_global{}, renderer_vtable{};
// The native registry borrows this object. No host-owned object is patched.
// RTTI entry followed by destructor + nine event methods, copied from the host.
std::array<std::uintptr_t, 11> callback_table{};
struct Observer { std::uintptr_t* table{}; } observer;
bool attempted{}; // Accessed only by the simulation-side update owner.
std::atomic<bool> capture_dispatch_pending{};

bool read(std::uintptr_t address, void* output, std::size_t size) noexcept {
    MEMORY_BASIC_INFORMATION memory{};
    if (!address || !VirtualQuery(reinterpret_cast<void*>(address), &memory, sizeof(memory))) return false;
    const auto base = reinterpret_cast<std::uintptr_t>(memory.BaseAddress);
    if (memory.State != MEM_COMMIT || (memory.Protect & (PAGE_GUARD | PAGE_NOACCESS))
        || address < base || size > memory.RegionSize || address - base > memory.RegionSize - size) return false;
    std::memcpy(output, reinterpret_cast<const void*>(address), size);
    return true;
}

template<class T> bool read(std::uintptr_t address, T& output) noexcept {
    return read(address, &output, sizeof(output));
}

bool matches(HMODULE module, DWORD timestamp, DWORD image_size) noexcept {
    IMAGE_DOS_HEADER dos{};
    IMAGE_NT_HEADERS64 pe{};
    const auto base = reinterpret_cast<std::uintptr_t>(module);
    return read(base, dos) && dos.e_magic == IMAGE_DOS_SIGNATURE
        && dos.e_lfanew >= 0 && dos.e_lfanew < 1048576
        && read(base + static_cast<unsigned>(dos.e_lfanew), pe)
        && pe.Signature == IMAGE_NT_SIGNATURE && pe.FileHeader.Machine == IMAGE_FILE_MACHINE_AMD64
        && pe.OptionalHeader.Magic == IMAGE_NT_OPTIONAL_HDR64_MAGIC
        && pe.FileHeader.TimeDateStamp == timestamp && pe.OptionalHeader.SizeOfImage == image_size;
}

void observe(unsigned event) noexcept {
    if (!enabled.load(std::memory_order_acquire)) return;
    const auto index = issued.fetch_add(1, std::memory_order_relaxed);
    if (index >= record_capacity) { overflow.fetch_add(1, std::memory_order_relaxed); return; }
    Record sample{};
    sample.event = event;
    sample.thread = GetCurrentThreadId();
    LARGE_INTEGER tick{};
    if (QueryPerformanceCounter(&tick)) sample.tick = tick.QuadPart;
    sample.epoch = epoch.load(std::memory_order_acquire);
    sample.active = is_active && is_active();
    sample.render_thread = in_render && in_render();
    std::uintptr_t table{};
    if (read(renderer_global, sample.renderer) && read(sample.renderer, table) && table == renderer_vtable) {
        // Address observations only: no COM call, resource access or GPU work.
        read(sample.renderer + 0x28, sample.device);
        read(sample.renderer + 0x30, sample.context);
    }
    records[static_cast<unsigned>(index)].value = sample;
    records[static_cast<unsigned>(index)].ready.store(true, std::memory_order_release);
}

bool render_device(std::uintptr_t& renderer, std::uintptr_t& device, std::uintptr_t& context) noexcept {
    std::uintptr_t table{};
    return read(renderer_global, renderer) && read(renderer, table) && table == renderer_vtable
        && read(renderer + 0x28, device) && read(renderer + 0x30, context) && device && context;
}
void __fastcall begin_frame(void*) noexcept {
    observe(5);
    if (result.load(std::memory_order_acquire) != 3 || !SarGraphics::requested()
        || !is_active() || !in_render()) return;
    std::uintptr_t renderer{}, device{}, context{};
    if (render_device(renderer, device, context))
        SarGraphics::begin_frame(renderer, device, context);
}
void __fastcall end_frame(void*) noexcept {
    observe(6);
    if (result.load(std::memory_order_acquire) != 3 || !SarSceneProbe::render_pending()
        || !is_active() || !in_render()) return;
    std::uintptr_t renderer{}, device{}, context{};
    if (render_device(renderer, device, context)) SarSceneProbe::end_frame(device, context);
}
void __fastcall renderer_shutdown(void*) noexcept {
    // The borrowed registry and module addresses are not qualified across a
    // renderer unload/reinitialization. Require a fresh process after teardown.
    result.store(4, std::memory_order_release);
    SarSceneProbe::shutdown();
    SarGraphics::shutdown();
    enabled.store(false, std::memory_order_release);
}

void warm_capture_on_render_thread() noexcept {
    if (SarSceneProbe::needs_prepare() && enabled.load() && is_active() && in_render()) {
        std::uintptr_t renderer{}, device{}, context{};
        if (render_device(renderer, device, context)) SarSceneProbe::prepare_capture(device, context);
        else SarSceneProbe::prepare_capture(0, 0);
    }
    capture_dispatch_pending.store(false, std::memory_order_release);
}
void request_capture_warmup() noexcept {
    if (!SarSceneProbe::needs_prepare() || capture_dispatch_pending.exchange(true)) return;
    try {
        const std::function<void()> job = &warm_capture_on_render_thread;
        dispatch(job, "F22 owned scene capture resource preparation");
    } catch (...) { capture_dispatch_pending.store(false); }
}

void install_on_render_thread() noexcept {
    // callFunction can fall back to immediate execution during teardown.
    if (!enabled.load(std::memory_order_acquire) || !is_active() || !in_render()) {
        enabled.store(false, std::memory_order_release);
        result.store(4, std::memory_order_release);
        return;
    }
    try {
        register_callback(&observer, 1, -1);
        register_callback(&observer, 5, -1);
        register_callback(&observer, 6, -1);
        result.store(3, std::memory_order_release);
        observe(100);
        warm_capture_on_render_thread();
    } catch (...) {
        // Storage remains pinned even if one registration succeeded.
        enabled.store(false, std::memory_order_release);
        result.store(6, std::memory_order_release);
    }
}

bool resolve_callback_table(HMODULE graphics) noexcept {
    const auto base = reinterpret_cast<std::uintptr_t>(graphics);
    // This table is not exported. Use only after the exact GraphicsCore profile guard.
    if (!read(base + 0xdb1d0, callback_table.data(), sizeof(callback_table))) return false;
    if (callback_table[0] != base + 0xe42f8 || callback_table[1] != base + 0xbe4a0) return false;
    for (unsigned slot = 2; slot < callback_table.size(); ++slot) {
        if (callback_table[slot] != base + 0x1a60) return false;
    }
    callback_table[3] = reinterpret_cast<std::uintptr_t>(&renderer_shutdown);
    callback_table[6] = reinterpret_cast<std::uintptr_t>(&begin_frame);
    callback_table[7] = reinterpret_cast<std::uintptr_t>(&end_frame);
    observer.table = callback_table.data() + 1;
    return true;
}

bool resolve() noexcept {
    const auto core = GetModuleHandleW(L"EDCore.dll");
    const auto graphics = GetModuleHandleW(L"GraphicsCore.dll");
    const auto backend = GetModuleHandleW(L"dx11backend.dll");
    const auto renderer = GetModuleHandleW(L"Renderer.dll");
    if (!core || !graphics || !backend || !renderer) return false;
    if (!matches(core, 0x6acb8049, 0xaad000) || !matches(graphics, 0x6acb805c, 0x12a000)
        || !matches(backend, 0x6acb8051, 0x199000)
        || !matches(renderer, 0x6acb804e, 0x1f000)
        || !matches(GetModuleHandleW(L"Visualizer.dll"), 0x6ad87745, 0x340000)
        || !matches(GetModuleHandleW(L"GraphicsVista.dll"), 0x6acb8063, 0x62000)) {
        result.store(5, std::memory_order_release);
        attempted = true;
        return false;
    }
    is_active = reinterpret_cast<Predicate>(GetProcAddress(core, "?isActive@RenderingThread@ed@@YA_NXZ"));
    in_render = reinterpret_cast<Predicate>(GetProcAddress(core, "?inRenderThread@RenderingThread@ed@@YA_NXZ"));
    dispatch = reinterpret_cast<Dispatch>(GetProcAddress(core,
        "?callFunction@RenderingThread@ed@@YAXAEBV?$function@$$A6AXXZ@std@@PEBD@Z"));
    register_callback = reinterpret_cast<Register>(GetProcAddress(graphics,
        "?registerRendererCallback@Graphics@@YAXPEAVRendererCallback@1@W4RendererCallbackEvent@1@H@Z"));
    renderer_global = reinterpret_cast<std::uintptr_t>(GetProcAddress(renderer, "?pRenderApi@RenderAPI@@3PEAUIRenderAPI@1@EA"));
    renderer_vtable = reinterpret_cast<std::uintptr_t>(GetProcAddress(backend, "??_7DX11Renderer@RenderAPI@@6B@"));
    if (!is_active || !in_render || !dispatch || !register_callback || !renderer_global || !renderer_vtable
        || !resolve_callback_table(graphics)) {
        result.store(5, std::memory_order_release);
        attempted = true;
        return false;
    }
    return true;
}
}

void update(bool requested, std::uint64_t owner_epoch) noexcept {
    epoch.store(owner_epoch, std::memory_order_release);
    // Publish function pointers before enabling observations on any thread.
    if (!requested) { enabled.store(false, std::memory_order_release); return; }
    if (attempted) {
        const int current = result.load(std::memory_order_acquire);
        enabled.store(current == 2 || current == 3, std::memory_order_release);
        if (current == 3) request_capture_warmup();
        return;
    }
    result.store(1, std::memory_order_release);
    if (!resolve() || !is_active()) return;
    HMODULE pin{};
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
        reinterpret_cast<LPCWSTR>(&update), &pin)) { result.store(6); attempted = true; return; }
    attempted = true;
    enabled.store(true, std::memory_order_release);
    result.store(2, std::memory_order_release);
    try {
        const std::function<void()> job = &install_on_render_thread;
        dispatch(job, "F22 optional radar render-phase observation");
    } catch (...) {
        enabled.store(false, std::memory_order_release);
        result.store(6, std::memory_order_release);
    }
}

void stop() noexcept { enabled.store(false, std::memory_order_release); }
void note_parameters() noexcept { observe(10); }
int status() noexcept { return result.load(std::memory_order_acquire); }
bool active() noexcept { return enabled.load(std::memory_order_acquire); }
std::uint64_t count() noexcept { return std::min<std::uint64_t>(issued.load(), record_capacity); }
std::uint64_t dropped() noexcept { return overflow.load(); }

void page(unsigned first, char* output, std::size_t capacity) noexcept {
    if (!output || !capacity) return;
    output[0] = '\0';
    std::size_t used = 0;
    if (first >= record_capacity) return;
    const unsigned end = std::min(first + page_capacity, record_capacity);
    for (unsigned index = first; index < end; ++index) {
        if (!records[index].ready.load(std::memory_order_acquire)) break;
        const auto& r = records[index].value;
        const int written = std::snprintf(output + used, capacity - used,
            "%u,%u,%lu,%lld,%llu,%llx,%llx,%llx,%u,%u;", index, r.event, r.thread,
            r.tick, static_cast<unsigned long long>(r.epoch),
            static_cast<unsigned long long>(r.renderer), static_cast<unsigned long long>(r.device),
            static_cast<unsigned long long>(r.context), unsigned(r.active), unsigned(r.render_thread));
        if (written < 0 || static_cast<std::size_t>(written) >= capacity - used) { output[used] = '\0'; break; }
        used += static_cast<std::size_t>(written);
    }
}
}
