set scenario reg_before
source common.tcl

run 30ns
show_ef011 before
set qforce [add_force -radix bin /tb_force_demo/q {1 0ns}]
puts "EF011_FORCE_OBJECT scenario=reg_before object=$qforce"
show_ef011 forced_at30
run 3ns
show_ef011 before_posedge33
remove_forces $qforce
show_ef011 removed_before_posedge_immediately33
run 1ps
show_ef011 removed_before_posedge_settled33
run 2ns
show_ef011 next_posedge35
quit
