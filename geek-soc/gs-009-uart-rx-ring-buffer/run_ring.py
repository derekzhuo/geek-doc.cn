#!/usr/bin/env python3
"""GS-009 UART RX ring buffer evidence: red (polled tiny buffer), green (ISR
+ 256-byte ring), overflow (capacity 256, 384-byte backlog).

--mode red:      firmware-red.bin, RX IRQ off, 16-byte polled buffer, 64 bytes
                 injected -> 48 lost, overflow counter absent (0), exit 66.
--mode green:    firmware.bin, PLIC IRQ 3 ISR + 256-byte ring, 200 bytes
                 injected in 16-byte chunks -> lost=0, overflow=0, exit 66.
--mode overflow: firmware-overflow.bin, main holds backlog until all 384 bytes
                 arrive -> ring keeps first 256 intact, overflow=128, exit 66.

Exit code 0 = all assertions hold; 1 = an assertion broke.
"""
import argparse
import os
import re
import shlex
import socket
import subprocess
import sys
import tempfile
import threading
import time

FIRMWARES = {
    "red": "build/firmware-red.bin",
    "green": "build/firmware.bin",
    "overflow": "build/firmware-overflow.bin",
}
PAYLOAD_LEN = {"red": 64, "green": 200, "overflow": 384}
ECHO_LEN = {"red": 0, "green": 200, "overflow": 256}
START = b"GS009_ECHO_START\n"
END = b"GS009_ECHO_END\n"


def free_port():
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def pattern(n):
    return bytes((ord("A") + (i % 26)) for i in range(n))


def wait_for_marker(path, marker, timeout=30.0):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            with open(path, "rb") as f:
                if marker.encode() in f.read():
                    return True
        except FileNotFoundError:
            pass
        time.sleep(0.02)
    return False


def sanitize(text, tmp, qemu):
    return (text.replace(tmp, "$TMP")
                .replace(qemu, "$QEMU")
                .replace(os.path.expanduser("~"), "$HOME"))


def drain_socket(sock, stop_evt):
    try:
        while not stop_evt.is_set():
            if not sock.recv(4096):
                break
    except OSError:
        pass


def run_one(qemu, firmware, mode, extra):
    nbytes = PAYLOAD_LEN[mode]
    payload = pattern(nbytes)
    print(f"$ python3 run_ring.py --qemu \"$QEMU\" --firmware {firmware} --mode {mode}")
    with tempfile.TemporaryDirectory(prefix="gs009-") as tmp:
        serial_log = os.path.join(tmp, "serial.log")
        port = free_port()
        chardev = (f"socket,id=gs009uart,host=127.0.0.1,port={port},"
                   f"server=on,wait=off,logfile={serial_log}")
        argv = [
            qemu,
            "-no-user-config", "-nodefaults",
            "-machine", "geek_soc64", "-m", "128M", "-accel", "tcg",
            "-display", "none", "-monitor", "none",
            "-bios", firmware,
            "-chardev", chardev,
            "-serial", "chardev:gs009uart",
            "-d", "unimp",
        ]
        if extra:
            argv += shlex.split(extra)

        proc = subprocess.Popen(argv, stdout=subprocess.DEVNULL,
                                stderr=subprocess.PIPE, text=True)
        armed = wait_for_marker(serial_log, "GS009_ARMED", timeout=30.0)
        stopped = threading.Event()
        sock = None
        if armed and proc.poll() is None:
            try:
                sock = socket.create_connection(("127.0.0.1", port), timeout=5)
                sock.settimeout(1.0)
                threading.Thread(target=drain_socket, args=(sock, stopped),
                                 daemon=True).start()
                if mode == "green":
                    for off in range(0, nbytes, 16):
                        sock.sendall(payload[off:off + 16])
                        time.sleep(0.002)
                else:
                    sock.sendall(payload)
                    time.sleep(0.05)
            except OSError as e:
                print(f"[inject] socket error: {e}")

        exited = False
        try:
            rc = proc.wait(timeout=120)
            exited = True
        except subprocess.TimeoutExpired:
            proc.kill()
            try:
                proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                pass
            rc = None
        stopped.set()
        if sock:
            sock.close()
        err = proc.stderr.read() or ""
        unimp = [l.strip() for l in err.splitlines()
                 if "unimplemented device" in l.lower()]
        try:
            raw = open(serial_log, "rb").read()
        except FileNotFoundError:
            raw = b""

        # Extract the raw echo segment between the two markers.
        echo_bytes = b""
        echo_ok = None
        i0 = raw.find(START)
        i1 = raw.find(END)
        if i0 >= 0 and i1 > i0:
            echo_bytes = raw[i0 + len(START):i1]
            expected = pattern(ECHO_LEN[mode])
            echo_ok = (echo_bytes == expected)

        printable = sanitize(raw.decode("utf-8", errors="replace"), tmp, qemu)
        lines = []
        for line in printable.splitlines():
            if line.startswith("GS009_ECHO_START"):
                lines.append(f"  [ECHO_SEGMENT] {len(echo_bytes)} bytes "
                             f"exact_match={echo_ok} "
                             f"first={echo_bytes[:1].decode('ascii', 'replace') if echo_bytes else '-'} "
                             f"last={echo_bytes[-1:].decode('ascii', 'replace') if echo_bytes else '-'}")
                continue
            if START.decode().strip() in line or END.decode().strip() in line:
                continue
            # The echo bytes have no newline, so they are embedded on one line
            # together with GS009_ECHO_START; handled above.
            if len(line) > 400:
                line = line[:380] + " ..."
            lines.append("  " + line)

        print(f"[qemu] exit_code={rc if exited else 'did not exit (killed after timeout)'}")
        print(f"[qemu] unimplemented-device lines: {len(unimp)}")
        print(f"[inject] mode={mode} bytes={nbytes} echo_bytes={len(echo_bytes)} "
              f"echo_exact_match={echo_ok}")
        print(f"[serial] captured {len(raw)} bytes")
        print("[serial] ---- begin ----")
        for l in lines:
            print(l)
        print("[serial] ---- end ----")

        if mode == "red":
            m = re.search(r"GS009_RING_FAIL mode=red cap=(\d+) rx_total=(\d+) "
                          r"stored=(\d+) lost=(\d+) overflow=(\d+) "
                          r"overflow_tracked=(\d+)", printable)
            ok = (rc == 66 and m is not None
                  and int(m.group(1)) == 16
                  and int(m.group(2)) == nbytes
                  and int(m.group(3)) == 16
                  and int(m.group(4)) == nbytes - 16
                  and int(m.group(5)) == 0
                  and int(m.group(6)) == 0
                  and "GS009_RING_RED_OK" in printable
                  and len(unimp) == 0)
            if not ok:
                print("[FAIL] red assertions broke")
                return 1
            print(f"[PASS] red: cap=16 rx_total={nbytes} stored=16 "
                  f"lost={nbytes - 16} overflow=0 (untracked), exit_code=66")
            print("GS009_RING_RED_OK")
            return 0

        ctx_ok = ("csr_match=1" in printable and "sentinel_fail=0" in printable
                  and "frame_mcause=0x800000000000000b" in printable)
        if mode == "green":
            m = re.search(r"GS009_RING_PASS mode=green cap=(\d+) head=(\d+) "
                          r"tail=(\d+) rx_total=(\d+) echoed=(\d+) lost=(\d+) "
                          r"overflow_cnt=(\d+) mismatch=(\d+) uart_oe=(\d+) "
                          r"claim=(\d+) mcause=(0x[0-9a-f]+)", printable)
            ok = (rc == 66 and m is not None
                  and int(m.group(1)) == 256
                  and int(m.group(2)) == nbytes and int(m.group(3)) == nbytes
                  and int(m.group(4)) == nbytes and int(m.group(5)) == nbytes
                  and int(m.group(6)) == 0 and int(m.group(7)) == 0
                  and int(m.group(8)) == 0 and int(m.group(9)) == 0
                  and int(m.group(10)) == 3
                  and m.group(11) == "0x800000000000000b"
                  and echo_ok is True and ctx_ok and len(unimp) == 0)
            if not ok:
                print("[FAIL] green assertions broke")
                return 1
            print(f"[PASS] green: rx_total={nbytes} echoed={nbytes} lost=0 "
                  f"overflow=0 echo_exact_match=1 csr_match=1 sentinel_fail=0 "
                  f"claim=3 mcause=0x800000000000000b, exit_code=66")
            print("GS009_RING_GREEN_OK")
            return 0

        m = re.search(r"GS009_RING_PASS mode=overflow cap=(\d+) head=(\d+) "
                      r"tail=(\d+) rx_total=(\d+) echoed=(\d+) lost=(\d+) "
                      r"overflow_cnt=(\d+) overflow_at_rx=(\d+) mismatch=(\d+) "
                      r"ring_guard_ok=(\d+) uart_oe=(\d+) claim=(\d+) "
                      r"mcause=(0x[0-9a-f]+)", printable)
        ok = (rc == 66 and m is not None
              and int(m.group(1)) == 256
              and int(m.group(2)) == 256 and int(m.group(3)) == 256
              and int(m.group(4)) == 384 and int(m.group(5)) == 256
              and int(m.group(6)) == 128 and int(m.group(7)) == 128
              and int(m.group(8)) == 257 and int(m.group(9)) == 0
              and int(m.group(10)) == 1 and int(m.group(11)) == 0
              and int(m.group(12)) == 3
              and m.group(13) == "0x800000000000000b"
              and echo_ok is True and ctx_ok and len(unimp) == 0)
        if not ok:
            print("[FAIL] overflow assertions broke")
            return 1
        print(f"[PASS] overflow: cap=256 rx_total=384 echoed=256 lost=128 "
              f"overflow=128 overflow_at_rx=257 ring_guard_ok=1 "
              f"echo_exact_match=1 uart_oe=0 csr_match=1 sentinel_fail=0, "
              f"exit_code=66")
        print("GS009_RING_OVERFLOW_OK")
        return 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--qemu", required=True)
    ap.add_argument("--firmware", default="")
    ap.add_argument("--mode", choices=["all", "red", "green", "overflow"],
                    required=True)
    ap.add_argument("--extra", default="", help="extra QEMU args")
    args = ap.parse_args()

    qemu = os.path.abspath(args.qemu)
    modes = ["red", "green", "overflow"] if args.mode == "all" else [args.mode]
    for mode in modes:
        fw = args.firmware or FIRMWARES[mode]
        rc = run_one(qemu, fw, mode, args.extra)
        if rc != 0:
            return rc
        print()
    if args.mode == "all":
        print("GS009_RING_ALL_OK")
    return 0


if __name__ == "__main__":
    sys.exit(main())
