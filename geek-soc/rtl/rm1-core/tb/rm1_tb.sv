// -----------------------------------------------------------------------------
// RM1 firmware testbench: loads the exact same bare-metal binary as QEMU,
// observes the sifive test finisher exit code and dumps the signature block.
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module rm1_tb;

    localparam integer MEM_WORDS = 16384;  // 128 KiB: 0x80000000..0x8001FFFF
    localparam [63:0]  RAM_TAG   = 46'h2000; // 0x80000000 >> 18
    localparam [63:0]  FINISHER  = 64'h0010_0000;

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic [63:0] imem_addr;
    logic [31:0] imem_rdata;
    logic [63:0] dmem_addr;
    logic [63:0] dmem_wdata;
    logic [7:0]  dmem_be;
    logic [63:0] dmem_rdata;
    logic [63:0] pc;
    logic        illegal;
    logic [63:0] illegal_pc;
    logic [3:0]  trap_cause;
    logic [63:0] instret;

    reg [63:0] mem [0:MEM_WORDS-1];
    integer    fd;
    integer    i, j;
    integer    cycles = 0;
    integer    exp_pass, exp_fail;
    logic [63:0] sig [0:255];
    logic [63:0] exit_code;
    logic        done = 1'b0;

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

    task automatic dump_signature;
        integer k;
        begin
            fd = $fopen("results/rtl-signature.hex", "w");
            for (k = 0; k < 256; k = k + 1) begin
                sig[k] = mem[8192 + k]; // 0x80010000 = base + 0x10000 = word 8192
                $fwrite(fd, "%016h\n", sig[k]);
            end
            $fclose(fd);
        end
    endtask

    task automatic report_signature;
        integer id;
        integer base_word;
        begin
            $display("=== RM1 RTL SIGNATURE ===");
            $display("magic  = 0x%016h", sig[0]);
            $display("tests  = %0d", sig[1]);
            $display("passes = %0d", sig[2]);
            $display("fails  = %0d", sig[3]);
            $display("done   = 0x%016h", sig[4]);
            exp_pass = 0;
            exp_fail = 0;
            for (id = 1; id <= 55; id = id + 1) begin
                if (id == 41) continue; // Zifencei fence.i, out of RM1 scope
                base_word = 5 + id * 4;
                if (sig[base_word] == id) begin
                    if (sig[base_word + 1] == 1) exp_pass = exp_pass + 1;
                    else exp_fail = exp_fail + 1;
                    $display("TEST T%0d %s got=0x%016h exp=0x%016h",
                             id, sig[base_word + 1] ? "PASS" : "FAIL",
                             sig[base_word + 2], sig[base_word + 3]);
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
        $display("RM1 RTL sim start: RESET_PC=0x%016h", pc);

        forever begin
            @(posedge clk);
            #1;
            cycles = cycles + 1;

            if (illegal) begin
                $display("ILLEGAL pc=0x%016h cause=%0d", illegal_pc, trap_cause);
                exit_code = 32'd2;
                dump_signature();
                report_signature();
                $display("RM1_EXIT_CODE %0d (illegal/trap)", exit_code);
                done = 1'b1;
                $finish;
            end

            if (dmem_be != 8'h00 && dmem_addr == FINISHER) begin
                exit_code = (dmem_wdata >> 16) & 32'hFFFF;
                $display("FINISHER addr=0x%016h value=0x%016h exit_code=%0d",
                         dmem_addr, dmem_wdata, exit_code);
                dump_signature();
                report_signature();
                $display("INSTRET %0d CYCLES %0d", instret, cycles);
                $display("RM1_EXIT_CODE %0d", exit_code);
                done = 1'b1;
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
                $display("RM1_EXIT_CODE 99");
                done = 1'b1;
                $finish;
            end
        end
    end

endmodule
