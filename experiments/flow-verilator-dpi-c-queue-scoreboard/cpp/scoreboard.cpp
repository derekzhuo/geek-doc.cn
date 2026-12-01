// DPI-C 记分板参考模型：std::deque 保存期望交易，先进先出。
// SV 侧经 import 调用本文件的 ref_* 函数；发现数据不一致时，
// 经 DPI export 任务 sv_report_mismatch 回调 SV 侧打印首错。
#include <cstdint>
#include <cstdio>
#include <deque>

#include "Vtb_top__Dpi.h"  // verilate 生成的原型契约（含 import/export 声明）

namespace {
struct Txn {
    int32_t id;
    int32_t data;
};

std::deque<Txn> g_queue;
int32_t g_errors   = 0;
int32_t g_checks   = 0;
int64_t g_checksum = 0;  // 64 位累计异或，演示 longint <-> int64_t 映射
}  // namespace

extern "C" {

void ref_reset() {
    g_queue.clear();
    g_errors   = 0;
    g_checks   = 0;
    g_checksum = 0;
}

void ref_push(int32_t txn_id, int32_t data) {
    g_queue.push_back(Txn{txn_id, data});
}

int ref_check(int32_t out_idx, int32_t got_data) {
    if (g_queue.empty()) {
        ++g_errors;
        // 下溢：DUT 吐出了参考模型没见过的交易
        sv_report_mismatch(out_idx, -1, 0, got_data);
        return 1;
    }
    const Txn expected = g_queue.front();
    g_queue.pop_front();
    ++g_checks;
    g_checksum ^= (static_cast<int64_t>(static_cast<uint32_t>(got_data)) << 1) |
                  (g_checks & 1);

    if (expected.data != got_data) {
        ++g_errors;
        // 回调 SV 侧 export 任务，由 SV 的 $display 统一输出首错上下文
        sv_report_mismatch(out_idx, expected.id, expected.data, got_data);
        return 1;
    }
    return 0;
}

int ref_remaining() {
    return static_cast<int>(g_queue.size());
}

int ref_error_count() {
    return g_errors;
}

long long ref_checksum() {
    return static_cast<long long>(g_checksum);
}

}  // extern "C"
