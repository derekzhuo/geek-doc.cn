#!/usr/bin/env bash
# Regression artifact de-duplication: copies vs content-hash hardlinks vs a
# read-only content store. Measures inode/space cost and demonstrates the
# in-place overwrite hazard of hardlink aliases and the safe append/rename rule.
set -euo pipefail

cd "$(dirname "$0")"
ROOT="$PWD"
# Run on the container's native overlayfs, not a host-shared mount: shared
# mounts (fakeowner/virtiofs) do not enforce Unix DAC bits, so a 444 file would
# still be writable and the read-only denial could never be exercised. Only
# matrix.tsv is written back to $ROOT (the mounted dir) for persistence.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
N=8
UNIT=1048576          # 1 MiB per artifact, deterministic fixed content

now_ns() { date +%s%N; }
elapsed_ms() { echo $(( ($2 - $1) / 1000000 )); }
unique_inodes() { find "$1" -type f -printf '%i\n' | sort -u | wc -l | tr -d ' '; }
real_bytes() { du -sB1 "$1" | awk '{print $1}'; }
apparent_bytes() { du -sb "$1" | awk '{print $1}'; }

echo "== environment =="
bash --version | head -1
uname -srm
echo "copies=$N unit_bytes=$UNIT"
echo

# One deterministic 1 MiB source artifact, identical content for every alias.
SRC="$WORK/source.bin"
head -c "$UNIT" /dev/zero | tr '\0' 'A' > "$SRC"
SRC_HASH=$(sha256sum "$SRC" | awk '{print $1}')
echo "source sha256=$SRC_HASH"
echo

# ---- Scheme 1: independent copies (one inode per worker artifact) ---------
echo "== scheme 1: independent copies =="
COPY="$WORK/tree-copy"
mkdir -p "$COPY"
start=$(now_ns)
for i in $(seq 1 "$N"); do
  mkdir -p "$COPY/worker$i"
  cp "$SRC" "$COPY/worker$i/artifact.bin"
done
t_copy=$(elapsed_ms "$start" "$(now_ns)")
ino_copy=$(unique_inodes "$COPY")
real_copy=$(real_bytes "$COPY")
app_copy=$(apparent_bytes "$COPY")
echo "MARK copy unique_inodes=$ino_copy write_ms=$t_copy"
echo "MARK copy real_bytes=$real_copy apparent_bytes=$app_copy"
echo

# ---- Scheme 2: content-hash hardlinks (single inode, N directory entries) -
echo "== scheme 2: content-addressed hardlinks =="
HL="$WORK/tree-hardlink"
mkdir -p "$HL/store"
cp "$SRC" "$HL/store/$SRC_HASH"          # canonical single copy
start=$(now_ns)
for i in $(seq 1 "$N"); do
  mkdir -p "$HL/worker$i"
  ln "$HL/store/$SRC_HASH" "$HL/worker$i/artifact.bin"
done
t_hl=$(elapsed_ms "$start" "$(now_ns)")
ino_hl=$(unique_inodes "$HL")
real_hl=$(real_bytes "$HL")
app_hl=$(apparent_bytes "$HL")
link_count=$(stat -c '%h' "$HL/worker1/artifact.bin")
echo "MARK hardlink unique_inodes=$ino_hl link_count=$link_count write_ms=$t_hl"
echo "MARK hardlink real_bytes=$real_hl apparent_bytes=$app_hl"
echo

# ---- Scheme 3: read-only content store (same hardlinks, chmod 444) --------
echo "== scheme 3: read-only content store =="
RO="$WORK/tree-readonly"
mkdir -p "$RO/store"
cp "$SRC" "$RO/store/$SRC_HASH"
for i in $(seq 1 "$N"); do
  mkdir -p "$RO/worker$i"
  ln "$RO/store/$SRC_HASH" "$RO/worker$i/artifact.bin"
done
chmod -R a-w "$RO"                       # no write bit anywhere
ino_ro=$(unique_inodes "$RO")
real_ro=$(real_bytes "$RO")
perm=$(stat -c '%a' "$RO/worker1/artifact.bin")
echo "MARK readonly unique_inodes=$ino_ro real_bytes=$real_ro perm=$perm"
echo

# ---- Hazard A: in-place truncating overwrite hits EVERY alias -------------
echo "== hazard A: in-place overwrite through one alias =="
VICTIM="$HL/worker3/artifact.bin"
set +e
printf 'CORRUPTED-CONTENT\n' > "$VICTIM"
overwrite_rc=$?
set -e
polluted=$({ grep -rl 'CORRUPTED-CONTENT' "$HL"/worker*/artifact.bin || true; } | wc -l | tr -d ' ')
remain_original=$({ grep -rlv 'CORRUPTED-CONTENT' "$HL"/worker*/artifact.bin || true; } | wc -l | tr -d ' ')
echo "MARK inplace overwrite_rc=$overwrite_rc polluted_aliases=$polluted untouched_aliases=$remain_original"
echo

# ---- Hazard B: read-only store refuses the in-place write -----------------
echo "== hazard B: read-only store rejects in-place write =="
set +e
# The container runs as root, and root bypasses permission bits. Drop to
# nobody so the 444/555 denial is actually exercised.
if [ "$(id -u)" -eq 0 ] && command -v runuser >/dev/null 2>&1; then
  runuser -u nobody -- bash -c "printf 'CORRUPTED-CONTENT\n' > '$RO/worker3/artifact.bin'" 2> "$WORK/ro-denied.log"
  ro_rc=$?
else
  printf 'CORRUPTED-CONTENT\n' > "$RO/worker3/artifact.bin" 2> "$WORK/ro-denied.log"
  ro_rc=$?
fi
set -e
ro_polluted=$({ grep -rl 'CORRUPTED-CONTENT' "$RO"/worker*/artifact.bin 2>/dev/null || true; } | wc -l | tr -d ' ')
echo "MARK readonly overwrite_rc=$ro_rc polluted_aliases=$ro_polluted"
sed "s#$WORK#\$WORK#g" "$WORK/ro-denied.log"
echo

# Rebuild a fresh writable hardlink tree for the safe-path demo.
SAFE="$WORK/tree-safe"
mkdir -p "$SAFE/store"
cp "$SRC" "$SAFE/store/$SRC_HASH"
for i in $(seq 1 "$N"); do
  mkdir -p "$SAFE/worker$i"
  ln "$SAFE/store/$SRC_HASH" "$SAFE/worker$i/artifact.bin"
done

# ---- Safe path: write-temp + atomic rename swaps one directory entry ------
echo "== safe path: temp file + atomic rename =="
TARGET="$SAFE/worker5/artifact.bin"
old_inode=$(stat -c '%i' "$TARGET")
printf 'NEW-VERSION-CONTENT\n' > "$SAFE/worker5/tmp.bin"
mv "$SAFE/worker5/tmp.bin" "$TARGET"
new_inode=$(stat -c '%i' "$TARGET")
changed=$({ grep -rl 'NEW-VERSION-CONTENT' "$SAFE"/worker*/artifact.bin || true; } | wc -l | tr -d ' ')
still_old=$({ grep -rlv 'NEW-VERSION-CONTENT' "$SAFE"/worker*/artifact.bin || true; } | wc -l | tr -d ' ')
store_link_count=$(stat -c '%h' "$SAFE/store/$SRC_HASH")
echo "MARK rename old_inode=$old_inode new_inode=$new_inode inode_switched=$([ "$old_inode" != "$new_inode" ] && echo yes || echo no)"
echo "MARK rename changed_aliases=$changed untouched_aliases=$still_old store_link_count=$store_link_count"
echo

# ---- Tracked summary -------------------------------------------------------
{
  printf "metric\tvalue\n"
  printf "copies_n\t%s\n" "$N"
  printf "unit_bytes\t%s\n" "$UNIT"
  printf "copy_unique_inodes\t%s\n" "$ino_copy"
  printf "hardlink_unique_inodes\t%s\n" "$ino_hl"
  printf "readonly_unique_inodes\t%s\n" "$ino_ro"
  printf "copy_real_bytes\t%s\n" "$real_copy"
  printf "hardlink_real_bytes\t%s\n" "$real_hl"
  printf "readonly_real_bytes\t%s\n" "$real_ro"
  printf "copy_apparent_bytes\t%s\n" "$app_copy"
  printf "hardlink_apparent_bytes\t%s\n" "$app_hl"
  printf "hardlink_link_count\t%s\n" "$link_count"
  printf "readonly_perm\t%s\n" "$perm"
  printf "inplace_overwrite_rc\t%s\n" "$overwrite_rc"
  printf "inplace_polluted_aliases\t%s\n" "$polluted"
  printf "inplace_untouched_aliases\t%s\n" "$remain_original"
  printf "readonly_overwrite_rc\t%s\n" "$ro_rc"
  printf "readonly_polluted_aliases\t%s\n" "$ro_polluted"
  printf "rename_inode_switched\t%s\n" "$([ "$old_inode" != "$new_inode" ] && echo yes || echo no)"
  printf "rename_changed_aliases\t%s\n" "$changed"
  printf "rename_untouched_aliases\t%s\n" "$still_old"
  printf "rename_store_link_count\t%s\n" "$store_link_count"
} > "$ROOT/matrix.tsv"
echo "wrote matrix.tsv"
