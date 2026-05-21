#!/usr/bin/env bash
set -euo pipefail

SCRIPT_NAME="$(basename "$0")"
HIDDEN_SERVICE_DIR="/var/lib/tor/torexpose"
TORRC="/etc/tor/torrc"
MARKER="# torexpose hidden service"

usage() {
    cat <<EOF
Usage: $SCRIPT_NAME <local-port> [options]

Expose a local web server as a Tor hidden service.

Arguments:
  <local-port>    Local port your web server listens on (e.g. 8080)

Options:
  --dir <path>    Hidden service data directory    (default: $HIDDEN_SERVICE_DIR)
  --stop          Remove the hidden service configuration
  --status        Show current hidden service status and .onion address

Examples:
  $SCRIPT_NAME 8080
  $SCRIPT_NAME 3000 --dir /opt/my-service
  $SCRIPT_NAME --stop
  $SCRIPT_NAME --status
EOF
    exit 0
}

die() { echo "ERROR: $*" >&2; exit 1; }

require_root() {
    if [[ $EUID -ne 0 ]]; then
        die "This script must be run as root (use sudo)."
    fi
}

install_tor() {
    if command -v tor &>/dev/null; then
        echo "[*] Tor is already installed ($(tor --version | head -1))"
        return 0
    fi
    echo "[*] Installing Tor..."
    if command -v apt-get &>/dev/null; then
        apt-get update -qq && apt-get install -y -qq tor
    elif command -v yum &>/dev/null; then
        yum install -y -q epel-release && yum install -y -q tor
    elif command -v dnf &>/dev/null; then
        dnf install -y -q tor
    elif command -v apk &>/dev/null; then
        apk add --no-cache tor
    else
        die "Could not detect package manager. Install Tor manually."
    fi
    echo "[+] Tor installed."
}

backup_torrc() {
    local bak="${TORRC}.bak.$(date +%s)"
    cp "$TORRC" "$bak"
    echo "[*] Backed up torrc to $bak"
}

remove_hidden_service() {
    if [[ ! -f "$TORRC" ]]; then
        echo "[*] No torrc found. Nothing to remove."
        return 0
    fi
    if ! grep -qF "$MARKER" "$TORRC" 2>/dev/null; then
        echo "[*] No torexpose hidden service found in torrc."
        return 0
    fi
    backup_torrc
    sed -i "/$MARKER/,\$d" "$TORRC"
    echo "[-] Hidden service config removed from torrc."
    systemctl reload tor 2>/dev/null || service tor reload 2>/dev/null || true
    echo "[*] Tor reloaded."
}

show_status() {
    local onion_addr=""
    local hostname_file="${HIDDEN_SERVICE_DIR}/hostname"
    if [[ -f "$hostname_file" ]]; then
        onion_addr="$(<"$hostname_file")"
    fi
    echo "=================================="
    echo "  torexpose status"
    echo "=================================="
    echo "  Tor installed:   $(command -v tor &>/dev/null && echo 'yes' || echo 'no')"
    echo "  Hidden service:  ${onion_addr:-not configured}"
    echo "  Data directory:  $HIDDEN_SERVICE_DIR"
    echo "  torrc marker:    $(grep -qF "$MARKER" "$TORRC" 2>/dev/null && echo 'present' || echo 'absent')"
    echo "=================================="
    if [[ -n "$onion_addr" ]]; then
        echo ""
        echo "Your .onion address: http://${onion_addr}"
    fi
}

configure_service() {
    local local_port="$1"

    # Validate port
    if [[ ! "$local_port" =~ ^[0-9]+$ ]] || (( local_port < 1 || local_port > 65535 )); then
        die "Invalid port: $local_port. Must be 1-65535."
    fi

    # Ensure tor is running
    systemctl enable tor 2>/dev/null || true
    systemctl start tor 2>/dev/null || service tor start 2>/dev/null || true

    # Remove any existing torexpose config
    if grep -qF "$MARKER" "$TORRC" 2>/dev/null; then
        sed -i "/$MARKER/,\$d" "$TORRC"
    fi

    # Create hidden service directory
    mkdir -p "$HIDDEN_SERVICE_DIR"
    chown debian-tor:debian-tor "$HIDDEN_SERVICE_DIR" 2>/dev/null || \
        chown tor:tor "$HIDDEN_SERVICE_DIR" 2>/dev/null || true
    chmod 700 "$HIDDEN_SERVICE_DIR"

    # Append hidden service config
    backup_torrc
    cat >> "$TORRC" <<TOREOF

$MARKER
HiddenServiceDir $HIDDEN_SERVICE_DIR
HiddenServicePort 80 127.0.0.1:$local_port
TOREOF

    echo "[+] Hidden service configured (localhost:$local_port -> .onion:80)."

    # Reload Tor
    systemctl reload tor 2>/dev/null || service tor reload 2>/dev/null || {
        systemctl restart tor 2>/dev/null || service tor restart 2>/dev/null
    }
    echo "[*] Tor reloaded. Waiting for the hidden service to become available..."

    # Wait for hostname file
    local waited=0
    local hostname_file="${HIDDEN_SERVICE_DIR}/hostname"
    while [[ ! -f "$hostname_file" ]]; do
        sleep 1
        ((waited++))
        if (( waited > 30 )); then
            die "Timed out waiting for hidden service. Check 'journalctl -u tor' for errors."
        fi
    done

    echo ""
    echo "=================================="
    echo "  Hidden service is LIVE"
    echo "  http://$(<"$hostname_file")"
    echo "=================================="
}

# --- MAIN ---
require_root

if [[ $# -eq 0 ]]; then
    usage
fi

case "${1:-}" in
    --help|-h)
        usage
        ;;
    --stop)
        remove_hidden_service
        exit 0
        ;;
    --status)
        show_status
        exit 0
        ;;
esac

LOCAL_PORT="$1"
shift

HIDDEN_SERVICE_DIR="/var/lib/tor/torexpose"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dir)
            HIDDEN_SERVICE_DIR="$2"
            shift 2
            ;;
        *)
            die "Unknown option: $1"
            ;;
    esac
done

install_tor
configure_service "$LOCAL_PORT"
