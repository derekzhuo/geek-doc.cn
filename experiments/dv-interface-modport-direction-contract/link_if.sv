interface link_if;
    logic req;
    logic ready;

    modport master (
        output req,
        input  ready
    );

    modport slave (
        input  req,
        output ready
    );
endinterface
