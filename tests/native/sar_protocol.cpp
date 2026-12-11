// Stored ground-map picture: request / cancel state machine driven by a fake
// clock, the four stored map slots, the pixel query (position, ground height,
// shadow flag) and the background worker (post, order, capacity, discard,
// stop, restart). No DLL, renderer or game.
#include "SarProtocol.h"
#include "SarWorker.h"
#include <chrono>
#include <iostream>
#include <thread>

namespace {
using namespace SarProtocol;
unsigned checks{}, failures{};
void require(bool condition, const char* description) {
    ++checks;
    if (!condition) { ++failures; std::cout << "FAIL " << description << '\n'; }
}
bool close_to(double a, double b, double tolerance = 1e-6) { return std::abs(a - b) <= tolerance; }
Inputs inputs(double seq, double cancel = 0, double slot = 1) { return {seq, 1000, 2000, 1200, 1.0, slot, cancel}; }

void machine_states() {
    Machine m;
    double now = 100;
    require(!m.bound() && m.step(inputs(5), now) == Command::nothing && m.bound() && m.state() == idle, "the first update adopts the sequences without starting");
    require(m.step(inputs(5), now += 0.02) == Command::nothing && m.state() == idle, "an unchanged request sequence does nothing");
    require(m.step(inputs(6), now += 0.02) == Command::start && m.state() == gathering && m.busy() && m.progress() == 0 && m.done_seq() == 0,
        "a new sequence starts gathering");
    require(m.request().seq == 6 && m.request().slot == 1 && m.request().size_m == 1200 && m.request().n == 1000, "the request is latched");
    m.gather_progress(0.5f);
    require(close_to(m.progress(), gather_share * 0.5), "gathering fills its share of the progress");
    m.build_progress(0.5f);
    require(close_to(m.progress(), gather_share * 0.5), "build progress is ignored while gathering");
    m.gather_done(now += 5);
    require(m.state() == building && close_to(m.progress(), gather_share), "gathering hands over to building");
    m.build_progress(0.5f);
    require(close_to(m.progress(), gather_share + (1 - gather_share) * 0.5) && m.done_seq() == 0, "building fills the rest of the progress");
    m.build_progress(7.f);
    require(close_to(m.progress(), 1), "progress is clamped");
    m.succeed();
    require(m.state() == ready && m.progress() == 1 && m.done_seq() == 6 && m.fail_reason() == none && !m.busy(), "success reports state 3 and DONE_SEQ");
    require(m.step(inputs(6), now += 1) == Command::nothing && m.state() == ready, "a repeated sequence is ignored");
    require(m.step(inputs(4), now += 1) == Command::nothing && m.state() == ready, "a lower sequence is adopted without starting");
    require(m.step(inputs(5), now += 1) == Command::start && m.request().seq == 5, "counting up from the adopted value requests again");
    m.fail(hooks_unavailable);
    require(m.state() == failed && m.fail_reason() == hooks_unavailable && m.done_seq() == 5, "a failed start reports state 4, the reason and DONE_SEQ");
    // Invalid requests end at once.
    require(m.step(inputs(7, 0, 4), now += 1) == Command::nothing && m.state() == failed && m.fail_reason() == internal && m.done_seq() == 7,
        "a request for a slot outside 0..3 fails immediately");
    auto bad = inputs(8); bad.size_m = 5;
    require(m.step(bad, now += 1) == Command::nothing && m.state() == failed && m.done_seq() == 8, "an out-of-range patch size fails immediately");
    bad = inputs(9); bad.n = std::nan("");
    require(m.step(bad, now += 1) == Command::nothing && m.state() == failed && m.done_seq() == 9, "a non-finite centre fails immediately");
    bad = inputs(10, 0, 1.5);
    require(m.step(bad, now += 1) == Command::nothing && m.state() == failed && m.done_seq() == 10, "a fractional slot fails immediately");
    auto unreadable = inputs(std::nan(""));
    require(m.step(unreadable, now += 1) == Command::nothing && m.done_seq() == 10, "an unreadable sequence is not a request");
    require(m.step(inputs(11), std::nan("")) == Command::nothing && m.state() == failed, "nothing starts without a clock");
}

void machine_cancel() {
    Machine m;
    double now = 50;
    (void)m.step(inputs(1, 3), now);
    require(m.step(inputs(1, 4), now += 1) == Command::nothing && m.state() == idle, "cancel while idle does nothing");
    require(m.step(inputs(2, 4), now += 1) == Command::start, "request after an idle cancel starts");
    require(m.step(inputs(2, 5), now += 1) == Command::stop && m.stopping() && m.state() == gathering, "cancel asks the owner to stop the job");
    m.gather_progress(0.9f); m.gather_done(now); m.succeed(); m.fail(internal);
    require(m.state() == gathering && m.done_seq() == 0, "events of the job being stopped are ignored");
    require(m.step(inputs(2, 5), now += 0.02) == Command::nothing && m.stopping(), "the stop request is issued once");
    require(m.stopped(now += 0.03) == Command::nothing && m.state() == failed && m.fail_reason() == cancelled && m.done_seq() == 2 && !m.stopping(),
        "after the job ended the state is failed / cancelled");
    require(m.stopped(now) == Command::nothing, "stopped() without a stop does nothing");
    // A newer request replaces the running one.
    require(m.step(inputs(3, 5), now += 1) == Command::start, "next request starts");
    m.gather_done(now += 2);
    require(m.step(inputs(4, 5, 2), now += 1) == Command::stop && m.state() == building, "a newer request stops the running build");
    require(m.step(inputs(5, 5, 3), now += 0.02) == Command::nothing && m.stopping(), "a still newer request waits for the same stop");
    require(m.stopped(now += 0.02) == Command::start && m.state() == gathering && m.request().seq == 5 && m.request().slot == 3 && m.done_seq() == 3,
        "the newest request starts once the old job has ended");
    // Cancel while a replacement is pending drops the replacement too.
    require(m.step(inputs(6, 5), now += 1) == Command::stop, "another replacement request");
    require(m.step(inputs(6, 6), now += 0.02) == Command::nothing, "cancel during the stop");
    require(m.stopped(now += 0.02) == Command::nothing && m.state() == failed && m.fail_reason() == cancelled, "cancel wins over the pending request");
    // An invalid replacement fails after the stop.
    require(m.step(inputs(7, 6), now += 1) == Command::start, "request");
    require(m.step(inputs(8, 6, 9), now += 1) == Command::stop, "invalid replacement still stops the running job");
    require(m.stopped(now += 0.02) == Command::nothing && m.state() == failed && m.fail_reason() == internal && m.done_seq() == 8, "the invalid replacement is reported as failed");
}

void machine_clock() {
    Machine m;
    double now = 10;
    (void)m.step(inputs(1), now);
    require(m.step(inputs(2), now += 1) == Command::start, "request");
    require(m.step(inputs(2), now + gather_timeout_s - 1) == Command::nothing, "gathering may take up to its limit");
    require(m.step(inputs(2), now + gather_timeout_s + 1) == Command::stop, "gathering past its limit is stopped");
    require(m.stopped(now + gather_timeout_s + 1.1) == Command::nothing && m.state() == failed && m.fail_reason() == scene_missing, "a gather timeout reports scene data missing");
    now += 500;
    require(m.step(inputs(3), now) == Command::start, "request");
    m.gather_done(now += 10);
    require(m.step(inputs(3), now + build_timeout_s - 1) == Command::nothing && m.step(inputs(3), now + build_timeout_s + 1) == Command::stop, "building past its limit is stopped");
    require(m.stopped(now + build_timeout_s + 2) == Command::nothing && m.fail_reason() == internal, "a build timeout reports an internal failure");
    // The model clock restarts under a running job (mission restart without reset).
    now += 500;
    require(m.step(inputs(4), now) == Command::start, "request");
    require(m.step(inputs(4), 1.0) == Command::stop, "a clock that jumped back stops the job");
    require(m.stopped(1.1) == Command::nothing && m.state() == failed && m.fail_reason() == internal, "and reports an internal failure");
    // A new parameter context does not replay its sequences.
    Machine fresh;
    (void)fresh.step(inputs(1), 5);
    fresh.rebind(inputs(40, 40));
    require(fresh.step(inputs(40, 40), 6) == Command::nothing && fresh.state() == idle, "rebinding adopts the new context's sequences");
    require(fresh.step(inputs(41, 40), 7) == Command::start, "and the next increment requests");
    fresh.reset();
    require(!fresh.bound() && fresh.state() == idle && fresh.done_seq() == 0 && fresh.progress() == 0, "reset returns to the unbound idle state");
}

std::shared_ptr<SarImageBuilder::SarImage> image_with(int shadow_row, int shadow_col) {
    auto image = std::make_shared<SarImageBuilder::SarImage>();
    const std::size_t n = static_cast<std::size_t>(image->size) * image->size;
    image->pixels.assign(n, 0); image->shadow.assign(n, 0); image->height.assign(n, 0.f);
    for (int r = 0; r < image->size; ++r) for (int c = 0; c < image->size; ++c)
        image->height[static_cast<std::size_t>(r) * image->size + c] = static_cast<float>(r * 2 + c * 0.5);
    image->shadow[static_cast<std::size_t>(shadow_row) * image->size + shadow_col] = 1;
    return image;
}
void maps() {
    MapStore store;
    require(!store.get(0).meta.valid && !store.get(3).meta.valid && !store.get(4).meta.valid && !store.get(-1).meta.valid, "slots start empty");
    // Looking east: +u (right) is south, +v (down, toward the radar) is west.
    const MapMeta east{true, 1000, 2000, 400, 0.5, SarScene::pi / 2, 1000, -20000, 5000, 77, 12};
    store.put(2, east, image_with(100, 900));
    require(store.get(2).meta.valid && store.get(2).meta.seq == 12 && !store.get(1).meta.valid, "a map is stored in its own slot");
    const auto centre = store.query(2, 0.5, 0.5);
    require(centre.valid && close_to(centre.n, 1000) && close_to(centre.e, 2000) && !centre.shadow, "the centre pixel is the patch centre");
    const auto top = store.query(2, 0.5, 0);
    require(top.valid && close_to(top.n, 1000) && close_to(top.e, 2200), "v = 0 is the far edge");
    const auto bottom = store.query(2, 0.5, 1);
    require(bottom.valid && close_to(bottom.e, 1800), "v = 1 is the edge nearest the radar");
    const auto right = store.query(2, 1, 0.5), left = store.query(2, 0, 0.5);
    require(right.valid && close_to(right.n, 800) && close_to(right.e, 2000) && close_to(left.n, 1200), "+u is right of the look direction");
    const auto shadow = store.query(2, (900 + 0.5) / 1024, (100 + 0.5) / 1024);
    require(shadow.valid && shadow.shadow && close_to(shadow.alt, 100 * 2 + 900 * 0.5), "the shadow flag and the ground height come from the stored map");
    require(!store.query(2, (901 + 0.5) / 1024, (100 + 0.5) / 1024).shadow, "the neighbouring pixel is not in shadow");
    require(close_to(store.query(2, 1, 1).alt, 1023 * 2 + 1023 * 0.5), "u = v = 1 reads the last pixel");
    // Looking north: +u is east.
    store.put(0, {true, 0, 0, 1000, 1, 0, -30000, 0, 6000, 5, 3}, image_with(0, 0));
    const auto north = store.query(0, 0.75, 0.25);
    require(north.valid && close_to(north.n, 250) && close_to(north.e, 250) && store.query(0, 0, 0).shadow, "north look: up is north, right is east");
    // Refusals.
    require(!store.query(1, 0.5, 0.5).valid && !store.query(4, 0.5, 0.5).valid && !store.query(-1, 0.5, 0.5).valid && !store.query(2.5, 0.5, 0.5).valid
        && !store.query(std::nan(""), 0.5, 0.5).valid, "empty, out-of-range, fractional and unreadable slots give no answer");
    require(!store.query(2, -0.01, 0.5).valid && !store.query(2, 0.5, 1.01).valid && !store.query(2, std::nan(""), 0.5).valid, "coordinates outside 0..1 give no answer");
    auto broken = image_with(0, 0); broken->height.pop_back();
    store.put(3, east, broken);
    require(!store.query(3, 0.5, 0.5).valid, "a map without complete height data gives no answer");
    store.put(3, east, nullptr);
    require(!store.query(3, 0.5, 0.5).valid, "a map without an image gives no answer");
    store.put(7, east, image_with(0, 0));
    // Overwrite, invalidate, clear.
    store.put(2, {true, 5, 6, 400, 1, 0, 0, 0, 0, 80, 13}, image_with(1, 1));
    require(store.get(2).meta.seq == 13 && close_to(store.query(2, 0.5, 0.5).n, 5), "a slot is overwritten by the next map");
    store.invalidate(2);
    require(!store.get(2).meta.valid && !store.query(2, 0.5, 0.5).valid && store.get(0).meta.valid, "invalidate empties one slot");
    store.clear();
    require(!store.get(0).meta.valid && !store.query(0, 0.5, 0.5).valid, "clear empties every slot");
}

bool wait_for(const std::function<bool()>& done) {
    const auto limit = std::chrono::steady_clock::now() + std::chrono::seconds(10);
    while (!done()) {
        if (std::chrono::steady_clock::now() > limit) return false;
        std::this_thread::sleep_for(std::chrono::milliseconds(1));
    }
    return true;
}
void worker() {
    SarWorker::Worker w;
    require(w.idle(), "a new worker is idle");
    w.stop(); w.discard();
    require(w.idle(), "stop and discard before the first job are harmless");
    // Jobs run in order on another, below-normal thread.
    std::atomic<int> order{}; std::atomic<bool> sequence_ok{true}; std::atomic<int> priority{-100}; std::atomic<DWORD> thread{};
    for (int k = 0; k < 5; ++k)
        require(w.post([&, k] {
            if (order.load() != k) sequence_ok = false;
            priority = GetThreadPriority(GetCurrentThread()); thread = GetCurrentThreadId();
            ++order;
        }), "job is accepted");
    require(wait_for([&] { return w.idle(); }) && order == 5 && sequence_ok, "jobs run in posting order");
    require(priority == THREAD_PRIORITY_BELOW_NORMAL && thread != GetCurrentThreadId(), "jobs run on a below-normal background thread");
    // Bounded queue: the poster is told, never blocked.
    std::atomic<bool> release{}, started{}; std::atomic<int> ran{};
    require(w.post([&] { started = true; while (!release.load()) std::this_thread::yield(); ++ran; }), "blocking job is accepted");
    require(wait_for([&] { return started.load(); }) && !w.idle(), "the worker is busy while a job runs");
    int accepted = 0;
    for (std::size_t k = 0; k < SarWorker::Worker::capacity + 3; ++k) if (w.post([&] { ++ran; })) ++accepted;
    require(accepted == static_cast<int>(SarWorker::Worker::capacity), "a full queue refuses further jobs");
    // Discard drops what has not started.
    w.discard();
    require(!w.idle(), "discard does not stop the running job");
    release = true;
    require(wait_for([&] { return w.idle(); }) && ran == 1, "discarded jobs never run");
    // A throwing job does not take the thread down.
    require(w.post([] { throw 1; }) && w.post([&] { ++ran; }) && wait_for([&] { return w.idle(); }) && ran == 2, "a throwing job is contained");
    // Stop: drops queued jobs, waits for the running one (which sees its cancel flag), joins.
    std::atomic<bool> cancel{}, observed{}; started = false;
    require(w.post([&] { started = true; while (!cancel.load()) std::this_thread::yield(); observed = true; }), "cancellable job is accepted");
    require(w.post([&] { ++ran; }), "queued job behind it");
    require(wait_for([&] { return started.load(); }), "cancellable job started");
    // The flag is raised while stop() is already waiting: the queue was dropped first.
    std::thread canceller([&] { std::this_thread::sleep_for(std::chrono::milliseconds(50)); cancel = true; });
    const auto before = std::chrono::steady_clock::now();
    w.stop();
    const double stop_ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - before).count();
    canceller.join();
    require(observed && w.idle() && ran == 2, "stop joins after the running job and drops the queue");
    require(stop_ms >= 40 && stop_ms < 2000, "stop waits for the running job and returns once it has seen its cancel flag");
    // The thread is created again on demand.
    DWORD second{};
    require(w.post([&] { second = GetCurrentThreadId(); ++ran; }) && wait_for([&] { return w.idle(); }) && ran == 3 && second != 0, "a stopped worker restarts lazily");
    w.stop(); w.stop();
    require(w.idle(), "stop is repeatable");
}
}

int main() {
    machine_states();
    machine_cancel();
    machine_clock();
    maps();
    worker();
    std::cout << checks << " checks, " << failures << " failures\n";
    return failures ? 1 : 0;
}
