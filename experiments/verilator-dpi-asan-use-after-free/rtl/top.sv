module top;
    import "DPI-C" function void transaction_create(input int token, input int payload);
    import "DPI-C" function void transaction_release();
    import "DPI-C" function void callback_dispatch(input int cycle);

    initial begin
        $display("SV_VECTOR_BEGIN token=41 payload=112");
        transaction_create(41, 112);
        $display("SV_AFTER_CREATE");

        callback_dispatch(7);
        $display("SV_AFTER_EARLY_CALLBACK");

        transaction_release();
        $display("SV_AFTER_RELEASE");

        callback_dispatch(9);
        $display("SV_AFTER_LATE_CALLBACK");

        $finish;
    end
endmodule
