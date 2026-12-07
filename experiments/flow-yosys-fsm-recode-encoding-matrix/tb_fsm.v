// 等价回归：RTL 参考 ref_dut 与某档编码综合出的 gate_dut 逐拍比对 mode
// 激励用 8 位 LFSR 产生确定性 go 序列，并在中段插一次复位，固定种子可复现
`timescale 1ns/1ps
module tb_fsm;
    reg clk = 0;
    always #5 clk = ~clk;

    reg rst, go;
    wire [2:0] mode_ref, mode_gate;

    ref_dut  r (.clk(clk), .rst(rst), .go(go), .mode(mode_ref));
    gate_dut g (.clk(clk), .rst(rst), .go(go), .mode(mode_gate));

    integer i, mism;
    reg [7:0] lfsr;

    initial begin
        lfsr = 8'hA5;
        mism = 0;
        rst = 1; go = 0;
        repeat (3) @(negedge clk);
        rst = 0;

        for (i = 0; i < 256; i = i + 1) begin
            // 8 位 Galois LFSR，固定初值，给出可复现的 go 流
            lfsr = lfsr[0] ? (lfsr >> 1) ^ 8'hB8 : (lfsr >> 1);
            go = lfsr[0];
            if (i == 120) begin
                rst = 1;
                @(negedge clk);
                rst = 0;
            end
            @(negedge clk);
            if (mode_ref !== mode_gate) begin
                mism = mism + 1;
                $display("MISMATCH cycle=%0d ref=%0d gate=%0d", i, mode_ref, mode_gate);
            end
        end

        if (mism == 0)
            $display("FSM EQUIV PASS: 256 checked cycles (含一次中途复位), ref 与 gate mode 逐拍一致");
        else
            $display("FSM EQUIV FAIL: mism=%0d", mism);
        $finish;
    end
endmodule
