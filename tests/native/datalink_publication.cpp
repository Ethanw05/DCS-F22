// Actual transport publisher, with stable handles and explicit cockpit epochs.
#include "../../EFM/source/NativeDatalink.cpp"
#include <chrono>
#include <iostream>
#include <stdexcept>

namespace {
struct Cell { double number{}; std::string text; };
std::map<std::string, Cell> cells;
std::size_t lookups{}, writes{};
bool unavailable{};
void* handle(const char* name) {
    ++lookups;
    return unavailable ? nullptr : &cells[name];
}
bool read(const void* ptr, double& value, bool) {
    value = static_cast<const Cell*>(ptr)->number;
    return true;
}
void number(void* ptr, double value) {
    ++writes;
    static_cast<Cell*>(ptr)->number = value;
}
void text(void* ptr, const char* value) {
    ++writes;
    static_cast<Cell*>(ptr)->text = value;
}
void bind(EDPARAM& port) {
    port.ed_param_api = {handle, text, number, read, nullptr, nullptr};
}
void require(bool pass, const char* message) {
    if (!pass) throw std::runtime_error(message);
}
void seed(unsigned count) {
    using namespace NativeDatalink;
    reports.clear();
    for (unsigned i = 1; i <= count; ++i) {
        Report row;
        row.source = 100 + i; row.reporter = 200 + i; row.link = 2;
        row.time = 10 + i; row.received = 20 + i;
        row.position = {1000. + i, 2000. + i, -3000. - i};
        row.velocity = {100. + i, -20. - i, 30. + i};
        row.affiliation = -1; row.flight = true; row.ppli = (i % 2 == 0);
        row.display_affiliation = 1; row.display_flight = false;
        row.observation_known = (i % 2 == 1);
        std::snprintf(row.type_name.data(), row.type_name.size(), "Aircraft %u", i);
        reports.emplace(report_key(row), row);
    }
}
void check_rows(EDPARAM& port) {
    using namespace NativeDatalink;
    for (const unsigned count : {0U, 1U, 16U, 64U}) {
        seed(count); writes = 0;
        require(publish_reports(port) == count, "report count");
        require(writes == count * 20, "complete numeric and text payload");
        for (unsigned i = 1; i <= count; ++i) {
            char prefix[32]; std::snprintf(prefix, sizeof prefix, "F22_DL_RX_%02u_", i);
            const std::string name = prefix;
            const std::pair<const char*, double> expected[] = {
                {"SOURCE", 100. + i}, {"REPORTER", 200. + i}, {"LINK", 2},
                {"TIME", 10. + i}, {"N", 1000. + i}, {"U", 2000. + i}, {"E", -3000. - i},
                {"VN", 100. + i}, {"VU", -20. - i}, {"VE", 30. + i},
                {"AFFILIATION", -1}, {"FLIGHT", 1}, {"PPLI", i % 2 == 0 ? 1. : 0.},
                {"DISPLAY_SCHEMA", 1}, {"DISPLAY_AFFILIATION", 1}, {"DISPLAY_FLIGHT", 0},
                {"RECEIVE_TIME", 20. + i}, {"OBSERVATION_KNOWN", i % 2 == 1 ? 1. : 0.},
                {"OBSERVATION_TIME", i % 2 == 1 ? 10. + i : 0.}};
            for (const auto& [field, value] : expected)
                require(cells.at(name + field).number == value, field);
            require(cells.at(name + "TYPE_NAME").text == "Aircraft " + std::to_string(i), "text");
        }
    }
}
void lifecycle(EDPARAM& port) {
    using namespace NativeDatalink;
    seed(64); (void)publish_reports(port);
    lookups = 0; (void)publish_reports(port);
    require(lookups == 0, "warm handles reused");
    port.invalidate(); writes = 0;
    (void)publish_reports(port);
    require(writes == 0, "invalid port must not write");
    cells.clear(); bind(port); lookups = 0;
    (void)publish_reports(port);
    require(lookups == 1280 && cells.size() == 1280, "epoch must rebind all fields");
    EDPARAM replacement; bind(replacement); lookups = 0;
    (void)publish_reports(replacement);
    require(lookups == 1280, "owner must rebind all fields");
    replacement.invalidate(); bind(replacement); unavailable = true; writes = 0;
    (void)publish_reports(replacement);
    require(writes == 0, "missing handles must not write");
    unavailable = false; lookups = 0;
    (void)publish_reports(replacement);
    require(lookups == 1280, "missing handles retried");
    check_rows(port);
}
void live_values(EDPARAM& port) {
    using namespace NativeDatalink;
    seed(1); (void)publish_reports(port);
    auto& row = reports.begin()->second;
    row.position.n = 4321; row.time = 15; row.received = 19;
    row.flight = false; row.observation_known = false;
    std::snprintf(row.type_name.data(), row.type_name.size(), "Changed");
    lookups = 0;
    (void)publish_reports(port);
    require(lookups == 0, "changed values reuse handles");
    require(cells.at("F22_DL_RX_01_N").number == 4321, "live position");
    require(cells.at("F22_DL_RX_01_TIME").number == 15, "live source time");
    require(cells.at("F22_DL_RX_01_RECEIVE_TIME").number == 19, "live receive time");
    require(cells.at("F22_DL_RX_01_FLIGHT").number == 0, "live identity");
    require(cells.at("F22_DL_RX_01_OBSERVATION_TIME").number == 0, "observation withdrawal");
    require(cells.at("F22_DL_RX_01_TYPE_NAME").text == "Changed", "live type text");
    port.ed_param_api.pfn_ed_cockpit_parameter_value_to_number = nullptr;
    writes = 0; (void)publish_reports(port);
    require(writes == 0, "partial port preserves publication admission");
    bind(port);
    port.ed_param_api.pfn_ed_cockpit_update_parameter_with_number = nullptr;
    writes = 0; (void)publish_reports(port);
    require(writes == 1, "missing numeric writer cannot write numbers");
    bind(port);
}
void benchmark(EDPARAM& port) {
    for (const unsigned count : {0U, 16U, 64U}) {
        seed(count); (void)NativeDatalink::publish_reports(port);
        std::array<double, 5> samples{};
        constexpr unsigned iterations = 10000;
        for (auto& sample : samples) {
            const auto start = std::chrono::steady_clock::now();
            for (unsigned i = 0; i < iterations; ++i)
                (void)NativeDatalink::publish_reports(port);
            sample = std::chrono::duration<double, std::micro>(
                std::chrono::steady_clock::now() - start).count() / iterations;
        }
        std::sort(samples.begin(), samples.end());
        std::cout << "{\"reports\":" << count << ",\"median_us\":" << samples[2] << "}\n";
    }
}
}
int main(int argc, char**) {
    try {
        EDPARAM port; bind(port);
        check_rows(port); lifecycle(port); live_values(port);
        if (argc > 1) benchmark(port);
        std::cout << "Datalink publication: field values, counts, text, epochs and recovery pass\n";
        return 0;
    } catch (const std::exception& failure) {
        std::cerr << failure.what() << '\n';
        return 1;
    }
}
