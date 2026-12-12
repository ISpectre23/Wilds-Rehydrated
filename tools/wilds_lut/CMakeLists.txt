cmake_minimum_required(VERSION 3.16)
project(wilds_lut LANGUAGES CXX)

add_library(wilds_lut STATIC wilds_lut.cpp)
target_compile_features(wilds_lut PUBLIC cxx_std_17)
target_include_directories(wilds_lut PUBLIC ${CMAKE_CURRENT_SOURCE_DIR})
if(MSVC)
    target_compile_options(wilds_lut PRIVATE /W4 /fp:strict)
else()
    target_compile_options(wilds_lut PRIVATE -Wall -Wextra -Wpedantic -ffp-contract=off)
endif()

option(WILDS_LUT_BUILD_CLI "Build the converter test driver" ON)
if(WILDS_LUT_BUILD_CLI)
    add_executable(wilds_lut_cli cli.cpp)
    target_link_libraries(wilds_lut_cli PRIVATE wilds_lut)
endif()

