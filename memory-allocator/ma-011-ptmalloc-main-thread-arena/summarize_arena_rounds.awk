BEGIN {
    FS = ","
    OFS = ","
    print "mode,round,phase,label,threads,arena_count,non_main_arenas,arena_system_sum,arena_in_use_sum"
}

NR == 1 {
    next
}

{
    key = $1 SUBSEP $2 SUBSEP $3
    if (!(key in seen)) {
        seen[key] = 1
        order[++count] = key
        label[key] = $4
        threads[key] = $5
    }
    arenas[key]++
    system_sum[key] += $7
    in_use_sum[key] += $8
}

END {
    for (i = 1; i <= count; ++i) {
        key = order[i]
        split(key, parts, SUBSEP)
        printf "%s,%s,%s,%s,%s,%d,%d,%.0f,%.0f\n",
               parts[1], parts[2], parts[3], label[key], threads[key],
               arenas[key], arenas[key] - 1, system_sum[key], in_use_sum[key]
    }
}
