puts "EF011_UNSUPPORTED_BEGIN"
catch {force /tb_force_demo/w 1'b1} force_message
puts "EF011_TCL_FORCE_MESSAGE=$force_message"
catch {release /tb_force_demo/w} release_message
puts "EF011_TCL_RELEASE_MESSAGE=$release_message"
puts "EF011_UNSUPPORTED_END"
quit
