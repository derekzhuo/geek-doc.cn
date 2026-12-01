// Shared package imported by both top-level modules.
// Any type or function declared here is part of the elaboration input
// for every top that depends on this file.
package shared_pkg;
  parameter int DATA_W = 8;
  typedef enum logic [1:0] {
    S_IDLE = 2'd0,
    S_RUN  = 2'd1,
    S_DONE = 2'd2
  } state_e;
  typedef logic [DATA_W-1:0] data_t;

  // TAG_PKG: commutative toggle point (a + b <-> b + a), same result.
  function automatic data_t pkg_add(input data_t a, input data_t b);
    pkg_add = a + b;
  endfunction
endpackage
