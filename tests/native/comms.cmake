# Actual native COM adapter with independent fake native/parameter contracts.
add_executable(f22_native_comms "${CMAKE_CURRENT_LIST_DIR}/comms.cpp")
target_compile_features(f22_native_comms PRIVATE cxx_std_23)
target_include_directories(f22_native_comms PRIVATE "${PROJECT_SOURCE_DIR}/EFM/include")
target_compile_definitions(f22_native_comms PRIVATE NOMINMAX)
if(MSVC)
    target_compile_options(f22_native_comms PRIVATE /W4 /WX /analyze)
endif()
add_test(NAME replacement_native_comms COMMAND f22_native_comms)
