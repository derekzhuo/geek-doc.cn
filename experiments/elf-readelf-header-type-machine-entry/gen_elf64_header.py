#!/usr/bin/env python3
"""手工构造最小 ELF64 头部样本（只含 64 字节 ELF 头，无程序头、无节头、无代码）。

构造样本，仅用于 readelf/od 的静态字段解读，从未在任何架构上执行：
文件里 e_phoff/e_shoff 均为 0，没有任何可加载段，加载器不可能也不会运行它。

用途：本机工具链只有 x86-64 交叉编译器缺失，无法产出 AArch64/RISC-V 的真实
目标文件，用本生成器按 ELF64 规范逐字节拼出头部，再交给 readelf 验证字段编码。
另用它构造 ET_CORE 头样本（容器内拿不到真实 core 转储时的对照物），以及带任意
e_entry 值的 ET_EXEC 头样本，用来观察入口地址在原始字节中的位置。

用法：
  gen_elf64_header.py <type> <machine> <entry-hex> <le|be> <output>
    type    : rel | exec | dyn | core，或 0..65535 的数字
    machine : x86_64 | aarch64 | riscv，或数字编号（如 183）
    entry   : 0x 开头的 8 字节入口地址，无入口语义时填 0x0
"""
import struct
import sys

ELF_MAGIC = b"\x7fELF"
ELFCLASS64 = 2
EV_CURRENT = 1
EHDR64_SIZE = 64

TYPE_BY_NAME = {
    "rel": 1,    # ET_REL  可重定位目标
    "exec": 2,   # ET_EXEC 传统固定加载地址可执行
    "dyn": 3,    # ET_DYN  PIE 可执行 / 共享库共用此类型
    "core": 4,   # ET_CORE 核心转储
}

# 常见 e_machine 编号（System V gABI 分配表的子集）
MACHINE_BY_NAME = {
    "x86_64": 62,    # EM_X86_64
    "aarch64": 183,  # EM_AARCH64
    "riscv": 243,    # EM_RISCV
}


def parse_number(token: str, table: dict, label: str) -> int:
    if token in table:
        return table[token]
    try:
        value = int(token, 0)
    except ValueError:
        sys.exit(f"unknown {label}: {token}")
    if not 0 <= value <= 0xFFFF:
        sys.exit(f"{label} out of 16-bit range: {value}")
    return value


def build_elf64_header(e_type: int, e_machine: int, e_entry: int, ei_data: int) -> bytes:
    # e_ident：16 字节，布局与 ER001 篇逐字节相同
    e_ident = ELF_MAGIC + bytes([
        ELFCLASS64,   # EI_CLASS：64 位模型
        ei_data,      # EI_DATA：1=小端 LSB，2=大端 MSB
        EV_CURRENT,   # EI_VERSION
        0,            # EI_OSABI：ELFOSABI_NONE / System V
        0,            # EI_ABIVERSION
    ]) + b"\x00" * 7   # EI_PAD 保留字节
    assert len(e_ident) == 16

    endian = "<" if ei_data == 1 else ">"
    # ELF64 头部偏移 16 之后的 13 个字段，共 48 字节：
    # e_type(H) e_machine(H) e_version(I) e_entry(Q) e_phoff(Q) e_shoff(Q)
    # e_flags(I) e_ehsize(H) e_phentsize(H) e_phnum(H)
    # e_shentsize(H) e_shnum(H) e_shstrndx(H)
    fields = struct.pack(
        endian + "HHIQQQIHHHHHH",
        e_type,
        e_machine,
        EV_CURRENT,
        e_entry,
        0,             # e_phoff：无程序头
        0,             # e_shoff：无节头
        0,             # e_flags
        EHDR64_SIZE,    # e_ehsize
        0, 0,          # e_phentsize / e_phnum
        0, 0, 0,       # e_shentsize / e_shnum / e_shstrndx
    )
    header = e_ident + fields
    assert len(header) == EHDR64_SIZE
    return header


def main() -> None:
    if len(sys.argv) != 6:
        sys.exit("usage: gen_elf64_header.py <type> <machine> <entry-hex> <le|be> <output>")
    type_token, machine_token, entry_token, endian_token, out = sys.argv[1:6]
    e_type = parse_number(type_token, TYPE_BY_NAME, "type")
    e_machine = parse_number(machine_token, MACHINE_BY_NAME, "machine")
    e_entry = int(entry_token, 16)
    if not 0 <= e_entry <= 0xFFFFFFFFFFFFFFFF:
        sys.exit("entry out of 64-bit range")
    if endian_token == "le":
        ei_data = 1
    elif endian_token == "be":
        ei_data = 2
    else:
        sys.exit("endian must be le or be")

    data = build_elf64_header(e_type, e_machine, e_entry, ei_data)
    with open(out, "wb") as f:
        f.write(data)
    print(
        f"wrote {out}: {len(data)} bytes, constructed static-only sample "
        f"(e_type={e_type}, e_machine={e_machine}, e_entry=0x{e_entry:x}, "
        f"{'little' if ei_data == 1 else 'big'}-endian, never executed)"
    )


if __name__ == "__main__":
    main()
