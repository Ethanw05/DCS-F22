add_executable(f22_radar_range "${CMAKE_CURRENT_LIST_DIR}/radar_range.cpp"
    "${PROJECT_SOURCE_DIR}/EFM/source/AesaRadar.cpp")
target_compile_features(f22_radar_range PRIVATE cxx_std_23)
target_compile_definitions(f22_radar_range PRIVATE NOMINMAX)
if(MSVC)
    target_compile_options(f22_radar_range PRIVATE /W4 /WX /analyze)
endif()
set_target_properties(f22_radar_range PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/tests/$<CONFIG>")
add_test(NAME replacement_radar_range COMMAND f22_radar_range)
