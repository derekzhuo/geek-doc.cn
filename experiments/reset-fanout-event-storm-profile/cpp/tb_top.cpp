#include "Vtop.h"
#include "verilated.h"

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <sys/resource.h>

#include <fstream>
#include <iomanip>
#include <iostream>
#include <sstream>
#include <string>
#include <vector>

namespace {

using Clock = std::chrono::steady_clock;

double ToMs(Clock::duration d) {
  return std::chrono::duration<double, std::milli>(d).count();
}

long PeakRssKb() {
  rusage usage;
  if (getrusage(RUSAGE_SELF, &usage) != 0) return -1;
  return usage.ru_maxrss;
}

struct Bin {
  std::string phase;
  int index = 0;
  int cycles = 0;
  double wall_ms = 0.0;
};

void RunMode(Vtop* top, const std::string& mode, int reset_cycles,
             int steady_cycles, const std::string& prefix) {
  std::vector<Bin> bins;
  auto start_total = Clock::now();

  top->clk = 0;
  top->rst = 1;
  top->eval();

  auto flush_bin = [&](const std::string& phase, int index, int cycles,
                       Clock::time_point begin) {
    bins.push_back(Bin{phase, index, cycles, ToMs(Clock::now() - begin)});
  };

  constexpr int kBinWidth = 256;
  int bin_index = 0;
  auto bin_begin = Clock::now();
  int bin_cycles = 0;

  auto run_cycles = [&](int cycles, const std::string& phase) {
    for (int c = 0; c < cycles; ++c) {
      top->rst = phase == "reset" ? 1 : 0;
      top->clk = 1;
      top->eval();
      top->clk = 0;
      top->eval();
      ++bin_cycles;
      if (bin_cycles == kBinWidth || c + 1 == cycles) {
        flush_bin(phase, bin_index++, bin_cycles, bin_begin);
        bin_begin = Clock::now();
        bin_cycles = 0;
      }
    }
  };

  auto reset_begin = Clock::now();
  run_cycles(reset_cycles, "reset");
  auto reset_end = Clock::now();

  auto steady_begin = Clock::now();
  run_cycles(steady_cycles, "steady");
  auto steady_end = Clock::now();

  const double reset_ms = ToMs(reset_end - reset_begin);
  const double steady_ms = ToMs(steady_end - steady_begin);
  const double total_ms = ToMs(Clock::now() - start_total);
  const int eval_count = 1 + 2 * (reset_cycles + steady_cycles);

  std::ofstream summary(prefix + ".summary.tsv");
  summary << "mode\treset_cycles\tsteady_cycles\teval_count\treset_wall_ms\t"
          << "steady_wall_ms\ttotal_wall_ms\treset_per_cycle_us\t"
          << "steady_per_cycle_us\tchecksum\tupdate_count\tmax_rss_kb\n";
  summary << mode << '\t' << reset_cycles << '\t' << steady_cycles << '\t'
          << eval_count << '\t' << std::fixed << std::setprecision(3)
          << reset_ms << '\t' << steady_ms << '\t' << total_ms << '\t'
          << (reset_ms * 1000.0 / reset_cycles) << '\t'
          << (steady_ms * 1000.0 / steady_cycles) << '\t' << std::hex
          << top->checksum << std::dec << '\t' << top->update_count << '\t'
          << PeakRssKb() << '\n';

  std::ofstream phase(prefix + ".phase.tsv");
  phase << "phase\tbin_index\tcycles\twall_ms\tns_per_cycle\n";
  for (const auto& bin : bins) {
    phase << bin.phase << '\t' << bin.index << '\t' << bin.cycles << '\t'
          << std::fixed << std::setprecision(3) << bin.wall_ms << '\t'
          << (bin.wall_ms * 1000000.0 / bin.cycles) << '\n';
  }

  std::cout << "MODE mode=" << mode << " reset_cycles=" << reset_cycles
            << " steady_cycles=" << steady_cycles << " eval_count=" << eval_count
            << " reset_ms=" << std::fixed << std::setprecision(3) << reset_ms
            << " steady_ms=" << steady_ms << " total_ms=" << total_ms
            << " checksum=" << std::hex << top->checksum << std::dec
            << " update_count=" << top->update_count
            << " max_rss_kb=" << PeakRssKb() << '\n';
}

}  // namespace

int main(int argc, char** argv) {
  Verilated::commandArgs(argc, argv);
  if (argc != 5) {
    std::cerr << "usage: " << argv[0]
              << " <long|short|init> <reset_cycles> <steady_cycles> <prefix>\n";
    return 2;
  }
  const std::string mode = argv[1];
  const int reset_cycles = std::stoi(argv[2]);
  const int steady_cycles = std::stoi(argv[3]);
  const std::string prefix = argv[4];
  if (mode != "long" && mode != "short" && mode != "init") return 2;
  if (reset_cycles <= 0 || steady_cycles <= 0) return 2;

  Vtop* top = new Vtop;
  RunMode(top, mode, reset_cycles, steady_cycles, prefix);
  top->final();
  delete top;
  return 0;
}
