#!/usr/bin/env bash
# SLIRP 用户网络「连不上网」五检查点复现脚本
# 每个检查点都按 构造故障 -> 客户机/ QMP 取证 -> 修复验证 闭环编排
# 依赖：qemu-system-riscv64（11.x）、nc、7z、python3、curl、cpio、gzip
# 用法：./run.sh | tee run1.log
set -u

QEMU=qemu-system-riscv64
ROOT=$(cd "$(dirname "$0")" && pwd)
ASSETS="$ROOT/assets"
OUT="$ROOT/output"
KERNEL="$ASSETS/Image"
INITRD="$ASSETS/initramfs.cpio.gz"
mkdir -p "$OUT"

PIDS=()
cleanup() {
	for p in "${PIDS[@]:-}"; do kill "$p" 2>/dev/null || true; done
}
trap cleanup EXIT

if [ ! -f "$KERNEL" ] || [ ! -f "$INITRD" ]; then
	echo ">> 资产缺失，先执行 ./fetch-assets.sh 与 ./build-initramfs.sh"
	exit 1
fi

echo "===== 0. 环境与版本（$(date '+%Y-%m-%d %H:%M:%S %z')）====="
"$QEMU" --version | head -1
echo "Host: $(uname -s) <host-redacted> kernel=$(uname -r) arch=$(uname -m)"
echo

qmp_call() {
	local sock="$1"
	shift
	{
		printf '{"execute":"qmp_capabilities"}\n'; sleep 0.3
		for cmd in "$@"; do
			printf '{"execute":"human-monitor-command","arguments":{"command-line":"%s"}}\n' "$cmd"
			sleep 0.3
		done
	} | nc -U "$sock"
}

# run_vm <名称> <客户机场景 case> <额外 qemu 参数...>
run_vm() {
	local name="$1" case_id="$2"
	shift 2
	local sock="$OUT/$name.sock"
	local serial="$OUT/$name.serial"
	rm -f "$sock" "$serial"
	echo "+ $QEMU -kernel Image -initrd initramfs.cpio.gz case=$case_id $*"
	"$QEMU" -machine virt -m 512 -display none \
		-kernel "$KERNEL" -initrd "$INITRD" \
		-append "console=ttyS0 rdinit=/init case=$case_id" \
		"$@" \
		-qmp "unix:$sock,server,nowait" \
		-serial "file:$serial" >/dev/null 2>&1 &
	local pid=$!
	PIDS+=("$pid")
	for _ in $(seq 1 90); do
		grep -q "MARKER $case_id DONE" "$serial" 2>/dev/null && break
		kill -0 "$pid" 2>/dev/null || break
		sleep 1
	done
	sleep 1
	echo "--- QMP 取证：info network / info usernet ---"
	qmp_call "$sock" "info network" "info usernet"
	echo "--- 客户机串口证据（自 init 起）---"
	sed -n '/Run \/init/,$p' "$serial"
	{
		printf '{"execute":"qmp_capabilities"}\n'; sleep 0.2
		printf '{"execute":"quit"}\n'; sleep 0.2
	} | nc -U "$sock" >/dev/null 2>&1
	for _ in $(seq 1 20); do
		kill -0 "$pid" 2>/dev/null || break
		sleep 0.3
	done
	kill "$pid" 2>/dev/null || true
	rm -f "$sock"
	echo
}

NET0=(-netdev user,id=net0 -device virtio-net-device,netdev=net0)

echo '===== 检查点 1：漏 -device 网卡（后端在、前端缺，客户机无 eth0）====='
run_vm cp1 cp1 -netdev user,id=net0

echo '===== 检查点 2：DNS 配置（DHCP 下发 10.0.2.3 阳性，写错 10.0.2.99 阴性，再恢复）====='
run_vm cp2 cp2 "${NET0[@]}"

echo '===== 检查点 3：客户机默认路由（删除后 Network unreachable，补回网关即恢复）====='
run_vm cp3 cp3 "${NET0[@]}"

echo '===== 检查点 4：主机侧可达性（10.0.2.2 监听开关对照 + restrict=on 等价隔离）====='
WEBROOT="$OUT/webroot"
mkdir -p "$WEBROOT"
echo 'slirp-checkpoint4 host listener ok' > "$WEBROOT/index.html"
echo '--- 4a 主机监听开启：python3 http.server 127.0.0.1:18080 ---'
python3 -m http.server 18080 --bind 127.0.0.1 --directory "$WEBROOT" >/dev/null 2>&1 &
HTTP_PID=$!
PIDS+=("$HTTP_PID")
sleep 1
lsof -nP -iTCP:18080 -sTCP:LISTEN 2>/dev/null | awk 'NR==1 {print "COMMAND TYPE NAME"; next} {print $1, $5, $9}' | head -3
run_vm cp4a cp4 "${NET0[@]}"
echo '--- 4b 关闭主机监听：同一客户机访问应被拒绝 ---'
kill "$HTTP_PID" 2>/dev/null || true
wait "$HTTP_PID" 2>/dev/null || true
sleep 1
run_vm cp4b cp4 "${NET0[@]}"
echo '--- 4c 等价隔离实验：restrict=on 不再下发默认路由/DNS，切断到宿主与外网的路径（无需 root）---'
run_vm cp4restrict cp4restrict \
	-netdev user,id=net0,restrict=on -device virtio-net-device,netdev=net0

echo '===== 检查点 5：网段冲突（两块网卡同 10.0.2.0/24 -> 第二块改 10.88.0.0/24）====='
echo '--- 5a 故障构造：两个 user 后端都用默认网段 ---'
run_vm cp5conflict cp5conflict \
	-netdev user,id=net0 -device virtio-net-device,netdev=net0 \
	-netdev user,id=net1 -device virtio-net-device,netdev=net1,mac=52:54:00:10:88:01
echo '--- 5b 修复：第二个后端用 net=10.88.0.0/24 错开网段 ---'
run_vm cp5split cp5split \
	-netdev user,id=net0 -device virtio-net-device,netdev=net0 \
	-netdev user,id=net1,net=10.88.0.0/24 -device virtio-net-device,netdev=net1,mac=52:54:00:10:88:01

verify_serial() {
	local name="$1" marker="$2" result="$3"
	if ! grep -q "$marker" "$OUT/$name.serial" 2>/dev/null; then
		echo "FAIL $name 缺少完成标记 $marker" >&2
		return 1
	fi
	if ! grep -q "$result" "$OUT/$name.serial" 2>/dev/null; then
		echo "FAIL $name 缺少正确判据 $result" >&2
		return 1
	fi
}

verify_rc=0
verify_serial cp1 "MARKER cp1 DONE" "RESULT cp1: 无网卡接口" || verify_rc=1
verify_serial cp2 "MARKER cp2 DONE" "RESULT cp2: DNS 坏时域名解析失败但 IP 连通" || verify_rc=1
verify_serial cp3 "MARKER cp3 DONE" "RESULT cp3: 默认路由是出网段的唯一出口" || verify_rc=1
verify_serial cp4a "MARKER cp4 DONE" "slirp-checkpoint4 host listener ok" || verify_rc=1
verify_serial cp4b "MARKER cp4 DONE" "Connection refused" || verify_rc=1
verify_serial cp4restrict "MARKER cp4restrict DONE" "RESULT cp4restrict: restrict=on 下仍可拿到 10.0.2.15" || verify_rc=1
verify_serial cp5conflict "MARKER cp5conflict DONE" "RESULT cp5conflict: 两网卡同 IP 10.0.2.15" || verify_rc=1
verify_serial cp5split "MARKER cp5split DONE" "RESULT cp5split: split 后默认路由按目的网关分流" || verify_rc=1

if [ "$verify_rc" -ne 0 ]; then
	echo "===== 证据自检失败：请按上面的 FAIL 项修复后重跑 =====" >&2
	exit 1
fi
echo '===== 全部检查点完成且证据自检通过；串口与 QMP 原始证据在 output/（已 gitignore）====='
