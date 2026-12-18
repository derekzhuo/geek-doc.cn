proc show_ef011 {tag} {
    set now [current_time]
    set rst [get_value /tb_force_demo/rst_n]
    set data [get_value /tb_force_demo/d]
    set drv [get_value /tb_force_demo/driver]
    set q [get_value /tb_force_demo/q]
    set w [get_value /tb_force_demo/w]
    puts "EF011_MARKER scenario=$::scenario tag=$tag time=$now rst_n=$rst d=$data driver=$drv q=$q w=$w"
}
