`include "config.svh"

module tb_include;
    localparam integer WIDTH = `CFG_WIDTH;
    logic [WIDTH-1:0] payload;

    initial begin
        payload = {WIDTH{1'b0}};
        $display("HIT HEADER_ID=%0d HEADER_PATH=%s CFG_WIDTH=%0d",
                 `HEADER_ID, `HEADER_PATH, `CFG_WIDTH);
`ifndef EXPECTED_HEADER_ID
        $fatal(1, "FAIL: EXPECTED_HEADER_ID was not supplied");
`else
        if (`HEADER_ID != `EXPECTED_HEADER_ID) begin
            $fatal(1, "FAIL: expected HEADER_ID=%0d", `EXPECTED_HEADER_ID);
        end
`endif
        if (`CFG_WIDTH != 8 || payload !== {WIDTH{1'b0}}) begin
            $fatal(1, "FAIL: common header interface changed");
        end
        $display("PASS expected_id=%0d payload_width=%0d",
                 `EXPECTED_HEADER_ID, WIDTH);
        $finish;
    end
endmodule
