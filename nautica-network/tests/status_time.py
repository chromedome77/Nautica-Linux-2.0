"""Time one read-only command with both daemons already running. Print no device data."""
import os, statistics, subprocess as sp, sys, tempfile, time
from pathlib import Path

binary = Path(sys.argv[1]).resolve()
env = {**os.environ, 'LC_ALL':'C'}
args = ['-t','-f','DEVICE,TYPE,STATE','device','status']
samples = [[], []]
with tempfile.TemporaryDirectory() as folder:
    sock = Path(folder)/'observer'
    daemon = sp.Popen([binary/'nautica-networkd','--observe',sock])
    try:
        for _ in range(100):
            if sock.exists(): break
            assert daemon.poll() is None
            time.sleep(.02)
        commands = [[binary/'nmcli','--socket',sock], ['/usr/bin/nmcli']]
        for i in range(34):
            rows = [None,None]
            for n in (i%2,1-i%2):
                start = time.perf_counter_ns()
                result = sp.check_output(commands[n]+args,env=env,timeout=4)
                elapsed = (time.perf_counter_ns()-start)/1e6
                rows[n] = sorted(line for line in result.splitlines()
                                 if line.split(b':')[1:2] in ([b'wifi'],[b'ethernet']))
                if i>=4: samples[n].append(elapsed)
            if not rows[0] or rows[0]!=rows[1]:
                sys.exit('Physical status differs or is unavailable. No comparison.')
    finally:
        daemon.terminate()
        daemon.wait(timeout=3)
print('30 alternating pairs after 4 warmups, matching Ethernet and Wi-Fi rows')
for name, times in zip(['Nautica observer','NetworkManager'], samples):
    print(f'{name} median {statistics.median(times):.3f} ms, p95 {sorted(times)[28]:.3f} ms')
