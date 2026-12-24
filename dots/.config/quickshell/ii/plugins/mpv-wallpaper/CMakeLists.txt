cmake_minimum_required(VERSION 3.21)
project(mpv-wallpaper LANGUAGES CXX)

# QML module `MpvWallpaper`: one item, MpvItem, that plays a looping, muted video
# in the Qt Quick scene graph (OpenGL). The module kept its name (and the item its
# API) from when it wrapped libmpv, so builds of either kind work with the same
# QML; since then it decodes with FFmpeg's libraries directly (see
# src/sharedvideo.h for why). Built and installed by
# scripts/videos/build-mpv-wallpaper-plugin.sh (Settings → Background → Video
# Wallpapers shows the same steps).

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Gui Quick)
find_package(Threads REQUIRED)
find_package(PkgConfig REQUIRED)
pkg_check_modules(FFMPEG REQUIRED IMPORTED_TARGET libavformat libavcodec libavutil libswscale)
# Optional: lets Intel GPUs write pictures into our memory (VaapiPool).
pkg_check_modules(LIBVA IMPORTED_TARGET libva>=1.10)

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(mpvwallpaper
    URI MpvWallpaper
    VERSION 1.0
    SHARED
    PLUGIN_TARGET mpvwallpaper
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/MpvWallpaper
    SOURCES
        src/mpvitem.h
        src/mpvitem.cpp
        src/sharedvideo.h
        src/sharedvideo.cpp
        src/videonode.h
        src/videonode.cpp
        src/edgebluritem.h
        src/edgebluritem.cpp
)

# Compiled shaders are committed, so building needs no Qt Shader Tools. After an edit:
#   qsb-qt6 --glsl "100 es,120,150" --hlsl 50 --msl 12 -o video.frag.qsb video.frag
# Vertex shaders also need -b, the scene graph's batching variant. The edge blur reads
# mipmaps explicitly, so its targets are only "300 es,150".
qt_add_resources(mpvwallpaper "video_shaders"
    PREFIX "/mpvwallpaper"
    FILES
        shaders/video.vert.qsb
        shaders/video.frag.qsb
        shaders/edgeblur.vert.qsb
        shaders/edgeblur.frag.qsb
)

target_link_libraries(mpvwallpaper PRIVATE Qt6::Gui Qt6::Quick Threads::Threads PkgConfig::FFMPEG)
if(LIBVA_FOUND)
    target_link_libraries(mpvwallpaper PRIVATE PkgConfig::LIBVA)
    target_compile_definitions(mpvwallpaper PRIVATE HAVE_LIBVA)
endif()

# The generated type registration includes <mpvitem.h> by bare name.
target_include_directories(mpvwallpaper PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
