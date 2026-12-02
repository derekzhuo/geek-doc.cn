cmake_minimum_required(VERSION 3.20)
project(assert_build_types LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

# One source, three build trees (build-debug / build-release / build-relwithdebinfo),
# each configured with its own CMAKE_BUILD_TYPE so CMake's default flags apply:
#   Debug          -g            (no NDEBUG)
#   Release        -O3 -DNDEBUG
#   RelWithDebInfo -O2 -g -DNDEBUG
add_executable(sim src/sim.cpp)
