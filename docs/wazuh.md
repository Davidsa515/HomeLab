# Wazuh: host monitoring (SIEM)

[Wazuh](https://wazuh.com) collects security events from agents on my machines, checks them against detection rules, and shows the results in a dashboard. It runs as a single-node Docker stack on the home server, with agents on the server and on my desktop. It follows the same rule as everything else here: nothing is reachable except over Tailscale.

## Design decisions

- **Pinned version.** Manager, indexer and dashboard all use one exact image tag (4.14.11). An agent must be the same version as the manager or older, so the agents are pinned too and are upgraded after the manager, never before.
- **Ports.** Docker publishes ports around the host firewall, so every port is bound to a specific address before the first start:

  | Port | Purpose | Bound to |
  |---|---|---|
  | 1514/tcp | agent events | Tailscale address |
  | 1515/tcp | agent enrollment | Tailscale address |
  | 55000/tcp | manager API | localhost |
  | 9200/tcp | indexer | localhost |
  | 5601/tcp | dashboard | localhost, published over HTTPS by Tailscale Serve |
  | 514/udp | syslog | not published (not used) |

- **No default credentials, ever.** The stock config ships demo accounts with published passwords. [`scripts/server/wazuh-harden.sh`](../scripts/server/wazuh-harden.sh) replaces them with random ones and deletes the unused demo users before the stack has ever started.
- **Config is backed up, data is not.** The stack's folder (compose file, certificates, settings) sits under the app folder tree that the nightly restic backup already covers. The logs and indexed events live in Docker volumes outside it and are deliberately left out. Rebuilding from the backup gives the same setup with an empty history, and agents would need to enroll again.

## Install (server)

```bash
# the indexer needs a larger memory-map limit; make it survive reboots
echo 'vm.max_map_count=262144' | sudo tee /etc/sysctl.d/99-wazuh-max-map-count.conf
sudo sysctl --system

# pinned release of Wazuh's Docker deployment
git clone --depth 1 --branch v4.14.11 https://github.com/wazuh/wazuh-docker.git ~/docker/wazuh
cd ~/docker/wazuh/single-node

# certificates for the components to talk to each other
sudo docker compose -f generate-indexer-certs.yml run --rm generator

# ports + passwords, BEFORE the first start
wazuh-harden.sh     # from scripts/server/ in this repo; reads the stack folder and Tailscale address itself

sudo docker compose up -d
sudo tailscale serve --bg --https=<port> https+insecure://127.0.0.1:5601
```

The dashboard uses its own self-signed certificate internally, which is why Serve proxies to it with `https+insecure`. Devices on the tailnet still see the normal Tailscale certificate.

## Agents

**Server (Debian).** Installed from Wazuh's apt repository, pinned to the manager's version, pointing at the manager's Tailscale address. It enrolls itself on first start. Afterwards the package is put on hold and the repository disabled, so a routine `apt upgrade` cannot move it ahead of the manager.

**Desktop (Arch-based).** Wazuh publishes no Arch package, so this one is built from source with a community AUR package that fetches Wazuh's own release tarball. I read the build file first (source list, install steps, no install script) before building. Two edits to the shipped config: set the manager address, and add the systemd journal as a log source, because the default minimal config only reads one unused file and a journald-based system would otherwise report almost nothing. Tested: running `sudo` on the desktop produced the matching event in the dashboard within a minute. Add the package to `IgnorePkg` in `pacman.conf` so routine updates can't move it ahead of the manager.

## What it found first

The first scan of the server against the CIS Debian 13 benchmark scored **45%**, and produced about 150 medium-severity alerts, mostly individual failed checks. That is a hardening to-do list, not an intrusion:

- Many of the failures are the audit daemon (`auditd`) not being installed or configured. Installing it with a standard rule set clears dozens at once and gives Wazuh richer data.
- Two failures are about file-integrity tooling (AIDE). Wazuh has its own file integrity monitoring, so those are expected to stay failed.
- One failure ("accounts use shadowed passwords") looked wrong, so I checked it by hand: every account's password field in `/etc/passwd` is `x`, so the passwords are shadowed. A false positive from the check.

The plan is to add `auditd` and work through the SSH findings from the earlier Lynis audit, then re-scan to show a before-and-after score. Chasing 100% isn't the goal, since some checks conflict with how Docker and Tailscale work.

## Retention

Alerts are deleted after 30 days by an Index State Management policy, created in the dashboard (Indexer management, Index Management, State management policies, JSON editor), applied to the existing `wazuh-alerts-*` index. The template line covers new daily indices automatically:

```json
{
  "policy": {
    "description": "Delete Wazuh alert indices after 30 days",
    "default_state": "initial",
    "states": [
      {
        "name": "initial",
        "actions": [],
        "transitions": [
          { "state_name": "delete_alerts", "conditions": { "min_index_age": "30d" } }
        ]
      },
      {
        "name": "delete_alerts",
        "actions": [
          { "retry": { "count": 3, "backoff": "exponential", "delay": "1m" }, "delete": {} }
        ],
        "transitions": []
      }
    ],
    "ism_template": [
      { "index_patterns": ["wazuh-alerts-*"], "priority": 1 }
    ]
  }
}
```

## Monitoring the monitor

Uptime Kuma watches the dashboard and the agent port, so a Wazuh outage sends the same ntfy alert as any other app.

## Disk footprint

Within the first hours the manager's working folder (a Docker volume, `queue/`) grew to about 14 GB, almost all of it the vulnerability detection database (`queue/vd`, about 13 GB). That database is what lets Wazuh match installed package versions against known CVEs. Other users report several GB for the same folder, so plan for 15 to 20 GB. The indexer, where alerts live, stayed under 10 MB. Because it is a Docker volume it is not in the nightly backup, and the 30-day retention policy covers alerts only, not this. If the space is ever needed, the feature can be switched off in `config/wazuh_cluster/wazuh_manager.conf` by setting `enabled` to `no` inside its `vulnerability-detection` block.

## Known limitations

- Agent enrollment uses no shared password (the default). The control is that port 1515 is only reachable from inside the tailnet. Adding an enrollment password and tighter Tailscale access rules is on the roadmap.
- The server's own agent connects to the manager through the host's Tailscale address, so Wazuh depends on Tailscale being up. Docker already waits for the Tailscale address at boot (see [`scripts/server/`](../scripts/server/)).

## Updating

Read the release notes, change the image tag in `docker-compose.yml` (and the matching `IMAGE_TAG` if re-running the hardening script), then `sudo docker compose pull && sudo docker compose up -d`. Upgrade the agents to the same version afterwards. Do this just after a good nightly backup.
