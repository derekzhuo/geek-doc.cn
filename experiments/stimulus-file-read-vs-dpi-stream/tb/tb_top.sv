import "DPI-C" function int stimulus_next(output int txn_id, output int txn_data);
import "DPI-C" function void stimulus_check_output(input int got_data);
import "DPI-C" function int stimulus_finish();

module tb_top (
    input  logic        clk,
    input  logic        rst_n,
    input  logic [31:0] n_txns,
    output logic [31:0] tb_status
);
    logic in_valid;
    logic [31:0] in_data;
    logic out_valid;
    logic [31:0] out_data;

    integer unsigned issued;
    integer unsigned checked;
    integer rc;
    integer txn_id;
    integer txn_data;
    integer finished;

    stream_pipe dut (
        .clk(clk),
        .rst_n(rst_n),
        .in_valid(in_valid),
        .in_data(in_data),
        .out_valid(out_valid),
        .out_data(out_data)
    );

    initial begin
        in_valid = 1'b0;
        in_data = 32'd0;
        issued = 0;
        checked = 0;
        finished = 0;
        tb_status = 32'd0;
    end

    always @(negedge clk) begin
        if (!rst_n) begin
            in_valid = 1'b0;
        end else if (finished == 0) begin
            if (out_valid) begin
                stimulus_check_output(out_data);
                checked = checked + 1;
            end

            if (issued < n_txns) begin
                rc = stimulus_next(txn_id, txn_data);
                if (rc == 1) begin
                    in_valid = 1'b1;
                    in_data = txn_data;
                    issued = issued + 1;
                end else begin
                    in_valid = 1'b0;
                    finished = 1;
                    tb_status = 32'd2;
                    $display("STIM_ERROR dpi_next rc=%0d issued=%0d", rc, issued);
                    $finish;
                end
            end else begin
                in_valid = 1'b0;
            end

            if (issued == n_txns && checked == n_txns) begin
                finished = 1;
                tb_status = stimulus_finish();
                $finish;
            end
        end
    end
endmodule
