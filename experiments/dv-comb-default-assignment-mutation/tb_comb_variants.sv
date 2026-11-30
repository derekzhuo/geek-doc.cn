`timescale 1ns/1ps

module tb_comb_variants;
    logic [1:0] op;
    logic a;
    logic b;
    logic status_default;
    logic y_default;
    logic status_else;
    logic y_else;
    logic status_case;
    logic y_case;
    logic status_overwrite;
    logic y_overwrite;
    integer op_i;
    integer a_i;
    integer b_i;
    integer errors_default;
    integer errors_else;
    integer errors_case;
    integer errors_overwrite;

    comb_default_before u_default (
        .op(op), .a(a), .b(b), .status(status_default), .y(y_default)
    );
    comb_full_else u_else (
        .op(op), .a(a), .b(b), .status(status_else), .y(y_else)
    );
    comb_full_case u_case (
        .op(op), .a(a), .b(b), .status(status_case), .y(y_case)
    );
    comb_default_overwrite u_overwrite (
        .op(op), .a(a), .b(b), .status(status_overwrite), .y(y_overwrite)
    );

    function automatic logic [1:0] reference_model(
        input logic [1:0] ref_op,
        input logic ref_a,
        input logic ref_b
    );
        logic ref_status;
        logic ref_y;
        begin
            ref_status = (ref_op != 2'b11);
            case (ref_op)
                2'b00: ref_y = ref_a & ref_b;
                2'b01: ref_y = ref_a | ref_b;
                2'b10: ref_y = ref_a ^ ref_b;
                2'b11: ref_y = ~ref_a;
            endcase
            reference_model = {ref_status, ref_y};
        end
    endfunction

    task automatic check_variant(
        input string name,
        input logic [1:0] actual,
        input logic [1:0] expected,
        inout integer errors
    );
        begin
            if (actual !== expected) begin
                errors = errors + 1;
                $display("MISMATCH variant=%s op=%02b a=%0b b=%0b actual=%02b expected=%02b",
                         name, op, a, b, actual, expected);
            end
        end
    endtask

    initial begin
        errors_default = 0;
        errors_else = 0;
        errors_case = 0;
        errors_overwrite = 0;
        $display("EXHAUSTIVE vectors=16 order=op,a,b reference=independent_function");
        for (op_i = 0; op_i < 4; op_i = op_i + 1) begin
            for (a_i = 0; a_i < 2; a_i = a_i + 1) begin
                for (b_i = 0; b_i < 2; b_i = b_i + 1) begin
                    op = op_i[1:0];
                    a = a_i[0];
                    b = b_i[0];
                    #1;
                    $display("TRACE op=%02b a=%0b b=%0b expected=%02b default=%02b else=%02b case=%02b overwrite=%02b",
                             op, a, b, reference_model(op, a, b),
                             {status_default, y_default}, {status_else, y_else},
                             {status_case, y_case}, {status_overwrite, y_overwrite});
                    check_variant("default_before", {status_default, y_default},
                                  reference_model(op, a, b), errors_default);
                    check_variant("full_else", {status_else, y_else},
                                  reference_model(op, a, b), errors_else);
                    check_variant("full_case", {status_case, y_case},
                                  reference_model(op, a, b), errors_case);
                    check_variant("default_overwrite", {status_overwrite, y_overwrite},
                                  reference_model(op, a, b), errors_overwrite);
                end
            end
        end
        $display("SUMMARY variant=default_before vectors=16 errors=%0d", errors_default);
        $display("SUMMARY variant=full_else vectors=16 errors=%0d", errors_else);
        $display("SUMMARY variant=full_case vectors=16 errors=%0d", errors_case);
        $display("SUMMARY variant=default_overwrite vectors=16 errors=%0d", errors_overwrite);
        if ((errors_default + errors_else + errors_case + errors_overwrite) != 0)
            $fatal(1, "TEST_FAIL total_errors=%0d",
                   errors_default + errors_else + errors_case + errors_overwrite);
        $display("TEST_PASS vectors_per_variant=16 total_errors=0");
        $finish;
    end
endmodule
