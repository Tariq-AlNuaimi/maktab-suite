#!/bin/sh
# Runs on EVERY start (official image hook), after the first-install script.
# Keeps Maktab's look and one-click sign-in in place, also on servers installed
# before these settings existed. Each step is best-effort.
set -u
occ() { php /var/www/html/occ "$@"; }

# Sign-in goes straight to the Maktab sign-in page (no extra "Log in with" button).
# The local admin can still sign in at https://cloud.DOMAIN/login?direct=1
occ config:app:set user_oidc allow_multiple_user_backends --value=0 || true

# Maktab look: name, colours, logo, and links back to the portal.
occ app:enable theming >/dev/null 2>&1 || true
occ theming:config name "${SUITE_NAME:-Maktab Suite}" || true
occ theming:config slogan "مكتبك كله، بحساب واحد" || true
occ theming:config url "https://${MAKTAB_DOMAIN}/" || true
occ theming:config primary_color "#0b5d3b" || occ theming:config color "#0b5d3b" || true
occ theming:config background_color "#0b5d3b" || true
occ theming:config background backgroundColor || true
occ theming:config logo /maktab/mark.svg || true
occ theming:config logoheader /maktab/mark.svg || true
occ theming:config favicon /maktab/mark.svg || true
exit 0
