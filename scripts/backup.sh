#!/bin/sh
# Back up the whole suite: one SQL dump of every database + a tarball per volume.
# Usage:  ./scripts/backup.sh [target-dir]      (default: ./backups/<timestamp>)
# Restore notes are in README.md ("Backups").
set -eu
cd "$(dirname "$0")/.."
DEST="${1:-./backups/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$DEST"

echo "-> databases"
docker compose exec -T postgres pg_dumpall -U postgres | gzip > "$DEST/postgres.sql.gz"

echo "-> volumes"
for vol in $(docker volume ls --format '{{.Name}}' | grep '^maktab_' | grep -v '^maktab_postgres$'); do
  docker run --rm -v "$vol":/v:ro -v "$(cd "$DEST" && pwd)":/out alpine \
    tar czf "/out/$vol.tar.gz" -C /v .
  echo "   $vol"
done
echo "Backup written to $DEST — copy it off this server."
