

  wire $auto$rtlil.cc:2401:Not$15

  wire width 4 $procmux$4_Y

  attribute \src "mutant_wrong_data.sv:10.22-10.29"
  wire width 4 $not$mutant_wrong_data.sv:10$2_Y

  attribute \src "mutant_wrong_data.sv:3.23-3.29"
  wire width 4 input 2 \data_i

  attribute \src "mutant_wrong_data.sv:2.23-2.26"
  wire input 1 \req

  attribute \src "mutant_wrong_data.sv:0.0-0.0"
  cell $dlatch $auto$proc_dlatch.cc:427:proc_dlatch$16
    parameter \WIDTH 4
    parameter \EN_POLARITY 1
    connect \Q \data_o
    connect \D $procmux$4_Y
    connect \EN $auto$rtlil.cc:2401:Not$15
  end

  attribute \src "mutant_wrong_data.sv:10.22-10.29"
  cell $not $not$mutant_wrong_data.sv:10$2
    parameter \Y_WIDTH 4
    parameter \A_WIDTH 4
    parameter \A_SIGNED 0
    connect \Y $not$mutant_wrong_data.sv:10$2_Y
    connect \A \data_i
  end

  connect $0\valid_o[0:0] \req
  connect $procmux$5_CMP \req
  connect $1\data_o[3:0] $procmux$4_Y
  connect \valid_o \req
  connect $procmux$4_Y $not$mutant_wrong_data.sv:10$2_Y
  connect $auto$rtlil.cc:2401:Not$15 \req
