// stats.cpp — 汇总一个调度分组多轮实测：单任务时长真实分位数、
// 上下文切换与 CPU 迁移的均值/峰值、整组墙钟中位数，并核对校验和一致性。
// 用法：stats <mode> <wall.tsv> <round1.tsv> [round2.tsv ...]
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <algorithm>
#include <cmath>
#include <set>
#include <string>
#include <vector>

struct Row {
    int wid;
    double dur_ms;
    char checksum[16];
    long vol;
    long nonvol;
    long migrate;
    long samples;
};

/* 最近秩法真实分位数：rank = ceil(p*n)，下标 rank-1 */
static double percentile(const std::vector<double> &v, double p) {
    std::vector<double> s = v;
    std::sort(s.begin(), s.end());
    size_t rank = (size_t)std::ceil(p * (double)s.size());
    if (rank < 1) rank = 1;
    return s[rank - 1];
}

int main(int argc, char **argv) {
    if (argc < 4) {
        fprintf(stderr, "usage: %s <mode> <wall.tsv> <round.tsv>...\n", argv[0]);
        return 2;
    }
    const char *mode = argv[1];

    std::vector<double> walls;
    {
        FILE *fp = fopen(argv[2], "r");
        if (!fp) { perror("wall"); return 1; }
        char line[256];
        while (fgets(line, sizeof(line), fp)) {
            int round;
            double wall;
            if (sscanf(line, "%d %lf", &round, &wall) == 2) walls.push_back(wall);
        }
        fclose(fp);
    }

    std::vector<Row> rows;
    for (int i = 3; i < argc; ++i) {
        FILE *fp = fopen(argv[i], "r");
        if (!fp) { perror(argv[i]); return 1; }
        char line[256];
        while (fgets(line, sizeof(line), fp)) {
            Row r;
            if (sscanf(line, "%d %lf %15s %ld %ld %ld %ld",
                       &r.wid, &r.dur_ms, r.checksum, &r.vol,
                       &r.nonvol, &r.migrate, &r.samples) == 7)
                rows.push_back(r);
        }
        fclose(fp);
    }
    if (rows.empty() || walls.empty()) {
        fprintf(stderr, "empty data\n");
        return 1;
    }

    size_t n = rows.size();
    std::vector<double> dur;
    double sum_dur = 0, sum_vol = 0, sum_nonvol = 0, sum_mig = 0;
    long max_nonvol = 0, max_mig = 0;
    std::set<std::string> checksums;
    for (const auto &r : rows) {
        dur.push_back(r.dur_ms);
        sum_dur += r.dur_ms;
        sum_vol += r.vol;
        sum_nonvol += r.nonvol;
        sum_mig += r.migrate;
        if (r.nonvol > max_nonvol) max_nonvol = r.nonvol;
        if (r.migrate > max_mig) max_mig = r.migrate;
        checksums.insert(r.checksum);
    }
    std::sort(dur.begin(), dur.end());
    double mean = sum_dur / (double)n;
    double var = 0;
    for (double d : dur) var += (d - mean) * (d - mean);
    double stdev = std::sqrt(var / (double)n);

    std::sort(walls.begin(), walls.end());
    double wall_median = walls[walls.size() / 2];

    printf("mode=%s workers_per_round=%zu rounds=%zu samples=%zu\n",
           mode, n / walls.size(), walls.size(), n);
    printf("wall_ms_median=%.1f wall_ms_min=%.1f wall_ms_max=%.1f\n",
           wall_median, walls.front(), walls.back());
    printf("dur_min_ms=%.1f dur_p50_ms=%.1f dur_p95_ms=%.1f dur_max_ms=%.1f dur_stdev_ms=%.1f\n",
           dur.front(), percentile(dur, 0.50), percentile(dur, 0.95),
           dur.back(), stdev);
    printf("vol_avg_per_worker=%.1f nonvol_avg=%.1f nonvol_max=%ld migrate_avg=%.1f migrate_max=%ld\n",
           sum_vol / (double)n, sum_nonvol / (double)n, max_nonvol,
           sum_mig / (double)n, max_mig);
    printf("checksum_unique=%zu", checksums.size());
    for (const auto &c : checksums) printf(" %s", c.c_str());
    printf("\n");
    return 0;
}
