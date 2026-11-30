module stat_w3 (
    input wire clk, rst, start, finish, ack,
    output wire busy, done
);
    onehot_fsm #(.STATE_W(3)) dut (
        .clk(clk), .rst(rst), .start(start), .finish(finish), .ack(ack),
        .busy(busy), .done(done)
    );
endmodule

module stat_w5 (
    input wire clk, rst, start, finish, ack,
    output wire busy, done
);
    onehot_fsm #(.STATE_W(5)) dut (
        .clk(clk), .rst(rst), .start(start), .finish(finish), .ack(ack),
        .busy(busy), .done(done)
    );
endmodule
