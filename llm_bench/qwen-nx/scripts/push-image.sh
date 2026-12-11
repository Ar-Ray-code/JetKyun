#!/bin/bash
# Load the image on the host node and every worker (docker save | ssh docker load).
# usage: scripts/push-image.sh [node...]   (default: HOST_NODE + WORKER_NODES)
source "$(dirname "$0")/lib.sh"

nodes=("$@")
[ ${#nodes[@]} -gt 0 ] || nodes=("$HOST_NODE" "${WORKERS[@]}")
id=$(docker image inspect --format '{{.Id}}' "$IMAGE")
for node in "${nodes[@]}"; do
    if [ "$(on "$node" "docker image inspect --format '{{.Id}}' $IMAGE 2>/dev/null" || true)" = "$id" ]; then
        log "$node: $IMAGE already present"
        continue
    fi
    log "$node: loading $IMAGE"
    docker save "$IMAGE" | ssh "${SSH_OPTS[@]}" "$node" docker load >/dev/null
done
