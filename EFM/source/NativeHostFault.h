// GPL-3.0-or-later. Contain faults crossing private simulator callback boundaries.
#pragma once
#include <Windows.h>

namespace NativeHostFault {
inline int filter(unsigned code) noexcept {
    return code == EXCEPTION_BREAKPOINT || code == EXCEPTION_SINGLE_STEP
        ? EXCEPTION_CONTINUE_SEARCH : EXCEPTION_EXECUTE_HANDLER;
}
}
