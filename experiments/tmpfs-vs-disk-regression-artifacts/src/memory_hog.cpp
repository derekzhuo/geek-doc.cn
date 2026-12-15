#include <chrono>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <new>
#include <string>
#include <thread>
#include <vector>

long long read_number(const std::string &path) {
    std::ifstream input(path);
    long long value = -1;
    input >> value;
    return input ? value : -1;
}

int main(int argc, char **argv) {
    int mib = 72;
    int hold_ms = 1000;
    std::string cgroup_root = "/sys/fs/cgroup";
    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (arg == "--mib" && i + 1 < argc) {
            mib = std::stoi(argv[++i]);
        } else if (arg == "--hold-ms" && i + 1 < argc) {
            hold_ms = std::stoi(argv[++i]);
        } else if (arg == "--cgroup-root" && i + 1 < argc) {
            cgroup_root = argv[++i];
        }
    }
    if (mib <= 0) {
        return 2;
    }

    const std::size_t bytes = static_cast<std::size_t>(mib) * 1024 * 1024;
    std::vector<unsigned char> memory;
    try {
        memory.assign(bytes, 0xa5);
    } catch (const std::bad_alloc &) {
        std::cerr << "allocation failed before OOM kill\n";
        return 3;
    }

    for (std::size_t i = 0; i < memory.size(); i += 4096) {
        memory[i] = static_cast<unsigned char>(i & 0xff);
    }
    long long rss_hwm_kib = -1;
    std::ifstream status("/proc/self/status");
    std::string key;
    while (status >> key) {
        if (key == "VmHWM:") {
            status >> rss_hwm_kib;
            break;
        }
        std::string rest;
        std::getline(status, rest);
    }
    std::cout << "{\"allocated_mib\":" << mib
              << ",\"memory_current\":"
              << read_number(cgroup_root + "/memory.current")
              << ",\"rss_hwm_kib\":" << rss_hwm_kib
              << "}\n"
              << std::flush;
    std::this_thread::sleep_for(std::chrono::milliseconds(hold_ms));
    return 0;
}
