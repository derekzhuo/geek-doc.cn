set pagination off
set confirm off
file kernel/kernel
target remote :33441

break consoleinit
commands
  silent
  printf "INIT consoleinit\n"
  continue
end

break printkinit
commands
  silent
  printf "INIT printkinit\n"
  continue
end

break kinit
commands
  silent
  printf "INIT kinit\n"
  continue
end

break kvminit
commands
  silent
  printf "INIT kvminit\n"
  continue
end

break kvminithart
commands
  silent
  printf "INIT kvminithart\n"
  continue
end

break procinit
commands
  silent
  printf "INIT procinit\n"
  continue
end

break trapinit
commands
  silent
  printf "INIT trapinit\n"
  continue
end

break trapinithart
commands
  silent
  printf "INIT trapinithart\n"
  continue
end

break plicinit
commands
  silent
  printf "INIT plicinit\n"
  continue
end

break plicinithart
commands
  silent
  printf "INIT plicinithart\n"
  continue
end

break binit
commands
  silent
  printf "INIT binit\n"
  continue
end

break iinit
commands
  silent
  printf "INIT iinit\n"
  continue
end

break fileinit
commands
  silent
  printf "INIT fileinit\n"
  continue
end

break virtio_disk_init
commands
  silent
  printf "INIT virtio_disk_init\n"
  continue
end

break userinit
commands
  silent
  printf "INIT userinit\n"
  continue
end

break scheduler
commands
  silent
  printf "INIT scheduler\n"
  quit
end

continue
