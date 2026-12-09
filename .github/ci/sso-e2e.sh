#!/usr/bin/env bash
# End-to-end single sign-on check, as a browser does it (CI, laptop mode):
#   1. open an app behind the suite gateway: redirected to the suite sign-in
#   2. sign in with user name and password through Authentik's flow API
#   3. follow the redirects back: the app answers, signed in
# and a wrong password is refused.
# With EXPECT=denied: the sign-in succeeds but the app must refuse the user
# (MAKTAB_APP_ACCESS=groups, user not in the app's group).
# Usage: sso-e2e.sh <domain> <app host prefix> <user> <password-file> [path]
set -euo pipefail
DOMAIN="$1" APP="$2" USER_NAME="$3" PWFILE="$4" APP_PATH="${5:-/}"
APP_HOST="$APP.$DOMAIN" AUTH="auth.$DOMAIN"
JAR="$(mktemp)"
trap 'rm -f "$JAR"' EXIT
c() { curl -sk -b "$JAR" -c "$JAR" --resolve "$AUTH:443:127.0.0.1" --resolve "$APP_HOST:443:127.0.0.1" "$@"; }

signin() { # <password> -> prints the URL the sign-in sends the browser to, or the error
  local landed query base
  : > "$JAR"
  landed="$(c -L -o /dev/null -w '%{url_effective}' "https://$APP_HOST$APP_PATH")"
  case "$landed" in "https://$AUTH/if/flow/"*) ;; *) echo "not sent to the sign-in: $landed" >&2; return 1 ;; esac
  query="$(printf '%s' "$landed" | sed 's/^[^?]*?//')"
  base="https://$AUTH/api/v3/flows/executor/maktab-sign-in/?query=$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$query")"
  c "$base" > /dev/null
  python3 -c 'import json, sys; print(json.dumps({"component": "ak-stage-identification", "uid_field": sys.argv[1], "password": sys.argv[2]}))' \
    "$USER_NAME" "$1" |
    c -L -H 'Content-Type: application/json' --data-binary @- "$base" |
    python3 -c '
import json, sys
d = json.load(sys.stdin)
if d.get("component") == "xak-flow-redirect":
    print(d["to"])
else:
    print("refused:", d.get("component"), d.get("response_errors") or d.get("error_message") or "")'
}

PW="$(cat "$PWFILE")"
to="$(signin "$PW")"
case "$to" in /*) to="https://$AUTH$to" ;; esac
case "$to" in https://*) ;; *) echo "FAIL: sign-in did not complete: $to"; exit 1 ;; esac
read -r code final < <(c -L -o /dev/null -w '%{http_code} %{url_effective}\n' "$to")
echo "signed in, back at $final -> $code"
if [ "${EXPECT:-}" = denied ]; then
  case "$final" in "https://$APP_HOST/"*) echo "FAIL: the app let in a user outside its group"; exit 1 ;; esac
  echo "SSO end-to-end: user outside the app's group refused (ended on the sign-in server)"
  exit 0
fi
case "$final" in "https://$APP_HOST/"*) ;; *) echo "FAIL: ended on $final, not the app"; exit 1 ;; esac
[ "$code" = 200 ] || { echo "FAIL: the app answered $code"; exit 1; }
# the gateway cookie works for the next request: it stays on the app (the app may
# redirect within itself) and is not sent back to the sign-in
read -r code final < <(c -L -o /dev/null -w '%{http_code} %{url_effective}\n' "https://$APP_HOST$APP_PATH")
case "$final" in "https://$APP_HOST/"*) ;; *) echo "FAIL: second request ended on $final"; exit 1 ;; esac
[ "$code" = 200 ] || { echo "FAIL: second request answered $code"; exit 1; }

wrong="$(signin "not-the-password-$RANDOM")"
case "$wrong" in refused:*) echo "wrong password refused" ;; *) echo "FAIL: a wrong password was accepted: $wrong"; exit 1 ;; esac
echo "SSO end-to-end: ok"
