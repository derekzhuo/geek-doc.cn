`timescale 1ns/1ps

module tb_sync_resolution;
    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg d_async = 1'b0;
    integer resolution_delay_ns = 2;
    wire q_one;
    wire q_two;

    integer checks = 0;
    integer errors = 0;
    integer events = 0;
    integer resolved_events = 0;
    integer unresolved_events = 0;
    integer second_determinate = 0;
    integer second_indeterminate = 0;
    integer direct_determinate = 0;
    integer direct_indeterminate = 0;

    sync_resolution_model dut (
        .clk(clk), .rst_n(rst_n), .d_async(d_async),
        .resolution_delay_ns(resolution_delay_ns),
        .q_one(q_one), .q_two(q_two)
    );

    always #5 clk = ~clk;

    task check_bit;
        input [255:0] label;
        input actual;
        input expected;
        begin
            checks = checks + 1;
            if (actual !== expected) begin
                errors = errors + 1;
                $display("CHECK_FAIL id=%0d label=%0s time=%0t actual=%b expected=%b",
                         events, label, $time, actual, expected);
            end
        end
    endtask

    task run_vector;
        input integer phase_ps;
        input integer delay_ns;
        input value;
        reg old_value;
        reg [255:0] category;
        begin
            events = events + 1;
            old_value = ~value;
            resolution_delay_ns = delay_ns;
            if (delay_ns < 10) begin
                category = "RESOLVED";
                resolved_events = resolved_events + 1;
            end else begin
                category = "UNRESOLVED";
                unresolved_events = unresolved_events + 1;
            end

            // Establish the opposite, known baseline before each injection.
            @(negedge clk);
            rst_n = 1'b0;
            d_async = old_value;
            #1 rst_n = 1'b1;
            repeat (3) @(posedge clk);
            #1;
            check_bit("baseline_one", q_one, old_value);
            check_bit("baseline_two", q_two, old_value);

            @(negedge clk);
            #(phase_ps / 1000.0) d_async = value;
            $display("VECTOR_BEGIN id=%0d phase_ps=%0d delay_ns=%0d value=%b category=%0s",
                     events, phase_ps, delay_ns, value, category);

            @(posedge clk); // first-stage capture edge
            #1;
            check_bit("first_plus_1_one", q_one, 1'bx);
            check_bit("first_plus_1_two", q_two, old_value);

            #8; // one ns before the second-stage sampling edge
            if (delay_ns < 10)
                check_bit("before_second_one", q_one, value);
            else
                check_bit("before_second_one", q_one, 1'bx);
            check_bit("before_second_two", q_two, old_value);

            @(posedge clk); // second stage samples the first-stage output
            #1;
            if (delay_ns < 10) begin
                check_bit("at_second_one", q_one, value);
                check_bit("at_second_two", q_two, value);
                second_determinate = second_determinate + 1;
                direct_determinate = direct_determinate + 1;
            end else begin
                check_bit("at_second_one", q_one, 1'bx);
                check_bit("at_second_two", q_two, 1'bx);
                second_indeterminate = second_indeterminate + 1;
                direct_indeterminate = direct_indeterminate + 1;
            end
            $display("AT_SECOND id=%0d q_one=%b q_two=%b", events, q_one, q_two);

            #3; // both 2 ns and 12 ns abstract delays have now elapsed
            check_bit("after_resolution_one", q_one, value);
            if (delay_ns < 10)
                check_bit("after_resolution_two", q_two, value);
            else
                check_bit("after_resolution_two", q_two, 1'bx);

            @(posedge clk); // one more destination-clock edge
            #1;
            check_bit("next_edge_one", q_one, value);
            check_bit("next_edge_two", q_two, value);
            $display("VECTOR_END id=%0d q_one=%b q_two=%b", events, q_one, q_two);
        end
    endtask

    initial begin
        $dumpfile("results/normal.vcd");
        $dumpvars(0, tb_sync_resolution);
        #2 rst_n = 1'b1;

        run_vector(500,  2, 1'b1);
        run_vector(1500, 12, 1'b0);
        run_vector(2500,  2, 1'b0);
        run_vector(3500, 12, 1'b1);
        run_vector(4500,  2, 1'b1);
        run_vector(1000, 12, 1'b0);
        run_vector(3000,  2, 1'b0);
        run_vector(4000, 12, 1'b1);

        $display("SUMMARY events=%0d resolved=%0d unresolved=%0d second_determinate=%0d second_indeterminate=%0d direct_determinate=%0d direct_indeterminate=%0d checks=%0d errors=%0d",
                 events, resolved_events, unresolved_events,
                 second_determinate, second_indeterminate,
                 direct_determinate, direct_indeterminate, checks, errors);
        if (events == 8 && resolved_events == 4 && unresolved_events == 4 &&
            second_determinate == 4 && second_indeterminate == 4 &&
            direct_determinate == 4 && direct_indeterminate == 4 &&
            checks == 96 && errors == 0) begin
            $display("RESULT: PASS");
            $finish;
        end else begin
            $display("RESULT: FAIL");
            $fatal(1, "resolution-time checks failed");
        end
    end
endmodule
