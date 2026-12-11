# shellcheck shell=bash
# Common helpers. Source from scripts in this directory.
set -euo pipefail

REPO_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
CONFIG_DIR=$REPO_DIR/config

ENV_FILE=${ENV_FILE:-$REPO_DIR/.env}
if [ ! -f "$ENV_FILE" ]; then
    echo "missing $ENV_FILE (copy .env.example to .env and edit)" >&2
    exit 1
fi
# shellcheck source=/dev/null
source "$ENV_FILE"
for v in NODE_USER HOST_NODE WORKER_NODES REMOTE_DIR MODEL_DIR RPC_CACHE_DIR IMAGE SERVER_PORT RPC_PORT \
         SERVER_CONTAINER RPC_CONTAINER NVPMODEL_MODE; do
    [ -n "${!v:-}" ] || { echo "$ENV_FILE: $v is not set" >&2; exit 1; }
done

# ssh destination for a node name (a value that already contains user@ is kept as is)
addr() { case "$1" in *@*) echo "$1" ;; *) echo "$NODE_USER@$1" ;; esac; }
HOST_NODE=$(addr "$HOST_NODE")

SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=10)

log() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" >&2; }
die() { log "ERROR: $*"; exit 1; }

# run a command on a node: on <user@host> <command...>
on() {
    local node=$1; shift
    ssh -n "${SSH_OPTS[@]}" "$node" "$@"
}

WORKERS=()
for _n in $WORKER_NODES; do WORKERS+=("$(addr "$_n")"); done
unset _n

# eth0 IPv4 addresses of the workers, in order
worker_ips() {
    if [ -n "${WORKER_IPS:-}" ]; then
        echo "$WORKER_IPS"
        return
    fi
    local ips=() node
    for node in "${WORKERS[@]}"; do
        ips+=("$(on "$node" "ip -4 -o addr show eth0 | awk '{print \$4}' | cut -d/ -f1")")
    done
    echo "${ips[*]}"
}

# docker -e arguments from config/cuda.env
cuda_env_args() {
    local line
    while IFS= read -r line; do
        [[ "$line" =~ ^[A-Z_0-9]+=.*$ ]] && printf -- '-e %s ' "$line"
    done < "$CONFIG_DIR/cuda.env"
}

# Model configs: models/<model>/model.env (e.g. "q36"); variants: models/<model>/variants/<v>.env ("q36/nomtp").
MODELS_DIR=$REPO_DIR/models

model_env_file() {
    case "$1" in
      */*) echo "$MODELS_DIR/${1%%/*}/variants/${1#*/}.env" ;;
      *)   echo "$MODELS_DIR/$1/model.env" ;;
    esac
}

load_model() {
    local name=$1
    local f
    f=$(model_env_file "$name")
    [ -f "$f" ] || die "unknown model '$name' (see models/*/model.env, models/*/variants/)"
    MODEL_NAME=$name
    # shellcheck source=/dev/null
    source "$f"
}

list_models() {
    local f
    for f in "$MODELS_DIR"/*/model.env; do basename "$(dirname "$f")"; done
}

# copy config/ (draft vocab lists etc.) to a node
sync_config() {
    local node=$1
    on "$node" "mkdir -p $REMOTE_DIR/config"
    scp -q "${SSH_OPTS[@]}" "$CONFIG_DIR"/*.txt "$CONFIG_DIR"/cuda.env "$node:$REMOTE_DIR/config/"
}

# GET http://127.0.0.1:SERVER_PORT/health on the host node (nodes may not have curl)
host_health() {
    on "$HOST_NODE" "python3 -c \"import urllib.request as u; print(u.urlopen('http://127.0.0.1:$SERVER_PORT/health', timeout=5).read().decode())\"" 2>/dev/null
}

wait_health() {
    local i
    for i in $(seq 1 120); do
        if host_health | grep -q ok; then
            return 0
        fi
        if ! on "$HOST_NODE" "docker ps -q -f name=^${SERVER_CONTAINER}\$" | grep -q .; then
            on "$HOST_NODE" "docker logs --tail 20 $SERVER_CONTAINER" >&2 || true
            die "server container exited"
        fi
        sleep 10
    done
    die "server did not become healthy"
}
