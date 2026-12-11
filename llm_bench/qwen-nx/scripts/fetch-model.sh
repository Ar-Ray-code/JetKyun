#!/bin/bash
# Download a model GGUF to MODEL_DIR on the host node and check its SHA-256.
# usage: scripts/fetch-model.sh <model> [--verify]
#   --verify  re-hash an existing file (slow for large models)
source "$(dirname "$0")/lib.sh"

[ $# -ge 1 ] || die "usage: $0 <model> [--verify]"
load_model "$1"
verify=${2:-}
dest=$MODEL_DIR/$MODEL_FILE

on "$HOST_NODE" "mkdir -p $MODEL_DIR"
if on "$HOST_NODE" "test -f $dest"; then
    log "$HOST_NODE:$dest exists"
    [ "$verify" = --verify ] || exit 0
else
    log "downloading $MODEL_URL"
    on "$HOST_NODE" "wget -q --tries=5 -c -O $dest.part '$MODEL_URL' && mv $dest.part $dest"
fi
log "checking sha256"
sum=$(on "$HOST_NODE" "sha256sum $dest" | awk '{print $1}')
[ "$sum" = "$MODEL_SHA256" ] || die "sha256 mismatch: $sum"
log "sha256 ok"
