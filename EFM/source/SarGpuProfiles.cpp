#include "SarGpuProfiles.h"
#include "SarD3DState.h"
#include <algorithm>
#include <cmath>
#include <limits>
#include <numbers>
#include <vector>

namespace SarGpuProfiles {
namespace {
using Microsoft::WRL::ComPtr;
struct Complex { float real{}, imaginary{}; };
void update(ID3D11DeviceContext* context, ID3D11Resource* resource,
    const D3D11_BOX* box, const void* data) noexcept {
    const SarD3DState::Unpredicated guard(context);
    context->UpdateSubresource(resource, 0, box, data, 0, 0);
}
bool finite_point(const Sar::Point& p) noexcept {
    for (double value : p) if (!std::isfinite(value) || std::abs(value) > 1e9) return false;
    return true;
}
bool identity_valid(const Sar::Identity& i) noexcept {
    return i.collection && i.source && i.navigation && i.clock && i.environment;
}
bool metadata_valid(const Pulse& p) noexcept {
    if (p.schema != 1 || !identity_valid(p.identity) || !p.epoch || !p.grant_token || !p.scene_token) return false;
    if (!p.illumination_completed || !p.coverage_known || p.scatterer_count > capacity) return false;
    return p.kind == Sar::SceneKind::dynamic_snapshot || p.kind == Sar::SceneKind::static_terrain;
}
bool timestamps_valid(const Pulse& p) noexcept {
    for (double time : {p.sample_time, p.geometry_time, p.visibility_time})
        if (!std::isfinite(time) || time < 0 || time > 1e9) return false;
    return p.geometry_time <= p.sample_time && p.visibility_time <= p.sample_time;
}
bool waveform_valid(const Pulse& p) noexcept {
    if (!std::isfinite(p.reference_range) || p.reference_range < 100 || p.reference_range > 1e7) return false;
    if (!std::isfinite(p.first_frequency) || p.first_frequency < 1e6 || p.first_frequency > 1e11) return false;
    return std::isfinite(p.frequency_step) && p.frequency_step >= 1 && p.frequency_step <= 1e8;
}
double local_range(const Pulse& p, const Scatterer& s) noexcept {
    Sar::Point ray{};
    double delta = 0;
    for (unsigned i = 0; i < 3; ++i) {
        ray[i] = p.reference[i] - p.physical_phase_centre[i];
        delta += 2 * ray[i] * s.position[i] + static_cast<double>(s.position[i]) * s.position[i];
    }
    const double range = std::hypot(ray[0], ray[1], ray[2]);
    const double square = range * range + delta;
    if (square < 1) return std::numeric_limits<double>::quiet_NaN();
    return delta / (std::sqrt(square) + range) + (range - p.reference_range);
}
template<class T>
HRESULT table(ID3D11Device* device, const std::vector<T>& data, ID3D11ShaderResourceView** view) noexcept {
    D3D11_BUFFER_DESC desc{};
    desc.ByteWidth = static_cast<UINT>(data.size() * sizeof(T));
    desc.Usage = D3D11_USAGE_IMMUTABLE;
    desc.BindFlags = D3D11_BIND_SHADER_RESOURCE;
    desc.MiscFlags = D3D11_RESOURCE_MISC_BUFFER_STRUCTURED;
    desc.StructureByteStride = sizeof(T);
    const D3D11_SUBRESOURCE_DATA initial{data.data(), 0, 0};
    ComPtr<ID3D11Buffer> resource;
    const HRESULT result = device->CreateBuffer(&desc, &initial, &resource);
    return FAILED(result) ? result : device->CreateShaderResourceView(resource.Get(), nullptr, view);
}
HRESULT structured(ID3D11Device* device, unsigned stride, unsigned flags,
    ID3D11Buffer** resource, ID3D11ShaderResourceView** view) noexcept {
    D3D11_BUFFER_DESC desc{};
    desc.ByteWidth = capacity * stride;
    desc.BindFlags = flags;
    desc.MiscFlags = D3D11_RESOURCE_MISC_BUFFER_STRUCTURED;
    desc.StructureByteStride = stride;
    const HRESULT result = device->CreateBuffer(&desc, nullptr, resource);
    return FAILED(result) ? result : device->CreateShaderResourceView(*resource, nullptr, view);
}
bool supported(ID3D11Device* device) noexcept {
    UINT flags{};
    constexpr UINT needed = D3D11_FORMAT_SUPPORT_TEXTURE2D | D3D11_FORMAT_SUPPORT_RENDER_TARGET
        | D3D11_FORMAT_SUPPORT_BLENDABLE | D3D11_FORMAT_SUPPORT_SHADER_LOAD
        | D3D11_FORMAT_SUPPORT_TYPED_UNORDERED_ACCESS_VIEW;
    D3D11_FEATURE_DATA_DOUBLES doubles{};
    return SUCCEEDED(device->CheckFormatSupport(DXGI_FORMAT_R32G32_FLOAT, &flags))
        && (flags & needed) == needed
        && SUCCEEDED(device->CheckFeatureSupport(D3D11_FEATURE_DOUBLES, &doubles, sizeof(doubles)))
        && doubles.DoublePrecisionFloatShaderOps;
}
}

bool valid_pulse(const Pulse& p) noexcept {
    if (!metadata_valid(p) || !timestamps_valid(p) || !waveform_valid(p)) return false;
    if (!finite_point(p.reference) || !finite_point(p.physical_phase_centre)) return false;
    const double range = std::hypot(p.reference[0] - p.physical_phase_centre[0],
        p.reference[1] - p.physical_phase_centre[1], p.reference[2] - p.physical_phase_centre[2]);
    return range >= 100 && range <= 1e7;
}

bool valid_scatterer(const Pulse& p, const Scatterer& s) noexcept {
    for (unsigned i = 0; i < 3; ++i)
        if (!std::isfinite(s.position[i]) || std::abs(s.position[i]) > 8192) return false;
    for (unsigned i = 0; i < 2; ++i)
        if (!std::isfinite(s.voltage[i]) || std::abs(s.voltage[i]) > 1e6) return false;
    if (s.position[3] != 0 || s.voltage[2] != 0 || s.voltage[3] != 0) return false;
    const double range = local_range(p, s);
    const double centre = range * (2 * bins * p.frequency_step / Sar::light_speed) + bins / 2;
    const double phase = 2 * (p.first_frequency + frequencies / 2 * p.frequency_step) * range / Sar::light_speed;
    return std::isfinite(centre) && centre >= 0 && centre < bins && std::abs(phase) < 1e8;
}

Result Engine::initialize(ID3D11Device* device, ID3D11DeviceContext* context, const ShaderSet& shaders) noexcept {
    if (stage_ != Stage::unavailable) return Result::busy;
    if (!device || !context || context->GetType() != D3D11_DEVICE_CONTEXT_IMMEDIATE) return Result::invalid;
    Com<ID3D11Device> owner;
    context->GetDevice(&owner);
    if (owner.Get() != device || !supported(device)) return Result::unavailable;
    if (shaders.prepare.empty() || shaders.vertex.empty() || shaders.pixel.empty() || shaders.form.empty()) return Result::invalid;
    device_ = device;
    immediate_ = context;
    Result result = resources(shaders);
    if (result == Result::ok) result = tables();
    if (result == Result::ok) result = lists();
    if (result != Result::ok) { clear(); return result; }
    stage_ = Stage::idle;
    return Result::ok;
}

Result Engine::resources(const ShaderSet& s) noexcept {
    if (FAILED(device_->CreateDeferredContext(0, &deferred_))
        || FAILED(device_->CreateComputeShader(s.prepare.data(), s.prepare.size(), nullptr, &prepare_shader_))
        || FAILED(device_->CreateVertexShader(s.vertex.data(), s.vertex.size(), nullptr, &vertex_shader_))
        || FAILED(device_->CreatePixelShader(s.pixel.data(), s.pixel.size(), nullptr, &pixel_shader_))
        || FAILED(device_->CreateComputeShader(s.form.data(), s.form.size(), nullptr, &form_shader_))) return Result::device_error;
    D3D11_BUFFER_DESC constant{};
    constant.ByteWidth = sizeof(Control);
    constant.BindFlags = D3D11_BIND_CONSTANT_BUFFER;
    if (FAILED(device_->CreateBuffer(&constant, nullptr, &constants_))) return Result::device_error;
    if (FAILED(structured(device_.Get(), sizeof(Scatterer), D3D11_BIND_SHADER_RESOURCE, &input_, &input_view_))
        || FAILED(structured(device_.Get(), 16, D3D11_BIND_SHADER_RESOURCE | D3D11_BIND_UNORDERED_ACCESS,
            &prepared_, &prepared_view_))
        || FAILED(device_->CreateUnorderedAccessView(prepared_.Get(), nullptr, &prepared_output_))) return Result::device_error;
    return surfaces();
}

Result Engine::surfaces() noexcept {
    D3D11_TEXTURE2D_DESC texture{};
    texture.Width = bins; texture.Height = rows; texture.MipLevels = texture.ArraySize = 1;
    texture.Format = DXGI_FORMAT_R32G32_FLOAT; texture.SampleDesc.Count = 1;
    texture.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
    if (FAILED(device_->CreateTexture2D(&texture, nullptr, &partial_))
        || FAILED(device_->CreateRenderTargetView(partial_.Get(), nullptr, &partial_target_))
        || FAILED(device_->CreateShaderResourceView(partial_.Get(), nullptr, &partial_view_))) return Result::device_error;
    texture.Height = 1;
    texture.BindFlags = D3D11_BIND_UNORDERED_ACCESS | D3D11_BIND_SHADER_RESOURCE;
    if (FAILED(device_->CreateTexture2D(&texture, nullptr, &output_))
        || FAILED(device_->CreateUnorderedAccessView(output_.Get(), nullptr, &output_write_))
        || FAILED(device_->CreateShaderResourceView(output_.Get(), nullptr, &output_view_))) return Result::device_error;
    const D3D11_QUERY_DESC query{D3D11_QUERY_EVENT, 0};
    if (FAILED(device_->CreateQuery(&query, &event_))) return Result::device_error;
    D3D11_BLEND_DESC blend{};
    auto& target = blend.RenderTarget[0];
    target.BlendEnable = TRUE;
    target.SrcBlend = target.DestBlend = target.SrcBlendAlpha = target.DestBlendAlpha = D3D11_BLEND_ONE;
    target.BlendOp = target.BlendOpAlpha = D3D11_BLEND_OP_ADD;
    target.RenderTargetWriteMask = D3D11_COLOR_WRITE_ENABLE_RED | D3D11_COLOR_WRITE_ENABLE_GREEN;
    D3D11_RASTERIZER_DESC raster{};
    raster.FillMode = D3D11_FILL_SOLID; raster.CullMode = D3D11_CULL_NONE; raster.DepthClipEnable = TRUE;
    if (FAILED(device_->CreateBlendState(&blend, &blend_)) || FAILED(device_->CreateRasterizerState(&raster, &raster_)))
        return Result::device_error;
    return Result::ok;
}

Result Engine::tables() noexcept {
    try {
        constexpr double beta = 16, width = 6;
        const double normalization = std::cyl_bessel_i(0., beta);
        std::vector<Complex> kernel(6 * 2048 + 2);
        for (unsigned i = 0; i < kernel.size(); ++i) {
            const double delta = static_cast<double>(std::min(i, 6u * 2048)) / 2048 - 3;
            const double argument = beta * std::sqrt(std::max(0., 1 - delta * delta / 9));
            kernel[i].real = static_cast<float>(std::cyl_bessel_i(0., argument) / normalization);
        }
        std::vector<float> coefficients(bins);
        for (unsigned i = 0; i < bins; ++i) {
            const int frequency = i < bins / 2 ? static_cast<int>(i) : static_cast<int>(i) - static_cast<int>(bins);
            if (frequency < -128 || frequency >= 128) continue;
            const double argument = std::numbers::pi * width * frequency / bins;
            const double root = std::sqrt(beta * beta - argument * argument);
            coefficients[i] = static_cast<float>(normalization * root / (frequencies * width * std::sinh(root)));
        }
        std::vector<Complex> twiddle(bins / 2);
        for (unsigned i = 0; i < twiddle.size(); ++i) {
            const double phase = -2 * std::numbers::pi * i / bins;
            twiddle[i] = {static_cast<float>(std::cos(phase)), static_cast<float>(std::sin(phase))};
        }
        if (FAILED(table(device_.Get(), kernel, &kernel_)) || FAILED(table(device_.Get(), coefficients, &coefficients_))
            || FAILED(table(device_.Get(), twiddle, &twiddle_))) return Result::device_error;
        return Result::ok;
    } catch (...) { return Result::unavailable; } // Initialization only; no host callback exception.
}

Result Engine::record_prepare() noexcept {
    deferred_->ClearState();
    auto* constants = constants_.Get();
    auto* input = input_view_.Get();
    auto* output = prepared_output_.Get();
    deferred_->CSSetShader(prepare_shader_.Get(), nullptr, 0);
    deferred_->CSSetConstantBuffers(0, 1, &constants);
    deferred_->CSSetShaderResources(0, 1, &input);
    deferred_->CSSetUnorderedAccessViews(1, 1, &output, nullptr);
    const float zero[4]{};
    deferred_->ClearRenderTargetView(partial_target_.Get(), zero);
    deferred_->Dispatch(capacity / 64, 1, 1);
    return SUCCEEDED(deferred_->FinishCommandList(FALSE, &prepare_list_)) ? Result::ok : Result::device_error;
}

Result Engine::record_row(unsigned row) noexcept {
    const std::array<unsigned, 4> data{row * tile_capacity, 0, 0, 0};
    D3D11_BUFFER_DESC desc{};
    desc.ByteWidth = sizeof(data); desc.Usage = D3D11_USAGE_IMMUTABLE;
    desc.BindFlags = D3D11_BIND_CONSTANT_BUFFER;
    const D3D11_SUBRESOURCE_DATA initial{data.data(), 0, 0};
    if (FAILED(device_->CreateBuffer(&desc, &initial, &row_constants_[row]))) return Result::device_error;
    deferred_->ClearState();
    deferred_->IASetPrimitiveTopology(D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
    deferred_->VSSetShader(vertex_shader_.Get(), nullptr, 0);
    deferred_->PSSetShader(pixel_shader_.Get(), nullptr, 0);
    ID3D11Buffer* constants[]{constants_.Get(), row_constants_[row].Get()};
    deferred_->VSSetConstantBuffers(0, 2, constants);
    deferred_->PSSetConstantBuffers(0, 1, constants);
    auto* prepared = prepared_view_.Get();
    auto* kernel = kernel_.Get();
    deferred_->VSSetShaderResources(5, 1, &prepared);
    deferred_->PSSetShaderResources(1, 1, &kernel);
    auto* target = partial_target_.Get();
    deferred_->OMSetRenderTargets(1, &target, nullptr);
    deferred_->OMSetBlendState(blend_.Get(), nullptr, 0xffffffffu);
    deferred_->RSSetState(raster_.Get());
    const D3D11_VIEWPORT viewport{0, 0, static_cast<float>(bins), static_cast<float>(rows), 0, 1};
    deferred_->RSSetViewports(1, &viewport);
    deferred_->DrawInstanced(12, tile_capacity, 0, 0);
    return SUCCEEDED(deferred_->FinishCommandList(FALSE, &row_lists_[row])) ? Result::ok : Result::device_error;
}

Result Engine::record_form() noexcept {
    deferred_->ClearState();
    auto* constants = constants_.Get();
    ID3D11ShaderResourceView* inputs[]{partial_view_.Get(), coefficients_.Get(), twiddle_.Get()};
    auto* output = output_write_.Get();
    deferred_->CSSetShader(form_shader_.Get(), nullptr, 0);
    deferred_->CSSetConstantBuffers(0, 1, &constants);
    deferred_->CSSetShaderResources(2, 3, inputs);
    deferred_->CSSetUnorderedAccessViews(0, 1, &output, nullptr);
    deferred_->Dispatch(1, 1, 1);
    return SUCCEEDED(deferred_->FinishCommandList(FALSE, &form_list_)) ? Result::ok : Result::device_error;
}

Result Engine::lists() noexcept {
    if (record_prepare() != Result::ok) return Result::device_error;
    for (unsigned row = 0; row < rows; ++row)
        if (record_row(row) != Result::ok) return Result::device_error;
    return record_form();
}

Result Engine::begin(const Pulse& pulse) noexcept {
    if (stage_ != Stage::idle) return stage_ == Stage::unavailable ? Result::unavailable : Result::busy;
    if (!valid_pulse(pulse)) return Result::invalid;
    if (pulse.epoch < last_epoch_ || (pulse.epoch == last_epoch_ && pulse.grant_token <= last_grant_)) return Result::stale;
    pulse_ = pulse;
    last_epoch_ = pulse.epoch; last_grant_ = pulse.grant_token;
    uploaded_ = row_ = 0;
    cancelled_ = revoked_ = false;
    stage_ = Stage::loading;
    return Result::ok;
}

Result Engine::append(const Pulse& pulse, unsigned first, std::span<const Scatterer> values) noexcept {
    if (stage_ != Stage::loading) return Result::busy;
    if (pulse != pulse_) return Result::stale;
    if (first != uploaded_ || values.empty() || values.size() > tile_capacity
        || values.size() > pulse_.scatterer_count - uploaded_) return Result::invalid;
    for (const auto& value : values) if (!valid_scatterer(pulse_, value)) return Result::invalid;
    const auto end = first + static_cast<unsigned>(values.size());
    const D3D11_BOX box{first * static_cast<unsigned>(sizeof(Scatterer)), 0, 0,
        end * static_cast<unsigned>(sizeof(Scatterer)), 1, 1};
    update(immediate_.Get(), input_.Get(), &box, values.data());
    uploaded_ = end;
    dirty_upload_ = true;
    return Result::ok;
}

Result Engine::seal(const Pulse& pulse) noexcept {
    if (stage_ != Stage::loading) return Result::busy;
    if (pulse != pulse_) return Result::stale;
    if (uploaded_ != pulse_.scatterer_count) return Result::invalid;
    stage_ = Stage::prepare;
    return Result::ok;
}

Engine::Control Engine::control() const noexcept {
    Control c;
    c.count = pulse_.scatterer_count;
    for (unsigned i = 0; i < 3; ++i) c.ray[i] = pulse_.reference[i] - pulse_.physical_phase_centre[i];
    c.ray[3] = std::hypot(c.ray[0], c.ray[1], c.ray[2]);
    c.waveform = {c.ray[3] - pulse_.reference_range, pulse_.first_frequency, pulse_.frequency_step, Sar::light_speed};
    return c;
}

void Engine::fence() noexcept {
    const SarD3DState::Unpredicated guard(immediate_.Get());
    immediate_->End(event_.Get());
    in_flight_ = true;
    dirty_upload_ = false;
}

Result Engine::poll() noexcept {
    if (!in_flight_) return Result::ok;
    BOOL completed{};
    const HRESULT result = immediate_->GetData(event_.Get(), &completed, sizeof(completed), D3D11_ASYNC_GETDATA_DONOTFLUSH);
    if (result == S_FALSE || (result == S_OK && !completed)) return Result::pending;
    if (FAILED(result)) { stage_ = Stage::failed; return Result::device_error; }
    in_flight_ = false;
    if (stage_ == Stage::retiring) make_idle();
    return Result::ok;
}

Result Engine::issue() noexcept {
    const SarD3DState::Unpredicated guard(immediate_.Get());
    if (stage_ == Stage::prepare) {
        const auto c = control();
        update(immediate_.Get(), constants_.Get(), nullptr, &c);
        immediate_->ExecuteCommandList(prepare_list_.Get(), TRUE);
        stage_ = pulse_.scatterer_count ? Stage::spreading : Stage::form;
    } else if (stage_ == Stage::spreading) {
        const unsigned required = (pulse_.scatterer_count + tile_capacity - 1) / tile_capacity;
        const unsigned end = std::min(row_ + rows_per_tick, required);
        for (; row_ < end; ++row_) immediate_->ExecuteCommandList(row_lists_[row_].Get(), TRUE);
        if (row_ == required) stage_ = Stage::form;
    } else if (stage_ == Stage::form) {
        immediate_->ExecuteCommandList(form_list_.Get(), TRUE);
        stage_ = Stage::ready;
    } else return Result::ok;
    fence();
    return Result::pending;
}

Result Engine::tick(std::uint64_t epoch, const Sar::Identity& identity) noexcept {
    if (stage_ == Stage::unavailable) return Result::unavailable;
    if (stage_ == Stage::failed) return Result::device_error;
    const bool changed = stage_ != Stage::idle && (epoch != pulse_.epoch || identity != pulse_.identity);
    if (changed) cancel();
    const Result result = poll();
    if (result != Result::ok) return result;
    if (changed) return Result::stale;
    if (stage_ == Stage::loading || stage_ == Stage::leased) return Result::busy;
    return issue();
}

Result Engine::acquire(Lease& lease) noexcept {
    if (stage_ != Stage::ready || in_flight_ || cancelled_) return Result::pending;
    if (next_lease_ == UINT64_MAX) { cancel(); return Result::unavailable; }
    lease_token_ = ++next_lease_;
    lease = {lease_token_, pulse_, output_.Get(), output_view_.Get()};
    stage_ = Stage::leased;
    return Result::ok;
}

bool Engine::owns(const Lease& lease) const noexcept {
    return stage_ == Stage::leased && lease.token && lease.token == lease_token_ && lease.source == pulse_
        && lease.texture == output_.Get() && lease.view == output_view_.Get();
}

bool Engine::current(const Lease& lease) const noexcept { return owns(lease) && !revoked_; }

Result Engine::release(const Lease& lease) noexcept {
    if (!owns(lease)) return Result::stale;
    stage_ = Stage::retiring;
    fence();
    return Result::pending;
}

void Engine::make_idle() noexcept {
    pulse_ = {};
    uploaded_ = row_ = 0;
    lease_token_ = 0;
    in_flight_ = dirty_upload_ = revoked_ = false;
    stage_ = Stage::idle;
}

void Engine::cancel() noexcept {
    if (stage_ == Stage::unavailable || stage_ == Stage::idle || stage_ == Stage::failed) return;
    cancelled_ = true;
    if (stage_ == Stage::leased) { revoked_ = true; return; }
    if (!in_flight_ && dirty_upload_) fence();
    if (in_flight_) stage_ = Stage::retiring;
    else make_idle();
}

Result Engine::shutdown() noexcept {
    if (stage_ == Stage::unavailable) return Result::ok;
    if (stage_ == Stage::failed) return Result::device_error;
    if (stage_ == Stage::leased) return Result::busy;
    cancel();
    const Result result = poll();
    if (result != Result::ok) return result;
    clear();
    return Result::ok;
}

Result Engine::abandon_lost_device() noexcept {
    if (!device_ || SUCCEEDED(device_->GetDeviceRemovedReason())) return Result::invalid;
    clear();
    return Result::ok;
}

Status Engine::status() const noexcept { return {stage_, uploaded_, row_, in_flight_, cancelled_}; }

void Engine::clear() noexcept {
    prepare_list_.Reset(); form_list_.Reset();
    row_lists_ = {}; row_constants_ = {};
    deferred_.Reset(); event_.Reset();
    prepare_shader_.Reset(); form_shader_.Reset(); vertex_shader_.Reset(); pixel_shader_.Reset();
    input_.Reset(); constants_.Reset(); prepared_.Reset();
    input_view_.Reset(); prepared_view_.Reset(); kernel_.Reset(); coefficients_.Reset(); twiddle_.Reset();
    prepared_output_.Reset(); output_write_.Reset(); partial_.Reset(); output_.Reset();
    partial_target_.Reset(); partial_view_.Reset(); output_view_.Reset(); raster_.Reset(); blend_.Reset();
    immediate_.Reset(); device_.Reset();
    pulse_ = {}; uploaded_ = row_ = 0;
    lease_token_ = 0; // Replay and lease watermarks survive lifecycle reinitialization.
    in_flight_ = dirty_upload_ = cancelled_ = revoked_ = false;
    stage_ = Stage::unavailable;
}
}
