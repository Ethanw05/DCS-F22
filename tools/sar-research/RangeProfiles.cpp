// GPL-3.0-or-later. Standalone D3D11 experiment; never loaded by DCS.
#include "ProbeRuntime.h"
#include "../../EFM/source/SarCore.h"
#include <chrono>
#include <cstdio>
#include <filesystem>
#include <memory>
#include <numbers>

namespace {
using namespace SarProbe;
constexpr unsigned bins = 1024, frequencies = 256, capacity = 512 * 512;
constexpr unsigned batch_capacity = 2048, iterations = 3;
struct Scatterer { std::array<float, 4> position{}, amplitude{}; };
static_assert(sizeof(Scatterer) == 32);
struct Control {
    unsigned bins = ::bins, frequencies = ::frequencies, count{}, support{};
    std::array<double, 4> ray{}, waveform{};
    unsigned taper{}, first{}, lookup{}, padding1{};
};
static_assert(sizeof(Control) == 96 && offsetof(Control, ray) == 16);
struct Pipeline {
    ComPtr<ID3D11VertexShader> vertex;
    ComPtr<ID3D11PixelShader> pixel;
    ComPtr<ID3D11ComputeShader> prepare, form;
    ComPtr<ID3D11Buffer> constants;
    ComPtr<ID3D11BlendState> blend;
    ComPtr<ID3D11RasterizerState> rasterizer;
    ComPtr<ID3D11Texture2D> texture, staging, formed, partial;
    ComPtr<ID3D11RenderTargetView> target, partial_target;
    std::array<ComPtr<ID3D11ShaderResourceView>, 3> kernels;
    std::array<ComPtr<ID3D11ShaderResourceView>, 2> deconvolution;
    ComPtr<ID3D11ShaderResourceView> gridded, prepared, twiddle;
    ComPtr<ID3D11UnorderedAccessView> prepared_output, formed_output;
    UINT support{};
};
Sar::Complex response(double delta) {
    if (std::abs(delta) < 1e-10) return {1,0};
    const double angle = std::numbers::pi * delta / bins;
    const double amplitude = std::sin(frequencies * angle) / (frequencies * std::sin(angle));
    const double phase = (frequencies - 1) * angle;
    return amplitude * Sar::Complex(std::cos(phase), std::sin(phase));
}
void lookup_tables(Device& gpu, Pipeline& pipeline) {
    constexpr unsigned count = bins * 128 + 2;
    std::vector<Pixel> values(count);
    for (unsigned taper = 0; taper < 2; ++taper) {
        for (unsigned i = 0; i < count; ++i) {
            const double delta = static_cast<double>(std::min(i, count - 2)) / 128 - bins / 2;
            Sar::Complex kernel = response(delta);
            if (taper) {
                const double shift = static_cast<double>(bins) / (frequencies - 1);
                kernel = (static_cast<double>(frequencies) / (frequencies - 1))
                    * (kernel - .5 * response(delta + shift) - .5 * response(delta - shift));
            }
            values[i] = static_cast<Pixel>(kernel);
        }
        pipeline.kernels[taper] = buffer(gpu, values);
    }
}
void gridding_tables(Device& gpu, Pipeline& pipeline) {
    constexpr double beta = 16, width = 6;
    const double normalization = std::cyl_bessel_i(0., beta);
    std::vector<Pixel> values(6 * 2048 + 2);
    for (unsigned i = 0; i < values.size(); ++i) {
        const double delta = static_cast<double>(std::min(i, 6u * 2048)) / 2048 - 3;
        const double argument = beta * std::sqrt(std::max(0., 1 - delta * delta / 9));
        values[i] = {static_cast<float>(std::cyl_bessel_i(0., argument) / normalization), 0};
    }
    pipeline.kernels[2] = buffer(gpu, values);
    std::vector<float> weights(bins);
    for (unsigned taper = 0; taper < 2; ++taper) {
        for (unsigned i = 0; i < bins; ++i) {
            const int frequency = i < bins / 2 ? static_cast<int>(i) : static_cast<int>(i) - static_cast<int>(bins);
            const int channel = frequency + static_cast<int>(frequencies / 2);
            weights[i] = 0;
            if (channel < 0 || channel >= static_cast<int>(frequencies)) continue;
            const double argument = std::numbers::pi * width * frequency / bins;
            const double root = std::sqrt(beta * beta - argument * argument);
            const double transform = width * std::sinh(root) / (normalization * root);
            const double window = taper ? .5 - .5 * std::cos(2 * std::numbers::pi * channel / (frequencies - 1)) : 1;
            const double sum = taper ? (frequencies - 1) * .5 : frequencies;
            weights[i] = static_cast<float>(window / (sum * transform));
        }
        pipeline.deconvolution[taper] = buffer(gpu, weights);
    }
    std::vector<Pixel> phases(bins / 2);
    for (unsigned i = 0; i < phases.size(); ++i) {
        const double phase = -2 * std::numbers::pi * i / bins;
        phases[i] = {static_cast<float>(std::cos(phase)), static_cast<float>(std::sin(phase))};
    }
    pipeline.twiddle = buffer(gpu, phases);
}
ComPtr<ID3DBlob> compile(const wchar_t* path, const char* entry, const char* profile) {
    ComPtr<ID3DBlob> bytecode, errors;
    const D3D_SHADER_MACRO macros[]{{"FORM_PROFILE", "1"}, {nullptr, nullptr}};
    const auto status = D3DCompileFromFile(path, std::strcmp(entry,"form") == 0 ? macros : nullptr,
        nullptr, entry, profile, D3DCOMPILE_OPTIMIZATION_LEVEL3 | D3DCOMPILE_IEEE_STRICTNESS
            | D3DCOMPILE_WARNINGS_ARE_ERRORS, 0, &bytecode, &errors);
    if (errors) std::fprintf(stderr, "%s\n", static_cast<const char*>(errors->GetBufferPointer()));
    check(status, "Compile profile shader");
    return bytecode;
}
void shaders(Device& gpu, Pipeline& pipeline, const wchar_t* path) {
    const auto vs = compile(path, "vs", "vs_5_0");
    const auto ps = compile(path, "ps", "ps_5_0");
    const auto prepare = compile(path, "prepare", "cs_5_0");
    const auto form = compile(path, "form", "cs_5_0");
    check(gpu.device->CreateVertexShader(vs->GetBufferPointer(), vs->GetBufferSize(), nullptr,
        &pipeline.vertex), "Create vertex shader");
    check(gpu.device->CreatePixelShader(ps->GetBufferPointer(), ps->GetBufferSize(), nullptr,
        &pipeline.pixel), "Create pixel shader");
    check(gpu.device->CreateComputeShader(prepare->GetBufferPointer(), prepare->GetBufferSize(), nullptr,
        &pipeline.prepare), "Create preparation shader");
    check(gpu.device->CreateComputeShader(form->GetBufferPointer(), form->GetBufferSize(), nullptr,
        &pipeline.form), "Create formation shader");
    D3D11_BUFFER_DESC buffer{};
    buffer.ByteWidth = sizeof(Control);
    buffer.BindFlags = D3D11_BIND_CONSTANT_BUFFER;
    check(gpu.device->CreateBuffer(&buffer, nullptr, &pipeline.constants), "Create constants");
}
void states(Device& gpu, Pipeline& pipeline) {
    D3D11_BLEND_DESC blend{};
    auto& rt = blend.RenderTarget[0];
    rt.BlendEnable = TRUE;
    rt.SrcBlend = rt.DestBlend = rt.SrcBlendAlpha = rt.DestBlendAlpha = D3D11_BLEND_ONE;
    rt.BlendOp = rt.BlendOpAlpha = D3D11_BLEND_OP_ADD;
    rt.RenderTargetWriteMask = D3D11_COLOR_WRITE_ENABLE_RED | D3D11_COLOR_WRITE_ENABLE_GREEN;
    check(gpu.device->CreateBlendState(&blend, &pipeline.blend), "Create additive blend state");
    D3D11_RASTERIZER_DESC raster{};
    raster.FillMode = D3D11_FILL_SOLID;
    raster.CullMode = D3D11_CULL_NONE;
    raster.DepthClipEnable = TRUE;
    check(gpu.device->CreateRasterizerState(&raster, &pipeline.rasterizer), "Create rasterizer");
}
void surfaces(Device& gpu, Pipeline& pipeline) {
    check(gpu.device->CheckFormatSupport(DXGI_FORMAT_R32G32_FLOAT, &pipeline.support), "Format support");
    constexpr UINT needed = D3D11_FORMAT_SUPPORT_TEXTURE2D | D3D11_FORMAT_SUPPORT_RENDER_TARGET
        | D3D11_FORMAT_SUPPORT_BLENDABLE;
    require((pipeline.support & needed) == needed, "RG32F additive blending unsupported");
    D3D11_FEATURE_DATA_DOUBLES doubles{};
    check(gpu.device->CheckFeatureSupport(D3D11_FEATURE_DOUBLES, &doubles, sizeof(doubles)), "Double support");
    require(doubles.DoublePrecisionFloatShaderOps != 0, "Shader FP64 arithmetic unavailable");
    D3D11_TEXTURE2D_DESC desc{};
    desc.Width = bins; desc.Height = 1; desc.MipLevels = 1; desc.ArraySize = 1;
    desc.Format = DXGI_FORMAT_R32G32_FLOAT; desc.SampleDesc.Count = 1;
    desc.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
    check(gpu.device->CreateTexture2D(&desc, nullptr, &pipeline.texture), "Create profile texture");
    check(gpu.device->CreateRenderTargetView(pipeline.texture.Get(), nullptr, &pipeline.target), "Create RTV");
    desc.Height = capacity / batch_capacity;
    check(gpu.device->CreateTexture2D(&desc, nullptr, &pipeline.partial), "Create partial grid");
    check(gpu.device->CreateShaderResourceView(pipeline.partial.Get(), nullptr, &pipeline.gridded), "Create grid SRV");
    check(gpu.device->CreateRenderTargetView(pipeline.partial.Get(), nullptr, &pipeline.partial_target), "Create partial RTV");
    desc.Height = 1;
    desc.BindFlags = D3D11_BIND_UNORDERED_ACCESS;
    check(gpu.device->CreateTexture2D(&desc, nullptr, &pipeline.formed), "Create formed profile");
    check(gpu.device->CreateUnorderedAccessView(pipeline.formed.Get(), nullptr, &pipeline.formed_output), "Create formed UAV");
    desc.Usage = D3D11_USAGE_STAGING; desc.BindFlags = 0; desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    check(gpu.device->CreateTexture2D(&desc, nullptr, &pipeline.staging), "Create validator readback");
}
void preparation_buffer(Device& gpu, Pipeline& pipeline) {
    D3D11_BUFFER_DESC desc{};
    desc.ByteWidth = capacity * 16;
    desc.BindFlags = D3D11_BIND_SHADER_RESOURCE | D3D11_BIND_UNORDERED_ACCESS;
    desc.MiscFlags = D3D11_RESOURCE_MISC_BUFFER_STRUCTURED;
    desc.StructureByteStride = 16;
    ComPtr<ID3D11Buffer> output;
    check(gpu.device->CreateBuffer(&desc, nullptr, &output), "Create prepared response buffer");
    check(gpu.device->CreateShaderResourceView(output.Get(), nullptr, &pipeline.prepared), "Prepared SRV");
    check(gpu.device->CreateUnorderedAccessView(output.Get(), nullptr, &pipeline.prepared_output), "Prepared UAV");
}
void bind(Device& gpu, const Pipeline& pipeline, ID3D11ShaderResourceView* input) {
    auto* ctx = gpu.context.Get();
    ctx->IASetInputLayout(nullptr);
    ctx->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    ctx->VSSetShader(pipeline.vertex.Get(), nullptr, 0);
    ctx->PSSetShader(pipeline.pixel.Get(), nullptr, 0);
    ctx->GSSetShader(nullptr, nullptr, 0);
    ctx->VSSetShaderResources(0, 1, &input);
    ctx->CSSetShaderResources(0, 1, &input);
    auto* constants = pipeline.constants.Get();
    ctx->VSSetConstantBuffers(0, 1, &constants);
    ctx->PSSetConstantBuffers(0, 1, &constants);
    ctx->CSSetConstantBuffers(0, 1, &constants);
    auto* target = pipeline.target.Get();
    ctx->OMSetRenderTargets(1, &target, nullptr);
    ctx->OMSetBlendState(pipeline.blend.Get(), nullptr, 0xffffffffu);
    ctx->RSSetState(pipeline.rasterizer.Get());
    const D3D11_VIEWPORT viewport{0, 0, static_cast<float>(bins), 1, 0, 1};
    ctx->RSSetViewports(1, &viewport);
}
std::vector<Pixel> readback(Device& gpu, const Pipeline& pipeline, bool gridding) {
    gpu.context->CopyResource(pipeline.staging.Get(), gridding ? pipeline.formed.Get() : pipeline.texture.Get());
    D3D11_MAPPED_SUBRESOURCE mapped{};
    check(gpu.context->Map(pipeline.staging.Get(), 0, D3D11_MAP_READ, 0, &mapped), "Validator Map");
    std::vector<Pixel> result(bins);
    std::memcpy(result.data(), mapped.pData, bins * sizeof(Pixel));
    gpu.context->Unmap(pipeline.staging.Get(), 0);
    return result;
}
void prepare_points(Device& gpu, const Pipeline& pipeline, const Control& control) {
    ID3D11ShaderResourceView* empty{};
    gpu.context->VSSetShaderResources(5, 1, &empty);
    gpu.context->UpdateSubresource(pipeline.constants.Get(), 0, nullptr, &control, 0, 0);
    auto* output = pipeline.prepared_output.Get();
    gpu.context->CSSetUnorderedAccessViews(1, 1, &output, nullptr);
    gpu.context->CSSetShader(pipeline.prepare.Get(), nullptr, 0);
    gpu.context->Dispatch((control.count + 63) / 64, 1, 1);
    output = nullptr;
    gpu.context->CSSetUnorderedAccessViews(1, 1, &output, nullptr);
    auto* input = pipeline.prepared.Get();
    gpu.context->VSSetShaderResources(5, 1, &input);
}
void form_profile(Device& gpu, const Pipeline& pipeline, const Control& control) {
    gpu.context->OMSetRenderTargets(0, nullptr, nullptr);
    ID3D11ShaderResourceView* inputs[]{pipeline.gridded.Get(),
        pipeline.deconvolution[control.taper].Get(), pipeline.twiddle.Get()};
    gpu.context->CSSetShaderResources(2, 3, inputs);
    auto* output = pipeline.formed_output.Get();
    gpu.context->CSSetUnorderedAccessViews(0, 1, &output, nullptr);
    gpu.context->CSSetShader(pipeline.form.Get(), nullptr, 0);
    gpu.context->Dispatch(1, 1, 1);
    output = nullptr;
    gpu.context->CSSetUnorderedAccessViews(0, 1, &output, nullptr);
    ID3D11ShaderResourceView* empty[3]{};
    gpu.context->CSSetShaderResources(2, 3, empty);
}
struct Measurement { std::vector<Pixel> profile; double gpu_ms{}, max_batch_ms{}, cpu_issue_ms{}; };
Measurement measure(Device& gpu, const Pipeline& pipeline, Control control) {
    require(control.count > 0 && control.count <= capacity, "Scatterer capacity");
    const unsigned batches = (control.count + batch_capacity - 1) / batch_capacity;
    const bool gridding = control.lookup == 2;
    Clock clock(gpu, batches + (gridding ? 3 : 1));
    const float clear[4]{};
    auto* target = gridding ? pipeline.partial_target.Get() : pipeline.target.Get();
    gpu.context->OMSetRenderTargets(1, &target, nullptr);
    const D3D11_VIEWPORT viewport{0,0,static_cast<float>(bins),gridding ? 128.f : 1.f,0,1};
    gpu.context->RSSetViewports(1, &viewport);
    gpu.context->ClearRenderTargetView(target, clear);
    const auto cpu_start = std::chrono::steady_clock::now();
    clock.begin(gpu); clock.stamp(gpu, 0);
    if (gridding) { prepare_points(gpu, pipeline, control); clock.stamp(gpu, 1); }
    for (unsigned batch = 0; batch < batches; ++batch) {
        control.first = batch * batch_capacity;
        const auto count = std::min(batch_capacity, control.count - control.first);
        gpu.context->UpdateSubresource(pipeline.constants.Get(), 0, nullptr, &control, 0, 0);
        gpu.context->DrawInstanced(gridding ? 12 : 6, count, 0, 0);
        clock.stamp(gpu, batch + (gridding ? 2 : 1));
    }
    if (gridding) { form_profile(gpu, pipeline, control); clock.stamp(gpu, batches + 2); }
    clock.end(gpu);
    const auto cpu_end = std::chrono::steady_clock::now();
    Measurement result;
    result.profile = readback(gpu, pipeline, gridding); // Standalone only: intentionally waits for validation.
    const auto times = clock.collect(gpu);
    result.gpu_ms = times.back() - times.front();
    for (unsigned i = 1; i < times.size(); ++i)
        result.max_batch_ms = std::max(result.max_batch_ms, times[i] - times[i - 1]);
    result.cpu_issue_ms = std::chrono::duration<double, std::milli>(cpu_end - cpu_start).count();
    return result;
}
Sar::Config configuration(double translation) {
    Sar::Config c;
    c.identity = {1, 2, 3, 4, 5}; c.start_time = 100; c.maximum_gap = .1;
    c.width = 1; c.height = 1; c.pulses = 1; c.frequencies = frequencies; c.bins = bins;
    c.reference = {translation, 0, translation + 9000}; c.origin = c.reference;
    c.reference_range = std::hypot(1800., 9000.);
    c.first_frequency = 8e9 - 48e6; c.frequency_step = 96e6 / (frequencies - 1);
    return c;
}
Sar::Grant grant(const Sar::Config& c) {
    Sar::Grant g;
    g.identity = c.identity; g.token = 1; g.illumination_completed = true;
    g.start_time = 100; g.sample_time = 100.0005; g.end_time = 100.001;
    g.actual_position = {c.reference[0], c.reference[1] + 1800, c.reference[2] - 9000};
    g.navigation_position = g.actual_position;
    return g;
}
Control pulse_control(const Sar::Config& c, const Sar::Grant& g, unsigned count, unsigned support, bool taper) {
    Control value;
    value.count = count; value.support = support; value.taper = taper ? 1u : 0u;
    for (unsigned i = 0; i < 3; ++i) value.ray[i] = c.reference[i] - g.actual_position[i];
    value.ray[3] = std::hypot(value.ray[0], value.ray[1], value.ray[2]);
    value.waveform = {value.ray[3] - c.reference_range, c.first_frequency, c.frequency_step, Sar::light_speed};
    return value;
}
Control control(const Sar::Config& c, unsigned count, unsigned support, bool taper) {
    return pulse_control(c, grant(c), count, support, taper);
}
std::vector<Scatterer> scene(unsigned count, bool cancellation) {
    require(count > 0 && count <= capacity, "Scene capacity");
    std::vector<Scatterer> result(count);
    std::uint32_t random = 0x12345678u;
    const auto sample = [&random]() {
        random = random * 1664525u + 1013904223u;
        return static_cast<float>(random >> 8) / 16777216.f;
    };
    for (auto& s : result) {
        s.position = {(sample() - .5f) * 256, (sample() - .5f) * 2, (sample() - .5f) * 256, 0};
        const auto angle = sample() * 2.f * std::numbers::pi_v<float>;
        const auto amplitude = 1.f / std::sqrt(static_cast<float>(count));
        s.amplitude = {amplitude * std::cos(angle), amplitude * std::sin(angle), 0, 0};
    }
    if (count <= 2) result[0] = {{.1f, -.03f, .37f, 0}, {1, 0, 0, 0}};
    if (cancellation) { result[1] = result[0]; result[1].amplitude[0] = -1; }
    return result;
}
void drain(Sar::Core& core, const Sar::Context& current) {
    for (unsigned i = 0; i < 1000000 && core.progress().pending; ++i)
        require(core.step(current, Sar::max_work) > 0, "Core processing stalled");
    require(core.progress().pending == 0, "Core work capacity exceeded");
}
std::unique_ptr<Sar::Core> oracle(const Sar::Config& c, const std::vector<Scatterer>& input) {
    auto core = std::make_unique<Sar::Core>();
    const auto g = grant(c);
    const Sar::Context current{c.identity, g.end_time, true, true};
    require(core->begin(c, current), "Core collection begin");
    const auto tiles = static_cast<unsigned>((input.size() + Sar::max_scatterers - 1) / Sar::max_scatterers);
    const Sar::TiledScene header{c.identity, g.token, 123, tiles, c.scene_kind,
        g.sample_time, g.sample_time, true};
    require(core->begin_pulse(g, header, current), "Core frozen pulse begin");
    std::array<Sar::Scatterer, Sar::max_scatterers> tile{};
    for (unsigned n = 0; n < tiles; ++n) {
        const auto start = n * Sar::max_scatterers;
        const auto count = std::min(Sar::max_scatterers, input.size() - start);
        for (std::size_t i = 0; i < count; ++i) {
            for (unsigned axis = 0; axis < 3; ++axis)
                tile[i].position[axis] = c.reference[axis] + input[start + i].position[axis];
            tile[i].amplitude = {input[start + i].amplitude[0], input[start + i].amplitude[1]};
        }
        const Sar::SceneTile part{header, n, true, std::span<const Sar::Scatterer>(tile.data(), count)};
        require(core->submit_tile(part, current), "Core tile submit");
        drain(*core, current);
    }
    require(core->finish_pulse(header, current), "Core pulse finalize");
    drain(*core, current);
    require(core->progress().completed == 1, "Core compression incomplete");
    return core;
}
std::vector<Pixel> reference(const Sar::Core& core, bool taper) {
    std::vector<Pixel> result(bins);
    if (!taper) {
        const auto values = core.profile(0);
        require(values.size() == bins, "Core profile size");
        for (unsigned i = 0; i < bins; ++i) result[i] = static_cast<Pixel>(values[i]);
        return result;
    }
    const auto history = core.history(0);
    for (unsigned b = 0; b < bins; ++b) {
        Sar::Complex sum{};
        for (unsigned k = 0; k < frequencies; ++k) {
            const double weight = .5 - .5 * std::cos(2 * std::numbers::pi * k / (frequencies - 1));
            const double phase = 2 * std::numbers::pi * k * ((b + bins / 2) % bins) / bins;
            sum += weight * history[k] * Sar::Complex(std::cos(phase), std::sin(phase));
        }
        result[b] = static_cast<Pixel>(sum / ((frequencies - 1) * .5));
    }
    return result;
}
void experiment(Device& gpu, const Pipeline& pipeline, unsigned count, double translation,
                bool cancellation, unsigned support, bool taper, unsigned lookup, const std::vector<Scatterer>& input,
                const std::vector<Pixel>& gold) {
    auto srv = buffer(gpu, input);
    bind(gpu, pipeline, srv.Get());
    auto* kernel = pipeline.kernels[lookup == 2 ? 2 : taper ? 1 : 0].Get();
    gpu.context->PSSetShaderResources(1, 1, &kernel);
    std::vector<double> times, issue, worst;
    Measurement last;
    auto parameters = control(configuration(translation), count, support, taper);
    parameters.lookup = lookup;
    for (unsigned i = 0; i < iterations + 1; ++i) {
        last = measure(gpu, pipeline, parameters);
        if (i) { times.push_back(last.gpu_ms); issue.push_back(last.cpu_issue_ms); worst.push_back(last.max_batch_ms); }
    }
    for (unsigned i = 0; i < bins; ++i) {
        if (!std::isfinite(last.profile[i].real()) || !std::isfinite(last.profile[i].imag())
            || !std::isfinite(gold[i].real()) || !std::isfinite(gold[i].imag())) {
            std::fprintf(stderr, "Nonfinite count=%u bin=%u gpu=%g,%g gold=%g,%g\n", count, i,
                last.profile[i].real(), last.profile[i].imag(), gold[i].real(), gold[i].imag());
            break;
        }
    }
    const auto quality = compare(last.profile, gold);
    if (lookup == 2) require(quality.ser >= 100 && quality.maximum < 1e-4, "Gridding quality gate");
    std::printf("{\"count\":%u,\"translation_m\":%.0f,\"cancellation\":%s,\"support_bins\":%u,"
        "\"taper\":\"%s\",\"method\":%u,\"ser_db\":%.8g,\"max_error\":%.8g,\"gpu_median_ms\":%.8g,"
        "\"gpu_max_ms\":%.8g,\"max_gpu_stage_ms\":%.8g,\"cpu_issue_median_ms\":%.8g}\n",
        count, translation, cancellation ? "true" : "false", support, taper ? "hann" : "rectangular", lookup,
        quality.ser, quality.maximum, median(times), *std::max_element(times.begin(), times.end()),
        *std::max_element(worst.begin(), worst.end()), median(issue));
    std::fflush(stdout);
}
std::vector<Sar::Scatterer> world_scene(const Sar::Config& c, const std::vector<Scatterer>& input) {
    std::vector<Sar::Scatterer> result(input.size());
    for (std::size_t i = 0; i < input.size(); ++i) {
        for (unsigned axis = 0; axis < 3; ++axis)
            result[i].position[axis] = c.reference[axis] + input[i].position[axis];
        result[i].amplitude = {input[i].amplitude[0], input[i].amplitude[1]};
    }
    return result;
}
void focus(const Sar::Config& c, const Sar::Grant& g, const std::vector<Pixel>& profile,
           std::vector<Sar::Complex>& image) {
    const Sar::Point ray{c.reference[0] - g.navigation_position[0],
        c.reference[1] - g.navigation_position[1], c.reference[2] - g.navigation_position[2]};
    const double r0 = std::hypot(ray[0], ray[1], ray[2]);
    const double spacing = Sar::light_speed / (2 * bins * c.frequency_step);
    for (unsigned y = 0; y < c.height; ++y) {
        for (unsigned x = 0; x < c.width; ++x) {
            Sar::Point q{};
            double delta = 0;
            for (unsigned axis = 0; axis < 3; ++axis) {
                q[axis] = c.origin[axis] + x * c.step_x[axis] + y * c.step_y[axis] - c.reference[axis];
                delta += 2 * ray[axis] * q[axis] + q[axis] * q[axis];
            }
            const double range = delta / (std::sqrt(r0 * r0 + delta) + r0) + r0 - c.reference_range;
            const double at = range / spacing + bins / 2;
            require(at >= 0 && at < bins - 1, "Focus range gate");
            const auto index = static_cast<unsigned>(at);
            const double fraction = at - index;
            const auto value = Sar::Complex(profile[index]) * (1 - fraction) + Sar::Complex(profile[index + 1]) * fraction;
            const double phase = 4 * std::numbers::pi * c.first_frequency * range / Sar::light_speed;
            image[y * c.width + x] += value * Sar::Complex(std::cos(phase), std::sin(phase)) / static_cast<double>(c.pulses);
        }
    }
}
void aperture(Device& gpu, const Pipeline& pipeline) {
    auto c = configuration(9e6);
    c.width = c.height = 65; c.pulses = 32;
    c.origin = {c.reference[0] - 8, 0, c.reference[2] - 8};
    c.step_x = {.25, 0, 0}; c.step_y = {0, 0, .25};
    auto input = scene(64, false);
    for (auto& point : input) for (float& coordinate : point.position) coordinate /= 16;
    input[0] = {{.3f, 0, -.8f, 0}, {1, 0, 0, 0}};
    input[1] = {{3.2f, 0, 1.7f, 0}, {.4f, .3f, 0, 0}};
    const auto world = world_scene(c, input);
    auto srv = buffer(gpu, input);
    bind(gpu, pipeline, srv.Get());
    auto* kernel = pipeline.kernels[2].Get();
    gpu.context->PSSetShaderResources(1, 1, &kernel);
    auto core = std::make_unique<Sar::Core>();
    Sar::Context current{c.identity, c.start_time, true, true};
    require(core->begin(c, current), "Aperture begin");
    std::vector<Sar::Complex> image(c.width * c.height);
    double minimum_ser = 999;
    for (unsigned n = 0; n < c.pulses; ++n) {
        auto g = grant(c);
        g.token = n + 1; g.start_time += .01 * n; g.end_time += .01 * n; g.sample_time += .01 * n;
        g.actual_position[0] += -30 + 60. * n / (c.pulses - 1);
        g.navigation_position = g.actual_position;
        current.time = g.end_time;
        const Sar::Scene source{true, c.identity.environment, g.sample_time, world, c.scene_kind, g.sample_time};
        require(core->submit(g, source, current), "Aperture grant");
        drain(*core, current);
        auto parameters = pulse_control(c, g, static_cast<unsigned>(input.size()), 3, false);
        parameters.lookup = 2;
        const auto measurement = measure(gpu, pipeline, parameters);
        std::vector<Pixel> gold;
        for (const auto value : core->profile(n)) gold.push_back(static_cast<Pixel>(value));
        minimum_ser = std::min(minimum_ser, compare(measurement.profile, gold).ser);
        focus(c, g, measurement.profile, image);
    }
    require(core->seal(), "Aperture seal");
    for (unsigned n = 0; n < 1000000 && core->progress().state == Sar::State::sealed; ++n)
        require(core->step(current, Sar::max_work) > 0, "Aperture finalization stalled");
    const auto complete = core->last_complete();
    require(complete.valid, "Aperture image incomplete");
    std::vector<Pixel> actual, expected;
    for (const auto value : image) actual.push_back(static_cast<Pixel>(value));
    for (const auto value : complete.pixels) expected.push_back(static_cast<Pixel>(value));
    const auto quality = compare(actual, expected);
    require(minimum_ser >= 100 && quality.ser >= 100 && quality.maximum < 1e-4, "Aperture quality gate");
    std::printf("{\"case\":\"moving_aperture\",\"pulses\":32,\"points\":64,\"translation_m\":9000000,"
        "\"profile_minimum_ser_db\":%.9g,\"cpu_focused_image_ser_db\":%.9g,\"image_max_error\":%.9g}\n",
        minimum_ser, quality.ser, quality.maximum);
}
void cases(Device& gpu, const Pipeline& pipeline) {
    for (unsigned count : {1u, 2u, 256u, 4096u, 65536u, capacity}) {
        const auto input = scene(count, false);
        const auto core = oracle(configuration(0), input);
        for (const bool taper : {false, true}) {
            const auto gold = reference(*core, taper);
            for (const bool lookup : {false,true}) {
                for (unsigned support : {0u, 16u, 64u})
                    experiment(gpu, pipeline, count, 0, false, support, taper, lookup, input, gold);
            }
            experiment(gpu, pipeline, count, 0, false, 3, taper, 2, input, gold);
        }
    }
    const auto input = scene(2, true);
    const auto core = oracle(configuration(0), input);
    experiment(gpu, pipeline, 2, 0, true, 0, false, false, input, reference(*core, false));
    experiment(gpu, pipeline, 2, 0, true, 3, false, 2, input, reference(*core, false));
    const auto translated = scene(256, false);
    const auto shifted = oracle(configuration(9e6), translated);
    experiment(gpu, pipeline, 256, 9e6, false, 3, false, 2, translated, reference(*shifted, false));
    for (double bin : {.25, 1022.75}) {
        const auto c = configuration(0);
        const double delta = (bin - bins / 2) * Sar::light_speed / (2 * bins * c.frequency_step);
        const double range = c.reference_range + delta;
        auto edge = scene(1, false);
        edge[0].position = {0, 0, static_cast<float>(std::sqrt(range * range - 1800 * 1800) - 9000), 0};
        const auto gold = oracle(c, edge);
        std::printf("{\"case\":\"periodic_edge\",\"requested_bin\":%.12g}\n", bin);
        experiment(gpu, pipeline, 1, 0, false, 3, false, 2, edge, reference(*gold, false));
    }
}
}
int main(int argc, char** argv) {
    try {
        require(argc == 2, "Usage: range-profiles.exe RangeProfiles.hlsl");
        Device gpu;
        Pipeline pipeline;
        shaders(gpu, pipeline, std::filesystem::path(argv[1]).c_str());
        states(gpu, pipeline); surfaces(gpu, pipeline); lookup_tables(gpu, pipeline);
        gridding_tables(gpu, pipeline); preparation_buffer(gpu, pipeline);
        std::printf("{\"adapter\":\"%s\",\"rg32f_support\":%u,\"fp64\":true,\"bins\":%u,"
            "\"frequencies\":%u,\"batch_scatterers\":%u,\"repetitions\":%u}\n",
            gpu.name.c_str(), pipeline.support, bins, frequencies, batch_capacity, iterations);
        cases(gpu, pipeline);
        aperture(gpu, pipeline);
        return 0;
    } catch (const std::exception& error) {
        std::fprintf(stderr, "ERROR: %s\n", error.what());
        return 1;
    }
}
