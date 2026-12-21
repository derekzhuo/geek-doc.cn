break batch_observe
commands 1
silent
printf "BP_HIT iteration=%d marker=0x%x\n", iteration, batch_marker
continue
end
run
printf "SCRIPT_AFTER_RUN\n"
