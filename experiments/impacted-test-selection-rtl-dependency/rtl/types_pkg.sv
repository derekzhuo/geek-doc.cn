package types_pkg;
  parameter int DATA_W = 8;
  parameter int FIFO_DEPTH = 4;
  typedef logic [DATA_W-1:0] data_t;
  parameter logic [7:0] ALU_OP_ADD = 8'h01;
  parameter logic [7:0] ALU_OP_XOR = 8'h02;
endpackage
