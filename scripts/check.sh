#!/usr/bin/env bash
# Is the suite healthy? Checks, in one pass:
#   - every app of the switched-on bundles is running (and healthy, if it has a check)
#   - free disk space (MONITOR_MIN_FREE_PERCENT, default 10)
#   - the HTTPS certificate is valid for 14 more days (renewal works)
#   - the last nightly backup succeeded within 26 hours (if nightly backups run)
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

# 1. apps
active=" $(docker compose config --services 2>/dev/null | tr '\n' ' ')"
state="$(docker compose ps -a --format '{{.Service}}|{{.State}}|{{.Health}}|{{.ExitCode}}' 2>/dev/null)"
bad="$(printf '%s\n' "$state" | awk -F'|' -v active="$active " 'index(active, " " $1 " ") &&
  ($3=="unhealthy" || $2=="restarting" || $2=="paused" || $2=="dead" || ($2=="exited" && $4!="0")) {print $1 " (" ($3=="unhealthy" ? $3 : $2) ")"}')"
# a service that should run but has no container at all (one-off setup jobs exit 0)
for svc in $active; do
  printf '%s\n' "$state" | grep -q "^$svc|" || bad="$bad${bad:+$'\n'}$svc (missing)"
done
if [ -n "$bad" ]; then problems+=("Apps not running: $(printf '%s' "$bad" | paste -sd, - | sed 's/,/, /g')")
else okay "every app is running"; fi

# 2. disk
min="$(setting MONITOR_MIN_FREE_PERCENT)"; case "$min" in '' | *[!0-9]*) min=10 ;; esac
for dir in . "$(docker info -f '{{.DockerRootDir}}' 2>/dev/null || echo /var/lib/docker)"; do
  [ -d "$dir" ] || continue
  read -r size avail mnt < <(df -Pk "$dir" | awk 'NR==2 {print $2, $4, $6}')
  case " ${seen:-} " in *" $mnt "*) continue ;; esac
  seen="${seen:-} $mnt"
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
    ;;
esac

# 4. nightly backup
if [ -f /etc/cron.d/maktab-backup ]; then
  last="$(find ./backups -mindepth 2 -maxdepth 2 -name SHA256SUMS -path './backups/2*' -mmin -1560 2>/dev/null | head -n 1)"
  if [ -z "$last" ]; then problems+=("No successful nightly backup in the last 26 hours (see /var/log/maktab-backup.log)")
  else okay "last nightly backup: $(dirname "$last")"; fi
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
