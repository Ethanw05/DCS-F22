// GPL-3.0-or-later. Bounded measured ground tracks; no scene-ID association.
// Everything numeric in this file is a GAME ESTIMATE for a fictional flight-sim
// cockpit display, chosen from textbook-level radar descriptions; none of it is
// a specification of any real system.
#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstddef>
#include <cstdint>
#include "AesaAssociation.h"
#include "AesaTrackFilter.h"

namespace GroundMovingTargets {
inline constexpr double memory_s = 30; // Retained SA, not association authority.
inline constexpr double pi = 3.14159265358979323846;
inline constexpr double knot = 1.943844492440605;
inline constexpr std::size_t maximum_tracks = 64;
inline constexpr std::size_t maximum_pending = 32;
inline constexpr std::size_t maximum_returns = 8;
inline constexpr unsigned maximum_token = 16000000;
struct Vec { double n{}, u{}, e{}; };
inline double length(Vec v) { return std::hypot(v.n, v.u, v.e); }
inline Vec operator-(Vec a, Vec b) { return {a.n-b.n, a.u-b.u, a.e-b.e}; }
inline double bearing(Vec v) { return std::atan2(v.e, v.n); }
inline double difference(double a, double b) { return std::remainder(a-b, 2*pi); }
// Doppler-style ground-mover detection model (game estimates).
namespace Doppler {
// Minimum detectable (radial) velocity: a mover is separable from the ground
// return only when its speed along the line of sight exceeds the Doppler spread
// of the ground seen through the main beam. That spread is narrowest when the
// beam looks along the aircraft's ground track and grows as V*beamwidth*sin(angle
// off track), so detection is best near the nose and worst abeam.
//   MDV = base + gain * V_groundspeed * beamwidth * |sin(angle off ground track)|
inline constexpr double base_mdv_mps = 2.5;              // floor near the ground track
inline constexpr double beamwidth_rad = 2.2*pi/180;      // assumed azimuth beamwidth
inline constexpr double clutter_spread_gain = .5;        // half of the main-beam spread
inline constexpr double maximum_mdv_mps = 8;             // cap far off the ground track
inline constexpr double rolloff_mps = 1;                 // Pd 0 at MDV-1, .5 at MDV, 1 at MDV+1
inline constexpr double maximum_speed_mps = 60;          // plausible ground-vehicle ceiling
// R^4 margin for one assumed vehicle signature: Pd .5 at 34 NM, full inside
// about 27 NM (+4 dB), nil beyond about 43 NM (-4 dB): "useful to roughly 40 NM".
inline constexpr double reference_range_m = 34*1852.;
inline constexpr double snr_window_db = 4;
inline constexpr double full_snr_range_m = reference_range_m*.7943282347242815; // 10^(-4/40)
// Grazing limit: nothing at or above 1 deg depression, full by 2 deg.
inline constexpr double minimum_depression_rad = pi/180;
inline constexpr double full_depression_rad = 2*pi/180;
inline double smooth(double x) noexcept {
    if (!std::isfinite(x)) return 0;
    x = std::clamp(x, 0., 1.);
    return x*x*(3-2*x);
}
// Both arguments are world N/U/E; only the horizontal parts set the angle.
inline double mdv(Vec own_velocity, Vec line_of_sight) noexcept {
    const double speed = std::hypot(own_velocity.n, own_velocity.e);
    const double reach = std::hypot(line_of_sight.n, line_of_sight.e);
    if (!std::isfinite(speed) || !std::isfinite(reach)) return maximum_mdv_mps;
    if (speed < 1 || reach < 1e-6) return base_mdv_mps;
    const double sine = std::abs(own_velocity.n*line_of_sight.e-own_velocity.e*line_of_sight.n)/(speed*reach);
    return std::min(maximum_mdv_mps, base_mdv_mps+clutter_spread_gain*speed*beamwidth_rad*sine);
}
// Target ground velocity projected on the radar->target line; positive closing.
inline double radial_speed(Vec target_velocity, Vec line_of_sight) noexcept {
    const double distance = length(line_of_sight);
    if (!std::isfinite(distance) || distance <= 0) return 0;
    return -(target_velocity.n*line_of_sight.n+target_velocity.u*line_of_sight.u
        +target_velocity.e*line_of_sight.e)/distance;
}
inline double snr_margin_db(double range_m) noexcept {
    return 40*std::log10(reference_range_m/std::max(1., range_m));
}
// Per-dwell detection probability: Doppler roll-off x range margin x grazing.
inline double probability(double radial_mps, double mdv_mps, double range_m, double depression_rad) noexcept {
    if (!std::isfinite(radial_mps) || !std::isfinite(mdv_mps) || !std::isfinite(range_m)
        || !std::isfinite(depression_rad) || range_m <= 0) return 0;
    const double doppler = smooth((std::abs(radial_mps)-(mdv_mps-rolloff_mps))/(2*rolloff_mps));
    const double snr = smooth((snr_margin_db(range_m)+snr_window_db)/(2*snr_window_db));
    const double grazing = smooth((depression_rad-minimum_depression_rad)
        /(full_depression_rad-minimum_depression_rad));
    return doppler*snr*grazing;
}
// One dwell = one completed beam job, keyed by its completion time in ms.
inline std::uint64_t dwell_key(double completes_s) noexcept {
    return std::isfinite(completes_s) && completes_s >= 0 && completes_s < 1e12
        ? static_cast<std::uint64_t>(std::llround(completes_s*1000)) : 0;
}
// Deterministic uniform [0,1) per (private scene source, dwell): the same
// vehicle in the same dwell always gives the same answer (splitmix64 finalizer).
inline double draw(unsigned source, std::uint64_t dwell) noexcept {
    std::uint64_t x = (static_cast<std::uint64_t>(source) << 32) ^ (dwell*0x9E3779B97F4A7C15ull);
    x += 0x9E3779B97F4A7C15ull;
    x = (x^(x >> 30))*0xBF58476D1CE4E5B9ull;
    x = (x^(x >> 27))*0x94D049BB133111EBull;
    x ^= x >> 31;
    return static_cast<double>(x >> 11)/9007199254740992.0;
}
inline bool detected(double chance, unsigned source, std::uint64_t dwell) noexcept {
    return chance >= 1 || (chance > 0 && draw(source, dwell) < chance);
}
// Azimuth measurement error: a fraction of the beamwidth (beam splitting),
// growing as R^2 once the range margin starts to fall, so the cross-range
// error (range x sigma) always grows with range: about 2.6 m at 20 km and
// 20 m at 40 NM. The fraction (1/300) is deliberately small so that vehicles
// 55 m apart in a convoy remain separately trackable at 20 km.
inline double azimuth_sigma(double range_m) noexcept {
    const double ratio = std::isfinite(range_m) ? std::max(1., range_m/full_snr_range_m) : 1e3;
    return std::min(beamwidth_rad/20, beamwidth_rad/300*ratio*ratio);
}
// Height comes from terrain elevation rather than the beam, so it stays tight.
inline constexpr double elevation_sigma_rad = .005*pi/180;
inline bool plausible_speed(Vec velocity) noexcept {
    const double speed = length(velocity);
    return std::isfinite(speed) && speed <= maximum_speed_mps;
}
}
struct RequestIdentity {
    std::uint64_t epoch{};
    double sequence = -1;
    bool operator==(const RequestIdentity&) const = default;
};
struct RawReturn {
    // Used only to suppress duplicate raw scene callbacks, never for matching.
    unsigned private_source{};
    Vec point{}, velocity{};
    double stamp{};
    unsigned domain{};
};
struct Contact {
    unsigned id{}; // Owned token; no simulator object ID is published.
    Vec point{}, velocity{};
    double stamp{};
    unsigned hits{};
    double observed_az{}, horizontal_range{};
    bool velocity_valid{}, filter_valid{};
    double position_sigma_m{}, velocity_sigma_mps{}, range_rate{}, rate_sigma_mps{};
    bool association_valid{};
    unsigned domain{};
    Vec measured{};        // Unfiltered position of the latest detection.
    double radial_speed{}; // Measured ground-relative speed along the line of sight, + closing.
};
class Contacts {
    std::array<Contact, maximum_tracks> values_{};
    std::size_t size_{};
public:
    void clear() noexcept { size_ = 0; }
    bool empty() const noexcept { return size_ == 0; }
    std::size_t size() const noexcept { return size_; }
    auto begin() noexcept { return values_.begin(); }
    auto end() noexcept { return values_.begin()+size_; }
    auto begin() const noexcept { return values_.begin(); }
    auto end() const noexcept { return values_.begin()+size_; }
    const Contact& operator[](std::size_t i) const noexcept { return values_[i]; }
    void push(Contact value) noexcept { if (size_ < values_.size()) values_[size_++] = value; }
};
enum class ClockState { current, discontinuity, unavailable };
struct Statistics {
    unsigned pending{}, tracks{}, ambiguous{};
};
// The single owner of ground EKFs, tokens and latest measured contacts.
// NativeGroundSensor coordinates an entire source-epoch retirement whenever
// advance() reports a discontinuity; this class never invents a source epoch.
class Measurements {
    struct Report {
        AesaTrackFilter::Sample sample{};
        unsigned private_source{};
        double release{};
        RequestIdentity request{};
        unsigned requested_token{};
        bool tracking{}, occupied{};
        unsigned domain{};
        bool matches_domain(unsigned known) const noexcept {
            return !domain || !known || domain == known;
        }
    };
    struct Track {
        Contact value{};
        // Typical road speed (55 kt) bounds the initial component prior. A road
        // vehicle does not inherit the observing fighter's tangential speed.
        // This is simulation policy; retain the shared filter/process owner.
        AesaTrackFilter::Filter filter{{55/knot/std::sqrt(3.0), 100, true}};
        RequestIdentity request{};
        bool tracking{};
    };
    std::array<Report, maximum_pending> pending_{};
    std::array<Track, maximum_tracks> tracks_{};
    unsigned next_token_ = 1;
    std::uint64_t epoch_{};
    std::uint32_t random_ = 0x768fbcda;
    double clock_ = -1;
    Statistics stats_{};

    double jitter(double scale) noexcept {
        random_ ^= random_ << 13;
        random_ ^= random_ >> 17;
        random_ ^= random_ << 5;
        return (static_cast<double>(random_)/4294967296.0-.5)*2*scale;
    }
    double error(double sigma) noexcept { return jitter(sigma)+jitter(sigma)+jitter(sigma); }
    AesaTrackFilter::Sample sample(const RawReturn& raw, Vec origin, Vec velocity, double heading) noexcept {
        const Vec delta = raw.point-origin, relative = raw.velocity-velocity;
        const double distance = length(delta);
        AesaTrackFilter::Sample value{};
        value.origin = {origin.n, origin.u, origin.e};
        value.own_velocity = {velocity.n, velocity.u, velocity.e};
        value.forward = {std::cos(heading), 0, std::sin(heading)};
        value.right = {-std::sin(heading), 0, std::cos(heading)};
        value.time = raw.stamp;
        value.range_sigma = 2+distance*.0001;
        // Azimuth error is a fraction of the beamwidth, so cross-range error
        // grows with range (game estimate, see Doppler::azimuth_sigma).
        value.angle_sigma = Doppler::azimuth_sigma(distance);
        value.rate_sigma = .5;
        value.range = std::max(40.0, distance+error(value.range_sigma));
        value.azimuth = difference(bearing(delta), heading)+error(value.angle_sigma);
        value.elevation = std::atan2(delta.u, std::hypot(delta.n, delta.e))+error(Doppler::elevation_sigma_rad);
        value.range_rate = (relative.n*delta.n+relative.u*delta.u+relative.e*delta.e)
            / std::max(1.0, distance)+error(value.rate_sigma);
        return value;
    }
    void refresh_statistics() noexcept {
        stats_.pending = 0;
        stats_.tracks = 0;
        for (const auto& report : pending_) if (report.occupied) ++stats_.pending;
        for (const auto& track : tracks_) if (track.value.id) ++stats_.tracks;
    }
    bool commit(const Report& report, std::size_t index) noexcept {
        auto& track = tracks_[index];
        const bool born = !track.value.id;
        if (born && next_token_ >= maximum_token) return false;
        if (!track.filter.observe(report.sample)) { track.value.association_valid = false; return false; }
        const auto& state = track.filter.state();
        Contact value{};
        value.id = born ? next_token_++ : track.value.id;
        value.point = {state.position[0], state.position[1], state.position[2]};
        value.velocity = {state.velocity[0], state.velocity[1], state.velocity[2]};
        value.stamp = state.time;
        value.hits = state.hits;
        value.observed_az = report.sample.azimuth;
        value.horizontal_range = std::hypot(value.point.n-report.sample.origin[0], value.point.e-report.sample.origin[2]);
        value.velocity_valid = state.velocity_valid;
        value.filter_valid = state.valid;
        double position = 0, velocity = 0;
        for (std::size_t i = 0; i < 3; ++i) {
            position = std::max(position, state.covariance[i][i]);
            velocity = std::max(velocity, state.covariance[i+3][i+3]);
        }
        value.position_sigma_m = std::sqrt(position);
        value.velocity_sigma_mps = std::sqrt(velocity);
        value.range_rate = report.sample.range_rate;
        value.rate_sigma_mps = report.sample.rate_sigma;
        const auto direction = AesaTrackFilter::measured_direction(report.sample);
        value.measured = {report.sample.origin[0]+report.sample.range*direction[0],
            report.sample.origin[1]+report.sample.range*direction[1],
            report.sample.origin[2]+report.sample.range*direction[2]};
        // Remove own motion from the measured range rate: what is left is the
        // vehicle's own speed along the line of sight.
        value.radial_speed = -(report.sample.range_rate+report.sample.own_velocity[0]*direction[0]
            +report.sample.own_velocity[1]*direction[1]+report.sample.own_velocity[2]*direction[2]);
        value.association_valid = true;
        value.domain = report.domain ? report.domain : track.value.domain;
        track.value = value;
        track.tracking = report.tracking && (!report.requested_token || report.requested_token == value.id);
        track.request = report.request;
        return true;
    }
    void birth(const Report& report) noexcept {
        bool overlap = false;
        for (auto& track : tracks_) {
            if (!track.value.id || track.value.stamp != report.sample.time || !report.matches_domain(track.value.domain)) continue;
            if (track.filter.association_score(report.sample) > AesaAssociation::gate) continue;
            track.value.association_valid = false;
            overlap = true;
        }
        if (overlap) { ++stats_.ambiguous; return; }
        for (std::size_t i = 0; i < tracks_.size(); ++i) {
            if (tracks_[i].value.id) continue;
            (void)commit(report, i);
            return;
        }
    }
    void associate(const std::array<Report*, maximum_returns>& reports, std::size_t count) noexcept {
        AesaAssociation::Assignment match{};
        std::array<bool, maximum_tracks> assigned{};
        for (std::size_t row = 0; row < count; ++row)
            for (std::size_t column = 0; column < tracks_.size(); ++column)
                if (tracks_[column].value.id && reports[row]->matches_domain(tracks_[column].value.domain)) {
                    const auto cost=tracks_[column].filter.association_cost(reports[row]->sample);
                    match.offer(row,column,cost.innovation,cost.likelihood);
                }
        for (std::size_t row = 0; row < count; ++row) {
            const auto selected = match.selected(row);
            if (selected == AesaAssociation::none) continue;
            assigned[selected] = commit(*reports[row], selected);
        }
        for (std::size_t column = 0; column < tracks_.size(); ++column)
            if (!assigned[column] && match.tracks[column].index != AesaAssociation::none)
                tracks_[column].value.association_valid = false;
        for (std::size_t row = 0; row < count; ++row) {
            if (match.selected(row) != AesaAssociation::none) continue;
            if (match.reports[row].index != AesaAssociation::none) { ++stats_.ambiguous; continue; }
            birth(*reports[row]);
        }
    }
    Report* next_report(double now) noexcept {
        Report* first = nullptr;
        for (auto& report : pending_)
            if (report.occupied && report.release <= now && (!first || report.sample.time < first->sample.time))
                first = &report;
        return first;
    }
    std::size_t batch(Report& first, double now, std::array<Report*, maximum_returns>& reports) noexcept {
        std::size_t count = 0;
        for (auto& report : pending_)
            if (report.occupied && report.sample.time == first.sample.time && report.release <= now && count < reports.size())
                reports[count++] = &report;
        return count;
    }
public:
    void retarget() noexcept {
        // Preserve measured identity/kinematics, but no delayed report may
        // satisfy a replacement request. Only a new observation grants it.
        pending_ = {};
        for (auto& track : tracks_) { track.request = {}; track.tracking = false; }
        refresh_statistics();
    }
    void clear() noexcept {
        pending_ = {};
        for(auto& track:tracks_) {
            track.value={};track.filter.reset();track.request={};track.tracking=false;
        }
        random_ = 0x768fbcda;
        refresh_statistics();
    }
    void reset(std::uint64_t generation) noexcept {
        clear();
        if (generation != epoch_) { next_token_ = 1; stats_ = {}; }
        epoch_ = generation;
        clock_ = -1;
    }
    ClockState advance(double now) noexcept {
        if (!std::isfinite(now) || now < 0) { clear(); clock_ = -1; return ClockState::unavailable; }
        const bool changed = clock_ >= 0 && (now < clock_ || now-clock_ > 10);
        if (changed) clear();
        clock_ = now;
        for (auto& track : tracks_)
            if (track.value.id && now-track.value.stamp > memory_s) track = {};
        refresh_statistics();
        return changed ? ClockState::discontinuity : ClockState::current;
    }
    void discard_search() noexcept {
        for (auto& report : pending_) if (!report.tracking) report = {};
        for (auto& track : tracks_) if (!track.tracking) track = {};
        refresh_statistics();
    }
    bool queue(RawReturn raw, Vec origin, double heading, double resource, bool tracking,
               Vec own_velocity = {}, RequestIdentity request = {}, unsigned requested_token = 0) noexcept {
        if (!std::isfinite(resource) || resource < .1 || resource > 1 || !raw.private_source) return false;
        if (tracking && (request.epoch != epoch_ || !std::isfinite(request.sequence)
            || request.sequence < 0 || request.sequence > 16777215
            || std::floor(request.sequence) != request.sequence)) return false;
        if (!std::isfinite(length(raw.point)) || !std::isfinite(length(raw.velocity))
            || !std::isfinite(length(origin)) || !std::isfinite(length(own_velocity))
            || !std::isfinite(raw.stamp) || raw.stamp < 0 || !std::isfinite(heading)) return false;
        if (clock_ < 0 || raw.stamp != clock_) return false;
        Report* available = nullptr;
        std::size_t same_dwell = 0;
        for (auto& report : pending_) {
            if (report.occupied && report.sample.time == raw.stamp) {
                ++same_dwell;
                if (report.private_source == raw.private_source) return false;
            }
            if (!report.occupied && !available) available = &report;
        }
        if (!available || same_dwell >= maximum_returns) return false;
        const auto measured = sample(raw, origin, own_velocity, heading);
        if (!AesaTrackFilter::valid_sample(measured)) return false;
        *available = {measured, raw.private_source, raw.stamp+.06/resource, request, requested_token,
            tracking, true, raw.domain};
        refresh_statistics();
        return true;
    }
    void release(double now) noexcept {
        if (advance(now) != ClockState::current) return;
        for (std::size_t i = 0; i < maximum_pending; ++i) {
            auto* first = next_report(now);
            if (!first) break;
            std::array<Report*, maximum_returns> reports{};
            const auto count = batch(*first, now, reports);
            associate(reports, count);
            for (std::size_t row = 0; row < count; ++row) reports[row]->occupied = false;
        }
        refresh_statistics();
    }
    const Contact* find(unsigned token) const noexcept {
        for (const auto& track : tracks_) if (track.value.id == token && token) return &track.value;
        return nullptr;
    }
    bool belongs_to(unsigned token, RequestIdentity request) const noexcept {
        for (const auto& track : tracks_)
            if (track.value.id == token && token) return track.tracking && track.request == request;
        return false;
    }
    Contacts contacts(bool include_tracking = false) const noexcept {
        Contacts values;
        for (const auto& track : tracks_)
            if (track.value.id && (include_tracking || !track.tracking)) values.push(track.value);
        std::sort(values.begin(), values.end(), [](const auto& a, const auto& b) { return a.stamp > b.stamp; });
        return values;
    }
    const Statistics& statistics() const noexcept { return stats_; }
};

// Up to eight simultaneous target tracks (game estimate of a track-while-scan
// file). Each is an alpha-beta filter in north/east with velocity, updated ONLY
// by a new detection of its contact; without one it coasts on its last velocity
// for track_coast_s and is then dropped. A vehicle that stops (no Doppler) or is
// masked therefore fades out instead of being followed.
inline constexpr std::size_t maximum_target_tracks = 8;
inline constexpr double track_coast_s = 8;    // memory without detections
inline constexpr double track_fresh_s = 1.5;  // expected revisit; quality holds until here
inline constexpr double track_gate_m = 150;   // a detection further off is not this track
struct TargetTrack {
    unsigned id{}, hits{}, order{}; // id = published contact token; 0 = empty slot
    Vec point{}, velocity{};        // state at 'updated'; velocity.u stays 0
    double updated = -100, started = -100;
    bool legacy{};                  // owned by the old single-track request
};
class TargetTracks {
    std::array<TargetTrack, maximum_target_tracks> slots_{};
    unsigned next_order_ = 1;
    static void limit(Vec& velocity) noexcept {
        const double speed = std::hypot(velocity.n, velocity.e);
        if (!std::isfinite(speed)) { velocity = {}; return; }
        if (speed > Doppler::maximum_speed_mps) {
            velocity.n *= Doppler::maximum_speed_mps/speed;
            velocity.e *= Doppler::maximum_speed_mps/speed;
        }
        velocity.u = 0;
    }
public:
    static constexpr std::size_t none = maximum_target_tracks;
    void clear() noexcept { slots_ = {}; next_order_ = 1; }
    std::size_t size() const noexcept { return slots_.size(); }
    const TargetTrack& operator[](std::size_t i) const noexcept { return slots_[i]; }
    std::size_t find(unsigned id) const noexcept {
        for (std::size_t i = 0; i < slots_.size(); ++i) if (id && slots_[i].id == id) return i;
        return none;
    }
    std::size_t count() const noexcept {
        std::size_t total = 0;
        for (const auto& slot : slots_) if (slot.id) ++total;
        return total;
    }
    // The longest-held track: the old single-track outputs follow this one.
    std::size_t primary() const noexcept {
        std::size_t best = none;
        for (std::size_t i = 0; i < slots_.size(); ++i)
            if (slots_[i].id && (best == none || slots_[i].order < slots_[best].order)) best = i;
        return best;
    }
    // Start from an existing detection. False when full, unknown or too old.
    bool request(const Contact& seed, double now, bool legacy = false) noexcept {
        if (!seed.id || !std::isfinite(now) || !std::isfinite(seed.stamp) || now < seed.stamp
            || now-seed.stamp > track_coast_s || !std::isfinite(length(seed.point))) return false;
        if (find(seed.id) != none) return true;
        for (auto& slot : slots_) {
            if (slot.id) continue;
            slot = {};
            slot.id = seed.id;
            slot.order = next_order_++;
            slot.point = seed.point;
            slot.hits = 1;
            if (seed.velocity_valid && std::isfinite(length(seed.velocity))) {
                slot.velocity = seed.velocity;
                limit(slot.velocity);
                slot.hits = 2;
            }
            slot.updated = slot.started = seed.stamp;
            slot.legacy = legacy;
            return true;
        }
        return false;
    }
    bool drop(unsigned id, bool legacy = false) noexcept {
        const auto index = find(id);
        if (index == none || slots_[index].legacy != legacy) return false;
        slots_[index] = {};
        return true;
    }
    void drop_requested() noexcept { for (auto& slot : slots_) if (!slot.legacy) slot = {}; }
    // One new detection of this track's contact (stamp = its observation time).
    bool observe(unsigned id, Vec measured, double stamp) noexcept {
        const auto index = find(id);
        if (index == none || !std::isfinite(stamp) || !std::isfinite(length(measured))) return false;
        auto& track = slots_[index];
        const double dt = stamp-track.updated;
        if (dt <= 0 || dt > track_coast_s) return false;
        const Vec predicted{track.point.n+track.velocity.n*dt, track.point.u, track.point.e+track.velocity.e*dt};
        const double north = measured.n-predicted.n, east = measured.e-predicted.e;
        if (std::hypot(north, east) > track_gate_m+Doppler::maximum_speed_mps*dt) return false;
        // Growing-memory gains for the k-th detection, floored so the filter
        // keeps following turns: alpha 2(2k-1)/(k(k+1)) >= .4, beta 6/(k(k+1)) >= .1.
        const double k = std::min(track.hits+1, 12u);
        const double alpha = std::max(.4, 2*(2*k-1)/(k*(k+1)));
        const double beta = std::max(.1, 6/(k*(k+1)));
        track.point = {predicted.n+alpha*north, predicted.u+alpha*(measured.u-predicted.u), predicted.e+alpha*east};
        if (dt >= .05) {
            track.velocity.n += beta*north/dt;
            track.velocity.e += beta*east/dt;
            limit(track.velocity);
        }
        ++track.hits;
        track.updated = stamp;
        return true;
    }
    // Coast; drop any track with no detection for track_coast_s.
    void advance(double now) noexcept {
        for (auto& slot : slots_)
            if (slot.id && (!std::isfinite(now) || now < slot.updated || now-slot.updated > track_coast_s)) slot = {};
    }
    static Vec predicted(const TargetTrack& track, double now) noexcept {
        const double dt = std::isfinite(now) ? std::clamp(now-track.updated, 0., track_coast_s) : 0;
        return {track.point.n+track.velocity.n*dt, track.point.u, track.point.e+track.velocity.e*dt};
    }
    // 0..1: matures over four detections, holds while revisits arrive, then
    // falls linearly to 0 at the end of the coast period.
    static double quality(const TargetTrack& track, double now) noexcept {
        const double age = now-track.updated;
        if (!track.id || !std::isfinite(age) || age < 0 || age > track_coast_s) return 0;
        const double maturity = std::min(1., track.hits/4.);
        const double fresh = age <= track_fresh_s ? 1 : 1-(age-track_fresh_s)/(track_coast_s-track_fresh_s);
        return maturity*std::clamp(fresh, 0., 1.);
    }
};
}
