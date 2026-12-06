// 问题注入版：同一模块内同时埋入三类问题中的两类 RTL 问题，
// 第三类（有符号/无符号转换）在 dpi/dpi_broken.cpp 的 C++ 侧。
module warn_demo(
    input  logic        clk,
    input  logic        rst_n,
    input  logic        strobe_in,      // 问题①未使用信号：该输入端口在模块内从未被读取
    input  logic [15:0] wide_data,
    output logic [7:0]  high_data,
    output logic [7:0]  narrow_data,
    output logic [31:0] dpi_word
);
    import "DPI-C" function int dpi_scale_byte(input byte signed_val);

    // high_data 消费 wide_data 高 8 位，避免把位宽截断和部分位未使用混为一谈
    assign high_data = wide_data[15:8];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            narrow_data <= 8'd0;
        end else begin
            narrow_data <= wide_data;  // 问题②位宽截断：16 位 RHS 直接赋给 8 位 LHS
        end
    end

    byte signed_byte;
    int  dpi_raw;
    assign signed_byte = byte'(wide_data[7:0]);
    // 问题③的 SV 侧边界：byte 为有符号 8 位，转换问题发生在 C++ 形参类型上
    assign dpi_raw     = dpi_scale_byte(signed_byte);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dpi_word <= 32'd0;
        end else begin
            dpi_word <= dpi_raw;
        end
    end
endmodule
