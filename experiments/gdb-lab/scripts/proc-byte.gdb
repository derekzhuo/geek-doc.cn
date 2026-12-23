python
import gdb


class RawByte(gdb.Command):
    """Read one byte through /proc/PID/mem, bypassing GDB breakpoint shadow."""

    def __init__(self):
        super(RawByte, self).__init__("raw-byte", gdb.COMMAND_DATA)

    def invoke(self, arg, from_tty):
        pid = gdb.selected_inferior().pid
        addr = int(gdb.parse_and_eval(arg))
        with open("/proc/%d/mem" % pid, "rb", 0) as mem:
            mem.seek(addr)
            byte = mem.read(1)[0]
        print("RAW_BYTE=0x%02x ADDR=0x%x" % (byte, addr))


RawByte()
end
