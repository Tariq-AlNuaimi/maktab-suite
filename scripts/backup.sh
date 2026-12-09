#!/bin/sh
# Back up the whole suite into one private folder:
#   postgres.sql.gz      every database (pg_dumpall: consistent while running)
#   <volume>.tar.gz      every other data volume, copied while its apps are paused
#   secrets.tar.gz       the settings file and credentials.txt (needed to restore)
#   SHA256SUMS           checksums, checked by restore.sh
#
# Usage:   ./scripts/backup.sh [target-dir]      (default: ./backups/<timestamp>)
# Restore: ./scripts/restore.sh <backup-dir>     (see README.md, "Backups")
#
# Backups stay on this server until copied elsewhere. To copy each backup off
# the server automatically, set BACKUP_COPY_CMD in the settings file, e.g.
#   BACKUP_COPY_CMD=rclone copy {dir} myremote:maktab-backups/{name}
set -eu
umask 077
cd "$(dirname "$0")/.."
SETTINGS="${MAKTAB_SETTINGS_FILE:-.env}"
DEST="${1:-./backups/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$DEST"
DEST="$(cd "$DEST" && pwd)"

paused=""
# shellcheck disable=SC2086  # a list of container IDs
resume() { if [ -n "$paused" ]; then docker unpause $paused >/dev/null 2>&1 || true; fi; paused=""; }
nc_maint() { docker compose exec -T -u www-data nextcloud php occ maintenance:mode "--$1" >/dev/null 2>&1 || true; }
cleanup() { resume; nc_maint off; }
trap cleanup EXIT INT TERM

echo "-> databases"
docker compose exec -T postgres pg_dumpall -U postgres --clean --if-exists | gzip > "$DEST/postgres.sql.gz"

echo "-> volumes"
nc_maint on
for vol in $(docker volume ls --format '{{.Name}}' | grep '^maktab_' | grep -v '^maktab_postgres$'); do
  # pause the apps writing to this volume so the copy is consistent (seconds each)
  paused="$(docker ps -q --filter "volume=$vol" | tr '\n' ' ')"
  # shellcheck disable=SC2086
  if [ -n "$paused" ]; then docker pause $paused >/dev/null; fi
  # streamed out, so the file belongs to whoever runs the backup, with umask 077
  docker run --rm -v "$vol":/v:ro alpine tar czf - -C /v . > "$DEST/$vol.tar.gz"
  resume
  echo "   $vol"
done
nc_maint off

echo "-> settings and secrets"
files="$SETTINGS"
if [ -f credentials.txt ]; then files="$files credentials.txt"; fi
# shellcheck disable=SC2086
tar czf "$DEST/secrets.tar.gz" $files

(cd "$DEST" && sha256sum ./*.gz > SHA256SUMS)
echo "Backup written to $DEST"

copy_cmd="$(sed -n 's/^BACKUP_COPY_CMD=//p' "$SETTINGS" | tail -n 1)"
if [ -n "$copy_cmd" ]; then
  name="$(basename "$DEST")"
  echo "-> copying off this server"
  sh -c "$(printf '%s' "$copy_cmd" | sed "s#{dir}#$DEST#g; s#{name}#$name#g")"
else
  echo "Copy it off this server (or set BACKUP_COPY_CMD; see the top of this script)."
fi
