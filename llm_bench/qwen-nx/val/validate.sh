#!/bin/bash
# validate.sh <label> [endurance-minutes] : run on the coordinator against VAL_URL (default 127.0.0.1:8080,
# forwarded to the host node). VAL_MODEL = model alias, VAL_OUT = results root (default ../results/validate).
# quality 20 tasks, Japanese chat 12, 15360-token input, N-minute continuous generation,
# 2-second memory/swap/OOM monitoring on the coordinator and VAL_NODES (user@host list, default from .env).
set -euo pipefail
label=$1; minutes=${2:-5}
v=$(cd -- "$(dirname -- "$0")" && pwd)
: "${VAL_MODEL:?set VAL_MODEL to the server model alias}"
export VAL_MODEL
export VAL_OUT=${VAL_OUT:-$v/../results/validate}
o=$VAL_OUT/validate-$label; mkdir -p "$o"
mon=$v/monitor-memory.py
# nodes to monitor (user@host ...); default: WORKER_NODES + HOST_NODE from the repository .env
if [ -z "${VAL_NODES:-}" ]; then
  env_file=${ENV_FILE:-$v/../.env}
  [ -f "$env_file" ] || { echo "set VAL_NODES or create $env_file" >&2; exit 1; }
  # shellcheck source=/dev/null
  VAL_NODES=$(source "$env_file"; for n in $WORKER_NODES $HOST_NODE; do case $n in *@*) printf '%s ' "$n" ;; *) printf '%s@%s ' "$NODE_USER" "$n" ;; esac; done)
fi
export VAL_NODES
read -r -a nodes <<< "$VAL_NODES"
pids=()
python3 "$mon" > "$o/memory-00.jsonl" & pids+=($!)
for i in "${!nodes[@]}"; do
  ssh -o BatchMode=yes "${nodes[$i]}" 'python3 -' < "$mon" > "$o/memory-0$((i+1)).jsonl" & pids+=($!)
done
cleanup() { for p in "${pids[@]}"; do kill "$p" 2>/dev/null || true; done; for n in "${nodes[@]}"; do ssh -n "$n" "pkill -f 'python3 -'" 2>/dev/null || true; done; }
trap cleanup EXIT
if [ -z "${ENDURANCE_ONLY:-}" ]; then
echo "== quality";   python3 $v/quality.py "validate-$label" > "$o/quality.log" 2>&1; tail -1 "$o/quality.log"
echo "== jp chat";   (python3 $v/jp_bench.py "$label" a; python3 $v/jp_bench.py "$label" b) > "$o/jp.log" 2>&1; grep "jp mean" "$o/jp.log"
echo "== long";      python3 $v/long_context.py "$o/long" 2>&1 | tail -1 | cut -c1-400
fi
echo "== endurance ${minutes} min"
python3 $v/endurance.py "$o/endurance" "$minutes" > "$o/endurance.log" 2>&1
python3 - "$o" <<'PY'
import json,sys,statistics,pathlib
o=pathlib.Path(sys.argv[1]); e=json.load(open(o/'endurance/endurance.json'))
v=[x['timings']['predicted_per_second'] for x in e['records']]
print("endurance requests",len(v),"tokens",128*len(v),"duration_s %.1f"%e['duration_s'],"median tok/s %.2f"%statistics.median(v))
PY
cleanup; trap - EXIT
python3 - "$o" <<'PY'
import json,sys,pathlib
o=pathlib.Path(sys.argv[1]); out={}
for i in range(len(list(o.glob('memory-*.jsonl')))):
    p=o/f'memory-{i:02}.jsonl'
    a=[json.loads(x) for x in p.read_text().splitlines() if x.strip()]
    if not a: continue
    out[f'{i:02}']=dict(samples=len(a),min_available_mib=round(min(x['mem_available_kib'] for x in a)/1024,1),
        swap_max_kib=max(x['swap_total_kib'] for x in a),oom_delta=a[-1]['oom_kill']-a[0]['oom_kill'],
        pswp_delta=(a[-1]['pswpin']-a[0]['pswpin'])+(a[-1]['pswpout']-a[0]['pswpout']))
(o/'memory-summary.json').write_text(json.dumps(out,indent=2)); print(json.dumps(out))
PY
