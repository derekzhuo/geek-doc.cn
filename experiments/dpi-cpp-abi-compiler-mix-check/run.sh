#!/usr/bin/env bash
# DPI-C C++ ABI 混编检查实验：纯 GCC 双 ABI（_GLIBCXX_USE_CXX11_ABI）实测。
# 全部产物落在 build/，证据日志落在 results/。
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$HERE"
BUILD=build
RES=results
CXX=${CXX:-g++}
CXXFLAGS="-std=c++17 -O2 -Wall -Wextra -fPIC"

rm -rf "$BUILD"
mkdir -p "$BUILD" "$RES"

log() { printf '\n========== %s ==========\n' "$*"; }

# ---------- 0. 环境与 ABI 探针 ----------
log "0. environment"
{
  date -u +"DATE_UTC=%Y-%m-%dT%H:%M:%SZ"
  uname -a
  "$CXX" --version | head -1
  nm --version | head -1
  ldd --version | head -1
} | tee "$RES/env.log"

"$CXX" $CXXFLAGS src/abi_probe.cpp -o "$BUILD/abi_probe_a1"
"$CXX" $CXXFLAGS -D_GLIBCXX_USE_CXX11_ABI=0 src/abi_probe.cpp -o "$BUILD/abi_probe_a0"
log "0b. abi probe"
{
  echo "--- default (abi=1) ---"; "$BUILD/abi_probe_a1"
  echo "--- -D_GLIBCXX_USE_CXX11_ABI=0 ---"; "$BUILD/abi_probe_a0"
} | tee "$RES/abi_probe.log"

# ---------- 1. 坏例：extern \"C\" 边界夹带 std::string ----------
log "1. BAD example build"
"$CXX" $CXXFLAGS -D_GLIBCXX_USE_CXX11_ABI=1 -c src/bad/bad_model.cpp -o "$BUILD/bad_model_a1.o"
"$CXX" $CXXFLAGS -D_GLIBCXX_USE_CXX11_ABI=0 -c src/bad/bad_model.cpp -o "$BUILD/bad_model_a0.o"
"$CXX" -shared -fPIC -o "$BUILD/libbad_a1.so" "$BUILD/bad_model_a1.o"
"$CXX" -shared -fPIC -o "$BUILD/libbad_a0.so" "$BUILD/bad_model_a0.o"

"$CXX" $CXXFLAGS -D_GLIBCXX_USE_CXX11_ABI=1 -c src/bad/bad_main.cpp -o "$BUILD/bad_main_a1.o"
"$CXX" $CXXFLAGS -D_GLIBCXX_USE_CXX11_ABI=0 -c src/bad/bad_main.cpp -o "$BUILD/bad_main_a0.o"
"$CXX" $CXXFLAGS -D_GLIBCXX_USE_CXX11_ABI=1 -c src/bad/named_main.cpp -o "$BUILD/named_main_a1.o"

# B0: 两侧同 ABI=1，基线应当全绿
"$CXX" "$BUILD/bad_main_a1.o" -L"$BUILD" -lbad_a1 -Wl,-rpath,"$BUILD" -o "$BUILD/bad_b0"
# B1: 主程序 ABI=1，库 ABI=0，extern \"C\" 压掉改编名，链接照样通过
"$CXX" "$BUILD/bad_main_a1.o" -L"$BUILD" -lbad_a0 -Wl,-rpath,"$BUILD" -o "$BUILD/bad_b1"
# B2: 两侧同 ABI=0，旧 ABI 基线
"$CXX" "$BUILD/bad_main_a0.o" -L"$BUILD" -lbad_a0 -Wl,-rpath,"$BUILD" -o "$BUILD/bad_b2"

log "1b. BAD example run"
{
  for case_id in b0 b1 b2; do
    echo "--- B${case_id#b} run ---"
    "$BUILD/bad_$case_id"
    echo "exit=$?"
  done
} 2>&1 | tee "$RES/bad_runs.log"

# B3: C++ 语言链接对照，ABI 不符应在链接期直接失败
log "1c. named (C++ linkage) link probe"
"$CXX" "$BUILD/named_main_a1.o" -L"$BUILD" -lbad_a0 -Wl,-rpath,"$BUILD" -o "$BUILD/named_b3" 2>"$RES/named_link.err"
echo "named_link_exit=$?" | tee "$RES/named_link.log"
cat "$RES/named_link.err" | tee -a "$RES/named_link.log"

# ---------- 2. nm -C 符号核对 ----------
log "2. nm -C symbol evidence"
{
  echo "### nm -D (raw mangled) libbad_a1.so"
  nm -D --defined-only "$BUILD/libbad_a1.so" | grep " T _Z" | head -8
  echo "### nm -D -C libbad_a1.so (cxx11 ABI)"
  nm -D -C --defined-only "$BUILD/libbad_a1.so" | grep " T " | grep -v "dpi_bad"
  echo "### nm -D (raw mangled) libbad_a0.so"
  nm -D --defined-only "$BUILD/libbad_a0.so" | grep " T _Z" | head -8
  echo "### nm -D -C libbad_a0.so (old ABI)"
  nm -D -C --defined-only "$BUILD/libbad_a0.so" | grep " T " | grep -v "dpi_bad"
  echo "### extern C exports (unmangled) in both libs"
  nm -D --defined-only "$BUILD/libbad_a1.so" | grep " T dpi_bad"
  nm -D --defined-only "$BUILD/libbad_a0.so" | grep " T dpi_bad"
  echo "### ldd of mismatched executable bad_b1"
  ldd "$BUILD/bad_b1"
} 2>&1 | tee "$RES/nm_evidence.log"

# ---------- 3. 好例：POD + 不透明句柄，四种 ABI 组合全绿 ----------
log "3. GOOD example matrix"
"$CXX" $CXXFLAGS -D_GLIBCXX_USE_CXX11_ABI=1 -c src/good/good_model.cpp -o "$BUILD/good_model_a1.o"
"$CXX" $CXXFLAGS -D_GLIBCXX_USE_CXX11_ABI=0 -c src/good/good_model.cpp -o "$BUILD/good_model_a0.o"
"$CXX" -shared -fPIC -o "$BUILD/libgood_a1.so" "$BUILD/good_model_a1.o"
"$CXX" -shared -fPIC -o "$BUILD/libgood_a0.so" "$BUILD/good_model_a0.o"
"$CXX" $CXXFLAGS -D_GLIBCXX_USE_CXX11_ABI=1 -c src/good/good_main.cpp -o "$BUILD/good_main_a1.o"
"$CXX" $CXXFLAGS -D_GLIBCXX_USE_CXX11_ABI=0 -c src/good/good_main.cpp -o "$BUILD/good_main_a0.o"

: > "$RES/good_matrix.log"
idx=0
for lib_abi in 1 0; do
  for main_abi in 1 0; do
    idx=$((idx + 1))
    out="$BUILD/good_g$idx"
    "$CXX" "$BUILD/good_main_a$main_abi.o" -L"$BUILD" -lgood_a$lib_abi \
      -Wl,-rpath,"$BUILD" -o "$out"
    {
      echo "--- G$idx lib_abi=$lib_abi main_abi=$main_abi link=ok ---"
      "$out"; echo "exit=$?"
    } >> "$RES/good_matrix.log" 2>&1
  done
done
cat "$RES/good_matrix.log"
# 四种组合去掉场景行后，业务输出应当逐字节一致
grep '^RC=' "$RES/good_matrix.log" | sort -u > "$BUILD/good_unique_outputs.txt"
echo "distinct business outputs across 4 combos: $(wc -l < "$BUILD/good_unique_outputs.txt")" | tee -a "$RES/good_matrix.log"
cat "$BUILD/good_unique_outputs.txt" | tee -a "$RES/good_matrix.log"

# 好例库的导出符号里不应出现任何 STL 类型名
nm -D -C --defined-only "$BUILD/libgood_a0.so" | grep -c "basic_string\|std::" \
  > "$BUILD/good_stl_symbol_count.txt" || true
echo "STL symbols exported by libgood_a0.so: $(cat "$BUILD/good_stl_symbol_count.txt")" | tee -a "$RES/good_matrix.log"

# ---------- 4. 布局漂移：旧对象配新头 ----------
log "4. layout drift"
LAY=src/layout
# 干净 v1 全量构建
"$CXX" $CXXFLAGS -DPACKET_LAYOUT_VERSION=1 -c "$LAY/producer.cpp" -o "$BUILD/prod_v1.o"
"$CXX" $CXXFLAGS -DPACKET_LAYOUT_VERSION=1 -c "$LAY/consumer.cpp" -o "$BUILD/cons_v1.o"
"$CXX" "$BUILD/prod_v1.o" "$BUILD/cons_v1.o" -o "$BUILD/pkt_clean_v1"
# 漂移构建：生产者保持 v1 旧对象，消费者按 v2 新头重编
"$CXX" $CXXFLAGS -DPACKET_LAYOUT_VERSION=2 -c "$LAY/consumer.cpp" -o "$BUILD/cons_v2.o"
"$CXX" "$BUILD/prod_v1.o" "$BUILD/cons_v2.o" -o "$BUILD/pkt_drift"
# 干净 v2 全量构建
"$CXX" $CXXFLAGS -DPACKET_LAYOUT_VERSION=2 -c "$LAY/producer.cpp" -o "$BUILD/prod_v2.o"
"$CXX" "$BUILD/prod_v2.o" "$BUILD/cons_v2.o" -o "$BUILD/pkt_clean_v2"

# sizeof 由独立探针按两个版本各编一次取得
"$CXX" $CXXFLAGS -I"$LAY" -DPACKET_LAYOUT_VERSION=1 -x c++ - -o "$BUILD/sizeof_v1" <<'EOF'
#include "packet_layout.h"
#include <cstdio>
int main(){ std::printf("SIZEOF=%zu\n", sizeof(Packet)); }
EOF
"$CXX" $CXXFLAGS -I"$LAY" -DPACKET_LAYOUT_VERSION=2 -x c++ - -o "$BUILD/sizeof_v2" <<'EOF'
#include "packet_layout.h"
#include <cstdio>
int main(){ std::printf("SIZEOF=%zu\n", sizeof(Packet)); }
EOF
SZ_V1=$("$BUILD/sizeof_v1" | cut -d= -f2)
SZ_V2=$("$BUILD/sizeof_v2" | cut -d= -f2)

# 构建清单：每个 TU 记录头文件哈希、布局版本、该版本下的 sizeof
manifest="$BUILD/manifest.tsv"
printf 'tu\theader_sha256\tlayout_version\tsizeof\n' > "$manifest"
HDR_SHA_ALL="$(sha256sum "$LAY/packet_layout.h" | cut -d' ' -f1)"
for tag in prod_v1 cons_v1 cons_v2 prod_v2; do
  ver=1; sz="$SZ_V1"; case "$tag" in *v2) ver=2; sz="$SZ_V2";; esac
  printf '%s\t%s\t%s\t%s\n' "$tag" "$HDR_SHA_ALL" "$ver" "$sz" >> "$manifest"
done

{
  echo "--- clean v1 run ---"; "$BUILD/pkt_clean_v1"; echo "exit=$?"
  echo "--- drift run (stale v1 producer + v2 consumer) ---"; "$BUILD/pkt_drift"; echo "exit=$?"
  echo "--- clean v2 run ---"; "$BUILD/pkt_clean_v2"; echo "exit=$?"
  echo "--- sizeof probes ---"; "$BUILD/sizeof_v1"; "$BUILD/sizeof_v2"
  echo "--- manifest ---"; cat "$manifest"
} 2>&1 | tee "$RES/layout_drift.log"

# ---------- 5. 加载前预检清单 ----------
log "5. preflight checklist"
bash "$HERE/preflight.sh" "$BUILD" bad  > "$RES/preflight_bad.log" 2>&1
echo "preflight(bad mismatch) exit=$?" | tee -a "$RES/preflight_bad.log"
bash "$HERE/preflight.sh" "$BUILD" good > "$RES/preflight_good.log" 2>&1
echo "preflight(good) exit=$?" | tee -a "$RES/preflight_good.log"
bash "$HERE/preflight.sh" "$BUILD" layout > "$RES/preflight_layout.log" 2>&1
echo "preflight(layout drift) exit=$?" | tee -a "$RES/preflight_layout.log"
# 干净 v2 全量重编后的清单：只保留 v2 两个 TU，预检应当放行
head -1 "$manifest" > "$BUILD/manifest_clean_v2.tsv"
grep -E 'prod_v2|cons_v2' "$manifest" >> "$BUILD/manifest_clean_v2.tsv"
bash "$HERE/preflight.sh" "$BUILD" layout "$BUILD/manifest_clean_v2.tsv" > "$RES/preflight_layout_clean.log" 2>&1
echo "preflight(layout clean v2) exit=$?" | tee -a "$RES/preflight_layout_clean.log"
cat "$RES/preflight_bad.log" "$RES/preflight_good.log" "$RES/preflight_layout.log" "$RES/preflight_layout_clean.log"

log "DONE"
