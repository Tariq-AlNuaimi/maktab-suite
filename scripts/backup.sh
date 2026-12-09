#!/usr/bin/env bash
# Back up the whole suite into one private folder:
#   postgres.sql.gz      every database (pg_dumpall: consistent while running)
#   <volume>.tar.gz      every other data volume, copied while its apps are paused
#   secrets.tar.gz       the settings file and credentials.txt (needed to restore)
#   MANIFEST             the suite version (git commit) and app versions backed up
#   SHA256SUMS           checksums, checked by restore.sh
# Each file but MANIFEST and SHA256SUMS is encrypted when there is a key file
# (see "Encryption" below); the encrypted files end in .gpg.
#
# Usage:   ./scripts/backup.sh [target-dir]      (default: ./backups/<timestamp>)
# Restore: ./scripts/restore.sh <backup-dir>     (see README.md, "Backups")
#
# Any failed step stops the backup with a non-zero exit code, so a failed backup
# is never reported as written (and stops install.sh from updating).
#
# Settings (in the settings file):
#   BACKUP_REPOSITORY send each backup to a restic repository off this server:
#                     incremental, deduplicated and encrypted (scripts/offsite.sh)
#   BACKUP_COPY_CMD   or copy each backup folder off this server yourself, e.g.
#                     rclone copy {dir} myremote:maktab-backups/{name}
#   BACKUP_SKIP_VOLUMES  volumes not to copy (default maktab_ollama: AI models)
#   BACKUP_ALERT_URL  pinged on success, and with /fail appended on failure
#                     (works with healthchecks.io and similar monitors)
#   BACKUP_KEEP       how many nightly backups to keep in ./backups (default 14; 0 keeps all)
#   BACKUP_MIN_FREE_GB  refuse to start with less free space than this (default 5),
#                     or than the last backup's size plus a fifth, whichever is more
#   BACKUP_KEY_FILE   key file that encrypts the backups (default ./backup.key)
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
SETTINGS="${MAKTAB_SETTINGS_FILE:-.env}"
setting() { sed -n "s/^$1=//p" "$SETTINGS" | tail -n 1; }
ALPINE="$(setting ALPINE_IMAGE)"; ALPINE="${ALPINE:-alpine:3.24.4}"
ALERT_URL="$(setting BACKUP_ALERT_URL)"
# Encryption: with a key file (BACKUP_KEY_FILE, default ./backup.key, made by the
# installer), every file except MANIFEST and SHA256SUMS is encrypted (GnuPG,
# AES-256) and ends in .gpg. The key is never part of a backup: keep a copy of
# it off this server, or the backups cannot be restored.
KEYFILE="$(setting BACKUP_KEY_FILE)"; KEYFILE="${KEYFILE:-backup.key}"
gpg_run() { gpg --batch --quiet --pinentry-mode loopback --no-symkey-cache --passphrase-file "$KEYFILE" "$@"; }
ENCRYPT=0
if [ -f "$KEYFILE" ]; then
  command -v gpg >/dev/null 2>&1 || { echo "BACKUP FAILED: $KEYFILE exists but gpg is not installed (apt install gnupg)." >&2; exit 1; }
  ENCRYPT=1
elif [ -n "$(setting BACKUP_KEY_FILE)" ]; then
  echo "BACKUP FAILED: the key file $KEYFILE (BACKUP_KEY_FILE) does not exist." >&2; exit 1
fi
# write stdin to <file>, encrypted to <file>.gpg when there is a key
sink() { if [ "$ENCRYPT" = 1 ]; then gpg_run --yes --symmetric --cipher-algo AES256 --compress-algo none -o "$1.gpg"; else cat > "$1"; fi; }
# read <file> back (decrypting <file>.gpg)
src() { if [ -f "$1.gpg" ]; then gpg_run -d "$1.gpg"; else cat "$1"; fi; }
export GNUPGHOME; GNUPGHOME="$(mktemp -d)"

DEST="${1:-./backups/$(date +%Y%m%d-%H%M%S)}"
mkdir -p "$DEST"
DEST="$(cd "$DEST" && pwd)"

paused=""
# shellcheck disable=SC2086  # a list of container IDs
resume() { if [ -n "$paused" ]; then docker unpause $paused >/dev/null 2>&1 || true; fi; paused=""; }
nc_maint() { docker compose exec -T -u www-data nextcloud php occ maintenance:mode "--$1" >/dev/null 2>&1; }
nc_running() { [ -n "$(docker compose ps -q nextcloud 2>/dev/null)" ]; }
ping_alert() { if [ -n "$ALERT_URL" ]; then curl -fsS -m 10 --retry 3 -o /dev/null "$ALERT_URL$1" || true; fi; }
finish() {
  local rc=$?
  resume; nc_maint off || true
  gpgconf --kill gpg-agent >/dev/null 2>&1 || true
  rm -rf -- "$GNUPGHOME"
  if [ "$rc" -ne 0 ] && [ "${LOCAL_OK:-0}" = 1 ]; then
    echo "COPY FAILED (exit $rc): the backup in $DEST is complete, but copying it off this server failed." >&2
    ping_alert /fail
  elif [ "$rc" -ne 0 ]; then
    echo "BACKUP FAILED (exit $rc). The folder $DEST is incomplete; do not rely on it." >&2
    ping_alert /fail
  fi
}
trap finish EXIT

# Enough free space? A full disk stops every app, not just the backup.
last="$(find ./backups -mindepth 2 -maxdepth 2 -name SHA256SUMS -path './backups/2*' 2>/dev/null | sort | tail -n 1 || true)"
last="${last%/SHA256SUMS}"
min_gb="$(setting BACKUP_MIN_FREE_GB)"
case "$min_gb" in '' | *[!0-9]*) min_gb=5 ;; esac
need_kb=$((min_gb * 1048576))
if [ -n "$last" ]; then
  last_kb="$(du -sk "$last" | cut -f1)"
  if [ $(( last_kb * 6 / 5 )) -gt "$need_kb" ]; then need_kb=$(( last_kb * 6 / 5 )); fi
fi
free_kb="$(df -Pk "$DEST" | awk 'NR==2 {print $4}')"
if [ "$free_kb" -lt "$need_kb" ]; then
  rmdir "$DEST" 2>/dev/null || true
  echo "Only $((free_kb / 1048576)) GB free, $((need_kb / 1048576 + 1)) GB needed. Free some space (old backups in ./backups?) and try again." >&2
  exit 1
fi

# Nextcloud keeps files and database rows in step: freeze it for the whole backup.
if nc_running; then
  nc_maint on || { echo "Could not put Drive (Nextcloud) into maintenance mode." >&2; exit 1; }
fi

echo "-> databases"
docker compose exec -T postgres pg_dumpall -U postgres --clean --if-exists | gzip | sink "$DEST/postgres.sql.gz"
# a dump that stopped early has no completion marker
src "$DEST/postgres.sql.gz" | gunzip -c | tail -n 5 | grep -q "PostgreSQL database cluster dump complete" \
  || { echo "The database dump is incomplete." >&2; exit 1; }

echo "-> volumes"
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
  docker run --rm -v "$vol":/v:ro "$ALPINE" sh -c 'set -o pipefail; tar cf - -C /v . | gzip -1' | sink "$DEST/$vol.tar.gz"
  resume
  src "$DEST/$vol.tar.gz" | gzip -t
  echo "   $vol"
done
nc_maint off || true

echo "-> settings and secrets"
files=("$SETTINGS")
if [ -f credentials.txt ]; then files+=(credentials.txt); fi
tar czf - "${files[@]}" | sink "$DEST/secrets.tar.gz"

# What was running, so a bad update can be rolled back to exactly this
# (README.md, "Rolling back an update").
{
  echo "date=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  echo "suite_commit=$(git rev-parse HEAD 2>/dev/null || echo unknown)"
  grep -E '^[A-Z_]+_(IMAGE|TAG)=' "$SETTINGS" || true
} > "$DEST/MANIFEST"

(cd "$DEST" && shopt -s nullglob && sha256sum ./*.gz ./*.gpg MANIFEST > SHA256SUMS)
if [ "$ENCRYPT" = 1 ]; then echo "Backup written to $DEST (encrypted with $KEYFILE)"
else echo "Backup written to $DEST (NOT encrypted: there is no key file $KEYFILE)"; fi
LOCAL_OK=1

# Clean up ./backups (never other folders): keep the newest BACKUP_KEEP nightly
# backups and the newest 3 taken before updates; remove failed ones (no
# SHA256SUMS) once a newer backup has succeeded.
prune() { # <name pattern> <how many to keep>
  find ./backups -mindepth 1 -maxdepth 1 -type d -name "$1" | sort -r | tail -n +"$(($2 + 1))" |
    while read -r old; do
      if [ "$(cd "$old" && pwd)" != "$DEST" ]; then rm -rf -- "$old" && echo "   removed old backup $old"; fi
    done
}
keep="$(setting BACKUP_KEEP)"; keep="${keep:-14}"
if [ -d ./backups ]; then
  find ./backups -mindepth 1 -maxdepth 1 -type d \( -name '2*' -o -name 'before-update-*' \) |
    while read -r dir; do
      if [ ! -f "$dir/SHA256SUMS" ] && [ "$(cd "$dir" && pwd)" != "$DEST" ]; then
        rm -rf -- "$dir" && echo "   removed failed backup $dir"
      fi
    done
  if [ "$keep" -gt 0 ] 2>/dev/null; then prune '2*' "$keep"; fi
  prune 'before-update-*' 3
fi

copy_cmd="$(setting BACKUP_COPY_CMD)"
if [ -n "$(setting BACKUP_REPOSITORY)" ]; then
  echo "-> sending it off this server (scripts/offsite.sh)"
  ./scripts/offsite.sh push "$DEST"
fi
if [ -n "$copy_cmd" ]; then
  name="$(basename "$DEST")"
  echo "-> copying off this server"
  bash -c "$(printf '%s' "$copy_cmd" | sed "s#{dir}#$DEST#g; s#{name}#$name#g")"
elif [ -z "$(setting BACKUP_REPOSITORY)" ]; then
  echo "Copy it off this server (or set BACKUP_REPOSITORY; see the top of this script)."
fi
ping_alert ""
