// GPL-3.0-or-later. COM-specific current-host facts, qualified through IDA MCP.
// Updating a navigation profile must not silently admit a new radio private
// ABI.
#pragma once
#include <cstddef>
#include <cstdint>
namespace RaptorRadioHost {
inline constexpr std::uint32_t cockpit_timestamp = 0x6adbad09;
inline constexpr std::uint32_t cockpit_image_size = 0x68e000;
inline constexpr std::uint32_t radio_timestamp = 0x6ad874c1;
inline constexpr std::uint32_t radio_image_size = 0x153000;
inline constexpr std::uint32_t inter_timestamp = 0x6acb804f;
inline constexpr std::uint32_t inter_image_size = 0xe38000;
// ICommandDialogsPanel::setCommunicatorId, called at CockpitBase 0x3e2e99.
inline constexpr std::size_t menu_radio_slot = 0x48;
inline constexpr std::size_t electrical_offset = 184;
inline constexpr std::size_t intercom_link_offset = 160;
inline constexpr std::size_t message_refcount_offset = 8;
inline constexpr std::size_t message_deleter_rva = 0x41670;
} // namespace RaptorRadioHost
