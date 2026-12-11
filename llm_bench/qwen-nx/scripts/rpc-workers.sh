#!/bin/bash
# Manage ggml-rpc-server containers on the worker nodes.
# usage: scripts/rpc-workers.sh up|down|status [count]
#   count: number of workers to start (default: all WORKER_NODES)
source "$(dirname "$0")/lib.sh"

cmd=${1:-status}
count=${2:-${#WORKERS[@]}}
read -r -a ips <<< "$(worker_ips)"

case "$cmd" in
  up)
    envs=$(cuda_env_args)
    for ((i = 0; i < count; i++)); do
        node=${WORKERS[$i]}; ip=${ips[$i]}
        if on "$node" "docker ps -q -f name=^${RPC_CONTAINER}\$" | grep -q .; then
            log "$node: $RPC_CONTAINER already running"
            continue
        fi
        if on "$node" "ss -ltn | grep -q '$ip:$RPC_PORT '"; then
            die "$node: port $RPC_PORT is in use by another process/container"
        fi
        on "$node" "mkdir -p $RPC_CACHE_DIR; docker rm -f $RPC_CONTAINER >/dev/null 2>&1 || true
            docker run -d --name $RPC_CONTAINER --runtime nvidia --network host --restart unless-stopped \
              $envs -e LLAMA_CACHE=/rpc-cache -v $RPC_CACHE_DIR:/rpc-cache $IMAGE \
              /opt/llama/bin/ggml-rpc-server --device CUDA0 --host $ip --port $RPC_PORT -c >/dev/null"
        log "$node: rpc server on $ip:$RPC_PORT"
    done ;;
  down)
    for node in "${WORKERS[@]}"; do
        on "$node" "docker rm -f $RPC_CONTAINER >/dev/null 2>&1 || true"
        log "$node: stopped"
    done ;;
  status)
    for ((i = 0; i < ${#WORKERS[@]}; i++)); do
        node=${WORKERS[$i]}
        printf '%-32s %-16s %s\n' "$node" "${ips[$i]}" \
            "$(on "$node" "docker ps --format '{{.Status}}' -f name=^${RPC_CONTAINER}\$" || true)"
    done ;;
  *) die "usage: $0 up|down|status [count]" ;;
esac
