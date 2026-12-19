`timescale 1ns/1ps
`default_nettype none

module prereq_good_tb;
    reg         clk;
    reg         rst_n;

    reg  [31:0] mux_a;
    reg  [31:0] mux_b;
    reg         mux_sel;
    wire [31:0] mux_y;

    reg  [3:0] add_a;
    reg  [3:0] add_b;
    wire [4:0] add_sum;

    reg  [11:0] imm;
    wire [31:0] sext;

    reg         en;
    reg  [7:0]  d;
    wire [7:0]  q;
    wire [7:0]  q1;
    wire [7:0]  q2;

    reg         we;
    reg  [1:0]  waddr;
    reg  [1:0]  raddr;
    reg  [7:0]  wdata;
    wire [7:0]  rdata;

    integer errors = 0;

    prereq_mux32 u_mux (
        .a(mux_a), .b(mux_b), .sel(mux_sel), .y(mux_y)
    );

    prereq_adder u_adder (
        .a(add_a), .b(add_b), .sum(add_sum)
    );

    prereq_sext u_sext (
        .imm(imm), .extended(sext)
    );

    prereq_reg u_reg (
        .clk(clk), .rst_n(rst_n), .en(en), .d(d), .q(q)
    );

    prereq_pair u_pair (
        .clk(clk), .rst_n(rst_n), .d(d), .q1(q1), .q2(q2)
    );

    prereq_mem u_mem (
        .clk(clk), .we(we), .waddr(waddr), .raddr(raddr),
        .wdata(wdata), .rdata(rdata)
    );

    always #5 clk = ~clk;

    task check32;
        input [31:0] actual;
        input [31:0] expected;
        input [8*20-1:0] label;
        begin
            if (actual !== expected) begin
                $display("FAIL %0s expected=%08x actual=%08x",
                         label, expected, actual);
                errors = errors + 1;
            end
        end
    endtask

    initial begin
        clk = 0;
        rst_n = 1;
        mux_a = 32'h11111111;
        mux_b = 32'h22222222;
        mux_sel = 0;
        add_a = 4'd15;
        add_b = 4'd1;
        imm = 12'hfff;
        en = 0;
        d = 8'h00;
        we = 0;
        waddr = 2'd0;
        raddr = 2'd1;
        wdata = 8'h00;

        #1;
        check32(mux_y, 32'h11111111, "mux default");
        mux_sel = 1;
        #1;
        check32(mux_y, 32'h22222222, "mux selected");
        check32(add_sum, 32'd16, "adder carry");
        check32(sext, 32'hffffffff, "negative sext");
        imm = 12'h7ff;
        #1;
        check32(sext, 32'h000007ff, "positive sext");

        rst_n = 0;
        #1;
        check32(q, 32'd0, "async reset q");

        @(negedge clk);
        rst_n = 1;
        en = 1;
        d = 8'haa;
        we = 1;
        waddr = 2'd1;
        raddr = 2'd1;
        wdata = 8'h3c;

        @(posedge clk);
        #1;
        check32(q, 32'haa, "reg enable");
        check32(q1, 32'haa, "pair q1 first");
        check32(q2, 32'd0, "pair q2 old q1");
        check32(rdata, 32'h3c, "mem write read");

        @(negedge clk);
        en = 0;
        d = 8'h55;
        we = 0;

        @(posedge clk);
        #1;
        check32(q, 32'haa, "reg hold");
        check32(q1, 32'h55, "pair q1 second");
        check32(q2, 32'haa, "pair q2 previous");

        if (errors == 0) begin
            $display("prereq_good_tb: ALL TESTS PASSED");
            $finish(0);
        end else begin
            $display("prereq_good_tb: %0d FAILURE(S)", errors);
            $fatal(1, "prereq good test failed");
        end
    end
endmodule

`default_nettype wire
