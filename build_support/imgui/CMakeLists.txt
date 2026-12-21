cmake_minimum_required(VERSION 3.20)
project(shen_imgui LANGUAGES CXX)

if(NOT DEFINED IMGUI_SOURCE_DIR OR NOT DEFINED IMGUI_OUTPUT_DIR)
    message(FATAL_ERROR "IMGUI_SOURCE_DIR and IMGUI_OUTPUT_DIR are required")
endif()

find_package(Freetype REQUIRED)
add_subdirectory("${IMGUI_SOURCE_DIR}/godot-cpp" godot-cpp)

file(GLOB extension_sources CONFIGURE_DEPENDS
    "${IMGUI_SOURCE_DIR}/src/*.cpp"
    "${IMGUI_SOURCE_DIR}/imgui/*.cpp"
)
add_library(shen_imgui SHARED
    ${extension_sources}
    "${IMGUI_SOURCE_DIR}/imgui/misc/freetype/imgui_freetype.cpp"
    "${IMGUI_SOURCE_DIR}/gen/cimgui.cpp"
)
target_compile_features(shen_imgui PRIVATE cxx_std_20)
target_compile_definitions(shen_imgui PRIVATE
    IMGUI_USER_CONFIG="imconfig-godot.h"
    IMGUI_ENABLE_FREETYPE
    IGN_EXPORT
)
target_include_directories(shen_imgui PRIVATE
    "${IMGUI_SOURCE_DIR}/src"
    "${IMGUI_SOURCE_DIR}/imgui"
    "${IMGUI_SOURCE_DIR}/include"
    "${IMGUI_SOURCE_DIR}/gen"
)
target_link_libraries(shen_imgui PRIVATE godot-cpp Freetype::Freetype)
set_target_properties(shen_imgui PROPERTIES
    OUTPUT_NAME "imgui-godot-native.linux.debug.x86_64"
    LIBRARY_OUTPUT_DIRECTORY "${IMGUI_OUTPUT_DIR}"
)
