// GPL-3.0-or-later. Version-gated native texture/material adapter. No swap-chain hook.
#include "SarGraphics.h"
#include "SarD3DState.h"
#include <Windows.h>
#include <d3d11.h>
#include <array>
#include <atomic>
#include <cstring>

namespace SarGraphics {
namespace {
constexpr unsigned side = 256;
constexpr std::array<const char*, 2> names{"F22_SAR_IMAGE_0", "F22_SAR_IMAGE_1"};
struct Descriptor {
    unsigned width = side, height = side, depth = 1, mips = 1, format = 21;
    unsigned unknown20{}, unknown24{}, usage{}, type = 1, flags = 1, msaa{}, padding{};
    const char* name{};
};
static_assert(sizeof(Descriptor) == 56 && offsetof(Descriptor, name) == 48);
struct SmallString {
    std::array<char, 16> text{};
    std::uint64_t size{}, capacity = 15;
};
static_assert(sizeof(SmallString) == 32);
using Create = void*(__fastcall*)(void*, std::uintptr_t*, const Descriptor*, const char*);
using Find = void*(__fastcall*)(std::uintptr_t*, const SmallString*);
using MaterialRelease = void(__fastcall*)(std::uintptr_t*, std::uintptr_t*);
using Bind = void(__fastcall*)(void*, int, const char*);
using Interface = void*(__fastcall*)(void*);
using Resource = ID3D11Resource*(__fastcall*)(void*);
using Delete = void(__fastcall*)(void*);
Create create{};
Find find{};
MaterialRelease release_material{};
Bind bind{};
std::uintptr_t resource_getter{}, backend_base{}, binding_proxy{};
std::atomic<bool> wanted{};
std::atomic<std::uint64_t> wanted_epoch{};
std::atomic<int> state{};
std::atomic<unsigned> upload_count{}, binding_count{};
std::atomic<unsigned> binding_error{};
std::atomic<std::uintptr_t> binding_address{};
std::array<std::array<std::uint32_t, side * side>, 2> calibration;
bool prepared{}; // Simulation owner only; published before wanted=true.
struct Surface {
    std::uintptr_t owner{};
    ID3D11Texture2D* texture{};
    bool bound{}, verified{};
};
std::array<Surface, 2> surfaces; // Frame owner only, retired before backend shutdown.
std::uintptr_t device_identity{};
std::uint64_t material_epoch{};

bool read(std::uintptr_t address, void* out, std::size_t bytes) noexcept {
    MEMORY_BASIC_INFORMATION m{};
    if (!address || !VirtualQuery(reinterpret_cast<void*>(address), &m, sizeof(m))) return false;
    const auto base = reinterpret_cast<std::uintptr_t>(m.BaseAddress);
    if (m.State != MEM_COMMIT || (m.Protect & (PAGE_GUARD | PAGE_NOACCESS))
        || address < base || bytes > m.RegionSize || address - base > m.RegionSize - bytes) return false;
    std::memcpy(out, reinterpret_cast<const void*>(address), bytes);
    return true;
}
template<class T> bool read(std::uintptr_t address, T& out) noexcept {
    return read(address, &out, sizeof(out));
}
bool cockpit_profile(HMODULE module) noexcept {
    IMAGE_DOS_HEADER dos{};
    IMAGE_NT_HEADERS64 pe{};
    const auto base = reinterpret_cast<std::uintptr_t>(module);
    return read(base, dos) && dos.e_magic == IMAGE_DOS_SIGNATURE
        && dos.e_lfanew > 0 && dos.e_lfanew < 1048576
        && read(base + static_cast<unsigned>(dos.e_lfanew), pe)
        && pe.Signature == IMAGE_NT_SIGNATURE && pe.FileHeader.TimeDateStamp == 0x6adbad09
        && pe.OptionalHeader.SizeOfImage == 0x68e000;
}
bool resolve() noexcept {
    const auto cockpit = GetModuleHandleW(L"CockpitBase.dll");
    const auto vista = GetModuleHandleW(L"GraphicsVista.dll");
    const auto backend = GetModuleHandleW(L"dx11backend.dll");
    if (!cockpit || !vista || !backend || !cockpit_profile(cockpit)) return false;
    create = reinterpret_cast<Create>(GetProcAddress(backend,
        "?createRenderTarget@DX11Renderer@RenderAPI@@UEAA?AV?$Ptr@UITexture@RenderAPI@@UDeleter@12@@ed@@AEBUTextureDescBackend@2@PEBD@Z"));
    find = reinterpret_cast<Find>(GetProcAddress(cockpit,
        "?find_material@ccDrawable@cockpit@@SA?AVMaterialPtr@Graphics@@AEBV?$basic_string@D@ed@@@Z"));
    release_material = reinterpret_cast<MaterialRelease>(GetProcAddress(vista,
        "?release@MaterialPtr@Graphics@@AEAAXAEAPEAVMaterial@2@@Z"));
    bind = reinterpret_cast<Bind>(GetProcAddress(vista,
        "?SetRenderTexture@CustomMaterial_Impl@Graphics@@UEAAXHPEBD@Z"));
    backend_base = reinterpret_cast<std::uintptr_t>(backend);
    binding_proxy = reinterpret_cast<std::uintptr_t>(vista) + 0x164a0;
    resource_getter = backend_base + 0x47c00;
    return create && find && release_material && bind;
}
void release(Surface& surface) noexcept {
    if (surface.texture) surface.texture->Release();
    surface.texture = nullptr;
    if (surface.owner) {
        auto* counter = reinterpret_cast<volatile LONG*>(surface.owner + 8);
        if (InterlockedDecrement(counter) == 0) {
            std::uintptr_t table{}, function{};
            if (read(surface.owner, table) && read(table + 120, function)
                && function >= backend_base && function < backend_base + 0x199000)
                reinterpret_cast<Delete>(function)(reinterpret_cast<void*>(surface.owner));
        }
    }
    surface.owner = 0;
    surface.bound = surface.verified = false;
}
bool compatible_texture(const Surface& surface, ID3D11Device* device) noexcept {
    D3D11_TEXTURE2D_DESC d{};
    surface.texture->GetDesc(&d);
    ID3D11Device* actual{};
    surface.texture->GetDevice(&actual);
    const bool same = actual == device;
    if (actual) actual->Release();
    return same && d.Width == side && d.Height == side && d.MipLevels == 1 && d.ArraySize == 1
        && d.Format == DXGI_FORMAT_R8G8B8A8_UNORM && d.Usage == D3D11_USAGE_DEFAULT
        && d.SampleDesc.Count == 1 && (d.BindFlags & D3D11_BIND_SHADER_RESOURCE);
}
bool texture(Surface& surface, unsigned index, std::uintptr_t renderer, ID3D11Device* device) {
    Descriptor descriptor;
    descriptor.name = names[index];
    create(reinterpret_cast<void*>(renderer), &surface.owner, &descriptor, "F22 SAR");
    std::uintptr_t table{}, getter{};
    if (!surface.owner || !read(surface.owner, table) || !read(table + 16, getter)
        || getter != resource_getter) return false;
    auto* resource = reinterpret_cast<Resource>(getter)(reinterpret_cast<void*>(surface.owner));
    if (!resource || FAILED(resource->QueryInterface(__uuidof(ID3D11Texture2D),
        reinterpret_cast<void**>(&surface.texture)))) return false;
    return compatible_texture(surface, device);
}
bool material_interface(std::uintptr_t pointer, void*& custom, Bind& method) {
    std::uintptr_t table{}, getter{}, custom_table{}, setter{};
    if (!pointer) { binding_error.store(1); return false; }
    if (!read(pointer, table) || !read(table + 24, getter)) { binding_error.store(2); return false; }
    binding_address.store(getter);
    custom = reinterpret_cast<Interface>(getter)(reinterpret_cast<void*>(pointer));
    if (!custom) { binding_error.store(3); return false; }
    if (!read(reinterpret_cast<std::uintptr_t>(custom), custom_table)
        || !read(custom_table + 80, setter)) { binding_error.store(4); return false; }
    binding_address.store(setter);
    if (setter != reinterpret_cast<std::uintptr_t>(bind) && setter != binding_proxy) {
        binding_error.store(5); return false;
    }
    method = reinterpret_cast<Bind>(setter);
    return true;
}
bool material(Surface& surface, unsigned index) {
    if (!surface.owner) return false;
    SmallString name;
    std::memcpy(name.text.data(), index == 0 ? "F22SAR0" : "F22SAR1", 8);
    name.size = 7;
    struct Reference {
        std::uintptr_t pointer{};
        ~Reference() { if (pointer) release_material(&pointer, &pointer); }
    } reference;
    find(&reference.pointer, &name);
    void* custom{};
    Bind method{};
    if (!material_interface(reference.pointer, custom, method)) return false;
    if (!surface.bound) {
        method(custom, 0, names[index]);
        surface.bound = true;
        binding_count.fetch_add(1);
    }
    std::uintptr_t begin{}, end{}, actual{};
    const auto address = reinterpret_cast<std::uintptr_t>(custom);
    surface.verified = read(address + 72, begin) && read(address + 80, end)
        && end >= begin && end - begin >= 24 && end - begin <= 24 * 16
        && read(begin + 8, actual) && actual == surface.owner;
    return true;
}
bool initialize_surfaces(std::uintptr_t renderer, ID3D11Device* gpu, ID3D11DeviceContext* immediate) {
    if (device_identity) return true;
    state.store(1);
    const SarD3DState::Unpredicated unpredicated(immediate);
    for (unsigned bank = 0; bank < surfaces.size(); ++bank) {
        if (!texture(surfaces[bank], bank, renderer, gpu)) {
            shutdown();
            state.store(6);
            return false;
        }
        immediate->UpdateSubresource(surfaces[bank].texture, 0, nullptr,
            calibration[bank].data(), side * sizeof(std::uint32_t), 0);
        upload_count.fetch_add(1);
    }
    device_identity = reinterpret_cast<std::uintptr_t>(gpu);
    return true;
}
bool bind_materials() {
    const auto epoch = wanted_epoch.load();
    if (material_epoch == epoch && surfaces[0].verified && surfaces[1].verified) return true;
    if (material_epoch != epoch) {
        for (auto& surface : surfaces) surface.bound = surface.verified = false;
    }
    for (unsigned bank = 0; bank < surfaces.size(); ++bank) {
        if (!material(surfaces[bank], bank)) { state.store(7); return false; }
    }
    material_epoch = epoch;
    return true;
}
void pattern() noexcept {
    for (unsigned bank = 0; bank < 2; ++bank) {
        for (unsigned y = 0; y < side; ++y) {
            for (unsigned x = 0; x < side; ++x) {
                const bool edge = x < 4 || y < 4 || x >= side - 4 || y >= side - 4;
                const unsigned red = edge ? 255 : (bank ? y : x);
                const unsigned green = edge ? 255 : (x < 48 && y < 80 ? 255 : y);
                const unsigned blue = edge ? 255 : (bank ? x : 32);
                calibration[bank][y * side + x] = 0xff000000u | (blue << 16) | (green << 8) | red;
            }
        }
    }
}
}

void request_calibration(bool enabled, std::uint64_t epoch) noexcept {
    wanted_epoch.store(epoch);
    if (enabled && !prepared) {
        if (!resolve()) { state.store(4); return; }
        pattern();
        prepared = true;
    }
    wanted.store(enabled, std::memory_order_release);
}
bool requested() noexcept { return wanted.load(std::memory_order_acquire); }
void begin_frame(std::uintptr_t renderer, std::uintptr_t device, std::uintptr_t context) noexcept {
    if (!wanted.load(std::memory_order_acquire) || state.load() >= 4) return;
    if (!renderer || !device || !context) { state.store(5); return; }
    auto* gpu = reinterpret_cast<ID3D11Device*>(device);
    auto* immediate = reinterpret_cast<ID3D11DeviceContext*>(context);
    if (immediate->GetType() != D3D11_DEVICE_CONTEXT_IMMEDIATE) { state.store(5); return; }
    try {
        if (device_identity && device_identity != device) {
            shutdown();
            state.store(5);
            return;
        }
        if (!initialize_surfaces(renderer, gpu, immediate) || !bind_materials()) return;
        state.store(surfaces[0].verified && surfaces[1].verified ? 3 : 2);
    } catch (...) { state.store(8); }
}
void shutdown() noexcept {
    for (auto& surface : surfaces) release(surface);
    device_identity = 0;
    material_epoch = 0;
    state.store(0);
}
int status() noexcept { return state.load(); }
unsigned uploads() noexcept { return upload_count.load(); }
unsigned bindings() noexcept { return binding_count.load(); }
unsigned binding_failure() noexcept { return binding_error.load(); }
std::uintptr_t binding_function() noexcept { return binding_address.load(); }
}
