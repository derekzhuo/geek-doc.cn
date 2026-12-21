package types_pkg;
    import common_pkg::DATA_W;
    import common_pkg::data_word_t;

    localparam logic [3:0] MAX_LEN = 4'd12;

    typedef struct packed {
        data_word_t data;
        logic [3:0] len;
    } packet_t;
endpackage
