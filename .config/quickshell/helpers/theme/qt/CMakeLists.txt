# The purpura Qt platform theme (QT_QPA_PLATFORMTHEME=purpura): qt6ct, with
# its palette recolored live to the shell's highlight color - see
# purpuratheme.cpp. Built by `make -C ~/.config/quickshell/helpers theme`
# (purpura.sh does it), which installs it under ~/.local/lib/purpura.
cmake_minimum_required(VERSION 3.16)
project(purpura-qt-theme LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Core Gui Widgets DBus)
# Since Qt 6.9 a private module has to be asked for by name.
if(Qt6_VERSION VERSION_GREATER_EQUAL 6.9)
    find_package(Qt6 REQUIRED COMPONENTS GuiPrivate)
endif()

add_library(purpura-qt-theme MODULE purpuratheme.cpp purpuratheme.h)
set_target_properties(purpura-qt-theme PROPERTIES OUTPUT_NAME purpura PREFIX "lib")
target_include_directories(purpura-qt-theme PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/..)
target_link_libraries(purpura-qt-theme PRIVATE Qt6::Gui Qt6::GuiPrivate Qt6::Widgets Qt6::DBus)
