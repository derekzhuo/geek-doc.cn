(* whitebox, abc9_box, abc9_box_id=1 *)
module custom_pass_box (
    input  wire a,
    input  wire b,
    output wire y
);
    assign y = a ^ b;

    specify
        (a => y) = 100;
        (b => y) = 100;
    endspecify
endmodule
