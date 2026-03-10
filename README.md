# Podman Homelab

A containerized homelab infrastructure running on **rootless Podman** with **SELinux enforcing**, managed by **systemd user services** for reliable persistence across reboots.

## Services

| Service | Description | Compose Stack |
|---------|-------------|---------------|
| **Traefik** | Reverse proxy with automatic TLS (Let's Encrypt), HTTP/3, and CrowdSec threat detection | `traefik/` |
| **Jellyfin** | Media streaming server with GPU transcoding | `jellyfin/` |
| **Prometheus + Grafana** | Metrics collection and visualization | `monitoring/` |
| **N8N** | Workflow automation with PostgreSQL backend | `n8n/` |
| **Portainer** | Container management web UI | `portainer/` |
| **Playwright** | Headless browser automation server | `playwright/` |

## Architecture

```
                        ┌──────────────────────────────┐
                        │    systemd user services      │
                        │  (start on boot via linger)   │
                        └──────────┬───────────────────┘
                                   │ manages
                        ┌──────────▼───────────────────┐
                        │     podman compose stacks     │
                        └──────────┬───────────────────┘
                                   │
                    ┌──────────────▼──────────────────┐
                    │     proxy network (external)     │
                    └──┬───┬───┬───┬───┬───┬─────────┘
                       │   │   │   │   │   │
              Traefik ─┘   │   │   │   │   └─ Playwright
            Jellyfin ──────┘   │   │   └───── Portainer
          Monitoring ──────────┘   └───────── N8N + PostgreSQL
```

All services connect through a shared **proxy** network. Traefik handles TLS termination, routing, and security middleware for all public-facing services.

## Prerequisites

- Linux with **systemd** (Fedora, RHEL, Ubuntu, Debian, etc.)
- **Podman** (v4.0+) with rootless support
- **podman-compose** or Podman compose plugin (`podman compose`)
- A non-root user account

## Quick Start

### 1. Clone the repository

```bash
git clone https://github.com/mlshdev/podman.git ~/podman
cd ~/podman
```

### 2. Configure environment files

Copy and edit `.env.example` for each service you want to run:

```bash
for dir in traefik jellyfin monitoring n8n portainer playwright; do
    cp "${dir}/.env.example" "${dir}/.env"
done
```

Edit each `.env` file with your domain names, passwords, and configuration. At minimum:

- **`traefik/.env`** — Dashboard hostname, CrowdSec bouncer key, and basic auth credentials
- **`traefik/traefik.yml`** — Update the ACME email address (`admin@example.com`)
- **Other `.env` files** — Set hostnames and any required credentials

### 3. Run the setup script

```bash
./setup.sh
```

This script will:
1. Enable **user lingering** so services start at boot without requiring login
2. Enable the **Podman socket** for container management
3. Install **systemd user service** files to `~/.config/systemd/user/`
4. Enable all services to start on boot

### 4. Start services

```bash
# Start the proxy network first
systemctl --user start podman-proxy-network

# Start Traefik (reverse proxy — should start first)
systemctl --user start podman-compose-traefik

# Start remaining services
systemctl --user start podman-compose-jellyfin
systemctl --user start podman-compose-monitoring
systemctl --user start podman-compose-n8n
systemctl --user start podman-compose-portainer
systemctl --user start podman-compose-playwright
```

After a reboot, all enabled services will start automatically.

## Systemd Service Management

### Viewing status

```bash
# Status of all compose services
systemctl --user status 'podman-compose-*'

# Status of a specific service
systemctl --user status podman-compose-traefik

# View logs
journalctl --user -u podman-compose-traefik
journalctl --user -u podman-compose-n8n --since "1 hour ago"
```

### Restarting services

```bash
# Restart a specific service (re-creates containers)
systemctl --user restart podman-compose-traefik

# Reload a service (pulls new images and re-creates containers)
systemctl --user reload podman-compose-traefik
```

### Stopping services

```bash
# Stop a specific service
systemctl --user stop podman-compose-jellyfin

# Stop all services
systemctl --user stop 'podman-compose-*' podman-proxy-network
```

### Disabling services

```bash
# Prevent a service from starting on boot
systemctl --user disable podman-compose-playwright
```

## How It Works

### Why systemd is required for Podman

Unlike Docker, Podman is **daemonless** — there is no background process keeping containers alive. While `restart: unless-stopped` in compose files handles container crashes during a session, containers **do not automatically restart after a system reboot** because no Podman daemon is running to restart them.

**systemd user services** solve this by:
1. Starting compose stacks automatically at boot
2. Providing proper dependency ordering (network → Traefik → other services)
3. Enabling standard service management (`start`/`stop`/`restart`/`status`)
4. Integrating with system logging via `journalctl`

### User lingering

Rootless Podman runs in the user's session. By default, user services only run while the user is logged in. **Lingering** (`loginctl enable-linger`) allows user services to start at boot and persist after logout, which is essential for a server environment.

### Service ordering

The systemd services enforce proper startup ordering:

1. **`podman-proxy-network`** — Creates the shared `proxy` network (hard requirement for all services)
2. **`podman-compose-traefik`** — Starts the reverse proxy (depends on proxy network)
3. **All other services** — Start after the proxy network is available, and are ordered after Traefik

> **Note:** Services have a **soft ordering dependency** on Traefik (`After=` without `Requires=`). This means they wait for Traefik to start first if it's enabled, but will still start independently if Traefik is disabled or fails. This is intentional — services function without Traefik, they just won't have reverse proxy routing.

## Directory Structure

```
.
├── setup.sh                  # Installation script for systemd services
├── systemd/                  # systemd user service unit files
│   ├── podman-proxy-network.service
│   ├── podman-compose-traefik.service
│   ├── podman-compose-jellyfin.service
│   ├── podman-compose-monitoring.service
│   ├── podman-compose-n8n.service
│   ├── podman-compose-portainer.service
│   └── podman-compose-playwright.service
├── traefik/                  # Traefik reverse proxy + CrowdSec
│   ├── compose.yml
│   ├── traefik.yml           # Static configuration
│   ├── dynamic.yml           # Dynamic middleware & TLS configuration
│   └── acquis.yaml           # CrowdSec log acquisition
├── jellyfin/                 # Jellyfin media server
│   └── compose.yml
├── monitoring/               # Prometheus + Grafana
│   ├── compose.yml
│   └── prometheus.yml
├── n8n/                      # N8N workflow automation + PostgreSQL
│   └── compose.yml
├── portainer/                # Portainer container management
│   └── compose.yml
└── playwright/               # Playwright browser server
    ├── compose.yml
    ├── Dockerfile
    └── server.js
```

## Uninstalling

To remove systemd services while preserving container data and volumes:

```bash
./setup.sh --uninstall
```

This stops and removes systemd service files but does **not** delete container data, volumes, or configuration files.
