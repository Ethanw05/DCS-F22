// GPL-3.0-or-later. Scene -> stored ground-map picture (game art for a cockpit
// display): port of tools/sar_proto/sar_sim.py render_game_view(). See
// SarImageBuilder.h for the contract.
//
// The prototype's stages, as they run here (row = one ground-range sample line
// of the scene grid, row 0 nearest the radar; all per-range-line state is one
// value per column, so every pass streams through memory once):
//   frame()          1   heights, classes, intensity tone, concrete
//   pavement()       2a  shoulder strip, edge lights, paving direction
//   objects()        2   unit boxes burned into the grid + their point returns
//   canopy()         3   tree crowns from class 3, foliage path lengths
//   surface()        4-7 shadow, facet backscatter * texture, layover into the
//                        slant-range image, crown volume, wall double bounce,
//                        glints, object points
//   moving()         8   displaced streaks of moving units
//   speckle()        9   looks of filtered noise * sqrt(power)
//   point_response() 9   point channel: response, flare tails; haze
//   picture()        10-11 ground projection, 1024 px area resample, display
#include "SarImageBuilder.h"
#include "SarImageObjects.h"
#include <algorithm>
#include <array>
#include <chrono>
#include <cmath>
#include <limits>

namespace SarImageBuilder {
namespace {
using namespace SarImageDetail;
using u8 = std::uint8_t;
using Clock = std::chrono::steady_clock;
constexpr float F(double v) noexcept { return static_cast<float>(v); }
constexpr std::size_t Z(std::int64_t v) noexcept { return static_cast<std::size_t>(v); }

// sigma0(theta) = a*cos^p + s*exp(-(theta/w)^2), per surface (prototype SIGMA_TABLE).
constexpr std::array<Sigma, surface_count> sigma_table{{
    {0.0020f, 3.0f, 0.60f, 5.0f},   // water (calm): nearly black, mirror flash near nadir
    {0.0100f, 2.0f, 0.80f, 5.0f},   // paved (asphalt): smooth, forward-scatters away
    {0.1000f, 1.2f, 0.00f, 1.0f},   // grass / soil
    {0.2000f, 0.5f, 0.00f, 1.0f},   // forest canopy as a surface (unused once crowns exist)
    {0.0400f, 1.3f, 0.00f, 1.0f},   // desert / sand
    {0.0300f, 1.0f, 2.00f, 7.0f},   // roof (sheet metal)
    {0.1500f, 0.5f, 2.00f, 10.0f},  // vehicle / metal clutter
    {0.0420f, 1.8f, 0.80f, 5.0f},   // concrete apron
    {0.0550f, 1.3f, 0.00f, 1.0f},   // gravel / graded shoulder
    {0.0400f, 1.0f, 1.50f, 10.0f},  // wall face
    {0.0090f, 1.5f, 3.00f, 6.0f},   // airframe skin
    {0.1100f, 1.0f, 0.50f, 7.0f},   // rough (gravel / built-up) roof
}};
constexpr Sigma forest_floor{0.07f, 1.2f, 0.0f, 1.0f}; // Litter, undergrowth under the crowns.
using Table = std::array<float, surface_count>;
constexpr Table texture_strength{0.08f, 0.10f, 0.20f, 0.35f, 0.22f, 0.20f, 0.40f, 0.10f, 0.22f, 0.30f, 0.20f, 0.30f};
constexpr Table texture_streak{0.0f, 0.0f, 0.10f, 0.0f, 0.06f, 0.45f, 0.0f, 0.0f, 0.06f, 0.0f, 0.0f, 0.0f};
constexpr Table texture_large{0.05f, 0.04f, 0.24f, 0.20f, 0.28f, 0.00f, 0.00f, 0.04f, 0.15f, 0.00f, 0.00f, 0.10f};
constexpr Table dihedral_ground{1.2f, 1.0f, 0.45f, 0.10f, 0.60f, 0.8f, 0.8f, 1.0f, 0.6f, 0.8f, 0.8f, 0.8f};
constexpr Table dihedral_wall{0.0f, 0.0f, 0.0f, 0.03f, 0.0f, 1.0f, 1.4f, 0.0f, 0.0f, 1.0f, 1.4f, 1.0f};
constexpr std::array<bool, surface_count> is_structure{false, false, false, false, false, true, true, false, false, true, false, true};
constexpr std::array<bool, surface_count> is_paved{false, true, false, false, false, false, false, true, false, false, false, false};
constexpr double glint_density_roof = 0.012, glint_density_metal = 0.10, glint_rcs_roof = 0.6, glint_rcs_metal = 2.5;
// Prototype DEFAULTS / GAME_PARAMS.
constexpr double noise_range_power = 3.0, shading_residual = 0.30, mnr_db = -24.0, flare_db = -29.0;
constexpr double forest_height = 12.0, forest_cell_m = 6.0, forest_density = 0.93;
constexpr double canopy_gamma = 1.50, canopy_kappa = 0.80, canopy_floor = 0.02, canopy_self_kappa = 0.25;
constexpr double shoulder_m = 3.0, light_spacing_m = 60.0, light_rcs = 0.30;
constexpr double tone_gain = 0.8, concrete_ratio = 1.45, slab_m = 6.0, lane_m = 3.8, pavement_edge = 0.05;
constexpr double wavelength = 0.03, default_platform_speed = 250.0;
// Per-level tuning (prototype GAME_LEVELS): resolution >=, looks, display knee, noise floor dB.
struct Level { double res; int looks; double knee, nesz_db; };
constexpr std::array<Level, 3> levels{{{2.0, 6, 0.50, -36.0}, {0.7, 4, 0.46, -35.0}, {0.0, 3, 0.42, -34.0}}};
constexpr int maximum_looks = 16;
constexpr double maximum_rho_samples = 12; // Impulse response at most this many samples wide.
enum Flag : u8 { boxed = 1, mover_body = 2, dark = 4 };
enum Salt : int { salt_white = 101, salt_white2 = 102, salt_bead = 103, salt_bead2 = 104 };

// Integer mix of two indices and a salt (the prototype's _hash01 recipe).
inline std::uint64_t hash64(std::int64_t a, std::int64_t b, std::int64_t k) noexcept {
    std::uint64_t h = static_cast<std::uint64_t>(a) * 0x9e3779b97f4a7c15ull + static_cast<std::uint64_t>(b) * 0xc2b2ae3d27d4eb4full
        + static_cast<std::uint64_t>(k) * 0x165667b19e3779f9ull;
    h ^= h >> 29; h *= 0xbf58476d1ce4e5b9ull; h ^= h >> 32;
    return h;
}
inline double unit(std::uint64_t h) noexcept { return static_cast<double>(h >> 11) * (1.0 / 9007199254740992.0); }
inline double hash01(std::int64_t a, std::int64_t b, std::int64_t k) noexcept { return unit(hash64(a, b, k)); }
// Standard normal from a hash: inverse normal distribution (rational approximation).
double normal(std::uint64_t h) noexcept {
    const double p = (static_cast<double>(h >> 11) + 0.5) * (1.0 / 9007199254740992.0);
    constexpr double a0 = -3.969683028665376e+01, a1 = 2.209460984245205e+02, a2 = -2.759285104469687e+02, a3 = 1.383577518672690e+02,
        a4 = -3.066479806614716e+01, a5 = 2.506628277459239e+00;
    constexpr double b0 = -5.447609879822406e+01, b1 = 1.615858368580409e+02, b2 = -1.556989798598866e+02, b3 = 6.680131188771972e+01,
        b4 = -1.328068155288572e+01;
    constexpr double c0 = -7.784894002430293e-03, c1 = -3.223964580411365e-01, c2 = -2.400758277161838e+00, c3 = -2.549732539343734e+00,
        c4 = 4.374664141464968e+00, c5 = 2.938163982698783e+00;
    constexpr double d0 = 7.784695709041462e-03, d1 = 3.224671290700398e-01, d2 = 2.445134137142996e+00, d3 = 3.754408661907416e+00;
    constexpr double low = 0.02425;
    if (p < low || p > 1 - low) {
        const double q = std::sqrt(-2 * std::log(p < low ? p : 1 - p));
        const double x = (((((c0 * q + c1) * q + c2) * q + c3) * q + c4) * q + c5) / ((((d0 * q + d1) * q + d2) * q + d3) * q + 1);
        return p < low ? x : -x;
    }
    const double q = p - 0.5, r = q * q;
    return (((((a0 * r + a1) * r + a2) * r + a3) * r + a4) * r + a5) * q / (((((b0 * r + b1) * r + b2) * r + b3) * r + b4) * r + 1);
}
// exp(x) for texture exponents: (1 + x/1024)^1024, relative error x^2/2048.
inline float fast_exp(float x) noexcept {
    x = 1.f + std::clamp(x, -12.f, 12.f) * (1.f / 1024.f);
    x *= x; x *= x; x *= x; x *= x; x *= x; x *= x; x *= x; x *= x; x *= x; x *= x;
    return x;
}
inline std::int64_t floor_int(double v) noexcept { const auto k = static_cast<std::int64_t>(v); return v < static_cast<double>(k) ? k - 1 : k; }
double sinc(double t) noexcept { return std::abs(t) < 1e-9 ? 1.0 : std::sin(pi * t) / (pi * t); }
// Amplitude impulse response sampled every `spacing`: Hamming-weighted band
// 1.30 / rho (-3 dB width = rho), truncated at +-2 rho; sum(h^2) = 1.
std::vector<float> impulse_taps(double rho, double spacing) {
    const double band = 1.30 / std::max(rho, 1e-6);
    if (band >= 1.0 / spacing) return {1.f};
    const int k = static_cast<int>(std::ceil(2.0 * rho / spacing));
    std::vector<double> h(Z(2 * k + 1));
    double energy = 0;
    for (int i = -k; i <= k; ++i) {
        const double t = i * spacing * band;
        const double v = 0.54 * sinc(t) + 0.23 * (sinc(t - 1.0) + sinc(t + 1.0));
        h[Z(i + k)] = v; energy += v * v;
    }
    std::vector<float> taps(h.size());
    for (std::size_t i = 0; i < h.size(); ++i) taps[i] = F(h[i] / std::sqrt(energy));
    return taps;
}

class Builder {
public:
    Builder(const SarSceneData& scene, const SarBuildOptions& options, SarImage& out, std::atomic<bool>& cancel, std::atomic<float>& progress)
        : scene_(scene), options_(options), out_(out), cancel_(cancel), progress_(progress) {}
    bool run() {
        using T = SarBuildTimings;
        auto t0 = Clock::now();
        const auto lap = [&](int stage) {
            const auto now = Clock::now();
            times_.ms[stage] += std::chrono::duration<double, std::milli>(now - t0).count();
            t0 = now;
        };
        if (!frame()) return false;
        lap(T::frame); report(0.05f);
        if (!pavement() || !objects()) return false;
        lap(T::objects); report(0.10f);
        if (!canopy()) return false;
        lap(T::canopy); report(0.18f);
        if (!surface()) return false;
        lap(T::facets);
        times_.ms[T::facets] -= times_.ms[T::texture];
        moving();
        lap(T::movers); report(0.46f);
        release_grids();
        if (!speckle()) return false;
        lap(T::speckle); report(0.88f);
        if (!point_response()) return false;
        lap(T::points); report(0.95f);
        if (!picture()) return false;
        lap(T::picture);
        if (options_.timings) *options_.timings = times_;
        report(1.f);
        return true;
    }
private:
    struct Point { double y, x, z, rcs, delay; bool ground; };
    struct RowPoint { int row, col; double range, colf, z, tangent; float rcs; bool ground; };
    // Ground-fixed lattice noise: octaves from lam_hi down to lam_lo, variance per
    // octave ~ lam^(beta - 2). Long octaves live on decimated grids (grouped by
    // decimation step) and are upsampled per row; the rest is evaluated directly.
    struct Fractal {
        struct Direct { double lam, shift_u, shift_v; float weight; };
        struct Group { int step{}, width{}; std::vector<float> low; };
        std::vector<Direct> direct;
        std::vector<Group> groups;
    };

    bool stop() const noexcept { return cancel_.load(std::memory_order_relaxed); }
    void report(float value) noexcept { progress_.store(value, std::memory_order_relaxed); }
    double y(int row) const noexcept { return (row - (n_ - 1) / 2.0) * d_; }
    std::size_t at(int row, int col) const noexcept { return Z(row) * Z(n_) + Z(col); }
    std::uint64_t pixel(int row, int col, int salt) const noexcept { return hash64(row, col, ground_salt_ + salt); }
    double to_range(double north, double east) const noexcept { return (north - cn_) * rn_ + (east - ce_) * re_; }
    double to_cross(double north, double east) const noexcept { return (north - cn_) * un_ + (east - ce_) * ue_; }
    int nearest(double metres) const noexcept {
        return static_cast<int>(std::clamp(std::nearbyint(metres / d_ + (n_ - 1) / 2.0), 0.0, n_ - 1.0));
    }

    // ---- stage 1 ----------------------------------------------------------------
    bool frame() {
        const auto& s = scene_;
        n_ = s.grid; d_ = s.gsd;
        if (n_ < 4) return false;
        const double range_length = std::hypot(s.range_n, s.range_e), cross_length = std::hypot(s.cross_n, s.cross_e);
        if (!(range_length > 1e-6) || !(cross_length > 1e-6)) return false;
        rn_ = s.range_n / range_length; re_ = s.range_e / range_length; un_ = s.cross_n / cross_length; ue_ = s.cross_e / cross_length;
        const double half = (n_ - 1) / 2.0 * d_;
        cn_ = s.origin_n + half * (rn_ + un_); ce_ = s.origin_e + half * (re_ + ue_);
        ground0_ = (cn_ - s.radar_n) * rn_ + (ce_ - s.radar_e) * re_;
        alt_ = s.radar_alt;
        if (!(ground0_ + y(0) > std::max(d_, 1.0))) return false; // The whole grid lies in front of the radar.
        // Level tuning by resolution; the grid carries no finer cell than two samples.
        const double requested = options_.rho > 0 ? options_.rho : 0.0;
        const Level& level = requested >= levels[0].res ? levels[0] : requested >= levels[1].res ? levels[1] : levels[2];
        looks_ = std::clamp(options_.level_looks ? level.looks : options_.looks, 1, maximum_looks);
        knee_ = level.knee; nesz_db_ = level.nesz_db;
        rho_ = std::clamp(requested, 2.0 * d_, maximum_rho_samples * d_);
        ground_salt_ = static_cast<std::int64_t>(options_.ground_seed) * 4096;

        const std::size_t total = Z(n_) * Z(n_);
        for (const u8 c : s.cls) if (c > SarScene::vehicle) return false; // Classes above 6 do not exist in a scene.
        if (stop()) return false;
        // Reference height = median of the usable heights; unusable samples take it.
        {
            const std::size_t stride = std::max<std::size_t>(1, total / 200000);
            std::vector<float> sample;
            sample.reserve(total / stride + 1);
            for (std::size_t i = 0; i < total; i += stride) if (std::isfinite(s.height[i]) && std::abs(s.height[i]) < 1.0e5f) sample.push_back(s.height[i]);
            if (sample.empty()) for (std::size_t i = 0; i < total; ++i) if (std::isfinite(s.height[i]) && std::abs(s.height[i]) < 1.0e5f) sample.push_back(s.height[i]);
            if (sample.empty()) return false;
            const auto middle = sample.begin() + static_cast<std::ptrdiff_t>(sample.size() / 2);
            std::nth_element(sample.begin(), middle, sample.end());
            href_ = *middle;
        }
        if (!(alt_ - href_ > 1.0)) return false; // The radar must be above the terrain.
        depression_ = std::atan2(alt_ - href_, ground0_);
        tan_depression_ = std::tan(depression_);
        dr_ = d_ * std::cos(depression_);
        slant0_ = std::hypot(ground0_, alt_ - href_);
        height_.resize(total);
        const float reference = F(href_);
        for (std::size_t i = 0; i < total; ++i) {
            const float h = s.height[i];
            height_[i] = std::isfinite(h) && std::abs(h) < 1.0e5f ? h : reference;
        }
        cls_ = s.cls;
        if (stop()) return false;
        // Intensity -> tone = gain * ln(clamp(intensity / nominal, 1/4, 4)), smoothed;
        // pavement clearly brighter than asphalt is concrete.
        scratch1_.resize(total); scratch2_.resize(total); tone_.resize(total);
        bool any_paved = false, any_tone = false;
        for (std::size_t i = 0; i < total; ++i) {
            const u8 c = cls_[i];
            const float raw = s.intensity[i], nominal = SarScene::nominal_intensity[c];
            const bool ok = raw > 0 && nominal > 0 && c <= SarScene::desert;
            const float ratio = ok ? raw / nominal : 1.f;
            scratch1_[i] = ratio;
            any_paved |= c == paved; any_tone |= ratio != 1.f;
        }
        if (!any_tone) { std::fill(tone_.begin(), tone_.end(), 0.f); return !stop(); }
        if (any_paved && !smooth(scratch1_.data(), scratch2_.data(), n_)) return false;
        constexpr int entries = 4096;
        std::vector<float> log_table(entries + 1); // Off the stack: 16 kB.
        for (int i = 0; i <= entries; ++i) log_table[Z(i)] = F(tone_gain * std::log(0.25 + 3.75 * i / entries));
        for (std::size_t i = 0; i < total; ++i) {
            if (cls_[i] == paved && scratch2_[i] > F(concrete_ratio)) { cls_[i] = concrete; scratch1_[i] = 0.f; continue; }
            const float ratio = std::clamp(scratch1_[i], 0.25f, 4.f);
            scratch1_[i] = log_table[Z(static_cast<int>((ratio - 0.25f) * (entries / 3.75f) + 0.5f))];
        }
        return smooth(scratch1_.data(), tone_.data(), n_);
    }
    // [1 2 1]/4 twice per axis = [1 4 6 4 1]/16, edge clamp. One pass; in != out.
    bool smooth(const float* in, float* out, int size) {
        const std::size_t w = Z(size);
        std::vector<float> ring(5 * w);
        const auto horizontal = [&](int row) {
            const float* p = in + Z(row) * w;
            float* o = ring.data() + Z(row % 5) * w;
            const auto get = [&](int j) { return p[Z(std::clamp(j, 0, size - 1))]; };
            for (int j = 0; j < std::min(2, size); ++j) o[j] = (get(j - 2) + 4 * get(j - 1) + 6 * get(j) + 4 * get(j + 1) + get(j + 2)) * (1.f / 16);
            for (std::size_t j = 2; j + 2 < w; ++j) o[j] = (p[j - 2] + p[j + 2] + 4 * (p[j - 1] + p[j + 1]) + 6 * p[j]) * (1.f / 16);
            for (int j = std::max(2, size - 2); j < size; ++j) o[j] = (get(j - 2) + 4 * get(j - 1) + 6 * get(j) + 4 * get(j + 1) + get(j + 2)) * (1.f / 16);
        };
        int done = -1;
        for (int i = 0; i < size; ++i) {
            if ((i & 63) == 0 && stop()) return false;
            for (const int need = std::min(i + 2, size - 1); done < need;) horizontal(++done);
            const auto line = [&](int row) { return ring.data() + Z(std::clamp(row, 0, size - 1) % 5) * w; };
            const float* a = line(i - 2); const float* b = line(i - 1); const float* c = line(i); const float* e = line(i + 1); const float* f = line(i + 2);
            float* o = out + Z(i) * w;
            for (std::size_t j = 0; j < w; ++j) o[j] = (a[j] + f[j] + 4 * (b[j] + e[j]) + 6 * c[j]) * (1.f / 16);
        }
        return true;
    }
    // Square dilation by k samples. in != out.
    void dilate(const u8* in, u8* out, int k) {
        const std::size_t w = Z(n_);
        std::vector<u8> line(w);
        std::vector<int> count(w, 0);
        const auto horizontal = [&](int row) {
            const u8* p = in + Z(row) * w;
            int last = -(1 << 29);
            for (int j = 0; j < n_; ++j) { if (p[j]) last = j; line[Z(j)] = j - last <= k ? 1 : 0; }
            last = 1 << 29;
            for (int j = n_ - 1; j >= 0; --j) { if (p[j]) last = j; if (last - j <= k) line[Z(j)] = 1; }
        };
        for (int i = 0; i <= std::min(k, n_ - 1); ++i) { horizontal(i); for (std::size_t j = 0; j < w; ++j) count[j] += line[j]; }
        for (int i = 0; i < n_; ++i) {
            u8* o = out + Z(i) * w;
            for (std::size_t j = 0; j < w; ++j) o[j] = count[j] > 0 ? 1 : 0;
            if (i + k + 1 < n_) { horizontal(i + k + 1); for (std::size_t j = 0; j < w; ++j) count[j] += line[j]; }
            if (i - k >= 0) { horizontal(i - k); for (std::size_t j = 0; j < w; ++j) count[j] -= line[j]; }
        }
    }

    // ---- stage 2a ---------------------------------------------------------------
    // What a plain class grid does not carry: paving direction (structure tensor of
    // the pavement outline), edge lights every 60 m along pavement edges, and the
    // graded shoulder strip beside pavement.
    bool pavement() {
        const std::size_t w = Z(n_), total = w * w;
        bool any = false;
        for (std::size_t i = 0; i < total; ++i) { const float v = is_paved[cls_[i]] ? 1.f : 0.f; scratch1_[i] = v; any |= v > 0; }
        if (!any) return !stop();
        if (!smooth(scratch1_.data(), scratch2_.data(), n_) || !smooth(scratch2_.data(), scratch1_.data(), n_)) return false;
        const float* m = scratch1_.data();
        double sum_cross = 0, sum_square = 0; bool any_rim = false;
        for (int i = 0; i < n_; ++i) {
            if ((i & 63) == 0 && stop()) return false;
            const int up = std::max(i - 1, 0), down = std::min(i + 1, n_ - 1);
            const u8* row = cls_.data() + at(i, 0);
            const u8* above = cls_.data() + at(up, 0);
            const u8* below = cls_.data() + at(down, 0);
            for (int j = 0; j < n_; ++j) {
                if (!is_paved[row[j]]) continue;
                const int left = std::max(j - 1, 0), right = std::min(j + 1, n_ - 1);
                if (is_paved[above[j]] && is_paved[below[j]] && is_paved[row[left]] && is_paved[row[right]]) continue;
                // Rim sample: tangent t = (-gx, gy) in (row, col); doubled-angle mean.
                const double gy = (m[at(down, j)] - m[at(up, j)]) / (down - up), gx = (m[at(i, right)] - m[at(i, left)]) / (right - left);
                const double ty = -gx, tx = gy;
                sum_cross += 2.0 * ty * tx; sum_square += ty * ty - tx * tx; any_rim = true;
                const double tn = ty * rn_ + tx * un_, te = ty * re_ + tx * ue_; // Tangent in world axes.
                const double yl = y(i), xl = y(j);
                const double wn = cn_ + yl * rn_ + xl * un_, we = ce_ + yl * re_ + xl * ue_;
                const double q = std::abs(tn) >= std::abs(te) ? wn : we;
                const double step = d_ * std::max(std::abs(tn), std::abs(te)) / (std::hypot(tn, te) + 1e-9); // Advance of q per rim sample.
                const double phase = q / light_spacing_m;
                if ((phase - std::floor(phase)) * light_spacing_m < step)
                    points_.push_back({yl, xl, height_[at(i, j)] + 0.4, light_rcs * (0.5 + hash01(i, j, 3)), 0.0, true});
            }
        }
        if (any_rim) {
            const double angle = 0.5 * std::atan2(sum_cross, sum_square);
            pave_row_ = std::cos(angle); pave_col_ = std::sin(angle); // Unit vector (row, col).
        }
        mask_.resize(total); mask2_.resize(total);
        for (std::size_t i = 0; i < total; ++i) mask_[i] = is_paved[cls_[i]] ? 1 : 0;
        dilate(mask_.data(), mask2_.data(), std::max(static_cast<int>(std::lround(shoulder_m / d_)), 1));
        for (std::size_t i = 0; i < total; ++i) if (mask2_[i] && (cls_[i] == grass || cls_[i] == desert)) cls_[i] = gravel;
        return !stop();
    }

    // ---- stage 2 ----------------------------------------------------------------
    // The scene's heights carry no unit boxes: each object gets a procedural solid
    // (walls snapped to their exact ground range) and its own point returns.
    bool objects() {
        const std::size_t total = Z(n_) * Z(n_);
        ground_cls_ = cls_;
        flags_.assign(total, 0);
        classify(scene_, boxes_, movers_);
        if (boxes_.empty() && movers_.empty()) return !stop();
        offset_.assign(total, 0.f);
        for (auto* list : {&boxes_, &movers_}) for (auto& b : *list) b.base = height_[at(nearest(to_range(b.n, b.e)), nearest(to_cross(b.n, b.e)))];
        std::vector<Scatterer> scatterers;
        for (const auto& b : boxes_) {
            if (stop()) return false;
            const double yaw = b.yaw_deg * radians, cs = std::cos(yaw), sn = std::sin(yaw);
            const double la = cs * rn_ + sn * re_, lc = -sn * rn_ + cs * re_; // Look direction in the object frame.
            burn(b, cs, sn, la, lc, false);
            scatterers.clear();
            switch (b.kind) {
                case Kind::tank: tank_points(b, la, lc, scatterers); break;
                case Kind::aircraft: aircraft_points(b, la, lc, std::max(d_, 0.3), scatterers); break;
                case Kind::vehicle: vehicle_points(b, la, lc, scatterers); break;
                case Kind::metal: box_points(b, la, lc, tan_depression_, true, scatterers); break;
                default: box_points(b, la, lc, tan_depression_, false, scatterers); break;
            }
            for (const auto& p : scatterers) {
                const double north = b.n + p.a * cs - p.c * sn, east = b.e + p.a * sn + p.c * cs;
                points_.push_back({to_range(north, east), to_cross(north, east), b.base + p.z, p.rcs, p.delay, p.ground});
            }
        }
        for (const auto& b : movers_) {
            const double yaw = b.yaw_deg * radians, cs = std::cos(yaw), sn = std::sin(yaw);
            burn(b, cs, sn, cs * rn_ + sn * re_, -sn * rn_ + cs * re_, true);
        }
        return !stop();
    }
    void burn(const Box& b, double cs, double sn, double la, double lc, bool is_mover) {
        const double d = d_;
        const double L = std::max(b.length, 1.5 * d), W = std::max(b.width, 1.5 * d);
        const double yc = to_range(b.n, b.e), xc = to_cross(b.n, b.e);
        const double reach = 0.5 * std::hypot(L, W) + 2 * d, centre = (n_ - 1) / 2.0;
        const int a0 = std::max(0, static_cast<int>(std::floor((yc - reach) / d + centre)));
        const int a1 = std::min(n_, static_cast<int>(std::ceil((yc + reach) / d + centre)) + 1);
        const int b0 = std::max(0, static_cast<int>(std::floor((xc - reach) / d + centre)));
        const int b1 = std::min(n_, static_cast<int>(std::ceil((xc + reach) / d + centre)) + 1);
        if (a0 >= a1 || b0 >= b1) return;
        const int rows = a1 - a0, cols = b1 - b0;
        const std::size_t cells = Z(rows) * Z(cols);
        const double ax = cs * un_ + sn * ue_, cx = -sn * un_ + cs * ue_;
        const bool snap_box = std::min(L, W) >= 3.0 * d;
        const bool vehicle_shape = b.kind == Kind::vehicle && snap_box;
        bool snapped = false;
        u8 surface = metal;
        AircraftShape shape{}; VehicleProfile profile{}; std::array<double, 4> phase{};
        double inner_roof = 0;
        if (b.kind == Kind::tank) { inner_roof = tank_roof(b); surface = roof; snapped = true; }
        else if (b.kind == Kind::aircraft) {
            shape = aircraft_shape(b); surface = airframe;
            Rng rng = object_rng(b, 8);
            for (auto& p : phase) p = rng.uniform(0.0, 2.0 * pi);
        } else if (vehicle_shape) { profile = vehicle_profile(b); surface = metal; }
        else {
            snapped = snap_box;
            if (b.kind == Kind::building || b.kind == Kind::tower || b.kind == Kind::shelter) surface = roof_is_rough(b) ? roof_rough : roof;
        }
        inside_.assign(cells, 0); update_.assign(cells, 0); top_.assign(cells, 0.f);
        if (snapped) { enter_.assign(cells, 0.f); leave_.assign(cells, 0.f); }
        const double sa = la >= 0 ? 1.0 : -1.0, sc = lc >= 0 ? 1.0 : -1.0;
        const double ia = 1.0 / std::max(std::abs(la), 1e-6), ic = 1.0 / std::max(std::abs(lc), 1e-6);
        bool any = false;
        for (int r = 0; r < rows; ++r) for (int c = 0; c < cols; ++c) {
            const double dy = y(a0 + r) - yc, dx = y(b0 + c) - xc;
            const double along = dy * la + dx * ax, across = dy * lc + dx * cx;
            const std::size_t k = Z(r) * Z(cols) + Z(c);
            bool in = false; double top = 0;
            if (b.kind == Kind::tank) {
                const double radius = L / 2.0, rr = dy * dy + dx * dx;
                in = rr <= radius * radius;
                top = rr <= (radius - 0.5) * (radius - 0.5) ? inner_roof : b.height;
                const double half = std::sqrt(std::max(radius * radius - dx * dx, 0.0));
                enter_[k] = F(dy + half); leave_[k] = F(half - dy);
            } else if (b.kind == Kind::aircraft) {
                // Slightly warped outline: the shadow of a real airframe is never a clean drawing.
                const double wa = along + 0.30 * std::sin(across * 1.9 + phase[0]) + 0.18 * std::sin(along * 3.1 + phase[1]);
                const double wc = across + 0.30 * std::sin(along * 1.7 + phase[2]) + 0.18 * std::sin(across * 2.9 + phase[3]);
                top = aircraft_height(shape, wa, wc, 1.5 * d);
                in = top > 0;
            } else {
                in = std::abs(along) <= L / 2 && std::abs(across) <= W / 2;
                top = vehicle_shape ? vehicle_height(b, profile, along) : roof_height(b, W, across);
                if (snapped) {
                    enter_[k] = F(std::min((along * sa + L / 2) * ia, (across * sc + W / 2) * ic));
                    leave_[k] = F(std::min((L / 2 - along * sa) * ia, (W / 2 - across * sc) * ic));
                }
            }
            if (!in) continue;
            any = true; inside_[k] = 1;
            const float level = F(b.base + top);
            if (level > height_[at(a0 + r, b0 + c)] + 0.05f) { update_[k] = 1; top_[k] = level; }
        }
        if (!any) return;
        if (snapped) {
            // Entry / exit samples take the wall's exact ground range (no staircase).
            const float df = F(d);
            const auto cell = [&](int r, int c) { return Z(r) * Z(cols) + Z(c); };
            std::vector<u8>& entry = entry_; std::vector<u8>& exit = exit_;
            entry.assign(cells, 0); exit.assign(cells, 0);
            for (int r = 1; r < rows; ++r) for (int c = 0; c < cols; ++c) {
                const std::size_t k = cell(r, c);
                entry[k] = update_[k] && enter_[k] < df && enter_[k] >= 0 && enter_[k] + leave_[k] >= 2 * df && !inside_[cell(r - 1, c)];
            }
            for (int r = 0; r + 1 < rows; ++r) for (int c = 0; c < cols; ++c) {
                const std::size_t k = cell(r, c);
                exit[k] = update_[k] && leave_[k] < df && leave_[k] >= 0 && enter_[k] + leave_[k] >= 2 * df && !entry[k] && !inside_[cell(r + 1, c)];
            }
            for (int r = 0; r < rows; ++r) for (int c = 0; c < cols; ++c) if (entry[cell(r, c)]) offset_[at(a0 + r, b0 + c)] = -enter_[cell(r, c)];
            for (int r = 1; r < rows; ++r) for (int c = 0; c < cols; ++c) if (entry[cell(r, c)]) offset_[at(a0 + r - 1, b0 + c)] = df - enter_[cell(r, c)] - 0.03f * df;
            for (int r = 0; r < rows; ++r) for (int c = 0; c < cols; ++c) if (exit[cell(r, c)]) offset_[at(a0 + r, b0 + c)] = leave_[cell(r, c)];
            for (int r = 0; r + 1 < rows; ++r) for (int c = 0; c < cols; ++c) if (exit[cell(r, c)]) offset_[at(a0 + r + 1, b0 + c)] = -(df - leave_[cell(r, c)]) + 0.03f * df;
        }
        for (int r = 0; r < rows; ++r) for (int c = 0; c < cols; ++c) {
            const std::size_t k = Z(r) * Z(cols) + Z(c), g = at(a0 + r, b0 + c);
            if (update_[k]) { height_[g] = top_[k]; cls_[g] = surface; flags_[g] |= boxed; }
            if (is_mover && inside_[k]) flags_[g] |= mover_body;
        }
    }

    // ---- stage 3 ----------------------------------------------------------------
    // Tree crowns as a volume layer over class 3 (one hashed tree per 6 m ground
    // cell, ground-fixed), then a short march towards the radar for the foliage
    // path length of the ground (soft, ragged shadow) and of the crown scatterers.
    struct Tree { std::int64_t ki{}, kj{}; double north{}, east{}; float radius{}, height{}, c2{}, s2{}, c3{}, s3{}, c5{}, s5{}; bool used{}, present{}; };
    const Tree& tree(std::vector<Tree>& cache, std::int64_t ki, std::int64_t kj) const {
        Tree& t = cache[Z(((ki & 63) << 6) | (kj & 63))];
        if (t.used && t.ki == ki && t.kj == kj) return t;
        t.used = true; t.ki = ki; t.kj = kj;
        t.north = (static_cast<double>(ki) + 0.15 + 0.7 * hash01(ki, kj, 1)) * forest_cell_m;
        t.east = (static_cast<double>(kj) + 0.15 + 0.7 * hash01(ki, kj, 2)) * forest_cell_m;
        t.radius = F(forest_cell_m * (0.50 + 0.40 * hash01(ki, kj, 3)));
        t.height = F(forest_height * (0.65 + 0.6 * hash01(ki, kj, 4)));
        const double ph = 6.2832 * hash01(ki, kj, 6);
        t.c2 = F(std::cos(ph)); t.s2 = F(std::sin(ph)); t.c3 = F(std::cos(2.3 * ph)); t.s3 = F(std::sin(2.3 * ph));
        t.c5 = F(std::cos(4.1 * ph)); t.s5 = F(std::sin(4.1 * ph));
        // The trunk must stand in forest.
        t.present = hash01(ki, kj, 5) < forest_density && mask_[at(nearest(to_range(t.north, t.east)), nearest(to_cross(t.north, t.east)))];
        return t;
    }
    float crown_height(int row, int col) const noexcept { // Height of the crown scatterer above the ground.
        const std::size_t g = at(row, col);
        const float bottom = crown_bottom_[g];
        return bottom + (crown_top_[g] - bottom) * (0.5f + 0.5f * F(unit(pixel(row, col, salt_white2))));
    }
    // Crown of one tree over the ground point (dn, de) metres from its trunk:
    // a lobed outline, radius * (1 + .18 cos(2a + p) + .12 cos(3a + 2.3p) + .08 cos(5a + 4.1p)),
    // under half an ellipsoid. False outside the crown.
    static bool crown(const Tree& t, float dn, float de, float& top, float& bottom) noexcept {
        const float rr = dn * dn + de * de, widest = t.radius * 1.38f;
        if (rr >= widest * widest) return false;
        float c1 = 1, s1 = 0;
        if (rr > 1e-12f) { const float inverse = 1.f / std::sqrt(rr); c1 = dn * inverse; s1 = de * inverse; }
        const float c2 = c1 * c1 - s1 * s1, s2 = 2 * s1 * c1, c3 = c2 * c1 - s2 * s1, s3 = s2 * c1 + c2 * s1;
        const float c5 = c3 * c2 - s3 * s2, s5 = s3 * c2 + c3 * s2;
        const float radius = t.radius * (1.f + 0.18f * (c2 * t.c2 - s2 * t.s2) + 0.12f * (c3 * t.c3 - s3 * t.s3) + 0.08f * (c5 * t.c5 - s5 * t.s5));
        const float q = rr / (radius * radius);
        if (!(q < 1.f)) return false;
        const float s = std::sqrt(1.f - q);
        top = t.height * (0.55f + 0.45f * s); bottom = t.height * (0.55f - 0.45f * s);
        return true;
    }
    // The game's own trees, one crown each, into the raw crown grids (top 0 =
    // none). A crown narrower than the sample spacing still marks its sample.
    bool plant() {
        const double centre = (n_ - 1) / 2.0;
        int count = 0;
        for (const auto& source : scene_.trees) {
            if ((++count & 4095) == 0 && stop()) return false;
            if (!std::isfinite(source.n) || !std::isfinite(source.e) || !(source.height >= SarScene::minimum_tree_height_m) || !(source.radius > 0)) continue;
            Tree t;
            t.north = source.n; t.east = source.e;
            t.radius = F(std::clamp<double>(source.radius, SarScene::minimum_tree_radius_m, SarScene::maximum_tree_radius_m));
            t.height = F(std::min<double>(source.height, SarScene::maximum_tree_height_m));
            // Ground-fixed lobes: the same tree has the same outline in every picture.
            const double ph = 6.2832 * hash01(floor_int(source.n * 4), floor_int(source.e * 4), 6);
            t.c2 = F(std::cos(ph)); t.s2 = F(std::sin(ph)); t.c3 = F(std::cos(2.3 * ph)); t.s3 = F(std::sin(2.3 * ph));
            t.c5 = F(std::cos(4.1 * ph)); t.s5 = F(std::sin(4.1 * ph));
            const double yc = to_range(t.north, t.east), xc = to_cross(t.north, t.east), reach = t.radius * 1.38;
            const double row_f = yc / d_ + centre, col_f = xc / d_ + centre;
            if (row_f < -reach / d_ - 1 || col_f < -reach / d_ - 1 || row_f > n_ + reach / d_ || col_f > n_ + reach / d_) continue;
            const int r0 = std::max(0, static_cast<int>(std::ceil(row_f - reach / d_))), r1 = std::min(n_ - 1, static_cast<int>(std::floor(row_f + reach / d_)));
            const int c0 = std::max(0, static_cast<int>(std::ceil(col_f - reach / d_))), c1 = std::min(n_ - 1, static_cast<int>(std::floor(col_f + reach / d_)));
            bool marked = false;
            const auto mark = [&](int i, int j, float top, float bottom) {
                const std::size_t g = at(i, j);
                if (flags_[g] & boxed) return;
                crown_bottom_[g] = crown_top_[g] > 0 ? std::min(crown_bottom_[g], bottom) : bottom;
                crown_top_[g] = std::max(crown_top_[g], top);
                marked = true;
            };
            for (int i = r0; i <= r1; ++i) for (int j = c0; j <= c1; ++j) {
                // Offset of the sample from the trunk, in world north / east.
                const double dy = y(i) - yc, dx = y(j) - xc;
                float top = 0, bottom = 0;
                if (crown(t, F(dy * rn_ + dx * un_), F(dy * re_ + dx * ue_), top, bottom)) mark(i, j, top, bottom);
            }
            if (!marked) {
                const int i = static_cast<int>(std::nearbyint(row_f)), j = static_cast<int>(std::nearbyint(col_f));
                if (i >= 0 && j >= 0 && i < n_ && j < n_) mark(i, j, t.height, t.height * 0.10f);
            }
        }
        return true;
    }
    bool canopy() {
        const std::size_t w = Z(n_), total = w * w;
        mask_.resize(total); mask2_.resize(total);
        // Class 3 grows generated trees only where the game's own list is not
        // the whole forest (query unavailable, cut off, or a wide patch).
        const bool generate = !scene_.trees_known;
        bool forest_class = false;
        for (std::size_t i = 0; i < total; ++i) { mask_[i] = cls_[i] == forest ? 1 : 0; forest_class |= mask_[i] != 0; }
        table_ = sigma_table;
        const bool grow = generate && forest_class;
        if (!grow && scene_.trees.empty()) {
            if (forest_class) table_[forest] = forest_floor; // A known forest without a tree here: its floor.
            return !stop();
        }
        if (forest_class) table_[forest] = forest_floor;
        crown_top_.swap(scratch1_); crown_bottom_.swap(scratch2_);
        std::fill(crown_top_.begin(), crown_top_.end(), 0.f);
        std::fill(crown_bottom_.begin(), crown_bottom_.end(), 0.f);
        row_canopy_.assign(w, 0);
        if (!plant()) return false;
        if (grow) {
            dilate(mask_.data(), mask2_.data(), static_cast<int>(std::ceil(forest_cell_m / d_))); // Crowns overhang by up to one spacing.
            if (stop()) return false;
            std::vector<Tree> cache(4096);
            for (int i = 0; i < n_; ++i) {
                if ((i & 15) == 0 && stop()) return false;
                const u8* reach = mask2_.data() + at(i, 0);
                const double yl = y(i);
                for (int j = 0; j < n_; ++j) {
                    if (!reach[j] || (flags_[at(i, j)] & boxed)) continue;
                    const double xl = y(j);
                    const double pn = cn_ + yl * rn_ + xl * un_, pe = ce_ + yl * re_ + xl * ue_; // World metres: the trees are ground-fixed.
                    const std::int64_t ci = floor_int(pn / forest_cell_m), cj = floor_int(pe / forest_cell_m);
                    float top = crown_top_[at(i, j)], bottom = crown_bottom_[at(i, j)];
                    for (int da = -1; da <= 1; ++da) for (int db = -1; db <= 1; ++db) {
                        const Tree& t = tree(cache, ci + da, cj + db);
                        if (!t.present) continue;
                        float new_top = 0, new_bottom = 0;
                        if (!crown(t, F(pn - t.north), F(pe - t.east), new_top, new_bottom)) continue;
                        bottom = top > 0 ? std::min(bottom, new_bottom) : new_bottom;
                        top = std::max(top, new_top);
                    }
                    crown_top_[at(i, j)] = top; crown_bottom_[at(i, j)] = bottom;
                }
            }
        }
        // Leafy, uneven crown surface.
        float tallest = 0;
        for (int i = 0; i < n_; ++i) {
            if ((i & 63) == 0 && stop()) return false;
            float* top = crown_top_.data() + at(i, 0);
            const float* bottom = crown_bottom_.data() + at(i, 0);
            for (int j = 0; j < n_; ++j) {
                if (!(top[j] > 0)) continue;
                top[j] = bottom[j] + (top[j] - bottom[j]) * (1.f + 0.30f * (F(unit(pixel(i, j, salt_white))) - 0.5f));
                row_canopy_[Z(i)] = 1; tallest = std::max(tallest, top[j]);
            }
        }
        if (!(tallest > 0)) return !stop();
        has_canopy_ = true; tallest_crown_ = tallest;
        // Foliage path (m) of the ray radar -> a point z above the ground: march
        // towards the radar; s samples nearer, the ray is s * d * tan(depression) higher.
        decimation_ = total > 600000 ? 2 : 1;
        const int dec = decimation_, m = (n_ + dec - 1) / dec;
        const std::size_t mw = Z(m);
        coarse_ = m;
        std::vector<float> tops(mw * mw), bottoms(mw * mw), queries(mw * mw);
        std::vector<u8> row_has(mw, 0);
        int first_col = m, last_col = -1;
        float coarse_tallest = 0;
        for (int i = 0; i < m; ++i) {
            if (!row_canopy_[Z(i * dec)]) continue;
            for (int j = 0; j < m; ++j) {
                const std::size_t g = at(i * dec, j * dec), k = Z(i) * mw + Z(j);
                if (!(crown_top_[g] > 0)) continue;
                tops[k] = crown_top_[g]; bottoms[k] = crown_bottom_[g]; queries[k] = crown_height(i * dec, j * dec);
                row_has[Z(i)] = 1; first_col = std::min(first_col, j); last_col = std::max(last_col, j);
                coarse_tallest = std::max(coarse_tallest, tops[k]);
            }
        }
        path_ground_.assign(mw * mw, 0.f); path_crown_.assign(mw * mw, 0.f);
        if (last_col < first_col) return !stop();
        const double dd = d_ * dec;
        const auto tangent = [&](int i) { return (alt_ - href_) / (ground0_ + y(i * dec)); };
        const double least = std::max(tangent(m - 1), 1e-6);
        const double wanted = std::ceil(coarse_tallest / (dd * least)) + 1;
        const int steps = static_cast<int>(std::min(wanted, static_cast<double>(m)));
        const int stride = std::max(1, static_cast<int>(std::ceil(std::min(wanted, 1.0e9) / 64.0)));
        std::vector<float> hits_ground(mw), hits_crown(mw);
        const std::size_t j0 = Z(first_col), j1 = Z(last_col) + 1;
        for (int i = 1; i < m; ++i) {
            if ((i & 7) == 0 && stop()) return false;
            const double tr = tangent(i);
            std::fill(hits_ground.begin(), hits_ground.end(), 0.f);
            std::fill(hits_crown.begin(), hits_crown.end(), 0.f);
            const float* z = queries.data() + Z(i) * mw;
            const bool crown_row = row_has[Z(i)] != 0;
            bool any_hit = false;
            for (int s = 1; s <= std::min(steps, m - 1) && s <= i; s += stride) {
                if (!row_has[Z(i - s)]) continue;
                any_hit = true;
                const float rise = F(s * dd * tr);
                const float* t = tops.data() + Z(i - s) * mw;
                const float* b = bottoms.data() + Z(i - s) * mw;
                float* hg = hits_ground.data();
                for (std::size_t j = j0; j < j1; ++j) hg[j] += (b[j] < rise && rise < t[j]) ? 1.f : 0.f;
                if (!crown_row) continue;
                float* hc = hits_crown.data();
                for (std::size_t j = j0; j < j1; ++j) { const float zr = z[j] + rise; hc[j] += (b[j] < zr && zr < t[j]) ? 1.f : 0.f; }
            }
            if (!any_hit) continue;
            const float path = F(stride * dd * std::sqrt(1.0 + tr * tr));
            float* pg = path_ground_.data() + Z(i) * mw;
            float* pc = path_crown_.data() + Z(i) * mw;
            for (std::size_t j = j0; j < j1; ++j) { pg[j] = hits_ground[j] * path; pc[j] = hits_crown[j] * path; }
        }
        return !stop();
    }

    // ---- ground texture ---------------------------------------------------------
    float lattice(double u, double v) const noexcept { // Smoothstep-interpolated lattice noise.
        const std::int64_t iu = floor_int(u), iv = floor_int(v);
        float fu = F(u - static_cast<double>(iu)), fv = F(v - static_cast<double>(iv));
        fu = fu * fu * (3.f - 2.f * fu); fv = fv * fv * (3.f - 2.f * fv);
        const std::size_t a = Z(iu & 255), b = Z(iv & 255), a1 = (a + 1) & 255, b1 = (b + 1) & 255;
        const float* t = noise_.data();
        return (1 - fu) * ((1 - fv) * t[a * 256 + b] + fv * t[a * 256 + b1]) + fu * ((1 - fv) * t[a1 * 256 + b] + fv * t[a1 * 256 + b1]);
    }
    bool make_fractal(Fractal& f, double lam_lo, double lam_hi, double beta, int salt) {
        std::vector<double> lams;
        for (double lam = lam_hi; lam >= lam_lo * 0.999; lam *= 0.5) lams.push_back(lam);
        double sum = 0;
        for (const double lam : lams) sum += std::pow(lam, beta - 2.0);
        for (std::size_t k = 0; k < lams.size(); ++k) {
            const double lam = lams[k];
            if (lam < 2.5 * d_) continue; // Finer than the grid carries.
            const float weight = F(std::sqrt(std::pow(lam, beta - 2.0) / sum) / 0.69);
            const int octave = salt * 16 + static_cast<int>(k);
            const double shift_u = 17.3 * octave, shift_v = 41.7 * octave;
            const int step = static_cast<int>(std::clamp(lam / (4.0 * d_), 1.0, 64.0));
            if (step == 1) { f.direct.push_back({lam, shift_u, shift_v, weight}); continue; }
            auto group = std::find_if(f.groups.begin(), f.groups.end(), [&](const Fractal::Group& g) { return g.step == step; });
            if (group == f.groups.end()) {
                f.groups.push_back({});
                group = f.groups.end() - 1;
                group->step = step; group->width = (n_ + step - 1) / step + 1;
                group->low.assign(Z(group->width) * Z(group->width), 0.f);
            }
            const int width = group->width;
            for (int a = 0; a < width; ++a) {
                if ((a & 31) == 0 && stop()) return false;
                const double yy = y(a * step);
                float* line = group->low.data() + Z(a) * Z(width);
                for (int b = 0; b < width; ++b) {
                    const double xx = y(b * step);
                    line[b] += weight * lattice((cn_ + yy * rn_ + xx * un_) / lam + shift_u, (ce_ + yy * re_ + xx * ue_) / lam + shift_v);
                }
            }
        }
        return true;
    }
    void fractal_row(const Fractal& f, int row, float* out, std::vector<float>& low_line) const {
        const std::size_t w = Z(n_);
        std::fill(out, out + w, 0.f);
        const double yy = y(row);
        for (const auto& o : f.direct) {
            const double u0 = (cn_ + yy * rn_ + y(0) * un_) / o.lam + o.shift_u, v0 = (ce_ + yy * re_ + y(0) * ue_) / o.lam + o.shift_v;
            const double du = d_ * un_ / o.lam, dv = d_ * ue_ / o.lam;
            for (std::size_t j = 0; j < w; ++j) out[j] += o.weight * lattice(u0 + static_cast<double>(j) * du, v0 + static_cast<double>(j) * dv);
        }
        for (const auto& g : f.groups) {
            const int step = g.step;
            const std::size_t gw = Z(g.width);
            const int a = row / step;
            const float wy = F(static_cast<double>(row - a * step) / step);
            const float* p = g.low.data() + Z(a) * gw;
            const float* q = p + gw;
            low_line.resize(gw);
            for (std::size_t b = 0; b < gw; ++b) low_line[b] = p[b] * (1 - wy) + q[b] * wy;
            const float inverse = 1.f / F(step);
            std::size_t j = 0;
            for (std::size_t b = 0; b + 1 < gw && j < w; ++b) {
                const float base = low_line[b], slope = (low_line[b + 1] - base) * inverse;
                const std::size_t end = std::min(j + Z(step), w);
                for (int k = 0; j < end; ++j, ++k) out[j] += base + slope * F(k);
            }
        }
    }
    float fractal_at(const Fractal& f, int row, int col) const noexcept { // Direct evaluation at one sample.
        const double yy = y(row), xx = y(col);
        const double north = cn_ + yy * rn_ + xx * un_, east = ce_ + yy * re_ + xx * ue_;
        float value = 0;
        for (const auto& o : f.direct) value += o.weight * lattice(north / o.lam + o.shift_u, east / o.lam + o.shift_v);
        return value;
    }

    // ---- stages 4-7 -------------------------------------------------------------
    void splat(std::vector<float>& target, double position, double column, double weight) noexcept { // Bilinear scatter-add.
        if (!(weight > 0) || !(position >= 0) || !(column >= 0)) return;
        const auto k = static_cast<std::int64_t>(position), c = static_cast<std::int64_t>(column);
        if (k >= bins_ || c >= n_ - 1) return;
        const double f = position - static_cast<double>(k), g = column - static_cast<double>(c);
        float* p = target.data() + Z(k) * Z(n_) + Z(c);
        p[0] += F(weight * (1 - f) * (1 - g)); p[1] += F(weight * (1 - f) * g);
        p += n_;
        p[0] += F(weight * f * (1 - g)); p[1] += F(weight * f * g);
    }
    bool surface() {
        const std::size_t w = Z(n_);
        const double d = d_, alt = alt_, centre = (n_ - 1) / 2.0;
        // Slant bins: range of every sample from the row extremes of the height.
        double nearest_range = 1e300, farthest_range = 0;
        for (int i = 0; i < n_; ++i) {
            const float* h = height_.data() + at(i, 0);
            float lowest = h[0], highest = h[0];
            for (std::size_t j = 1; j < w; ++j) { lowest = std::min(lowest, h[j]); highest = std::max(highest, h[j]); }
            const double g = ground0_ + y(i);
            const double drop_low = alt - highest, drop_high = alt - lowest; // drop_low <= drop_high
            const double least = drop_low > 0 ? drop_low : drop_high < 0 ? -drop_high : 0.0, most = std::max(std::abs(drop_low), std::abs(drop_high));
            nearest_range = std::min(nearest_range, std::hypot(g - d, least));
            farthest_range = std::max(farthest_range, std::hypot(g + d, most));
        }
        range0_ = nearest_range - 2.0 * dr_ - tallest_crown_;
        const double wanted = std::ceil((farthest_range - range0_) / dr_) + 4;
        if (!(wanted < 3.0 * n_ + 4096)) return false; // Relief the slant image cannot hold.
        bins_ = static_cast<int>(wanted);
        const std::size_t slant = Z(bins_ + 2) * w;
        diffuse_.assign(slant, 0.f); spec_.assign(slant, 0.f);
        if (stop()) return false;
        hs_.resize(w * w);
        if (!smooth(height_.data(), hs_.data(), n_)) return false;

        // Ground-fixed texture fields.
        auto t0 = Clock::now();
        const auto texture_lap = [&](bool restart) {
            const auto now = Clock::now();
            if (!restart) times_.ms[SarBuildTimings::texture] += std::chrono::duration<double, std::milli>(now - t0).count();
            t0 = now;
        };
        {
            Rng rng(0x5a17c0deull + static_cast<std::uint64_t>(options_.ground_seed) * 0x9e3779b97f4a7c15ull);
            noise_.resize(256 * 256);
            for (auto& v : noise_) v = F(rng.normal(0.0, 1.0));
        }
        Fractal fine, large, clump;
        if (!make_fractal(fine, 2.0, 48.0, 1.7, 1) || !make_fractal(large, 96.0, 1536.0, 2.6, 2)) return false;
        if (has_canopy_) { // Leaf clumps, evaluated at crown samples only.
            for (double lam = 4.8; lam >= 1.2 * 0.999; lam *= 0.5) {
                const int k = lam > 4 ? 0 : lam > 2 ? 1 : 2;
                if (lam >= 2.5 * d) clump.direct.push_back({lam, 17.3 * (48 + k), 41.7 * (48 + k), F(std::sqrt(1.0 / 3.0) / 0.69)});
            }
        }
        // Streaks along the paving / mowing direction: 1-D noise across it.
        const double pr = pave_row_, pc = pave_col_;
        const double streak_half = 0.75 * (2.0 * n_) * d + 4.0;
        const int streak_last = static_cast<int>(2 * streak_half / 0.5) + 8;
        std::vector<float> streak(Z(streak_last) + 8);
        {
            Rng rng(0x57e4a5ull + static_cast<std::uint64_t>(options_.ground_seed) * 0xc2b2ae3d27d4eb4full);
            std::vector<double> raw(streak.size());
            for (auto& v : raw) v = rng.normal(0.0, 1.0);
            const auto count = static_cast<std::int64_t>(raw.size());
            const auto get = [&](std::int64_t i) { return i >= 0 && i < count ? raw[Z(i)] : 0.0; };
            for (std::int64_t i = 0; i < count; ++i) {
                const double narrow = (get(i - 1) + get(i) + get(i + 1)) / 3.0;
                double wide = 0;
                for (std::int64_t k = -4; k <= 4; ++k) wide += get(count - 1 - (i + k));
                streak[Z(i)] = F(0.6 * narrow * 1.7 + 0.8 * (wide / 9.0) * 3.0);
            }
        }
        texture_lap(false);

        // Backscatter tables: a * cos^p by cosine, and where the mirror lobe matters.
        constexpr int lut_size = 1024;
        std::vector<float> lut(Z(surface_count) * Z(lut_size + 2));
        std::array<float, surface_count> mirror_cos{};
        for (int c = 0; c < surface_count; ++c) {
            const Sigma& t = table_[Z(c)];
            for (int k = 0; k <= lut_size + 1; ++k)
                lut[Z(c) * Z(lut_size + 2) + Z(k)] = F(t.a * std::pow(std::min(static_cast<double>(k) / lut_size, 1.0), static_cast<double>(t.p)));
            mirror_cos[Z(c)] = t.s > 0 ? F(std::cos(std::min(4.5 * t.w_deg, 90.0) * radians)) : 2.f;
        }
        // Object points by row; visibility is tested against the shadow horizon of their row.
        std::vector<RowPoint> row_points;
        row_points.reserve(points_.size());
        for (const auto& p : points_) {
            const double rowf = p.y / d + centre, colf = p.x / d + centre;
            if (!(rowf >= 0 && rowf <= n_ - 1 && colf >= 0 && colf <= n_ - 1) || !(p.rcs > 0)) continue;
            const double g = ground0_ + p.y;
            RowPoint q;
            q.row = static_cast<int>(rowf); q.col = static_cast<int>(std::nearbyint(colf));
            q.range = std::sqrt(g * g + (alt - p.z) * (alt - p.z)) + p.delay; q.colf = colf; q.z = p.z; q.tangent = (p.z - alt) / g;
            q.rcs = F(p.rcs); q.ground = p.ground;
            row_points.push_back(q);
        }
        points_.clear(); points_.shrink_to_fit();
        std::stable_sort(row_points.begin(), row_points.end(), [](const RowPoint& a, const RowPoint& b) { return a.row < b.row; });
        std::size_t next_point = 0;
        const double point_tolerance = (0.4 + 2.0 * d * tan_depression_) / ground0_;

        // Pavement lanes / slabs.
        const double joint_half = std::max(0.12, 0.35 * d), joint_tone = std::min(1.0, 0.12 / joint_half) * 0.55, lane_fade = std::min(1.0, 1.2 / d);
        const float lip = F(pavement_edge * std::min(1.0, 0.6 / d));
        std::vector<u8> row_paved(w, 0);
        for (int i = 0; i < n_; ++i) {
            const u8* c0 = ground_cls_.data() + at(i, 0);
            u8 any = 0;
            for (std::size_t j = 0; j < w; ++j) any |= static_cast<u8>(is_paved[c0[j]]);
            row_paved[Z(i)] = any;
        }
        const bool has_offset = !offset_.empty();
        const double inv_dr = 1.0 / dr_, inv_d = 1.0 / d;
        const float crown_gain = F(canopy_gamma * std::pow(std::sin(depression_), 1.7) * d * d);
        const int dec = decimation_;

        std::vector<double> horizon(w, -1e300), range_near(w), range_far(w);
        std::vector<float> drop_near(w), drop_far(w), lit_near(w, 1.f), lit_far(w), through_near(w, 1.f), through_far(w, 1.f);
        std::vector<float> slope(w), stretch(w), cosine(w), fine_row(w), large_row(w), lane_row(w, 0.f), low_line;
        std::vector<u8> edge_near(w, 0), edge_far(w, 0);
        bool lanes_dirty = false, edges_dirty = false;

        struct Exact { float slope, stretch, cosine, gus, gvs; double step, cosd; bool steep; };
        const auto column_gradient = [&](const float* grid, int row, int col) {
            const float* p = grid + at(row, 0);
            return col == 0 ? (p[1] - p[0]) * inv_d : col == n_ - 1 ? (p[col] - p[col - 1]) * inv_d : (p[col + 1] - p[col - 1]) * (0.5 * inv_d);
        };
        const auto row_gradient = [&](const float* grid, int row, int col) {
            const int up = std::max(row - 1, 0), down = std::min(row + 1, n_ - 1);
            return (grid[at(down, col)] - grid[at(up, col)]) * inv_d / (down - up);
        };
        // One facet (samples row-1 -> row) in full: snapped walls, steep faces, grid edges.
        const auto exact = [&](int row, int col, double ground) {
            Exact e{};
            const std::size_t j = Z(col);
            const double g1 = ground + (has_offset ? offset_[at(row, col)] : 0.f), g0 = ground - d + (has_offset ? offset_[at(row - 1, col)] : 0.f);
            e.step = std::max(g1 - g0, 0.01 * d);
            const double dh = static_cast<double>(height_[at(row, col)]) - height_[at(row - 1, col)];
            const double hv = dh / e.step;
            e.steep = std::abs(hv) > 1.5;
            double hu;
            if (e.steep) {
                const double gus = 0.5 * (std::abs(column_gradient(hs_.data(), row, col)) + std::abs(column_gradient(hs_.data(), row - 1, col)));
                const double gvs = 0.5 * (row_gradient(hs_.data(), row, col) + row_gradient(hs_.data(), row - 1, col));
                e.gus = F(gus); e.gvs = F(gvs);
                hu = hv * std::clamp(gus / std::max(std::abs(gvs), 1e-3), 0.0, 4.0);
            } else hu = std::clamp(0.5 * (column_gradient(height_.data(), row, col) + column_gradient(height_.data(), row - 1, col)), -8.0, 8.0);
            const double norm = std::sqrt(1.0 + hu * hu + hv * hv);
            const double rmid = 0.5 * (range_far[j] + range_near[j]);
            e.cosd = 0.5 * (g1 + g0) / rmid;
            const double sind = 0.5 * (static_cast<double>(drop_far[j]) + drop_near[j]) / rmid;
            e.slope = F(hv); e.stretch = F(norm); e.cosine = F(std::clamp((hv * e.cosd + sind) / norm, 0.0, 1.0));
            return e;
        };

        for (int i = 0; i < n_; ++i) {
            if ((i & 7) == 0) {
                if (stop()) return false;
                report(0.18f + 0.28f * static_cast<float>(i) / static_cast<float>(n_));
            }
            const double ground = ground0_ + y(i);
            const float* hc = height_.data() + at(i, 0);
            const u8* cc = cls_.data() + at(i, 0);
            u8* fc = flags_.data() + at(i, 0);
            const float* oc = has_offset ? offset_.data() + at(i, 0) : nullptr;
            // Shadow: lit only on the running maximum of the elevation tangent.
            {
                const double inverse = 1.0 / ground;
                double* m = horizon.data(); double* rf = range_far.data(); float* df = drop_far.data(); float* lf = lit_far.data();
                if (!oc) for (std::size_t j = 0; j < w; ++j) {
                    const double drop = alt - hc[j], t = -drop * inverse;
                    double top = m[j];
                    if (t > top) { top = t; m[j] = t; }
                    lf[j] = t >= top - 1e-9 ? 1.f : 0.f;
                    rf[j] = std::sqrt(ground * ground + drop * drop); df[j] = F(drop);
                } else for (std::size_t j = 0; j < w; ++j) {
                    const double g = ground + oc[j], drop = alt - hc[j], t = -drop / g;
                    double top = m[j];
                    if (t > top) { top = t; m[j] = t; }
                    lf[j] = t >= top - 1e-9 ? 1.f : 0.f;
                    rf[j] = std::sqrt(g * g + drop * drop); df[j] = F(drop);
                }
            }
            // Foliage transmission of the ground (leaf gaps make the edges ragged).
            if (has_canopy_) {
                const float* pg = path_ground_.data() + Z(i / dec) * Z(coarse_);
                float* tf = through_far.data();
                for (int j = 0; j < n_; ++j) {
                    const float path = pg[j / dec];
                    tf[j] = path > 0 ? std::max(std::exp(F(-canopy_kappa) * path * std::exp(0.5f * F(normal(pixel(i, j, salt_bead))))), F(canopy_floor)) : 1.f;
                }
                for (std::size_t j = 0; j < w; ++j) if (lit_far[j] == 0.f || tf[j] < 0.3f) fc[j] |= dark;
            } else for (std::size_t j = 0; j < w; ++j) if (lit_far[j] == 0.f) fc[j] |= dark;
            // Rough lip along pavement edges.
            const bool paved_here = row_paved[Z(i)] != 0;
            if (paved_here) {
                const u8* g0 = ground_cls_.data() + at(i, 0);
                const u8* above = ground_cls_.data() + at(std::max(i - 1, 0), 0);
                const u8* below = ground_cls_.data() + at(std::min(i + 1, n_ - 1), 0);
                for (int j = 0; j < n_; ++j) {
                    const bool p = is_paved[g0[j]] && is_paved[cc[j]];
                    edge_far[Z(j)] = p && !(is_paved[above[j]] && is_paved[below[j]] && is_paved[g0[std::max(j - 1, 0)]] && is_paved[g0[std::min(j + 1, n_ - 1)]]);
                }
                edges_dirty = true;
            } else if (edges_dirty) { std::fill(edge_far.begin(), edge_far.end(), u8{0}); }

            if (i > 0) {
                const float* hp = hc - w;
                const u8* cp = cc - w;
                const u8* fp = fc - w;
                const float* op = oc ? oc - w : nullptr;
                const float* tone = tone_.data() + at(i, 0);
                // Texture of this row.
                texture_lap(true);
                fractal_row(fine, i, fine_row.data(), low_line);
                fractal_row(large, i, large_row.data(), low_line);
                if (paved_here) {
                    const u8* g0 = ground_cls_.data() + at(i, 0);
                    const double yl = y(i);
                    std::int64_t last_u = std::numeric_limits<std::int64_t>::min(), last_v = last_u; bool last_concrete = false; double last_tone = 0;
                    for (int j = 0; j < n_; ++j) {
                        float value = 0;
                        if (is_paved[g0[j]] && is_paved[cc[j]]) {
                            // Paving lanes / tar seams (asphalt), slabs + joints (concrete).
                            const double xl = y(j), u = yl * pr + xl * pc, v = -yl * pc + xl * pr;
                            const bool conc = cc[j] == concrete;
                            const double cu = conc ? slab_m : 45.0, cv = conc ? slab_m : lane_m;
                            const std::int64_t ku = floor_int(u / cu), kv = floor_int(v / cv);
                            if (ku != last_u || kv != last_v || conc != last_concrete) {
                                last_u = ku; last_v = kv; last_concrete = conc;
                                last_tone = (conc ? 0.50 : 0.36) * (hash01(ku, kv, 11) - 0.5) + 0.30 * (hash01(0, kv, 12) - 0.5);
                            }
                            const double fu = u - static_cast<double>(ku) * cu, fv = v - static_cast<double>(kv) * cv;
                            const bool joint = std::min(fv, cv - fv) < joint_half || (conc && std::min(fu, cu - fu) < joint_half);
                            value = F((last_tone + (joint ? joint_tone : 0.0)) * lane_fade);
                        }
                        lane_row[Z(j)] = value;
                    }
                    lanes_dirty = true;
                } else if (lanes_dirty) { std::fill(lane_row.begin(), lane_row.end(), 0.f); lanes_dirty = false; }
                texture_lap(false);
                // Plain facets: slope along and across the range line, local incidence.
                {
                    const float inverse = F(inv_d), quarter = F(0.25 * inv_d), middle = F(ground - 0.5 * d);
                    const double* rn = range_near.data(); const double* rf = range_far.data();
                    const float* dn = drop_near.data(); const float* df = drop_far.data();
                    for (std::size_t j = 1; j + 1 < w; ++j) {
                        const float hv = (hc[j] - hp[j]) * inverse;
                        const float hu = std::clamp((hc[j + 1] - hc[j - 1] + hp[j + 1] - hp[j - 1]) * quarter, -8.f, 8.f);
                        const float norm = std::sqrt(1.f + hu * hu + hv * hv);
                        const float rmid = F(rf[j] + rn[j]) * 0.5f;
                        slope[j] = hv; stretch[j] = norm;
                        cosine[j] = std::clamp((hv * middle + 0.5f * (df[j] + dn[j])) / (rmid * norm), 0.f, 1.f);
                    }
                    slope[0] = slope[w - 1] = 9.f; // Grid edges take the full path.
                }
                const double streak_t0 = (y(i) * -pc + y(0) * pr + streak_half) * 2.0, streak_dt = d * pr * 2.0;
                const float area = F(d * d);
                for (int j = 0; j < n_; ++j) {
                    const std::size_t k = Z(j);
                    float hv = slope[k], norm = stretch[k], ci = cosine[k], facet_area = area;
                    bool steep = false; Exact e{};
                    const bool special = std::abs(hv) > 1.5f || (oc && (oc[j] != 0.f || op[j] != 0.f));
                    if (special) {
                        e = exact(i, j, ground);
                        hv = e.slope; norm = e.stretch; ci = e.cosine; steep = e.steep; facet_area = F(d * e.step);
                    }
                    const float dh = hc[j] - hp[j];
                    const u8 c = dh > 0 ? cc[j] : cp[j];
                    const u8 cs = steep && is_structure[c] ? static_cast<u8>(wall) : c;
                    const double a_near = (range_near[k] - range0_) * inv_dr, a_far = (range_far[k] - range0_) * inv_dr;
                    const float light = 0.5f * (lit_far[k] + lit_near[k]);
                    if (light > 0 && ci > 0 && !((fc[j] | fp[j]) & mover_body)) {
                        const float position = ci * lut_size;
                        const int index = static_cast<int>(position);
                        const float* curve = lut.data() + Z(cs) * Z(lut_size + 2) + Z(index);
                        float sig = curve[0] + (curve[1] - curve[0]) * (position - F(index));
                        if (ci > mirror_cos[cs]) {
                            const float q = std::acos(ci) * F(1.0 / radians) / table_[cs].w_deg;
                            sig += table_[cs].s * std::exp(-q * q);
                        }
                        float exponent = texture_strength[c] * fine_row[k] + texture_large[c] * large_row[k] + lane_row[k] + tone[j];
                        if (texture_streak[c] != 0.f) {
                            const int s = std::clamp(static_cast<int>(streak_t0 + j * streak_dt), 0, streak_last);
                            exponent += texture_streak[c] * streak[Z(s)];
                        }
                        if (edge_far[k] | edge_near[k]) sig += lip * std::exp(1.2f * F(normal(pixel(i, j, salt_bead))) - 0.7f);
                        const float power = sig * fast_exp(exponent) * facet_area * norm * light * (0.5f * (through_far[k] + through_near[k]));
                        // Layover: the facet's power spreads over the slant interval of its end points.
                        double lo = std::min(a_near, a_far), hi = std::max(a_near, a_far);
                        if (hi - lo < 1.0) { const double mid = 0.5 * (lo + hi); lo = mid - 0.5; hi = mid + 0.5; }
                        if (power > 0 && lo >= 0 && hi < bins_) {
                            const auto k0 = static_cast<std::int64_t>(lo), k1 = static_cast<std::int64_t>(hi);
                            float* column = diffuse_.data() + Z(k0) * w + k;
                            if (k0 == k1) *column += power;
                            else {
                                const float density = F(power / (hi - lo));
                                *column += density * F(static_cast<double>(k0 + 1) - lo);
                                for (std::int64_t b = k0 + 1; b < k1; ++b) { column += w; *column += density; }
                                column += w; *column += density * F(hi - static_cast<double>(k1));
                            }
                        }
                    }
                    // Double bounce at radar-facing steps of plain height-map structures.
                    if (steep && dh > 0.3f && hv > 1.5f && lit_near[k] > 0 && !(fc[j] & boxed)) {
                        const double phi = std::atan2(static_cast<double>(e.gus), std::max(static_cast<double>(e.gvs), 1e-6));
                        const double q = phi / (dihedral_lobe_deg * radians);
                        const double shape = std::exp(-q * q) + dihedral_floor * std::cos(phi) * std::cos(phi);
                        const double rcs = dihedral_gain * d * dh * dihedral_ground[cp[j]] * dihedral_wall[cc[j]] * shape
                            * std::exp(normal(pixel(i - 1, j, salt_bead)) - 0.5) * e.cosd;
                        any_spec_ |= rcs > 0;
                        splat(spec_, a_near, j, rcs); // At the slant bin of the wall base.
                    }
                }
            }
            // Glints on roofs and metal.
            for (int j = 0; j < n_; ++j) {
                const u8 c = cc[j];
                if (c != roof && c != metal) continue;
                const double density = (c == roof ? glint_density_roof : glint_density_metal) * d * d;
                if (!(unit(pixel(i, j, salt_white)) < density) || lit_far[Z(j)] == 0.f || (fc[j] & boxed)) continue;
                any_spec_ = true;
                splat(spec_, (range_far[Z(j)] - range0_) * inv_dr, j, (c == roof ? glint_rcs_roof : glint_rcs_metal) * std::exp(0.9 * normal(pixel(i, j, salt_bead))));
            }
            // Crown volume returns, at the slant range of a random height inside the crown.
            if (has_canopy_ && row_canopy_[Z(i)]) {
                const float* top = crown_top_.data() + at(i, 0);
                const float* bottom = crown_bottom_.data() + at(i, 0);
                const float* path = path_crown_.data() + Z(i / dec) * Z(coarse_);
                for (int j = 0; j < n_; ++j) {
                    if (!(top[j] > 0)) continue;
                    const float thick = top[j] - bottom[j];
                    const double g = ground + (oc ? oc[j] : 0.f), drop = alt - (static_cast<double>(hc[j]) + crown_height(i, j));
                    const float gap = std::exp(0.5f * F(normal(pixel(i, j, salt_bead))));
                    const float self = std::exp(F(-canopy_self_kappa) * path[j / dec] * gap);
                    const float texture = 0.7f * F(normal(pixel(i, j, salt_bead2))) + 0.6f * fractal_at(clump, i, j) - 0.43f;
                    const float power = crown_gain * (1.f - std::exp(-0.45f * thick)) * self * std::exp(texture);
                    splat(diffuse_, (std::sqrt(g * g + drop * drop) - range0_) * inv_dr, j, power);
                }
            }
            // Object points of this row: shadow test, then at the slant range of their own height.
            for (; next_point < row_points.size() && row_points[next_point].row == i; ++next_point) {
                const RowPoint& p = row_points[next_point];
                const std::size_t k = Z(p.col);
                if (!(p.tangent >= horizon[k] - point_tolerance) || !(p.z >= hc[k] - 1.0) || (fc[k] & mover_body)) continue;
                const double weight = p.rcs * (p.ground ? dihedral_ground[ground_cls_[at(i, p.col)]] : 1.f) * through_far[k];
                any_spec_ |= weight > 0;
                splat(spec_, (p.range - range0_) * inv_dr, p.colf, weight);
            }
            range_near.swap(range_far); drop_near.swap(drop_far); lit_near.swap(lit_far); through_near.swap(through_far); edge_near.swap(edge_far);
        }
        return !stop();
    }

    // ---- stage 8 ----------------------------------------------------------------
    // Moving units: the body stays in the height grid (shadow at the true spot, own
    // return removed); the return is a narrow textured streak displaced in
    // cross-range by R * v_radial / v_platform.
    void moving() {
        const double d = d_, centre = (n_ - 1) / 2.0;
        const double speed = std::hypot(scene_.platform_vn, scene_.platform_ve);
        const double platform = std::isfinite(speed) && speed > 30.0 ? speed : default_platform_speed;
        const double side = scene_.look_side < 0 ? -1.0 : 1.0;
        for (const auto& m : movers_) {
            const double yn = to_range(m.n, m.e), xn = to_cross(m.n, m.e);
            const double g = ground0_ + yn, h = m.base + 0.5 * m.height;
            const double range = std::hypot(g, alt_ - h);
            const double v_radial = (m.vn * rn_ + m.ve * re_) * g / range, v_along = m.vn * un_ + m.ve * ue_;
            const double shift = -side * range * v_radial / platform;
            const double aperture = wavelength * range / (2.0 * std::max(rho_, 1e-3));
            const double cell = std::max(rho_, d);
            const double smear_cross = cell + 2.0 * std::abs(v_along) / platform * aperture + 0.5 * m.length;
            const double smear_range = cell + std::abs(v_radial) * aperture / platform;
            Rng rng = object_rng(m, 9);
            const int count = std::clamp(static_cast<int>(std::ceil(smear_cross / (0.5 * d))), 3, 20000);
            std::vector<double> lumps(Z(count) + 4), weight(Z(count));
            for (auto& v : lumps) v = std::exp(rng.normal(0.0, 0.9));
            double sum = 0;
            for (int k = 0; k < count; ++k) {
                const double u = (k + 0.5) / count;
                double texture = 0;
                for (int t = 0; t < 5; ++t) texture += lumps[Z(k + t)];
                weight[Z(k)] = std::pow(std::sin(pi * u), 0.7) * texture / 5.0;
                sum += weight[Z(k)];
            }
            if (!(sum > 0)) continue;
            for (int k = 0; k < count; ++k) {
                const double u = (k + 0.5) / count;
                const double column = (xn + shift + (u - 0.5) * smear_cross) / d + centre;
                const double position = (range + (u - 0.5) * (smear_range - cell) - range0_) / dr_;
                any_spec_ = true;
                splat(spec_, position, column, weight[Z(k)] * m.rcs / sum);
            }
        }
    }
    void release_grids() {
        for (auto* v : {&height_, &tone_, &scratch1_, &scratch2_, &hs_, &offset_, &crown_top_, &crown_bottom_, &path_ground_, &path_crown_, &noise_})
            std::vector<float>().swap(*v);
        for (auto* v : {&cls_, &ground_cls_, &mask_, &mask2_}) std::vector<u8>().swap(*v);
    }

    // ---- stage 9 ----------------------------------------------------------------
    // Residual two-way antenna shading and the noise floor (rising with range^3 and
    // towards the beam edges), per slant bin and per column.
    void beam() {
        const std::size_t w = Z(n_), rows = Z(bins_);
        const double noise0 = std::pow(10.0, nesz_db_ / 10.0), cell = d_ * dr_;
        shade_range_.resize(rows); noise_range_.resize(rows); shade_cross_.resize(w); noise_cross_.resize(w);
        const auto depression = [&](int bin) { return std::asin(std::clamp((alt_ - href_) / (range0_ + bin * dr_), -1.0, 1.0)); };
        const double extent = std::abs(depression(0) - depression(bins_ - 1));
        const double beam_elevation = std::max(2.0 * extent, 0.3 * radians), beam_azimuth = std::max(2.0 * n_ * d_ / slant0_, 0.3 * radians);
        for (int k = 0; k < bins_; ++k) {
            const double range = range0_ + k * dr_, q = (depression(k) - depression_) / beam_elevation;
            const double pattern = std::exp(-2.0 * 2.7726 * q * q); // Two-way pattern, elevation.
            shade_range_[Z(k)] = F(std::pow(pattern, shading_residual) / cell);
            noise_range_[Z(k)] = F(noise0 * std::pow(range / slant0_, noise_range_power) / std::pow(pattern, 1.0 - shading_residual));
        }
        for (int j = 0; j < n_; ++j) {
            const double q = (j - (n_ - 1) / 2.0) * d_ / slant0_ / beam_azimuth;
            const double pattern = std::exp(-2.0 * 2.7726 * q * q);
            shade_cross_[Z(j)] = F(std::pow(pattern, shading_residual));
            noise_cross_[Z(j)] = F(1.0 / std::pow(pattern, 1.0 - shading_residual));
        }
    }
    // Speckled diffuse channel: per look two white fields (real, imaginary) times
    // sqrt(power * shading + noise), low-passed with the separable impulse response,
    // detected and averaged; the grain is exactly one resolution cell. The white
    // fields are sums of four hashed bytes (near-normal; the filter completes it).
    bool speckle() {
        beam();
        const std::size_t w = Z(n_);
        const int rows = bins_;
        acc_.assign(Z(rows) * w, 0.f);
        const std::vector<float> taps_range = impulse_taps(rho_, dr_), taps_cross = impulse_taps(rho_, d_);
        const int kr = static_cast<int>(taps_range.size() / 2), kc = static_cast<int>(taps_cross.size() / 2);
        const int fields = 2 * looks_, ring_rows = 2 * kr + 1;
        std::vector<std::uint32_t> state(Z(fields) * w);
        for (int f = 0; f < fields; ++f) for (std::size_t j = 0; j < w; ++j) {
            const auto h = static_cast<std::uint32_t>(hash64(static_cast<std::int64_t>(options_.seed) + 1, f, static_cast<std::int64_t>(j) + 77) >> 16);
            state[Z(f) * w + j] = h ? h : 0x9e3779b9u;
        }
        std::vector<float> ring(Z(fields) * Z(ring_rows) * w), amplitude(w), line(w + 2 * Z(kc)), column(w);
        // Sum of four bytes: mean 510, variance 4 * (256^2 - 1) / 12.
        const float scale = F(0.5 / (21845.0 * looks_));
        const auto ring_line = [&](int field, int row) { return ring.data() + (Z(field) * Z(ring_rows) + Z(row % ring_rows)) * w; };
        const auto emit = [&](int row) {
            float* out = acc_.data() + Z(row) * w;
            float* tmp = column.data();
            for (int f = 0; f < fields; ++f) {
                const float* mid = ring_line(f, row);
                const float centre = taps_range[Z(kr)];
                for (std::size_t j = 0; j < w; ++j) tmp[j] = centre * mid[j];
                for (int k = 0; k < kr; ++k) {
                    const float* a = ring_line(f, std::clamp(row - kr + k, 0, rows - 1));
                    const float* b = ring_line(f, std::clamp(row + kr - k, 0, rows - 1));
                    const float t = taps_range[Z(k)];
                    for (std::size_t j = 0; j < w; ++j) tmp[j] += t * (a[j] + b[j]);
                }
                for (std::size_t j = 0; j < w; ++j) out[j] += tmp[j] * tmp[j];
            }
        };
        for (int r = 0; r < rows; ++r) {
            if ((r & 3) == 0) {
                if (stop()) return false;
                report(0.46f + 0.42f * static_cast<float>(r) / static_cast<float>(rows));
            }
            const float* power = diffuse_.data() + Z(r) * w;
            const float shade = shade_range_[Z(r)], noise = noise_range_[Z(r)];
            const float* sc = shade_cross_.data(); const float* nc = noise_cross_.data();
            float* amp = amplitude.data();
            for (std::size_t j = 0; j < w; ++j) amp[j] = std::sqrt((power[j] * sc[j] * shade + noise * nc[j]) * scale);
            for (int f = 0; f < fields; ++f) {
                std::uint32_t* st = state.data() + Z(f) * w;
                float* z = line.data() + kc;
                for (std::size_t j = 0; j < w; ++j) {
                    std::uint32_t x = st[j];
                    x ^= x << 13; x ^= x >> 17; x ^= x << 5;
                    st[j] = x;
                    const std::uint32_t pairs = (x & 0x00ff00ffu) + ((x >> 8) & 0x00ff00ffu);
                    const auto sum = static_cast<std::int32_t>((pairs & 0xffffu) + (pairs >> 16)) - 510;
                    z[j] = static_cast<float>(sum) * amp[j];
                }
                for (int k = 0; k < kc; ++k) { line[Z(k)] = z[0]; line[w + Z(kc) + Z(k)] = z[w - 1]; }
                float* out = ring_line(f, r);
                const float* p = line.data();
                const float centre = taps_cross[Z(kc)];
                for (std::size_t j = 0; j < w; ++j) out[j] = centre * p[j + Z(kc)];
                for (int k = 0; k < kc; ++k) {
                    const float t = taps_cross[Z(k)];
                    const float* a = p + k; const float* b = p + (2 * kc - k);
                    for (std::size_t j = 0; j < w; ++j) out[j] += t * (a[j] + b[j]);
                }
            }
            if (r >= kr) emit(r - kr);
        }
        for (int row = std::max(0, rows - kr); row < rows; ++row) emit(row);
        return !stop();
    }
    // Point channel (does not speckle): separable power response plus short
    // cross-shaped exponential flare tails; then the block-mean haze table.
    bool point_response() {
        const std::size_t w = Z(n_);
        const int rows = bins_;
        if (any_spec_) {
            std::vector<float> taps_range = impulse_taps(rho_, dr_), taps_cross = impulse_taps(rho_, d_);
            for (auto* taps : {&taps_range, &taps_cross}) {
                double sum = 0;
                for (auto& t : *taps) { t *= t; sum += t; }
                for (auto& t : *taps) t = F(t / sum);
            }
            const int kr = static_cast<int>(taps_range.size() / 2), kc = static_cast<int>(taps_cross.size() / 2), ring_rows = 2 * kr + 1;
            std::vector<float> ring(Z(ring_rows) * w), line(w + 2 * Z(kc));
            std::vector<u8> row_used(Z(rows), 0);
            float* sp = diffuse_.data(); // The filtered point image reuses the diffuse buffer.
            const auto ring_line = [&](int row) { return ring.data() + Z(row % ring_rows) * w; };
            const auto emit = [&](int row) {
                float* out = sp + Z(row) * w;
                const float* mid = ring_line(row);
                const float centre = taps_range[Z(kr)];
                for (std::size_t j = 0; j < w; ++j) out[j] = centre * mid[j];
                for (int k = 0; k < kr; ++k) {
                    const float* a = ring_line(std::clamp(row - kr + k, 0, rows - 1));
                    const float* b = ring_line(std::clamp(row + kr - k, 0, rows - 1));
                    const float t = taps_range[Z(k)];
                    for (std::size_t j = 0; j < w; ++j) out[j] += t * (a[j] + b[j]);
                }
                float most = 0;
                for (std::size_t j = 0; j < w; ++j) most = std::max(most, out[j]);
                row_used[Z(row)] = most > 0;
            };
            for (int r = 0; r < rows; ++r) {
                if ((r & 15) == 0 && stop()) return false;
                const float* in = spec_.data() + Z(r) * w;
                const float shade = shade_range_[Z(r)];
                float* z = line.data() + kc;
                for (std::size_t j = 0; j < w; ++j) z[j] = in[j] * shade_cross_[j] * shade;
                for (int k = 0; k < kc; ++k) { line[Z(k)] = z[0]; line[w + Z(kc) + Z(k)] = z[w - 1]; }
                float* out = ring_line(r);
                const float* p = line.data();
                const float centre = taps_cross[Z(kc)];
                for (std::size_t j = 0; j < w; ++j) out[j] = centre * p[j + Z(kc)];
                for (int k = 0; k < kc; ++k) {
                    const float t = taps_cross[Z(k)];
                    const float* a = p + k; const float* b = p + (2 * kc - k);
                    for (std::size_t j = 0; j < w; ++j) out[j] += t * (a[j] + b[j]);
                }
                if (r >= kr) emit(r - kr);
            }
            for (int row = std::max(0, rows - kr); row < rows; ++row) emit(row);
            report(0.91f);
            // Flare tails: sum over x != 0 of sp(shifted by x) * exp(-|x| / length),
            // along both axes, for a short and a long reach. Tails go to `spec_`.
            const double wr = std::max(rho_ / dr_, 1.0), wc = std::max(rho_ / d_, 1.0);
            struct Reach { float q_range, q_cross, gain_range, gain_cross; };
            std::array<Reach, 2> reach{};
            const std::array<std::array<double, 2>, 2> shares{{{0.8, 1.5}, {0.2, 12.0}}};
            for (std::size_t k = 0; k < 2; ++k) {
                reach[k].q_range = F(std::exp(-1.0 / (shares[k][1] * wr))); reach[k].q_cross = F(std::exp(-1.0 / (shares[k][1] * wc)));
                reach[k].gain_range = F(0.6 * shares[k][0] / wr); reach[k].gain_cross = F(shares[k][0] / wc);
            }
            std::vector<float> carry0(w, 0.f), carry1(w, 0.f);
            float* tails = spec_.data();
            for (int r = 0; r < rows; ++r) {
                if ((r & 15) == 0 && stop()) return false;
                const float* row = sp + Z(r) * w;
                float* t = tails + Z(r) * w;
                std::fill(t, t + w, 0.f);
                if (row_used[Z(r)]) {
                    const float q0 = reach[0].q_cross, q1 = reach[1].q_cross, g0 = reach[0].gain_cross, g1 = reach[1].gain_cross;
                    float f0 = 0, f1 = 0;
                    for (std::size_t j = 1; j < w; ++j) { f0 = q0 * (f0 + row[j - 1]); f1 = q1 * (f1 + row[j - 1]); t[j] += g0 * f0 + g1 * f1; }
                    f0 = f1 = 0;
                    for (std::size_t j = w - 1; j-- > 0;) { f0 = q0 * (f0 + row[j + 1]); f1 = q1 * (f1 + row[j + 1]); t[j] += g0 * f0 + g1 * f1; }
                }
                if (r > 0) {
                    const float* previous = row - w;
                    const float q0 = reach[0].q_range, q1 = reach[1].q_range, g0 = reach[0].gain_range, g1 = reach[1].gain_range;
                    float* c0 = carry0.data(); float* c1 = carry1.data();
                    for (std::size_t j = 0; j < w; ++j) { c0[j] = q0 * (c0[j] + previous[j]); c1[j] = q1 * (c1[j] + previous[j]); t[j] += g0 * c0[j] + g1 * c1[j]; }
                }
            }
            std::fill(carry0.begin(), carry0.end(), 0.f); std::fill(carry1.begin(), carry1.end(), 0.f);
            const float half_flare = F(0.5 * std::pow(10.0, flare_db / 10.0));
            for (int r = rows - 1; r >= 0; --r) {
                if ((r & 15) == 0 && stop()) return false;
                const float* row = sp + Z(r) * w;
                float* t = tails + Z(r) * w;
                float* out = acc_.data() + Z(r) * w;
                if (r + 1 < rows) {
                    const float* next = row + w;
                    const float q0 = reach[0].q_range, q1 = reach[1].q_range, g0 = reach[0].gain_range, g1 = reach[1].gain_range;
                    float* c0 = carry0.data(); float* c1 = carry1.data();
                    for (std::size_t j = 0; j < w; ++j) { c0[j] = q0 * (c0[j] + next[j]); c1[j] = q1 * (c1[j] + next[j]); t[j] += g0 * c0[j] + g1 * c1[j]; }
                }
                for (std::size_t j = 0; j < w; ++j) out[j] += row[j] + half_flare * t[j];
            }
        }
        std::vector<float>().swap(diffuse_); std::vector<float>().swap(spec_);
        // Haze (multiplicative noise): block mean, smoothed; added during projection.
        const int block = std::max(2, static_cast<int>(std::lround(6.0 * rho_ / d_)));
        haze_rows_ = std::max(1, rows / block); haze_cols_ = std::max(1, n_ / block); haze_block_ = block;
        const int used_rows = std::min(rows, haze_rows_ * block), used_cols = std::min(n_, haze_cols_ * block);
        std::vector<double> sums(Z(haze_rows_) * Z(haze_cols_), 0.0);
        for (int r = 0; r < used_rows; ++r) {
            if ((r & 63) == 0 && stop()) return false;
            const float* row = acc_.data() + Z(r) * w;
            double* target = sums.data() + Z(r / block) * Z(haze_cols_);
            for (int c = 0; c < haze_cols_; ++c) {
                const int first = c * block, last = std::min(first + block, used_cols);
                double sum = 0;
                for (int j = first; j < last; ++j) sum += row[j];
                target[c] += sum;
            }
        }
        haze_.resize(sums.size());
        const double cells = static_cast<double>(std::min(block, used_rows)) * std::min(block, used_cols);
        for (std::size_t i = 0; i < sums.size(); ++i) haze_[i] = F(sums[i] / cells);
        // [1 2 1]/4 per axis, four times, edge clamp.
        std::vector<float> other(haze_.size());
        const auto low = [&](const std::vector<float>& a, int r, int c) { return a[Z(std::clamp(r, 0, haze_rows_ - 1)) * Z(haze_cols_) + Z(std::clamp(c, 0, haze_cols_ - 1))]; };
        for (int pass = 0; pass < 4; ++pass) {
            for (int r = 0; r < haze_rows_; ++r) for (int c = 0; c < haze_cols_; ++c)
                other[Z(r) * Z(haze_cols_) + Z(c)] = 0.25f * low(haze_, r - 1, c) + 0.5f * low(haze_, r, c) + 0.25f * low(haze_, r + 1, c);
            for (int r = 0; r < haze_rows_; ++r) for (int c = 0; c < haze_cols_; ++c)
                haze_[Z(r) * Z(haze_cols_) + Z(c)] = 0.25f * low(other, r, c - 1) + 0.5f * low(other, r, c) + 0.25f * low(other, r, c + 1);
        }
        return !stop();
    }

    // ---- stages 10-11 -----------------------------------------------------------
    // Slant -> ground range on the flat reference plane (one lerp per range line),
    // exact area average of the displayed square onto 1024 px, soft-knee display
    // anchored to nominal grass, shadow mask and query heights.
    bool picture() {
        const auto& s = scene_;
        const int size = SarScene::image_pixels;
        const std::size_t w = Z(n_), sw = Z(size);
        out_.size = size; out_.pixel_m = s.size_m / size;
        out_.pixels.assign(sw * sw, 0); out_.shadow.assign(sw * sw, 0); out_.height.assign(sw * sw, 0.f);
        const double step = s.size_m / size / d_;
        const double row_centre = ((s.center_n - s.origin_n) * rn_ + (s.center_e - s.origin_e) * re_) / d_;
        const double col_centre = ((s.center_n - s.origin_n) * un_ + (s.center_e - s.origin_e) * ue_) / d_;
        const double low_row = row_centre + 0.5 - s.size_m / d_ / 2.0, low_col = col_centre + 0.5 - s.size_m / d_ / 2.0;
        const auto edge = [&](double low, int index) { return std::clamp(low + step * index, 0.0, static_cast<double>(n_)); };
        // Columns: contributing samples and weights of every output pixel.
        struct Span { int first, count; };
        std::vector<Span> spans(sw);
        std::vector<float> weights;
        int first_col = n_, last_col = -1;
        for (int u = 0; u < size; ++u) {
            const double e0 = edge(low_col, u), e1 = edge(low_col, u + 1), width = std::max(e1 - e0, 1e-9);
            const int a = std::min(static_cast<int>(e0), n_ - 1), b = std::min(static_cast<int>(std::ceil(e1)), n_);
            spans[Z(u)] = {static_cast<int>(weights.size()), 0};
            for (int j = a; j < b; ++j) {
                const double overlap = std::min(e1, j + 1.0) - std::max(e0, static_cast<double>(j));
                if (!(overlap > 0)) continue;
                if (!spans[Z(u)].count) { spans[Z(u)].first = j; first_col = std::min(first_col, j); }
                weights.push_back(F(overlap / width)); ++spans[Z(u)].count; last_col = std::max(last_col, j);
            }
        }
        std::vector<int> weight_start(sw);
        {
            int running = 0;
            for (int u = 0; u < size; ++u) { weight_start[Z(u)] = running; running += spans[Z(u)].count; }
        }
        // Haze upsampling per column.
        const float mnr = F(std::pow(10.0, mnr_db / 10.0));
        std::vector<int> haze_x0(w), haze_x1(w);
        std::vector<float> haze_wx(w), haze_line(Z(haze_cols_));
        for (int j = 0; j < n_; ++j) {
            const double fx = std::clamp((j + 0.5) / haze_block_ - 0.5, 0.0, haze_cols_ - 1.0);
            const int x0 = std::min(static_cast<int>(fx), std::max(haze_cols_ - 2, 0));
            haze_x0[Z(j)] = x0; haze_x1[Z(j)] = std::min(x0 + 1, haze_cols_ - 1); haze_wx[Z(j)] = F(fx - x0);
        }
        const auto haze_row = [&](int bin, float weight) { // haze_line += weight * haze(bin, :)
            const double fy = std::clamp((bin + 0.5) / haze_block_ - 0.5, 0.0, haze_rows_ - 1.0);
            const int y0 = std::min(static_cast<int>(fy), std::max(haze_rows_ - 2, 0)), y1 = std::min(y0 + 1, haze_rows_ - 1);
            const float wy = F(fy - y0);
            const float* a = haze_.data() + Z(y0) * Z(haze_cols_);
            const float* b = haze_.data() + Z(y1) * Z(haze_cols_);
            for (std::size_t c = 0; c < Z(haze_cols_); ++c) haze_line[c] += weight * (a[c] * (1 - wy) + b[c] * wy);
        };
        std::vector<float> power(w), shade(w), ground(w), picture(sw * sw);
        const float reference = F(href_);
        const std::size_t j0 = Z(std::max(first_col, 0)), j1 = last_col >= first_col ? Z(last_col) + 1 : 0;
        for (int m = 0; m < size; ++m) { // m counts from the near edge.
            if ((m & 15) == 0) {
                if (stop()) return false;
                report(0.95f + 0.04f * static_cast<float>(m) / static_cast<float>(size));
            }
            const int v = size - 1 - m;
            const double e0 = edge(low_row, m), e1 = edge(low_row, m + 1), width = std::max(e1 - e0, 1e-9);
            std::fill(power.begin(), power.end(), 0.f); std::fill(shade.begin(), shade.end(), 0.f); std::fill(ground.begin(), ground.end(), 0.f);
            const int a = std::min(static_cast<int>(e0), n_ - 1), b = std::min(static_cast<int>(std::ceil(e1)), n_);
            for (int i = a; i < b; ++i) {
                const double overlap = std::min(e1, i + 1.0) - std::max(e0, static_cast<double>(i));
                if (!(overlap > 0)) continue;
                const float weight = F(overlap / width);
                const double range = std::hypot(ground0_ + y(i), alt_ - href_);
                const double position = std::clamp((range - range0_) / dr_, 0.0, bins_ - 1.001);
                const int bin = static_cast<int>(position);
                const float f = F(position - bin);
                const float* line0 = acc_.data() + Z(bin) * w;
                const float* line1 = line0 + w;
                std::fill(haze_line.begin(), haze_line.end(), 0.f);
                haze_row(bin, mnr * (1 - f)); haze_row(bin + 1, mnr * f);
                const u8* flag = flags_.data() + at(i, 0);
                const float* height = s.height.data() + at(i, 0);
                for (std::size_t j = j0; j < j1; ++j) {
                    const float haze = haze_line[Z(haze_x0[j])] * (1 - haze_wx[j]) + haze_line[Z(haze_x1[j])] * haze_wx[j];
                    power[j] += weight * (line0[j] * (1 - f) + line1[j] * f + haze);
                    shade[j] += (flag[j] & dark) ? weight : 0.f;
                    const float h = height[j];
                    ground[j] += weight * (std::isfinite(h) && std::abs(h) < 1.0e5f ? h : reference);
                }
            }
            float* pic = picture.data() + Z(v) * sw;
            u8* mask = out_.shadow.data() + Z(v) * sw;
            float* query = out_.height.data() + Z(v) * sw;
            for (int u = 0; u < size; ++u) {
                const Span span = spans[Z(u)];
                const float* wt = weights.data() + weight_start[Z(u)];
                float p = 0, dk = 0, h = 0;
                for (int k = 0; k < span.count; ++k) {
                    const std::size_t j = Z(span.first + k);
                    p += wt[k] * power[j]; dk += wt[k] * shade[j]; h += wt[k] * ground[j];
                }
                pic[u] = p; mask[u] = dk > 0.5f ? 1 : 0; query[u] = h;
            }
        }
        std::vector<float>().swap(acc_);
        // Display: v = 1 - exp(-knee * amplitude / ref); ref = 60th percentile of the
        // scene, held within 0.6 .. 1.5 of nominal grass so successive maps do not pump.
        const double grass_a = sigma_table[grass].a, grass_p = sigma_table[grass].p;
        const double nominal = std::sqrt(grass_a * std::pow(std::sin(depression_), grass_p) / std::cos(depression_));
        std::vector<float> sample;
        bool any = false;
        for (int v = 0; v < size; v += 3) for (int u = 0; u < size; u += 3) sample.push_back(picture[Z(v) * sw + Z(u)]);
        for (const float p : picture) any |= p > 0;
        if (!any) return !stop();
        const double rank = 0.6 * static_cast<double>(sample.size() - 1);
        const auto lower = static_cast<std::ptrdiff_t>(rank);
        std::nth_element(sample.begin(), sample.begin() + lower, sample.end());
        const double low_value = sample[Z(lower)];
        const double high_value = lower + 1 < static_cast<std::ptrdiff_t>(sample.size()) ? *std::min_element(sample.begin() + lower + 1, sample.end()) : low_value;
        const double percentile = low_value + (rank - static_cast<double>(lower)) * (high_value - low_value);
        const double scene_ref = std::sqrt(std::max(percentile, 0.0));
        const double ref = std::clamp(scene_ref, 0.6 * nominal, 1.5 * nominal);
        const float gain = F(knee_ / std::max(ref, 1e-12));
        for (std::size_t i = 0; i < picture.size(); ++i) {
            const float value = 1.f - std::exp(-gain * std::sqrt(std::max(picture[i], 0.f)));
            out_.pixels[i] = static_cast<u8>(std::clamp(value, 0.f, 1.f) * 255.f + 0.5f);
        }
        return !stop();
    }

    const SarSceneData& scene_;
    const SarBuildOptions& options_;
    SarImage& out_;
    std::atomic<bool>& cancel_;
    std::atomic<float>& progress_;
    SarBuildTimings times_{};
    // Frame: rows = ground range (row 0 nearest), columns = cross-range.
    int n_{};
    double d_{}, rn_{}, re_{}, un_{}, ue_{}, cn_{}, ce_{};
    double ground0_{}, alt_{}, href_{}, depression_{}, tan_depression_{}, dr_{}, slant0_{};
    double rho_{}, knee_{}, nesz_db_{};
    int looks_{};
    std::int64_t ground_salt_{};
    std::vector<float> height_, tone_, scratch1_, scratch2_, hs_, offset_;
    std::vector<u8> cls_, ground_cls_, flags_, mask_, mask2_;
    double pave_row_ = 1.0, pave_col_ = 0.0; // Paving direction, unit (row, col).
    std::vector<Box> boxes_, movers_;
    std::vector<Point> points_;
    std::vector<u8> inside_, update_, entry_, exit_;
    std::vector<float> top_, enter_, leave_;
    // Canopy.
    std::array<Sigma, surface_count> table_ = sigma_table;
    bool has_canopy_{};
    float tallest_crown_{};
    int decimation_ = 1, coarse_{};
    std::vector<float> crown_top_, crown_bottom_, path_ground_, path_crown_;
    std::vector<u8> row_canopy_;
    std::vector<float> noise_;
    // Slant-range image.
    double range0_{};
    int bins_{};
    bool any_spec_{};
    std::vector<float> diffuse_, spec_, acc_;
    std::vector<float> shade_range_, noise_range_, shade_cross_, noise_cross_;
    std::vector<float> haze_;
    int haze_rows_{}, haze_cols_{}, haze_block_{};
};
}

const Sigma& sigma(std::uint8_t cls) noexcept { return sigma_table[std::min<std::size_t>(cls, sigma_table.size() - 1)]; }
float backscatter(std::uint8_t cls, float cos_incidence) noexcept {
    const auto& t = sigma(cls);
    const float c = std::clamp(cos_incidence, 0.f, 1.f);
    float value = t.a * std::pow(c, t.p);
    if (t.s > 0) {
        const float theta = std::acos(c) * 57.29578f / t.w_deg;
        if (theta < 4) value += t.s * std::exp(-theta * theta);
    }
    return value;
}

bool build(const SarSceneData& scene, const SarBuildOptions& options, SarImage& out,
           std::atomic<bool>& cancel, std::atomic<float>& progress) {
    progress.store(0.f, std::memory_order_relaxed);
    if (cancel.load(std::memory_order_relaxed) || !scene.consistent()) return false;
    for (double x : {scene.gsd, scene.size_m, scene.origin_n, scene.origin_e, scene.radar_n, scene.radar_e, scene.radar_alt,
                     scene.center_n, scene.center_e, scene.range_n, scene.range_e, scene.cross_n, scene.cross_e, options.rho})
        if (!std::isfinite(x)) return false;
    if (scene.grid > 8192) return false;
    try {
        Builder builder(scene, options, out, cancel, progress);
        return builder.run();
    } catch (...) { // Out of memory: no picture.
        return false;
    }
}
}
