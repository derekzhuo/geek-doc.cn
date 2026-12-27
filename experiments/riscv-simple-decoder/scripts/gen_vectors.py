#!/usr/bin/env python3
"""gen_vectors.py — RV64I 子集译码器独立参考模型与测试向量生成。

独立性说明：
  - 本脚本按 RISC-V 非特权规范（RV64I v2.1）的编码表与立即数重排规则重新书写
    译码逻辑，不复制 Verilog RTL 的 if/case 结构（这里用表驱动 + 编码函数）；
  - 输出为「instr 8 位十六进制 + 期望打包向量 32 位十六进制（低 100 位有效）」；
  - Verilog TB 只负责读向量、驱动 DUT、按位对拍，不内置任何期望逻辑。

打包位段（MSB → LSB，共 100 位）：
  illegal(1) reg_we(1) alu_src_imm(1) alu_op(4) alu_w32(1) mem_read(1) mem_write(1)
  mem_size(2) mem_unsigned(1) branch(1) branch_unsigned(1) jal(1) jalr(1) sys(1)
  use_rs1(1) use_rs2(1) use_pc(1) rs1(5) rs2(5) rd(5) imm(64)
"""
import random
import sys
from pathlib import Path

# ---------------------------------------------------------------- 编码常量
OP_LUI, OP_AUIPC, OP_JAL, OP_JALR = 0x37, 0x17, 0x6F, 0x67
OP_BRANCH, OP_LOAD, OP_STORE = 0x63, 0x03, 0x23
OP_IMM, OP_IMM32, OP_REG, OP_REG32, OP_SYSTEM = 0x13, 0x1B, 0x33, 0x3B, 0x73

ALU_ADD, ALU_SUB, ALU_SLT, ALU_SLTU = 0, 1, 2, 3
ALU_XOR, ALU_OR, ALU_AND = 4, 5, 6
ALU_SLL, ALU_SRL, ALU_SRA = 7, 8, 9

# 规范表：funct3 → ALU 操作（独立按规范填写）
OP_IMM_ALU = {0: ALU_ADD, 2: ALU_SLT, 3: ALU_SLTU, 4: ALU_XOR, 6: ALU_OR, 7: ALU_AND}
OP_REG_F7_0000000 = {0: ALU_ADD, 1: ALU_SLL, 2: ALU_SLT, 3: ALU_SLTU,
                     4: ALU_XOR, 5: ALU_SRL, 6: ALU_OR, 7: ALU_AND}
OP_REG_F7_0100000 = {0: ALU_SUB, 5: ALU_SRA}
OP_REG32_F7_0000000 = {0: ALU_ADD, 1: ALU_SLL, 5: ALU_SRL}
OP_REG32_F7_0100000 = {0: ALU_SUB, 5: ALU_SRA}


# ---------------------------------------------------------------- 编码函数
def enc_r(op, rd, f3, rs1, rs2, f7):
    return ((f7 & 0x7F) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) \
        | ((f3 & 7) << 12) | ((rd & 0x1F) << 7) | (op & 0x7F)


def enc_i(op, rd, f3, rs1, imm):
    return ((imm & 0xFFF) << 20) | ((rs1 & 0x1F) << 15) | ((f3 & 7) << 12) \
        | ((rd & 0x1F) << 7) | (op & 0x7F)


def enc_shift6(op, rd, f3, rs1, f6, shamt):
    """RV64 非 W 移位立即数：funct6 在 [31:26]，shamt[5:0] 在 [25:20]。"""
    return ((f6 & 0x3F) << 26) | ((shamt & 0x3F) << 20) | ((rs1 & 0x1F) << 15) \
        | ((f3 & 7) << 12) | ((rd & 0x1F) << 7) | (op & 0x7F)


def enc_shift_w(op, rd, f3, rs1, f7, shamt5):
    """W 移位立即数：funct7 在 [31:25]，shamt[4:0] 在 [24:20]。"""
    return ((f7 & 0x7F) << 25) | ((shamt5 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) \
        | ((f3 & 7) << 12) | ((rd & 0x1F) << 7) | (op & 0x7F)


def enc_s(op, f3, rs1, rs2, imm):
    imm &= 0xFFF
    return ((imm >> 5) << 25) | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) \
        | ((f3 & 7) << 12) | ((imm & 0x1F) << 7) | (op & 0x7F)


def enc_b(op, f3, rs1, rs2, imm):
    imm &= 0x1FFF
    return (((imm >> 12) & 1) << 31) | (((imm >> 5) & 0x3F) << 25) \
        | ((rs2 & 0x1F) << 20) | ((rs1 & 0x1F) << 15) | ((f3 & 7) << 12) \
        | (((imm >> 1) & 0xF) << 8) | (((imm >> 11) & 1) << 7) | (op & 0x7F)


def enc_u(op, rd, imm20):
    return ((imm20 & 0xFFFFF) << 12) | ((rd & 0x1F) << 7) | (op & 0x7F)


def enc_j(op, rd, imm):
    imm &= 0x1FFFFF
    return (((imm >> 20) & 1) << 31) | (((imm >> 1) & 0x3FF) << 21) \
        | (((imm >> 11) & 1) << 20) | (((imm >> 12) & 0xFF) << 12) \
        | ((rd & 0x1F) << 7) | (op & 0x7F)


# ---------------------------------------------------------------- 立即数还原
def sext(v, bits):
    v &= (1 << bits) - 1
    if v & (1 << (bits - 1)):
        v -= 1 << bits
    return v & 0xFFFFFFFFFFFFFFFF


def imm_i(instr):
    return sext(instr >> 20, 12)


def imm_s(instr):
    v = (((instr >> 25) & 0x7F) << 5) | ((instr >> 7) & 0x1F)
    return sext(v, 12)


def imm_b(instr):
    v = (((instr >> 31) & 1) << 12) | (((instr >> 7) & 1) << 11) \
        | (((instr >> 25) & 0x3F) << 5) | (((instr >> 8) & 0xF) << 1)
    return sext(v, 13)


def imm_u(instr):
    return sext(((instr >> 12) & 0xFFFFF) << 12, 32)


def imm_j(instr):
    v = (((instr >> 31) & 1) << 20) | (((instr >> 12) & 0xFF) << 12) \
        | (((instr >> 20) & 1) << 11) | (((instr >> 21) & 0x3FF) << 1)
    return sext(v, 21)


# ---------------------------------------------------------------- 参考译码器
def _illegal(rs1, rs2, rd):
    return dict(illegal=1, reg_we=0, alu_src_imm=0, alu_op=ALU_ADD, alu_w32=0,
                mem_read=0, mem_write=0, mem_size=0, mem_unsigned=0,
                branch=0, branch_unsigned=0, jal=0, jalr=0, sys=0,
                use_rs1=0, use_rs2=0, use_pc=0, rs1=rs1, rs2=rs2, rd=rd, imm=0)


def decode(instr):
    instr &= 0xFFFFFFFF
    op = instr & 0x7F
    rd = (instr >> 7) & 0x1F
    f3 = (instr >> 12) & 7
    rs1 = (instr >> 15) & 0x1F
    rs2 = (instr >> 20) & 0x1F
    f7 = (instr >> 25) & 0x7F
    f6 = (instr >> 26) & 0x3F

    r = dict(illegal=0, reg_we=0, alu_src_imm=0, alu_op=ALU_ADD, alu_w32=0,
             mem_read=0, mem_write=0, mem_size=0, mem_unsigned=0,
             branch=0, branch_unsigned=0, jal=0, jalr=0, sys=0,
             use_rs1=0, use_rs2=0, use_pc=0, rs1=rs1, rs2=rs2, rd=rd, imm=0)

    if op == OP_LUI:
        r.update(reg_we=1, alu_src_imm=1, alu_op=ALU_ADD, imm=imm_u(instr))
    elif op == OP_AUIPC:
        r.update(reg_we=1, use_pc=1, alu_src_imm=1, alu_op=ALU_ADD, imm=imm_u(instr))
    elif op == OP_JAL:
        r.update(reg_we=1, use_pc=1, alu_src_imm=1, alu_op=ALU_ADD, imm=imm_j(instr), jal=1)
    elif op == OP_JALR:
        if f3 != 0:
            return _illegal(rs1, rs2, rd)
        r.update(reg_we=1, use_rs1=1, alu_src_imm=1, alu_op=ALU_ADD, imm=imm_i(instr), jalr=1)
    elif op == OP_BRANCH:
        if f3 in (2, 3):
            return _illegal(rs1, rs2, rd)
        r.update(use_rs1=1, use_rs2=1, alu_op=ALU_SUB, imm=imm_b(instr), branch=1,
                 branch_unsigned=1 if f3 in (6, 7) else 0)
    elif op == OP_LOAD:
        if f3 == 7:
            return _illegal(rs1, rs2, rd)
        r.update(reg_we=1, use_rs1=1, alu_src_imm=1, alu_op=ALU_ADD, imm=imm_i(instr),
                 mem_read=1, mem_size=f3 & 3, mem_unsigned=(f3 >> 2) & 1)
    elif op == OP_STORE:
        if f3 >= 4:
            return _illegal(rs1, rs2, rd)
        r.update(use_rs1=1, use_rs2=1, alu_src_imm=1, alu_op=ALU_ADD, imm=imm_s(instr),
                 mem_write=1, mem_size=f3 & 3)
    elif op == OP_IMM:
        if f3 in OP_IMM_ALU:
            alu = OP_IMM_ALU[f3]
        elif f3 == 1:                      # SLLI：funct6 必须 000000
            if f6 != 0:
                return _illegal(rs1, rs2, rd)
            alu = ALU_SLL
        elif f3 == 5:                      # SRLI / SRAI：funct6 000000 或 010000
            if f6 == 0:
                alu = ALU_SRL
            elif f6 == 0x10:
                alu = ALU_SRA
            else:
                return _illegal(rs1, rs2, rd)
        else:
            return _illegal(rs1, rs2, rd)
        r.update(reg_we=1, use_rs1=1, alu_src_imm=1, alu_op=alu, imm=imm_i(instr))
    elif op == OP_IMM32:
        if f3 == 0:                        # ADDIW：bits 31:20 是 imm，无 funct7 约束
            alu = ALU_ADD
        elif f3 == 1 and f7 == 0x00:       # SLLIW
            alu = ALU_SLL
        elif f3 == 5 and f7 == 0x00:       # SRLIW
            alu = ALU_SRL
        elif f3 == 5 and f7 == 0x20:       # SRAIW
            alu = ALU_SRA
        else:
            return _illegal(rs1, rs2, rd)
        r.update(reg_we=1, use_rs1=1, alu_src_imm=1, alu_w32=1, alu_op=alu, imm=imm_i(instr))
    elif op == OP_REG:
        if f7 == 0x00:
            alu = OP_REG_F7_0000000[f3]
        elif f7 == 0x20 and f3 in OP_REG_F7_0100000:
            alu = OP_REG_F7_0100000[f3]
        else:
            return _illegal(rs1, rs2, rd)
        r.update(reg_we=1, use_rs1=1, use_rs2=1, alu_src_imm=0, alu_op=alu)
    elif op == OP_REG32:
        if f7 == 0x00 and f3 in OP_REG32_F7_0000000:
            alu = OP_REG32_F7_0000000[f3]
        elif f7 == 0x20 and f3 in OP_REG32_F7_0100000:
            alu = OP_REG32_F7_0100000[f3]
        else:
            return _illegal(rs1, rs2, rd)
        r.update(reg_we=1, use_rs1=1, use_rs2=1, alu_src_imm=0, alu_w32=1, alu_op=alu)
    elif op == OP_SYSTEM:
        imm12 = (instr >> 20) & 0xFFF
        if f3 == 0 and rd == 0 and rs1 == 0 and imm12 in (0x000, 0x001):
            r.update(sys=1)
        else:
            return _illegal(rs1, rs2, rd)
    else:
        return _illegal(rs1, rs2, rd)
    return r


# ---------------------------------------------------------------- 打包
PACK_FIELDS = [
    ("illegal", 1), ("reg_we", 1), ("alu_src_imm", 1), ("alu_op", 4), ("alu_w32", 1),
    ("mem_read", 1), ("mem_write", 1), ("mem_size", 2), ("mem_unsigned", 1),
    ("branch", 1), ("branch_unsigned", 1), ("jal", 1), ("jalr", 1), ("sys", 1),
    ("use_rs1", 1), ("use_rs2", 1), ("use_pc", 1), ("rs1", 5), ("rs2", 5), ("rd", 5),
    ("imm", 64),
]
assert sum(w for _, w in PACK_FIELDS) == 100


def pack(r):
    v = 0
    for k, w in PACK_FIELDS:
        v = (v << w) | (r[k] & ((1 << w) - 1))
    return v


# ---------------------------------------------------------------- 向量集合
def build_legal_directed():
    """每类指令的定向合法向量，覆盖 x0/x31、立即数极值、移位边界。"""
    v = []
    add = lambda tag, instr: v.append((tag, instr, 0))

    for rd in (0, 1, 31):
        for imm20 in (0x00000, 0x80000, 0xFFFFF, 0x12345):
            add("lui", enc_u(OP_LUI, rd, imm20))
            add("auipc", enc_u(OP_AUIPC, rd, imm20))

    for tag, f3 in (("addi", 0), ("slti", 2), ("sltiu", 3), ("xori", 4), ("ori", 6), ("andi", 7)):
        for imm in (-2048, -1, 0, 1, 2047, 0x555, -0x556):
            for rd, rs1 in ((1, 2), (0, 1), (31, 0)):
                add(tag, enc_i(OP_IMM, rd, f3, rs1, imm))

    for tag, f3, f6 in (("slli", 1, 0x00), ("srli", 5, 0x00), ("srai", 5, 0x10)):
        for sh in (0, 1, 31, 32, 63):
            for rd, rs1 in ((3, 4), (0, 5), (31, 31)):
                add(tag, enc_shift6(OP_IMM, rd, f3, rs1, f6, sh))

    for imm in (-2048, -1, 0, 1, 2047, -0x123):
        for rd, rs1 in ((1, 2), (0, 0), (31, 30)):
            add("addiw", enc_i(OP_IMM32, rd, 0, rs1, imm))

    for tag, f3, f7 in (("slliw", 1, 0x00), ("srliw", 5, 0x00), ("sraiw", 5, 0x20)):
        for sh in (0, 1, 15, 31):
            for rd, rs1 in ((3, 4), (0, 5), (31, 31)):
                add(tag, enc_shift_w(OP_IMM32, rd, f3, rs1, f7, sh))

    op_reg = [("add", 0, 0x00), ("sll", 1, 0x00), ("slt", 2, 0x00), ("sltu", 3, 0x00),
              ("xor", 4, 0x00), ("srl", 5, 0x00), ("or", 6, 0x00), ("and", 7, 0x00),
              ("sub", 0, 0x20), ("sra", 5, 0x20)]
    for tag, f3, f7 in op_reg:
        for rd, rs1, rs2 in ((1, 2, 3), (0, 31, 31), (31, 0, 0)):
            add(tag, enc_r(OP_REG, rd, f3, rs1, rs2, f7))

    op_reg32 = [("addw", 0, 0x00), ("sllw", 1, 0x00), ("srlw", 5, 0x00),
                ("subw", 0, 0x20), ("sraw", 5, 0x20)]
    for tag, f3, f7 in op_reg32:
        for rd, rs1, rs2 in ((1, 2, 3), (0, 31, 31), (31, 0, 0)):
            add(tag, enc_r(OP_REG32, rd, f3, rs1, rs2, f7))

    for tag, f3 in (("lb", 0), ("lh", 1), ("lw", 2), ("ld", 3),
                    ("lbu", 4), ("lhu", 5), ("lwu", 6)):
        for imm in (-2048, -1, 0, 1, 2047, 4):
            for rd, rs1 in ((1, 2), (0, 0), (31, 31)):
                add(tag, enc_i(OP_LOAD, rd, f3, rs1, imm))

    for tag, f3 in (("sb", 0), ("sh", 1), ("sw", 2), ("sd", 3)):
        for imm in (-2048, -1, 0, 1, 2047, 4):
            for rs1, rs2 in ((2, 3), (0, 0), (31, 31)):
                add(tag, enc_s(OP_STORE, f3, rs1, rs2, imm))

    for tag, f3 in (("beq", 0), ("bne", 1), ("blt", 4), ("bge", 5), ("bltu", 6), ("bgeu", 7)):
        for off in (-4096, -2, 0, 2, 2046, 4094):
            for rs1, rs2 in ((1, 2), (0, 0), (31, 31)):
                add(tag, enc_b(OP_BRANCH, f3, rs1, rs2, off))

    for off in (-1048576, -2, 0, 2, 1048574):
        for rd, rs1 in ((1, 2), (0, 0), (31, 31)):
            add("jal", enc_j(OP_JAL, rd, off))
    for imm in (-2048, 0, 2047):
        for rd, rs1 in ((1, 2), (0, 0), (31, 31)):
            add("jalr", enc_i(OP_JALR, rd, 0, rs1, imm))

    add("ecall", 0x00000073)
    add("ebreak", 0x00100073)
    return v


def build_illegal_directed():
    """定向非法组合：保留 opcode、非法 funct3/funct7、CSR 与保留 SYSTEM 编码。"""
    v = []
    add = lambda tag, instr: v.append((tag, instr, 1))

    add("zero_word", 0x00000000)
    add("all_ones", 0xFFFFFFFF)
    add("fence", enc_i(0x0F, 0, 0, 0, 0))
    add("fence_i", enc_i(0x0F, 0, 1, 0, 0))

    for f3 in range(8):
        add("load_f3_7", enc_i(OP_LOAD, 1, 7, 2, 0x123))
    for f3 in range(4, 8):
        add("store_f3_hi", enc_s(OP_STORE, f3, 2, 3, 0x40))
    for f3 in (2, 3):
        add("branch_f3_rsvd", enc_b(OP_BRANCH, f3, 1, 2, 8))
    for f3 in range(1, 8):
        add("jalr_f3_nz", enc_i(OP_JALR, 1, f3, 2, 4))

    # OP-IMM 移位 funct6 非法值
    for f6 in (0x01, 0x02, 0x04, 0x08, 0x11, 0x20, 0x21, 0x3F):
        add("slli_bad_f6", enc_shift6(OP_IMM, 1, 1, 2, f6, 3))
    for f6 in (0x01, 0x02, 0x08, 0x11, 0x20, 0x21, 0x3F):
        add("srli_srai_bad_f6", enc_shift6(OP_IMM, 1, 5, 2, f6, 3))

    # OP 非法 funct7：M 扩展、0100000 与保留 funct3 组合、其它
    for f3 in range(8):
        add("op_m_ext", enc_r(OP_REG, 1, f3, 2, 3, 0x01))
    for f3 in (1, 2, 3, 4, 6, 7):
        add("op_f7_0100000_bad_f3", enc_r(OP_REG, 1, f3, 2, 3, 0x20))
    for f7 in (0x02, 0x04, 0x10, 0x40, 0x7F):
        add("op_bad_f7", enc_r(OP_REG, 1, 0, 2, 3, f7))

    # OP-32 非法组合
    for f3 in (2, 3, 4, 6, 7):
        add("op32_f7_0_bad_f3", enc_r(OP_REG32, 1, f3, 2, 3, 0x00))
    for f3 in (1, 2, 3, 4, 6, 7):
        add("op32_f7_20_bad_f3", enc_r(OP_REG32, 1, f3, 2, 3, 0x20))
    for f3 in range(8):
        add("op32_m_ext", enc_r(OP_REG32, 1, f3, 2, 3, 0x01))
    add("op32_bad_f7", enc_r(OP_REG32, 1, 0, 2, 3, 0x40))

    # OP-IMM-32 非法
    for f3 in (2, 3, 4, 6, 7):
        add("opimm32_bad_f3", enc_shift_w(OP_IMM32, 1, f3, 2, 0x00, 1))
    add("slliw_f7_20", enc_shift_w(OP_IMM32, 1, 1, 2, 0x20, 1))
    add("slliw_f7_01", enc_shift_w(OP_IMM32, 1, 1, 2, 0x01, 1))
    add("slliw_f7_40", enc_shift_w(OP_IMM32, 1, 1, 2, 0x40, 1))
    add("srliw_f7_01", enc_shift_w(OP_IMM32, 1, 5, 2, 0x01, 1))
    add("sraiw_f7_40", enc_shift_w(OP_IMM32, 1, 5, 2, 0x40, 1))

    # SYSTEM：CSR、带非零 rd/rs1 的 ECALL、保留 imm12、特权指令
    for f3 in range(1, 8):
        add("system_csr", enc_i(OP_SYSTEM, 1, f3, 2, 0x300))
    add("ecall_rd_nonzero", 0x000000F3)
    add("ecall_rs1_nonzero", 0x00008073)
    add("system_imm_002", 0x00200073)
    add("system_csr_300", 0x30000073)
    add("wfi", 0x10500073)
    add("sfence_vma", 0x12000073)
    add("mret", 0x30200073)
    return v


def build_opcode_sweep():
    v = []
    for op in range(128):
        instr = (3 << 20) | (2 << 15) | (0 << 12) | (1 << 7) | op
        v.append(("opcode_sweep", instr, None))
    return v


def build_funct7_sweeps():
    v = []
    for f7 in range(128):
        for f3 in range(8):
            v.append(("op_f7_sweep", enc_r(OP_REG, 1, f3, 2, 3, f7), None))
            v.append(("op32_f7_sweep", enc_r(OP_REG32, 1, f3, 2, 3, f7), None))
            v.append(("opimm32_f7_sweep", enc_shift_w(OP_IMM32, 1, f3, 2, f7, 5), None))
    for f7 in range(128):
        v.append(("opimm_shift_f7_sweep", enc_shift_w(OP_IMM, 1, 1, 2, f7, 5), None))
        v.append(("opimm_shift_f7_sweep", enc_shift_w(OP_IMM, 1, 5, 2, f7, 5), None))
    return v


def build_random(seed=20261228):
    rnd = random.Random(seed)
    v = []
    for _ in range(600):
        v.append(("random_any", rnd.getrandbits(32), None))
    # 随机合法：从合法构造器中挑
    builders = []
    for f3 in OP_IMM_ALU:
        builders.append(lambda r, f3=f3: enc_i(OP_IMM, r.randrange(32), f3, r.randrange(32), r.randrange(-2048, 2048)))
    for f3 in range(0, 7):
        builders.append(lambda r, f3=f3: enc_i(OP_LOAD, r.randrange(32), f3, r.randrange(32), r.randrange(-2048, 2048)))
    for f3 in range(0, 4):
        builders.append(lambda r, f3=f3: enc_s(OP_STORE, f3, r.randrange(32), r.randrange(32), r.randrange(-2048, 2048)))
    for f3, f7 in ((0, 0), (1, 0), (2, 0), (3, 0), (4, 0), (5, 0), (6, 0), (7, 0), (0, 0x20), (5, 0x20)):
        builders.append(lambda r, f3=f3, f7=f7: enc_r(OP_REG, r.randrange(32), f3, r.randrange(32), r.randrange(32), f7))
    for f3, f7 in ((0, 0), (1, 0), (5, 0), (0, 0x20), (5, 0x20)):
        builders.append(lambda r, f3=f3, f7=f7: enc_r(OP_REG32, r.randrange(32), f3, r.randrange(32), r.randrange(32), f7))
    for f3 in (0, 1, 4, 5, 6, 7):
        builders.append(lambda r, f3=f3: enc_b(OP_BRANCH, f3, r.randrange(32), r.randrange(32), r.randrange(-2048, 2047) * 2))
    for f3, f6 in ((1, 0), (5, 0), (5, 0x10)):
        builders.append(lambda r, f3=f3, f6=f6: enc_shift6(OP_IMM, r.randrange(32), f3, r.randrange(32), f6, r.randrange(64)))
    for f3, f7 in ((1, 0), (5, 0), (5, 0x20)):
        builders.append(lambda r, f3=f3, f7=f7: enc_shift_w(OP_IMM32, r.randrange(32), f3, r.randrange(32), f7, r.randrange(32)))
    builders.append(lambda r: enc_u(OP_LUI, r.randrange(32), r.getrandbits(20)))
    builders.append(lambda r: enc_u(OP_AUIPC, r.randrange(32), r.getrandbits(20)))
    builders.append(lambda r: enc_j(OP_JAL, r.randrange(32), r.randrange(-4096, 4095) * 2))
    builders.append(lambda r: enc_i(OP_JALR, r.randrange(32), 0, r.randrange(32), r.randrange(-2048, 2048)))
    builders.append(lambda r: enc_i(OP_IMM32, r.randrange(32), 0, r.randrange(32), r.randrange(-2048, 2048)))
    for _ in range(400):
        instr = rnd.choice(builders)(rnd) & 0xFFFFFFFF
        v.append(("random_legal", instr, 0))
    return v


def main():
    out_path = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("vectors/rv64i_subset_vectors.txt")
    out_path.parent.mkdir(parents=True, exist_ok=True)

    # 拆开 funct7 扫描按 tag 分组，便于逐组统计
    f7_all = build_funct7_sweeps()
    groups = [
        ("legal_directed", build_legal_directed()),
        ("illegal_directed", build_illegal_directed()),
        ("opcode_sweep", build_opcode_sweep()),
    ]
    for tag in ("op_f7_sweep", "op32_f7_sweep", "opimm32_f7_sweep", "opimm_shift_f7_sweep"):
        groups.append((tag, [x for x in f7_all if x[0] == tag]))
    rand_all = build_random()
    groups.append(("random_any", [x for x in rand_all if x[0] == "random_any"]))
    groups.append(("random_legal", [x for x in rand_all if x[0] == "random_legal"]))

    lines = ["# RV64I subset decoder vectors",
             "# format: <instr_hex_8> <expected_packed_hex_32>  (low 100 bits valid)",
             "# generated by scripts/gen_vectors.py (independent Python reference model)"]
    total = legal = illegal = 0
    summary = []
    for gname, vecs in groups:
        g_legal = g_illegal = 0
        lines.append(f"# group {gname}: {len(vecs)}")
        for tag, instr, expect in vecs:
            r = decode(instr)
            if expect is not None and r["illegal"] != expect:
                raise SystemExit(f"generator self-check failed: {tag} {instr:08x} decodes illegal={r['illegal']}")
            if r["illegal"]:
                g_illegal += 1
            else:
                g_legal += 1
            lines.append(f"{instr:08x} {pack(r):032x}")
        total += len(vecs)
        legal += g_legal
        illegal += g_illegal
        summary.append((gname, len(vecs), g_legal, g_illegal))

    out_path.write_text("\n".join(lines) + "\n", encoding="utf-8")

    print(f"GEN_VECTOR_FILE {out_path}")
    for gname, n, gl, gi in summary:
        print(f"  group {gname}: vectors={n} legal={gl} illegal={gi}")
    print(f"GEN_TOTAL vectors={total} legal={legal} illegal={illegal}")
    if not (legal > 0 and illegal > 0):
        raise SystemExit("vector mix invalid")


if __name__ == "__main__":
    main()
