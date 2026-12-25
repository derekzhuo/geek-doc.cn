set pagination off
set confirm off
set architecture riscv:rv64
file kernel/kernel
target remote 127.0.0.1:1234
break swtch
continue
python
import gdb, struct

SREGS = ['s0','s1','s2','s3','s4','s5','s6','s7','s8','s9','s10','s11']
REG14 = ['ra','sp'] + SREGS

def ureg(name):
    return int(gdb.parse_and_eval('$' + name)) & 0xffffffffffffffff

def rd14(addr):
    data = gdb.selected_inferior().read_memory(addr, 14 * 8).tobytes()
    return list(struct.unpack('<14Q', data))

def regs_line(regs):
    return ' '.join('%s=0x%x' % (n, v) for n, v in zip(REG14, regs))

def mem_line(vals):
    return ','.join('0x%x' % v for v in vals)

def snapshot(k, extra=''):
    regs = [ureg(r) for r in REG14]
    print('STEP %02d pc=0x%x %s%s' % (k, ureg('pc'), regs_line(regs), extra))

a0 = ureg('a0')
a1 = ureg('a1')
newmem = rd14(a1)
snapshot(0, ' a0=0x%x a1=0x%x newmem=%s' % (a0, a1, mem_line(newmem)))
for i in range(1, 30):
    gdb.execute('stepi', to_string=True)
    extra = ''
    if ureg('pc') == 0x800023ec:
        extra = ' oldmem=%s' % mem_line(rd14(a0))
    snapshot(i, extra)
end
printf "\n=== STEP DONE ===\n"
detach
quit
