// bad_packet.sv —— 违例模块：刻意集中常见编码规范问题，仅供 lint 对照，禁止复用。
// 与 good_packet 使用同一组迷你接口（时钟/复位/valid/ready/data），便于并排比较。
// 埋入的问题：
//   1. 命名违例：camelCase 时钟 sysClk、高有效复位 rst、自造缩写 vld/rdy/din；
//   2. 复位策略违例：高有效异步复位，与项目低有效、同步释放的 reset_sync 策略冲突；
//   3. 时序逻辑使用阻塞赋值（BLKSEQ），且阻塞赋值派生新值，存在仿真竞争；
//   4. 位宽违例：8 位总线截断到 4 位、越界 part select、实例化端口位宽错配；
//   5. 未驱动信号 dbg_bus（UNDRIVEN）、未使用输入 spare_en/rdy_out（UNUSED）；
//   6. 组合 always 敏感表不完整，漏掉 tmp（当前 lint 工具不告警，属工具盲区）。
`timescale 1ns/1ps
module bad_packet (
    input              sysClk,
    input              rst,
    input              vld,
    output reg         rdy,
    input      [7:0]   din,
    output reg         vld_out,
    input              rdy_out,
    output reg [7:0]   dout,
    output reg [7:0]   dbg_bus,
    input              spare_en
);

    reg [7:0] tmp;
    reg [3:0] narrow;
    reg [7:0] comb_sum;
    reg [3:0] hold_q;

    // 位宽错配实例化：4 位 narrow 接 8 位输入 d，8 位输出 q 接 4 位 hold_q
    bad_hold #(.W(8)) u_bad_hold (
        .d(narrow),
        .q(hold_q)
    );

    // 异步高有效复位 + 时序逻辑阻塞赋值
    always @(posedge sysClk or posedge rst) begin
        if (rst) begin
            rdy     = 1'b0;
            vld_out = 1'b0;
            dout    = 8'd0;
            tmp     = 8'd0;
            narrow  = 4'd0;
        end else begin
            if (vld) begin
                tmp     = din + 1'b1;   // 阻塞赋值 + 1 位常量向 8 位扩展
                narrow  = din;          // 8 位向 4 位截断
                dout    = din[11:4];    // 越界 part select：din 只有 8 位
                vld_out = 1'b1;
            end
        end
    end

    // 敏感表只写了 din，漏掉 tmp：综合结果与仿真结果可能不一致
    always @(din) begin
        comb_sum = din + tmp;
    end

    // dbg_bus 声明后从未驱动；spare_en、rdy_out 从未被读取；hold_q 从未被读取

endmodule
