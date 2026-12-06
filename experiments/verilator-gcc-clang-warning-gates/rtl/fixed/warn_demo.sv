// 最小修复版：对照 rtl/broken/warn_demo.sv，只改两处，语义保持一致。
// 修复①：strobe_in 接入 high_data 的使能选择，端口不再悬空。
// 修复②：截断改为显式位选 wide_data[7:0]，保留与 broken 相同的低 8 位结果。
module warn_demo(
    input  logic        clk,
    input  logic        rst_n,
    input  logic        strobe_in,
    input  logic [15:0] wide_data,
    output logic [7:0]  high_data,
    output logic [7:0]  narrow_data,
    output logic [31:0] dpi_word
);
    import "DPI-C" function int dpi_scale_byte(input byte signed_val);

    assign high_data = strobe_in ? wide_data[15:8] : 8'd0;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            narrow_data <= 8'd0;
        end else begin
            narrow_data <= wide_data[7:0];
        end
    end

    byte signed_byte;
    int  dpi_raw;
    assign signed_byte = byte'(wide_data[7:0]);
    assign dpi_raw     = dpi_scale_byte(signed_byte);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            dpi_word <= 32'd0;
        end else begin
            dpi_word <= dpi_raw;
        end
    end
endmodule
