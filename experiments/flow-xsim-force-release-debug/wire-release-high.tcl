set scenario wire_release_high
source common.tcl

run 30ns
show_ef011 before
set wforce [add_force -radix bin /tb_force_demo/w {1 0ns}]
puts "EF011_FORCE_OBJECT scenario=wire_release_high object=$wforce"
show_ef011 forced_at30
run 1ns
show_ef011 driver_high_before_release31
remove_forces $wforce
show_ef011 removed_while_driver_high_immediately31
run 1ps
show_ef011 removed_while_driver_high_settled31
run 2ns
show_ef011 driver_low33
quit
