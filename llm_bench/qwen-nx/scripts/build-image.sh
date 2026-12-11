#!/bin/bash
# Build the patched llama.cpp image on the local (parent) host.
# usage: scripts/build-image.sh [extra docker build args...]
source "$(dirname "$0")/lib.sh"

log "building $IMAGE (this compiles CUDA kernels for SM72 and takes a while)"
docker build -t "$IMAGE" -f "$REPO_DIR/docker/Dockerfile" \
    --build-arg LLAMA_COMMIT="$(cat "$REPO_DIR/llama.commit")" "$@" "$REPO_DIR"
docker run --rm --runtime nvidia --entrypoint /opt/llama/bin/llama-server "$IMAGE" --version 2>&1 | tail -2
