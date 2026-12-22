BEGIN {
    FS = " "
    OFS = ","
    print "mode,round,phase,label,threads,arena,system_bytes,in_use_bytes"
    arena = -1
}

function value(line, key, pattern, result) {
    pattern = key "=[^ ]+"
    if (match(line, pattern)) {
        result = substr(line, RSTART, RLENGTH)
        sub("^" key "=", "", result)
        return result
    }
    return ""
}

/^ROUND / {
    mode = value($0, "mode")
    round = value($0, "round")
    phase = value($0, "phase")
    label = value($0, "label")
    threads = value($0, "threads")
    arena = -1
    next
}

/^Arena [0-9]+:$/ {
    arena = $2
    sub(":", "", arena)
    system_bytes = ""
    next
}

/^Total \(incl\. mmap\):/ {
    arena = -1
    next
}

$1 == "system" && $2 == "bytes" && arena >= 0 {
    system_bytes = $4
    next
}

$1 == "in" && $2 == "use" && arena >= 0 {
    if (system_bytes !~ /^[0-9]+$/ || $5 !~ /^[0-9]+$/) {
        printf "invalid stats value at line %d: arena=%s system=%s in_use=%s\n",
               NR, arena, system_bytes, $5 > "/dev/stderr"
        bad = 1
    } else {
        print mode, round, phase, label, threads, arena, system_bytes, $5
    }
    arena = -1
}

END {
    if (bad) {
        exit 1
    }
}
