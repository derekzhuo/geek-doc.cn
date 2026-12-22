#define _GNU_SOURCE 1

#include <features.h>
#include <malloc.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#if !defined(__GLIBC__) || !__GLIBC_PREREQ(2, 33)
#error "mallinfo2 requires glibc 2.33 or newer"
#endif

#define MAX_OBJS 64
#define MAX_STAGES 24
#define STAGE_NAME_LEN 40

typedef struct {
  char name[STAGE_NAME_LEN];
  struct mallinfo2 mi;
  size_t live_count;
  size_t live_requested;
  size_t live_usable;
  int op_rc;
} stage_t;

static void *objects[MAX_OBJS];
static size_t requested[MAX_OBJS];
static int is_live[MAX_OBJS];
static stage_t stages[MAX_STAGES];
static int stage_count;
static int last_op_rc;
static int checks;
static int failures;
static const char *scenario_name;
static size_t warmup_usable;
static int tcache_reuse_hits;

static void die(const char *what) {
  fprintf(stderr, "FATAL: %s\n", what);
  exit(2);
}

static void take_stage(const char *name) {
  if (stage_count >= MAX_STAGES) {
    die("too many stages");
  }

  stage_t *s = &stages[stage_count];
  size_t name_len = strlen(name);
  if (name_len >= sizeof(s->name)) {
    die("stage name too long");
  }
  memcpy(s->name, name, name_len + 1);
  s->mi = mallinfo2();
  s->op_rc = last_op_rc;

  for (int i = 0; i < MAX_OBJS; ++i) {
    if (!is_live[i]) {
      continue;
    }
    s->live_count++;
    s->live_requested += requested[i];
    s->live_usable += malloc_usable_size(objects[i]);
  }

  stage_count++;
}

static void allocate_range(int first, int end, size_t size) {
  for (int i = first; i < end; ++i) {
    if (is_live[i]) {
      die("allocation slot is already live");
    }
    objects[i] = malloc(size);
    if (objects[i] == NULL) {
      die("malloc returned NULL");
    }
    *(unsigned char *)objects[i] = (unsigned char)(i + 1);
    requested[i] = size;
    is_live[i] = 1;
  }
}

static void free_range(int first, int end) {
  for (int i = first; i < end; ++i) {
    if (!is_live[i]) {
      die("free slot is not live");
    }
    free(objects[i]);
    objects[i] = NULL;
    is_live[i] = 0;
  }
}

static size_t stage_field(int index, const char *field) {
  const struct mallinfo2 *m = &stages[index].mi;
  if (strcmp(field, "arena") == 0) return m->arena;
  if (strcmp(field, "ordblks") == 0) return m->ordblks;
  if (strcmp(field, "smblks") == 0) return m->smblks;
  if (strcmp(field, "hblks") == 0) return m->hblks;
  if (strcmp(field, "hblkhd") == 0) return m->hblkhd;
  if (strcmp(field, "usmblks") == 0) return m->usmblks;
  if (strcmp(field, "fsmblks") == 0) return m->fsmblks;
  if (strcmp(field, "uordblks") == 0) return m->uordblks;
  if (strcmp(field, "fordblks") == 0) return m->fordblks;
  if (strcmp(field, "keepcost") == 0) return m->keepcost;
  die("unknown field");
  return 0;
}

static void check_true(const char *name, int condition) {
  checks++;
  if (!condition) {
    failures++;
    printf("CHECK FAIL name=%s\n", name);
  }
}

static void check_equal_size(const char *name, size_t got, size_t want) {
  checks++;
  if (got != want) {
    failures++;
    printf("CHECK FAIL name=%s got=%zu want=%zu\n", name, got, want);
  }
}

static void check_same_arena_stats(const char *name, int a, int b) {
  static const char *fields[] = {
      "arena", "ordblks", "smblks", "hblks", "hblkhd",
      "usmblks", "fsmblks", "uordblks", "fordblks", "keepcost",
  };
  for (size_t i = 0; i < sizeof(fields) / sizeof(fields[0]); ++i) {
    size_t x = stage_field(a, fields[i]);
    size_t y = stage_field(b, fields[i]);
    checks++;
    if (x != y) {
      failures++;
      printf("CHECK FAIL name=%s field=%s before=%zu after=%zu\n",
             name, fields[i], x, y);
    }
  }
}

static void validate_common(void) {
  for (int i = 0; i < stage_count; ++i) {
    const struct mallinfo2 *m = &stages[i].mi;
    check_equal_size("uord_plus_ford_equals_arena",
                     m->uordblks + m->fordblks, m->arena);
    check_equal_size("usmblks_is_zero", m->usmblks, 0);
    check_true("ordblks_at_least_top", m->ordblks >= 1);
    check_true("fsmblks_subset_of_fordblks", m->fsmblks <= m->fordblks);
    check_true("keepcost_within_arena", m->keepcost <= m->arena);
  }
}

static void validate_small(void) {
  const int base = 0, alloc32 = 2, free7 = 3, free25 = 4;
  const int realloc1 = 5, realloc8 = 6, refree8 = 7, trim = 8;
  const struct mallinfo2 *s2 = &stages[alloc32].mi;
  const struct mallinfo2 *s4 = &stages[free25].mi;
  const struct mallinfo2 *s5 = &stages[realloc1].mi;
  const struct mallinfo2 *s6 = &stages[realloc8].mi;
  const struct mallinfo2 *s7 = &stages[refree8].mi;
  const struct mallinfo2 *s8 = &stages[trim].mi;
  const size_t chunk = (s2->uordblks - stages[base].mi.uordblks) / 32;

  check_equal_size("small_live_32_count", stages[alloc32].live_count, 32);
  check_equal_size("small_live_32_requested", stages[alloc32].live_requested, 2048);
  check_true("small_live_usable_covers_requested",
             stages[alloc32].live_usable >= stages[alloc32].live_requested);
  check_same_arena_stats("free_first_7_to_tcache", alloc32, free7);
  check_equal_size("free25_fastbin_count_delta",
                   s4->smblks - s2->smblks, 25);
  check_equal_size("free25_fsmblks_delta_equals_fordblks_delta",
                   s4->fsmblks - s2->fsmblks,
                   s4->fordblks - s2->fordblks);
  check_equal_size("free25_uordblks_drop_equals_fsmblks_delta",
                   s2->uordblks - s4->uordblks,
                   s4->fsmblks - s2->fsmblks);
  check_equal_size("free25_ordblks_unchanged", s4->ordblks, s2->ordblks);
  check_equal_size("free25_keepcost_unchanged", s4->keepcost, s2->keepcost);
  check_equal_size("free25_live_count", stages[free25].live_count, 0);
  check_equal_size("free25_live_usable", stages[free25].live_usable, 0);

  check_equal_size("realloc1_live_count", stages[realloc1].live_count, 1);
  check_equal_size("realloc1_uordblks_unchanged",
                   s5->uordblks, s4->uordblks);
  check_equal_size("realloc1_fastbins_unchanged",
                   s5->smblks, s4->smblks);
  check_equal_size("realloc8_live_count", stages[realloc8].live_count, 8);
  check_equal_size("realloc8_original_tcache7_reused",
                   tcache_reuse_hits, 7);
  check_equal_size("realloc8_fastbin_count_drop_with_stash",
                   s4->smblks - s6->smblks, 8);
  check_equal_size("realloc8_uordblks_gain_with_stash",
                   s6->uordblks - s4->uordblks, 8 * chunk);
  check_same_arena_stats("refree8_restores_fastbin_totals", free25, refree8);

  check_true("trim_returns_result", stages[trim].op_rc != 0);
  check_equal_size("trim_clears_fastbins", s8->smblks, 0);
  check_equal_size("trim_clears_fsmblks", s8->fsmblks, 0);
  check_true("trim_reduces_arena", s8->arena < s7->arena);
  check_equal_size("trim_does_not_change_uordblks",
                   s8->uordblks, s7->uordblks);
  check_equal_size("trim_leaves_two_regions_split_by_tcache",
                   s8->ordblks, 2);
  check_equal_size("final_live_count", stages[trim].live_count, 0);
  check_equal_size("final_live_usable", stages[trim].live_usable, 0);
  check_equal_size("tcache7_remains_in_uordblks",
                   s8->uordblks - stages[base].mi.uordblks, 7 * chunk);

  printf("KEY scenario=small chunk_from_uord_delta=%zu "
         "uord_after_all_free=%zu uord_after_realloc1=%zu "
         "uord_after_realloc8=%zu uord_after_trim=%zu "
         "arena_before_trim=%zu arena_after_trim=%zu "
         "ord_after_trim=%zu keepcost_after_trim=%zu\n",
         chunk, s4->uordblks, s5->uordblks, s6->uordblks, s8->uordblks,
         s7->arena, s8->arena, s8->ordblks, s8->keepcost);
}

static void validate_unsorted(void) {
  const int base = 0, alloc16 = 1, free7 = 2, free8 = 3;
  const int free_last = 4, trim = 5;
  const struct mallinfo2 *s1 = &stages[alloc16].mi;
  const struct mallinfo2 *s3 = &stages[free8].mi;
  const struct mallinfo2 *s4 = &stages[free_last].mi;
  const struct mallinfo2 *s5 = &stages[trim].mi;
  const size_t chunk = (s1->uordblks - stages[base].mi.uordblks) / 16;

  check_equal_size("unsorted_live_16_count", stages[alloc16].live_count, 16);
  check_equal_size("unsorted_live_16_requested",
                   stages[alloc16].live_requested, 16384);
  check_same_arena_stats("unsorted_free_first_7_to_tcache", alloc16, free7);
  check_equal_size("unsorted_after_free8_live_count",
                   stages[free8].live_count, 1);
  check_equal_size("unsorted_after_free8_two_regions", s3->ordblks, 2);
  check_equal_size("unsorted_free8_uordblks_drop",
                   s1->uordblks - s3->uordblks, 8 * chunk);
  check_equal_size("unsorted_free8_keepcost_unchanged",
                   s3->keepcost, s1->keepcost);

  check_equal_size("unsorted_last_free_one_region", s4->ordblks, 1);
  check_equal_size("unsorted_last_free_keepcost_growth",
                   s4->keepcost - s3->keepcost, 9 * chunk);
  check_equal_size("unsorted_last_free_uordblks_drop",
                   s3->uordblks - s4->uordblks, chunk);
  check_equal_size("unsorted_last_free_live_count",
                   stages[free_last].live_count, 0);

  check_true("unsorted_trim_returns_result", stages[trim].op_rc != 0);
  check_true("unsorted_trim_reduces_arena", s5->arena < s4->arena);
  check_equal_size("unsorted_trim_uordblks_unchanged",
                   s5->uordblks, s4->uordblks);
  check_equal_size("unsorted_trim_one_top_region", s5->ordblks, 1);
  check_equal_size("unsorted_tcache7_remains_in_uordblks",
                   s5->uordblks - stages[base].mi.uordblks, 7 * chunk);

  printf("KEY scenario=unsorted chunk_from_uord_delta=%zu "
         "ord_after_free8=%zu ord_after_last=%zu "
         "keepcost_before_last=%zu keepcost_after_last=%zu "
         "arena_after_trim=%zu\n",
         chunk, s3->ordblks, s4->ordblks,
         s3->keepcost, s4->keepcost, s5->arena);
}

static void validate_mmap(void) {
  const int base = 0, one = 1, two = 2, free_one = 3, free_two = 4;
  const struct mallinfo2 *s0 = &stages[base].mi;
  const struct mallinfo2 *s1 = &stages[one].mi;
  const struct mallinfo2 *s2 = &stages[two].mi;
  const struct mallinfo2 *s3 = &stages[free_one].mi;
  const struct mallinfo2 *s4 = &stages[free_two].mi;

  check_equal_size("mmap_first_hblks_delta", s1->hblks - s0->hblks, 1);
  check_equal_size("mmap_second_hblks_delta", s2->hblks - s0->hblks, 2);
  check_true("mmap_hblkhd_covers_2MiB",
             s1->hblkhd - s0->hblkhd >= 2 * 1024 * 1024);
  check_equal_size("mmap_uordblks_unchanged_first", s1->uordblks, s0->uordblks);
  check_equal_size("mmap_uordblks_unchanged_second", s2->uordblks, s0->uordblks);
  check_equal_size("mmap_arena_unchanged_first", s1->arena, s0->arena);
  check_equal_size("mmap_arena_unchanged_second", s2->arena, s0->arena);
  check_equal_size("mmap_after_free_one_hblks", s3->hblks, s1->hblks);
  check_equal_size("mmap_after_free_one_hblkhd", s3->hblkhd, s1->hblkhd);
  check_equal_size("mmap_after_free_two_hblks", s4->hblks, s0->hblks);
  check_equal_size("mmap_after_free_two_hblkhd", s4->hblkhd, s0->hblkhd);
  check_equal_size("mmap_final_live_count", stages[free_two].live_count, 0);

  printf("KEY scenario=mmap hblkhd_first=%zu hblkhd_two=%zu "
         "uordblks_base=%zu uordblks_two=%zu arena_base=%zu arena_two=%zu\n",
         s1->hblkhd, s2->hblkhd, s0->uordblks, s2->uordblks,
         s0->arena, s2->arena);
}

static void print_stages(void) {
  for (int i = 0; i < stage_count; ++i) {
    const stage_t *s = &stages[i];
    const struct mallinfo2 *m = &s->mi;
    printf("STAGE scenario=%s index=%02d name=%s "
           "arena=%zu ordblks=%zu smblks=%zu hblks=%zu hblkhd=%zu "
           "usmblks=%zu fsmblks=%zu uordblks=%zu fordblks=%zu "
           "keepcost=%zu live_count=%zu live_requested=%zu "
           "live_usable=%zu op_rc=%d\n",
           scenario_name, i, s->name, m->arena, m->ordblks, m->smblks,
           m->hblks, m->hblkhd, m->usmblks, m->fsmblks, m->uordblks,
           m->fordblks, m->keepcost, s->live_count, s->live_requested,
           s->live_usable, s->op_rc);
  }
}

static void write_csv(const char *path) {
  FILE *fp = fopen(path, "w");
  if (fp == NULL) {
    die("fopen csv failed");
  }

  fprintf(fp, "scenario,stage_index,stage,arena,ordblks,smblks,hblks,"
              "hblkhd,usmblks,fsmblks,uordblks,fordblks,keepcost,"
              "live_count,live_requested,live_usable,op_rc\n");
  for (int i = 0; i < stage_count; ++i) {
    const stage_t *s = &stages[i];
    const struct mallinfo2 *m = &s->mi;
    fprintf(fp, "%s,%d,%s,%zu,%zu,%zu,%zu,%zu,%zu,%zu,%zu,%zu,%zu,"
                "%zu,%zu,%zu,%d\n",
            scenario_name, i, s->name, m->arena, m->ordblks, m->smblks,
            m->hblks, m->hblkhd, m->usmblks, m->fsmblks, m->uordblks,
            m->fordblks, m->keepcost, s->live_count, s->live_requested,
            s->live_usable, s->op_rc);
  }

  if (fclose(fp) != 0) {
    die("fclose csv failed");
  }
}

static void reset_test_slots(void) {
  memset(objects, 0, sizeof(objects));
  memset(requested, 0, sizeof(requested));
  memset(is_live, 0, sizeof(is_live));
  memset(stages, 0, sizeof(stages));
  stage_count = 0;
  last_op_rc = 0;
}

int main(int argc, char **argv) {
  if (argc != 3) {
    fprintf(stderr, "usage: %s <small|unsorted|mmap> <csv-path>\n", argv[0]);
    return 2;
  }

  scenario_name = argv[1];
  reset_test_slots();

  void *warmup = malloc(64);
  if (warmup == NULL) {
    die("warmup malloc failed");
  }
  *(unsigned char *)warmup = 0x5a;
  warmup_usable = malloc_usable_size(warmup);

  if (strcmp(scenario_name, "small") == 0) {
    void *first7[7];
    take_stage("00_baseline");
    allocate_range(0, 8, 64);
    take_stage("01_alloc_8");
    allocate_range(8, 32, 64);
    take_stage("02_alloc_32");
    memcpy(first7, objects, sizeof(first7));
    free_range(0, 7);
    take_stage("03_free_7_tcache");
    free_range(7, 32);
    take_stage("04_free_25_fastbin");
    allocate_range(0, 1, 64);
    take_stage("05_realloc_1");
    allocate_range(1, 8, 64);
    tcache_reuse_hits = 0;
    for (int i = 0; i < 8; ++i) {
      for (int j = 0; j < 7; ++j) {
        if (objects[i] == first7[j]) {
          tcache_reuse_hits++;
          break;
        }
      }
    }
    take_stage("06_realloc_8");
    free_range(0, 8);
    take_stage("07_refree_8");
    last_op_rc = malloc_trim(0);
    take_stage("08_after_trim");
    validate_common();
    validate_small();
  } else if (strcmp(scenario_name, "unsorted") == 0) {
    take_stage("00_baseline");
    allocate_range(0, 16, 1024);
    take_stage("01_alloc_16");
    free_range(0, 7);
    take_stage("02_free_7_tcache");
    free_range(7, 15);
    take_stage("03_free_8_merge");
    free_range(15, 16);
    take_stage("04_free_last_top");
    last_op_rc = malloc_trim(0);
    take_stage("05_after_trim");
    validate_common();
    validate_unsorted();
  } else if (strcmp(scenario_name, "mmap") == 0) {
    take_stage("00_baseline");
    allocate_range(0, 1, 2 * 1024 * 1024);
    take_stage("01_mmap_1");
    allocate_range(1, 2, 2 * 1024 * 1024);
    take_stage("02_mmap_2");
    free_range(0, 1);
    take_stage("03_free_mmap_1");
    free_range(1, 2);
    take_stage("04_free_mmap_2");
    validate_common();
    validate_mmap();
  } else {
    fprintf(stderr, "unknown scenario: %s\n", scenario_name);
    return 2;
  }

  print_stages();
  write_csv(argv[2]);
  printf("ENV scenario=%s warmup_usable=%zu\n", scenario_name, warmup_usable);
  printf("SUMMARY scenario=%s checks=%d failures=%d stages=%d\n",
         scenario_name, checks, failures, stage_count);
  if (failures != 0) {
    printf("SCENARIO_FAILED scenario=%s\n", scenario_name);
    return 1;
  }
  printf("SCENARIO_PASSED scenario=%s\n", scenario_name);
  return 0;
}
