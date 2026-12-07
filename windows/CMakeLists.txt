cmake_minimum_required(VERSION 3.20)
project(nexus_windows_apps VERSION 1.0.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(ROOT_DIR "${CMAKE_CURRENT_SOURCE_DIR}/..")
set(RUST_TARGET_DIR "${ROOT_DIR}/core-rust/target/release" CACHE PATH "Rust release target directory")
set(NATIVE_CPP_BUILD "${ROOT_DIR}/native-cpp/build" CACHE PATH "native-cpp build directory")

if (MSVC)
    set(NEXUS_ENGINE_LIB "${RUST_TARGET_DIR}/nexus_engine.lib")
    set(NEXUS_NATIVE_LIB "${NATIVE_CPP_BUILD}/Release/nexus_win_native.lib")
    if (NOT EXISTS "${NEXUS_NATIVE_LIB}")
        set(NEXUS_NATIVE_LIB "${NATIVE_CPP_BUILD}/nexus_win_native.lib")
    endif()
else()
    set(NEXUS_ENGINE_LIB "${RUST_TARGET_DIR}/libnexus_engine.a")
    set(NEXUS_NATIVE_LIB "${NATIVE_CPP_BUILD}/libnexus_win_native.a")
endif()

add_executable(nexus-gamebridge WIN32
    src/main.cpp
    res/nexus.rc
)
target_include_directories(nexus-gamebridge PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}/include
    ${ROOT_DIR}/native-cpp/include
)
target_compile_definitions(nexus-gamebridge PRIVATE UNICODE _UNICODE NOMINMAX)
if (MSVC)
    target_compile_options(nexus-gamebridge PRIVATE /W4 /EHsc)
else()
    target_compile_options(nexus-gamebridge PRIVATE -Wall -Wextra -municode)
    target_link_options(nexus-gamebridge PRIVATE -municode -static -static-libgcc -static-libstdc++)
endif()
target_link_libraries(nexus-gamebridge PRIVATE
    "${NEXUS_ENGINE_LIB}"
    "${NEXUS_NATIVE_LIB}"
    synchronization
    gdiplus
    dwmapi
    ws2_32
    bthprops
    setupapi
    iphlpapi
    psapi
    shell32
    advapi32
    ole32
    user32
    bcrypt
    userenv
    ntdll
)

add_executable(nexus-controller-tester WIN32
    src/tester_main.cpp
    res/nexus.rc
)
target_include_directories(nexus-controller-tester PRIVATE
    ${ROOT_DIR}/native-cpp/include
    ${CMAKE_CURRENT_SOURCE_DIR}/src
)
target_compile_definitions(nexus-controller-tester PRIVATE UNICODE _UNICODE NOMINMAX)
if (MSVC)
    target_compile_options(nexus-controller-tester PRIVATE /W4 /EHsc)
else()
    target_compile_options(nexus-controller-tester PRIVATE -Wall -Wextra -municode)
    target_link_options(nexus-controller-tester PRIVATE -municode -static -static-libgcc -static-libstdc++)
endif()
target_link_libraries(nexus-controller-tester PRIVATE
    "${NEXUS_NATIVE_LIB}"
    gdiplus
    dwmapi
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
