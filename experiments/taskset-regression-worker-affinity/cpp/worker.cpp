// worker.cpp — 确定性 CPU 密集型回归任务模型。
// 所有 worker 的工作量与初始数据完全相同，输出 FNV-1a 校验和可逐轮对账；
// 运行中周期采样 sched_getcpu() 统计 CPU 迁移，结束时从 /proc/self/status
// 取自愿/非自愿上下文切换增量。单任务设计为几百毫秒量级。
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <sched.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>

#define ARRAY_N 2048

static uint64_t now_us(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (uint64_t)ts.tv_sec * 1000000ULL + (uint64_t)ts.tv_nsec / 1000ULL;
}

static void read_ctxt(long *vol, long *nonvol) {
    *vol = 0;
    *nonvol = 0;
    FILE *fp = fopen("/proc/self/status", "r");
    if (!fp) return;
    char line[256];
    while (fgets(line, sizeof(line), fp)) {
        long v;
        if (sscanf(line, "voluntary_ctxt_switches: %ld", &v) == 1) *vol = v;
        if (sscanf(line, "nonvoluntary_ctxt_switches: %ld", &v) == 1) *nonvol = v;
    }
    fclose(fp);
}

int main(int argc, char **argv) {
    if (argc != 3) {
        fprintf(stderr, "usage: %s <worker_id> <iterations>\n", argv[0]);
        return 2;
    }
    int wid = atoi(argv[1]);
    long iters = atol(argv[2]);

    static uint32_t a[ARRAY_N];
    for (int i = 0; i < ARRAY_N; ++i)
        a[i] = 2166136261u ^ ((uint32_t)i * 2654435761u);

    long vol0, nonvol0, vol1, nonvol1;
    read_ctxt(&vol0, &nonvol0);

    long migrations = 0;
    long samples = 0;
    int last_cpu = sched_getcpu();
    uint32_t checksum = 0x811c9dc5u;

    uint64_t t0 = now_us();
    for (long it = 0; it < iters; ++it) {
        for (int i = 0; i < ARRAY_N; ++i) {
            a[i] = (a[i] ^ (uint32_t)(it * 131u + i)) * 16777619u;
            checksum ^= a[i];
            checksum *= 16777619u;
        }
        int cpu = sched_getcpu();
        ++samples;
        if (cpu != last_cpu) {
            ++migrations;
            last_cpu = cpu;
        }
    }
    uint64_t t1 = now_us();
    read_ctxt(&vol1, &nonvol1);

    /* 列：wid dur_ms checksum vol_delta nonvol_delta migrations sched_samples */
    printf("%d\t%.3f\t%08x\t%ld\t%ld\t%ld\t%ld\n",
           wid, (double)(t1 - t0) / 1000.0, checksum,
           vol1 - vol0, nonvol1 - nonvol0, migrations, samples);
    return 0;
}
