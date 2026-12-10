#!/usr/bin/env bash
# Gives the mail server (Stalwart) the HTTPS certificate Traefik already gets for
# mail.DOMAIN, so mail apps connect to IMAP (993) and SMTP (465/587) without
# certificate warnings.
#
# Copies the certificate and key out of Traefik's store (acme.json) into the
# stalwart-tls volume (mounted read-only at /etc/stalwart/tls), and tells Stalwart
# to reload its certificates when they changed. scripts/check.sh runs it every
# 5 minutes, so renewals reach the mail server too.
#
# One-time step in the mail admin (mailadmin.DOMAIN): Settings > TLS > Certificates,
# add a certificate whose certificate and private key are the files
#   /etc/stalwart/tls/fullchain.pem   and   /etc/stalwart/tls/privkey.pem
#
# Usage: ./scripts/mail-cert.sh [--quiet]
# Exit codes: 0 done or nothing to do, 1 problem (printed).
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
SETTINGS="${MAKTAB_SETTINGS_FILE:-.env}"
setting() { sed -n "s/^$1=//p" "$SETTINGS" | tail -n 1; }
QUIET=0; [ "${1:-}" = --quiet ] && QUIET=1
say() { if [ "$QUIET" = 0 ]; then echo "$*"; fi; }

domain="$(setting DOMAIN)"
case " $(setting COMPOSE_PROFILES | tr ',' ' ') " in
  *" comms "* | *" all "*) ;;
  *) say "The comms bundle is off; nothing to do."; exit 0 ;;
esac
case "$domain" in
  "" | localhost | *.localhost | *.local) say "No public domain; the mail server keeps its own certificate."; exit 0 ;;
esac
command -v jq >/dev/null || { echo "jq is not installed (apt-get install jq)" >&2; exit 1; }
[ -n "$(docker compose ps -q stalwart 2>/dev/null)" ] || { say "The mail server is not running."; exit 0; }

store="$(docker compose exec -T traefik cat /letsencrypt/acme.json 2>/dev/null)" ||
  { echo "Could not read Traefik's certificate store" >&2; exit 1; }
host="mail.$domain"
cert="$(jq -r --arg h "$host" '[.[].Certificates[]? | select(.domain.main == $h or ((.domain.sans // []) | index($h)))][0].certificate // empty' <<< "$store")"
key="$(jq -r --arg h "$host" '[.[].Certificates[]? | select(.domain.main == $h or ((.domain.sans // []) | index($h)))][0].key // empty' <<< "$store")"
if [ -z "$cert" ] || [ -z "$key" ]; then
  echo "Traefik has no certificate for $host yet (is its DNS record pointing here?)" >&2; exit 1
fi

tmp="$(mktemp -d)"; trap 'rm -f "$tmp"/*.pem; rmdir "$tmp"' EXIT
chmod 700 "$tmp"
if ! base64 -d <<< "$cert" > "$tmp/fullchain.pem" || ! base64 -d <<< "$key" > "$tmp/privkey.pem"; then
  echo "The certificate for $host could not be decoded" >&2; exit 1
fi
openssl x509 -in "$tmp/fullchain.pem" -noout 2>/dev/null ||
  { echo "The certificate for $host is not valid PEM" >&2; exit 1; }

new="$(cat "$tmp/fullchain.pem" "$tmp/privkey.pem" | sha256sum | cut -d' ' -f1)"
old="$(docker compose exec -T stalwart cat /etc/stalwart/tls/fullchain.pem /etc/stalwart/tls/privkey.pem 2>/dev/null |
  sha256sum | cut -d' ' -f1)"
if [ "$new" = "$old" ]; then say "The mail server already has the current certificate."; exit 0; fi

# Write into the volume through a throwaway container (the mail server mounts it
# read-only). The files belong to the user Stalwart runs as (2000); the key is 0600.
vol="$(docker volume ls -q --filter label=com.docker.compose.project=maktab \
  --filter label=com.docker.compose.volume=stalwart-tls | head -n 1)"
[ -n "$vol" ] || { echo "The stalwart-tls volume does not exist (restart the comms bundle)" >&2; exit 1; }
docker run --rm -i -v "$vol:/tls" -v "$tmp:/new:ro" "$(setting ALPINE_IMAGE)" sh -c '
  set -e
  cp /new/fullchain.pem /tls/fullchain.pem.tmp; cp /new/privkey.pem /tls/privkey.pem.tmp
  chown 2000:2000 /tls/*.tmp; chmod 0644 /tls/fullchain.pem.tmp; chmod 0600 /tls/privkey.pem.tmp
  mv /tls/fullchain.pem.tmp /tls/fullchain.pem; mv /tls/privkey.pem.tmp /tls/privkey.pem' ||
  { echo "Could not write the certificate for the mail server" >&2; exit 1; }
# Stalwart (1.2.2+) reloads its certificates on SIGHUP.
docker compose kill -s HUP stalwart >/dev/null 2>&1 ||
  { echo "Could not tell the mail server to reload its certificate" >&2; exit 1; }
say "The mail server now uses the certificate for $host, valid until $(openssl x509 -in "$tmp/fullchain.pem" -noout -enddate | cut -d= -f2)."
