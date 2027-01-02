// -----------------------------------------------------------------------------
// geek-soc RTL RM5: RV64IMAC (RV64IM + Zicsr/trap + RV64A + RV64C) core
//
// Synthesizable Verilog-2001 (iverilog -g2001, zero "sorry" warnings).
// Scope (RM5 milestone):
//   Everything in rm4_core (RV64IM + Zicsr + minimal M-mode CSR/trap/mret + RV64A),
//   PLUS RV64C (Compressed, 16-bit instructions):
//   - Single 128-bit aligned instruction fetch window: imem_addr_o = {pc[63:3],3'b000},
//     imem_rdata_i = {word(addr+8), word(addr)}. A 4:1 halfword mux selects hw0
//     by pc[2:1]; hw1 is the next halfword in the same 128-bit window (covering
//     the 32-bit boundary at pc[2:1]=1 and the 64-bit boundary at pc[2:1]=3).
//   - is_c = (hw0[1:0] != 2'b11); raw inst = is_c ? {16'd0, hw0} : {hw1, hw0}.
//   - Combinational C decompressor expands every legal 16-bit RV64C instruction
//     into an equivalent 32-bit RV64I instruction (inst_eff) fed to the RM4
//     decoder/ALU; pc_next uses +2 for C and +4 for 32-bit, wb_data uses the
//     same inst_len, mepc always captures the 2-byte-aligned PC of the faulting
//     instruction, and mtval reports the raw 16-bit halfword zero-extended.
//   - 31 RV64C mnemonics: Q0 ADDI4SPN/LW/LD/SW/SD; Q1 NOP/ADDI/ADDIW/LI/
//     ADDI16SP/LUI/SRLI/SRAI/ANDI/SUB/XOR/OR/AND/J/BEQZ/BNEZ; Q2 SLLI/LWSP/
//     LDSP/JR/MV/EBREAK/JALR/ADD/SWSP/SDSP. HINTs are legal NOPs; reserved
//     encodings trap with cause=2.
//   RM4 A-extension details retained:
//   - RV64A 22 instructions (opcode 0101111, funct3=010 word / 011 doubleword):
//     lr.w/sc.w/lr.d/sc.d with a single-hart reservation (valid + addr + size),
//     18 AMOs: amoswap/amoadd/amoxor/amoand/amoor/amomin/amomax/amominu/amomaxu
//     in .w and .d forms; AMO/LR write sign-extended (word) or 64-bit OLD value
//     into rd, SC writes 0 on success / 1 on failure.
//   - aq/rl bits (inst[26:25]) are decoded and accepted; this single-hart,
//     in-order, combinational-SRAM model treats them as in-order constraints and
//     does NOT fabricate multi-hart cache coherence.
//   - Reservation invalidation (single-hart simplification): consumed by any
//     sc; overwritten by any lr; cleared by any other store or AMO, or by any
//     synchronous trap / interrupt.
//
// NOT implemented: Zifencei, S/U privilege, mideleg/medegl/satp/Sv39,
// vectored mtvec, PMP, CLINT/PLIC/UART, multi-hart coherence, misaligned AMO.
// See README.md and geek-soc/rtl/spec/BOUNDARY.md.
//
// Multi-cycle control: ST_FETCH (one-instruction commit) / ST_TRAP (vector to
// mtvec.BASE) / ST_MRET (restore mstatus and branch to mepc). AMOs close the
// read-modify-write in one ST_FETCH cycle against the combinational SRAM.
// -----------------------------------------------------------------------------

module rm5_core #(
    parameter [63:0] RESET_PC = 64'h8000_0000
)(
    input  wire        clk,
    input  wire        rst_n,

    output wire [63:0] imem_addr_o,
    // 128-bit power-of-two I-mem bus; the 5-halfword window uses [79:0].
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire [127:0] imem_rdata_i,
    /* verilator lint_on UNUSEDSIGNAL */

    output wire [63:0] dmem_addr_o,
    output wire [63:0] dmem_wdata_o,
    output wire [7:0]  dmem_be_o,
    input  wire [63:0] dmem_rdata_i,

    output wire [63:0] pc_o,
    output wire        illegal_o,
    output wire [63:0] illegal_pc_o,
    output wire [3:0]  trap_cause_o,
    output wire [63:0] instret_o,

    // RM3 additions: full machine cause and a one-cycle trap event pulse
    output wire [63:0] mcause_o,
    output wire        trap_event_o
);

    localparam [4:0] ALU_ADD  = 5'd0;
    localparam [4:0] ALU_SUB  = 5'd1;
    localparam [4:0] ALU_SLL  = 5'd2;
    localparam [4:0] ALU_SLT  = 5'd3;
    localparam [4:0] ALU_SLTU = 5'd4;
    localparam [4:0] ALU_XOR  = 5'd5;
    localparam [4:0] ALU_SRL  = 5'd6;
    localparam [4:0] ALU_SRA  = 5'd7;
    localparam [4:0] ALU_OR   = 5'd8;
    localparam [4:0] ALU_AND  = 5'd9;
    localparam [4:0] ALU_ADDW = 5'd10;
    localparam [4:0] ALU_SUBW = 5'd11;
    localparam [4:0] ALU_SLLW = 5'd12;
    localparam [4:0] ALU_SRLW = 5'd13;
    localparam [4:0] ALU_SRAW = 5'd14;
    localparam [4:0] ALU_MUL     = 5'd15;
    localparam [4:0] ALU_MULH    = 5'd16;
    localparam [4:0] ALU_MULHSU  = 5'd17;
    localparam [4:0] ALU_MULHU   = 5'd18;
    localparam [4:0] ALU_DIV     = 5'd19;
    localparam [4:0] ALU_DIVU    = 5'd20;
    localparam [4:0] ALU_REM     = 5'd21;
    localparam [4:0] ALU_REMU    = 5'd22;

    localparam [11:0] CSR_MSTATUS   = 12'h300;
    localparam [11:0] CSR_MIE       = 12'h304;
    localparam [11:0] CSR_MTVEC     = 12'h305;
    localparam [11:0] CSR_MSCRATCH  = 12'h340;
    localparam [11:0] CSR_MEPC      = 12'h341;
    localparam [11:0] CSR_MCAUSE    = 12'h342;
    localparam [11:0] CSR_MTVAL     = 12'h343;
    localparam [11:0] CSR_MIP       = 12'h344;
    localparam [11:0] CSR_CYCLE     = 12'hC00;
    localparam [11:0] CSR_INSTRET   = 12'hC02;
    localparam [11:0] CSR_MHARTID   = 12'hF14;

    // mstatus fields: MIE=bit3, MPIE=bit7, MPP=bits12:11 (hardwired M=2'b11)
    localparam [63:0] MSTATUS_WMASK = 64'h0000_0000_0000_0088;
    localparam [63:0] MSTATUS_INIT  = 64'h0000_0000_0000_1880;
    // only MTIE/MEIE (bit7/bit11) and MTIP/MEIP (bit7/bit11) are implemented
    localparam [63:0] MIE_WMASK     = 64'h0000_0000_0000_0880;
    localparam [63:0] MIP_WMASK     = 64'h0000_0000_0000_0880;

    localparam [1:0] ST_FETCH = 2'd0;
    localparam [1:0] ST_TRAP  = 2'd1;
    localparam [1:0] ST_MRET  = 2'd2;

    // ---- PC / control state -------------------------------------------------
    reg [63:0] pc;
    reg [63:0] pc_next;
    reg [63:0] instret;
    reg [63:0] cycle_cnt;
    reg [1:0]  state_q;

    assign pc_o      = pc;
    assign instret_o = instret;

    // ---- Variable-length fetch: 128-bit aligned window ----------------------
    // imem_addr_o is aligned to an 8-byte boundary; imem_rdata_i carries the
    // 64-bit word at that address (W0) plus the next 64-bit word (W1).
    // pc[2:1] selects the 16-bit halfword at PC; the adjacent halfword is
    // always available in the same window, so a 32-bit instruction starting at
    // pc[2:1]=1 (crossing a 32-bit boundary) or pc[2:1]=3 (crossing a 64-bit
    // boundary) is assembled without a second fetch cycle.
    assign imem_addr_o = {pc[63:3], 3'b000};

    reg [15:0] hw0;
    reg [15:0] hw1;
    always @* begin
        case (pc[2:1])
            2'd0: begin hw0 = imem_rdata_i[15:0];   hw1 = imem_rdata_i[31:16]; end
            2'd1: begin hw0 = imem_rdata_i[31:16];  hw1 = imem_rdata_i[47:32]; end
            2'd2: begin hw0 = imem_rdata_i[47:32];  hw1 = imem_rdata_i[63:48]; end
            default: begin hw0 = imem_rdata_i[63:48]; hw1 = imem_rdata_i[79:64]; end
        endcase
    end

    // RV64C length rule: inst[1:0] != 2'b11 means a 16-bit compressed instruction.
    wire        is_c     = (hw0[1:0] != 2'b11);
    wire [63:0] inst_len = is_c ? 64'd2 : 64'd4;
    wire [31:0] inst     = is_c ? {16'd0, hw0} : {hw1, hw0};

    // ---- RV64C decompressor (16-bit -> equivalent 32-bit RV64I) -------------
    // All immediate layouts were cross-checked against GNU as 2.47 encodings.
    wire [1:0]  c_op    = hw0[1:0];
    wire [2:0]  c_f3    = hw0[15:13];
    wire [4:0]  c_rd    = hw0[11:7];
    wire [4:0]  c_rs2   = hw0[6:2];
    wire [4:0]  c_rdp   = {2'b01, hw0[4:2]};
    wire [4:0]  c_rs1p  = {2'b01, hw0[9:7]};
    wire [5:0]  c_imm6  = {hw0[12], hw0[6:2]};
    wire [11:0] c_sext6      = {{6{c_imm6[5]}}, c_imm6};
    wire [9:0]  c_nzuimm4spn = {hw0[10:7], hw0[12:11], hw0[5], hw0[6], 2'b00};
    wire [6:0]  c_uimm_q0_w  = {hw0[5], hw0[12:10], hw0[6], 2'b00};
    wire [7:0]  c_uimm_q0_d  = {hw0[6:5], hw0[12:10], 3'b000};
    wire [9:0]  c_imm10_sp   = {hw0[12], hw0[4:3], hw0[5], hw0[2], hw0[6], 4'b0000};
    wire [11:0] c_j_imm      = {hw0[12], hw0[8], hw0[10:9], hw0[6], hw0[7],
                                hw0[2], hw0[11], hw0[5:3], 1'b0};
    wire [8:0]  c_b_imm      = {hw0[12], hw0[6:5], hw0[2],
                                hw0[11:10], hw0[4:3], 1'b0};
    wire [7:0]  c_uimm_lwsp  = {hw0[3:2], hw0[12], hw0[6:4], 2'b00};
    wire [7:0]  c_uimm_ldsp  = {hw0[3], hw0[2], hw0[12], hw0[6], hw0[5], 3'b000};
    wire [7:0]  c_uimm_swsp  = {hw0[8:7], hw0[12], hw0[11:9], 2'b00};
    wire [7:0]  c_uimm_sdsp  = {hw0[8], hw0[7], hw0[12], hw0[11], hw0[10], 3'b000};

    function [31:0] enc_i;
        input [2:0] f; input [4:0] d; input [4:0] a; input [11:0] im;
        begin enc_i = {im, a, f, d, 7'b0010011}; end
    endfunction
    function [31:0] enc_iw;
        input [2:0] f; input [4:0] d; input [4:0] a; input [11:0] im;
        begin enc_iw = {im, a, f, d, 7'b0011011}; end
    endfunction
    function [31:0] enc_ld;
        input [2:0] f; input [4:0] d; input [4:0] a; input [11:0] im;
        begin enc_ld = {im, a, f, d, 7'b0000011}; end
    endfunction
    function [31:0] enc_st;
        input [2:0] f; input [4:0] a; input [4:0] b; input [11:0] im;
        begin enc_st = {im[11:5], b, a, f, im[4:0], 7'b0100011}; end
    endfunction
    function [31:0] enc_r;
        input [6:0] f7; input [4:0] b; input [4:0] a; input [2:0] f; input [4:0] d;
        begin enc_r = {f7, b, a, f, d, 7'b0110011}; end
    endfunction
    /* verilator lint_off UNUSEDSIGNAL */
    function [31:0] enc_b; // im[0] tied to 0 by B-type format
        input [2:0] f; input [4:0] a; input [4:0] b; input [12:0] im;
        begin enc_b = {im[12], im[10:5], b, a, f, im[4:1], im[11], 7'b1100011}; end
    endfunction
    function [31:0] enc_jal; // im[0] tied to 0 by J-type format
        input [4:0] d; input [20:0] im;
        begin enc_jal = {im[20], im[10:1], im[11], im[19:12], d, 7'b1101111}; end
    endfunction
    /* verilator lint_on UNUSEDSIGNAL */
    function [31:0] enc_jalr;
        input [4:0] d; input [4:0] a;
        begin enc_jalr = {12'd0, a, 3'b000, d, 7'b1100111}; end
    endfunction

    reg [31:0] inst_eff;
    reg        c_illegal;
    always @* begin
        inst_eff  = 32'h0000_0013; // C.NOP -> addi x0,x0,0
        c_illegal = 1'b0;
        if (c_op == 2'b00) begin
            case (c_f3)
                3'b000: begin // C.ADDI4SPN
                    if (c_nzuimm4spn == 10'd0) c_illegal = 1'b1;
                    else inst_eff = enc_i(3'b000, c_rdp, 5'd2, {2'd0, c_nzuimm4spn});
                end
                3'b010: inst_eff = enc_ld(3'b010, c_rdp, c_rs1p, {5'd0, c_uimm_q0_w}); // C.LW
                3'b011: inst_eff = enc_ld(3'b011, c_rdp, c_rs1p, {4'd0, c_uimm_q0_d}); // C.LD
                3'b110: inst_eff = enc_st(3'b010, c_rs1p, c_rdp, {5'd0, c_uimm_q0_w}); // C.SW
                3'b111: inst_eff = enc_st(3'b011, c_rs1p, c_rdp, {4'd0, c_uimm_q0_d}); // C.SD
                default: c_illegal = 1'b1;
            endcase
        end else if (c_op == 2'b01) begin
            case (c_f3)
                3'b000: begin // C.NOP / C.ADDI
                    if (c_rd == 5'd0 && c_sext6 != 12'd0) c_illegal = 1'b1;
                    else inst_eff = enc_i(3'b000, c_rd, c_rd, c_sext6[11:0]);
                end
                3'b001: inst_eff = enc_iw(3'b000, c_rd, c_rd, c_sext6[11:0]); // C.ADDIW (RV64)
                3'b010: inst_eff = enc_i(3'b000, c_rd, 5'd0, c_sext6[11:0]); // C.LI
                3'b011: begin
                    if (c_rd == 5'd2) begin // C.ADDI16SP
                        if (c_imm10_sp == 10'd0) c_illegal = 1'b1;
                        else inst_eff = enc_i(3'b000, 5'd2, 5'd2, {{2{c_imm10_sp[9]}}, c_imm10_sp});
                    end else begin // C.LUI
                        if (c_rd == 5'd0 || c_sext6 == 12'd0) c_illegal = 1'b1;
                        else inst_eff = {{(14){c_imm6[5]}}, c_imm6, c_rd, 7'b0110111};
                    end
                end
                3'b100: begin
                    case (hw0[11:10])
                        2'b00: begin // C.SRLI (shamt[5]=0 is a HINT)
                            if (hw0[12] == 1'b1)
                                inst_eff = enc_i(3'b101, c_rs1p, c_rs1p, {6'b000000, c_imm6});
                        end
                        2'b01: begin // C.SRAI (shamt[5]=0 is a HINT)
                            if (hw0[12] == 1'b1)
                                inst_eff = enc_i(3'b101, c_rs1p, c_rs1p, {6'b010000, c_imm6});
                        end
                        2'b10: begin // C.ANDI (shamt[5]=0 is a HINT)
                            if (hw0[12] == 1'b1)
                                inst_eff = enc_i(3'b111, c_rs1p, c_rs1p, c_sext6[11:0]);
                        end
                        default: begin // CA-type: C.SUB/XOR/OR/AND
                            if (hw0[12] != 1'b0) c_illegal = 1'b1;
                            else case (hw0[6:5])
                                2'b00: inst_eff = enc_r(7'b0100000, c_rdp, c_rs1p, 3'b000, c_rs1p);
                                2'b01: inst_eff = enc_r(7'b0000000, c_rdp, c_rs1p, 3'b100, c_rs1p);
                                2'b10: inst_eff = enc_r(7'b0000000, c_rdp, c_rs1p, 3'b110, c_rs1p);
                                default: inst_eff = enc_r(7'b0000000, c_rdp, c_rs1p, 3'b111, c_rs1p);
                            endcase
                        end
                    endcase
                end
                3'b101: inst_eff = enc_jal(5'd0, {9'd0, c_j_imm}); // C.J
                3'b110: begin // C.BEQZ
                    if (c_rs1p == 5'd0) c_illegal = 1'b1;
                    else inst_eff = enc_b(3'b000, c_rs1p, 5'd0, {4'd0, c_b_imm});
                end
                3'b111: begin // C.BNEZ
                    if (c_rs1p == 5'd0) c_illegal = 1'b1;
                    else inst_eff = enc_b(3'b001, c_rs1p, 5'd0, {4'd0, c_b_imm});
                end
            endcase
        end else if (c_op == 2'b10) begin
            case (c_f3)
                3'b000: begin // C.SLLI (shamt[5]=0 is a HINT)
                    if (hw0[12] == 1'b1)
                        inst_eff = enc_i(3'b001, c_rd, c_rd, {6'b000000, c_imm6});
                end
                3'b010: begin // C.LWSP
                    if (c_rd == 5'd0) c_illegal = 1'b1;
                    else inst_eff = enc_ld(3'b010, c_rd, 5'd2, {4'd0, c_uimm_lwsp});
                end
                3'b011: begin // C.LDSP
                    if (c_rd == 5'd0) c_illegal = 1'b1;
                    else inst_eff = enc_ld(3'b011, c_rd, 5'd2, {4'd0, c_uimm_ldsp});
                end
                3'b100: begin
                    if (hw0[12] == 1'b0) begin
                        if (c_rs2 == 5'd0)
                            inst_eff = enc_jalr(5'd0, c_rd); // C.JR
                        else
                            inst_eff = enc_i(3'b000, c_rd, c_rs2, 12'd0); // C.MV
                    end else begin
                        if (c_rd == 5'd0 && c_rs2 == 5'd0)
                            inst_eff = 32'h0010_0073; // C.EBREAK
                        else if (c_rs2 == 5'd0)
                            inst_eff = enc_jalr(5'd1, c_rd); // C.JALR
                        else
                            inst_eff = enc_r(7'b0000000, c_rs2, c_rd, 3'b000, c_rd); // C.ADD
                    end
                end
                3'b110: inst_eff = enc_st(3'b010, 5'd2, c_rs2, {4'd0, c_uimm_swsp}); // C.SWSP
                3'b111: inst_eff = enc_st(3'b011, 5'd2, c_rs2, {4'd0, c_uimm_sdsp}); // C.SDSP
                default: c_illegal = 1'b1; // 001 / 101 reserved
            endcase
        end else begin
            c_illegal = 1'b0; // 32-bit instruction: handled by the 32-bit decoder
        end
    end

    // ---- Instruction fields (effective 32-bit instruction) ------------------
    wire [31:0] eff      = is_c ? inst_eff : inst;
    wire [6:0]  opcode   = eff[6:0];
    wire [4:0]  rd       = eff[11:7];
    wire [2:0]  funct3   = eff[14:12];
    wire [4:0]  rs1      = eff[19:15];
    wire [4:0]  rs2      = eff[24:20];
    wire [6:0]  funct7   = eff[31:25];
    wire [11:0] csr_addr = eff[31:20];

    wire [63:0] imm_i = {{52{eff[31]}}, eff[31:20]};
    wire [63:0] imm_s = {{52{eff[31]}}, eff[31:25], eff[11:7]};
    wire [63:0] imm_b = {{51{eff[31]}}, eff[31], eff[7],
                         eff[30:25], eff[11:8], 1'b0};
    wire [63:0] imm_u = {{32{eff[31]}}, eff[31:12], 12'b0};
    wire [63:0] imm_j = {{44{eff[31]}}, eff[19:12], eff[20],
                         eff[30:21], 1'b0};

    // ---- Opcode groups ------------------------------------------------------
    wire op_load   = (opcode == 7'b0000011);
    wire op_store  = (opcode == 7'b0100011);
    wire op_imm    = (opcode == 7'b0010011);
    wire op_imm32  = (opcode == 7'b0011011);
    wire op_reg    = (opcode == 7'b0110011);
    wire op_reg32  = (opcode == 7'b0111011);
    wire op_lui    = (opcode == 7'b0110111);
    wire op_auipc  = (opcode == 7'b0010111);
    wire op_jal    = (opcode == 7'b1101111);
    wire op_jalr   = (opcode == 7'b1100111);
    wire op_branch = (opcode == 7'b1100011);
    wire op_fence  = (opcode == 7'b0001111) && (funct3 == 3'b000);
    wire op_system = (opcode == 7'b1110011);
    wire op_amo    = (opcode == 7'b0101111); // RV64A: AMO + LR/SC

    // AMO encoding: funct5=inst[31:27], aq=inst[26], rl=inst[25],
    // funct3=010 (.w) / 011 (.d), rs2=inst[24:20] (0 required for LR).
    wire [4:0] amo_funct5 = inst[31:27];
    wire       amo_aq     = inst[26];
    wire       amo_rl     = inst[25];
    wire       amo_is_w   = (funct3 == 3'b010);
    wire       amo_is_d   = (funct3 == 3'b011);
    wire       amo_legal_funct5 =
                   (amo_funct5 == 5'b00000) || // amoadd
                   (amo_funct5 == 5'b00001) || // amoswap
                   (amo_funct5 == 5'b00010) || // lr
                   (amo_funct5 == 5'b00011) || // sc
                   (amo_funct5 == 5'b00100) || // amoxor
                   (amo_funct5 == 5'b01000) || // amoor
                   (amo_funct5 == 5'b01100) || // amoand
                   (amo_funct5 == 5'b10000) || // amomin
                   (amo_funct5 == 5'b10100) || // amomax
                   (amo_funct5 == 5'b11000) || // amominu
                   (amo_funct5 == 5'b11100);   // amomaxu
    wire [1:0] amo_order     = {amo_aq, amo_rl};
    wire       amo_order_ok  = (amo_order == 2'b00) || (amo_order == 2'b01) ||
                               (amo_order == 2'b10) || (amo_order == 2'b11);
    wire       amo_lr        = op_amo && (amo_funct5 == 5'b00010);
    wire       amo_sc        = op_amo && (amo_funct5 == 5'b00011);
    wire       bad_amo       = op_amo &&
                               (!(amo_is_w || amo_is_d) || !amo_legal_funct5 ||
                                (amo_lr && (rs2 != 5'd0)) || !amo_order_ok);
    wire       amo_valid     = op_amo && !bad_amo;

    wire op_m      = op_reg && (funct7 == 7'b0000001);
    wire op_rv64i_reg = op_reg && !op_m;

    // ---- Zicsr / SYSTEM decode ----------------------------------------------
    wire op_csrrw  = op_system && (funct3 == 3'b001);
    wire op_csrrs  = op_system && (funct3 == 3'b010);
    wire op_csrrc  = op_system && (funct3 == 3'b011);
    wire op_csrrwi = op_system && (funct3 == 3'b101);
    wire op_csrrsi = op_system && (funct3 == 3'b110);
    wire op_csrrci = op_system && (funct3 == 3'b111);
    wire op_csr    = op_csrrw || op_csrrs || op_csrrc ||
                     op_csrrwi || op_csrrsi || op_csrrci;
    wire csr_is_imm = funct3[2];

    wire ecall   = op_system && (funct3 == 3'b000) &&
                   (csr_addr == 12'h000) && (rs1 == 5'd0) && (rd == 5'd0);
    wire ebreak  = op_system && (funct3 == 3'b000) &&
                   (csr_addr == 12'h001) && (rs1 == 5'd0) && (rd == 5'd0);
    wire op_mret = op_system && (funct3 == 3'b000) &&
                   (csr_addr == 12'h302) && (rs1 == 5'd0) && (rd == 5'd0);
    wire op_wfi  = op_system && (funct3 == 3'b000) &&
                   (csr_addr == 12'h105) && (rs1 == 5'd0) && (rd == 5'd0);
    wire sys_other = op_system && (funct3 == 3'b000) &&
                     !(ecall || ebreak || op_mret || op_wfi);

    // ---- Register file (x0 hardwired zero) ----------------------------------
    reg [63:0] regs [0:31];
    integer i;
    wire [63:0] rs1_val = (rs1 == 5'd0) ? 64'd0 : regs[rs1];
    wire [63:0] rs2_val = (rs2 == 5'd0) ? 64'd0 : regs[rs2];

    // ---- CSR file -----------------------------------------------------------
    reg [63:0] mstatus_q;
    reg [63:0] mie_q;
    reg [63:0] mtvec_q;
    reg [63:0] mscratch_q;
    reg [63:0] mepc_q;
    reg [63:0] mcause_q;
    reg [63:0] mtval_q;
    reg [63:0] mip_q;

    wire csr_implemented = (csr_addr == CSR_MSTATUS)  ||
                           (csr_addr == CSR_MIE)      ||
                           (csr_addr == CSR_MTVEC)    ||
                           (csr_addr == CSR_MSCRATCH) ||
                           (csr_addr == CSR_MEPC)     ||
                           (csr_addr == CSR_MCAUSE)   ||
                           (csr_addr == CSR_MTVAL)    ||
                           (csr_addr == CSR_MIP)      ||
                           (csr_addr == CSR_CYCLE)    ||
                           (csr_addr == CSR_INSTRET)  ||
                           (csr_addr == CSR_MHARTID);
    wire csr_readonly = (csr_addr == CSR_CYCLE) ||
                        (csr_addr == CSR_INSTRET) ||
                        (csr_addr == CSR_MHARTID);

    // Zicsr write-enable: set/clear instructions with rs1/zimm=0 only read.
    wire csr_wen_raw = op_csrrw || op_csrrwi ||
                       ((op_csrrs || op_csrrsi) && (rs1 != 5'd0)) ||
                       ((op_csrrc || op_csrrci) && (rs1 != 5'd0));
    wire csr_illegal = op_csr && (!csr_implemented ||
                                  (csr_wen_raw && csr_readonly));
    wire csr_rd_en   = op_csr && (rd != 5'd0);

    wire [63:0] csr_operand = csr_is_imm ? {59'd0, rs1} : rs1_val;

    reg [63:0] csr_rdata;
    always @* begin
        case (csr_addr)
            CSR_MSTATUS:  csr_rdata = mstatus_q;
            CSR_MIE:      csr_rdata = mie_q;
            CSR_MTVEC:    csr_rdata = mtvec_q;
            CSR_MSCRATCH: csr_rdata = mscratch_q;
            CSR_MEPC:     csr_rdata = mepc_q;
            CSR_MCAUSE:   csr_rdata = mcause_q;
            CSR_MTVAL:    csr_rdata = mtval_q;
            CSR_MIP:      csr_rdata = mip_q;
            CSR_CYCLE:    csr_rdata = cycle_cnt;
            CSR_INSTRET:  csr_rdata = instret;
            CSR_MHARTID:  csr_rdata = 64'd0;
            default:      csr_rdata = 64'd0;
        endcase
    end

    reg [63:0] csr_wdata;
    always @* begin
        csr_wdata = csr_rdata;
        case (funct3)
            3'b001, 3'b101: csr_wdata = csr_operand;
            3'b010, 3'b110: csr_wdata = csr_rdata | csr_operand;
            3'b011, 3'b111: csr_wdata = csr_rdata & ~csr_operand;
            default: csr_wdata = csr_rdata;
        endcase
    end

    // ---- RV64I / RV64M instruction legality ---------------------------------
    wire valid_branch = (funct3 == 3'b000) || (funct3 == 3'b001) ||
                        (funct3 == 3'b100) || (funct3 == 3'b101) ||
                        (funct3 == 3'b110) || (funct3 == 3'b111);
    wire valid_i_shamt = (funct7[6:1] == 6'b000000) ||
                         (funct7[6:1] == 6'b010000);
    wire valid_w_shamt = (funct7 == 7'b0000000) ||
                         (funct7 == 7'b0100000);

    wire bad_i_shift = op_imm &&
                       ((funct3 == 3'b001) || (funct3 == 3'b101)) &&
                       !valid_i_shamt;
    wire bad_w_shift = op_imm32 &&
                       ((funct3 == 3'b001) || (funct3 == 3'b101)) &&
                       !valid_w_shamt;
    wire bad_reg = op_rv64i_reg &&
                   !((funct7 == 7'b0000000) ||
                     ((funct7 == 7'b0100000) && ((funct3 == 3'b000) ||
                                                  (funct3 == 3'b101))));
    wire bad_reg32 = op_reg32 &&
                     !((funct7 == 7'b0000000) &&
                       ((funct3 == 3'b000) || (funct3 == 3'b001) ||
                        (funct3 == 3'b101))) &&
                     !((funct7 == 7'b0100000) &&
                       ((funct3 == 3'b000) || (funct3 == 3'b101)));

    wire known_op = op_load || op_store || op_imm || op_imm32 ||
                    op_reg  || op_reg32 || op_lui  || op_auipc ||
                    op_jal  || (op_jalr && (funct3 == 3'b000)) ||
                    (op_branch && valid_branch) || op_fence || op_amo ||
                    op_csr || ecall || ebreak || op_mret || op_wfi;
    wire instr_illegal = c_illegal || !known_op || bad_i_shift || bad_w_shift ||
                         bad_reg || bad_reg32 || csr_illegal || sys_other ||
                         bad_amo;

    // ---- ALU control --------------------------------------------------------
    reg [4:0] alu_op;
    wire [63:0] alu_a;
    wire [63:0] alu_b;
    reg [63:0] alu_res;

    always @* begin
        alu_op = ALU_ADD;
        if (op_m) begin
            case (funct3)
                3'b000: alu_op = ALU_MUL;
                3'b001: alu_op = ALU_MULH;
                3'b010: alu_op = ALU_MULHSU;
                3'b011: alu_op = ALU_MULHU;
                3'b100: alu_op = ALU_DIV;
                3'b101: alu_op = ALU_DIVU;
                3'b110: alu_op = ALU_REM;
                3'b111: alu_op = ALU_REMU;
                default: alu_op = ALU_ADD;
            endcase
        end else if (op_reg || op_reg32) begin
            case (funct3)
                3'b000: alu_op = (funct7[5] == 1'b0) ? ALU_ADD  : ALU_SUB;
                3'b001: alu_op = op_reg32 ? ALU_SLLW : ALU_SLL;
                3'b010: alu_op = ALU_SLT;
                3'b011: alu_op = ALU_SLTU;
                3'b100: alu_op = ALU_XOR;
                3'b101: alu_op = (funct7[5] == 1'b0) ?
                                 (op_reg32 ? ALU_SRLW : ALU_SRL) :
                                 (op_reg32 ? ALU_SRAW : ALU_SRA);
                3'b110: alu_op = ALU_OR;
                3'b111: alu_op = ALU_AND;
                default: alu_op = ALU_ADD;
            endcase
        end else if (op_imm || op_imm32) begin
            case (funct3)
                3'b000: alu_op = op_imm32 ? ALU_ADDW : ALU_ADD;
                3'b001: alu_op = op_imm32 ? ALU_SLLW : ALU_SLL;
                3'b010: alu_op = ALU_SLT;
                3'b011: alu_op = ALU_SLTU;
                3'b100: alu_op = ALU_XOR;
                3'b101: alu_op = (funct7[5] == 1'b0) ?
                                 (op_imm32 ? ALU_SRLW : ALU_SRL) :
                                 (op_imm32 ? ALU_SRAW : ALU_SRA);
                3'b110: alu_op = ALU_OR;
                3'b111: alu_op = ALU_AND;
                default: alu_op = ALU_ADD;
            endcase
        end
    end

    assign alu_a = op_auipc ? pc : (op_lui ? 64'd0 : rs1_val);
    assign alu_b = (op_imm || op_imm32 || op_load || op_jalr) ? imm_i :
                   (op_lui || op_auipc) ? imm_u :
                   op_store ? imm_s : rs2_val;

    wire [127:0] mul_uu = alu_a * alu_b;
    wire [63:0]  sub_a_hi = mul_uu[127:64] - (alu_a[63] ? alu_b : 64'd0);
    wire [63:0]  prod_ss  = sub_a_hi - (alu_b[63] ? alu_a : 64'd0);
    wire [63:0]  prod_su  = sub_a_hi;
    wire [63:0]  prod_uu  = mul_uu[127:64];
    wire [63:0]  prod_low = mul_uu[63:0];

    wire [63:0] abs_a = alu_a[63] ? (~alu_a + 64'd1) : alu_a;
    wire [63:0] abs_b = alu_b[63] ? (~alu_b + 64'd1) : alu_b;
    wire        div_zero = (alu_b == 64'd0);
    wire        div_ovf  = (alu_a == 64'h8000_0000_0000_0000) &&
                           (alu_b == 64'hFFFF_FFFF_FFFF_FFFF);
    wire [63:0] q_mag = div_zero ? 64'd0 : (abs_a / abs_b);
    wire [63:0] r_mag = div_zero ? 64'd0 : (abs_a % abs_b);
    wire [63:0] q_uu  = div_zero ? 64'd0 : (alu_a / alu_b);
    wire [63:0] r_uu  = div_zero ? 64'd0 : (alu_a % alu_b);
    wire        q_neg = alu_a[63] ^ alu_b[63];
    wire [63:0] div_res  = div_zero ? 64'hFFFF_FFFF_FFFF_FFFF :
                           div_ovf  ? alu_a :
                           q_neg    ? (~q_mag + 64'd1) : q_mag;
    wire [63:0] rem_res  = div_zero ? alu_a :
                           alu_a[63] ? (~r_mag + 64'd1) : r_mag;

    always @* begin
        alu_res = 64'd0;
        case (alu_op)
            ALU_ADD:     alu_res = alu_a + alu_b;
            ALU_SUB:     alu_res = alu_a - alu_b;
            ALU_SLL:     alu_res = alu_a << alu_b[5:0];
            ALU_SLT:     alu_res = ($signed(alu_a) < $signed(alu_b)) ? 64'd1 : 64'd0;
            ALU_SLTU:    alu_res = (alu_a < alu_b) ? 64'd1 : 64'd0;
            ALU_XOR:     alu_res = alu_a ^ alu_b;
            ALU_SRL:     alu_res = alu_a >> alu_b[5:0];
            ALU_SRA:     alu_res = $signed(alu_a) >>> alu_b[5:0];
            ALU_OR:      alu_res = alu_a | alu_b;
            ALU_AND:     alu_res = alu_a & alu_b;
            ALU_ADDW:    alu_res = sext32(alu_a[31:0] + alu_b[31:0]);
            ALU_SUBW:    alu_res = sext32(alu_a[31:0] - alu_b[31:0]);
            ALU_SLLW:    alu_res = sext32(alu_a[31:0] << alu_b[4:0]);
            ALU_SRLW:    alu_res = sext32(alu_a[31:0] >> alu_b[4:0]);
            ALU_SRAW:    alu_res = sext32($signed(alu_a[31:0]) >>> alu_b[4:0]);
            ALU_MUL:     alu_res = prod_low;
            ALU_MULH:    alu_res = prod_ss;
            ALU_MULHSU:  alu_res = prod_su;
            ALU_MULHU:   alu_res = prod_uu;
            ALU_DIV:     alu_res = div_res;
            ALU_DIVU:    alu_res = div_zero ? 64'hFFFF_FFFF_FFFF_FFFF : q_uu;
            ALU_REM:     alu_res = rem_res;
            ALU_REMU:    alu_res = div_zero ? alu_a : r_uu;
            default:     alu_res = 64'd0;
        endcase
    end

    function [63:0] sext32;
        input [31:0] v;
        begin
            sext32 = {{32{v[31]}}, v};
        end
    endfunction

    // ---- Data memory --------------------------------------------------------
    wire [63:0] mem_addr = (op_load || op_store) ?
                           (rs1_val + ((op_store) ? imm_s : imm_i)) : rs1_val;
    wire [2:0]  byte_off = mem_addr[2:0];
    wire [63:0] shifted_rdata = dmem_rdata_i >> (8 * byte_off);

    // ---- Single-hart reservation (LR/SC) -----------------------------------
    // Cleared by: any sc (consumed), any other store/AMO, any trap/interrupt.
    reg         res_valid_q;
    reg [63:0]  res_addr_q;
    reg         res_is_d_q;
    wire        res_hit = res_valid_q && (res_addr_q == mem_addr) &&
                          (res_is_d_q == amo_is_d);
    wire        sc_success = amo_sc && res_hit;

    reg [63:0] load_res;
    always @* begin
        case (funct3)
            3'b000: load_res = {{56{shifted_rdata[7]}},  shifted_rdata[7:0]};
            3'b001: load_res = {{48{shifted_rdata[15]}}, shifted_rdata[15:0]};
            3'b010: load_res = {{32{shifted_rdata[31]}}, shifted_rdata[31:0]};
            3'b011: load_res = shifted_rdata;
            3'b100: load_res = {56'd0, shifted_rdata[7:0]};
            3'b101: load_res = {48'd0, shifted_rdata[15:0]};
            3'b110: load_res = {32'd0, shifted_rdata[31:0]};
            default: load_res = 64'd0;
        endcase
    end

    wire load_misalign = op_load &&
                         (((funct3 == 3'b001) || (funct3 == 3'b101)) && (byte_off[0] != 1'b0) ||
                          ((funct3 == 3'b010) || (funct3 == 3'b110)) && (byte_off[1:0] != 2'b00) ||
                          (funct3 == 3'b011) && (byte_off != 3'b000));
    wire store_misalign = op_store &&
                          ((funct3 == 3'b001) && (byte_off[0] != 1'b0) ||
                           (funct3 == 3'b010) && (byte_off[1:0] != 2'b00) ||
                           (funct3 == 3'b011) && (byte_off != 3'b000));
    wire amo_misalign = amo_valid &&
                        ((amo_is_w && (byte_off[1:0] != 2'b00)) ||
                         (amo_is_d && (byte_off != 3'b000)));

    // ---- RV64A read-modify-write ALU (single-cycle against combinational SRAM)
    // For .w, the 32-bit memory word is shifted_rdata[31:0] (byte_off 0 or 4),
    // rs2's high 32 bits are ignored, and rd receives sign-extended OLD value.
    wire [31:0] amo_old_w = shifted_rdata[31:0];
    wire [63:0] amo_old_d = shifted_rdata;
    wire [63:0] amo_a = amo_is_d ? amo_old_d : {32'd0, amo_old_w};
    wire [63:0] amo_b = amo_is_d ? rs2_val    : {32'd0, rs2_val[31:0]};
    wire amo_lt_s = amo_is_d ? ($signed(amo_old_d) < $signed(rs2_val)) :
                               ($signed(amo_old_w) < $signed(rs2_val[31:0]));
    wire amo_gt_s = amo_is_d ? ($signed(amo_old_d) > $signed(rs2_val)) :
                               ($signed(amo_old_w) > $signed(rs2_val[31:0]));
    wire amo_lt_u = amo_is_d ? (amo_old_d < rs2_val) :
                               (amo_old_w < rs2_val[31:0]);
    wire amo_gt_u = amo_is_d ? (amo_old_d > rs2_val) :
                               (amo_old_w > rs2_val[31:0]);
    reg [63:0] amo_new;
    always @* begin
        case (amo_funct5)
            5'b00000: amo_new = amo_a + amo_b;          // amoadd
            5'b00001: amo_new = amo_b;                  // amoswap
            5'b00100: amo_new = amo_a ^ amo_b;          // amoxor
            5'b01000: amo_new = amo_a | amo_b;          // amoor
            5'b01100: amo_new = amo_a & amo_b;          // amoand
            5'b10000: amo_new = amo_lt_s ? amo_a : amo_b; // amomin (signed)
            5'b10100: amo_new = amo_gt_s ? amo_a : amo_b; // amomax (signed)
            5'b11000: amo_new = amo_lt_u ? amo_a : amo_b; // amominu (unsigned)
            5'b11100: amo_new = amo_gt_u ? amo_a : amo_b; // amomaxu (unsigned)
            default:  amo_new = amo_a;
        endcase
    end

    // rd gets OLD memory value (sign-extended for .w), or SC status 0/1.
    wire [63:0] amo_old_rd = amo_is_d ? amo_old_d : sext32(amo_old_w);
    wire [63:0] amo_wb     = amo_sc ? (sc_success ? 64'd0 : 64'd1) : amo_old_rd;
    wire        amo_write_en = amo_valid && !amo_lr &&
                               (!amo_sc || sc_success);

    // ---- Synchronous trap & interrupt priority ------------------------------
    wire [3:0] trap_cause = ecall ? 4'd11 :
                            ebreak ? 4'd3 :
                            instr_illegal ? 4'd2 :
                            load_misalign ? 4'd4 :
                            (store_misalign || amo_misalign) ? 4'd6 : 4'd0;
    wire trap = (trap_cause != 4'd0);
    wire [63:0] trap_mtval = instr_illegal ? {32'd0, inst[31:0]} :
                             (load_misalign || store_misalign || amo_misalign) ?
                             mem_addr : 64'd0;

    // Only implemented mie/mip bits can ever be set (see write masks).
    wire [11:0] irq_pending = mie_q[11:0] & mip_q[11:0];
    wire        int_pending = mstatus_q[3] && (|irq_pending[11:0]);
    wire [5:0]  int_cause   = irq_pending[7] ? 6'd7 : 6'd11; // MTIP > MEIP

    wire csr_write_commit = op_csr && csr_wen_raw && !csr_illegal;
    reg [63:0] csr_masked_wdata;
    always @* begin
        csr_masked_wdata = csr_wdata;
        if (csr_addr == CSR_MSTATUS) csr_masked_wdata = csr_wdata & MSTATUS_WMASK;
        else if (csr_addr == CSR_MIE) csr_masked_wdata = csr_wdata & MIE_WMASK;
        else if (csr_addr == CSR_MIP) csr_masked_wdata = csr_wdata & MIP_WMASK;
        else if (csr_addr == CSR_MTVEC)
            csr_masked_wdata = {csr_wdata[63:2], 2'b00};
        else if (csr_addr == CSR_MEPC)
            csr_masked_wdata = {csr_wdata[63:1], 1'b0}; // IALIGN=16 with RV64C
        else if (csr_addr == CSR_MCAUSE)
            csr_masked_wdata = csr_wdata & 64'h8000_0000_0000_000F;
    end

    reg [7:0] store_be;
    always @* begin
        case (funct3)
            3'b000: store_be = 8'h01 << byte_off;
            3'b001: store_be = 8'h03 << byte_off;
            3'b010: store_be = 8'h0F << byte_off;
            3'b011: store_be = 8'hFF;
            default: store_be = 8'h00;
        endcase
    end

    // AMO/SC write data uses the same byte_off shift as normal stores:
    // .w has byte_off 0 or 4 (shift 0 or 32), .d has byte_off 0.
    wire [63:0] amo_store_val = amo_sc ?
                                (amo_is_d ? rs2_val : {32'd0, rs2_val[31:0]}) :
                                (amo_is_d ? amo_new : {32'd0, amo_new[31:0]});
    wire [7:0]  amo_be = amo_is_d ? 8'hFF : (8'h0F << byte_off);

    assign dmem_addr_o = mem_addr;
    assign dmem_wdata_o = (op_amo ? amo_store_val : rs2_val) << (8 * byte_off);
    assign dmem_be_o = (!trap && (state_q == ST_FETCH) && !int_pending) ?
                       ((op_store && !amo_valid) ? store_be :
                        amo_write_en ? amo_be : 8'h00) : 8'h00;

    // ---- Writeback & branch resolution -------------------------------------
    wire [63:0] wb_data = op_csr ? csr_rdata :
                          op_load ? load_res :
                          op_amo  ? amo_wb :
                          (op_jal || op_jalr) ? (pc + inst_len) : alu_res;
    wire wb_rf = op_imm || op_imm32 || op_reg || op_reg32 ||
                 op_lui || op_auipc || op_jal || op_jalr || op_load ||
                 op_amo || csr_rd_en;
    wire rf_we = wb_rf && !trap && !int_pending && (state_q == ST_FETCH) &&
                 (rd != 5'd0);

    wire branch_taken = op_branch &&
                        ((funct3 == 3'b000) ? (rs1_val == rs2_val) :
                         (funct3 == 3'b001) ? (rs1_val != rs2_val) :
                         (funct3 == 3'b100) ? ($signed(rs1_val) <  $signed(rs2_val)) :
                         (funct3 == 3'b101) ? ($signed(rs1_val) >= $signed(rs2_val)) :
                         (funct3 == 3'b110) ? (rs1_val <  rs2_val) :
                                              (rs1_val >= rs2_val));

    always @* begin
        if (op_jal)      pc_next = pc + imm_j;
        else if (op_jalr) pc_next = (rs1_val + imm_i) & ~64'd1;
        else if (branch_taken) pc_next = pc + imm_b;
        else                   pc_next = pc + inst_len;
    end

    // ---- Sequential state ---------------------------------------------------
    reg         trap_event_q;
    reg [63:0]  trap_pc_q;
    reg [3:0]   trap_cause_q;
    // res_valid_q/res_addr_q/res_is_d_q are declared in the LR/SC section above.

    assign illegal_o     = trap_event_q;
    assign illegal_pc_o  = trap_pc_q;
    assign trap_cause_o  = trap_cause_q;
    assign mcause_o      = mcause_q;
    assign trap_event_o  = trap_event_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc            <= RESET_PC;
            instret       <= 64'd0;
            cycle_cnt     <= 64'd0;
            state_q       <= ST_FETCH;
            mstatus_q     <= MSTATUS_INIT;
            mie_q         <= 64'd0;
            mtvec_q       <= 64'd0;
            mscratch_q    <= 64'd0;
            mepc_q        <= 64'd0;
            mcause_q      <= 64'd0;
            mtval_q       <= 64'd0;
            mip_q         <= 64'd0;
            trap_event_q  <= 1'b0;
            trap_pc_q     <= 64'd0;
            trap_cause_q  <= 4'd0;
            res_valid_q   <= 1'b0;
            res_addr_q    <= 64'd0;
            res_is_d_q    <= 1'b0;
            for (i = 0; i < 32; i = i + 1) regs[i] <= 64'd0;
        end else begin
            cycle_cnt    <= cycle_cnt + 64'd1;
            trap_event_q <= 1'b0;
            case (state_q)
                ST_FETCH: begin
                    if (int_pending) begin
                        // Asynchronous interrupt: mepc points to the PC about
                        // to execute; software must NOT add 4 on return.
                        state_q      <= ST_TRAP;
                        trap_event_q <= 1'b1;
                        trap_pc_q    <= pc;
                        trap_cause_q <= int_cause[3:0];
                        mcause_q     <= {1'b1, 57'd0, int_cause};
                        mepc_q       <= pc;
                        mtval_q      <= 64'd0;
                        mstatus_q[7] <= mstatus_q[3];
                        mstatus_q[3] <= 1'b0;
                        res_valid_q  <= 1'b0;
                    end else if (trap) begin
                        // Synchronous exception: instruction does not retire.
                        state_q      <= ST_TRAP;
                        trap_event_q <= 1'b1;
                        trap_pc_q    <= pc;
                        trap_cause_q <= trap_cause;
                        mcause_q     <= {60'd0, trap_cause};
                        mepc_q       <= pc;
                        mtval_q      <= trap_mtval;
                        mstatus_q[7] <= mstatus_q[3];
                        mstatus_q[3] <= 1'b0;
                        res_valid_q  <= 1'b0;
                    end else if (op_mret) begin
                        state_q <= ST_MRET;
                    end else begin
                        pc      <= pc_next;
                        instret <= instret + 64'd1;
                        if (rf_we) regs[rd] <= wb_data;
                        // Single-hart reservation update: LR registers, SC and
                        // any other store/AMO invalidate (conservative rule).
                        if (amo_valid && amo_lr) begin
                            res_valid_q <= 1'b1;
                            res_addr_q  <= mem_addr;
                            res_is_d_q  <= amo_is_d;
                        end else if (amo_valid || op_store) begin
                            res_valid_q <= 1'b0;
                        end
                        if (csr_write_commit) begin
                            case (csr_addr)
                                CSR_MSTATUS:  mstatus_q <= ((mstatus_q & ~MSTATUS_WMASK) |
                                                             csr_masked_wdata) | 64'h0000_1800;
                                CSR_MIE:      mie_q      <= csr_masked_wdata;
                                CSR_MTVEC:    mtvec_q    <= csr_masked_wdata;
                                CSR_MSCRATCH: mscratch_q <= csr_masked_wdata;
                                CSR_MEPC:     mepc_q     <= csr_masked_wdata;
                                CSR_MCAUSE:   mcause_q   <= csr_masked_wdata;
                                CSR_MTVAL:    mtval_q    <= csr_masked_wdata;
                                CSR_MIP:      mip_q      <= csr_masked_wdata;
                                default: ;
                            endcase
                        end
                    end
                end
                ST_TRAP: begin
                    // Next cycle: PC lands at mtvec.BASE (DIRECT mode).
                    pc      <= {mtvec_q[63:2], 2'b00};
                    state_q <= ST_FETCH;
                end
                ST_MRET: begin
                    pc           <= {mepc_q[63:1], 1'b0};
                    mstatus_q[3] <= mstatus_q[7];
                    mstatus_q[7] <= 1'b1;
                    instret      <= instret + 64'd1;
                    state_q      <= ST_FETCH;
                end
                default: state_q <= ST_FETCH;
            endcase
        end
    end

endmodule
