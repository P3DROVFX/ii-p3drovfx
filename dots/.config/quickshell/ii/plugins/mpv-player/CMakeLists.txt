cmake_minimum_required(VERSION 3.21)
project(mpv-player LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Gui Quick OpenGL DBus)
find_package(Threads REQUIRED)
find_package(PkgConfig REQUIRED)
pkg_check_modules(MPV REQUIRED IMPORTED_TARGET mpv)

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(mpvplayer
    URI MpvPlayer
    VERSION 1.0
    SHARED
    PLUGIN_TARGET mpvplayer
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/MpvPlayer
    SOURCES
        src/mpvvideo.h
        src/mpvvideo.cpp
        src/seekpreview.h
        src/seekpreview.cpp
        src/mprisplayer.h
        src/mprisplayer.cpp
        src/idleguard.h
        src/idleguard.cpp
)

target_link_libraries(mpvplayer PRIVATE
    Qt6::Gui
    Qt6::Quick
    Qt6::OpenGL
    Qt6::DBus
    Threads::Threads
    PkgConfig::MPV
)

target_include_directories(mpvplayer PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
