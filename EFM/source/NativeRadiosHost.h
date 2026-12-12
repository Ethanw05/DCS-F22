// GPL-3.0-or-later. COM bindings inspected on DCS 2.9.31.29434, 2.9.32.30490 and 2.9.33.31054.
#pragma once
#include "NativeHostAccess.h"
#include <cstddef>
#include <cstdint>
#include <iterator>
namespace RaptorRadioHost {
// Indexed like NativeHostAccess::builds, which owns the CockpitBase.dll stamp/size.
struct Profile {
    std::uint32_t radio_timestamp;
    std::uint32_t inter_timestamp;
    std::uint32_t inter_image_size;
    std::size_t message_deleter_rva;
};
inline constexpr Profile profiles[]{
    {0x6ad874c1, 0x6acb804f, 0xe38000, 0x41670},
    {0x6b044d33, 0x6ae7204e, 0xe44000, 0x3f4e0},
    {0x6b16b16f, 0x6b127b25, 0xe5b000, 0x3f4e0}, // 2.9.33.31054
};
static_assert(std::size(profiles) == NativeHostAccess::build_count);
inline constexpr std::uint32_t radio_image_size = 0x153000;
// Both hosts use the same command-dialog slot and radio subobject offsets.
inline constexpr std::size_t menu_radio_slot = 0x48;
inline constexpr std::size_t electrical_offset = 184;
inline constexpr std::size_t intercom_link_offset = 160;
inline constexpr std::size_t message_refcount_offset = 8;
} // namespace RaptorRadioHost
