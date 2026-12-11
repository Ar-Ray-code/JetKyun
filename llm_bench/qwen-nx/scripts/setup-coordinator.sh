#!/bin/bash
# Install the API forwarding service on this (coordinator) host:
# 127.0.0.1:SERVER_PORT here -> 127.0.0.1:SERVER_PORT on HOST_NODE over ssh.
# usage: scripts/setup-coordinator.sh [service-name]
source "$(dirname "$0")/lib.sh"

name=${1:-llm-api-forward}
unit=/etc/systemd/system/$name.service
if ss -ltn | grep -q "127.0.0.1:$SERVER_PORT "; then
    die "127.0.0.1:$SERVER_PORT is already in use on this host (stop the existing forwarder first)"
fi
sed -e "s|@USER@|$(id -un)|" -e "s|@PORT@|$SERVER_PORT|g" -e "s|@HOST_NODE@|$HOST_NODE|" \
    "$REPO_DIR/host/systemd/llm-api-forward.service" | sudo tee "$unit" >/dev/null
sudo systemctl daemon-reload
sudo systemctl enable --now "$name.service"
sleep 3
curl -s -m 5 "http://127.0.0.1:$SERVER_PORT/health"; echo
