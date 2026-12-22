#!/usr/bin/env python3
"""Boot xv6 under QEMU with a gdbstub, attach gdb-multiarch, and walk the
Sv39 user page table of the shell process with gdb expressions.

Runs inside the experiment container.  QEMU's serial console and gdb each run
on a pseudo-terminal so this script can type `ls` at the shell prompt and
type gdb commands, keeping a real interactive transcript.  Outputs go to
--results: run1.raw.log, run1.log, console.log, gdbwalk-observations.json,
qemu-cmd.txt and session.json.
"""

import argparse
import fcntl
import json
import os
import pty
import re
import select
import shutil
import struct
import subprocess
import sys
import termios
import time
from pathlib import Path

ANSI_ESCAPE = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")

QEMU_BASE = [
    "qemu-system-riscv64",
    "-machine", "virt",
    "-bios", "none",
    "-kernel", "kernel/kernel",
    "-m", "128M",
    "-smp", "1",
    "-nographic",
    "-global", "virtio-mmio.force-legacy=false",
    "-drive", "file=fs.img,if=none,format=raw,id=x0",
    "-device", "virtio-blk-device,drive=x0,bus=virtio-mmio-bus.0",
    "-s",
]

WALK_TARGETS = [
    ("sh_stack", 0x4000),
    ("trapframe", 0x3FFFFFE000),
    ("sh_text0", 0x0),
]


def clean_text(raw):
    text = ANSI_ESCAPE.sub("", raw.decode("utf-8", "replace"))
    return text.replace("\r\n", "\n").replace("\r", "\n")


def set_winsize(fd, rows, cols):
    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))


def disable_echo(fd):
    attrs = termios.tcgetattr(fd)
    attrs[3] &= ~termios.ECHO
    termios.tcsetattr(fd, termios.TCSANOW, attrs)


def spawn_pty(argv, cwd, rows=60, cols=220, echo=True):
    master, slave = pty.openpty()
    set_winsize(slave, rows, cols)
    if not echo:
        disable_echo(slave)
    proc = subprocess.Popen(
        argv, stdin=slave, stdout=slave, stderr=slave, cwd=cwd, close_fds=True
    )
    os.close(slave)
    return master, proc


def read_fd(master, buf, wait=0.2):
    ready, _, _ = select.select([master], [], [], wait)
    if not ready:
        return b""
    try:
        chunk = os.read(master, 65536)
    except OSError:
        return b""
    if chunk:
        buf.extend(chunk)
    return chunk


class GdbSession:
    def __init__(self, argv, cwd):
        self.master, self.proc = spawn_pty(argv, cwd, 60, 220, echo=False)
        self.buf = bytearray()
        self.pos = 0
        self.log = []
        # initial prompt
        self.wait_prompt(20)

    def wait_prompt(self, timeout=20):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            read_fd(self.master, self.buf, 0.2)
            txt = clean_text(bytes(self.buf))
            if txt.endswith("(gdb) "):
                out = txt[self.pos:len(txt) - len("(gdb) ")]
                self.pos = len(txt)
                return out
            if self.proc.poll() is not None:
                break
        txt = clean_text(bytes(self.buf))
        out = txt[self.pos:]
        self.pos = len(txt)
        raise RuntimeError("gdb prompt timeout; tail:\n" + out[-4000:])

    def command(self, cmd, timeout=20):
        os.write(self.master, (cmd + "\n").encode())
        out = self.wait_prompt(timeout)
        block = "(gdb) " + cmd + "\n" + out
        self.log.append(block)
        return out

    def continue_and_wait(self, timeout=30):
        os.write(self.master, b"continue\n")
        out = self.wait_prompt(timeout)
        block = "(gdb) continue\n" + out
        self.log.append(block)
        return out

    def banner(self, text):
        self.command('printf "\\n=== %s ===\\n"' % text)

    def quit(self):
        os.write(self.master, b"quit\n")
        try:
            self.proc.wait(timeout=10)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            self.proc.wait()
        try:
            os.close(self.master)
        except OSError:
            pass


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--work", default="/work/xv6")
    parser.add_argument("--results", default="/results")
    parser.add_argument("--boot-timeout", type=float, default=180)
    parser.add_argument("--step-timeout", type=float, default=30)
    parser.add_argument("--input", default="ls\n")
    args = parser.parse_args()

    work = Path(args.work)
    results = Path(args.results)
    results.mkdir(parents=True, exist_ok=True)

    pristine = work.parent / "fs.pristine"
    if pristine.exists():
        shutil.copyfile(pristine, work / "fs.img")

    qemu_cmd = list(QEMU_BASE)
    (results / "qemu-cmd.txt").write_text(" ".join(qemu_cmd) + "\n", encoding="utf-8")

    q_master, q_proc = spawn_pty(qemu_cmd, str(work), 50, 220, echo=True)
    q_buf = bytearray()
    started = time.monotonic()
    booted = False
    deadline = time.monotonic() + args.boot_timeout
    prompt_re = re.compile(r"\$ ")
    while time.monotonic() < deadline:
        read_fd(q_master, q_buf, 0.2)
        if prompt_re.search(clean_text(bytes(q_buf))):
            booted = True
            break
        if q_proc.poll() is not None:
            break
    boot_seconds = round(time.monotonic() - started, 3)
    if not booted:
        tail = clean_text(bytes(q_buf))[-2000:]
        print("[xo011] boot failed; console tail:\n" + tail, file=sys.stderr)
        q_proc.kill()
        return 2

    gdb = GdbSession(["gdb-multiarch", "-q", "-nx", "kernel/kernel"], str(work))
    gdb_commands_logged = []

    def do(cmd, timeout=20):
        gdb.command(cmd, timeout)
        gdb_commands_logged.append(cmd)

    session_started = time.monotonic()

    do("set pagination off")
    do("set confirm off")
    do("set width 0")
    do("set height 0")
    do("target remote 127.0.0.1:1234")

    # 1. Attached while CPU idles in the scheduler: satp is the kernel page table.
    do("info registers pc sp tp satp mstatus")
    do("p/x kernel_pagetable")
    do("set $ksatp = $satp")
    do("p/x ((unsigned long)8 << 60) | ((unsigned long)kernel_pagetable >> 12)")
    do("p/x $ksatp == (((unsigned long)8 << 60) | ((unsigned long)kernel_pagetable >> 12))")
    do('printf "GDBMARK attach kernel_satp=0x%lx kernel_pagetable=0x%lx\\n", $ksatp, (unsigned long)kernel_pagetable')

    # 2. Stop at usertrap for sh (pid 2); feed `ls` through the serial console
    #    so the sleeping shell wakes and its next user entry passes here.
    do("break usertrap if cpus[0].proc && cpus[0].proc->pid == 2")
    os.write(gdb.master, b"continue\n")
    time.sleep(0.5)
    os.write(q_master, args.input.encode())
    out = gdb.wait_prompt(args.step_timeout)
    gdb.log.append("(gdb) continue\n" + out)

    do("p/x cpus[0].proc")
    do("p cpus[0].proc->pid")
    do("p cpus[0].proc->name")
    do("p/x cpus[0].proc->pagetable")
    do("p/x cpus[0].proc->sz")
    do("p/x cpus[0].proc->trapframe")
    do("info registers pc satp")
    do("set $p = cpus[0].proc")
    do("set $usatp = ((unsigned long)8 << 60) | ((unsigned long)$p->pagetable >> 12)")
    do("p/x $usatp")
    do('printf "GDBMARK usertrap pid=%d name=%s pagetable=0x%lx sz=0x%lx trapframe=0x%lx kernel_satp=0x%lx user_satp_expected=0x%lx\\n", cpus[0].proc->pid, cpus[0].proc->name, (unsigned long)cpus[0].proc->pagetable, cpus[0].proc->sz, (unsigned long)cpus[0].proc->trapframe, $satp, $usatp')

    # 3. Follow usertrap's return into trampoline userret at TRAMPOLINE+offset.
    #    At entry satp is still the kernel table; after csrw satp,a0 it is sh's.
    do("tbreak *0x3ffffff09c")
    do("continue")
    do("info registers pc sp satp a0")
    do("x/6i $pc")
    do('printf "GDBMARK userret_before pc=0x%lx satp=0x%lx a0=0x%lx\\n", $pc, $satp, $a0')
    do("si")
    do("si")
    do("si")
    do("si")
    do("info registers pc satp a0")
    do("x/i $pc")
    do("p/x $satp")
    do("p/x $a0")
    do("p/x $satp == $usatp")
    do('printf "GDBMARK userret_after pc=0x%lx satp=0x%lx a0=0x%lx equal_expected=%d\\n", $pc, $satp, $a0, ($satp == $usatp)')

    # 4. Resume into user mode; the next usertrap is entered after uservec
    #    switched satp back to the kernel page table, making RAM readable by PA.
    os.write(gdb.master, b"continue\n")
    out = gdb.wait_prompt(args.step_timeout)
    gdb.log.append("(gdb) continue\n" + out)
    do("info registers pc satp")
    do("p cpus[0].proc->pid")
    do("p cpus[0].proc->name")
    do("p/x $satp == $ksatp")
    do('printf "GDBMARK kernel_again satp=0x%lx pid=%d kernel_satp_match=%d\\n", $satp, cpus[0].proc->pid, ($satp == $ksatp)')

    # 5. satp.PPN -> root table PA; compare with p->pagetable.
    do("set $root_pa = ($usatp & 0xFFFFFFFFFFF) << 12")
    do("p/x $root_pa")
    do("p/x $p->pagetable")
    do("p/x $root_pa == (unsigned long)$p->pagetable")
    do('printf "GDBMARK root root_pa=0x%lx proc_pagetable=0x%lx equal=%d\\n", $root_pa, (unsigned long)$p->pagetable, ($root_pa == (unsigned long)$p->pagetable)')

    # 6. Walk three VAs with gdb expressions using xv6's PX/PTE2PA formulas.
    for tag, va in WALK_TARGETS:
        do("set $va = (unsigned long)0x%x" % va)
        do("set $off = $va & 0xfff")
        do("set $vpn2 = ($va >> 30) & 0x1ff")
        do("set $vpn1 = ($va >> 21) & 0x1ff")
        do("set $vpn0 = ($va >> 12) & 0x1ff")
        do("set $a2 = $root_pa + $vpn2 * 8")
        do("x/gx $a2")
        do("set $pte2 = *(unsigned long*)$a2")
        do("set $tbl1 = (($pte2 >> 10) & 0xFFFFFFFFFFF) << 12")
        do("set $a1 = $tbl1 + $vpn1 * 8")
        do("x/gx $a1")
        do("set $pte1 = *(unsigned long*)$a1")
        do("set $tbl0 = (($pte1 >> 10) & 0xFFFFFFFFFFF) << 12")
        do("set $a0p = $tbl0 + $vpn0 * 8")
        do("x/gx $a0p")
        do("set $pte0 = *(unsigned long*)$a0p")
        do("set $leaf_ppn = ($pte0 >> 10) & 0xFFFFFFFFFFF")
        do("set $pa = ($leaf_ppn << 12) | $off")
        do(f'printf "GDBWALK[{tag}] va=0x%lx vpn2=%lu vpn1=%lu vpn0=%lu off=0x%lx\\n", $va, $vpn2, $vpn1, $vpn0, $off')
        do(f'printf "GDBWALK[{tag}] a2=0x%lx pte2=0x%lx tbl1=0x%lx\\n", $a2, $pte2, $tbl1')
        do(f'printf "GDBWALK[{tag}] a1=0x%lx pte1=0x%lx tbl0=0x%lx\\n", $a1, $pte1, $tbl0')
        do(f'printf "GDBWALK[{tag}] a0=0x%lx pte0=0x%lx flags=0x%lx leaf_ppn=0x%lx pa=0x%lx\\n", $a0p, $pte0, ($pte0 & 0x3ff), $leaf_ppn, $pa')
        do("x/4gx $pa")
        if tag == "sh_stack":
            do("x/8gx $pa + 0xfe0")
        if tag == "trapframe":
            do("p/x $p->trapframe == $pa")
            do('printf "GDBMARK trapframe_check proc_trapframe=0x%lx walked_pa=0x%lx equal=%d\\n", (unsigned long)$p->trapframe, $pa, ($pa == (unsigned long)$p->trapframe)')

    gdb.quit()
    gdb_rc = gdb.proc.returncode if gdb.proc.returncode is not None else 0
    session_seconds = round(time.monotonic() - session_started, 3)

    # let the resumed shell finish printing the `ls` output, then stop QEMU
    settle_end = time.monotonic() + 1.5
    while time.monotonic() < settle_end:
        read_fd(q_master, q_buf, 0.1)
    try:
        os.write(q_master, b"\x01x")
    except OSError:
        pass
    try:
        q_proc.wait(timeout=8)
    except subprocess.TimeoutExpired:
        q_proc.kill()
        q_proc.wait()
    while read_fd(q_master, q_buf, 0.05):
        pass
    try:
        os.close(q_master)
    except OSError:
        pass

    raw_session = "".join(gdb.log)
    raw_path = results / "run1.raw.log"
    raw_path.write_text(raw_session, encoding="utf-8")
    run_log = (
        "$ gdb-multiarch -q -nx kernel/kernel    (QEMU: make qemu CPUS=1 equivalent with -s, serial fed 'ls')\n"
        + raw_session
        + "\n[gdb exit=%d]\n" % gdb_rc
    )
    (results / "run1.log").write_text(run_log, encoding="utf-8")
    console_text = clean_text(bytes(q_buf))
    (results / "console.log").write_text(console_text, encoding="utf-8")

    # Parse observed numbers from the cleaned transcript.
    text = raw_session
    obs = {"satp": None, "kernel_satp": None, "vas": []}
    m = re.search(r"GDBMARK attach kernel_satp=(0x[0-9a-f]+) kernel_pagetable=(0x[0-9a-f]+)", text)
    if m:
        obs["kernel_satp"] = m.group(1)
        obs["kernel_pagetable"] = m.group(2)
    m = re.search(r"GDBMARK usertrap pid=(\d+) name=(\S+) pagetable=(0x[0-9a-f]+) sz=(0x[0-9a-f]+) trapframe=(0x[0-9a-f]+) kernel_satp=(0x[0-9a-f]+) user_satp_expected=(0x[0-9a-f]+)", text)
    if m:
        obs["proc"] = {
            "pid": int(m.group(1)), "name": m.group(2),
            "pagetable": m.group(3), "sz": m.group(4), "trapframe": m.group(5),
        }
        obs["satp"] = m.group(7)
        obs["kernel_satp_at_usertrap"] = m.group(6)
    m = re.search(r"GDBMARK userret_after pc=(0x[0-9a-f]+) satp=(0x[0-9a-f]+) a0=(0x[0-9a-f]+) equal_expected=(\d)", text)
    if m:
        obs["userret_after"] = {"pc": m.group(1), "satp": m.group(2), "a0": m.group(3), "equal": int(m.group(4))}
    m = re.search(r"GDBMARK root root_pa=(0x[0-9a-f]+) proc_pagetable=(0x[0-9a-f]+) equal=(\d)", text)
    if m:
        obs["root_pa"] = m.group(1)
        obs["root_equal_proc_pagetable"] = int(m.group(3))

    lines = text.splitlines()
    walk_re_1 = re.compile(r"GDBWALK\[(\w+)\] va=(0x[0-9a-f]+) vpn2=(\d+) vpn1=(\d+) vpn0=(\d+) off=(0x[0-9a-f]+)")
    walk_re_2 = re.compile(r"GDBWALK\[(\w+)\] a2=(0x[0-9a-f]+) pte2=(0x[0-9a-f]+) tbl1=(0x[0-9a-f]+)")
    walk_re_3 = re.compile(r"GDBWALK\[(\w+)\] a1=(0x[0-9a-f]+) pte1=(0x[0-9a-f]+) tbl0=(0x[0-9a-f]+)")
    walk_re_4 = re.compile(r"GDBWALK\[(\w+)\] a0=(0x[0-9a-f]+) pte0=(0x[0-9a-f]+) flags=(0x[0-9a-f]+) leaf_ppn=(0x[0-9a-f]+) pa=(0x[0-9a-f]+)")
    by_tag = {}
    for line in lines:
        for regex, kind in ((walk_re_1, 1), (walk_re_2, 2), (walk_re_3, 3), (walk_re_4, 4)):
            mm = regex.search(line)
            if not mm:
                continue
            tag = mm.group(1)
            d = by_tag.setdefault(tag, {"label": tag})
            if kind == 1:
                d.update({"va": mm.group(2), "vpn2": int(mm.group(3)), "vpn1": int(mm.group(4)),
                          "vpn0": int(mm.group(5)), "off": mm.group(6)})
            elif kind == 2:
                d.update({"a2": mm.group(2), "pte2": mm.group(3), "tbl1_gdb": mm.group(4)})
            elif kind == 3:
                d.update({"a1": mm.group(2), "pte1": mm.group(3), "tbl0_gdb": mm.group(4)})
            else:
                d.update({"a0": mm.group(2), "pte0": mm.group(3), "flags_gdb": mm.group(4),
                          "leaf_ppn_gdb": mm.group(5), "pa_gdb": mm.group(6)})
            break
    obs["vas"] = [by_tag[tag] for tag, _ in WALK_TARGETS if tag in by_tag]
    (results / "gdbwalk-observations.json").write_text(
        json.dumps(obs, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    meta = {
        "qemu_if": "riscv64 virt, -bios none, 128M, -smp 1, -nographic, -s",
        "boot_seconds": boot_seconds,
        "gdb_session_seconds": session_seconds,
        "gdb_exit_status": gdb_rc,
        "serial_input": args.input.replace("\n", "\\n"),
        "walk_tags": [tag for tag, _ in WALK_TARGETS],
        "parsed_vas": len(obs["vas"]),
    }
    (results / "session.json").write_text(json.dumps(meta, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print("[xo011] gdb session done: boot=%.3fs session=%.3fs parsed_vas=%d" % (boot_seconds, session_seconds, len(obs["vas"])))
    return 0 if gdb_rc == 0 and len(obs["vas"]) == len(WALK_TARGETS) else 2


if __name__ == "__main__":
    raise SystemExit(main())
