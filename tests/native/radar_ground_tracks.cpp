// R-RAD-003 / D-R-RAD-003. Independent measured-track and lifecycle cases.
#include "../../EFM/source/GroundMovingTargets.h"
#include <cstdlib>
#include <iostream>
#include <string_view>

using namespace GroundMovingTargets;
namespace {
void require(bool condition, std::string_view message) {
    if (!condition) { std::cerr << "FAIL: " << message << '\n'; std::exit(1); }
}
RawReturn raw(unsigned host, Vec point, Vec velocity, double stamp) {
    return {host, point, velocity, stamp};
}
void permutation() {
    static Measurements ordinary, permuted;
    ordinary.reset(1); permuted.reset(1);
    for (unsigned step = 0; step < 20; ++step) {
        const double now = step*.2;
        require(ordinary.advance(now) == ClockState::current, "ordinary clock");
        require(permuted.advance(now) == ClockState::current, "permuted clock");
        const auto a = raw(11, {10000+8*now, -1000, -1000+2*now}, {8,0,2}, now);
        const auto b = raw(99, {15000+6*now, -1000, 1000-now}, {6,0,-1}, now);
        auto pa = a, pb = b;
        pa.private_source = (step%2) ? 7001 : 8001;
        pb.private_source = (step%2) ? 8001 : 7001;
        require(ordinary.queue(a, {}, 0, 1, false), "ordinary A queued");
        require(ordinary.queue(b, {}, 0, 1, false), "ordinary B queued");
        require(permuted.queue(pa, {}, 0, 1, false), "permuted A queued");
        require(permuted.queue(pb, {}, 0, 1, false), "permuted B queued");
        ordinary.release(now+.061); permuted.release(now+.061);
        static Contacts original, changed;
        original=ordinary.contacts();changed=permuted.contacts();
        require(original.size() == 2 && changed.size() == 2, "separated measured tracks survive");
        for (std::size_t i = 0; i < original.size(); ++i) {
            const auto& x = original[i]; const auto& y = changed[i];
            require(x.id == y.id && x.stamp == y.stamp && x.association_valid == y.association_valid,
                    "private ID permutation cannot alter token/time/authority");
            require(x.point.n == y.point.n && x.point.u == y.point.u && x.point.e == y.point.e,
                    "identical measured input has identical published geometry");
            require(x.id == 1 || x.id == 2, "token does not expose either scene namespace");
        }
    }
    std::cout << "PASS host-ID permutations: 40 delayed measured reports, 20 epochs\n";
}
void ambiguity() {
    static Measurements tracks;
    tracks.reset(1);
    bool coasted = false;
    for (unsigned step = 0; step <= 20; ++step) {
        const double now = step*.1;
        require(tracks.advance(now) == ClockState::current, "crossing clock");
        const double east = 60-30*now;
        require(tracks.queue(raw(100, {10000,-1000,-east}, {0,0,30}, now), {}, 0, 1, false), "crossing A queue");
        require(tracks.queue(raw(200, {10000,-1000,east}, {0,0,-30}, now), {}, 0, 1, false), "crossing B queue");
        tracks.release(now+.061);
        const auto contacts = tracks.contacts();
        require(contacts.size() <= 2, "ambiguity cannot create perfectly split duplicate tracks");
        for (const auto& value : contacts)
            if (!value.association_valid && value.stamp < now) coasted = true;
    }
    require(tracks.statistics().ambiguous > 0 && coasted, "ambiguous crossing coasts without sample renewal");
    std::cout << "PASS crossing ambiguity: coasted original observation; ambiguous="
              << tracks.statistics().ambiguous << '\n';
}
void rollback() {
    static Measurements tracks;
    tracks.reset(1);
    require(tracks.advance(100) == ClockState::current, "rollback starting clock");
    require(tracks.queue(raw(7, {10000,-1000,0}, {10,0,0}, 100), {}, 0, 1, true, {}, {1,2}), "old queued report");
    tracks.release(100.03);
    require(tracks.statistics().pending == 1 && tracks.contacts(true).empty(), "processing delay cannot be bypassed");
    require(tracks.advance(10) == ClockState::discontinuity, "rollback explicitly reported to native owner");
    require(tracks.statistics().pending == 0 && tracks.contacts(true).empty(), "rollback retires pending and filtered states");
    tracks.reset(2); // Native source owner must retire selection/range/consent with this same epoch.
    require(tracks.advance(10) == ClockState::current, "new epoch current");
    tracks.release(100.1);
    require(tracks.statistics().pending == 0 && tracks.contacts(true).empty(), "numerical catchup cannot replay old queue");
    tracks.reset(3);
    require(tracks.advance(100.2) == ClockState::current, "fresh epoch clock");
    require(tracks.queue(raw(8, {12000,-1000,0}, {10,0,0}, 100.2), {}, 0, 1, true, {}, {3,3}), "fresh current request");
    tracks.release(100.261);
    const auto current = tracks.contacts(true);
    require(current.size() == 1 && current[0].stamp == 100.2, "fresh observation restores without relabelled old time");
    require(tracks.belongs_to(current[0].id, {3,3}) && !tracks.belongs_to(current[0].id, {1,2}), "request epoch preserved");
    const auto hits = current[0].hits;
    tracks.release(100.27);
    require(tracks.contacts(true)[0].hits == hits, "released report cannot run twice");
    std::cout << "PASS queue rollback, old-time catchup, current-request recovery and single release\n";
}
void limits() {
    static Measurements tracks;
    tracks.reset(1);
    require(tracks.advance(0) == ClockState::current, "legitimate zero source time");
    require(!tracks.queue(raw(99, {10000,-1000,0}, {}, 1), {}, 0, .5, false), "future raw sample rejected");
    require(!tracks.queue(raw(99, {10000,-1000,0}, {}, 0), {}, 0, .5, true, {}, {2,1}), "foreign request epoch rejected");
    for (unsigned i = 0; i < maximum_returns; ++i)
        require(tracks.queue(raw(i+1, {10000,-1000,1000.0*i}, {}, 0), {}, 0, .5, false), "bounded batch queued");
    require(!tracks.queue(raw(99, {20000,-1000,0}, {}, 0), {}, 0, .5, false), "ninth dwell return rejected before row indexing");
    tracks.release(.119);
    require(tracks.contacts().empty(), "original .06/resource delay preserved");
    tracks.release(.12);
    require(tracks.statistics().pending == 0 && !tracks.contacts().empty(), "finite zero-time reports released");
    std::cout << "PASS zero time, finite eight-return batch and original processing delay\n";
}
void jump_and_capacity() {
    static Measurements tracks;
    tracks.reset(1);
    for(unsigned step=0;step<10;++step) {
        const double now=step*.2;
        require(tracks.advance(now)==ClockState::current,"mature track source clock");
        require(tracks.queue(raw(19,{10000+10*now,-1000,0},{10,0,0},now),{},0,1,false),"mature track queue");
        tracks.release(now+.061);
    }
    const auto prior=*tracks.find(1);
    require(tracks.advance(2)==ClockState::current,"jump source clock");
    require(tracks.queue(raw(19,{40000,-1000,0},{10,0,0},2),{},0,1,false),"jump report queue");
    tracks.release(2.061);
    const auto* retained=tracks.find(1);
    require(retained&&retained->stamp==prior.stamp&&retained->point.n==prior.point.n,
            "same host identity dragged established measured token through impossible jump");
    tracks.reset(2);
    for(unsigned i=0;i<maximum_pending;++i) {
        const double now=10+i*.001;
        require(tracks.advance(now)==ClockState::current,"pending capacity clock");
        require(tracks.queue(raw(i+1,{10000,-1000,0},{},now),{},0,.1,false),"pending capacity queue");
    }
    require(tracks.advance(10.04)==ClockState::current,"full pending clock");
    require(!tracks.queue(raw(99,{20000,-1000,0},{},10.04),{},0,.1,false)&&
        tracks.statistics().pending==maximum_pending,"full processing queue overwrote pending report");
    tracks.release(10.7);
    require(tracks.statistics().pending==0,"bounded pending work did not drain");
    std::cout<<"PASS impossible same-host jump and full 32-report processing capacity\n";
}
// Convoy mission speeds are 15..36 km/h; road geometry is produced by DCS at
// runtime. This independent arc-road case uses its 55m spacing and 250m/s
// aircraft at 9144m altitude, with a .75s maintenance cadence. It deliberately
// includes lateral geometry that the airborne 500m/s birth prior cannot resolve.
void dense_convoy() {
    static Measurements ordinary, permuted;
    for (unsigned scenario = 0; scenario < 8; ++scenario) {
        ordinary.reset(scenario+10); permuted.reset(scenario+10);
        const double speed = (15.0+3.0*scenario)/3.6;
        const double heading = -.29192056542295;
        const Vec own{250*std::cos(heading),0,250*std::sin(heading)};
        for (unsigned step = 0; step < 25; ++step) {
            const double now = step*.75;
            require(ordinary.advance(now)==ClockState::current, "convoy clock");
            require(permuted.advance(now)==ClockState::current, "permuted convoy clock");
            const Vec origin{own.n*now,9144,own.e*now};
            for (unsigned vehicle = 0; vehicle < 5; ++vehicle) {
                const double arc = (speed*now+55.0*vehicle)/500;
                const Vec point{20068+500*(1-std::cos(arc)),0,-6030+500*std::sin(arc)};
                const Vec velocity{speed*std::sin(arc),0,speed*std::cos(arc)};
                auto report = raw(vehicle+1,point,velocity,now);
                require(ordinary.queue(report,origin,heading,1,false,own), "arc convoy return");
                report.private_source = 100+(vehicle+step)%5;
                require(permuted.queue(report,origin,heading,1,false,own), "permuted arc convoy return");
            }
            ordinary.release(now+.061); permuted.release(now+.061);
            static Contacts a, b;
            a = ordinary.contacts(); b = permuted.contacts();
            require(a.size()==5 && b.size()==5, "55m convoy must retain five measured tokens");
            for (std::size_t i = 0; i < a.size(); ++i) {
                require(a[i].id==b[i].id && a[i].point.n==b[i].point.n
                    && a[i].point.e==b[i].point.e && a[i].stamp==b[i].stamp,
                    "dense convoy association must not depend on callback private IDs");
                require(a[i].stamp==now && a[i].association_valid, "separable convoy observation rejected");
                if (step>0) require(a[i].hits>1 && a[i].velocity_valid, "convoy never established measured velocity");
                if (step>4) require(length(a[i].velocity)<30, "fighter tangential speed leaked into ground track");
            }
        }
    }
    std::cout<<"PASS eight mission speeds, 55m arc-road spacing, .75s cadence and private-ID permutations\n";
}

// The flight log showed close pairs freezing first, then separated neighbors.
// Collapse one pair after stable acquisition: uncertainty may grow, but it must
// not become artificially more probable merely because its NIS denominator grew.
void clustered_coast() {
    static Measurements ordinary, permuted;
    ordinary.reset(101);permuted.reset(101);
    for(unsigned step=0;step<=600;++step) {
        const double now=step*.035;
        const Vec own{332,-90,0},origin{332*now,7500-90*now,0};
        if(step==60){ordinary.retarget();permuted.retarget();}
        require(ordinary.advance(now)==ClockState::current&&permuted.advance(now)==ClockState::current,
                "cluster clock");
        for(unsigned vehicle=0;vehicle<5;++vehicle) {
            const double closing=vehicle==4?5*std::min(now,10.4):0;
            const double along=55.0*vehicle-closing;
            const Vec point{16000-.85*along,75,.53*along};
            const Vec velocity=vehicle==4&&now<10.4?Vec{4.25,0,-2.65}:Vec{};
            auto report=raw(vehicle+1,point,velocity,now);
            require(ordinary.queue(report,origin,0,1,step>=60,own,{101,1},step>=60?1:0),"cluster return");
            report.private_source=100+(vehicle+step)%5;
            require(permuted.queue(report,origin,0,1,step>=60,own,{101,1},step>=60?1:0),"permuted cluster return");
        }
        ordinary.release(now+.03);permuted.release(now+.03);
        if(step<2)continue;
        for(unsigned token=1;token<=3;++token) {
            const auto* a=ordinary.find(token);const auto* b=permuted.find(token);
            require(a&&b&&a->stamp>=now-.15,
                    "uncertain close pair starved a separable measured neighbor");
            require(a->id==b->id&&a->stamp==b->stamp&&a->point.n==b->point.n&&a->point.e==b->point.e,
                    "cluster likelihood association depended on private callback identity");
            const Vec expected{16000-.85*55*(token-1),75,.53*55*(token-1)};
            require(length(a->point-expected)<20,"separated token jumped to the merged pair");
        }
        if(step>=63)require(ordinary.belongs_to(1,{101,1}),"cluster replaced selected measured-token ownership");
        if(now>11)for(unsigned token=4;token<=5;++token) {
            const auto* track=ordinary.find(token);
            require(track&&!track->association_valid&&track->stamp<10.5,
                    "indistinguishable merged pair gained false identity or renewed source time");
        }
    }
    require(ordinary.statistics().ambiguous>0,"cluster never exercised ambiguity");
    std::cout<<"PASS clustered-pair ambiguity cannot spread into three separable neighboring tracks\n";
}


Contact detection(unsigned id, Vec point, double stamp) {
    Contact value{};
    value.id = id; value.point = value.measured = point; value.stamp = stamp; value.association_valid = true;
    return value;
}
// Track file: acquire from one detection, mature on further detections, coast
// on the last velocity for eight seconds without one, then drop.
void track_lifecycle() {
    static TargetTracks tracks;
    tracks.clear();
    require(!tracks.request(detection(0, {1000,0,0}, 10), 10), "empty identifier became a track");
    require(!tracks.request(detection(5, {1000,0,0}, 1), 10), "detection older than the coast period became a track");
    require(tracks.request(detection(5, {1000,0,500}, 10), 10) && tracks.count() == 1, "fresh detection not acquired");
    require(tracks.request(detection(5, {9000,0,0}, 10), 10) && tracks.count() == 1 && tracks[0].point.n == 1000,
            "repeated request duplicated or reseeded a track");
    require(TargetTracks::quality(tracks[0], 10) == .25, "single-detection track is not low quality");
    require(!tracks.observe(5, {1000,0,0}, 10), "same detection updated the track twice");
    for (unsigned step = 1; step <= 10; ++step) {
        const double now = 10+step, wobble = (step%2) ? 6 : -6; // 12 m/s north, +/-6 m measurement error
        require(tracks.observe(5, {1000+12.0*step+wobble, 3, 500+wobble}, now), "detection rejected by its own track");
    }
    const auto& track = tracks[0];
    require(track.hits == 11 && track.updated == 20, "track did not count its detections");
    require(std::abs(track.velocity.n-12) < 3 && std::abs(track.velocity.e) < 3, "alpha-beta velocity estimate is off");
    require(std::abs(track.point.n-1120) < 8 && std::abs(track.point.e-500) < 8, "alpha-beta position estimate is off");
    require(TargetTracks::quality(track, 20.5) == 1 && TargetTracks::quality(track, 21.5) == 1,
            "maintained track lost quality inside the revisit interval");
    require(!tracks.observe(5, {5000,0,500}, 21), "detection far outside the gate moved the track");
    // No more detections: coast.
    tracks.advance(24);
    require(tracks.count() == 1, "track dropped after four seconds without detections");
    const auto coasted = TargetTracks::predicted(tracks[0], 24);
    require(std::abs(coasted.n-(1120+48)) < 25 && coasted.u == tracks[0].point.u, "coast did not follow the last velocity");
    const double middle = TargetTracks::quality(tracks[0], 24), late = TargetTracks::quality(tracks[0], 27.9);
    require(middle < 1 && middle > late && late > 0 && late < .05, "quality did not fall through the coast period");
    tracks.advance(28);
    require(tracks.count() == 1, "track dropped at exactly eight seconds");
    tracks.advance(28.01);
    require(tracks.count() == 0 && tracks.find(5) == TargetTracks::none, "track kept beyond eight seconds of memory");
    require(TargetTracks::quality(tracks[0], 28.01) == 0, "empty slot reports quality");
    std::cout << "PASS track acquire, alpha-beta update, gate, eight-second coast and drop\n";
}
void track_capacity() {
    static TargetTracks tracks;
    tracks.clear();
    for (unsigned id = 1; id <= 8; ++id)
        require(tracks.request(detection(id, {1000.0*id,0,0}, 5), 5), "eight tracks not accepted");
    require(!tracks.request(detection(9, {9000,0,0}, 5), 5) && tracks.count() == 8, "ninth track accepted");
    require(tracks.primary() == 0, "primary is not the longest-held track");
    require(tracks.drop(1) && tracks.count() == 7 && tracks.primary() == 1, "drop-one or primary succession failed");
    require(tracks.request(detection(9, {9000,0,0}, 5), 5) && tracks.find(9) == 0 && tracks.primary() == 1,
            "freed slot not reused or newcomer became primary");
    require(!tracks.drop(77) && !tracks.drop(9, true), "unknown or wrong-owner drop removed a track");
    auto old = detection(40, {500,0,0}, 5);
    require(tracks.drop(2) && tracks.request(old, 5, true), "single-track owner could not take a slot");
    tracks.drop_requested();
    require(tracks.count() == 1 && tracks.find(40) != TargetTracks::none, "drop-all removed the single-track owner's entry");
    require(tracks.drop(40, true) && tracks.count() == 0, "single-track owner could not release its entry");
    std::cout << "PASS eight-track limit, primary succession, drop-one and drop-all\n";
}
// Cross-range error grows with range; reports carry the unfiltered position
// and the vehicle's own line-of-sight speed with the aircraft's motion removed.
void measurement_noise() {
    double spread[2]{};
    const double ranges[2]{10000, 60000};
    for (unsigned far = 0; far < 2; ++far) {
        static Measurements tracks;
        tracks.reset(50+far);
        for (unsigned step = 0; step < 40; ++step) {
            const double now = step*.5;
            require(tracks.advance(now) == ClockState::current, "noise clock");
            const Vec point{ranges[far]-10*now, 0, 0};
            require(tracks.queue(raw(3, point, {-10,0,0}, now), {0,3000,0}, 0, 1, false, {200,0,0}), "noise report");
            tracks.release(now+.061);
            const auto* contact = tracks.find(1);
            require(contact && contact->stamp == now, "single mover lost");
            if (!contact) return;
            spread[far] = std::max(spread[far], std::abs(contact->measured.e));
            require(std::abs(contact->measured.n-point.n) < 40, "measured range error is not small");
            if (step > 0) require(std::abs(contact->radial_speed-10*point.n/std::hypot(point.n, 3000.0)) < 2,
                "radial speed still contains the aircraft's own motion");
        }
    }
    require(spread[0] > .1 && spread[0] < 12 && spread[1] > 2*spread[0] && spread[1] < 600,
            "cross-range error does not grow with range");
    require(Doppler::azimuth_sigma(60000) > Doppler::azimuth_sigma(10000)
        && Doppler::azimuth_sigma(1e9) == Doppler::beamwidth_rad/20, "azimuth error model changed");
    std::cout << "PASS cross-range error " << spread[0] << " m at 10 km, " << spread[1] << " m at 60 km; radial speed is ground-relative\n";
}
}
int main() {
    permutation(); ambiguity(); rollback(); limits(); jump_and_capacity(); dense_convoy(); clustered_coast();
    track_lifecycle(); track_capacity(); measurement_noise();
    std::cout << "Measured ground owner cases pass; native/DCS qualification remains separate.\n";
}
