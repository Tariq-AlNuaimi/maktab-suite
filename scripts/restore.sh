#!/usr/bin/env bash
# Restore a backup made by scripts/backup.sh onto this server.
#
# Usage:  ./scripts/restore.sh [--with-settings] [--key <file>] <backup-dir>
#
# An encrypted backup (files ending in .gpg) needs the key file it was made with:
# BACKUP_KEY_FILE from the settings, else ./backup.key, or --key <file>.
#
# Works on the same server or a fresh one: clone the repository, put the
# backup folder on the server, then run this. It
#   1. checks the backup's checksums,
#   2. restores the settings file and credentials.txt if this folder has none,
#      or always with --with-settings (the current file is kept as a copy):
#      use that to roll back an update, so the apps run the versions the data
#      was saved with (README.md, "Rolling back an update"),
#   3. stops the suite, replaces every data volume and the databases,
#   4. checks that every database came back, then starts the suite again.
# Everything currently on this server's volumes is REPLACED by the backup.
# Any error stops the restore with a message and a non-zero exit code.
set -euo pipefail
umask 077
# MAKTAB_DIR: the install folder, when this script runs from a copy elsewhere
# (rolling back to an older version uses the newest copy: it reads every backup format)
cd "${MAKTAB_DIR:-$(dirname "$0")/..}"
SETTINGS="${MAKTAB_SETTINGS_FILE:-.env}"
WITH_SETTINGS=0
KEYFILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --with-settings) WITH_SETTINGS=1; shift ;;
    --key) KEYFILE="${2:-}"; shift 2 ;;
    *) break ;;
  esac
done
SRC="${1:-}"
[ -n "$SRC" ] && [ -d "$SRC" ] || { echo "Usage: $0 [--with-settings] [--key <file>] <backup-dir>" >&2; exit 1; }
if [ -z "$KEYFILE" ] && [ -f "$SETTINGS" ]; then KEYFILE="$(sed -n 's/^BACKUP_KEY_FILE=//p' "$SETTINGS" | tail -n 1)"; fi
KEYFILE="${KEYFILE:-backup.key}"
export GNUPGHOME; GNUPGHOME="$(mktemp -d)"
# read <file> from the backup, decrypting <file>.gpg
src() {
  if [ -f "$1.gpg" ]; then
    gpg --batch --quiet --pinentry-mode loopback --no-symkey-cache --passphrase-file "$KEYFILE" -d "$1.gpg"
  else cat "$1"; fi
}
SRC="$(cd "$SRC" && pwd)"
on_exit() {
  local rc=$?
  gpgconf --kill gpg-agent >/dev/null 2>&1 || true
  rm -rf -- "$GNUPGHOME"
  [ "$rc" -eq 0 ] || echo "RESTORE FAILED (exit $rc). Fix the error above and run it again." >&2
}
trap on_exit EXIT

echo "-> checking the backup"
(cd "$SRC" && sha256sum -c --quiet SHA256SUMS)
if [ -f "$SRC/secrets.tar.gz.gpg" ]; then
  [ -f "$KEYFILE" ] || { echo "This backup is encrypted. Put its key file at $KEYFILE or use --key <file>." >&2; exit 1; }
  command -v gpg >/dev/null 2>&1 || { echo "This backup is encrypted: install gpg first (apt install gnupg)." >&2; exit 1; }
  src "$SRC/secrets.tar.gz" | tar tzf - >/dev/null || { echo "Could not decrypt the backup with $KEYFILE (wrong key?)." >&2; exit 1; }
fi

if [ -f "$SRC/MANIFEST" ]; then
  made_with="$(sed -n 's/^suite_commit=//p' "$SRC/MANIFEST")"
  running="$(git rev-parse HEAD 2>/dev/null || echo unknown)"
  echo "   backup made $(sed -n 's/^date=//p' "$SRC/MANIFEST") with suite version ${made_with:0:12}"
  if [ -n "$made_with" ] && [ "$made_with" != unknown ] && [ "$made_with" != "$running" ]; then
    echo "   NOTE: this folder is at version ${running:0:12}. To roll back an update, first run" >&2
    echo "         git checkout $made_with   and use --with-settings." >&2
  fi
fi

# The restored data only works with the secrets it was saved with (database
# passwords inside app configs, encryption keys). Keeping this server's settings
# is only safe when its secrets are the backup's.
secret_lines() { grep -E '^[A-Z0-9_]*(PASSWORD|SECRET|KEY|TOKEN|SALT)[A-Z0-9_]*=' "$1" | sort || true; }
if [ -f "$SETTINGS" ] && [ "$WITH_SETTINGS" != 1 ]; then
  tmp="$(mktemp -d)"
  src "$SRC/secrets.tar.gz" | tar xzf - -C "$tmp"
  theirs="$(find "$tmp" -type f ! -name credentials.txt | head -n 1)"
  # a secret set on both sides with different values (names only are printed)
  differ="$(awk -F= 'NR == FNR { a[$1] = substr($0, index($0, "=") + 1); next }
    ($1 in a) && a[$1] != substr($0, index($0, "=") + 1) { print $1 }' \
    <(secret_lines "$theirs") <(secret_lines "$SETTINGS") | paste -sd ' ' -)"
  if [ -n "$differ" ]; then
    rm -rf -- "$tmp"
    echo "This server's secrets differ from the backup's ($differ), e.g. after a fresh" >&2
    echo "install, so the restored apps could not open their data. Run it again with --with-settings." >&2
    exit 1
  fi
  rm -rf -- "$tmp"
fi

# Ask before changing anything, settings included.
if [ "${MAKTAB_RESTORE_YES:-}" != 1 ]; then
  printf 'This REPLACES all data on this server with the backup. Type RESTORE to go on: '
  read -r answer
  [ "$answer" = RESTORE ] || { echo "Cancelled. Nothing was changed."; exit 1; }
fi

if [ ! -f "$SETTINGS" ]; then
  echo "-> restoring settings and credentials"
  src "$SRC/secrets.tar.gz" | tar xzf -
elif [ "$WITH_SETTINGS" = 1 ]; then
  keep="$SETTINGS.before-restore-$(date +%Y%m%d-%H%M%S)"
  cp -p "$SETTINGS" "$keep"
  echo "-> using the backup's settings and credentials (this server's were saved as $keep)"
  src "$SRC/secrets.tar.gz" | tar xzf -
else
  echo "-> keeping this server's settings file (its secrets match the backup's)"
fi
setting() { sed -n "s/^$1=//p" "$SETTINGS" | tail -n 1; }
TAR_IMAGE="$(setting POSTGRES_IMAGE)"; TAR_IMAGE="${TAR_IMAGE:-pgvector/pgvector:0.8.7-pg17}"

echo "-> stopping the suite"
docker compose down --remove-orphans
# also apps of bundles that are switched off now but still running
leftover="$(docker ps -q --filter label=com.docker.compose.project=maktab)"
# shellcheck disable=SC2086
if [ -n "$leftover" ]; then docker stop $leftover >/dev/null; fi
docker compose up --no-start >/dev/null   # (re)creates every volume, empty if new

echo "-> volumes"
new_format=0
for d in "$SRC"/delta-maktab_*; do [ -e "$d" ] && new_format=1; done
for f in "$SRC"/maktab_*.tar.gz "$SRC"/maktab_*.tar.gz.gpg; do
  [ -e "$f" ] || continue
  f="${f%.gpg}"
  vol="$(basename "$f" .tar.gz)"
  d="$SRC/delta-$vol.tar.gz"
  # GNU tar reads both formats: a live copy plus the changes taken with the app
  # paused (delta-*, GNU incremental), and a backup made before December 2026 (one
  # copy, taken paused).
  src "$f" | docker run --rm -i --entrypoint bash -v "$vol":/v "$TAR_IMAGE" \
    -c 'set -o pipefail; find /v -mindepth 1 -delete && gzip -dc | tar --listed-incremental=/dev/null --numeric-owner -xf - -C /v'
  if [ -e "$d" ] || [ -e "$d.gpg" ]; then
    src "$d" | docker run --rm -i --entrypoint bash -v "$vol":/v "$TAR_IMAGE" \
      -c 'set -o pipefail; gzip -dc | tar --listed-incremental=/dev/null --numeric-owner -xf - -C /v'
  elif [ "$new_format" = 1 ]; then
    echo "The backup has no delta-$vol.tar.gz: it is incomplete." >&2; exit 1
  fi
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
# nothing else may hold a database open while it is replaced
docker compose exec -T postgres psql -q -U postgres -d postgres -c \
  "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE pid <> pg_backend_pid() AND datname IS NOT NULL" >/dev/null
# The dump drops and recreates every database. Two errors are expected and
# harmless: the connected admin role cannot drop or re-create itself.
# The databases as one SQL stream: one file per database (postgres-globals.sql.gz,
# db-*.sql.gz), or a single postgres.sql.gz in backups made before December 2026.
dump_sql() {
  local f db
  if [ -e "$SRC/postgres.sql.gz" ] || [ -e "$SRC/postgres.sql.gz.gpg" ]; then
    src "$SRC/postgres.sql.gz" | gunzip -c; return
  fi
  echo '\connect postgres'
  for f in "$SRC"/db-*.sql.gz "$SRC"/db-*.sql.gz.gpg; do
    [ -e "$f" ] || continue
    db="$(basename "${f%.gpg}" .sql.gz)"; db="${db#db-}"
    printf 'DROP DATABASE IF EXISTS "%s";\n' "$db"
  done
  src "$SRC/postgres-globals.sql.gz" | gunzip -c
  for f in "$SRC"/db-*.sql.gz "$SRC"/db-*.sql.gz.gpg; do
    [ -e "$f" ] || continue
    echo '\connect postgres'
    src "${f%.gpg}" | gunzip -c
  done
}
log="$(mktemp)"
dump_sql | docker compose exec -T postgres psql -q -U postgres -d postgres >/dev/null 2>"$log"
unexpected="$(grep -E '^(psql:.*)?ERROR' "$log" \
  | grep -v -e 'current user cannot be dropped' -e 'role "postgres" already exists' || true)"
if [ -n "$unexpected" ]; then
  echo "The database restore reported errors:" >&2
  printf '%s\n' "$unexpected" | head -n 20 >&2
  rm -f "$log"; exit 1
fi
rm -f "$log"
# every database in the backup must exist again
expected="$(dump_sql | sed -n 's/^CREATE DATABASE \([^ ]*\) .*/\1/p' | tr -d '"' | sort)"
present="$(docker compose exec -T postgres psql -tA -U postgres -d postgres -c 'SELECT datname FROM pg_database' | sort)"
missing="$(comm -23 <(printf '%s\n' "$expected") <(printf '%s\n' "$present") | grep . || true)"
[ -z "$missing" ] || { echo "These databases did not come back: $missing" >&2; exit 1; }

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
