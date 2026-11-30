`timescale 1ns/1ps

module tb_pulse_refactor;
    localparam integer CYCLES = 24;

    logic clk;
    logic rst_n;
    logic div_pulse;
    logic ce_pulse;
    logic [9:0] expected_mem [0:CYCLES-1];

    string run_name;
    string csv_path;
    string expected_path;
    string vcd_path;
    integer fd;
    integer cycle;
    integer errors;
    integer div_seq;
    integer ce_seq;
    integer time_ns;
    logic previous_div_pulse;
    logic previous_ce_pulse;
    logic div_event;
    logic ce_event;
    logic div_match;
    logic ce_match;
    logic expected_pulse;
    logic expected_event;
    logic [7:0] expected_seq;

    divided_clock_pulse u_divided (
        .clk   (clk),
        .rst_n (rst_n),
        .pulse (div_pulse)
    );

    ce_pulse u_ce (
        .clk   (clk),
        .rst_n (rst_n),
        .pulse (ce_pulse)
    );

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        errors = 0;
        div_seq = 0;
        ce_seq = 0;
        previous_div_pulse = 1'b0;
        previous_ce_pulse = 1'b0;

        if (!$value$plusargs("RUN=%s", run_name))
            $fatal(2, "missing +RUN");
        if (!$value$plusargs("CSV=%s", csv_path))
            $fatal(2, "missing +CSV");
        if (!$value$plusargs("EXPECTED=%s", expected_path))
            $fatal(2, "missing +EXPECTED");
        if (!$value$plusargs("VCD=%s", vcd_path))
            $fatal(2, "missing +VCD");

        $dumpfile(vcd_path);
        $dumpvars(0, tb_pulse_refactor);
        $readmemh(expected_path, expected_mem);
        fd = $fopen(csv_path, "w");
        if (fd == 0)
            $fatal(2, "cannot open CSV output");
        $fwrite(fd, "cycle,time_ns,expected_pulse,expected_event,expected_seq,div_pulse,div_event,div_seq,ce_pulse,ce_event,ce_seq,div_match,ce_match\n");

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        for (cycle = 0; cycle < CYCLES; cycle = cycle + 1) begin
            @(posedge clk);
            #1ps;
            time_ns = $time;
            expected_pulse = expected_mem[cycle][0];
            expected_event = expected_mem[cycle][1];
            expected_seq = expected_mem[cycle][9:2];

            div_event = div_pulse ^ previous_div_pulse;
            ce_event = ce_pulse ^ previous_ce_pulse;
            div_seq = div_seq + div_event;
            ce_seq = ce_seq + ce_event;

            div_match = (div_pulse === expected_pulse) &&
                        (div_event === expected_event) &&
                        (div_seq == expected_seq);
            ce_match = (ce_pulse === expected_pulse) &&
                       (ce_event === expected_event) &&
                       (ce_seq == expected_seq);

            $fwrite(fd, "%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d\n",
                    cycle, time_ns, expected_pulse, expected_event, expected_seq,
                    div_pulse, div_event, div_seq, ce_pulse, ce_event, ce_seq,
                    div_match, ce_match);

            if (!div_match) begin
                errors = errors + 1;
                $display("MISMATCH run=%s impl=div cycle=%0d time_ns=%0d pulse=%0d expected_pulse=%0d event=%0d expected_event=%0d seq=%0d expected_seq=%0d",
                         run_name, cycle, time_ns, div_pulse, expected_pulse,
                         div_event, expected_event, div_seq, expected_seq);
            end
            if (!ce_match) begin
                errors = errors + 1;
                $display("MISMATCH run=%s impl=ce cycle=%0d time_ns=%0d pulse=%0d expected_pulse=%0d event=%0d expected_event=%0d seq=%0d expected_seq=%0d",
                         run_name, cycle, time_ns, ce_pulse, expected_pulse,
                         ce_event, expected_event, ce_seq, expected_seq);
            end

            previous_div_pulse = div_pulse;
            previous_ce_pulse = ce_pulse;
        end

        $fclose(fd);
        if (errors == 0) begin
            $display("SIM_PASS run=%s cycles=%0d div_events=%0d ce_events=%0d errors=0",
                     run_name, CYCLES, div_seq, ce_seq);
            $finish;
        end else begin
            $display("SIM_FAIL run=%s cycles=%0d div_events=%0d ce_events=%0d errors=%0d",
                     run_name, CYCLES, div_seq, ce_seq, errors);
            $fatal(1, "output transaction sequence differs from written specification");
        end
    end
endmodule
