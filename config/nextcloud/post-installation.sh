#!/bin/sh
# Runs ONCE, right after Nextcloud's first installation (official image hook).
# Turns Nextcloud into the suite's Drive + Calendar + Contacts + Notes + Boards,
# wires Collabora for Docs/Sheets/Slides, and enables "Log in with SSO" (Authentik).
# (MAKTAB_DOMAIN, not DOMAIN: the image entrypoint reuses $DOMAIN internally.)
# Each step is best-effort so one unavailable app never blocks the install.
set -u
occ() { php /var/www/html/occ "$@"; }

occ config:system:set default_language --value=ar
occ config:system:set default_locale --value=ar_OM
occ config:system:set maintenance_window_start --type=integer --value=1
occ background:cron

for app in calendar contacts notes deck tasks richdocuments user_oidc; do
  occ app:install "$app" || occ app:enable "$app" || echo "warn: could not enable $app"
done

# Collabora Online: browser talks to office.DOMAIN, Nextcloud talks to it internally.
occ config:app:set richdocuments wopi_url --value="http://collabora:9980"
occ config:app:set richdocuments public_wopi_url --value="https://office.${MAKTAB_DOMAIN}"
occ richdocuments:activate-config || true

# Single sign-on is set up by before-starting.sh, which runs right after this.
exit 0
