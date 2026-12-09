#!/bin/sh
# First-boot setup for Forgejo (service forgejo-setup). Safe to re-run.
#  1. an admin account `forgejo-admin` (password FORGEJO_ADMIN_PASSWORD)
#  2. the suite's SSO as an OpenID Connect sign-in source (client created by the
#     Authentik blueprint)
set -eu
CONF=/data/gitea/conf/app.ini
fj() { forgejo --config "$CONF" "$@"; }

if fj admin user list --admin | awk '{print $2}' | grep -qx forgejo-admin; then
  echo "ok   admin exists"
else
  # an address of its own, so no suite account is matched to it by e-mail
  fj admin user create --admin --username forgejo-admin --email "forgejo-admin@noreply.$DOMAIN" \
    --password "$FORGEJO_ADMIN_PASSWORD" --must-change-password=false
  echo "ok   admin created"
fi

DISCOVERY="https://auth.$DOMAIN/application/o/git/.well-known/openid-configuration"
# Forgejo checks the SSO endpoint when the source is saved, so wait until Authentik
# is up and its blueprint has created the client (first start can take minutes).
tries=0
until wget -q -O /dev/null "$DISCOVERY"; do
  tries=$((tries + 1))
  if [ "$tries" -ge 60 ]; then
    echo "SSO not reachable at $DISCOVERY; fix DNS/TLS, then: docker compose up forgejo-setup" >&2
    exit 1
  fi
  sleep 10
done
if fj admin auth list | awk 'NR>1 {print $2}' | grep -qx maktab; then
  id=$(fj admin auth list | awk 'NR>1 && $2=="maktab" {print $1}')
  fj admin auth update-oauth --id "$id" --provider openidConnect --key forgejo \
    --secret "$FORGEJO_OIDC_CLIENT_SECRET" --auto-discover-url "$DISCOVERY" \
    --scopes openid --scopes email --scopes profile
  echo "ok   SSO source updated"
else
  fj admin auth add-oauth --name maktab --provider openidConnect --key forgejo \
    --secret "$FORGEJO_OIDC_CLIENT_SECRET" --auto-discover-url "$DISCOVERY" \
    --scopes openid --scopes email --scopes profile
  echo "ok   SSO source added"
fi
echo "Sign-in button: \"Sign in with maktab\" (${SUITE_NAME:-SSO})"
