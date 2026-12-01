cmake_minimum_required(VERSION 3.20)
project(verilator_rebuild_scope LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(verilator REQUIRED)

# Two mutually exclusive top levels share one package and one testbench.
# PREFIX is mandatory here because each verilate() call takes multiple sources.
add_executable(sim_a sim/sim_main.cpp)
target_compile_definitions(sim_a PRIVATE USE_TOP_A SIM_NAME=sim_a)
verilate(sim_a
  INCLUDE_DIRS rtl
  SOURCES rtl/shared_pkg.sv rtl/top_a.sv
  PREFIX Vtop_a
  TOP_MODULE top_a)

add_executable(sim_b sim/sim_main.cpp)
target_compile_definitions(sim_b PRIVATE USE_TOP_B SIM_NAME=sim_b)
verilate(sim_b
  INCLUDE_DIRS rtl
  SOURCES rtl/shared_pkg.sv rtl/top_b.sv
  PREFIX Vtop_b
  TOP_MODULE top_b)
