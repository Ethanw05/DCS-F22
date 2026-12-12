// GPL-3.0-or-later. Host-memory access and DCS build qualification shared by the
// native providers (NativeIRST, NativeIFF, NativeContactIdentity). Supporting a
// new DCS build starts with one entry in `builds` here.
#pragma once
#include <Windows.h>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <type_traits>

namespace NativeHostAccess {
// DCS model clock (World.dll wTime::GetModelTime), bound once per loaded World
// module. Shared so a consumer does not depend on another provider's update order.
inline bool model_time(double &seconds) noexcept {
    using Clock = double(__cdecl *)();
    static HMODULE bound{};
    static Clock clock{};
    const auto world = GetModuleHandleW(L"World.dll");
    if (world != bound) {
        bound = world;
        clock = world ? reinterpret_cast<Clock>(GetProcAddress(world, "?GetModelTime@wTime@@SANXZ")) : nullptr;
    }
    if (!clock)
        return false;
    seconds = clock();
    return std::isfinite(seconds);
}
inline bool readable(const void *pointer, std::size_t bytes) noexcept {
    MEMORY_BASIC_INFORMATION info{};
    if (!pointer || !VirtualQuery(pointer, &info, sizeof(info)))
        return false;
    if (info.State != MEM_COMMIT || (info.Protect & (PAGE_GUARD | PAGE_NOACCESS)))
        return false;
    const auto address = reinterpret_cast<std::uintptr_t>(pointer);
    const auto base = reinterpret_cast<std::uintptr_t>(info.BaseAddress);
    return bytes <= info.RegionSize && address >= base && address - base <= info.RegionSize - bytes;
}
inline int native_fault(unsigned code) noexcept {
    return code == EXCEPTION_ACCESS_VIOLATION || code == EXCEPTION_IN_PAGE_ERROR ||
                   code == EXCEPTION_ILLEGAL_INSTRUCTION
               ? EXCEPTION_EXECUTE_HANDLER
               : EXCEPTION_CONTINUE_SEARCH;
}
// Checked copy; a page released between the check and the copy is caught.
template <class T> bool read(const void *source, T &out) noexcept {
    static_assert(std::is_trivially_copyable_v<T>);
    if (!readable(source, sizeof(T)))
        return false;
    __try {
        std::memcpy(&out, source, sizeof(T));
        return true;
    } __except (native_fault(GetExceptionCode())) {
        return false;
    }
}
template <class F> F method(void *object, std::size_t slot) noexcept {
    void **table{};
    void *address{};
    if (!read(object, table) || !table || !read(table + slot, address))
        return nullptr;
    return reinterpret_cast<F>(address);
}
// Checked PE header read: link timestamp and image size of a loaded x64 module.
inline bool image_identity(HMODULE module, DWORD &stamp, DWORD &size) noexcept {
    IMAGE_DOS_HEADER dos{};
    if (!module || !read(module, dos) || dos.e_magic != IMAGE_DOS_SIGNATURE || dos.e_lfanew < 0 ||
        dos.e_lfanew > 1048576)
        return false;
    IMAGE_NT_HEADERS64 pe{};
    const auto header = reinterpret_cast<const std::byte *>(module) + dos.e_lfanew;
    if (!read(header, pe) || pe.Signature != IMAGE_NT_SIGNATURE || pe.FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64)
        return false;
    stamp = pe.FileHeader.TimeDateStamp;
    size = pe.OptionalHeader.SizeOfImage;
    return true;
}
inline bool image_profile(HMODULE module, DWORD stamp, DWORD size) noexcept {
    DWORD actual_stamp{}, actual_size{};
    return image_identity(module, actual_stamp, actual_size) && actual_stamp == stamp && actual_size == size;
}
// Weapons-side module set (CockpitBase / Weapons / WeaponsBase / World) used by the
// native weapon adapters (NativeGunSight, NativeSidewinder, NativeAGWeapons).
struct WeaponBuild {
    DWORD cockpit_stamp, cockpit_size, weapons_stamp, weapons_size, weapons_base_stamp, weapons_base_size,
        world_stamp;
};
inline constexpr WeaponBuild weapon_builds[]{
    {0x6ac12468, 0x59a000, 0x6ac12438, 0x21f000, 0x6aae1e3b, 0xeb000, 0x6aae1d9b},  // legacy
    {0x6adbad09, 0x68e000, 0x6ad66192, 0x277000, 0x6ad65ebe, 0x10b000, 0x6acb804e}, // current
    {0x6afec04f, 0x68e000, 0x6af40b68, 0x277000, 0x6af408e7, 0x10b000, 0x6ae72056}, // November
    {0x6b127d35, 0x68e000, 0x6b127be7, 0x277000, 0x6b127bab, 0x10b000, 0x6b127b25}, // 2.9.33.31054
};
// weapon_builds from this index on pair the cockpit only with its own Weapons/WeaponsBase.
inline constexpr std::size_t paired_weapon_build = 2;
// Cockpit device id of the native weapon system (devices.lua WEAPON_NATIVE).
inline constexpr unsigned weapon_native_device = 15;
// CockpitBase.dll / WorldGeneral.dll / World.dll image stamps and sizes.
struct Build {
    DWORD cockpit_stamp, cockpit_size, general_stamp, general_size, world_stamp, world_size;
    bool matches(HMODULE cockpit, HMODULE general, HMODULE world) const noexcept {
        return image_profile(cockpit, cockpit_stamp, cockpit_size) &&
               image_profile(general, general_stamp, general_size) && image_profile(world, world_stamp, world_size);
    }
};
// Only NativeContactIdentity still accepts this older build.
inline constexpr Build legacy_build{0x6ac12468, 0x59a000, 0x6ac122f4, 0x125b000, 0x6aae1d9b, 0x14000};
// Per-build offsets/signatures in each provider are indexed in this order.
inline constexpr Build builds[]{
    {0x6adbad09, 0x68e000, 0x6adbace0, 0x127b000, 0x6acb804e, 0x14000},
    {0x6afec04f, 0x68e000, 0x6af75e2c, 0x128d000, 0x6ae72056, 0x14000},
    {0x6b127d35, 0x68e000, 0x6b187974, 0x1266000, 0x6b127b25, 0x14000}, // 2.9.33.31054
};
inline constexpr std::size_t build_count = sizeof(builds) / sizeof(builds[0]);
// Index into `builds`, or build_count when the loaded modules are not qualified.
inline std::size_t build_index(HMODULE cockpit, HMODULE general, HMODULE world) noexcept {
    for (std::size_t i = 0; i < build_count; ++i)
        if (builds[i].matches(cockpit, general, world))
            return i;
    return build_count;
}
// Ownship MovingObject from the cockpit aircraft (IwoLA vtable slot 40).
inline void *own_object(void *aircraft) noexcept {
    using Own = void *(__fastcall *)(void *);
    const auto own = aircraft ? method<Own>(aircraft, 40) : nullptr;
    return own ? own(aircraft) : nullptr;
}
// World object ID stored at +28 in a MovingObject.
inline bool object_id(const void *object, unsigned &id) noexcept {
    return object && read(static_cast<const std::byte *>(object) + 28, id) && id;
}
} // namespace NativeHostAccess
