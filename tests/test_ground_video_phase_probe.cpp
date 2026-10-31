// Actual observer storage under concurrent producers. No DCS/GPU qualification.
#include "../EFM/source/GroundVideoPhaseProbe.cpp"
#include <cassert>
#include <thread>
#include <vector>

namespace {
bool yes() { return true; }
bool no() { return false; }
unsigned registrations{};
void register_fake(void*, int, int) { ++registrations; }
}

int main() {
    using namespace GroundVideoPhaseProbe;
    is_active = &no;
    in_render = &yes;
    register_callback = &register_fake;
    enabled = true;
    install_on_render_thread();
    assert(status() == 4 && registrations == 0 && !enabled.load());
    is_active = &yes;
    in_render = &no;
    enabled = true;
    install_on_render_thread();
    assert(status() == 4 && registrations == 0 && !enabled.load());
    in_render = &yes;
    enabled = true;
    epoch = 41;
    install_on_render_thread();
    assert(status() == 3 && registrations == 3 && count() == 1);
    std::vector<std::thread> threads;
    for (unsigned i = 0; i < 8; ++i) {
        threads.emplace_back([i] {
            for (unsigned n = 0; n < 600; ++n) GroundVideoPhaseProbe::observe(200 + i);
        });
    }
    for (auto& thread : threads) thread.join();
    assert(count() == 4096 && dropped() == 705);
    for (const auto& slot : records) {
        assert(slot.ready.load() && slot.value.epoch == 41 && slot.value.thread != 0);
        assert(slot.value.tick > 0 && slot.value.active && slot.value.render_thread);
        assert(slot.value.event == 100 || (slot.value.event >= 200 && slot.value.event < 208));
    }
    std::array<char,256> text{};
    page(0, text.data(), text.size());
    assert(std::strlen(text.data()) < 256 && std::strchr(text.data(), ';'));
    assert(std::count(text.begin(), text.end(), ';') == 2);
    std::array<char,8> tiny_page{};
    page(0, tiny_page.data(), tiny_page.size());
    assert(tiny_page[0] == '\0'); // Truncation never publishes a partial record.
    page(4096, text.data(), text.size());
    assert(text[0] == '\0');
    stop();
    const auto before = issued.load();
    note_parameters();
    assert(issued.load() == before);
    renderer_shutdown(nullptr);
    attempted = true;
    update(true, 42);
    assert(status() == 4 && !active()); // Never reuse an unloaded renderer's registry.
    std::puts("phase observer: inactive dispatch, concurrent publication, capacity, complete pages and stop passed");
}
