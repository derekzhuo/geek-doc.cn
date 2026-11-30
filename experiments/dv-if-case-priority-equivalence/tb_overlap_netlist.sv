`timescale 1ns/1ps

module tb_overlap_netlist;
    reg  req_hi;
    reg  req_lo;
    reg  data_hi;
    reg  data_lo;
    wire y;
    integer vector;
    integer errors;
    reg expected;

`ifdef DUT_PARALLEL
    overlap_case_parallel dut (
`elsif DUT_IF
    overlap_if dut (
`else
    overlap_case_ordered dut (
`endif
        .req_hi(req_hi), .req_lo(req_lo), .data_hi(data_hi),
        .data_lo(data_lo), .y(y)
    );

    initial begin
        errors = 0;
        req_hi = 0;
        req_lo = 0;
        data_hi = 0;
        data_lo = 0;
        for (vector = 0; vector < 16; vector = vector + 1) begin
            {req_hi, req_lo, data_hi, data_lo} = vector[3:0];
            #1;
            expected = (req_hi & data_hi) |
                       (~req_hi & req_lo & data_lo);
            if (y !== expected) begin
                errors = errors + 1;
                $display("NETLIST_MISMATCH vector=%0d req_hi=%b req_lo=%b data_hi=%b data_lo=%b actual=%b expected=%b",
                         vector, req_hi, req_lo, data_hi, data_lo, y, expected);
            end else begin
                $display("NETLIST_MATCH vector=%0d req_hi=%b req_lo=%b data_hi=%b data_lo=%b y=%b",
                         vector, req_hi, req_lo, data_hi, data_lo, y);
            end
        end
        if (errors != 0)
            $fatal(1, "NETLIST_FAIL vectors=16 errors=%0d", errors);
        $display("NETLIST_PASS vectors=16 errors=0");
        $finish;
    end
endmodule
