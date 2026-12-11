#!/bin/bash
# Prepare the Qwen4-35B-A3B files for models/q40/model.env and copy them to MODEL_DIR on the host node.
# usage: models/q40/prepare-model.sh <work-dir>     (run on the coordinator; needs ~75 GB free in <work-dir>)
#   1. download the pinned ggml-org Q4_K_M model and its MTP sidecar, check SHA-256 (hf-sha256.txt)
#   2. re-type the hyper-connection weights hc_* (BF16, 162 tensors) to Q8_0: SM72 has no fast BF16 mat-vec
#   3. copy *-hcQ8.gguf to the host node
source "$(dirname "$0")/../../scripts/lib.sh"
set -euo pipefail
W=${1:?work dir}; here=$(cd -- "$(dirname -- "$0")" && pwd)
REV=139730111990ae9f6dee8c4660d15a3b7a127c95
mkdir -p "$W"; cd "$W"
for f in Qwen4-35B-A3B-Q4_K_M.gguf mtp-Qwen4-35B-A3B-Q4_K_M.gguf; do
    if [ ! -f "$f" ]; then
        wget -q --tries=8 -c -O "$f.part" "https://huggingface.co/ggml-org/Qwen4-35B-A3B-GGUF/resolve/$REV/$f"
        mv "$f.part" "$f"
    fi
    awk -v f="$f" '$2 == f {print $1 "  " $2}' "$here/hf-sha256.txt" | sha256sum -c - || die "sha256 mismatch: $f"
    out=${f%.gguf}-hcQ8.gguf
    [ -f "$out" ] || python3 "$here/tools/gguf_retype.py" "$f" "$out" --pattern 'hc_' --to Q8_0
done
load_model q40
on "$HOST_NODE" "mkdir -p $MODEL_DIR"
for f in Qwen4-35B-A3B-Q4_K_M-hcQ8.gguf mtp-Qwen4-35B-A3B-Q4_K_M-hcQ8.gguf; do
    log "copying $f to $HOST_NODE:$MODEL_DIR"
    scp -q "${SSH_OPTS[@]}" "$f" "$HOST_NODE:$MODEL_DIR/"
done
