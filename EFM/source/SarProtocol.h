// GPL-3.0-or-later. Cockpit parameter protocol of the stored ground-map
// picture (SAR-CONTRACT): request / cancel state machine, the four stored map
// slots and the pixel query. Pure logic driven by an explicit clock.
#pragma once
#include "SarImageBuilder.h"
#include <cmath>
#include <cstdint>
#include <memory>

namespace SarProtocol {
enum State : int { idle = 0, gathering = 1, building = 2, ready = 3, failed = 4 };
enum Fail : int { none = 0, hooks_unavailable = 1, scene_missing = 2, cancelled = 3, internal = 4 };
inline constexpr int slots = 4;
// Model-clock limits of one collection.
inline constexpr double gather_timeout_s = 120, build_timeout_s = 60;
// Share of the published progress spent gathering.
inline constexpr float gather_share = 0.7f;

struct Inputs {
    double req_seq{}, n{}, e{}, size_m{}, res_m{}, slot{}, cancel_seq{};
};
struct Request {
    double seq{}, n{}, e{}, size_m{}, res_m{};
    int slot{};
};
inline bool valid(const Inputs& in, Request& out) noexcept {
    for (double x : {in.req_seq, in.n, in.e, in.size_m, in.res_m, in.slot})
        if (!std::isfinite(x)) return false;
    if (in.slot < 0 || in.slot >= slots || in.slot != std::floor(in.slot)) return false;
    if (in.size_m < SarScene::minimum_size_m || in.size_m > SarScene::maximum_size_m
        || in.res_m < SarScene::minimum_res_m || in.res_m > SarScene::maximum_res_m) return false;
    if (std::abs(in.n) > 3e7 || std::abs(in.e) > 3e7) return false;
    out = {in.req_seq, in.n, in.e, in.size_m, in.res_m, static_cast<int>(in.slot)};
    return true;
}

// What the owner must do after step().
enum class Command { nothing, start, stop };

// One collection at a time. The owner (game thread) reports gather/build
// events; nothing here blocks or touches another thread.
class Machine {
public:
    // A new parameter context: adopt its sequences without replaying them.
    void rebind(const Inputs& in) noexcept {
        seen_request_ = in.req_seq; seen_cancel_ = in.cancel_seq; bound_ = true;
    }
    bool bound() const noexcept { return bound_; }
    // Mission restart / aircraft change. A running job must be stopped by the owner.
    void reset() noexcept { *this = {}; }
    bool busy() const noexcept { return state_ == gathering || state_ == building; }
    // Call once per update. `start`: begin gathering request(); `stop`: abort
    // the running job, then call stopped() once it has actually ended.
    Command step(const Inputs& in, double now) noexcept {
        if (!bound_) { rebind(in); return Command::nothing; }
        if (!std::isfinite(now)) return Command::nothing;
        if (busy() && now < entered_) { // Model clock restarted under a running job.
            stopping_ = true; stop_reason_ = internal; pending_valid_ = false;
            return Command::stop;
        }
        if (std::isfinite(in.cancel_seq) && in.cancel_seq != seen_cancel_) {
            const bool pressed = std::isfinite(seen_cancel_) && in.cancel_seq > seen_cancel_;
            seen_cancel_ = in.cancel_seq;
            if (pressed && busy() && !stopping_) { stopping_ = true; stop_reason_ = cancelled; pending_valid_ = false; return Command::stop; }
            if (pressed && busy()) { pending_valid_ = false; stop_reason_ = cancelled; }
        }
        if (std::isfinite(in.req_seq) && in.req_seq != seen_request_) {
            const bool pressed = std::isfinite(seen_request_) && in.req_seq > seen_request_;
            seen_request_ = in.req_seq;
            if (pressed) {
                Request next;
                const bool ok = valid(in, next);
                if (busy()) {
                    // The newer request replaces the running one.
                    pending_valid_ = true; pending_ok_ = ok; pending_ = next; pending_.seq = in.req_seq;
                    if (!stopping_) { stopping_ = true; stop_reason_ = cancelled; return Command::stop; }
                    return Command::nothing;
                }
                return begin(next, in.req_seq, ok, now);
            }
        }
        if (busy() && !stopping_) {
            const double limit = state_ == gathering ? gather_timeout_s : build_timeout_s;
            if (now - entered_ > limit) {
                stopping_ = true; stop_reason_ = state_ == gathering ? scene_missing : internal;
                return Command::stop;
            }
        }
        return Command::nothing;
    }
    // The job the owner was told to stop has ended (worker idle, view released).
    Command stopped(double now) noexcept {
        if (!stopping_) return Command::nothing;
        stopping_ = false;
        finish(failed, stop_reason_);
        if (!pending_valid_) return Command::nothing;
        pending_valid_ = false;
        return begin(pending_, pending_.seq, pending_ok_, now);
    }
    bool stopping() const noexcept { return stopping_; }
    void gather_progress(float fraction) noexcept {
        if (state_ == gathering && !stopping_) progress_ = gather_share * clamp(fraction);
    }
    void gather_done(double now) noexcept {
        if (state_ != gathering || stopping_) return;
        state_ = building; entered_ = now; progress_ = gather_share;
    }
    void build_progress(float fraction) noexcept {
        if (state_ == building && !stopping_) progress_ = gather_share + (1 - gather_share) * clamp(fraction);
    }
    void succeed() noexcept { if (busy() && !stopping_) finish(ready, none); }
    void fail(Fail reason) noexcept { if (busy() && !stopping_) finish(failed, reason); }
    const Request& request() const noexcept { return request_; }
    int state() const noexcept { return state_; }
    float progress() const noexcept { return progress_; }
    double done_seq() const noexcept { return done_seq_; }
    int fail_reason() const noexcept { return fail_; }
private:
    static float clamp(float f) noexcept { return f >= 0 ? (f <= 1 ? f : 1.f) : 0.f; }
    Command begin(const Request& next, double seq, bool ok, double now) noexcept {
        request_ = next; request_.seq = seq;
        state_ = gathering; entered_ = now; progress_ = 0; fail_ = none;
        if (!ok) { finish(failed, internal); return Command::nothing; }
        return Command::start;
    }
    void finish(State state, Fail reason) noexcept {
        state_ = state; fail_ = reason; done_seq_ = request_.seq;
        progress_ = state == ready ? 1.f : progress_;
    }
    bool bound_{}, stopping_{}, pending_valid_{}, pending_ok_{};
    double seen_request_{}, seen_cancel_{}, entered_{}, done_seq_{};
    Request request_{}, pending_{};
    State state_ = idle;
    Fail fail_ = none, stop_reason_ = none;
    float progress_{};
};

// ---- stored maps ------------------------------------------------------------
struct MapMeta {
    bool valid{};
    double n{}, e{}, size_m{}, res_m{}, look_az{}, radar_n{}, radar_e{}, radar_alt{}, time{}, seq{};
};
struct StoredMap {
    MapMeta meta{};
    std::shared_ptr<const SarImageBuilder::SarImage> image; // Pixels, shadow mask and heights.
};
struct QueryResult {
    bool valid{}, shadow{};
    double n{}, e{}, alt{};
};
// Texture coordinates: +u right of the look direction, +v toward the radar.
inline QueryResult query(const StoredMap& map, double u, double v) noexcept {
    QueryResult r;
    const auto& m = map.meta;
    if (!m.valid || !map.image || !std::isfinite(u) || !std::isfinite(v) || u < 0 || u > 1 || v < 0 || v > 1) return r;
    const auto& image = *map.image;
    const int size = image.size;
    const std::size_t pixels = static_cast<std::size_t>(size) * static_cast<std::size_t>(size);
    if (size <= 0 || image.height.size() != pixels || image.shadow.size() != pixels) return r;
    const int col = std::min(static_cast<int>(u * size), size - 1), row = std::min(static_cast<int>(v * size), size - 1);
    const std::size_t index = static_cast<std::size_t>(row) * size + col;
    const double look_n = std::cos(m.look_az), look_e = std::sin(m.look_az);
    const double right = (u - .5) * m.size_m, forward = (.5 - v) * m.size_m;
    r.n = m.n + look_n * forward - look_e * right;
    r.e = m.e + look_e * forward + look_n * right;
    r.alt = image.height[index];
    r.shadow = image.shadow[index] != 0;
    r.valid = std::isfinite(r.n) && std::isfinite(r.e) && std::isfinite(r.alt);
    return r;
}
class MapStore {
public:
    void clear() noexcept { for (auto& map : maps_) map = {}; }
    void put(int slot, const MapMeta& meta, std::shared_ptr<const SarImageBuilder::SarImage> image) {
        if (slot < 0 || slot >= slots) return;
        maps_[static_cast<std::size_t>(slot)] = {meta, std::move(image)};
    }
    void invalidate(int slot) noexcept { if (slot >= 0 && slot < slots) maps_[static_cast<std::size_t>(slot)] = {}; }
    const StoredMap& get(int slot) const noexcept {
        static const StoredMap empty;
        return slot >= 0 && slot < slots ? maps_[static_cast<std::size_t>(slot)] : empty;
    }
    QueryResult query(double slot, double u, double v) const noexcept {
        if (!std::isfinite(slot) || slot < 0 || slot >= slots || slot != std::floor(slot)) return {};
        return SarProtocol::query(maps_[static_cast<std::size_t>(slot)], u, v);
    }
private:
    std::array<StoredMap, slots> maps_{};
};
}
