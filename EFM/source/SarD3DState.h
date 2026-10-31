// GPL-3.0-or-later. Scoped preservation of borrowed host predication.
#pragma once
#include <d3d11.h>
#include <wrl/client.h>
namespace SarD3DState {
class Unpredicated final {
public:
    explicit Unpredicated(ID3D11DeviceContext* context) noexcept : context_(context) {
        context_->GetPredication(&predicate_, &value_);
        context_->SetPredication(nullptr, FALSE);
    }
    ~Unpredicated() { context_->SetPredication(predicate_.Get(), value_); }
    Unpredicated(const Unpredicated&) = delete;
    Unpredicated& operator=(const Unpredicated&) = delete;
private:
    ID3D11DeviceContext* context_{};
    Microsoft::WRL::ComPtr<ID3D11Predicate> predicate_;
    BOOL value_{};
};
}
