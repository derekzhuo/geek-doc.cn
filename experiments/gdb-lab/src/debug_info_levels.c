#include <stdio.h>

#define SAMPLE_SCALE(x) ((x) * 3 + 1)
#define SAMPLE_LABEL "debug-info-levels"

struct debug_record {
    int kind;
    int value;
};

__attribute__((noinline)) int observe_debug_info(
    int input,
    int local_value,
    int scaled_value,
    const struct debug_record *record) {
    return input + local_value + scaled_value + record->kind + record->value;
}

__attribute__((noinline)) int inspect_debug_info(int input) {
    int local_value = input + 11;
    int scaled_value = SAMPLE_SCALE(input);
    struct debug_record record = {
        input % 3,
        local_value + scaled_value
    };
    return observe_debug_info(input, local_value, scaled_value, &record);
}

__attribute__((noinline)) int optimized_local_probe(int input) {
    int kept = input + 3;
    int gone __attribute__((unused)) = input * 19 + 7;
    return kept;
}

int main(void) {
    int result = inspect_debug_info(7);
    result += optimized_local_probe(7);
    printf("DEBUG_INFO_RUN label=%s result=%d\n", SAMPLE_LABEL, result);
    return 0;
}
