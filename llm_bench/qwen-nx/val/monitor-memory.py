import json,time,pathlib,signal
running=True
def stop(*args):
 global running;running=False
signal.signal(signal.SIGTERM,stop)
while running:
 m={line.split()[0].rstrip(':'):int(line.split()[1]) for line in pathlib.Path('/proc/meminfo').read_text().splitlines()}
 v={line.split()[0]:int(line.split()[1]) for line in pathlib.Path('/proc/vmstat').read_text().splitlines()}
 print(json.dumps(dict(time=time.time(),mem_available_kib=m['MemAvailable'],swap_total_kib=m['SwapTotal'],swap_free_kib=m['SwapFree'],oom_kill=v['oom_kill'],pswpin=v['pswpin'],pswpout=v['pswpout'])),flush=True)
 time.sleep(2)
