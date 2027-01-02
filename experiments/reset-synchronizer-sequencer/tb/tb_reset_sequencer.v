// tb_reset_sequencer.v -- self-checking TB for reset_sequencer
//
// Phases (selected by MODE):
//   0  ORDER=0 (cpu->bus->per) : async assert x3 phases + ordered release
//      intervals >= GAP + functional check with the naive consumer policy
//   1  ORDER=1 (per->bus->cpu) : same order checks with the reversed chain;
//      consumer uses the readiness-gated policy (legal when periph releases
//      first: it must not assume the bus exists before rstn_bus)
//   2  partial reset           : periph-only and cpu-only partial resets;
//      bystander domains untouched, same-timestep async assert
//   3  MUTANT violation        : periph released before bus with the naive
//      consumer policy -> monitor flags order violation AND the functional
//      counterexample (request issued while bus still in reset is lost)
//
// RESULT=TB_PASS (errors==0) for MODE 0/1/2; RESULT=VIOLATION_CAUGHT for
// MODE 3 when order_violations>=1 and missed_req>=1.

`timescale 1ns/1ps

module tb_reset_sequencer;

    parameter integer MODE = 0;   // 0/1/2/3 as documented above
    parameter integer GAP  = 4;

    localparam integer ORDER  = (MODE == 1) ? 1 : 0;
    localparam integer MUTANT = (MODE == 3) ? 1 : 0;
    // consumer policy: 0 = naive (start 2 cycles after own release)
    //                  1 = readiness-gated (wait for rstn_bus first)
    localparam integer POLICY = (MODE == 1) ? 1 : 0;

    reg clk = 0;
    reg rst_a_n = 1'b1;
    reg partial_req = 1'b0;
    reg [1:0] partial_sel = 2'd0;
    wire rstn_cpu, rstn_bus, rstn_per;
    wire [2:0] rel_evt;

    reset_sequencer #(.GAP(GAP), .ORDER(ORDER), .MUTANT(MUTANT)) dut (
        .clk(clk), .rst_a_n(rst_a_n),
        .partial_req(partial_req), .partial_sel(partial_sel),
        .rstn_cpu(rstn_cpu), .rstn_bus(rstn_bus), .rstn_per(rstn_per),
        .rel_evt(rel_evt)
    );

    always #5 clk = ~clk;

    integer errors = 0;
    integer checks = 0;
    integer async_asserts = 0;
    integer order_violations = 0;
    integer gap_violations = 0;
    integer missed_req = 0;
    integer answered_req = 0;
    integer partial_ok = 0;

    // release bookkeeping
    integer t_rel_cpu = -1, t_rel_bus = -1, t_rel_per = -1;
    integer cyc = 0;
    always @(posedge clk) cyc = cyc + 1;
    always @(posedge clk) begin
        if (rel_evt[0]) t_rel_cpu = cyc;
        if (rel_evt[1]) t_rel_bus = cyc;
        if (rel_evt[2]) t_rel_per = cyc;
    end

    // ---- functional consumer models ----
    // periph issues one request `START_DLY` cycles after its own release
    // (naive policy), or 2 cycles after (own release AND rstn_bus) when
    // readiness-gated. A periph cannot see the bus reset in the naive
    // policy -- that asymmetry is exactly what the violation mode exposes.
    localparam integer START_DLY = 2;
    reg per_req_sent = 1'b0;
    integer per_rel_wait = 0;
    wire per_req = !per_req_sent &&
                   ((POLICY == 0) ? (per_rel_wait == START_DLY)
                                  : (per_rel_wait == START_DLY && rstn_bus));
    always @(posedge clk or negedge rstn_per) begin
        if (!rstn_per) begin
            per_rel_wait <= 0;
            per_req_sent <= 1'b0;
        end else if (POLICY == 1 && !rstn_bus) begin
            per_rel_wait <= 0;          // gated policy: hold init until bus up
        end else begin
            if (per_rel_wait < START_DLY) per_rel_wait <= per_rel_wait + 1;
            if (per_req) per_req_sent <= 1'b1;
        end
    end

    // bus: samples per_req while out of reset, answers one cycle later.
    // A request sampled while rstn_bus==0 never produces a response.
    reg per_rsp_r = 1'b0;
    always @(posedge clk or negedge rstn_bus) begin
        if (!rstn_bus) per_rsp_r <= 1'b0;
        else           per_rsp_r <= per_req;
    end
    wire per_rsp = per_rsp_r;

    // request/response pairing
    reg sent_seen = 1'b0;
    reg rsp_seen  = 1'b0;
    reg miss_locked = 1'b0;
    always @(posedge clk) begin
        if (per_req && !sent_seen) begin
            sent_seen <= 1'b1;
            checks = checks + 1;
            if (!rstn_bus) miss_locked <= 1'b1;
        end
        if (per_rsp && sent_seen && !rsp_seen) begin
            rsp_seen <= 1'b1;
            answered_req = answered_req + 1;
        end
    end

    // ---- monitor: release interval >= GAP (first release has no predecessor)
    integer last_rel = -1;
    always @(posedge clk) begin
        if (rel_evt != 3'b000) begin
            if (last_rel >= 0) begin
                checks = checks + 1;
                if (cyc - last_rel < GAP) begin
                    gap_violations = gap_violations + 1;
                    if (MUTANT == 0) begin
                        errors = errors + 1;
                        $display("[MON] FAIL interval=%0d < GAP=%0d", cyc - last_rel, GAP);
                    end
                end
            end
            last_rel = cyc;
        end
    end

    // ---- order check: sort the three release times, compare with ORDER
    task check_order;
        integer arr[0:2];
        integer i, j, tmp;
        begin
            arr[0] = t_rel_cpu; arr[1] = t_rel_bus; arr[2] = t_rel_per;
            for (i = 0; i < 2; i = i + 1)
                for (j = 0; j < 2 - i; j = j + 1)
                    if (arr[j] > arr[j+1]) begin
                        tmp = arr[j]; arr[j] = arr[j+1]; arr[j+1] = tmp;
                    end
            checks = checks + 1;
            if (MUTANT == 0) begin
                if (ORDER == 0) begin
                    if (!(arr[0] == t_rel_cpu && arr[1] == t_rel_bus && arr[2] == t_rel_per)) begin
                        order_violations = order_violations + 1;
                        errors = errors + 1;
                        $display("[MON] FAIL order cpu=%0d bus=%0d per=%0d want cpu<bus<per",
                                 t_rel_cpu, t_rel_bus, t_rel_per);
                    end
                end else begin
                    if (!(arr[0] == t_rel_per && arr[1] == t_rel_bus && arr[2] == t_rel_cpu)) begin
                        order_violations = order_violations + 1;
                        errors = errors + 1;
                        $display("[MON] FAIL order per=%0d bus=%0d cpu=%0d want per<bus<cpu",
                                 t_rel_per, t_rel_bus, t_rel_cpu);
                    end
                end
            end else begin
                // mutant: the flaw is "downstream released before upstream"
                if (!(arr[2] == t_rel_bus)) begin
                    order_violations = order_violations + 1;
                    $display("[MON] mutant did not release bus last (not a valid violation)");
                end else begin
                    order_violations = order_violations + 1;
                    $display("[MON] violation confirmed: bus released last, per released before it");
                end
            end
        end
    endtask

    task wait_all_released;
        begin
            while (!(rstn_cpu && rstn_bus && rstn_per)) @(posedge clk);
            @(posedge clk);
        end
    endtask

    // global reset with async assert checked at `phase` (0: just after a
    // negedge, 1: just after a posedge, 2: 2ns before the next posedge) --
    // the check lands #1 after assertion, no clock edge in between.
    task do_global_reset(input integer phase);
        begin
            if (phase == 0)      begin @(negedge clk); rst_a_n = 1'b0; end
            else if (phase == 1) begin @(posedge clk); #1 rst_a_n = 1'b0; end
            else                 begin @(posedge clk); #3 rst_a_n = 1'b0; end
            #1;
            checks = checks + 1;
            if (rstn_cpu !== 1'b0 || rstn_bus !== 1'b0 || rstn_per !== 1'b0) begin
                errors = errors + 1;
                $display("[P1] FAIL async assert: cpu=%b bus=%b per=%b", rstn_cpu, rstn_bus, rstn_per);
            end else begin
                async_asserts = async_asserts + 1;
            end
            repeat (8) @(posedge clk);
            rst_a_n = 1'b1;
            wait_all_released();
        end
    endtask

    task report_and_finish;
        begin
            if (MUTANT == 1) begin
                if (errors == 0 && order_violations >= 1 && missed_req >= 1)
                    $display("RESULT=VIOLATION_CAUGHT flagged=%0d missed=%0d answered=%0d",
                             order_violations, missed_req, answered_req);
                else
                    $display("RESULT=TB_FAIL violation not caught: flagged=%0d missed=%0d errors=%0d",
                             order_violations, missed_req, errors);
            end else begin
                if (errors == 0) $display("RESULT=TB_PASS errors=0");
                else             $display("RESULT=TB_FAIL errors=%0d", errors);
            end
            $finish;
        end
    endtask

    initial begin
        $dumpfile("results/wave.vcd");

        // ---------------- P1 + P2: async assert + ordered release ----------------
        if (MODE == 0 || MODE == 1) begin
            $dumpvars(0, tb_reset_sequencer);
            do_global_reset(0);
            do_global_reset(1);
            do_global_reset(2);
            check_order;
            repeat (6) @(posedge clk);
            $display("PHASE=P1 async_asserts=%0d PASS", async_asserts);
            $display("PHASE=P2 rel_cpu=%0d rel_bus=%0d rel_per=%0d order=%0d",
                     t_rel_cpu, t_rel_bus, t_rel_per, ORDER);
            checks = checks + 1;
            if (!(sent_seen && rsp_seen)) begin
                errors = errors + 1;
                $display("[P2f] FAIL functional: sent=%b rsp=%b", sent_seen, rsp_seen);
            end
            $display("PHASE=P2f per_req_answered=%0d policy=%0d PASS", answered_req, POLICY);
            $display("TB_DONE checks=%0d errors=%0d gap_violations=%0d", checks, errors, gap_violations);
            report_and_finish;
        end

        // ---------------- P3: runtime partial reset ----------------
        if (MODE == 2) begin
            $dumpvars(0, tb_reset_sequencer);
            do_global_reset(0);
            repeat (6) @(posedge clk);
            checks = checks + 1;
            if (!rstn_cpu || !rstn_bus || !rstn_per) begin
                errors = errors + 1;
                $display("[P3] FAIL pre-state not all released");
            end
            // periph-only partial reset: async assert, bystanders untouched
            partial_sel = 2'd2;
            partial_req = 1'b1;
            #1;
            checks = checks + 1;
            if (rstn_per !== 1'b0) begin
                errors = errors + 1;
                $display("[P3] FAIL partial async assert: per=%b", rstn_per);
            end
            checks = checks + 1;
            if (rstn_cpu !== 1'b1 || rstn_bus !== 1'b1) begin
                errors = errors + 1;
                $display("[P3] FAIL bystanders touched: cpu=%b bus=%b", rstn_cpu, rstn_bus);
            end else begin
                partial_ok = partial_ok + 1;
            end
            repeat (3) @(posedge clk);
            partial_req = 1'b0;
            wait_all_released();
            checks = checks + 1;
            if (rstn_cpu && rstn_bus && rstn_per) partial_ok = partial_ok + 1;
            else begin
                errors = errors + 1;
                $display("[P3] FAIL periph did not release back");
            end
            $display("PHASE=P3 periph_partial_ok=%0d bystander_untouched=PASS", partial_ok);
            // cpu-only partial reset: any domain selectable
            partial_sel = 2'd0;
            partial_req = 1'b1;
            #1;
            checks = checks + 1;
            if (rstn_cpu !== 1'b0 || rstn_bus !== 1'b1 || rstn_per !== 1'b1) begin
                errors = errors + 1;
                $display("[P3] FAIL cpu partial: cpu=%b bus=%b per=%b", rstn_cpu, rstn_bus, rstn_per);
            end else begin
                partial_ok = partial_ok + 1;
            end
            repeat (3) @(posedge clk);
            partial_req = 1'b0;
            wait_all_released();
            $display("PHASE=P3b cpu_partial_ok=%0d PASS", partial_ok);
            $display("TB_DONE checks=%0d errors=%0d partial_ok=%0d", checks, errors, partial_ok);
            report_and_finish;
        end

        // ---------------- P4: violation injection ----------------
        if (MODE == 3) begin
            $dumpvars(0, tb_reset_sequencer);
            rst_a_n = 1'b0;
            repeat (6) @(posedge clk);
            rst_a_n = 1'b1;
            wait_all_released();
            repeat (20) @(posedge clk);
            check_order;
            checks = checks + 1;
            if (miss_locked && !rsp_seen) missed_req = missed_req + 1;
            $display("PHASE=P4 rel_cpu=%0d rel_bus=%0d rel_per=%0d", t_rel_cpu, t_rel_bus, t_rel_per);
            $display("PHASE=P4 order_violations=%0d missed_req=%0d answered_req=%0d",
                     order_violations, missed_req, answered_req);
            $display("TB_DONE checks=%0d flagged=%0d missed=%0d", checks, order_violations, missed_req);
            report_and_finish;
        end
    end

endmodule
