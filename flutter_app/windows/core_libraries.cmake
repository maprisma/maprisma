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

add_library(maprisma_windows SHARED runner/windows_terminal.cpp runner/history_file.cpp runner/loopback_owner.cpp runner/dictation_input.cpp)
target_compile_definitions(maprisma_windows PRIVATE _WIN32_WINNT=0x0A00 UNICODE _UNICODE)
target_link_libraries(maprisma_windows PRIVATE advapi32 shell32 iphlpapi ws2_32 winmm dxgi)
