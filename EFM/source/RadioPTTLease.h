// GPL-3.0-or-later. Attempt ownership, never an on-air delivery assertion.
#pragma once
#include "RadioRequests.h"
namespace RadioPTT {
struct Identity {
  void *context{};
  std::array<void *, RadioRequests::count> radio{}, communicator{};
  std::array<int, RadioRequests::count> registry{{-1, -1, -1}};
  std::array<double, RadioRequests::count> generation{};
  double controller_generation{}, intercom_generation{};
  void *intercom{};
  // Same native objects, regardless of the cockpit request generations.
  bool same_native(const Identity &other) const noexcept {
    return context == other.context && radio == other.radio &&
           communicator == other.communicator && registry == other.registry &&
           intercom == other.intercom;
  }
  bool same(const Identity &other) const noexcept {
    return same_native(other) && generation == other.generation &&
           controller_generation == other.controller_generation &&
           intercom_generation == other.intercom_generation;
  }
  bool unique() const noexcept {
    for (unsigned i = 0; i < RadioRequests::count; ++i) {
      if (registry[i] < 0 || registry[i] >= 256)
        return false;
      for (unsigned j = 0; j < i; ++j)
        if (registry[i] == registry[j])
          return false;
    }
    return true;
  }
};
struct Lease {
  Identity identity{};
  int selected = -1;
  double sequence = -1;
  bool inhibit = true;
  void *message{};
  bool attempting = false;
  bool active() const noexcept { return selected >= 0; }
  bool release_needed(bool safe, bool down, int channel,
                      const Identity &current) const noexcept {
    return active() &&
           (!safe || !down || selected != channel || !identity.same(current));
  }
  bool start_needed(bool safe, bool down, double edge) noexcept {
    const bool start = safe && down && !inhibit && !active() && sequence >= 0 &&
                       edge != sequence;
    if (!safe)
      inhibit = true;
    else if (!down)
      inhibit = false;
    sequence = edge;
    return start;
  }
  void attempt(const Identity &owner, int channel) noexcept {
    identity = owner;
    selected = channel;
    message = nullptr;
    attempting = true;
  }
  void release() noexcept {
    selected = -1;
    message = nullptr;
    attempting = false;
  }
};
} // namespace RadioPTT
