#include <stdio.h>

static int cache_internal_lookup(int key)
{
    return key * 3;
}

int cache_get(int key)
{
    return cache_internal_lookup(key) + 1;
}

int cache_put(int key, int value)
{
    return key + value;
}

int cache_fill(int key)
{
    return key * 2;
}

int cache_evict(int key)
{
    return key - 1;
}

int cache_flush(void)
{
    return 7;
}

int recache_get(int key)
{
    return key + 10;
}

int prefetch_cache_reset(int key)
{
    return key + 20;
}

int sensor_read(int channel)
{
    return channel + 100;
}

int sensor_write(int channel, int value)
{
    return channel + value;
}

int network_send(int channel)
{
    return channel * 4;
}

int domain_report(int zone)
{
    return zone + 30;
}

int main(void)
{
    int total = 0;
    total += cache_get(1);
    total += cache_put(2, 3);
    total += cache_fill(4);
    total += cache_evict(5);
    total += cache_flush();
    total += recache_get(6);
    total += prefetch_cache_reset(7);
    total += sensor_read(8);
    total += sensor_write(9, 10);
    total += network_send(11);
    total += domain_report(12);
    printf("RBREAK_C_TOTAL=%d\n", total);
    return 0;
}
