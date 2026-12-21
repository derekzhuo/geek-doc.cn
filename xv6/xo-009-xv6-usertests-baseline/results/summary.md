# usertests baseline results

- Expected test entries: 75
- All runs complete and match inventory: true
- test_phase_seconds: from sending `usertests` to observing the terminal result marker.
- qemu_wall_seconds: inside the container around `make qemu`, including boot and shutdown.
- session_wall_seconds: host-side Docker/PTY session, including container startup.

| CPUS | status | OK | failed | unfinished | test phase s | QEMU wall s |
|---:|---|---:|---:|---:|---:|---:|
| 1 | passed | 75 | 0 | 0 | 500.58 | 502.096 |
| 2 | passed | 75 | 0 | 0 | 509.1 | 510.545 |
| 4 | passed | 75 | 0 | 0 | 538.318 | 539.808 |
