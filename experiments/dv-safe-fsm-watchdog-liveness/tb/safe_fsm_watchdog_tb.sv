`timescale 1ns/1ps
`default_nettype none

module safe_fsm_watchdog_tb;
    localparam integer TIMEOUT_CYCLES = 4;

    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg start = 1'b0;
    reg ack = 1'b0;
    wire busy;
    wire done;
    wire timeout;
    wire [2:0] state_o;
    wire [2:0] wait_count_o;

    integer fd;
    integer failures = 0;
    integer timeouts_seen = 0;
    integer successes = 0;
    string test_case;
    string csv_path;
    string vcd_path;

    safe_fsm_watchdog #(.TIMEOUT_CYCLES(TIMEOUT_CYCLES)) dut (
        .clk(clk), .rst_n(rst_n), .start(start), .ack(ack),
        .busy(busy), .done(done), .timeout(timeout),
        .state_o(state_o), .wait_count_o(wait_count_o)
    );

    always #5 clk = ~clk;

    task automatic log_row(
        input integer vector_id,
        input integer step_id,
        input integer injected
    );
        string event_name;
        begin
            if (timeout)
                event_name = "TIMEOUT";
            else if (done)
                event_name = "DONE";
            else if (state_o == 3'b001)
                event_name = "WAIT";
            else if (state_o == 3'b010)
                event_name = "RECOVER";
            else
                event_name = "IDLE";
            $fdisplay(fd, "%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d,%s",
                vector_id, step_id, injected, state_o, wait_count_o,
                start, ack, timeout, done, busy, event_name);
        end
    endtask

    task automatic run_vector(
        input integer vector_id,
        input integer ack_at
    );
        integer step_id;
        integer completed;
        integer timeout_here;
        begin
            completed = 0;
            timeout_here = 0;
            @(negedge clk);
            start = 1'b1;
            ack = 1'b0;
            @(posedge clk);
            #1;
            log_row(vector_id, 0, 0);
            @(negedge clk);
            start = 1'b0;

            if ((test_case == "fault") && (vector_id == 3)) begin
                force dut.wait_count = 3'b000;
                $display("INJECT case=fault vector=3 kind=wait_count_freeze value=0");
            end

            for (step_id = 1; step_id <= 12 && completed == 0; step_id = step_id + 1) begin
                ack = (ack_at > 0 && state_o == 3'b001 &&
                       wait_count_o == ack_at - 1);
                @(posedge clk);
                #1;
                log_row(vector_id, step_id, 0);
                if (timeout) begin
                    timeout_here = 1;
                    timeouts_seen = timeouts_seen + 1;
                end
                if (done && ack_at > 0)
                    successes = successes + 1;
                if (state_o == 3'b000 && step_id > 1)
                    completed = 1;
                @(negedge clk);
                ack = 1'b0;

                if ((test_case == "fault") && (vector_id == 3) && step_id == 6) begin
                    failures = failures + 1;
                    $display("DIAG case=fault vector=3 expected=timeout_at_step_4 actual=WAIT_count_frozen step=6 wait_count=%0d", wait_count_o);
                    $display("SUMMARY case=fault vectors_started=3 completed=2 timeouts=%0d successes=%0d failures=%0d", timeouts_seen, successes, failures);
                    $fclose(fd);
                    $fatal(1, "RESULT FAIL reason=watchdog_timeout_missing");
                end
            end

            if (ack_at < 0 && timeout_here == 0) begin
                failures = failures + 1;
                $display("DIAG vector=%0d expected=timeout actual=none", vector_id);
            end
            if (ack_at > 0 && timeout_here != 0) begin
                failures = failures + 1;
                $display("DIAG vector=%0d expected=ack_success actual=timeout", vector_id);
            end
            $display("VECTOR id=%0d ack_at=%0d result=PASS steps=%0d final_state=IDLE", vector_id, ack_at, step_id - 1);
        end
    endtask

    task automatic run_illegal_vector(input integer vector_id);
        integer step_id;
        begin
            @(negedge clk);
            start = 1'b0;
            ack = 1'b0;
            $deposit(dut.state, 3'b111);
            @(posedge clk);
            #1;
            log_row(vector_id, 0, 1);
            if (state_o != 3'b010 || timeout != 1'b1 || wait_count_o != 0) begin
                failures = failures + 1;
                $display("DIAG vector=%0d expected=RECOVER_timeout_count0 actual_state=%0d timeout=%0d count=%0d",
                    vector_id, state_o, timeout, wait_count_o);
            end else begin
                timeouts_seen = timeouts_seen + 1;
            end
            @(negedge clk);
            for (step_id = 1; step_id <= 2; step_id = step_id + 1) begin
                @(posedge clk);
                #1;
                log_row(vector_id, step_id, 0);
                @(negedge clk);
            end
            if (state_o != 3'b000) begin
                failures = failures + 1;
                $display("DIAG vector=%0d expected=IDLE actual_state=%0d", vector_id, state_o);
            end
            $display("VECTOR id=%0d injected=111 result=PASS steps=2 final_state=IDLE", vector_id);
        end
    endtask

    initial begin
        if (!$value$plusargs("CASE=%s", test_case))
            $fatal(2, "missing +CASE");
        if (!$value$plusargs("CSV=%s", csv_path))
            $fatal(2, "missing +CSV");
        if (!$value$plusargs("VCD=%s", vcd_path))
            $fatal(2, "missing +VCD");
        fd = $fopen(csv_path, "w");
        if (fd == 0)
            $fatal(2, "cannot open CSV");
        $fdisplay(fd, "vector,step,injected,state,wait_count,start,ack,timeout,done,busy,event");
        $dumpfile(vcd_path);
        $dumpvars(0, safe_fsm_watchdog_tb);

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        run_vector(1, 1);
        run_vector(2, 4);
        run_vector(3, -1);
        run_vector(4, 2);
        run_illegal_vector(5);
        run_vector(6, 1);

        $fclose(fd);
        $display("SUMMARY case=%s vectors=6 successes=%0d timeouts=%0d failures=%0d", test_case, successes, timeouts_seen, failures);
        if (failures == 0) begin
            $display("RESULT PASS case=%s", test_case);
            $finish;
        end else begin
            $fatal(1, "RESULT FAIL case=%s failures=%0d", test_case, failures);
        end
    end
endmodule

`default_nettype wire
