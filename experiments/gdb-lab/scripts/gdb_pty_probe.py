#!/usr/bin/env python3
"""Drive a real PTY GDB session for history and pagination experiments."""

import fcntl
import os
import pty
import re
import select
import signal
import struct
import sys
import termios
import time

PROMPT = "(gdb) "
PAGER = "--Type <RET> for more"


class GdbPty:
    def __init__(self, binary):
        env = os.environ.copy()
        env["TERM"] = "xterm"
        env["DEBUGINFOD_URLS"] = ""
        pid, fd = pty.fork()
        if pid == 0:
            os.execvpe("gdb", ["gdb", "-q", "-nx", binary], env)
        self.pid = pid
        self.fd = fd
        self.buffer = ""
        self.transcript = ""
        self.eof = False
        winsize = struct.pack("HHHH", 24, 100, 0, 0)
        fcntl.ioctl(fd, termios.TIOCSWINSZ, winsize)

    def _read_once(self, timeout):
        ready, _, _ = select.select([self.fd], [], [], timeout)
        if not ready:
            raise TimeoutError("timed out waiting for GDB output")
        try:
            data = os.read(self.fd, 65536)
        except OSError:
            self.eof = True
            return ""
        if not data:
            self.eof = True
            return ""
        text = data.decode("utf-8", errors="replace")
        self.buffer += text
        self.transcript += text
        return text

    def expect(self, needles, timeout=20):
        deadline = time.monotonic() + timeout
        while True:
            for needle in needles:
                index = self.buffer.find(needle)
                if index >= 0:
                    end = index + len(needle)
                    self.buffer = self.buffer[end:]
                    return needle
            if self.eof:
                raise RuntimeError("GDB exited before expected prompt:\n" + self.transcript)
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError("prompt timeout; transcript:\n" + self.transcript)
            self._read_once(min(remaining, 1.0))

    def send(self, line):
        os.write(self.fd, (line + "\n").encode("utf-8"))

    def command(self, line):
        self.send(line)
        return self.expect([PROMPT])

    def finish(self):
        self.send("quit")
        deadline = time.monotonic() + 10
        while not self.eof and time.monotonic() < deadline:
            try:
                self._read_once(0.5)
            except TimeoutError:
                pass

        if self.eof:
            _, status = os.waitpid(self.pid, 0)
        else:
            waited, status = os.waitpid(self.pid, os.WNOHANG)
            if waited == 0:
                try:
                    os.kill(self.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                os.waitpid(self.pid, 0)
                try:
                    os.close(self.fd)
                except OSError:
                    pass
                raise RuntimeError("GDB did not exit after quit; transcript:\n" + self.transcript)

        drain_deadline = time.monotonic() + 2
        while not self.eof and time.monotonic() < drain_deadline:
            try:
                self._read_once(0.2)
            except TimeoutError:
                pass
        try:
            os.close(self.fd)
        except OSError:
            pass

        if not self.eof:
            raise RuntimeError("GDB exited but the PTY did not reach EOF; transcript:\n" + self.transcript)
        if os.WIFEXITED(status):
            exit_code = os.WEXITSTATUS(status)
            if exit_code != 0:
                raise RuntimeError(
                    "GDB exited with status %d; transcript:\n%s"
                    % (exit_code, self.transcript)
                )
        elif os.WIFSIGNALED(status):
            raise RuntimeError(
                "GDB was terminated by signal %d; transcript:\n%s"
                % (os.WTERMSIG(status), self.transcript)
            )

        text = self.transcript.replace("\r\n", "\n").replace("\r", "\n")
        return re.sub(r"\x1b\[[0-9;?]*[ -/]*[@-~]", "", text)


def history_load(binary):
    session = GdbPty(binary)
    session.expect([PROMPT])
    session.command("set debuginfod enabled off")
    session.command("show history filename")
    session.command("show history save")
    session.command("show commands")
    session.command("set history save on")
    session.command("set history size 20")
    session.command("set history remove-duplicates 0")
    session.command('printf "HISTORY_ALPHA\\n"')
    session.command('printf "HISTORY_BETA\\n"')
    session.command("set environment DEMO_HISTORY_VALUE history-demo-value")
    return session.finish()


def history_size(binary):
    session = GdbPty(binary)
    session.expect([PROMPT])
    session.command("set debuginfod enabled off")
    session.command("set history save on")
    session.command("set history size 3")
    session.command("set history remove-duplicates 0")
    for name in ("HIST_A", "HIST_B", "HIST_C", "HIST_D"):
        session.command('printf "%s\\n"' % name)
    return session.finish()


def logging_session(binary):
    log_path = os.environ["GDB019_LOG"]
    session = GdbPty(binary)
    session.expect([PROMPT])
    session.command("set debuginfod enabled off")
    session.command("set logging file " + log_path)
    session.command("set logging overwrite on")
    session.command("set logging redirect off")
    session.command("set logging enabled on")
    session.command('printf "PTY_LOGGED_OUTPUT\\n"')
    session.command("show logging")
    session.command("set logging enabled off")
    return session.finish()


def pagination(binary):
    session = GdbPty(binary)
    session.expect([PROMPT])
    session.command("set debuginfod enabled off")
    session.command("set confirm off")
    session.command("set pagination on")
    session.command("set height 6")
    session.command("break logging_observe")
    session.command("run")
    session.send("x/24gx page_data")
    found = session.expect([PAGER, PROMPT])
    if found == PAGER:
        session.transcript += "\nPAGER_DETECTED send=q\n"
        session.send("q")
        session.expect([PROMPT])
    else:
        session.transcript += "\nPAGER_NOT_DETECTED\n"
    session.command("show height")
    session.command("set pagination off")
    session.command("show pagination")
    session.command("x/8gx page_data")
    session.command("set height 0")
    session.command("show height")
    return session.finish()


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in {
        "history-load", "history-size", "pty-logging", "pagination"
    }:
        print(__doc__, file=sys.stderr)
        return 2
    mode, binary = sys.argv[1], sys.argv[2]
    if mode == "history-load":
        transcript = history_load(binary)
    elif mode == "history-size":
        transcript = history_size(binary)
    elif mode == "pty-logging":
        transcript = logging_session(binary)
    else:
        transcript = pagination(binary)
    sys.stdout.write(transcript)
    if not transcript.endswith("\n"):
        sys.stdout.write("\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
