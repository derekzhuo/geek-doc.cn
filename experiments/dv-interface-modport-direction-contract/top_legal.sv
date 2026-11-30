module top_legal (
    output logic req,
    output logic ready
);
    link_if bus ();

    master_legal u_master (bus);
    slave_legal  u_slave  (bus);

    assign req = bus.req;
    assign ready = bus.ready;
endmodule
