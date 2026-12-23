#!/usr/bin/env python3
"""Toggle one QEMU trace event through the QMP unix socket."""
import json
import socket
import sys
import time


def main():
    if len(sys.argv) != 3 or sys.argv[2] not in ("enable", "disable"):
        print("usage: qmp_trace.py <qmp-sock> <enable|disable>", file=sys.stderr)
        return 2
    sock_path, action = sys.argv[1], sys.argv[2]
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
    cmd = {
        "execute": "trace-event-set-state",
        "arguments": {"name": "pci_cfg_read", "enable": enable},
    }
    f.write((json.dumps(cmd) + "\n").encode())
    f.flush()
    resp = json.loads(f.readline().decode())
    if "error" in resp:
        print("QMP_TRACE_ERROR set-state=%s" % resp["error"], file=sys.stderr)
        return 1
    get_cmd = {
        "execute": "trace-event-get-state",
        "arguments": {"name": "pci_cfg_read"},
    }
    f.write((json.dumps(get_cmd) + "\n").encode())
    f.flush()
    resp = json.loads(f.readline().decode())
    state = "unknown"
    if "return" in resp and resp["return"]:
        state = resp["return"][0].get("state", "unknown")
    print("QMP_TRACE action=%s event=pci_cfg_read state=%s" % (action, state))
    f.close()
    s.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
