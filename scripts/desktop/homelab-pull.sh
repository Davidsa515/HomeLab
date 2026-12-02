#!/usr/bin/env bash
# Pull the encrypted backup repo from the server, then upload it off-site.
#
# Uses a dedicated SSH key that the server restricts to read-only access on the
# backup folder only (a forced rrsync command with the "restrict" option).
# Replace USER with the server account name.
set -euo pipefail

DEST="$HOME/backups/homelab-restic"

# No --delete on purpose: if the server's repo were wiped, a mirror would wipe
# this copy too. This copy only ever grows.
rsync -a --partial \
  -e "ssh -i $HOME/.ssh/id_ed25519_homelab_backup -o IdentitiesOnly=yes -o BatchMode=yes -o ConnectTimeout=15" \
  USER@home-server:/ "$DEST/"
echo "$(date '+%F %T') pull ok"

# Off-site copy. The repo is already encrypted by restic; Proton encrypts it again.
"$HOME/.local/bin/proton-drive" filesystem upload "$DEST" /my-files/Backups \
  --folder-conflict-strategy merge --file-conflict-strategy create-new-revision
echo "$(date '+%F %T') proton upload ok"
