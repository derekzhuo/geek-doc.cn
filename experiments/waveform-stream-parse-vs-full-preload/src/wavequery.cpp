#include <cerrno>
#include <charconv>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <inttypes.h>
#include <string>
#include <time.h>
#include <vector>

namespace {

constexpr uint64_t kFnvOffset = 14695981039346656037ULL;
constexpr uint64_t kFnvPrime = 1099511628211ULL;

struct Event {
    int64_t ts;
    uint32_t signal;
    uint64_t value;
};

struct Header {
    uint64_t signals = 0;
    uint64_t ticks = 0;
    uint64_t dt_ns = 0;
    uint64_t events = 0;
};

struct Query {
    std::string label;
    std::string file;
    std::string mode;
    std::string emit;
    uint32_t signal = 0;
    int64_t start = 0;
    int64_t end = 0;
};

struct Result {
    uint64_t count = 0;
    uint64_t hash = kFnvOffset;
    int64_t first_ts = -1;
    int64_t last_ts = -1;
};

double elapsed_ms(timespec begin, timespec end) {
    return static_cast<double>(end.tv_sec - begin.tv_sec) * 1000.0 +
           static_cast<double>(end.tv_nsec - begin.tv_nsec) / 1000000.0;
}

void mix_u64(uint64_t &hash, uint64_t value) {
    for (int i = 0; i < 8; ++i) {
        hash ^= static_cast<uint8_t>(value & 0xffULL);
        hash *= kFnvPrime;
        value >>= 8;
    }
}

bool matches(const Event &event, const Query &query) {
    return event.signal == query.signal && event.ts >= query.start &&
           event.ts <= query.end;
}

bool parse_i64(const char *text, int64_t &value) {
    const char *begin = text;
    const char *end = text + std::strlen(text);
    auto [ptr, error] = std::from_chars(begin, end, value);
    return error == std::errc() && ptr == end;
}

bool parse_u64(const char *text, uint64_t &value) {
    const char *begin = text;
    const char *end = text + std::strlen(text);
    auto [ptr, error] = std::from_chars(begin, end, value);
    return error == std::errc() && ptr == end;
}

bool parse_header(char *line, Header &header) {
    unsigned long long signals = 0, ticks = 0, dt_ns = 0, events = 0;
    char extra = 0;
    int fields = std::sscanf(
        line, "WSTREAM1 signals=%llu ticks=%llu dt_ns=%llu events=%llu %c",
        &signals, &ticks, &dt_ns, &events, &extra);
    if (fields != 4 || signals == 0 || ticks == 0 || dt_ns == 0 ||
        events == 0 || events > signals * ticks) {
        return false;
    }
    header = {signals, ticks, dt_ns, events};
    return true;
}

int generate(const std::string &path, uint64_t ticks, uint64_t signals) {
    if (ticks == 0 || signals == 0 || signals > 1024) {
        std::fprintf(stderr, "ERROR invalid generation dimensions\n");
        return 2;
    }
    FILE *out = std::fopen(path.c_str(), "wb");
    if (!out) {
        std::fprintf(stderr, "ERROR cannot open output: %s\n", std::strerror(errno));
        return 4;
    }
    const uint64_t events = ticks * signals;
    if (std::fprintf(out,
                     "WSTREAM1 signals=%" PRIu64 " ticks=%" PRIu64
                     " dt_ns=10 events=%" PRIu64 "\n",
                     signals, ticks, events) < 0) {
        std::fclose(out);
        return 4;
    }
    for (uint64_t tick = 0; tick < ticks; ++tick) {
        for (uint64_t signal = 0; signal < signals; ++signal) {
            uint32_t value = static_cast<uint32_t>(
                (tick * 2654435761ULL) ^ (signal * 2246822519ULL) ^
                (tick >> 7));
            if (std::fprintf(out, "%" PRIu64 ",%" PRIu64 ",%" PRIu32 "\n",
                             tick * 10, signal, value) < 0) {
                std::fclose(out);
                return 4;
            }
        }
    }
    if (std::fclose(out) != 0) {
        return 4;
    }
    std::printf("GENERATE signals=%" PRIu64 " ticks=%" PRIu64
                " dt_ns=10 events=%" PRIu64 "\n",
                signals, ticks, events);
    return 0;
}

std::string status_vmhwm_kb() {
    std::ifstream status("/proc/self/status");
    std::string key;
    while (status >> key) {
        if (key == "VmHWM:") {
            uint64_t value = 0;
            std::string unit;
            status >> value >> unit;
            if (unit == "kB") {
                return std::to_string(value);
            }
            break;
        }
        std::string rest;
        std::getline(status, rest);
    }
    return "unavailable";
}

int query_main(const Query &query) {
    if (query.mode != "full" && query.mode != "stream") {
        std::fprintf(stderr, "ERROR mode must be full or stream\n");
        return 2;
    }
    if (query.start < 0 || query.end < 0 || query.start > query.end) {
        std::fprintf(stderr, "ERROR invalid time window start=%" PRId64
                             " end=%" PRId64 "\n",
                     query.start, query.end);
        return 2;
    }

    timespec begin{}, parsed{}, queried{};
    clock_gettime(CLOCK_MONOTONIC, &begin);
    FILE *in = std::fopen(query.file.c_str(), "rb");
    if (!in) {
        std::fprintf(stderr, "ERROR cannot open input: %s\n", std::strerror(errno));
        return 4;
    }

    Header header;
    char line[256];
    if (!std::fgets(line, sizeof(line), in) || !parse_header(line, header)) {
        std::fprintf(stderr, "ERROR invalid waveform header\n");
        std::fclose(in);
        return 3;
    }

    std::vector<Event> events;
    if (query.mode == "full") {
        events.reserve(static_cast<size_t>(header.events));
    }

    uint64_t scanned = 0;
    int rc = 0;
    while (std::fgets(line, sizeof(line), in)) {
        size_t length = std::strlen(line);
        if (length > 0 && line[length - 1] == '\n') {
            line[--length] = '\0';
        } else if (!std::feof(in)) {
            std::fprintf(stderr, "ERROR line too long at record %" PRIu64 "\n",
                         scanned + 1);
            rc = 3;
            break;
        }
        if (length > 0 && line[length - 1] == '\r') {
            line[--length] = '\0';
        }

        char *first_comma = std::strchr(line, ',');
        char *second_comma = first_comma ? std::strchr(first_comma + 1, ',') : nullptr;
        if (!first_comma || !second_comma ||
            std::strchr(second_comma + 1, ',')) {
            std::fprintf(stderr, "ERROR malformed record %" PRIu64 "\n", scanned + 1);
            rc = 3;
            break;
        }
        *first_comma = '\0';
        *second_comma = '\0';

        Event event{};
        uint64_t ts = 0, signal = 0;
        if (!parse_u64(line, ts) || ts > INT64_MAX ||
            !parse_u64(first_comma + 1, signal) || signal > UINT32_MAX ||
            !parse_u64(second_comma + 1, event.value)) {
            std::fprintf(stderr, "ERROR malformed record %" PRIu64 "\n", scanned + 1);
            rc = 3;
            break;
        }
        event.ts = static_cast<int64_t>(ts);
        event.signal = static_cast<uint32_t>(signal);
        ++scanned;

        if (query.mode == "full") {
            events.push_back(event);
        } else if (matches(event, query)) {
            events.push_back(event);
        }
    }

    if (rc == 0 && std::ferror(in)) {
        std::fprintf(stderr, "ERROR reading input\n");
        rc = 4;
    }
    if (rc == 0 && scanned != header.events) {
        std::fprintf(stderr, "ERROR event count mismatch expected=%" PRIu64
                             " actual=%" PRIu64 "\n",
                     header.events, scanned);
        rc = 3;
    }
    if (std::fclose(in) != 0 && rc == 0) {
        rc = 4;
    }
    if (rc != 0) {
        return rc;
    }

    clock_gettime(CLOCK_MONOTONIC, &parsed);
    Result result;
    FILE *emit = nullptr;
    if (!query.emit.empty()) {
        emit = std::fopen(query.emit.c_str(), "wb");
        if (!emit) {
            std::fprintf(stderr, "ERROR cannot open emit output: %s\n",
                         std::strerror(errno));
            return 4;
        }
    }

    for (const Event &event : events) {
        if (!matches(event, query)) {
            continue;
        }
        ++result.count;
        mix_u64(result.hash, static_cast<uint64_t>(event.ts));
        mix_u64(result.hash, event.signal);
        mix_u64(result.hash, event.value);
        if (result.count == 1) {
            result.first_ts = event.ts;
        }
        result.last_ts = event.ts;
        if (emit) {
            std::fprintf(emit, "%" PRId64 ",%u,%" PRIu64 "\n", event.ts,
                         event.signal, event.value);
        }
    }
    if (emit && std::fclose(emit) != 0) {
        std::fprintf(stderr, "ERROR closing emit output\n");
        return 4;
    }
    clock_gettime(CLOCK_MONOTONIC, &queried);

    std::printf("RESULT q=%s count=%" PRIu64 " hash=%016" PRIx64
                " first_ts=%" PRId64 " last_ts=%" PRId64 "\n",
                query.label.c_str(), result.count, result.hash, result.first_ts,
                result.last_ts);
    std::printf("SCAN q=%s mode=%s events=%" PRIu64 " retained=%zu"
                " sizeof_event=%zu\n",
                query.label.c_str(), query.mode.c_str(), scanned, events.size(),
                sizeof(Event));
    std::printf("TIME q=%s mode=%s parse_ms=%.3f query_ms=%.3f wall_ms=%.3f\n",
                query.label.c_str(), query.mode.c_str(),
                elapsed_ms(begin, parsed), elapsed_ms(parsed, queried),
                elapsed_ms(begin, queried));
    std::printf("MEM q=%s mode=%s vmhwm_kb=%s\n",
                query.label.c_str(), query.mode.c_str(),
                status_vmhwm_kb().c_str());
    return 0;
}

void usage() {
    std::fprintf(stderr,
                 "Usage:\n"
                 "  wavequery generate <file> [--ticks N] [--signals N]\n"
                 "  wavequery query --file F --mode full|stream --label Q"
                 " --signal N --start NS --end NS [--emit F]\n");
}

}  // namespace

int main(int argc, char **argv) {
    if (argc < 2) {
        usage();
        return 2;
    }
    std::string command = argv[1];
    if (command == "generate") {
        if (argc < 3) {
            usage();
            return 2;
        }
        std::string path = argv[2];
        uint64_t ticks = 250000, signals = 32;
        for (int i = 3; i < argc; ++i) {
            if (i + 1 >= argc) {
                usage();
                return 2;
            }
            uint64_t value = 0;
            if (!parse_u64(argv[i + 1], value)) {
                usage();
                return 2;
            }
            if (std::strcmp(argv[i], "--ticks") == 0) {
                ticks = value;
            } else if (std::strcmp(argv[i], "--signals") == 0) {
                signals = value;
            } else {
                usage();
                return 2;
            }
            ++i;
        }
        return generate(path, ticks, signals);
    }
    if (command != "query") {
        usage();
        return 2;
    }

    Query query;
    bool have_file = false, have_signal = false, have_start = false, have_end = false;
    for (int i = 2; i < argc; ++i) {
        if (i + 1 >= argc) {
            usage();
            return 2;
        }
        std::string key = argv[i];
        std::string value = argv[++i];
        if (key == "--file") {
            query.file = value;
            have_file = true;
        } else if (key == "--mode") {
            query.mode = value;
        } else if (key == "--label") {
            query.label = value;
        } else if (key == "--emit") {
            query.emit = value;
        } else if (key == "--signal") {
            uint64_t parsed = 0;
            if (!parse_u64(value.c_str(), parsed) || parsed > UINT32_MAX) {
                usage();
                return 2;
            }
            query.signal = static_cast<uint32_t>(parsed);
            have_signal = true;
        } else if (key == "--start") {
            if (!parse_i64(value.c_str(), query.start)) {
                usage();
                return 2;
            }
            have_start = true;
        } else if (key == "--end") {
            if (!parse_i64(value.c_str(), query.end)) {
                usage();
                return 2;
            }
            have_end = true;
        } else {
            usage();
            return 2;
        }
    }
    if (!have_file || query.mode.empty() || query.label.empty() || !have_signal ||
        !have_start || !have_end) {
        usage();
        return 2;
    }
    return query_main(query);
}
