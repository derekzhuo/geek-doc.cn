#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <map>
#include <optional>
#include <sstream>
#include <string>
#include <sys/resource.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>
#include <vector>

namespace fs = std::filesystem;
using Clock = std::chrono::steady_clock;

static double elapsedMs(Clock::time_point start, Clock::time_point end) {
    return std::chrono::duration<double, std::milli>(end - start).count();
}

static uint32_t runTest(int testId, int iterations, int memoryKiB) {
    const size_t memoryWords = static_cast<size_t>(memoryKiB) * 1024 / sizeof(uint32_t);
    std::vector<uint32_t> memory(std::max<size_t>(1, memoryWords));
    uint32_t state = 0x9e3779b9u ^ static_cast<uint32_t>(testId) * 0x85ebca6bu;
    for (size_t i = 0; i < memory.size(); ++i) {
        state ^= static_cast<uint32_t>(i) + 0x7f4a7c15u;
        state *= 16777619u;
        memory[i] = state;
    }

    constexpr size_t HOT_WORDS = 2048;  // 8 KiB, separate from the resident memory budget.
    std::array<uint32_t, HOT_WORDS> hot{};
    for (size_t i = 0; i < HOT_WORDS; ++i) {
        hot[i] = memory[(i * 257 + static_cast<size_t>(testId) * 17) % memory.size()];
    }

    uint32_t checksum = 0x811c9dc5u ^ static_cast<uint32_t>(testId);
    for (int it = 0; it < iterations; ++it) {
        for (size_t i = 0; i < HOT_WORDS; ++i) {
            uint32_t value = hot[i] ^ (static_cast<uint32_t>(it) * 131u +
                                       static_cast<uint32_t>(i));
            value *= 16777619u;
            hot[i] = value;
            checksum ^= value;
            checksum *= 16777619u;
        }
    }
    for (uint32_t value : memory) {
        checksum ^= value + 0x9e3779b9u + (checksum << 6) + (checksum >> 2);
    }
    return checksum;
}

static std::string hex32(uint32_t value) {
    std::ostringstream out;
    out << std::hex << std::nouppercase << std::setw(8) << std::setfill('0') << value;
    return out.str();
}

static uint64_t fnvUpdate(uint64_t hash, const std::string& text) {
    for (unsigned char c : text) {
        hash ^= c;
        hash *= 1099511628211ULL;
    }
    return hash;
}

struct Options {
    std::string mode;
    int tests = 48;
    int testId = 1;
    int workers = 1;
    int round = 1;
    int iterations = 50000;
    int memoryKiB = 4096;
    int failTest = -1;
    int badSignatureTest = -1;
    std::string expected;
    std::string outdir = "results/raw";
    std::string tag;
};

static int requireInt(const std::string& value, const std::string& name) {
    try {
        size_t used = 0;
        int parsed = std::stoi(value, &used);
        if (used != value.size()) throw std::invalid_argument("trailing characters");
        return parsed;
    } catch (...) {
        throw std::runtime_error("invalid integer for " + name + ": " + value);
    }
}

static Options parseOptions(int argc, char** argv) {
    if (argc < 2) throw std::runtime_error("missing mode");
    Options opt;
    opt.mode = argv[1];
    for (int i = 2; i < argc; ++i) {
        std::string key = argv[i];
        if (i + 1 >= argc) throw std::runtime_error("missing value for " + key);
        std::string value = argv[++i];
        if (key == "--tests") opt.tests = requireInt(value, key);
        else if (key == "--test") opt.testId = requireInt(value, key);
        else if (key == "--workers") opt.workers = requireInt(value, key);
        else if (key == "--round") opt.round = requireInt(value, key);
        else if (key == "--iters") opt.iterations = requireInt(value, key);
        else if (key == "--memory-kib") opt.memoryKiB = requireInt(value, key);
        else if (key == "--fail-test") opt.failTest = requireInt(value, key);
        else if (key == "--bad-signature-test") opt.badSignatureTest = requireInt(value, key);
        else if (key == "--expected") opt.expected = value;
        else if (key == "--outdir") opt.outdir = value;
        else if (key == "--tag") opt.tag = value;
        else throw std::runtime_error("unknown option: " + key);
    }
    if (opt.tests <= 0 || opt.workers <= 0 || opt.iterations <= 0 || opt.memoryKiB <= 0) {
        throw std::runtime_error("tests, workers, iterations and memory-kib must be positive");
    }
    if (opt.tag.empty()) {
        std::ostringstream tag;
        tag << "w" << std::setw(2) << std::setfill('0') << opt.workers
            << "-r" << opt.round;
        opt.tag = tag.str();
    }
    return opt;
}

static int runManifest(const Options& opt) {
    if (opt.expected.empty()) throw std::runtime_error("manifest requires --expected");
    fs::path target(opt.expected);
    if (target.has_parent_path()) fs::create_directories(target.parent_path());
    std::ofstream out(target);
    if (!out) throw std::runtime_error("cannot write manifest: " + opt.expected);
    out << "test\tsignature\n";
    for (int id = 1; id <= opt.tests; ++id) {
        out << id << '\t' << hex32(runTest(id, opt.iterations, opt.memoryKiB)) << '\n';
    }
    std::cout << "MANIFEST tests=" << opt.tests << " iters=" << opt.iterations
              << " memory_kib=" << opt.memoryKiB << " file=" << opt.expected << '\n';
    return 0;
}

static int runWorker(const Options& opt) {
    uint32_t signature = runTest(opt.testId, opt.iterations, opt.memoryKiB);
    if (opt.badSignatureTest == 1) signature ^= 0x1u;
    std::cout << "RESULT test=" << opt.testId << " sig=" << hex32(signature) << '\n';
    if (opt.failTest == 1) {
        std::cerr << "INJECTED_EXIT_FAILURE test=" << opt.testId << '\n';
        return 2;
    }
    return 0;
}

struct Result {
    int slot = -1;
    int test = 0;
    double wallMs = 0;
    long cpuUserMs = 0;
    long cpuSysMs = 0;
    long maxRssKiB = 0;
    int exitCode = 0;
    int signal = 0;
    std::string status;
    std::string expectedSig;
    std::string actualSig;
};

struct Slot {
    pid_t pid = -1;
    int pipeFd = -1;
    int test = 0;
    Clock::time_point start;
    long maxRssKiB = 0;
};

static long ticksToMs(timeval tv) {
    return tv.tv_sec * 1000L + tv.tv_usec / 1000L;
}

static std::string readChildOutput(int fd) {
    std::string output;
    std::array<char, 4096> buffer{};
    while (true) {
        ssize_t count = read(fd, buffer.data(), buffer.size());
        if (count > 0) output.append(buffer.data(), static_cast<size_t>(count));
        else if (count == 0) break;
        else if (errno == EINTR) continue;
        else break;
    }
    close(fd);
    return output;
}

static std::string extractSignature(const std::string& output) {
    std::istringstream lines(output);
    std::string line;
    while (std::getline(lines, line)) {
        std::istringstream tokens(line);
        std::string token;
        while (tokens >> token) {
            if (token.rfind("sig=", 0) == 0 && token.size() >= 12) {
                return token.substr(4, 8);
            }
        }
    }
    return "missing";
}

static long sampleChildRssKiB(const std::vector<Slot>& slots) {
    const long pageKiB = sysconf(_SC_PAGESIZE) / 1024;
    long total = 0;
    for (const Slot& slot : slots) {
        if (slot.pid <= 0) continue;
        std::ifstream statm("/proc/" + std::to_string(slot.pid) + "/statm");
        long sizePages = 0;
        long residentPages = 0;
        if (statm >> sizePages >> residentPages) total += residentPages * pageKiB;
    }
    return total;
}

static std::string selfExecutable() {
    std::array<char, 4096> buffer{};
    ssize_t size = readlink("/proc/self/exe", buffer.data(), buffer.size() - 1);
    if (size <= 0) throw std::runtime_error("readlink /proc/self/exe failed");
    buffer[static_cast<size_t>(size)] = '\0';
    return std::string(buffer.data());
}

static int runPool(const Options& opt) {
    std::ifstream manifestFile(opt.expected);
    if (!manifestFile) throw std::runtime_error("cannot open expected manifest: " + opt.expected);
    std::map<int, std::string> expected;
    std::string line;
    std::getline(manifestFile, line);
    while (std::getline(manifestFile, line)) {
        std::istringstream row(line);
        int id = 0;
        std::string signature;
        if (row >> id >> signature) expected[id] = signature;
    }
    for (int id = 1; id <= opt.tests; ++id) {
        if (!expected.count(id)) throw std::runtime_error("manifest lacks test " + std::to_string(id));
    }

    std::vector<Slot> slots(opt.workers);
    std::vector<Result> results;
    results.reserve(opt.tests);
    const std::string executable = selfExecutable();
    int nextTest = 1;
    int completed = 0;
    long sampledRssPeakKiB = 0;
    const auto start = Clock::now();
    auto lastRssSample = start;

    auto launch = [&](Slot& slot, int testId) {
        int descriptors[2];
        if (pipe(descriptors) != 0) throw std::runtime_error("pipe failed");
        pid_t pid = fork();
        if (pid < 0) throw std::runtime_error("fork failed");
        if (pid == 0) {
            close(descriptors[0]);
            dup2(descriptors[1], STDOUT_FILENO);
            dup2(descriptors[1], STDERR_FILENO);
            close(descriptors[1]);
            std::vector<std::string> args = {
                executable, "worker", "--test", std::to_string(testId),
                "--iters", std::to_string(opt.iterations),
                "--memory-kib", std::to_string(opt.memoryKiB)
            };
            if (testId == opt.failTest) {
                args.push_back("--fail-test");
                args.push_back("1");
            }
            if (testId == opt.badSignatureTest) {
                args.push_back("--bad-signature-test");
                args.push_back("1");
            }
            std::vector<char*> argv;
            for (std::string& arg : args) argv.push_back(arg.data());
            argv.push_back(nullptr);
            execv(executable.c_str(), argv.data());
            perror("execv");
            _exit(127);
        }
        close(descriptors[1]);
        slot.pid = pid;
        slot.pipeFd = descriptors[0];
        slot.test = testId;
        slot.start = Clock::now();
    };

    while (nextTest <= opt.tests) {
        bool launchedAny = false;
        for (Slot& slot : slots) {
            if (slot.pid < 0 && nextTest <= opt.tests) {
                launch(slot, nextTest++);
                launchedAny = true;
            }
        }
        if (!launchedAny) break;
    }
    sampledRssPeakKiB = std::max(sampledRssPeakKiB, sampleChildRssKiB(slots));

    while (completed < opt.tests) {
        int status = 0;
        rusage usage{};
        pid_t pid = wait4(-1, &status, WNOHANG, &usage);
        if (pid > 0) {
            auto finishedAt = Clock::now();
            auto it = std::find_if(slots.begin(), slots.end(), [&](const Slot& s) {
                return s.pid == pid;
            });
            if (it == slots.end()) throw std::runtime_error("reaped unknown pid");
            std::string output = readChildOutput(it->pipeFd);
            Result result;
            result.slot = static_cast<int>(it - slots.begin()) + 1;
            result.test = it->test;
            result.wallMs = elapsedMs(it->start, finishedAt);
            result.cpuUserMs = ticksToMs(usage.ru_utime);
            result.cpuSysMs = ticksToMs(usage.ru_stime);
            result.maxRssKiB = usage.ru_maxrss;
            result.expectedSig = expected[result.test];
            result.actualSig = extractSignature(output);
            if (WIFEXITED(status)) {
                result.exitCode = WEXITSTATUS(status);
                if (result.exitCode != 0) result.status = "exit_failure";
            } else if (WIFSIGNALED(status)) {
                result.signal = WTERMSIG(status);
                result.status = "signal";
            }
            if (result.status.empty() && result.actualSig != result.expectedSig) {
                result.status = "signature_mismatch";
            }
            if (result.status.empty()) result.status = "ok";
            it->maxRssKiB = std::max(it->maxRssKiB, result.maxRssKiB);
            it->pid = -1;
            it->pipeFd = -1;
            results.push_back(result);
            ++completed;

            if (nextTest <= opt.tests) {
                launch(*it, nextTest++);
            }
        } else if (pid == 0) {
            auto now = Clock::now();
            if (elapsedMs(lastRssSample, now) >= 20.0) {
                sampledRssPeakKiB = std::max(sampledRssPeakKiB, sampleChildRssKiB(slots));
                lastRssSample = now;
            }
            usleep(2000);
        } else if (errno != EINTR) {
            throw std::runtime_error("wait4 failed");
        }
    }
    const auto end = Clock::now();
    double makespanMs = elapsedMs(start, end);

    long failed = 0;
    long signatureMismatch = 0;
    long cpuUserMs = 0;
    long cpuSysMs = 0;
    long maxChildRssKiB = 0;
    long rssSlotEnvelopeKiB = 0;
    for (const Result& result : results) {
        if (result.status == "exit_failure" || result.status == "signal") ++failed;
        if (result.status == "signature_mismatch") ++signatureMismatch;
        cpuUserMs += result.cpuUserMs;
        cpuSysMs += result.cpuSysMs;
        maxChildRssKiB = std::max(maxChildRssKiB, result.maxRssKiB);
    }
    for (const Slot& slot : slots) rssSlotEnvelopeKiB += slot.maxRssKiB;

    std::sort(results.begin(), results.end(), [](const Result& a, const Result& b) {
        return a.test < b.test;
    });
    uint64_t actualDigest = 1469598103934665603ULL;
    uint64_t expectedDigest = 1469598103934665603ULL;
    for (const Result& result : results) {
        actualDigest = fnvUpdate(actualDigest, std::to_string(result.test) + ":" +
                                                   result.actualSig + "\n");
        expectedDigest = fnvUpdate(expectedDigest, std::to_string(result.test) + ":" +
                                                     result.expectedSig + "\n");
    }
    std::ostringstream digestHex;
    digestHex << std::hex << std::nouppercase << std::setw(16) << std::setfill('0')
              << actualDigest;
    std::ostringstream expectedDigestHex;
    expectedDigestHex << std::hex << std::nouppercase << std::setw(16) << std::setfill('0')
                      << expectedDigest;

    fs::path outdir(opt.outdir);
    fs::create_directories(outdir);
    const fs::path testPath = outdir / ("tests-" + opt.tag + ".tsv");
    std::ofstream testOut(testPath);
    testOut << "workers\tround\tslot\ttest\twall_ms\tcpu_user_ms\tcpu_sys_ms\t"
               "max_rss_kib\texit_code\tsignal\tstatus\texpected_sig\tactual_sig\n";
    for (const Result& result : results) {
        testOut << opt.workers << '\t' << opt.round << '\t' << result.slot << '\t'
                << result.test << '\t' << std::fixed << std::setprecision(3)
                << result.wallMs << '\t' << result.cpuUserMs << '\t' << result.cpuSysMs
                << '\t' << result.maxRssKiB << '\t' << result.exitCode << '\t'
                << result.signal << '\t' << result.status << '\t' << result.expectedSig
                << '\t' << result.actualSig << '\n';
    }
    testOut.close();

    const long totalCpuMs = cpuUserMs + cpuSysMs;
    const double cpuCores = totalCpuMs / std::max(1.0, makespanMs);
    const long visibleCpus = sysconf(_SC_NPROCESSORS_ONLN);
    const std::string status = (failed == 0 && signatureMismatch == 0) ? "OK" : "REJECTED";
    const fs::path runPath = outdir / ("run-" + opt.tag + ".tsv");
    std::ofstream runOut(runPath);
    runOut << "tag\tworkers\tround\ttests\tfailed\tsignature_mismatch\tmakespan_ms\t"
              "throughput_tests_s\tcpu_user_ms\tcpu_sys_ms\tcpu_cores\t"
              "cpu_util_visible_pct\tvisible_cpus\trss_peak_sampled_kib\t"
              "rss_child_max_kib\trss_slot_envelope_kib\tdigest\texpected_digest\tstatus\n";
    runOut << opt.tag << '\t' << opt.workers << '\t' << opt.round << '\t' << opt.tests
           << '\t' << failed << '\t' << signatureMismatch << '\t' << std::fixed
           << std::setprecision(3) << makespanMs << '\t' << std::setprecision(6)
           << (opt.tests * 1000.0 / makespanMs) << '\t' << cpuUserMs << '\t' << cpuSysMs
           << '\t' << std::setprecision(4) << cpuCores << '\t'
           << (cpuCores * 100.0 / std::max(1L, visibleCpus)) << '\t' << visibleCpus
           << '\t' << sampledRssPeakKiB << '\t' << maxChildRssKiB << '\t'
           << rssSlotEnvelopeKiB << '\t' << digestHex.str() << '\t'
           << expectedDigestHex.str() << '\t' << status << '\n';
    runOut.close();

    std::cout << "RUN tag=" << opt.tag << " workers=" << opt.workers
              << " round=" << opt.round << " tests=" << opt.tests
              << " failed=" << failed << " signature_mismatch=" << signatureMismatch
              << " makespan_ms=" << std::fixed << std::setprecision(1) << makespanMs
              << " throughput_tests_s=" << std::setprecision(3)
              << (opt.tests * 1000.0 / makespanMs) << " cpu_cores=" << cpuCores
              << " rss_peak_mib=" << std::setprecision(1)
              << (sampledRssPeakKiB / 1024.0) << " digest=" << digestHex.str()
              << " status=" << status << '\n';
    return status == "OK" ? 0 : 1;
}

int main(int argc, char** argv) {
    try {
        Options opt = parseOptions(argc, argv);
        if (opt.mode == "manifest") return runManifest(opt);
        if (opt.mode == "worker") return runWorker(opt);
        if (opt.mode == "run") return runPool(opt);
        throw std::runtime_error("mode must be manifest, worker or run");
    } catch (const std::exception& error) {
        std::cerr << "ERROR " << error.what() << '\n';
        return 2;
    }
}
