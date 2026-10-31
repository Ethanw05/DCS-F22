// GPL-3.0-or-later. Standalone real-D3D11 lifecycle and CPU-oracle validator.
#include "ProbeRuntime.h"
#include "../../EFM/source/SarGpuProfiles.h"
#ifdef F22_SAR_PACKAGED_SHADERS
#include "../../EFM/source/SarGpuShaders.h"
#endif
#include <d3d11sdklayers.h>
#include <chrono>
#include <cstdio>
#include <filesystem>
#include <limits>
#include <memory>
#include <numbers>

namespace {
using namespace SarProbe;
namespace G = SarGpuProfiles;
ComPtr<ID3D11InfoQueue> debug_device(Device& gpu) {
    ComPtr<ID3D11Device> device;
    ComPtr<ID3D11DeviceContext> context;
    const D3D_FEATURE_LEVEL requested = D3D_FEATURE_LEVEL_11_0;
    D3D_FEATURE_LEVEL obtained{};
    const HRESULT result = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr,
        D3D11_CREATE_DEVICE_DEBUG, &requested, 1, D3D11_SDK_VERSION, &device, &obtained, &context);
    ComPtr<ID3D11InfoQueue> queue;
    if (SUCCEEDED(result)) {
        gpu.context = context; gpu.device = device;
        check(device.As(&queue), "Debug information queue");
    }
    std::printf("{\"debug_layer\":%s}\n", queue ? "true" : "false");
    return queue;
}
void debug_messages(ID3D11InfoQueue* queue) {
    if (!queue) return;
    const auto count = queue->GetNumStoredMessagesAllowedByRetrievalFilter();
    unsigned errors = 0, warnings = 0;
    for (UINT64 i = 0; i < count; ++i) {
        SIZE_T size{};
        check(queue->GetMessage(i, nullptr, &size), "Debug message size");
        std::vector<std::byte> storage(size);
        auto* message = reinterpret_cast<D3D11_MESSAGE*>(storage.data());
        check(queue->GetMessage(i, message, &size), "Debug message");
        if (message->Severity <= D3D11_MESSAGE_SEVERITY_ERROR) ++errors;
        if (message->Severity == D3D11_MESSAGE_SEVERITY_WARNING) ++warnings;
        if (message->Severity <= D3D11_MESSAGE_SEVERITY_WARNING)
            std::fprintf(stderr, "%s\n", message->pDescription);
    }
    std::printf("{\"d3d11_errors\":%u,\"d3d11_warnings\":%u}\n", errors, warnings);
    require(errors == 0 && warnings == 0, "D3D11 debug validation");
}
struct Shaders {
    std::array<ComPtr<ID3DBlob>, 4> code;
    G::ShaderSet view() const {
#ifdef F22_SAR_PACKAGED_SHADERS
        return G::compiled_shaders();
#else
        std::array<std::span<const std::byte>, 4> spans;
        for (unsigned i = 0; i < 4; ++i)
            spans[i] = {static_cast<const std::byte*>(code[i]->GetBufferPointer()), code[i]->GetBufferSize()};
        return {spans[0], spans[1], spans[2], spans[3]};
#endif
    }
};
Shaders compile(const wchar_t* path) {
    Shaders shaders;
#ifdef F22_SAR_PACKAGED_SHADERS
    (void)path;
#else
    const char* entries[]{"prepare", "vs", "ps", "form"};
    const char* profiles[]{"cs_5_0", "vs_5_0", "ps_5_0", "cs_5_0"};
    const D3D_SHADER_MACRO defines[]{{"FORM_PROFILE", "1"}, {nullptr, nullptr}};
    for (unsigned i = 0; i < 4; ++i) {
        ComPtr<ID3DBlob> errors;
        const HRESULT result = D3DCompileFromFile(path, i == 3 ? defines : nullptr, nullptr,
            entries[i], profiles[i], D3DCOMPILE_OPTIMIZATION_LEVEL3 | D3DCOMPILE_IEEE_STRICTNESS
                | D3DCOMPILE_WARNINGS_ARE_ERRORS, 0, &shaders.code[i], &errors);
        if (errors) std::fprintf(stderr, "%s\n", static_cast<const char*>(errors->GetBufferPointer()));
        check(result, "Compile production shader");
    }
#endif
    return shaders;
}
G::Pulse pulse(unsigned count, std::uint64_t token) {
    G::Pulse p;
    p.identity = {1, 2, 3, 4, 5}; p.epoch = 7; p.grant_token = token; p.scene_token = token + 100;
    p.sample_time = p.geometry_time = p.visibility_time = 100.0005;
    p.illumination_completed = p.coverage_known = true;
    p.reference = {9e6, 0, 9e6 + 9000}; p.physical_phase_centre = {9e6, 1800, 9e6};
    p.reference_range = std::hypot(1800., 9000.);
    p.first_frequency = 8e9 - 48e6; p.frequency_step = 96e6 / 255;
    p.scatterer_count = count;
    return p;
}
std::vector<G::Scatterer> scene(unsigned count) {
    std::vector<G::Scatterer> values(count);
    std::uint32_t random = 0x12345678u;
    const auto sample = [&random]() {
        random = random * 1664525u + 1013904223u;
        return static_cast<float>(random >> 8) / 16777216.f;
    };
    for (auto& s : values) {
        s.position = {(sample() - .5f) * 256, (sample() - .5f) * 2, (sample() - .5f) * 256, 0};
        const float phase = sample() * 2 * std::numbers::pi_v<float>;
        const float amplitude = 1 / std::sqrt(static_cast<float>(count));
        s.voltage = {amplitude * std::cos(phase), amplitude * std::sin(phase), 0, 0};
    }
    if (count == 1) values[0] = {{.1f, -.03f, .37f, 0}, {1, 0, 0, 0}};
    return values;
}
void drain(Sar::Core& core, const Sar::Context& context) {
    for (unsigned i = 0; i < 1000000 && core.progress().pending; ++i)
        require(core.step(context, Sar::max_work) > 0, "CPU oracle stalled");
    require(core.progress().pending == 0, "CPU oracle iteration bound");
}
std::vector<Pixel> oracle(const G::Pulse& p, const std::vector<G::Scatterer>& values) {
    Sar::Config c;
    c.identity = p.identity; c.start_time = 100; c.maximum_gap = .1;
    c.width = c.height = c.pulses = 1; c.frequencies = G::frequencies; c.bins = G::bins;
    c.reference = c.origin = p.reference; c.reference_range = p.reference_range;
    c.first_frequency = p.first_frequency; c.frequency_step = p.frequency_step;
    Sar::Grant g;
    g.identity = p.identity; g.token = 1; g.illumination_completed = true;
    g.start_time = 100; g.sample_time = p.sample_time; g.end_time = 100.001;
    g.actual_position = g.navigation_position = p.physical_phase_centre;
    const Sar::Context context{p.identity, g.end_time, true, true};
    auto core = std::make_unique<Sar::Core>();
    require(core->begin(c, context), "CPU oracle begin");
    const unsigned count = std::max(1u, static_cast<unsigned>((values.size() + 255) / 256));
    const Sar::TiledScene header{p.identity, 1, 123, count, p.kind, p.geometry_time, p.visibility_time, true};
    require(core->begin_pulse(g, header, context), "CPU oracle pulse");
    std::array<Sar::Scatterer, 256> tile;
    for (unsigned n = 0; n < count; ++n) {
        const auto start = static_cast<std::size_t>(n) * 256;
        const auto length = std::min<std::size_t>(256, values.size() - start);
        for (std::size_t i = 0; i < length; ++i) {
            for (unsigned axis = 0; axis < 3; ++axis) tile[i].position[axis] = p.reference[axis] + values[start + i].position[axis];
            tile[i].amplitude = {values[start + i].voltage[0], values[start + i].voltage[1]};
        }
        require(core->submit_tile({header, n, true, {tile.data(), length}}, context), "CPU oracle tile");
        drain(*core, context);
    }
    require(core->finish_pulse(header, context), "CPU oracle finalize");
    drain(*core, context);
    std::vector<Pixel> result;
    for (const auto value : core->profile(0)) result.push_back(static_cast<Pixel>(value));
    return result;
}
double upload(G::Engine& engine, const G::Pulse& p, const std::vector<G::Scatterer>& values) {
    double maximum = 0;
    require(engine.begin(p) == G::Result::ok, "Engine begin");
    for (unsigned first = 0; first < values.size(); first += G::tile_capacity) {
        const auto count = std::min<std::size_t>(G::tile_capacity, values.size() - first);
        const auto start = std::chrono::steady_clock::now();
        require(engine.append(p, first, {values.data() + first, count}) == G::Result::ok, "Ordered upload");
        maximum = std::max(maximum, std::chrono::duration<double, std::micro>(std::chrono::steady_clock::now() - start).count());
    }
    require(engine.seal(p) == G::Result::ok, "Engine seal");
    return maximum;
}
struct Timing { double maximum_tick_us{}; unsigned issued{}, polls{}; };
Timing until(Device& gpu, G::Engine& engine, const G::Pulse& p, G::Stage stage, bool complete = true) {
    Timing timing;
    for (unsigned i = 0; i < 15000; ++i) {
        const auto before = engine.status();
        if (before.stage == stage && (!complete || !before.in_flight)) return timing;
        const auto start = std::chrono::steady_clock::now();
        const auto result = engine.tick(p.epoch, p.identity);
        const double elapsed = std::chrono::duration<double, std::micro>(std::chrono::steady_clock::now() - start).count();
        require(result != G::Result::device_error, "Engine GPU failure");
        const auto after = engine.status();
        require(after.next_row - before.next_row <= G::rows_per_tick || after.stage == G::Stage::idle, "Row budget");
        timing.maximum_tick_us = std::max(timing.maximum_tick_us, elapsed);
        if (before.stage != after.stage || before.next_row != after.next_row) ++timing.issued;
        ++timing.polls;
        gpu.context->Flush(); // Validator drives a headless device; ENGINE NEVER FLUSHES.
        Sleep(1);
    }
    throw std::runtime_error("Headless validator exceeded 15-second completion bound");
}
std::vector<Pixel> readback(Device& gpu, const G::Lease& lease) {
    D3D11_TEXTURE2D_DESC desc{};
    lease.texture->GetDesc(&desc);
    desc.Usage = D3D11_USAGE_STAGING; desc.BindFlags = 0; desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    ComPtr<ID3D11Texture2D> staging;
    check(gpu.device->CreateTexture2D(&desc, nullptr, &staging), "Validation staging");
    ComPtr<ID3D11Predicate> predicate;
    BOOL condition{};
    gpu.context->GetPredication(&predicate, &condition);
    gpu.context->SetPredication(nullptr, FALSE);
    gpu.context->CopyResource(staging.Get(), lease.texture);
    gpu.context->SetPredication(predicate.Get(), condition);
    D3D11_MAPPED_SUBRESOURCE mapped{};
    check(gpu.context->Map(staging.Get(), 0, D3D11_MAP_READ, 0, &mapped), "Validation-only blocking Map");
    std::vector<Pixel> result(G::bins);
    std::memcpy(result.data(), mapped.pData, G::bins * sizeof(Pixel));
    gpu.context->Unmap(staging.Get(), 0);
    return result;
}
void numerical(Device& gpu, G::Engine& engine, G::Pulse p, const std::vector<G::Scatterer>& values) {
    const auto gold = oracle(p, values);
    const double upload_us = upload(engine, p, values);
    const auto timing = until(gpu, engine, p, G::Stage::ready);
    G::Lease lease;
    require(engine.acquire(lease) == G::Result::ok && engine.current(lease), "Acquire completed immutable output");
    require(lease.source == p, "Original physical/source metadata retained");
    const auto quality = compare(readback(gpu, lease), gold);
    std::printf("{\"count\":%u,\"token\":%llu,\"ser_db\":%.9g,\"max_error\":%.9g,\"max_cpu_tick_us\":%.9g,\"max_cpu_tile_us\":%.9g,\"issued_stages\":%u,\"polls\":%u}\n",
        p.scatterer_count, static_cast<unsigned long long>(p.grant_token), quality.ser, quality.maximum,
        timing.maximum_tick_us, upload_us, timing.issued, timing.polls);
    if (quality.ser < 100) {
        ComPtr<ID3D11InfoQueue> queue;
        if (SUCCEEDED(gpu.device.As(&queue))) debug_messages(queue.Get());
    }
    require(quality.ser >= 100 && quality.maximum < 1e-4, "Production profile numerical gate");
    require(engine.release(lease) == G::Result::pending, "Consumer retirement fence");
    until(gpu, engine, p, G::Stage::idle);
    require(!engine.current(lease) && engine.release(lease) == G::Result::stale, "Retired lease rejected");
}
void invalid_inputs(G::Engine& engine) {
    auto p = pulse(1, 1);
    require(engine.begin({}) == G::Result::invalid, "Missing provenance rejected");
    p.sample_time = std::numeric_limits<double>::quiet_NaN();
    require(!G::valid_pulse(p), "Nonfinite observation rejected");
    p = pulse(1, 1); p.frequency_step = 0;
    require(!G::valid_pulse(p), "Invalid waveform rejected");
    p = pulse(1, 1);
    require(engine.begin(p) == G::Result::ok, "Validation loading");
    require(engine.seal(p) == G::Result::invalid, "Missing tile rejected");
    auto values = scene(1);
    require(engine.append(p, 1, values) == G::Result::invalid, "Out-of-order tile rejected");
    auto altered = p; altered.visibility_time -= .01;
    require(engine.append(altered, 0, values) == G::Result::stale, "Changed frozen metadata rejected");
    values[0].position[0] = std::numeric_limits<float>::infinity();
    require(engine.append(p, 0, values) == G::Result::invalid, "Nonfinite scatterer rejected");
    values = scene(1); values[0].position[2] = 8192;
    require(engine.append(p, 0, values) == G::Result::invalid, "Out-of-period scatterer rejected");
    require(engine.status().uploaded == 0, "Invalid tile did not advance or upload");
    engine.cancel();
    require(engine.status().stage == G::Stage::idle, "No-work cancellation immediate");
    require(engine.begin(p) == G::Result::stale, "Cancelled RF token cannot replay");
}
void cancel_at(Device& gpu, G::Engine& engine, const G::Pulse& p, G::Stage stage) {
    upload(engine, p, scene(p.scatterer_count));
    if (stage != G::Stage::prepare) until(gpu, engine, p, stage, false);
    engine.cancel();
    require(engine.status().stage == G::Stage::retiring, "Issued resources retained on cancellation");
    require(engine.begin(pulse(1, p.grant_token + 1)) == G::Result::busy, "No early resource reuse");
    until(gpu, engine, p, G::Stage::idle);
    G::Lease none;
    require(engine.acquire(none) == G::Result::pending, "Cancelled work never publishes");
}
void lease_cancellation(Device& gpu, G::Engine& engine, const G::Pulse& p) {
    upload(engine, p, scene(p.scatterer_count));
    until(gpu, engine, p, G::Stage::ready);
    G::Lease lease;
    require(engine.acquire(lease) == G::Result::ok, "Cancellation lease acquire");
    auto changed = p.identity; ++changed.clock;
    require(engine.tick(p.epoch, changed) == G::Result::stale, "Source generation invalidates lease");
    require(!engine.current(lease), "Revoked lease not current");
    require(engine.shutdown() == G::Result::busy, "Unreleased consumer keeps resources");
    auto fabricated = lease; ++fabricated.source.scene_token;
    require(engine.release(fabricated) == G::Result::stale, "Fabricated lease rejected");
    require(engine.release(lease) == G::Result::pending, "Revoked consumer still retires");
    until(gpu, engine, p, G::Stage::idle);
}
struct HostState {
    ComPtr<ID3D11Buffer> constants;
    ComPtr<ID3D11RasterizerState> raster;
    ComPtr<ID3D11BlendState> blend;
    ComPtr<ID3D11DepthStencilState> depth;
    ComPtr<ID3D11VertexShader> vertex;
    ComPtr<ID3D11PixelShader> pixel;
    ComPtr<ID3D11ComputeShader> compute;
    ComPtr<ID3D11Predicate> predicate;
    Surface surface;
    Surface input_surface;
    explicit HostState(Device& gpu, const Shaders& shaders) : surface(gpu, 8, 8), input_surface(gpu, 8, 8) {
        D3D11_BUFFER_DESC buffer{}; buffer.ByteWidth = 96; buffer.BindFlags = D3D11_BIND_CONSTANT_BUFFER;
        check(gpu.device->CreateBuffer(&buffer, nullptr, &constants), "Host constants");
        D3D11_RASTERIZER_DESC r{}; r.FillMode = D3D11_FILL_WIREFRAME; r.CullMode = D3D11_CULL_BACK; r.ScissorEnable = TRUE;
        check(gpu.device->CreateRasterizerState(&r, &raster), "Host rasterizer");
        D3D11_BLEND_DESC b{}; b.RenderTarget[0].RenderTargetWriteMask = D3D11_COLOR_WRITE_ENABLE_ALL;
        check(gpu.device->CreateBlendState(&b, &blend), "Host blend");
        D3D11_DEPTH_STENCIL_DESC d{}; d.DepthEnable = TRUE; d.DepthWriteMask = D3D11_DEPTH_WRITE_MASK_ALL; d.DepthFunc = D3D11_COMPARISON_GREATER;
        check(gpu.device->CreateDepthStencilState(&d, &depth), "Host depth");
        const auto v = shaders.view();
        check(gpu.device->CreateVertexShader(v.vertex.data(), v.vertex.size(), nullptr, &vertex), "Host VS");
        check(gpu.device->CreatePixelShader(v.pixel.data(), v.pixel.size(), nullptr, &pixel), "Host PS");
        check(gpu.device->CreateComputeShader(v.prepare.data(), v.prepare.size(), nullptr, &compute), "Host CS");
        const D3D11_QUERY_DESC q{D3D11_QUERY_OCCLUSION_PREDICATE, 0};
        check(gpu.device->CreatePredicate(&q, &predicate), "Host predicate");
        gpu.context->Begin(predicate.Get());
        gpu.context->End(predicate.Get());
    }
    void bind(Device& gpu) {
        auto* c = gpu.context.Get();
        auto* b = constants.Get(); auto* s = input_surface.srv.Get(); auto* u = surface.uav.Get();
        c->VSSetShader(vertex.Get(), nullptr, 0); c->PSSetShader(pixel.Get(), nullptr, 0); c->CSSetShader(compute.Get(), nullptr, 0);
        c->VSSetConstantBuffers(0, 1, &b); c->PSSetConstantBuffers(0, 1, &b); c->CSSetConstantBuffers(0, 1, &b);
        c->VSSetShaderResources(0, 1, &s); c->PSSetShaderResources(1, 1, &s);
        c->CSSetUnorderedAccessViews(3, 1, &u, nullptr);
        c->RSSetState(raster.Get());
        const D3D11_VIEWPORT viewport{3, 4, 123, 234, .2f, .8f}; c->RSSetViewports(1, &viewport);
        const D3D11_RECT rect{1, 2, 31, 42}; c->RSSetScissorRects(1, &rect);
        const float factors[]{.1f, .2f, .3f, .4f}; c->OMSetBlendState(blend.Get(), factors, 0x13579);
        c->OMSetDepthStencilState(depth.Get(), 19);
        c->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_LINELIST);
        c->SetPredication(predicate.Get(), FALSE);
    }
    void verify(Device& gpu) const {
        auto* c = gpu.context.Get();
        ComPtr<ID3D11VertexShader> vs; ComPtr<ID3D11PixelShader> ps; ComPtr<ID3D11ComputeShader> cs;
        c->VSGetShader(&vs, nullptr, nullptr); c->PSGetShader(&ps, nullptr, nullptr); c->CSGetShader(&cs, nullptr, nullptr);
        require(vs == vertex && ps == pixel && cs == compute, "Host shader state preserved");
        ComPtr<ID3D11Buffer> vb, pb, cb;
        c->VSGetConstantBuffers(0, 1, &vb); c->PSGetConstantBuffers(0, 1, &pb); c->CSGetConstantBuffers(0, 1, &cb);
        require(vb == constants && pb == constants && cb == constants, "Host constants preserved");
        ComPtr<ID3D11ShaderResourceView> vresource, presource;
        c->VSGetShaderResources(0, 1, &vresource); c->PSGetShaderResources(1, 1, &presource);
        require(vresource == input_surface.srv && presource == input_surface.srv, "Host input resources preserved");
        ComPtr<ID3D11UnorderedAccessView> u; c->CSGetUnorderedAccessViews(3, 1, &u);
        require(u == surface.uav, "Host UAV preserved");
        ComPtr<ID3D11RasterizerState> rs; c->RSGetState(&rs); require(rs == raster, "Host rasterizer preserved");
        UINT count = 1; D3D11_VIEWPORT viewport{}; c->RSGetViewports(&count, &viewport);
        require(count == 1 && viewport.TopLeftX == 3 && viewport.Width == 123 && viewport.MinDepth == .2f, "Host viewport preserved");
        D3D11_RECT rect{}; count = 1; c->RSGetScissorRects(&count, &rect); require(rect.left == 1 && rect.bottom == 42, "Host scissor preserved");
        ComPtr<ID3D11BlendState> bs; float factors[4]{}; UINT mask{}; c->OMGetBlendState(&bs, factors, &mask);
        require(bs == blend && factors[2] == .3f && mask == 0x13579, "Host blend preserved");
        ComPtr<ID3D11DepthStencilState> ds; UINT reference{}; c->OMGetDepthStencilState(&ds, &reference);
        require(ds == depth && reference == 19, "Host depth preserved");
        D3D11_PRIMITIVE_TOPOLOGY topology{}; c->IAGetPrimitiveTopology(&topology);
        require(topology == D3D11_PRIMITIVE_TOPOLOGY_LINELIST, "Host topology preserved");
        ComPtr<ID3D11Predicate> pred; BOOL condition{}; c->GetPredication(&pred, &condition);
        require(pred == predicate && condition == FALSE, "Host predication preserved");
    }
};
void lifecycle(Device& gpu, G::Engine& engine) {
    invalid_inputs(engine);
    cancel_at(gpu, engine, pulse(2049, 2), G::Stage::prepare);
    cancel_at(gpu, engine, pulse(2049, 3), G::Stage::spreading);
    cancel_at(gpu, engine, pulse(2049, 4), G::Stage::form);
    cancel_at(gpu, engine, pulse(2049, 5), G::Stage::ready);
    lease_cancellation(gpu, engine, pulse(1, 6));
    require(engine.abandon_lost_device() == G::Result::invalid, "Healthy device cannot bypass retirement");
    std::puts("{\"lifecycle\":\"ordered input, provenance, replay, every stage cancellation, revoked lease retirement passed\"}");
}
void numerical_cases(Device& gpu, G::Engine& engine) {
    std::uint64_t token = 10;
    for (unsigned count : {0u, 1u, 2u, 2049u, 65536u, G::capacity}) numerical(gpu, engine, pulse(count, token++), scene(count));
    auto moved = pulse(256, token++); moved.physical_phase_centre[0] += 17.5;
    numerical(gpu, engine, moved, scene(256));
    auto cancel = scene(2); cancel[1] = cancel[0];
    cancel[1].voltage[0] *= -1; cancel[1].voltage[1] *= -1;
    numerical(gpu, engine, pulse(2, token++), cancel);
}
}
int main(int argc, char** argv) {
    try {
        require(argc == 2, "Usage: profile-engine.exe SarRangeProfiles.hlsl");
        Device gpu;
        const auto debug = debug_device(gpu);
        const auto shaders = compile(std::filesystem::path(argv[1]).c_str());
        G::Engine engine;
        require(engine.initialize(nullptr, gpu.context.Get(), shaders.view()) == G::Result::invalid, "Invalid lifecycle inputs");
        require(engine.initialize(gpu.device.Get(), gpu.context.Get(), shaders.view()) == G::Result::ok, "Engine initialize");
        HostState host(gpu, shaders); host.bind(gpu);
        lifecycle(gpu, engine); host.verify(gpu);
        numerical_cases(gpu, engine); host.verify(gpu);
        require(engine.shutdown() == G::Result::ok, "Retired shutdown");
        require(engine.shutdown() == G::Result::ok, "Idempotent shutdown");
        require(engine.initialize(gpu.device.Get(), gpu.context.Get(), shaders.view()) == G::Result::ok, "Lifecycle reinitialize");
        require(engine.begin(pulse(1, 10)) == G::Result::stale, "Replay watermark survives reinitialize");
        require(engine.shutdown() == G::Result::ok, "Reinitialized shutdown");
        debug_messages(debug.Get());
        std::printf("{\"adapter\":\"%s\",\"host_state\":\"preserved\",\"status\":\"passed\"}\n", gpu.name.c_str());
        return 0;
    } catch (const std::exception& e) { std::fprintf(stderr, "ERROR: %s\n", e.what()); return 1; }
}
