add_executable(f22_radar_task_isolation
    "${CMAKE_CURRENT_LIST_DIR}/radar_task_isolation.cpp"
    "${PROJECT_SOURCE_DIR}/EFM/source/AesaRadar.cpp")
target_compile_features(f22_radar_task_isolation PRIVATE cxx_std_23)
target_compile_definitions(f22_radar_task_isolation PRIVATE NOMINMAX)
if(MSVC)
    target_compile_options(f22_radar_task_isolation PRIVATE /W4 /WX /analyze)
endif()
set_target_properties(f22_radar_task_isolation PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/tests/$<CONFIG>")
foreach(scenario IN ITEMS search priority maintenance cancel boundary)
    add_test(NAME research_radar_task_${scenario}
        COMMAND f22_radar_task_isolation ${scenario})
endforeach()
