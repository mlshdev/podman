#!/usr/bin/env bash
# setup.sh — Install systemd user services for Podman Compose stacks
#
# This script configures rootless Podman to automatically start and manage
# all compose stacks via systemd user services, ensuring services persist
# across reboots.
#
# Usage:
#   ./setup.sh [--uninstall]
#
# Requirements:
#   - Podman (rootless) with compose support
#   - systemd (with user session support)
#   - loginctl (for enabling lingering)

set -euo pipefail

# ─── Configuration ───────────────────────────────────────────────────────────
REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SYSTEMD_USER_DIR="${HOME}/.config/systemd/user"

SERVICES=(
    "podman-proxy-network"
    "podman-compose-traefik"
    "podman-compose-jellyfin"
    "podman-compose-monitoring"
    "podman-compose-n8n"
    "podman-compose-portainer"
    "podman-compose-playwright"
)

# ─── Colors ──────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m'

info()  { echo -e "${GREEN}[INFO]${NC}  $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }

# ─── Pre-flight checks ──────────────────────────────────────────────────────
preflight() {
    local missing=0

    if ! command -v podman &>/dev/null; then
        error "podman is not installed"
        missing=1
    fi

    if ! podman compose version &>/dev/null 2>&1; then
        error "podman compose is not available (install podman-compose or docker-compose)"
        missing=1
    fi

    if ! command -v systemctl &>/dev/null; then
        error "systemctl is not available"
        missing=1
    fi

    if ! command -v loginctl &>/dev/null; then
        error "loginctl is not available"
        missing=1
    fi

    if [[ $missing -ne 0 ]]; then
        error "Missing required tools. Please install them and retry."
        exit 1
    fi
}

# ─── Install ─────────────────────────────────────────────────────────────────
install_services() {
    info "Starting systemd service installation..."
    info "Repository directory: ${REPO_DIR}"

    # 1. Enable user lingering so services start at boot without login
    info "Enabling user lingering for $(whoami)..."
    loginctl enable-linger "$(whoami)" 2>/dev/null || \
        warn "Could not enable lingering (may require sudo: sudo loginctl enable-linger $(whoami))"

    # 2. Enable the Podman socket for rootless operation
    info "Enabling podman socket..."
    systemctl --user enable --now podman.socket 2>/dev/null || \
        warn "Could not enable podman.socket (it may already be active)"

    # 3. Install systemd service files (substitute __REPO_DIR__ with actual path)
    info "Installing systemd user service files..."
    mkdir -p "${SYSTEMD_USER_DIR}"

    for svc in "${SERVICES[@]}"; do
        local src="${REPO_DIR}/systemd/${svc}.service"
        local dst="${SYSTEMD_USER_DIR}/${svc}.service"

        if [[ ! -f "${src}" ]]; then
            warn "Service file not found: ${src} — skipping"
            continue
        fi

        sed "s|__REPO_DIR__|${REPO_DIR}|g" "${src}" > "${dst}"
        info "  Installed ${svc}.service"
    done

    # 4. Reload systemd and enable services
    info "Reloading systemd user daemon..."
    systemctl --user daemon-reload

    for svc in "${SERVICES[@]}"; do
        if [[ -f "${SYSTEMD_USER_DIR}/${svc}.service" ]]; then
            systemctl --user enable "${svc}.service" 2>/dev/null && \
                info "  Enabled ${svc}.service" || \
                warn "  Could not enable ${svc}.service"
        fi
    done

    # 5. Verify .env files exist for each service
    info "Checking for .env files in service directories..."
    local env_missing=0
    for dir in traefik jellyfin monitoring n8n portainer playwright; do
        if [[ ! -f "${REPO_DIR}/${dir}/.env" ]]; then
            warn "  ${dir}/.env not found — copy ${dir}/.env.example and configure it"
            env_missing=1
        fi
    done

    echo ""
    info "Installation complete!"
    echo ""
    echo "  Next steps:"
    echo "  ─────────────────────────────────────────────────────────────"
    if [[ ${env_missing} -ne 0 ]]; then
        echo "  1. Create .env files for each service (copy from .env.example)"
    fi
    echo "  2. Start all services:    systemctl --user start podman-proxy-network"
    echo "                            systemctl --user start podman-compose-traefik"
    echo "                            systemctl --user start podman-compose-{jellyfin,monitoring,n8n,portainer,playwright}"
    echo ""
    echo "  Useful commands:"
    echo "    Status:   systemctl --user status 'podman-compose-*'"
    echo "    Logs:     journalctl --user -u podman-compose-traefik"
    echo "    Restart:  systemctl --user restart podman-compose-traefik"
    echo "    Stop all: systemctl --user stop 'podman-compose-*' podman-proxy-network"
    echo ""
}

# ─── Uninstall ───────────────────────────────────────────────────────────────
uninstall_services() {
    info "Uninstalling systemd services..."

    # Stop and disable services (in reverse order)
    for (( i=${#SERVICES[@]}-1; i>=0; i-- )); do
        local svc="${SERVICES[$i]}"
        systemctl --user stop "${svc}.service" 2>/dev/null && \
            info "  Stopped ${svc}.service" || true
        systemctl --user disable "${svc}.service" 2>/dev/null && \
            info "  Disabled ${svc}.service" || true
        rm -f "${SYSTEMD_USER_DIR}/${svc}.service"
    done

    systemctl --user daemon-reload

    info "Uninstall complete. Container data and volumes are preserved."
}

# ─── Main ────────────────────────────────────────────────────────────────────
main() {
    case "${1:-}" in
        --uninstall|-u)
            preflight
            uninstall_services
            ;;
        --help|-h)
            echo "Usage: $0 [--uninstall]"
            echo ""
            echo "Install or uninstall systemd user services for Podman Compose stacks."
            echo "Services will automatically start on boot and restart on failure."
            echo ""
            echo "Options:"
            echo "  --uninstall, -u   Remove systemd services (preserves container data)"
            echo "  --help, -h        Show this help message"
            ;;
        "")
            preflight
            install_services
            ;;
        *)
            error "Unknown option: $1"
            echo "Usage: $0 [--uninstall]"
            exit 1
            ;;
    esac
}

main "$@"
