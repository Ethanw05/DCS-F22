#include "SarSceneCapture.h"
#include "SarD3DState.h"
#include <cmath>
#include <cstring>
#include <limits>

namespace SarSceneCapture {
namespace {
using ResourceGetter = ID3D11Resource* (__fastcall*)(void*);

// SEH is isolated to the private getter ABI, with no C++ objects to unwind.
ID3D11Resource* native_resource(std::uintptr_t getter, std::uintptr_t owner) noexcept {
    __try { return reinterpret_cast<ResourceGetter>(getter)(reinterpret_cast<void*>(owner)); }
    __except (GetExceptionCode() == EXCEPTION_ACCESS_VIOLATION
        ? EXCEPTION_EXECUTE_HANDLER : EXCEPTION_CONTINUE_SEARCH) { return nullptr; }
}

template<class T>
bool read(const NativeAccess& access, std::uintptr_t address, T& value) noexcept {
    return access.read && access.read(access.user, address, &value, sizeof(value));
}

ID3D11Resource* guarded_resource(const NativeAccess& access, std::uintptr_t owner) noexcept {
    std::uintptr_t table{}, getter{};
    if (!owner || !access.backend_base || access.backend_base > UINTPTR_MAX - 0x47c00) return nullptr;
    if (!read(access, owner, table) || table > UINTPTR_MAX - 16 || !read(access, table + 16, getter)) return nullptr;
    if (getter != access.backend_base + 0x47c00) return nullptr;
    return native_resource(getter, owner);
}

bool same_camera(const SarSceneGraph::Camera& a, const SarSceneGraph::Camera& b) noexcept {
    return a.projection == b.projection && a.inverse == b.inverse && a.render_origin == b.render_origin
        && a.world_origin == b.world_origin && a.frame_sequence == b.frame_sequence
        && a.model_time_raw == b.model_time_raw;
}

bool valid_camera(const SarSceneGraph::Camera& c) noexcept {
    return SarSceneGraph::finite(c.projection) && SarSceneGraph::finite(c.inverse)
        && SarSceneGraph::finite(c.render_origin) && SarSceneGraph::finite(c.world_origin)
        && std::isfinite(c.model_time_raw) && c.model_time_raw >= 0 && SarSceneGraph::inverse_pair(c);
}

bool valid_owners(const SarSceneGraph::Frame& f) noexcept {
    for (auto descriptor : f.descriptors) if (!descriptor) return false;
    for (unsigned i = 0; i < f.owners.size(); ++i) {
        if (!f.owners[i]) return false;
        for (unsigned j = 0; j < i; ++j) if (f.owners[i] == f.owners[j]) return false;
    }
    return true;
}

Snapshot retained(Snapshot source) noexcept {
    source.frame.graph = 0;
    source.frame.module = 0;
    source.frame.owners = {};
    source.frame.descriptors = {};
    return source;
}

D3D11_TEXTURE2D_DESC destination(unsigned plane) noexcept {
    D3D11_TEXTURE2D_DESC d{};
    d.Width = d.Height = 512;
    d.MipLevels = 1;
    d.ArraySize = plane == 2 ? 3 : 1;
    d.Format = plane == 0 ? DXGI_FORMAT_R32G32_FLOAT : DXGI_FORMAT_R32_TYPELESS;
    d.SampleDesc.Count = 1;
    d.Usage = D3D11_USAGE_DEFAULT;
    d.BindFlags = D3D11_BIND_SHADER_RESOURCE;
    return d;
}

bool sample_shape(Plane plane, unsigned layer, std::span<const SamplePoint> points, std::size_t count) noexcept {
    const unsigned p = static_cast<unsigned>(plane);
    if (p >= plane_count || layer >= (p == 2 ? 3u : 1u)) return false;
    if (points.empty() || points.size() > 64 || count != points.size()) return false;
    for (const auto& point : points) if (point.x >= 512 || point.y >= 512) return false;
    return true;
}
}

bool valid_layout(const D3D11_TEXTURE2D_DESC& d, Plane plane) noexcept {
    if (static_cast<unsigned>(plane) >= plane_count) return false;
    if (d.Width != 512 || d.Height != 512 || d.MipLevels != 1 || d.ArraySize != (plane == Plane::shadow ? 3u : 1u)) return false;
    if (d.SampleDesc.Count != 1 || d.SampleDesc.Quality != 0 || d.Usage != D3D11_USAGE_DEFAULT) return false;
    if (d.CPUAccessFlags || d.MiscFlags) return false;
    if (plane == Plane::radiance) return d.Format == DXGI_FORMAT_R32G32_FLOAT;
    // CopyResource compatibility group: only the verified D32/R32 typeless
    // family. R32_FLOAT source is not a qualified native depth allocation.
    return d.Format == DXGI_FORMAT_R32_TYPELESS || d.Format == DXGI_FORMAT_D32_FLOAT;
}

bool same_snapshot(const Snapshot& a, const Snapshot& b) noexcept {
    if (a.epoch != b.epoch || a.image_serial != b.image_serial || a.source_time != b.source_time) return false;
    const auto& x = a.frame;
    const auto& y = b.frame;
    if (x.graph != y.graph || x.module != y.module || x.owners != y.owners || x.descriptors != y.descriptors) return false;
    if (x.pass_indices != y.pass_indices || x.shadow_count != y.shadow_count || x.antenna != y.antenna) return false;
    if (x.shadow_count > 3 || !same_camera(x.scene, y.scene)) return false;
    for (unsigned i = 0; i < x.shadow_count; ++i) if (!same_camera(x.shadows[i], y.shadows[i])) return false;
    return true;
}

bool valid_snapshot(const Snapshot& s) noexcept {
    if (!s.epoch || !s.image_serial || !std::isfinite(s.source_time) || s.source_time < 0) return false;
    const auto& f = s.frame;
    if (!f.graph || !f.module || f.shadow_count < 1 || f.shadow_count > 3) return false;
    if (!valid_camera(f.scene) || f.antenna != f.scene.world_origin) return false;
    for (unsigned i = 0; i < f.shadow_count; ++i) {
        if (!valid_camera(f.shadows[i]) || !SarSceneGraph::same_frame(f.scene, f.shadows[i])) return false;
    }
    return valid_owners(f);
}

Result Capture::prepare_plane(Slot& s, unsigned p) noexcept {
    auto d = destination(p);
    if (FAILED(device_->CreateTexture2D(&d, nullptr, &s.textures[p]))) return Result::device_error;
    D3D11_SHADER_RESOURCE_VIEW_DESC v{};
    v.Format = p == 0 ? DXGI_FORMAT_R32G32_FLOAT : DXGI_FORMAT_R32_FLOAT;
    v.ViewDimension = p == 2 ? D3D11_SRV_DIMENSION_TEXTURE2DARRAY : D3D11_SRV_DIMENSION_TEXTURE2D;
    if (p == 2) { v.Texture2DArray.MipLevels = 1; v.Texture2DArray.ArraySize = 3; }
    else v.Texture2D.MipLevels = 1;
    if (FAILED(device_->CreateShaderResourceView(s.textures[p].Get(), &v, &s.views[p]))) return Result::device_error;
    if (!diagnostics_) return Result::ok;
    d.Usage = D3D11_USAGE_STAGING;
    d.BindFlags = 0;
    d.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    return SUCCEEDED(device_->CreateTexture2D(&d, nullptr, &s.staging[p])) ? Result::ok : Result::device_error;
}

Result Capture::prepare_slot(Slot& s) noexcept {
    for (unsigned p = 0; p < plane_count; ++p) {
        const auto result = prepare_plane(s, p);
        if (result != Result::ok) return result;
    }
    const D3D11_QUERY_DESC q{D3D11_QUERY_EVENT, 0};
    return SUCCEEDED(device_->CreateQuery(&q, &s.event)) ? Result::ok : Result::device_error;
}

Result Capture::prepare(ID3D11Device* device, ID3D11DeviceContext* context, bool diagnostics) noexcept {
    if (device_ || !device || !context || context->GetType() != D3D11_DEVICE_CONTEXT_IMMEDIATE) return Result::invalid;
    Com<ID3D11Device> owner;
    context->GetDevice(&owner);
    if (owner.Get() != device || FAILED(device->GetDeviceRemovedReason())) return Result::device_error;
    device_ = device;
    context_ = context;
    diagnostics_ = diagnostics;
    for (auto& s : slots_) {
        const auto result = prepare_slot(s);
        if (result != Result::ok) { shutdown(); return result; }
    }
    return Result::ok;
}

void Capture::retire() noexcept {
    for (auto& s : slots_) {
        if (s.state == State::pending) s.state = State::retiring;
        else if (s.state == State::leased) s.state = State::revoked;
        else if (s.state == State::ready) s.state = State::free;
    }
}

void Capture::cancel() noexcept { retire(); epoch_ = 0; }

Result Capture::begin_epoch(std::uint64_t epoch) noexcept {
    if (!prepared()) return Result::unavailable;
    if (!epoch) return Result::invalid;
    if (epoch < highest_epoch_) return Result::stale;
    retire();
    epoch_ = epoch;
    highest_epoch_ = epoch;
    return Result::ok;
}

Result Capture::admission(const Snapshot& source) const noexcept {
    if (!prepared() || !epoch_) return Result::unavailable;
    if (!valid_snapshot(source)) return Result::invalid;
    if (source.epoch != epoch_) return Result::stale;
    if (source.epoch != last_epoch_) return Result::ok;
    if (source.image_serial < last_serial_ || source.frame.scene.frame_sequence <= last_frame_) return Result::stale;
    if (source.source_time < last_source_time_ || source.frame.scene.model_time_raw < last_raw_time_) return Result::stale;
    return Result::ok;
}

Result Capture::sources(const Snapshot& source, const NativeAccess& access,
    std::array<Com<ID3D11Texture2D>, plane_count>& textures) noexcept {
    for (unsigned p = 0; p < plane_count; ++p) {
        auto* resource = guarded_resource(access, source.frame.owners[p]);
        if (!resource || FAILED(resource->QueryInterface(IID_PPV_ARGS(&textures[p])))) return Result::native_error;
        Com<ID3D11Device> owner;
        textures[p]->GetDevice(&owner);
        if (owner.Get() != device_.Get()) return Result::device_error;
        D3D11_TEXTURE2D_DESC d{};
        textures[p]->GetDesc(&d);
        if (!valid_layout(d, static_cast<Plane>(p))) return Result::invalid;
        for (unsigned j = 0; j < p; ++j) if (textures[p] == textures[j]) return Result::invalid;
    }
    return Result::ok;
}

bool Capture::unchanged_sources(const Snapshot& expected, const NativeAccess& access,
    const std::array<Com<ID3D11Texture2D>, plane_count>& textures) noexcept {
    Snapshot observed{};
    if (!access.snapshot(access.user, observed) || !same_snapshot(expected, observed)) return false;
    std::array<Com<ID3D11Texture2D>, plane_count> after;
    if (sources(observed, access, after) != Result::ok) return false;
    for (unsigned p = 0; p < plane_count; ++p) if (after[p] != textures[p]) return false;
    return true;
}

Result Capture::capture(const Snapshot& expected, const NativeAccess& access) noexcept {
    const auto admitted = admission(expected);
    if (admitted != Result::ok) return admitted;
    Snapshot observed{};
    if (!access.snapshot || !access.snapshot(access.user, observed) || !same_snapshot(expected, observed)) return Result::changed;
    Slot* available{};
    for (auto& s : slots_) if (s.state == State::free) { available = &s; break; }
    if (!available) return Result::full;
    if (next_token_ == UINT64_MAX) return Result::unavailable;
    std::array<Com<ID3D11Texture2D>, plane_count> textures;
    const auto found = sources(expected, access, textures);
    if (found != Result::ok) return found;
    auto& s = *available;
    s.token = ++next_token_;
    s.source = retained(expected);
    const SarD3DState::Unpredicated unpredicated(context_.Get());
    for (unsigned p = 0; p < plane_count; ++p) {
        context_->CopyResource(s.textures[p].Get(), textures[p].Get());
        if (diagnostics_) context_->CopyResource(s.staging[p].Get(), s.textures[p].Get());
    }
    context_->End(s.event.Get());
    s.state = State::pending;
    if (!unchanged_sources(expected, access, textures)) {
        s.state = State::retiring;
        return Result::changed;
    }
    last_epoch_ = expected.epoch;
    last_serial_ = expected.image_serial;
    last_frame_ = expected.frame.scene.frame_sequence;
    last_raw_time_ = expected.frame.scene.model_time_raw;
    last_source_time_ = expected.source_time;
    return Result::ok;
}

Result Capture::poll_slot(Slot& s) noexcept {
    if (s.state != State::pending && s.state != State::retiring) return Result::ok;
    BOOL done = FALSE;
    const HRESULT result = context_->GetData(s.event.Get(), &done, sizeof(done), D3D11_ASYNC_GETDATA_DONOTFLUSH);
    if (FAILED(result)) { s.state = State::poisoned; failed_ = true; return Result::device_error; }
    if (result != S_OK || !done) return Result::pending;
    s.state = s.state == State::pending ? State::ready : State::free;
    return Result::ok;
}

Result Capture::poll() noexcept {
    if (!prepared()) return Result::unavailable;
    Result result = Result::ok;
    for (auto& s : slots_) {
        const auto slot_result = poll_slot(s);
        if (slot_result == Result::device_error) { retire(); return slot_result; }
        if (slot_result == Result::pending) result = slot_result;
    }
    return result;
}

Result Capture::acquire(Lease& out) noexcept {
    out = {};
    if (!prepared() || !epoch_) return Result::unavailable;
    unsigned index = slot_count;
    for (unsigned i = 0; i < slot_count; ++i) {
        if (slots_[i].state != State::ready) continue;
        if (index == slot_count || slots_[i].token < slots_[index].token) index = i;
    }
    if (index == slot_count) return Result::pending;
    auto& s = slots_[index];
    s.state = State::leased;
    out.slot = index;
    out.token = s.token;
    out.source = s.source;
    for (unsigned p = 0; p < plane_count; ++p) {
        out.textures[p] = s.textures[p].Get();
        out.views[p] = s.views[p].Get();
    }
    return Result::ok;
}

bool Capture::owns(const Lease& lease) const noexcept {
    return lease.slot < slot_count && lease.token && slots_[lease.slot].token == lease.token;
}

bool Capture::idle() const noexcept {
    for (const auto& s : slots_) if (s.state != State::free) return false;
    return true;
}

bool Capture::current(const Lease& lease) const noexcept {
    if (!prepared() || !owns(lease)) return false;
    const auto& slot = slots_[lease.slot];
    if (slot.state != State::leased || slot.source.epoch != epoch_ || !same_snapshot(lease.source, slot.source)) return false;
    for (unsigned plane = 0; plane < plane_count; ++plane)
        if (lease.textures[plane] != slot.textures[plane].Get() || lease.views[plane] != slot.views[plane].Get()) return false;
    return true;
}

Result Capture::release(const Lease& lease) noexcept {
    if (!owns(lease) || !context_) return Result::invalid;
    auto& s = slots_[lease.slot];
    if (s.state != State::leased && s.state != State::revoked) return Result::invalid;
    const SarD3DState::Unpredicated unpredicated(context_.Get());
    context_->End(s.event.Get());
    s.state = State::retiring;
    return Result::ok;
}

Result Capture::diagnostic_pixel(const Lease& lease, Plane plane, unsigned layer,
    unsigned x, unsigned y, Pixel& out) noexcept {
    out = {};
    const SamplePoint point{x, y};
    return diagnostic_samples(lease, plane, layer, {&point, 1}, {&out, 1});
}

Result Capture::diagnostic_samples(const Lease& lease, Plane plane, unsigned layer,
    std::span<const SamplePoint> points, std::span<Pixel> out) noexcept {
    if (!diagnostics_ || !current(lease)) return Result::unavailable;
    const unsigned p = static_cast<unsigned>(plane);
    if (!sample_shape(plane, layer, points, out.size())) return Result::invalid;
    auto* texture = slots_[lease.slot].staging[p].Get();
    D3D11_MAPPED_SUBRESOURCE mapped{};
    const HRESULT status = context_->Map(texture, layer, D3D11_MAP_READ, D3D11_MAP_FLAG_DO_NOT_WAIT, &mapped);
    if (status == DXGI_ERROR_WAS_STILL_DRAWING) return Result::pending;
    if (FAILED(status)) return Result::device_error;
    const unsigned bytes = p == 0 ? 8 : 4;
    if (!mapped.pData || mapped.RowPitch < 512 * bytes) {
        context_->Unmap(texture, layer);
        return Result::device_error;
    }
    for (unsigned i = 0; i < points.size(); ++i) {
        const auto& point = points[i];
        const auto* pixel = static_cast<const unsigned char*>(mapped.pData) + point.y * mapped.RowPitch + point.x * bytes;
        out[i] = {};
        std::memcpy(&out[i], pixel, bytes);
    }
    context_->Unmap(texture, layer);
    return Result::ok;
}

void Capture::shutdown() noexcept {
    for (auto& s : slots_) s = Slot{};
    context_.Reset();
    device_.Reset();
    epoch_ = highest_epoch_ = last_epoch_ = last_serial_ = 0;
    last_frame_ = 0;
    last_raw_time_ = last_source_time_ = 0;
    diagnostics_ = failed_ = false;
    // Never reset next_token_: an old Lease must not alias a later preparation.
}
}
