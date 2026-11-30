`timescale 1ns/1ps

module tb_rtl;
    reg [1:0] mode;
    reg       data0;
    reg       data1;
    reg       req_hi;
    reg       req_lo;
    reg       data_hi;
    reg       data_lo;
    wire      mutex_y_if;
    wire      mutex_y_case;
    wire      overlap_y_if;
    wire      overlap_y_ordered;
    wire      overlap_y_parallel;
    integer   vector;
    integer   errors;
    reg       mutex_expected;
    reg       overlap_expected;

    mutex_if u_mutex_if (
        .mode(mode), .data0(data0), .data1(data1), .y(mutex_y_if)
    );
    mutex_case_parallel u_mutex_case (
        .mode(mode), .data0(data0), .data1(data1), .y(mutex_y_case)
    );
    overlap_if u_overlap_if (
        .req_hi(req_hi), .req_lo(req_lo), .data_hi(data_hi),
        .data_lo(data_lo), .y(overlap_y_if)
    );
    overlap_case_ordered u_overlap_ordered (
        .req_hi(req_hi), .req_lo(req_lo), .data_hi(data_hi),
        .data_lo(data_lo), .y(overlap_y_ordered)
    );
    overlap_case_parallel u_overlap_parallel (
        .req_hi(req_hi), .req_lo(req_lo), .data_hi(data_hi),
        .data_lo(data_lo), .y(overlap_y_parallel)
    );

    initial begin
        errors = 0;
        mode = 0;
        data0 = 0;
        data1 = 0;
        req_hi = 0;
        req_lo = 0;
        data_hi = 0;
        data_lo = 0;

        // Independent Boolean specification; no if or case is reused here.
        for (vector = 0; vector < 16; vector = vector + 1) begin
            {mode, data0, data1} = vector[3:0];
            #1;
            mutex_expected = ((mode == 2'b01) & data0) |
                             ((mode == 2'b10) & data1);
            if ((mutex_y_if !== mutex_expected) ||
                (mutex_y_case !== mutex_expected)) begin
                errors = errors + 1;
                $display("MUTEX_FAIL vector=%0d mode=%b data0=%b data1=%b if=%b case=%b expected=%b",
                         vector, mode, data0, data1, mutex_y_if,
                         mutex_y_case, mutex_expected);
            end else begin
                $display("MUTEX_PASS vector=%0d mode=%b data0=%b data1=%b y=%b",
                         vector, mode, data0, data1, mutex_expected);
            end
        end

        for (vector = 0; vector < 16; vector = vector + 1) begin
            {req_hi, req_lo, data_hi, data_lo} = vector[3:0];
            #1;
            overlap_expected = (req_hi & data_hi) |
                               (~req_hi & req_lo & data_lo);
            if ((overlap_y_if !== overlap_expected) ||
                (overlap_y_ordered !== overlap_expected) ||
                (overlap_y_parallel !== overlap_expected)) begin
                errors = errors + 1;
                $display("OVERLAP_RTL_FAIL vector=%0d req=%b%b data=%b%b if=%b ordered=%b parallel=%b expected=%b",
                         vector, req_hi, req_lo, data_hi, data_lo,
                         overlap_y_if, overlap_y_ordered,
                         overlap_y_parallel, overlap_expected);
            end else begin
                $display("OVERLAP_RTL_PASS vector=%0d req=%b%b data=%b%b y=%b",
                         vector, req_hi, req_lo, data_hi, data_lo,
                         overlap_expected);
            end
        end

        if (errors != 0)
            $fatal(1, "RTL_FAIL vectors=32 errors=%0d", errors);
        $display("RTL_PASS vectors=32 errors=0");
        $finish;
    end
endmodule
