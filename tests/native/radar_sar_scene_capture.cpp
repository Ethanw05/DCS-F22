// Standalone schema and real D3D11 WARP copy tests. Not DCS qualification.
#include "../../EFM/source/SarSceneCapture.h"
#include <d3d11sdklayers.h>
#include <cstdio>
#include <cstring>
#include <limits>
#include <vector>
#include <thread>
#include <chrono>

using namespace SarSceneCapture;
using Microsoft::WRL::ComPtr;
namespace {
unsigned checks{}, failures{};
void check(bool value, const char* label) {
    ++checks;
    if (!value) { ++failures; std::printf("FAIL: %s\n", label); }
}
struct NativeOwner { std::uintptr_t table{}; ID3D11Resource* resource{}; };
ID3D11Resource* __fastcall resource_getter(void* owner) {
    return static_cast<NativeOwner*>(owner)->resource;
}
struct Fixture {
    ComPtr<ID3D11Device> device;
    ComPtr<ID3D11DeviceContext> context;
    ComPtr<ID3D11InfoQueue> messages;
    std::array<ComPtr<ID3D11Texture2D>, 3> textures;
    std::array<std::uintptr_t, 3> table{};
    std::array<NativeOwner, 5> owners{};
    Snapshot sample{};
    unsigned snapshots{}, change_at{}, replace_at{};
    bool read_failed{}, snapshot_failed{}, debug{};

    Fixture() {
        D3D_FEATURE_LEVEL feature{};
        auto hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, D3D11_CREATE_DEVICE_DEBUG,
            nullptr, 0, D3D11_SDK_VERSION, &device, &feature, &context);
        debug = SUCCEEDED(hr);
        if (FAILED(hr)) hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, 0,
            nullptr, 0, D3D11_SDK_VERSION, &device, &feature, &context);
        check(SUCCEEDED(hr), "create standalone WARP device");
        if (!device) return;
        if (debug) check(SUCCEEDED(device.As(&messages)), "debug queue");
        table[2] = reinterpret_cast<std::uintptr_t>(&resource_getter);
        for (auto& owner : owners) owner.table = reinterpret_cast<std::uintptr_t>(table.data());
        sample.epoch = 1;
        sample.image_serial = 1;
        sample.source_time = 12;
        sample.frame.graph = 100;
        sample.frame.module = 200;
        sample.frame.descriptors = {300, 400, 500};
        sample.frame.pass_indices = {0, 1, 2, 3, 4};
        sample.frame.shadow_count = 3;
        for (unsigned i = 0; i < 5; ++i) sample.frame.owners[i] = reinterpret_cast<std::uintptr_t>(&owners[i]);
        for (unsigned i = 0; i < 4; ++i) sample.frame.scene.projection[i * 5] = sample.frame.scene.inverse[i * 5] = 1;
        sample.frame.scene.frame_sequence = 5;
        sample.frame.scene.model_time_raw = 22;
        sample.frame.shadows.fill(sample.frame.scene);
        make_textures();
    }

    void make_textures(DXGI_FORMAT depth = DXGI_FORMAT_R32_TYPELESS) {
        std::vector<float> pixels(512 * 512 * 2);
        for (unsigned p = 0; p < 3; ++p) {
            D3D11_TEXTURE2D_DESC d{};
            d.Width = d.Height = 512;
            d.MipLevels = d.SampleDesc.Count = 1;
            d.ArraySize = p == 2 ? 3 : 1;
            d.Format = p == 0 ? DXGI_FORMAT_R32G32_FLOAT : depth;
            d.BindFlags = p == 0 ? D3D11_BIND_RENDER_TARGET : D3D11_BIND_DEPTH_STENCIL;
            const unsigned components = p == 0 ? 2 : 1;
            for (unsigned i = 0; i < 512 * 512 * components; ++i)
                pixels[i] = p == 0 ? ((i % 2) ? 3.f : 2.f) : (p == 1 ? .25f : .75f);
            std::array<D3D11_SUBRESOURCE_DATA, 3> data{};
            for (auto& item : data) { item.pSysMem = pixels.data(); item.SysMemPitch = 512 * components * 4; }
            textures[p].Reset();
            check(SUCCEEDED(device->CreateTexture2D(&d, data.data(), &textures[p])), "create source fixture");
            owners[p].resource = textures[p].Get();
        }
    }

    void advance() {
        ++sample.image_serial;
        sample.source_time += .1;
        ++sample.frame.scene.frame_sequence;
        sample.frame.scene.model_time_raw += .1;
        sample.frame.shadows.fill(sample.frame.scene);
    }
    static bool read(void* user, std::uintptr_t address, void* out, std::size_t size) noexcept {
        const auto& f = *static_cast<Fixture*>(user);
        if (f.read_failed) return false;
        const auto in = [address, size](std::uintptr_t begin, std::size_t length) {
            return address >= begin && size <= length && address - begin <= length - size;
        };
        if (!in(reinterpret_cast<std::uintptr_t>(f.owners.data()), sizeof(f.owners))
            && !in(reinterpret_cast<std::uintptr_t>(f.table.data()), sizeof(f.table))) return false;
        std::memcpy(out, reinterpret_cast<void*>(address), size);
        return true;
    }
    static bool snapshot(void* user, Snapshot& out) noexcept {
        auto& f = *static_cast<Fixture*>(user);
        ++f.snapshots;
        out = f.sample;
        if (f.change_at == f.snapshots) ++out.image_serial;
        if (f.replace_at == f.snapshots) f.owners[0].resource = nullptr;
        return !f.snapshot_failed;
    }
    NativeAccess access() {
        return {this, &read, &snapshot, reinterpret_cast<std::uintptr_t>(&resource_getter) - 0x47c00};
    }
    void drain(Capture& capture) {
        // Harness owns its context and may flush/wait. Production adapter does neither.
        context->Flush();
        Result status = Result::pending;
        for (unsigned i = 0; i < 2000 && status == Result::pending; ++i) {
            status = capture.poll();
            if (status == Result::pending) std::this_thread::sleep_for(std::chrono::milliseconds(1));
        }
        check(status == Result::ok, "bounded standalone completion");
    }
    void errors() {
        if (!messages) return;
        const auto count = messages->GetNumStoredMessagesAllowedByRetrievalFilter();
        bool clean = true;
        for (UINT64 i = 0; i < count && i < 256; ++i) {
            SIZE_T size{};
            if (FAILED(messages->GetMessage(i, nullptr, &size))) { clean = false; break; }
            std::vector<unsigned char> bytes(size);
            auto* msg = reinterpret_cast<D3D11_MESSAGE*>(bytes.data());
            if (FAILED(messages->GetMessage(i, msg, &size))) { clean = false; break; }
            if (msg->Severity <= D3D11_MESSAGE_SEVERITY_WARNING) {
                clean = false;
                std::printf("D3D: %s\n", msg->pDescription);
            }
        }
        check(clean && count < 256, "D3D debug queue has no warnings/errors");
    }
};

void layout_schema(Fixture& f) {
    D3D11_TEXTURE2D_DESC base{};
    f.textures[0]->GetDesc(&base);
    check(valid_layout(base, Plane::radiance), "RG32F admitted");
    for (unsigned mutation = 0; mutation < 10; ++mutation) {
        auto d = base;
        switch (mutation) {
        case 0: d.Width = 1024; break;
        case 1: d.Height = 0; break;
        case 2: d.MipLevels = 2; break;
        case 3: d.ArraySize = 3; break;
        case 4: d.Format = DXGI_FORMAT_R16G16_FLOAT; break;
        case 5: d.SampleDesc.Count = 4; break;
        case 6: d.SampleDesc.Quality = 1; break;
        case 7: d.Usage = D3D11_USAGE_STAGING; break;
        case 8: d.CPUAccessFlags = D3D11_CPU_ACCESS_READ; break;
        case 9: d.MiscFlags = D3D11_RESOURCE_MISC_SHARED; break;
        }
        check(!valid_layout(d, Plane::radiance), "layout mismatch rejected");
    }
    f.textures[1]->GetDesc(&base);
    check(valid_layout(base, Plane::depth), "typeless depth admitted");
    base.Format = DXGI_FORMAT_D32_FLOAT;
    check(valid_layout(base, Plane::depth), "D32 copy-compatible admitted");
    base.Format = DXGI_FORMAT_R32_FLOAT;
    check(!valid_layout(base, Plane::depth), "unqualified typed depth rejected");
    check(!valid_layout(base, static_cast<Plane>(3)), "invalid plane rejected");
}

void snapshot_schema(Fixture& f) {
    check(valid_snapshot(f.sample), "valid metadata");
    for (unsigned mutation = 0; mutation < 12; ++mutation) {
        auto s = f.sample;
        switch (mutation) {
        case 0: s.epoch = 0; break;
        case 1: s.image_serial = 0; break;
        case 2: s.source_time = std::numeric_limits<double>::quiet_NaN(); break;
        case 3: s.source_time = -1; break;
        case 4: s.frame.graph = 0; break;
        case 5: s.frame.module = 0; break;
        case 6: s.frame.shadow_count = 4; break;
        case 7: s.frame.scene.inverse[0] = 2; break;
        case 8: s.frame.antenna[0] = 1; break;
        case 9: s.frame.shadows[2].frame_sequence++; break;
        case 10: s.frame.descriptors[1] = 0; break;
        case 11: s.frame.owners[4] = s.frame.owners[0]; break;
        }
        check(!valid_snapshot(s), "invalid metadata rejected");
        check(!same_snapshot(s, f.sample), "changed metadata detected");
    }
}

void diagnostic_checks(Capture& capture, const Lease& lease) {
    Pixel value{};
    check(capture.diagnostic_pixel(lease, Plane::radiance, 0, 511, 511, value) == Result::ok
        && value.first == 2 && value.second == 3, "RG32F copied exactly");
    check(capture.diagnostic_pixel(lease, Plane::depth, 0, 23, 45, value) == Result::ok
        && value.first == .25f && value.second == 0, "depth copied exactly");
    for (unsigned layer = 0; layer < 3; ++layer) check(capture.diagnostic_pixel(lease, Plane::shadow, layer, 0, 0, value)
        == Result::ok && value.first == .75f, "shadow layer copied exactly");
    check(capture.diagnostic_pixel(lease, Plane::depth, 1, 0, 0, value) == Result::invalid, "diagnostic layer bounds");
    check(capture.diagnostic_pixel(lease, Plane::depth, 0, 512, 0, value) == Result::invalid, "diagnostic pixel bounds");
    std::array<SamplePoint, 65> points{};
    std::array<Pixel, 65> samples{};
    for (unsigned i = 0; i < 64; ++i) points[i] = {(i % 8) * 73, (i / 8) * 73};
    check(capture.diagnostic_samples(lease, Plane::radiance, 0, {points.data(), 64}, {samples.data(), 64})
        == Result::ok, "bounded grid uses one map");
    bool exact = true;
    for (unsigned i = 0; i < 64; ++i) exact = exact && samples[i].first == 2 && samples[i].second == 3;
    check(exact, "all grid samples copied exactly");
    check(capture.diagnostic_samples(lease, Plane::depth, 0, points, samples) == Result::invalid, "65 samples rejected");
    check(capture.diagnostic_samples(lease, Plane::depth, 0, {}, {}) == Result::invalid, "empty grid rejected");
    check(capture.diagnostic_samples(lease, Plane::depth, 0, {points.data(), 1}, {}) == Result::invalid, "mismatched spans rejected");
}

void copy_and_queue(Fixture& f) {
    Capture capture;
    Lease lease{};
    check(capture.idle(), "unprepared slots idle");
    check(capture.capture(f.sample, f.access()) == Result::unavailable, "unprepared admission");
    check(capture.prepare(f.device.Get(), f.context.Get(), true) == Result::ok, "prepare all slots");
    check(capture.prepare(f.device.Get(), f.context.Get()) == Result::invalid, "cannot reprepare active owner");
    check(capture.begin_epoch(0) == Result::invalid, "zero epoch rejected");
    check(capture.begin_epoch(1) == Result::ok, "begin epoch");
    check(capture.capture(f.sample, f.access()) == Result::ok, "copy admitted");
    check(!capture.idle(), "pending copies not idle");
    check(capture.acquire(lease) == Result::pending, "no publication until poll observes completion");
    check(capture.capture(f.sample, f.access()) == Result::stale, "duplicate source rejected");
    f.drain(capture);
    check(capture.acquire(lease) == Result::ok && capture.current(lease), "immutable completed lease");
    auto changed = lease;
    changed.source.frame.scene.world_origin[0] += 1;
    check(!capture.current(changed), "caller cannot change leased camera metadata");
    changed = lease; changed.source.source_time += 1;
    check(!capture.current(changed), "caller cannot renew leased source time");
    changed = lease; changed.textures[0] = nullptr;
    check(!capture.current(changed), "caller cannot replace leased texture");
    changed = lease; changed.views[0] = nullptr;
    check(!capture.current(changed), "caller cannot replace leased shader view");
    check(lease.source.source_time == 12 && lease.source.frame.scene.model_time_raw == 22, "clocks retained separately");
    check(!lease.source.frame.graph && !lease.source.frame.module && !lease.source.frame.owners[0]
        && !lease.source.frame.descriptors[0], "native borrowed pointers removed");
    diagnostic_checks(capture, lease);
    Pixel value{};
    for (unsigned i = 0; i < 2; ++i) { f.advance(); check(capture.capture(f.sample, f.access()) == Result::ok, "fill fixed slots"); }
    f.advance();
    check(capture.capture(f.sample, f.access()) == Result::full, "full queue rejects without overwrite");
    capture.cancel();
    check(!capture.idle(), "cancel waits for query retirement and consumer release");
    check(!capture.current(lease), "cancel revokes lease");
    check(capture.diagnostic_pixel(lease, Plane::depth, 0, 0, 0, value) == Result::unavailable, "revoked data inaccessible");
    check(capture.release(lease) == Result::ok, "revoked consumer release fences reads");
    check(capture.release(lease) == Result::invalid, "double release rejected");
    f.drain(capture);
    check(capture.idle(), "canceled queries and released lease fully retired");
    check(capture.begin_epoch(2) == Result::ok, "new epoch after retire");
    check(capture.capture(f.sample, f.access()) == Result::stale, "old epoch rejected");
    check(capture.begin_epoch(1) == Result::stale, "epoch rewind rejected");
    f.sample.epoch = 2;
    check(capture.capture(f.sample, f.access()) == Result::ok, "new epoch accepted");
    f.drain(capture);
    Lease next{};
    check(capture.acquire(next) == Result::ok && next.token != lease.token, "lease token cannot alias");
    check(capture.release(lease) == Result::invalid, "stale token rejected");
    check(capture.release(next) == Result::ok, "release fresh lease");
    f.drain(capture);
    ++f.sample.frame.scene.frame_sequence;
    f.sample.frame.shadows.fill(f.sample.frame.scene);
    check(capture.capture(f.sample, f.access()) == Result::ok, "new render frame can reuse held camera serial/time");
    f.drain(capture);
    check(capture.acquire(next) == Result::ok, "held camera capture completed");
    check(capture.release(next) == Result::ok, "held camera release");
    f.drain(capture);
    auto old = f.sample;
    --old.frame.scene.frame_sequence;
    old.frame.shadows.fill(old.frame.scene);
    check(capture.capture(old, f.access()) == Result::stale, "render frame rewind rejected");
    capture.cancel();
    check(capture.begin_epoch(3) == Result::ok, "new epoch can start before capture");
    capture.cancel();
    check(capture.begin_epoch(2) == Result::stale, "uncaptured epoch cannot rewind after cancel");
    capture.shutdown();
    check(!capture.current(next) && !capture.prepared() && capture.idle(), "shutdown withdraws resources");
}

void rejection(Fixture& f) {
    Capture capture;
    check(capture.prepare(f.device.Get(), f.context.Get()) == Result::ok, "prepare without diagnostic copies");
    check(capture.begin_epoch(f.sample.epoch) == Result::ok, "begin rejection epoch");
    f.advance();
    f.read_failed = true;
    check(capture.capture(f.sample, f.access()) == Result::native_error, "partial private read rejected");
    f.read_failed = false;
    auto access = f.access();
    ++access.backend_base;
    check(capture.capture(f.sample, access) == Result::native_error, "wrong getter profile rejected");
    f.snapshot_failed = true;
    check(capture.capture(f.sample, f.access()) == Result::changed, "unavailable snapshot rejected");
    f.snapshot_failed = false;
    f.change_at = f.snapshots + 1;
    check(capture.capture(f.sample, f.access()) == Result::changed, "precopy changed snapshot rejected");
    f.change_at = f.snapshots + 2;
    check(capture.capture(f.sample, f.access()) == Result::changed, "postcopy changed snapshot retired");
    f.drain(capture);
    Lease lease{};
    check(capture.acquire(lease) == Result::pending, "changed copy never published");
    f.change_at = 0;
    f.replace_at = f.snapshots + 2;
    check(capture.capture(f.sample, f.access()) == Result::changed, "native resource replacement after copy rejected");
    f.replace_at = 0;
    f.owners[0].resource = f.textures[0].Get();
    f.drain(capture);
    check(capture.acquire(lease) == Result::pending, "replaced native resource never published");
    f.owners[1].resource = f.owners[0].resource;
    check(capture.capture(f.sample, f.access()) == Result::invalid, "wrong source shape rejected");
    f.owners[1].resource = f.textures[1].Get();
    f.owners[0].resource = nullptr;
    check(capture.capture(f.sample, f.access()) == Result::native_error, "null native resource rejected");
    f.owners[0].resource = f.textures[0].Get();
    Fixture other;
    f.owners[0].resource = other.textures[0].Get();
    check(capture.capture(f.sample, f.access()) == Result::device_error, "cross-device resource rejected");
    f.owners[0].resource = f.textures[0].Get();
    f.make_textures(DXGI_FORMAT_D32_FLOAT);
    check(capture.capture(f.sample, f.access()) == Result::ok, "D32 source copied to typeless destination");
    f.drain(capture);
    check(capture.acquire(lease) == Result::ok, "D32 result completed");
    Pixel pixel{};
    check(capture.diagnostic_pixel(lease, Plane::depth, 0, 0, 0, pixel) == Result::unavailable, "diagnostics truly optional");
    check(capture.release(lease) == Result::ok, "release D32 result");
    f.drain(capture);
    capture.shutdown();
    other.errors();
}

void ready_retirement(Fixture& f) {
    Capture capture;
    Lease lease{};
    check(capture.begin_epoch(1) == Result::unavailable, "cannot activate unprepared owner");
    check(capture.acquire(lease) == Result::unavailable, "unprepared acquire");
    check(capture.prepare(nullptr, f.context.Get()) == Result::invalid, "missing device rejected");
    ComPtr<ID3D11DeviceContext> deferred;
    check(SUCCEEDED(f.device->CreateDeferredContext(0, &deferred)), "fixture deferred context");
    check(capture.prepare(f.device.Get(), deferred.Get()) == Result::invalid, "deferred context rejected");
    check(capture.prepare(f.device.Get(), f.context.Get()) == Result::ok, "retirement fixture prepared");
    check(capture.begin_epoch(f.sample.epoch) == Result::ok, "retirement epoch");
    const auto first = f.sample.image_serial;
    for (unsigned i = 0; i < 3; ++i) {
        check(capture.capture(f.sample, f.access()) == Result::ok, "three pending scenes");
        f.advance();
    }
    f.drain(capture);
    check(capture.acquire(lease) == Result::ok && lease.source.image_serial == first, "oldest completed scene first");
    capture.cancel();
    check(!capture.idle(), "revoked consumer holds slot after ready peers retired");
    f.drain(capture);
    check(!capture.idle(), "poll cannot silently free consumer lease");
    check(capture.release(lease) == Result::ok, "last consumer releases");
    f.drain(capture);
    check(capture.idle(), "all ready/pending/leased states retired");
    capture.shutdown();
}
}

void predicated_copy() {
    Fixture f;
    if (!f.device) return;
    Capture capture;
    check(capture.prepare(f.device.Get(), f.context.Get(), true) == Result::ok, "prepare predication fixture");
    check(capture.begin_epoch(1) == Result::ok, "predication epoch");
    D3D11_QUERY_DESC descriptor{D3D11_QUERY_OCCLUSION_PREDICATE, 0};
    ComPtr<ID3D11Predicate> predicate;
    check(SUCCEEDED(f.device->CreatePredicate(&descriptor, &predicate)), "create host predicate");
    if (!predicate) return;
    f.context->Begin(predicate.Get());
    f.context->End(predicate.Get()); // No drawing: predicate result FALSE.
    f.context->Flush();
    BOOL result = TRUE;
    HRESULT ready = S_FALSE;
    for (unsigned i = 0; i < 2000 && ready == S_FALSE; ++i) {
        ready = f.context->GetData(predicate.Get(), &result, sizeof(result), D3D11_ASYNC_GETDATA_DONOTFLUSH);
        if (ready == S_FALSE) std::this_thread::sleep_for(std::chrono::milliseconds(1));
    }
    check(ready == S_OK && !result, "issued false occlusion predicate");
    f.context->SetPredication(predicate.Get(), TRUE);
    check(capture.capture(f.sample, f.access()) == Result::ok, "copy executes under false host predicate");
    ComPtr<ID3D11Predicate> restored;
    BOOL restored_value = FALSE;
    f.context->GetPredication(&restored, &restored_value);
    check(restored.Get() == predicate.Get() && restored_value, "copy restores predicate and comparison");
    f.drain(capture);
    Lease lease;
    check(capture.acquire(lease) == Result::ok, "predicated copy completed");
    diagnostic_checks(capture, lease); // Verify actual data, not merely the event.
    check(capture.release(lease) == Result::ok, "consumer fence bypasses host predicate");
    restored.Reset(); f.context->GetPredication(&restored, &restored_value);
    check(restored.Get() == predicate.Get() && restored_value, "release restores host predicate");
    f.context->SetPredication(nullptr, FALSE);
    f.drain(capture);
    capture.shutdown();
    f.errors();
}

int main() {
    predicated_copy();
    Fixture fixture;
    if (fixture.device) {
        layout_schema(fixture);
        snapshot_schema(fixture);
        copy_and_queue(fixture);
        rejection(fixture);
        ready_retirement(fixture);
        fixture.errors();
    }
    std::printf("SAR scene capture: %u checks, %u failures; WARP debug=%u\n", checks, failures, fixture.debug ? 1u : 0u);
    return failures ? 1 : 0;
}
