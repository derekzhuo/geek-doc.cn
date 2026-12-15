#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string_view>
#include <vector>

#include <signal.h>
#include <unistd.h>

namespace {

constexpr std::size_t kLineCapacity = 256;
constexpr std::uint64_t kFnvOffset = 14695981039346656037ULL;
constexpr std::uint64_t kFnvPrime = 1099511628211ULL;

struct Options {
    int events = 200000;
    int crash_after = 0;
    int error_every = 4096;
    std::size_t buffer_bytes = 65536;
    std::string_view mode = "default";
};

bool parse_int(const char* text, int& value) {
    char* end = nullptr;
    long parsed = std::strtol(text, &end, 10);
    if (end == text || *end != '\0' || parsed <= 0 || parsed > 10000000) {
        return false;
    }
    value = static_cast<int>(parsed);
    return true;
}

bool parse_size(const char* text, std::size_t& value) {
    char* end = nullptr;
    unsigned long long parsed = std::strtoull(text, &end, 10);
    if (end == text || *end != '\0' || parsed < 4096 || parsed > 1048576) {
        return false;
    }
    value = static_cast<std::size_t>(parsed);
    return true;
}

bool parse_options(int argc, char** argv, Options& options) {
    for (int i = 1; i < argc; i += 2) {
        if (i + 1 >= argc) {
            return false;
        }
        const char* key = argv[i];
        const char* value = argv[i + 1];
        if (std::strcmp(key, "--events") == 0) {
            if (!parse_int(value, options.events)) return false;
        } else if (std::strcmp(key, "--crash-after") == 0) {
            if (!parse_int(value, options.crash_after)) return false;
        } else if (std::strcmp(key, "--error-every") == 0) {
            if (!parse_int(value, options.error_every)) return false;
        } else if (std::strcmp(key, "--buffer-bytes") == 0) {
            if (!parse_size(value, options.buffer_bytes)) return false;
        } else if (std::strcmp(key, "--mode") == 0) {
            options.mode = value;
        } else {
            return false;
        }
    }
    if (options.crash_after > options.events) return false;
    return options.mode == "format" || options.mode == "default" ||
           options.mode == "line" || options.mode == "fixed" ||
           options.mode == "critical";
}

std::uint64_t mix_tag(std::uint32_t txn, std::uint32_t expected,
                      std::uint32_t actual) {
    std::uint64_t value = static_cast<std::uint64_t>(txn) *
                          0x9E3779B97F4A7C15ULL;
    value ^= static_cast<std::uint64_t>(expected) << 32;
    value ^= actual;
    return value;
}

}  // namespace

int main(int argc, char** argv) {
    Options options;
    if (!parse_options(argc, argv, options)) {
        std::fprintf(stderr,
                     "usage: scoreboard_log --mode "
                     "format|default|line|fixed|critical "
                     "[--events N] [--crash-after N] [--error-every N] "
                     "[--buffer-bytes N]\n");
        return 2;
    }

    std::vector<char> explicit_buffer;
    if (options.mode == "fixed" || options.mode == "critical") {
        explicit_buffer.resize(options.buffer_bytes);
        if (setvbuf(stdout, explicit_buffer.data(), _IOFBF,
                    explicit_buffer.size()) != 0) {
            std::perror("setvbuf");
            return 1;
        }
    }

    std::uint64_t signature = kFnvOffset;
    std::uint64_t bytes = 0;

    for (int seq = 0; seq < options.events; ++seq) {
        const bool periodic_error = seq % options.error_every == 0;
        const bool forced_assert = options.crash_after > 0 &&
                                   seq == options.crash_after - 1;
        const bool mismatch = periodic_error || forced_assert;
        const char* level = forced_assert ? "ASSERT"
                                          : (periodic_error ? "ERROR" : "INFO");

        const std::uint32_t txn = static_cast<std::uint32_t>(seq) * 3u + 11u;
        const std::uint32_t expected =
            0xA0000000u + static_cast<std::uint32_t>(seq) * 17u;
        const std::uint32_t actual = expected ^ (mismatch ? 1u : 0u);
        const std::uint64_t tag = mix_tag(txn, expected, actual);

        char line[kLineCapacity];
        const int length = std::snprintf(
            line, sizeof(line),
            "SCOREBOARD seq=%08d cycle=%08d txn=%08x expected=%08x "
            "actual=%08x level=%-6s tag=%016llx\n",
            seq, seq + 100, txn, expected, actual, level,
            static_cast<unsigned long long>(tag));
        if (length <= 0 || static_cast<std::size_t>(length) >= sizeof(line)) {
            std::fprintf(stderr, "line formatting failed at seq=%d\n", seq);
            return 1;
        }

        for (int i = 0; i < length; ++i) {
            signature ^= static_cast<unsigned char>(line[i]);
            signature *= kFnvPrime;
        }
        bytes += static_cast<unsigned long long>(length);

        if (options.mode != "format") {
            if (std::fwrite(line, 1, static_cast<std::size_t>(length), stdout) !=
                static_cast<std::size_t>(length)) {
                std::perror("fwrite");
                return 1;
            }
            if (options.mode == "line" ||
                (options.mode == "critical" && mismatch)) {
                if (std::fflush(stdout) != 0) {
                    std::perror("fflush");
                    return 1;
                }
            }
        }

        if (forced_assert) {
            kill(getpid(), SIGKILL);
            std::fprintf(stderr, "SIGKILL returned at seq=%d\n", seq);
            return 1;
        }
    }

    if (std::fclose(stdout) != 0) {
        std::perror("fclose");
        return 1;
    }

    std::fprintf(stderr,
                 "RUN mode=%s events=%d bytes=%llu signature=%016llx "
                 "crash_after=%d buffer_bytes=%zu\n",
                 std::string_view(options.mode).data(), options.events,
                 static_cast<unsigned long long>(bytes),
                 static_cast<unsigned long long>(signature),
                 options.crash_after, options.buffer_bytes);
    return 0;
}
