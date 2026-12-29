#!/usr/bin/env python3
"""Correlate guest-visible config/MMIO reads with QEMU trace events (PB-010)."""
import re
import sys


def main():
    guest_log, trace_path = sys.argv[1], sys.argv[2]
    guest = open(guest_log, encoding="utf-8", errors="replace").read().splitlines()
    trace = open(trace_path, encoding="utf-8", errors="replace").read().splitlines()

    print("== guest-visible reads inside the trace window ==")
    for line in guest:
        if re.match(r"^(PB010_EDU_BDF|MCH_ID|MCH_PCIEXBAR|CFG_|PB010_GUEST|PB010_NEGATIVE)", line):
            print(line)
    for line in guest:
        if "PCI: Using configuration" in line or "PCI ECAM" in line:
            print("GUEST_KERNEL " + line.strip())

    cfg_all = [l for l in trace if l.startswith("pci_cfg_read ")]
    cfg_edu = [l for l in cfg_all if " edu " in l]
    cfg_mch = [l for l in cfg_all if " mch " in l]
    mmio = [l for l in trace if l.startswith("memory_region_ops_read ")]
    mmio_edu = [l for l in mmio if "name 'edu-mmio'" in l]
    mmio_conf = [l for l in mmio if "name 'pci-conf-data'" in l]
    mmio_ecam = [l for l in mmio if "name 'pcie-mmcfg-mmio'" in l]
    names = {}
    for l in mmio:
        m = re.search(r"name '([^']+)'", l)
        if m:
            names[m.group(1)] = names.get(m.group(1), 0) + 1

    print()
    print("== trace totals in window ==")
    print("trace_total_lines=%d" % len(trace))
    print("pci_cfg_read_total=%d pci_cfg_read_edu=%d pci_cfg_read_mch=%d"
          % (len(cfg_all), len(cfg_edu), len(cfg_mch)))
    print("memory_region_ops_read_total=%d by_name=%s" % (len(mmio), ",".join(
        "%s:%d" % (k, names[k]) for k in sorted(names, key=lambda n: -names[n]))))
    print("memory_region_ops_read_edu_mmio=%d pci_conf_data=%d pcie_mmcfg_mmio=%d"
          % (len(mmio_edu), len(mmio_conf), len(mmio_ecam)))

    print()
    print("== pci_cfg_read lines ==")
    for l in cfg_all:
        print(l)

    print()
    print("== memory_region_ops_read: name 'edu-mmio' ==")
    for l in mmio_edu:
        print(l)

    print()
    print("== memory_region_ops_read: name 'pci-conf-data' ==")
    for l in mmio_conf:
        print(l)


if __name__ == "__main__":
    main()
