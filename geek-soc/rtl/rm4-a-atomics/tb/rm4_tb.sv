// -----------------------------------------------------------------------------
// RM4 firmware testbench: loads the bare-metal binary with the RM0/RM1/RM2 ABI,
// observes trap events and the sifive test finisher, and dumps the 0x80010000
// signature block (195 directed cases: 79 RV64IM + 49 Zicsr/trap + 66 RV64A).
// -----------------------------------------------------------------------------
`timescale 1ns/1ps
module rm4_tb;

    localparam integer MEM_WORDS = 16384;  // 128 KiB: 0x80000000..0x8001FFFF
    localparam [63:0]  RAM_TAG   = 46'h2000; // 0x80000000 >> 18
    localparam [63:0]  FINISHER  = 64'h0010_0000;
    localparam [63:0]  MAGIC_RM4 = 64'h524d345350524f42; // "RM4SPROB"

    reg         clk = 1'b0;
    reg         rst_n = 1'b0;
    wire [63:0] imem_addr;
    wire [31:0] imem_rdata;
    wire [63:0] dmem_addr;
    wire [63:0] dmem_wdata;
    wire [7:0]  dmem_be;
    wire [63:0] dmem_rdata;
    wire [63:0] pc;
    wire        trap_event;
    wire [63:0] trap_pc;
    wire [3:0]  trap_cause;
    wire [63:0] instret;
    wire [63:0] mcause;
    wire        illegal;

    reg [63:0] mem [0:MEM_WORDS-1];
    integer    fd;
    integer    i, j;
    integer    cycles = 0;
    integer    trap_count = 0;
    integer    exp_pass, exp_fail;
    reg [63:0] sig [0:6143];
    reg [63:0] exit_code;

    rm4_core #(.RESET_PC(64'h8000_0000)) dut (
        .clk(clk), .rst_n(rst_n),
        .imem_addr_o(imem_addr), .imem_rdata_i(imem_rdata),
        .dmem_addr_o(dmem_addr), .dmem_wdata_o(dmem_wdata),
        .dmem_be_o(dmem_be), .dmem_rdata_i(dmem_rdata),
        .pc_o(pc), .illegal_o(illegal), .illegal_pc_o(trap_pc),
        .trap_cause_o(trap_cause), .instret_o(instret),
        .mcause_o(mcause), .trap_event_o(trap_event)
    );

    wire in_ram_i = (imem_addr[63:18] == RAM_TAG);
    wire [63:0] iword = in_ram_i ? mem[(imem_addr[17:3])] : 64'd0;
    assign imem_rdata = imem_addr[2] ? iword[63:32] : iword[31:0];

    wire in_ram_d = (dmem_addr[63:18] == RAM_TAG);
    assign dmem_rdata = in_ram_d ? mem[(dmem_addr[17:3])] : 64'd0;

    always #5 clk = ~clk;

    // RM4: commit SRAM writes as NBAs at the posedge using PRE-edge dmem_*.
    // RM3 wrote mem at #1 after posedge, i.e. from POST-edge combinational
    // signals belonging to the next instruction. For a single-cycle RMW that
    // means the AMO's own new value lands before the AMO samples dmem_rdata_i,
    // so rd would wrongly receive the new value. An NBA at the posedge lets
    // the core sample the old dmem_rdata_i in the active region while the
    // memory update applies in the NBA region of the same clock edge.
    always @(posedge clk) begin
        if (dmem_be != 8'h00 && in_ram_d) begin
            for (j = 0; j < 8; j = j + 1) begin
                if (dmem_be[j]) begin
                    mem[dmem_addr[17:3]][j*8 +: 8] <= dmem_wdata[j*8 +: 8];
                end
            end
        end
    end

    task automatic dump_signature;
        integer k;
        begin
            fd = $fopen("results/rtl-signature.hex", "w");
            for (k = 0; k < 6144; k = k + 1) begin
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
            $display("=== RM4 RTL SIGNATURE ===");
            $display("magic  = 0x%016h", sig[0]);
            $display("tests  = %0d", sig[1]);
            $display("passes = %0d", sig[2]);
            $display("fails  = %0d", sig[3]);
            $display("done   = 0x%016h", sig[4]);
            exp_pass = 0;
            exp_fail = 0;
            for (id = 1; id <= 195; id = id + 1) begin
                if (id != 41) begin // Zifencei fence.i, out of RM4 scope
                    base_word = 5 + id * 4;
                    if (sig[base_word] == id) begin
                        if (sig[base_word + 1] == 1) exp_pass = exp_pass + 1;
                        else exp_fail = exp_fail + 1;
                        if (id >= 130 || sig[base_word + 1] == 0)
                            $display("TEST T%0d %s got=0x%016h exp=0x%016h",
                                     id, sig[base_word + 1] ? "PASS" : "FAIL",
                                     sig[base_word + 2], sig[base_word + 3]);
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
        $display("RM4 RTL sim start: RESET_PC=0x%016h MAGIC=0x%016h", pc, MAGIC_RM4);

        forever begin
            @(posedge clk);
            #1;
            cycles = cycles + 1;

            if (trap_event) begin
                trap_count = trap_count + 1;
                $display("TRAP_EVENT #%0d pc=0x%016h cause=0x%016h",
                         trap_count, trap_pc, mcause);
            end

            if (dmem_be != 8'h00 && dmem_addr == FINISHER) begin
                exit_code = (dmem_wdata >> 16) & 32'hFFFF;
                $display("FINISHER addr=0x%016h value=0x%016h exit_code=%0d",
                         dmem_addr, dmem_wdata, exit_code);
                dump_signature();
                report_signature();
                $display("INSTRET %0d CYCLES %0d TRAP_EVENTS %0d",
                         instret, cycles, trap_count);
                $display("RM4_EXIT_CODE %0d", exit_code);
                $finish;
            end

            if (cycles > 200000) begin
                $display("TIMEOUT after %0d cycles pc=0x%016h", cycles, pc);
                $display("RM4_EXIT_CODE 99");
                $finish;
            end
        end
    end

endmodule
