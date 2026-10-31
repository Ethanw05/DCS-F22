// GPL-3.0-or-later. Reusable coherent profile stage; owns no host callback.
#pragma once
#include "SarCore.h"
#include <d3d11.h>
#include <wrl/client.h>
#include <array>
#include <cstddef>
#include <cstdint>
#include <span>

namespace SarGpuProfiles {
inline constexpr unsigned bins = 1024, frequencies = 256, capacity = 512 * 512;
inline constexpr unsigned tile_capacity = 2048, rows = capacity / tile_capacity;
inline constexpr unsigned rows_per_tick = 8;
struct Scatterer { std::array<float, 4> position{}, voltage{}; }; // Local N/U/E metres; complex voltage xy.
static_assert(sizeof(Scatterer) == 32);
struct Pulse {
    std::uint32_t schema = 1;
    Sar::Identity identity{};
    std::uint64_t epoch{}, grant_token{}, scene_token{};
    double sample_time{}, geometry_time{}, visibility_time{};
    Sar::SceneKind kind = Sar::SceneKind::dynamic_snapshot;
    bool illumination_completed{}, coverage_known{};
    Sar::Point reference{}, physical_phase_centre{};
    double reference_range{}, first_frequency{}, frequency_step{};
    unsigned scatterer_count{};
    bool operator==(const Pulse&) const = default;
};
struct ShaderSet {
    std::span<const std::byte> prepare{}, vertex{}, pixel{}, form{};
};
enum class Result { ok, pending, busy, invalid, unavailable, stale, device_error };
enum class Stage { unavailable, idle, loading, prepare, spreading, form, ready, leased, retiring, failed };
struct Lease {
    std::uint64_t token{};
    Pulse source{}; // Original producer timestamps, physical position and identity.
    ID3D11Texture2D* texture{};
    ID3D11ShaderResourceView* view{};
};
struct Status { Stage stage{}; unsigned uploaded{}, next_row{}; bool in_flight{}, cancelled{}; };

// Pure, bounded gates. A valid pulse does not authenticate producer evidence.
bool valid_pulse(const Pulse&) noexcept;
bool valid_scatterer(const Pulse&, const Scatterer&) noexcept;

// Serialized calls on the existing render owner's thread. No Flush, Map,
// callback, worker, polling loop, runtime shader compilation or new sensor owner.
class Engine final {
public:
    Engine() noexcept = default;
    Engine(const Engine&) = delete;
    Engine& operator=(const Engine&) = delete;
    ~Engine() = default; // Owner must release leases, retire and shutdown first.
    // Lifecycle ONLY: allocates resources/tables/immutable command lists.
    Result initialize(ID3D11Device*, ID3D11DeviceContext*, const ShaderSet&) noexcept;
    Result begin(const Pulse&) noexcept;
    // Ordered contiguous tiles <=2048. Validates entire tile before one upload.
    // Original pulse metadata must match exactly; copies cannot renew age.
    Result append(const Pulse&, unsigned first, std::span<const Scatterer>) noexcept;
    Result seal(const Pulse&) noexcept;
    // One DONOTFLUSH query poll, then <=one prepare OR <=8 row draws OR one form.
    // Caller supplies current owner epoch/identity and cancels on other invalidity.
    Result tick(std::uint64_t epoch, const Sar::Identity& current) noexcept;
    Result acquire(Lease&) noexcept;
    bool current(const Lease&) const noexcept;
    // Call after queuing all consumer GPU reads on the SAME immediate context.
    // Revoked leases still require release; their output cannot be recycled early.
    Result release(const Lease&) noexcept;
    void cancel() noexcept;
    // Nonblocking. Returns pending/busy until GPU/consumer retirement completes.
    Result shutdown() noexcept;
    // Only succeeds after GetDeviceRemovedReason proves device loss.
    Result abandon_lost_device() noexcept;
    Status status() const noexcept;
private:
    template<class T> using Com = Microsoft::WRL::ComPtr<T>;
    struct Control {
        unsigned bins = SarGpuProfiles::bins, frequencies = SarGpuProfiles::frequencies, count{}, pad{};
        std::array<double, 4> ray{}, waveform{};
    };
    static_assert(sizeof(Control) == 80);
    Result resources(const ShaderSet&) noexcept;
    Result surfaces() noexcept;
    Result tables() noexcept;
    Result lists() noexcept;
    Result record_prepare() noexcept;
    Result record_row(unsigned) noexcept;
    Result record_form() noexcept;
    Result poll() noexcept;
    Result issue() noexcept;
    void fence() noexcept;
    void make_idle() noexcept;
    void clear() noexcept;
    bool owns(const Lease&) const noexcept;
    Control control() const noexcept;
    Com<ID3D11Device> device_;
    Com<ID3D11DeviceContext> immediate_, deferred_;
    Com<ID3D11ComputeShader> prepare_shader_, form_shader_;
    Com<ID3D11VertexShader> vertex_shader_;
    Com<ID3D11PixelShader> pixel_shader_;
    Com<ID3D11Buffer> input_, constants_, prepared_;
    Com<ID3D11ShaderResourceView> input_view_, prepared_view_, kernel_, coefficients_, twiddle_;
    Com<ID3D11UnorderedAccessView> prepared_output_, output_write_;
    Com<ID3D11Texture2D> partial_, output_;
    Com<ID3D11RenderTargetView> partial_target_;
    Com<ID3D11ShaderResourceView> partial_view_, output_view_;
    Com<ID3D11RasterizerState> raster_;
    Com<ID3D11BlendState> blend_;
    Com<ID3D11CommandList> prepare_list_, form_list_;
    std::array<Com<ID3D11CommandList>, rows> row_lists_{};
    std::array<Com<ID3D11Buffer>, rows> row_constants_{};
    Com<ID3D11Query> event_;
    Pulse pulse_{};
    Stage stage_{Stage::unavailable};
    unsigned uploaded_{}, row_{};
    std::uint64_t last_epoch_{}, last_grant_{}, next_lease_{}, lease_token_{};
    bool in_flight_{}, dirty_upload_{}, cancelled_{}, revoked_{};
};
}
