module master_legal (link_if.master bus);
    assign bus.req = 1'b1;
endmodule

module slave_legal (link_if.slave bus);
    assign bus.ready = 1'b1;
endmodule

module master_reverse (link_if.master bus);
    assign bus.ready = 1'b1;
endmodule

module slave_reverse (link_if.slave bus);
    assign bus.req = 1'b1;
endmodule

module master_shell (link_if.master bus);
    master_legal u_master (bus);
endmodule
