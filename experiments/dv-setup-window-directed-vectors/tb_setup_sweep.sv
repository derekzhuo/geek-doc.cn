`timescale 1ps/1ps

module tb_setup_sweep;
    localparam integer WINDOW_PS = 2000;

    logic clk;
    logic rst_n;
    logic d;
    logic q;
    integer errors;
    integer checks;
    string vcd_path;

    teaching_setup_ff #(.SETUP_WINDOW(WINDOW_PS)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .d(d),
        .q(q)
    );

    task automatic run_case(
        input integer id,
        input integer edge_ps,
        input integer lead_ps
    );
        logic new_value;
        logic expected_q;
        integer change_ps;
        begin
            new_value = ~d;
            change_ps = edge_ps - lead_ps;
            #(change_ps - $time);
            d = new_value;
            #(lead_ps);
            clk = 1'b1;
            #1000;

            // 期望只由预先规定的教学契约和向量参数产生，不读取 q 反推。
            expected_q = (lead_ps >= WINDOW_PS) ? new_value : 1'bx;
            checks = checks + 1;
            if (q !== expected_q) begin
                errors = errors + 1;
                $display("VECTOR id=%0d edge_ps=%0d change_ps=%0d lead_ps=%0d expected=%b actual=%b verdict=FAIL",
                         id, edge_ps, change_ps, lead_ps, expected_q, q);
            end else begin
                $display("VECTOR id=%0d edge_ps=%0d change_ps=%0d lead_ps=%0d expected=%b actual=%b verdict=PASS",
                         id, edge_ps, change_ps, lead_ps, expected_q, q);
            end
            #1000;
            clk = 1'b0;
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b1;
        d = 1'b0;
        errors = 0;
        checks = 0;

        if (!$value$plusargs("VCD=%s", vcd_path)) begin
            vcd_path = "results/setup_sweep.vcd";
        end
        $dumpfile(vcd_path);
        $dumpvars(0, tb_setup_sweep);

        #1000 rst_n = 1'b0;
        #1000 rst_n = 1'b1;

        run_case(1,  20000, 4000);
        run_case(2,  40000, 3000);
        run_case(3,  60000, 2000);
        run_case(4,  80000, 1500);
        run_case(5, 100000, 1000);

        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=0 window_ps=%0d final_time_ps=%0d",
                     checks, WINDOW_PS, $time);
            $finish;
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d window_ps=%0d final_time_ps=%0d",
                     checks, errors, WINDOW_PS, $time);
            $fatal(1, "setup-window directed sweep failed");
        end
    end
endmodule
