set scenario reg
source common.tcl

run 30ns
show_ef011 before
set qforce [add_force -radix bin /tb_force_demo/q {1 0ns}]
puts "EF011_FORCE_OBJECT scenario=reg object=$qforce"
show_ef011 forced_at30
run 5ns
run 1ps
show_ef011 forced_across_posedge35
run 5ns
show_ef011 between_edges40
remove_forces $qforce
show_ef011 removed_between_edges_immediately40
run 1ps
show_ef011 removed_between_edges_settled40
run 5ns
show_ef011 next_posedge45
run 5ns
show_ef011 normal_q_at50
set qforce2 [add_force -radix bin /tb_force_demo/q {1 0ns}]
puts "EF011_FORCE_OBJECT scenario=reg object=$qforce2"
show_ef011 forced_again50
run 7ns
show_ef011 reset_still_forced57
remove_forces $qforce2
show_ef011 removed_while_reset_low_immediately57
run 1ps
show_ef011 removed_while_reset_low_settled57
run 8ns
show_ef011 posedge_with_reset_low65
run 2ns
show_ef011 reset_deasserted67
run 8ns
show_ef011 normal_capture75
run 10ns
show_ef011 normal_capture85
quit
