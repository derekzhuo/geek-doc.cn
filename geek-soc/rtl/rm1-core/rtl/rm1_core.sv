// -----------------------------------------------------------------------------
// geek-soc RTL RM1: RV64I single-cycle core (synthesizable SystemVerilog)
//
// Scope (RM1 milestone):
//   RV64I base integer: 50 arithmetic/branch/jump/load/store instructions +
//   fence (NOP). ecall/ebreak are treated as illegal instructions because
//   RM1 has no CSR, privilege mode, or trap vector.
//   NOT implemented: M, A, C, Zicsr, Zifencei, M/S/U privilege, trap handling,
//   Sv39, CLINT/PLIC/UART. See BOUNDARY.md.
//
// Interface: Harvard-style single-cycle memory ports. The testbench wires both
// ports to one little-endian byte-addressed SRAM with combinational read so one
// instruction completes in exactly one clock cycle.
// -----------------------------------------------------------------------------

module rm1_core #(
    parameter logic [63:0] RESET_PC = 64'h8000_0000
)(
    input  logic        clk,
    input  logic        rst_n,

    output logic [63:0] imem_addr_o,
    input  logic [31:0] imem_rdata_i,

    output logic [63:0] dmem_addr_o,
    output logic [63:0] dmem_wdata_o,
    output logic [7:0]  dmem_be_o,
    input  logic [63:0] dmem_rdata_i,

    output logic [63:0] pc_o,
    output logic        illegal_o,
    output logic [63:0] illegal_pc_o,
    output logic [3:0]  trap_cause_o,
    output logic [63:0] instret_o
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

    // ---- PC -----------------------------------------------------------------
    logic [63:0] pc;
    logic [63:0] pc_next;
    logic [63:0] instret;
    logic        halted;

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
    // RV64I: U-type 32-bit value is sign-extended to 64 bits.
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

    wire valid_branch = (funct3 == 3'b000) || (funct3 == 3'b001) ||
                        (funct3 == 3'b100) || (funct3 == 3'b101) ||
                        (funct3 == 3'b110) || (funct3 == 3'b111);
    wire valid_load   = (funct3 <= 3'b110);
    wire valid_store  = (funct3 <= 3'b011);
    // RV64I 64-bit shifts: inst[31:26] is 000000 (slli/srli) or 010000 (srai),
    // while inst[25:20] is the 6-bit shamt (bit25 lives in funct7[0]).
    wire valid_i_shamt = (funct7[6:1] == 6'b000000) ||
                         (funct7[6:1] == 6'b010000);
    // RV64I W shifts: inst[24:20] is the 5-bit shamt, so funct7 is 0000000
    // (slliw/srliw) or 0100000 (sraiw).
    wire valid_w_shamt = (funct7 == 7'b0000000) ||
                         (funct7 == 7'b0100000);

    wire bad_i_shift = op_imm &&
                       ((funct3 == 3'b001) || (funct3 == 3'b101)) &&
                       !valid_i_shamt;
    wire bad_w_shift = op_imm32 &&
                       ((funct3 == 3'b001) || (funct3 == 3'b101)) &&
                       !valid_w_shamt;
    wire bad_reg = op_reg &&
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
    wire [63:0] rs1_val = (rs1 == 5'd0) ? 64'd0 : regs[rs1];
    wire [63:0] rs2_val = (rs2 == 5'd0) ? 64'd0 : regs[rs2];

    wire wb_rf = op_imm || op_imm32 || op_reg || op_reg32 ||
                 op_lui || op_auipc || op_jal || op_jalr || op_load;
    wire rf_we_raw = wb_rf && !instr_illegal;
    // Error-injection switch: RM1_MUTANT_WE breaks the write-enable path.
    wire rf_we = `ifdef RM1_MUTANT_WE
                     1'b0;
                 `else
                     rf_we_raw && (rd != 5'd0);
                 `endif

    function automatic [63:0] sext32(input [31:0] v);
        sext32 = {{32{v[31]}}, v};
    endfunction

    // ---- ALU ----------------------------------------------------------------
    logic [4:0]  alu_op;
    logic [63:0] alu_a;
    logic [63:0] alu_b;
    logic [63:0] alu_res;

    always_comb begin
        alu_op = ALU_ADD;
        if (op_reg || op_reg32) begin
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

    // Error-injection switch RM1_MUTANT_DECODE is applied at the end of this
    // always_comb block: it corrupts funct7[5] decode, turning sub/subw/sra/sraw
    // into add/addw/srl/srlw.

    always_comb begin
        alu_res = 64'd0;
        case (alu_op)
            ALU_ADD:  alu_res = alu_a + alu_b;
            ALU_SUB:  alu_res = alu_a - alu_b;
            ALU_SLL:  alu_res = alu_a << alu_b[5:0];
            ALU_SLT:  alu_res = ($signed(alu_a) < $signed(alu_b)) ? 64'd1 : 64'd0;
            ALU_SLTU: alu_res = (alu_a < alu_b) ? 64'd1 : 64'd0;
            ALU_XOR:  alu_res = alu_a ^ alu_b;
            ALU_SRL:  alu_res = alu_a >> alu_b[5:0];
            ALU_SRA:  alu_res = $signed(alu_a) >>> alu_b[5:0];
            ALU_OR:   alu_res = alu_a | alu_b;
            ALU_AND:  alu_res = alu_a & alu_b;
            ALU_ADDW: alu_res = sext32(alu_a[31:0] + alu_b[31:0]);
            ALU_SUBW: alu_res = sext32(alu_a[31:0] - alu_b[31:0]);
            ALU_SLLW: alu_res = sext32(alu_a[31:0] << alu_b[4:0]);
            ALU_SRLW: alu_res = sext32(alu_a[31:0] >> alu_b[4:0]);
            ALU_SRAW: alu_res = sext32($signed(alu_a[31:0]) >>> alu_b[4:0]);
            default:  alu_res = 64'd0;
        endcase
        // Apply the injected decode fault only to the affected ALU ops.
        `ifdef RM1_MUTANT_DECODE
        if (alu_op == ALU_SUB)  alu_res = alu_a + alu_b;
        if (alu_op == ALU_SUBW) alu_res = sext32(alu_a[31:0] + alu_b[31:0]);
        if (alu_op == ALU_SRA)  alu_res = alu_a >> alu_b[5:0];
        if (alu_op == ALU_SRAW) alu_res = sext32(alu_a[31:0] >> alu_b[4:0]);
        `endif
    end

    // ---- Data memory address, byte strobes, load extension ------------------
    wire [63:0] mem_addr = rs1_val + ((op_store) ? imm_s : imm_i);
    wire [2:0]  byte_off = mem_addr[2:0];
    wire [63:0] shifted_rdata = dmem_rdata_i >> (8 * byte_off);

    logic [63:0] load_res;
    always_comb begin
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
    // Byte lane mask: sb = 0x01<<off, sh = 0x03<<off,
    // sw = 0x0F<<off, sd = 0xFF.
    logic [7:0] store_be;
    always_comb begin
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

    always_comb begin
        if (op_jal)      pc_next = pc + imm_j;
        else if (op_jalr) pc_next = (rs1_val + imm_i) & ~64'd1;
        else if (branch_taken) pc_next = pc + imm_b;
        else                   pc_next = pc + 64'd4;
    end

    // ---- Sequential state ---------------------------------------------------
    logic        trap_q;
    logic [63:0] trap_pc_q;
    logic [3:0]  trap_cause_q;

    assign illegal_o    = trap_q;
    assign illegal_pc_o = trap_pc_q;
    assign trap_cause_o = trap_cause_q;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc            <= RESET_PC;
            instret       <= 64'd0;
            halted        <= 1'b0;
            trap_q        <= 1'b0;
            trap_pc_q     <= 64'd0;
            trap_cause_q  <= 4'd0;
            for (int i = 0; i < 32; i = i + 1) regs[i] <= 64'd0;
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
