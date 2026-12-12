// GPL-3.0-or-later. Procedural look of unit boxes in the stored ground-map
// picture (game art). See SarImageObjects.h; port of the object generators of
// tools/sar_proto/sar_sim.py. Every random detail is seeded from the object's
// own geometry.
#include "SarImageObjects.h"
#include <algorithm>
#include <array>
#include <cmath>
#include <string>
#include <string_view>

namespace SarImageDetail {
double Rng::normal(double mean, double sigma) noexcept {
    const double u = 1.0 - unit(), v = unit(); // u in (0, 1]
    return mean + sigma * std::sqrt(-2.0 * std::log(u)) * std::cos(2.0 * pi * v);
}
double Rng::lognormal(double sigma) noexcept { return std::exp(normal(0.0, sigma) - 0.5 * sigma * sigma); }
double Rng::exponential(double scale) noexcept { return -scale * std::log(1.0 - unit()); }
int Rng::poisson(double mean) noexcept {
    if (!(mean > 0)) return 0;
    if (mean > 30) return std::max(0, static_cast<int>(std::lround(normal(mean, std::sqrt(mean)))));
    const double limit = std::exp(-mean);
    double product = unit(); int count = 0;
    while (product > limit && count < 200) { product *= unit(); ++count; }
    return count;
}
Rng object_rng(const Box& box, int salt) noexcept {
    std::uint64_t h = 0x6a09e667f3bcc909ull + static_cast<std::uint64_t>(static_cast<std::int64_t>(salt)) * 0x165667b19e3779f9ull;
    for (const double value : {box.n, box.e, box.length, box.width, box.height, box.yaw_deg}) {
        const double scaled = std::isfinite(value) ? std::clamp(value * 20.0, -9.0e15, 9.0e15) : 0.0;
        h ^= static_cast<std::uint64_t>(std::llround(scaled)) + 0x9e3779b97f4a7c15ull + (h << 6) + (h >> 2);
        h *= 0xbf58476d1ce4e5b9ull; h ^= h >> 29;
    }
    return Rng(h);
}

namespace {
struct TypeEntry { std::array<std::string_view, 21> words; Kind kind; bool hangar; double length, width, height; };
// Model-name keyword -> typical size; the game only supplies per-category boxes.
constexpr std::array<TypeEntry, 9> type_table{{
    {{"c-130", "c130", "hercules"}, Kind::aircraft, false, 30.0, 40.0, 11.6},
    {{"c-17", "il-76", "il76", "kc-135", "kc135", "e-3", "a-50", "b-52", "tu-", "an-", "c-5", "kc-10", "boeing", "airbus"},
     Kind::aircraft, false, 46.0, 44.0, 14.0},
    {{"l-39", "l39", "tf-51", "p-51", "yak-52", "c-101", "mb-339", "hawk", "t-45", "christen"}, Kind::aircraft, false, 12.0, 10.0, 4.2},
    {{"f-1", "f-2", "f-3", "f-4", "f-5", "f/a", "fa-18", "mig", "su-", "a-10", "m-2000", "mirage", "jf-17", "j-11", "tornado",
      "av8", "av-8", "f-", "aircraft", "plane", "jet"}, Kind::aircraft, false, 18.0, 12.5, 5.0},
    {{"uh-", "ah-", "ch-", "mi-", "ka-", "sa342", "oh-", "sh-", "heli"}, Kind::aircraft, false, 16.0, 3.0, 4.5},
    {{"shelter"}, Kind::shelter, false, 32.0, 22.0, 9.0},
    {{"hangar"}, Kind::building, true, 46.0, 34.0, 14.0},
    {{"fuel tank", "oil tank", "tank 2", "tank 3", "cistern", "silo", "reservoir"}, Kind::tank, false, 16.0, 16.0, 10.0},
    {{"tower", "mast", "antenna"}, Kind::tower, false, 7.0, 7.0, 30.0},
}};
// Irregularly spaced positions along an edge of `length` (centred) + their spacing.
struct Dots { std::vector<double> t, spacing; };
void edge_dots(Rng& rng, double length, double lo, double hi, Dots& dots) {
    dots.t.clear(); dots.spacing.clear();
    const int n = std::min(static_cast<int>(length / lo) + 2, 4000);
    double sum = 0, first = 0;
    std::vector<double> spacing(static_cast<std::size_t>(n));
    for (auto& s : spacing) s = rng.uniform(lo, hi);
    first = spacing.empty() ? 0.0 : spacing.front() * rng.uniform(0.2, 1.0);
    for (const double s : spacing) {
        sum += s;
        const double t = sum - first;
        if (t < length) { dots.t.push_back(t - length / 2); dots.spacing.push_back(s); }
    }
}
double lobe(double angle, double width_deg) noexcept { const double q = angle / (width_deg * radians); return std::exp(-q * q); }
}

void classify(const SarScene::SarSceneData& scene, std::vector<Box>& boxes, std::vector<Box>& movers) {
    for (const auto* list : {&scene.objects, &scene.movers}) for (const auto& o : *list) {
        if (!std::isfinite(o.n) || !std::isfinite(o.e) || !std::isfinite(o.yaw) || !std::isfinite(o.length) || !std::isfinite(o.width)
            || !std::isfinite(o.height) || !(o.length > 0) || !(o.width > 0) || !(o.height > 0)) continue;
        std::string text;
        for (const char ch : o.type) {
            if (!ch) break;
            text.push_back(ch >= 'A' && ch <= 'Z' ? static_cast<char>(ch - 'A' + 'a') : ch);
        }
        double length = std::min<double>(o.length, 500), width = std::min<double>(o.width, 500), height = std::min<double>(o.height, 500);
        Box b;
        b.n = o.n; b.e = o.e; b.yaw_deg = static_cast<double>(o.yaw) / radians;
        const bool is_metal = o.kind != SarScene::structure;
        if (o.moving) {
            if (!std::isfinite(o.vn) || !std::isfinite(o.ve)) continue;
            b.length = length; b.width = width; b.height = height; b.kind = Kind::mover;
            b.vn = o.vn; b.ve = o.ve; b.rcs = 4.0 * length * width;
            movers.push_back(b);
            continue;
        }
        bool known = false, hangar = false;
        Kind kind = Kind::building;
        for (const auto& entry : type_table) {
            if ((entry.kind == Kind::aircraft) != is_metal) continue;
            bool match = false;
            for (const auto word : entry.words) if (!word.empty() && text.find(word) != std::string::npos) { match = true; break; }
            if (!match) continue;
            kind = entry.kind; hangar = entry.hangar; known = true;
            // A measured box keeps its own size: the table only names the shape.
            if (!o.measured) { length = entry.length; width = entry.width; height = entry.height; }
            break;
        }
        if (!known) {
            if (is_metal) kind = o.category == 3 ? Kind::metal : (width > 5.0 && length > 7.0) ? Kind::aircraft : Kind::vehicle;
            else kind = height > 1.6 * std::max(length, width) ? Kind::tower : Kind::building;
        }
        b.length = length; b.width = width; b.height = height; b.kind = kind;
        if (hangar) { b.roof = RoofShape::gable; b.height = 0.7 * height; b.ridge = 0.3 * height; }
        else if (kind == Kind::shelter) { b.roof = RoofShape::arch; b.height = 0.18 * height; b.ridge = 0.82 * height; b.roof_material = 1; }
        else if (kind == Kind::building && std::min(length, width) < 13.0 && height < 9.0 && object_rng(b, 7).unit() < 0.6) {
            b.roof = RoofShape::gable; b.height = 0.6 * height; b.ridge = 0.4 * height;
        }
        boxes.push_back(b);
    }
}

double roof_height(const Box& box, double width, double across) noexcept {
    const double w = std::max(width, 1e-3);
    if (box.roof == RoofShape::gable) return box.height + box.ridge * (1.0 - std::min(std::abs(across) / (w / 2), 1.0));
    if (box.roof == RoofShape::arch) {
        const double q = across / (w / 2);
        return box.height + box.ridge * std::sqrt(std::clamp(1.0 - q * q, 0.0, 1.0));
    }
    return box.height;
}
bool roof_is_rough(const Box& box) noexcept {
    if (box.roof_material >= 0) return box.roof_material == 1;
    return box.roof == RoofShape::flat && object_rng(box, 5).unit() < 0.5;
}
double tank_roof(const Box& box) noexcept { return box.height * (0.55 + 0.4 * object_rng(box, 3).unit()); }

AircraftShape aircraft_shape(const Box& box) noexcept {
    AircraftShape g;
    const double L = box.length, S = box.width, Ht = box.height;
    g.length = L; g.span = S; g.fin = Ht; g.fighter = S / L < 0.85;
    if (g.fighter) {
        g.fuselage_width = std::max(0.14 * L, 1.4); g.fuselage_height = 0.46 * Ht; g.wing_height = 0.30 * Ht;
        g.root_le = 0.10; g.root_te = -0.30; g.tip_le = -0.20; g.tip_te = -0.31; g.tail_a0 = -0.50; g.tail_a1 = -0.36;
        g.tail_span = 0.30 * S; g.tail_height = 0.30 * Ht; g.fin_c = 0.085 * S; g.fin_a0 = -0.47; g.fin_a1 = -0.30;
    } else {
        g.fuselage_width = std::max(0.11 * L, 1.6); g.fuselage_height = 0.42 * Ht; g.wing_height = 0.36 * Ht;
        g.root_le = 0.16; g.root_te = 0.00; g.tip_le = 0.09; g.tip_te = 0.02; g.tail_a0 = -0.50; g.tail_a1 = -0.40;
        g.tail_span = 0.20 * S; g.tail_height = 0.45 * Ht; g.fin_c = 0.0; g.fin_a0 = -0.50; g.fin_a1 = -0.34;
    }
    return g;
}
double aircraft_height(const AircraftShape& g, double a, double c, double minimum_width) noexcept {
    const double L = g.length, S = g.span, ac = std::abs(c), hw = g.fuselage_width / 2;
    const double nose = std::sqrt(std::clamp((L / 2 - a) / (0.22 * L), 0.0, 1.0));
    const double wloc = hw * std::min(nose, std::clamp((a + L / 2) / (0.3 * L) + 0.35, 0.0, 1.0));
    double top = 0;
    if (std::abs(a) <= L / 2 && ac <= std::max(wloc, 0.5 * minimum_width)) {
        const double q = ac / std::max(wloc, 1e-3);
        top = g.fuselage_height * (0.6 + 0.4 * std::sqrt(std::clamp(1.0 - q * q, 0.0, 1.0)));
    }
    const double f = std::clamp(ac / (S / 2), 0.0, 1.0);
    const double le = (g.root_le + (g.tip_le - g.root_le) * f) * L, te = (g.root_te + (g.tip_te - g.root_te) * f) * L;
    if (ac <= S / 2 && a <= le && a >= te) top = std::max(top, g.wing_height);
    if (ac <= g.tail_span && a >= g.tail_a0 * L && a <= g.tail_a1 * L - 0.35 * ac) top = std::max(top, g.tail_height);
    if (std::abs(ac - g.fin_c) <= std::max(0.3, 0.5 * minimum_width) && a >= g.fin_a0 * L && a <= g.fin_a1 * L)
        top = std::max(top, g.fin * std::clamp((g.fin_a1 * L - a) / (0.08 * L) + 0.35, 0.0, 1.0));
    return top;
}
VehicleProfile vehicle_profile(const Box& box) noexcept {
    Rng rng = object_rng(box, 10);
    VehicleProfile p;
    p.cab = rng.uniform(0.22, 0.36); p.low = rng.uniform(0.55, 0.85); p.cab_high = rng.unit() < 0.45;
    return p;
}

// Wall-base double-bounce dots, eave / parapet dots, roof ribs, vents, ridge
// and arch highlights of a solid box.
void box_points(const Box& b, double la, double lc, double tan_depression, bool metal, std::vector<Scatterer>& out) {
    Rng rng = object_rng(b, 1);
    const double L = b.length, W = b.width, h = b.height;
    const double gain = dihedral_gain * (metal ? 1.4 : 1.0);
    Dots first, second;
    struct Wall { double na, nc, half, run; };
    for (const Wall& w : {Wall{1, 0, L / 2, W}, Wall{-1, 0, L / 2, W}, Wall{0, 1, W / 2, L}, Wall{0, -1, W / 2, L}}) {
        const double cosphi = -(w.na * la + w.nc * lc);
        const double phi = std::acos(std::min(1.0, std::abs(cosphi)));
        const double wall_lobe = lobe(phi, dihedral_lobe_deg) + dihedral_floor * cosphi * cosphi;
        const double eave_lobe = 1.0 + 8.0 * lobe(phi, 8.0);
        edge_dots(rng, w.run, 0.7, 2.4, first);
        edge_dots(rng, w.run, 0.6, 1.5, second);
        double k = 0;
        if (cosphi > 0.03) { // Radar-facing wall.
            std::vector<double> rcs(first.t.size());
            for (std::size_t i = 0; i < rcs.size(); ++i) rcs[i] = gain * h * first.spacing[i] * wall_lobe * rng.lognormal(1.0);
            for (auto& r : rcs) if (rng.unit() < 0.12) r *= 5.0; // Doors, pipes, columns.
            const double off = w.half + 0.2;
            for (std::size_t i = 0; i < rcs.size(); ++i)
                out.push_back(w.na != 0 ? Scatterer{w.na * off, first.t[i], 0, rcs[i], 0, true} : Scatterer{first.t[i], w.nc * off, 0, rcs[i], 0, true});
            k = 2.0;
        } else k = b.roof == RoofShape::flat ? 1.0 : 0.3; // Far parapet seen across the roof.
        const double off = w.half - 0.25;
        for (std::size_t i = 0; i < second.t.size(); ++i) {
            const double rcs = k * edge_rcs * (metal ? 1.4 : 1.0) * second.spacing[i] * eave_lobe * rng.lognormal(0.9);
            const double a = w.na != 0 ? w.na * off : second.t[i], c = w.na != 0 ? second.t[i] : w.nc * off;
            out.push_back({a, c, roof_height(b, W, c) + 0.15, rcs, 0, false});
        }
    }
    const double area = L * W;
    const bool rough = !metal && roof_is_rough(b);
    if (!metal && !rough && std::min(L, W) > 6.0) { // Roof ribs / purlins.
        const double pitch = rng.uniform(1.5, 4.5);
        const bool along_length = b.roof != RoofShape::flat || rng.unit() < 0.5;
        const double span = along_length ? W : L, run = along_length ? L : W, cosn = std::abs(along_length ? lc : la);
        const double rib_lobe = 1.0 + 14.0 * lobe(std::acos(std::min(1.0, cosn)), 10.0);
        int budget = 20000;
        for (double line = -span / 2 + pitch * 0.5; line < span / 2 - 0.3; line += pitch)
            for (double dot = -run / 2 + 0.5; dot < run / 2 - 0.3 && budget > 0; dot += 0.9, --budget) {
                const double position = dot + rng.uniform(-0.2, 0.2);
                const double rcs = rib_rcs * rib_lobe * rng.lognormal(1.1) * (rng.unit() < 0.65 ? 1.0 : 0.0);
                const double a = along_length ? position : line, c = along_length ? line : position;
                if (rcs > 0) out.push_back({a, c, roof_height(b, W, c) + 0.05, rcs, 0, false});
            }
    }
    int vents; double median, sigma, up;
    if (metal) { vents = 2 + static_cast<int>(area / 8.0); median = 0.5; sigma = 1.0; up = 0.1; }
    else { vents = 1 + rng.poisson(area / (rough ? 55.0 : 140.0)); median = 0.7; sigma = 1.1; up = 0.8; }
    vents = std::min(vents, 4000);
    const double margin = std::min(1.0, 0.25 * std::min(L, W));
    for (int i = 0; i < vents; ++i) {
        const double a = rng.uniform(-L / 2 + margin, L / 2 - margin), c = rng.uniform(-W / 2 + margin, W / 2 - margin);
        out.push_back({a, c, roof_height(b, W, c) + up, median * std::exp(rng.normal(0.0, sigma)), 0, false});
    }
    if (b.roof == RoofShape::gable) {
        edge_dots(rng, L, 0.6, 1.4, first);
        const double ridge_lobe = 1.0 + 10.0 * lobe(std::acos(std::min(1.0, std::abs(lc))), 8.0);
        for (std::size_t i = 0; i < first.t.size(); ++i)
            out.push_back({first.t[i], 0, roof_height(b, W, 0) + 0.1, 0.05 * first.spacing[i] * ridge_lobe * rng.lognormal(0.8), 0, false});
    } else if (b.roof == RoofShape::arch && b.ridge > 0.0) {
        // A cylinder mirrors back only when the look direction is square to its axis.
        const double s = lc / std::max(tan_depression, 1e-3);
        const double q = s * (W / 2) / b.ridge;
        const double u = -q / std::sqrt(1.0 + q * q);
        edge_dots(rng, L, 0.5, 1.2, first);
        const double flash = lobe(std::asin(std::min(1.0, std::abs(la))), 8.0);
        const double c = u * W / 2;
        for (std::size_t i = 0; i < first.t.size(); ++i)
            out.push_back({first.t[i], c, roof_height(b, W, c) + 0.05, 0.4 * first.spacing[i] * (25.0 * flash + 0.12) * rng.lognormal(0.6), 0, false});
    }
}

// Vertical cylinder: near-base double-bounce arc, near rim arc, far inside-wall arc.
void tank_points(const Box& b, double la, double lc, std::vector<Scatterer>& out) {
    Rng rng = object_rng(b, 2);
    const double R = std::max(b.length / 2.0, 0.5), h = b.height;
    const double th0 = std::atan2(-lc, -la);
    const int n = 14;
    for (int i = 0; i < n; ++i) {
        const double th = th0 + rng.normal(0.0, 5.0 * radians);
        const double rcs = dihedral_gain * h * 1.4 * (0.35 * std::sqrt(R)) / n * 6.0 * rng.lognormal(0.7);
        out.push_back({(R + 0.2) * std::cos(th), (R + 0.2) * std::sin(th), 0, rcs, 0, true});
    }
    double shift = rng.uniform(0, 0.3 / R);
    for (double arc = -1.1; arc < 1.1; arc += 0.8 / R) {
        const double t = arc + shift, q = t / (10.0 * radians);
        const double rcs = 0.04 * (1.0 + 6.0 * std::exp(-q * q)) * rng.lognormal(0.8);
        out.push_back({(R - 0.1) * std::cos(th0 + t), (R - 0.1) * std::sin(th0 + t), h + 0.1, rcs, 0, false});
    }
    const double inner = tank_roof(b);
    shift = rng.uniform(0, 0.3 / R);
    for (double arc = -1.0; arc < 1.0; arc += 0.7 / R) {
        const double t = arc + shift, q = t / (32.0 * radians);
        const double rcs = 0.5 * std::exp(-q * q) * rng.lognormal(0.8);
        out.push_back({(R - 0.6) * std::cos(th0 + pi + t), (R - 0.6) * std::sin(th0 + pi + t), inner + 0.1, rcs, 0, false});
    }
    for (int i = 0; i < 4; ++i) {
        const double th = th0 + rng.uniform(-1.3, 1.3);
        const double z = rng.uniform(0.0, h);
        out.push_back({(R + 0.4) * std::cos(th), (R + 0.4) * std::sin(th), z, 1.5 * std::exp(rng.normal(0.0, 0.9)), 0, false});
    }
}

// Parked aircraft = a messy cluster of point returns: the main reflectors with
// satellites, delayed multi-bounce echoes, propeller smears, skin clutter,
// ground equipment and leading-edge / fuselage flashes at the right aspect.
void aircraft_points(const Box& b, double la, double lc, double cell, std::vector<Scatterer>& out) {
    Rng rng = object_rng(b, 4);
    const AircraftShape g = aircraft_shape(b);
    const double L = g.length, S = g.span, Ht = g.fin, hw = g.fuselage_width / 2;
    const double front = std::max(0.0, -la), rear = std::max(0.0, la); // Radar ahead of the nose / behind the tail.
    struct Main { double a, c, z, rcs; bool ground; };
    std::vector<Main> main{
        {0.5, 0.0, 0.5 * g.fuselage_height, 3.0, false}, {0.33, 0.0, 0.0, 5.0, true}, {0.27, 0.0, g.fuselage_height, 2.0, false},
        {-0.42, g.fin_c, Ht, 2.0, false}, {-0.38, g.fin_c, g.tail_height, 2.5, false}, {-0.44, g.tail_span, g.tail_height, 1.0, false}};
    std::vector<std::array<double, 2>> spinners;
    if (g.fighter) {
        const double gear = hw + 0.06 * S;
        for (const Main& m : {Main{-0.06, gear, 0.0, 7.0, true}, Main{0.03, hw, g.wing_height, 3.0, false},
                              Main{0.20, 0.8 * hw, 0.5 * g.fuselage_height, 1.0 + 12.0 * front * front, false},
                              Main{-0.49, 0.5 * hw, 0.5 * g.fuselage_height, 1.0 + 10.0 * rear * rear, false},
                              Main{-0.25, S / 2, g.wing_height, 1.5, false}, Main{-0.10, 0.27 * S, 0.7 * g.wing_height, 2.5, false},
                              Main{-0.16, 0.39 * S, 0.7 * g.wing_height, 2.0, false}}) main.push_back(m);
    } else {
        const double gear = hw + 0.4;
        for (const Main& m : {Main{0.04, gear, 0.0, 9.0, true}, Main{0.10, hw, g.wing_height, 4.0, false}, Main{0.06, S / 2, g.wing_height, 1.5, false},
                              Main{0.19, 0.17 * S, 0.8 * g.wing_height, 4.0 + 10.0 * front, false},
                              Main{0.16, 0.33 * S, 0.8 * g.wing_height, 4.0 + 10.0 * front, false},
                              Main{-0.05, 0.17 * S, 0.8 * g.wing_height, 2.0 + 4.0 * rear, false},
                              Main{-0.05, 0.33 * S, 0.8 * g.wing_height, 2.0 + 4.0 * rear, false}}) main.push_back(m);
        spinners = {{0.19, 0.17 * S}, {0.19, -0.17 * S}, {0.16, 0.33 * S}, {0.16, -0.33 * S}};
    }
    std::vector<Scatterer> core;
    for (const Main& m : main) {
        core.push_back({m.a * L, m.c, m.z, m.rcs, 0, m.ground});
        if (m.c > 1e-6) core.push_back({m.a * L, -m.c, m.z, m.rcs, 0, m.ground});
    }
    for (auto& p : core) p.a += rng.normal(0.0, 0.02 * L); // No two airframes line up the same way.
    for (auto& p : core) p.c += rng.normal(0.0, 0.25);
    for (auto& p : core) p.rcs = 0.25 * p.rcs * std::exp(rng.normal(0.0, 1.4));
    out.insert(out.end(), core.begin(), core.end());
    // Satellites: every reflector is really a small group (struts, doors, pylons, probes).
    for (const auto& p : core) for (int k = 0; k < 3; ++k) {
        const double a = p.a + rng.normal(0.0, 0.55), c = p.c + rng.normal(0.0, 0.55);
        const double z = std::max(p.z + rng.normal(0.0, 0.3), 0.0);
        out.push_back({a, c, z, p.rcs * 0.10 * std::exp(rng.normal(0.0, 1.7)), 0, p.ground});
    }
    // Delayed multi-bounce echoes: short ragged streaks down-range of the strong ones.
    std::vector<double> sorted;
    for (const auto& p : core) sorted.push_back(p.rcs);
    std::sort(sorted.begin(), sorted.end());
    const double median = sorted.empty() ? 0.0 : 0.5 * (sorted[(sorted.size() - 1) / 2] + sorted[sorted.size() / 2]);
    const double step = std::max(cell, 0.3);
    for (const auto& p : core) {
        if (!(p.rcs > median)) continue;
        const int count = rng.integer(3, 9);
        double delay = 0;
        for (int k = 0; k < count; ++k) {
            delay += rng.uniform(0.6, 1.5) * step;
            const double a = p.a + rng.normal(0.0, 0.12), c = p.c + rng.normal(0.0, 0.12);
            out.push_back({a, c, p.z, p.rcs * 0.30 * std::exp(-delay / 1.8) * rng.lognormal(1.2), delay, p.ground});
        }
    }
    // Propeller / fan modulation: smear in cross-range (object-frame cross-range axis = (-lc, la)).
    for (const auto& s : spinners) {
        const int count = rng.integer(6, 12);
        for (int k = 0; k < count; ++k) {
            const double t = rng.normal(0.0, 2.2);
            out.push_back({s[0] * L - lc * t, s[1] + la * t, 0.8 * g.wing_height,
                           (0.3 + 1.2 * front) * std::exp(-std::abs(t) / 2.5) * rng.lognormal(1.3), 0, false});
        }
    }
    // Fuselage: dense faint-to-bright returns, each smeared a little down-range.
    for (int k = 0, count = std::min(static_cast<int>(3.0 * L), 2000); k < count; ++k) {
        const double a = rng.uniform(-0.48, 0.5) * L, c = rng.uniform(-1.0, 1.0) * hw;
        const double rcs = 0.035 * std::exp(rng.normal(0.0, 1.7));
        out.push_back({a, c, 0.8 * g.fuselage_height, rcs, rng.exponential(0.7), false});
    }
    for (const auto& s : spinners) for (int k = 0; k < 10; ++k) { // Nacelles.
        const double a = s[0] * L + rng.uniform(-2.5, 1.0), c = s[1] + rng.normal(0.0, 0.6);
        const double rcs = 0.25 * std::exp(rng.normal(0.0, 1.4));
        out.push_back({a, c, 0.8 * g.wing_height, rcs, rng.exponential(1.0), false});
    }
    // Skin clutter: panel edges, antennas, pylons, stores.
    for (int k = 0, count = std::min(10 + static_cast<int>(L * S / 14.0), 4000); k < count; ++k) {
        const double a = rng.uniform(-0.5, 0.5) * L;
        const double reach = rng.uniform(-1.0, 1.0);
        const double c = reach * (rng.unit() < 0.5 ? hw : S / 2);
        const double z = aircraft_height(g, a, c, 0.5);
        const double rcs = 0.05 * std::exp(rng.normal(0.0, 1.8));
        if (z > 0) out.push_back({a, c, z, rcs, 0, false});
    }
    Dots dots;
    edge_dots(rng, 0.9 * L, 0.5, 1.6, dots); // Fuselage spine / panel lines.
    for (std::size_t i = 0; i < dots.t.size(); ++i)
        out.push_back({dots.t[i], rng.uniform(-0.3, 0.3) * hw, g.fuselage_height, 0.04 * dots.spacing[i] * rng.lognormal(1.6), 0, false});
    // Ground equipment beside the airframe: chocks, carts, extinguishers, tow bars.
    for (int k = 0, count = rng.integer(2, 6); k < count; ++k) {
        const double a = rng.uniform(-0.45, 0.55) * L;
        const double side = rng.unit() < 0.5 ? -1.0 : 1.0;
        const double c = side * rng.uniform(hw + 1.0, 0.5 * S + 2.0);
        const double z = rng.uniform(0.2, 1.2);
        out.push_back({a, c, z, 0.3 * std::exp(rng.normal(0.0, 1.3)), 0, true});
    }
    // Fuselage / ground double bounce: flashes when broadside.
    edge_dots(rng, 0.8 * L, 0.6, 1.5, dots);
    const double side = lc > 0 ? -1.0 : 1.0;
    const double broadside = lobe(std::asin(std::min(1.0, std::abs(la))), 9.0);
    for (std::size_t i = 0; i < dots.t.size(); ++i) {
        const double c = side * (hw + 0.2) + rng.normal(0.0, 0.15);
        out.push_back({dots.t[i] - 0.05 * L, c, 0, 0.04 * dots.spacing[i] * (45.0 * broadside + 0.5) * rng.lognormal(1.5), 0, true});
    }
    // Wing leading edges: flash when the look direction is square to the edge.
    for (const double sign : {1.0, -1.0}) {
        const double ea = (g.tip_le - g.root_le) * L, ec = sign * S / 2;
        const double el = std::max(std::hypot(ea, ec), 1e-6);
        double na = ec / el, nc = -ea / el; // Edge normal, pointing forward.
        if (na < 0) { na = -na; nc = -nc; }
        const double cosn = -(na * la + nc * lc);
        const double flash = cosn > 0 ? lobe(std::acos(std::min(1.0, std::abs(cosn))), 6.0) : 0.0;
        edge_dots(rng, el, 0.7, 2.2, dots);
        for (std::size_t i = 0; i < dots.t.size(); ++i) {
            const double f = (dots.t[i] + el / 2) / el;
            out.push_back({g.root_le * L + ea * f, ec * f, g.wing_height, 0.008 * dots.spacing[i] * (110.0 * flash + 0.4) * rng.lognormal(1.6), 0, false});
        }
    }
}

// A handful of lumpy returns: the corners nearest the radar, wheels along the
// radar-facing side, the cab / body step, top clutter; a flash when square-on.
void vehicle_points(const Box& b, double la, double lc, std::vector<Scatterer>& out) {
    Rng rng = object_rng(b, 11);
    const double L = b.length, W = b.width, h = b.height;
    const double sa = la > 0 ? -1.0 : 1.0, sc = lc > 0 ? -1.0 : 1.0; // Signs of the radar-facing sides.
    const double square = std::max(lobe(std::acos(std::min(1.0, std::abs(la))), 10.0), lobe(std::acos(std::min(1.0, std::abs(lc))), 10.0));
    const std::array<double, 3> corner_a{sa, sa, -sa}, corner_c{sc, -sc, sc}, corner_rcs{1.6, 0.6, 0.6};
    for (std::size_t i = 0; i < 3; ++i)
        out.push_back({corner_a[i] * (L / 2 + 0.1), corner_c[i] * (W / 2 + 0.1), 0, corner_rcs[i] * std::exp(rng.normal(0.0, 0.9)), 0, true});
    for (int k = 0, wheels = 2 + static_cast<int>(L / 3.0); k < wheels; ++k) {
        const double a = rng.uniform(-0.42, 0.42) * L;
        out.push_back({a, sc * (W / 2 + 0.1), 0, (0.5 + 5.0 * square) * std::exp(rng.normal(0.0, 0.9)), 0, true});
    }
    const double step = (0.5 - vehicle_profile(b).cab) * L;
    for (int k = 0; k < 2; ++k) {
        const double c = rng.uniform(-0.3, 0.3) * W;
        out.push_back({step, c, 0.8 * h, 1.8 * std::exp(rng.normal(0.0, 0.9)), 0, false});
    }
    for (int k = 0, top = 3 + static_cast<int>(L * W / 5.0); k < top; ++k) {
        const double a = rng.uniform(-0.48, 0.48) * L, c = rng.uniform(-0.45, 0.45) * W;
        out.push_back({a, c, h + 0.1, 0.4 * std::exp(rng.normal(0.0, 1.1)), 0, false});
    }
}
}
