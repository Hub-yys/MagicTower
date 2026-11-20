cmake_minimum_required(VERSION 3.20)

project(magictower_core LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# Godot build target: template_debug for the editor, template_release for export.
if(NOT DEFINED GODOTCPP_TARGET)
    set(GODOTCPP_TARGET "template_debug" CACHE STRING "Godot build target")
endif()

# Target API version. This machine runs Godot 4.7.2.
set(GODOTCPP_API_VERSION "4.7" CACHE STRING "Godot API version")

add_subdirectory(godot-cpp)

file(GLOB_RECURSE GAME_SOURCES CONFIGURE_DEPENDS
    "${CMAKE_CURRENT_SOURCE_DIR}/src/*.cpp"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/*.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/*.hpp"
)

add_library(magictower_core SHARED ${GAME_SOURCES})

target_include_directories(magictower_core PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
)

target_link_libraries(magictower_core PRIVATE godot::cpp)

if(MSVC)
    target_compile_options(magictower_core PRIVATE /W3 /utf-8 /std:c++17)
    target_link_options(magictower_core PRIVATE /DEBUG)
else()
    target_compile_options(magictower_core PRIVATE
        -Wall -Wextra -Wno-unused-parameter
    )
endif()

# GDExtension naming contract: lib<name>.<target>.<arch>.<ext>
# Windows: no "lib" prefix -> magictower_core.template_debug.x86_64.dll
set_target_properties(magictower_core PROPERTIES
    PREFIX ""
    SUFFIX ".${GODOTCPP_TARGET}.x86_64.dll"
    LIBRARY_OUTPUT_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/bin"
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/bin"
    FOLDER "game"
)

# ---------------------------------------------------------------------------
# MinGW runtime handling.
# The extension DLL links libwinpthread-1.dll / libstdc++-6.dll / libgcc_s_seh-1.dll
# dynamically. Windows only searches the DLL's own directory / system dirs / PATH
# when resolving those, and the Godot process has no CLion MinGW dir on PATH,
# which shows up as "Error 126" and a silently missing extension class.
# ---------------------------------------------------------------------------
if(MINGW)
    target_link_options(magictower_core PRIVATE -static-libgcc -static-libstdc++)

    get_filename_component(_mingw_bin_dir "${CMAKE_CXX_COMPILER}" DIRECTORY)

    foreach(_dll libwinpthread-1.dll libstdc++-6.dll libgcc_s_seh-1.dll)
        if(EXISTS "${_mingw_bin_dir}/${_dll}")
            add_custom_command(TARGET magictower_core POST_BUILD
                COMMAND ${CMAKE_COMMAND} -E copy_if_different
                        "${_mingw_bin_dir}/${_dll}"
                        "$<TARGET_FILE_DIR:magictower_core>/${_dll}"
                VERBATIM
            )
        endif()
    endforeach()
endif()
