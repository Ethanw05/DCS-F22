# Native tactical acceptance and its offline Python differential port.
set(tactical_sources
    "${PROJECT_SOURCE_DIR}/EFM/source/TacticalFusion.cpp"
    "${PROJECT_SOURCE_DIR}/EFM/source/TacticalSnapshots.cpp"
    "${PROJECT_SOURCE_DIR}/EFM/source/TacticalPresentation.cpp"
    "${PROJECT_SOURCE_DIR}/EFM/source/TacticalDefense.cpp")
add_executable(f22_tactical_fusion "${CMAKE_CURRENT_LIST_DIR}/tactical_fusion.cpp"
    "${PROJECT_SOURCE_DIR}/EFM/source/TacticalFusion.cpp")
add_library(f22_tactical_test SHARED "${PROJECT_SOURCE_DIR}/tests/native_tactical_bridge.cpp" ${tactical_sources})
foreach(target IN ITEMS f22_tactical_fusion f22_tactical_test)
    target_compile_features(${target} PRIVATE cxx_std_23)
    target_compile_definitions(${target} PRIVATE NOMINMAX)
    if(MSVC)
        target_compile_options(${target} PRIVATE /W4 /WX /analyze)
    endif()
endforeach()
add_test(NAME replacement_tactical_fusion COMMAND f22_tactical_fusion)
