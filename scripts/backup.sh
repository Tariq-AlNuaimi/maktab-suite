#!/usr/bin/env bash
# Back up the whole suite into one private folder:
#   postgres-globals.sql.gz  the database roles
#   db-<name>.sql.gz     each database
#   <volume>.tar.gz      each data volume, copied while its apps keep running
#   delta-<volume>.tar.gz   what changed in it during that copy, taken with its
#                        apps paused together with their databases, so the two
#                        match; an app is paused for seconds, not for the whole
#                        copy (see "apps" below)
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
#                     (works with healthchecks.io and similar monitors). A failure
#                     also pings MONITOR_URL/fail, and scripts/check.sh keeps
#                     reporting it until a backup succeeds (./backups/.status)
#   BACKUP_KEEP       how many nightly backups to keep in ./backups (default 3 with
#                     BACKUP_REPOSITORY, which keeps the history; 7 without; 0 keeps all)
#   BACKUP_MIN_FREE_GB  free space needed to start (default 5, or the last backup's
#                     size plus a fifth if more); when short, older backups in
#                     ./backups are removed first, always keeping the newest one
#   BACKUP_KEY_FILE   key file that encrypts the backups (default ./backup.key)
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
SETTINGS="${MAKTAB_SETTINGS_FILE:-.env}"
setting() { sed -n "s/^$1=//p" "$SETTINGS" | tail -n 1; }
# One backup or update at a time (install.sh holds the lock during an update and
# sets MAKTAB_LOCKED for the backup it takes).
if [ -z "${MAKTAB_LOCKED:-}" ]; then
  exec 9>>.maktab.lock
  flock -w 10800 9 || { echo "BACKUP FAILED: another backup or update has been running for 3 hours." >&2; exit 1; }
  { : > .maktab.lock; echo "backup $(date +%s)"; } >&9
  export MAKTAB_LOCKED=1
fi
# GNU tar (incremental copies) from the database image, which every install has
TAR_IMAGE="$(setting POSTGRES_IMAGE)"; TAR_IMAGE="${TAR_IMAGE:-pgvector/pgvector:0.8.7-pg17}"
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
# ./backups/.status: "local ok|failed <time>" and "offsite ok|failed <time>" lines,
# read by scripts/check.sh
set_status() { # <local|offsite> <ok|failed>
  mkdir -p ./backups
  { grep -v "^$1 " ./backups/.status 2>/dev/null || true; echo "$1 $2 $(date -u +%Y-%m-%dT%H:%M:%SZ)"; } > ./backups/.status.new
  mv ./backups/.status.new ./backups/.status
}
fail_alert() { # <message>
  ping_alert /fail
  local url; url="$(setting MONITOR_URL)"
  if [ -n "$url" ]; then printf '%s\n' "$1" | curl -fsS -m 10 --retry 3 -o /dev/null --data-binary @- "$url/fail" || true; fi
}
finish() {
  local rc=$?
  resume; nc_maint off || true
  gpgconf --kill gpg-agent >/dev/null 2>&1 || true
  rm -rf -- "$GNUPGHOME"
  [ -z "${SNAP:-}" ] || rm -rf -- "$SNAP"
  if [ "$rc" -ne 0 ] && [ "${LOCAL_OK:-0}" = 1 ]; then
    echo "COPY FAILED (exit $rc): the backup in $DEST is complete, but copying it off this server failed." >&2
    set_status offsite failed
    fail_alert "Backup $DEST: copying it off this server failed (exit $rc)."
  elif [ "$rc" -ne 0 ]; then
    echo "BACKUP FAILED (exit $rc). The folder $DEST is incomplete; do not rely on it." >&2
    set_status local failed
    fail_alert "Backup $DEST failed (exit $rc); see /var/log/maktab-backup.log."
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
free_kb() { df -Pk "$DEST" | awk 'NR==2 {print $4}'; }
free_kb="$(free_kb)"
# short of space: remove older complete backups, oldest first, keeping the newest
if [ "$free_kb" -lt "$need_kb" ] && [ -n "$last" ]; then
  while read -r old; do
    [ "$(free_kb)" -lt "$need_kb" ] || break
    rm -rf -- "$old" && echo "   removed old backup $old to make room"
  done < <(find ./backups -mindepth 2 -maxdepth 2 -name SHA256SUMS \( -path './backups/2*' -o -path './backups/before-update-*' \) |
           sed 's#/SHA256SUMS$##' | grep -vx "$last" | sort -t/ -k3)
  free_kb="$(free_kb)"
fi
if [ "$free_kb" -lt "$need_kb" ]; then
  rmdir "$DEST" 2>/dev/null || true
  echo "Only $((free_kb / 1048576)) GB free, $((need_kb / 1048576 + 1)) GB needed. Free some space (old backups in ./backups?) and try again." >&2
  exit 1
fi


psql_q() { docker compose exec -T postgres psql -tAq -U postgres -d postgres -c "$1"; }
skip="$(setting BACKUP_SKIP_VOLUMES)"; skip="${skip:-maktab_ollama}"
# the off-site tool's own cache: rebuilt from the repository when needed
skip="$skip,maktab_restic-cache"
skipped() { case " ${skip//,/ } " in *" $1 "*) return 0 ;; esac; return 1; }
# copy one volume (its apps must be paused); streamed out, so the file belongs to
# whoever runs the backup, with umask 077 (fast compression keeps the pause short)
# A volume is copied in two passes: all of it while its apps keep running
# (copy_live), then, with them paused, what changed since (copy_delta). Restoring
# applies both in turn (restore.sh), which also removes files deleted meanwhile.
SNAP="$(mktemp -d)"   # the incremental state between the two passes
copy_live() { # <volume>
  docker run --rm --entrypoint bash -v "$1":/v:ro -v "$SNAP":/snap "$TAR_IMAGE" -c '
    set -o pipefail
    # files that change while they are read are fine here: the delta has them
    { tar --listed-incremental="/snap/$0" --no-check-device --numeric-owner \
        --warning=no-file-changed --warning=no-file-removed --warning=no-file-shrank \
        -cf - -C /v . || [ $? -eq 1 ]; } | gzip -1' "$1" | sink "$DEST/$1.tar.gz"
  src "$DEST/$1.tar.gz" | gzip -t
}
copy_delta() { # <volume>, its apps paused
  docker run --rm --entrypoint bash -v "$1":/v:ro -v "$SNAP":/snap "$TAR_IMAGE" -c '
    set -o pipefail
    tar --listed-incremental="/snap/$0" --no-check-device --numeric-owner -cf - -C /v . | gzip -1' "$1" \
    | sink "$DEST/delta-$1.tar.gz"
  src "$DEST/delta-$1.tar.gz" | gzip -t
}
dump_db() {
  docker compose exec -T postgres pg_dump -U postgres --create "$1" | gzip | sink "$DEST/db-$1.sql.gz"
  # a dump that stopped early has no completion marker
  src "$DEST/db-$1.sql.gz" | gunzip -c | tail -n 5 | grep -q "PostgreSQL database dump complete" \
    || { echo "The dump of database $1 is incomplete." >&2; exit 1; }
}
done_vols=" "

echo "-> database roles"
docker compose exec -T postgres pg_dumpall -U postgres --globals-only --clean --if-exists | gzip | sink "$DEST/postgres-globals.sql.gz"

# One app at a time: its volumes are copied while it runs, then its containers
# (compose services named <role> or <role>-*, where <role> owns its databases)
# and every container sharing their volumes are paused while its databases are
# dumped and what changed in its volumes is copied, so the two match.
echo "-> apps (each paused only while its databases and latest changes are copied)"
# (never the database server itself)
services="$(docker compose ps --format '{{.Service}} {{.ID}}' | awk '$1 != "postgres"')"
pg_id="$(docker compose ps -q postgres | cut -c1-12)"  # short IDs, as below
# (fd 3: the commands in the loop read standard input)
while read -r role dbs <&3; do
  ids="$(printf '%s\n' "$services" | awk -v r="$role" '$1 == r || index($1, r "-") == 1 { print $2 }')"
  vols=""
  for id in $ids; do
    vols="$vols $(docker inspect -f '{{range .Mounts}}{{if eq .Type "volume"}}{{.Name}} {{end}}{{end}}' "$id")"
  done
  # shellcheck disable=SC2086  # lists of names
  vols="$(printf '%s\n' $vols | awk '/^maktab_/ && $0 != "maktab_postgres"' | sort -u | tr '\n' ' ')"
  for vol in $vols; do ids="$ids $(docker ps -q --filter "volume=$vol")"; done
  # shellcheck disable=SC2086  # lists of names
  paused="$(printf '%s\n' $ids | grep -vx "$pg_id" | sort -u | tr '\n' ' ' || true)"
  for vol in $vols; do skipped "$vol" || copy_live "$vol"; done
  # Nextcloud also keeps its caches in step: maintenance mode while it is paused
  if [ "$role" = nextcloud ] && nc_running; then
    nc_maint on || { echo "Could not put Drive (Nextcloud) into maintenance mode." >&2; exit 1; }
  fi
  # shellcheck disable=SC2086
  if [ -n "${paused// /}" ]; then docker pause $paused >/dev/null; else paused=""; fi
  for db in $dbs; do dump_db "$db"; done
  for vol in $vols; do
    if skipped "$vol"; then continue; fi
    copy_delta "$vol"; done_vols="$done_vols$vol "
  done
  resume
  if [ "$role" = nextcloud ]; then nc_maint off || true; fi
  echo "   $role: databases ${dbs// /, }${vols:+; volumes $vols}"
done 3< <(psql_q "SELECT r.rolname, string_agg(d.datname, ' ' ORDER BY d.datname) FROM pg_database d
  JOIN pg_roles r ON r.oid = d.datdba WHERE NOT d.datistemplate AND d.datname <> 'postgres'
  GROUP BY r.rolname ORDER BY r.rolname" | tr '|' ' ')

echo "-> other volumes"
# Skipped: the database volume (dumped above) and volumes listed in
# BACKUP_SKIP_VOLUMES (default: the AI models, which can be downloaded again).
for vol in $(docker volume ls --format '{{.Name}}' | grep '^maktab_' | grep -v '^maktab_postgres$'); do
  case "$done_vols" in *" $vol "*) continue ;; esac
  if skipped "$vol"; then echo "   $vol (skipped)"; continue; fi
  # copy it live, then pause the apps writing to it for the changes since
  copy_live "$vol"
  paused="$(docker ps -q --filter "volume=$vol" | tr '\n' ' ')"
  # shellcheck disable=SC2086
  if [ -n "$paused" ]; then docker pause $paused >/dev/null; fi
  copy_delta "$vol"
  resume
  echo "   $vol"
done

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
set_status local ok

# Clean up ./backups (never other folders): keep the newest BACKUP_KEEP nightly
# backups and the newest 3 taken before updates; remove failed ones (no
# SHA256SUMS) once a newer backup has succeeded.
prune() { # <name pattern> <how many to keep>
  find ./backups -mindepth 1 -maxdepth 1 -type d -name "$1" | sort -r | tail -n +"$(($2 + 1))" |
    while read -r old; do
      if [ "$(cd "$old" && pwd)" != "$DEST" ]; then rm -rf -- "$old" && echo "   removed old backup $old"; fi
    done
}
keep="$(setting BACKUP_KEEP)"
if [ -z "$keep" ]; then if [ -n "$(setting BACKUP_REPOSITORY)" ]; then keep=3; else keep=7; fi; fi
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
  set_status offsite ok
fi
if [ -n "$copy_cmd" ]; then
  name="$(basename "$DEST")"
  echo "-> copying off this server"
  bash -c "$(printf '%s' "$copy_cmd" | sed "s#{dir}#$DEST#g; s#{name}#$name#g")"
elif [ -z "$(setting BACKUP_REPOSITORY)" ]; then
  echo "Copy it off this server (or set BACKUP_REPOSITORY; see the top of this script)."
fi
ping_alert ""
