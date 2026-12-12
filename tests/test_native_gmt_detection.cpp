// GPL-3.0-or-later. Ground-mover Doppler detection model for a fictional
// flight-sim cockpit display. Every number checked here is a game estimate
// defined in GroundMovingTargets.h. The scene-query path that applies this
// model is exercised in tests/native/radar_ground_callbacks.cpp.
#include "../EFM/source/GroundMovingTargets.h"
#include <cstdlib>
#include <iostream>
#include <string_view>

using namespace GroundMovingTargets;
namespace {
constexpr double degree = pi/180, mile = 1852;
void require(bool condition, std::string_view message) {
    if (!condition) { std::cerr << "FAIL: " << message << '\n'; std::exit(1); }
}
bool near(double a, double b, double tolerance = 1e-9) { return std::abs(a-b) <= tolerance; }
Vec look(double azimuth, double range = 20000, double height = 6000) {
    return {range*std::cos(azimuth), -height, range*std::sin(azimuth)};
}
// MDV = 2.5 + .5 * V * 2.2deg * |sin(angle off ground track)|, capped at 8 m/s.
void mdv_against_angle() {
    const Vec own{250, 0, 0};
    require(near(Doppler::mdv(own, look(0)), 2.5), "MDV on the ground track is not the 2.5 m/s floor");
    double previous = 0;
    for (int angle = 0; angle <= 90; angle += 15) {
        const double expected = 2.5+.5*250*2.2*degree*std::sin(angle*degree);
        const double value = Doppler::mdv(own, look(angle*degree));
        require(near(value, expected, 1e-9) && value >= previous, "MDV does not rise with the angle off track");
        require(near(value, Doppler::mdv(own, look(-angle*degree))), "MDV is not symmetric left/right");
        previous = value;
    }
    require(near(Doppler::mdv(own, look(90*degree)), 7.29965, 1e-4), "abeam MDV at 250 m/s changed");
    require(near(Doppler::mdv(own, look(150*degree)), Doppler::mdv(own, look(30*degree))), "MDV behind the wing line differs");
    require(Doppler::mdv({450,0,0}, look(90*degree)) == 8, "MDV cap not applied at high speed");
    require(Doppler::mdv({}, look(90*degree)) == 2.5 && Doppler::mdv({0,-50,0}, look(40*degree)) == 2.5,
            "MDV without ground speed is not the floor");
    require(Doppler::mdv({250,-80,0}, look(30*degree, 20000, 100)) == Doppler::mdv(own, look(30*degree, 5000, 9000)),
            "MDV depends on something other than horizontal geometry");
    std::cout << "PASS MDV 2.5 m/s on track to 7.3 m/s abeam at 250 m/s, capped at 8\n";
}
// Same ground speed, different direction of travel.
void radial_against_tangential() {
    const Vec own{250, 0, 0}, sight = look(20*degree);
    const double threshold = Doppler::mdv(own, sight), range = length(sight);
    const double depression = std::atan2(6000., 20000.);
    const Vec toward{-12*std::cos(20*degree), 0, -12*std::sin(20*degree)};
    const Vec across{-12*std::sin(20*degree), 0, 12*std::cos(20*degree)};
    const double closing = Doppler::radial_speed(toward, sight), crossing = Doppler::radial_speed(across, sight);
    require(near(closing, 12*std::cos(depression), 1e-9) && near(crossing, 0, 1e-9), "radial speed projection wrong");
    require(near(Doppler::radial_speed({-toward.n,0,-toward.e}, sight), -closing), "opening speed is not negative");
    require(Doppler::probability(closing, threshold, range, depression) == 1, "radial mover not detected");
    require(Doppler::probability(crossing, threshold, range, depression) == 0, "tangential mover detected");
    require(Doppler::probability(-closing, threshold, range, depression) == 1, "opening mover not detected");
    std::cout << "PASS 12 m/s along the line of sight is detected, 12 m/s across it is not\n";
}
// Smooth roll-off: nil one m/s under MDV, even odds at MDV, certain one over.
void slow_movers() {
    const double depression = 10*degree, range = 20000, threshold = 4;
    require(Doppler::probability(0, threshold, range, depression) == 0, "parked vehicle detected");
    require(Doppler::probability(2.9, threshold, range, depression) == 0, "mover well below MDV detected");
    require(Doppler::probability(3, threshold, range, depression) == 0, "roll-off does not start at MDV-1");
    require(near(Doppler::probability(4, threshold, range, depression), .5), "Pd at MDV is not one half");
    require(Doppler::probability(5, threshold, range, depression) == 1, "Pd one m/s above MDV is not certain");
    double previous = 0;
    for (double speed = 3; speed <= 5; speed += .125) {
        const double chance = Doppler::probability(speed, threshold, range, depression);
        require(chance >= previous && chance >= 0 && chance <= 1, "roll-off is not monotonic");
        previous = chance;
    }
    require(Doppler::plausible_speed({60,0,0}) && !Doppler::plausible_speed({60,0,5}), "60 m/s ceiling changed");
    require(Doppler::probability(std::nan(""), threshold, range, depression) == 0
        && Doppler::probability(10, threshold, std::nan(""), depression) == 0, "nonfinite input detected");
    std::cout << "PASS slow-mover roll-off around MDV and 60 m/s ceiling\n";
}
// R^4 margin for the assumed vehicle: full to ~27 NM, half at 34 NM, nil past ~43 NM.
void range_and_grazing() {
    const double depression = 8*degree;
    require(Doppler::probability(15, 3, 10*mile, depression) == 1, "close mover not certain");
    require(Doppler::probability(15, 3, 26.9*mile, depression) == 1, "full-detection range shrank");
    require(near(Doppler::probability(15, 3, 34*mile, depression), .5), "Pd at the reference range is not one half");
    require(Doppler::probability(15, 3, 40*mile, depression) > 0 && Doppler::probability(15, 3, 40*mile, depression) < .2,
            "40 NM is not the edge of useful range");
    require(Doppler::probability(15, 3, 43*mile, depression) == 0, "mover beyond maximum range detected");
    require(near(Doppler::snr_margin_db(17*mile), 40*std::log10(2.), 1e-9), "margin is not a fourth-power law");
    double previous = 1;
    for (double range = 20; range <= 46; range += 1) {
        const double chance = Doppler::probability(15, 3, range*mile, depression);
        require(chance <= previous, "detection probability rises with range");
        previous = chance;
    }
    require(Doppler::probability(15, 3, 10*mile, 1*degree) == 0 && Doppler::probability(15, 3, 10*mile, .5*degree) == 0,
            "return accepted at or above the one-degree grazing limit");
    require(near(Doppler::probability(15, 3, 10*mile, 1.5*degree), .5) && Doppler::probability(15, 3, 10*mile, 2*degree) == 1,
            "grazing roll-off changed");
    std::cout << "PASS range roll-off (1 / .5 / 0 at 27 / 34 / 43 NM) and grazing limit\n";
}
// One answer per (vehicle, dwell): repeatable, and the hit rate follows Pd.
void determinism() {
    require(Doppler::dwell_key(12.3456) == 12346 && Doppler::dwell_key(-1) == 0 && Doppler::dwell_key(std::nan("")) == 0,
            "dwell key changed");
    unsigned hits = 0, differs = 0;
    const double chance = Doppler::probability(15, 3, 34*mile, 8*degree);
    for (unsigned dwell = 1; dwell <= 4000; ++dwell) {
        const double value = Doppler::draw(4242, dwell);
        require(value >= 0 && value < 1 && value == Doppler::draw(4242, dwell), "draw is not a stable unit value");
        const bool hit = Doppler::detected(chance, 4242, dwell);
        require(hit == Doppler::detected(chance, 4242, dwell), "same vehicle and dwell gave two answers");
        if (hit) ++hits;
        if (hit != Doppler::detected(chance, 4243, dwell)) ++differs;
        require(Doppler::detected(1, 4242, dwell) && !Doppler::detected(0, 4242, dwell), "certain cases use the draw");
    }
    require(hits > 1850 && hits < 2150, "hit rate does not follow the detection probability");
    require(differs > 1500, "different vehicles share one draw");
    std::cout << "PASS deterministic per (vehicle, dwell): " << hits << "/4000 hits at Pd .5\n";
}
}
int main() {
    mdv_against_angle();
    radial_against_tangential();
    slow_movers();
    range_and_grazing();
    determinism();
    std::cout << "Ground-mover detection model cases pass (game estimates; in-sim behaviour is separate).\n";
}
