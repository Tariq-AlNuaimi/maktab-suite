#!/bin/sh
# Restore a backup made by scripts/backup.sh onto this server.
#
# Usage:  ./scripts/restore.sh <backup-dir>
#
# Works on the same server or a fresh one: clone the repository, put the
# backup folder on the server, then run this. It
#   1. checks the backup's checksums,
#   2. restores the settings file and credentials.txt (if this folder has none),
#   3. stops the suite, replaces every data volume and the databases,
#   4. starts the suite again.
# Everything currently on this server's volumes is REPLACED by the backup.
set -eu
umask 077
cd "$(dirname "$0")/.."
SETTINGS="${MAKTAB_SETTINGS_FILE:-.env}"
SRC="${1:-}"
[ -n "$SRC" ] && [ -d "$SRC" ] || { echo "Usage: $0 <backup-dir>" >&2; exit 1; }
SRC="$(cd "$SRC" && pwd)"

echo "-> checking the backup"
(cd "$SRC" && sha256sum -c --quiet SHA256SUMS)

if [ ! -f "$SETTINGS" ]; then
  echo "-> restoring settings and credentials"
  tar xzf "$SRC/secrets.tar.gz"
else
  echo "-> keeping this server's settings file (delete it first to use the backup's)"
fi

if [ "${MAKTAB_RESTORE_YES:-}" != 1 ]; then
  printf 'This REPLACES all data on this server with the backup. Type RESTORE to go on: '
  read -r answer
  [ "$answer" = RESTORE ] || { echo "Cancelled."; exit 1; }
fi

echo "-> stopping the suite"
docker compose down
docker compose up --no-start >/dev/null   # (re)creates every volume, empty if new

echo "-> volumes"
for f in "$SRC"/maktab_*.tar.gz; do
  [ -e "$f" ] || continue
  vol="$(basename "$f" .tar.gz)"
  docker run --rm -v "$vol":/v -v "$SRC":/in:ro alpine \
    sh -c 'find /v -mindepth 1 -delete && tar xzf "/in/$1.tar.gz" -C /v' _ "$vol"
  echo "   $vol"
done

echo "-> databases"
docker compose up -d postgres
i=0
until docker compose exec -T postgres pg_isready -U postgres >/dev/null 2>&1; do
  i=$((i + 1)); [ "$i" -gt 90 ] && { echo "Postgres did not start" >&2; exit 1; }
  sleep 2
done
sleep 5   # let first-start role setup finish
# The dump drops and recreates every database. "role postgres already exists"
# style notices are expected and harmless.
gunzip -c "$SRC/postgres.sql.gz" | docker compose exec -T postgres psql -q -U postgres -d postgres >/dev/null 2>&1

echo "-> starting the suite"
docker compose up -d
# The Drive copy was taken in maintenance mode (see backup.sh); switch it back off.
if docker compose ps -q nextcloud 2>/dev/null | grep -q .; then
  i=0
  until docker compose exec -T -u www-data nextcloud php occ maintenance:mode --off >/dev/null 2>&1; do
    i=$((i + 1)); [ "$i" -gt 60 ] && { echo "Turn Drive maintenance off by hand: docker compose exec -u www-data nextcloud php occ maintenance:mode --off"; break; }
    sleep 5
  done
fi
echo "Restored from $SRC. Sign in and check your apps."
