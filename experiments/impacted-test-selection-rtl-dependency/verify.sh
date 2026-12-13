#!/usr/bin/env bash
# 发布前校验：正确清单审计通过 + 全量回归通过 + 阴性对照确实触发全量回退
set -euo pipefail
cd "$(dirname "$0")"

snapshot=$(mktemp -d)
cp rtl/types_pkg.sv "$snapshot"/
trap 'cp "$snapshot"/types_pkg.sv rtl/types_pkg.sv; rm -rf "$snapshot"' EXIT

bash sim/audit-manifest.sh sim/deps.tsv
bash sim/run-suite.sh sim/deps.tsv tb_alu tb_crc tb_fifo tb_top >/dev/null

cp rtl/variants/types_pkg-add-op.sv rtl/types_pkg.sv
mapfile -t picked < <(sim/select-tests.sh sim/deps-broken.tsv -- rtl/types_pkg.sv 2>/dev/null)
[ "${#picked[@]}" -eq 4 ] || { echo "verify FAIL: 漏边未触发全量回退，选中 ${picked[*]}"; exit 1; }
bash sim/run-suite.sh sim/deps.tsv "${picked[@]}" >/dev/null \
  || { echo "verify FAIL: 回退全量集合执行未通过"; exit 1; }
echo "verify OK: 审计通过、全量回归通过、漏边回退全量且回退集合执行通过"
