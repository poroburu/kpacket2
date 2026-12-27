####################################################################################################
# Ashita - Copyright (c) 2023 Ashita Development Team
# Contact: https://www.ashitaxi.com/
# Contact: https://discord.gg/Ashita
#
# This file is part of Ashita.
#
# Ashita is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# Ashita is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with Ashita.  If not, see <https://www.gnu.org/licenses/>.
####################################################################################################

cmake_minimum_required(VERSION 3.22)

# Set the project..
set(ASHITA_PROJECT_NAME "kpacket")
project(${ASHITA_PROJECT_NAME} CXX)

file(READ "${CMAKE_SOURCE_DIR}/VERSION" KPACKET_RELEASE_VERSION_RAW)
string(STRIP "${KPACKET_RELEASE_VERSION_RAW}" KPACKET_RELEASE_VERSION)

# Ashita prints GetVersion() with two decimal places ("0.10"). Pack
# MAJOR.MINOR.PATCH into that slot (0.1.0 -> 0.10). Pre-release suffixes
# are not shown. Minor and patch must stay single digits or the fields overlap.
if(NOT KPACKET_RELEASE_VERSION MATCHES "^([0-9]+)\\.([0-9]+)(\\.([0-9]+))?")
    message(FATAL_ERROR "VERSION must start with MAJOR.MINOR[.PATCH], got '${KPACKET_RELEASE_VERSION}'")
endif()
set(KPACKET_VER_MAJOR "${CMAKE_MATCH_1}")
set(KPACKET_VER_MINOR "${CMAKE_MATCH_2}")
if(CMAKE_MATCH_4 STREQUAL "")
    set(KPACKET_VER_PATCH 0)
else()
    set(KPACKET_VER_PATCH "${CMAKE_MATCH_4}")
endif()
if(KPACKET_VER_MINOR GREATER 9 OR KPACKET_VER_PATCH GREATER 9)
    message(FATAL_ERROR "Ashita shows GetVersion() as two decimals; minor and patch must be 0-9 (VERSION=${KPACKET_RELEASE_VERSION})")
endif()
math(EXPR KPACKET_PLUGIN_VERSION_HUNDREDTHS "${KPACKET_VER_MAJOR} * 100 + ${KPACKET_VER_MINOR} * 10 + ${KPACKET_VER_PATCH}")
math(EXPR KPACKET_PLUGIN_VERSION_WHOLE "${KPACKET_PLUGIN_VERSION_HUNDREDTHS} / 100")
math(EXPR KPACKET_PLUGIN_VERSION_FRAC "${KPACKET_PLUGIN_VERSION_HUNDREDTHS} % 100")
if(KPACKET_PLUGIN_VERSION_FRAC LESS 10)
    set(KPACKET_PLUGIN_VERSION "${KPACKET_PLUGIN_VERSION_WHOLE}.0${KPACKET_PLUGIN_VERSION_FRAC}")
else()
    set(KPACKET_PLUGIN_VERSION "${KPACKET_PLUGIN_VERSION_WHOLE}.${KPACKET_PLUGIN_VERSION_FRAC}")
endif()

# Enable generation of compile_commands.json
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# Generate .clangd file with the preset's binary directory
configure_file(
    ${CMAKE_SOURCE_DIR}/.clangd.in
    ${CMAKE_SOURCE_DIR}/.clangd
    @ONLY
)

# Set the CMAKE module path..
set(CMAKE_MODULE_PATH ${CMAKE_CURRENT_SOURCE_DIR}/cmake)

# Enable parallel building..
if (NOT CMAKE_BUILD_PARALLEL_LEVEL)
    include(ProcessorCount)
    ProcessorCount(N)

    if (NOT N EQUAL 0)
        set(CMAKE_BUILD_PARALLEL_LEVEL ${N})
    endif()
endif()

# Require the Ashita SDK..
find_package(AshitaSDK REQUIRED)
ashita_sdk_initialize()

# Set the project sources..
set(${ASHITA_PROJECT_NAME}_res
    )

set(${ASHITA_PROJECT_NAME}_src
    "src/exports.def"
    "src/kpacket.cpp"
    "src/kpacket.hpp"
    "src/packet_types.cpp"
    "src/packet_types.hpp"
    "src/zmq_relay.cpp"
    "src/zmq_relay.hpp"
    )

# Define the library..
add_library(${ASHITA_PROJECT_NAME} MODULE ${${ASHITA_PROJECT_NAME}_res} ${${ASHITA_PROJECT_NAME}_src})
target_compile_definitions(${ASHITA_PROJECT_NAME} PRIVATE
    "KPACKET_RELEASE_VERSION=\"${KPACKET_RELEASE_VERSION}\""
    "KPACKET_PLUGIN_VERSION=${KPACKET_PLUGIN_VERSION}"
    )
set_target_properties(${ASHITA_PROJECT_NAME} PROPERTIES
    CXX_EXTENSIONS ON           # Enable CXX extensions..
    CXX_STANDARD_REQUIRED ON    # Mark the CXX standard option as a requirement..
    LINKER_LANGUAGE CXX         # Sets the linker language to C++..
    )

if (WIN32)
    set_target_properties(${ASHITA_PROJECT_NAME} PROPERTIES
        OUTPUT_NAME ${ASHITA_PROJECT_NAME}
        LIBRARY_OUTPUT_DIRECTORY "${CMAKE_SOURCE_DIR}/bin"
        RUNTIME_OUTPUT_DIRECTORY "${CMAKE_SOURCE_DIR}/bin"
        )
endif()

# Attach and configure the Ashita SDK..
ashita_sdk_attach(${ASHITA_PROJECT_NAME})
ashita_sdk_set_compiler_defaults(${ASHITA_PROJECT_NAME})
ashita_sdk_set_compiler_warn_level(${ASHITA_PROJECT_NAME} 4)
ashita_sdk_set_compiler_warnings_as_errors(${ASHITA_PROJECT_NAME})
ashita_sdk_set_linker_defaults(${ASHITA_PROJECT_NAME})

if (CMAKE_BUILD_TYPE STREQUAL "Debug")
    ashita_sdk_set_linker_enable_debug_linking(${ASHITA_PROJECT_NAME})
else()
    ashita_sdk_set_linker_disable_debug_linking(${ASHITA_PROJECT_NAME})
endif()

# Note: This must be disabled if compiling with Direct3D calls!
ashita_sdk_set_linker_enable_safe_seh(${ASHITA_PROJECT_NAME})

# link ZeroMQ
find_package(cppzmq CONFIG REQUIRED)
target_link_libraries(${ASHITA_PROJECT_NAME} PRIVATE cppzmq)

# link nlohmann/json
find_package(nlohmann_json CONFIG REQUIRED)
target_link_libraries(${ASHITA_PROJECT_NAME} PRIVATE nlohmann_json)

# Copy plugin and its runtime dependency .dlls to the plugin directory only
# when explicitly enabled. A loaded Ashita plugin cannot be replaced safely.
option(KPACKET_DEPLOY "Deploy the built plugin into the Ashita plugin directory" OFF)
if (WIN32 AND KPACKET_DEPLOY)
    add_custom_command(TARGET ${ASHITA_PROJECT_NAME} POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            "$<TARGET_FILE:${ASHITA_PROJECT_NAME}>"
            "$ENV{ASHITA4_PLUGIN_PATH}/${ASHITA_PROJECT_NAME}.dll"
        # Auto-discover and copy dependent runtime DLLs
        COMMAND ${CMAKE_COMMAND} -E copy_if_different
            $<TARGET_RUNTIME_DLLS:${ASHITA_PROJECT_NAME}>
            "$ENV{ASHITA4_PLUGIN_PATH}"
        COMMAND_EXPAND_LISTS
        COMMENT "Copying plugin and runtime dependency DLLs to plugin directory"
    )
endif()

# Examples / tools (FTXUI monitor and basic monitor)
option(KPACKET_BUILD_EXAMPLES "Build example tools (packet monitors)" ON)
if (KPACKET_BUILD_EXAMPLES)
    add_subdirectory(examples)
endif()