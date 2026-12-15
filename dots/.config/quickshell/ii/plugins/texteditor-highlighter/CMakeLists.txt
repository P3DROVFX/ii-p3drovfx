cmake_minimum_required(VERSION 3.21)
project(texteditor-highlighter LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 6.5 REQUIRED COMPONENTS Gui Quick)

qt_policy(SET QTP0001 NEW)
qt_add_qml_module(texteditorhighlighter
    URI TextEditorHighlighter
    VERSION 1.0
    SHARED
    PLUGIN_TARGET texteditorhighlighter
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/TextEditorHighlighter
    SOURCES
        src/markdownhighlighter.h
        src/markdownhighlighter.cpp
)

target_link_libraries(texteditorhighlighter PRIVATE Qt6::Gui Qt6::Quick)
target_include_directories(texteditorhighlighter PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/src)
