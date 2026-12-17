#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <time.h>
#include <unistd.h>

#define RECORD_SIZE 256
#define PATH_CAP 4096

struct config {
    unsigned long records;
    const char *log_path;
    const char *strategy;
    const char *on_error;
    const char *control_prefix;
    const char *start_marker;
    unsigned long rotate_bytes;
    unsigned long keep;
    unsigned long rate;
    int append_mode;
    unsigned long pause_at[2];
    int pause_count;
};

static void usage(void) {
    fprintf(stderr,
            "usage: sim_log --records N --log PATH --strategy none|rotate "
            "--on-error fatal|ignore [--append] [--rotate-bytes N] "
            "[--keep N] [--control-prefix PREFIX] [--start-marker PATH] "
            "[--pause-at SEQ,SEQ]\n");
}

static int parse_pauses(struct config *cfg, const char *value) {
    char buffer[128];
    char *save = NULL;
    if (strlen(value) >= sizeof(buffer)) return -1;
    strcpy(buffer, value);
    for (char *part = strtok_r(buffer, ",", &save); part != NULL;
         part = strtok_r(NULL, ",", &save)) {
        if (cfg->pause_count >= 2) return -1;
        char *end = NULL;
        unsigned long seq = strtoul(part, &end, 10);
        if (end == part || *end != '\0') return -1;
        cfg->pause_at[cfg->pause_count++] = seq;
    }
    return 0;
}

static int parse_args(int argc, char **argv, struct config *cfg) {
    memset(cfg, 0, sizeof(*cfg));
    cfg->strategy = "none";
    cfg->on_error = "fatal";
    cfg->rotate_bytes = 1024UL * 1024UL;
    cfg->keep = 3;

    for (int i = 1; i < argc; i++) {
        const char *arg = argv[i];
        if (strcmp(arg, "--append") == 0) {
            cfg->append_mode = 1;
            continue;
        }
        if (i + 1 >= argc) return -1;
        const char *value = argv[++i];
        if (strcmp(arg, "--records") == 0) {
            cfg->records = strtoul(value, NULL, 10);
        } else if (strcmp(arg, "--log") == 0) {
            cfg->log_path = value;
        } else if (strcmp(arg, "--strategy") == 0) {
            cfg->strategy = value;
        } else if (strcmp(arg, "--on-error") == 0) {
            cfg->on_error = value;
        } else if (strcmp(arg, "--rotate-bytes") == 0) {
            cfg->rotate_bytes = strtoul(value, NULL, 10);
        } else if (strcmp(arg, "--keep") == 0) {
            cfg->keep = strtoul(value, NULL, 10);
        } else if (strcmp(arg, "--rate") == 0) {
            cfg->rate = strtoul(value, NULL, 10);
        } else if (strcmp(arg, "--control-prefix") == 0) {
            cfg->control_prefix = value;
        } else if (strcmp(arg, "--start-marker") == 0) {
            cfg->start_marker = value;
        } else if (strcmp(arg, "--pause-at") == 0) {
            if (parse_pauses(cfg, value) != 0) return -1;
        } else {
            return -1;
        }
    }
    return cfg->records > 0 && cfg->log_path != NULL ? 0 : -1;
}

static void make_record(char *out, unsigned long seq, unsigned long total) {
    char prefix[160];
    const char *kind = seq == 0 ? "HEAD" : (seq + 1 == total ? "ASSERT" : "EVENT");
    int used = snprintf(prefix, sizeof(prefix), "%s seq=%06lu phase=regression payload=",
                        kind, seq);
    if (used < 0 || (size_t)used >= sizeof(prefix)) {
        used = snprintf(prefix, sizeof(prefix), "EVENT seq=%06lu payload=", seq);
    }
    memset(out, '.', RECORD_SIZE);
    memcpy(out, prefix, (size_t)used);
    out[RECORD_SIZE - 1] = '\n';
}

static int write_marker(const char *path, const char *content) {
    if (path == NULL) return 0;
    int fd = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) return -1;
    size_t len = strlen(content);
    ssize_t written = write(fd, content, len);
    int saved = errno;
    close(fd);
    errno = saved;
    return written == (ssize_t)len ? 0 : -1;
}

static int wait_for_continue(const struct config *cfg, unsigned long seq, int fd) {
    if (cfg->control_prefix == NULL) return 0;
    char ready[PATH_CAP];
    char go[PATH_CAP];
    snprintf(ready, sizeof(ready), "%s.ready.%lu", cfg->control_prefix, seq);
    snprintf(go, sizeof(go), "%s.continue.%lu", cfg->control_prefix, seq);
    char content[160];
    snprintf(content, sizeof(content), "pid=%ld fd=%d seq=%lu\n",
             (long)getpid(), fd, seq);
    if (write_marker(ready, content) != 0) {
        fprintf(stderr, "READY_ERROR seq=%lu errno=%d\n", seq, errno);
        return -1;
    }
    for (;;) {
        if (access(go, F_OK) == 0) return 0;
        if (errno != ENOENT) {
            fprintf(stderr, "CONTROL_ERROR seq=%lu errno=%d\n", seq, errno);
            return -1;
        }
        struct timespec delay = {0, 2000000L};
        nanosleep(&delay, NULL);
    }
}

static int maybe_pause(const struct config *cfg, unsigned long seq, int fd) {
    for (int i = 0; i < cfg->pause_count; i++) {
        if (cfg->pause_at[i] == seq) return wait_for_continue(cfg, seq, fd);
    }
    return 0;
}

static int path_for_index(const char *base, unsigned long index, char *out, size_t cap) {
    if (index == 0) return snprintf(out, cap, "%s", base);
    return snprintf(out, cap, "%s.%lu", base, index);
}

static int rotate_log(const struct config *cfg, int *fd) {
    if (close(*fd) != 0) {
        fprintf(stderr, "ROTATE_CLOSE_ERROR errno=%d\n", errno);
        return -1;
    }
    char from[PATH_CAP];
    char to[PATH_CAP];
    if (cfg->keep > 0) {
        path_for_index(cfg->log_path, cfg->keep, from, sizeof(from));
        unlink(from);
    }
    for (unsigned long i = cfg->keep; i > 1; i--) {
        path_for_index(cfg->log_path, i - 1, from, sizeof(from));
        path_for_index(cfg->log_path, i, to, sizeof(to));
        if (rename(from, to) != 0 && errno != ENOENT) {
            fprintf(stderr, "ROTATE_RENAME_ERROR from=%s errno=%d\n", from, errno);
            return -1;
        }
    }
    path_for_index(cfg->log_path, 1, to, sizeof(to));
    if (rename(cfg->log_path, to) != 0) {
        fprintf(stderr, "ROTATE_RENAME_ERROR from=%s errno=%d\n", cfg->log_path, errno);
        return -1;
    }
    int flags = O_WRONLY | O_CREAT | O_EXCL;
    if (cfg->append_mode) flags |= O_APPEND;
    *fd = open(cfg->log_path, flags, 0644);
    if (*fd < 0) {
        fprintf(stderr, "ROTATE_OPEN_ERROR errno=%d\n", errno);
        return -1;
    }
    return 0;
}

static ssize_t write_full(int fd, const char *buffer, size_t length, int *last_errno) {
    size_t offset = 0;
    while (offset < length) {
        ssize_t n = write(fd, buffer + offset, length - offset);
        if (n > 0) {
            offset += (size_t)n;
            continue;
        }
        if (n < 0 && errno == EINTR) continue;
        if (n < 0) *last_errno = errno;
        else *last_errno = EIO;
        break;
    }
    return (ssize_t)offset;
}

int main(int argc, char **argv) {
    struct config cfg;
    if (parse_args(argc, argv, &cfg) != 0) {
        usage();
        return 64;
    }
    if (strcmp(cfg.strategy, "rotate") == 0 &&
        (cfg.rotate_bytes < RECORD_SIZE || cfg.keep < 1)) {
        fprintf(stderr, "invalid rotation settings\n");
        return 64;
    }
    if (strcmp(cfg.on_error, "fatal") != 0 &&
        strcmp(cfg.on_error, "ignore") != 0) {
        usage();
        return 64;
    }
    if (write_marker(cfg.start_marker, "SIM_STARTED\n") != 0) {
        fprintf(stderr, "START_MARKER_ERROR errno=%d\n", errno);
        return 65;
    }

    int flags = O_WRONLY | O_CREAT | O_TRUNC;
    if (cfg.append_mode) flags |= O_APPEND;
    int fd = open(cfg.log_path, flags, 0644);
    if (fd < 0) {
        fprintf(stderr, "SIM_OPEN_ERROR path=%s errno=%d\n", cfg.log_path, errno);
        return 66;
    }

    unsigned long attempted_records = 0;
    unsigned long written_records = 0;
    unsigned long failed_records = 0;
    unsigned long write_errors = 0;
    unsigned long rotations = 0;
    unsigned long current_bytes = 0;
    unsigned long last_success = 0;
    int first_errno = 0;
    int fatal = 0;
    char record[RECORD_SIZE];

    for (unsigned long seq = 0; seq < cfg.records; seq++) {
        if (cfg.rate > 0 && seq > 0) {
            struct timespec delay = {0, 1000000000L / (long)cfg.rate};
            while (nanosleep(&delay, &delay) != 0 && errno == EINTR) {
            }
        }
        attempted_records++;
        if (strcmp(cfg.strategy, "rotate") == 0 &&
            current_bytes + RECORD_SIZE > cfg.rotate_bytes) {
            if (rotate_log(&cfg, &fd) != 0) {
                fatal = 1;
                first_errno = errno;
                break;
            }
            current_bytes = 0;
            rotations++;
        }

        make_record(record, seq, cfg.records);
        int error = 0;
        ssize_t bytes = write_full(fd, record, RECORD_SIZE, &error);
        if (bytes == RECORD_SIZE) {
            written_records++;
            current_bytes += RECORD_SIZE;
            last_success = seq;
            if (maybe_pause(&cfg, seq, fd) != 0) {
                fatal = 1;
                first_errno = errno;
                break;
            }
        } else {
            failed_records++;
            write_errors++;
            if (first_errno == 0) {
                first_errno = error;
                fprintf(stderr,
                        "SIM_WRITE_ERROR seq=%lu errno=%d (%s) bytes=%zd offset_before=%lu\n",
                        seq, error, strerror(error), bytes, current_bytes);
            }
            if (strcmp(cfg.on_error, "fatal") == 0) {
                fprintf(stderr, "SIM_ABORT seq=%lu written_records=%lu\n",
                        seq, written_records);
                fatal = 1;
                break;
            }
        }
    }

    off_t final_pos = lseek(fd, 0, SEEK_CUR);
    struct stat st;
    off_t final_size = fstat(fd, &st) == 0 ? st.st_size : -1;
    int close_rc = close(fd);
    if (close_rc != 0 && first_errno == 0) first_errno = errno;

    int exit_code = fatal || close_rc != 0 ? 43 : 0;
    if (exit_code == 0 && written_records == cfg.records) {
        printf("SIM_COMPLETE planned=%lu\n", cfg.records);
    } else if (exit_code == 0) {
        printf("SIM_COMPLETE planned=%lu log_incomplete=1\n", cfg.records);
    }
    printf("SIM_RESULT attempted=%lu written=%lu failed=%lu write_errors=%lu "
           "first_errno=%d last_success=%lu rotations=%lu final_pos=%lld "
           "final_size=%lld close_rc=%d\n",
           attempted_records, written_records, failed_records, write_errors,
           first_errno, last_success, rotations, (long long)final_pos,
           (long long)final_size, close_rc);
    printf("SIM_EXIT code=%d\n", exit_code);
    fflush(stdout);
    return exit_code;
}
