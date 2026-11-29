module tick_enable (
    input  wire enable,
    output wire tick
);
    assign tick = enable;
endmodule
