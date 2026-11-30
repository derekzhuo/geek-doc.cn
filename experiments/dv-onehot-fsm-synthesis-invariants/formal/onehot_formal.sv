`timescale 1ns/1ps

module onehot_formal (
    input wire clk,
    input wire rst,
    input wire start,
    input wire finish,
    input wire ack,
    input wire inject_valid,
    input wire [2:0] inject_state
);
    wire busy;
    wire done;
    wire [2:0] state_obs;

    onehot_fsm #(.STATE_W(3)) dut (
        .clk(clk), .rst(rst), .start(start), .finish(finish), .ack(ack),
        .inject_valid(inject_valid), .inject_state(inject_state),
        .busy(busy), .done(done), .state_obs(state_obs)
    );

    reg past_valid = 1'b0;
    always @(posedge clk)
        past_valid <= 1'b1;

`ifdef NO_INJECT
    initial assume(rst);
    always @(posedge clk)
        assume(!inject_valid);

    always @(posedge clk) begin
        if (past_valid)
            a_onehot0: assert($onehot0(state_obs));
    end
`endif

    always @(posedge clk) begin
        if (past_valid && $past(past_valid) &&
            $past(!rst && !inject_valid) && !$onehot($past(state_obs)))
            a_default_recovery: assert(state_obs == 3'b001);
    end

`ifdef COVER
    always @(posedge clk)
        c_multihot_witness: cover(past_valid &&
              $past(inject_valid && inject_state == 3'b011) &&
              state_obs == 3'b011);

    always @(posedge clk)
        c_zero_recovers: cover(past_valid && $past(past_valid) &&
              $past(!rst && !inject_valid && state_obs == 3'b000) &&
              state_obs == 3'b001);
`endif
endmodule
