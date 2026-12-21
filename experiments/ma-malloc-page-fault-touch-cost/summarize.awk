function median(values, n,    sorted, i, j, key) {
    for (i = 1; i <= n; ++i) sorted[i] = values[i]
    for (i = 2; i <= n; ++i) {
        key = sorted[i]
        j = i - 1
        while (j >= 1 && sorted[j] > key) {
            sorted[j + 1] = sorted[j]
            --j
        }
        sorted[j + 1] = key
    }
    if (n % 2) return sorted[(n + 1) / 2]
    return (sorted[n / 2] + sorted[n / 2 + 1]) / 2
}

/^RESULT/ {
    ++n
    for (i = 2; i <= NF; ++i) {
        split($i, kv, "=")
        key = kv[1]
        value = kv[2]
        if (key == "malloc_ms") malloc_ms[n] = value + 0
        if (key == "touch_ms") touch_ms[n] = value + 0
        if (key == "alloc_minor") alloc_minor[n] = value + 0
        if (key == "touch_minor") touch_minor[n] = value + 0
        if (key == "total_minor") total_minor[n] = value + 0
        if (key == "total_major") total_major[n] = value + 0
        if (key == "size_delta_pages") size_delta[n] = value + 0
        if (key == "alloc_rss_delta_pages") alloc_rss_delta[n] = value + 0
        if (key == "touch_rss_delta_pages") touch_rss_delta[n] = value + 0
        if (key == "rss_delta_pages") rss_delta[n] = value + 0
        if (key == "anon_huge_kb") anon_huge[n] = value + 0
    }
}

END {
    if (n != reps) {
        printf "SUMMARY_ERROR scenario=%s expected=%d samples=%d\n", scenario, reps, n
        exit 1
    }
    printf "MEDIAN scenario=%s thp=%s reps=%d malloc_ms=%.6f touch_ms=%.6f " \
           "alloc_minor=%.1f touch_minor=%.1f total_minor=%.1f total_major=%.1f " \
           "size_delta_pages=%.1f alloc_rss_delta_pages=%.1f " \
           "touch_rss_delta_pages=%.1f rss_delta_pages=%.1f anon_huge_kb=%.1f\n",
           scenario, thp, n,
           median(malloc_ms, n), median(touch_ms, n),
           median(alloc_minor, n), median(touch_minor, n),
           median(total_minor, n), median(total_major, n),
           median(size_delta, n), median(alloc_rss_delta, n),
           median(touch_rss_delta, n), median(rss_delta, n), median(anon_huge, n)
}
