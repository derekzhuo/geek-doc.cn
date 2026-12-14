#!/usr/bin/env python3
"""手工构造最小 ELF32 头部样本（只含 ELF 头，52 字节）。

构造样本，仅用于静态字节解读，从未在任何机器上执行。
先在小端（EI_DATA=1, EM_386）版本上验证 readelf 能正确解析头字段，
再翻转 EI_DATA=2 生成大端（EM_MIPS=8）版本，用于对照端序对多字节字段的影响。

文件没有任何程序头、节头与代码，e_phoff/e_shoff 均为 0，
任何加载器都无法也不会执行它，只能被 readelf、xxd 等工具静态读取。
"""
import struct
import sys

ELF_MAGIC = b"\x7fELF"
ELFCLASS32 = 1
EV_CURRENT = 1
ET_REL = 1
EHDR32_SIZE = 52


def build_elf32_header(ei_data: int, e_machine: int) -> bytes:
    # e_ident：16 字节，magic + class + data + version + osabi(0) + abiversion(0) + 7 字节保留 0
    e_ident = ELF_MAGIC + bytes([
        ELFCLASS32,   # EI_CLASS
        ei_data,      # EI_DATA：1=小端 LSB，2=大端 MSB
        EV_CURRENT,   # EI_VERSION
        0,            # EI_OSABI：ELFOSABI_NONE / System V
        0,            # EI_ABIVERSION
    ]) + b"\x00" * 7   # EI_PAD 保留字节
    assert len(e_ident) == 16

    endian = "<" if ei_data == 1 else ">"
    # ELF32 头部其余字段：type, machine, version, entry, phoff, shoff,
    # flags, ehsize, phentsize, phnum, shentsize, shnum, shstrndx
    fields = struct.pack(
        endian + "HHIIIIIHHHHHH",
        ET_REL,        # e_type：可重定位目标
        e_machine,     # e_machine
        EV_CURRENT,    # e_version
        0,             # e_entry
        0,             # e_phoff：无程序头
        0,             # e_shoff：无节头
        0,             # e_flags
        EHDR32_SIZE,   # e_ehsize
        0, 0,          # e_phentsize / e_phnum
        0, 0, 0,       # e_shentsize / e_shnum / e_shstrndx
    )
    header = e_ident + fields
    assert len(header) == EHDR32_SIZE
    return header


def main() -> None:
    if len(sys.argv) != 3:
        sys.exit("usage: gen_elf_ident_sample.py <le|be> <output>")
    mode, out = sys.argv[1], sys.argv[2]
    if mode == "le":
        data = build_elf32_header(ei_data=1, e_machine=3)   # EM_386
    elif mode == "be":
        data = build_elf32_header(ei_data=2, e_machine=8)   # EM_MIPS（老 MIPS 编号）
    else:
        sys.exit("mode must be le or be")
    with open(out, "wb") as f:
        f.write(data)
    print(f"wrote {out}: {len(data)} bytes, {mode}-endian, constructed static-only sample")


if __name__ == "__main__":
    main()
