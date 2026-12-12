// Windows x64 navigation ABI inspected on DCS 2.9.31.29434, 2.9.32.30490 and 2.9.33.31054.
#pragma once
#include <cstddef>
#include <cstdint>
#include <iterator>
#include <Windows.h>
#include "NativeHostAccess.h"

namespace RaptorNavigationHost {
static_assert(sizeof(void*) == 8, "Navigation private ABI requires Windows x64");
// CockpitBase.dll stamp/size come from NativeHostAccess::builds (same order).
inline constexpr std::uint32_t image_size = NativeHostAccess::builds[0].cockpit_size;
struct Profile {
    std::size_t malloc_iat_rva;
    std::size_t free_iat_rva;
};
inline constexpr Profile profiles[]{
    {0x538478, 0x538468},
    {0x5384a0, 0x538490},
    {0x5384a0, 0x538490},
};
static_assert(std::size(profiles) == NativeHostAccess::build_count);
static_assert(NativeHostAccess::builds[1].cockpit_size == image_size);
static_assert(NativeHostAccess::builds[2].cockpit_size == image_size);
// Cockpit device ids; source of truth is Cockpit/Scripts/devices.lua.
inline constexpr unsigned tacan_device = 23; // TACAN_NATIVE
inline constexpr unsigned ils_device = 24;   // ILS_NATIVE
inline constexpr unsigned power_device = 26; // NAV_POWER_NATIVE
inline constexpr std::size_t tacan_bytes = 2856;
inline constexpr std::size_t ils_bytes = 3352;
inline constexpr std::size_t electrical_probe_bytes = 5800;
inline constexpr std::size_t context_offset = 24;
inline constexpr std::size_t tacan_receiver_offset = 2064;
inline constexpr std::size_t ils_receiver_offset = 2048;

inline const Profile* select(const IMAGE_NT_HEADERS64& pe) noexcept {
    if (pe.Signature != IMAGE_NT_SIGNATURE ||
        pe.FileHeader.Machine != IMAGE_FILE_MACHINE_AMD64 ||
        pe.OptionalHeader.Magic != IMAGE_NT_OPTIONAL_HDR64_MAGIC)
        return nullptr;
    for (std::size_t i = 0; i < NativeHostAccess::build_count; ++i) {
        const auto& build = NativeHostAccess::builds[i];
        if (pe.FileHeader.TimeDateStamp == build.cockpit_stamp &&
            pe.OptionalHeader.SizeOfImage == build.cockpit_size)
            return &profiles[i];
    }
    return nullptr;
}
inline bool header_offset(LONG offset) noexcept {
    return offset >= static_cast<LONG>(sizeof(IMAGE_DOS_HEADER))
        && static_cast<std::size_t>(offset) <= image_size-sizeof(IMAGE_NT_HEADERS64);
}
} // namespace RaptorNavigationHost
