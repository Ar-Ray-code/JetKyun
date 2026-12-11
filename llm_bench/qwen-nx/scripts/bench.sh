#!/bin/bash
# Benchmark decode speed for one or more models and write results/<date>/.
# usage: scripts/bench.sh [model...]        (default: every models/*/model.env)
# Starts the required RPC workers and llama-server for each model in turn; the server is
# left running with the last model. Requests are sent from the host node itself.
source "$(dirname "$0")/lib.sh"

models=("$@")
[ ${#models[@]} -gt 0 ] || mapfile -t models < <(list_models)
out=$REPO_DIR/results/$(date +%Y-%m-%d)
mkdir -p "$out"

"$(dirname "$0")/rpc-workers.sh" up
on "$HOST_NODE" "mkdir -p $REMOTE_DIR/bench"
scp -q "${SSH_OPTS[@]}" "$REPO_DIR"/bench/decode_bench.py "$REPO_DIR"/bench/prompts.json "$HOST_NODE:$REMOTE_DIR/bench/"

for m in "${models[@]}"; do
    load_model "$m"
    "$(dirname "$0")/server.sh" start "$m"
    log "benchmarking $m"
    on "$HOST_NODE" "python3 $REMOTE_DIR/bench/decode_bench.py --url http://127.0.0.1:$SERVER_PORT --model $MODEL_ALIAS --out $REMOTE_DIR/bench/${m//\//-}.json" \
        | tail -1
    scp -q "${SSH_OPTS[@]}" "$HOST_NODE:$REMOTE_DIR/bench/${m//\//-}.json" "$out/${m//\//-}.json"
    python3 - "$out/${m//\//-}.json" "$m" "$NODES" "$CTX" <<'EOF'
import json, sys
p, name, nodes, ctx = sys.argv[1:]
d = json.load(open(p))
d['summary'].update(name=name, nodes=int(nodes), ctx=int(ctx))
for r in d['requests']:
    r.pop('tokens', None)
json.dump(d, open(p, 'w'), indent=1)
EOF
done

python3 - "$out" <<'EOF'
import json, pathlib, sys
out = pathlib.Path(sys.argv[1])
rows = [json.loads(p.read_text())['summary'] for p in sorted(out.glob('*.json'))]
rows.sort(key=lambda r: -r['median_tps'])
lines = ['| model | ctx | Xavier NX nodes | tok/s (median) |', '| --- | --- | --- | --- |']
lines += [f"| {r['name']} | {r['ctx'] // 1024}k | {r['nodes']} | {r['median_tps']:.1f} |" for r in rows]
(out / 'summary.md').write_text('\n'.join(lines) + '\n')
print('\n'.join(lines))
EOF
