#include <cstdlib>
#include <iostream>

extern "C" void sim_exit(int code) {
    std::cout.flush();
    std::cerr.flush();
    std::exit(code);
}
