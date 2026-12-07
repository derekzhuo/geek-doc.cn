// 行为对照：教科书 FSM 与手工 one-hot 版本在同一激励下 mode 必须一致
`timescale 1ns/1ps
module tb_manual;
    reg clk = 0;
    always #5 clk = ~clk;

    reg rst, go;
    wire [2:0] mode_ref, mode_manual;

    fsm_moore        u_ref    (.clk(clk), .rst(rst), .go(go), .mode(mode_ref));
    fsm_manual_onehot u_manual (.clk(clk), .rst(rst), .go(go), .mode(mode_manual));

    integer i, mism;
    reg [7:0] lfsr;

    initial begin
        lfsr = 8'hA5; mism = 0;
        rst = 1; go = 0;
        repeat (3) @(negedge clk);
        rst = 0;
        for (i = 0; i < 256; i = i + 1) begin
            lfsr = lfsr[0] ? (lfsr >> 1) ^ 8'hB8 : (lfsr >> 1);
            go = lfsr[0];
            if (i == 120) begin rst = 1; @(negedge clk); rst = 0; end
            @(negedge clk);
            if (mode_ref !== mode_manual) begin
                mism = mism + 1;
                $display("MANUAL MISMATCH cycle=%0d ref=%0d manual=%0d", i, mode_ref, mode_manual);
            end
        end
        if (mism == 0)
            $display("MANUAL EQUIV PASS: 256 checked cycles, fsm_moore 与手工 one-hot mode 逐拍一致");
        else
            $display("MANUAL EQUIV FAIL: mism=%0d", mism);
        $finish;
    end
endmodule
