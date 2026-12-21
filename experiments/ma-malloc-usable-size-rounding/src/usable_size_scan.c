#define _GNU_SOURCE 1

#include <malloc.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define MIN_REQUEST 1u
#define MAX_REQUEST 4096u
#define REQUEST_COUNT MAX_REQUEST

static void *pointers[REQUEST_COUNT + 1u];
static size_t usable_sizes[REQUEST_COUNT + 1u];

static size_t glibc_x86_64_model_chunk(size_t requested)
{
    size_t rounded = requested + 8u + 15u;
    return rounded < 32u ? 32u : (rounded & ~(size_t)15u);
}

static const unsigned int key_requests[] = {
    1, 8, 16, 24, 25, 32, 40, 41, 48, 56, 57, 64, 72,
    80, 96, 100, 128, 256, 512, 1024, 2048, 4073, 4088,
    4089, 4095, 4096
};

static int one_request(size_t requested)
{
    void *p = malloc(requested);
    if (p == NULL) {
        fprintf(stderr, "malloc(%zu) failed\n", requested);
        return 2;
    }

    size_t usable = malloc_usable_size(p);
    size_t alignment = _Alignof(max_align_t);
    size_t offset = (size_t)((uintptr_t)p % alignment);
    int valid = usable >= requested && offset == 0;

    printf("ONE req=%zu usable=%zu slack=%zu ptr_mod_max_align=%zu valid=%d\n",
           requested, usable, usable - requested, offset, valid);
    free(p);
    return valid ? 0 : 1;
}

static int write_csv(const char *path)
{
    FILE *out = fopen(path, "w");
    if (out == NULL) {
        perror("fopen csv");
        return 2;
    }

    fprintf(out, "requested,usable,slack,ptr_mod_max_align\n");
    for (size_t req = MIN_REQUEST; req <= MAX_REQUEST; ++req) {
        size_t alignment = _Alignof(max_align_t);
        size_t offset = (size_t)((uintptr_t)pointers[req] % alignment);
        fprintf(out, "%zu,%zu,%zu,%zu\n", req, usable_sizes[req],
                usable_sizes[req] - req, offset);
    }

    if (fclose(out) != 0) {
        perror("fclose csv");
        return 2;
    }

    printf("CSV path=%s rows=%u\n", path, REQUEST_COUNT);
    return 0;
}

static int scan(const char *csv_path)
{
    const size_t alignment = _Alignof(max_align_t);
    size_t null_failures = 0;
    size_t capacity_failures = 0;
    size_t alignment_failures = 0;
    size_t usable_regressions = 0;
    size_t zero_slack = 0;
    size_t positive_slack = 0;
    size_t max_slack = 0;
    size_t max_slack_req = 0;
    size_t sum_requested = 0;
    size_t sum_usable = 0;
    size_t class_count = 0;
    size_t step16_transitions = 0;
    size_t other_transitions = 0;
    size_t previous_usable = 0;

    for (size_t req = MIN_REQUEST; req <= MAX_REQUEST; ++req) {
        void *p = malloc(req);
        if (p == NULL) {
            ++null_failures;
            fprintf(stderr, "malloc(%zu) failed\n", req);
            break;
        }

        pointers[req] = p;
        size_t usable = malloc_usable_size(p);
        usable_sizes[req] = usable;

        if (usable < req) {
            ++capacity_failures;
        }
        if (((uintptr_t)p % alignment) != 0) {
            ++alignment_failures;
        }
        if (req > MIN_REQUEST && usable < previous_usable) {
            ++usable_regressions;
        }

        size_t slack = usable - req;
        if (slack == 0) {
            ++zero_slack;
        } else {
            ++positive_slack;
        }
        if (slack > max_slack) {
            max_slack = slack;
            max_slack_req = req;
        }

        sum_requested += req;
        sum_usable += usable;

        if (req == MIN_REQUEST || usable != previous_usable) {
            if (req != MIN_REQUEST) {
                size_t delta = usable - previous_usable;
                if (delta == 16) {
                    ++step16_transitions;
                } else {
                    ++other_transitions;
                }
            }
            ++class_count;
        }

        previous_usable = usable;
    }

    if (null_failures != 0) {
        return 2;
    }

    printf("ALIGN max_align_t=%zu\n", alignment);
    printf("SCAN range=%u..%u requests=%u null_failures=%zu\n",
           MIN_REQUEST, MAX_REQUEST, REQUEST_COUNT, null_failures);
    printf("TOTAL requested=%zu usable=%zu slack=%zu avg_slack=%.6f\n",
           sum_requested, sum_usable, sum_usable - sum_requested,
           (double)(sum_usable - sum_requested) / (double)REQUEST_COUNT);
    printf("PAD zero=%zu positive=%zu max=%zu max_req=%zu\n",
           zero_slack, positive_slack, max_slack, max_slack_req);
    printf("GEOMETRY classes=%zu step16_transitions=%zu other_transitions=%zu regressions=%zu\n",
           class_count, step16_transitions, other_transitions, usable_regressions);

    puts("KEY_BEGIN");
    for (size_t i = 0; i < sizeof(key_requests) / sizeof(key_requests[0]); ++i) {
        size_t req = key_requests[i];
        size_t usable = usable_sizes[req];
        size_t offset = (size_t)((uintptr_t)pointers[req] % alignment);
        printf("KEY req=%zu usable=%zu slack=%zu ptr_mod_max_align=%zu chunk_model=%zu\n",
               req, usable, usable - req, offset,
               glibc_x86_64_model_chunk(req));
    }
    puts("KEY_END");

    puts("CLASS_BEGIN");
    size_t class_start = MIN_REQUEST;
    size_t class_usable = usable_sizes[MIN_REQUEST];
    for (size_t req = MIN_REQUEST + 1u; req <= MAX_REQUEST + 1u; ++req) {
        if (req <= MAX_REQUEST && usable_sizes[req] == class_usable) {
            continue;
        }

        size_t class_end = req - 1u;
        size_t first_slack = class_usable - class_start;
        size_t last_slack = class_usable - class_end;
        printf("CLASS req=%zu..%zu usable=%zu slack_at_start=%zu slack_at_end=%zu\n",
               class_start, class_end, class_usable, first_slack, last_slack);

        if (req <= MAX_REQUEST) {
            class_start = req;
            class_usable = usable_sizes[req];
        }
    }
    puts("CLASS_END");

    size_t projection_req = 100;
    size_t projection_objects = 1000000;
    size_t projection_usable = usable_sizes[projection_req];
    printf("PROJECTION req=%zu objects=%zu requested_total=%zu usable_total=%zu slack_total=%zu\n",
           projection_req, projection_objects, projection_req * projection_objects,
           projection_usable * projection_objects,
           (projection_usable - projection_req) * projection_objects);

    size_t model_mismatches = 0;
    for (size_t req = MIN_REQUEST; req <= MAX_REQUEST; ++req) {
        size_t expected_usable = glibc_x86_64_model_chunk(req) - 8u;
        if (usable_sizes[req] != expected_usable) {
            ++model_mismatches;
        }
    }
    printf("MODEL glibc_x86_64 SIZE_SZ=8 CHUNK_HDR_SZ=16 MINSIZE=32 ALIGNMENT=16 usable=chunk-8 matched=%u mismatches=%zu\n",
           REQUEST_COUNT - (unsigned int)model_mismatches, model_mismatches);

    if (csv_path != NULL) {
        int rc = write_csv(csv_path);
        if (rc != 0) {
            return rc;
        }
    }

    size_t failed = null_failures + capacity_failures + alignment_failures;
    size_t assertions = REQUEST_COUNT * 3u;
    printf("CHECK usable_ge_request failures=%zu\n", capacity_failures);
    printf("CHECK pointer_alignment modulus=%zu failures=%zu\n",
           alignment, alignment_failures);
    printf("CHECKS assertions=%zu failed=%zu\n", assertions, failed);

    for (size_t req = MIN_REQUEST; req <= MAX_REQUEST; ++req) {
        free(pointers[req]);
        pointers[req] = NULL;
    }

    return failed == 0 ? 0 : 1;
}

int main(int argc, char **argv)
{
    if (argc == 2) {
        return one_request((size_t)strtoul(argv[1], NULL, 10));
    }

    if (argc == 3 && strcmp(argv[1], "scan") == 0) {
        return scan(argv[2]);
    }

    fprintf(stderr, "usage: %s scan <csv-path> | %s <requested-bytes>\n",
            argv[0], argv[0]);
    return 2;
}
