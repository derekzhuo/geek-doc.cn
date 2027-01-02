// -----------------------------------------------------------------------------
// RM4 red control: run the very same RM4 firmware (195 cases) on the old RM3
// (RV64IM + Zicsr/trap, no RV64A) core. The first A-extension instruction
// (amoswap.w at T130) must trip illegal (cause=2), never reaching finisher.
// Compile with ../rm3-csr-trap/rtl/rm3_core.sv substituted for rtl/rm4_core.sv.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module rm4_red_tb;

    localparam integer MEM_WORDS = 16384;
    localparam [63:0]  RAM_TAG   = 46'h2000;
    localparam [63:0]  FINISHER  = 64'h0010_0000;

    reg         clk = 1'b0;
    reg         rst_n = 1'b0;
    wire [63:0] imem_addr;
    wire [31:0] imem_rdata;
    wire [63:0] dmem_addr;
    wire [63:0] dmem_wdata;
    wire [7:0]  dmem_be;
    wire [63:0] dmem_rdata;
    wire [63:0] pc;
    wire        illegal;
    wire [63:0] illegal_pc;
    wire [3:0]  trap_cause;
    wire [63:0] instret;

    reg [63:0] mem [0:MEM_WORDS-1];
    wire fault_in_ram = (illegal_pc[63:18] == RAM_TAG);
    wire [63:0] ifault_word = fault_in_ram ? mem[(illegal_pc[17:3])] : 64'd0;
    wire [31:0] fault_inst = illegal_pc[2] ? ifault_word[63:32] : ifault_word[31:0];
    wire is_amo_inst = (fault_inst[6:0] == 7'b0101111);
    integer    j;
    integer    cycles = 0;
    integer    exp_pass, exp_fail;
    reg [63:0] sig [0:6143];
    reg [63:0] exit_code;

    rm3_core #(.RESET_PC(64'h8000_0000)) dut (
        .clk(clk), .rst_n(rst_n),
        .imem_addr_o(imem_addr), .imem_rdata_i(imem_rdata),
        .dmem_addr_o(dmem_addr), .dmem_wdata_o(dmem_wdata),
        .dmem_be_o(dmem_be), .dmem_rdata_i(dmem_rdata),
        .pc_o(pc), .illegal_o(illegal), .illegal_pc_o(illegal_pc),
        .trap_cause_o(trap_cause), .instret_o(instret)
    );

    wire in_ram_i = (imem_addr[63:18] == RAM_TAG);
    wire [63:0] iword = in_ram_i ? mem[(imem_addr[17:3])] : 64'd0;
    assign imem_rdata = imem_addr[2] ? iword[63:32] : iword[31:0];

    wire in_ram_d = (dmem_addr[63:18] == RAM_TAG);
    assign dmem_rdata = in_ram_d ? mem[(dmem_addr[17:3])] : 64'd0;

    always #5 clk = ~clk;

    // Same posedge NBA SRAM commit convention as rm4_tb.sv.
    always @(posedge clk) begin
        if (dmem_be != 8'h00 && in_ram_d) begin
            for (j = 0; j < 8; j = j + 1) begin
                if (dmem_be[j]) begin
                    mem[dmem_addr[17:3]][j*8 +: 8] <= dmem_wdata[j*8 +: 8];
                end
            end
        end
    end

    task automatic load_signature;
        integer k;
        begin
            for (k = 0; k < 6144; k = k + 1) sig[k] = mem[8192 + k];
        end
    endtask

    task automatic report_signature;
        integer id;
        integer base_word;
        begin
            $display("=== RM4 RED SIGNATURE (RM3 core) ===");
            $display("magic  = 0x%016h", sig[0]);
            $display("tests  = %0d", sig[1]);
            $display("passes = %0d", sig[2]);
            $display("fails  = %0d", sig[3]);
            exp_pass = 0;
            exp_fail = 0;
            for (id = 1; id <= 129; id = id + 1) begin
                if (id != 41) begin
                    base_word = 5 + id * 4;
                    if (sig[base_word] == id) begin
                        if (sig[base_word + 1] == 1) exp_pass = exp_pass + 1;
                        else exp_fail = exp_fail + 1;
                    end
                end
            end
            $display("RM3_REGRESSION_SUMMARY cases=129 passes=%0d fails=%0d",
                     exp_pass, exp_fail);
        end
    endtask

    initial begin
        $readmemh("build/firmware.hex", mem);
        rst_n = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        $display("RM4 RED sim start: RM4 firmware (RV64A) on RM3 core (no RV64A)");

        forever begin
            @(posedge clk);
            #1;
            cycles = cycles + 1;

            // RM3 intentionally triggers 8 traps (ecall/ebreak/illegal/MTIP);
            // halt only on the first RV64A opcode trapped as illegal cause=2.
            if (illegal && (trap_cause == 4'd2) && is_amo_inst) begin
                $display("ILLEGAL pc=0x%016h cause=%0d inst=0x%08h (RV64A opcode 0101111)",
                         illegal_pc, trap_cause, fault_inst);
                exit_code = 32'd2;
                load_signature();
                report_signature();
                $display("INSTRET %0d CYCLES %0d", instret, cycles);
                $display("RED_EXIT_CODE %0d (RV64A missing -> illegal)", exit_code);
                $finish;
            end

            if (dmem_be != 8'h00 && dmem_addr == FINISHER) begin
                $display("UNEXPECTED FINISHER value=0x%016h", dmem_wdata);
                load_signature();
                report_signature();
                $display("RED_EXIT_CODE 97 (RM3 unexpectedly completed RM4 probe)");
                $finish;
            end

            if (cycles > 200000) begin
                $display("TIMEOUT after %0d cycles pc=0x%016h", cycles, pc);
                $display("RED_EXIT_CODE 99");
                $finish;
            end
        end
    end

endmodule
