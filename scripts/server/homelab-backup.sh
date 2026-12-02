#!/usr/bin/env bash
# Nightly homelab backup: stop running stacks, snapshot with restic, restart.
#
# Runs as root from a systemd timer (see homelab-backup.service / .timer).
# Replace USER with the server account that owns the app folders.
set -uo pipefail

DOCKER_DIR="/home/USER/docker"
REPO="/var/backups/homelab-restic"
PASSFILE="/root/.restic-password"   # root-only file; the password is also kept in a password manager
SKIP=""                             # folder names to leave out, space-separated
export RESTIC_REPOSITORY="$REPO" RESTIC_PASSWORD_FILE="$PASSFILE"

log() { echo "$(date '+%F %T') $*"; }

# One compose file per app folder under DOCKER_DIR
stacks=()
for dir in "$DOCKER_DIR"/*/; do
  name=$(basename "$dir")
  [[ " $SKIP " == *" $name "* ]] && continue
  for f in compose.yaml compose.yml docker-compose.yaml docker-compose.yml; do
    [[ -f "$dir$f" ]] && { stacks+=("$dir$f"); break; }
  done
done

# Remember which stacks are running, so only those are restarted afterward
running=()
for f in "${stacks[@]}"; do
  [[ -n "$(docker compose -f "$f" ps -q 2>/dev/null)" ]] && running+=("$f")
done

restart_all() {
  for f in "${running[@]}"; do
    log "starting $f"
    docker compose -f "$f" start || docker compose -f "$f" up -d || log "ERROR: could not start $f"
  done
  running=()
}
trap restart_all EXIT   # services always come back, even if the backup fails

log "stopping ${#running[@]} stack(s)"
for f in "${running[@]}"; do
  docker compose -f "$f" stop || log "WARNING: stop failed for $f"
done

log "backing up $DOCKER_DIR"
restic backup "$DOCKER_DIR" --tag homelab --exclude-caches
rc=$?

restart_all

if [[ $rc -ne 0 ]]; then
  log "ERROR: restic backup failed (exit $rc)"
  exit 1
fi

status=0
restic forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune \
  || { log "ERROR: forget/prune failed"; status=1; }
restic check || { log "ERROR: repository check failed"; status=1; }
chown -R USER:USER "$REPO"   # lets the desktop's read-only key read the (encrypted) repo
log "finished (status $status)"
exit $status
