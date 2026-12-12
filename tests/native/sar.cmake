# Stored ground-map picture (game art for a cockpit display): scene maths and
# assembly, image builder invariants, parameter protocol / map slots / worker,
# and a timing benchmark. Pure logic; no DLL loading or DCS operation.
function(f22_sar_test target test_name)
    add_executable(${target} ${ARGN})
    target_compile_features(${target} PRIVATE cxx_std_23)
    target_include_directories(${target} PRIVATE "${PROJECT_SOURCE_DIR}/EFM/source")
    target_compile_definitions(${target} PRIVATE NOMINMAX)
    if(MSVC)
        target_compile_options(${target} PRIVATE /W4 /WX /analyze)
    endif()
    set_target_properties(${target} PROPERTIES
        RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/radar/$<CONFIG>")
    add_test(NAME ${test_name} COMMAND ${target})
endfunction()
f22_sar_test(f22_sar_scene sar_scene_assembly "${CMAKE_CURRENT_LIST_DIR}/sar_scene.cpp")
f22_sar_test(f22_sar_builder sar_image_builder "${CMAKE_CURRENT_LIST_DIR}/sar_builder.cpp"
    "${PROJECT_SOURCE_DIR}/EFM/source/SarImageBuilder.cpp" "${PROJECT_SOURCE_DIR}/EFM/source/SarImageObjects.cpp")
f22_sar_test(f22_sar_protocol sar_protocol_slots_worker "${CMAKE_CURRENT_LIST_DIR}/sar_protocol.cpp")
f22_sar_test(f22_sar_benchmark sar_builder_benchmark "${CMAKE_CURRENT_LIST_DIR}/sar_benchmark.cpp"
    "${PROJECT_SOURCE_DIR}/EFM/source/SarImageBuilder.cpp" "${PROJECT_SOURCE_DIR}/EFM/source/SarImageObjects.cpp")
# The timing run must not share cores with the other tests.
set_tests_properties(sar_builder_benchmark sar_image_builder PROPERTIES RUN_SERIAL TRUE)
# Not a test: renders a scene dumped by tools/sar_proto/dump_scene.py to a PGM
# for side-by-side comparison with the Python prototype.
add_executable(f22_sar_render "${CMAKE_CURRENT_LIST_DIR}/sar_render.cpp"
    "${PROJECT_SOURCE_DIR}/EFM/source/SarImageBuilder.cpp" "${PROJECT_SOURCE_DIR}/EFM/source/SarImageObjects.cpp")
target_compile_features(f22_sar_render PRIVATE cxx_std_23)
target_include_directories(f22_sar_render PRIVATE "${PROJECT_SOURCE_DIR}/EFM/source")
target_compile_definitions(f22_sar_render PRIVATE NOMINMAX)
if(MSVC)
    target_compile_options(f22_sar_render PRIVATE /W4 /WX /analyze)
endif()
set_target_properties(f22_sar_render PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/radar/$<CONFIG>")
