#!/usr/bin/env bash
set -uo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

assert_guard() {
    local name="$1"
    local from="$2"
    local to="$3"
    local reason="$4"
    local work="$TMP/$name"
    mkdir -p "$work"
    cp "$ROOT"/{Makefile,run.sh,packet_pkg.sv,tb_packet_layout.sv,lint_width.sv} "$work/"
    FROM="$from" TO="$to" perl -0pi -e 's/\Q$ENV{FROM}\E/$ENV{TO}/g' "$work/tb_packet_layout.sv"
    set +e
    make -s -C "$work" run >"$work/result.log" 2>&1
    local rc=$?
    set -e
    if [[ $rc -eq 0 ]]; then
        printf 'FAIL: %s removed %s but run.sh still passed\n' "$name" "$reason" >&2
        return 1
    fi
    if ! grep -F "$reason" "$work/result.log" >/dev/null; then
        printf 'FAIL: %s did not identify missing diagnostic %s\n' "$name" "$reason" >&2
        return 1
    fi
    printf 'PASS: %s rejected with exit=%d\n' "$name" "$rc"
}

assert_guard serialized \
    'LAYOUT_FAIL field=serialized' 'LAYOUT_NOTE field=serialized' \
    'LAYOUT_FAIL field=serialized expected=0xa5daaabc actual=0xa5d55abc' || exit 1
assert_guard width \
    'WIDTH_PASS total=32' 'WIDTH_NOTE total=32' \
    'WIDTH_PASS total=32' || exit 1
assert_guard valid \
    'check_field("valid"' 'check_field("valid_alias"' \
    'LAYOUT_FAIL field=valid expected=0x1 actual=0x0 width=1' || exit 1
assert_guard sequence \
    'check_field("seq"' 'check_field("sequence_alias"' \
    'LAYOUT_FAIL field=seq expected=0x2a actual=0x55 width=7' || exit 1

printf '%s\n' 'PASS: all four swapped-layout diagnostic guards are enforced'
