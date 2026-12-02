# HomeLab

A small, security-minded home server that I built and run to host my own private software, so I own my data instead of renting it, and to get hands-on practice with the things I work with professionally: Linux administration, network segmentation, container security, and backup and recovery.

Everything here is reachable only over a private network. Nothing is exposed to the public internet.

## Why I built it

- **Own my data.** Notes, purchase records, and search run on hardware I control instead of third-party services.
- **Practice what I do for a living.** I work in cybersecurity. A homelab lets me apply hardening, least-privilege access, and recovery planning to a real system, where I make the decisions and live with the consequences.
- **Document it like a real environment.** Writing down the decisions, the mistakes, and the fixes is part of the point.

## Architecture

```mermaid
flowchart LR
    subgraph tailnet["Private network (Tailscale)"]
        client["My desktop, laptop, phone"]
        server["Home server<br/>Debian 13 + Docker"]
        client -->|"SSH (keys only) and web apps"| server
    end
    server -->|"Nightly: stop apps, snapshot, restart"| repo[("Encrypted backup repo<br/>on the server")]
    repo -->|"Pulled when my desktop is awake"| desk[("Copy on my desktop")]
    desk -->|"Proton Drive CLI"| cloud[("Off-site copy<br/>Proton Drive")]
```

## Hardware

| | |
|---|---|
| Machine | HP EliteDesk 800 G6 Mini (refurbished) |
| Storage | 256 GB NVMe SSD |
| CPU / RAM | i5-9500T 6-Core | 16GB DDR4 Memory
| OS | Debian 13 "Trixie", headless (no desktop environment) |

## What it runs

| Service | What it is | Why I run it |
|---|---|---|
| [AFFiNE](https://github.com/toeverything/AFFiNE) | Self-hosted notes and knowledge base | A private place for notes and documents, with the data on my own disk |
| [Warracker](https://github.com/sassanix/Warracker) | Warranty and purchase tracker | Keeps receipts, prices, and warranty dates in one searchable place |
| [SearXNG](https://github.com/searxng/searxng) | Private metasearch engine | Search without an account or profile tied to my queries |
| [Tailscale](https://tailscale.com) | Private mesh network (WireGuard-based) | The only way in: no open ports, reachable from anywhere I am |

Each app runs in its own Docker Compose stack, with its database kept off the network.

## Security approach

- **No public exposure.** Services listen only on the private network address. The home network itself can't reach them.
- **Hardened remote access.** SSH uses keys only, with passwords and root login disabled, and it is allowed only over the private network interface.
- **Default-deny firewall.** Incoming traffic is blocked unless a rule allows it.
- **Clean build of used hardware.** The refurbished machine was wiped and reinstalled from a verified image, not trusted as received.
- **Secrets stay out of the repo.** Credentials live in untracked `.env` files and a password manager.

## Backups (3-2-1)

Backups run unattended, and I treat them as a real recovery plan:

1. **On the server, nightly at 3 AM.** A script briefly stops the apps so databases are consistent, takes an encrypted, de-duplicated snapshot with [restic](https://restic.net), then restarts everything. A safeguard guarantees the apps come back up even if the backup fails. Old snapshots are pruned automatically (7 daily, 4 weekly, 6 monthly).
2. **On my desktop.** It pulls a copy over the private network whenever it is awake. It uses a dedicated read-only key that can only read the backup folder, so a compromised server could not reach my desktop or delete its copy.
3. **Off-site.** The desktop uploads the same encrypted repo to Proton Drive.

Restores are tested, not assumed. The automation lives in [`scripts/`](scripts/).

## Lessons learned

- **Docker bypasses the host firewall.** After setup, a check of the running containers showed one app listening on every network interface, even though the firewall was on. Docker writes its own rules for published ports. The fix was binding each port to the private network address, and I now verify listening ports after every change.
- **Config and data are separate.** Moving apps from my desktop to the server meant moving their data folders too, and stopping the apps first so the databases stayed intact.
- **Make recovery boring.** Automating the backup, the restart, and the off-site copy means it works without me remembering to do it.

## Roadmap

- AdGuard Home for network-wide DNS filtering
- Failure alerts for the nightly backup
- Tighter access rules for the private network (tagged devices, least privilege)
- Pinned container versions and a scheduled update routine
- More self-hosted apps

## Repository layout

```
README.md            this overview
scripts/server/      nightly backup script and its systemd timer
scripts/desktop/     pull-and-upload script and its systemd timer
```
