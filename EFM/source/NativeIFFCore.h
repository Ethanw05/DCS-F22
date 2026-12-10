// GPL-3.0-or-later. Bounded native IFF query owner; no scene/coalition classifier.
#pragma once
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include "NumericChecks.h"

namespace NativeIFFCore {
inline constexpr std::size_t capacity = 64, queries_per_step = 4;
inline constexpr double step_seconds = .05, input_lease = .5, result_lease = 1.5;
inline constexpr double los_half_angle = .05235987755982989;
enum class Mode : unsigned { off, automatic, manual, los };
enum class Reason : unsigned { ready, unavailable, control, source, no_reply, cancelled };
struct Control {
    bool valid{}, power{}, responder{};
    Mode mode{};
    std::uint32_t request{}, context{}, physical_generation{};
    double stamp{}, started{}, expires{}, azimuth{}, elevation{};
    double physical_world_stamp = -100;
};
struct Candidate {
    std::uint32_t track{}, host{};
    double azimuth{}, elevation{}, observed{};
};
struct Frame {
    bool valid{};
    std::uint64_t generation{};
    double stamp{};
    std::size_t count{};
    std::array<Candidate, capacity> candidates{};
};
struct NativeReply { std::uint32_t status{}, suffix{}; };
static_assert(sizeof(NativeReply) == 8);
struct Row {
    std::uint32_t track{}, host{}, request{};
    std::uint64_t radar_generation{};
    double received{};
    NativeReply raw{};
    bool valid{}, friendly{};
};
struct Result {
    bool available{}, active{}, responder_applied{};
    Reason reason = Reason::unavailable;
    std::uint32_t context{}, request{}, physical_generation{};
    std::uint64_t radar_generation{};
    double stamp{};
    std::array<Row, capacity> rows{};
};
class Backend {
public:
    virtual ~Backend() = default;
    virtual bool ready() const noexcept = 0;
    virtual bool current() const noexcept = 0;
    virtual bool binding(const Candidate&, std::uint64_t generation) const noexcept = 0;
    virtual bool query(std::uint32_t target, NativeReply&) noexcept = 0;
    virtual bool responder(bool enabled) noexcept = 0;
};
inline bool finite(double value) noexcept { return Numeric::finite(value); }
inline bool fresh(double now, double stamp, double lease) noexcept {
    return finite(now) && now >= 0 && finite(stamp) && stamp >= 0
        && now - stamp >= -.05 && now - stamp <= lease;
}
inline bool valid_control(const Control& c, double now) noexcept {
    const auto mode = static_cast<unsigned>(c.mode);
    if (!c.valid || !c.context || !c.physical_generation || mode > 3) return false;
    return fresh(now, c.stamp, input_lease) && fresh(now, c.physical_world_stamp, .25)
        && finite(c.azimuth) && finite(c.elevation)
        && std::abs(c.azimuth) <= 3.141592653589793 && std::abs(c.elevation) <= 1.570796326794897;
}
inline bool requested(const Control& c, double now) noexcept {
    if (c.mode == Mode::off || !c.request || !fresh(now, c.started, 1e9)) return false;
    return c.mode == Mode::automatic || (finite(c.expires) && c.expires >= c.started
        && now <= c.expires && c.expires - c.started <= 8.000001);
}
inline bool valid_frame(const Frame& frame, double now) noexcept {
    return frame.valid && frame.generation && frame.count <= capacity
        && fresh(now, frame.stamp, input_lease);
}
inline bool in_scope(const Candidate& c, const Control& request, double now) noexcept {
    if (!c.track || !c.host || !fresh(now, c.observed, 1) || !finite(c.azimuth)
        || !finite(c.elevation)) return false;
    if (request.mode != Mode::los) return true;
    const double delta = std::remainder(c.azimuth - request.azimuth, 6.283185307179586);
    return std::abs(delta) <= los_half_angle
        && std::abs(c.elevation - request.elevation) <= los_half_angle;
}
class Service {
    Result result_{};
    double clock_ = -1, last_step_ = -1;
    std::size_t cursor_{};
    bool responder_known_{}, responder_value_{};
    void clear_rows() noexcept {
        result_.rows.fill({});
        cursor_ = 0;
        last_step_ = -1;
    }
    bool same_context(const Control& c, const Frame& frame, double now) const noexcept {
        return now >= clock_ && result_.context == c.context && result_.request == c.request
            && result_.physical_generation == c.physical_generation
            && result_.radar_generation == frame.generation;
    }
    void context(const Control& c, const Frame& frame) noexcept {
        result_.context = c.context;
        result_.request = c.request;
        result_.physical_generation = c.physical_generation;
        result_.radar_generation = frame.generation;
    }
    void expire(double now, Backend& backend) noexcept {
        for (auto& row : result_.rows) {
            if (!row.valid) continue;
            const Candidate identity{row.track, row.host, 0, 0, row.received};
            if (!fresh(now, row.received, result_lease)
                || !backend.binding(identity, row.radar_generation)) row = {};
        }
    }
    void retain(const Candidate& candidate, const Control& c, const Frame& frame,
                const NativeReply& reply, double now) noexcept {
        Row* selected = nullptr;
        for (auto& row : result_.rows) {
            if (row.valid && row.track == candidate.track) { selected = &row; break; }
            if (!row.valid && !selected) selected = &row;
        }
        if (!selected) {
            // Full table: replace the oldest reply (independent of the scan cursor).
            selected = &result_.rows[0];
            for (auto& row : result_.rows) if (row.received < selected->received) selected = &row;
        }
        *selected = {candidate.track, candidate.host, c.request, frame.generation,
            now, reply, true, reply.status == 1};
    }
    bool query_one(const Candidate& candidate, const Control& c, const Frame& frame,
                   Backend& backend, double now) noexcept {
        NativeReply reply{};
        if (!backend.query(candidate.host, reply)) {
            if (!backend.current()) { reset(Reason::unavailable); return false; }
            return true;
        }
        if (!backend.current()) { reset(Reason::unavailable); return false; }
        if (reply.status > 3 || reply.suffix != candidate.host % 100) return true;
        if (backend.binding(candidate, frame.generation)) retain(candidate, c, frame, reply, now);
        return true;
    }
    void query(const Control& c, const Frame& frame, Backend& backend, double now) noexcept {
        std::size_t attempts = 0;
        for (std::size_t visited = 0; visited < frame.count && attempts < queries_per_step; ++visited) {
            const auto& candidate = frame.candidates[cursor_ % frame.count];
            cursor_ = (cursor_ + 1) % frame.count; // Wrap at the frame, so no candidate is skipped.
            if (!in_scope(candidate, c, now) || !backend.binding(candidate, frame.generation)) continue;
            ++attempts;
            if (!query_one(candidate,c,frame,backend,now)) return;
        }
    }
    void withdraw(Backend& backend, Reason reason) noexcept {
        if (responder_known_ && responder_value_ && backend.ready() && backend.current()) {
            const bool completed = backend.responder(false);
            (void)completed; // Local authority is withdrawn even on failed native cleanup.
        }
        reset(reason);
    }
    bool begin(double now, const Control& c, const Frame& frame, Backend& backend) noexcept {
        if (!valid_control(c, now)) { withdraw(backend, Reason::control); return false; }
        if (!same_context(c, frame, now)) clear_rows();
        context(c, frame);
        clock_ = now;
        result_.stamp = now;
        result_.available = backend.ready() && backend.current();
        result_.active = false;
        if (!result_.available) { reset(Reason::unavailable); return false; }
        return true;
    }
    void apply_responder(const Control& c, Backend& backend) noexcept {
        const bool wanted = c.power && c.responder;
        if (!responder_known_ || responder_value_ != wanted) {
            responder_known_ = backend.responder(wanted);
            responder_value_ = responder_known_ && wanted;
        }
        result_.responder_applied = responder_known_ && responder_value_;
    }
    bool operation(double now, const Control& c, const Frame& frame) noexcept {
        if (!c.power || !requested(c, now)) { clear_rows(); result_.reason = Reason::cancelled; return false; }
        if (!valid_frame(frame, now)) { clear_rows(); result_.reason = Reason::source; return false; }
        result_.active = true;
        result_.reason = Reason::ready;
        return true;
    }
public:
    const Result& result() const noexcept { return result_; }
    void reset(Reason reason = Reason::cancelled) noexcept {
        result_ = {};
        result_.reason = reason;
        clock_ = last_step_ = -1;
        cursor_ = 0;
        responder_known_ = responder_value_ = false;
    }
    void advance(double now, const Control& c, const Frame& frame, Backend& backend) noexcept {
        if (!begin(now, c, frame, backend)) return;
        apply_responder(c, backend);
        if (!backend.current()) { reset(Reason::unavailable); return; }
        if (!operation(now, c, frame)) return;
        expire(now, backend);
        if (last_step_ >= 0 && now - last_step_ + 1e-9 < step_seconds) return;
        last_step_ = now;
        query(c, frame, backend, now);
    }
};
} // namespace NativeIFFCore
