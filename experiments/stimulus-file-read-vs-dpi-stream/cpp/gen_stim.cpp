#include "generator.hpp"

#include <cinttypes>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

int main(int argc, char** argv) {
    if (argc != 4) {
        std::fprintf(stderr, "usage: gen_stim OUTPUT SEED COUNT\n");
        return 2;
    }

    char* end = nullptr;
    const unsigned long long seed = std::strtoull(argv[2], &end, 10);
    if (!end || *end != '\0' || seed > 0xffffffffull) {
        std::fprintf(stderr, "STIM_ERROR invalid_seed value=%s\n", argv[2]);
        return 2;
    }
    end = nullptr;
    const unsigned long long count = std::strtoull(argv[3], &end, 10);
    if (!end || *end != '\0' || count > 0xffffffffull) {
        std::fprintf(stderr, "STIM_ERROR invalid_count value=%s\n", argv[3]);
        return 2;
    }

    FILE* output = std::fopen(argv[1], "wb");
    if (!output) {
        std::fprintf(stderr, "STIM_ERROR fopen_write path=%s reason=%s\n", argv[1], std::strerror(errno));
        return 2;
    }

    RecordGenerator generator(static_cast<uint32_t>(seed));
    for (uint32_t i = 0; i < static_cast<uint32_t>(count); ++i) {
        const Record record = generator.next(i);
        if (std::fwrite(&record, sizeof(record), 1, output) != 1) {
            std::fprintf(stderr, "STIM_ERROR fwrite index=%" PRIu32 "\n", i);
            std::fclose(output);
            return 3;
        }
    }
    if (std::fclose(output) != 0) {
        std::fprintf(stderr, "STIM_ERROR fclose_write reason=%s\n", std::strerror(errno));
        return 3;
    }

    const unsigned long long bytes = count * sizeof(Record);
    std::printf("GENERATE seed=%llu records=%llu record_bytes=%zu file_bytes=%llu\n",
                 seed, count, sizeof(Record), bytes);
    return 0;
}
