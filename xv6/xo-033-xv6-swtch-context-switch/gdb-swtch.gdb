set pagination off
set confirm off
set architecture riscv:rv64
file kernel/kernel
target remote 127.0.0.1:1234

python
import gdb, struct

LIMIT = 80
ZOMBIE_TAIL = 2
SREGS = ['s0','s1','s2','s3','s4','s5','s6','s7','s8','s9','s10','s11']
REG14 = ['ra','sp'] + SREGS

CPU_CTX = int(gdb.parse_and_eval('(unsigned long)&cpus[0].context'))
PROC_BASE = int(gdb.parse_and_eval('(unsigned long)&proc[0]'))
PROC_SIZE = int(gdb.parse_and_eval('sizeof(struct proc)'))
CTX_OFF = int(gdb.parse_and_eval('(long)&((struct proc *)0)->context'))
SWTCH = int(gdb.parse_and_eval('(unsigned long)&swtch'))
SAVED_PC = SWTCH + 0x34
RET_PC = SWTCH + 0x68

def ureg(name):
    return int(gdb.parse_and_eval('$' + name)) & 0xffffffffffffffff

def rd14(addr):
    data = gdb.selected_inferior().read_memory(addr, 14 * 8).tobytes()
    return list(struct.unpack('<14Q', data))

def proc_idx(ctx):
    if ctx == CPU_CTX:
        return None
    off = ctx - CTX_OFF - PROC_BASE
    if off < 0 or off % PROC_SIZE != 0:
        return 'bad'
    idx = off // PROC_SIZE
    if idx >= 64:
        return 'bad'
    return idx

def proc_state(ctx):
    idx = proc_idx(ctx)
    if idx is None or idx == 'bad':
        return None
    return int(gdb.parse_and_eval('proc[%d].state' % idx))

def meta(ctx, pfx):
    if ctx == CPU_CTX:
        return '%s_kind=CPU %s_pid=0 %s_state=- %s_name=CPU %s_kstack=-' % (pfx, pfx, pfx, pfx, pfx)
    idx = proc_idx(ctx)
    if idx == 'bad':
        return '%s_kind=BAD %s_pid=0 %s_state=- %s_name=BAD %s_kstack=-' % (pfx, pfx, pfx, pfx, pfx)
    p = gdb.parse_and_eval('proc[%d]' % idx)
    return '%s_kind=proc%d %s_pid=%d %s_state=%d %s_name=%s %s_kstack=0x%x' % (
        pfx, idx, pfx, int(p['pid']), pfx, int(p['state']),
        pfx, p['name'].string(), pfx, int(p['kstack']))

def regs_line(regs):
    return ' '.join('%s=0x%x' % (n, v) for n, v in zip(REG14, regs))

def mem_line(vals):
    return ','.join('0x%x' % v for v in vals)

state = {'n': 0, 'cur': None}

class EntryBP(gdb.Breakpoint):
    def __init__(self):
        super().__init__('*0x%x' % SWTCH)
    def stop(self):
        state['n'] += 1
        k = state['n']
        a0 = ureg('a0')
        a1 = ureg('a1')
        regs = [ureg(r) for r in REG14]
        old_state = proc_state(a0)
        state['cur'] = {'k': k, 'old': a0, 'new': a1, 'entry_regs': regs, 'old_state': old_state}
        if old_state == 5:
            state['zombie_k'] = k
        print('SW%02d ENTRY pc=0x%x a0=0x%x a1=0x%x %s %s %s' % (
            k, SWTCH, a0, a1, meta(a0, 'old'), meta(a1, 'new'), regs_line(regs)))
        return False

class SavedBP(gdb.Breakpoint):
    def __init__(self):
        super().__init__('*0x%x' % SAVED_PC)
    def stop(self):
        cur = state['cur']
        k = cur['k']
        oldmem = rd14(cur['old'])
        newmem = rd14(cur['new'])
        cur['oldmem'] = oldmem
        cur['newmem'] = newmem
        print('SW%02d SAVED pc=0x%x oldmem=%s newmem=%s' % (k, SAVED_PC, mem_line(oldmem), mem_line(newmem)))
        return False

class LoadedBP(gdb.Breakpoint):
    def __init__(self):
        super().__init__('*0x%x' % RET_PC)
    def stop(self):
        cur = state['cur']
        k = cur['k']
        regs = [ureg(r) for r in REG14]
        cur['loaded'] = regs
        print('SW%02d LOADED pc=0x%x %s' % (k, RET_PC, regs_line(regs)))
        return False

class LandingBP(gdb.Breakpoint):
    def __init__(self, addr):
        super().__init__('*0x%x' % addr)
    def stop(self):
        cur = state['cur']
        k = cur['k']
        pc = ureg('pc'); sp = ureg('sp'); ra = ureg('ra'); a0 = ureg('a0'); a1 = ureg('a1')
        print('SW%02d LANDING pc=0x%x sp=0x%x ra=0x%x a0=0x%x a1=0x%x' % (k, pc, sp, ra, a0, a1))
        zk = state.get('zombie_k')
        if zk is not None and k >= zk + ZOMBIE_TAIL:
            return True
        return k >= LIMIT

EntryBP()
SavedBP()
LoadedBP()
for _name, _addr in [
    ('forkret', int(gdb.parse_and_eval('(unsigned long)&forkret'))),
    ('scheduler_ret', int(gdb.parse_and_eval('(unsigned long)&scheduler')) + 0x82),
    ('sched_ret', int(gdb.parse_and_eval('(unsigned long)&sched')) + 0x70),
]:
    LandingBP(_addr)
end
continue
printf "\n=== CAPTURE DONE ===\n"
detach
quit
