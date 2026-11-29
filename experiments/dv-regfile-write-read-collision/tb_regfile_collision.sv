`timescale 1ns/1ps

module tb_regfile_collision;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic we = 1'b0;
    logic [2:0] waddr = '0;
    logic [7:0] wdata = '0;
    logic [2:0] raddr = '0;
    wire [7:0] wf_rdata;
    wire [7:0] ro_rdata;
    wire [7:0] tr_rdata;

    logic [7:0] model_mem [0:7];
    integer errors = 0;
    integer checks = 0;
    integer failed_vectors = 0;
    integer collisions = 0;
    integer csv;
    integer i;
    integer vector_errors_before;

    regfile_contracts dut (
        .clk(clk), .rst_n(rst_n), .we(we), .waddr(waddr), .wdata(wdata),
        .raddr(raddr), .wf_rdata(wf_rdata), .ro_rdata(ro_rdata), .tr_rdata(tr_rdata)
    );

    always #5 clk = ~clk;

    task automatic check_event(
        input integer id,
        input string name,
        input string contract,
        input string phase,
        input [7:0] actual,
        input [7:0] expected,
        input [7:0] prior_value,
        input [7:0] new_value,
        input string semantics
    );
        reg failed;
        begin
            failed = (actual !== expected);
            checks = checks + 1;
            if (failed) begin
                errors = errors + 1;
                $display("MISMATCH id=%0d name=%s contract=%s phase=%s field=rdata expected=%02h actual=%02h",
                         id, name, contract, phase, expected, actual);
            end
            $display("EVENT id=%0d name=%s contract=%s phase=%s waddr=%0d wdata=%02h raddr=%0d before=%02h after=%02h actual=%02h expected=%02h semantics=%s verdict=%s",
                     id, name, contract, phase, waddr, wdata, raddr, prior_value, new_value,
                     actual, expected, semantics, failed ? "FAIL" : "PASS");
            $fdisplay(csv, "%0d,%s,%s,%s,%0d,%02h,%0d,%02h,%02h,%02h,%02h,%s,%s",
                      id, name, contract, phase, waddr, wdata, raddr, prior_value, new_value,
                      actual, expected, semantics, failed ? "FAIL" : "PASS");
        end
    endtask

    task automatic run_vector(
        input integer id,
        input string name,
        input logic vector_we,
        input [2:0] vector_waddr,
        input [7:0] vector_wdata,
        input [2:0] vector_raddr
    );
        logic [7:0] prior_value;
        logic [7:0] new_value;
        logic [7:0] old_read;
        logic [7:0] collision_read;
        logic [7:0] stored_read;
        begin
            @(negedge clk);
            we = vector_we;
            waddr = vector_waddr;
            wdata = vector_wdata;
            raddr = vector_raddr;
            prior_value = model_mem[vector_waddr];
            new_value = vector_we ? vector_wdata : prior_value;
            old_read = model_mem[vector_raddr];
            collision_read = (vector_we && (vector_waddr == vector_raddr)) ? vector_wdata : old_read;
            stored_read = (vector_we && (vector_waddr == vector_raddr)) ? vector_wdata : old_read;
            vector_errors_before = errors;
            if (vector_we && (vector_waddr == vector_raddr))
                collisions = collisions + 1;

            #2;
            check_event(id, name, "TRANSPARENT", "LIVE", tr_rdata, collision_read,
                        prior_value, new_value, "TRANSPARENT_LIVE_DURING_WRITE");
            #4;
            check_event(id, name, "WRITE_FIRST", "EDGE", wf_rdata, collision_read,
                        prior_value, new_value, "WRITE_FIRST_NEW_IF_SAME");
            check_event(id, name, "READ_OLD", "EDGE", ro_rdata, old_read,
                        prior_value, new_value, "READ_OLD_PRE_EDGE");
            check_event(id, name, "TRANSPARENT", "EDGE", tr_rdata, collision_read,
                        prior_value, new_value, "TRANSPARENT_LIVE_DURING_WRITE");
            we = 1'b0;
            #1;
            check_event(id, name, "TRANSPARENT", "STORED", tr_rdata, stored_read,
                        prior_value, new_value, "TRANSPARENT_STORED_AFTER_WRITE");

            if (vector_we)
                model_mem[vector_waddr] = vector_wdata;
            if (errors != vector_errors_before)
                failed_vectors = failed_vectors + 1;
        end
    endtask

    initial begin
`ifdef BUG_MISSING_WRITE_FIRST_BYPASS
        csv = $fopen("results/fault.csv", "w");
`elsif RECOVERY_RUN
        csv = $fopen("results/recovery.csv", "w");
`else
        csv = $fopen("results/normal.csv", "w");
`endif
        if (csv == 0)
            $fatal(1, "cannot open CSV output");
        $fdisplay(csv, "id,name,contract,phase,waddr,wdata,raddr,before,after,actual,expected,semantics,verdict");
        for (i = 0; i < 8; i = i + 1)
            model_mem[i] = 8'hA0 + i;
        $display("CONFIG depth=8 width=8 reset_base=a0 vectors=12 events_per_vector=5 clock_period_ns=10 live_offset_ns=2 edge_offset_ns=6");

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        run_vector(1,  "RESET_READ_R0",    1'b0, 3'd0, 8'h00, 3'd0);
        run_vector(2,  "RESET_READ_R5",    1'b0, 3'd0, 8'h00, 3'd5);
        run_vector(3,  "SAME_WRITE_R2",    1'b1, 3'd2, 8'h55, 3'd2);
        run_vector(4,  "UNWRITTEN_READ_R6",1'b0, 3'd0, 8'h00, 3'd6);
        run_vector(5,  "DIFF_READ_R1",     1'b1, 3'd2, 8'h66, 3'd1);
        run_vector(6,  "SAME_WRITE_R0",    1'b1, 3'd0, 8'hC3, 3'd0);
        run_vector(7,  "RETAINED_READ_R2", 1'b0, 3'd0, 8'h00, 3'd2);
        run_vector(8,  "OVERWRITE_R2",     1'b1, 3'd2, 8'h77, 3'd2);
        run_vector(9,  "DIFF_READ_R2",     1'b1, 3'd3, 8'hD4, 3'd2);
        run_vector(10, "WRITE_DISABLED_R0",1'b0, 3'd0, 8'hEE, 3'd0);
        run_vector(11, "SAME_WRITE_R7",    1'b1, 3'd7, 8'h5A, 3'd7);
        run_vector(12, "UNWRITTEN_READ_R4",1'b0, 3'd0, 8'h00, 3'd4);

        $fclose(csv);
        if (errors == 0) begin
            $display("TEST_PASS checks=%0d errors=0 failed_vectors=0 vectors=12 events=60 collisions=%0d", checks, collisions);
            $finish_and_return(0);
        end else begin
            $display("TEST_FAIL checks=%0d errors=%0d failed_vectors=%0d vectors=12 events=60 collisions=%0d",
                     checks, errors, failed_vectors, collisions);
            $fatal(1, "register-file contract mismatch detected");
        end
    end
endmodule
