#!/usr/bin/env bash
# Reproducible Verilator builds: prove that absolute build-directory paths leak
# into the generated model and ELF, and separate the two independent leak
# channels (Verilator's baked Verilog-source literal vs the C++ __FILE__ macro)
# and the layer at which each one is actually fixed.
#
# Four rounds, each built twice in two distinct absolute directories (A/B):
#   R1 naive    : absolute verilator args, default flags
#   R2 relative : relative verilator args (cd into the project tree)
#   R3 abs+map  : absolute args + -ffile-prefix-map only (no -g)
#   R4 rel+dbg  : relative args + -g -ffile-prefix-map (debug build)
#
# Builds run under mktemp on the container's native overlayfs so the two trees
# genuinely have different absolute paths. Only matrix.tsv is written back to
# the mounted repo directory; everything else is cleaned on exit.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

ELF=Vtop
SMOKE_EXPECT="SMOKE s=42"

seed_tree() {
    local d="$1"
    mkdir -p "$d/rtl"
    cp "$SCRIPT_DIR/rtl/top.v" "$d/rtl/top.v"
    cp "$SCRIPT_DIR/tb.cpp" "$d/tb.cpp"
}

# Absolute verilator invocation: the shape an IDE/CMake generator tends to emit.
build_abs() {
    local d="$1"; shift
    verilator --cc --Mdir "$d/obj_dir" "$d/rtl/top.v" --exe "$d/tb.cpp" "$@" \
        >"$d/verilator.log" 2>&1
    make -C "$d/obj_dir" -f Vtop.mk Vtop >"$d/make.log" 2>&1
}

# Relative verilator invocation: paths are relative to the project tree, so no
# absolute directory ever reaches Verilator's baked source-name literal.
build_rel() {
    local d="$1"; shift
    ( cd "$d" && verilator --cc --Mdir obj_dir rtl/top.v --exe tb.cpp "$@" \
        >verilator.log 2>&1 )
    make -C "$d/obj_dir" -f Vtop.mk Vtop >"$d/make.log" 2>&1
}

elf_leak() { strings "$1/obj_dir/$ELF" | grep -c "$1" || true; }
cpp_leak() { strings "$1/obj_dir/$ELF" | grep -c "$1/tb.cpp" || true; }
meta_files() { { grep -rl "$1" "$1/obj_dir" 2>/dev/null || true; } | wc -l | tr -d ' '; }
sha() { sha256sum "$1/obj_dir/$ELF" | awk '{print $1}'; }

measure() { # tag da db
    local tag="$1" da="$2" db="$3"
    local sha_a sha_b match leak_a leak_b cpp_a cpp_b meta_a out_a out_b dbg dwarf_src
    sha_a=$(sha "$da"); sha_b=$(sha "$db")
    [ "$sha_a" = "$sha_b" ] && match=yes || match=no
    leak_a=$(elf_leak "$da"); leak_b=$(elf_leak "$db")
    cpp_a=$(cpp_leak "$da"); cpp_b=$(cpp_leak "$db")
    meta_a=$(meta_files "$da")
    out_a=$("$da/obj_dir/$ELF"); out_b=$("$db/obj_dir/$ELF")
    dbg=0; dwarf_src=no
    if [ "$tag" = "R4" ]; then
        dbg=$(readelf -S "$da/obj_dir/$ELF" | grep -c debug_info || true)
        # Materialize the dump before grepping: with pipefail, piping readelf
        # straight into `grep -q` makes readelf die of SIGPIPE once grep exits
        # on the first match, flipping the pipeline status to nonzero.
        dbg_dump=$(readelf --debug-dump=info "$da/obj_dir/$ELF" 2>/dev/null || true)
        # Pure bash substring match on the captured dump: a pipe into `grep -q`
        # under pipefail still SIGPIPEs the producer on this large DWARF dump.
        if [[ "$dbg_dump" == *'DW_AT_comp_dir'*'SRC'* ]]; then
            dwarf_src=yes
        fi
    fi
    echo "MARK $tag elf_match=$match v_leak_a=$leak_a v_leak_b=$leak_b cpp_leak_a=$cpp_a cpp_leak_b=$cpp_b meta_files_a=$meta_a debug_info=$dbg dwarf_src_token=$dwarf_src smoke_a=\"$out_a\" smoke_b=\"$out_b\""
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
        "$tag" "$match" "$leak_a" "$leak_b" "$cpp_a" "$cpp_b" "$meta_a" "$dbg" \
        "$dwarf_src" "$(printf '%s' "$sha_a" | cut -c1-12)" "$(printf '%s' "$sha_b" | cut -c1-12)" \
        "$([ "$out_a" = "$out_b" ] && [ "$out_a" = "$SMOKE_EXPECT" ] && echo ok || echo BAD)" \
        >> "$MATRIX"
}

echo "== environment =="
verilator --version | head -1
g++ --version | head -1
bash --version | head -1
uname -srm
echo "work_root=$WORK (two distinct absolute build trees per round)"
echo

MATRIX="$SCRIPT_DIR/matrix.tsv"
export MATRIX
printf 'round\telf_match\tv_leak_a\tv_leak_b\tcpp_leak_a\tcpp_leak_b\tmeta_files_a\tdebug_info\tdwarf_src_token\tsha_a12\tsha_b12\tsmoke\n' > "$MATRIX"

echo "== R1 naive: absolute verilator args =="
A="$WORK/r1-a"; B="$WORK/r1-b"; seed_tree "$A"; seed_tree "$B"
build_abs "$A"; build_abs "$B"
measure R1 "$A" "$B"

echo "== R2 relative: relative verilator args =="
A="$WORK/r2-a"; B="$WORK/r2-b"; seed_tree "$A"; seed_tree "$B"
build_rel "$A"; build_rel "$B"
measure R2 "$A" "$B"

echo "== R3 absolute args + per-tree -ffile-prefix-map (C++ side only) =="
A="$WORK/r3-a"; B="$WORK/r3-b"; seed_tree "$A"; seed_tree "$B"
build_abs "$A" -CFLAGS "-ffile-prefix-map=$A=SRC"
build_abs "$B" -CFLAGS "-ffile-prefix-map=$B=SRC"
measure R3 "$A" "$B"

echo "== R4 relative args + -g -ffile-prefix-map (debug build) =="
A="$WORK/r4-a"; B="$WORK/r4-b"; seed_tree "$A"; seed_tree "$B"
build_rel "$A" -CFLAGS "-g -ffile-prefix-map=$A=SRC"
build_rel "$B" -CFLAGS "-g -ffile-prefix-map=$B=SRC"
measure R4 "$A" "$B"

echo
echo "wrote $MATRIX"
