#define _FILE_OFFSET_BITS 64

#include <cerrno>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <unistd.h>

#include <fstream>
#include <string>

namespace {
constexpr std::size_t kRecordSize = 64;
constexpr std::size_t kSkipStrideRecords = 64;  // one record per page

struct Record {
    std::uint64_t seq;
    std::uint64_t rng;
    std::uint8_t payload[kRecordSize - 16];
};
static_assert(sizeof(Record) == kRecordSize, "Record must be packed to 64 bytes");

struct RusageSnapshot {
    long minflt = 0;
    long majflt = 0;
    long maxrss_kb = 0;
};

std::uint64_t splitmix64(std::uint64_t x) {
    x += 0x9e3779b97f4a7c15ULL;
    x = (x ^ (x >> 30)) * 0xbf58476d1ce4e5b9ULL;
    x = (x ^ (x >> 27)) * 0x94d049bb133111ebULL;
    return x ^ (x >> 31);
}

RusageSnapshot rusage_now() {
    rusage ru{};
    if (getrusage(RUSAGE_SELF, &ru) != 0) {
        std::perror("getrusage");
        std::exit(1);
    }
    return {ru.ru_minflt, ru.ru_majflt, ru.ru_maxrss};
}

long current_rss_kb() {
    std::ifstream status("/proc/self/status");
    std::string line;
    while (std::getline(status, line)) {
        long value = 0;
        if (std::sscanf(line.c_str(), "VmRSS: %ld kB", &value) == 1) return value;
    }
    return -1;
}

void fail(const std::string& message) {
    std::fprintf(stderr, "%s: %s\n", message.c_str(), std::strerror(errno));
    std::exit(1);
}

void generate(const std::string& path, std::size_t mib) {
    std::ofstream out(path, std::ios::binary | std::ios::trunc);
    if (!out) fail("open output");
    const std::size_t total = mib * 1024ULL * 1024ULL;
    const std::size_t count = total / sizeof(Record);
    Record record{};
    for (std::size_t i = 0; i < count; ++i) {
        record.seq = i;
        record.rng = splitmix64(0x51a7ULL + i);
        for (std::size_t j = 0; j < sizeof(record.payload); ++j) {
            record.payload[j] = static_cast<std::uint8_t>((i + j) & 0xffU);
        }
        out.write(reinterpret_cast<const char*>(&record), sizeof(record));
    }
    if (!out) fail("write output");
}

std::uint64_t fold_record(const Record& record, std::uint64_t checksum) {
    checksum ^= record.seq + 0x9e3779b97f4a7c15ULL + (checksum << 6) + (checksum >> 2);
    checksum ^= record.rng + 0x9e3779b97f4a7c15ULL + (checksum << 6) + (checksum >> 2);
    checksum ^= record.payload[0] + 0x9e3779b97f4a7c15ULL + (checksum << 6) + (checksum >> 2);
    checksum ^= record.payload[sizeof(record.payload) - 1] + 0x9e3779b97f4a7c15ULL
                + (checksum << 6) + (checksum >> 2);
    return checksum;
}

void drop_page_cache(int fd) {
    if (fsync(fd) != 0) fail("fsync before fadvise");
    if (posix_fadvise(fd, 0, 0, POSIX_FADV_DONTNEED) != 0) fail("posix_fadvise DONTNEED");
}

void scan_mmap(int fd, std::size_t file_size, bool cold, bool skip) {
    if (cold) drop_page_cache(fd);
    void* mapping = mmap(nullptr, file_size, PROT_READ, MAP_PRIVATE, fd, 0);
    if (mapping == MAP_FAILED) fail("mmap");
    const auto* base = static_cast<const Record*>(mapping);
    const std::size_t count = file_size / sizeof(Record);
    const std::size_t stride = skip ? kSkipStrideRecords : 1;
    const int advice = skip ? MADV_RANDOM : MADV_SEQUENTIAL;
    if (madvise(const_cast<void*>(mapping), file_size, advice) != 0) fail("madvise");

    const long rss_before = current_rss_kb();
    const RusageSnapshot before = rusage_now();
    const auto start = std::chrono::steady_clock::now();

    std::uint64_t checksum = 0;
    std::size_t visited = 0;
    for (std::size_t i = 0; i < count; i += stride) {
        checksum = fold_record(base[i], checksum);
        ++visited;
    }

    const auto end = std::chrono::steady_clock::now();
    const RusageSnapshot after = rusage_now();
    const long rss_after = current_rss_kb();
    if (munmap(mapping, file_size) != 0) fail("munmap");

    const double elapsed_ms =
        std::chrono::duration_cast<std::chrono::duration<double, std::milli>>(end - start).count();
    const double mib_s = (visited * sizeof(Record)) / (1024.0 * 1024.0) / (elapsed_ms / 1000.0);
    std::printf("records=%zu checksum=%016llx elapsed_ms=%.3f throughput_mib_s=%.3f minflt=%ld majflt=%ld rss_delta_kb=%ld\n",
                visited, static_cast<unsigned long long>(checksum), elapsed_ms, mib_s,
                after.minflt - before.minflt, after.majflt - before.majflt, rss_after - rss_before);
}

void scan_fread(int fd, const std::string& path, std::size_t file_size, bool cold, bool skip) {
    if (cold) drop_page_cache(fd);
    std::FILE* file = std::fopen(path.c_str(), "rb");
    if (!file) fail("fopen");
    const std::size_t count = file_size / sizeof(Record);
    const std::size_t stride = skip ? kSkipStrideRecords : 1;
    const int advice = skip ? POSIX_FADV_RANDOM : POSIX_FADV_SEQUENTIAL;
    if (posix_fadvise(fileno(file), 0, 0, advice) != 0) fail("posix_fadvise access pattern");

    const long rss_before = current_rss_kb();
    const RusageSnapshot before = rusage_now();
    const auto start = std::chrono::steady_clock::now();

    std::uint64_t checksum = 0;
    std::size_t visited = 0;
    Record record{};
    if (!skip) {
        while (visited < count) {
            if (std::fread(&record, sizeof(record), 1, file) != 1) fail("fread record");
            checksum = fold_record(record, checksum);
            ++visited;
        }
    } else {
        for (std::size_t i = 0; i < count; i += stride) {
            if (fseeko(file, static_cast<off_t>(i * sizeof(Record)), SEEK_SET) != 0) fail("fseeko");
            if (std::fread(&record, sizeof(record), 1, file) != 1) fail("fread skipped record");
            checksum = fold_record(record, checksum);
            ++visited;
        }
    }

    const auto end = std::chrono::steady_clock::now();
    const RusageSnapshot after = rusage_now();
    const long rss_after = current_rss_kb();
    std::fclose(file);

    const double elapsed_ms =
        std::chrono::duration_cast<std::chrono::duration<double, std::milli>>(end - start).count();
    const double mib_s = (visited * sizeof(Record)) / (1024.0 * 1024.0) / (elapsed_ms / 1000.0);
    std::printf("records=%zu checksum=%016llx elapsed_ms=%.3f throughput_mib_s=%.3f minflt=%ld majflt=%ld rss_delta_kb=%ld\n",
                visited, static_cast<unsigned long long>(checksum), elapsed_ms, mib_s,
                after.minflt - before.minflt, after.majflt - before.majflt, rss_after - rss_before);
}
}  // namespace

int main(int argc, char** argv) {
    if (argc < 2) {
        std::fprintf(stderr, "usage: %s gen <file> <mib> | scan <file> <mmap|fread> <cold|hot> [skip]\n", argv[0]);
        return 2;
    }
    const std::string command = argv[1];
    if (command == "gen" && argc == 4) {
        generate(argv[2], static_cast<std::size_t>(std::strtoul(argv[3], nullptr, 10)));
        return 0;
    }
    if (command == "scan" && (argc == 5 || argc == 6)) {
        const std::string path = argv[2];
        const std::string backend = argv[3];
        const bool cold = std::string(argv[4]) == "cold";
        const bool skip = argc == 6 && std::string(argv[5]) == "skip";
        int fd = open(path.c_str(), O_RDONLY);
        if (fd < 0) fail("open input");
        struct stat st{};
        if (fstat(fd, &st) != 0) fail("fstat");
        if (backend == "mmap") {
            scan_mmap(fd, static_cast<std::size_t>(st.st_size), cold, skip);
        } else if (backend == "fread") {
            scan_fread(fd, path, static_cast<std::size_t>(st.st_size), cold, skip);
        } else {
            std::fprintf(stderr, "backend must be mmap or fread\n");
            return 2;
        }
        close(fd);
        return 0;
    }
    std::fprintf(stderr, "invalid arguments\n");
    return 2;
}
