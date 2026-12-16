#include "Vtb_top__Dpi.h"
#include "generator.hpp"

#include <cerrno>
#include <cinttypes>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <deque>
#include <string>
#include <sys/stat.h>

namespace {

constexpr uint64_t kFnvOffset = 14695981039346656037ull;
constexpr uint64_t kFnvPrime = 1099511628211ull;

uint64_t hash_bytes(uint64_t hash, const void* data, size_t size) {
    const auto* bytes = static_cast<const uint8_t*>(data);
    for (size_t i = 0; i < size; ++i) {
        hash ^= bytes[i];
        hash *= kFnvPrime;
    }
    return hash;
}

enum class Mode { None, File, Stream };

Mode mode = Mode::None;
FILE* input = nullptr;
RecordGenerator* generator = nullptr;
uint32_t seed = 0;
uint32_t expected_count = 0;
uint32_t produced = 0;
uint32_t checked = 0;
uint32_t mismatches = 0;
uint64_t input_hash = kFnvOffset;
uint64_t output_hash = kFnvOffset;
std::deque<Record> expected_output;

void reset_state() {
    if (input) {
        std::fclose(input);
        input = nullptr;
    }
    delete generator;
    generator = nullptr;
    expected_output.clear();
    mode = Mode::None;
    produced = 0;
    checked = 0;
    mismatches = 0;
    input_hash = kFnvOffset;
    output_hash = kFnvOffset;
}

}  // namespace

extern "C" int stimulus_init(const char* mode_name, uint32_t seed_value,
                             uint32_t count, const char* path) {
    reset_state();
    seed = seed_value;
    expected_count = count;

    if (std::strcmp(mode_name, "file") == 0) {
        mode = Mode::File;
        input = std::fopen(path, "rb");
        if (!input) {
            std::fprintf(stderr, "STIM_ERROR fopen path=%s reason=%s\n", path, std::strerror(errno));
            return 2;
        }
        struct stat st {};
        if (fstat(fileno(input), &st) != 0) {
            std::fprintf(stderr, "STIM_ERROR fstat path=%s reason=%s\n", path, std::strerror(errno));
            return 2;
        }
        const uint64_t expected_bytes = static_cast<uint64_t>(count) * sizeof(Record);
        if (!S_ISREG(st.st_mode) || static_cast<uint64_t>(st.st_size) != expected_bytes) {
            std::fprintf(stderr,
                         "STIM_ERROR file_size path=%s actual=%" PRIu64
                         " expected=%" PRIu64 " record_bytes=%zu\n",
                         path, static_cast<uint64_t>(st.st_size), expected_bytes, sizeof(Record));
            return 2;
        }
    } else if (std::strcmp(mode_name, "stream") == 0) {
        mode = Mode::Stream;
        generator = new RecordGenerator(seed);
    } else {
        std::fprintf(stderr, "STIM_ERROR unknown_mode value=%s\n", mode_name);
        return 2;
    }
    return 0;
}

extern "C" int stimulus_next(int32_t* txn_id, int32_t* txn_data) {
    if (!txn_id || !txn_data || mode == Mode::None || produced >= expected_count) {
        std::fprintf(stderr, "STIM_ERROR next_state produced=%" PRIu32 " expected=%" PRIu32 "\n",
                     produced, expected_count);
        return -2;
    }

    Record record {};
    if (mode == Mode::File) {
        const size_t got = std::fread(&record, sizeof(record), 1, input);
        if (got != 1) {
            if (std::ferror(input)) {
                std::fprintf(stderr, "STIM_ERROR fread index=%" PRIu32 " reason=%s\n",
                             produced, std::strerror(errno));
            } else {
                std::fprintf(stderr, "STIM_ERROR unexpected_eof index=%" PRIu32
                                     " record_bytes=%zu\n", produced, sizeof(Record));
            }
            return -1;
        }
    } else {
        record = generator->next(produced);
    }

    if (record.id != produced) {
        std::fprintf(stderr, "STIM_ERROR record_id index=%" PRIu32 " actual=%" PRIu32 "\n",
                     produced, record.id);
        return -1;
    }

    input_hash = hash_bytes(input_hash, &record, sizeof(record));
    expected_output.push_back(record);
    ++produced;
    *txn_id = static_cast<int32_t>(record.id);
    *txn_data = static_cast<int32_t>(record.data);
    return 1;
}

extern "C" void stimulus_check_output(int32_t got_data) {
    ++checked;
    if (expected_output.empty()) {
        ++mismatches;
        std::fprintf(stderr, "STIM_ERROR unexpected_output checked=%" PRIu32 "\n", checked);
        return;
    }

    const Record expected = expected_output.front();
    expected_output.pop_front();
    uint8_t output_bytes[8];
    const uint32_t id = expected.id;
    const uint32_t data = static_cast<uint32_t>(got_data);
    std::memcpy(output_bytes, &id, 4);
    std::memcpy(output_bytes + 4, &data, 4);
    output_hash = hash_bytes(output_hash, output_bytes, sizeof(output_bytes));

    if (static_cast<uint32_t>(got_data) != expected.data) {
        ++mismatches;
        if (mismatches <= 5) {
            std::fprintf(stderr,
                         "STIM_ERROR data_mismatch index=%" PRIu32
                         " expected=0x%08" PRIx32 " got=0x%08" PRIx32 "\n",
                         expected.id, expected.data, data);
        }
    }
}

extern "C" int stimulus_finish() {
    const bool ok = produced == expected_count && checked == expected_count &&
                    expected_output.empty() && mismatches == 0;
    std::printf("STIM_SUMMARY mode=%s seed=%" PRIu32 " txns=%" PRIu32
                " checked=%" PRIu32 " mismatches=%" PRIu32
                " input_hash=%016" PRIx64 " output_hash=%016" PRIx64
                " status=%s\n",
                mode == Mode::File ? "file" : "stream", seed, produced, checked,
                mismatches, input_hash, output_hash, ok ? "PASS" : "FAIL");
    if (input) {
        std::fclose(input);
        input = nullptr;
    }
    return ok ? 0 : 1;
}
