#!/usr/bin/env bash
# Which addresses need the suite sign-in first, checked without signing in.
# Usage: gated.sh <domain> < list    where each line of the list is
#   gated <METHOD> <host> <path>   answers with a redirect to the sign-in (or 401)
#   open  <METHOD> <host> <path>   answers without sending the visitor to sign in
set -uo pipefail
domain="$1"
fail=0
while read -r want method host path; do
  [ -n "${want:-}" ] || continue
  case "$want" in \#*) continue ;; esac
  url="https://$host.$domain$path"
  # right after an install, Traefik adds routes once apps are healthy and the
  # sign-in service needs a minute or two to load its settings: allow 3 minutes
  for _ in $(seq 1 36); do
    out="$(curl -sk -o /dev/null -X "$method" -w '%{http_code} %{redirect_url}' --max-time 20 \
      --resolve "$host.$domain:443:127.0.0.1" "$url")"
    code="${out%% *}"; loc="${out#* }"
    to_signin=0
    if [ "$code" = 401 ]; then to_signin=1; fi
    case "$code:$loc" in 30?:https://auth."$domain"/*) to_signin=1 ;; esac
    result=bad
    if [ "$want" = gated ] && [ "$to_signin" = 1 ]; then result=ok; fi
    if [ "$want" = open ] && [ "$to_signin" = 0 ] && [ "$code" != 000 ] && [ "$code" != 404 ]; then result=ok; fi
    [ "$result" = ok ] && break
    sleep 5
  done
  if [ "$result" = ok ]; then echo "ok   $want $method $url ($code)"
  else echo "FAIL $want $method $url -> $code $loc"; fail=1; fi
done
exit "$fail"
