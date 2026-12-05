#!/usr/bin/env bash
# 全量矩阵：3 个方案 × hang/fast 两种作业，记录退出码、耗时与残留进程数。
# A/hang 预期残留（随后由安全网清场），其余 5 个用例必须零残留。
set -u
dir="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=lib.sh
source "${dir}/lib.sh"

stamp=$(date +%Y%m%d-%H%M%S)
out="${dir}/results/run-${stamp}"
mkdir -p "${out}"
matrix="${out}/matrix.tsv"
printf 'variant\tmode\trc\twall_s\tleftovers\n' > "${matrix}"

for variant in bare_timeout pgroup trap; do
  for mode in hang fast; do
    log="${out}/${variant}-${mode}.log"
    bash "${dir}/run_${variant}.sh" "${mode}" 2 | tee "${log}" >/dev/null
    result=$(grep '_RESULT' "${log}" | tail -1)
    rc=$(sed -E 's/.*rc=([0-9]+).*/\1/' <<< "${result}")
    wall=$(sed -E 's/.*wall=([0-9]+)s.*/\1/' <<< "${result}")
    leftovers=$(sed -E 's/.*leftovers=([0-9]+).*/\1/' <<< "${result}")
    printf '%s\t%s\t%s\t%s\t%s\n' "${variant}" "${mode}" "${rc}" "${wall}" "${leftovers}" >> "${matrix}"
    if [[ "${leftovers}" != "0" ]]; then
      echo "[run.sh] ${variant}/${mode} left ${leftovers} marker process(es), force-reaping"
      force_reap
      sleep 0.2
    fi
  done
done

ln -sfn "run-${stamp}" "${dir}/results/latest"
echo
echo "=== matrix ==="
awk -F '\t' 'NR==1 { printf "%-14s %-5s %-7s %-9s %s\n", $1, $2, $3, $4, $5; next }
             { printf "%-14s %-5s rc=%-4s wall=%ss leftovers=%s\n", $1, $2, $3, $4, $5 }' "${matrix}"
echo
bash "${dir}/verify.sh" "${matrix}"
