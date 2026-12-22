// C++17 benchmark: std::vector vs std::list insert/erase at head, middle, tail.
// Element type is uint64_t (trivially copyable), so vector shifts use memmove.
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <list>
#include <numeric>
#include <sstream>
#include <string>
#include <vector>

using Clock = std::chrono::steady_clock;

static volatile uint64_t g_sink = 0;

struct Row {
    std::string mode;
    int round;
    int64_t n;
    std::string position;
    int64_t index;
    std::string container;
    int ops;
    double insert_ns_per_op;
    double erase_ns_per_op;
    double pair_ns_per_op;
    int64_t insert_moves;
    int64_t erase_moves;
    int64_t insert_traversal;
    int64_t erase_traversal;
    uint64_t checksum;
};

static double ns_since(Clock::time_point t0) {
    return std::chrono::duration<double, std::nano>(Clock::now() - t0).count();
}

static uint64_t checksum(const std::vector<uint64_t>& v) {
    uint64_t s = 0;
    for (size_t i = 0; i < v.size(); ++i) s += v[i] * (i % 7 + 1);
    return s;
}

static uint64_t checksum(const std::list<uint64_t>& l) {
    uint64_t s = 0;
    size_t i = 0;
    for (uint64_t x : l) { s += x * (i % 7 + 1); ++i; }
    return s;
}

static std::string csv_escape(const std::string& s) { return s; }

static void write_csv(const std::string& path, const std::vector<Row>& rows) {
    std::ofstream out(path);
    if (!out) { std::cerr << "cannot open " << path << "\n"; std::exit(1); }
    out << "mode,round,n,position,index,container,ops,"
        << "insert_ns_per_op,erase_ns_per_op,pair_ns_per_op,"
        << "insert_moves,erase_moves,insert_traversal,erase_traversal,checksum\n";
    out << std::fixed << std::setprecision(3);
    for (const auto& r : rows) {
        out << csv_escape(r.mode) << ',' << r.round << ',' << r.n << ','
            << csv_escape(r.position) << ',' << r.index << ','
            << csv_escape(r.container) << ',' << r.ops << ','
            << r.insert_ns_per_op << ',' << r.erase_ns_per_op << ','
            << r.pair_ns_per_op << ',' << r.insert_moves << ',' << r.erase_moves
            << ',' << r.insert_traversal << ',' << r.erase_traversal << ','
            << r.checksum << '\n';
    }
}

static int64_t index_of(const std::string& pos, int64_t n) {
    if (pos == "head") return 0;
    if (pos == "middle") return n / 2;
    if (pos == "tail") return n;
    return std::stoll(pos);
}

// One pair = insert at fixed index `idx`, then erase at the same `idx`.
// n is the base size before insert (size goes n -> n+1 -> n).
template <typename Container>
static Row run_one(const std::string& mode, int round, int64_t n,
                   const std::string& pos_name, int64_t idx, int ops,
                   const std::string& container_name, Container& c,
                   bool is_vector) {
    const uint64_t base_sum = checksum(c);

    double insert_ns = 0.0;
    double erase_ns = 0.0;
    int64_t insert_moves = 0;
    int64_t erase_moves = 0;
    int64_t insert_trav = 0;
    int64_t erase_trav = 0;
    uint64_t last_checksum = 0;

    for (int k = 0; k < ops; ++k) {
        const uint64_t value = static_cast<uint64_t>(0x9e3779b97f4a7c15ULL ^ (k + 1));
        auto t0 = Clock::now();
        auto it_ins = c.begin();
        std::advance(it_ins, static_cast<ptrdiff_t>(idx));
        c.insert(it_ins, value);
        insert_ns += ns_since(t0);

        auto t1 = Clock::now();
        auto it_era = c.begin();
        std::advance(it_era, static_cast<ptrdiff_t>(idx));
        c.erase(it_era);
        erase_ns += ns_since(t1);

        if (is_vector) {
            // vector shifts (n - idx) elements on insert, (n - idx) on erase
            // because after insert size is n+1 and erase removes index idx.
            insert_moves += (n - idx);
            erase_moves += (n - idx);
        } else {
            // list walks `idx` nodes to locate the insertion/erasure point.
            insert_trav += idx;
            erase_trav += idx;
        }
    }

    last_checksum = checksum(c);
    g_sink = last_checksum;
    if (static_cast<int64_t>(c.size()) != n || last_checksum != base_sum) {
        std::cerr << "CHECK_FAILED mode=" << mode << " container=" << container_name
                  << " pos=" << pos_name << " size=" << c.size() << " n=" << n
                  << " base_sum=" << base_sum << " now_sum=" << last_checksum << "\n";
        std::exit(2);
    }

    Row r;
    r.mode = mode;
    r.round = round;
    r.n = n;
    r.position = pos_name;
    r.index = idx;
    r.container = container_name;
    r.ops = ops;
    r.insert_ns_per_op = insert_ns / ops;
    r.erase_ns_per_op = erase_ns / ops;
    r.pair_ns_per_op = (insert_ns + erase_ns) / ops;
    r.insert_moves = insert_moves;
    r.erase_moves = erase_moves;
    r.insert_traversal = insert_trav;
    r.erase_traversal = erase_trav;
    r.checksum = last_checksum;
    return r;
}

static std::vector<uint64_t> make_values(int64_t n) {
    std::vector<uint64_t> values(static_cast<size_t>(n));
    for (int64_t i = 0; i < n; ++i) values[static_cast<size_t>(i)] = static_cast<uint64_t>(i);
    return values;
}

static double mean_pair(const std::vector<Row>& rows, int64_t n,
                        const std::string& cname, const std::string& pos) {
    double sum = 0;
    int cnt = 0;
    for (const auto& r : rows) {
        if (r.n == n && r.container == cname && r.position == pos && r.mode == "main") {
            sum += r.pair_ns_per_op;
            ++cnt;
        }
    }
    return cnt ? sum / cnt : 0.0;
}

static void print_summary(const std::string& label, const std::vector<Row>& rows) {
    std::cout << "===== " << label << " =====\n";
    for (int64_t n : {100000, 1000000}) {
        for (const auto& cname : {"vector", "list"}) {
            for (const auto& pos : {"head", "middle", "tail"}) {
                double ins = 0, era = 0, pair = 0;
                double pmin = 1e30, pmax = 0;
                int64_t imoves = 0, emoves = 0, itrav = 0, etrav = 0;
                int cnt = 0;
                for (const auto& r : rows) {
                    if (r.n == n && r.container == cname && r.position == pos && r.mode == "main") {
                        ins += r.insert_ns_per_op;
                        era += r.erase_ns_per_op;
                        pair += r.pair_ns_per_op;
                        pmin = std::min(pmin, r.pair_ns_per_op);
                        pmax = std::max(pmax, r.pair_ns_per_op);
                        imoves += r.insert_moves;
                        emoves += r.erase_moves;
                        itrav += r.insert_traversal;
                        etrav += r.erase_traversal;
                        ++cnt;
                    }
                }
                if (!cnt) continue;
                std::cout << "SUMMARY n=" << n << " container=" << cname << " position=" << pos
                          << " rounds=" << cnt
                          << " insert_ns_per_op=" << std::fixed << std::setprecision(1) << ins / cnt
                          << " erase_ns_per_op=" << era / cnt
                          << " pair_ns_per_op=" << pair / cnt
                          << " pair_min_ns=" << pmin << " pair_max_ns=" << pmax
                          << " insert_moves_total=" << imoves
                          << " erase_moves_total=" << emoves
                          << " insert_traversal_total=" << itrav
                          << " erase_traversal_total=" << etrav << '\n';
            }
        }
    }
    std::cout << "===== PAIR_SUMMARY (ns/op, 5 rounds mean) =====\n";
    for (int64_t n : {100000, 1000000}) {
        for (const auto& cname : {"vector", "list"}) {
            std::cout << "PAIR n=" << n << " " << cname
                      << " head=" << std::fixed << std::setprecision(1) << mean_pair(rows, n, cname, "head")
                      << " middle=" << mean_pair(rows, n, cname, "middle")
                      << " tail=" << mean_pair(rows, n, cname, "tail") << '\n';
        }
    }
}

static void print_crossover(const std::vector<Row>& rows) {
    std::cout << "===== CROSSOVER (sweep, 3 rounds mean) =====\n";
    for (int64_t n : {100000, 1000000}) {
        std::vector<int64_t> idxs;
        for (const auto& r : rows) {
            if (r.mode == "sweep" && r.n == n && r.container == "vector") idxs.push_back(r.index);
        }
        std::sort(idxs.begin(), idxs.end());
        idxs.erase(std::unique(idxs.begin(), idxs.end()), idxs.end());
        int64_t last_list = -1, first_vector = -1;
        for (int64_t idx : idxs) {
            double vp = 0, lp = 0;
            int vc = 0, lc = 0;
            for (const auto& r : rows) {
                if (r.mode == "sweep" && r.n == n && r.index == idx) {
                    if (r.container == "vector") { vp += r.pair_ns_per_op; ++vc; }
                    else { lp += r.pair_ns_per_op; ++lc; }
                }
            }
            if (vc && lc && vp / vc > lp / lc) last_list = idx;
            if (vc && lc && vp / vc <= lp / lc && first_vector < 0) first_vector = idx;
        }
        std::cout << "CROSSOVER n=" << n << " list_wins_up_to=" << last_list
                  << " vector_wins_from=" << first_vector
                  << " fraction=" << (first_vector > 0 ? 100.0 * first_vector / n : -1.0) << "%\n";
    }
}

int main(int argc, char** argv) {
    if (argc < 4) {
        std::cerr << "usage: bench <main|sweep> <rounds> <csv_path>\n";
        return 1;
    }
    const std::string mode = argv[1];
    const int rounds = std::atoi(argv[2]);
    const std::string csv_path = argv[3];
    const std::vector<std::string> positions = {"head", "middle", "tail"};
    const std::vector<int64_t> sizes = {100000, 1000000};
    const int ops = 300;
    std::vector<Row> rows;

    if (mode == "main") {
        for (int64_t n : sizes) {
            auto values = make_values(n);
            for (int round = 1; round <= rounds; ++round) {
                for (const auto& pos : positions) {
                    const int64_t idx = index_of(pos, n);
                    std::vector<uint64_t> v;
                    v.reserve(static_cast<size_t>(n + ops));
                    v.insert(v.end(), values.begin(), values.end());
                    rows.push_back(run_one("main", round, n, pos, idx, ops,
                                           "vector", v, true));

                    std::list<uint64_t> l(values.begin(), values.end());
                    rows.push_back(run_one("main", round, n, pos, idx, ops,
                                           "list", l, false));
                }
                std::cout << "MAIN_ROUND_DONE n=" << n << " round=" << round << '\n';
            }
        }
    } else if (mode == "sweep") {
        for (int64_t n : sizes) {
            auto values = make_values(n);
            std::vector<int64_t> idxs;
            for (int64_t p : {0, 10, 100, 1000, 10000, 25000, 50000,
                              75000, 90000, 99000, 100000}) {
                if (p <= n) idxs.push_back(p);
            }
            for (int64_t p : {250000, 500000, 750000, 900000, 990000, 1000000}) {
                if (p <= n) idxs.push_back(p);
            }
            std::sort(idxs.begin(), idxs.end());
            idxs.erase(std::unique(idxs.begin(), idxs.end()), idxs.end());

            for (int64_t idx : idxs) {
                std::string pos = std::to_string(idx);
                double v_pair = 0, l_pair = 0, v_ins = 0, l_ins = 0, v_era = 0, l_era = 0;
                for (int round = 1; round <= rounds; ++round) {
                    std::vector<uint64_t> v;
                    v.reserve(static_cast<size_t>(n + 100));
                    v.insert(v.end(), values.begin(), values.end());
                    Row rv = run_one("sweep", round, n, pos, idx, 100, "vector", v, true);
                    rows.push_back(rv);

                    std::list<uint64_t> l(values.begin(), values.end());
                    Row rl = run_one("sweep", round, n, pos, idx, 100, "list", l, false);
                    rows.push_back(rl);

                    v_pair += rv.pair_ns_per_op; l_pair += rl.pair_ns_per_op;
                    v_ins += rv.insert_ns_per_op; l_ins += rl.insert_ns_per_op;
                    v_era += rv.erase_ns_per_op; l_era += rl.erase_ns_per_op;
                }
                std::cout << "SWEEP n=" << n << " index=" << idx
                          << " vector_pair_ns=" << std::fixed << std::setprecision(1) << v_pair / rounds
                          << " list_pair_ns=" << l_pair / rounds
                          << " vector_insert_ns=" << v_ins / rounds
                          << " list_insert_ns=" << l_ins / rounds
                          << " vector_erase_ns=" << v_era / rounds
                          << " list_erase_ns=" << l_era / rounds
                          << " winner=" << (v_pair <= l_pair ? "vector" : "list") << '\n';
            }
        }
    } else {
        std::cerr << "unknown mode: " << mode << '\n';
        return 1;
    }

    write_csv(csv_path, rows);
    if (mode == "main") print_summary("MAIN_SUMMARY (5 rounds mean)", rows);
    else if (mode == "sweep") print_crossover(rows);
    std::cout << "ROWS_WRITTEN=" << rows.size() << " CSV=" << csv_path << '\n';
    return 0;
}
