// GPL-3.0-or-later. Version-gated native texture/material adapter for the
// stored ground-map pictures. No swap-chain hook, no engine patch: the engine's
// own render-target factory creates four named textures, the cockpit materials
// are pointed at them through their own virtual setter, and finished images are
// uploaded from the engine's BeginFrame renderer callback.
//
// Facts below were re-derived statically for DCS 2.9.33.31054 (see
// DCS-HOOKS-AND-BINDINGS.md, "SAR graphics"). Any other build: status 11.
#include "SarGraphics.h"
#include "GroundVideoProbe.h"
#include <Windows.h>
#include <d3d11.h>
#include <array>
#include <atomic>
#include <cstddef>
#include <cstring>
#include <functional>
#include <mutex>

namespace SarGraphics {
namespace {
// ---- DCS 2.9.33.31054 profile ----------------------------------------------
struct Image { const wchar_t* name; DWORD stamp, size; };
constexpr std::array<Image, 6> profile{{
    {L"EDCore.dll", 0x6b127b0b, 0xaad000}, {L"GraphicsCore.dll", 0x6b127b49, 0x12a000},
    {L"dx11backend.dll", 0x6b127b27, 0x199000}, {L"Renderer.dll", 0x6b127b19, 0x1f000},
    {L"GraphicsVista.dll", 0x6b127b50, 0x62000}, {L"CockpitBase.dll", 0x6b127d35, 0x68e000}}};
// GraphicsCore: Graphics::RendererCallback vtable (not exported). RTTI locator
// pointer, then the destructor and nine no-op event methods.
constexpr std::uintptr_t callback_table_rva = 0xdb1d0, callback_rtti_rva = 0xe42f8, callback_destructor_rva = 0xbe490,
    callback_noop_rva = 0x1a60;
// Renderer callback events -> vtable slot (fireRendererCallbacks jump table):
// event 1 (renderer uninitialise) -> slot 2, event 5 (BeginFrame) -> slot 5.
constexpr int event_shutdown = 1, event_begin_frame = 5;
constexpr unsigned slot_shutdown = 2, slot_begin_frame = 5;
// dx11backend: DX11RenderTarget (or DX11Texture) vtable, slot 2 (resource getter, reads the
// ID3D11Resource* at +0x88) and slot 15 (release at intrusive count zero).
constexpr std::uintptr_t target_vtable_rva = 0xb2808, texture_vtable_rva = 0xb7140, target_resource_rva = 0x47c00,
    target_release_rva = 0x477a0;
constexpr std::size_t target_resource_offset = 0x88, target_count_offset = 8;
// GraphicsVista: cockpit ("ILS") material. Primary slot 3 returns the custom
// interface at +0x18; that interface's slot 10 is SetRenderTexture(int, name).
constexpr std::uintptr_t material_interface_rva = 0x1a400, material_custom_table_rva = 0x422e0, material_setter_rva = 0x164a0;
constexpr std::size_t material_custom_offset = 0x18;

constexpr std::array<const char*, surfaces> texture_names{"F22_SAR_IMAGE_0", "F22_SAR_IMAGE_1", "F22_SAR_IMAGE_2", "F22_SAR_IMAGE_3"};
constexpr std::array<const char*, surfaces> material_names{"F22SAR0", "F22SAR1", "F22SAR2", "F22SAR3"};
// RenderAPI::TextureDescBackend as consumed by createRenderTarget (44 bytes
// copied, name pointer at +0x30). Engine format 21 is DXGI R8G8B8A8_UNORM.
struct Descriptor {
    unsigned width = side, height = side, depth = 1, mips = 1, format = 21;
    unsigned unknown20{}, unknown24{}, usage{}, type = 1, flags = 1, msaa{}, padding{};
    const char* name{};
};
static_assert(sizeof(Descriptor) == 56 && offsetof(Descriptor, name) == 48);
struct SmallString { // ed::basic_string<char> holding <= 15 characters.
    std::array<char, 16> text{};
    std::uint64_t size{}, capacity = 15;
};
static_assert(sizeof(SmallString) == 32);
using Create = void* (__fastcall*)(void*, std::uintptr_t*, const Descriptor*, const char*);
using Find = void* (__fastcall*)(std::uintptr_t*, const SmallString*);
using MaterialRelease = void (__fastcall*)(std::uintptr_t*, std::uintptr_t*);
using Bind = void (__fastcall*)(void*, int, const char*);
using Delete = void (__fastcall*)(void*);
using Predicate = bool (__cdecl*)();
using Dispatch = void (__cdecl*)(const std::function<void()>&, const char*);
using Register = void (__cdecl*)(void*, int, int);

Create create{};
Find find{};
MaterialRelease release_material{};
Predicate is_active{}, in_render{};
Dispatch dispatch{};
Register register_callback{};
std::uintptr_t backend_base{}, vista_base{};
// The engine's registry borrows this object for the process lifetime; the DLL
// is pinned before registration. No host-owned object is patched.
std::array<std::uintptr_t, 11> callback_table{};
struct Observer { std::uintptr_t* table{}; } observer;

std::atomic<int> state{};
std::atomic<std::uint64_t> wanted_epoch{};
std::atomic<bool> work{};
std::atomic<unsigned> upload_count{}, binding_count{}, verified_count{}, binding_error{};
bool resolved{}, dispatched{}; // Game thread only.

struct Surface { // Render thread only.
    std::uintptr_t owner{};
    ID3D11Texture2D* texture{};
    std::uintptr_t material{};
    std::uint64_t bound_epoch{};
    bool bound{}, dirty{};
};
std::array<Surface, surfaces> surface;
ID3D11Device* device{};
std::uint64_t frame_counter{};
std::mutex image_mutex;
std::array<std::vector<std::uint8_t>, surfaces> pending;       // Guarded by image_mutex.
std::array<bool, surfaces> pending_valid{};                    // Guarded by image_mutex.
std::array<std::vector<std::uint8_t>, surfaces> current;       // Render thread; swapped under image_mutex.

using GroundVideoProbe::read;
bool image_matches(const Image& expected, HMODULE& module) noexcept {
    module = GetModuleHandleW(expected.name);
    return module && GroundVideoProbe::version(module, expected.stamp, expected.size);
}
void release(Surface& s) noexcept {
    if (s.texture) s.texture->Release();
    s.texture = nullptr;
    LONG count{};
    if (s.owner && read(s.owner + target_count_offset, count) && count > 0) {
        auto* counter = reinterpret_cast<volatile LONG*>(s.owner + target_count_offset);
        if (InterlockedDecrement(counter) == 0) {
            std::uintptr_t table{}, function{};
            if (read(s.owner, table) && read(table + 15 * sizeof(void*), function) && function == backend_base + target_release_rva)
                reinterpret_cast<Delete>(function)(reinterpret_cast<void*>(s.owner));
        }
    }
    s = {};
}
void release_all() noexcept {
    for (auto& s : surface) release(s);
    device = nullptr;
}
bool compatible(ID3D11Texture2D* texture, ID3D11Device* gpu) noexcept {
    D3D11_TEXTURE2D_DESC d{};
    texture->GetDesc(&d);
    ID3D11Device* actual{};
    texture->GetDevice(&actual);
    const bool same = actual == gpu;
    if (actual) actual->Release();
    return same && d.Width == side && d.Height == side && d.MipLevels == 1 && d.ArraySize == 1
        && d.Format == DXGI_FORMAT_R8G8B8A8_UNORM && d.Usage == D3D11_USAGE_DEFAULT && d.SampleDesc.Count == 1
        && (d.BindFlags & D3D11_BIND_SHADER_RESOURCE);
}
// Takes one counted engine reference in `owner` and resolves its D3D texture.
bool adopt(Surface& s, std::uintptr_t owner, ID3D11Device* gpu) noexcept {
    s.owner = owner;
    std::uintptr_t table{}, getter{}, releaser{}, resource{};
    if (!owner || !read(owner, table)
        || (table != backend_base + target_vtable_rva && table != backend_base + texture_vtable_rva)
        || !read(table + 2 * sizeof(void*), getter) || getter != backend_base + target_resource_rva
        || !read(table + 15 * sizeof(void*), releaser) || releaser != backend_base + target_release_rva
        || !read(owner + target_resource_offset, resource) || !resource) return false;
    if (FAILED(reinterpret_cast<ID3D11Resource*>(resource)->QueryInterface(__uuidof(ID3D11Texture2D),
            reinterpret_cast<void**>(&s.texture))) || !s.texture) { s.texture = nullptr; return false; }
    return compatible(s.texture, gpu);
}
// An earlier owner of this process (previous mission) may have left the named
// target registered; reuse it instead of creating a second one of that name.
bool create_surface(Surface& s, unsigned index, const GroundVideoProbe::Backend& access) {
    std::uintptr_t owner{};
    access.target(reinterpret_cast<void*>(access.object), &owner, texture_names[index]);
    if (!owner) {
        Descriptor descriptor;
        descriptor.name = texture_names[index];
        create(reinterpret_cast<void*>(access.object), &owner, &descriptor, "F22 SAR");
    }
    return adopt(s, owner, access.device);
}
struct Unpredicated { // Scoped preservation of borrowed host predication.
    ID3D11DeviceContext* context; ID3D11Predicate* predicate{}; BOOL value{};
    explicit Unpredicated(ID3D11DeviceContext* c) noexcept : context(c) {
        context->GetPredication(&predicate, &value); context->SetPredication(nullptr, FALSE);
    }
    ~Unpredicated() { context->SetPredication(predicate, value); if (predicate) predicate->Release(); }
    Unpredicated(const Unpredicated&) = delete;
    Unpredicated& operator=(const Unpredicated&) = delete;
};
void upload(Surface& s, unsigned index, ID3D11DeviceContext* context) {
    static const std::vector<std::uint8_t> black(image_bytes, 0); // Once, at first creation.
    const auto& pixels = current[index].size() == image_bytes ? current[index] : black;
    const Unpredicated scope(context);
    context->UpdateSubresource(s.texture, 0, nullptr, pixels.data(), side * 4, 0);
    s.dirty = false;
    upload_count.fetch_add(1, std::memory_order_relaxed);
}
// Points one cockpit material at its texture. The material reference is
// temporary and released in the same call; only its address is remembered, to
// notice a rebuilt cockpit.
bool bind_material(Surface& s, unsigned index, std::uint64_t epoch) {
    SmallString name;
    std::memcpy(name.text.data(), material_names[index], 7);
    name.size = 7;
    struct Reference {
        std::uintptr_t pointer{};
        ~Reference() { if (pointer) release_material(&pointer, &pointer); }
    } reference;
    find(&reference.pointer, &name);
    const std::uintptr_t pointer = reference.pointer;
    if (!pointer) { binding_error = 1; s.bound = false; return false; }
    std::uintptr_t table{}, getter{}, custom_table{}, setter{};
    if (!read(pointer, table) || !read(table + 3 * sizeof(void*), getter)
        || !read(pointer + material_custom_offset, custom_table) || !read(custom_table + 10 * sizeof(void*), setter)) {
        binding_error = 2; s.bound = false; return false;
    }
    if (getter != vista_base + material_interface_rva || custom_table != vista_base + material_custom_table_rva
        || setter != vista_base + material_setter_rva) { binding_error = 3; s.bound = false; return false; }
    const std::uintptr_t custom = pointer + material_custom_offset;
    if (!s.bound || s.material != pointer || s.bound_epoch != epoch) {
        reinterpret_cast<Bind>(setter)(reinterpret_cast<void*>(custom), 0, texture_names[index]);
        s.bound = true; s.material = pointer; s.bound_epoch = epoch;
        binding_count.fetch_add(1, std::memory_order_relaxed);
    }
    return true;
}
// Diagnostic only: an initialised material lists our texture owner (hidden
// materials load lazily, so this lags the binding until the page is shown).
bool material_verified(const Surface& s) noexcept {
    if (!s.bound || !s.material) return false;
    const std::uintptr_t custom = s.material + material_custom_offset;
    std::uintptr_t begin{}, end{}, actual{};
    return read(custom + 72, begin) && read(custom + 80, end) && end >= begin && end - begin >= 24 && end - begin <= 24 * 16
        && read(begin + 8, actual) && actual == s.owner;
}
void service(bool periodic) {
    GroundVideoProbe::Backend access;
    if (GroundVideoProbe::acquire(access)) return;
    GroundVideoProbe::ContextLock lock;
    if (!GroundVideoProbe::enter(access, lock)) return;
    if (access.context->GetType() != D3D11_DEVICE_CONTEXT_IMMEDIATE) return;
    const bool replaced = device && device != access.device;
    if (replaced) release_all();
    if (!device) {
        for (unsigned i = 0; i < surfaces; ++i) {
            if (!create_surface(surface[i], i, access)) {
                const bool created = surface[i].owner != 0;
                release_all();
                state = replaced ? 20 : created ? 17 : 16;
                return;
            }
            surface[i].dirty = true;
        }
        device = access.device;
    }
    {
        std::unique_lock<std::mutex> hold(image_mutex, std::try_to_lock);
        if (hold.owns_lock())
            for (unsigned i = 0; i < surfaces; ++i) if (pending_valid[i]) {
                std::swap(current[i], pending[i]); // The old buffer is freed by the next submit().
                pending_valid[i] = false; surface[i].dirty = true;
            }
    }
    bool remaining = false;
    for (unsigned i = 0; i < surfaces; ++i) if (surface[i].dirty) upload(surface[i], i, access.context);
    const auto epoch = wanted_epoch.load(std::memory_order_acquire);
    bool all = epoch != 0;
    unsigned checked = 0;
    if (epoch) for (unsigned i = 0; i < surfaces; ++i) {
        auto& s = surface[i];
        if (periodic || !s.bound || s.bound_epoch != epoch) all = bind_material(s, i, epoch) && all;
        else all = all && s.bound;
        if (periodic && material_verified(s)) ++checked;
    }
    if (periodic) verified_count = checked;
    {
        std::lock_guard<std::mutex> hold(image_mutex);
        for (bool waiting : pending_valid) remaining = remaining || waiting;
    }
    state = all ? 3 : 2;
    if (all && !remaining) work.store(false, std::memory_order_release);
}
void __fastcall begin_frame(void*) noexcept {
    const int current_state = state.load(std::memory_order_acquire);
    if (current_state != 2 && current_state != 3) return;
    ++frame_counter;
    // Idle cost: one atomic load. Materials are re-checked once a second or so.
    const bool periodic = frame_counter % 64 == 0;
    if (!periodic && (!work.load(std::memory_order_acquire) || (current_state == 2 && frame_counter % 8))) return;
    if (!is_active() || !in_render()) return;
    try { service(periodic); } catch (...) { state = 21; }
}
void __fastcall renderer_shutdown(void*) noexcept {
    // Module addresses and the borrowed registry are not qualified across a
    // renderer reinitialisation: stop until the process restarts.
    release_all();
    state = 19;
}
void install_on_render_thread() noexcept {
    if (!is_active() || !in_render()) { state = 15; return; }
    try {
        register_callback(&observer, event_shutdown, -1);
        register_callback(&observer, event_begin_frame, -1);
        work = true;
        state = 2;
    } catch (...) { state = 21; }
}
bool resolve_callback_table(HMODULE graphics) noexcept {
    const auto base = reinterpret_cast<std::uintptr_t>(graphics);
    if (!read(base + callback_table_rva, callback_table.data(), sizeof(callback_table))) return false;
    if (callback_table[0] != base + callback_rtti_rva || callback_table[1] != base + callback_destructor_rva) return false;
    for (unsigned slot = 2; slot < callback_table.size(); ++slot)
        if (callback_table[slot] != base + callback_noop_rva) return false;
    callback_table[1 + slot_shutdown] = reinterpret_cast<std::uintptr_t>(&renderer_shutdown);
    callback_table[1 + slot_begin_frame] = reinterpret_cast<std::uintptr_t>(&begin_frame);
    observer.table = callback_table.data() + 1;
    return true;
}
// 0 on success, else the status code.
int resolve() noexcept {
    std::array<HMODULE, profile.size()> modules{};
    for (const auto& image : profile) if (!GetModuleHandleW(image.name)) return 10;
    for (std::size_t i = 0; i < profile.size(); ++i) if (!image_matches(profile[i], modules[i])) return 11;
    const auto core = modules[0], graphics = modules[1], backend = modules[2], vista = modules[4], cockpit = modules[5];
    is_active = reinterpret_cast<Predicate>(GetProcAddress(core, "?isActive@RenderingThread@ed@@YA_NXZ"));
    in_render = reinterpret_cast<Predicate>(GetProcAddress(core, "?inRenderThread@RenderingThread@ed@@YA_NXZ"));
    dispatch = reinterpret_cast<Dispatch>(GetProcAddress(core,
        "?callFunction@RenderingThread@ed@@YAXAEBV?$function@$$A6AXXZ@std@@PEBD@Z"));
    register_callback = reinterpret_cast<Register>(GetProcAddress(graphics,
        "?registerRendererCallback@Graphics@@YAXPEAVRendererCallback@1@W4RendererCallbackEvent@1@H@Z"));
    create = reinterpret_cast<Create>(GetProcAddress(backend,
        "?createRenderTarget@DX11Renderer@RenderAPI@@UEAA?AV?$Ptr@UITexture@RenderAPI@@UDeleter@12@@ed@@AEBUTextureDescBackend@2@PEBD@Z"));
    find = reinterpret_cast<Find>(GetProcAddress(cockpit,
        "?find_material@ccDrawable@cockpit@@SA?AVMaterialPtr@Graphics@@AEBV?$basic_string@D@ed@@@Z"));
    release_material = reinterpret_cast<MaterialRelease>(GetProcAddress(vista,
        "?release@MaterialPtr@Graphics@@AEAAXAEAPEAVMaterial@2@@Z"));
    backend_base = reinterpret_cast<std::uintptr_t>(backend);
    vista_base = reinterpret_cast<std::uintptr_t>(vista);
    if (!is_active || !in_render || !dispatch || !register_callback || !create || !find || !release_material) return 12;
    if (!resolve_callback_table(graphics)) return 13;
    return 0;
}
}

int status() noexcept { return state.load(std::memory_order_acquire); }
bool ready() noexcept { return state.load(std::memory_order_acquire) == 3; }
unsigned uploads() noexcept { return upload_count.load(); }
unsigned bindings() noexcept { return binding_count.load(); }
unsigned verified() noexcept { return verified_count.load(); }
unsigned binding_failure() noexcept { return binding_error.load(); }

void update(std::uint64_t cockpit_epoch) noexcept {
    if (wanted_epoch.exchange(cockpit_epoch, std::memory_order_acq_rel) != cockpit_epoch)
        work.store(true, std::memory_order_release); // Rebuilt cockpit: bind its materials.
    if (dispatched) return;
    if (!resolved) {
        const int current_state = state.load();
        if (current_state != 0 && current_state != 10) return; // Latched refusal.
        const int refusal = resolve();
        if (refusal) { state = refusal; return; }
        resolved = true;
        state = 1;
    }
    if (!is_active()) return; // Render thread not running yet: retry next update.
    HMODULE pin{};
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
            reinterpret_cast<LPCWSTR>(&install_on_render_thread), &pin)) { state = 14; dispatched = true; return; }
    dispatched = true;
    try {
        const std::function<void()> job = &install_on_render_thread;
        dispatch(job, "F22 stored ground-map surfaces");
    } catch (...) { state = 21; }
}
bool submit(unsigned slot, std::vector<std::uint8_t>&& rgba) noexcept {
    if (slot >= surfaces || rgba.size() != image_bytes) return false;
    {
        std::lock_guard<std::mutex> hold(image_mutex);
        pending[slot] = std::move(rgba);
        pending_valid[slot] = true;
    }
    work.store(true, std::memory_order_release);
    return true;
}
}
