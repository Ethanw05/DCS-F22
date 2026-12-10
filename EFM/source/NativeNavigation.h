// GPL-3.0-or-later.
#pragma once
class EDPARAM;
namespace NativeNavigation {
// Owner of the ILS channel rule: 108.10-111.95 MHz localizer channels at
// odd tenths, i.e. kHz % 200 is 100 or 150. NativeNavigation publishes it once
// per parameter context as F22_ILS_CHANNEL_*; CNI_Preload.lua reads it.
namespace IlsChannels {
constexpr int minimum_khz = 108100, maximum_khz = 111950, spacing_khz = 200;
constexpr int offset_khz[2] = {100, 150};
constexpr bool valid(int khz) {
  return khz >= minimum_khz && khz <= maximum_khz &&
         (khz % spacing_khz == offset_khz[0] || khz % spacing_khz == offset_khz[1]);
}
} // namespace IlsChannels
void reset();
void update(EDPARAM &);
} // namespace NativeNavigation
