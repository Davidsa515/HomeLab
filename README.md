# HomeLab

A small, security-minded home server that I built and run to host my own private software and open source if possible.

Nothing is exposed to the public internet. Apps are reachable only over a private network using Tailscale. The one service that also answers on my home network is DNS filtering.

## Architecture

```mermaid
flowchart LR
    subgraph tailnet["Private network (Tailscale)"]
        client["My desktop,<br/>laptop, phone"]
        server["Home server<br/>Debian 13 + Docker"]
        client -->|"SSH (keys only)<br/>and web apps<br/>over HTTPS"| server
        server -->|"Alerts<br/>(self-hosted ntfy)"| client
    end
    home["Devices that use it for DNS"] -->|"DNS queries only"| server
    server -->|"Nightly: stop apps, snapshot, restart"| repo[("Encrypted backup repo<br/>on the server")]
    repo -->|"Pulled when my desktop is awake"| desk[("Copy on my desktop")]
    desk -->|"Proton Drive CLI"| cloud[("Off-site copy<br/>Proton Drive")]
```

## Hardware

| | |
|---|---|
| Machine | HP EliteDesk 800 G6 Mini (refurbished) |
| Storage | 256 GB NVMe SSD |
| CPU | i5-9500T (6 cores) |
| RAM | 16 GB DDR4 |
| OS | Debian 13 "Trixie", headless (no desktop environment) |

## What it runs

| Service | What it is | Why I run it |
|---|---|---|
| [AFFiNE](https://github.com/toeverything/AFFiNE) | Self-hosted notes and knowledge base | A private place for notes and documents, with the data on my own disk |
| [Warracker](https://github.com/sassanix/Warracker) | Warranty and purchase tracker | Keeps receipts, prices, and warranty dates in one searchable place |
| [SearXNG](https://github.com/searxng/searxng) | Private metasearch engine | Search without an account or profile tied to my queries |
| [AdGuard Home](https://github.com/AdguardTeam/AdGuardHome) | DNS filtering for ads and trackers | Blocks at the DNS layer for every device that uses it, and shows me what my network is asking for |
| [ntfy](https://ntfy.sh) | Self-hosted push notifications | Alerts go to my phone without a third-party account, behind a login |
| [Uptime Kuma](https://github.com/louislam/uptime-kuma) | Monitoring dashboard | Checks that each service is up and sends an alert when one isn't |
| [Grist](https://github.com/gristlabs/grist-core) | Self-hosted relational spreadsheet | Tables that link to each other, for tracking personal data like a games collection, without a third-party service |
| [Wazuh](https://wazuh.com) | Open-source security monitoring (SIEM) | Collects security events from the server and my desktop, scores them against the CIS hardening benchmark, and turns raw logs into alerts. Details in [`docs/wazuh.md`](docs/wazuh.md) |
| [Tailscale](https://tailscale.com) | Private mesh network (WireGuard-based) | The only way in: no open ports, reachable from anywhere I am |

Each app runs in its own Docker Compose stack, with its database kept off the network. App ports are bound to localhost and published to my devices through Tailscale Serve, which provides HTTPS with real certificates. Sanitized example configs are in [`compose/`](compose/).

## Security approach

- **No public exposure.** Apps listen on localhost only and reach my devices through Tailscale. The only thing listening on my home network is DNS filtering, bound to a specific address, which is what lets home devices use it.
- **Hardened remote access.** SSH uses keys only, with passwords and root login disabled, and it is allowed only over the private network interface.
- **Default-deny firewall.** Incoming traffic is blocked unless a rule allows it. Because Docker publishes ports around the firewall, every port is bound to a specific address, and I check what is listening after each change.
- **HTTPS on the private network.** Web apps are served with valid certificates, even though only my own devices can reach them.
- **Vendor phone-home turned off.** Grist's version checks and usage reporting are disabled in its configuration, and the log confirms telemetry is off. Its formula sandbox is enabled and tested: a formula that tries to list the server's files comes back empty.
- **Host monitoring, with no default credentials.** Wazuh agents on the server and my desktop report to a manager that is reachable only over Tailscale. Its published demo passwords were replaced and its unused demo accounts deleted before the first start, and its ports are bound to specific addresses.
- **Private by default notifications.** The ntfy server requires a login and denies everything else. The monitoring tool gets its own token that can only post to one topic.
- **Clean build of used hardware.** The refurbished machine was wiped and reinstalled from a verified image, not trusted as received.
- **Measured, not assumed.** I audit the server with [Lynis](https://cisofy.com/lynis/), an open-source security auditing tool. The baseline hardening index was 66 out of 100, and I recorded it before changing anything so later fixes can be compared against it.
- **Secrets stay out of the repo.** Credentials live in untracked `.env` files and a password manager.

## Monitoring and alerts

Uptime Kuma checks every app each minute, plus a real DNS lookup against AdGuard Home, not just whether its web page loads. Checks retry a few times before alerting so a restart doesn't cause a false alarm. Alerts go through the self-hosted ntfy server to my phone, and I tested them by stopping an app and watching the alert and the recovery message arrive.

## Backups (3-2-1)

Backups run unattended, and I treat them as a real recovery plan:

1. **On the server, nightly at 3 AM.** A script briefly stops the apps so databases are consistent, takes an encrypted, de-duplicated snapshot with [restic](https://restic.net), then restarts everything. A safeguard guarantees the apps come back up even if the backup fails. Old snapshots are pruned automatically (7 daily, 4 weekly, 6 monthly).
2. **On my desktop.** It pulls a copy over the private network whenever it is awake. It uses a dedicated read-only key that can only read the backup folder, so a compromised server could not reach my desktop or delete its copy.
3. **Off-site.** The desktop uploads the same encrypted repo to Proton Drive.

Restores are tested, not assumed. The first unattended run was checked end to end: the 3 AM snapshot on the server, the pull to my desktop, and the off-site copy each showed the same snapshots. The automation lives in [`scripts/`](scripts/).

New apps are picked up automatically: the script backs up the whole app folder tree and stops and restarts every app that has a Compose file at the top of its folder, so adding an app doesn't mean remembering to add it to the backup. Wazuh's config and certificates ride along; its logs and indexed events live in Docker volumes outside that tree and are intentionally not backed up.

## Updating apps

Each app's data lives in a folder outside the container, so an update is only a new image: pull it, recreate the container, then check that the app loads and its monitor is green. I update right after a good nightly backup, so there is always a snapshot from before the change to roll back to. Pinning each app to an exact version, so an update is a deliberate edit and not whatever "latest" happens to be, is on the roadmap.

## Lessons learned

- **Docker bypasses the host firewall.** After setup, a check of the running containers showed one app listening on every network interface, even though the firewall was on. Docker writes its own rules for published ports. The fix was binding each port to a specific address, and I now verify listening ports after every change.
- **Config and data are separate.** Moving apps from my desktop to the server meant moving their data folders too, and stopping the apps first so the databases stayed intact.
- **Make recovery boring.** Automating the backup, the restart, and the off-site copy means it works without me remembering to do it.
- **Boot order matters.** After an unplanned restart, the DNS container failed to start because it tried to bind to the Tailscale address before that address existed. Docker now waits for the address before starting anything ([`scripts/server/`](scripts/server/)).
- **Check what is actually answering.** My first DNS test looked fine, but the answers were coming from my VPN client, which overrides DNS, and not from my server. Reading the `SERVER:` line of a `dig` result settled it. Filtering only covers devices that really use it.
- **Deny-by-default catches typos.** ntfy topic names are case-sensitive, and a mis-capitalized topic was refused with a 403, which confirmed the access rules were doing their job. Fixing the name fixed the alert.
- **Vendor defaults are published credentials.** Wazuh's Docker deployment ships demo accounts with passwords that are in its public documentation. Changing them before the first start was simpler and safer than changing them on a running stack, and I deleted the demo users I didn't need.
- **A first scan is a baseline, not an alarm.** The first CIS benchmark run scored the server at 45% and raised about 150 alerts. They were hardening gaps, mostly the audit daemon not being set up, not an intrusion. One failure looked wrong, so I checked it by hand and it was a false positive.
- **Check disk after a new stack's first start.** Disk use jumped from 5% to 15% in an afternoon. Per-folder checks showed it was one Docker volume: Wazuh's vulnerability database, about 13 GB. Expected, not an incident, but worth knowing before it surprises me, and a reminder that Docker volumes are not in the backup.
- **Agent and manager versions have an order.** An agent can match the manager or be older, never newer, so the agents are pinned and upgraded after the manager.
- **Containers inherit DNS settings at start.** After a restart, SearXNG came up unable to resolve names, and recreating the container restored it.

## Roadmap

- Roll AdGuard Home out to the whole home network, with a fallback resolver so a server outage doesn't take down DNS
- Work through the Lynis findings by risk, then re-run the audit to show a before-and-after score
- Install and tune `auditd` and fix the SSH findings, then re-run the CIS scan for a before-and-after score
- Send Wazuh alerts to ntfy, and turn on file integrity monitoring on the desktop agent
- Backup monitoring in Uptime Kuma, so a failed or missed backup sends an alert
- An outside check that alerts me if the whole server goes down, since monitoring on the server can't report its own outage
- Tighter access rules for the private network (tagged devices, least privilege)
- Pinned container versions and a scheduled update routine
- More self-hosted apps

## Repository layout

```
README.md            this overview
docs/                longer write-ups (Wazuh)
compose/             sanitized example Docker Compose files (AdGuard Home, ntfy, Uptime Kuma, Grist)
scripts/server/      nightly backup script and timer, the Docker start-order fix, and the Wazuh first-start hardening script
scripts/desktop/     pull-and-upload script and its systemd timer
```
