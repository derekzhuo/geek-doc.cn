cmake_minimum_required(VERSION 3.20)
project(verilator_stale_header LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_program(VERILATOR_BIN verilator REQUIRED)
execute_process(
    COMMAND ${VERILATOR_BIN} -V
    OUTPUT_VARIABLE VERILATOR_VERSION_OUTPUT)
string(REGEX MATCH "VERILATOR_ROOT[ ]+= ([^\n]+)" _match "${VERILATOR_VERSION_OUTPUT}")
set(VERILATOR_INCLUDE_DIR "${CMAKE_MATCH_1}/include")

set(RTL_SRC ${CMAKE_SOURCE_DIR}/rtl/dut.sv)
set(GEN_DIR ${CMAKE_BINARY_DIR}/verilated/Vdut)
set(GEN_STAMP ${GEN_DIR}/generate.stamp)
# Verilator --MMD writes this make-style depfile next to the generated model.
set(GEN_DEPFILE ${GEN_DIR}/Vdut__ver.d)

# File names emitted for top module dut are deterministic for this fixed design.
# Listing them explicitly (instead of globbing at configure time) keeps the
# first clean build self-contained: Ninja knows every output up front.
set(GEN_SRCS
    ${GEN_DIR}/Vdut.cpp
    ${GEN_DIR}/Vdut__Dpi.cpp
    ${GEN_DIR}/Vdut__Syms__Slow.cpp
    ${GEN_DIR}/Vdut___024root__0.cpp
    ${GEN_DIR}/Vdut___024root__0__Slow.cpp
    ${GEN_DIR}/Vdut___024root__Slow.cpp)
set(GEN_HDRS
    ${GEN_DIR}/Vdut.h
    ${GEN_DIR}/Vdut__Dpi.h
    ${GEN_DIR}/Vdut__Syms.h
    ${GEN_DIR}/Vdut___024root.h
    ${GEN_DIR}/Vdut__pch.h)

# USE_DEPFILE=OFF (default ON) reproduces the stale-header failure mode:
# without DEPFILE, Ninja only knows the top-level RTL source, so edits to the
# included .svh never re-trigger generation.
option(USE_DEPFILE "Hand Verilator --MMD depfile to Ninja" ON)
if(USE_DEPFILE)
    set(MMD_FLAG --MMD)
    set(DEPFILE_ARG DEPFILE ${GEN_DEPFILE})
else()
    set(MMD_FLAG "")
    set(DEPFILE_ARG "")
endif()

# Explicit generation step. The stamp is the only declared output; the model
# files are BYPRODUCTS. DEPFILE hands the header list to Ninja so edits to the
# DPI header (regenerated when the SV prototype changes) trigger rebuilds.
add_custom_command(
    OUTPUT ${GEN_STAMP}
    BYPRODUCTS ${GEN_SRCS} ${GEN_HDRS}
    COMMAND ${VERILATOR_BIN} --cc ${MMD_FLAG} --no-timing
            -I${CMAKE_SOURCE_DIR}/rtl
            --top-module dut --Mdir ${GEN_DIR} ${RTL_SRC}
    COMMAND ${CMAKE_COMMAND} -E touch ${GEN_STAMP}
    DEPENDS ${RTL_SRC}
    ${DEPFILE_ARG}
    COMMENT "Verilator generating Vdut model (USE_DEPFILE=${USE_DEPFILE})"
    VERBATIM)
add_custom_target(verilate_dut DEPENDS ${GEN_STAMP})

add_executable(sim
    ${GEN_SRCS}
    ${VERILATOR_INCLUDE_DIR}/verilated.cpp
    ${VERILATOR_INCLUDE_DIR}/verilated_threads.cpp
    cpp/dpi_impl.cpp
    sim/sim_main.cpp)
add_dependencies(sim verilate_dut)

target_include_directories(sim PRIVATE
    ${GEN_DIR}
    ${VERILATOR_INCLUDE_DIR}
    ${VERILATOR_INCLUDE_DIR}/vltstd)
