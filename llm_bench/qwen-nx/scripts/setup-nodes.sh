#!/bin/bash
# One-time setup of the inference nodes (host + workers):
#   - power mode NVPMODEL_MODE and jetson_clocks (mode persisted by nvpmodel; a boot unit re-applies
#     jetson_clocks unless one already exists)
#   - eth0 low-latency interrupt coalescing at boot (host/systemd/eth-lowlatency.service)
#   - config directory
# The eth0 setting takes effect at the next boot; pass --apply-eth-now to apply it immediately
# (this briefly takes eth0 down on each node, one node at a time).
# usage: scripts/setup-nodes.sh [--apply-eth-now] [node...]
source "$(dirname "$0")/lib.sh"

apply_now=0
if [ "${1:-}" = --apply-eth-now ]; then apply_now=1; shift; fi
nodes=("$@")
[ ${#nodes[@]} -gt 0 ] || nodes=("$HOST_NODE" "${WORKERS[@]}")

for node in "${nodes[@]}"; do
    log "$node"
    scp -q "${SSH_OPTS[@]}" "$REPO_DIR/host/systemd/eth-lowlatency.service" "$node:/tmp/"
    on "$node" "sudo nvpmodel -m $NVPMODEL_MODE </dev/null >/dev/null 2>&1; sudo jetson_clocks
        sudo install -m644 /tmp/eth-lowlatency.service /etc/systemd/system/xavier-eth-lowlatency.service
        sudo systemctl daemon-reload && sudo systemctl enable xavier-eth-lowlatency.service >/dev/null 2>&1
        if ! grep -qs jetson_clocks /etc/systemd/system/*.service; then
          printf '[Unit]\nDescription=jetson_clocks at boot\nAfter=nvpmodel.service\n\n[Service]\nType=oneshot\nExecStart=/usr/bin/jetson_clocks\nRemainAfterExit=yes\n\n[Install]\nWantedBy=multi-user.target\n' | sudo tee /etc/systemd/system/xavier-jetson-clocks.service >/dev/null
          sudo systemctl daemon-reload && sudo systemctl enable xavier-jetson-clocks.service >/dev/null 2>&1
        fi"
    if [ $apply_now = 1 ]; then
        # run detached: the ssh session itself goes through eth0
        on "$node" "sudo nohup systemctl restart xavier-eth-lowlatency.service >/dev/null 2>&1 &"
        sleep 15
    fi
    on "$node" "echo \$(sudo nvpmodel -q | head -1) / \$(sudo ethtool -c eth0 | grep -E '^rx-frames:' )"
    sync_config "$node"
done
