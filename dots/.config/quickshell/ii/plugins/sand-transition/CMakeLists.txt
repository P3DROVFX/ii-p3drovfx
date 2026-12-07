cmake_minimum_required(VERSION 3.21)
project(sand-transition LANGUAGES CXX)

# QML module `SandTransition`: GPU particle wallpaper transitions (Sand family
# ported from skwd-paper, MIT License) rendered natively inside the Qt Quick
# scene graph (RHI: OpenGL / Vulkan).
# Built and installed by scripts/wallpapers/build-sand-transition-plugin.sh.

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Gui Quick)

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(sandtransition
    URI SandTransition
    VERSION 1.0
    SHARED
    PLUGIN_TARGET sandtransition
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/SandTransition
    SOURCES
        src/sandtransitionitem.h
        src/sandtransitionitem.cpp
)

qt_add_resources(sandtransition "sand_shaders"
    PREFIX "/sandtransition"
    FILES
        shaders/sand_base.vert.qsb
        shaders/sand_base.frag.qsb
        shaders/sand_grain.vert.qsb
        shaders/sand_grain.frag.qsb
)

target_link_libraries(sandtransition PRIVATE Qt6::Gui Qt6::Quick)
target_include_directories(sandtransition PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
