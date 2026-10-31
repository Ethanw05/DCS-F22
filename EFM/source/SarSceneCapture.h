// GPL-3.0-or-later. Bounded GPU copies of the qualified native radar scene.
// One existing render owner calls every method; this class creates no callback.
#pragma once
#include "SarSceneGraph.h"
#include <d3d11.h>
#include <wrl/client.h>
#include <array>
#include <cstdint>
#include <span>

namespace SarSceneCapture {
constexpr unsigned slot_count = 3;
constexpr unsigned plane_count = 3;
enum class Plane : unsigned { radiance, depth, shadow };
enum class Result {
    ok, unavailable, invalid, stale, changed, full, pending, device_error, native_error
};
struct Snapshot {
    SarSceneGraph::Frame frame{};
    std::uint64_t epoch{}, image_serial{};
    double source_time{}; // Original owner camera clock; NOT model_time_raw.
};
struct NativeAccess {
    void* user{};
    bool (*read)(void*, std::uintptr_t, void*, std::size_t) noexcept{};
    bool (*snapshot)(void*, Snapshot&) noexcept{};
    std::uintptr_t backend_base{}; // Caller has matched the supported DLL profile.
};
struct Lease {
    unsigned slot{slot_count};
    std::uint64_t token{};
    Snapshot source{}; // Native addresses cleared; never dereference diagnostic indices.
    std::array<ID3D11Texture2D*, plane_count> textures{};
    std::array<ID3D11ShaderResourceView*, plane_count> views{};
};
struct Pixel { float first{}, second{}; };
struct SamplePoint { unsigned x{}, y{}; };

// Pure schema gates, also used by descriptor/identity tests.
bool valid_layout(const D3D11_TEXTURE2D_DESC&, Plane) noexcept;
bool same_snapshot(const Snapshot&, const Snapshot&) noexcept;
bool valid_snapshot(const Snapshot&) noexcept;

class Capture final {
public:
    Capture() noexcept = default;
    Capture(const Capture&) = delete;
    Capture& operator=(const Capture&) = delete;
    ~Capture() = default; // Owner must stop callbacks and consumers first.

    // Explicit lifecycle preparation ONLY: allocates all textures, SRVs and queries.
    Result prepare(ID3D11Device*, ID3D11DeviceContext*, bool diagnostics = false) noexcept;
    // Retire old work, then admit this nonzero owner epoch. Reusing an epoch does
    // not reset its replay watermark. No wait or GPU flush is performed.
    Result begin_epoch(std::uint64_t) noexcept;
    Result capture(const Snapshot& expected, const NativeAccess&) noexcept;
    Result poll() noexcept; // At most three GetData(DONOTFLUSH) calls.
    Result acquire(Lease&) noexcept; // Oldest completed, immutable slot.
    bool current(const Lease&) const noexcept;
    Result release(const Lease&) noexcept; // Fence any GPU consumer reads before reuse.
    Result diagnostic_pixel(const Lease&, Plane, unsigned layer, unsigned x,
        unsigned y, Pixel&) noexcept; // Optional staging, Map(DO_NOT_WAIT).
    Result diagnostic_samples(const Lease&, Plane, unsigned layer,
        std::span<const SamplePoint>, std::span<Pixel>) noexcept; // 1..64, one Map/Unmap.
    void cancel() noexcept; // Leased slots revoked; consumer must still release.
    // Caller has stopped all producers/consumers. Releases COM refs, never waits.
    void shutdown() noexcept;
    bool prepared() const noexcept { return device_ && !failed_; }
    bool idle() const noexcept; // All slots free; poisoned/retiring/revoked are NOT idle.

private:
    template<class T> using Com = Microsoft::WRL::ComPtr<T>;
    enum class State { free, pending, ready, leased, revoked, retiring, poisoned };
    struct Slot {
        State state{State::free};
        std::uint64_t token{};
        Snapshot source{};
        std::array<Com<ID3D11Texture2D>, plane_count> textures{}, staging{};
        std::array<Com<ID3D11ShaderResourceView>, plane_count> views{};
        Com<ID3D11Query> event;
    };
    Result prepare_slot(Slot&) noexcept;
    Result prepare_plane(Slot&, unsigned) noexcept;
    Result sources(const Snapshot&, const NativeAccess&,
        std::array<Com<ID3D11Texture2D>, plane_count>&) noexcept;
    bool unchanged_sources(const Snapshot&, const NativeAccess&,
        const std::array<Com<ID3D11Texture2D>, plane_count>&) noexcept;
    Result poll_slot(Slot&) noexcept;
    Result admission(const Snapshot&) const noexcept;
    bool owns(const Lease&) const noexcept;
    void retire() noexcept;
    Com<ID3D11Device> device_;
    Com<ID3D11DeviceContext> context_;
    std::array<Slot, slot_count> slots_{};
    std::uint64_t epoch_{}, highest_epoch_{}, next_token_{}, last_epoch_{}, last_serial_{};
    std::uint32_t last_frame_{};
    double last_raw_time_{}, last_source_time_{};
    bool diagnostics_{}, failed_{};
};
}
