#!/usr/bin/env bash
# Re-run the de-duplication experiment from scratch and assert every claim the
# article makes. Exits non-zero with VERIFY FAILED on the first broken claim.
set -euo pipefail
cd "$(dirname "$0")"

bash run.sh > verify-run.log 2>&1
cat verify-run.log

get() { awk -F '\t' -v k="$1" '$1==k {print $2; exit}' matrix.tsv; }
fail=0
check() {
  if [ "$1" = "$2" ]; then
    echo "PASS: $3 = $1"
  else
    echo "FAIL: $3 expected [$2] got [$1]"
    fail=$((fail + 1))
  fi
}

copy_ino=$(get copy_unique_inodes)
hl_ino=$(get hardlink_unique_inodes)
ro_ino=$(get readonly_unique_inodes)
link_count=$(get hardlink_link_count)
copy_real=$(get copy_real_bytes)
hl_real=$(get hardlink_real_bytes)
ro_perm=$(get readonly_perm)
inplace_rc=$(get inplace_overwrite_rc)
polluted=$(get inplace_polluted_aliases)
untouched=$(get inplace_untouched_aliases)
ro_rc=$(get readonly_overwrite_rc)
ro_polluted=$(get readonly_polluted_aliases)
switched=$(get rename_inode_switched)
changed=$(get rename_changed_aliases)
still_old=$(get rename_untouched_aliases)
store_links=$(get rename_store_link_count)

# Inode footprint: copies fan out to N inodes, hardlinks collapse to one.
check "$copy_ino" 8 "independent-copy unique inodes"
check "$hl_ino" 1 "hardlink unique inodes"
check "$ro_ino" 1 "read-only store unique inodes"
check "$link_count" 9 "hardlink link count (1 canonical + 8 aliases)"
check "$ro_perm" 444 "read-only artifact permission"

# Space: independent copies must occupy clearly more real blocks. A 4x floor
# absorbs directory-entry overhead; the data-block ratio itself is 8:1.
if [ "$copy_real" -ge $((hl_real * 4)) ]; then
  echo "PASS: copy real bytes ${copy_real} >= 4x hardlink ${hl_real}"
else
  echo "FAIL: copy real bytes ${copy_real} < 4x hardlink ${hl_real}"
  fail=$((fail + 1))
fi

# Hazard A: an in-place truncating write through one alias reaches every alias
# because they all name the same inode.
check "$inplace_rc" 0 "in-place write on writable tree succeeds"
check "$polluted" 8 "aliases polluted by one in-place overwrite"
check "$untouched" 0 "aliases left untouched by the in-place overwrite"

# Hazard B: the read-only store must refuse the same write and stay intact.
if [ "$ro_rc" -ne 0 ]; then
  echo "PASS: read-only store denied in-place write (rc=$ro_rc)"
else
  echo "FAIL: read-only store allowed in-place write"
  fail=$((fail + 1))
fi
check "$ro_polluted" 0 "aliases polluted in read-only store"

# Safe path: temp-file + atomic rename swaps one directory entry only.
check "$switched" "yes" "rename switched the target inode"
check "$changed" 1 "aliases carrying the new version after rename"
check "$still_old" 7 "aliases still pointing at the original inode"
check "$store_links" 8 "canonical inode link count after one alias detached"

if [ "$fail" -eq 0 ]; then
  echo "VERIFY ALL-OK"
else
  echo "VERIFY FAILED ($fail)"
  exit 1
fi
