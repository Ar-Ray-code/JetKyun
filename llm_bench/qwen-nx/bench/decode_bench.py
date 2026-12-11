#!/usr/bin/env python3
"""Decode-speed benchmark against a llama-server /completion endpoint.

Each prompt in prompts.json is sent `--reps` times with temperature 0, a fixed seed,
cache_prompt=false and ignore_eos, generating `--n-predict` tokens. The reported value
is the median of the server's timings.predicted_per_second.
"""
import argparse
import json
import pathlib
import statistics
import time
import urllib.request

ap = argparse.ArgumentParser()
ap.add_argument('--url', default='http://127.0.0.1:8080')
ap.add_argument('--model', required=True, help='model alias sent in the request')
ap.add_argument('--prompts', default=str(pathlib.Path(__file__).with_name('prompts.json')))
ap.add_argument('--reps', type=int, default=2)
ap.add_argument('--n-predict', type=int, default=128)
ap.add_argument('--out', help='write per-request results and summary to this JSON file')
args = ap.parse_args()

prompts = json.loads(pathlib.Path(args.prompts).read_text())
rows = []
for rep in range(args.reps):
    for i, prompt in enumerate(prompts):
        body = dict(model=args.model, prompt=prompt, n_predict=args.n_predict, temperature=0, seed=360035,
                    cache_prompt=False, ignore_eos=True, return_tokens=True, repeat_penalty=1.0,
                    presence_penalty=0, frequency_penalty=0)
        req = urllib.request.Request(args.url + '/completion', json.dumps(body).encode(),
                                     {'Content-Type': 'application/json'})
        t0 = time.monotonic()
        with urllib.request.urlopen(req, timeout=600) as r:
            x = json.load(r)
        assert x['tokens_predicted'] == args.n_predict, x['tokens_predicted']
        t = x['timings']
        row = dict(rep=rep, prompt=i, elapsed_s=round(time.monotonic() - t0, 3),
                   prompt_n=t['prompt_n'], predicted_n=t['predicted_n'],
                   predicted_per_second=t['predicted_per_second'],
                   draft_n=t.get('draft_n'), draft_n_accepted=t.get('draft_n_accepted'), tokens=x['tokens'])
        rows.append(row)
        print(json.dumps({k: v for k, v in row.items() if k != 'tokens'}), flush=True)

tps = [r['predicted_per_second'] for r in rows]
summary = dict(model=args.model, requests=len(rows), n_predict=args.n_predict, reps=args.reps,
               median_tps=statistics.median(tps), mean_tps=statistics.mean(tps), min_tps=min(tps), max_tps=max(tps))
print(json.dumps(summary), flush=True)
if args.out:
    pathlib.Path(args.out).write_text(json.dumps(dict(summary=summary, requests=rows), indent=1))
