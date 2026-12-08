#!/bin/sh
# Create .env from .env.example, replacing every __GENERATE__ with a random secret.
# Re-running never overwrites an existing .env.
set -eu
cd "$(dirname "$0")/.."
if [ -f .env ]; then echo ".env already exists — leaving it untouched."; exit 0; fi
umask 077
while IFS= read -r line; do
  case "$line" in
    *=__GENERATE__) printf '%s=%s\n' "${line%%=*}" "$(openssl rand -hex 24)";;
    *) printf '%s\n' "$line";;
  esac
done < .env.example > .env
echo "Created .env with fresh secrets. Now edit DOMAIN, PUBLIC_IP, ACME_EMAIL, ADMIN_EMAIL and COMPOSE_PROFILES."
