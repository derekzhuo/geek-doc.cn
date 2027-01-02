// -----------------------------------------------------------------------------
// geek-soc RTL RM2: RV64IM single-cycle core (synthesizable SystemVerilog)
//
// Scope (RM2 milestone):
//   RV64I base integer: the same 50 instructions + fence (NOP) as rm1_core,
//   PLUS the RV64M integer multiply/divide extension (8 instructions,
//   opcode=0110011, funct7=0000001, funct3=000..111):
//     mul, mulh, mulhsu, mulhu, div, divu, rem, remu.
//   ecall/ebreak are treated as illegal instructions because RM2 has no CSR,
//   privilege mode, or trap vector.
//   NOT implemented: A, C, Zicsr, Zifencei, M/S/U privilege, trap handling,
//   Sv39, CLINT/PLIC/UART. See README.md and geek-soc/rtl/spec/BOUNDARY.md.
//
// Interface: identical to rm1_core (Harvard-style single-cycle memory ports,
// 8-bit byte strobes, illegal/trap observation ports, instret counter). The
// testbench wires both ports to one little-endian byte-addressed SRAM with
// combinational read so one instruction completes in exactly one clock cycle.
//
// Multiply implementation: a single unsigned 64x64 -> 128 product, corrected
// with conditional (rs x<< 64) subtractions for signed operand semantics.
// Divide implementation: unsigned magnitude division with sign restoration,
// covering the RISC-V divide-by-zero and INT64_MIN / -1 overflow rules.
// All operators are synthesizable; no $display/$random/system tasks in RTL.
// -----------------------------------------------------------------------------

module rm2_core #(
    parameter [63:0] RESET_PC = 64'h8000_0000
)(
    input  wire        clk,
    input  wire        rst_n,

    output wire [63:0] imem_addr_o,
    input  wire [31:0] imem_rdata_i,

    output wire [63:0] dmem_addr_o,
    output wire [63:0] dmem_wdata_o,
    output wire [7:0]  dmem_be_o,
    input  wire [63:0] dmem_rdata_i,

    output wire [63:0] pc_o,
    output wire        illegal_o,
    output wire [63:0] illegal_pc_o,
    output wire [3:0]  trap_cause_o,
    output wire [63:0] instret_o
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

    // ---- PC -----------------------------------------------------------------
    reg [63:0] pc;
    reg [63:0] pc_next;
    reg [63:0] instret;
    reg         halted;

    assign pc_o      = pc;
    assign instret_o = instret;

    // ---- Instruction fields -------------------------------------------------
    wire [31:0] inst   = imem_rdata_i;
    wire [6:0]  opcode = inst[6:0];
    wire [4:0]  rd     = inst[11:7];
    wire [2:0]  funct3 = inst[14:12];
    wire [4:0]  rs1    = inst[19:15];
    wire [4:0]  rs2    = inst[24:20];
    wire [6:0]  funct7 = inst[31:25];

    // Immediate parsing: I / S / B / U / J formats, sign-extended to 64 bits.
    wire [63:0] imm_i = {{52{inst[31]}}, inst[31:20]};
    wire [63:0] imm_s = {{52{inst[31]}}, inst[31:25], inst[11:7]};
    wire [63:0] imm_b = {{51{inst[31]}}, inst[31], inst[7],
                         inst[30:25], inst[11:8], 1'b0};
    wire [63:0] imm_u = {{32{inst[31]}}, inst[31:12], 12'b0};
    wire [63:0] imm_j = {{44{inst[31]}}, inst[19:12], inst[20],
                         inst[30:21], 1'b0};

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

    // RV64M lives in the R-type opcode space with funct7 = 0000001.
    wire op_m      = op_reg && (funct7 == 7'b0000001);
    wire op_rv64i_reg = op_reg && !op_m;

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
                    (op_branch && valid_branch) || op_fence;
    wire instr_illegal = !known_op || bad_i_shift || bad_w_shift ||
                         bad_reg || bad_reg32;

    // ---- Register file (x0 hardwired zero) ----------------------------------
    reg [63:0] regs [0:31];
    integer i;
    wire [63:0] rs1_val = (rs1 == 5'd0) ? 64'd0 : regs[rs1];
    wire [63:0] rs2_val = (rs2 == 5'd0) ? 64'd0 : regs[rs2];

    wire wb_rf = op_imm || op_imm32 || op_reg || op_reg32 ||
                 op_lui || op_auipc || op_jal || op_jalr || op_load;
    wire rf_we = wb_rf && !instr_illegal && (rd != 5'd0);

    function [63:0] sext32;
        input [31:0] v;
        begin
            sext32 = {{32{v[31]}}, v};
        end
    endfunction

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

    // ---- RV64M datapath: one unsigned product + sign corrections ------------
    // For signed operands a_s = a_u - a[63]*2^64 and b_s = b_u - b[63]*2^64:
    //   a_s * b_s = (a_u*b_u) - (a[63] ? b_u<<64 : 0)
    //                          - (b[63] ? a_u<<64 : 0)   (mod 2^128)
    //   a_s * b_u = (a_u*b_u) - (a[63] ? b_u<<64 : 0)   (mod 2^128)
    // The 2^128 term from (-2^64)*(-2^64) wraps to zero in 128 bits.
    wire [127:0] mul_uu = alu_a * alu_b;
    wire [63:0]  sub_a_hi = mul_uu[127:64] - (alu_a[63] ? alu_b : 64'd0);
    wire [63:0]  prod_ss  = sub_a_hi - (alu_b[63] ? alu_a : 64'd0); // mulh
    wire [63:0]  prod_su  = sub_a_hi;        // mulhsu
    wire [63:0]  prod_uu  = mul_uu[127:64];  // mulhu
    wire [63:0]  prod_low = mul_uu[63:0];    // mul

    // ---- RV64M divide/remainder: magnitude division + sign restore ----------
    wire [63:0] abs_a = alu_a[63] ? (~alu_a + 64'd1) : alu_a;
    wire [63:0] abs_b = alu_b[63] ? (~alu_b + 64'd1) : alu_b;
    wire        div_zero = (alu_b == 64'd0);
    wire        div_ovf  = (alu_a == 64'h8000_0000_0000_0000) &&
                           (alu_b == 64'hFFFF_FFFF_FFFF_FFFF);
    wire [63:0] q_mag = div_zero ? 64'd0 : (abs_a / abs_b);
    wire [63:0] r_mag = div_zero ? 64'd0 : (abs_a % abs_b);
    // divu/remu operate on the raw unsigned operands, not the signed magnitude.
    wire [63:0] q_uu  = div_zero ? 64'd0 : (alu_a / alu_b);
    wire [63:0] r_uu  = div_zero ? 64'd0 : (alu_a % alu_b);
    wire        q_neg = alu_a[63] ^ alu_b[63];
    wire [63:0] div_res  = div_zero ? 64'hFFFF_FFFF_FFFF_FFFF :
                           div_ovf  ? alu_a :
                           q_neg    ? (~q_mag + 64'd1) : q_mag;
    wire [63:0] rem_res  = div_zero ? alu_a :
                           alu_a[63] ? (~r_mag + 64'd1) : r_mag;

    // ---- ALU result mux -----------------------------------------------------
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

    // ---- Data memory address, byte strobes, load extension ------------------
    wire [63:0] mem_addr = rs1_val + ((op_store) ? imm_s : imm_i);
    wire [2:0]  byte_off = mem_addr[2:0];
    wire [63:0] shifted_rdata = dmem_rdata_i >> (8 * byte_off);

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

    wire [3:0] trap_cause = instr_illegal ? 4'd2 :
                            load_misalign ? 4'd4 :
                            store_misalign ? 4'd6 : 4'd0;
    wire trap = (trap_cause != 4'd0);

    assign dmem_addr_o = mem_addr;
    assign dmem_wdata_o = rs2_val << (8 * byte_off);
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
    assign dmem_be_o = (op_store && !trap) ? store_be : 8'h00;

    // ---- Writeback & branch resolution -------------------------------------
    wire [63:0] wb_data = op_load ? load_res :
                          (op_jal || op_jalr) ? (pc + 64'd4) : alu_res;

    wire branch_taken = op_branch &&
                        ((funct3 == 3'b000) ? (rs1_val == rs2_val) :
                         (funct3 == 3'b001) ? (rs1_val != rs2_val) :
                         (funct3 == 3'b100) ? ($signed(rs1_val) <  $signed(rs2_val)) :
                         (funct3 == 3'b101) ? ($signed(rs1_val) >= $signed(rs2_val)) :
                         (funct3 == 3'b110) ? (rs1_val <  rs2_val) :
                                              (rs1_val >= rs2_val));

    assign imem_addr_o = pc;

    always @* begin
        if (op_jal)      pc_next = pc + imm_j;
        else if (op_jalr) pc_next = (rs1_val + imm_i) & ~64'd1;
        else if (branch_taken) pc_next = pc + imm_b;
        else                   pc_next = pc + 64'd4;
    end

    // ---- Sequential state ---------------------------------------------------
    reg         trap_q;
    reg [63:0] trap_pc_q;
    reg [3:0]  trap_cause_q;

    assign illegal_o    = trap_q;
    assign illegal_pc_o = trap_pc_q;
    assign trap_cause_o = trap_cause_q;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc            <= RESET_PC;
            instret       <= 64'd0;
            halted        <= 1'b0;
            trap_q        <= 1'b0;
            trap_pc_q     <= 64'd0;
            trap_cause_q  <= 4'd0;
            for (i = 0; i < 32; i = i + 1) regs[i] <= 64'd0;
        end else if (!halted) begin
            if (trap) begin
                halted       <= 1'b1;
                trap_q       <= 1'b1;
                trap_pc_q    <= pc;
                trap_cause_q <= trap_cause;
            end else begin
                pc      <= pc_next;
                instret <= instret + 64'd1;
                if (rf_we) regs[rd] <= wb_data;
            end
        end
    end

endmodule
