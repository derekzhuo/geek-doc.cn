`timescale 1ns/1ps
// -----------------------------------------------------------------------------
// tb_riscv_simple_decoder.v
// 读取由 scripts/gen_vectors.py 独立生成的向量文件，对 riscv_simple_decoder
// 做逐条激励与逐位对拍。TB 本身不含任何译码期望逻辑。
//
// 向量文件每行：<instr 8 hex> <expected packed 32 hex>（低 100 位有效）
// 以 # 开头的行、空行会被跳过。
// -----------------------------------------------------------------------------
module tb_riscv_simple_decoder;

    reg  [31:0] instr;

    wire [6:0]  opcode;
    wire [2:0]  funct3;
    wire [6:0]  funct7;
    wire [4:0]  rs1;
    wire [4:0]  rs2;
    wire [4:0]  rd;
    wire [63:0] imm;
    wire        reg_we;
    wire        use_rs1;
    wire        use_rs2;
    wire        use_pc;
    wire        alu_src_imm;
    wire [3:0]  alu_op;
    wire        alu_w32;
    wire        mem_read;
    wire        mem_write;
    wire [1:0]  mem_size;
    wire        mem_unsigned;
    wire        branch;
    wire        branch_unsigned;
    wire        jal;
    wire        jalr;
    wire        sys;
    wire        illegal;

    riscv_simple_decoder dut (
        .instr           (instr),
        .opcode          (opcode),
        .funct3          (funct3),
        .funct7          (funct7),
        .rs1             (rs1),
        .rs2             (rs2),
        .rd              (rd),
        .imm             (imm),
        .reg_we          (reg_we),
        .use_rs1         (use_rs1),
        .use_rs2         (use_rs2),
        .use_pc          (use_pc),
        .alu_src_imm     (alu_src_imm),
        .alu_op          (alu_op),
        .alu_w32         (alu_w32),
        .mem_read        (mem_read),
        .mem_write       (mem_write),
        .mem_size        (mem_size),
        .mem_unsigned    (mem_unsigned),
        .branch          (branch),
        .branch_unsigned (branch_unsigned),
        .jal             (jal),
        .jalr            (jalr),
        .sys             (sys),
        .illegal         (illegal)
    );

    // 打包顺序与 gen_vectors.py 的 PACK_FIELDS 一致（100 位）
    wire [99:0] dut_bits = {
        illegal, reg_we, alu_src_imm, alu_op, alu_w32,
        mem_read, mem_write, mem_size, mem_unsigned,
        branch, branch_unsigned, jal, jalr, sys,
        use_rs1, use_rs2, use_pc, rs1, rs2, rd, imm
    };

    integer fd;
    integer rc;
    integer checks;
    integer fails;
    integer legal_n;
    integer illegal_n;
    integer zero_ctrl_ok;
    integer printed_err;

    reg [8*512-1:0] line;
    reg [8*256-1:0] vecfile;
    reg [31:0]      instr_v;
    reg [127:0]     exp_raw;
    reg [99:0]      exp_bits;

    initial begin
        instr = 32'd0;
        checks = 0;
        fails = 0;
        legal_n = 0;
        illegal_n = 0;
        zero_ctrl_ok = 0;
        printed_err = 0;

        if (!$value$plusargs("VEC=%s", vecfile))
            vecfile = "vectors/rv64i_subset_vectors.txt";

        fd = $fopen(vecfile, "r");
        if (fd == 0) begin
            $display("FATAL cannot open vector file %0s", vecfile);
            $display("RESULT=FAIL checks=0 fails=1");
            $finish;
        end
        $display("TB_BEGIN vector_file=%0s", vecfile);

        while (!$feof(fd)) begin
            line = {8*512{1'b0}};
            if ($fgets(line, fd) != 0) begin
                rc = $sscanf(line, "%h %h", instr_v, exp_raw);
                if (rc == 2) begin
                    instr = instr_v;
                    #1;
                    checks = checks + 1;
                    exp_bits = exp_raw[99:0];
                    if (dut_bits !== exp_bits) begin
                        fails = fails + 1;
                        if (printed_err < 12) begin
                            printed_err = printed_err + 1;
                            $display("MISMATCH #%0d instr=%08h got=%025h exp=%025h",
                                     checks, instr_v, dut_bits, exp_bits);
                        end
                    end
                    if (exp_bits[99]) begin
                        illegal_n = illegal_n + 1;
                        // 非法指令：除 rs1/rs2/rd 诊断切片外，全部动作控制必须为 0
                        if ((dut_bits[98:79] == 20'd0) && (dut_bits[63:0] == 64'd0))
                            zero_ctrl_ok = zero_ctrl_ok + 1;
                    end else begin
                        legal_n = legal_n + 1;
                    end
                end
            end
        end
        $fclose(fd);

        if ((checks == 0) || (fails != 0) || (zero_ctrl_ok != illegal_n)) begin
            $display("TB_DONE checks=%0d fails=%0d legal=%0d illegal=%0d illegal_zero_ctrl=%0d",
                     checks, fails, legal_n, illegal_n, zero_ctrl_ok);
            $display("RESULT=FAIL checks=%0d fails=%0d", checks, fails);
        end else begin
            $display("TB_DONE checks=%0d fails=%0d legal=%0d illegal=%0d illegal_zero_ctrl=%0d",
                     checks, fails, legal_n, illegal_n, zero_ctrl_ok);
            $display("RESULT=PASS checks=%0d fails=%0d legal=%0d illegal=%0d",
                     checks, fails, legal_n, illegal_n);
        end
        $finish;
    end
endmodule
