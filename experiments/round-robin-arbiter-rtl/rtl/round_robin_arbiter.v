`timescale 1ns/1ps
// 轮询（Round-Robin）仲裁器（N 主），端口契约沿用 fixed_priority_arbiter，另加 one-hot 指针 ptr。
// 契约：
//   1) 空闲时同拍组合选人：从 ptr 指向的主开始按环形顺序找第一个请求者（ptr..N-1 不回绕的
//      高位段优先，高位段为空再回绕到 bit0 起找），请求出现当拍给出 grant；
//   2) grant 互斥且只发给请求者；grant 保持：持有者不撤请求不换人，更高优先级/更早位置插队不抢占；
//   3) 指针更新点：在「新赢家被锁存（owner <= grant）」的同一个上升沿，ptr <= 赢家左旋一位
//      （即赢家的下一位）；无授权时指针不动；保持期间 grant == owner，左旋一位仍等于当前 ptr。
module round_robin_arbiter #(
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
    reg  [N-1:0] next_ptr;
    reg          higher_hi;
    reg          higher_all;
    integer      i;

    // mask：ptr 位及其更高位为 1，屏蔽掉指针以下的位
    // ptr=0001 -> 1111；ptr=0010 -> 1110；ptr=0100 -> 1100；ptr=1000 -> 1000
    assign mask   = ~(ptr - {{(N-1){1'b0}}, 1'b1});
    assign masked = req & mask;

    // 高位段（ptr 及其之后，不回绕）：取最低置位，天然独热
    always @* begin
        pick_hi   = {N{1'b0}};
        higher_hi = 1'b0;
        for (i = 0; i < N; i = i + 1) begin
            pick_hi[i] = masked[i] & ~higher_hi;
            higher_hi  = higher_hi | masked[i];
        end
    end

    // 回绕段（全量请求）：从 bit0 起取最低置位
    always @* begin
        pick_all   = {N{1'b0}};
        higher_all = 1'b0;
        for (i = 0; i < N; i = i + 1) begin
            pick_all[i] = req[i] & ~higher_all;
            higher_all  = higher_all | req[i];
        end
    end

    // 选人：高位段非空先用高位段，否则回绕到 bit0 起找
    always @* begin
        if (|masked)
            pick = pick_hi;
        else
            pick = pick_all;
    end

    // grant 选择：已锁定且 owner 仍在请求 -> 保持 owner；否则用轮询选人结果
    always @* begin
        hold_ok = (locked && (|(req & owner))) ? owner : {N{1'b0}};
        if (|hold_ok)
            grant = owner;
        else
            grant = pick;
    end

    // 赢家的下一位 = 独热码循环左移一位
    always @* begin
        next_ptr = (grant << 1) | (grant >> (N - 1));
    end

    // 锁存赢家与指针：指针更新点 = 新赢家被锁存的同一个上升沿
    always @(posedge clk) begin
        if (!rst_n) begin
            locked <= 1'b0;
            owner  <= {N{1'b0}};
            ptr    <= {{(N-1){1'b0}}, 1'b1};   // 复位后从 m0 起步
        end else begin
            locked <= |grant;
            owner  <= grant;
            if (|grant)
                ptr <= next_ptr;
        end
    end
endmodule
