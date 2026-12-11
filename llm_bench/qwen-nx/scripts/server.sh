#!/bin/bash
# Manage llama-server on the host node.
# usage: scripts/server.sh start <model> [--restart unless-stopped|no]
#        scripts/server.sh stop|status|logs
# The model's first NODES-1 RPC workers must be up (scripts/rpc-workers.sh up).
source "$(dirname "$0")/lib.sh"

cmd=${1:-status}
case "$cmd" in
  start)
    [ $# -ge 2 ] || die "usage: $0 start <model> [--restart policy]"
    load_model "$2"
    restart=no
    [ "${3:-}" = --restart ] && restart=${4:?}
    read -r -a ips <<< "$(worker_ips)"
    nw=$((NODES - 1))
    [ "$nw" -le "${#WORKERS[@]}" ] || die "$MODEL_NAME needs $nw workers"

    args=(--host 127.0.0.1 --port "$SERVER_PORT" --model "/models/$MODEL_FILE" --alias "$MODEL_ALIAS"
          --n-gpu-layers 99 --split-mode layer --ctx-size "$CTX" --parallel 1 --cache-ram 0
          --batch-size 512 --ubatch-size 128 --cache-type-k f16 --cache-type-v f16 --flash-attn auto
          --chat-template-kwargs "'{\"enable_thinking\": false}'" --log-verbosity 4 --timeout 300)
    if [ "$nw" -gt 0 ]; then
        endpoints=(); devs=()
        for ((i = 0; i < nw; i++)); do endpoints+=("${ips[$i]}:$RPC_PORT"); devs+=("RPC$i"); done
        args+=(--rpc "$(IFS=,; echo "${endpoints[*]}")" --device "$(IFS=,; echo "${devs[*]},CUDA0")"
               --tensor-split "$TENSOR_SPLIT")
        case "$TOKEN_EMBD" in
          host) args+=(--override-tensor "token_embd.weight=CUDA0") ;;
          rpc0) args+=(--override-tensor "'token_embd.weight=RPC0[${endpoints[0]}]'") ;;
        esac
    else
        args+=(--device CUDA0)
    fi
    # shellcheck disable=SC2206
    args+=($SERVER_ARGS)
    envs=$(cuda_env_args)
    for kv in $SERVER_ENV; do envs+=" -e $kv"; done

    sync_config "$HOST_NODE"
    on "$HOST_NODE" "test -f $MODEL_DIR/$MODEL_FILE" || die "model missing on host node; run scripts/fetch-model.sh $MODEL_NAME"
    on "$HOST_NODE" "docker rm -f $SERVER_CONTAINER >/dev/null 2>&1 || true
        docker run -d --name $SERVER_CONTAINER --runtime nvidia --network host --restart $restart \
          $envs -v $MODEL_DIR:/models:ro -v $REMOTE_DIR/config:/config:ro \
          --label llm.model=$MODEL_NAME $IMAGE /opt/llama/bin/llama-server ${args[*]} >/dev/null"
    log "starting $MODEL_NAME on $HOST_NODE with $nw RPC workers (loading can take several minutes)"
    wait_health
    log "ready: $MODEL_NAME" ;;
  stop)
    on "$HOST_NODE" "docker rm -f $SERVER_CONTAINER >/dev/null 2>&1 || true"
    log "stopped" ;;
  status)
    on "$HOST_NODE" "docker ps -a --format '{{.Names}} {{.Status}} {{.Label \"llm.model\"}}' -f name=^${SERVER_CONTAINER}\$"
    host_health || echo "health: no response"
    echo ;;
  logs)
    on "$HOST_NODE" "docker logs --tail ${2:-50} $SERVER_CONTAINER" ;;
  *) die "usage: $0 start <model>|stop|status|logs" ;;
esac
