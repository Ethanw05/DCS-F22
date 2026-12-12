// GPL-3.0-or-later. Stored ground-map picture, game side: cockpit parameter
// protocol (SAR-CONTRACT), tile gathering spread over frames, the background
// build and the hand-over to the owned display textures.
//
// Threads: the simulation update (update/reset, below) owns the protocol and
// the gather sequence and never waits; the owned cockpit device clock
// (device_tick) answers terrain/unit queries in bounded slices; the engine's
// render thread copies textures (GroundVideoSar.h) and uploads finished images
// (SarGraphics.cpp); one below-normal worker thread does every pixel loop.
#include "GroundVideoSar.h"
#include "GroundVideoCaptureHost.h"
#include "SarGraphics.h"
#include "SarProtocol.h"
#include "SarSceneHost.h"
#include "SarWorker.h"
#include <Cockpit/CockpitAPI_Declare.h>
#include <algorithm>
#include <array>
#include <chrono>
#include <limits>
#include <map>
#include <memory>
#include <string>
#include <string_view>

namespace SarNative {
namespace {
using namespace SarProtocol;
namespace Video = GroundVideoSar;

// Model-clock limits of the gather steps.
constexpr double host_timeout_s = 20, step_timeout_s = 4, aircraft_age_s = 1;
// Terrain rays answered per device update (33 x 33 lattice -> 12 updates).
constexpr int rays_per_tick = 96;
// Map scenery cells searched per device update: at least one, more while the
// update has spent less than this.
constexpr double scenery_budget_ms = 4;
// Consecutive tile frames without a settled image before the rest is skipped
// (the picture is then built from terrain-query heights only).
constexpr int maximum_stalled_steps = 3;

// One collection, shared with the worker. The game thread reads atomics only.
struct Job {
    SarScene::Plan plan{};
    SarScene::Assembler assembler;              // Worker only.
    SarScene::Terrain terrain;
    std::wstring review_file;                 // Optional local graphics diagnostic, worker only after start.
    std::vector<SarScene::Runway> runways;      // Immutable once the first task is posted.
    std::vector<SarScene::Object> objects;      // Units, then map buildings.
    std::vector<SarScene::Tree> trees;
    bool trees_known{};
    SarImageBuilder::SarBuildOptions options{};
    std::atomic<bool> cancel{};
    std::atomic<float> progress{};
    std::atomic<int> result{};                  // 0 running, 1 ready, else SarProtocol::Fail.
    std::atomic<int> tiles_accepted{}, frames_accepted{}, frames_rejected{}, orientation{-1};
    std::atomic<double> build_ms{};
    std::shared_ptr<SarImageBuilder::SarImage> image; // Written before result = 1.
    std::vector<std::uint8_t> rgba;
};
std::atomic<int> known_orientation{-1}; // Established on non-flat terrain; kept for the process.
// Leaked on purpose: no static destructor may join a thread under the loader lock.
SarWorker::Worker& worker() { static auto* instance = new SarWorker::Worker; return *instance; }

// Three reusable 3 MB tile buffers; one is free when only the pool holds it.
std::array<std::shared_ptr<SarScene::TileFrame>, 3> frame_pool;
std::shared_ptr<SarScene::TileFrame> acquire_frame() {
    for (auto& entry : frame_pool) {
        if (!entry) { try { entry = std::make_shared<SarScene::TileFrame>(); } catch (...) { return {}; } }
        if (entry.use_count() == 1) return entry;
    }
    return {};
}

// ---- device clock: terrain lattice and units --------------------------------
struct Host {
    std::mutex mutex;
    GroundVideoView::Aircraft aircraft{};
    bool requested{}, done{}, objects_ok{};
    SarScene::Plan plan{};
    SarScene::Terrain terrain;
    std::vector<SarScene::Object> objects;
    SarSceneHost::Scenery scenery;  // Merged from the device clock's slices.
    int cursor{}, valid{}, cell{}, cells{};
    bool scenery_ok{};
    std::uint64_t generation{}; // Changes with every request and every abandon.
} host;
// One bounded slice per device update. The game queries run without the lock,
// so the simulation update never waits for them; a slice whose request was
// replaced meanwhile is dropped.
void device_tick(const GroundVideoView::Aircraft& aircraft) {
    SarSceneHost::api.initialize();
    SarScene::Plan plan; int cursor{}, cell{}, cells{}; std::uint64_t generation{};
    SarSceneHost::Scenery slice;
    {
        std::lock_guard<std::mutex> lock(host.mutex);
        host.aircraft = aircraft;
        if (!host.requested || host.done) return;
        plan = host.plan; cursor = host.cursor; generation = host.generation; cell = host.cell; cells = host.cells;
        slice.buildings_full = host.scenery.buildings_full; slice.trees_full = host.scenery.trees_full;
    }
    const int total = SarScene::terrain_points * SarScene::terrain_points;
    if (cursor >= total) {
        // Terrain and units are in: map buildings and trees, a few cells per
        // update, gathered without the lock and merged under it.
        const auto started = std::chrono::steady_clock::now();
        bool ok = true; int searched = 0;
        while (ok && cell + searched < cells) {
            try { ok = SarSceneHost::scenery_cell(plan, cell + searched, slice); } catch (...) { ok = false; }
            ++searched;
            if (std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - started).count() > scenery_budget_ms) break;
        }
        std::lock_guard<std::mutex> lock(host.mutex);
        if (!host.requested || host.done || host.generation != generation || host.cell != cell) return;
        try {
            auto& all = host.scenery;
            const auto room = [](std::size_t have, std::size_t cap, std::size_t more) { return std::min(more, cap - std::min(have, cap)); };
            const std::size_t buildings = room(all.buildings.size(), SarScene::maximum_buildings, slice.buildings.size());
            const std::size_t trees = room(all.trees.size(), SarScene::maximum_trees, slice.trees.size());
            all.buildings.insert(all.buildings.end(), slice.buildings.begin(), slice.buildings.begin() + static_cast<std::ptrdiff_t>(buildings));
            all.trees.insert(all.trees.end(), slice.trees.begin(), slice.trees.begin() + static_cast<std::ptrdiff_t>(trees));
            all.buildings_full = all.buildings.size() >= SarScene::maximum_buildings;
            all.trees_full = all.trees.size() >= SarScene::maximum_trees;
            all.visits += slice.visits; all.other += slice.other;
        } catch (...) { ok = false; }
        host.cell = cell + searched;
        if (!ok) host.scenery_ok = false;
        if (ok && host.cell < host.cells) return;
        host.done = true;
        return;
    }
    const int count = std::clamp(total - cursor, 0, rays_per_tick);
    std::array<float, rays_per_tick> heights{}; std::array<std::uint8_t, rays_per_tick> valid{};
    for (int k = 0; k < count; ++k) {
        const int point = cursor + k;
        const auto at = SarScene::terrain_ground(plan, point / SarScene::terrain_points, point % SarScene::terrain_points);
        valid[static_cast<std::size_t>(k)] = SarSceneHost::terrain_height(at.n, at.e, heights[static_cast<std::size_t>(k)]) ? 1 : 0;
    }
    const bool last = cursor + count >= total;
    std::vector<SarScene::Object> objects; bool objects_ok{};
    if (last) {
        try { objects.reserve(SarScene::maximum_objects); objects_ok = SarSceneHost::objects(plan, objects); }
        catch (...) { objects.clear(); objects_ok = false; }
    }
    std::lock_guard<std::mutex> lock(host.mutex);
    if (!host.requested || host.done || host.generation != generation || host.cursor != cursor
        || !host.terrain.complete()) return;
    for (int k = 0; k < count; ++k) {
        const auto point = static_cast<std::size_t>(cursor + k), slot = static_cast<std::size_t>(k);
        host.terrain.height[point] = valid[slot] ? heights[slot] : 0.f;
        host.terrain.valid[point] = valid[slot];
        if (valid[slot]) ++host.valid;
    }
    host.cursor = cursor + count;
    if (!last) return;
    host.objects = std::move(objects); host.objects_ok = objects_ok;
    if (host.cells <= 0) host.done = true;
}

// ---- simulation thread ------------------------------------------------------
enum class Gather { Idle, Host, Tiles, Build, Stopping };
struct Session {
    Gather phase = Gather::Idle;
    std::shared_ptr<Job> job;
    SarScene::Plan plan{};
    int step{}, total{}, stalled{};
    double phase_started{}, step_started{}, patch_alt{};
    bool begun{}, posted_begin{};
    std::shared_ptr<SarScene::TileFrame> frame;  // Being filled / waiting for a queue slot.
    bool frame_ready{};
};
std::mutex state_mutex; // update() and reset() may come from different callbacks.
Machine machine;
MapStore maps;
Session session;
std::array<bool, slots> slot_dirty{true, true, true, true};
double seen_query = std::numeric_limits<double>::quiet_NaN();
bool pinned{};
struct Diagnostics {
    int tiles{}, frames{}, rejected{}, orientation = -1, copy_refusal{};
    // Scene input of the last request. scenery: 0 not available, 1 not asked
    // (footprint too wide), 2 query failed, 3 cut off at a cap, 4 complete.
    int units{}, buildings{}, trees{}, scenery{}, other{};
    double build_ms{};
    SarScene::ImportStats image{};
} diagnostics;

struct Published { void* handle{}; double value = std::numeric_limits<double>::quiet_NaN(); };
std::map<std::string, Published, std::less<>> handles;
const EDPARAM* parameter_owner{};
std::uint64_t parameter_epoch{};
Published& parameter(EDPARAM& p, std::string_view name) {
    auto found = handles.find(name);
    if (found == handles.end()) found = handles.try_emplace(std::string(name)).first;
    if (!found->second.handle) found->second.handle = p.getParamHandle(found->first.c_str());
    return found->second;
}
double get(EDPARAM& p, std::string_view name) {
    double value = std::numeric_limits<double>::quiet_NaN();
    if (!p.getParamNumber(parameter(p, name).handle, value)) return std::numeric_limits<double>::quiet_NaN();
    return value;
}
// Publishes on change only (once per parameter context).
void put(EDPARAM& p, std::string_view name, double value) {
    auto& entry = parameter(p, name);
    if (entry.value == value) return;
    if (p.setParamNumber(entry.handle, value)) entry.value = value;
}
Inputs read_inputs(EDPARAM& p) {
    return {get(p, "F22_SAR_REQ_SEQ"), get(p, "F22_SAR_REQ_N"), get(p, "F22_SAR_REQ_E"), get(p, "F22_SAR_REQ_SIZE_M"),
        get(p, "F22_SAR_REQ_RES_M"), get(p, "F22_SAR_REQ_SLOT"), get(p, "F22_SAR_CANCEL_SEQ")};
}

void tile_of(const Session& s, int step, int& i, int& j, int& frame) {
    const int tile = step / SarScene::frames_per_tile;
    frame = step % SarScene::frames_per_tile;
    j = tile / s.plan.tiles; i = tile % s.plan.tiles;
}
void begin_step(Session& s, double now) {
    int i{}, j{}, frame{};
    tile_of(s, s.step, i, j, frame);
    Video::begin_step(s.plan, SarScene::tile(s.plan, i, j), s.patch_alt, frame == 0);
    s.step_started = now;
}
bool post_begin(const std::shared_ptr<Job>& job) {
    return worker().post([job] {
        if (job->cancel.load()) return;
        try {
            if (!job->assembler.begin(job->plan, job->terrain)) { job->result = internal; return; }
            job->assembler.lock_orientation(known_orientation.load());
        } catch (...) { job->result = internal; }
    });
}
// Opt in by creating an empty tile-review-v1.bin in the mod's capture folder.
// Collect just the first failed image, with local dimensions and terrain samples.
// Never create a file, replace an earlier capture, or block the render thread.
void review_tile(Job& job, int i, int j, const SarScene::TileFrame& frame) noexcept {
    if (job.review_file.empty()) return;
    const HANDLE file = CreateFileW(job.review_file.c_str(), GENERIC_WRITE, 0, nullptr, OPEN_EXISTING,
        FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
    job.review_file.clear();
    if (file == INVALID_HANDLE_VALUE) return;
    BY_HANDLE_FILE_INFORMATION info{};
    if (GetFileInformationByHandle(file, &info) && info.nFileSizeHigh == 0 && info.nFileSizeLow == 0
        && info.nNumberOfLinks == 1 && !(info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) {
        const auto& plan = job.plan;
        const auto tile = SarScene::tile(plan, i, j);
        const double header[] = {1., double(i), double(j), double(plan.tiles), plan.size_m, plan.res_m,
            plan.ground_range, plan.radar_alt, frame.camera_alt, frame.near_m, frame.far_m,
            frame.camera_n - tile.camera_n, frame.camera_e - tile.camera_e,
            double(frame.width), double(frame.height), double(frame.ortho_format), double(frame.depth_format),
            double(frame.ortho.size()), double(frame.depth.size()), double(SarScene::terrain_points)};
        const auto write = [file](const void* data, std::size_t size) {
            DWORD written{};
            return size <= 4u * 1024u * 1024u && WriteFile(file, data, static_cast<DWORD>(size), &written, nullptr)
                && written == size;
        };
        if (!write(header, sizeof(header))
            || !write(job.terrain.height.data(), job.terrain.height.size() * sizeof(float))
            || !write(job.terrain.valid.data(), job.terrain.valid.size())
            || !write(frame.ortho.data(), frame.ortho.size()) || !write(frame.depth.data(), frame.depth.size())) {
            LARGE_INTEGER start{};
            if (SetFilePointerEx(file, start, nullptr, FILE_BEGIN)) SetEndOfFile(file);
        }
    }
    CloseHandle(file);
}

bool post_tile(const std::shared_ptr<Job>& job, int i, int j, std::shared_ptr<SarScene::TileFrame> frame) {
    return worker().post([job, i, j, frame] {
        if (job->cancel.load() || job->result.load()) return;
        try {
            if (job->assembler.add(i, j, *frame)) ++job->frames_accepted;
            else {
                ++job->frames_rejected;
                review_tile(*job, i, j, *frame);
            }
            job->tiles_accepted = job->assembler.accepted_tiles();
            const int locked = job->assembler.locked_orientation();
            job->orientation = locked;
            if (locked >= 0) known_orientation = locked;
        } catch (...) { job->result = internal; }
    });
}
bool post_build(const std::shared_ptr<Job>& job) {
    return worker().post([job] {
        if (job->cancel.load()) { job->result = cancelled; return; }
        if (job->result.load()) return;
        try {
            SarScene::SarSceneData scene;
            if (!job->assembler.finish(job->runways, job->objects, scene, &job->cancel)) {
                job->result = job->cancel.load() ? cancelled : scene_missing;
                return;
            }
            scene.trees = std::move(job->trees); scene.trees_known = job->trees_known;
            auto image = std::make_shared<SarImageBuilder::SarImage>();
            const auto started = std::chrono::steady_clock::now();
            if (!SarImageBuilder::build(scene, job->options, *image, job->cancel, job->progress)) {
                job->result = job->cancel.load() ? cancelled : internal;
                return;
            }
            job->build_ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - started).count();
            // Grayscale -> RGBA; tinting is left to the cockpit material.
            std::vector<std::uint8_t> rgba(SarGraphics::image_bytes);
            if (image->pixels.size() * 4 != rgba.size()) { job->result = internal; return; }
            for (std::size_t k = 0; k < image->pixels.size(); ++k) {
                const std::uint8_t g = image->pixels[k];
                rgba[4 * k] = g; rgba[4 * k + 1] = g; rgba[4 * k + 2] = g; rgba[4 * k + 3] = 255;
            }
            if (job->cancel.load()) { job->result = cancelled; return; }
            job->rgba = std::move(rgba); job->image = std::move(image);
            job->result = 1;
        } catch (...) { job->result = internal; }
    });
}

void abandon(Session& s) {
    if (s.job) s.job->cancel = true;
    Video::end();
    worker().discard();
    { std::lock_guard<std::mutex> lock(host.mutex); host.requested = false; host.done = false; ++host.generation; }
    s.frame.reset(); s.frame_ready = false;
}
void fail(Session& s, Fail reason) {
    abandon(s);
    machine.fail(reason);
    s = {};
}
void start(EDPARAM& p, bool video_ready, double now) {
    session = {};
    const auto& request = machine.request();
    GroundVideoView::Aircraft aircraft;
    { std::lock_guard<std::mutex> lock(host.mutex); aircraft = host.aircraft; }
    const bool aircraft_current = aircraft.valid && std::isfinite(aircraft.stamp) && std::abs(now - aircraft.stamp) <= aircraft_age_s;
    if (!video_ready || Video::diagnostic_busy.load() || !SarGraphics::ready()
        || !SarSceneHost::api.ready.load(std::memory_order_acquire) || !aircraft_current) { machine.fail(hooks_unavailable); return; }
    if (!pinned) {
        // The worker thread and queued render jobs run this DLL's code.
        HMODULE pin{};
        pinned = GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
            reinterpret_cast<LPCWSTR>(&device_tick), &pin) != 0;
        if (!pinned) { machine.fail(internal); return; }
    }
    // Renderer camera: the aircraft position at the request, moved clear of the
    // ownship model along the look direction, then frozen for every tile.
    const double dn = request.n - aircraft.north, de = request.e - aircraft.east, ground = std::hypot(dn, de);
    if (!(ground > Video::camera_clearance_m * 2)) { machine.fail(scene_missing); return; }
    const double camera_n = aircraft.north + dn / ground * Video::camera_clearance_m, camera_e = aircraft.east + de / ground * Video::camera_clearance_m;
    auto plan = SarScene::plan(request.n, request.e, request.size_m, request.res_m, camera_n, camera_e, aircraft.altitude);
    if (!plan.valid) { machine.fail(scene_missing); return; }
    if (std::isfinite(aircraft.vn) && std::isfinite(aircraft.ve)) { plan.radar_vn = aircraft.vn; plan.radar_ve = aircraft.ve; }
    std::shared_ptr<Job> job;
    try {
        job = std::make_shared<Job>();
        char directory[512]{};
        if (p.getParamString(p.getParamHandle("F22_AG_CAPTURE_DIR"), directory, sizeof(directory))) {
            auto folder = GroundVideoCapture::folder(directory);
            std::replace(folder.begin(), folder.end(), L'/', L'\\');
            if (folder.size() > 3 && folder[1] == L':' && folder.ends_with(L"\\Logs\\F22RadarCapture\\"))
                job->review_file = folder + L"tile-review-v1.bin";
        }
        char text[512]{};
        if (p.getParamString(p.getParamHandle("F22_SAR_RUNWAYS"), text, sizeof(text))) job->runways = SarScene::parse_runways(text);
        std::lock_guard<std::mutex> lock(host.mutex);
        const std::size_t points = static_cast<std::size_t>(SarScene::terrain_points) * SarScene::terrain_points;
        host.terrain.height.assign(points, 0.f); host.terrain.valid.assign(points, 0);
        host.objects.clear();
        host.scenery = {};
        host.cell = 0; host.scenery_ok = SarSceneHost::api.scenery.load(std::memory_order_acquire);
        host.cells = host.scenery_ok ? SarSceneHost::cell_count(plan) : 0;
        host.plan = plan; host.cursor = 0; host.valid = 0; host.objects_ok = false; host.done = false; host.requested = true;
        ++host.generation;
    } catch (...) { machine.fail(internal); return; }
    job->plan = plan;
    job->options.rho = plan.achieved_res_m;
    job->options.looks = request.res_m >= 2.5 ? 4 : request.res_m >= 0.8 ? 2 : 1;
    job->options.seed = static_cast<std::uint32_t>(std::fmod(std::abs(request.seq), 4294967296.0)) * 4u + static_cast<std::uint32_t>(request.slot);
    session.job = std::move(job); session.plan = plan;
    session.total = plan.tiles * plan.tiles * SarScene::frames_per_tile;
    session.phase = Gather::Host; session.phase_started = now;
    diagnostics = {};
}
void finish_tiles(Session& s, double now) {
    Video::end();
    s.frame.reset(); s.frame_ready = false;
    machine.gather_done(now);
    s.phase = Gather::Build; s.phase_started = now; s.begun = false;
}
void advance(Session& s, double now) {
    ++s.step;
    machine.gather_progress(static_cast<float>(s.step) / static_cast<float>(s.total));
    if (s.step >= s.total || s.stalled >= maximum_stalled_steps) finish_tiles(s, now);
    else begin_step(s, now);
}
void run(Session& s, double now) {
    if (s.phase == Gather::Host) {
        if (!s.posted_begin) {
            std::unique_lock<std::mutex> lock(host.mutex);
            if (!host.done) {
                lock.unlock();
                if (now - s.phase_started > host_timeout_s) fail(s, scene_missing);
                return;
            }
            const int total = SarScene::terrain_points * SarScene::terrain_points;
            if (host.valid * 2 < total) { lock.unlock(); fail(s, scene_missing); return; }
            const std::size_t centre = static_cast<std::size_t>(total / 2);
            s.patch_alt = host.terrain.valid[centre] ? host.terrain.height[centre] : 0;
            s.job->terrain = std::move(host.terrain); s.job->objects = std::move(host.objects);
            // Map buildings join the units; the tree list replaces generated
            // forest only when every cell answered and nothing was cut off.
            diagnostics.units = static_cast<int>(s.job->objects.size());
            diagnostics.buildings = static_cast<int>(host.scenery.buildings.size());
            diagnostics.trees = static_cast<int>(host.scenery.trees.size());
            diagnostics.scenery = !SarSceneHost::api.scenery.load(std::memory_order_acquire) ? 0 : host.cells <= 0 ? 1
                : !host.scenery_ok ? 2 : (host.scenery.buildings_full || host.scenery.trees_full) ? 3 : 4;
            diagnostics.other = static_cast<int>(host.scenery.other);
            try {
                s.job->objects.insert(s.job->objects.end(), host.scenery.buildings.begin(), host.scenery.buildings.end());
            } catch (...) {}
            // An empty answer proves nothing about the forest: generated trees stay.
            s.job->trees_known = host.scenery_ok && host.cells > 0 && SarSceneHost::wants_trees(s.plan) && !host.scenery.trees_full
                && !host.scenery.trees.empty();
            s.job->trees = std::move(host.scenery.trees);
            host.scenery = {};
            host.terrain = {}; host.objects = {};
            host.requested = false; host.done = false;
            lock.unlock();
            s.posted_begin = true;
        }
        if (!s.begun) { s.begun = post_begin(s.job); if (!s.begun) return; }
        s.phase = Gather::Tiles; s.phase_started = now; s.step = 0;
        begin_step(s, now);
        return;
    }
    if (s.phase == Gather::Tiles) {
        if (const int result = s.job->result.load(); result > 1) { fail(s, static_cast<Fail>(result)); return; }
        int i{}, j{}, frame{};
        tile_of(s, s.step, i, j, frame);
        if (s.frame_ready) { // Captured; waiting for a worker queue slot.
            if (!post_tile(s.job, i, j, s.frame)) return;
            s.frame.reset(); s.frame_ready = false; s.stalled = 0;
            advance(s, now);
            return;
        }
        if (!s.frame) s.frame = acquire_frame();
        bool ok{}; int refusal{};
        if (s.frame && Video::poll(*s.frame, ok, refusal)) {
            if (ok) { s.frame_ready = true; return; }
            diagnostics.copy_refusal = refusal;
            ++s.stalled;
            advance(s, now);
            return;
        }
        if (now - s.step_started > step_timeout_s) { ++s.stalled; advance(s, now); }
        return;
    }
    if (s.phase == Gather::Build) {
        if (!s.begun) { s.begun = post_build(s.job); if (!s.begun) return; }
        const auto& job = *s.job;
        diagnostics.tiles = job.tiles_accepted.load(); diagnostics.frames = job.frames_accepted.load();
        diagnostics.rejected = job.frames_rejected.load(); diagnostics.orientation = job.orientation.load();
        const int result = job.result.load();
        if (!result) { machine.build_progress(job.progress.load()); return; }
        if (result != 1) { fail(s, static_cast<Fail>(result)); return; }
        // Success publishes the worker's completed, immutable import statistics.
        diagnostics.image = job.assembler.stats();
        diagnostics.build_ms = job.build_ms.load();
        const auto& request = machine.request();
        const auto& plan = s.plan;
        const MapMeta meta{true, plan.center_n, plan.center_e, plan.size_m, plan.achieved_res_m, plan.look_az,
            plan.radar_n, plan.radar_e, plan.radar_alt, now, request.seq};
        maps.put(request.slot, meta, std::move(s.job->image));
        (void)SarGraphics::submit(static_cast<unsigned>(request.slot), std::move(s.job->rgba));
        slot_dirty[static_cast<std::size_t>(request.slot)] = true;
        machine.succeed();
        s = {};
    }
}

void publish_slot(EDPARAM& p, int slot) {
    const auto& m = maps.get(slot).meta;
    const std::string prefix = "F22_SAR_MAP_" + std::to_string(slot) + "_";
    // VALID drops first and rises last, so a reader never pairs old metadata with it.
    if (!m.valid) { put(p, prefix + "VALID", 0); return; }
    put(p, prefix + "N", m.n); put(p, prefix + "E", m.e); put(p, prefix + "SIZE_M", m.size_m); put(p, prefix + "RES_M", m.res_m);
    put(p, prefix + "LOOK_AZ", m.look_az); put(p, prefix + "RADAR_N", m.radar_n); put(p, prefix + "RADAR_E", m.radar_e);
    put(p, prefix + "RADAR_ALT", m.radar_alt); put(p, prefix + "TIME", m.time); put(p, prefix + "SEQ", m.seq);
    put(p, prefix + "VALID", 1);
}
void answer_query(EDPARAM& p) {
    const double sequence = get(p, "F22_SAR_QRY_SEQ");
    if (!std::isfinite(sequence) || sequence == seen_query) return;
    const bool asked = std::isfinite(seen_query) && sequence > seen_query;
    seen_query = sequence;
    if (!asked) return;
    const auto r = maps.query(get(p, "F22_SAR_QRY_SLOT"), get(p, "F22_SAR_QRY_U"), get(p, "F22_SAR_QRY_V"));
    put(p, "F22_SAR_QRY_VALID", r.valid ? 1 : 0);
    put(p, "F22_SAR_QRY_N", r.n); put(p, "F22_SAR_QRY_E", r.e); put(p, "F22_SAR_QRY_ALT", r.alt);
    put(p, "F22_SAR_QRY_SHADOW", r.shadow ? 1 : 0);
    put(p, "F22_SAR_QRY_DONE_SEQ", sequence);
}
void update(EDPARAM& p, bool video_ready, double now) {
    std::lock_guard<std::mutex> lock(state_mutex);
    const auto inputs = read_inputs(p);
    if (parameter_owner != &p || parameter_epoch != p.epoch()) {
        // A rebuilt cockpit: fresh handles, nothing replayed, everything republished.
        handles.clear(); parameter_owner = &p; parameter_epoch = p.epoch();
        const auto fresh = read_inputs(p);
        machine.rebind(fresh);
        seen_query = get(p, "F22_SAR_QRY_SEQ");
        slot_dirty.fill(true);
    }
    SarGraphics::update(p.epoch() + 1);
    if (std::isfinite(now) && now >= 0) {
        Command command = machine.step(inputs, now);
        if (command == Command::stop && session.phase != Gather::Stopping) {
            abandon(session);
            session.phase = Gather::Stopping;
        }
        if (session.phase == Gather::Stopping && worker().idle()) {
            session = {};
            command = machine.stopped(now);
        } else if (machine.stopping() && session.phase == Gather::Idle) command = machine.stopped(now);
        if (command == Command::start) start(p, video_ready, now);
        if (session.phase != Gather::Idle && session.phase != Gather::Stopping) run(session, now);
    }
    put(p, "F22_SAR_NATIVE_READY", SarGraphics::ready() ? 1 : 0);
    put(p, "F22_SAR_PROGRESS", machine.progress());
    put(p, "F22_SAR_FAIL_REASON", machine.fail_reason());
    // DONE_SEQ follows the terminal state it reports.
    put(p, "F22_SAR_STATE", machine.state());
    put(p, "F22_SAR_DONE_SEQ", machine.done_seq());
    for (int slot = 0; slot < slots; ++slot)
        if (slot_dirty[static_cast<std::size_t>(slot)]) { publish_slot(p, slot); slot_dirty[static_cast<std::size_t>(slot)] = false; }
    answer_query(p);
    // Diagnostics (not part of the contract).
    put(p, "F22_SAR_DIAG_GRAPHICS", SarGraphics::status());
    put(p, "F22_SAR_DIAG_BINDINGS", SarGraphics::bindings());
    put(p, "F22_SAR_DIAG_VERIFIED", SarGraphics::verified());
    put(p, "F22_SAR_DIAG_BIND_FAILURE", SarGraphics::binding_failure());
    put(p, "F22_SAR_DIAG_UPLOADS", SarGraphics::uploads());
    put(p, "F22_SAR_DIAG_HOST", SarSceneHost::api.reason.load());
    put(p, "F22_SAR_DIAG_TILES_OK", diagnostics.tiles);
    put(p, "F22_SAR_DIAG_FRAMES_OK", diagnostics.frames);
    put(p, "F22_SAR_DIAG_FRAMES_REJECTED", diagnostics.rejected);
    put(p, "F22_SAR_DIAG_ORIENTATION", diagnostics.orientation);
    put(p, "F22_SAR_DIAG_COPY_REFUSAL", diagnostics.copy_refusal);
    put(p, "F22_SAR_DIAG_BUILD_MS", diagnostics.build_ms);
    put(p, "F22_SAR_DIAG_INVALID", diagnostics.image.invalid);
    put(p, "F22_SAR_DIAG_WRONG_VIEW", diagnostics.image.wrong_view);
    put(p, "F22_SAR_DIAG_BAD_DEPTH", diagnostics.image.bad_depth);
    put(p, "F22_SAR_DIAG_EMPTY_COLOR", diagnostics.image.empty_colour);
    put(p, "F22_SAR_DIAG_SURFACE_TILES", diagnostics.image.surface_tiles);
    put(p, "F22_SAR_DIAG_UNITS", diagnostics.units);
    put(p, "F22_SAR_DIAG_BUILDINGS", diagnostics.buildings);
    put(p, "F22_SAR_DIAG_TREES", diagnostics.trees);
    put(p, "F22_SAR_DIAG_SCENERY", diagnostics.scenery);
    put(p, "F22_SAR_DIAG_SCENERY_OTHER", diagnostics.other);
}
// Simulation start/stop, aircraft change, mission restart: stop the worker
// (cancel is honoured within one range line) and forget every stored map.
void reset() {
    std::lock_guard<std::mutex> lock(state_mutex);
    abandon(session);
    worker().stop();
    session = {};
    machine.reset();
    maps.clear();
    slot_dirty.fill(true);
    handles.clear(); parameter_owner = nullptr; parameter_epoch = 0;
    seen_query = std::numeric_limits<double>::quiet_NaN();
    diagnostics = {};
    std::lock_guard<std::mutex> hold(host.mutex);
    host.aircraft = {}; host.requested = false; host.done = false; ++host.generation;
}
// The DLL registers itself with the ground-video owner at load.
const bool registered = [] {
    Video::update_hook = &update; Video::reset_hook = &reset; Video::device_hook = &device_tick;
    return true;
}();
}
}
