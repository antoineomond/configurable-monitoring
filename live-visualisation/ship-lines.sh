#!/usr/bin/env bash
# Read lines from stdin and append each one to a file on a remote server,
# reusing a single persistent SSH connection (ControlMaster multiplexing).
#
# Usage:
#   ./configurable-monitoring/rpi_receiver/build/lora_spi_receiver 2>&1 | ./ship-lines.sh user@host /remote/path/file.log
#
# Tip: if the producer buffers its output, force line buffering:
#   stdbuf -oL -eL ./configurable-monitoring/rpi_receiver/build/lora_spi_receiver 2>&1 | ./ship-lines.sh user@host /var/log/app.log

set -uo pipefail

if [[ $# -lt 2 ]]; then
    echo "Usage: $0 [user@]host /remote/file [extra ssh options...]" >&2
    exit 1
fi

REMOTE_HOST=$1
REMOTE_FILE=$2
shift 2
EXTRA_SSH_OPTS=("$@")   # e.g. -p 2222 -i ~/.ssh/id_ed25519

SOCK_DIR=$(mktemp -d)
CONTROL_PATH="$SOCK_DIR/ctl.sock"

SSH_OPTS=(
    -o ControlPath="$CONTROL_PATH"
    -o ServerAliveInterval=30
    -o ServerAliveCountMax=3
    -o BatchMode=yes          # never hang on a password prompt (use keys)
    "${EXTRA_SSH_OPTS[@]}"
)

# Remote file name, quoted safely for the remote shell.
REMOTE_FILE_Q=$(printf '%q' "$REMOTE_FILE")

start_master() {
    # -M: master mode, -N: no command, -f: background after auth
    ssh -M -N -f -o ControlPersist=yes "${SSH_OPTS[@]}" "$REMOTE_HOST"
}

master_alive() {
    ssh -O check "${SSH_OPTS[@]}" "$REMOTE_HOST" 2>/dev/null
}

cleanup() {
    ssh -O exit "${SSH_OPTS[@]}" "$REMOTE_HOST" 2>/dev/null
    rm -rf "$SOCK_DIR"
}
trap cleanup EXIT
trap 'exit 130' INT TERM

send_line() {
    # Runs over the existing master connection: no new TCP/SSH handshake.
    printf '%s\n' "$1" | ssh "${SSH_OPTS[@]}" "$REMOTE_HOST" "cat >> $REMOTE_FILE_Q"
}

if ! start_master; then
    echo "Failed to open SSH master connection to $REMOTE_HOST" >&2
    exit 1
fi

# '|| [[ -n $line ]]' also handles a final line with no trailing newline.
while IFS= read -r line || [[ -n $line ]]; do
    if ! send_line "$line"; then
        # Connection dropped: re-open the master once and retry.
        echo "Send failed, reconnecting..." >&2
        master_alive || start_master || { echo "Reconnect failed, line dropped" >&2; continue; }
        send_line "$line" || echo "Retry failed, line dropped: $line" >&2
    fi
done
