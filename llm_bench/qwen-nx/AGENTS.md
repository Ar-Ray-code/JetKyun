# Notes for AI agents (qwen-nx)

State as of 2026-12-08. Read README.md first for layout and usage.

## Design

- One llama.cpp commit (`llama.commit`, 59b716523f1b) for both models. Patch order: `common/patches/*`, then
  `models/<m>/patches/*`. Model patches touch different files, so one image serves q36 and q40.
- The reduced-vocab MTP draft head lives in one header (`src/models/mtp-draft-vocab.h`, common/0004); model patches
  only call `mtp_draft_vocab_logits()`. Add a new MTP model the same way instead of copying the helper.
- q36 previously ran on llama.cpp cb7934c with ~200 lines of SM72 Q6_K/Q4_K decode kernels. Those were NOT ported:
  the new base without them is already faster (18.86 vs 18.40 tok/s). Keep it that way unless a profile says otherwise.
- Requirement from the owner: q36 decode must stay >= 16 tok/s.

## Performance (decode bench, median tok/s; raw JSON in `models/<m>/results/`)

| config | q36 | q40 |
| --- | ---: | ---: |
| MTP draft 1 | 18.31 | **13.27** (adopted) |
| MTP draft 2 | **18.86** (adopted) | 12.91 |
| MTP draft 3 | 17.74 | - |
| no MTP | 14.33 | 11.43 |
| before unification | 18.40 (cb7934c) | 13.26 |

- `GGML_SCHED_EARLY_INPUTS=1` is neutral on q36 (18.81 vs 18.93, within noise), +~1.6% on q40; output is identical, so it stays on.
- Draft acceptance: q36 0.76 at draft 2, q40 0.75 at draft 1 (0.56 at draft 2, hence draft 1).

## Validation (`val/validate.sh <label> 15`, both passed; logs are git-ignored, numbers below are the record)

| item | q36 | q40 |
| --- | --- | --- |
| quality (20) | 19/20 | 18/20 |
| Japanese chat a / b (tok/s) | 17.05 / 16.45 | 12.96 / 12.60 |
| 15,360-token input: prefill / decode after (tok/s) | 96.9 / 15.2 | 74.5 / 10.2 |
| 15-minute run | 69 req, median 19.54 tok/s | 54 req, median 14.95 tok/s |
| OOM / swap on all nodes | 0 / 0 | 0 / 0 |
| min free MiB, worker RPC0 | 340 | 280 |

- q36 miss `filter` (answers `[8]` instead of `[8, 14]`) also happens without MTP and on the old cb7934c image:
  model behavior, not a regression. q40 misses `code-3`, `ja-antonym` answer correctly but in bold (strict match).
- Free memory drops once early and then stays flat on every node (no leak). RPC0 has the least headroom
  (280 MiB on q40, was 373 before unification); watch it if the tensor split or context grows.

## Pitfalls

- Build with `-j2` at most on an 8 GB Xavier NX without swap; `-j4` hard-hangs the board (power cycle needed).
- Incremental builds: copying a llama.cpp tree and then `git checkout -- .` rewrites every mtime and triggers a full
  CUDA rebuild (hours). Restore mtimes of unchanged files with `touch -r <original>` before building.
- A full `scripts/build-image.sh` build from `docker/Dockerfile` has not been run yet; only verified that the patches
  apply cleanly in this order. The evaluated image was an incremental build of the same patched source.
- `GGML_RPC_GRAPH_CACHE_MAX` must be identical on client and all RPC servers (both clear their caches in step).
  The stock 1024 exhausts RAM on 8 GB boards (RPC server OOM after ~13 min).
- Qwen4 with RPC needs `--load-mode mmap --lazy-mode on`; otherwise the 13 GiB n-gram table goes to a GPU and OOMs.
- When polling over ssh, `pgrep -f`/`pkill -f <pattern>` matches the ssh shell itself; poll output files instead.
  Detach long jobs on the coordinator with `setsid nohup`.
- Hard links into RPC cache dirs fail (files are root-owned, created by the container); reuse one cache dir instead.
- Keep site-specific strings (users, hostnames, IPs, local paths) out of the repo; they belong in `.env` only.
