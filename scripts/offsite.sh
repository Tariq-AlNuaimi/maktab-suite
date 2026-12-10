#!/usr/bin/env bash
# Off-site backups with restic: incremental, deduplicated and encrypted.
#
# Set BACKUP_REPOSITORY in the settings file and every backup (nightly and before
# updates) is also sent there; only what changed since the last one is uploaded.
# The repository is encrypted with the backup key file (BACKUP_KEY_FILE, default
# ./backup.key): keep a copy of that key off this server.
#
#   BACKUP_REPOSITORY  a restic repository, for example
#                        s3:https://s3.eu-central-1.amazonaws.com/my-bucket/maktab
#                        b2:my-bucket:maktab       rest:https://user:pw@host:8000/maktab
#                        /mnt/usb/maktab           (an absolute path on this server)
#                      Credentials go in the settings file as restic expects them:
#                      AWS_ACCESS_KEY_ID / AWS_SECRET_ACCESS_KEY, B2_ACCOUNT_ID /
#                      B2_ACCOUNT_KEY, AZURE_*, GOOGLE_*, OS_* (OpenStack), ST_*.
#   BACKUP_REPOSITORY_KEEP  restic forget options (default
#                      "--keep-daily 14 --keep-weekly 8 --keep-monthly 12"),
#                      applied to whole backups: a backup is kept or removed with
#                      all its files, and a backup that never finished uploading
#                      is removed by the next one that does
#   BACKUP_REPOSITORY_NO_FORGET=1  never remove anything from the repository (use
#                      with append-only or object-lock storage and credentials
#                      that cannot delete; see docs/DEPLOY.md, "Off-site backups")
#
# Each backup ends with an INDEX: the name and SHA-256 of every file in it. Only a
# backup with an INDEX counts as complete, and fetch checks every file against it.
#
# Usage:
#   ./scripts/offsite.sh push <backup-dir>     send one backup (backup.sh does this)
#   ./scripts/offsite.sh list                  list the backups in the repository
#   ./scripts/offsite.sh fetch <name|latest> <dir>
#                                              rebuild a backup folder from it; then
#                                              ./scripts/restore.sh <dir>
#   ./scripts/offsite.sh check                 verify the repository (reads a sample)
#
# restic runs in its own container (RESTIC_IMAGE); nothing is installed on the server.
set -euo pipefail
umask 077
cd "$(dirname "$0")/.."
SETTINGS="${MAKTAB_SETTINGS_FILE:-.env}"
setting() { sed -n "s/^$1=//p" "$SETTINGS" | tail -n 1; }
die() { echo "$*" >&2; exit 1; }

REPO="$(setting BACKUP_REPOSITORY)"
[ -n "$REPO" ] || die "BACKUP_REPOSITORY is not set in $SETTINGS (see the top of this script)."
IMAGE="$(setting RESTIC_IMAGE)"; IMAGE="${IMAGE:-ghcr.io/restic/restic:0.20.0}"
KEEP="$(setting BACKUP_REPOSITORY_KEEP)"; KEEP="${KEEP:---keep-daily 14 --keep-weekly 8 --keep-monthly 12}"
KEYFILE="$(setting BACKUP_KEY_FILE)"; KEYFILE="${KEYFILE:-backup.key}"
[ -f "$KEYFILE" ] || die "Off-site backups are encrypted with the key file $KEYFILE, which does not exist."
KEYFILE="$(cd "$(dirname "$KEYFILE")" && pwd)/$(basename "$KEYFILE")"

TMP="$(mktemp -d)"
export GNUPGHOME="$TMP/gnupg"; mkdir -m 700 "$GNUPGHOME"
cleanup() { gpgconf --kill gpg-agent >/dev/null 2>&1 || true; rm -rf -- "$TMP"; }
trap cleanup EXIT
# Only the cloud-storage credentials restic reads reach its container.
grep -E '^(AWS|B2|AZURE|GOOGLE|OS|ST|RESTIC_REST)_[A-Z0-9_]*=' "$SETTINGS" > "$TMP/env" || true

repo_mount=()
case "$REPO" in
  /*) mkdir -p "$REPO"; repo_mount=(-v "$REPO:$REPO") ;;
  [a-z0-9]*:*) ;;
  *) die "BACKUP_REPOSITORY must be a restic URL (s3:, b2:, rest:, ...) or an absolute path." ;;
esac
# restic <args>; stdin is passed through
restic() {
  docker run --rm -i --hostname maktab --env-file "$TMP/env" \
    -e RESTIC_REPOSITORY="$REPO" -e RESTIC_PASSWORD_FILE=/run/maktab.key \
    -v "$KEYFILE":/run/maktab.key:ro -v maktab_restic-cache:/root/.cache/restic \
    "${repo_mount[@]}" "$IMAGE" "$@"
}
gpg_run() { gpg --batch --quiet --pinentry-mode loopback --no-symkey-cache --passphrase-file "$KEYFILE" "$@"; }
src() { if [ -f "$1.gpg" ]; then gpg_run -d "$1.gpg"; else cat "$1"; fi; }
sink() { gpg_run --yes --symmetric --cipher-algo AES256 --compress-algo none -o "$1.gpg"; }
# snapshots as "<id> <time> <path> <run>" lines; <tags> are all required
snapshots() { # [tags] [restic options]
  local tags="maktab${1:+,$1}"
  shift || true
  restic snapshots --json --tag "$tags" "$@" < /dev/null | python3 -c '
import json, sys
for s in json.load(sys.stdin) or []:
    run = next((t[4:] for t in s.get("tags", []) if t.startswith("run:")), "")
    print(s["short_id"], s["time"][:19], s["paths"][0], run)'
}

# Each file of a backup folder becomes one snapshot, tagged with the backup's name.
# Files go in decrypted and uncompressed (restic encrypts and compresses them
# itself), so data that did not change is never sent twice.
FILES_RE='^(postgres\.sql|postgres-globals\.sql|db-[A-Za-z0-9_.-]+\.sql|maktab_[a-z0-9_.-]+\.tar|delta-maktab_[a-z0-9_.-]+\.tar|secrets\.tar|MANIFEST)$'

# <cmd...>: stdin to stdout through <cmd>, with the SHA-256 of the stream in $TMP/sum
hashed() {
  rm -f "$TMP/fifo"; mkfifo "$TMP/fifo"
  sha256sum < "$TMP/fifo" | cut -d' ' -f1 > "$TMP/sum" &
  local hp=$! rc=0
  tee "$TMP/fifo" | "$@" || rc=$?
  wait "$hp" || rc=1
  return "$rc"
}

push() {
  local dir="$1" name f base
  [ -f "$dir/SHA256SUMS" ] || die "$dir is not a complete backup (no SHA256SUMS)."
  (cd "$dir" && sha256sum --quiet -c SHA256SUMS) || die "$dir does not match its checksums."
  name="$(basename "$dir")"
  restic cat config >/dev/null 2>&1 || { echo "-> creating the off-site repository"; restic init >/dev/null; }
  : > "$TMP/index"
  for f in "$dir"/*.gz "$dir"/*.gz.gpg "$dir"/MANIFEST; do
    [ -f "$f" ] || continue
    base="$(basename "$f")"; base="${base%.gpg}"; base="${base%.gz}"
    [[ "$base" =~ $FILES_RE ]] || continue
    case "$f" in
      *.gz | *.gz.gpg) src "$dir/$base.gz" | gunzip -c | hashed restic backup --quiet --tag maktab --tag "run:$name" --stdin --stdin-filename "$base" ;;
      *) hashed restic backup --quiet --tag maktab --tag "run:$name" --stdin --stdin-filename "$base" < "$f" ;;
    esac
    echo "$(cat "$TMP/sum")  $base" >> "$TMP/index"
    echo "   sent $base"
  done
  grep -q '  MANIFEST$' "$TMP/index" || die "$dir has no MANIFEST."
  # last: the INDEX marks the backup as complete
  restic backup --quiet --tag maktab --tag "run:$name" --stdin --stdin-filename INDEX < "$TMP/index"
  echo "   sent INDEX ($(wc -l < "$TMP/index") files)"
  if [ "$(setting BACKUP_REPOSITORY_NO_FORGET)" = 1 ]; then return 0; fi
  echo "-> removing old off-site backups ($KEEP)"
  # Retention picks whole backups by their INDEX; every other file of a backup
  # whose INDEX is gone, or that never got one, goes too.
  # shellcheck disable=SC2086  # KEEP holds several options
  restic forget --quiet --tag maktab --path /INDEX --group-by host,paths $KEEP < /dev/null
  snapshots "" --path /INDEX | cut -d' ' -f4 | sort -u > "$TMP/complete"
  snapshots "" | awk 'NR==FNR {keep[$1]=1; next} !($4 in keep) {print $1}' "$TMP/complete" - > "$TMP/drop"
  if [ -s "$TMP/drop" ]; then
    # shellcheck disable=SC2046  # snapshot IDs
    restic forget --quiet $(cat "$TMP/drop") < /dev/null
  fi
  # pruning rewrites data: once a week is enough
  if [ "$(date +%u)" = 7 ]; then restic prune --quiet < /dev/null; fi
}

fetch() {
  local want="$1" dir="$2" id path
  if [ "$want" = latest ]; then
    want="$(snapshots "" --path /INDEX | sort -k2 | tail -n 1 | cut -d' ' -f4)"
    [ -n "$want" ] || die "The repository holds no complete backup."
  fi
  [ ! -e "$dir" ] || [ -z "$(ls -A "$dir")" ] || die "$dir is not empty."
  mkdir -p "$dir"
  snapshots "run:$want" > "$TMP/list"
  id="$(awk '$3=="/INDEX" {print $1; exit}' "$TMP/list")"
  [ -n "$id" ] || die "No complete backup named $want in the repository (./scripts/offsite.sh list)."
  restic dump "$id" /INDEX < /dev/null > "$TMP/index"
  # every file the INDEX names, each exactly as it was sent
  while read -r sum path; do
    [[ "$path" =~ $FILES_RE ]] || die "The INDEX of $want names an unexpected file: $path"
    id="$(awk -v p="/$path" '$3==p {print $1}' "$TMP/list" | tail -n 1)"
    [ -n "$id" ] || die "Backup $want is incomplete: $path is missing from the repository."
    case "$path" in
      MANIFEST) restic dump "$id" "/$path" < /dev/null | hashed cat > "$dir/MANIFEST" ;;
      *) restic dump "$id" "/$path" < /dev/null | hashed gzip -1 | sink "$dir/$path.gz" ;;
    esac
    [ "$(cat "$TMP/sum")" = "$sum" ] || die "Backup $want is damaged: $path does not match its checksum."
    echo "   $path"
  done < "$TMP/index"
  (cd "$dir" && shopt -s nullglob && sha256sum ./*.gz ./*.gpg MANIFEST > SHA256SUMS)
  echo "Backup $want written to $dir. Restore it with: sudo ./scripts/restore.sh $dir"
}

list() {
  snapshots "" --path /INDEX | sort -k2 | while read -r _ time _ run; do echo "$time  $run"; done
}

case "${1:-}" in
  push) [ $# = 2 ] || die "Usage: $0 push <backup-dir>"; push "$2" ;;
  fetch) [ $# = 3 ] || die "Usage: $0 fetch <name|latest> <dir>"; fetch "$2" "$3" ;;
  list) list ;;
  check) restic check --read-data-subset 5% ;;
  *) sed -n '2,36p' "$0" | sed 's/^# \{0,1\}//'; exit 2 ;;
esac
