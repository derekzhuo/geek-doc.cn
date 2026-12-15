#include <algorithm>
#include <cerrno>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <sstream>
#include <string>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>
#include <vector>

namespace {

constexpr std::uint64_t FNV_OFFSET = 1469598103934665603ULL;
constexpr std::uint64_t FNV_PRIME = 1099511628211ULL;

double elapsed_ms(std::chrono::steady_clock::time_point start) {
    return std::chrono::duration<double, std::milli>(
               std::chrono::steady_clock::now() - start)
        .count();
}

std::uint64_t fnv_update(std::uint64_t hash, const unsigned char *data,
                         std::size_t size) {
    for (std::size_t i = 0; i < size; ++i) {
        hash ^= data[i];
        hash *= FNV_PRIME;
    }
    return hash;
}

std::uint64_t aggregate_update(std::uint64_t hash, std::uint64_t file_hash) {
    unsigned char bytes[8];
    for (int i = 0; i < 8; ++i) {
        bytes[i] = static_cast<unsigned char>((file_hash >> (8 * i)) & 0xff);
    }
    return fnv_update(hash, bytes, sizeof(bytes));
}

long long read_number(const std::string &path) {
    std::ifstream input(path);
    long long value = -1;
    input >> value;
    return input ? value : -1;
}

long long read_memory_stat(const std::string &path, const std::string &key) {
    std::ifstream input(path);
    std::string name;
    long long value;
    while (input >> name >> value) {
        if (name == key) {
            return value;
        }
    }
    return -1;
}

struct CgroupSnapshot {
    long long current = -1;
    long long file = -1;
    long long shmem = -1;
};

CgroupSnapshot read_cgroup(const std::string &root) {
    return {read_number(root + "/memory.current"),
            read_memory_stat(root + "/memory.stat", "file"),
            read_memory_stat(root + "/memory.stat", "shmem")};
}

std::string file_name(int index) {
    std::ostringstream out;
    out << "artifact-" << std::setw(4) << std::setfill('0') << index
        << ".bin";
    return out.str();
}

void print_json(double write_ms, double sync_ms, double read_ms, int files,
                long long file_size, std::uint64_t bytes_written,
                std::uint64_t aggregate_hash, const CgroupSnapshot &after_write,
                const CgroupSnapshot &after_read, long long rss_max_kib,
                bool ok, int exit_code, int failed_file,
                std::uint64_t partial_bytes, int error_number) {
    std::cout << std::fixed << std::setprecision(3) << "{";
    std::cout << "\"ok\":" << (ok ? "true" : "false");
    std::cout << ",\"exit_code\":" << exit_code;
    std::cout << ",\"files\":" << files;
    std::cout << ",\"file_bytes\":" << file_size;
    std::cout << ",\"bytes_written\":" << bytes_written;
    std::cout << ",\"write_ms\":" << write_ms;
    std::cout << ",\"sync_ms\":" << sync_ms;
    std::cout << ",\"read_ms\":" << read_ms;
    std::cout << ",\"aggregate_fnv\":\"" << std::hex << std::setw(16)
              << std::setfill('0') << aggregate_hash << std::dec << "\"";
    std::cout << ",\"after_write_current\":" << after_write.current;
    std::cout << ",\"after_write_file\":" << after_write.file;
    std::cout << ",\"after_write_shmem\":" << after_write.shmem;
    std::cout << ",\"after_read_current\":" << after_read.current;
    std::cout << ",\"after_read_file\":" << after_read.file;
    std::cout << ",\"after_read_shmem\":" << after_read.shmem;
    std::cout << ",\"rss_max_kib\":" << rss_max_kib;
    std::cout << ",\"failed_file\":" << failed_file;
    std::cout << ",\"partial_bytes\":" << partial_bytes;
    std::cout << ",\"errno\":" << error_number;
    if (error_number != 0) {
        std::cout << ",\"error\":\"" << std::strerror(error_number) << "\"";
    }
    std::cout << "}\n";
}

}  // namespace

int main(int argc, char **argv) {
    std::string dir;
    std::string cgroup_root = "/sys/fs/cgroup";
    int files = 32;
    long long mib = 1;
    bool sync_each = false;
    bool verify_read = true;

    for (int i = 1; i < argc; ++i) {
        std::string arg = argv[i];
        auto need_value = [&](const char *name) -> std::string {
            if (i + 1 >= argc) {
                std::cerr << "missing value for " << name << "\n";
                std::exit(2);
            }
            return argv[++i];
        };
        if (arg == "--dir") {
            dir = need_value("--dir");
        } else if (arg == "--cgroup-root") {
            cgroup_root = need_value("--cgroup-root");
        } else if (arg == "--files") {
            files = std::stoi(need_value("--files"));
        } else if (arg == "--mib") {
            mib = std::stoll(need_value("--mib"));
        } else if (arg == "--sync") {
            sync_each = std::stoi(need_value("--sync")) != 0;
        } else if (arg == "--read") {
            verify_read = std::stoi(need_value("--read")) != 0;
        } else {
            std::cerr << "unknown argument: " << arg << "\n";
            return 2;
        }
    }

    if (dir.empty() || files <= 0 || mib <= 0) {
        std::cerr << "--dir, --files and --mib must be positive\n";
        return 2;
    }

    const std::size_t file_size = static_cast<std::size_t>(mib) * 1024 * 1024;
    const std::size_t chunk_size = 64 * 1024;
    std::vector<unsigned char> buffer(file_size);
    for (std::size_t i = 0; i < buffer.size(); ++i) {
        buffer[i] = static_cast<unsigned char>((i * 131 + 17) & 0xff);
    }

    std::uint64_t expected_file_hash =
        fnv_update(FNV_OFFSET, buffer.data(), buffer.size());
    std::uint64_t expected_aggregate = FNV_OFFSET;
    for (int i = 0; i < files; ++i) {
        expected_aggregate = aggregate_update(expected_aggregate,
                                               expected_file_hash);
    }

    auto write_start = std::chrono::steady_clock::now();
    double sync_ms = 0.0;
    std::uint64_t bytes_written = 0;
    int failed_file = -1;
    std::uint64_t partial_bytes = 0;
    int error_number = 0;
    int exit_code = 0;

    for (int index = 0; index < files; ++index) {
        std::string path = dir + "/" + file_name(index);
        int fd = open(path.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC,
                      0644);
        if (fd < 0) {
            error_number = errno;
            failed_file = index;
            exit_code = 4;
            break;
        }

        std::size_t written = 0;
        int write_error = 0;
        while (written < file_size) {
            ssize_t n = write(fd, buffer.data() + written,
                              std::min(chunk_size, file_size - written));
            if (n > 0) {
                written += static_cast<std::size_t>(n);
                bytes_written += static_cast<std::uint64_t>(n);
                continue;
            }
            if (n < 0 && errno == EINTR) {
                continue;
            }
            write_error = n < 0 ? errno : EIO;
            break;
        }

        if (write_error == 0 && sync_each) {
            auto sync_start = std::chrono::steady_clock::now();
            int sync_rc;
            do {
                sync_rc = fdatasync(fd);
            } while (sync_rc != 0 && errno == EINTR);
            sync_ms += elapsed_ms(sync_start);
            if (sync_rc != 0) {
                write_error = errno;
            }
        }

        if (write_error == 0 && close(fd) != 0) {
            write_error = errno;
        } else if (write_error != 0) {
            close(fd);
        }

        if (write_error != 0) {
            error_number = write_error;
            failed_file = index;
            partial_bytes = written;
            exit_code = write_error == ENOSPC ? 3 : 4;
            break;
        }
    }

    double write_ms = elapsed_ms(write_start);
    CgroupSnapshot after_write = read_cgroup(cgroup_root);
    CgroupSnapshot after_read = after_write;
    double read_ms = 0.0;
    std::uint64_t aggregate_hash = FNV_OFFSET;

    if (exit_code == 0 && verify_read) {
        auto read_start = std::chrono::steady_clock::now();
        for (int index = 0; index < files; ++index) {
            std::string path = dir + "/" + file_name(index);
            int fd = open(path.c_str(), O_RDONLY | O_CLOEXEC);
            if (fd < 0) {
                error_number = errno;
                exit_code = 4;
                failed_file = index;
                break;
            }

            std::vector<unsigned char> read_buffer(chunk_size);
            std::uint64_t file_hash = FNV_OFFSET;
            std::uint64_t total_read = 0;
            bool read_failed = false;
            while (true) {
                ssize_t n = read(fd, read_buffer.data(), read_buffer.size());
                if (n > 0) {
                    total_read += static_cast<std::uint64_t>(n);
                    file_hash = fnv_update(file_hash, read_buffer.data(),
                                           static_cast<std::size_t>(n));
                    continue;
                }
                if (n < 0 && errno == EINTR) {
                    continue;
                }
                if (n < 0) {
                    error_number = errno;
                    read_failed = true;
                }
                break;
            }
            close(fd);

            if (read_failed) {
                exit_code = 4;
                failed_file = index;
                break;
            }
            if (total_read != file_size || file_hash != expected_file_hash) {
                error_number = EBADMSG;
                exit_code = 5;
                failed_file = index;
                break;
            }
            aggregate_hash = aggregate_update(aggregate_hash, file_hash);
        }
        read_ms = elapsed_ms(read_start);
        after_read = read_cgroup(cgroup_root);
        if (exit_code == 0 && aggregate_hash != expected_aggregate) {
            error_number = EBADMSG;
            exit_code = 5;
        }
    } else if (exit_code == 0) {
        aggregate_hash = expected_aggregate;
    }

    long long rss_max_kib = -1;
    std::ifstream status("/proc/self/status");
    std::string key;
    while (status >> key) {
        if (key == "VmHWM:") {
            status >> rss_max_kib;
            break;
        }
        std::string rest;
        std::getline(status, rest);
    }

    print_json(write_ms, sync_ms, read_ms, files,
               static_cast<long long>(file_size), bytes_written,
               aggregate_hash, after_write, after_read, rss_max_kib,
               exit_code == 0, exit_code, failed_file, partial_bytes,
               error_number);
    return exit_code;
}
