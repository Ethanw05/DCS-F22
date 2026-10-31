// GPL-3.0-or-later. Checked native consumer of the explicit Lua INS packet.
#include "../../EFM/source/SarNavigationInput.h"
#include <cstdio>
#include <limits>

namespace {
using namespace SarNavigationInput;
unsigned checks{}, failures{};
void check(bool value, const char* why) {
    ++checks;
    if (!value) { ++failures; std::printf("FAIL %s\n", why); }
}
struct Input {
    Values values{};
    std::size_t failure = field_count, change_at = field_count;
    unsigned sequence_reads{};
    bool fail_final{}, change_schema{};
    Input() {
        values[schema] = 1; values[sequence] = 2; values[valid] = 1;
        values[clock_kind] = 2; values[channel] = 1;
        values[physical_generation] = 3; values[source_epoch] = 2;
        values[position_time] = 100; values[velocity_time] = 100;
        values[estimate_clock] = 2; values[physical_clock] = 2;
        values[capture_begin] = 100; values[capture_end] = 100.001;
        values[north] = 10; values[east] = -20; values[up] = 300;
        values[velocity_north] = 100; values[velocity_east] = 0; values[velocity_up] = 3;
        values[position_uncertainty] = 15; values[heading_uncertainty] = .001;
        values[time_uncertainty] = .00100000000001; values[velocity_valid] = 1; values[aiding] = 1;
    }
    bool operator()(std::size_t field, double& value) noexcept {
        if (field == sequence) {
            ++sequence_reads;
            if (fail_final && sequence_reads == 2) return false;
        }
        if (field == failure) return false;
        value = values[field];
        if (field == change_at) {
            values[sequence] += 2;
            if (change_schema) values[schema] = 7;
        }
        return true;
    }
    void advance(double dt = .05) {
        values[sequence] += 2;
        for (const auto field : {position_time, velocity_time, estimate_clock, physical_clock, capture_begin, capture_end})
            values[field] += dt;
        sequence_reads = 0;
    }
};
void normal_and_zero() {
    Input input{}; Decoder decoder{}; Sample sample{};
    check(decoder.read(input, 100.01, 3, sample) == Reason::none && sample.valid, "complete original observation admitted");
    check(sample.time == 100 && sample.velocity_time == 100 && sample.estimate_clock == 2,
        "original world and spawn timestamps remain independent");
    check(sample.position == Vector{10, 300, -20} && sample.velocity == Vector{100, 3, 0},
        "world north/up/east units and valid zero preserved");
    const auto original = sample;
    input.sequence_reads = 0;
    check(decoder.read(input, 100.04, 3, sample) == Reason::none && sample == original,
        "repeat reader cannot renew original packet time");
    input.sequence_reads = 0;
    check(decoder.read(input, 100.151, 3, sample) == Reason::clock && !sample.valid,
        "original observation expires despite active consumer");
}
void torn_and_missing() {
    for (std::size_t index = 0; index < field_count; ++index) {
        Input input{}; input.failure = index; Sample sample{};
        check(decode(input, 100.01, 3, sample) == Reason::conversion && !sample.valid,
            "every native conversion status is required");
        input = {}; input.change_at = index;
        check(decode(input, 100.01, 3, sample) == Reason::torn && !sample.valid,
            "every protected field mutation rejects mixed packet");
    }
    Input input{}; Sample sample{};
    input.fail_final = true;
    check(decode(input, 100.01, 3, sample) == Reason::conversion && !sample.valid, "commit reread status required");
    for (const double marker_value : {0.0, 1.0, 3.0, 2.5, 16777215.0, 16777216.0}) {
        input = {}; input.values[sequence] = marker_value;
        check(decode(input, 100.01, 3, sample) == Reason::sequence && !sample.valid,
            "zero, odd, fractional and exhausted commit markers fail closed");
    }
    input = {}; input.change_at = north; input.change_schema = true;
    check(decode(input, 100.01, 3, sample) == Reason::torn, "schema transition under marker is rejected");
}
void invalid_fields() {
    Sample sample{};
    for (std::size_t index = 0; index < field_count; ++index) {
        Input input{}; input.values[index] = std::numeric_limits<double>::quiet_NaN();
        check(decode(input, 100.01, 3, sample) != Reason::none && !sample.valid, "nonfinite field rejected");
    }
    struct Case { Field field; double value; Reason reason; };
    constexpr std::array cases{
        Case{schema, 2, Reason::schema}, Case{valid, 0, Reason::unavailable},
        Case{velocity_valid, 0, Reason::unavailable}, Case{physical_generation, 4, Reason::generation},
        Case{source_epoch, 0, Reason::generation}, Case{channel, 3, Reason::generation},
        Case{clock_kind, 1, Reason::clock}, Case{aiding, .5, Reason::bounds},
        Case{north, 10000001, Reason::bounds}, Case{up, 1000001, Reason::bounds},
        Case{velocity_east, 2001, Reason::bounds}, Case{velocity_up, -2001, Reason::bounds},
        Case{position_uncertainty, -1, Reason::bounds}, Case{heading_uncertainty, 4, Reason::bounds},
        Case{time_uncertainty, -.001, Reason::bounds}, Case{time_uncertainty, .051, Reason::bounds},
        Case{capture_end, 100.02, Reason::clock}, Case{capture_begin, 100.002, Reason::clock},
        Case{estimate_clock, 2.06, Reason::clock}, Case{physical_clock, -1, Reason::clock},
        Case{position_time, 99.99, Reason::clock}, Case{velocity_time, 99.99, Reason::clock},
    };
    for (const auto& c : cases) {
        Input input{}; input.values[c.field] = c.value;
        check(decode(input, 100.03, 3, sample) == c.reason && !sample.valid, "schema, identity, units and clock bounds enforced");
    }
    Input input{};
    check(decode(input, 99, 3, sample) == Reason::clock && !sample.valid, "future observation rejected");
    check(decode(input, 100.01, 0, sample) == Reason::generation && !sample.valid, "missing physical authority rejected");
    check(decode(input, std::numeric_limits<double>::infinity(), 3, sample) == Reason::clock,
        "missing model clock cannot become valid zero");
}
void source_retirement() {
    Input input{}; Decoder decoder{}; Sample sample{};
    check(decoder.read(input, 100.01, 3, sample) == Reason::none, "lifecycle starts valid");
    input.values[north] += 1;
    check(decoder.read(input, 100.02, 3, sample) == Reason::retired, "same sequence cannot carry changed payload");
    input.values[sequence] += 2;
    check(decoder.read(input, 100.03, 3, sample) == Reason::retired, "new copy marker cannot give changed position old timestamp");
    input.advance();
    check(decoder.read(input, 100.06, 3, sample) == Reason::none, "actual new observation recovers");
    input.advance(); input.values[channel] = 2;
    check(decoder.read(input, 100.11, 3, sample) == Reason::retired, "channel switch requires new source epoch");
    ++input.values[source_epoch];
    check(decoder.read(input, 100.11, 3, sample) == Reason::none, "channel source epoch retires previous trajectory");
    input.advance(); input.values[physical_generation] = 4;
    check(decoder.read(input, 100.16, 4, sample) == Reason::retired, "physical switch requires new nav epoch");
    ++input.values[source_epoch];
    check(decoder.read(input, 100.16, 4, sample) == Reason::none, "new physical and nav epochs accepted together");
    input.advance(); input.values[physical_generation] = 3; ++input.values[source_epoch];
    check(decoder.read(input, 100.21, 3, sample) == Reason::retired, "retired physical generation cannot resurrect");
}
void clock_rollback() {
    Input input{}; Decoder decoder{}; Sample sample{};
    check(decoder.read(input, 100.01, 3, sample) == Reason::none, "rollback case starts valid");
    input.advance(-1);
    check(decoder.read(input, 99.01, 3, sample) == Reason::retired && !sample.valid,
        "world rollback retires old navigation epoch");
    ++input.values[source_epoch];
    check(decoder.read(input, 99.01, 3, sample) == Reason::none, "fresh epoch allows new clock domain after rollback");
    input.values[sequence] -= 2;
    check(decoder.read(input, 99.02, 3, sample) == Reason::retired, "publication sequence never rewinds within producer lifetime");
    decoder.reset();
    check(decoder.read(input, 99.02, 3, sample) == Reason::none, "explicit consumer teardown permits new owner lifetime");
}
}
int main() {
    normal_and_zero(); torn_and_missing(); invalid_fields(); source_retirement(); clock_rollback();
    std::printf("SAR navigation: %u checks, %u failures\n", checks, failures);
    return failures ? 1 : 0;
}
