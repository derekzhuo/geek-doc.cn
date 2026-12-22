#!/usr/bin/env python3
"""Inject power cuts at OTA stage boundaries and restart QEMU after each cut.

Every restart creates a new qemu-system-arm process. The firmware persists a
modeled SPI-flash image (two metadata records and two slots) through the
semihosting file storage.bin in the scenario working directory.
"""

import argparse
import json
import os
from pathlib import Path
import queue
import re
import shutil
import subprocess
import sys
import threading
import time

STAGES = ["DOWNLOAD_META", "ERASE", "WRITE_2", "VERIFY", "SWITCH"]
POST_SWITCH = {"first-boot", "unconfirmed-twice", "confirmed"}

EXPECTED_CHAIN = {
    "download-meta": ["A"],
    "erase": ["A"],
    "write-128": ["A"],
    "verify": ["A"],
    "switch": ["B"],
    "torn-meta": ["A"],
    "first-boot": ["B", "B"],
    "unconfirmed-twice": ["B", "B", "A"],
    "confirmed": ["B", "B"],
}


class QemuSession:
    def __init__(self, qemu: str, elf: str, workdir: Path, boot_no: int):
        rel_elf = os.path.relpath(elf, workdir)
        self.command = [
            qemu,
            "-M",
            "lm3s6965evb",
            "-nographic",
            "-semihosting-config",
            "enable=on,target=native",
            "-kernel",
            rel_elf,
        ]
        self.workdir = workdir
        self.boot_no = boot_no
        self.lines = []
        self.events = queue.Queue()
        self.proc = subprocess.Popen(
            self.command,
            cwd=workdir,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
            errors="replace",
        )
        self.reader = threading.Thread(target=self._read_output, daemon=True)
        self.reader.start()

    def _read_output(self):
        assert self.proc.stdout is not None
        for raw in self.proc.stdout:
            line = raw.rstrip("\r\n")
            self.lines.append(line)
            self.events.put(line)

    def wait_for(self, predicate, timeout=12.0, label=""):
        deadline = time.monotonic() + timeout
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                tail = "\n".join(self.lines[-25:])
                raise RuntimeError(
                    f"timeout waiting for {label or predicate}; last output:\n{tail}"
                )
            try:
                line = self.events.get(timeout=remaining)
            except queue.Empty:
                continue
            if predicate(line):
                return line

    def send(self, char: str):
        assert self.proc.stdin is not None
        self.proc.stdin.write(char)
        self.proc.stdin.flush()

    def kill(self):
        if self.proc.poll() is None:
            self.proc.kill()
        try:
            self.proc.wait(timeout=3)
        except subprocess.TimeoutExpired:
            self.proc.terminate()
            self.proc.wait(timeout=3)
        self.reader.join(timeout=2)


def last_line(lines, prefix):
    matches = [line for line in lines if line.startswith(prefix)]
    return matches[-1] if matches else ""


def parse_kv(line: str, key: str, default=""):
    match = re.search(rf"(?:^|\s){re.escape(key)}=([^\s]+)", line)
    return match.group(1) if match else default


def parse_observation(session: QemuSession) -> dict:
    lines = list(session.lines)
    app = last_line(lines, "APP_RUNNING ")
    decision = last_line(lines, "BOOT_DECISION ")
    meta = last_line(lines, "META_SELECT ")
    slot_b = last_line(lines, "SLOT_META slot=B ")
    verify_b = last_line(lines, "VERIFY slot=B ")
    rollback = last_line(lines, "ROLLBACK start ")
    rollback_done = last_line(lines, "ROLLBACK_DONE ")
    pending_attempts = last_line(lines, "PENDING_ATTEMPTS ")
    pending_try = last_line(lines, "PENDING_TRY ")

    slot = parse_kv(app, "slot") or parse_kv(decision, "slot")
    if "from=B" in rollback_done and "failed_state=INVALID" in rollback_done:
        slot_b_state = "INVALID"
    else:
        slot_b_state = parse_kv(slot_b, "state")
    return {
        "slot": slot,
        "app_version": parse_kv(app, "version"),
        "app_build": parse_kv(app, "build"),
        "reason": parse_kv(decision, "reason"),
        "attempts": parse_kv(decision, "attempts"),
        "meta_seq": parse_kv(meta, "seq"),
        "meta_source": parse_kv(meta, "source"),
        "b_state": slot_b_state,
        "b_version": parse_kv(slot_b, "version"),
        "b_verify_result": parse_kv(verify_b, "result"),
        "b_verify_calc_crc": parse_kv(verify_b, "calc_crc"),
        "rollback_reason": parse_kv(rollback, "reason"),
        "rollback_attempts": parse_kv(rollback, "attempts"),
        "rollback_done": rollback_done,
        "pending_attempts_line": pending_attempts,
        "pending_try_line": pending_try,
        "bad_meta_records": [
            line
            for line in lines
            if line.startswith("META_RECORD ") and line.endswith("crc=BAD")
        ],
        "decision_line": decision,
        "app_line": app,
    }


def observe_boot(session: QemuSession) -> dict:
    session.wait_for(
        lambda line: line.startswith("APP_RUNNING "), label="APP_RUNNING"
    )
    session.wait_for(
        lambda line: line.startswith("AWAIT_COMMAND ")
        or line.startswith("AWAIT_CONFIRM "),
        label="command prompt",
    )
    return parse_observation(session)


def stage_written(line: str) -> int:
    value = parse_kv(line, "written", "0")
    try:
        return int(value)
    except ValueError:
        return 0


def run_scenario(
    name: str,
    target: str,
    qemu: str,
    elf: Path,
    package: Path,
    build_root: Path,
    scenario_dir: Path,
) -> dict:
    workdir = build_root / name
    if workdir.exists():
        shutil.rmtree(workdir)
    workdir.mkdir(parents=True)
    shutil.copyfile(package, workdir / "ota-v2.bin")

    records = [f"===== SCENARIO {name} target={target} ====="]
    boots = []
    cut = {"stage": target, "written": 0}
    boot_no = 0

    def start_boot():
        nonlocal boot_no
        boot_no += 1
        session = QemuSession(qemu, str(elf), workdir, boot_no)
        records.append(
            f"[host] boot{boot_no} new process pid={session.proc.pid}: "
            f"{' '.join(session.command)}"
        )
        return session

    def finish_session(session, annotation):
        records.append(f"[host] {annotation}")
        records.extend(session.lines)
        session.kill()

    session = start_boot()
    try:
        session.wait_for(
            lambda line: line.startswith("AWAIT_COMMAND slot=A"),
            label="initial A prompt",
        )
        session.send("u")

        if name not in POST_SWITCH:
            for stage in STAGES:
                stage_line = session.wait_for(
                    lambda line, s=stage: line.startswith(f"STAGE:{s} "),
                    label=f"STAGE:{stage}",
                )
                session.wait_for(
                    lambda line, s=stage: line == f"STAGE_WAIT stage={s}",
                    label=f"STAGE_WAIT {stage}",
                )
                cut["written"] = stage_written(stage_line)
                if stage == target or (name == "torn-meta" and stage == "SWITCH"):
                    cut["stage"] = stage
                    finish_session(
                        session,
                        f"POWER_CUT after {stage}, written={cut['written']}, SIGKILL qemu",
                    )
                    break
                session.send("c")
            else:
                raise RuntimeError(f"target {target} was not reached")
        else:
            for stage in STAGES:
                stage_line = session.wait_for(
                    lambda line, s=stage: line.startswith(f"STAGE:{s} "),
                    label=f"STAGE:{stage}",
                )
                session.wait_for(
                    lambda line, s=stage: line == f"STAGE_WAIT stage={s}",
                    label=f"STAGE_WAIT {stage}",
                )
                if stage == "SWITCH":
                    cut["stage"] = "SWITCH"
                    cut["written"] = stage_written(stage_line)
                    finish_session(
                        session,
                        "POWER_CUT after SWITCH to reach first B boot, SIGKILL qemu",
                    )
                    break
                session.send("c")

        if name == "torn-meta":
            commit_line = last_line(session.lines, "META_COMMIT ")
            seq = int(parse_kv(commit_line, "seq"))
            index = (seq - 1) & 1
            record_offset = 0x000 if index == 0 else 0x100
            storage_path = workdir / "storage.bin"
            with storage_path.open("r+b") as storage:
                storage.seek(record_offset + 88)
                original = storage.read(1)[0]
                storage.seek(record_offset + 88)
                storage.write(bytes([original ^ 0xFF]))
            cut["stage"] = "TORN_META"
            records.append(
                f"[host] EMULATE_TORN_META seq={seq} index={index} "
                f"crc_offset=0x{record_offset + 88:x} flip=0x{original:02x}->"
                f"0x{original ^ 0xFF:02x}"
            )

        session = start_boot()
        obs = observe_boot(session)
        boots.append(obs)

        if name in POST_SWITCH:
            if name == "first-boot":
                cut["stage"] = "FIRST_BOOT"
                finish_session(
                    session,
                    "POWER_CUT at B first boot before confirmation, SIGKILL qemu",
                )
                session = start_boot()
                obs = observe_boot(session)
                boots.append(obs)
                finish_session(session, "observation complete, SIGKILL qemu")

            elif name == "unconfirmed-twice":
                cut["stage"] = "FIRST_BOOT_UNCONFIRMED"
                finish_session(
                    session,
                    "POWER_CUT at B first boot before confirmation, SIGKILL qemu",
                )
                session = start_boot()
                obs = observe_boot(session)
                boots.append(obs)
                cut["stage"] = "SECOND_BOOT_UNCONFIRMED"
                finish_session(
                    session,
                    "POWER_CUT at B second boot before confirmation, SIGKILL qemu",
                )
                session = start_boot()
                obs = observe_boot(session)
                boots.append(obs)
                finish_session(session, "observation complete, SIGKILL qemu")

            elif name == "confirmed":
                session.send("c")
                session.wait_for(
                    lambda line: line.startswith("STAGE:CONFIRMED "),
                    label="STAGE:CONFIRMED",
                )
                cut["stage"] = "CONFIRMED"
                cut["written"] = 256
                finish_session(
                    session,
                    "POWER_CUT after B confirmation, SIGKILL qemu",
                )
                session = start_boot()
                obs = observe_boot(session)
                boots.append(obs)
                finish_session(session, "observation complete, SIGKILL qemu")
        else:
            finish_session(session, "observation complete, SIGKILL qemu")

    finally:
        if session.proc.poll() is None:
            session.kill()

    chain = [item["slot"] for item in boots]
    expected = EXPECTED_CHAIN[name]
    if chain != expected:
        raise AssertionError(f"{name}: boot chain {chain} != expected {expected}")

    if name in {"download-meta", "erase", "write-128"}:
        if boots[0]["reason"] != "active-confirmed" or boots[0]["b_state"] != "WRITING":
            raise AssertionError(f"{name}: unexpected A boot metadata {boots[0]}")
    if name == "verify":
        if boots[0]["reason"] != "active-confirmed":
            raise AssertionError(f"{name}: B should remain inactive")
        if boots[0]["b_state"] != "READY" or boots[0]["b_verify_result"] != "OK":
            raise AssertionError(f"{name}: verified B not observed as READY/OK")
    if name == "switch":
        if boots[0]["reason"] != "pending-new-image" or boots[0]["attempts"] != "1":
            raise AssertionError(f"{name}: B pending attempt 1 not observed")
    if name == "torn-meta":
        if boots[0]["reason"] != "active-confirmed" or boots[0]["meta_seq"] != "3":
            raise AssertionError(f"{name}: previous metadata generation not selected")
        if not any("index=1 crc=BAD" in line for line in boots[0]["bad_meta_records"]):
            raise AssertionError(f"{name}: torn record was not reported as BAD")
        if boots[0]["b_state"] != "READY":
            raise AssertionError(f"{name}: previous READY state was not retained")
    if name == "first-boot":
        if boots[-1]["attempts"] != "2":
            raise AssertionError(f"{name}: B second attempt not observed")
    if name == "unconfirmed-twice":
        if boots[-1]["reason"] != "attempts-exhausted":
            raise AssertionError(f"{name}: attempts-exhausted rollback missing")
        if boots[-1]["rollback_attempts"] != "2":
            raise AssertionError(f"{name}: rollback attempts != 2")
    if name == "confirmed":
        if boots[-1]["reason"] != "active-confirmed" or boots[-1]["b_state"] != "CONFIRMED":
            raise AssertionError(f"{name}: confirmed B did not become active")

    result = {
        "name": name,
        "target": target,
        "cut": cut,
        "boot_chain": chain,
        "boots": boots,
        "status": "PASS",
    }
    scenario_dir.mkdir(parents=True, exist_ok=True)
    (scenario_dir / f"{name}.log").write_text(
        "\n".join(records) + "\n", encoding="utf-8"
    )
    return result


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--qemu", default=os.environ.get("QEMU_BIN", "qemu-system-arm"))
    parser.add_argument("--elf", required=True)
    parser.add_argument("--package", required=True)
    parser.add_argument("--results", default="results")
    args = parser.parse_args()

    elf = Path(args.elf).resolve()
    package = Path(args.package).resolve()
    results = Path(args.results)
    scenario_dir = results / "scenarios"
    build_root = Path("build/runs").resolve()
    scenario_dir.mkdir(parents=True, exist_ok=True)
    build_root.mkdir(parents=True, exist_ok=True)

    scenarios = [
        ("download-meta", "DOWNLOAD_META"),
        ("erase", "ERASE"),
        ("write-128", "WRITE_2"),
        ("verify", "VERIFY"),
        ("switch", "SWITCH"),
        ("torn-meta", "TORN_META"),
        ("first-boot", "FIRST_BOOT"),
        ("unconfirmed-twice", "UNCONFIRMED_TWICE"),
        ("confirmed", "CONFIRMED"),
    ]

    all_results = []
    for name, target in scenarios:
        print(f"\n===== SCENARIO {name} cut={target} =====", flush=True)
        result = run_scenario(
            name, target, args.qemu, elf, package, build_root, scenario_dir
        )
        all_results.append(result)
        for index, boot in enumerate(result["boots"], 1):
            print(
                f"BOOT[{index}] slot={boot['slot']} reason={boot['reason']} "
                f"attempts={boot['attempts']} b_state={boot['b_state']} "
                f"b_verify={boot['b_verify_result']} "
                f"rollback={boot['rollback_reason'] or '-'} "
                f"rollback_attempts={boot['rollback_attempts'] or '-'}",
                flush=True,
            )
        print(
            f"SCENARIO_RESULT {name} cut={result['cut']['stage']} "
            f"written={result['cut']['written']} chain={'->'.join(result['boot_chain'])} "
            f"status=PASS",
            flush=True,
        )

    summary = {
        "machine": "lm3s6965evb",
        "storage": "semihosting file storage.bin; dual metadata records at 0x0/0x100; "
        "slots A=0x400, B=0x1400; slot size 0x800; image length 256",
        "max_attempts": 2,
        "scenarios": all_results,
    }
    (results / "summary.json").write_text(
        json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8"
    )

    lines = [
        "scenario,cut_stage,b_written,boot_chain,final_reason,selected_attempts,"
        "b_final_state,b_verify,rollback_reason,rollback_attempts",
    ]
    for item in all_results:
        final = item["boots"][-1]
        lines.append(
            ",".join(
                [
                    item["name"],
                    item["cut"]["stage"],
                    str(item["cut"]["written"]),
                    "->".join(item["boot_chain"]),
                    final["reason"],
                    final["attempts"],
                    final["b_state"],
                    final["b_verify_result"] or "-",
                    final["rollback_reason"] or "-",
                    final["rollback_attempts"] or "-",
                ]
            )
        )
    (results / "summary.csv").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print("\n===== POWER-CUT SUMMARY =====")
    print("\n".join(lines))
    print("\nALL_SCENARIOS_PASS")

    shutil.rmtree(build_root, ignore_errors=True)
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Exception as exc:
        print(f"HARNESS_FAIL {type(exc).__name__}: {exc}", file=sys.stderr, flush=True)
        raise
