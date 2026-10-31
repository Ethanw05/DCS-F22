#include "SarGpuShaders.h"
#include "SarRange_prepare.h"
#include "SarRange_vs.h"
#include "SarRange_ps.h"
#include "SarRange_form.h"
namespace SarGpuProfiles {
ShaderSet compiled_shaders() noexcept {
    return {
        std::as_bytes(std::span{f22_sar_prepare}), std::as_bytes(std::span{f22_sar_vs}),
        std::as_bytes(std::span{f22_sar_ps}), std::as_bytes(std::span{f22_sar_form})};
}
}
