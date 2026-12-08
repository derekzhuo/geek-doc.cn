#ifndef SCOREBOARD_HPP
#define SCOREBOARD_HPP

#include <cstdint>
#include <string>

// Deterministic LCG so a given seed reproduces the exact transaction stream.
// No wall-clock input: replaying --seed N must yield byte-identical stimulus.
class StimulusGen {
public:
    explicit StimulusGen(uint64_t seed) : state_(seed) {}

    uint32_t next_u32() {
        state_ = state_ * 6364136223846793005ULL + 1442695040888963407ULL;
        return static_cast<uint32_t>(state_ >> 32);
    }

private:
    uint64_t state_;
};

struct Transaction {
    uint64_t txn_id;
    uint64_t cycle;
    uint32_t addr;
    int op;          // 0 = write, 1 = read
    uint32_t data;
};

// Reference model: the value the design is contractually expected to produce.
inline uint32_t reference_value(const Transaction &txn) {
    return txn.data ^ 0xABCD1234u;
}

// DUT model. Normally tracks the reference model. At the injected fault id it
// flips one bit, producing a real mismatch the scoreboard must catch.
inline uint32_t dut_value(const Transaction &txn, uint64_t fault_txn_id) {
    uint32_t expected = reference_value(txn);
    if (txn.txn_id == fault_txn_id) {
        return expected ^ 0x00000001u;
    }
    return expected;
}

struct Mismatch {
    uint64_t seed;
    uint64_t cycle;
    uint64_t txn_id;
    uint32_t addr;
    int op;
    uint32_t got;
    uint32_t expected;
};

#endif
