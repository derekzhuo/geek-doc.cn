#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif

#include <errno.h>
#include <fcntl.h>
#include <malloc.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <unistd.h>
#include <linux/memfd.h>

#define REGION_BYTES (8UL * 1024UL * 1024UL)
#define REGION_KIB (8L * 1024L)
#define PROC_BUF_SIZE (4UL * 1024UL * 1024UL)

static long page_size;
static int checks;
static int failures;
static char proc_buf[PROC_BUF_SIZE];

typedef struct {
    long vmsize_kb;
    long vmrss_kb;
    long rollup_rss_kb;
    long rollup_pss_kb;
    long rollup_anon_huge_kb;
} ProcStat;

typedef struct {
    int found;
    unsigned long start;
    unsigned long end;
    char perms[5];
    long rss_kb;
    long pss_kb;
    long private_dirty_kb;
    long shared_dirty_kb;
    long anonymous_kb;
    long anon_huge_kb;
} VmaStat;

typedef struct {
    ProcStat proc;
    VmaStat shared;
    VmaStat private_vma;
} Sample;

static void emitf(const char *fmt, ...)
{
    char line[1200];
    va_list ap;
    int n;

    va_start(ap, fmt);
    n = vsnprintf(line, sizeof(line), fmt, ap);
    va_end(ap);
    if (n < 0)
        return;
    if (n >= (int)sizeof(line))
        n = (int)sizeof(line) - 1;
    ssize_t written;

    line[n++] = '\n';
    written = write(STDOUT_FILENO, line, (size_t)n);
    (void)written;
}

static void checkf(int condition, const char *name, const char *fmt, ...)
{
    char detail[512];
    va_list ap;

    va_start(ap, fmt);
    (void)vsnprintf(detail, sizeof(detail), fmt, ap);
    va_end(ap);

    checks++;
    if (!condition)
        failures++;
    emitf("CHECK name=%s result=%s %s", name, condition ? "PASS" : "FAIL", detail);
}

static int read_proc_file(int pid, const char *name)
{
    char path[128];
    int fd;
    size_t off = 0;

    if (pid == 0)
        (void)snprintf(path, sizeof(path), "/proc/self/%s", name);
    else
        (void)snprintf(path, sizeof(path), "/proc/%d/%s", pid, name);

    fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        return -1;

    while (off + 1 < sizeof(proc_buf)) {
        ssize_t n = read(fd, proc_buf + off, sizeof(proc_buf) - 1 - off);
        if (n < 0) {
            if (errno == EINTR)
                continue;
            (void)close(fd);
            return -1;
        }
        if (n == 0)
            break;
        off += (size_t)n;
    }
    (void)close(fd);

    if (off + 1 == sizeof(proc_buf))
        return -2;
    proc_buf[off] = '\0';
    return 0;
}

static int key_value(const char *line, const char *key, long *value)
{
    size_t len = strlen(key);
    const char *p;
    char *end = NULL;
    long parsed;

    if (strncmp(line, key, len) != 0 || line[len] != ':')
        return 0;
    p = line + len + 1;
    while (*p == ' ' || *p == '\t')
        p++;

    errno = 0;
    parsed = strtol(p, &end, 10);
    if (end == p || errno == ERANGE)
        return 0;
    *value = parsed;
    return 1;
}

static int hex_digit(char c)
{
    if (c >= '0' && c <= '9')
        return c - '0';
    if (c >= 'a' && c <= 'f')
        return c - 'a' + 10;
    return -1;
}

static int parse_hex(const char **cursor, unsigned long *value)
{
    const char *p = *cursor;
    unsigned long result = 0;
    int digits = 0;

    while (*p != '\0') {
        int d = hex_digit(*p);
        if (d < 0)
            break;
        result = result * 16UL + (unsigned long)d;
        p++;
        digits++;
    }
    if (!digits)
        return -1;
    *cursor = p;
    *value = result;
    return 0;
}

static int vma_header(const char *line, unsigned long *start,
                      unsigned long *end, const char **perms)
{
    const char *p = line;

    if (parse_hex(&p, start) != 0 || *p != '-')
        return 0;
    p++;
    if (parse_hex(&p, end) != 0 || *p != ' ')
        return 0;
    while (*p == ' ')
        p++;
    *perms = p;
    return 1;
}

static int read_proc_stat(int pid, ProcStat *st)
{
    char *p;

    memset(st, 0, sizeof(*st));
    if (read_proc_file(pid, "status") != 0)
        return -1;
    p = proc_buf;
    while (p != NULL && *p != '\0') {
        char *nl = strchr(p, '\n');
        if (nl != NULL)
            *nl = '\0';
        (void)key_value(p, "VmSize", &st->vmsize_kb);
        (void)key_value(p, "VmRSS", &st->vmrss_kb);
        if (nl == NULL)
            break;
        p = nl + 1;
    }

    if (read_proc_file(pid, "smaps_rollup") != 0)
        return -1;
    p = proc_buf;
    while (p != NULL && *p != '\0') {
        char *nl = strchr(p, '\n');
        if (nl != NULL)
            *nl = '\0';
        (void)key_value(p, "Rss", &st->rollup_rss_kb);
        (void)key_value(p, "Pss", &st->rollup_pss_kb);
        (void)key_value(p, "AnonHugePages", &st->rollup_anon_huge_kb);
        if (nl == NULL)
            break;
        p = nl + 1;
    }
    return 0;
}

static int read_vma_stat(int pid, unsigned long addr, VmaStat *vma)
{
    char *p;

    memset(vma, 0, sizeof(*vma));
    if (addr == 0)
        return 0;
    if (read_proc_file(pid, "smaps") != 0)
        return -1;

    p = proc_buf;
    while (p != NULL && *p != '\0') {
        char *nl = strchr(p, '\n');
        unsigned long start = 0;
        unsigned long end = 0;
        const char *perms = NULL;

        if (nl != NULL)
            *nl = '\0';

        if (vma_header(p, &start, &end, &perms)) {
            if (vma->found)
                break;
            if (addr >= start && addr < end) {
                size_t plen = strlen(perms);
                vma->found = 1;
                vma->start = start;
                vma->end = end;
                if (plen >= 4) {
                    memcpy(vma->perms, perms, 4);
                    vma->perms[4] = '\0';
                }
            }
        } else if (vma->found) {
            (void)key_value(p, "Rss", &vma->rss_kb);
            (void)key_value(p, "Pss", &vma->pss_kb);
            (void)key_value(p, "Private_Dirty", &vma->private_dirty_kb);
            (void)key_value(p, "Shared_Dirty", &vma->shared_dirty_kb);
            (void)key_value(p, "Anonymous", &vma->anonymous_kb);
            (void)key_value(p, "AnonHugePages", &vma->anon_huge_kb);
        }

        if (nl == NULL)
            break;
        p = nl + 1;
    }
    return 0;
}

static int take_sample(int pid, unsigned long shared_addr,
                       unsigned long private_addr, Sample *sample)
{
    memset(sample, 0, sizeof(*sample));
    if (read_proc_stat(pid, &sample->proc) != 0)
        return -1;
    if (read_vma_stat(pid, shared_addr, &sample->shared) != 0)
        return -1;
    if (read_vma_stat(pid, private_addr, &sample->private_vma) != 0)
        return -1;
    return 0;
}

static void print_sample(const char *stage, const char *slot, int pid,
                         int shared_mappers, const char *private_state,
                         const Sample *s)
{
    emitf("PROC stage=%s slot=%s pid=%d vmsize_kb=%ld vmrss_kb=%ld "
          "rollup_rss_kb=%ld rollup_pss_kb=%ld rollup_anon_huge_kb=%ld",
          stage, slot, pid, s->proc.vmsize_kb, s->proc.vmrss_kb,
          s->proc.rollup_rss_kb, s->proc.rollup_pss_kb,
          s->proc.rollup_anon_huge_kb);
    emitf("OBS stage=%s slot=%s s_rss=%ld s_pss=%ld p_rss=%ld p_pss=%ld",
          stage, slot,
          s->shared.found ? s->shared.rss_kb : -1,
          s->shared.found ? s->shared.pss_kb : -1,
          s->private_vma.found ? s->private_vma.rss_kb : -1,
          s->private_vma.found ? s->private_vma.pss_kb : -1);

    if (s->shared.found) {
        emitf("VMA stage=%s slot=%s pid=%d role=shared mappers=%d "
              "start=0x%lx end=0x%lx perms=%s rss_kb=%ld pss_kb=%ld "
              "private_dirty_kb=%ld shared_dirty_kb=%ld anonymous_kb=%ld "
              "anon_huge_kb=%ld",
              stage, slot, pid, shared_mappers, s->shared.start, s->shared.end,
              s->shared.perms, s->shared.rss_kb, s->shared.pss_kb,
              s->shared.private_dirty_kb, s->shared.shared_dirty_kb,
              s->shared.anonymous_kb, s->shared.anon_huge_kb);
    } else {
        emitf("VMA stage=%s slot=%s pid=%d role=shared mappers=%d found=0",
              stage, slot, pid, shared_mappers);
    }

    if (s->private_vma.found) {
        emitf("VMA stage=%s slot=%s pid=%d role=private state=%s "
              "start=0x%lx end=0x%lx perms=%s rss_kb=%ld pss_kb=%ld "
              "private_dirty_kb=%ld shared_dirty_kb=%ld anonymous_kb=%ld "
              "anon_huge_kb=%ld",
              stage, slot, pid, private_state, s->private_vma.start,
              s->private_vma.end, s->private_vma.perms,
              s->private_vma.rss_kb, s->private_vma.pss_kb,
              s->private_vma.private_dirty_kb, s->private_vma.shared_dirty_kb,
              s->private_vma.anonymous_kb, s->private_vma.anon_huge_kb);
    } else {
        emitf("VMA stage=%s slot=%s pid=%d role=private state=%s found=0",
              stage, slot, pid, private_state);
    }
}

static int ratio_between(long numerator, long denominator,
                         double low, double high)
{
    double ratio;

    if (denominator <= 0)
        return 0;
    ratio = (double)numerator / (double)denominator;
    return ratio >= low && ratio <= high;
}

static long abs_long(long value)
{
    return value < 0 ? -value : value;
}

static int touch_region(unsigned char *addr, unsigned char tag)
{
    size_t off;
    unsigned char sum = 0;

    for (off = 0; off < REGION_BYTES; off += (size_t)page_size) {
        volatile unsigned char *p = (volatile unsigned char *)(addr + off);
        *p = tag;
        sum ^= *p;
    }
    return sum;
}

static int read_region(unsigned char *addr)
{
    size_t off;
    unsigned char sum = 0;

    for (off = 0; off < REGION_BYTES; off += (size_t)page_size) {
        volatile unsigned char *p = (volatile unsigned char *)(addr + off);
        sum ^= *p;
    }
    return sum;
}

static int write_byte(int fd, char value)
{
    size_t off = 0;

    while (off < 1) {
        ssize_t n = write(fd, &value + off, 1 - off);
        if (n < 0) {
            if (errno == EINTR)
                continue;
            return -1;
        }
        if (n == 0)
            return -1;
        off += (size_t)n;
    }
    return 0;
}

static int read_byte(int fd, char *value)
{
    size_t off = 0;

    while (off < 1) {
        ssize_t n = read(fd, value + off, 1 - off);
        if (n < 0) {
            if (errno == EINTR)
                continue;
            return -1;
        }
        if (n == 0)
            return -1;
        off += (size_t)n;
    }
    return 0;
}

static int map_pair(int *fd_out, void **base_out, unsigned char **region_out,
                    int shared)
{
    size_t map_len = REGION_BYTES + 2UL * (size_t)page_size;
    void *base;
    unsigned char *region;
    int fd = -1;
    int prot = PROT_READ | PROT_WRITE;
    int flags;

    if (shared) {
        fd = memfd_create("ma009_shared", MFD_CLOEXEC);
        if (fd < 0)
            return -1;
        if (ftruncate(fd, (off_t)map_len) != 0) {
            (void)close(fd);
            return -1;
        }
        flags = MAP_SHARED;
    } else {
        flags = MAP_PRIVATE | MAP_ANONYMOUS;
    }

    base = mmap(NULL, map_len, PROT_NONE, flags, fd, 0);
    if (base == MAP_FAILED) {
        if (fd >= 0)
            (void)close(fd);
        return -1;
    }

    region = (unsigned char *)base + page_size;
    if (mprotect(region, REGION_BYTES, prot) != 0) {
        (void)munmap(base, map_len);
        if (fd >= 0)
            (void)close(fd);
        return -1;
    }
    if (madvise(region, REGION_BYTES, MADV_NOHUGEPAGE) != 0) {
        (void)munmap(base, map_len);
        if (fd >= 0)
            (void)close(fd);
        return -1;
    }

    *fd_out = fd;
    *base_out = base;
    *region_out = region;
    return 0;
}

int main(void)
{
    long map_len_kb;
    int shared_fd = -1;
    int unused_private_fd = -1;
    void *shared_base = MAP_FAILED;
    void *private_base = MAP_FAILED;
    unsigned char *shared = NULL;
    unsigned char *private_region = NULL;
    unsigned char *heap_object;
    size_t heap_usable;
    int parent_pid = getpid();
    int child_pid[2] = {-1, -1};
    int parent_to_child[2][2] = {{-1, -1}, {-1, -1}};
    int child_to_parent[2][2] = {{-1, -1}, {-1, -1}};
    Sample baseline;
    Sample untouched;
    Sample touched;
    Sample fork_raw[3];
    Sample inherited[3];
    Sample cow[3];
    Sample after_exit[2];
    Sample detach_parent;
    Sample detach_child;
    Sample final_sample;
    int i;
    int status;
    int sum_shared;
    int sum_private;
    long total_vm_drop;
    long final_private_vm_drop;

    page_size = sysconf(_SC_PAGESIZE);
    if (page_size <= 0) {
        emitf("FATAL sysconf_pagesize_failed errno=%d", errno);
        return 2;
    }
    map_len_kb = (long)(REGION_BYTES + 2UL * (size_t)page_size) / 1024L;

    heap_object = malloc(96);
    if (heap_object == NULL) {
        emitf("FATAL malloc_failed");
        return 2;
    }
    heap_object[0] = 0x3c;
    heap_usable = malloc_usable_size(heap_object);

    emitf("SETUP page_size_bytes=%ld region_bytes=%lu region_kib=%ld "
          "map_len_kb=%ld guard_pages=2 parent_pid=%d heap_req=96 "
          "heap_usable=%zu",
          page_size, REGION_BYTES, REGION_KIB, map_len_kb, parent_pid,
          heap_usable);

    if (take_sample(parent_pid, 0, 0, &baseline) != 0) {
        emitf("FATAL baseline_proc_read_failed errno=%d", errno);
        return 2;
    }
    print_sample("1_baseline", "parent", parent_pid, 0, "not_mapped", &baseline);

    if (map_pair(&shared_fd, &shared_base, &shared, 1) != 0) {
        emitf("FATAL shared_mapping_failed errno=%d", errno);
        return 2;
    }
    if (shared_fd >= 0)
        (void)close(shared_fd);
    if (map_pair(&unused_private_fd, &private_base, &private_region, 0) != 0) {
        emitf("FATAL private_mapping_failed errno=%d", errno);
        return 2;
    }

    emitf("MAP shared_addr=0x%lx private_addr=0x%lx shared_base=0x%lx "
          "private_base=0x%lx",
          (unsigned long)shared, (unsigned long)private_region,
          (unsigned long)shared_base, (unsigned long)private_base);

    if (take_sample(parent_pid, (unsigned long)shared,
                    (unsigned long)private_region, &untouched) != 0) {
        emitf("FATAL untouched_proc_read_failed");
        return 2;
    }
    print_sample("2_mapped_untouched", "parent", parent_pid, 1,
                 "untouched", &untouched);

    checkf(untouched.shared.found && untouched.private_vma.found,
           "target_vmas_located", "shared=%d private=%d",
           untouched.shared.found, untouched.private_vma.found);
    checkf(untouched.shared.start == (unsigned long)shared &&
           untouched.shared.end == (unsigned long)shared + REGION_BYTES,
           "shared_vma_exact", "start=0x%lx end=0x%lx expected=0x%lx-0x%lx",
           untouched.shared.start, untouched.shared.end,
           (unsigned long)shared, (unsigned long)shared + REGION_BYTES);
    checkf(untouched.private_vma.start == (unsigned long)private_region &&
           untouched.private_vma.end ==
               (unsigned long)private_region + REGION_BYTES,
           "private_vma_exact", "start=0x%lx end=0x%lx expected=0x%lx-0x%lx",
           untouched.private_vma.start, untouched.private_vma.end,
           (unsigned long)private_region,
           (unsigned long)private_region + REGION_BYTES);
    checkf(untouched.shared.rss_kb <= 64 &&
           untouched.private_vma.rss_kb <= 64,
           "untouched_rss_near_zero", "shared_rss=%ld private_rss=%ld KiB",
           untouched.shared.rss_kb, untouched.private_vma.rss_kb);
    checkf(untouched.proc.vmsize_kb - baseline.proc.vmsize_kb >=
               2 * REGION_KIB,
           "mapping_grows_vmsize", "baseline=%ld mapped=%ld delta=%ld KiB",
           baseline.proc.vmsize_kb, untouched.proc.vmsize_kb,
           untouched.proc.vmsize_kb - baseline.proc.vmsize_kb);

    (void)touch_region(shared, 0x5a);
    (void)touch_region(private_region, 0xa5);

    if (take_sample(parent_pid, (unsigned long)shared,
                    (unsigned long)private_region, &touched) != 0) {
        emitf("FATAL touched_proc_read_failed");
        return 2;
    }
    print_sample("3_parent_touched", "parent", parent_pid, 1,
                 "parent_written", &touched);

    checkf(touched.shared.rss_kb >= 90 * REGION_KIB / 100 &&
           touched.private_vma.rss_kb >= 90 * REGION_KIB / 100,
           "touch_makes_pages_resident", "shared_rss=%ld private_rss=%ld KiB",
           touched.shared.rss_kb, touched.private_vma.rss_kb);
    checkf(ratio_between(touched.shared.pss_kb, touched.shared.rss_kb, 0.80, 1.05) &&
           ratio_between(touched.private_vma.pss_kb,
                         touched.private_vma.rss_kb, 0.80, 1.05),
           "single_mapper_pss_near_rss", "shared_pss=%ld/%ld private_pss=%ld/%ld",
           touched.shared.pss_kb, touched.shared.rss_kb,
           touched.private_vma.pss_kb, touched.private_vma.rss_kb);
    checkf(touched.shared.anon_huge_kb == 0 &&
           touched.private_vma.anon_huge_kb == 0,
           "nohuge_targets", "shared_anon_huge=%ld private_anon_huge=%ld KiB",
           touched.shared.anon_huge_kb, touched.private_vma.anon_huge_kb);

    for (i = 0; i < 2; i++) {
        if (pipe(parent_to_child[i]) != 0 || pipe(child_to_parent[i]) != 0) {
            emitf("FATAL pipe_failed index=%d errno=%d", i, errno);
            return 2;
        }
        child_pid[i] = fork();
        if (child_pid[i] < 0) {
            emitf("FATAL fork_failed index=%d errno=%d", i, errno);
            return 2;
        }
        if (child_pid[i] == 0) {
            char command;
            unsigned char checksum;

            (void)close(parent_to_child[i][1]);
            (void)close(child_to_parent[i][0]);
            if (write_byte(child_to_parent[i][1], 'R') != 0)
                _exit(3);
            for (;;) {
                if (read_byte(parent_to_child[i][0], &command) != 0)
                    _exit(0);
                if (command == 'S') {
                    checksum = (unsigned char)read_region(shared);
                    if (write_byte(child_to_parent[i][1], 'R') != 0)
                        _exit(4);
                    (void)checksum;
                } else if (command == 'C') {
                    checksum = (unsigned char)touch_region(
                        private_region, (unsigned char)(0x30 + i));
                    if (write_byte(child_to_parent[i][1], 'D') != 0)
                        _exit(5);
                    (void)checksum;
                } else if (command == 'X') {
                    _exit(0);
                }
            }
        }
        (void)close(parent_to_child[i][0]);
        (void)close(child_to_parent[i][1]);
    }

    for (i = 0; i < 2; i++) {
        char ready;
        if (read_byte(child_to_parent[i][0], &ready) != 0 || ready != 'R') {
            emitf("FATAL child_not_ready index=%d", i);
            return 2;
        }
    }

    for (i = 0; i < 3; i++) {
        int pid = i == 0 ? parent_pid : child_pid[i - 1];
        const char *slot = i == 0 ? "parent" : (i == 1 ? "child1" : "child2");
        if (take_sample(pid, (unsigned long)shared,
                        (unsigned long)private_region, &fork_raw[i]) != 0) {
            emitf("FATAL fork_raw_sample_failed slot=%s", slot);
            return 2;
        }
        print_sample("4_fork_before_shared_read", slot, pid, 3,
                     "cow_inherited", &fork_raw[i]);
        checkf(fork_raw[i].shared.found && fork_raw[i].private_vma.found,
               "fork_preserves_both_vmas", "slot=%s shared=%d private=%d",
               slot, fork_raw[i].shared.found, fork_raw[i].private_vma.found);
        checkf(fork_raw[i].private_vma.rss_kb >= 90 * REGION_KIB / 100,
               "fork_private_rss_full", "slot=%s private_rss=%ld KiB",
               slot, fork_raw[i].private_vma.rss_kb);
        checkf(ratio_between(fork_raw[i].private_vma.pss_kb,
                             fork_raw[i].private_vma.rss_kb, 0.25, 0.45),
               "inherited_private_pss_third", "slot=%s pss=%ld rss=%ld KiB",
               slot, fork_raw[i].private_vma.pss_kb,
               fork_raw[i].private_vma.rss_kb);
    }

    for (i = 0; i < 2; i++) {
        char done;
        if (write_byte(parent_to_child[i][1], 'S') != 0) {
            emitf("FATAL shared_read_command_failed index=%d", i);
            return 2;
        }
        if (read_byte(child_to_parent[i][0], &done) != 0 || done != 'R') {
            emitf("FATAL shared_read_done_failed index=%d", i);
            return 2;
        }
    }

    for (i = 0; i < 3; i++) {
        int pid = i == 0 ? parent_pid : child_pid[i - 1];
        const char *slot = i == 0 ? "parent" : (i == 1 ? "child1" : "child2");
        if (take_sample(pid, (unsigned long)shared,
                        (unsigned long)private_region, &inherited[i]) != 0) {
            emitf("FATAL inherited_sample_failed slot=%s", slot);
            return 2;
        }
        print_sample("5_children_read_shared", slot, pid, 3,
                     "cow_inherited", &inherited[i]);
        checkf(inherited[i].shared.rss_kb >= 90 * REGION_KIB / 100 &&
               inherited[i].private_vma.rss_kb >= 90 * REGION_KIB / 100,
               "read_shared_makes_rss_full",
               "slot=%s shared=%ld private=%ld KiB", slot,
               inherited[i].shared.rss_kb,
               inherited[i].private_vma.rss_kb);
        checkf(ratio_between(inherited[i].shared.pss_kb,
                             inherited[i].shared.rss_kb, 0.25, 0.45) &&
               ratio_between(inherited[i].private_vma.pss_kb,
                             inherited[i].private_vma.rss_kb, 0.25, 0.45),
               "mapped_pages_pss_third",
               "slot=%s shared_pss=%ld/%ld private_pss=%ld/%ld", slot,
               inherited[i].shared.pss_kb, inherited[i].shared.rss_kb,
               inherited[i].private_vma.pss_kb,
               inherited[i].private_vma.rss_kb);
    }

    for (i = 0; i < 2; i++) {
        char done;
        if (write_byte(parent_to_child[i][1], 'C') != 0) {
            emitf("FATAL cow_command_failed index=%d", i);
            return 2;
        }
        if (read_byte(child_to_parent[i][0], &done) != 0 || done != 'D') {
            emitf("FATAL cow_done_failed index=%d", i);
            return 2;
        }
    }

    for (i = 0; i < 3; i++) {
        int pid = i == 0 ? parent_pid : child_pid[i - 1];
        const char *slot = i == 0 ? "parent" : (i == 1 ? "child1" : "child2");
        const char *state = i == 0 ? "parent_original" : "child_cow_done";
        if (take_sample(pid, (unsigned long)shared,
                        (unsigned long)private_region, &cow[i]) != 0) {
            emitf("FATAL cow_sample_failed slot=%s", slot);
            return 2;
        }
        print_sample("6_children_cow", slot, pid, 3, state, &cow[i]);
        checkf(ratio_between(cow[i].shared.pss_kb, cow[i].shared.rss_kb,
                             0.25, 0.45),
               "shared_still_pss_third", "slot=%s pss=%ld rss=%ld KiB",
               slot, cow[i].shared.pss_kb, cow[i].shared.rss_kb);
        checkf(ratio_between(cow[i].private_vma.pss_kb,
                             cow[i].private_vma.rss_kb, 0.80, 1.05),
               "private_after_cow_pss_near_rss",
               "slot=%s pss=%ld rss=%ld KiB", slot,
               cow[i].private_vma.pss_kb, cow[i].private_vma.rss_kb);
        if (i > 0) {
            checkf(cow[i].private_vma.private_dirty_kb >=
                       80 * REGION_KIB / 100,
                   "child_cow_private_dirty",
                   "slot=%s private_dirty=%ld KiB", slot,
                   cow[i].private_vma.private_dirty_kb);
        }
    }

    sum_shared = cow[0].shared.pss_kb + cow[1].shared.pss_kb +
                 cow[2].shared.pss_kb;
    sum_private = cow[0].private_vma.pss_kb + cow[1].private_vma.pss_kb +
                  cow[2].private_vma.pss_kb;
    emitf("SUM stage=6_children_cow target=shared pss_sum_kb=%d "
          "region_kib=%d", sum_shared, REGION_KIB);
    emitf("SUM stage=6_children_cow target=private pss_sum_kb=%d "
          "region_kib=%d", sum_private, REGION_KIB);
    checkf(sum_shared >= 80 * REGION_KIB / 100 &&
           sum_shared <= 120 * REGION_KIB / 100,
           "three_shared_pss_sum_near_one_region",
           "sum=%d region=%d KiB", sum_shared, REGION_KIB);
    checkf(sum_private >= 280 * REGION_KIB / 100 &&
           sum_private <= 320 * REGION_KIB / 100,
           "three_private_cow_pss_sum_near_three_regions",
           "sum=%d expected_about=%d KiB", sum_private, 3 * REGION_KIB);

    if (write_byte(parent_to_child[0][1], 'X') != 0) {
        emitf("FATAL child1_exit_command_failed");
        return 2;
    }
    if (waitpid(child_pid[0], &status, 0) != child_pid[0] ||
        !WIFEXITED(status)) {
        emitf("FATAL child1_waitpid_failed");
        return 2;
    }
    emitf("CHILD_EXIT slot=child1 pid=%d waitpid_reaped=1", child_pid[0]);

    for (i = 0; i < 2; i++) {
        int pid = i == 0 ? parent_pid : child_pid[1];
        const char *slot = i == 0 ? "parent" : "child2";
        if (take_sample(pid, (unsigned long)shared,
                        (unsigned long)private_region, &after_exit[i]) != 0) {
            emitf("FATAL after_exit_sample_failed slot=%s", slot);
            return 2;
        }
        print_sample("7_one_child_exited", slot, pid, 2,
                     i == 0 ? "parent_original" : "child_cow_done",
                     &after_exit[i]);
        checkf(ratio_between(after_exit[i].shared.pss_kb,
                             after_exit[i].shared.rss_kb, 0.38, 0.68),
               "two_mappers_shared_pss_half",
               "slot=%s pss=%ld rss=%ld KiB", slot,
               after_exit[i].shared.pss_kb, after_exit[i].shared.rss_kb);
        checkf(abs_long(after_exit[i].shared.rss_kb - cow[i == 0 ? 0 : 2].shared.rss_kb) <= 64,
               "survivor_shared_rss_unchanged",
               "slot=%s before=%ld after=%ld KiB", slot,
               cow[i == 0 ? 0 : 2].shared.rss_kb,
               after_exit[i].shared.rss_kb);
    }

    checkf(ratio_between(after_exit[0].shared.pss_kb,
                         cow[0].shared.pss_kb, 1.25, 1.80),
           "parent_shared_pss_grows_after_exit", "before=%ld after=%ld KiB",
           cow[0].shared.pss_kb, after_exit[0].shared.pss_kb);
    sum_shared = after_exit[0].shared.pss_kb + after_exit[1].shared.pss_kb;
    emitf("SUM stage=7_one_child_exited target=shared pss_sum_kb=%d "
          "region_kib=%d", sum_shared, REGION_KIB);
    checkf(sum_shared >= 80 * REGION_KIB / 100 &&
           sum_shared <= 120 * REGION_KIB / 100,
           "two_shared_pss_sum_near_one_region",
           "sum=%d region=%d KiB", sum_shared, REGION_KIB);

    if (munmap(shared, REGION_BYTES) != 0) {
        emitf("FATAL parent_shared_munmap_failed errno=%d", errno);
        return 2;
    }
    if (take_sample(parent_pid, (unsigned long)shared,
                    (unsigned long)private_region, &detach_parent) != 0 ||
        take_sample(child_pid[1], (unsigned long)shared,
                    (unsigned long)private_region, &detach_child) != 0) {
        emitf("FATAL detach_sample_failed");
        return 2;
    }
    print_sample("8_parent_detaches_shared", "parent", parent_pid, 1,
                 "parent_original", &detach_parent);
    print_sample("8_parent_detaches_shared", "child2", child_pid[1], 1,
                 "child_cow_done", &detach_child);

    checkf(!detach_parent.shared.found, "parent_shared_vma_gone",
           "found=%d vmsize=%ld KiB", detach_parent.shared.found,
           detach_parent.proc.vmsize_kb);
    checkf(after_exit[0].proc.vmsize_kb - detach_parent.proc.vmsize_kb >=
               REGION_KIB - 64,
           "shared_munmap_drops_vmsize", "before=%ld after=%ld delta=%ld KiB",
           after_exit[0].proc.vmsize_kb, detach_parent.proc.vmsize_kb,
           after_exit[0].proc.vmsize_kb - detach_parent.proc.vmsize_kb);
    checkf(detach_child.shared.found &&
           ratio_between(detach_child.shared.pss_kb,
                         detach_child.shared.rss_kb, 0.80, 1.05),
           "remaining_child_shared_pss_full", "pss=%ld rss=%ld KiB",
           detach_child.shared.pss_kb, detach_child.shared.rss_kb);
    checkf(ratio_between(detach_child.shared.pss_kb,
                         after_exit[1].shared.pss_kb, 1.60, 2.40),
           "child_shared_pss_doubles_when_sole_mapper",
           "before=%ld after=%ld KiB", after_exit[1].shared.pss_kb,
           detach_child.shared.pss_kb);

    if (write_byte(parent_to_child[1][1], 'X') != 0) {
        emitf("FATAL child2_exit_command_failed");
        return 2;
    }
    if (waitpid(child_pid[1], &status, 0) != child_pid[1] ||
        !WIFEXITED(status)) {
        emitf("FATAL child2_waitpid_failed");
        return 2;
    }
    emitf("CHILD_EXIT slot=child2 pid=%d waitpid_reaped=1", child_pid[1]);

    if (munmap(private_region, REGION_BYTES) != 0) {
        emitf("FATAL private_munmap_failed errno=%d", errno);
        return 2;
    }
    if (munmap(shared_base, REGION_BYTES + 2UL * (size_t)page_size) != 0 ||
        munmap(private_base, REGION_BYTES + 2UL * (size_t)page_size) != 0) {
        emitf("FATAL guard_cleanup_munmap_failed errno=%d", errno);
        return 2;
    }

    if (take_sample(parent_pid, (unsigned long)shared,
                    (unsigned long)private_region, &final_sample) != 0) {
        emitf("FATAL final_sample_failed");
        return 2;
    }
    print_sample("9_all_test_mappings_released", "parent", parent_pid, 0,
                 "released", &final_sample);

    total_vm_drop = after_exit[0].proc.vmsize_kb -
                    final_sample.proc.vmsize_kb;
    final_private_vm_drop = detach_parent.proc.vmsize_kb -
                            final_sample.proc.vmsize_kb;
    emitf("DELTA stage=release from=7_one_child_exited to=9_released "
          "vmsize_drop_kb=%ld vmrss_drop_kb=%ld target_two_regions_kib=%ld",
          total_vm_drop,
          after_exit[0].proc.vmrss_kb - final_sample.proc.vmrss_kb,
          2L * REGION_KIB);
    emitf("DELTA stage=release_private from=8_parent_detaches_shared "
          "to=9_released vmsize_drop_kb=%ld vmrss_drop_kb=%ld "
          "target_private_region_kib=%ld",
          final_private_vm_drop,
          detach_parent.proc.vmrss_kb - final_sample.proc.vmrss_kb,
          REGION_KIB);

    checkf(!final_sample.shared.found && !final_sample.private_vma.found,
           "test_vmas_gone_after_munmap", "shared=%d private=%d",
           final_sample.shared.found, final_sample.private_vma.found);
    checkf(total_vm_drop >= 2 * REGION_KIB - 64,
           "all_munmap_drops_vmsize", "drop=%ld expected_at_least=%ld KiB",
           total_vm_drop, 2L * REGION_KIB - 64);
    checkf(heap_object[0] == 0x3c && heap_usable > 0,
           "unrelated_heap_object_survives", "value=0x%02x usable=%zu",
           heap_object[0], heap_usable);

    emitf("SUMMARY checks=%d failures=%d", checks, failures);
    if (failures == 0)
        emitf("ALL_VMS_RSS_PSS_CHECKS_PASSED");
    else
        emitf("SOME_VMS_RSS_PSS_CHECKS_FAILED");

    return failures == 0 ? 0 : 1;
}
