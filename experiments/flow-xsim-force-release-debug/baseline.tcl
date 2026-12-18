set scenario baseline
source common.tcl

run 30ns
show_ef011 before
run 5ns
run 1ps
show_ef011 after_posedge35
run 5ns
show_ef011 at40
run 5ns
show_ef011 after_posedge45
run 12ns
show_ef011 reset_asserted57
run 10ns
show_ef011 reset_deasserted67
run 8ns
show_ef011 captured_d1_at75
run 10ns
show_ef011 captured_d0_at85
run all
quit
