#include "Vfsm_encoding.h"
#include "verilated.h"

#include <cstdlib>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <string>
#include <vector>

struct Group {
    int from;
    int to;
    int request;
    int count;
};

static std::string bits6(unsigned value) {
    std::string result(6, '0');
    for (int index = 0; index < 6; ++index) {
        result[5 - index] = ((value >> index) & 1U) ? '1' : '0';
    }
    return result;
}

static int hamming6(unsigned before, unsigned after) {
    unsigned difference = before ^ after;
    int count = 0;
    for (int index = 0; index < 6; ++index) {
        count += (difference >> index) & 1U;
    }
    return count;
}

static void low_eval(Vfsm_encoding& dut) {
    dut.clk = 0;
    dut.eval();
}

static void rising_edge(Vfsm_encoding& dut) {
    dut.clk = 1;
    dut.eval();
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    std::string csv_path;
    for (int index = 1; index < argc; ++index) {
        const std::string argument = argv[index];
        if (argument.rfind("+CSV=", 0) == 0) {
            csv_path = argument.substr(5);
        }
    }
    if (csv_path.empty()) {
        std::cerr << "MISSING_CSV_PLUSARG\n";
        return 2;
    }
    std::ofstream csv(csv_path);
    if (!csv) {
        std::cerr << "CSV_OPEN_FAIL path=" << csv_path << "\n";
        return 2;
    }
    csv << "step,from_id,to_id,request,from_code,to_code,hamming\n";

    Vfsm_encoding dut;
    dut.rst_n = 0;
    dut.req = 0;
    low_eval(dut);
    rising_edge(dut);
    low_eval(dut);
    rising_edge(dut);
    low_eval(dut);
    dut.rst_n = 1;
    dut.eval();

    std::vector<Group> groups;
    const auto add = [&groups](int from, int to, int request, int count) {
        groups.push_back({from, to, request, count});
    };
    add(0, 1, 0, 1); add(1, 2, 0, 1); add(2, 3, 0, 1);
    add(3, 4, 0, 1); add(4, 1, 0, 1);
    for (int index = 0; index < 2; ++index) {
        add(1, 2, 0, 1); add(2, 3, 0, 1);
        add(3, 4, 0, 1); add(4, 1, 0, 1);
    }
    add(1, 2, 0, 1); add(2, 3, 0, 1); add(3, 4, 0, 1); add(4, 0, 1, 1);
    for (int index = 0; index < 3; ++index) {
        add(0, 1, 0, 1); add(1, 2, 0, 1); add(2, 3, 0, 1);
        add(3, 4, 0, 1); add(4, 0, 1, 1);
    }
    for (int index = 0; index < 2; ++index) {
        add(0, 1, 0, 1); add(1, 2, 0, 1);
        add(2, 5, 1, 1); add(5, 0, 0, 1);
    }
    int step = 0;
    int behavior_errors = 0;
    int total_hamming = 0;
    for (const Group& group : groups) {
        for (int repeat = 0; repeat < group.count; ++repeat) {
            low_eval(dut);
            dut.req = group.request;
            dut.eval();
            const unsigned before_code = dut.state_code;
            const unsigned before_id = dut.state_id;
            if (static_cast<int>(before_id) != group.from) {
                ++behavior_errors;
                std::cout << "BEHAVIOR_FAIL step=" << step
                          << " expected_from=" << group.from
                          << " actual_from=" << before_id << "\n";
            }
            rising_edge(dut);
            const unsigned after_code = dut.state_code;
            const unsigned after_id = dut.state_id;
            if (static_cast<int>(after_id) != group.to) {
                ++behavior_errors;
                std::cout << "BEHAVIOR_FAIL step=" << step
                          << " expected_to=" << group.to
                          << " actual_to=" << after_id << "\n";
            }
            const int distance = hamming6(before_code, after_code);
            total_hamming += distance;
            csv << step << ',' << before_id << ',' << after_id << ',' << group.request
                << ',' << bits6(before_code) << ',' << bits6(after_code)
                << ',' << distance << '\n';
            ++step;
        }
    }
    csv.close();
    dut.final();
    if (step != 40) {
        std::cout << "TRACE_LENGTH_FAIL steps=" << step << " expected=40\n";
        return 2;
    }
    if (behavior_errors != 0) {
        std::cout << "SIM_FAIL transitions=" << step
                  << " total_hamming=" << total_hamming
                  << " behavior_errors=" << behavior_errors << "\n";
        return 1;
    }
    std::cout << "SIM_PASS transitions=" << step
              << " total_hamming=" << total_hamming
              << " behavior_errors=0\n";
    return 0;
}
