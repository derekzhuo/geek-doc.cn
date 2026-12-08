#!/usr/bin/env bash
# Metadata cost of archiving many small regression artifacts.
#
# Holds the payload byte count constant (16 MiB) and varies only the fan-out:
#   few  = 16 files x 1 MiB
#   many = 4096 files x 4 KiB
# then compares three handling methods on the many-file tree:
#   A direct recursive copy (per-file metadata/syscall work)
#   B plain tar of the whole tree (one stream, one 512 B header per member)
#   C content-grouped archive (concatenate into 16 bundles, then tar)
#
# Structural quantities (payload, member count, tar header overhead, archive
# size, integrity) are deterministic and asserted by verify.sh. Elapsed times
# are recorded for illustration only, never asserted, because they depend on
# host load. Everything runs under mktemp on native overlayfs; only matrix.tsv
# is written back to the repo directory.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

TOTAL=$((16 * 1048576))     # 16 MiB fixed payload across every tree
N_FEW=16
N_MANY=4096
N_GROUP=16
HEADER=512                  # tar header block size per member

now_ns() { date +%s%N; }
elapsed_ms() { echo $(( ($2 - "$1") / 1000000 )); }

# Deterministic fixed-content files so payload bytes and checksums are stable.
make_tree() { # dir nfiles
    local dir="$1" n="$2" per=$((TOTAL / "$2")) i
    mkdir -p "$dir"
    for ((i = 0; i < n; i++)); do
        head -c "$per" /dev/zero | tr '\0' 'A' > "$dir/f_$(printf '%05d' "$i")"
    done
}

tree_bytes() { du -sb "$1" | awk '{print $1}'; }
file_count() { find "$1" -type f | wc -l | tr -d ' '; }
member_count() { tar tf "$1" | grep -c '/f_\|/pack_' || true; }

echo "== environment =="
tar --version | head -1
bash --version | head -1
coreutils --version 2>/dev/null | head -1 || true
uname -srm
echo "work_root=$WORK total_payload=$TOTAL bytes"
echo

make_tree "$WORK/few" "$N_FEW"
make_tree "$WORK/many" "$N_MANY"

few_payload=$(tree_bytes "$WORK/few")
many_payload=$(tree_bytes "$WORK/many")
few_files=$(file_count "$WORK/few")
many_files=$(file_count "$WORK/many")

# ---- Reference archives -----------------------------------------------------
tar -C "$WORK" -cf "$WORK/few.tar" few
tar -C "$WORK" -cf "$WORK/many.tar" many
few_tar=$(stat -c '%s' "$WORK/few.tar")
many_tar=$(stat -c '%s' "$WORK/many.tar")
few_members=$(member_count "$WORK/few.tar")
many_members=$(member_count "$WORK/many.tar")
few_overhead=$((few_tar - few_payload))
many_overhead=$((many_tar - many_payload))
many_header_pred=$((many_members * HEADER))

echo "MARK few  files=$few_files payload=$few_payload tar=$few_tar overhead=$few_overhead members=$few_members"
echo "MARK many files=$many_files payload=$many_payload tar=$many_tar overhead=$many_overhead members=$many_members header_pred=$many_header_pred"

# ---- Method A: direct recursive copy of the many-file tree -----------------
t0=$(now_ns); cp -a "$WORK/many" "$WORK/many-copy"; t1=$(now_ns)
copy_ms=$(elapsed_ms "$t0" "$t1")
copied_files=$(file_count "$WORK/many-copy")

# ---- Method B: plain tar create + extract timing ----------------------------
t0=$(now_ns); tar -C "$WORK" -cf "$WORK/many-b.tar" many; t1=$(now_ns)
tar_create_ms=$(elapsed_ms "$t0" "$t1")
mkdir -p "$WORK/ex-b"
t0=$(now_ns); tar -C "$WORK/ex-b" -xf "$WORK/many.tar"; t1=$(now_ns)
tar_extract_ms=$(elapsed_ms "$t0" "$t1")

# ---- Method C: content grouping (4096 small -> 16 bundles) then tar --------
# A plain `cat` concatenation erases file boundaries, so grouping is only safe
# when a manifest records each source file's pack index, name and byte size.
# The manifest is a sidecar index kept OUTSIDE the tar: the archive itself stays
# at 16 members so its size stays comparable to the few-file archive, while the
# manifest makes every original file reconstructible and independently verifiable.
mkdir -p "$WORK/grp"
MANIFEST="$WORK/manifest.tsv"
: > "$MANIFEST"
i=0; b=0
: > "$WORK/grp/pack_00"
per_group=$((many_files / N_GROUP))
for f in "$WORK"/many/f_*; do
    if (( i > 0 && i % per_group == 0 )); then
        b=$((b + 1))
        : > "$WORK/grp/pack_$(printf '%02d' "$b")"
    fi
    printf '%02d\t%s\t%s\n' "$b" "$(basename "$f")" "$(stat -c '%s' "$f")" >> "$MANIFEST"
    cat "$f" >> "$WORK/grp/pack_$(printf '%02d' "$b")"
    i=$((i + 1))
done
grp_bundles=$(file_count "$WORK/grp")
tar -C "$WORK" -cf "$WORK/grp.tar" grp
grp_tar=$(stat -c '%s' "$WORK/grp.tar")
grp_members=$(member_count "$WORK/grp.tar")
grp_overhead=$((grp_tar - many_payload))

# Source checksums are the reference for both round-trip checks below.
( cd "$WORK/many" && find . -type f -print0 | sort -z | xargs -0 sha256sum ) \
    | awk '{print $1}' | sort > "$WORK/src.sums"

# ---- Method B integrity: plain tar create -> extract -> checksum ------------
mkdir -p "$WORK/roundtrip"
tar -C "$WORK/roundtrip" -xf "$WORK/many.tar"
( cd "$WORK/roundtrip/many" && find . -type f -print0 | sort -z | xargs -0 sha256sum ) \
    | awk '{print $1}' | sort > "$WORK/rt.sums"
if diff -q "$WORK/src.sums" "$WORK/rt.sums" >/dev/null; then
    integrity=ok
else
    integrity=BAD
fi

# ---- Method C integrity: extract bundles, split per manifest, re-checksum ----
mkdir -p "$WORK/rtgrp/rec"
tar -C "$WORK/rtgrp" -xf "$WORK/grp.tar"
cur=-1
while IFS=$'\t' read -r p name sz; do
    if [ "$p" != "$cur" ]; then
        exec 3<"$WORK/rtgrp/grp/pack_$p"
        cur="$p"
    fi
    head -c "$sz" <&3 > "$WORK/rtgrp/rec/$name"
done < "$MANIFEST"
exec 3<&-
reconstructed=$(file_count "$WORK/rtgrp/rec")
( cd "$WORK/rtgrp/rec" && find . -type f -print0 | sort -z | xargs -0 sha256sum ) \
    | awk '{print $1}' | sort > "$WORK/grp.sums"
if diff -q "$WORK/src.sums" "$WORK/grp.sums" >/dev/null; then
    grp_integrity=ok
else
    grp_integrity=BAD
fi

echo "MARK group bundles=$grp_bundles grp_tar=$grp_tar overhead=$grp_overhead members=$grp_members reconstructed=$reconstructed grp_integrity=$grp_integrity (few_tar=$few_tar)"
echo "MARK timing copy_ms=$copy_ms tar_create_ms=$tar_create_ms tar_extract_ms=$tar_extract_ms"
echo "MARK plain_integrity=$integrity copied_files=$copied_files"

MATRIX="$SCRIPT_DIR/matrix.tsv"
{
    printf 'tree_or_method\tfiles\tpayload_bytes\ttar_bytes\toverhead_bytes\tmembers\tcopy_ms\ttar_create_ms\ttar_extract_ms\tintegrity\n'
    printf 'few\t%s\t%s\t%s\t%s\t%s\t-\t-\t-\t-\n' \
        "$few_files" "$few_payload" "$few_tar" "$few_overhead" "$few_members"
    printf 'many-plain-tar\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$many_files" "$many_payload" "$many_tar" "$many_overhead" "$many_members" \
        "$copy_ms" "$tar_create_ms" "$tar_extract_ms" "$integrity"
    printf 'many-grouped-tar\t%s\t%s\t%s\t%s\t%s\t-\t-\t-\t%s\n' \
        "$grp_bundles" "$many_payload" "$grp_tar" "$grp_overhead" "$grp_members" "$grp_integrity"
    printf 'prediction\t-\t-\t-\t%s\t-\t-\t-\t-\t-\n' "$many_header_pred"
} > "$MATRIX"
echo
echo "wrote $MATRIX"
