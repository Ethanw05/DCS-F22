// GPL-3.0-or-later. Ports the existing source-clock and reciprocal-uniqueness policies.
#include "TacticalFusion.h"
#include <tuple>

namespace Tactical {
namespace {
bool usable(const Observation &o, double now, double limit) noexcept {
    return o.key.source > 0 && finite(o.time, 1e12) && now - o.time >= 0 && now - o.time <= limit &&
           finite(o.az, 1e12) && std::abs(o.az) <= 2 * pi + .001 && finite(o.el, 1e12) &&
           std::abs(o.el) <= pi / 2 + .001 && (o.key.sensor != RF || (o.signal >= 1 && o.signal <= 3));
}
bool key_less(const Observation &a, const Observation &b) noexcept {
    const auto &x = a.key;
    const auto &y = b.key;
    return std::tie(x.sensor, x.link, x.reporter, x.ppli, x.epoch, x.source) <
           std::tie(y.sensor, y.link, y.reporter, y.ppli, y.epoch, y.source);
}
bool unchanged(const Observation &a, const Observation &b) noexcept {
    return same(a.time, b.time) && same(a.received, b.received) && same(a.position.n, b.position.n) &&
           same(a.position.u, b.position.u) && same(a.position.e, b.position.e) && same(a.velocity.n, b.velocity.n) &&
           same(a.velocity.u, b.velocity.u) && same(a.velocity.e, b.velocity.e);
}
void candidate(Choice &c, unsigned index, const Score &s) noexcept {
    ++c.count;
    if (s.value < c.score) {
        c.second = c.score;
        c.score = s.value;
        c.index = static_cast<int>(index);
        c.ranked = s.ranked;
        c.confirm = s.confirm;
    } else
        c.second = std::min(c.second, s.value);
}
bool decisive(const Choice &c) noexcept {
    return c.count == 1 || c.score < 0 || (c.ranked && c.score * 2 < c.second && c.second - c.score > .1);
}
bool angular(const Observation &a, const Observation &b, double cone) noexcept {
    const double az = std::remainder(a.az - b.az, 2 * pi);
    return std::abs(az) <= cone && std::abs(a.el - b.el) <= cone;
}
Score stale_score(const Entry &a, const Entry &b, double now) noexcept {
    const Entry *radar = &a;
    const Entry *donor = &b;
    if (a.value.key.sensor == Datalink)
        std::swap(radar, donor);
    if (radar->value.key.sensor != Radar || donor->value.key.sensor != Datalink)
        return {};
    const auto &r = radar->value;
    const auto &d = donor->value;
    const double elapsed = now - (d.observation_known ? d.time : d.received);
    if (!finite(elapsed) || elapsed <= lease[Datalink] || elapsed > lifetime[Datalink] || now - r.time < 0 ||
        now - r.time > 1 ||
        !r.velocity_valid || !finite(r.position_sigma) || r.position_sigma < 0 || r.position_sigma > 100 ||
        !finite(r.velocity_sigma) || r.velocity_sigma < 0 || r.velocity_sigma > 25 || !r.position.valid() ||
        !r.velocity.valid() || !d.position.valid() || !d.velocity_valid || !d.velocity.valid())
        return {};
    const double distance = (r.position + r.velocity * (now - r.time) - d.position - d.velocity * elapsed).norm2();
    const double velocity = (r.velocity - d.velocity).norm2(), margin = 250 + 2 * r.position_sigma;
    if (distance > margin * margin || velocity > 2500)
        return {false, false, true, true, 0};
    return {true, true, false, true, distance / (margin * margin) + .1 * velocity / 2500};
}
bool preferred(const Observation &a, const Observation *b) noexcept {
    if (!b)
        return true;
    if (a.time != b->time)
        return a.time > b->time;
    if (a.key.ppli != b->key.ppli)
        return a.key.ppli;
    if (a.key.link != b->key.link)
        return a.key.link < b->key.link;
    return a.key.reporter < b->key.reporter;
}
} // namespace

std::uint32_t Fusion::allocate() noexcept {
    const auto id = next_id_;
    next_id_ = next_id_ % 16000000 + 1;
    return id;
}
void Fusion::reset() noexcept {
    for (auto &b : batches_) {
        b.count = 0;
        b.valid = false;
        b.sequence = -1;
    }
    for (auto &h : histories_) {
        h.count = 0;
        h.source = 0;
        h.time = -1;
        h.head = 0;
    }
    for (auto &s : stale_)
        s.used = false;
    previous_count_ = count_ = 0;
    clock_ = absent;
    result_.count = result_.observations_count = 0;
    result_.epoch = result_.epoch % 4294967294U + 1;
}
void Fusion::history(double now) noexcept {
    const auto &batch = batches_[Radar];
    if (radar_epoch_ != batch.epoch) {
        for (auto &h : histories_) {
            h.source = 0;
            h.count = 0;
            h.head = 0;
            h.time = -1;
        }
        radar_epoch_ = batch.epoch;
    }
    for (auto &h : histories_) {
        bool found = false;
        for (unsigned i = 0; i < batch.count; ++i)
            found = found || batch.contacts[i].key.source == h.source;
        if (!found) {
            h.source = 0;
            h.count = 0;
            h.head = 0;
            h.time = -1;
        }
    }
    for (unsigned i = 0; i < batch.count; ++i) {
        const auto &o = batch.contacts[i];
        if (!o.position.valid() || !finite(o.position_sigma) || o.position_sigma < 0 || now - o.time < 0 ||
            now - o.time > 1)
            continue;
        History *h = nullptr;
        for (auto &item : histories_)
            if (item.source == o.key.source) {
                h = &item;
                break;
            }
        if (!h)
            for (auto &item : histories_)
                if (!item.source) {
                    h = &item;
                    h->source = o.key.source;
                    break;
                }
        if (!h || o.time <= h->time)
            continue;
        h->samples[h->head] = {o.position, o.time, o.position_sigma};
        h->head = (h->head + 1) % 128;
        h->count = std::min(128U, h->count + 1);
        h->time = o.time;
    }
}
void Fusion::prepare_entry(unsigned index, const Observation &o, double now) noexcept {
    auto &e = entries_[index];
    e.value = o;
    e.previous = -1;
    e.history = -1;
    e.parent = index;
    for (unsigned p = 0; p < previous_count_; ++p)
        if (previous_[p].value.key == o.key) {
            e.previous = int(p);
            break;
        }
    e.identity = e.previous >= 0 ? previous_[unsigned(e.previous)].identity : allocate();
    e.unchanged = e.previous >= 0 && unchanged(o, previous_[unsigned(e.previous)].value);
    e.group = 0;
    while (e.group < group_count_ && !stream(groups_[e.group], o.key))
        ++e.group;
    if (e.group == group_count_ && group_count_ < groups_.size())
        groups_[group_count_++] = o.key;
    e.candidates.fill({});
    e.groups.reset();
    e.members.reset();
    e.conflicts.reset();
    e.links.reset();
    e.groups.set(e.group);
    e.members.set(index);
    e.age = std::max(0.0, now - o.time);
    const auto sensor = o.key.sensor;
    const double stamp = sensor == Datalink && !o.observation_known ? o.received : o.time;
    const double elapsed = now - stamp;
    e.current = finite(stamp) && elapsed >= 0 && elapsed <= lease[sensor];
    e.delayed = sensor == Datalink && finite(stamp) && elapsed > lease[Datalink] && elapsed <= lifetime[Datalink];
    e.object_class = sensor == MWS || (sensor == RF && o.general == 3) ? 1 : sensor == RF && o.general == 2 ? 2 : 0;
    e.position = {};
    if (sensor == Datalink)
        e.position = donor_position(o, now).value;
    if (sensor == Radar && o.position.valid() && elapsed >= 0 && elapsed <= 6) {
        if (o.velocity_valid && o.velocity.valid()) e.position = o.position + o.velocity * elapsed;
        else if (elapsed <= .25) e.position = o.position;
    }
    e.participant = sensor == Datalink && o.key.ppli && o.friendly && o.key.source == o.key.reporter ? o.key.source : 0;
    if (sensor == Radar)
        for (unsigned i = 0; i < histories_.size(); ++i)
            if (histories_[i].source == o.key.source) {
                e.history = int(i);
                break;
            }
}
unsigned Fusion::prepare(const Frame &f) noexcept {
    history(f.time);
    count_ = group_count_ = 0;
    for (unsigned sensor = 0; sensor < sensors; ++sensor) {
        auto &b = batches_[sensor];
        std::sort(b.contacts.begin(), b.contacts.begin() + b.count, key_less);
        for (unsigned j = 0; j < b.count && count_ < capacity; ++j) {
            const auto &o = b.contacts[j];
            if (f.time - o.time < 0 || f.time - o.time > lifetime[sensor])
                continue;
            prepare_entry(count_, o, f.time);
            ++count_;
        }
    }
    return count_;
}
bool Fusion::estimate(const Entry &e, double stamp, Vec &value, double &sigma) const noexcept {
    const auto &o = e.value;
    if (o.key.sensor == Datalink) {
        const double base = o.observation_known ? o.time : o.received, dt = stamp - base;
        if (!finite(base) || std::abs(dt) > lease[Datalink] || !o.position.valid() || !o.velocity.valid())
            return false;
        value = o.position + o.velocity * dt;
        sigma = std::sqrt(22500 + 625 * dt * dt);
        return true;
    }
    if (e.history >= 0) {
        const auto &h = histories_[unsigned(e.history)];
        int lo = 0, hi = int(h.count) - 1;
        const auto sample = [&h](int i) -> const HistorySample & {
            return h.samples[(h.head + 128 - h.count + unsigned(i)) % 128];
        };
        for (unsigned step = 0; step < 8 && lo <= hi; ++step) {
            const int mid = (lo + hi) / 2;
            const auto &p = sample(mid);
            if (p.time == stamp) {
                value = p.position;
                sigma = p.sigma;
                return true;
            }
            if (p.time < stamp)
                lo = mid + 1;
            else
                hi = mid - 1;
        }
        if (hi >= 0 && lo < int(h.count)) {
            const auto &a = sample(hi);
            const auto &b = sample(lo);
            const double gap = b.time - a.time;
            if (gap <= .5) {
                const double fraction = (stamp - a.time) / gap;
                value = a.position * (1 - fraction) + b.position * fraction;
                sigma = a.sigma * (1 - fraction) + b.sigma * fraction + std::sqrt(100 * gap * gap * gap / 3);
                return true;
            }
        }
    }
    const double dt = stamp - o.time;
    if (std::abs(dt) > 6 || (std::abs(dt) > .25 && !o.velocity_valid) || !o.position.valid() ||
        (o.velocity_valid && (!o.velocity.valid() || !finite(o.velocity_sigma) || o.velocity_sigma < 0)) ||
        !finite(o.position_sigma) || o.position_sigma < 0)
        return false;
    value = o.velocity_valid ? o.position + o.velocity * dt : o.position;
    const double velocity_sigma = o.velocity_valid ? o.velocity_sigma : 0;
    sigma = std::sqrt(o.position_sigma * o.position_sigma + dt * dt * velocity_sigma * velocity_sigma +
                      100 * std::pow(std::abs(dt), 3) / 3);
    return true;
}
int Fusion::rf_match(const Entry &ranged, const Entry &emitter, double now, double cone) const noexcept {
    const auto &a = ranged.value;
    const auto &b = emitter.value;
    if (b.general == 2 || b.general == 3)
        return 0;
    if (!b.origin.valid() || !b.world.valid() || !a.position.valid())
        return -1;
    const double stamp = a.key.sensor == Datalink && !a.observation_known ? a.received : a.time;
    if (!finite(stamp) || now - stamp < 0 || now - stamp > (a.key.sensor == Datalink ? lease[Datalink] : lease[Radar]) || now - b.time < 0 ||
        now - b.time > 12)
        return 0;
    Vec position;
    double sigma{};
    if (!estimate(ranged, b.origin_time, position, sigma))
        return 0;
    const auto delta = position - b.origin;
    const double distance = std::sqrt(delta.norm2());
    if (distance < 40)
        return 0;
    if (!cone) {
        if (sigma / distance > radians(3))
            return 0;
        cone = std::sqrt(radians(3) * radians(3) + std::pow(3 * sigma / distance, 2));
    }
    return delta.dot(b.world) / distance >= std::cos(cone) ? 1 : 0;
}
bool Fusion::continuity(const Entry &a, const Entry &b) const noexcept {
    if (a.identity != b.identity || a.previous < 0 || b.previous < 0 || a.object_class != b.object_class)
        return false;
    const auto ai = unsigned(a.previous), bi = unsigned(b.previous);
    if (!previous_[ai].links[bi] || !previous_[bi].links[ai])
        return false;
    const auto stable = [](const Entry &donor, const Entry &peer) {
        return donor.value.key.sensor == Datalink && donor.unchanged &&
               (peer.value.key.sensor == Radar ? peer.current : peer.unchanged);
    };
    return stable(a, b) || stable(b, a);
}
Score Fusion::score(unsigned ai, unsigned bi, double now) noexcept {
    const auto &a = entries_[ai];
    const auto &b = entries_[bi];
    if (a.object_class != b.object_class)
        return {};
    const auto conflict = [](const Entry &p, const Entry &q) {
        const auto id = q.value.key.sensor == RF ? q.value.key.source : q.participant;
        return p.participant && id && p.participant != id;
    };
    if (conflict(a, b) || conflict(b, a))
        return {false, false, true, false, 0};
    if (continuity(a, b))
        return {true, true, false, false, 4};
    if (a.delayed || b.delayed) {
        const auto s = stale_score(a, b, now);
        if (s.confirm)
            return s;
    }
    if (!a.current || !b.current)
        return {};
    const auto ppli = [this, now](const Entry &p, const Entry &q) {
        if (!p.participant || q.value.key.sensor != RF || p.participant != q.value.key.source)
            return false;
        const int matched = rf_match(p, q, now, radians(6));
        return matched == 1 || (matched < 0 && now - q.value.time <= 1 && angular(p.value, q.value, radians(6)));
    };
    if (ppli(a, b) || ppli(b, a))
        return {true, true, false, false, -1};
    if (a.position.valid() && b.position.valid()) {
        const double distance = (a.position - b.position).norm2();
        const bool have_motion = a.value.velocity_valid && b.value.velocity_valid
            && a.value.velocity.valid() && b.value.velocity.valid();
        const double velocity = have_motion ? (a.value.velocity - b.value.velocity).norm2() : 0;
        const double margin = std::min(1150.0, 500 + 25 * (a.age + b.age));
        if (distance > margin * margin || velocity > 10000)
            return {false, false, true, false, 0};
        return {true, true, false, false, distance / (margin * margin) + .1 * velocity / 10000};
    }
    if ((a.value.friendly && b.value.hostile) || (a.value.hostile && b.value.friendly))
        return {false, false, true, false, 0}; // A bearing cannot resolve opposing identification.
    int matched = -1;
    if (b.value.key.sensor == RF && (a.value.key.sensor == Radar || a.value.key.sensor == Datalink))
        matched = rf_match(a, b, now);
    if (matched < 0 && a.value.key.sensor == RF && (b.value.key.sensor == Radar || b.value.key.sensor == Datalink))
        matched = rf_match(b, a, now);
    if (matched >= 0)
        return {matched == 1, false, false, false, 0};
    if ((a.value.key.sensor != Datalink && now - a.value.time > 1) ||
        (b.value.key.sensor != Datalink && now - b.value.time > 1) ||
        (a.value.key.sensor == Datalink && !a.position.valid()) ||
        (b.value.key.sensor == Datalink && !b.position.valid()))
        return {};
    return {angular(a.value, b.value, radians(3)), false, false, false, 0};
}
void Fusion::match(double now) noexcept {
    for (unsigned a = 0; a < count_; ++a)
        for (unsigned b = a + 1; b < count_; ++b) {
            auto &x = entries_[a];
            auto &y = entries_[b];
            if (x.group == y.group)
                continue;
            const auto s = score(a, b, now);
            if (s.veto) {
                x.conflicts.set(b);
                y.conflicts.set(a);
            }
            if (s.present) {
                candidate(x.candidates[y.group], b, s);
                candidate(y.candidates[x.group], a, s);
            }
        }
}
unsigned Fusion::root(unsigned i) const noexcept {
    for (unsigned step = 0; step < capacity; ++step) {
        if (entries_[i].parent == i)
            return i;
        i = entries_[i].parent;
    }
    return i;
}
void Fusion::merge(unsigned a, unsigned b, unsigned &budget) noexcept {
    a = root(a);
    b = root(b);
    if (a == b)
        return;
    if ((entries_[a].groups & entries_[b].groups).any())
        return;
    for (unsigned i = 0; i < count_; ++i)
        if (entries_[a].members[i]) {
            for (unsigned j = 0; j < count_; ++j)
                if (entries_[b].members[j]) {
                    if (!budget)
                        return;
                    --budget;
                    if (entries_[i].conflicts[j])
                        return;
                }
        }
    if (entries_[b].identity < entries_[a].identity)
        std::swap(a, b);
    entries_[b].parent = a;
    entries_[a].groups |= entries_[b].groups;
    entries_[a].members |= entries_[b].members;
}
bool Fusion::confirm(const Entry &a, const Entry &b) noexcept {
    const Entry *r = &a;
    const Entry *d = &b;
    if (a.value.key.sensor == Datalink)
        std::swap(r, d);
    if (r->value.key.sensor != Radar || d->value.key.sensor != Datalink)
        return false;
    StaleRecord *record = nullptr;
    for (auto &s : stale_)
        if (s.used && s.radar == r->value.key && s.donor == d->value.key) {
            record = &s;
            break;
        }
    if (!record)
        for (auto &s : stale_)
            if (!s.used) {
                record = &s;
                s = {};
                s.used = true;
                s.radar = r->value.key;
                s.donor = d->value.key;
                break;
            }
    if (!record)
        return false;
    auto &s = *record;
    if (!s.active) {
        if (stale_count_ == 64)
            return false;
        ++stale_count_;
        s.active = true;
    }
    const double stamp = r->value.time;
    if (!s.count || !d->unchanged || stamp < s.last) {
        s.first = s.last = stamp;
        s.count = 1;
    } else if (stamp > s.last) {
        s.count = std::min(3U, s.count + 1);
        s.last = stamp;
    }
    return s.count >= 3 && stamp - s.first >= .5;
}
void Fusion::join() noexcept {
    for (auto &s : stale_)
        s.active = false;
    stale_count_ = 0;
    unsigned budget = capacity * capacity;
    // Stable stream order replaces the Lua hash iteration tie order.
    for (unsigned a = 0; a < count_; ++a)
        for (unsigned g = 0; g < group_count_; ++g) {
            auto &left = entries_[a];
            const auto &c = left.candidates[g];
            if (c.index < 0)
                continue;
            const auto b = unsigned(c.index);
            auto &right = entries_[b];
            const auto &back = right.candidates[left.group];
            if (back.index != int(a) || !decisive(c) || !decisive(back) || (c.confirm && !confirm(left, right)))
                continue;
            merge(a, b, budget);
            if (root(a) == root(b)) {
                left.links.set(b);
                right.links.set(a);
            }
        }
    for (auto &s : stale_)
        if (!s.active)
            s.used = false;
}
void Fusion::publish(double now) noexcept {
    std::array<std::uint32_t, capacity> used{};
    unsigned used_count = 0;
    for (unsigned i = 0; i < count_; ++i)
        if (entries_[i].parent == i) {
            auto &id = entries_[i].identity;
            if (std::find(used.begin(), used.begin() + used_count, id) != used.begin() + used_count)
                id = allocate();
            used[used_count++] = id;
        }
    result_.observations_count = count_;
    result_.time = now;
    for (unsigned i = 0; i < count_; ++i) {
        auto &e = entries_[i];
        e.identity = entries_[root(i)].identity;
        previous_[i] = {e.value, e.identity, e.links};
        result_.observations[i] = e.value;
    }
    previous_count_ = count_;
}
void Fusion::build(double now) noexcept {
    result_.count = 0;
    constexpr std::array<int, sensors> rank{5, 2, 3, 1, 4};
    constexpr std::array<double, sensors> fresh{1, 6, .5, 13, .5};
    for (unsigned i = 0; i < count_; ++i) {
        const auto &o = result_.observations[i];
        const auto sensor = o.key.sensor;
        unsigned index = 0;
        while (index < result_.count && result_.tracks[index].source != entries_[i].identity)
            ++index;
        if (index == result_.count) {
            result_.tracks[index] = {};
            result_.tracks[index].source = entries_[i].identity;
            ++result_.count;
        }
        auto &t = result_.tracks[index];
        const auto *old = observation(result_, t, sensor);
        if (!old)
            t.mask |= 1U << sensor;
        t.friendly = t.friendly || o.friendly;
        t.hostile = t.hostile || o.hostile;
        t.conflict = t.friendly && t.hostile;
        t.flight = t.flight || o.flight;
        t.display_flight = t.display_flight || (o.display_flight && o.display == 1);
        t.age = std::min(t.age, std::max(0.0, now - o.time));
        if (o.friendly)
            t.affiliation = 1;
        else if (o.hostile && t.affiliation != 1)
            t.affiliation = 0;
        if (!preferred(o, old))
            continue;
        t.observations[sensor] = int(i);
        const double age_now = std::max(0.0, now - o.time);
        if (sensor == RF) {
            t.signal = o.signal;
            t.label = o.label;
            if (o.fix.valid && now <= o.fix.expiry)
                t.fix = o.fix;
        }
        if ((sensor == Datalink || sensor == Radar) && t.label == 100)
            t.label = o.label;
        if (sensor == Radar) {
            t.selected = o.selected;
            t.estimated = o.estimated || age_now > .001;
            if (age_now <= 6) {
                t.range = o.range;
                t.measured_range = o.measured_range;
                t.range_time = o.time;
            }
        }
        const int score = (age_now <= fresh[sensor] ? 100 : 0) + rank[sensor];
        if (t.direction < 0 || score > t.direction_score ||
            (score == t.direction_score && o.time > result_.observations[unsigned(t.direction)].time)) {
            t.direction = int(i);
            t.direction_score = score;
            t.az = o.az;
            t.el = o.el;
            t.uncertainty = o.uncertainty;
        }
    }
    for (unsigned i = 0; i < result_.count; ++i) {
        auto &t = result_.tracks[i];
        if (t.flight)
            t.affiliation = 3;
        const auto *m = observation(result_, t, MWS);
        const auto *r = observation(result_, t, RF);
        if (m && !coast(m, MWS, 0, now))
            t.priority = 4;
        else if (r && !coast(r, RF, t.signal, now))
            t.priority = t.signal;
        else
            t.priority = (m || r) ? 1 : 0;
    }
    std::sort(result_.tracks.begin(), result_.tracks.begin() + result_.count, [](const Track &a, const Track &b) {
        if (a.selected != b.selected)
            return a.selected;
        if (a.priority != b.priority)
            return a.priority > b.priority;
        return a.source < b.source;
    });
}
const Result &Fusion::update(const Frame &f) noexcept {
    if (!f.powered || !finite(f.time, 1e12)) {
        if (finite(clock_, 1e12))
            reset();
        return result_;
    }
    if (finite(clock_, 1e12) && f.time < clock_)
        reset();
    clock_ = f.time;
    if (!f.infrared_ready) {
        batches_[IRST].count = 0;
        batches_[IRST].valid = false;
    }
    for (unsigned sensor = 0; sensor < sensors; ++sensor) {
        const auto &input = f.batches[sensor];
        auto &saved = batches_[sensor];
        if (!input.valid || !finite(input.sequence, 1e12) || input.sequence < 0 || !finite(input.time, 1e12) ||
            input.time > f.time + .05 || f.time - input.time > .25 ||
            (saved.valid && saved.epoch == input.epoch &&
             (input.time < saved.time || input.sequence == saved.sequence)))
            continue;
        saved.count = 0;
        saved.valid = true;
        saved.time = input.time;
        saved.sequence = input.sequence;
        saved.epoch = input.epoch;
        for (unsigned i = 0; i < std::min(input.count, limits_count[sensor]); ++i) {
            const auto &o = input.contacts[i];
            if (!usable(o, input.time, lifetime[sensor]))
                continue;
            unsigned j = 0;
            while (j < saved.count && !(saved.contacts[j].key == o.key))
                ++j;
            if (j == saved.count)
                saved.contacts[saved.count++] = o;
            else if (saved.contacts[j].time < o.time)
                saved.contacts[j] = o;
        }
    }
    prepare(f);
    match(f.time);
    join();
    publish(f.time);
    build(f.time);
    return result_;
}
} // namespace Tactical
