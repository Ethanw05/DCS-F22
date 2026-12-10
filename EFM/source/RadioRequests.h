// GPL-3.0-or-later. Three clear AM channels; ranges are the selected game
// policy.
#pragma once
#include <array>
#include <cmath>
#include <cstdint>
namespace RadioRequests {
inline constexpr unsigned count = 3;
inline constexpr unsigned first_device = 31;
inline constexpr unsigned intercom_device = 34;
inline bool integer(double v, double lo, double hi) noexcept {
  return std::isfinite(v) && v >= lo && v <= hi && std::floor(v) == v;
}
inline bool flag(double v) noexcept { return v == 0 || v == 1; }
// Owner of the AM channel table. NativeRadios publishes it once per parameter
// context as F22_COM_LIMIT_*; CNI_Preload.lua reads it for COM_Controller and
// COM_UFC. COM_Radio_Config.lua runs before any publication, so it declares the
// same ranges from CNI_Preload's fallback copy.
struct Band { double minimum_hz, maximum_hz; };
inline constexpr std::array<Band, 2> am_bands{{{118000000, 151975000},
                                               {225000000, 399975000}}};
inline constexpr double channel_spacing_hz = 25000.;
inline bool frequency(double hz) noexcept {
  if (!std::isfinite(hz) || std::fmod(hz, channel_spacing_hz) != 0) return false;
  for (const auto &band : am_bands)
    if (hz >= band.minimum_hz && hz <= band.maximum_hz) return true;
  return false;
}
// DCS receiver accuracy policy (COM_Radio_Config.lua frequency_accuracy). This
// is simulator RF tolerance, not an authenticated F-22 oscillator specification.
inline constexpr double receiver_accuracy_hz = 1000.;
inline bool tuned_channel(double nominal, double physical) noexcept {
  return frequency(nominal) && std::isfinite(physical) &&
         std::abs(physical - nominal) <= receiver_accuracy_hz;
}
struct Radio {
  double hz{}, volume{}, on{}, generation{};
};
struct Request {
  double sequence{}, generation{}, time{}, selected{}, menu{}, ptt{},
      ptt_sequence{}, enabled{}, powered{};
  std::array<Radio, count> radio{};
  double intercom_generation{};
};
inline bool valid(const Request &r, double now) noexcept {
  if (!integer(r.sequence, 2, 4294967294.) || std::fmod(r.sequence, 2.) != 0 ||
      !integer(r.generation, 1, 4294967295.) || !std::isfinite(now) ||
      now < 0 || !std::isfinite(r.time) || r.time < 0 || now - r.time < -.01 ||
      now - r.time > .2 || !integer(r.selected, 1, count) ||
      !integer(r.menu, 0, 4294967295.) ||
      !integer(r.ptt_sequence, 0, 4294967295.) || !flag(r.ptt) ||
      r.enabled != 1 || !flag(r.powered) ||
      !integer(r.intercom_generation, 1, 4294967295.))
    return false;
  for (const auto &ch : r.radio) {
    if (!frequency(ch.hz) || !std::isfinite(ch.volume) || ch.volume < 0 ||
        ch.volume > 1 || !flag(ch.on) ||
        !integer(ch.generation, 1, 4294967295.))
      return false;
  }
  return true;
}
} // namespace RadioRequests
