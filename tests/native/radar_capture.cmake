# Opt-in ground-radar texture capture: plan, sequencing, report and the actual
# owner callbacks with no renderer present. No DLL loading or DCS operation.
add_executable(f22_radar_capture "${CMAKE_CURRENT_LIST_DIR}/radar_capture.cpp")
target_compile_features(f22_radar_capture PRIVATE cxx_std_23)
target_include_directories(f22_radar_capture PRIVATE
    "${PROJECT_SOURCE_DIR}/EFM/include" "${PROJECT_SOURCE_DIR}/EFM/source")
target_compile_definitions(f22_radar_capture PRIVATE NOMINMAX)
if(MSVC)
    target_compile_options(f22_radar_capture PRIVATE /W4 /WX /analyze)
endif()
set_target_properties(f22_radar_capture PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/radar/$<CONFIG>")
add_test(NAME radar_texture_capture COMMAND f22_radar_capture)
