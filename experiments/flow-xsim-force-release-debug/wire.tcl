set scenario wire
source common.tcl

run 30ns
show_ef011 before
set wforce [add_force -radix bin /tb_force_demo/w {1 0ns}]
puts "EF011_FORCE_OBJECT scenario=wire object=$wforce"
show_ef011 forced_at30
run 1ns
show_ef011 driver_high_still_forced31
run 2ns
show_ef011 driver_low_still_forced33
remove_forces $wforce
show_ef011 removed_immediately33
run 1ps
show_ef011 removed_settled33
run 8ns
show_ef011 follows_driver_high41
run 2ns
show_ef011 follows_driver_low43
quit
