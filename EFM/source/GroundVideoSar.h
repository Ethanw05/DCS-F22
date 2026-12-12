// GPL-3.0-or-later. Stored ground-map picture: the part that lives with the
// owned ground-video indicator. While a collection is gathering it replaces
// the renderer view with one look-aligned tile at a time (the same override the
// DIAG capture sweep uses) and copies the game's own RadarOrtho /
// RadarOrthoDepth render targets through GroundVideoProbe's checked renderer
// access. Header-only so NativeGroundVideo.cpp stays a single translation
// unit; SarNative.cpp drives it through the hooks below. Read-only for the engine.
#pragma once
#include "GroundVideoCapture.h"
#include "GroundVideoProbe.h"
#include "SarScene.h"
#include <new>

class EDPARAM;
namespace GroundVideoSar {
using GroundVideoView::View;
// Step serials never equal a DIAG sweep serial (those count from 1).
inline constexpr std::uint64_t serial_base = 1ull << 32;
// Accepted submissions of a complete image before its textures are copied:
// the first frame of a tile, then each further frame of the same tile.
inline constexpr unsigned settle_first = 12, settle_repeat = 8;
inline constexpr unsigned maximum_map_attempts = 300;
// Renderer-only clearance from the ownship model along the look direction.
inline constexpr double camera_clearance_m = 60;

// ---- hooks registered by SarNative.cpp (null in unit tests) -----------------
using Update = void (*)(EDPARAM&, bool video_ready, double now);
using Reset = void (*)();
using Device = void (*)(const GroundVideoView::Aircraft&);
inline std::atomic<Update> update_hook{};
inline std::atomic<Reset> reset_hook{};
inline std::atomic<Device> device_hook{};
// Set by NativeGroundVideo: a DIAG texture capture owns the renderer view.
inline std::atomic<bool> diagnostic_busy{};

// ---- view override ----------------------------------------------------------
enum class Phase { Idle, Settle, Copy, Done };
struct Step {
    std::uint64_t serial{};
    GroundVideoCapture::Latch latch{};
    GroundVideoCapture::Setting setting = GroundVideoCapture::live;
    unsigned settle = settle_first;
};
struct Meta { // Renderer view the copied image was built for.
    double camera_n{}, camera_e{}, camera_alt{}, near_m{}, far_m{};
};
struct Shared {
    std::mutex mutex;
    Step step{};
    Phase phase = Phase::Idle;
    unsigned settled{};
    Meta meta{};
    std::uint64_t counter{};
};
inline Shared shared;
inline std::atomic<bool> active{}; // A collection owns the renderer view.

// Game thread: start the next tile frame. `tile` comes from SarScene::tile().
inline std::uint64_t begin_step(const SarScene::Plan& plan, const SarScene::Tile& tile, double patch_alt, bool first_frame) {
    Step s;
    // Camera on the look line through the patch centre; GroundVideoCapture::apply
    // shifts it sideways by `shift_tiles` tile widths and looks `distance` ahead.
    s.latch.valid = true;
    s.latch.camera_n = plan.radar_n; s.latch.camera_u = plan.radar_alt; s.latch.camera_e = plan.radar_e;
    s.latch.patch_n = plan.center_n + plan.look_n * tile.forward; s.latch.patch_e = plan.center_e + plan.look_e * tile.forward;
    s.latch.patch_u = patch_alt; s.latch.antenna_offset = 0;
    s.setting = {"sar", "stored map tile", plan.tile_side, SarScene::park_camera ? SarScene::park_slant_m : 0,
        tile.right / plan.tile_side, -1, -1, "DBS2_F16"};
    s.settle = first_frame ? settle_first : settle_repeat;
    std::lock_guard<std::mutex> lock(shared.mutex);
    s.serial = serial_base + ++shared.counter;
    shared.step = s; shared.phase = Phase::Settle; shared.settled = 0; shared.meta = {};
    active.store(true, std::memory_order_release);
    return s.serial;
}
inline void end() {
    active.store(false, std::memory_order_release);
    std::lock_guard<std::mutex> lock(shared.mutex);
    shared.phase = Phase::Idle; shared.settled = 0;
}
inline Phase phase() {
    std::lock_guard<std::mutex> lock(shared.mutex);
    return shared.phase;
}
// A control view for the renderer when the cockpit picture is off: the
// indicator still has to run so the tile views below can be rendered.
inline View base_view(double now, const Step& s) {
    View v;
    v.enabled = true; v.stamp = now; v.collection = 1;
    v.north = s.latch.camera_n; v.altitude = s.latch.camera_u; v.east = s.latch.camera_e;
    return v;
}
inline bool base_view(double now, View& out) {
    if (!active.load(std::memory_order_acquire)) return false;
    std::lock_guard<std::mutex> lock(shared.mutex);
    if (shared.phase == Phase::Idle) return false;
    out = base_view(now, shared.step);
    return true;
}
// Render callbacks: replace the candidate view with the current tile's.
inline void candidate(bool enabled, double now, View& view, bool& hold, std::uint64_t& step,
                      GroundVideoCapture::Setting& setting) {
    std::lock_guard<std::mutex> lock(shared.mutex);
    if (shared.phase == Phase::Idle) return;
    hold = shared.phase != Phase::Settle; // No new image replaces the one being copied.
    step = shared.step.serial; setting = shared.step.setting;
    view = GroundVideoCapture::apply(view, shared.step.setting, shared.step.latch, now, shared.step.serial, enabled);
}

// ---- texture copy -----------------------------------------------------------
struct Gpu {
    std::mutex mutex;
    ID3D11Texture2D* staging[2]{};
    ID3D11Device* device{};
    D3D11_TEXTURE2D_DESC desc[2]{};
    bool copied{}, finished{}, ok{}, mapped[2]{};
    unsigned attempts{};
    int refusal{};
    SarScene::TileFrame frame;
};
inline Gpu gpu;
inline std::atomic<bool> job_pending{};
inline constexpr const char* target_names[2]{"RadarOrtho", "RadarOrthoDepth"};
inline void release_locked() {
    for (auto*& texture : gpu.staging) if (texture) { texture->Release(); texture = nullptr; }
    gpu.device = nullptr;
}
// Refusal codes: 1 backend, 2 no render context, 3 target missing, 4 not the
// expected 512x512 single-sample float texture, 5 staging, 6 map, 7 memory, 8 queue.
inline void refuse_locked(int code) { gpu.finished = true; gpu.ok = false; gpu.refusal = code; }
// Render-thread job 1: CopyResource of both targets into persistent staging textures.
inline void copy_job() {
    std::lock_guard<std::mutex> hold(gpu.mutex);
    gpu.copied = true; gpu.finished = false; gpu.ok = false; gpu.attempts = 0; gpu.refusal = 0;
    gpu.mapped[0] = gpu.mapped[1] = false;
    GroundVideoProbe::Backend access;
    if (GroundVideoProbe::acquire(access)) { refuse_locked(1); return; }
    GroundVideoProbe::ContextLock context;
    if (!GroundVideoProbe::enter(access, context)) { refuse_locked(2); return; }
    if (gpu.device != access.device) { release_locked(); gpu.device = access.device; }
    for (int t = 0; t < 2; ++t) {
        GroundVideoProbe::TextureRef reference;
        ID3D11Texture2D* texture{};
        if (GroundVideoProbe::open(access, target_names[t], reference, texture) || !texture) { refuse_locked(3); return; }
        D3D11_TEXTURE2D_DESC d{};
        texture->GetDesc(&d);
        const bool format = t == 0 ? (d.Format == DXGI_FORMAT_R32G32_FLOAT || d.Format == DXGI_FORMAT_R32G32_TYPELESS)
            : (d.Format == DXGI_FORMAT_R32_TYPELESS || d.Format == DXGI_FORMAT_D32_FLOAT || d.Format == DXGI_FORMAT_R32_FLOAT);
        if (!format || d.Width != SarScene::tile_pixels || d.Height != SarScene::tile_pixels || d.SampleDesc.Count != 1
            || d.ArraySize < 1) { texture->Release(); refuse_locked(4); return; }
        d.Usage = D3D11_USAGE_STAGING; d.BindFlags = 0; d.CPUAccessFlags = D3D11_CPU_ACCESS_READ; d.MiscFlags = 0;
        if (gpu.staging[t] && std::memcmp(&gpu.desc[t], &d, sizeof(d)) != 0) { gpu.staging[t]->Release(); gpu.staging[t] = nullptr; }
        if (!gpu.staging[t]) {
            if (FAILED(access.device->CreateTexture2D(&d, nullptr, &gpu.staging[t])) || !gpu.staging[t]) {
                gpu.staging[t] = nullptr; texture->Release(); refuse_locked(5); return;
            }
            gpu.desc[t] = d;
        }
        access.context->CopyResource(gpu.staging[t], texture);
        texture->Release();
    }
}
// Render-thread job 2 (repeated): non-blocking Map of both staging copies.
inline void map_job() {
    std::lock_guard<std::mutex> hold(gpu.mutex);
    if (!gpu.copied || gpu.finished) return;
    GroundVideoProbe::Backend access;
    if (GroundVideoProbe::acquire(access)) { refuse_locked(1); return; }
    GroundVideoProbe::ContextLock context;
    if (!GroundVideoProbe::enter(access, context)) { refuse_locked(2); return; }
    if (gpu.device != access.device || !gpu.staging[0] || !gpu.staging[1]) { refuse_locked(5); return; }
    ++gpu.attempts;
    const std::size_t pixels = static_cast<std::size_t>(SarScene::tile_pixels) * SarScene::tile_pixels;
    for (int t = 0; t < 2; ++t) {
        if (gpu.mapped[t]) continue;
        D3D11_MAPPED_SUBRESOURCE mapped{};
        const HRESULT hr = access.context->Map(gpu.staging[t], 0, D3D11_MAP_READ, D3D11_MAP_FLAG_DO_NOT_WAIT, &mapped);
        if (hr == DXGI_ERROR_WAS_STILL_DRAWING) {
            if (gpu.attempts >= maximum_map_attempts) refuse_locked(6);
            return;
        }
        if (FAILED(hr)) { refuse_locked(6); return; }
        const std::size_t row = static_cast<std::size_t>(SarScene::tile_pixels) * (t == 0 ? 8 : 4);
        auto& data = t == 0 ? gpu.frame.ortho : gpu.frame.depth;
        bool stored = false;
        if (mapped.pData && mapped.RowPitch >= row) {
            try {
                data.resize(pixels * (t == 0 ? 8 : 4)); // Reuses the recycled capacity.
                for (int y = 0; y < SarScene::tile_pixels; ++y)
                    std::memcpy(data.data() + row * static_cast<std::size_t>(y),
                        static_cast<const unsigned char*>(mapped.pData) + static_cast<std::size_t>(mapped.RowPitch) * static_cast<std::size_t>(y), row);
                stored = true;
            } catch (const std::bad_alloc&) {}
        }
        access.context->Unmap(gpu.staging[t], 0);
        if (!stored) { refuse_locked(7); return; }
        gpu.mapped[t] = true;
    }
    gpu.frame.width = gpu.frame.height = SarScene::tile_pixels;
    gpu.frame.ortho_format = static_cast<unsigned>(gpu.desc[0].Format);
    gpu.frame.depth_format = static_cast<unsigned>(gpu.desc[1].Format);
    gpu.finished = true; gpu.ok = true;
}
inline void request_job(void (*job)()) {
    if (job_pending.exchange(true)) return;
    const std::function<void()> queued = [job] { job(); job_pending = false; };
    if (GroundVideoProbe::enqueue(queued, "F22 stored ground-map tile copy")) {
        job_pending = false;
        std::lock_guard<std::mutex> hold(gpu.mutex);
        gpu.copied = true; refuse_locked(8);
    }
}
// Queues whichever job is still due; called from the parameter callback and
// from the game update while a copy is outstanding.
inline void pump() {
    bool copied{};
    {
        std::unique_lock<std::mutex> hold(gpu.mutex, std::try_to_lock);
        if (!hold.owns_lock()) return; // A job is running; the next call queues what is due.
        if (gpu.copied && gpu.finished) return;
        copied = gpu.copied;
    }
    request_job(copied ? &map_job : &copy_job);
}
// Render callbacks, after an accepted parameter submission. `image_step` is
// the step serial the rendered image was built for; `complete`: it has passed
// every renderer stage.
inline void submitted(std::uint64_t image_step, bool complete, const View& rendered, float near_clip, float far_clip) {
    bool copy = false, progress = false;
    {
        std::lock_guard<std::mutex> lock(shared.mutex);
        if (shared.phase == Phase::Settle) {
            if (image_step != shared.step.serial || !complete) shared.settled = 0;
            else if (++shared.settled >= shared.step.settle) {
                shared.phase = Phase::Copy;
                shared.meta = {rendered.north, rendered.east, rendered.altitude, near_clip, far_clip};
                copy = true;
            }
        } else progress = shared.phase == Phase::Copy;
    }
    if (copy) {
        { std::lock_guard<std::mutex> hold(gpu.mutex); gpu.copied = false; gpu.finished = false; }
        pump();
    } else if (progress) pump();
}
// Game thread, once per update while gathering: true when the current step
// has ended. `frame` receives the copied textures (its old buffers are
// recycled for the next copy); `ok` is false when the copy was refused.
inline bool poll(SarScene::TileFrame& frame, bool& ok, int& refusal) {
    {
        std::lock_guard<std::mutex> lock(shared.mutex);
        if (shared.phase != Phase::Copy) return false;
    }
    Meta meta;
    {
        // Never waits for a render-thread job (a 3 MB row copy): try next update.
        std::unique_lock<std::mutex> hold(gpu.mutex, std::try_to_lock);
        if (!hold.owns_lock()) return false;
        if (!(gpu.copied && gpu.finished)) { }
        else {
            ok = gpu.ok; refusal = gpu.refusal;
            if (ok) { std::swap(frame.ortho, gpu.frame.ortho); std::swap(frame.depth, gpu.frame.depth);
                frame.width = gpu.frame.width; frame.height = gpu.frame.height;
                frame.ortho_format = gpu.frame.ortho_format; frame.depth_format = gpu.frame.depth_format; }
            gpu.copied = false; gpu.finished = false;
            std::lock_guard<std::mutex> lock(shared.mutex);
            meta = shared.meta; shared.phase = Phase::Done;
            frame.camera_n = meta.camera_n; frame.camera_e = meta.camera_e; frame.camera_alt = meta.camera_alt;
            frame.near_m = meta.near_m; frame.far_m = meta.far_m;
            return true;
        }
    }
    pump();
    return false;
}
}
