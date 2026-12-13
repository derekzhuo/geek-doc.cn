// 共享 package 变体：纯增量新增一个操作码参数，
// 所有 import types_pkg 的模块都受影响，crc 不依赖 package 不应被选中。
package types_pkg;
  parameter int DATA_W = 8;
  parameter int FIFO_DEPTH = 4;
  typedef logic [DATA_W-1:0] data_t;
  parameter logic [7:0] ALU_OP_ADD = 8'h01;
  parameter logic [7:0] ALU_OP_XOR = 8'h02;
  parameter logic [7:0] ALU_OP_OR  = 8'h03;
endpackage
