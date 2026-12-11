#!/usr/bin/env bash
# Is the suite healthy? Checks, in one pass:
#   - every app of the switched-on bundles is running (and healthy, if it has a check)
#   - free disk space (MONITOR_MIN_FREE_PERCENT, default 10)
#   - the HTTPS certificate is valid for 14 more days (renewal works), and the mail
#     server has the current certificate for mail.DOMAIN (scripts/mail-cert.sh);
#     every other site's certificate is checked in Traefik's store
#   - a newer signed release exists (once a day; MONITOR_UPDATES=0 turns it off)
#   - the last nightly backup succeeded within 26 hours (if nightly backups run),
#     the last backup did not fail, and, with BACKUP_REPOSITORY, the last copy off
#     the server succeeded within 26 hours
# While a backup or update runs (it holds .maktab.lock), the apps it pauses or
# restarts are not reported, unless it has been running for over 4 hours.
#
# Prints the problems and exits 1 when there are any. With MONITOR_URL set in the
# settings file, it also pings that URL: the URL itself when all is well, and
# MONITOR_URL/fail with the problems as the message when not (healthchecks.io and
# similar monitors e-mail you when pings fail or stop). The installer runs it
# every 5 minutes (/etc/cron.d/maktab-check).
#
# Usage: ./scripts/check.sh [--quiet]     (--quiet prints only problems)
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
SETTINGS="${MAKTAB_SETTINGS_FILE:-.env}"
setting() { sed -n "s/^$1=//p" "$SETTINGS" | tail -n 1; }
QUIET=0; [ "${1:-}" = --quiet ] && QUIET=1
problems=()
okay() { if [ "$QUIET" = 0 ]; then echo "ok    $*"; fi; }

# 1. apps (not while a backup or update holds the lock)
busy=""
if [ -f .maktab.lock ] && command -v flock >/dev/null 2>&1; then
  exec 9<.maktab.lock
  if ! flock -n -s 9; then
    read -r what since < .maktab.lock || true
    case "$since" in '' | *[!0-9]*) since=0 ;; esac
    mins=$(( ($(date +%s) - since) / 60 ))
    if [ "$mins" -gt 240 ]; then problems+=("A ${what:-backup or update} has been running for $((mins / 60)) hours (stuck?)")
    else busy="${what:-backup or update}"; fi
  fi
  exec 9<&-
fi
active=" $(docker compose config --services 2>/dev/null | tr '\n' ' ')"
state="$(docker compose ps -a --format '{{.Service}}|{{.State}}|{{.Health}}|{{.ExitCode}}' 2>/dev/null)"
bad="$(printf '%s\n' "$state" | awk -F'|' -v active="$active " 'index(active, " " $1 " ") &&
  ($3=="unhealthy" || $2=="restarting" || $2=="paused" || $2=="dead" || ($2=="exited" && $4!="0")) {print $1 " (" ($3=="unhealthy" ? $3 : $2) ")"}')"
# a service that should run but has no container at all (one-off setup jobs exit 0)
for svc in $active; do
  printf '%s\n' "$state" | grep -q "^$svc|" || bad="$bad${bad:+$'\n'}$svc (missing)"
done
if [ -n "$busy" ]; then okay "apps not checked: a $busy is running"
elif [ -n "$bad" ]; then problems+=("Apps not running: $(printf '%s' "$bad" | paste -sd, - | sed 's/,/, /g')")
else okay "every app is running"; fi

# 2. disk
min="$(setting MONITOR_MIN_FREE_PERCENT)"; case "$min" in '' | *[!0-9]*) min=10 ;; esac
for dir in . "$(docker info -f '{{.DockerRootDir}}' 2>/dev/null || echo /var/lib/docker)"; do
  [ -d "$dir" ] || continue
  read -r fs size avail mnt < <(df -Pk "$dir" | awk 'NR==2 {print $1, $2, $4, $6}')
  # one line per file system (a bind mount of the same disk is not counted twice)
  case " ${seen:-} " in *" $fs "*) continue ;; esac
  seen="${seen:-} $fs"
  pct=$((avail * 100 / size))
  if [ "$pct" -lt "$min" ]; then problems+=("Disk $mnt: only $pct% free ($((avail / 1048576)) GB)")
  else okay "disk $mnt: $pct% free"; fi
done

# 3. certificate (servers with a real domain)
DOMAIN="$(setting DOMAIN)"
case "$DOMAIN" in
  '' | *.localhost | localhost) ;;
  *)
    tls() { echo | timeout 15 openssl s_client -connect 127.0.0.1:443 -servername "auth.$DOMAIN" "$@" 2>/dev/null; }
    cert="$(tls | openssl x509 2>/dev/null)"
    if [ -z "$cert" ]; then problems+=("No HTTPS certificate is served for auth.$DOMAIN")
    elif ! tls -verify_return_error -verify_hostname "auth.$DOMAIN" | grep -q 'Verify return code: 0'; then
      problems+=("The HTTPS certificate for auth.$DOMAIN is not trusted (certificate renewal failing?)")
    elif ! printf '%s\n' "$cert" | openssl x509 -noout -checkend $((14 * 86400)) >/dev/null; then
      problems+=("The HTTPS certificate for auth.$DOMAIN expires within 14 days: renewal is failing")
    else okay "certificate valid until $(printf '%s\n' "$cert" | openssl x509 -noout -enddate | cut -d= -f2)"; fi
    # every other site's certificate too (Traefik gets one per site and renews
    # each 30 days before it ends, so 14 days left means its renewal fails)
    if command -v jq >/dev/null && store="$(docker compose exec -T traefik cat /letsencrypt/acme.json 2>/dev/null)"; then
      n=0
      while read -r host b64; do
        [ -n "$b64" ] || continue; n=$((n + 1))
        base64 -d <<< "$b64" 2>/dev/null | openssl x509 -noout -checkend $((14 * 86400)) >/dev/null 2>&1 ||
          problems+=("The HTTPS certificate for $host expires within 14 days: renewal is failing")
      done < <(jq -r '.[].Certificates[]? | "\(.domain.main) \(.certificate)"' <<< "$store" 2>/dev/null)
      okay "$n site certificates checked"
    fi
    ;;
esac

# 4. backups
status() { sed -n "s/^$1 //p" ./backups/.status 2>/dev/null; }  # "<ok|failed> <time>"
if [ "$(status local | cut -d' ' -f1)" = failed ]; then
  problems+=("The last backup failed ($(status local | cut -d' ' -f2)); see /var/log/maktab-backup.log")
fi
if [ -f /etc/cron.d/maktab-backup ]; then
  last="$(find ./backups -mindepth 2 -maxdepth 2 -name SHA256SUMS -path './backups/2*' -mmin -1560 2>/dev/null | head -n 1)"
  if [ -z "$last" ]; then problems+=("No successful nightly backup in the last 26 hours (see /var/log/maktab-backup.log)")
  else okay "last nightly backup: $(dirname "$last")"; fi
fi
if [ -n "$(setting BACKUP_REPOSITORY)" ]; then
  read -r st when <<< "$(status offsite)"
  age=$(( $(date +%s) - $(date -d "${when:-1970-01-01}" +%s 2>/dev/null || echo 0) ))
  if [ "${st:-}" = failed ]; then problems+=("Copying the last backup off this server failed ($when); see /var/log/maktab-backup.log")
  elif [ "${st:-}" != ok ] || [ "$age" -gt 93600 ]; then
    if [ -f /etc/cron.d/maktab-backup ]; then problems+=("No backup copied off this server in the last 26 hours (BACKUP_REPOSITORY)"); fi
  else okay "last off-site copy: $when"; fi
fi

# 5. the mail server's certificate (comms bundle on a real domain): copy Traefik's
# certificate for mail.DOMAIN to the mail server, renewals included
if ! out="$(./scripts/mail-cert.sh --quiet 2>&1)"; then problems+=("Mail server certificate: ${out:-failed}"); fi

# 6. a newer signed release (stable channel; asks GitHub once a day).
# MONITOR_UPDATES=0 turns this off.
if [ "$(setting MONITOR_UPDATES)" != 0 ] && [ "$(setting MAKTAB_CHANNEL)" != main ] && [ -d .git ]; then
  stamp=.git/maktab-release-check
  if [ -z "$(find "$stamp" -mmin -1440 2>/dev/null)" ]; then
    timeout 60 git fetch -q --tags --force origin 2>/dev/null && touch "$stamp"
  fi
  newest="$(git tag -l 'v*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1 || true)"
  running="$(git tag -l 'v*' --merged HEAD | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -n 1 || true)"
  # only on a server that runs a release (not a copy of main, as in CI)
  if [ -n "$running" ] && [ -n "$newest" ] && [ "$newest" != "$running" ] && [ -s .github/release-signers ] &&
    git -c gpg.format=ssh -c gpg.ssh.program=ssh-keygen -c gpg.ssh.allowedSignersFile=.github/release-signers \
      verify-tag "$newest" >/dev/null 2>&1; then
    problems+=("Release $newest is available (this server runs $running): read CHANGELOG.md, then run sudo bash install.sh")
  elif [ -n "$running" ]; then okay "release $running is the newest"; fi
fi

url="$(setting MONITOR_URL)"
if [ "${#problems[@]}" = 0 ]; then
  if [ -n "$url" ]; then curl -fsS -m 10 --retry 3 -o /dev/null "$url" || echo "Could not ping MONITOR_URL" >&2; fi
  exit 0
fi
printf "$(date -Is) PROBLEM %s\n" "${problems[@]}"
if [ -n "$url" ]; then
  printf '%s\n' "${problems[@]}" | curl -fsS -m 10 --retry 3 -o /dev/null --data-binary @- "$url/fail" ||
    echo "Could not ping MONITOR_URL" >&2
fi
exit 1
