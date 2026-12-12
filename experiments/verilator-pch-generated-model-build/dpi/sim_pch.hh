// sim_pch.hh — precompiled header for the simulation runtime / DPI layer.
//
// This header is deliberately heavyweight: every translation unit in the
// project pulls in the same large subset of the standard library plus the
// whole project header surface. In the PCH-on configuration the Makefile
// precompiles this file once into sim_pch.hh.gch and force-includes it
// (-include sim_pch.hh) on every g++ invocation. In the PCH-off configuration
// nothing is force-included and each TU parses the same headers normally.
#ifndef SIM_PCH_HH
#define SIM_PCH_HH

// C++ standard library surface shared by the whole simulation runtime.
#include <algorithm>
#include <array>
#include <bitset>
#include <chrono>
#include <cmath>
#include <complex>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <forward_list>
#include <fstream>
#include <functional>
#include <iomanip>
#include <iostream>
#include <list>
#include <locale>
#include <map>
#include <memory>
#include <numeric>
#include <queue>
#include <random>
#include <ratio>
#include <regex>
#include <set>
#include <sstream>
#include <stack>
#include <string>
#include <tuple>
#include <type_traits>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <valarray>
#include <vector>

// Project header surface: changing any of these invalidates the .gch.
#include "dpi_common.hh"
#include "dpi_bank0.hh"
#include "dpi_bank1.hh"
#include "dpi_bank2.hh"
#include "dpi_bank3.hh"
#include "dpi_bank4.hh"
#include "dpi_bank5.hh"
#include "checker.hpp"

#endif  // SIM_PCH_HH
