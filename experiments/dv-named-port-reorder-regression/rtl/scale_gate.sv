`timescale 1ns/1ps

module scale_gate #(
`ifdef PARAM_GAIN_3
    parameter [7:0] GAIN = 8'd3
`else
    parameter [7:0] GAIN = 8'd2
`endif
) (
`ifdef PORT_SWAP_ENABLE_VALID
    input  wire       valid,
    input  wire       enable,
`else
    input  wire       enable,
    input  wire       valid,
`endif
    input  wire [7:0] data,
    output wire       result_valid,
    output wire [15:0] result
`ifdef PORT_ADD_READY
    ,
    input  wire       ready
`endif
);

    wire [15:0] scaled;
    wire        allow;

    assign scaled = {8'h00, data} * {8'h00, GAIN};
`ifdef PORT_ADD_READY
    assign result_valid = valid && ready;
    assign allow = valid && enable && ready;
`else
    assign result_valid = valid;
    assign allow = valid && enable;
`endif
    assign result = allow ? scaled : 16'h0000;

endmodule
