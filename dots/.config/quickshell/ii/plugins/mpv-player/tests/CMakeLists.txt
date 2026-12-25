cmake_minimum_required(VERSION 3.21)
project(mpv-player-tests LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Gui Quick Qml DBus)

add_executable(mpvplayer_test main.cpp)
target_link_libraries(mpvplayer_test PRIVATE Qt6::Gui Qt6::Quick Qt6::Qml Qt6::DBus)
