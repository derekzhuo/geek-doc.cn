// reset_sequencer.v -- multi-domain reset release sequencer
//
// Async assert, sync release, staggered per-domain release order.
// ORDER=0: CPU -> BUS -> PERIPH   ORDER=1: PERIPH -> BUS -> CPU
// Partial reset: PARTIAL_REQ + PARTIAL_SEL resets exactly one domain at
// run time (async assert, sync release through its own 2FF chain + GAP).
// MUTANT=1 deliberately releases PERIPH before BUS to prove the monitor
// and the functional counterexample catch the violation.
//
// Contract:
//   * rst_a_n low  -> all three domain resets assert in the SAME timestep
//                     (async, no clock edge required).
//   * rst_a_n high -> domains release in ORDER, at least GAP cycles apart,
//                     each through a 2-flop synchronizer chain.
//   * partial reset of one domain never touches the other two.

`default_nettype none

module reset_sequencer #(
    parameter integer GAP     = 4,   // min cycles between two domain releases
    parameter integer ORDER   = 0,   // 0: cpu->bus->per, 1: per->bus->cpu
    parameter integer MUTANT  = 0    // 1: release periph before bus (violation)
) (
    input  wire       clk,
    input  wire       rst_a_n,        // async active-low global reset request
    input  wire       partial_req,    // run-time partial reset request
    input  wire [1:0] partial_sel,    // 0=cpu 1=bus 2=periph (3 unused)
    output wire       rstn_cpu,       // active-low domain resets
    output wire       rstn_bus,
    output wire       rstn_per,
    output wire [2:0] rel_evt         // 1-cycle pulse when each domain releases
);

    // ---------------- per-domain raw reset condition ----------------
    // Global reset always asserts all domains; partial reset asserts one.
    wire cpu_raw_n = rst_a_n & ~((partial_req && partial_sel == 2'd0));
    wire bus_raw_n = rst_a_n & ~((partial_req && partial_sel == 2'd1));
    wire per_raw_n = rst_a_n & ~((partial_req && partial_sel == 2'd2));

    // ---------------- release state per domain ----------------
    // Each domain: 2FF synchronizer on its raw reset, then a GAP counter.
    // Downstream domains additionally wait for the upstream release event
    // (wired by ORDER) plus GAP cycles, which is what makes the sequence.
    //
    // Single-writer rule: every state bit of one domain lives in exactly
    // one always block with async reset, so async assert is glitch-free.

    reg  [1:0] sync_cpu;
    reg  [3:0] cnt_cpu;
    reg        rel_cpu;
    reg        evt_cpu;

    reg  [1:0] sync_bus;
    reg  [3:0] cnt_bus;
    reg        rel_bus;
    reg        evt_bus;

    reg  [1:0] sync_per;
    reg  [3:0] cnt_per;
    reg        rel_per;
    reg        evt_per;

    // upstream-released enables, wired by ORDER.
    // *_free marks the domain that MUTANT releases without waiting for the
    // chain (used only by the violation-injection mode).
    wire cpu_en, bus_en, per_en;
    wire cpu_free, bus_free, per_free;
    generate
    if (ORDER == 0) begin : g_order0
        // cpu -> bus -> periph
        assign cpu_en   = 1'b1;
        assign bus_en   = rel_cpu;
        assign per_en   = rel_bus;
        assign cpu_free = 1'b0;
        assign bus_free = 1'b0;
        assign per_free = (MUTANT != 0);
    end else begin : g_order1
        // periph -> bus -> cpu
        assign per_en   = 1'b1;
        assign bus_en   = rel_per;
        assign cpu_en   = rel_bus;
        assign per_free = 1'b0;
        assign bus_free = 1'b0;
        assign cpu_free = (MUTANT != 0);
    end
    endgenerate

    always @(posedge clk or negedge cpu_raw_n) begin
        if (!cpu_raw_n) begin
            sync_cpu <= 2'b00;
            cnt_cpu  <= 4'd0;
            rel_cpu  <= 1'b0;
            evt_cpu  <= 1'b0;
        end else begin
            sync_cpu <= {sync_cpu[0], 1'b1};
            evt_cpu  <= 1'b0;
            if (!sync_cpu[1]) begin
                cnt_cpu <= 4'd0;
            end else if (sync_cpu[1] && (cpu_en | cpu_free)) begin
                if (cnt_cpu < GAP[3:0]) begin
                    cnt_cpu <= cnt_cpu + 4'd1;
                end else if (!rel_cpu) begin
                    rel_cpu <= 1'b1;
                    evt_cpu <= 1'b1;
                end
            end
        end
    end

    always @(posedge clk or negedge bus_raw_n) begin
        if (!bus_raw_n) begin
            sync_bus <= 2'b00;
            cnt_bus  <= 4'd0;
            rel_bus  <= 1'b0;
            evt_bus  <= 1'b0;
        end else begin
            sync_bus <= {sync_bus[0], 1'b1};
            evt_bus  <= 1'b0;
            if (!sync_bus[1]) begin
                cnt_bus <= 4'd0;
            end else if (sync_bus[1] && (bus_en | bus_free)) begin
                if (cnt_bus < GAP[3:0]) begin
                    cnt_bus <= cnt_bus + 4'd1;
                end else if (!rel_bus) begin
                    rel_bus <= 1'b1;
                    evt_bus <= 1'b1;
                end
            end
        end
    end

    always @(posedge clk or negedge per_raw_n) begin
        if (!per_raw_n) begin
            sync_per <= 2'b00;
            cnt_per  <= 4'd0;
            rel_per  <= 1'b0;
            evt_per  <= 1'b0;
        end else begin
            sync_per <= {sync_per[0], 1'b1};
            evt_per  <= 1'b0;
            if (!sync_per[1]) begin
                cnt_per <= 4'd0;
            end else if (sync_per[1] && (per_en | per_free)) begin
                if (cnt_per < GAP[3:0]) begin
                    cnt_per <= cnt_per + 4'd1;
                end else if (!rel_per) begin
                    rel_per <= 1'b1;
                    evt_per <= 1'b1;
                end
            end
        end
    end

    assign rstn_cpu = rel_cpu;
    assign rstn_bus = rel_bus;
    assign rstn_per = rel_per;
    assign rel_evt  = {evt_per, evt_bus, evt_cpu};

endmodule

`default_nettype wire
