cmake_minimum_required(VERSION 3.20)
project(nexus_win_native VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

add_library(nexus_win_native STATIC
    src/vigem_bridge.cpp
    src/xinput_dinput_probe.cpp
    src/bluetooth_win32.cpp
    src/system_integration.cpp
)

target_include_directories(nexus_win_native PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/include
)

target_compile_definitions(nexus_win_native PRIVATE
    UNICODE
    _UNICODE
    NOMINMAX
)

if (MSVC)
    target_compile_options(nexus_win_native PRIVATE /W4 /EHsc)
else()
    target_compile_options(nexus_win_native PRIVATE -Wall -Wextra -Wpedantic)
endif()

target_link_libraries(nexus_win_native PUBLIC
    ws2_32
    bthprops
    setupapi
    iphlpapi
    psapi
    shell32
    advapi32
    ole32
    user32
)

add_executable(native_cpp_test
    tests/native_cpp_test.cpp
)
target_link_libraries(native_cpp_test PRIVATE nexus_win_native)

enable_testing()
add_test(NAME native_cpp_smoke COMMAND native_cpp_test)
