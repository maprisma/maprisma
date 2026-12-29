# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
project(maprisma LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "maprisma")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode for all projects.
add_definitions(-DUNICODE -D_UNICODE)

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)


# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Copy the native assets provided by the build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)
# Flutter's Windows build does not emit version.json in flutter_assets; write it
# from pubspec metadata so the in-app updater and Settings read the true version.
set(_VERSION_JSON "${CMAKE_CURRENT_BINARY_DIR}/version.json")
file(WRITE "${_VERSION_JSON}"
  "{\"app_name\":\"maprisma\",\"version\":\"${FLUTTER_VERSION_MAJOR}.${FLUTTER_VERSION_MINOR}.${FLUTTER_VERSION_PATCH}\",\"build_number\":\"${FLUTTER_VERSION_BUILD}\",\"package_name\":\"maprisma\"}")
install(FILES "${_VERSION_JSON}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)

# The setup worker and the GUI both resolve addons/ from the bundle root.
get_directory_property(FLUTTER_ROOT DIRECTORY flutter DEFINITION FLUTTER_ROOT)
set(CORE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../packages/maprisma_core")
set(WORKER "${CMAKE_CURRENT_BINARY_DIR}/maprisma-core.exe")
file(GLOB_RECURSE CORE_SOURCES CONFIGURE_DEPENDS "${CORE_DIR}/lib/*.dart")
add_custom_command(OUTPUT "${WORKER}"
  COMMAND "${FLUTTER_ROOT}/bin/cache/dart-sdk/bin/dart.exe" compile exe
    "--packages=${CMAKE_CURRENT_SOURCE_DIR}/../.dart_tool/package_config.json"
    "${CORE_DIR}/bin/maprisma-core.dart" -o "${WORKER}"
  DEPENDS ${CORE_SOURCES} "${CORE_DIR}/bin/maprisma-core.dart"
    "${CMAKE_CURRENT_SOURCE_DIR}/../pubspec.lock"
  VERBATIM)
add_custom_target(maprisma_worker ALL DEPENDS "${WORKER}")
add_dependencies(${BINARY_NAME} maprisma_worker)
install(PROGRAMS "${WORKER}" DESTINATION "${CMAKE_INSTALL_PREFIX}/lib" COMPONENT Runtime)

# Pin the signed data pack independently of the app. Each manifest is also
# verified by the core before any adapter can be loaded.
set(PACK "adapters-2.2.14")
set(ARCHIVE "${CMAKE_CURRENT_BINARY_DIR}/${PACK}.zip")
file(DOWNLOAD
  "https://github.com/maprisma/maprisma-addons/releases/download/${PACK}/${PACK}.zip"
  "${ARCHIVE}" TLS_VERIFY ON TIMEOUT 90
  EXPECTED_HASH SHA256=79d5856e5bc75d2b8ab1959e4d3c24167d7527c6fdbe93ac5bdef3909d5b7741)
set(PACK_DIR "${CMAKE_CURRENT_BINARY_DIR}/${PACK}")
file(MAKE_DIRECTORY "${PACK_DIR}")
execute_process(COMMAND "${CMAKE_COMMAND}" -E tar xf "${ARCHIVE}"
  WORKING_DIRECTORY "${PACK_DIR}" RESULT_VARIABLE unpack)
if(NOT unpack EQUAL 0)
  message(FATAL_ERROR "Could not extract signed adapters")
endif()
install(DIRECTORY "${PACK_DIR}/" DESTINATION "${CMAKE_INSTALL_PREFIX}/addons" COMPONENT Runtime)

# Reports and the read-only agent database reader require deserialize, JSON
# and progress callbacks on every supported Windows build.
enable_language(C)
include(FetchContent)
FetchContent_Declare(maprisma_sqlite_source
  URL "https://sqlite.org/2026/sqlite-autoconf-3520000.tar.gz"
  URL_HASH SHA256=f6b50b0c103392af32a8be15b2b9d25959de9a00a70c3979128aafeaa5338b3f)
FetchContent_MakeAvailable(maprisma_sqlite_source)
add_library(maprisma_sqlite SHARED "${maprisma_sqlite_source_SOURCE_DIR}/sqlite3.c")
set_target_properties(maprisma_sqlite PROPERTIES WINDOWS_EXPORT_ALL_SYMBOLS ON)
add_dependencies(${BINARY_NAME} maprisma_sqlite)
install(TARGETS maprisma_sqlite RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}" COMPONENT Runtime)

add_library(maprisma_windows SHARED runner/windows_terminal.cpp runner/history_file.cpp runner/loopback_owner.cpp)
target_compile_definitions(maprisma_windows PRIVATE _WIN32_WINNT=0x0A00)
add_dependencies(${BINARY_NAME} maprisma_windows)
install(TARGETS maprisma_windows RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}" COMPONENT Runtime)
target_link_libraries(maprisma_windows PRIVATE advapi32 shell32 iphlpapi ws2_32)
