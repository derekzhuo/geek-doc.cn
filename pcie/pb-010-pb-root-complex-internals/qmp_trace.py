#!/usr/bin/env python3
"""Toggle QEMU trace events through the QMP unix socket.

usage: qmp_trace.py <qmp-sock> <enable|disable> [event ...]
默认事件为 memory_region_ops_read 与 pci_cfg_read。
"""
import json
import socket
import sys
import time

DEFAULT_EVENTS = ["memory_region_ops_read", "pci_cfg_read"]


def main():
    if len(sys.argv) < 3 or sys.argv[2] not in ("enable", "disable"):
        print("usage: qmp_trace.py <qmp-sock> <enable|disable> [event ...]", file=sys.stderr)
        return 2
    sock_path, action = sys.argv[1], sys.argv[2]
    events = sys.argv[3:] or DEFAULT_EVENTS
    enable = action == "enable"
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    deadline = time.time() + 15
    while True:
        try:
            s.connect(sock_path)
            break
        except OSError as exc:
            if time.time() > deadline:
                print("QMP_TRACE_ERROR connect=%s" % exc, file=sys.stderr)
                return 1
            time.sleep(0.2)
    f = s.makefile("rwb")
    greeting = f.readline()
    if not greeting:
        print("QMP_TRACE_ERROR empty greeting", file=sys.stderr)
        return 1
    json.loads(greeting.decode())
    f.write(b'{"execute":"qmp_capabilities"}\n')
    f.flush()
    resp = json.loads(f.readline().decode())
    if "error" in resp:
        print("QMP_TRACE_ERROR capabilities=%s" % resp["error"], file=sys.stderr)
        return 1
    for ev in events:
        cmd = {
            "execute": "trace-event-set-state",
            "arguments": {"name": ev, "enable": enable},
        }
        f.write((json.dumps(cmd) + "\n").encode())
        f.flush()
        resp = json.loads(f.readline().decode())
        if "error" in resp:
            print("QMP_TRACE_ERROR set-state=%s event=%s" % (resp["error"], ev), file=sys.stderr)
            return 1
        get_cmd = {"execute": "trace-event-get-state", "arguments": {"name": ev}}
        f.write((json.dumps(get_cmd) + "\n").encode())
        f.flush()
        resp = json.loads(f.readline().decode())
        state = "unknown"
        if "return" in resp and resp["return"]:
            state = resp["return"][0].get("state", "unknown")
        print("QMP_TRACE action=%s event=%s state=%s" % (action, ev, state))
    f.close()
    s.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
