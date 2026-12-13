// DPI-C 外部状态层：文件句柄、文件偏移、内存侧校验和都是 Verilator 快照
// 管不到的进程内/操作系统状态。恢复策略由环境变量 DPI_RECOVERY 选择：
//   naive  —— 假设快照会把文件句柄一起恢复（恢复进程里实测必崩）
//   reopen —— 惰性重新 fopen 追加，不重建内存状态
//   replay —— 重新打开并回读已有记录，重建内存侧校验和与计数
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>

struct Record {
    uint32_t cycle;
    uint8_t  data;
    uint8_t  pad[3];
};

static FILE*    g_fp = nullptr;
static uint32_t g_side_checksum = 0x811c9dc5u;
static long     g_records = 0;

static const char* log_path() {
    const char* p = getenv("DPI_LOG_PATH");
    return p ? p : "dpi_records.bin";
}

static const char* recovery_mode() {
    const char* p = getenv("DPI_RECOVERY");
    return p ? p : "naive";
}

static void fnv_byte(uint8_t b) {
    g_side_checksum ^= b;
    g_side_checksum *= 0x01000193u;
}

// replay 模式：回读快照前已落盘的记录，重建内存侧状态
static void replay_history(FILE* fp) {
    std::fseek(fp, 0, SEEK_SET);
    Record r;
    while (std::fread(&r, sizeof(r), 1, fp) == 1) {
        fnv_byte(r.data);
        ++g_records;
    }
    std::fseek(fp, 0, SEEK_END);
}

// 冷启动/快照进程在复位前显式打开外部文件
extern "C" void dpi_open() {
    if (g_fp) return;
    g_fp = std::fopen(log_path(), "ab");
}

extern "C" void dpi_emit(unsigned int cycle, unsigned char data) {
    if (!g_fp) {
        if (std::strcmp(recovery_mode(), "naive") == 0) {
            // 恢复进程里句柄并未随快照回来；朴素写法直接解引用空 FILE*，
            // 在 glibc 内部触发 SIGSEGV
            Record bad{cycle, data, {0, 0, 0}};
            std::fwrite(&bad, sizeof(bad), 1, g_fp);
        }
        const bool replay = std::strcmp(recovery_mode(), "replay") == 0;
        g_fp = std::fopen(log_path(), replay ? "a+b" : "ab");
        if (g_fp && replay)
            replay_history(g_fp);
    }
    Record r{cycle, data, {0, 0, 0}};
    std::fwrite(&r, sizeof(r), 1, g_fp);
    fnv_byte(data);
    ++g_records;
}

extern "C" long dpi_get_offset() {
    if (!g_fp) return -1;
    std::fflush(g_fp);
    return std::ftell(g_fp);
}

extern "C" unsigned int dpi_side_checksum() { return g_side_checksum; }
extern "C" long dpi_record_count() { return g_records; }

extern "C" void dpi_close() {
    if (g_fp) { std::fclose(g_fp); g_fp = nullptr; }
}
