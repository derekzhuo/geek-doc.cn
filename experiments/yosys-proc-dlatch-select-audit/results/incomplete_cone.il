

  wire $auto$rtlil.cc:2401:Not$14

  wire width 4 $procmux$3_Y

  attribute \src "incomplete.sv:3.23-3.29"
  wire width 4 input 2 \data_i

  attribute \src "incomplete.sv:2.23-2.26"
  wire input 1 \req

  attribute \src "incomplete.sv:0.0-0.0"
  cell $dlatch $auto$proc_dlatch.cc:427:proc_dlatch$15
    parameter \WIDTH 4
    parameter \EN_POLARITY 1
    connect \Q \data_o
    connect \D $procmux$3_Y
    connect \EN $auto$rtlil.cc:2401:Not$14
  end

  connect $0\valid_o[0:0] \req
  connect $procmux$4_CMP \req
  connect $1\data_o[3:0] $procmux$3_Y
  connect \valid_o \req
  connect $procmux$3_Y \data_i
  connect $auto$rtlil.cc:2401:Not$14 \req
