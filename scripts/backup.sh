#!/usr/bin/env bash
# Back up the whole suite into one private folder:
#   postgres.sql.gz      every database (pg_dumpall: consistent while running)
#   <volume>.tar.gz      every other data volume, copied while its apps are paused
#   secrets.tar.gz       the settings file and credentials.txt (needed to restore)
#   SHA256SUMS           checksums, checked by restore.sh
#
# Usage:   ./scripts/backup.sh [target-dir]      (default: ./backups/<timestamp>)
# Restore: ./scripts/restore.sh <backup-dir>     (see README.md, "Backups")
#
# Any failed step stops the backup with a non-zero exit code, so a failed backup
# is never reported as written (and stops install.sh from updating).
#
# Settings (in the settings file):
#   BACKUP_COPY_CMD   copy each backup off this server, e.g.
#                     rclone copy {dir} myremote:maktab-backups/{name}
#   BACKUP_SKIP_VOLUMES  volumes not to copy (default maktab_ollama: AI models)
#   BACKUP_ALERT_URL  pinged on success, and with /fail appended on failure
#                     (works with healthchecks.io and similar monitors)
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
SETTINGS="${MAKTAB_SETTINGS_FILE:-.env}"
setting() { sed -n "s/^$1=//p" "$SETTINGS" | tail -n 1; }
ALPINE="$(setting ALPINE_IMAGE)"; ALPINE="${ALPINE:-alpine:3.24.4}"
ALERT_URL="$(setting BACKUP_ALERT_URL)"
DEST="${1:-./backups/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$DEST"
DEST="$(cd "$DEST" && pwd)"

paused=""
# shellcheck disable=SC2086  # a list of container IDs
resume() { if [ -n "$paused" ]; then docker unpause $paused >/dev/null 2>&1 || true; fi; paused=""; }
nc_maint() { docker compose exec -T -u www-data nextcloud php occ maintenance:mode "--$1" >/dev/null 2>&1 || true; }
ping_alert() { if [ -n "$ALERT_URL" ]; then curl -fsS -m 10 --retry 3 -o /dev/null "$ALERT_URL$1" || true; fi; }
finish() {
  local rc=$?
  resume; nc_maint off
  if [ "$rc" -ne 0 ]; then
    echo "BACKUP FAILED (exit $rc). The folder $DEST is incomplete; do not rely on it." >&2
    ping_alert /fail
  fi
}
trap finish EXIT

echo "-> databases"
docker compose exec -T postgres pg_dumpall -U postgres --clean --if-exists | gzip > "$DEST/postgres.sql.gz"
# a dump that stopped early has no completion marker
gunzip -c "$DEST/postgres.sql.gz" | tail -n 5 | grep -q "PostgreSQL database cluster dump complete" \
  || { echo "The database dump is incomplete." >&2; exit 1; }

echo "-> volumes"
nc_maint on
# Skipped: the database volume (dumped above) and volumes listed in
# BACKUP_SKIP_VOLUMES (default: the AI models, which can be downloaded again).
skip="$(setting BACKUP_SKIP_VOLUMES)"; skip="${skip:-maktab_ollama}"
for vol in $(docker volume ls --format '{{.Name}}' | grep '^maktab_' | grep -v '^maktab_postgres$'); do
  case " ${skip//,/ } " in *" $vol "*) echo "   $vol (skipped)"; continue ;; esac
  # pause the apps writing to this volume so the copy is consistent
  paused="$(docker ps -q --filter "volume=$vol" | tr '\n' ' ')"
  # shellcheck disable=SC2086
  if [ -n "$paused" ]; then docker pause $paused >/dev/null; fi
  # streamed out, so the file belongs to whoever runs the backup, with umask 077
  # (fast compression keeps the pause short)
  docker run --rm -v "$vol":/v:ro "$ALPINE" sh -c 'set -o pipefail; tar cf - -C /v . | gzip -1' > "$DEST/$vol.tar.gz"
  resume
  gzip -t "$DEST/$vol.tar.gz"
  echo "   $vol"
done
nc_maint off

echo "-> settings and secrets"
files=("$SETTINGS")
if [ -f credentials.txt ]; then files+=(credentials.txt); fi
tar czf "$DEST/secrets.tar.gz" "${files[@]}"

(cd "$DEST" && sha256sum ./*.gz > SHA256SUMS)
echo "Backup written to $DEST"

copy_cmd="$(setting BACKUP_COPY_CMD)"
if [ -n "$copy_cmd" ]; then
  name="$(basename "$DEST")"
  echo "-> copying off this server"
  bash -c "$(printf '%s' "$copy_cmd" | sed "s#{dir}#$DEST#g; s#{name}#$name#g")"
else
  echo "Copy it off this server (or set BACKUP_COPY_CMD; see the top of this script)."
fi
ping_alert ""
