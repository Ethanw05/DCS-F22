// GPL-3.0-or-later. Display estimates retain their source ages and validity.
#include "TacticalDefense.h"
namespace Tactical {
namespace {
double number(double v, double fallback = 0) noexcept { return std::isfinite(v) ? v : fallback; }
bool proximity(double value) noexcept { return std::isfinite(value) && value >= 0 && value <= 1; }
Geo relative(const Track *t, const Snapshots &s) noexcept {
    if (!t || !s.own.position_valid)
        return {};
    const auto &f = t->fix;
    const double now = s.frame.time;
    if (!fix_current(f, now))
        return {};
    const double error = fix_radius(f, now);
    const auto delta = f.position - s.own.position;
    const double range = std::sqrt(delta.norm2());
    if (range < fix_min_range || range > fix_max_range || error > range * fix_max_relative_radius)
        return {};
    return {true, delta, range, error, std::max(0.0, now - f.time)};
}
// Marker class: 1 aircraft, 2 SAM/EWR, 3 AAA, 4 ship, 5 missile.
int kind(const Result &r, const Track *t) noexcept {
    if (!t)
        return 0;
    // The receiver's object class decides first; labels only split SAM from AAA.
    const auto *rf = observation(r, *t, RF);
    if (rf && rf->general == 2)
        return t->label == 107 ? 3 : 2;
    if (rf && rf->general == 3)
        return 4;
    if (rf && rf->general == 4)
        return 5;
    if (t->label == 105 || t->label == 106)
        return 2;
    if (t->label == 107)
        return 3;
    if (t->observations[MWS] >= 0 && t->observations[Radar] < 0)
        return 5;
    return 1;
}
struct Warning {
    bool optical{}, coasting{};
    int signal{};
};
Warning warning(const Result &r, const Track &t, double now) noexcept {
    const auto *rf = observation(r, t, RF);
    const auto *m = observation(r, t, MWS);
    const bool ir = m && age(m, now) <= .5;
    const int signal = rf && !coast(rf, RF, rf->signal, now) ? rf->signal : 0;
    return {ir, (rf || m) && !ir && !signal, signal};
}
bool coasting(const Result &r, const Track &t, double now, bool fallback) noexcept {
    for (const auto sensor : {RF, MWS, IRST}) {
        const auto *o = observation(r, t, sensor);
        if (o && !coast(o, sensor, t.signal, now))
            return false;
    }
    const auto *radar = observation(r, t, Radar);
    if (radar && age(radar, now) <= lease[Radar])
        return false;
    const auto *dl = observation(r, t, Datalink);
    if (!dl)
        return fallback;
    const double stamp = dl->observation_known ? dl->time : dl->received;
    return !finite(stamp) || now < stamp - .05 || now - stamp > lease[Datalink];
}
struct Motion {
    double length{}, rotation{};
    bool valid{};
};
Motion motion(const Result &r, const Track *t, double now, double heading, double range) noexcept {
    if (!t)
        return {};
    const auto *o = observation(r, *t, Radar);
    if (!o || !o->velocity_valid || now < o->time || now - o->time > lease[Radar]) {
        o = observation(r, *t, Datalink);
        if (!o || !o->observation_known || now < o->time || now - o->time > lease[Datalink] ||
            !donor_position(*o, now).valid)
            return {};
    }
    if (!finite(o->velocity.n) || !finite(o->velocity.e))
        return {};
    const double right = -o->velocity.n * std::sin(heading) + o->velocity.e * std::cos(heading);
    const double forward = o->velocity.n * std::cos(heading) + o->velocity.e * std::sin(heading);
    const double length = std::hypot(right, forward) * 10 * RwrPresentation::scope_radius / range;
    return length < 1e-8 ? Motion{} : Motion{length, -std::atan2(right, forward), true};
}
} // namespace
bool Defense::bind(const Ports &p) {
    bool okay = detail_.bind(p, "F22_DEFENSIVE_");
    okay = header_.bind(p, "F22_DEF_OV_") && okay;
    constexpr const char *prefixes[] = {"F22_DEFENSIVE_ID_RADAR_", "F22_DEFENSIVE_ID_RF_", "F22_DEFENSIVE_ID_DONOR_"};
    for (unsigned i = 0; i < 3; ++i)
        okay = identity_[i].bind(p, prefixes[i]) && okay;
    for (unsigned i = 0; i < 16; ++i)
        okay = overview_[i].bind(p, slot_name("F22_DEF_OV_", i)) && okay;
    reset();
    return okay;
}
void Defense::reset() noexcept {
    selected_ = 0;
    step_ = 0;
    detail_visible_ = false;
    detail_.invalidate();
    header_.invalidate();
    for (auto &p : identity_)
        p.invalidate();
    for (auto &p : overview_)
        p.invalidate();
}
void Defense::command(int c) noexcept {
    if (c == 10906)
        step_ = 1;
    else if (c == 10907)
        step_ = -1;
    else if (c == 10908)
        detail_visible_ = !detail_visible_;
}
void Defense::evidence(const Result &r, const Track *t, double now) noexcept {
    using O = IdentityOutput;
    constexpr Sensor sensors_used[] = {Radar, RF, Datalink};
    for (unsigned i = 0; i < 3; ++i) {
        auto &p = identity_[i];
        const auto sensor = sensors_used[i];
        const auto *o = t ? observation(r, *t, sensor) : nullptr;
        if (o && !o->friendly && !o->hostile)
            o = nullptr;
        const bool known = o && (sensor == Radar      ? o->identity_known
                                 : sensor == Datalink ? o->observation_known
                                                      : std::isfinite(o->identity_time));
        const double stamp = o ? number(o->identity_time, o->time) : absent;
        const double hostile = o ? number(o->hostile_time, stamp) : absent;
        const auto valid_age = [now](double time, bool qualified) {
            return qualified && finite(time, 1e12) && time >= 0 && now >= time - .05;
        };
        const bool a = valid_age(stamp, known), f = valid_age(stamp, o && o->friendly && known),
                   h = valid_age(hostile, o && o->hostile && known);
        const bool receive = o && valid_age(o->received, true);
        put(p, O::VALID, o != nullptr);
        put(p, O::KIND, o ? (sensor == Datalink ? 2 : 1) : 0);
        put(p, O::FRIENDLY, o && o->friendly);
        put(p, O::HOSTILE, o && o->hostile);
        put(p, O::AGE, a ? std::max(0.0, now - stamp) : 999);
        put(p, O::AGE_KNOWN, a);
        put(p, O::FRIEND_AGE, f ? std::max(0.0, now - stamp) : 999);
        put(p, O::FRIEND_AGE_KNOWN, f);
        put(p, O::HOSTILE_AGE, h ? std::max(0.0, now - hostile) : 999);
        put(p, O::HOSTILE_AGE_KNOWN, h);
        put(p, O::RECEIVE_AGE, receive ? std::max(0.0, now - o->received) : 999);
        put(p, O::RECEIVE_AGE_KNOWN, receive);
    }
}
void Defense::inspection(const Result &r, const Snapshots &s) noexcept {
    using O = DefenseOutput;
    const double now = s.frame.time;
    std::array<unsigned, capacity> threats{};
    unsigned count = 0;
    for (unsigned i = 0; i < r.count; ++i) {
        const auto &t = r.tracks[i];
        if (t.observations[MWS] >= 0 || (t.signal > 0 && (!s.own.critical || t.signal > 1)))
            threats[count++] = i;
    }
    std::sort(threats.begin(), threats.begin() + count, [&r](unsigned a, unsigned b) {
        const auto &x = r.tracks[a];
        const auto &y = r.tracks[b];
        return x.priority != y.priority ? x.priority > y.priority : x.source < y.source;
    });
    unsigned index = 0;
    for (unsigned i = 0; i < count; ++i)
        if (r.tracks[threats[i]].source == selected_) {
            index = i;
            break;
        }
    if (count)
        index = unsigned((int(index) + step_ + int(count)) % int(count));
    step_ = 0;
    const Track *t = count ? &r.tracks[threats[index]] : nullptr;
    selected_ = t ? t->source : 0;
    const auto *ir = t ? observation(r, *t, MWS) : nullptr;
    const auto *rf = t ? observation(r, *t, RF) : nullptr;
    const auto *radar = t ? observation(r, *t, Radar) : nullptr;
    const Observation *direction = nullptr;
    Sensor sensor = RF;
    if (ir && !coast(ir, MWS, 0, now)) {
        direction = ir;
        sensor = MWS;
    } else if (rf && !coast(rf, RF, t->signal, now))
        direction = rf;
    else if (ir && (!rf || ir->time >= rf->time)) {
        direction = ir;
        sensor = MWS;
    } else
        direction = rf;
    const double az = direction ? direction->az : 0;
    const double radius = rf ? (proximity(rf->power) ? RwrPresentation::proximity_radius(rf->power)
                                : t->signal == 1     ? RwrPresentation::signal_radius[1]
                                : t->signal == 2     ? RwrPresentation::signal_radius[2]
                                                     : RwrPresentation::signal_radius[3])
                             : .9;
    put(detail_, O::PROXIMITY_VALID, rf && proximity(rf->power));
    put(detail_, O::PROXIMITY, rf ? number(rf->power) : 0);
    put(detail_, O::X, std::sin(az) * radius);
    put(detail_, O::Y, std::cos(az) * radius);
    put(detail_, O::COUNT, count);
    put(detail_, O::INDEX, t ? index + 1 : 0);
    put(detail_, O::DETAIL, detail_visible_);
    put(detail_, O::SOURCE, selected_);
    put(detail_, O::LABEL, t ? t->label : 100);
    put(detail_, O::AZ_DEG, std::fmod(std::fmod(az * 180 / pi, 360) + 360, 360));
    put(detail_, O::EL_DEG, direction ? direction->el * 180 / pi : 0);
    put(detail_, O::AGE, age(direction, now));
    put(detail_, O::DIRECTION_SOURCE, direction ? (sensor == MWS ? 4 : 2) : 0);
    put(detail_, O::RF_AGE, age(rf, now));
    put(detail_, O::OPTICAL_AGE, age(ir, now));
    put(detail_, O::RANGE_AGE, age(radar, now));
    put(detail_, O::RANGE_ESTIMATED, t && t->estimated);
    put(detail_, O::RF, rf != nullptr);
    put(detail_, O::OPTICAL, ir != nullptr);
    put(detail_, O::SIGNAL, t ? t->signal : 0);
    put(detail_, O::AFFILIATION, t ? display_affiliation(r, *t, now) : -1);
    put(detail_, O::IDENTITY_CONFLICT, t && t->conflict);
    put(detail_, O::FRIENDLY_PROTECTED, t && t->friendly);
    evidence(r, t, now);
    put(detail_, O::RANGE_VALID, t && std::isfinite(t->range));
    put(detail_, O::RANGE_NM, t ? number(t->range) / 1852 : 0);
    const auto geo = relative(t, s);
    put(detail_, O::GEO_VALID, geo.valid);
    put(detail_, O::GEO_RANGE_NM, geo.valid ? geo.range / 1852 : 0);
    put(detail_, O::GEO_RADIUS_NM, geo.valid ? geo.radius / 1852 : 0);
    put(detail_, O::GEO_AGE, geo.valid ? geo.age : 999);
    put(detail_, O::GEO_STATUS, geo.valid ? 4 : rf && rf->geo_status != 4 ? rf->geo_status : 0);
    put(detail_, O::COAST, t && coast(ir, MWS, 0, now) && coast(rf, RF, t->signal, now));
    // Lua can withdraw these top-level gates while the native owner is delayed.
    put(detail_, O::VALID, t != nullptr, true);
}
void Defense::overview(const Result &r, const Snapshots &s) noexcept {
    using C = Controls;
    using O = OverviewOutput;
    using H = OverviewHeader;
    const double now = s.frame.time;
    const bool valid = s.frame.powered && s.own.pose_valid && finite(now);
    const double heading = valid ? s.own.heading : 0;
    double range = s.controls.get(C::F22_DEF_DISPLAY_RANGE_NM);
    if (!finite(range) || range < 1)
        range = s.controls.get(C::F22_RADAR_RANGE_NM);
    const bool ranged = finite(range) && range >= 1 && range <= 320;
    if (!ranged)
        range = 40;
    auto &rows = rows_;
    unsigned count = 0;
    if (valid)
        for (unsigned i = 0; i < r.count; ++i) {
            const auto &t = r.tracks[i];
            const auto warnings = warning(r, t, now);
            if (!finite(t.az) || !finite(t.el) || !finite(t.age) || t.age < 0 || std::abs(t.el) > pi / 2 + .001 ||
                (s.own.critical && !warnings.optical && warnings.signal <= 1))
                continue;
            const double ce = std::cos(t.el);
            const Vec v{ce * std::cos(t.az), std::sin(t.el), ce * std::sin(t.az)};
            Vec world = s.own.axes[0] * v.n + s.own.axes[1] * v.u + s.own.axes[2] * v.e;
            const bool onboard = finite(t.range) && t.range >= 40;
            const auto *d = observation(r, t, Datalink);
            auto dl = !onboard && s.own.position_valid && d ? donor_position(*d, now) : Position{};
            double dl_range = absent;
            if (dl.valid) {
                world = dl.value - s.own.position;
                dl_range = std::sqrt(world.norm2());
                if (dl_range >= 1)
                    world = world * (1 / dl_range);
                else {
                    dl.valid = false;
                    dl_range = absent;
                }
            }
            const auto geo = !onboard && !dl.valid ? relative(&t, s) : Geo{};
            if (geo.valid)
                world = geo.delta * (1 / geo.range);
            const double right = -world.n * std::sin(heading) + world.e * std::cos(heading),
                         forward = world.n * std::cos(heading) + world.e * std::sin(heading);
            const double horizontal = std::hypot(right, forward);
            if (horizontal < 1e-6)
                continue;
            rows[count++] = {i,
                             right,
                             forward,
                             horizontal,
                             dl_range,
                             geo,
                             (t.source == selected_ ? 100 : 0) + (warnings.optical ? 20 : 0) + warnings.signal * 3,
                             coasting(r, t, now, warnings.coasting)};
        }
    std::sort(rows.begin(), rows.begin() + count, [&r](const Projection &a, const Projection &b) {
        if (a.priority != b.priority)
            return a.priority > b.priority;
        if (a.coast != b.coast)
            return !a.coast;
        const auto &x = r.tracks[a.track];
        const auto &y = r.tracks[b.track];
        return x.age != y.age ? x.age < y.age : x.source < y.source;
    });
    unsigned proximity_count = 0, position_count = 0;
    for (unsigned i = 0; i < 16; ++i) {
        auto &p = overview_[i];
        const auto *q = i < count ? &rows[i] : nullptr;
        const auto *t = q ? &r.tracks[q->track] : nullptr;
        const auto *rf = t ? observation(r, *t, RF) : nullptr;
        const auto *d = t ? observation(r, *t, Datalink) : nullptr;
        double x = 0, y = 0, rotation = 0;
        bool has_range = false, estimated = false, relative_position = false, offscale = false;
        if (t) {
            const double distance_m = finite(t->range) && t->range >= 40 ? t->range : q->dl_range;
            has_range = ranged && std::isfinite(distance_m);
            estimated = ranged && !has_range && q->geo.valid;
            relative_position = !has_range && !estimated && rf && proximity(rf->power);
            const double distance = has_range   ? distance_m * q->horizontal / (range * 1852)
                                    : estimated ? q->geo.range * q->horizontal / (range * 1852)
                                                : 1;
            offscale = (has_range || estimated) && distance > 1;
            const double radius = relative_position ? RwrPresentation::proximity_radius(rf->power)
                                                    : RwrPresentation::scope_radius * std::min(1.0, distance);
            x = radius * q->right / q->horizontal;
            y = radius * q->forward / q->horizontal;
            rotation = -std::atan2(q->right, q->forward);
            if (relative_position)
                ++proximity_count;
            if (has_range || estimated)
                ++position_count;
        }
        put(p, O::X, x);
        put(p, O::Y, y);
        put(p, O::ROT, rotation);
        put(p, O::SOURCE, t ? t->source : 0);
        put(p, O::LABEL_CODE, t ? t->label : 100);
        const int contact_kind = kind(r, t);
        put(p, O::KIND, contact_kind);
        put(p, O::AFFILIATION, t ? display_affiliation(r, *t, now) : -1);
        put(p, O::IDENTITY_CONFLICT, t && t->conflict);
        put(p, O::DATALINK_OBSERVATION_KNOWN, d && d->observation_known);
        put(p, O::DATALINK_RECEIVE_AGE, d && finite(d->received) ? std::max(0.0, now - d->received) : 999);
        put(p, O::SELECTED, t && t->source == selected_);
        put(p, O::RANGED, has_range);
        put(p, O::PROXIMITY, relative_position);
        put(p, O::DATALINK, d ? d->key.link : 0);
        put(p, O::GEO, estimated);
        put(p, O::OFFSCALE, offscale);
        const auto vector = motion(r, t, now, heading, range * 1852);
        const bool moving = ranged && (has_range || estimated) && !offscale && contact_kind == 1 && vector.valid;
        put(p, O::VECTOR_LEN, moving ? vector.length : 0);
        put(p, O::VECTOR_ROT, vector.rotation);
        put(p, O::VECTOR_VALID, moving);
        put(p, O::OPTICAL, t && t->observations[MWS] >= 0);
        put(p, O::RF, rf != nullptr);
        put(p, O::RADAR, t && t->observations[Radar] >= 0);
        put(p, O::IRST, t && t->observations[IRST] >= 0);
        put(p, O::SOURCES, t ? t->mask : 0);
        const auto warnings = t ? warning(r, *t, now) : Warning{};
        const int signal = warnings.optical ? 3 : warnings.signal;
        const double pulse = RwrPresentation::pulse(now, signal);
        const bool coasting_now = t ? coasting(r, *t, now, warnings.coasting) : warnings.coasting;
        put(p, O::SIGNAL, warnings.signal);
        put(p, O::MWS_CURRENT, warnings.optical);
        put(p, O::PULSE, pulse);
        put(p, O::RF_CURRENT, warnings.signal > 0);
        put(p, O::COAST, coasting_now);
        put(p, O::ALPHA, coasting_now ? .4 : 1);
        put(p, O::ALERT, warnings.optical || warnings.signal >= 3);
        put(p, O::VALID, t != nullptr);
    }
    put(header_, H::RANGE_NM, range);
    put(header_, H::RANGE_VALID, ranged);
    put(header_, H::PROXIMITY_COUNT, proximity_count);
    put(header_, H::POSITION_COUNT, position_count);
    put(header_, H::Overflow, count > 16 ? count - 16 : 0);
    put(header_, H::COUNT, std::min(16U, count));
    put(header_, H::TIME, now);
    put(header_, H::VALID, valid, true);
}
bool Defense::publish(const Result &r, const Snapshots &s) noexcept {
    okay_ = true;
    inspection(r, s);
    overview(r, s);
    if (!okay_)
        unavailable();
    return okay_;
}
void Defense::unavailable() noexcept {
    detail_.set(DefenseOutput::VALID, 0, true);
    header_.set(OverviewHeader::VALID, 0, true);
}
} // namespace Tactical
