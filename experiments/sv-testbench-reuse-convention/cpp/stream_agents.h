// stream_agents.h —— Verilator C++ 驱动层的四组件，与 SystemVerilog 侧一一对应：
//   StreamDriver / StreamSink / StreamMonitor / StreamChecker
// 复用思想不变，载体从 SV class 换成 C++ class：激励策略、协议检查、记分板各自独立，
// DUT 引脚通过 Vstream_fifo 句柄访问，随机用固定种子 LCG 保证可复现。
#ifndef STREAM_AGENTS_H
#define STREAM_AGENTS_H

#include <cstdint>
#include <cstdio>
#include <utility>
#include <vector>

class Vstream_fifo;

struct Beat {
    uint8_t data;
    bool    last;
};

// ---------------- 记分板 ----------------
class StreamChecker {
public:
    explicit StreamChecker(const char* name) : test_name_(name) {}

    void ExpectPush(uint8_t data, bool last) {
        expected_.push_back({data, last});
        std::printf("TXN_PUSH  data=0x%02x last=%d pending=%zu\n",
                    data, last ? 1 : 0, expected_.size());
    }

    void CheckActual(uint8_t data, bool last) {
        ++beats_;
        std::printf("TXN_POP   data=0x%02x last=%d beat=%d\n",
                    data, last ? 1 : 0, beats_);
        if (expected_.empty()) {
            std::printf("CHECKER_ERROR beat %d unexpected output data=0x%02x last=%d\n",
                        beats_, data, last);
            ++errors_;
            return;
        }
        Beat want = expected_.front();
        if (want.data != data || want.last != last) {
            std::printf("CHECKER_ERROR beat %d want data=0x%02x last=%d got data=0x%02x last=%d\n",
                        beats_, want.data, want.last, data, last);
            ++errors_;
        }
        expected_.erase(expected_.begin());
    }

    void NoteViolation(const char* reason) {
        ++violations_;
        std::printf("PROTOCOL_VIOLATION %s\n", reason);
    }

    void NoteStall(int cycles) {
        if (cycles > max_stall_) max_stall_ = cycles;
    }

    int errors() const { return errors_ + static_cast<int>(expected_.size()); }
    int violations() const { return violations_; }
    int max_stall() const { return max_stall_; }
    int beats() const { return beats_; }

    void Report() const {
        if (expected_.empty() && errors_ == 0) {
            std::printf("TB_REUSE_TEST_PASS test=verilator-%s errors=0 violations=%d "
                        "max_stall=%d beats=%d\n",
                        test_name_, violations_, max_stall_, beats_);
        } else {
            std::printf("TB_REUSE_TEST_FAIL test=verilator-%s errors=%d violations=%d beats=%d\n",
                        test_name_, errors_ + static_cast<int>(expected_.size()),
                        violations_, beats_);
        }
    }

private:
    const char*       test_name_;
    std::vector<Beat> expected_;
    int               errors_     = 0;
    int               beats_      = 0;
    int               violations_ = 0;
    int               max_stall_  = 0;
};

// 固定种子 LCG，与 SV 侧 bounded_rand 同公式，便于两条载体对齐行为
struct Lcg {
    uint32_t state = 1;
    int Bounded(int max_val) {
        state = state * 1103515245u + 12345u;
        return static_cast<int>(state % static_cast<uint32_t>(max_val + 1));
    }
};

// ---------------- 上游驱动 ----------------
class StreamDriver {
public:
    StreamDriver(Vstream_fifo* dut, StreamChecker* checker)
        : dut_(dut), checker_(checker) {}

    void ResetSignals();
    void SendBeat(uint8_t data, bool last);
    void SendPacket(const std::vector<uint8_t>& beats, int max_gap);
    void InjectDataInstability(uint8_t first_data, uint8_t mutated_data);

    Lcg rng;

private:
    Vstream_fifo*  dut_;
    StreamChecker* checker_;
};

// ---------------- 下游从机 ----------------
class StreamSink {
public:
    explicit StreamSink(Vstream_fifo* dut) : dut_(dut) {}

    void Init();
    void RunRandom(int cycles, int max_stall);
    void HoldReadyLow(int cycles);
    void Drain(int cycles);

    Lcg rng;

private:
    Vstream_fifo* dut_;
};

// ---------------- 监视器 ----------------
class StreamMonitor {
public:
    StreamMonitor(Vstream_fifo* dut, StreamChecker* checker)
        : dut_(dut), checker_(checker) {}

    // 上升沿求值前先拍快照，再在沿后用快照判断握手，对齐 SV always_ff 的沿前采样语义
    struct Snap {
        bool     rst_n;
        bool     in_valid, in_ready, in_last;
        uint8_t  in_data;
        bool     out_valid, out_ready, out_last;
        uint8_t  out_data;
    };
    void SamplePosedge(const Snap& snap);
    void ResetObservation() {
        prev_valid_ = false;
        prev_ready_ = false;
        stall_run_  = 0;
    }

private:
    Vstream_fifo*  dut_;
    StreamChecker* checker_;
    bool           prev_valid_ = false;
    bool           prev_ready_ = false;
    uint8_t        prev_data_  = 0;
    int            stall_run_  = 0;
};

#endif  // STREAM_AGENTS_H
