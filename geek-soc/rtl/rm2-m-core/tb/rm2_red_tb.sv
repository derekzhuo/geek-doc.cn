// -----------------------------------------------------------------------------
// RM2 red control: run the very same RV64IM firmware on the old RM1 (RV64I-only)
// core. The first RV64M instruction must trip illegal (mcause-like cause=2).
// Compile with ../rm1-core/rtl/rm1_core.sv substituted for rtl/rm2_core.sv.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module rm2_red_tb;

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
    integer    j;
    integer    cycles = 0;
    integer    exp_pass, exp_fail;
    reg [63:0] sig [0:383];
    reg [63:0] exit_code;

    rm1_core #(.RESET_PC(64'h8000_0000)) dut (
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

    task automatic load_signature;
        integer k;
        begin
            for (k = 0; k < 384; k = k + 1) sig[k] = mem[8192 + k];
        end
    endtask

    task automatic report_signature;
        integer id;
        integer base_word;
        begin
            $display("=== RM2 RED SIGNATURE (RM1 core) ===");
            $display("magic  = 0x%016h", sig[0]);
            $display("tests  = %0d", sig[1]);
            $display("passes = %0d", sig[2]);
            $display("fails  = %0d", sig[3]);
            exp_pass = 0;
            exp_fail = 0;
            for (id = 1; id <= 80; id = id + 1) begin
                if (id != 41) begin
                    base_word = 5 + id * 4;
                    if (sig[base_word] == id) begin
                        if (sig[base_word + 1] == 1) exp_pass = exp_pass + 1;
                        else exp_fail = exp_fail + 1;
                    end
                end
            end
            $display("SIGNATURE_SUMMARY tests=%0d passes=%0d fails=%0d",
                     sig[1], exp_pass, exp_fail);
        end
    endtask

    initial begin
        $readmemh("build/firmware.hex", mem);
        rst_n = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        $display("RM2 RED sim start: RV64IM firmware on RV64I-only RM1 core");

        forever begin
            @(posedge clk);
            #1;
            cycles = cycles + 1;

            if (illegal) begin
                $display("ILLEGAL pc=0x%016h cause=%0d", illegal_pc, trap_cause);
                exit_code = 32'd2;
                load_signature();
                report_signature();
                $display("INSTRET %0d CYCLES %0d", instret, cycles);
                $display("RED_EXIT_CODE %0d (M extension missing -> illegal)", exit_code);
                $finish;
            end

            if (dmem_be != 8'h00 && dmem_addr == FINISHER) begin
                $display("UNEXPECTED FINISHER value=0x%016h", dmem_wdata);
                load_signature();
                report_signature();
                $display("RED_EXIT_CODE 97 (RM1 unexpectedly completed RV64M probe)");
                $finish;
            end

            if (dmem_be != 8'h00 && in_ram_d) begin
                for (j = 0; j < 8; j = j + 1) begin
                    if (dmem_be[j]) begin
                        mem[dmem_addr[17:3]][j*8 +: 8] = dmem_wdata[j*8 +: 8];
                    end
                end
            end

            if (cycles > 200000) begin
                $display("TIMEOUT after %0d cycles pc=0x%016h", cycles, pc);
                $display("RED_EXIT_CODE 99");
                $finish;
            end
        end
    end

endmodule
