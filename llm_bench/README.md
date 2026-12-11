# llm_bench

LLM inference setups and benchmarks for Jetson clusters.

| directory | content |
| --- | --- |
| [qwen-nx](qwen-nx/) | Qwen3.6-35B-A3B and Qwen4-35B-A3B on 5x Jetson Xavier NX (llama.cpp RPC, layer split, MTP), shared llama.cpp patch set |

## Best configurations (2026-12-08)

| model | weights | MTP draft | decode (tok/s) | prefill 557 tok (tok/s) | prefill 15K tok (tok/s) | config |
| --- | --- | ---: | ---: | ---: | ---: | --- |
| Qwen3.6-35B-A3B | Q4_K_M | 2 | 18.9 | 87.7 | 96.9 | [q36](qwen-nx/models/q36/model.env) |
| Qwen4-35B-A3B | Q4_K_M, `hc_*` Q8_0 | 1 | 13.3 | 69.1 | 74.5 | [q40](qwen-nx/models/q40/model.env) |

- 5x Xavier NX 8 GB (`MODE_20W_2CORE`), llama.cpp `59b716523f1b` + [qwen-nx patches](qwen-nx/), 4 RPC workers + host GPU, ctx 16384.
- Both use a 41K reduced-vocab MTP draft head. Qwen4 also needs `--load-mode mmap --lazy-mode on` (13 GiB n-gram table stays on disk).
- Decode: median of 4 prompts x 2 x 128 tokens, temperature 0. With MTP the speed depends on the text (draft acceptance);
  a 15-minute run on other prompts gave 19.5 / 15.0 tok/s.
- Prefill: llama-server `prompt_per_second`, prompt cache off. After a 15K-token prompt, decode drops to 15.2 / 10.2 tok/s.
- Decode raw data: `qwen-nx/models/{q36,q40}/results/2026-12-08/`. Prefill and validation numbers come from local validation logs (not in git); see [qwen-nx/AGENTS.md](qwen-nx/AGENTS.md).
