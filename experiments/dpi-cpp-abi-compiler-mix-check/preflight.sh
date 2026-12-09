#!/usr/bin/env bash
# 加载前预检清单：在运行可执行文件之前，用构建清单、头文件扫描与 nm 符号表
# 把 ABI/布局不匹配挡下来。退出码 0 = 通过，3 = 拦截（BLOCK），2 = 用法错误。
set -u

BUILD="${1:-}"
KIND="${2:-}"
MANIFEST="${3:-$BUILD/manifest.tsv}"

if [ -z "$BUILD" ] || [ -z "$KIND" ]; then
  echo "usage: preflight.sh <build_dir> <bad|good|layout> [manifest.tsv]"
  exit 2
fi

HERE="$(cd "$(dirname "$0")" && pwd)"
blocked=0
say() { printf '[CHECK] %s\n' "$*"; }
fail() { printf '[BLOCK] %s\n' "$*"; blocked=1; }

# 检查 1：extern "C" 头文件边界扫描，出现 std:: 即判不合格
scan_header() {
  local header="$1"
  say "scan extern C boundary header: $header"
  awk '
    /extern "C"/ { in_ext = 1 }
    in_ext && /std::/ { found = 1; print "  std token: " $0 }
    in_ext && /^}/ { in_ext = 0 }
    END { exit found ? 0 : 1 }
  ' "$header"
}

# 检查 2：动态导出符号里是否夹带 STL 类型名
stl_symbol_count() {
  local so="$1"
  nm -D -C --defined-only "$so" 2>/dev/null | grep -c "basic_string\|std::" || true
}

case "$KIND" in
  bad)
    echo "== preflight: bad boundary (extern C with std::string) =="
    if scan_header "$HERE/src/bad/dpi_bad.h"; then
      fail "extern C header carries std:: types; ABI tags differ per TU and linker cannot see them"
    else
      say "header scan clean"
    fi
    for so in libbad_a0.so libbad_a1.so; do
      n=$(stl_symbol_count "$BUILD/$so")
      say "$so exports STL-mangled symbols: $n"
      if [ "$n" -gt 0 ]; then
        fail "$so crosses dynamic boundary with libstdc++ types"
      fi
    done
    a0=$("$BUILD/abi_probe_a0" | sed -n 's/^CXX11_ABI=//p')
    a1=$("$BUILD/abi_probe_a1" | sed -n 's/^CXX11_ABI=//p')
    say "ABI probe: lib side=$a0 main side=$a1"
    if [ "$a0" != "$a1" ]; then
      fail "mixed _GLIBCXX_USE_CXX11_ABI across an STL-carrying boundary"
    fi
    ;;
  good)
    echo "== preflight: good boundary (POD + opaque handle) =="
    if scan_header "$HERE/src/good/dpi_good.h"; then
      fail "unexpected std token in good header"
    else
      say "header scan clean: only POD, fixed-width ints, opaque handle"
    fi
    n=$(stl_symbol_count "$BUILD/libgood_a0.so")
    say "libgood_a0.so exports STL-mangled symbols: $n"
    [ "$n" -eq 0 ] || fail "STL type leaked across good boundary"
    say "ABI macro may differ across TUs: boundary carries no libstdc++ type, allowed"
    ;;
  layout)
    echo "== preflight: layout manifest ($MANIFEST) =="
    if [ ! -f "$MANIFEST" ]; then
      fail "manifest missing"
    else
      versions=$(tail -n +2 "$MANIFEST" | awk -F'\t' '{print $3}' | sort -u)
      sizes=$(tail -n +2 "$MANIFEST" | awk -F'\t' '{print $4}' | sort -u)
      say "layout versions present: $(echo "$versions" | tr '\n' ' ')"
      say "sizeof values present: $(echo "$sizes" | tr '\n' ' ')"
      n_v=$(echo "$versions" | grep -c .)
      n_s=$(echo "$sizes" | grep -c .)
      if [ "$n_v" -ne 1 ] || [ "$n_s" -ne 1 ]; then
        fail "objects in one link set disagree on header version or sizeof(Packet)"
      else
        say "all objects agree on header version and sizeof"
      fi
    fi
    ;;
  *)
    echo "unknown kind: $KIND"
    exit 2
    ;;
esac

if [ "$blocked" -ne 0 ]; then
  echo "PREFLIGHT RESULT=BLOCK"
  exit 3
fi
echo "PREFLIGHT RESULT=PASS"
exit 0
