// 回归日志写限流实验的 worker：固定 CPU 计算负载，按模式把固定条数日志
// 均摊到计算循环中写出。五种模式：
//   nolog    只计算不写文件，分离纯 CPU 基线
//   buffered  日志在内存累积，每 64KiB 合并一次 write，结束前 flush，不同步
//   batchsync 与 buffered 相同，但每批 write 后执行 fdatasync
//   line      O_APPEND 每行一次 write 并 fdatasync，代表逐行同步写
//   linewrite 每行一次 write，但不执行 fdatasync，用于拆开写入粒度与同步成本
// 输出一行 TSV 统计，由 shell 驱动汇总。
#ifndef _POSIX_C_SOURCE
#define _POSIX_C_SOURCE 200809L
#endif
#include <fcntl.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <unistd.h>

#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

namespace {

constexpr uint32_t kArraySize = 2048;
constexpr uint32_t kIters = 200000;
constexpr size_t kLineBytes = 80;  // 行缓冲区容量；当前格式含换行共 68 字节
constexpr size_t kFlushBytes = 65536;

uint64_t now_ms() {
    using namespace std::chrono;
    return duration_cast<milliseconds>(
               steady_clock::now().time_since_epoch())
        .count();
}

double rusage_ms(int who) {
    rusage ru;
    getrusage(who, &ru);
    return ru.ru_utime.tv_sec * 1000.0 + ru.ru_utime.tv_usec / 1000.0
         + ru.ru_stime.tv_sec * 1000.0 + ru.ru_stime.tv_usec / 1000.0;
}

struct Counters {
    uint64_t writes = 0;
    uint64_t bytes = 0;
};

// 生成定长 80 字节日志行：序号 + FNV 校验值，序号连续供完整性校验。
size_t make_line(char* buf, uint32_t seq, uint32_t checksum) {
    int n = snprintf(buf, kLineBytes + 1,
                     "seq=%010u checksum=%08x regression worker log line padding\n",
                     seq, checksum);
    if (n < 0 || static_cast<size_t>(n) > kLineBytes) {
        fprintf(stderr, "bad line length %d\n", n);
        exit(2);
    }
    return static_cast<size_t>(n);
}

}  // namespace

int main(int argc, char** argv) {
    std::string mode, out;
    uint32_t lines = 0, wid = 0;
    for (int i = 1; i < argc; ++i) {
        std::string kv = argv[i];
        auto eq = kv.find('=');
        if (eq == std::string::npos) continue;
        std::string key = kv.substr(0, eq), val = kv.substr(eq + 1);
        if (key == "mode") mode = val;
        else if (key == "lines") lines = static_cast<uint32_t>(atoi(val.c_str()));
        else if (key == "wid") wid = static_cast<uint32_t>(atoi(val.c_str()));
        else if (key == "out") out = val;
    }
    if (mode != "nolog" && mode != "buffered" && mode != "batchsync" &&
        mode != "line" && mode != "linewrite") {
        fprintf(stderr, "mode must be nolog|buffered|batchsync|line|linewrite\n");
        return 2;
    }
    if (mode != "nolog" && out.empty()) {
        fprintf(stderr, "out required for write modes\n");
        return 2;
    }

    uint32_t values[kArraySize];
    for (uint32_t i = 0; i < kArraySize; ++i) values[i] = i * 2654435761u + wid;

    int fd = -1;
    if (mode == "line" || mode == "linewrite") {
        fd = open(out.c_str(), O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (fd < 0) { perror("open"); return 2; }
    }
    std::string buffer;
    buffer.reserve(kFlushBytes + kLineBytes);
    Counters ct;

    const uint64_t t0 = now_ms();
    const double cpu0 = rusage_ms(RUSAGE_SELF);
    uint32_t checksum = 2166136261u;
    uint32_t emitted = 0;

    for (uint32_t it = 0; it < kIters; ++it) {
        for (uint32_t j = 0; j < kArraySize; ++j) {
            uint32_t v = values[j];
            v += it * 16777619u;
            v ^= v >> 13;
            v *= 2246822519u;
            values[j] = v;
            checksum ^= v;
            checksum *= 16777619u;
        }
        // 把 lines 条日志均摊到整个计算过程：lines==0 时不写。
        if (lines > 0 &&
            static_cast<uint64_t>(it + 1) * lines / kIters > emitted) {
            char line[kLineBytes + 1];
            size_t n = make_line(line, emitted, checksum);
            if (mode == "line" || mode == "linewrite") {
                ssize_t w = write(fd, line, n);
                if (w != static_cast<ssize_t>(n)) { perror("write"); return 2; }
                if (mode == "line" && fdatasync(fd) != 0) {
                    perror("fdatasync");
                    return 2;
                }
                ct.writes++;
                ct.bytes += n;
            } else {
                buffer.append(line, n);
                ct.bytes += n;
                if (buffer.size() >= kFlushBytes) {
                    int bfd = open(out.c_str(), O_WRONLY | O_CREAT | O_APPEND, 0644);
                    if (bfd < 0) { perror("open buf"); return 2; }
                    ssize_t w = write(bfd, buffer.data(), buffer.size());
                    if (w != static_cast<ssize_t>(buffer.size())) { perror("write buf"); return 2; }
                    if (mode == "batchsync" && fdatasync(bfd) != 0) {
                        perror("fdatasync buf");
                        return 2;
                    }
                    close(bfd);
                    ct.writes++;
                    buffer.clear();
                }
            }
            emitted++;
        }
    }

    if ((mode == "buffered" || mode == "batchsync") && !buffer.empty()) {
        int bfd = open(out.c_str(), O_WRONLY | O_CREAT | O_APPEND, 0644);
        if (bfd < 0) { perror("open tail"); return 2; }
        ssize_t w = write(bfd, buffer.data(), buffer.size());
        if (w != static_cast<ssize_t>(buffer.size())) { perror("write tail"); return 2; }
        if (mode == "batchsync" && fdatasync(bfd) != 0) {
            perror("fdatasync tail");
            return 2;
        }
        close(bfd);
        ct.writes++;
        buffer.clear();
    }
    if (fd >= 0) close(fd);

    const uint64_t wall = now_ms() - t0;
    const double cpu = rusage_ms(RUSAGE_SELF) - cpu0;
    if (emitted != lines) {
        fprintf(stderr, "emitted %u != lines %u\n", emitted, lines);
        return 2;
    }
    // wid wall_ms cpu_ms writes bytes checksum emitted（分组维度由驱动补前缀）
    printf("%u\t%llu\t%.1f\t%llu\t%llu\t%08x\t%u\n",
           wid,
           static_cast<unsigned long long>(wall), cpu,
           static_cast<unsigned long long>(ct.writes),
           static_cast<unsigned long long>(ct.bytes),
           checksum, emitted);
    return 0;
}
