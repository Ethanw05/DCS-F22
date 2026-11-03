// GPL-3.0-or-later. Heading-up map and awareness-only packet publication.
#include "TacticalPresentation.h"
namespace Tactical {
namespace {
constexpr double origin = -.4, radius = 1.25;
double number(double v, double fallback = 0) noexcept {
    return std::isfinite(v) ? v : fallback;
}
bool inside(double x, double y) noexcept {
    return finite(x) && finite(y) && std::abs(x) < .94 && y > -.91 && y < .97;
}
struct Line {
    std::array<double, 4> xy{};
    bool valid{};
};
Line clip(double x1, double y1, double x2, double y2) noexcept {
    const double dx = x2 - x1, dy = y2 - y1;
    double lo = 0, hi = 1;
    const std::array<double, 4> p{-dx, dx, -dy, dy}, q{x1 + .965, .965 - x1, y1 + .925, .985 - y1};
    for (unsigned i = 0; i < 4; ++i) {
        if (std::abs(p[i]) < 1e-10) {
            if (q[i] < 0)
                return {};
        } else if (p[i] < 0)
            lo = std::max(lo, q[i] / p[i]);
        else
            hi = std::min(hi, q[i] / p[i]);
    }
    if (lo > hi)
        return {};
    return {{x1 + lo * dx, y1 + lo * dy, x1 + hi * dx, y1 + hi * dy}, true};
}
Point map(double n, double e, double heading, double factor, double px, double py) noexcept {
    return {(-n * std::sin(heading) + e * std::cos(heading)) * factor + px,
            origin + (n * std::cos(heading) + e * std::sin(heading)) * factor + py};
}
double fix_radius(const Fix &f, double now) noexcept {
    return f.radius + f.growth * std::max(0.0, now - f.radius_time);
}
bool fix_current(const Fix &f, double now) noexcept {
    return f.valid && now - f.time >= -.01 && now <= f.expiry && fix_radius(f, now) <= 10000;
}
const Observation *direction(const Result &r, const Track &t, double now, Sensor &sensor, bool awareness) noexcept {
    const auto *m = observation(r, t, MWS);
    const auto *rf = observation(r, t, RF);
    const Observation *o = nullptr;
    if (m && !coast(m, MWS, 0, now)) {
        o = m;
        sensor = MWS;
    } else if (rf && !coast(rf, RF, t.signal, now)) {
        o = rf;
        sensor = RF;
    } else if (m && (!rf || m->time >= rf->time)) {
        o = m;
        sensor = MWS;
    } else {
        o = rf;
        sensor = RF;
    }
    if (awareness && (!o || coast(o, sensor, t.signal, now))) {
        const auto *ir = observation(r, t, IRST);
        if (ir && !coast(ir, IRST, 0, now)) {
            o = ir;
            sensor = IRST;
        }
    }
    return o;
}
} // namespace
int display_affiliation(const Result &r, const Track &t, double now) noexcept {
    if (t.display_flight)
        return 3;
    const auto *radar = observation(r, t, Radar);
    int radar_identity = -1;
    if (radar && radar->coalition_known && radar->association_valid && now >= radar->time && now - radar->time <= 12 &&
        (radar->coalition == 0 || radar->coalition == 1 || radar->coalition == 3))
        radar_identity = radar->coalition;
    if (radar_identity == 3)
        return 3;
    const auto *dl = observation(r, t, Datalink);
    if (dl && now >= dl->time && now - dl->time <= 26) {
        if (dl->display_flight && dl->display == 1)
            return 3;
        if (t.affiliation != 3 && t.affiliation != 1 && t.affiliation != 0 && (dl->display == 1 || dl->display == 0))
            return dl->display;
    }
    return t.affiliation == 3 || t.affiliation == 1 || t.affiliation == 0 ? t.affiliation : radar_identity;
}
bool Presentation::bind(const Ports &p) {
    bool ok = header_.bind(p, "F22_TACTICAL_");
    ok = display_.bind(p, "F22_TSD_") && ok;
    ok = donor_.bind(p, "F22_DONOR_") && ok;
    ok = record_.bind(p, "F22_TACTICAL_DONOR_") && ok;
    for (unsigned i = 0; i < 64; ++i)
        ok = picture_[i].bind(p, slot_name("F22_TACTICAL_", i)) && ok;
    for (unsigned i = 0; i < 32; ++i)
        ok = routes_[i].bind(p, slot_name("F22_TSD_NAV_LEG_", i)) && ok;
    for (unsigned i = 0; i < 24; ++i)
        ok = offboard_[i].bind(p, slot_name("F22_TSD_DL_", i)) && ok;
    for (unsigned i = 0; i < 8; ++i) {
        ok = geo_[i].bind(p, slot_name("F22_TSD_GEO_", i)) && ok;
        ok = bearing_[i].bind(p, slot_name("F22_TSD_BEARING_", i)) && ok;
    }
    reset();
    return ok;
}
void Presentation::reset() noexcept {
    selected_ = donor_epoch_ = 0;
    step_ = donor_status_ = 0;
    accepted_ = false;
    for (auto &p : picture_)
        p.invalidate();
    for (auto &p : routes_)
        p.invalidate();
    for (auto &p : offboard_)
        p.invalidate();
    for (auto &p : geo_)
        p.invalidate();
    for (auto &p : bearing_)
        p.invalidate();
    display_.invalidate();
    donor_.invalidate();
    record_.invalidate();
    header_.invalidate();
}
void Presentation::command(int c) noexcept {
    if (c == 11140)
        step_ = 1;
    else if (c == 11141)
        step_ = -1;
    else if (c == 11142) {
        selected_ = 0;
        accepted_ = false;
        donor_status_ = 4;
    } else if (c == 11144 && selected_) {
        accepted_ = true;
        donor_status_ = 2;
    } else if (c == 11145)
        donor_status_ = 5;
    else if (c == 11146)
        donor_status_ = 6;
}
void Presentation::selection(const Result &r, const Snapshots &s) noexcept {
    using O = DonorOutput;
    using D = DonorRecord;
    const double now = s.frame.time;
    const bool power = s.frame.powered;
    if (!power || donor_epoch_ != s.datalink_epoch()) {
        selected_ = 0;
        accepted_ = false;
        donor_status_ = 0;
        donor_epoch_ = s.datalink_epoch();
    }
    std::array<unsigned, 64> donors{};
    unsigned count = 0;
    for (unsigned i = 0; i < std::min(160U, r.count) && count < 64; ++i) {
        const auto *d = observation(r, r.tracks[i], Datalink);
        if (power && d && donor_position(*d, now).valid)
            donors[count++] = i;
    }
    std::sort(donors.begin(), donors.begin() + count,
              [&r](unsigned a, unsigned b) { return r.tracks[a].source < r.tracks[b].source; });
    int index = -1;
    for (unsigned i = 0; i < count; ++i)
        if (r.tracks[donors[i]].source == selected_)
            index = int(i);
    if (step_ && count) {
        index = index < 0 ? (step_ > 0 ? 0 : int(count) - 1) : (index + step_ + int(count)) % int(count);
        selected_ = r.tracks[donors[unsigned(index)]].source;
        accepted_ = false;
        donor_status_ = 1;
    }
    step_ = 0;
    const Track *t = index >= 0 ? &r.tracks[donors[unsigned(index)]] : nullptr;
    if (!t) {
        if (selected_)
            donor_status_ = 3;
        selected_ = 0;
        accepted_ = false;
    }
    const auto *d = t ? observation(r, *t, Datalink) : nullptr;
    const auto position = d ? donor_position(*d, now) : Position{};
    // Watchdog gates also have a Lua writer; never cache their publication.
    put(donor_, O::VALID, t != nullptr, true);
    put(donor_, O::SOURCE, t ? t->source : 0);
    put(donor_, O::AWARENESS_ACCEPTED, accepted_);
    put(donor_, O::STATUS, donor_status_);
    put(donor_, O::COUNT, count);
    put(donor_, O::REPORTER, d ? d->key.reporter : 0);
    put(donor_, O::LINK, d ? d->key.link : 0);
    put(donor_, O::OBSERVATION_KNOWN, d && d->observation_known);
    put(donor_, O::OBSERVATION_AGE, d && d->observation_known ? position.age : 999);
    put(donor_, O::RECEIVE_AGE, d ? number(position.receive_age, 999) : 999);
    put(donor_, O::POSITION_STATE, position.valid ? position.state : 0);
    put(donor_, O::IDENTITY_CONFLICT, t && t->conflict);
    put(donor_, O::WEAPON_AUTHORITY, 0);
    put(record_, D::SEQUENCE, sequence_ - 1, true);
    put(record_, D::TIME, now, true);
    put(record_, D::VALID, d != nullptr, true);
    put(record_, D::SOURCE, d ? d->key.source : 0);
    put(record_, D::EPOCH, d ? d->key.epoch : 0);
    put(record_, D::OBS_TIME, d ? d->time : 0);
    put(record_, D::RECEIVE_TIME, d ? number(d->received) : 0);
    put(record_, D::OBSERVATION_KNOWN, d && d->observation_known);
    put(record_, D::N, d ? number(d->position.n) : 0);
    put(record_, D::U, d ? number(d->position.u) : 0);
    put(record_, D::E, d ? number(d->position.e) : 0);
    put(record_, D::VN, d ? number(d->velocity.n) : 0);
    put(record_, D::VU, d ? number(d->velocity.u) : 0);
    put(record_, D::VE, d ? number(d->velocity.e) : 0);
    put(record_, D::REPORTER, d ? d->key.reporter : 0);
    put(record_, D::LINK, d ? d->key.link : 0);
    if (okay_)
        put(record_, D::SEQUENCE, sequence_, true);
}
void Presentation::packet(const Result &r, double now) noexcept {
    using O = PictureOutput;
    for (unsigned i = 0; i < 64; ++i) {
        auto &p = picture_[i];
        const Track *t = i < r.count ? &r.tracks[i] : nullptr;
        const auto *radar = t ? observation(r, *t, Radar) : nullptr;
        const auto *rf = t ? observation(r, *t, RF) : nullptr;
        const auto *dl = t ? observation(r, *t, Datalink) : nullptr;
        const auto *mws = t ? observation(r, *t, MWS) : nullptr;
        const auto *ir = t ? observation(r, *t, IRST) : nullptr;
        const bool geo = t && fix_current(t->fix, now);
        put(p, O::SOURCE, t ? t->source : 0);
        put(p, O::SOURCES, t ? t->mask : 0);
        put(p, O::AGE, t ? t->age : 999);
        put(p, O::AZ, t ? t->az : 0);
        put(p, O::EL, t ? t->el : 0);
        put(p, O::AFFILIATION, t ? t->affiliation : -1);
        put(p, O::DISPLAY_SCHEMA, 1);
        put(p, O::DISPLAY_AFFILIATION, t ? display_affiliation(r, *t, now) : -1);
        put(p, O::LABEL_CODE, t ? t->label : 100);
        put(p, O::IDENTITY_CONFLICT, t && t->conflict);
        put(p, O::FRIENDLY_PROTECTED, t && t->friendly);
        put(p, O::RANGE_VALID, t && std::isfinite(t->range));
        put(p, O::RANGE_M, t ? number(t->range) : 0);
        put(p, O::RANGE_ESTIMATED, t && t->estimated);
        put(p, O::MEASURED_RANGE_M, t ? number(t->measured_range) : 0);
        put(p, O::RANGE_TIME, t ? t->range_time : 0);
        put(p, O::RADAR_AGE, age(radar, now));
        put(p, O::UNCERTAINTY_VALID, t && std::isfinite(t->uncertainty));
        put(p, O::UNCERTAINTY_RAD, t ? number(t->uncertainty) : 0);
        put(p, O::SELECTED, t && t->selected);
        put(p, O::RADAR_SOURCE, radar ? radar->key.source : 0);
        put(p, O::RADAR_EPOCH, radar ? radar->key.epoch : 0);
        put(p, O::IRST_AGE, age(ir, now));
        put(p, O::RADAR_MEASUREMENT_SOURCE, radar ? radar->measurement : 0);
        put(p, O::WEAPON_AUTHORITY, 0);
        put(p, O::DATALINK, dl ? dl->key.link : 0);
        put(p, O::DATALINK_AGE, age(dl, now));
        put(p, O::DATALINK_REPORTER, dl ? dl->key.reporter : 0);
        put(p, O::DATALINK_COAST, dl && donor_position(*dl, now).coast);
        put(p, O::DATALINK_OBSERVATION_KNOWN, dl && dl->observation_known);
        put(p, O::DATALINK_RECEIVE_AGE, dl && finite(dl->received) ? std::max(0.0, now - dl->received) : 999);
        put(p, O::RF_SIGNAL, t ? t->signal : 0);
        put(p, O::RF_GENERAL, rf ? rf->general : 0);
        put(p, O::RF_POWER_VALID, rf && std::isfinite(rf->power));
        put(p, O::RF_POWER, rf ? number(rf->power) : 0);
        const bool world = rf && rf->world.valid();
        put(p, O::RF_DIRECTION_VALID, world);
        put(p, O::RF_WORLD_N, world ? rf->world.n : 0);
        put(p, O::RF_WORLD_U, world ? rf->world.u : 0);
        put(p, O::RF_WORLD_E, world ? rf->world.e : 0);
        put(p, O::GEO_VALID, geo);
        put(p, O::GEO_N, geo ? t->fix.position.n : 0);
        put(p, O::GEO_U, geo ? t->fix.position.u : 0);
        put(p, O::GEO_E, geo ? t->fix.position.e : 0);
        put(p, O::GEO_RADIUS_M, geo ? fix_radius(t->fix, now) : 0);
        put(p, O::GEO_AGE, geo ? std::max(0.0, now - t->fix.time) : 999);
        put(p, O::GEO_SAMPLES, geo ? t->fix.samples : 0);
        put(p, O::OPTICAL, mws != nullptr);
        put(p, O::RF_AGE, age(rf, now));
        put(p, O::RF_COAST, rf && coast(rf, RF, t->signal, now));
        put(p, O::OPTICAL_AGE, age(mws, now));
        put(p, O::OPTICAL_COAST, mws && coast(mws, MWS, 0, now));
        put(p, O::THREAT_PRIORITY, t ? t->priority : 0);
        put(p, O::DIRECTION_SOURCE,
            t && t->direction >= 0 ? 1U << r.observations[unsigned(t->direction)].key.sensor : 0);
        put(p, O::VALID, t != nullptr);
    }
}
void Presentation::navigation(const Snapshots &s, bool enabled) noexcept {
    using C = Controls;
    using O = DisplayOutput;
    using R = RouteOutput;
    using I = RouteInput;
    const auto &c = s.controls;
    const double now = s.frame.time, stamp = c.get(C::F22_NAV_STEER_STAMP);
    const double range = c.get(C::F22_RADAR_RANGE_NM), factor = radius / (range * 1852), heading = s.own.heading;
    const double px = c.get(C::F22_RADAR_PAN_X), py = c.get(C::F22_RADAR_PAN_Y), n = c.get(C::F22_NAV_OWN_N),
                 e = c.get(C::F22_NAV_OWN_E);
    const bool nav = enabled && s.own.nav && c.get(C::F22_NAV_SOURCE) == 0 && c.get(C::F22_NAV_VALID) > .5 &&
                     c.get(C::F22_NAV_OWN_VALID) > .5 && c.get(C::F22_NAV_STEER_VALID) > .5 && finite(stamp) &&
                     now - stamp >= -.05 && now - stamp <= .5 && finite(n) && finite(e);
    for (unsigned i = 0; i < 32; ++i) {
        const auto &in = s.routes[i];
        auto &out = routes_[i];
        Line line;
        if (nav && in.get(I::VALID) > .5) {
            const double n1 = in.get(I::N1), e1 = in.get(I::E1), n2 = in.get(I::N2), e2 = in.get(I::E2);
            if (finite(n1) && finite(e1) && finite(n2) && finite(e2)) {
                const auto a = map(n1 - n, e1 - e, heading, factor, px, py),
                           b = map(n2 - n, e2 - e, heading, factor, px, py);
                line = clip(a.x, a.y, b.x, b.y);
            }
        }
        for (unsigned j = 0; j < 4; ++j)
            put(out, j, line.valid ? line.xy[j] : 0);
        put(out, R::ACTIVE, nav && in.get(I::ACTIVE) > .5);
        put(out, R::VALID, line.valid);
    }
    Point point;
    double id = 0;
    if (nav) {
        const double dn = c.get(C::F22_NAV_TARGET_N) - n, de = c.get(C::F22_NAV_TARGET_E) - e;
        if (finite(dn) && finite(de)) {
            point = map(dn, de, heading, factor, px, py);
            id = c.get(C::HUD_WP_INDEX);
        }
    }
    put(display_, O::NAV_X, point.x);
    put(display_, O::NAV_Y, point.y);
    put(display_, O::NAV_ID, number(id));
    put(display_, O::NAV_VALID, nav && inside(point.x, point.y));
    put(display_, O::NAV_LAYER, s.own.nav);
    put(display_, O::PASSIVE_LAYER, s.own.passive);
}
void Presentation::offboard(const Result &r, const Snapshots &s, bool enabled, const Visibility &on_map,
                            Visibility &shown) noexcept {
    using C = Controls;
    const double now = s.frame.time, heading = s.own.heading;
    const double factor = radius / (s.controls.get(C::F22_RADAR_RANGE_NM) * 1852);
    const double px = s.controls.get(C::F22_RADAR_PAN_X), py = s.controls.get(C::F22_RADAR_PAN_Y);
    auto &offboard = offboard_work_;
    unsigned offboard_count = 0;
    if (enabled && s.own.position_valid)
        for (unsigned i = 0; i < r.count; ++i) {
            const auto *dl = observation(r, r.tracks[i], Datalink);
            if (!dl || on_map[i])
                continue;
            const auto q = donor_position(*dl, now);
            if (!q.valid)
                continue;
            auto p = map(q.value.n - s.own.position.n, q.value.e - s.own.position.e, heading, factor, px, py);
            const double dx = p.x, dy = p.y - origin;
            double scale = 1;
            if (std::abs(dx) > .85)
                scale = std::min(scale, .85 / std::abs(dx));
            if (dy > 0 && p.y > .88)
                scale = std::min(scale, (.88 - origin) / dy);
            else if (dy < 0 && p.y < -.86)
                scale = std::min(scale, (-.86 - origin) / dy);
            const double right = -dl->velocity.n * std::sin(heading) + dl->velocity.e * std::cos(heading);
            const double forward = dl->velocity.n * std::cos(heading) + dl->velocity.e * std::sin(heading);
            const double length = std::hypot(right, forward) * 10 * factor;
            offboard[offboard_count++] = {i,
                                          {dx * scale, origin + dy * scale},
                                          q,
                                          -std::atan2(dx, dy),
                                          length >= 1e-8 ? -std::atan2(right, forward) : 0,
                                          length >= 1e-8 ? length : 0,
                                          r.tracks[i].source == selected_,
                                          scale < 1,
                                          length >= 1e-8 && !q.coast && scale == 1};
        }
    std::sort(offboard.begin(), offboard.begin() + offboard_count, [&r](const Offboard &a, const Offboard &b) {
        if (a.selected != b.selected)
            return a.selected;
        if (a.position.coast != b.position.coast)
            return !a.position.coast;
        if (a.offscale != b.offscale)
            return !a.offscale;
        if (a.position.age != b.position.age)
            return a.position.age < b.position.age;
        return r.tracks[a.track].source < r.tracks[b.track].source;
    });
    publish_offboard(r, now, offboard_count, shown);
}
void Presentation::publish_offboard(const Result &r, double now, unsigned offboard_count, Visibility &shown) noexcept {
    using O = DisplayOutput;
    using D = OffboardOutput;
    const auto &offboard = offboard_work_;
    for (unsigned i = 0; i < 24; ++i) {
        auto &p = offboard_[i];
        const auto *q = i < offboard_count ? &offboard[i] : nullptr;
        const auto *t = q ? &r.tracks[q->track] : nullptr;
        if (q)
            shown.set(q->track);
        const auto *dl = t ? observation(r, *t, Datalink) : nullptr;
        const auto *rf = t ? observation(r, *t, RF) : nullptr;
        const auto *ir = t ? observation(r, *t, IRST) : nullptr;
        const auto *m = t ? observation(r, *t, MWS) : nullptr;
        put(p, D::X, q ? q->p.x : 0);
        put(p, D::Y, q ? q->p.y : 0);
        put(p, D::SOURCE, t ? t->source : 0);
        put(p, D::AGE, q ? q->position.age : 999);
        put(p, D::LINK, dl ? dl->key.link : 0);
        put(p, D::REPORTER, dl ? dl->key.reporter : 0);
        put(p, D::AFFILIATION, t ? display_affiliation(r, *t, now) : -1);
        put(p, D::ROT, q ? q->rotation : 0);
        put(p, D::COAST, q && q->position.coast);
        put(p, D::VALID, q != nullptr);
        put(p, D::OFFSCALE, q && q->offscale);
        put(p, D::RF_SIGNAL, rf && !coast(rf, RF, t->signal, now) ? t->signal : 0);
        put(p, D::IRST, ir && !coast(ir, IRST, 0, now));
        put(p, D::MWS_CURRENT, m && !coast(m, MWS, 0, now));
        put(p, D::IDENTITY_CONFLICT, t && t->conflict);
        put(p, D::SA_SELECTED, q && q->selected);
        put(p, D::VECTOR_ROT, q ? q->vector_rotation : 0);
        put(p, D::VECTOR_VALID, q && q->vector_valid);
        put(p, D::VECTOR_LEN, q && q->vector_valid ? q->vector_length : 0);
    }
    put(display_, O::DL_COUNT, std::min(24U, offboard_count));
    put(display_, O::DL_OVERFLOW, offboard_count > 24 ? offboard_count - 24 : 0);
}
void Presentation::geolocation(const Result &r, const Snapshots &s, bool enabled, const Visibility &on_map,
                               const Visibility &shown, Visibility &located) noexcept {
    using C = Controls;
    using O = DisplayOutput;
    const double now = s.frame.time, heading = s.own.heading;
    using G = GeoOutput;
    const double factor = radius / (s.controls.get(C::F22_RADAR_RANGE_NM) * 1852);
    const double px = s.controls.get(C::F22_RADAR_PAN_X), py = s.controls.get(C::F22_RADAR_PAN_Y);
    auto &estimates = estimates_;
    unsigned estimate_count = 0;
    if (enabled && s.own.passive && s.own.position_valid)
        for (unsigned i = 0; i < r.count; ++i) {
            const auto &fix = r.tracks[i].fix;
            if (on_map[i] || shown[i] || !fix_current(fix, now))
                continue;
            const auto delta = fix.position - s.own.position;
            const double distance = std::sqrt(delta.norm2()), error = fix_radius(fix, now);
            if (distance < 500 || distance > 300000 || error > distance * .5)
                continue;
            const auto p = map(delta.n, delta.e, heading, factor, px, py);
            if (!inside(p.x, p.y))
                continue;
            estimates[estimate_count++] = {p, error * factor, std::max(0.0, now - fix.time), i};
            if (estimate_count <= 8)
                located.set(i);
        }
    for (unsigned i = 0; i < 8; ++i) {
        auto &p = geo_[i];
        const auto *q = i < estimate_count ? &estimates[i] : nullptr;
        const auto *t = q ? &r.tracks[q->track] : nullptr;
        put(p, G::X, q ? q->p.x : 0);
        put(p, G::Y, q ? q->p.y : 0);
        put(p, G::SOURCE, t ? t->source : 0);
        put(p, G::AGE, q ? q->age : 999);
        put(p, G::AFFILIATION, t ? t->affiliation : -1);
        for (unsigned axis = 0; axis < 2; ++axis) {
            Line line;
            if (q)
                line = axis == 0 ? clip(q->p.x - q->radius, q->p.y, q->p.x + q->radius, q->p.y)
                                 : clip(q->p.x, q->p.y - q->radius, q->p.x, q->p.y + q->radius);
            const unsigned base = axis == 0 ? G::H_X1 : G::V_X1;
            for (unsigned j = 0; j < 4; ++j)
                put(p, base + j, line.valid ? line.xy[j] : 0);
            put(p, base + 4, line.valid);
        }
        put(p, G::VALID, q != nullptr);
    }
    put(display_, O::GEO_COUNT, std::min(8U, estimate_count));
    put(display_, O::GEO_OVERFLOW, estimate_count > 8 ? estimate_count - 8 : 0);
}
void Presentation::bearings(const Result &r, const Snapshots &s, bool enabled, const Visibility &on_map,
                            const Visibility &shown, const Visibility &located) noexcept {
    using C = Controls;
    using O = DisplayOutput;
    const double now = s.frame.time, heading = s.own.heading;
    auto &bearings = bearings_work_;
    unsigned bearing_count = 0;
    const Track *selected = nullptr;
    for (unsigned i = 0; i < r.count; ++i) {
        const auto &t = r.tracks[i];
        if (t.selected)
            selected = &t;
        if (!enabled || !s.own.passive || s.controls.get(C::F22_RADAR_ZOOM) > 1 || on_map[i] || located[i] || shown[i])
            continue;
        Sensor sensor = RF;
        const auto *o = direction(r, t, now, sensor, true);
        if (!o)
            continue;
        const double ce = std::cos(o->el);
        const Vec v{ce * std::cos(o->az), std::sin(o->el), ce * std::sin(o->az)};
        const Vec world = s.own.axes[0] * v.n + s.own.axes[1] * v.u + s.own.axes[2] * v.e;
        const double right = -world.n * std::sin(heading) + world.e * std::cos(heading),
                     forward = world.n * std::cos(heading) + world.e * std::sin(heading);
        const double horizontal = std::hypot(right, forward);
        if (horizontal < 1e-6)
            continue;
        const auto *ir = observation(r, t, IRST);
        bearings[bearing_count++] = {i,
                                     {.2 * right / horizontal, origin + .2 * forward / horizontal},
                                     std::atan2(right, forward),
                                     age(o, now),
                                     sensor == MWS,
                                     sensor == IRST,
                                     ir && !coast(ir, IRST, 0, now),
                                     coast(o, sensor, t.signal, now),
                                     1};
    }
    publish_bearings(r, bearing_count);
    put(display_, O::SELECTED_RADAR, enabled && selected && selected->observations[Radar] >= 0);
    put(display_, O::SELECTED_RF, enabled && selected && selected->observations[RF] >= 0);
    put(display_, O::SELECTED_OPTICAL, enabled && selected && selected->observations[MWS] >= 0);
    put(display_, O::SELECTED_IRST, enabled && selected && selected->observations[IRST] >= 0);
}
void Presentation::publish_bearings(const Result &r, unsigned bearing_count) noexcept {
    using O = DisplayOutput;
    using B = BearingOutput;
    auto &bearings = bearings_work_;
    auto &clusters = clusters_;
    unsigned cluster_count = 0;
    std::sort(bearings.begin(), bearings.begin() + bearing_count, [&r](const Bearing &a, const Bearing &b) {
        const auto &x = r.tracks[a.track];
        const auto &y = r.tracks[b.track];
        return x.priority != y.priority ? x.priority > y.priority : x.source < y.source;
    });
    for (unsigned i = 0; i < bearing_count; ++i) {
        const auto &c = bearings[i];
        unsigned j = 0;
        for (; j < cluster_count; ++j) {
            const auto &a = clusters[j];
            const double distance = std::abs(std::atan2(std::sin(c.angle - a.angle), std::cos(c.angle - a.angle)));
            if (distance < radians(10) && c.optical == a.optical && c.irst == a.irst &&
                c.contributor == a.contributor && c.coasting == a.coasting &&
                r.tracks[c.track].affiliation == r.tracks[a.track].affiliation)
                break;
        }
        if (j < cluster_count)
            ++clusters[j].count;
        else
            clusters[cluster_count++] = c;
    }
    unsigned represented = 0;
    for (unsigned i = 0; i < 8; ++i) {
        auto &p = bearing_[i];
        const auto *c = i < cluster_count ? &clusters[i] : nullptr;
        const auto *t = c ? &r.tracks[c->track] : nullptr;
        if (c)
            represented += c->count;
        put(p, B::X, c ? c->p.x : 0);
        put(p, B::Y, c ? c->p.y : 0);
        put(p, B::AGE, c ? c->age : 999);
        put(p, B::SOURCE, t ? t->source : 0);
        put(p, B::OPTICAL, c && c->optical);
        put(p, B::IRST, c && c->irst);
        put(p, B::IRST_CONTRIBUTOR, c && c->contributor);
        put(p, B::COAST, c && c->coasting);
        put(p, B::AFFILIATION, t ? t->affiliation : -1);
        put(p, B::COUNT, c ? c->count : 0);
        put(p, B::EXTRA_COUNT, c ? c->count - 1 : 0);
        put(p, B::VALID, c != nullptr);
    }
    put(display_, O::BEARING_TOTAL, bearing_count);
    put(display_, O::BEARING_SHOWN, std::min(8U, cluster_count));
    put(display_, O::BEARING_OMITTED, bearing_count - represented);
}
void Presentation::situation(const Result &r, const Snapshots &s, bool enabled) noexcept {
    Visibility on_map, shown, located;
    for (unsigned i = 0; i < r.count; ++i)
        if (const auto *radar = observation(r, r.tracks[i], Radar))
            for (const auto &slot : s.scope)
                if (slot.get(ScopeInput::VALID) > .5 && slot.get(ScopeInput::SOURCE) == radar->key.source)
                    on_map.set(i);
    offboard(r, s, enabled, on_map, shown);
    geolocation(r, s, enabled, on_map, shown, located);
    bearings(r, s, enabled, on_map, shown, located);
}
bool Presentation::publish(const Result &r, const Snapshots &s) noexcept {
    using H = PictureHeader;
    sequence_ = std::fmod(sequence_, 15999998) + 2;
    okay_ = true;
    put(header_, H::SEQUENCE, sequence_ - 1, true);
    put(display_, DisplayOutput::VALID, 0, true);
    selection(r, s);
    packet(r, s.frame.time);
    const double range = s.controls.get(Controls::F22_RADAR_RANGE_NM);
    const bool enabled = s.frame.powered && s.own.pose_valid && finite(range) && range >= .03125 && range <= 320 &&
                         s.controls.get(Controls::F22_AG_RADAR_PAGE) < .5;
    navigation(s, enabled);
    situation(r, s, enabled);
    put(header_, H::SCHEMA, 2, true);
    put(header_, H::EPOCH, r.epoch, true);
    put(header_, H::TIME, s.frame.time, true);
    put(header_, H::COUNT, std::min(64U, r.count), true);
    put(header_, H::Overflow, r.count > 64 ? r.count - 64 : 0, true);
    if (okay_) {
        put(display_, DisplayOutput::VALID, enabled, true);
        put(header_, H::SEQUENCE, sequence_, true);
    }
    if (!okay_)
        unavailable();
    return okay_;
}
void Presentation::unavailable() noexcept {
    header_.set(PictureHeader::SEQUENCE, 1, true);
    header_.set(PictureHeader::COUNT, 0, true);
    display_.set(DisplayOutput::VALID, 0, true);
    record_.set(DonorRecord::VALID, 0, true);
    donor_.set(DonorOutput::VALID, 0, true);
}
} // namespace Tactical
