`timescale 1ns/1ps

module vending_machine (
    input  logic       clk,
    input  logic       rst_n,
    input  logic       coin_valid,
    input  logic [3:0] coin_value,
    output logic [5:0] balance,
    output logic       vend,
    output logic       change_valid,
    output logic [5:0] change_value
);
    localparam logic [6:0] PRICE = 7'd7;
    localparam logic [6:0] MAX_BALANCE = 7'd63;

    typedef enum logic {COLLECT, COMMIT} state_t;
    state_t state;
    logic [6:0] coin_sum;

    always_comb begin
        coin_sum = {1'b0, balance} + {3'b0, coin_value};
    end

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            state        <= COLLECT;
            balance      <= 6'd0;
            vend         <= 1'b0;
            change_valid <= 1'b0;
            change_value <= 6'd0;
        end else begin
            vend         <= 1'b0;
            change_valid <= 1'b0;
            change_value <= 6'd0;

            case (state)
                COLLECT: begin
                    if (coin_valid && coin_sum <= MAX_BALANCE) begin
                        if (coin_sum >= PRICE) begin
                            state        <= COMMIT;
                            balance      <= 6'd0;
                            vend         <= 1'b1;
                            change_valid <= 1'b1;
                            change_value <= coin_sum - PRICE;
                        end else begin
                            balance <= coin_sum[5:0];
                        end
                    end
                end

                COMMIT: begin
                    state <= COLLECT;
`ifdef BUG_DUPLICATE_VEND
                    vend <= 1'b1;
`endif
                end

                default: begin
                    state   <= COLLECT;
                    balance <= 6'd0;
                end
            endcase
        end
    end
endmodule
