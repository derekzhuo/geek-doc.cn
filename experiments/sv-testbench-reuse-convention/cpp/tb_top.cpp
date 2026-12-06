// tb_top.cpp —— Verilator C++ 测试台入口，三类用例与 SV 侧同形状：
//   ./obj_dir/Vstream_fifo directed | random | error
// 协作式调度：每个 Tick 内先在低电平执行 sink/driver 动作，上升沿交给监视器采样。
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

#include "verilated.h"
#include "Vstream_fifo.h"
#include "stream_agents.h"

static Vstream_fifo*  g_dut;
static StreamMonitor* g_mon;
static bool           g_accepted;

static void SinkAct();

// 一个完整时钟周期：低相驱动 → 沿前快照 → 上升沿求值 → 监视器用快照采样
static void Tick() {
    g_dut->clk = 0;
    SinkAct();
    g_dut->eval();
    StreamMonitor::Snap snap;
    snap.rst_n     = g_dut->rst_n;
    snap.in_valid  = g_dut->in_valid;
    snap.in_ready  = g_dut->in_ready;
    snap.in_data   = static_cast<uint8_t>(g_dut->in_data);
    snap.in_last   = g_dut->in_last;
    snap.out_valid = g_dut->out_valid;
    snap.out_ready = g_dut->out_ready;
    snap.out_data  = static_cast<uint8_t>(g_dut->out_data);
    snap.out_last  = g_dut->out_last;
    g_dut->clk = 1;
    g_dut->eval();
    g_mon->SamplePosedge(snap);
    g_dut->clk = 0;
    g_dut->eval();
    g_accepted = snap.in_valid && snap.in_ready;
}

// ---------------- StreamDriver 实现 ----------------
void StreamDriver::ResetSignals() {
    dut_->in_valid = 0;
    dut_->in_data  = 0;
    dut_->in_last  = 0;
}

void StreamDriver::SendBeat(uint8_t data, bool last) {
    dut_->in_valid = 1;
    dut_->in_data  = data;
    dut_->in_last  = last;
    do {
        Tick();
    } while (!g_accepted);
    dut_->in_valid = 0;
    dut_->in_last  = 0;
}

void StreamDriver::SendPacket(const std::vector<uint8_t>& beats, int max_gap) {
    for (size_t i = 0; i < beats.size(); ++i) {
        SendBeat(beats[i], i == beats.size() - 1);
        if (i + 1 < beats.size() && max_gap > 0) {
            int gap = rng.Bounded(max_gap);
            for (int g = 0; g < gap; ++g) Tick();
        }
    }
}

void StreamDriver::InjectDataInstability(uint8_t first_data, uint8_t mutated_data) {
    dut_->in_valid = 1;
    dut_->in_data  = first_data;
    dut_->in_last  = 0;
    Tick();
    while (dut_->in_ready) Tick();      // 保持 valid 直到 FIFO 满、反压出现
    dut_->in_data = mutated_data;       // 违例点：parked 期间 data 变化
    Tick();
    Tick();
    dut_->in_data = first_data;         // 恢复合法数据
    while (!dut_->in_ready) Tick();     // 等反压解除
    Tick();                             // 这一拍完成握手
    dut_->in_valid = 0;                 // 握手后才撤 valid，不产生次生违例
}

// ---------------- StreamSink 实现：模式由每个低相的 Act 消费 ----------------
enum SinkMode { SINK_IDLE, SINK_RANDOM, SINK_HOLD_LOW, SINK_DRAIN };
static SinkMode g_sink_mode = SINK_IDLE;
static int      g_sink_left = 0;
static int      g_sink_stall_left = 0;
static int      g_sink_max_stall = 0;
static Lcg      g_sink_rng;

void StreamSink::Init() {
    dut_->out_ready = 0;
    g_sink_mode = SINK_IDLE;
}

void StreamSink::RunRandom(int cycles, int max_stall) {
    g_sink_mode = SINK_RANDOM;
    g_sink_left = cycles;
    g_sink_max_stall = max_stall;
    g_sink_rng = rng;
}

void StreamSink::HoldReadyLow(int cycles) {
    g_sink_mode = SINK_HOLD_LOW;
    g_sink_left = cycles;
}

void StreamSink::Drain(int cycles) {
    g_sink_mode = SINK_DRAIN;
    g_sink_left = cycles;
}

static void SinkAct() {
    switch (g_sink_mode) {
        case SINK_RANDOM:
            if (g_sink_left-- <= 0) { g_sink_mode = SINK_IDLE; break; }
            if (g_sink_stall_left > 0) {
                g_dut->out_ready = 0;
                --g_sink_stall_left;
            } else {
                g_dut->out_ready = 1;
                if (g_sink_rng.Bounded(3) == 0)
                    g_sink_stall_left = g_sink_rng.Bounded(g_sink_max_stall);
            }
            break;
        case SINK_HOLD_LOW:
            g_dut->out_ready = 0;
            if (--g_sink_left <= 0) g_dut->out_ready = 1;
            break;
        case SINK_DRAIN:
            g_dut->out_ready = 1;
            if (--g_sink_left <= 0) g_sink_mode = SINK_IDLE;
            break;
        default:
            break;  // IDLE：保持上一拍 ready 电平
    }
}

// ---------------- StreamMonitor 实现 ----------------
void StreamMonitor::SamplePosedge(const Snap& s) {
    if (!s.rst_n) {
        prev_valid_ = false;
        prev_ready_ = false;
        stall_run_  = 0;
        return;
    }
    if (prev_valid_ && !prev_ready_) {
        if (!s.in_valid)
            checker_->NoteViolation("valid dropped before handshake");
        else if (s.in_data != prev_data_)
            checker_->NoteViolation("data changed while valid parked");
    }
    if (s.in_valid && s.in_ready)
        checker_->ExpectPush(s.in_data, s.in_last);
    if (s.out_valid && s.out_ready)
        checker_->CheckActual(s.out_data, s.out_last);
    if (s.out_valid && !s.out_ready) {
        ++stall_run_;
        checker_->NoteStall(stall_run_);
    } else {
        stall_run_ = 0;
    }
    prev_valid_ = s.in_valid;
    prev_data_  = s.in_data;
    prev_ready_ = s.in_ready;
}

// ---------------- 三个用例 ----------------
static void RunDirected(Vstream_fifo* dut, StreamDriver* drv, StreamSink* sink,
                        StreamChecker* ck) {
    static const uint8_t p0[] = {0x48, 0x49, 0x4a};
    static const uint8_t p1[] = {0x10, 0x11};
    static const uint8_t p2[] = {0x7f};
    drv->rng.state = 20261207;
    sink->rng.state = 20261208;
    sink->RunRandom(3000, 2);
    drv->ResetSignals();
    drv->SendPacket(std::vector<uint8_t>(p0, p0 + 3), 0);
    drv->SendPacket(std::vector<uint8_t>(p1, p1 + 2), 0);
    drv->SendPacket(std::vector<uint8_t>(p2, p2 + 1), 0);
    for (int i = 0; i < 40; ++i) Tick();
    ck->Report();
}

static void RunRandom(Vstream_fifo* dut, StreamDriver* drv, StreamSink* sink,
                      StreamChecker* ck) {
    uint32_t seed = 20261207;
    drv->rng.state = 1111;
    sink->rng.state = 2222;
    sink->RunRandom(9000, 4);
    drv->ResetSignals();
    for (int p = 0; p < 12; ++p) {
        seed = seed * 1103515245u + 12345u;
        int len = 1 + static_cast<int>((seed >> 8) % 6);
        std::vector<uint8_t> pkt;
        for (int i = 0; i < len; ++i) {
            seed = seed * 1103515245u + 12345u;
            pkt.push_back(static_cast<uint8_t>(seed & 0xff));
        }
        drv->SendPacket(pkt, 3);
    }
    for (int i = 0; i < 60; ++i) Tick();
    ck->Report();
}

static void RunError(Vstream_fifo* dut, StreamDriver* drv, StreamSink* sink,
                     StreamChecker* ck, StreamMonitor* mon) {
    std::vector<uint8_t> fill;
    for (int i = 0; i < 4; ++i) fill.push_back(static_cast<uint8_t>(0xa0 + i));
    sink->HoldReadyLow(26);
    drv->SendPacket(fill, 0);
    for (int i = 0; i < 25; ++i) Tick();
    sink->Drain(40);
    for (int i = 0; i < 30; ++i) Tick();
    if (ck->max_stall() < 20)
        std::printf("CHECKER_ERROR expected max_stall>=20, got %d\n", ck->max_stall());

    sink->HoldReadyLow(30);
    Tick();
    Tick();
    drv->InjectDataInstability(0x5a, 0xa5);
    for (int i = 0; i < 4; ++i) Tick();
    sink->Drain(60);
    for (int i = 0; i < 40; ++i) Tick();
    if (ck->violations() < 1)
        std::printf("CHECKER_ERROR expected protocol violation, got %d\n",
                    ck->violations());
    ck->Report();
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    const char* test = (argc >= 2) ? argv[1] : "directed";
    std::printf("TB_START test=verilator-%s seed_fixed=20261207\n", test);

    Vstream_fifo dut;
    g_dut = &dut;
    StreamChecker  ck(test);
    StreamDriver   drv(&dut, &ck);
    StreamSink     sink(&dut);
    StreamMonitor  mon(&dut, &ck);
    g_mon = &mon;

    dut.clk = 0;
    dut.rst_n = 0;
    dut.in_valid = 0;
    dut.in_data = 0;
    dut.in_last = 0;
    dut.out_ready = 0;
    dut.eval();
    for (int i = 0; i < 5; ++i) Tick();
    dut.rst_n = 1;
    mon.ResetObservation();
    Tick();
    Tick();

    if (std::strcmp(test, "directed") == 0) {
        RunDirected(&dut, &drv, &sink, &ck);
    } else if (std::strcmp(test, "random") == 0) {
        RunRandom(&dut, &drv, &sink, &ck);
    } else if (std::strcmp(test, "error") == 0) {
        RunError(&dut, &drv, &sink, &ck, &mon);
    } else {
        std::printf("UNKNOWN_TEST %s\n", test);
        return 2;
    }
    dut.final();
    return ck.errors() == 0 ? 0 : 1;
}
