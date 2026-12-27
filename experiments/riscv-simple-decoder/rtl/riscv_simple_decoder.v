`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// riscv_simple_decoder.v
// RV64I 子集的组合逻辑指令译码器（仅 32 位基础编码，不含 C 压缩指令）。
//
// 输入：instr[31:0]
// 输出：字段切片 + 立即数 + 控制信号；任何不在本子集内的编码一律拉高 illegal，
//       同时把全部动作类控制输出清零（不会静默当成 NOP 执行）。
//
// 支持：LUI / AUIPC / OP-IMM / OP-IMM-32 / OP / OP-32 / LOAD / STORE /
//       BRANCH / JAL / JALR / SYSTEM(ECALL, EBREAK)
// 不支持（illegal=1）：FENCE、CSR、M/A/C/F/D 等扩展与所有保留编码。
// -----------------------------------------------------------------------------
module riscv_simple_decoder (
    input  wire [31:0] instr,

    // 原始字段切片（任何编码都原样透出，便于调试与追踪）
    output wire [6:0]  opcode,
    output wire [2:0]  funct3,
    output wire [6:0]  funct7,
    output wire [4:0]  rs1,
    output wire [4:0]  rs2,
    output wire [4:0]  rd,

    // 译码结果
    output reg  [63:0] imm,
    output reg         reg_we,          // 写回 rd
    output reg         use_rs1,         // 需要读 rs1
    output reg         use_rs2,         // 需要读 rs2
    output reg         use_pc,          // ALU 操作数 A 选择 pc（AUIPC / JAL）
    output reg         alu_src_imm,     // ALU 操作数 B 选择 imm，否则选 rs2
    output reg  [3:0]  alu_op,
    output reg         alu_w32,         // W 字操作：低 32 位运算后符号扩展
    output reg         mem_read,
    output reg         mem_write,
    output reg  [1:0]  mem_size,        // 00 byte / 01 half / 10 word / 11 double
    output reg         mem_unsigned,    // LBU / LHU / LWU
    output reg         branch,
    output reg         branch_unsigned, // BLTU / BGEU
    output reg         jal,
    output reg         jalr,
    output reg         sys,             // ECALL / EBREAK
    output reg         illegal
);

    // ALU 操作编码（与 alu_simple 等下游约定一致）
    localparam [3:0] ALU_ADD  = 4'd0;
    localparam [3:0] ALU_SUB  = 4'd1;
    localparam [3:0] ALU_SLT  = 4'd2;
    localparam [3:0] ALU_SLTU = 4'd3;
    localparam [3:0] ALU_XOR  = 4'd4;
    localparam [3:0] ALU_OR   = 4'd5;
    localparam [3:0] ALU_AND  = 4'd6;
    localparam [3:0] ALU_SLL  = 4'd7;
    localparam [3:0] ALU_SRL  = 4'd8;
    localparam [3:0] ALU_SRA  = 4'd9;

    // RV64I 主操作码
    localparam [6:0] OP_LUI    = 7'b0110111;
    localparam [6:0] OP_AUIPC  = 7'b0010111;
    localparam [6:0] OP_JAL    = 7'b1101111;
    localparam [6:0] OP_JALR   = 7'b1100111;
    localparam [6:0] OP_BRANCH = 7'b1100011;
    localparam [6:0] OP_LOAD   = 7'b0000011;
    localparam [6:0] OP_STORE  = 7'b0100011;
    localparam [6:0] OP_IMM    = 7'b0010011;
    localparam [6:0] OP_IMM32  = 7'b0011011;
    localparam [6:0] OP_REG    = 7'b0110011;
    localparam [6:0] OP_REG32  = 7'b0111011;
    localparam [6:0] OP_SYSTEM = 7'b1110011;

    wire [6:0] f_opcode = instr[6:0];
    wire [4:0] f_rd     = instr[11:7];
    wire [2:0] f_funct3 = instr[14:12];
    wire [4:0] f_rs1    = instr[19:15];
    wire [4:0] f_rs2    = instr[24:20];
    wire [6:0] f_funct7 = instr[31:25];
    wire [5:0] f_funct6 = instr[31:26];
    wire [11:0] f_imm12 = instr[31:20];

    assign opcode = f_opcode;
    assign funct3 = f_funct3;
    assign funct7 = f_funct7;
    assign rs1    = f_rs1;
    assign rs2    = f_rs2;
    assign rd     = f_rd;

    // 五种立即数格式（RISC-V 非压缩规范布局，统一符号扩展到 64 位）
    wire [63:0] imm_i = {{52{instr[31]}}, instr[31:20]};
    wire [63:0] imm_s = {{52{instr[31]}}, instr[31:25], instr[11:7]};
    wire [63:0] imm_b = {{51{instr[31]}}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0};
    wire [63:0] imm_u = {{32{instr[31]}}, instr[31:12], 12'b0};
    wire [63:0] imm_j = {{43{instr[31]}}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0};

    always @* begin
        // 安全默认值：非法指令时全部动作类控制保持清零（等同“不产生副作用”）
        imm            = 64'd0;
        reg_we         = 1'b0;
        use_rs1        = 1'b0;
        use_rs2        = 1'b0;
        use_pc         = 1'b0;
        alu_src_imm    = 1'b0;
        alu_op         = ALU_ADD;
        alu_w32        = 1'b0;
        mem_read       = 1'b0;
        mem_write      = 1'b0;
        mem_size       = 2'b00;
        mem_unsigned   = 1'b0;
        branch         = 1'b0;
        branch_unsigned= 1'b0;
        jal            = 1'b0;
        jalr           = 1'b0;
        sys            = 1'b0;
        illegal        = 1'b0;

        case (f_opcode)
            OP_LUI: begin
                reg_we      = 1'b1;
                alu_src_imm = 1'b1;
                alu_op      = ALU_ADD;
                imm         = imm_u;
            end

            OP_AUIPC: begin
                reg_we      = 1'b1;
                use_pc      = 1'b1;
                alu_src_imm = 1'b1;
                alu_op      = ALU_ADD;
                imm         = imm_u;
            end

            OP_JAL: begin
                reg_we      = 1'b1;
                use_pc      = 1'b1;
                alu_src_imm = 1'b1;
                alu_op      = ALU_ADD;
                imm         = imm_j;
                jal         = 1'b1;
            end

            OP_JALR: begin
                // JALR 的 funct3 必须是 000，其余组合保留
                if (f_funct3 == 3'b000) begin
                    reg_we      = 1'b1;
                    use_rs1     = 1'b1;
                    alu_src_imm = 1'b1;
                    alu_op      = ALU_ADD;
                    imm         = imm_i;
                    jalr        = 1'b1;
                end else begin
                    illegal = 1'b1;
                end
            end

            OP_BRANCH: begin
                // 分支 funct3：000/001/100/101/110/111 合法；010/011 保留
                if (f_funct3 == 3'b010 || f_funct3 == 3'b011) begin
                    illegal = 1'b1;
                end else begin
                    use_rs1         = 1'b1;
                    use_rs2         = 1'b1;
                    alu_op          = ALU_SUB;
                    imm             = imm_b;
                    branch          = 1'b1;
                    branch_unsigned = (f_funct3 == 3'b110) || (f_funct3 == 3'b111);
                end
            end

            OP_LOAD: begin
                // LOAD funct3：000 LB, 001 LH, 010 LW, 011 LD, 100 LBU, 101 LHU, 110 LWU; 111 保留
                if (f_funct3 == 3'b111) begin
                    illegal = 1'b1;
                end else begin
                    reg_we      = 1'b1;
                    use_rs1     = 1'b1;
                    alu_src_imm = 1'b1;
                    alu_op      = ALU_ADD;
                    imm         = imm_i;
                    mem_read    = 1'b1;
                    mem_size    = f_funct3[1:0];
                    mem_unsigned= f_funct3[2];
                end
            end

            OP_STORE: begin
                // STORE funct3：000 SB, 001 SH, 010 SW, 011 SD; 1xx 保留
                if (f_funct3[2]) begin
                    illegal = 1'b1;
                end else begin
                    use_rs1     = 1'b1;
                    use_rs2     = 1'b1;
                    alu_src_imm = 1'b1;
                    alu_op      = ALU_ADD;
                    imm         = imm_s;
                    mem_write   = 1'b1;
                    mem_size    = f_funct3[1:0];
                end
            end

            OP_IMM: begin
                // 普通 ALU 立即数指令：imm[11:0] 任意（不做 funct7 检查）
                reg_we      = 1'b1;
                use_rs1     = 1'b1;
                alu_src_imm = 1'b1;
                imm         = imm_i;
                case (f_funct3)
                    3'b000: alu_op = ALU_ADD;  // ADDI
                    3'b010: alu_op = ALU_SLT;  // SLTI
                    3'b011: alu_op = ALU_SLTU; // SLTIU
                    3'b100: alu_op = ALU_XOR;  // XORI
                    3'b110: alu_op = ALU_OR;   // ORI
                    3'b111: alu_op = ALU_AND;  // ANDI
                    3'b001: begin              // SLLI
                        if (f_funct6 == 6'b000000) alu_op = ALU_SLL;
                        else illegal = 1'b1;
                    end
                    3'b101: begin              // SRLI / SRAI
                        if (f_funct6 == 6'b000000)      alu_op = ALU_SRL;
                        else if (f_funct6 == 6'b010000) alu_op = ALU_SRA;
                        else illegal = 1'b1;
                    end
                endcase
            end

            OP_IMM32: begin
                // RV64I 的 32 位字立即数指令
                reg_we      = 1'b1;
                use_rs1     = 1'b1;
                alu_src_imm = 1'b1;
                alu_w32     = 1'b1;
                imm         = imm_i;
                case (f_funct3)
                    3'b000: alu_op = ALU_ADD;  // ADDIW（bits 31:20 是 imm，不检查 funct7）
                    3'b001: begin              // SLLIW：funct7 必须 0000000
                        if (f_funct7 == 7'b0000000) alu_op = ALU_SLL;
                        else illegal = 1'b1;
                    end
                    3'b101: begin              // SRLIW / SRAIW
                        if (f_funct7 == 7'b0000000)      alu_op = ALU_SRL;
                        else if (f_funct7 == 7'b0100000) alu_op = ALU_SRA;
                        else illegal = 1'b1;
                    end
                    default: illegal = 1'b1;
                endcase
            end

            OP_REG: begin
                // 寄存器-寄存器运算：funct7 仅 0000000 与 0100000 合法
                reg_we      = 1'b1;
                use_rs1     = 1'b1;
                use_rs2     = 1'b1;
                alu_src_imm = 1'b0;
                if (f_funct7 == 7'b0000000) begin
                    case (f_funct3)
                        3'b000: alu_op = ALU_ADD;  // ADD
                        3'b001: alu_op = ALU_SLL;  // SLL
                        3'b010: alu_op = ALU_SLT;  // SLT
                        3'b011: alu_op = ALU_SLTU; // SLTU
                        3'b100: alu_op = ALU_XOR;  // XOR
                        3'b101: alu_op = ALU_SRL;  // SRL
                        3'b110: alu_op = ALU_OR;   // OR
                        3'b111: alu_op = ALU_AND;  // AND
                    endcase
                end else if (f_funct7 == 7'b0100000) begin
                    case (f_funct3)
                        3'b000: alu_op = ALU_SUB;  // SUB
                        3'b101: alu_op = ALU_SRA;  // SRA
                        default: illegal = 1'b1;
                    endcase
                end else begin
                    illegal = 1'b1;                // 含 M 扩展 funct7=0000001
                end
            end

            OP_REG32: begin
                // 寄存器-寄存器字运算：只定义 funct3 的 000/001/101
                reg_we      = 1'b1;
                use_rs1     = 1'b1;
                use_rs2     = 1'b1;
                alu_src_imm = 1'b0;
                alu_w32     = 1'b1;
                if (f_funct7 == 7'b0000000) begin
                    case (f_funct3)
                        3'b000: alu_op = ALU_ADD;  // ADDW
                        3'b001: alu_op = ALU_SLL;  // SLLW
                        3'b101: alu_op = ALU_SRL;  // SRLW
                        default: illegal = 1'b1;
                    endcase
                end else if (f_funct7 == 7'b0100000) begin
                    case (f_funct3)
                        3'b000: alu_op = ALU_SUB;  // SUBW
                        3'b101: alu_op = ALU_SRA;  // SRAW
                        default: illegal = 1'b1;
                    endcase
                end else begin
                    illegal = 1'b1;
                end
            end

            OP_SYSTEM: begin
                // 本子集只接受 ECALL / EBREAK；CSR 属 Zicsr，其余按非法处理
                if (f_funct3 == 3'b000 && f_rd == 5'd0 && f_rs1 == 5'd0 &&
                    (f_imm12 == 12'h000 || f_imm12 == 12'h001)) begin
                    sys = 1'b1;
                end else begin
                    illegal = 1'b1;
                end
            end

            default: begin
                illegal = 1'b1;  // 未支持的 opcode（含 FENCE、M/A/C/F/D 等）
            end
        endcase

        // 非法指令统一收口：不论在哪个分支里先写了什么，只要 illegal=1，
        // 所有动作类控制与立即数一律清零，绝不带着半截控制信号往下游走。
        if (illegal) begin
            imm             = 64'd0;
            reg_we          = 1'b0;
            use_rs1         = 1'b0;
            use_rs2         = 1'b0;
            use_pc          = 1'b0;
            alu_src_imm     = 1'b0;
            alu_op          = ALU_ADD;
            alu_w32         = 1'b0;
            mem_read        = 1'b0;
            mem_write       = 1'b0;
            mem_size        = 2'b00;
            mem_unsigned    = 1'b0;
            branch          = 1'b0;
            branch_unsigned = 1'b0;
            jal             = 1'b0;
            jalr            = 1'b0;
            sys             = 1'b0;
        end
    end
endmodule
