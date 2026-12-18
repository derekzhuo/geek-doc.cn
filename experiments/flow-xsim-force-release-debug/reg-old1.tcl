set scenario reg_old1
source common.tcl

run 20ns
show_ef011 q1_before_force0_at20
set qforce [add_force -radix bin /tb_force_demo/q {0 0ns}]
puts "EF011_FORCE_OBJECT scenario=reg_old1 object=$qforce"
show_ef011 forced0_at20
run 5ns
run 1ps
show_ef011 forced0_across_posedge25
run 5ns
show_ef011 before_remove_at30
remove_forces $qforce
show_ef011 removed_after_posedge25_immediately30
run 1ps
show_ef011 removed_after_posedge25_settled30
run 5ns
show_ef011 next_posedge35
quit
