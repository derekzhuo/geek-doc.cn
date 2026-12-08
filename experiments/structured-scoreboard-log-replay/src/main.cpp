#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

#include "scoreboard.hpp"

namespace {

struct Args {
    uint64_t seed = 7;
    uint64_t txns = 200;
    int64_t fault = 42;          // -1 disables fault injection
    bool json = false;
    int64_t single_txn = -1;     // >=0: replay only this transaction id
    int64_t stop_cycle = -1;     // >=0: stop after this cycle
};

uint64_t parse_u64(const char *s) { return strtoull(s, nullptr, 10); }

void usage() {
    std::fprintf(stderr,
        "usage: sim --seed N --txns N --fault ID|-1 --format text|json "
        "[--single-txn ID] [--stop-cycle C]\n");
}

Transaction make_transaction(uint64_t seed, uint64_t id) {
    StimulusGen gen(seed);
    Transaction txn{};
    txn.txn_id = id;
    txn.cycle = id;
    for (uint64_t i = 0; i <= id; ++i) {
        uint32_t data = gen.next_u32();
        if (i == id) {
            txn.data = data;
            txn.addr = 0x1000u + static_cast<uint32_t>((id * 4u) & 0xFFFFu);
            txn.op = static_cast<int>(id & 1ULL);
        }
    }
    return txn;
}

void print_text(const Mismatch &m) {
    // Legacy style: a human can see a value disagreement, but no seed,
    // cycle, transaction id or address is emitted, so the failing case
    // cannot be reconstructed mechanically from this line.
    std::printf("ERROR transaction mismatch: got=0x%08x expected=0x%08x\n",
                m.got, m.expected);
}

void print_json(const Mismatch &m) {
    // Structured style: every field needed to rebuild a single-case replay.
    std::printf("{\"event\":\"mismatch\",\"seed\":%llu,\"cycle\":%llu,"
                "\"txn_id\":%llu,\"addr\":\"0x%08x\",\"op\":%d,"
                "\"got\":\"0x%08x\",\"expected\":\"0x%08x\"}\n",
                static_cast<unsigned long long>(m.seed),
                static_cast<unsigned long long>(m.cycle),
                static_cast<unsigned long long>(m.txn_id),
                m.addr, m.op, m.got, m.expected);
}

int run(const Args &args) {
    std::vector<Mismatch> mismatches;

    if (args.json) {
        std::printf("{\"event\":\"start\",\"seed\":%llu,\"txns\":%llu,"
                    "\"fault\":%lld}\n",
                    static_cast<unsigned long long>(args.seed),
                    static_cast<unsigned long long>(args.txns),
                    static_cast<long long>(args.fault));
    }

    uint64_t checked = 0;

    auto evaluate = [&](uint64_t id) {
        Transaction txn = make_transaction(args.seed, id);
        uint32_t expected = reference_value(txn);
        uint64_t fault_id = args.fault < 0 ? UINT64_MAX : static_cast<uint64_t>(args.fault);
        uint32_t got = dut_value(txn, fault_id);
        ++checked;
        if (got != expected) {
            Mismatch m{args.seed, txn.cycle, txn.txn_id, txn.addr, txn.op, got, expected};
            mismatches.push_back(m);
            if (args.json) print_json(m); else print_text(m);
        }
    };

    if (args.single_txn >= 0) {
        evaluate(static_cast<uint64_t>(args.single_txn));
    } else {
        for (uint64_t id = 0; id < args.txns; ++id) {
            evaluate(id);
            if (args.stop_cycle >= 0 && id == static_cast<uint64_t>(args.stop_cycle)) break;
        }
    }

    if (args.json) {
        std::printf("{\"event\":\"end\",\"checked\":%llu,\"errors\":%zu}\n",
                    static_cast<unsigned long long>(checked), mismatches.size());
    } else {
        std::printf("simulation finished: errors=%zu checked=%llu\n",
                    mismatches.size(), static_cast<unsigned long long>(checked));
    }
    return 0;
}

}  // namespace

int main(int argc, char **argv) {
    Args args;
    for (int i = 1; i < argc; ++i) {
        std::string a = argv[i];
        auto next = [&](const char *name) -> const char * {
            if (i + 1 >= argc) { std::fprintf(stderr, "missing value for %s\n", name); usage(); std::exit(2); }
            return argv[++i];
        };
        if (a == "--seed") args.seed = parse_u64(next("--seed"));
        else if (a == "--txns") args.txns = parse_u64(next("--txns"));
        else if (a == "--fault") args.fault = static_cast<int64_t>(parse_u64(next("--fault")));
        else if (a == "--single-txn") args.single_txn = static_cast<int64_t>(parse_u64(next("--single-txn")));
        else if (a == "--stop-cycle") args.stop_cycle = static_cast<int64_t>(parse_u64(next("--stop-cycle")));
        else if (a == "--format") {
            std::string f = next("--format");
            args.json = (f == "json");
            if (f != "text" && f != "json") { std::fprintf(stderr, "bad --format\n"); std::exit(2); }
        } else { std::fprintf(stderr, "unknown arg %s\n", a.c_str()); usage(); std::exit(2); }
    }
    return run(args);
}
