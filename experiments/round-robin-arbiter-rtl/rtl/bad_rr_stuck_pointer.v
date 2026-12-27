`timescale 1ns/1ps
// 阴性对照：轮询仲裁器忘了在授权后推进指针——ptr 永远停在复位值 0001。
// 表现：选人退化成固定优先级，公平性检查（每主授权次数、最大等待跨度）应当抓住它。
module bad_rr_stuck_pointer #(
    parameter N = 4
)(
    input  wire         clk,
    input  wire         rst_n,
    input  wire [N-1:0] req,
    output reg  [N-1:0] grant,
    output reg  [N-1:0] owner,
    output reg          locked,
    output reg  [N-1:0] ptr
);
    wire [N-1:0] mask;
    wire [N-1:0] masked;
    reg  [N-1:0] pick_hi;
    reg  [N-1:0] pick_all;
    reg  [N-1:0] pick;
    reg  [N-1:0] hold_ok;
    reg          higher_hi;
    reg          higher_all;
    integer      i;

    assign mask   = ~(ptr - {{(N-1){1'b0}}, 1'b1});
    assign masked = req & mask;

    always @* begin
        pick_hi   = {N{1'b0}};
        higher_hi = 1'b0;
        for (i = 0; i < N; i = i + 1) begin
            pick_hi[i] = masked[i] & ~higher_hi;
            higher_hi  = higher_hi | masked[i];
        end
    end

    always @* begin
        pick_all   = {N{1'b0}};
        higher_all = 1'b0;
        for (i = 0; i < N; i = i + 1) begin
            pick_all[i] = req[i] & ~higher_all;
            higher_all  = higher_all | req[i];
        end
    end

    always @* begin
        if (|masked)
            pick = pick_hi;
        else
            pick = pick_all;
    end

    always @* begin
        hold_ok = (locked && (|(req & owner))) ? owner : {N{1'b0}};
        if (|hold_ok)
            grant = owner;
        else
            grant = pick;
    end

    // 缺陷所在：ptr 只在复位时赋值，授权后从不推进
    always @(posedge clk) begin
        if (!rst_n) begin
            locked <= 1'b0;
            owner  <= {N{1'b0}};
            ptr    <= {{(N-1){1'b0}}, 1'b1};
        end else begin
            locked <= |grant;
            owner  <= grant;
        end
    end
endmodule
