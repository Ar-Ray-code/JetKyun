# qwen-nx

Qwen3.6-35B-A3B (`q36`) and Qwen4-35B-A3B (`q40`) on a Jetson Xavier NX cluster
(JetPack 5.1 / L4T R35, CUDA 11.4, SM72), from one llama.cpp commit with a shared patch set and
a small per-model patch.

- **Host node** runs `llama-server` with its local GPU (last layers, output head, MTP head).
- **Worker nodes** run `ggml-rpc-server`; layers are split across them (`--split-mode layer`).
- **Coordinator** (any Linux host with ssh access, e.g. the parent Xavier NX) builds the image,
  distributes it, starts/stops services and forwards the API. It does not run inference.

## Benchmark (2026-12-08, one image for both models)

Decode speed, 4 prompts x 2 repetitions x 128 generated tokens, temperature 0, ctx 16384, 5 nodes in
`MODE_20W_2CORE`, median of llama-server `predicted_per_second` (`scripts/bench.sh`).

| model (Q4_K_M) | config | tok/s | before |
| --- | --- | ---: | ---: |
| Qwen3.6-35B-A3B (`q36`) | MTP draft 2, 41K draft vocab | 18.9 | 18.4 (llama.cpp cb7934c + old patches) |
| Qwen4-35B-A3B (`q40`) | hc_* Q8_0, MTP draft 1, 41K draft vocab | 13.3 | 13.3 (separate q40 patch) |

Both passed the validation in `val/` (quality, Japanese chat, 15,360-token input, 15-minute generation,
memory on all nodes: no OOM, no swap). Details: `models/*/results/`; notes for AI agents (design, pitfalls, full numbers): [AGENTS.md](AGENTS.md).

## Layout

```
llama.commit          llama.cpp commit the patches apply to
common/patches/       patches used by both models
models/q36/           Qwen3.6-35B-A3B: patches/, model.env, variants/, results/
models/q40/           Qwen4-35B-A3B:   patches/, model.env, variants/, results/, prepare-model.sh, tools/
config/               cuda.env (runtime switches, all containers), mtp-draft-vocab-41k.txt (both models)
docker/               Dockerfile (pinned build), builder/runtime Dockerfiles (incremental builds)
scripts/              cluster management (setup, image, rpc workers, server, bench)
bench/                decode benchmark (4 prompts x 2 x 128 tokens, temperature 0)
val/                  validation: quality 20, Japanese chat 12, 15K input, endurance, memory monitor
host/systemd/         coordinator API forward, low-latency eth0 coalescing
tools/                GGUF size / vocabulary helpers
```

## Patches (applied to llama.cpp `59b716523f1ba73be12a9f0f51eb4c072b7fa523`)

| patch | content | runtime switch |
| --- | --- | --- |
| common/0001 | RPC: send each small request (header + payload) in one write; graph cache limit from the environment (the default 1024 cached graphs exhausts RAM on 8 GB boards) | `GGML_RPC_BATCH_REQUEST=1`, `GGML_RPC_GRAPH_CACHE_MAX=32` (same value on client and servers) |
| common/0002 | scheduler: upload the inputs of single-split backends at graph start so they overlap earlier splits | `GGML_SCHED_EARLY_INPUTS=1` |
| common/0003 | CUDA SM72: large dense Q4_K/Q6_K mat-vec through the small-K MMVQ path | `GGML_CUDA_SM72_DENSE_ROWS=1` |
| common/0004 | `src/models/mtp-draft-vocab.h`: MTP draft head restricted to a token-id list (other draft logits are -inf; the target still verifies with the full vocabulary), optionally on another device | `LLAMA_MTP_DRAFT_VOCAB`, `LLAMA_MTP_DRAFT_VOCAB_DEVICE` |
| models/q36/0001 | qwen35moe: use the reduced-vocab draft head | |
| models/q40/0001 | qwen4exp: use the reduced-vocab draft head; keep the hyper-connection RMSNorm on the layer's device (one less cross-device copy per boundary) | |

The model patches touch different files, so one image serves both models (`ARG MODELS="q36 q40"`).
Both models share the 248,320-token vocabulary, so one 41K draft list is used for both.

## Usage

All commands run on the coordinator from this directory. Site-specific settings live in `.env`
(git-ignored; template `.env.example`); another file can be selected with `ENV_FILE=/path`.

```bash
cp .env.example .env                       # node user/hostnames, paths, ports
scripts/setup-nodes.sh                     # power mode, jetson_clocks, eth0 coalescing (next boot)
scripts/build-image.sh                     # docker build: llama.commit + common + model patches (-j2)
scripts/push-image.sh                      # docker save | ssh docker load on all nodes
scripts/fetch-model.sh q36                 # Qwen3.6: download + sha256 on the host node
models/q40/prepare-model.sh /path/to/work  # Qwen4: download, hc_* BF16->Q8_0, copy to the host node
scripts/rpc-workers.sh up                  # ggml-rpc-server on the workers
scripts/server.sh start q36 --restart unless-stopped    # or q40
scripts/setup-coordinator.sh               # ssh forward 127.0.0.1:8080 -> host node
scripts/bench.sh q36 q40                   # decode benchmark -> results/<date>/ (git-ignored; keep under models/<m>/results/)
VAL_MODEL=qwen3.6-35b-a3b-q4_k_m val/validate.sh <label> 15   # full validation against 127.0.0.1:8080
```

A model name is `models/<name>/model.env`; `<name>/<variant>` selects `models/<name>/variants/<variant>.env`
(e.g. `scripts/server.sh start q36/nomtp`). `NODES=N` uses the first `N-1` workers plus the host node.

## Notes

- Build with `-j2` at most on an 8 GB Xavier NX without swap; `-j4` hard-hangs the board.
- `MODE_20W_2CORE` is faster than the 6-core mode: the host's per-token CPU work (graph build, RPC,
  MTP) is serial.
- `host/systemd/eth-lowlatency.service` lowers eth0 interrupt coalescing (ping RTT 0.62 -> 0.13 ms).
- Layer split runs one GPU at a time, so decode time is the sum over nodes.
- Qwen4 needs `--load-mode mmap --lazy-mode on` with RPC; otherwise the 13 GiB n-gram embedding table
  is uploaded to a GPU and the load OOMs.
