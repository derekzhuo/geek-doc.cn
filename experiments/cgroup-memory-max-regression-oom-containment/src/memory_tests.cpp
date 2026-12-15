#include <chrono>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <new>
#include <string>
#include <thread>
#include <unistd.h>
#include <vector>

long long read_number(const std::string &path) {
    std::ifstream input(path);
    long long value = -1;
    input >> value;
    return input ? value : -1;
}

long long rss_hwm_kib() {
    std::ifstream status("/proc/self/status");
    std::string key;
    while (status >> key) {
        if (key == "VmHWM:") {
            long long value = -1;
            status >> value;
            return value;
        }
        std::string rest;
        std::getline(status, rest);
    }
    return -1;
}

int main(int argc, char **argv) {
    std::string mode;
    int mib = 24;
    int hold_ms = 2500;
    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        if (arg == "--mode" && i + 1 < argc) {
            mode = argv[++i];
        } else if (arg == "--mib" && i + 1 < argc) {
            mib = std::stoi(argv[++i]);
        } else if (arg == "--hold-ms" && i + 1 < argc) {
            hold_ms = std::stoi(argv[++i]);
        }
    }
    if ((mode != "normal" && mode != "leak") || mib <= 0) {
        return 2;
    }

    const auto started = std::chrono::steady_clock::now();
    std::vector<std::vector<unsigned char>> chunks;
    int allocated = 0;
    if (mode == "normal") {
        try {
            chunks.emplace_back(static_cast<std::size_t>(mib) * 1024 * 1024, 0x5a);
            allocated = mib;
        } catch (const std::bad_alloc &) {
            std::cout << "{\"event\":\"alloc_failed\",\"allocated_mib\":0}\n" << std::flush;
            return 3;
        }
        std::cout << "{\"event\":\"ready\",\"pid\":" << ::getpid()
                  << ",\"allocated_mib\":" << allocated
                  << ",\"rss_hwm_kib\":" << rss_hwm_kib() << "}\n" << std::flush;
        std::this_thread::sleep_for(std::chrono::milliseconds(hold_ms));
    } else {
        while (true) {
            try {
                chunks.emplace_back(4 * 1024 * 1024, 0xa5);
                allocated += 4;
            } catch (const std::bad_alloc &) {
                std::cout << "{\"event\":\"alloc_failed\",\"allocated_mib\":"
                          << allocated << "}\n" << std::flush;
                return 3;
            }
            std::cout << "{\"event\":\"allocated\",\"allocated_mib\":" << allocated
                      << ",\"rss_hwm_kib\":" << rss_hwm_kib() << "}\n" << std::flush;
            std::this_thread::sleep_for(std::chrono::milliseconds(25));
        }
    }

    const auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::steady_clock::now() - started).count();
    std::cout << "{\"event\":\"done\",\"allocated_mib\":" << allocated
              << ",\"elapsed_ms\":" << elapsed
              << ",\"rss_hwm_kib\":" << rss_hwm_kib()
              << ",\"memory_current\":"
              << read_number("/sys/fs/cgroup/memory.current") << "}\n" << std::flush;
    return 0;
}
