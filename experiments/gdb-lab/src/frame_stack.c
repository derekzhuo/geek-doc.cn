#include <stdio.h>

#if defined(__GNUC__) || defined(__clang__)
#define NOINLINE __attribute__((noinline))
#else
#define NOINLINE
#endif

static NOINLINE int inner_observe(int frame_id, int caller_id)
{
    int local_value = 1000 + frame_id;

    printf("FRAME_OBSERVE inner frame_id=%d caller_id=%d local_value=%d\n",
           frame_id, caller_id, local_value);
    return frame_id + local_value;
}

static NOINLINE int middle_frame(int frame_id)
{
    int local_value = 2000 + frame_id;
    int result = inner_observe(100, frame_id);

    printf("FRAME_MIDDLE frame_id=%d local_value=%d result=%d\n",
           frame_id, local_value, result);
    return result + frame_id + local_value;
}

int main(void)
{
    int frame_id = 300;
    int local_value = 3000 + frame_id;
    int answer = middle_frame(200);
    int total = answer + frame_id + local_value;

    printf("FRAME_RESULT answer=%d total=%d\n", answer, total);
    return total == 7200 ? 0 : 1;
}
